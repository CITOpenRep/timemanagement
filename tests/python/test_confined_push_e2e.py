# -*- coding: utf-8 -*-
"""
End-to-end integration test suite for the confined push notification architecture.
Covers:
1. Odoo 17+ native WebPush registration, bridge decryption, and push-helper storage.
2. Odoo 14-16 legacy bridge registration, XML-RPC polling, and notification dispatch.
3. Push mode persistence and retrieval for settings UI.
"""

import os
import json
import sqlite3
import tempfile
import struct
from pathlib import Path
from unittest.mock import MagicMock, patch

from cryptography.hazmat.backends import default_backend
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat

# Set up test environment
import sys
bridge_dir = Path(__file__).resolve().parents[2] / "push-bridge"
if str(bridge_dir) not in sys.path:
    sys.path.insert(0, str(bridge_dir))

os.environ["BRIDGE_DB_PATH"] = ":memory:"
from app import app, b64_url_decode, get_db
from fastapi.testclient import TestClient
bridge_client = TestClient(app)

import importlib.util
push_helper_path = Path(__file__).resolve().parents[2] / "push-helper.py"
spec = importlib.util.spec_from_file_location("push_helper", str(push_helper_path))
push_helper_mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(push_helper_mod)

from odoo_client import OdooClient
from backend.sync import save_push_token, get_push_mode, unregister_account_push
from config import set_setting, get_setting


def test_e2e_odoo17_native_webpush_flow():
    """
    Test complete lifecycle for Odoo 17+ native WebPush.
    """
    test_token = "ubports_device_token_v17_user1"
    
    # 1. Device asks bridge for subscription endpoint and keys
    sub_res = bridge_client.get(f"/v1/subscription/{test_token}")
    assert sub_res.status_code == 200
    sub_data = sub_res.json()
    endpoint = sub_data["endpoint"]
    p256dh = b64_url_decode(sub_data["keys"]["p256dh"])
    auth = b64_url_decode(sub_data["keys"]["auth"])

    # 2. OdooClient connects to Odoo 17+ and registers the bridge endpoint
    with patch.object(OdooClient, "_login", return_value=1), \
         patch.object(OdooClient, "_get_model_proxy") as mock_proxy, \
         patch("urllib.request.urlopen") as mock_urlopen:

        mock_models = MagicMock()
        mock_proxy.return_value = mock_models

        def fake_execute_kw(db, uid, pwd, model, method, *args, **kwargs):
            if model == 'res.users' and method == 'register_ubports_token':
                raise Exception("Method register_ubports_token not found")
            if model == 'mail.partner.device' and method == 'get_web_push_vapid_public_key':
                return "server_vapid_key_xyz"
            if model == 'mail.partner.device' and method == 'register_devices':
                return True
            return False

        mock_models.execute_kw.side_effect = fake_execute_kw

        mock_resp = MagicMock()
        mock_resp.status = 200
        mock_resp.read.return_value = json.dumps(sub_data).encode("utf-8")
        mock_urlopen.return_value.__enter__.return_value = mock_resp

        client = OdooClient("https://odoo17.example.com", "prod", "user", "pass")
        with patch.object(client, "get_server_major_version", return_value=17):
            reg_result = client.register_push_device(test_token, bridge_url="https://bridge.local")
            assert reg_result == {"mode": "native", "success": True}

    # 3. Odoo triggers a notification -> encrypts with RFC 8188 and posts to bridge relay
    receiver_pub_key = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), p256dh)
    sender_priv = ec.generate_private_key(ec.SECP256R1(), default_backend())
    sender_pub = sender_priv.public_key().public_bytes(Encoding.X962, PublicFormat.UncompressedPoint)

    salt = os.urandom(16)
    context = b"WebPush: info\x00" + p256dh + sender_pub
    key_info = b"Content-Encoding: aes128gcm\x00"
    nonce_info = b"Content-Encoding: nonce\x00"

    hkdf_auth = HKDF(algorithm=hashes.SHA256(), length=32, salt=auth, info=context, backend=default_backend())
    secret = hkdf_auth.derive(sender_priv.exchange(ec.ECDH(), receiver_pub_key))

    key = HKDF(algorithm=hashes.SHA256(), length=16, salt=salt, info=key_info, backend=default_backend()).derive(secret)
    nonce = HKDF(algorithm=hashes.SHA256(), length=12, salt=salt, info=nonce_info, backend=default_backend()).derive(secret)

    payload_json = json.dumps({
        "title": "Activity Assigned",
        "options": {
            "body": "Review timesheet entries",
            "data": {"model": "mail.activity", "res_id": 42}
        }
    })
    ciphertext = AESGCM(key).encrypt(nonce, payload_json.encode("utf-8") + b"\x02", None)
    header = struct.pack("!16sLB", salt, 4096, len(sender_pub)) + sender_pub
    encrypted_body = header + ciphertext

    with patch("requests.post") as mock_ubports_post:
        mock_ubports_post.return_value = MagicMock(status_code=201, text="OK")
        relay_res = bridge_client.post(
            f"/v1/relay/{test_token}",
            content=encrypted_body,
            headers={"Content-Encoding": "aes128gcm"}
        )
        assert relay_res.status_code == 201

        # Check bridge forwarded correct card to UBports with avatar and deep link
        assert mock_ubports_post.called
        forwarded_card = mock_ubports_post.call_args.kwargs["json"]["data"]["notification"]["card"]
        assert forwarded_card["summary"] == "Activity Assigned"
        assert forwarded_card["body"] == "Review timesheet entries"
        assert forwarded_card["icon"] == "assets/logo.png"
        assert "ubtms://notification?type=Activity&id=42&odoo_id=1" in forwarded_card["actions"]

    # 4. Device push-helper receives UBports notification and persists in app DB
    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as tmp_db:
        tmp_db_path = tmp_db.name

    try:
        with patch.object(push_helper_mod, "get_db_path", return_value=tmp_db_path):
            input_notification = json.dumps({
                "notification": {
                    "card": forwarded_card
                }
            })
            processed_output = push_helper_mod.process_notification(input_notification)
            processed_data = json.loads(processed_output)

            assert processed_data["notification"]["card"]["summary"] == "Activity Assigned"
            assert processed_data["notification"]["card"]["popup"] is True
            assert processed_data["notification"]["card"]["icon"] == "assets/logo.png"
            assert "ubtms://notification?type=Activity&id=42&odoo_id=1" in processed_data["notification"]["card"]["actions"]

            # Verify SQLite record inserted for in-app notification bell with odoo_record_id
            conn = sqlite3.connect(tmp_db_path)
            cursor = conn.cursor()
            cursor.execute("SELECT type, message, read_status, panel_invoked, payload FROM notification")
            row = cursor.fetchone()
            conn.close()

            assert row is not None
            assert row[0] == "Activity"
            assert row[1] == "Review timesheet entries"
            assert row[2] == 0
            assert row[3] == 1
            stored_payload = json.loads(row[4])
            assert stored_payload["odoo_record_id"] == 42
            assert stored_payload["is_odoo_id"] is True
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def test_e2e_odoo14_16_legacy_polling_flow():
    """
    Test complete lifecycle for Odoo 14-16 legacy bridge polling.
    """
    test_token = "ubports_device_token_v16_user2"

    # 1. Client detects Odoo 16 and registers legacy subscription on bridge
    with patch.object(OdooClient, "_login", return_value=2), \
         patch.object(OdooClient, "_get_model_proxy") as mock_proxy, \
         patch("urllib.request.urlopen") as mock_urlopen:

        mock_models = MagicMock()
        mock_models.execute_kw.side_effect = Exception("Native models not found")
        mock_proxy.return_value = mock_models
        mock_resp = MagicMock()
        mock_resp.status = 200
        mock_resp.read.return_value = json.dumps({"status": "registered", "mode": "legacy_bridge"}).encode("utf-8")
        mock_urlopen.return_value.__enter__.return_value = mock_resp

        client = OdooClient("https://odoo16.example.com", "db16", "user", "pass")
        with patch.object(client, "get_server_major_version", return_value=16):
            reg_result = client.register_push_device(test_token, bridge_url="https://bridge.local")
            assert reg_result == {"mode": "legacy_bridge", "success": True}

    # 2. Directly register on bridge to simulate live state
    reg_payload = {
        "ubports_token": test_token,
        "odoo_url": "https://odoo16.example.com",
        "db": "db16",
        "username": "user",
        "password": "pass",
        "uid": 2,
        "poll_interval": 300
    }
    bridge_client.post("/v1/legacy/register", json=reg_payload)

    # 3. Bridge polling worker runs
    with patch("xmlrpc.client.ServerProxy") as mock_xmlrpc, patch("requests.post") as mock_ubports_post:
        mock_ubports_post.return_value = MagicMock(status_code=201, text="OK")
        mock_models = MagicMock()
        mock_xmlrpc.return_value = mock_models

        # Seed initial state
        activities = [{"id": 200, "summary": "Old Activity", "date_deadline": "2026-11-01", "res_name": "Task 1"}]
        def fake_exec(db, uid, pwd, model, method, args, kwargs):
            if model == "mail.activity":
                return activities
            return []
        mock_models.execute_kw.side_effect = fake_exec
        bridge_client.post("/v1/legacy/poll")

        # New activity arrives in Odoo
        activities = [
            {"id": 201, "summary": "Urgent Review", "date_deadline": "2026-11-04", "res_name": "Bug 404"},
            {"id": 200, "summary": "Old Activity", "date_deadline": "2026-11-01", "res_name": "Task 1"}
        ]
        poll_res = bridge_client.post("/v1/legacy/poll")
        assert poll_res.status_code == 200
        assert poll_res.json()["notifications_sent"] >= 1

        # Verify UBports notification payload
        sent_data = mock_ubports_post.call_args.kwargs["json"]
        assert sent_data["token"] == test_token
        assert sent_data["data"]["notification"]["card"]["summary"] == "Urgent Review"
        assert "Bug 404" in sent_data["data"]["notification"]["card"]["body"]
        assert sent_data["data"]["notification"]["card"]["icon"] == "assets/logo.png"
        assert "ubtms://notification?type=Activity&id=201&odoo_id=1" in sent_data["data"]["notification"]["card"]["actions"]


def test_push_mode_settings_persistence():
    """
    Test push mode persistence in settings database.
    """
    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as tmp_db:
        tmp_db_path = tmp_db.name

    try:
        set_setting(tmp_db_path, "push_mode", "native")
        set_setting(tmp_db_path, "push_mode_1", "native")
        assert get_push_mode(tmp_db_path, 1) == "native"

        set_setting(tmp_db_path, "push_mode_2", "legacy_bridge")
        assert get_push_mode(tmp_db_path, 2) == "legacy_bridge"

        set_setting(tmp_db_path, "push_mode_3", "direct_addon")
        assert get_push_mode(tmp_db_path, 3) == "direct_addon"
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def test_direct_companion_addon_registration():
    """
    Test direct push token registration when ubtms_push addon is installed on Odoo.
    """
    with patch.object(OdooClient, "_login", return_value=1), \
         patch.object(OdooClient, "_get_model_proxy") as mock_proxy:

        mock_models = MagicMock()
        mock_proxy.return_value = mock_models
        # Mock res.users.register_ubports_token returning True
        mock_models.execute_kw.return_value = True

        client = OdooClient("https://odoo-selfhosted.example.com", "db", "user", "pass")
        result = client.register_push_device("direct_device_token_xyz")
        assert result == {"mode": "direct_addon", "success": True}

        # Check call on Odoo
        mock_models.execute_kw.assert_called_once_with(
            "db", 1, "pass",
            "res.users", "register_ubports_token",
            ["direct_device_token_xyz"]
        )


def test_push_helper_schedule_and_priority_enforcement():
    """
    Test that push-helper respects working hours, schedule settings, and priority overrides.
    """
    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as tmp_db:
        tmp_db_path = tmp_db.name

    try:
        # Enable schedule: Mon-Fri, 09:00 - 18:00
        set_setting(tmp_db_path, "notifications_enabled", "true")
        set_setting(tmp_db_path, "notification_schedule_enabled", "true")
        set_setting(tmp_db_path, "notification_active_start", "09:00")
        set_setting(tmp_db_path, "notification_active_end", "18:00")
        set_setting(tmp_db_path, "notification_working_days", "0,1,2,3,4,5,6")

        with patch.object(push_helper_mod, "get_db_path", return_value=tmp_db_path):
            # Case 1: Outside working hours -> popup should be False
            with patch("common.is_within_active_hours", return_value=False):
                raw_notif = json.dumps({
                    "notification": {
                        "card": {
                            "summary": "Standard Task Update",
                            "body": "A normal routine update"
                        }
                    }
                })
                out = json.loads(push_helper_mod.process_notification(raw_notif))
                assert out["notification"]["card"]["popup"] is False

            # Case 2: Outside working hours but URGENT priority -> popup should be True (bypass)
            with patch("common.is_within_active_hours", return_value=False):
                urgent_notif = json.dumps({
                    "notification": {
                        "card": {
                            "summary": "Urgent Server Issue",
                            "body": "Production server requires immediate attention",
                            "urgent": True
                        }
                    }
                })
                out = json.loads(push_helper_mod.process_notification(urgent_notif))
                assert out["notification"]["card"]["popup"] is True

            # Case 3: Inside working hours -> popup should be True
            with patch("common.is_within_active_hours", return_value=True):
                normal_notif = json.dumps({
                    "notification": {
                        "card": {
                            "summary": "Regular Task Assigned",
                            "body": "Please review during your shift"
                        }
                    }
                })
                out = json.loads(push_helper_mod.process_notification(normal_notif))
                assert out["notification"]["card"]["popup"] is True
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def test_push_helper_prepopulates_new_task():
    """
    Test Option 1: Data-bearing push pre-populates a new task into project_task_app in SQLite.
    """
    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as f:
        tmp_db_path = f.name

    try:
        conn = sqlite3.connect(tmp_db_path)
        cur = conn.cursor()
        cur.execute("CREATE TABLE users (id INTEGER PRIMARY KEY, is_default INTEGER, name TEXT)")
        cur.execute("INSERT INTO users (id, is_default, name) VALUES (1, 1, 'Default User')")
        cur.execute("""
            CREATE TABLE project_task_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                account_id INTEGER,
                project_id INTEGER,
                deadline date,
                priority TEXT,
                state INTEGER,
                description TEXT,
                last_modified datetime,
                user_id INTEGER,
                status TEXT DEFAULT '',
                has_draft INTEGER DEFAULT 0,
                odoo_record_id INTEGER,
                UNIQUE (odoo_record_id, account_id)
            )
        """)
        conn.commit()
        conn.close()

        with patch.object(push_helper_mod, "get_db_path", return_value=tmp_db_path):
            push_payload = json.dumps({
                "notification": {
                    "card": {
                        "summary": "Implement Feature X",
                        "body": "Detailed requirements for feature X",
                        "actions": ["ubtms://notification?type=Task&id=105&odoo_id=1"]
                    }
                },
                "data": {
                    "record": {
                        "model": "project.task",
                        "record_id": 105,
                        "name": "Implement Feature X",
                        "description": "Detailed requirements for feature X",
                        "project_id": [42, "Mobile App"],
                        "stage_id": [2, "In Progress"],
                        "deadline": "2026-12-01",
                        "priority": "1"
                    }
                }
            })

            push_helper_mod.process_notification(push_payload)

            conn = sqlite3.connect(tmp_db_path)
            cur = conn.cursor()
            cur.execute("SELECT name, description, project_id, state, deadline, odoo_record_id, has_draft FROM project_task_app WHERE odoo_record_id = 105")
            row = cur.fetchone()
            conn.close()

            assert row is not None
            assert row[0] == "Implement Feature X"
            assert row[1] == "Detailed requirements for feature X"
            assert row[2] == 42
            assert row[3] == 2
            assert row[4] == "2026-12-01"
            assert row[5] == 105
            assert row[6] == 0
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def test_push_helper_preserves_local_draft():
    """
    Test Decision 1 Option A: Existing record with has_draft=1 preserves user's title/desc edits.
    """
    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as f:
        tmp_db_path = f.name

    try:
        conn = sqlite3.connect(tmp_db_path)
        cur = conn.cursor()
        cur.execute("CREATE TABLE users (id INTEGER PRIMARY KEY, is_default INTEGER, name TEXT)")
        cur.execute("INSERT INTO users (id, is_default, name) VALUES (1, 1, 'Default User')")
        cur.execute("""
            CREATE TABLE project_task_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                account_id INTEGER,
                project_id INTEGER,
                deadline date,
                priority TEXT,
                state INTEGER,
                description TEXT,
                last_modified datetime,
                user_id INTEGER,
                status TEXT DEFAULT '',
                has_draft INTEGER DEFAULT 0,
                odoo_record_id INTEGER,
                UNIQUE (odoo_record_id, account_id)
            )
        """)
        # Insert task with local draft in progress
        cur.execute("""
            INSERT INTO project_task_app (
                name, account_id, project_id, deadline, priority, state, description,
                last_modified, user_id, status, has_draft, odoo_record_id
            ) VALUES ('My Draft Task Title', 1, 10, '2026-11-20', '0', 1, 'My draft notes', '2026-11-01', 1, '', 1, 200)
        """)
        conn.commit()
        conn.close()

        with patch.object(push_helper_mod, "get_db_path", return_value=tmp_db_path):
            push_payload = json.dumps({
                "notification": {
                    "card": {
                        "summary": "Remote Updated Title",
                        "body": "Remote updated description",
                        "actions": ["ubtms://notification?type=Task&id=200&odoo_id=1"]
                    }
                },
                "data": {
                    "record": {
                        "model": "project.task",
                        "record_id": 200,
                        "name": "Remote Updated Title",
                        "description": "Remote updated description",
                        "project_id": 25,
                        "stage_id": 3
                    }
                }
            })

            push_helper_mod.process_notification(push_payload)

            conn = sqlite3.connect(tmp_db_path)
            cur = conn.cursor()
            cur.execute("SELECT name, description, project_id, state, has_draft FROM project_task_app WHERE odoo_record_id = 200")
            row = cur.fetchone()
            conn.close()

            assert row is not None
            # User's draft title and description must be preserved
            assert row[0] == "My Draft Task Title"
            assert row[1] == "My draft notes"
            # Metadata like project and state can still update
            assert row[2] == 25
            assert row[3] == 3
            # has_draft must remain 1
            assert row[4] == 1
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def test_push_helper_prepopulates_task_with_relational_placeholders():
    """
    Test that task push pre-populates allocated hours and creates placeholder rows
    in project_project_app and project_task_type_app.
    """
    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as f:
        tmp_db_path = f.name

    try:
        conn = sqlite3.connect(tmp_db_path)
        cur = conn.cursor()
        cur.execute("CREATE TABLE users (id INTEGER PRIMARY KEY, is_default INTEGER, name TEXT)")
        cur.execute("INSERT INTO users (id, is_default, name) VALUES (1, 1, 'Default User')")
        cur.execute("""
            CREATE TABLE project_task_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                account_id INTEGER,
                project_id INTEGER,
                deadline date,
                initial_planned_hours FLOAT,
                priority TEXT,
                state INTEGER,
                description TEXT,
                last_modified datetime,
                user_id INTEGER,
                status TEXT DEFAULT '',
                has_draft INTEGER DEFAULT 0,
                odoo_record_id INTEGER,
                UNIQUE (odoo_record_id, account_id)
            )
        """)
        cur.execute("""
            CREATE TABLE project_project_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                account_id INTEGER,
                last_modified datetime,
                status TEXT DEFAULT '',
                has_draft INTEGER DEFAULT 0,
                odoo_record_id INTEGER,
                UNIQUE (odoo_record_id, account_id)
            )
        """)
        cur.execute("""
            CREATE TABLE project_task_type_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                account_id INTEGER,
                odoo_record_id INTEGER
            )
        """)
        conn.commit()
        conn.close()

        with patch.object(push_helper_mod, "get_db_path", return_value=tmp_db_path):
            push_payload = json.dumps({
                "notification": {
                    "card": {
                        "summary": "Assigned: Notification Test",
                        "body": "Project: 26-00018 - Test Project 2",
                        "actions": ["ubtms://notification?type=Task&id=1523&odoo_id=1"]
                    }
                },
                "data": {
                    "record": {
                        "model": "project.task",
                        "record_id": 1523,
                        "name": "Notification Test",
                        "project_id": 59,
                        "project_name": "26-00018 - Test Project 2",
                        "stage_id": 1,
                        "stage_name": "Analysis",
                        "allocated_hours": 4.5,
                        "priority": "1"
                    }
                }
            })

            push_helper_mod.process_notification(push_payload)

            conn = sqlite3.connect(tmp_db_path)
            cur = conn.cursor()
            cur.execute("SELECT name, project_id, state, initial_planned_hours FROM project_task_app WHERE odoo_record_id = 1523")
            task_row = cur.fetchone()
            assert task_row is not None
            assert task_row[0] == "Notification Test"
            assert task_row[1] == 59
            assert task_row[2] == 1
            assert task_row[3] == 4.5

            cur.execute("SELECT name, odoo_record_id FROM project_project_app WHERE odoo_record_id = 59")
            proj_row = cur.fetchone()
            assert proj_row is not None
            assert proj_row[0] == "26-00018 - Test Project 2"

            cur.execute("SELECT name, odoo_record_id FROM project_task_type_app WHERE odoo_record_id = 1")
            stage_row = cur.fetchone()
            assert stage_row is not None
            assert stage_row[0] == "Analysis"

            conn.close()
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def test_push_helper_prepopulates_project_update():
    """
    Test pre-population of project.update into project_update_app.
    """
    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as f:
        tmp_db_path = f.name

    try:
        conn = sqlite3.connect(tmp_db_path)
        cur = conn.cursor()
        cur.execute("CREATE TABLE users (id INTEGER PRIMARY KEY, is_default INTEGER, name TEXT)")
        cur.execute("INSERT INTO users (id, is_default, name) VALUES (1, 1, 'Default User')")
        cur.execute("""
            CREATE TABLE project_update_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER,
                name TEXT,
                project_status TEXT,
                progress INTEGER,
                user_id INTEGER,
                description TEXT,
                date TEXT,
                project_id INTEGER,
                odoo_record_id INTEGER,
                last_modified datetime,
                status TEXT DEFAULT '',
                has_draft INTEGER DEFAULT 0
            )
        """)
        cur.execute("""
            CREATE TABLE project_project_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                account_id INTEGER,
                last_modified datetime,
                status TEXT DEFAULT '',
                has_draft INTEGER DEFAULT 0,
                odoo_record_id INTEGER
            )
        """)
        conn.commit()
        conn.close()

        with patch.object(push_helper_mod, "get_db_path", return_value=tmp_db_path):
            push_payload = json.dumps({
                "notification": {
                    "card": {
                        "summary": "Update: CIT Operations",
                        "body": "Nov 2nd team meeting (on_track)",
                        "actions": ["ubtms://notification?type=ProjectUpdate&id=71&odoo_id=1"]
                    }
                },
                "data": {
                    "record": {
                        "model": "project.update",
                        "record_id": 71,
                        "name": "Nov 2nd team meeting",
                        "project_id": 60,
                        "project_name": "CIT Operations",
                        "project_status": "on_track",
                        "progress": 75,
                        "date": "2026-11-02",
                        "description": "Discussed roadmap and timeline"
                    }
                }
            })

            push_helper_mod.process_notification(push_payload)

            conn = sqlite3.connect(tmp_db_path)
            cur = conn.cursor()
            cur.execute("SELECT name, project_status, progress, project_id FROM project_update_app WHERE odoo_record_id = 71")
            row = cur.fetchone()
            assert row is not None
            assert row[0] == "Nov 2nd team meeting"
            assert row[1] == "on_track"
            assert row[2] == 75
            assert row[3] == 60

            cur.execute("SELECT name, odoo_record_id FROM project_project_app WHERE odoo_record_id = 60")
            proj_row = cur.fetchone()
            assert proj_row is not None
            assert proj_row[0] == "CIT Operations"

            conn.close()
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def test_push_helper_prepopulates_activity_with_full_connection_and_assignee():
    """
    Test that mail.activity push notifications pre-populate activity record
    and all relational placeholders (assignee in res_users_app, activity type in mail_activity_type_app,
    task in project_task_app, project in project_project_app).
    """
    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as f:
        tmp_db_path = f.name

    try:
        conn = sqlite3.connect(tmp_db_path)
        cur = conn.cursor()
        cur.execute("CREATE TABLE users (id INTEGER PRIMARY KEY, is_default INTEGER, name TEXT)")
        cur.execute("INSERT INTO users (id, is_default, name) VALUES (1, 1, 'Default User')")
        cur.execute("""
            CREATE TABLE mail_activity_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER,
                activity_type_id INTEGER,
                summary TEXT,
                due_date DATE,
                user_id INTEGER,
                notes TEXT,
                odoo_record_id INTEGER,
                last_modified datetime,
                link_id INTEGER,
                project_id INTEGER,
                task_id INTEGER,
                resId INTEGER,
                resModel TEXT,
                state TEXT,
                status TEXT DEFAULT '',
                has_draft INTEGER DEFAULT 0,
                UNIQUE (odoo_record_id, account_id)
            )
        """)
        cur.execute("""
            CREATE TABLE res_users_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT,
                odoo_record_id INTEGER,
                account_id INTEGER,
                last_modified datetime,
                status TEXT DEFAULT '',
                UNIQUE (odoo_record_id, account_id)
            )
        """)
        cur.execute("""
            CREATE TABLE mail_activity_type_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT,
                odoo_record_id INTEGER,
                account_id INTEGER,
                status TEXT DEFAULT '',
                UNIQUE (odoo_record_id, account_id)
            )
        """)
        cur.execute("""
            CREATE TABLE project_task_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                account_id INTEGER,
                odoo_record_id INTEGER,
                project_id INTEGER,
                parent_id INTEGER,
                last_modified datetime,
                status TEXT DEFAULT '',
                has_draft INTEGER DEFAULT 0,
                UNIQUE (odoo_record_id, account_id)
            )
        """)
        cur.execute("""
            CREATE TABLE project_project_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT,
                account_id INTEGER,
                odoo_record_id INTEGER,
                last_modified datetime,
                status TEXT DEFAULT '',
                has_draft INTEGER DEFAULT 0,
                UNIQUE (odoo_record_id, account_id)
            )
        """)
        conn.commit()
        conn.close()

        push_helper_path = os.path.join(os.path.dirname(__file__), "..", "..", "push-helper.py")
        spec = importlib.util.spec_from_file_location("push_helper", push_helper_path)
        push_helper_mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(push_helper_mod)

        with patch.object(push_helper_mod, "get_db_path", return_value=tmp_db_path):
            push_payload = json.dumps({
                "notification": {
                    "card": {
                        "summary": "Notify1",
                        "body": "Due: 2026-11-09 - Notification Test",
                        "actions": ["ubtms://notification?type=Activity&id=455&odoo_id=1"]
                    },
                    "data": {
                        "model": "mail.activity",
                        "record_id": 455,
                        "summary": "Notify1",
                        "due_date": "2026-11-09",
                        "res_id": 1523,
                        "res_model": "project.task",
                        "res_name": "Notification Test",
                        "link_id": 1523,
                        "task_id": 1523,
                        "task_name": "Notification Test",
                        "parent_id": None,
                        "project_id": 59,
                        "project_name": "26-00018 - Test Project 2 [Parent]",
                        "user_id": 177,
                        "assignee_name": "Suraj Yadav",
                        "activity_type_id": 4,
                        "activity_type_name": "To-Do",
                        "notes": "Activity description notes"
                    }
                }
            })

            push_helper_mod.process_notification(push_payload)

            conn = sqlite3.connect(tmp_db_path)
            cur = conn.cursor()
            cur.execute("SELECT summary, due_date, user_id, activity_type_id, link_id, task_id, project_id, resModel FROM mail_activity_app WHERE odoo_record_id = 455")
            row = cur.fetchone()
            assert row is not None
            assert row[0] == "Notify1"
            assert row[1] == "2026-11-09"
            assert row[2] == 177
            assert row[3] == 4
            assert row[4] == 1523
            assert row[5] == 1523
            assert row[6] == 59
            assert row[7] == "project.task"

            # Check assignee placeholder
            cur.execute("SELECT name, odoo_record_id FROM res_users_app WHERE odoo_record_id = 177")
            user_row = cur.fetchone()
            assert user_row is not None
            assert user_row[0] == "Suraj Yadav"

            # Check activity type placeholder
            cur.execute("SELECT name, odoo_record_id FROM mail_activity_type_app WHERE odoo_record_id = 4")
            type_row = cur.fetchone()
            assert type_row is not None
            assert type_row[0] == "To-Do"

            # Check task placeholder
            cur.execute("SELECT name, odoo_record_id, project_id FROM project_task_app WHERE odoo_record_id = 1523")
            task_row = cur.fetchone()
            assert task_row is not None
            assert task_row[0] == "Notification Test"
            assert task_row[2] == 59

            # Check project placeholder
            cur.execute("SELECT name, odoo_record_id FROM project_project_app WHERE odoo_record_id = 59")
            proj_row = cur.fetchone()
            assert proj_row is not None
            assert proj_row[0] == "26-00018 - Test Project 2 [Parent]"

            conn.close()
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def test_notification_payload_contains_all_required_fields_and_account_id():
    """
    Verify that incoming notifications store all rich fields in notification.payload
    and correctly associate the resolved account_id in the notification table and SQLite tables.
    """
    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as tmp_db:
        tmp_db_path = tmp_db.name

    try:
        conn = sqlite3.connect(tmp_db_path)
        cur = conn.cursor()

        # Schema with users table containing multiple accounts
        cur.execute("""
            CREATE TABLE users (
                id INTEGER PRIMARY KEY,
                name TEXT,
                link TEXT,
                database TEXT,
                username TEXT,
                is_default INTEGER DEFAULT 0
            )
        """)
        cur.execute("INSERT INTO users (id, name, link, database, username, is_default) VALUES (1, 'Local', '', '', '', 0)")
        cur.execute("INSERT INTO users (id, name, link, database, username, is_default) VALUES (2, 'Remote Company A', 'https://odoo-a.example.com', 'db_a', 'admin_a', 1)")
        cur.execute("INSERT INTO users (id, name, link, database, username, is_default) VALUES (3, 'Remote Company B', 'https://odoo-b.example.com', 'db_b', 'admin_b', 0)")

        cur.execute("""
            CREATE TABLE notification (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER,
                timestamp TEXT,
                message TEXT,
                type TEXT,
                payload TEXT,
                read_status INTEGER DEFAULT 0,
                panel_invoked INTEGER DEFAULT 0
            )
        """)
        cur.execute("""
            CREATE TABLE project_task_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT,
                account_id INTEGER,
                project_id INTEGER,
                sub_project_id INTEGER,
                parent_id INTEGER,
                start_date date,
                end_date date,
                deadline date,
                initial_planned_hours FLOAT,
                priority TEXT,
                state INTEGER,
                personal_stage INTEGER,
                description TEXT,
                last_modified datetime,
                user_id INTEGER,
                create_uid INTEGER,
                status TEXT DEFAULT '',
                has_draft INTEGER DEFAULT 0,
                odoo_record_id INTEGER
            )
        """)
        cur.execute("CREATE TABLE project_project_app (id INTEGER PRIMARY KEY, name TEXT, account_id INTEGER, odoo_record_id INTEGER, last_modified datetime, status TEXT, has_draft INTEGER)")
        cur.execute("CREATE TABLE project_task_type_app (id INTEGER PRIMARY KEY, name TEXT, account_id INTEGER, odoo_record_id INTEGER)")
        cur.execute("CREATE TABLE res_users_app (id INTEGER PRIMARY KEY, name TEXT, account_id INTEGER, odoo_record_id INTEGER, status TEXT)")
        conn.commit()
        conn.close()

        with patch.object(push_helper_mod, "get_db_path", return_value=tmp_db_path):
            push_input = {
                "notification": {
                    "card": {
                        "summary": "Assigned: Design System Overhaul",
                        "body": "Project: Core UI",
                        "popup": True
                    }
                },
                "data": {
                    "record": {
                        "model": "project.task",
                        "record_id": 8801,
                        "name": "Design System Overhaul",
                        "project_id": 44,
                        "project_name": "Core UI",
                        "parent_id": 12,
                        "stage_id": 3,
                        "stage_name": "In Progress",
                        "personal_stage": 101,
                        "user_id": 20,
                        "assignee_name": "John Doe",
                        "create_uid": 15,
                        "assigner_name": "Jane Lead",
                        "assigner_avatar": "iVBORw0KGgoAAAANSUhEUg==",
                        "deadline": "2026-11-20",
                        "start_date": "2026-11-10",
                        "end_date": "2026-11-25",
                        "allocated_hours": 16.5,
                        "priority": "2",
                        "description": "Rebuild design token architecture",
                        "odoo_url": "https://odoo-b.example.com",
                        "db": "db_b",
                        "username": "admin_b",
                        "account_user_id": 20
                    }
                }
            }

            push_helper_mod.process_notification(json.dumps(push_input))

            conn = sqlite3.connect(tmp_db_path)
            cur = conn.cursor()

            # Verify notification row
            cur.execute("SELECT account_id, type, payload FROM notification WHERE type = 'Task'")
            notif_row = cur.fetchone()
            assert notif_row is not None
            # Must match Account ID 3 (odoo-b.example.com)
            assert notif_row[0] == 3

            parsed_payload = json.loads(notif_row[2])
            assert parsed_payload["name"] == "Design System Overhaul"
            assert parsed_payload["project_name"] == "Core UI"
            assert parsed_payload["assigner_name"] == "Jane Lead"
            assert parsed_payload["assigner_avatar"] == "iVBORw0KGgoAAAANSUhEUg=="
            assert parsed_payload["stage_name"] == "In Progress"
            assert parsed_payload["deadline"] == "2026-11-20"
            assert parsed_payload["priority"] == "2"
            assert parsed_payload["account_id"] == 3
            assert parsed_payload["odoo_record_id"] == 8801

            # Verify project_task_app populated row
            cur.execute("""
                SELECT name, account_id, project_id, parent_id, state, personal_stage,
                       user_id, create_uid, deadline, start_date, end_date, initial_planned_hours,
                       priority, description, odoo_record_id
                FROM project_task_app WHERE odoo_record_id = 8801
            """)
            task_row = cur.fetchone()
            assert task_row is not None
            assert task_row[0] == "Design System Overhaul"
            assert task_row[1] == 3
            assert task_row[2] == 44
            assert task_row[3] == 12
            assert task_row[4] == 3
            assert task_row[5] == 101
            assert task_row[6] == 20
            assert task_row[7] == 15
            assert task_row[8] == "2026-11-20"
            assert task_row[9] == "2026-11-10"
            assert task_row[10] == "2026-11-25"
            assert task_row[11] == 16.5
            assert task_row[12] == "2"
            assert task_row[13] == "Rebuild design token architecture"
            assert task_row[14] == 8801

            conn.close()
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def test_push_helper_timesheet_decomposes_child_project_and_subtask():
    """
    Verify that push-helper decomposes a timesheet entry whose project and task
    point to child project and subtask into project_id, sub_project_id, task_id, sub_task_id.
    """
    import importlib.util
    import json
    import tempfile

    with tempfile.NamedTemporaryFile(suffix=".db", delete=False) as f:
        tmp_db_path = f.name

    try:
        conn = sqlite3.connect(tmp_db_path)
        cur = conn.cursor()
        cur.execute("CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT)")
        cur.execute("INSERT INTO users (id, name) VALUES (1, 'Main Account')")
        cur.execute("CREATE TABLE notification_settings (id INTEGER PRIMARY KEY, account_id INTEGER, enable_notifications INTEGER)")
        cur.execute("INSERT INTO notification_settings (account_id, enable_notifications) VALUES (1, 1)")
        cur.execute("CREATE TABLE push_notifications (id INTEGER PRIMARY KEY, account_id INTEGER, type TEXT, message TEXT, payload TEXT, is_read INTEGER, timestamp TEXT, record_id INTEGER, model TEXT)")
        cur.execute("""
            CREATE TABLE project_project_app (
                id INTEGER PRIMARY KEY,
                name TEXT,
                account_id INTEGER,
                parent_id INTEGER,
                odoo_record_id INTEGER
            )
        """)
        cur.execute("""
            CREATE TABLE project_task_app (
                id INTEGER PRIMARY KEY,
                name TEXT,
                account_id INTEGER,
                project_id INTEGER,
                sub_project_id INTEGER,
                parent_id INTEGER,
                odoo_record_id INTEGER
            )
        """)
        cur.execute("""
            CREATE TABLE account_analytic_line_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER,
                project_id INTEGER,
                sub_project_id INTEGER,
                task_id INTEGER,
                sub_task_id INTEGER,
                name TEXT,
                unit_amount FLOAT,
                last_modified datetime,
                record_date datetime,
                user_id INTEGER,
                status TEXT DEFAULT '',
                timer_type TEXT DEFAULT 'manual',
                has_draft INTEGER DEFAULT 0,
                odoo_record_id INTEGER,
                UNIQUE (odoo_record_id, account_id)
            )
        """)
        cur.execute("INSERT INTO project_project_app (id, name, account_id, parent_id, odoo_record_id) VALUES (1, 'Parent Proj', 1, NULL, 59)")
        cur.execute("INSERT INTO project_project_app (id, name, account_id, parent_id, odoo_record_id) VALUES (2, 'Sub Proj', 1, 59, 60)")

        cur.execute("INSERT INTO project_task_app (id, name, account_id, project_id, sub_project_id, parent_id, odoo_record_id) VALUES (1, 'Parent Task', 1, 60, NULL, NULL, 100)")
        cur.execute("INSERT INTO project_task_app (id, name, account_id, project_id, sub_project_id, parent_id, odoo_record_id) VALUES (2, 'Subtask', 1, 60, NULL, 100, 101)")
        conn.commit()
        conn.close()

        push_helper_path = os.path.join(os.path.dirname(__file__), "..", "..", "push-helper.py")
        spec = importlib.util.spec_from_file_location("push_helper", push_helper_path)
        push_helper_mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(push_helper_mod)

        with patch.object(push_helper_mod, "get_db_path", return_value=tmp_db_path), \
             patch("subprocess.Popen"):
            push_payload = json.dumps({
                "notification": {
                    "card": {"summary": "Timesheet Log", "body": "Logged 3.0h on Subtask", "actions": []},
                    "data": {
                        "model": "account.analytic.line",
                        "record_id": 999,
                        "name": "Design work",
                        "unit_amount": 3.0,
                        "project_id": 60,
                        "task_id": 101,
                        "user_id": 177,
                        "account_id": 1
                    }
                }
            })

            push_helper_mod.process_notification(push_payload)

            conn = sqlite3.connect(tmp_db_path)
            cur = conn.cursor()
            cur.execute("SELECT project_id, sub_project_id, task_id, sub_task_id, unit_amount, odoo_record_id FROM account_analytic_line_app WHERE odoo_record_id = 999")
            row = cur.fetchone()
            assert row is not None
            assert row[0] == 59
            assert row[1] == 60
            assert row[2] == 100
            assert row[3] == 101
            assert row[4] == 3.0
            assert row[5] == 999
            conn.close()
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def test_new_user_with_zero_initial_items_receives_subsequent_notification():
    """
    Verify that a brand new user who initially has 0 tasks/activities receives
    notifications when their first task arrives (not dropped as a false baseline).
    """
    test_token = "ubports_token_new_user_zero_items"

    reg_payload = {
        "ubports_token": test_token,
        "odoo_url": "https://odoo-new.example.com",
        "db": "db_new",
        "username": "newbie",
        "password": "secret",
        "uid": 55,
        "poll_interval": 300
    }
    reg_res = bridge_client.post("/v1/legacy/register", json=reg_payload)
    assert reg_res.status_code == 200

    with patch("xmlrpc.client.ServerProxy") as mock_xmlrpc, patch("requests.post") as mock_ubports_post:
        mock_ubports_post.return_value = MagicMock(status_code=201, text="OK")
        mock_models = MagicMock()
        mock_xmlrpc.return_value = mock_models

        # Initial poll: new user has 0 items
        mock_models.execute_kw.return_value = []
        poll_res = bridge_client.post("/v1/legacy/poll")
        assert poll_res.status_code == 200
        assert poll_res.json()["notifications_sent"] == 0

        # Second poll: first task ever is assigned to user
        def fake_exec(db, uid, pwd, model, method, args, kwargs=None):
            if model == "project.task" and method == "search_read":
                return [{
                    "id": 105,
                    "name": "First Onboarding Task",
                    "project_id": [10, "Onboarding"],
                    "stage_id": [1, "New"],
                    "user_ids": [55],
                    "date_deadline": "2026-11-15",
                    "description": "Welcome to the team",
                    "create_uid": [1, "Admin"]
                }]
            return []

        mock_models.execute_kw.side_effect = fake_exec
        poll_res2 = bridge_client.post("/v1/legacy/poll")
        assert poll_res2.status_code == 200
        assert poll_res2.json()["notifications_sent"] >= 1

        sent_payload = mock_ubports_post.call_args.kwargs["json"]
        assert sent_payload["token"] == test_token
        assert sent_payload["data"]["notification"]["card"]["summary"] == "Assigned: First Onboarding Task"


def test_multi_user_account_resolution_on_same_odoo_server():
    """
    Verify that when multiple users share the same Odoo server URL,
    incoming notifications are routed to the specific target user account.
    """
    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as tmp_db:
        tmp_db_path = tmp_db.name

    try:
        conn = sqlite3.connect(tmp_db_path)
        cur = conn.cursor()
        cur.execute("""
            CREATE TABLE users (
                id INTEGER PRIMARY KEY,
                name TEXT,
                link TEXT,
                database TEXT,
                username TEXT,
                is_default INTEGER DEFAULT 0
            )
        """)
        # Account 1: Alice on server
        cur.execute("INSERT INTO users (id, name, link, database, username, is_default) VALUES (1, 'Alice', 'https://odoo.corp.com', 'corp_db', 'alice@corp.com', 1)")
        # Account 2: Bob on same server
        cur.execute("INSERT INTO users (id, name, link, database, username, is_default) VALUES (2, 'Bob', 'https://odoo.corp.com', 'corp_db', 'bob@corp.com', 0)")

        cur.execute("""
            CREATE TABLE notification (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER,
                timestamp TEXT,
                message TEXT,
                type TEXT,
                payload TEXT,
                read_status INTEGER DEFAULT 0,
                panel_invoked INTEGER DEFAULT 0
            )
        """)
        cur.execute("CREATE TABLE project_task_app (id INTEGER PRIMARY KEY, name TEXT, account_id INTEGER, odoo_record_id INTEGER, description TEXT, status TEXT, has_draft INTEGER)")
        cur.execute("CREATE TABLE project_project_app (id INTEGER PRIMARY KEY, name TEXT, account_id INTEGER, odoo_record_id INTEGER, status TEXT, has_draft INTEGER)")
        cur.execute("CREATE TABLE project_task_type_app (id INTEGER PRIMARY KEY, name TEXT, account_id INTEGER, odoo_record_id INTEGER)")
        cur.execute("CREATE TABLE res_users_app (id INTEGER PRIMARY KEY, name TEXT, account_id INTEGER, odoo_record_id INTEGER, status TEXT)")
        conn.commit()
        conn.close()

        with patch.object(push_helper_mod, "get_db_path", return_value=tmp_db_path):
            # Incoming push for Bob
            push_input = {
                "notification": {
                    "card": {
                        "summary": "Assigned: Bob Task",
                        "body": "Project: Corp Project"
                    }
                },
                "data": {
                    "record": {
                        "model": "project.task",
                        "record_id": 9901,
                        "name": "Bob Task",
                        "odoo_url": "https://odoo.corp.com",
                        "db": "corp_db",
                        "username": "bob@corp.com",
                        "account_user_id": 44
                    }
                }
            }

            push_helper_mod.process_notification(json.dumps(push_input))

            conn = sqlite3.connect(tmp_db_path)
            cur = conn.cursor()
            cur.execute("SELECT account_id FROM notification WHERE type = 'Task'")
            row = cur.fetchone()
            assert row is not None
            # Must resolve to Bob (id=2), not Alice (id=1)
            assert row[0] == 2
            conn.close()
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def test_sync_background_registers_push_device():
    """
    Verify that background sync automatically registers push token with Odoo.
    """
    from backend.sync import sync_background
    import time

    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as tmp_db:
        tmp_db_path = tmp_db.name

    try:
        conn = sqlite3.connect(tmp_db_path)
        cur = conn.cursor()
        cur.execute("""
            CREATE TABLE users (
                id INTEGER PRIMARY KEY,
                name TEXT,
                link TEXT,
                database TEXT,
                username TEXT,
                api_key TEXT,
                sync_interval_minutes INTEGER DEFAULT 15,
                sync_direction TEXT DEFAULT 'both',
                autosync_enabled INTEGER DEFAULT 1,
                last_synced_at TEXT
            )
        """)
        cur.execute("INSERT INTO users (id, name, link, database, username, api_key) VALUES (1, 'Main', 'https://odoo.example.com', 'db1', 'user1', 'key1')")
        cur.execute("""
            CREATE TABLE app_settings (
                key TEXT PRIMARY KEY,
                value TEXT
            )
        """)
        cur.execute("INSERT INTO app_settings (key, value) VALUES ('push_token', 'test_token_12345')")
        cur.execute("INSERT INTO app_settings (key, value) VALUES ('push_bridge_url', 'https://bridge.test')")
        conn.commit()
        conn.close()

        sync_mod = sys.modules["backend.sync"]
        with patch.object(OdooClient, "_login", return_value=1), \
             patch.object(OdooClient, "_get_model_proxy"), \
             patch.object(OdooClient, "register_push_device", return_value={"mode": "legacy_bridge", "success": True}) as mock_reg, \
             patch.object(sync_mod, "sync_all_from_odoo"), \
             patch.object(sync_mod, "sync_all_to_odoo"):

            sync_background(tmp_db_path, 1)
            # Give background thread time to execute
            time.sleep(0.3)

            assert mock_reg.called
            assert mock_reg.call_args.args[0] == "test_token_12345"
            assert get_push_mode(tmp_db_path, 1) == "legacy_bridge"
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def test_save_push_token_with_many_and_broken_accounts():
    """
    Verify that when a device has many accounts (e.g. 10 accounts) and some
    accounts are broken/unreachable, push registration proceeds for all working accounts.
    """
    from backend.sync import save_push_token

    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as tmp_db:
        tmp_db_path = tmp_db.name

    try:
        conn = sqlite3.connect(tmp_db_path)
        cur = conn.cursor()
        cur.execute("""
            CREATE TABLE users (
                id INTEGER PRIMARY KEY,
                name TEXT,
                link TEXT,
                database TEXT,
                username TEXT,
                api_key TEXT,
                sync_interval_minutes INTEGER DEFAULT 15,
                sync_direction TEXT DEFAULT 'both',
                autosync_enabled INTEGER DEFAULT 1,
                last_synced_at TEXT
            )
        """)
        # Account 1: Local
        cur.execute("INSERT INTO users (id, name, link, database, username, api_key) VALUES (1, 'Local', '', '', '', '')")
        # Accounts 2-5: Working remote accounts
        for i in range(2, 6):
            cur.execute("INSERT INTO users (id, name, link, database, username, api_key) VALUES (?, ?, ?, ?, ?, ?)",
                        (i, f"Working {i}", f"https://odoo{i}.example.com", f"db{i}", f"user{i}", f"pass{i}"))
        # Accounts 6-8: Broken accounts (auth fail / server down)
        for i in range(6, 9):
            cur.execute("INSERT INTO users (id, name, link, database, username, api_key) VALUES (?, ?, ?, ?, ?, ?)",
                        (i, f"Broken {i}", f"https://broken{i}.example.com", f"db{i}", f"user{i}", f"wrongpass{i}"))
        # Accounts 9-10: More working accounts
        for i in range(9, 11):
            cur.execute("INSERT INTO users (id, name, link, database, username, api_key) VALUES (?, ?, ?, ?, ?, ?)",
                        (i, f"Working {i}", f"https://odoo{i}.example.com", f"db{i}", f"user{i}", f"pass{i}"))

        cur.execute("""
            CREATE TABLE app_settings (
                key TEXT PRIMARY KEY,
                value TEXT
            )
        """)
        conn.commit()
        conn.close()

        def fake_client_init(self, url, db, username, password):
            self.url = url
            self.db = db
            self.username = username
            self.password = password
            if "broken" in url:
                raise ConnectionError("Host unreachable or authentication failed")
            self.uid = 1
            self.models = MagicMock()

        with patch.object(OdooClient, "__init__", fake_client_init), \
             patch.object(OdooClient, "register_push_device", return_value={"mode": "native", "success": True}) as mock_reg:

            success = save_push_token(tmp_db_path, "token_10_accounts_test")
            assert success is True

            # Accounts 2, 3, 4, 5, 9, 10 must be registered successfully (6 working remote accounts)
            assert mock_reg.call_count == 6

            # Check push mode persisted for working accounts
            for working_id in [2, 3, 4, 5, 9, 10]:
                assert get_push_mode(tmp_db_path, working_id) == "native"
            # Broken accounts should have no push mode or 'none'
            for broken_id in [6, 7, 8]:
                assert get_push_mode(tmp_db_path, broken_id) == "none"
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def test_cleanup_legacy_daemon_removes_stale_files():
    """
    Verify cleanup_legacy_daemon safely removes old daemon files and handles missing ones.
    """
    from backend.sync import cleanup_legacy_daemon

    with tempfile.TemporaryDirectory() as tmp_home:
        # Create dummy legacy daemon files in fake home
        pid_file = os.path.join(tmp_home, ".daemon.pid")
        with open(pid_file, "w") as f:
            f.write("12345")

        heartbeat = os.path.join(tmp_home, ".daemon_heartbeat")
        with open(heartbeat, "w") as f:
            f.write("heartbeat")

        with patch("os.path.expanduser", return_value=tmp_home), \
             patch("subprocess.run") as mock_subproc:

            cleanup_legacy_daemon()

            assert not os.path.exists(pid_file)
            assert not os.path.exists(heartbeat)
            assert mock_subproc.called


def test_odoo18_registers_poller_and_delivers_project_updates():
    """
    Verify that an Odoo 17/18 account registers both WebPush and bridge polling,
    ensuring that project updates are polled and dispatched as ProjectUpdate.
    """
    test_token = "ubports_token_odoo18_updates"

    # Register legacy subscription on bridge for this user
    reg_payload = {
        "ubports_token": test_token,
        "odoo_url": "https://cit-services.in",
        "db": "main",
        "username": "sreehari.r@cit-services.eu",
        "password": "key",
        "uid": 241,
        "poll_interval": 300
    }
    bridge_client.post("/v1/legacy/register", json=reg_payload)

    with patch("xmlrpc.client.ServerProxy") as mock_xmlrpc, patch("requests.post") as mock_ubports_post:
        mock_ubports_post.return_value = MagicMock(status_code=201, text="OK")
        mock_models = MagicMock()
        mock_xmlrpc.return_value = mock_models

        # Initial baseline poll
        mock_models.execute_kw.return_value = []
        bridge_client.post("/v1/legacy/poll")

        # Second poll: New project.update arrives (e.g. ID 83)
        def fake_exec(db, uid, pwd, model, method, args, kwargs=None):
            if model == "project.update" and method == "search_read":
                return [{
                    "id": 83,
                    "name": "project notify 8",
                    "status": "on_track",
                    "progress": 50,
                    "project_id": [59, "26-00018 - Test Project 2"],
                    "user_id": [248, "Parvathy Nair"],
                    "date": "2026-11-10",
                    "description": "Weekly progress on sprint goals",
                    "create_uid": [248, "Parvathy Nair"]
                }]
            return []

        mock_models.execute_kw.side_effect = fake_exec
        poll_res = bridge_client.post("/v1/legacy/poll")
        assert poll_res.status_code == 200
        assert poll_res.json()["notifications_sent"] >= 1

        sent_payload = mock_ubports_post.call_args.kwargs["json"]
        assert sent_payload["token"] == test_token
        card = sent_payload["data"]["notification"]["card"]
        assert "Update: 26-00018 - Test Project 2" in card["summary"]
        assert "project notify 8" in card["body"]
        assert "ubtms://notification?type=ProjectUpdate&id=83&odoo_id=1" in card["actions"]
        assert sent_payload["data"]["record"]["model"] == "project.update"
        assert sent_payload["data"]["record"]["record_id"] == 83


def test_privacy_activity_recipient_isolation():
    """
    Verify that an activity assigned to User B is NEVER sent to User A,
    even if User A created it or is assigned to the underlying task.
    """
    token_a = "ubports_token_user_a_privacy"
    token_b = "ubports_token_user_b_privacy"

    # Register User A (UID 177) and User B (UID 248)
    bridge_client.post("/v1/legacy/register", json={
        "ubports_token": token_a,
        "odoo_url": "https://odoo.corp.com",
        "db": "main",
        "username": "suraj",
        "password": "key",
        "uid": 177,
        "poll_interval": 300
    })
    bridge_client.post("/v1/legacy/register", json={
        "ubports_token": token_b,
        "odoo_url": "https://odoo.corp.com",
        "db": "main",
        "username": "parvathy",
        "password": "key",
        "uid": 248,
        "poll_interval": 300
    })

    with patch("xmlrpc.client.ServerProxy") as mock_xmlrpc, patch("requests.post") as mock_ubports_post:
        mock_ubports_post.return_value = MagicMock(status_code=201, text="OK")
        mock_models = MagicMock()
        mock_xmlrpc.return_value = mock_models

        # Initial poll to establish baseline watermarks
        mock_models.execute_kw.return_value = []
        bridge_client.post("/v1/legacy/poll")

        # New activity 474 created: assigned to User B (248), created by User A (177)
        def fake_exec(db, uid, pwd, model, method, args, kwargs=None):
            if model == "mail.activity" and method == "search_read":
                # Only return if the domain query targets user 248
                dom = args[0] if args else []
                for term in dom:
                    if isinstance(term, (list, tuple)) and term[0] == "user_id":
                        if term[2] == 248:
                            return [{
                                "id": 474,
                                "summary": "Test activity for Paru - 01",
                                "date_deadline": "2026-11-15",
                                "res_name": "Task 1547",
                                "res_model": "project.task",
                                "res_id": 1547,
                                "user_id": [248, "Parvathy Nair"],
                                "create_uid": [177, "Suraj Yadav"],
                                "activity_type_id": [1, "To Do"]
                            }]
            return []

        mock_models.execute_kw.side_effect = fake_exec
        poll_res = bridge_client.post("/v1/legacy/poll")
        assert poll_res.status_code == 200

        # Check all calls to push server
        sent_tokens = [call.kwargs["json"]["token"] for call in mock_ubports_post.call_args_list]
        # User B must receive it
        assert token_b in sent_tokens
        # User A must NOT receive it
        assert token_a not in sent_tokens


def test_privacy_task_recipient_isolation():
    """
    Verify that a task assigned solely to User B is NEVER dispatched to User A.
    """
    token_a = "ubports_token_task_iso_a"
    token_b = "ubports_token_task_iso_b"

    bridge_client.post("/v1/legacy/register", json={
        "ubports_token": token_a,
        "odoo_url": "https://odoo.corp.com",
        "db": "main",
        "username": "suraj",
        "password": "key",
        "uid": 177,
        "poll_interval": 300
    })
    bridge_client.post("/v1/legacy/register", json={
        "ubports_token": token_b,
        "odoo_url": "https://odoo.corp.com",
        "db": "main",
        "username": "parvathy",
        "password": "key",
        "uid": 248,
        "poll_interval": 300
    })

    with patch("xmlrpc.client.ServerProxy") as mock_xmlrpc, patch("requests.post") as mock_ubports_post:
        mock_ubports_post.return_value = MagicMock(status_code=201, text="OK")
        mock_models = MagicMock()
        mock_xmlrpc.return_value = mock_models

        # Baseline
        mock_models.execute_kw.return_value = []
        bridge_client.post("/v1/legacy/poll")

        # New task 1549 arrives: assigned to User B (248) only
        def fake_exec(db, uid, pwd, model, method, args, kwargs=None):
            if model == "project.task" and method == "search_read":
                dom = args[0] if args else []
                # If queried for uid 248
                for term in dom:
                    if isinstance(term, (list, tuple)) and term[0] in ("user_ids", "user_id"):
                        u_target = term[2] if isinstance(term[2], int) else (term[2][0] if isinstance(term[2], list) else None)
                        if u_target == 248:
                            return [{
                                "id": 1549,
                                "name": "New Task for Paru - 01",
                                "project_id": [10, "Core"],
                                "stage_id": [1, "New"],
                                "user_ids": [248],
                                "date_deadline": "2026-11-20",
                                "create_uid": [177, "Suraj Yadav"]
                            }]
            return []

        mock_models.execute_kw.side_effect = fake_exec
        poll_res = bridge_client.post("/v1/legacy/poll")
        assert poll_res.status_code == 200

        sent_tokens = [call.kwargs["json"]["token"] for call in mock_ubports_post.call_args_list]
        assert token_b in sent_tokens
        assert token_a not in sent_tokens


def test_privacy_project_update_recipient_isolation():
    """
    Verify that a project update is only dispatched to users who follow or manage that project.
    """
    token_mgr = "ubports_token_proj_mgr"
    token_stranger = "ubports_token_proj_stranger"

    bridge_client.post("/v1/legacy/register", json={
        "ubports_token": token_mgr,
        "odoo_url": "https://odoo.corp.com",
        "db": "main",
        "username": "manager",
        "password": "key",
        "uid": 100,
        "poll_interval": 300
    })
    bridge_client.post("/v1/legacy/register", json={
        "ubports_token": token_stranger,
        "odoo_url": "https://odoo.corp.com",
        "db": "main",
        "username": "stranger",
        "password": "key",
        "uid": 200,
        "poll_interval": 300
    })

    with patch("xmlrpc.client.ServerProxy") as mock_xmlrpc, patch("requests.post") as mock_ubports_post:
        mock_ubports_post.return_value = MagicMock(status_code=201, text="OK")
        mock_models = MagicMock()
        mock_xmlrpc.return_value = mock_models

        # Baseline
        mock_models.execute_kw.return_value = []
        bridge_client.post("/v1/legacy/poll")

        # Project update for Project 88 (authored by Lead UID 50, manager is UID 100)
        def fake_exec(db, uid, pwd, model, method, args, kwargs=None):
            if model == "res.users" and method == "read":
                return [{"partner_id": [uid + 10, f"User {uid}"], "name": f"User {uid}"}]
            if model == "project.update" and method == "search_read":
                dom = args[0] if args else []
                # Check if this subscriber matches project 88
                is_mgr = any(isinstance(t, (list, tuple)) and t[0] == "project_id.user_id" and t[2] == 100 for t in dom)
                if is_mgr:
                    return [{
                        "id": 90,
                        "name": "Sprint 3 Done",
                        "status": "on_track",
                        "progress": 80,
                        "project_id": [88, "Secret Project"],
                        "user_id": [50, "Lead Developer"],
                        "date": "2026-11-10",
                        "create_uid": [50, "Lead Developer"]
                    }]
            return []

        mock_models.execute_kw.side_effect = fake_exec
        poll_res = bridge_client.post("/v1/legacy/poll")
        assert poll_res.status_code == 200

        sent_tokens = [call.kwargs["json"]["token"] for call in mock_ubports_post.call_args_list]
        assert token_mgr in sent_tokens
        assert token_stranger not in sent_tokens


def test_privacy_project_update_self_notification_suppressed():
    """
    Verify that an author/creator does not receive a push notification for their own project update.
    """
    token_author = "ubports_token_author_mgr"

    bridge_client.post("/v1/legacy/register", json={
        "ubports_token": token_author,
        "odoo_url": "https://odoo.corp.com",
        "db": "main",
        "username": "author_user",
        "password": "key",
        "uid": 100,
        "poll_interval": 300
    })

    with patch("xmlrpc.client.ServerProxy") as mock_xmlrpc, patch("requests.post") as mock_ubports_post:
        mock_ubports_post.return_value = MagicMock(status_code=201, text="OK")
        mock_models = MagicMock()
        mock_xmlrpc.return_value = mock_models

        # Baseline
        mock_models.execute_kw.return_value = []
        bridge_client.post("/v1/legacy/poll")

        # Project update authored by UID 100
        def fake_exec(db, uid, pwd, model, method, args, kwargs=None):
            if model == "res.users" and method == "read":
                return [{"partner_id": [110, "Author"], "name": "Author"}]
            if model == "project.update" and method == "search_read":
                return [{
                    "id": 95,
                    "name": "Self update",
                    "status": "on_track",
                    "progress": 50,
                    "project_id": [88, "My Project"],
                    "user_id": [100, "Author"],
                    "date": "2026-11-11",
                    "create_uid": [100, "Author"]
                }]
            return []

        mock_models.execute_kw.side_effect = fake_exec
        poll_res = bridge_client.post("/v1/legacy/poll")
        assert poll_res.status_code == 200

        # Verify no notification was sent to the author
        sent_tokens = [call.kwargs["json"]["token"] for call in mock_ubports_post.call_args_list]
        assert token_author not in sent_tokens


def test_push_helper_silently_prepopulates_self_update():
    """
    Verify that push-helper silently pre-populates a self-authored project update
    without displaying a banner or storing an unread notification.
    """
    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as f:
        tmp_db_path = f.name

    try:
        conn = sqlite3.connect(tmp_db_path)
        cur = conn.cursor()
        cur.execute("CREATE TABLE users (id INTEGER PRIMARY KEY, is_default INTEGER, name TEXT)")
        cur.execute("INSERT INTO users (id, is_default, name) VALUES (1, 1, 'Default User')")
        cur.execute("""
            CREATE TABLE res_users_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER,
                odoo_record_id INTEGER,
                name TEXT,
                active INTEGER DEFAULT 1
            )
        """)
        cur.execute("INSERT INTO res_users_app (account_id, odoo_record_id, name, active) VALUES (1, 100, 'Author', 1)")
        cur.execute("""
            CREATE TABLE project_update_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER,
                name TEXT,
                project_status TEXT,
                progress INTEGER,
                user_id INTEGER,
                description TEXT,
                date TEXT,
                project_id INTEGER,
                odoo_record_id INTEGER,
                last_modified datetime,
                status TEXT DEFAULT '',
                has_draft INTEGER DEFAULT 0
            )
        """)
        cur.execute("""
            CREATE TABLE notification (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER,
                timestamp TEXT,
                message TEXT,
                type TEXT,
                payload TEXT,
                read_status INTEGER DEFAULT 0,
                panel_invoked INTEGER DEFAULT 0
            )
        """)
        conn.commit()
        conn.close()

        with patch.object(push_helper_mod, "get_db_path", return_value=tmp_db_path), \
             patch.object(push_helper_mod, "should_popup_notification", return_value=True), \
             patch.object(push_helper_mod, "check_client_burst_flood", return_value=(False, False)):
            raw_input = json.dumps({
                "notification": {
                    "card": {
                        "summary": "Update: My Project",
                        "body": "Self update (on_track)",
                        "popup": True,
                        "persist": True
                    }
                },
                "data": {
                    "record": {
                        "model": "project.update",
                        "record_id": 99,
                        "name": "Self update",
                        "project_id": 88,
                        "project_status": "on_track",
                        "progress": 70,
                        "user_id": 100,
                        "create_uid": 100,
                        "account_user_id": 100,
                        "account_id": 1
                    }
                }
            })

            out = json.loads(push_helper_mod.process_notification(raw_input))
            card = out["notification"]["card"]
            assert card["popup"] is False
            assert card["persist"] is False
            assert "sound" not in out["notification"]
            assert "vibrate" not in out["notification"]

            # Confirm no unread notification was stored
            conn = sqlite3.connect(tmp_db_path)
            cur = conn.cursor()
            cur.execute("SELECT COUNT(*) FROM notification")
            assert cur.fetchone()[0] == 0

            # Confirm record was pre-populated into SQLite
            cur.execute("SELECT name, progress, odoo_record_id FROM project_update_app WHERE odoo_record_id = 99")
            row = cur.fetchone()
            assert row is not None
            assert row[0] == "Self update"
            assert row[1] == 70
            conn.close()
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def test_unregister_account_push_flow():
    """
    Verify that unregister_account_push sends unregister request to bridge and updates settings.
    """
    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as tmp_db:
        tmp_db_path = tmp_db.name

    try:
        set_setting(tmp_db_path, "push_token", "test_device_token_unreg")
        set_setting(tmp_db_path, "push_mode_1", "legacy_bridge")
        set_setting(tmp_db_path, "push_bridge_url", "https://bridge.local")

        acc_data = {
            "id": 1,
            "link": "https://odoo.corp.com",
            "database": "corp_db",
            "username": "user",
            "api_key": "pass"
        }

        with patch.object(OdooClient, "_login", return_value=55), \
             patch("urllib.request.urlopen") as mock_urlopen:
            mock_resp = MagicMock()
            mock_resp.status = 200
            mock_urlopen.return_value.__enter__.return_value = mock_resp

            result = unregister_account_push(tmp_db_path, 1, acc_data)
            assert result is True
            assert get_push_mode(tmp_db_path, 1) == "none"

            # Verify URL and unregister payload sent to bridge
            req = mock_urlopen.call_args[0][0]
            assert req.full_url == "https://bridge.local/v1/legacy/unregister"
            sent_data = json.loads(req.data.decode("utf-8"))
            assert sent_data["ubports_token"] == "test_device_token_unreg"
            assert sent_data["uid"] == 55
            assert sent_data["db"] == "corp_db"
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def _load_addon_model(module_rel_path, module_name):
    """
    Helper to load an Odoo addon model file with lightweight mocked odoo framework.
    """
    import types
    if "odoo" not in sys.modules:
        odoo = types.ModuleType("odoo")
        api = types.ModuleType("odoo.api")
        models = types.ModuleType("odoo.models")

        class FakeModel:
            def __init__(self, **kwargs):
                for k, v in kwargs.items():
                    setattr(self, k, v)

            def write(self, vals):
                return True

            def __iter__(self):
                return iter([self])

        models.Model = FakeModel
        api.model_create_multi = lambda f: f
        odoo.api = api
        odoo.models = models
        sys.modules["odoo"] = odoo
        sys.modules["odoo.api"] = api
        sys.modules["odoo.models"] = models

    addon_file = Path(__file__).resolve().parents[2] / module_rel_path
    spec = importlib.util.spec_from_file_location(module_name, str(addon_file))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def test_addon_activity_payload_validity_and_write_hook():
    """
    Verify addon mail.activity push payload validity:
    - expire_on is ISO 8601 UTC timestamp +24h
    - record dictionary is populated with model, record_id, summary, deadline, and res_model/res_id
    - notification card and data contain sound and vibrate properties
    - write hook dispatches push notifications on user_id change
    """
    from datetime import datetime, timezone
    mod_act = _load_addon_model("odoo-addon/ubtms_push/models/mail_activity.py", "test_mail_activity")

    user = MagicMock()
    user.id = 42
    user.ubports_push_token = "token_activity_user_42"

    act = mod_act.MailActivity()
    act.id = 88
    act.summary = "Review timesheet log"
    act.date_deadline = "2026-11-26"
    act.res_name = "Task 101"
    act.res_model = "project.task"
    act.res_id = 101
    act.user_id = user
    act.activity_type_id = MagicMock()
    act.activity_type_id.name = "Review"

    with patch("requests.post") as mock_post:
        mock_post.return_value = MagicMock(status_code=200)

        # Trigger write with user_id change
        act.write({"user_id": 42})
        assert mock_post.called

        payload = mock_post.call_args.kwargs["json"]
        headers = mock_post.call_args.kwargs["headers"]
        assert headers.get("Content-Type") == "application/json"

        # 1. Check expire_on format and expiration horizon (~24 hours)
        assert "expire_on" in payload
        expire_dt = datetime.strptime(payload["expire_on"], "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
        now_dt = datetime.now(timezone.utc)
        diff_hours = (expire_dt - now_dt).total_seconds() / 3600.0
        assert 23.5 <= diff_hours <= 24.5

        # 2. Check record dictionary
        record = payload["data"]["record"]
        assert record["model"] == "mail.activity"
        assert record["record_id"] == 88
        assert record["summary"] == "Review timesheet log"
        assert record["deadline"] == "2026-11-26"
        assert record["res_name"] == "Task 101"
        assert record["res_model"] == "project.task"
        assert record["res_id"] == 101
        assert record["user_id"] == 42

        # 3. Check notification card and sound/vibrate
        card = payload["data"]["notification"]["card"]
        assert card["record"] == record
        assert card["sound"] == "sounds/lomiri/notifications/Positive.ogg"
        assert card["vibrate"]["pattern"] == [200, 100, 200]
        assert payload["data"]["notification"]["sound"] == "sounds/lomiri/notifications/Positive.ogg"
        assert payload["data"]["notification"]["vibrate"]["pattern"] == [200, 100, 200]
        assert "ubtms://notification?type=Activity&id=88&odoo_id=1" in card["actions"]

    # Write without user_id should not dispatch push
    with patch("requests.post") as mock_post_noop:
        act.write({"summary": "Updated summary only"})
        assert not mock_post_noop.called


def test_addon_task_payload_validity_and_write_hook():
    """
    Verify addon project.task push payload validity:
    - expire_on is ISO 8601 UTC timestamp +24h
    - record dictionary contains model, record_id, project details, and stage
    - sound and vibrate are included
    - write hook dispatches push notifications on user_ids change
    """
    from datetime import datetime, timezone
    mod_task = _load_addon_model("odoo-addon/ubtms_push/models/project_task.py", "test_project_task")

    user = MagicMock()
    user.id = 55
    user.ubports_push_token = "token_task_user_55"

    project = MagicMock()
    project.id = 12
    project.name = "Mobile Integration"

    stage = MagicMock()
    stage.id = 3
    stage.name = "In Progress"

    task = mod_task.ProjectTask()
    task.id = 301
    task.name = "Confined push e2e test"
    task.description = "Implement automated verification tests"
    task.project_id = project
    task.stage_id = stage
    task.date_deadline = "2026-11-30"
    task.priority = "1"
    task.user_ids = [user]

    with patch("requests.post") as mock_post:
        mock_post.return_value = MagicMock(status_code=200)

        task.write({"user_ids": [(6, 0, [55])]})
        assert mock_post.called

        payload = mock_post.call_args.kwargs["json"]
        assert payload["token"] == "token_task_user_55"

        # Check expire_on
        assert "expire_on" in payload
        expire_dt = datetime.strptime(payload["expire_on"], "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
        now_dt = datetime.now(timezone.utc)
        diff_hours = (expire_dt - now_dt).total_seconds() / 3600.0
        assert 23.5 <= diff_hours <= 24.5

        # Check record dictionary
        record = payload["data"]["record"]
        assert record["model"] == "project.task"
        assert record["record_id"] == 301
        assert record["name"] == "Confined push e2e test"
        assert record["project_id"] == 12
        assert record["project_name"] == "Mobile Integration"
        assert record["stage_id"] == 3
        assert record["stage_name"] == "In Progress"
        assert record["deadline"] == "2026-11-30"
        assert record["priority"] == "1"

        # Check sound and vibrate
        card = payload["data"]["notification"]["card"]
        assert card["sound"] == "sounds/lomiri/notifications/Positive.ogg"
        assert card["vibrate"]["pattern"] == [200, 100, 200]
        assert payload["data"]["notification"]["sound"] == "sounds/lomiri/notifications/Positive.ogg"
        assert payload["data"]["notification"]["vibrate"]["pattern"] == [200, 100, 200]


def test_addon_project_update_follower_delivery_and_payload_validity():
    """
    Verify addon project.update push notifications:
    - dispatches to project manager and project followers
    - excludes the update author (user_id / create_uid / env.uid)
    - deduplicates recipient tokens
    - includes expire_on, record dictionary, and sound/vibrate in payload
    """
    from datetime import datetime, timezone
    mod_update = _load_addon_model("odoo-addon/ubtms_push/models/project_update.py", "test_project_update")

    manager_user = MagicMock(id=10, ubports_push_token="token_proj_mgr_10")
    follower_user_1 = MagicMock(id=20, ubports_push_token="token_follower_20")
    follower_user_2 = MagicMock(id=30, ubports_push_token="token_follower_30")
    author_user = MagicMock(id=40, ubports_push_token="token_author_40")

    partner_follower_1 = MagicMock(id=201, user_ids=[follower_user_1])
    partner_follower_2 = MagicMock(id=202, user_ids=[])

    project = MagicMock()
    project.id = 70
    project.name = "Platform Services"
    project.user_id = manager_user
    project.message_partner_ids = [partner_follower_1, partner_follower_2]

    update = mod_update.ProjectUpdate()
    update.id = 501
    update.name = "Weekly Status: Phase 2 Kickoff"
    update.status = "on_track"
    update.progress = 60
    update.description = "Phase 2 scope confirmed with team"
    update.date = "2026-11-24"
    update.project_id = project
    update.user_id = author_user
    update.create_uid = author_user

    pu_model = mod_update.ProjectUpdate()
    pu_model.env = MagicMock()
    pu_model.env.uid = author_user.id
    # Mock searching res.users for partner_follower_2
    users_proxy = MagicMock()
    users_proxy.search.return_value = [follower_user_2]
    pu_model.env.__getitem__.return_value = users_proxy

    # 1. Test recipient resolution
    target_users = pu_model._get_target_users(update)
    target_ids = {u.id for u in target_users}
    assert 10 in target_ids  # manager included
    assert 20 in target_ids  # follower 1 included
    assert 30 in target_ids  # follower 2 included
    assert 40 not in target_ids  # author excluded

    # 2. Test push dispatch and payload structure
    with patch("requests.post") as mock_post:
        mock_post.return_value = MagicMock(status_code=200)

        pu_model._send_project_update_push(update)
        assert mock_post.call_count == 3

        sent_tokens = {call.kwargs["json"]["token"] for call in mock_post.call_args_list}
        assert "token_proj_mgr_10" in sent_tokens
        assert "token_follower_20" in sent_tokens
        assert "token_follower_30" in sent_tokens
        assert "token_author_40" not in sent_tokens

        sample_payload = mock_post.call_args_list[0].kwargs["json"]
        assert "expire_on" in sample_payload
        expire_dt = datetime.strptime(sample_payload["expire_on"], "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
        now_dt = datetime.now(timezone.utc)
        diff_hours = (expire_dt - now_dt).total_seconds() / 3600.0
        assert 23.5 <= diff_hours <= 24.5

        rec = sample_payload["data"]["record"]
        assert rec["model"] == "project.update"
        assert rec["record_id"] == 501
        assert rec["project_status"] == "on_track"
        assert rec["progress"] == 60
        assert rec["project_id"] == 70
        assert rec["project_name"] == "Platform Services"

        card = sample_payload["data"]["notification"]["card"]
        assert card["sound"] == "sounds/lomiri/notifications/Positive.ogg"
        assert card["vibrate"]["pattern"] == [200, 100, 200]
        assert sample_payload["data"]["notification"]["sound"] == "sounds/lomiri/notifications/Positive.ogg"
        assert sample_payload["data"]["notification"]["vibrate"]["pattern"] == [200, 100, 200]


def test_bridge_project_update_follower_notification_delivery():
    """
    Verify legacy bridge polling delivers project.update notifications to project followers,
    while isolating non-followers and suppressing notifications for the update author.
    """
    token_mgr = "ubports_token_bridge_mgr_100"
    token_follower = "ubports_token_bridge_follower_150"
    token_stranger = "ubports_token_bridge_stranger_200"

    bridge_client.post("/v1/legacy/register", json={
        "ubports_token": token_mgr,
        "odoo_url": "https://odoo.corp.com",
        "db": "main",
        "username": "manager",
        "password": "key",
        "uid": 100,
        "poll_interval": 300
    })
    bridge_client.post("/v1/legacy/register", json={
        "ubports_token": token_follower,
        "odoo_url": "https://odoo.corp.com",
        "db": "main",
        "username": "follower",
        "password": "key",
        "uid": 150,
        "poll_interval": 300
    })
    bridge_client.post("/v1/legacy/register", json={
        "ubports_token": token_stranger,
        "odoo_url": "https://odoo.corp.com",
        "db": "main",
        "username": "stranger",
        "password": "key",
        "uid": 200,
        "poll_interval": 300
    })

    with patch("xmlrpc.client.ServerProxy") as mock_xmlrpc, patch("requests.post") as mock_ubports_post:
        mock_ubports_post.return_value = MagicMock(status_code=201, text="OK")
        mock_models = MagicMock()
        mock_xmlrpc.return_value = mock_models

        # Baseline poll to set initial watermarks
        mock_models.execute_kw.return_value = []
        bridge_client.post("/v1/legacy/poll")

        # Project 92: Manager is UID 100, follower partner is 1500 (UID 150)
        # Update is authored by UID 60 (different author)
        def fake_exec(db, uid, pwd, model, method, args, kwargs=None):
            if model == "res.users" and method == "read":
                return [{"partner_id": [uid * 10, f"User {uid}"], "name": f"User {uid}"}]
            if model == "project.project" and method == "search":
                if uid in (100, 150):
                    return [92]
                return []
            if model == "project.update" and method == "search_read":
                if uid in (100, 150):
                    return [{
                        "id": 180,
                        "name": "Mid-sprint Sync",
                        "status": "on_track",
                        "progress": 55,
                        "project_id": [92, "Core Framework"],
                        "user_id": [60, "Tech Lead"],
                        "date": "2026-11-24",
                        "create_uid": [60, "Tech Lead"],
                        "message_partner_ids": [1500]
                    }]
                return []
            return []

        mock_models.execute_kw.side_effect = fake_exec
        poll_res = bridge_client.post("/v1/legacy/poll")
        assert poll_res.status_code == 200

        sent_tokens = [call.kwargs["json"]["token"] for call in mock_ubports_post.call_args_list]
        assert token_mgr in sent_tokens
        assert token_follower in sent_tokens
        assert token_stranger not in sent_tokens


def test_push_helper_non_self_update_not_wrongly_suppressed():
    """
    Verify push-helper.py resolves logged-in user correctly from users and res_users_app
    rather than blindly picking the first row in res_users_app (UID 1).
    When UID 1 creates an update for an account logged in as UID 200, the notification
    must NOT be treated as a self-action, so popup, persist, and sound/vibrate are preserved,
    and an unread notification record is inserted.
    """
    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as f:
        tmp_db_path = f.name

    try:
        conn = sqlite3.connect(tmp_db_path)
        cur = conn.cursor()
        cur.execute("CREATE TABLE users (id INTEGER PRIMARY KEY, is_default INTEGER, username TEXT, name TEXT)")
        cur.execute("INSERT INTO users (id, is_default, username, name) VALUES (1, 1, 'logged_in_member', 'Logged In Member')")
        cur.execute("""
            CREATE TABLE res_users_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER,
                odoo_record_id INTEGER,
                name TEXT,
                login TEXT,
                active INTEGER DEFAULT 1
            )
        """)
        # Row 1 is Administrator (UID 1)
        cur.execute("INSERT INTO res_users_app (account_id, odoo_record_id, name, login, active) VALUES (1, 1, 'Admin User', 'admin', 1)")
        # Row 2 is the actual logged-in user (UID 200)
        cur.execute("INSERT INTO res_users_app (account_id, odoo_record_id, name, login, active) VALUES (1, 200, 'Logged In Member', 'logged_in_member', 1)")
        cur.execute("""
            CREATE TABLE project_update_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER,
                name TEXT,
                project_status TEXT,
                progress INTEGER,
                user_id INTEGER,
                description TEXT,
                date TEXT,
                project_id INTEGER,
                odoo_record_id INTEGER,
                last_modified datetime,
                status TEXT DEFAULT '',
                has_draft INTEGER DEFAULT 0
            )
        """)
        cur.execute("""
            CREATE TABLE notification (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER,
                timestamp TEXT,
                message TEXT,
                type TEXT,
                payload TEXT,
                read_status INTEGER DEFAULT 0,
                panel_invoked INTEGER DEFAULT 0
            )
        """)
        conn.commit()
        conn.close()

        with patch.object(push_helper_mod, "get_db_path", return_value=tmp_db_path), \
             patch.object(push_helper_mod, "should_popup_notification", return_value=True), \
             patch.object(push_helper_mod, "check_client_burst_flood", return_value=(False, False)):
            raw_input = json.dumps({
                "notification": {
                    "card": {
                        "summary": "Update: Backend Services",
                        "body": "Admin released update v2 (on_track)",
                        "popup": True,
                        "persist": True,
                        "actions": ["ubtms://notification?type=ProjectUpdate&id=205&odoo_id=1"]
                    },
                    "sound": "sounds/lomiri/notifications/Positive.ogg",
                    "vibrate": {"pattern": [200, 100, 200], "repeat": 1}
                },
                "data": {
                    "record": {
                        "model": "project.update",
                        "record_id": 205,
                        "name": "Admin released update v2",
                        "project_id": 35,
                        "project_status": "on_track",
                        "progress": 80,
                        "user_id": 1,
                        "create_uid": 1,
                        "account_id": 1
                    }
                }
            })

            out = json.loads(push_helper_mod.process_notification(raw_input))
            card = out["notification"]["card"]

            # Must NOT be silenced or suppressed as a self action
            assert card["popup"] is True
            assert card["persist"] is True
            assert "sound" in out["notification"]
            assert "vibrate" in out["notification"]

            # Verify unread notification record was created in SQLite
            conn = sqlite3.connect(tmp_db_path)
            cur = conn.cursor()
            cur.execute("SELECT type, message, read_status, panel_invoked FROM notification")
            notif_row = cur.fetchone()
            assert notif_row is not None
            assert notif_row[0] == "ProjectUpdate"
            assert notif_row[1] == "Admin released update v2 (on_track)"
            assert notif_row[2] == 0
            assert notif_row[3] == 1

            # Verify pre-population into project_update_app
            cur.execute("SELECT name, progress, odoo_record_id FROM project_update_app WHERE odoo_record_id = 205")
            update_row = cur.fetchone()
            assert update_row is not None
            assert update_row[0] == "Admin released update v2"
            assert update_row[1] == 80
            conn.close()
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def test_push_helper_subscriber_uid_explicit_and_self_suppression():
    """
    Verify push-helper behavior with account_user_id:
    1. When account_user_id matches create_uid, self-action suppression silences banners and sound.
    2. When account_user_id differs from create_uid, banner and notifications are kept.
    """
    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as f:
        tmp_db_path = f.name

    try:
        conn = sqlite3.connect(tmp_db_path)
        cur = conn.cursor()
        cur.execute("CREATE TABLE users (id INTEGER PRIMARY KEY, is_default INTEGER, name TEXT)")
        cur.execute("INSERT INTO users (id, is_default, name) VALUES (1, 1, 'Default User')")
        cur.execute("""
            CREATE TABLE res_users_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER,
                odoo_record_id INTEGER,
                name TEXT,
                active INTEGER DEFAULT 1
            )
        """)
        cur.execute("INSERT INTO res_users_app (account_id, odoo_record_id, name, active) VALUES (1, 100, 'Author', 1)")
        cur.execute("INSERT INTO res_users_app (account_id, odoo_record_id, name, active) VALUES (1, 200, 'Other User', 1)")
        cur.execute("""
            CREATE TABLE project_update_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER,
                name TEXT,
                project_status TEXT,
                progress INTEGER,
                user_id INTEGER,
                description TEXT,
                date TEXT,
                project_id INTEGER,
                odoo_record_id INTEGER,
                last_modified datetime,
                status TEXT DEFAULT '',
                has_draft INTEGER DEFAULT 0
            )
        """)
        cur.execute("""
            CREATE TABLE notification (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER,
                timestamp TEXT,
                message TEXT,
                type TEXT,
                payload TEXT,
                read_status INTEGER DEFAULT 0,
                panel_invoked INTEGER DEFAULT 0
            )
        """)
        conn.commit()
        conn.close()

        with patch.object(push_helper_mod, "get_db_path", return_value=tmp_db_path), \
             patch.object(push_helper_mod, "should_popup_notification", return_value=True), \
             patch.object(push_helper_mod, "check_client_burst_flood", return_value=(False, False)):
            # Case 1: Non-self update where subscriber_uid is 200 and create_uid is 100
            non_self_payload = json.dumps({
                "notification": {
                    "card": {
                        "summary": "Update: Core",
                        "body": "Progress report (on_track)",
                        "popup": True,
                        "persist": True,
                        "actions": ["ubtms://notification?type=ProjectUpdate&id=310&odoo_id=1"]
                    },
                    "sound": "sounds/lomiri/notifications/Positive.ogg",
                    "vibrate": {"pattern": [200, 100, 200], "repeat": 1}
                },
                "data": {
                    "record": {
                        "model": "project.update",
                        "record_id": 310,
                        "name": "Progress report",
                        "project_id": 10,
                        "project_status": "on_track",
                        "progress": 40,
                        "create_uid": 100,
                        "account_user_id": 200,
                        "account_id": 1
                    }
                }
            })
            out_non_self = json.loads(push_helper_mod.process_notification(non_self_payload))
            assert out_non_self["notification"]["card"]["popup"] is True
            assert out_non_self["notification"]["card"]["persist"] is True
            assert "sound" in out_non_self["notification"]

            # Case 2: True self update where subscriber_uid is 100 and create_uid is 100
            self_payload = json.dumps({
                "notification": {
                    "card": {
                        "summary": "Update: Core",
                        "body": "Self progress report (on_track)",
                        "popup": True,
                        "persist": True,
                        "actions": ["ubtms://notification?type=ProjectUpdate&id=311&odoo_id=1"]
                    },
                    "sound": "sounds/lomiri/notifications/Positive.ogg",
                    "vibrate": {"pattern": [200, 100, 200], "repeat": 1}
                },
                "data": {
                    "record": {
                        "model": "project.update",
                        "record_id": 311,
                        "name": "Self progress report",
                        "project_id": 10,
                        "project_status": "on_track",
                        "progress": 50,
                        "create_uid": 100,
                        "account_user_id": 100,
                        "account_id": 1
                    }
                }
            })
            out_self = json.loads(push_helper_mod.process_notification(self_payload))
            assert out_self["notification"]["card"]["popup"] is False
            assert out_self["notification"]["card"]["persist"] is False
            assert "sound" not in out_self["notification"]
            assert "vibrate" not in out_self["notification"]
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def test_push_helper_distinct_tasks_same_project_not_deduplicated():
    """
    Verify distinct tasks in the same project (sharing body 'Project: ...')
    both trigger popup banners and are both persisted, while true duplicates
    of the same record ID are suppressed per account.
    """
    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as f:
        tmp_db_path = f.name

    try:
        conn = sqlite3.connect(tmp_db_path)
        cur = conn.cursor()
        cur.execute("CREATE TABLE users (id INTEGER PRIMARY KEY, is_default INTEGER, name TEXT)")
        cur.execute("INSERT INTO users (id, is_default, name) VALUES (1, 1, 'User One')")
        cur.execute("INSERT INTO users (id, is_default, name) VALUES (2, 0, 'User Two')")
        cur.execute("""
            CREATE TABLE notification (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER,
                timestamp TEXT,
                message TEXT,
                type TEXT,
                payload TEXT,
                read_status INTEGER DEFAULT 0,
                panel_invoked INTEGER DEFAULT 0
            )
        """)
        conn.commit()
        conn.close()

        def make_task_push(record_id, name, account_id=1, summary=None, body="Project: Shared Project"):
            return json.dumps({
                "notification": {
                    "card": {
                        "summary": summary if summary is not None else f"Assigned: {name}",
                        "body": body,
                        "popup": True,
                        "persist": True,
                        "actions": [f"ubtms://notification?type=Task&id={record_id}&odoo_id=1"] if record_id else []
                    },
                    "sound": "sounds/lomiri/notifications/Positive.ogg",
                    "vibrate": {"pattern": [200, 100, 200], "repeat": 1}
                },
                "data": {
                    "record": {
                        "model": "project.task",
                        "record_id": record_id,
                        "name": name,
                        "project_id": 59,
                        "project_name": "Shared Project",
                        "account_id": account_id
                    } if record_id else {
                        "model": "project.task",
                        "name": name,
                        "account_id": account_id
                    }
                }
            })

        with patch.object(push_helper_mod, "get_db_path", return_value=tmp_db_path), \
             patch.object(push_helper_mod, "should_popup_notification", return_value=True), \
             patch.object(push_helper_mod, "check_client_burst_flood", return_value=(False, False)):
            out1 = json.loads(push_helper_mod.process_notification(make_task_push(1544, "Task A")))
            out2 = json.loads(push_helper_mod.process_notification(make_task_push(1545, "Task B")))
            # Same numeric prefix check (15 vs 1544)
            out_prefix = json.loads(push_helper_mod.process_notification(make_task_push(15, "Task Prefix")))
            # Exact duplicate of unread 1544 on same account should silence popup & skip storage
            out_dup = json.loads(push_helper_mod.process_notification(make_task_push(1544, "Task A")))
            # Same record ID on a different account should not be suppressed
            out_other_acc = json.loads(push_helper_mod.process_notification(make_task_push(1544, "Task A", account_id=2)))
            # Non-record notifications sharing body but with different summaries must both store
            out_no_id_1 = json.loads(push_helper_mod.process_notification(make_task_push(None, "Manual 1", summary="Notice 1")))
            out_no_id_2 = json.loads(push_helper_mod.process_notification(make_task_push(None, "Manual 2", summary="Notice 2")))
            out_no_id_dup = json.loads(push_helper_mod.process_notification(make_task_push(None, "Manual 1", summary="Notice 1")))

            assert out1["notification"]["card"]["popup"] is True
            assert out2["notification"]["card"]["popup"] is True
            assert out_prefix["notification"]["card"]["popup"] is True
            assert out_dup["notification"]["card"]["popup"] is False
            assert "sound" not in out_dup["notification"]
            assert out_other_acc["notification"]["card"]["popup"] is True
            assert out_no_id_1["notification"]["card"]["popup"] is True
            assert out_no_id_2["notification"]["card"]["popup"] is True
            assert out_no_id_dup["notification"]["card"]["popup"] is False

            conn = sqlite3.connect(tmp_db_path)
            cur = conn.cursor()
            rows = cur.execute("SELECT account_id, message, payload FROM notification ORDER BY id ASC").fetchall()
            conn.close()
            assert len(rows) == 6
            acc1_ids = [json.loads(r[2]).get("odoo_record_id") for r in rows if r[0] == 1]
            acc2_ids = [json.loads(r[2]).get("odoo_record_id") for r in rows if r[0] == 2]
            assert acc1_ids == [1544, 1545, 15, None, None]
            assert acc2_ids == [1544]
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def test_privacy_task_self_notification_suppressed():
    """
    Verify that when a creator assigns both themselves and a colleague to a new task,
    polling suppresses the notification for the creator while still notifying the colleague.
    """
    token_creator = "ubports_token_task_creator_100"
    token_colleague = "ubports_token_task_colleague_200"

    bridge_client.post("/v1/legacy/register", json={
        "ubports_token": token_creator,
        "odoo_url": "https://odoo.corp.com",
        "db": "main",
        "username": "creator_user",
        "password": "key",
        "uid": 100,
        "poll_interval": 300
    })
    bridge_client.post("/v1/legacy/register", json={
        "ubports_token": token_colleague,
        "odoo_url": "https://odoo.corp.com",
        "db": "main",
        "username": "colleague_user",
        "password": "key",
        "uid": 200,
        "poll_interval": 300
    })

    with patch("xmlrpc.client.ServerProxy") as mock_xmlrpc, patch("requests.post") as mock_ubports_post:
        mock_ubports_post.return_value = MagicMock(status_code=201, text="OK")
        mock_models = MagicMock()
        mock_xmlrpc.return_value = mock_models

        # Baseline poll
        mock_models.execute_kw.return_value = []
        bridge_client.post("/v1/legacy/poll")

        # Task created by UID 100 and assigned to both UID 100 and UID 200
        def fake_exec(db, uid, pwd, model, method, args, kwargs=None):
            if model == "res.users" and method == "read":
                return [{"partner_id": [uid * 10, f"User {uid}"], "name": f"User {uid}"}]
            if model == "project.task" and method == "search_read":
                return [{
                    "id": 910,
                    "name": "Shared Task",
                    "project_id": [15, "Platform"],
                    "stage_id": [1, "New"],
                    "user_ids": [100, 200],
                    "create_uid": [100, "User 100"],
                    "priority": "0",
                }]
            return []

        mock_models.execute_kw.side_effect = fake_exec
        poll_res = bridge_client.post("/v1/legacy/poll")
        assert poll_res.status_code == 200

        sent_tokens = [call.kwargs["json"]["token"] for call in mock_ubports_post.call_args_list]
        assert token_creator not in sent_tokens
        assert token_colleague in sent_tokens


def test_addon_task_self_notification_suppressed():
    """
    Verify addon project.task skips the creator/actor when sending push notifications
    for a task assigned to both the creator and a colleague.
    """
    mod_task = _load_addon_model("odoo-addon/ubtms_push/models/project_task.py", "test_project_task_self")

    creator = MagicMock(id=100, ubports_push_token="token_creator_100")
    colleague = MagicMock(id=200, ubports_push_token="token_colleague_200")

    project = MagicMock(id=12, name="Mobile Integration")
    stage = MagicMock(id=3, name="In Progress")

    task = mod_task.ProjectTask()
    task.id = 402
    task.name = "Task with self and colleague"
    task.description = ""
    task.project_id = project
    task.stage_id = stage
    task.date_deadline = "2026-12-01"
    task.priority = "0"
    task.create_uid = creator
    task.user_ids = [creator, colleague]
    task.env = MagicMock()
    task.env.uid = 100

    with patch("requests.post") as mock_post:
        mock_post.return_value = MagicMock(status_code=200)
        task._send_task_assignment_push(task)

        assert mock_post.call_count == 1
        payload = mock_post.call_args.kwargs["json"]
        assert payload["token"] == "token_colleague_200"
        assert payload["data"]["record"]["create_uid"] == 100


def test_push_helper_suppresses_self_created_task_notification():
    """
    Verify push-helper suppresses popup/persist/sound/storage when create_uid matches
    the logged-in user for a Task push, while allowing tasks created by others.
    """
    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as f:
        tmp_db_path = f.name

    try:
        conn = sqlite3.connect(tmp_db_path)
        cur = conn.cursor()
        cur.execute("CREATE TABLE users (id INTEGER PRIMARY KEY, is_default INTEGER, name TEXT)")
        cur.execute("INSERT INTO users (id, is_default, name) VALUES (1, 1, 'creator_user')")
        cur.execute("""
            CREATE TABLE notification (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER,
                timestamp TEXT,
                message TEXT,
                type TEXT,
                payload TEXT,
                read_status INTEGER DEFAULT 0,
                panel_invoked INTEGER DEFAULT 0
            )
        """)
        conn.commit()
        conn.close()

        def make_task_payload(rec_id, create_uid):
            return json.dumps({
                "notification": {
                    "card": {
                        "summary": f"Assigned: Task {rec_id}",
                        "body": "Project: Platform",
                        "popup": True,
                        "persist": True,
                        "actions": [f"ubtms://notification?type=Task&id={rec_id}&odoo_id=1"]
                    },
                    "sound": "sounds/lomiri/notifications/Positive.ogg",
                    "vibrate": {"pattern": [200, 100, 200], "repeat": 1}
                },
                "data": {
                    "record": {
                        "model": "project.task",
                        "record_id": rec_id,
                        "name": f"Task {rec_id}",
                        "project_id": 15,
                        "project_name": "Platform",
                        "user_id": 100,
                        "create_uid": create_uid,
                        "account_user_id": 100,
                        "account_id": 1
                    }
                }
            })

        with patch.object(push_helper_mod, "get_db_path", return_value=tmp_db_path), \
             patch.object(push_helper_mod, "should_popup_notification", return_value=True), \
             patch.object(push_helper_mod, "check_client_burst_flood", return_value=(False, False)):
            out_self = json.loads(push_helper_mod.process_notification(make_task_payload(801, 100)))
            assert out_self["notification"]["card"]["popup"] is False
            assert out_self["notification"]["card"]["persist"] is False
            assert "sound" not in out_self["notification"]
            assert "vibrate" not in out_self["notification"]

            out_other = json.loads(push_helper_mod.process_notification(make_task_payload(802, 200)))
            assert out_other["notification"]["card"]["popup"] is True
            assert out_other["notification"]["card"]["persist"] is True
            assert "sound" in out_other["notification"]

            conn = sqlite3.connect(tmp_db_path)
            rows = conn.execute("SELECT payload FROM notification").fetchall()
            conn.close()
            stored_ids = [json.loads(r[0]).get("odoo_record_id") for r in rows]
            assert 801 not in stored_ids
            assert 802 in stored_ids
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def test_privacy_activity_and_project_self_notification_suppressed():
    """
    Verify that self-created activities and projects are not pushed to their creator,
    while activities created by others are delivered.
    """
    token_creator = "ubports_token_act_creator_100"
    bridge_client.post("/v1/legacy/register", json={
        "ubports_token": token_creator,
        "odoo_url": "https://odoo.corp.com",
        "db": "main",
        "username": "creator_user",
        "password": "key",
        "uid": 100,
        "poll_interval": 300
    })

    with patch("xmlrpc.client.ServerProxy") as mock_xmlrpc, patch("requests.post") as mock_ubports_post:
        mock_ubports_post.return_value = MagicMock(status_code=201, text="OK")
        mock_models = MagicMock()
        mock_xmlrpc.return_value = mock_models

        mock_models.execute_kw.return_value = []
        bridge_client.post("/v1/legacy/poll")

        def fake_exec(db, uid, pwd, model, method, args, kwargs=None):
            if model == "res.users" and method == "read":
                return [{"partner_id": [1000, "User 100"], "name": "User 100"}]
            if model == "mail.activity" and method == "search_read":
                return [
                    {
                        "id": 920,
                        "summary": "Self Activity",
                        "date_deadline": "2026-12-01",
                        "res_name": "Task 1",
                        "res_model": "project.task",
                        "res_id": 1,
                        "user_id": [100, "User 100"],
                        "create_uid": [100, "User 100"],
                        "activity_type_id": [1, "To Do"]
                    },
                    {
                        "id": 921,
                        "summary": "Assigned By Colleague",
                        "date_deadline": "2026-12-01",
                        "res_name": "Task 2",
                        "res_model": "project.task",
                        "res_id": 2,
                        "user_id": [100, "User 100"],
                        "create_uid": [200, "User 200"],
                        "activity_type_id": [1, "To Do"]
                    }
                ]
            if model == "project.project" and method == "search_read":
                return [{
                    "id": 930,
                    "name": "Self Project",
                    "user_id": [100, "User 100"],
                    "create_uid": [100, "User 100"]
                }]
            return []

        mock_models.execute_kw.side_effect = fake_exec
        poll_res = bridge_client.post("/v1/legacy/poll")
        assert poll_res.status_code == 200

        sent_summaries = [
            call.kwargs["json"]["data"]["notification"]["card"]["summary"]
            for call in mock_ubports_post.call_args_list
            if call.kwargs["json"]["token"] == token_creator
        ]
        assert "Self Activity" not in sent_summaries
        assert "Project: Self Project" not in sent_summaries
        assert "Assigned By Colleague" in sent_summaries


def test_addon_activity_self_notification_suppressed():
    """
    Verify addon mail.activity skips pushing when the assignee is the creator/actor.
    """
    mod_act = _load_addon_model("odoo-addon/ubtms_push/models/mail_activity.py", "test_mail_activity_self")

    creator = MagicMock(id=100, ubports_push_token="token_creator_100")
    act = mod_act.MailActivity()
    act.id = 601
    act.summary = "Self reminder"
    act.date_deadline = "2026-12-01"
    act.res_name = "Task 1"
    act.res_model = "project.task"
    act.res_id = 1
    act.user_id = creator
    act.create_uid = creator
    act.activity_type_id = MagicMock(name="To Do")
    act.env = MagicMock()
    act.env.uid = 100

    with patch("requests.post") as mock_post:
        act._send_activity_push(act)
        assert not mock_post.called


def test_empty_activity_note_not_populated_with_due_fallback():
    """Verify empty Odoo activity notes stay empty instead of falling back to Due body."""
    mod_act = _load_addon_model("odoo-addon/ubtms_push/models/mail_activity.py", "test_mail_activity_empty_note")

    assignee = MagicMock(id=42, ubports_push_token="token_assignee_42")
    creator = MagicMock(id=15, ubports_push_token="token_creator_15")
    creator.name = "Jane Lead"

    act = mod_act.MailActivity()
    act.id = 602
    act.summary = "Follow up"
    act.date_deadline = "2026-12-05"
    act.res_name = "Task Empty Note"
    act.res_model = "project.task"
    act.res_id = 301
    act.note = "<p><br></p>"
    act.user_id = assignee
    act.create_uid = creator
    act.activity_type_id = MagicMock()
    act.activity_type_id.name = "To Do"

    with patch("requests.post") as mock_post:
        mock_post.return_value = MagicMock(status_code=200)
        act._send_activity_push(act)
        assert mock_post.called
        record = mock_post.call_args.kwargs["json"]["data"]["record"]
        assert record["notes"] == ""
        assert record["assigner_id"] == 15
        assert record["assigner_name"] == "Jane Lead"

    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as f:
        tmp_db_path = f.name

    try:
        conn = sqlite3.connect(tmp_db_path)
        cur = conn.cursor()
        cur.execute("CREATE TABLE users (id INTEGER PRIMARY KEY, is_default INTEGER)")
        cur.execute("INSERT INTO users (id, is_default) VALUES (1, 1)")
        cur.execute("""
            CREATE TABLE mail_activity_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER,
                activity_type_id INTEGER,
                summary TEXT,
                due_date date,
                user_id INTEGER,
                create_uid INTEGER,
                notes TEXT,
                resId INTEGER,
                resModel TEXT,
                link_id INTEGER,
                task_id INTEGER,
                project_id INTEGER,
                state TEXT,
                odoo_record_id INTEGER,
                last_modified datetime,
                status TEXT DEFAULT '',
                has_draft INTEGER DEFAULT 0
            )
        """)
        conn.commit()
        conn.close()

        payload = json.dumps({
            "notification": {
                "card": {
                    "summary": "Follow up",
                    "body": "Due: 2026-12-05 - Task Empty Note",
                    "actions": ["ubtms://notification?type=Activity&id=602&odoo_id=1"]
                },
                "data": {
                    "model": "mail.activity",
                    "record_id": 602,
                    "summary": "Follow up",
                    "due_date": "2026-12-05",
                    "res_id": 301,
                    "res_model": "project.task",
                    "res_name": "Task Empty Note",
                    "user_id": 42,
                    "create_uid": 15,
                    "assigner_id": 15,
                    "assigner_name": "Jane Lead",
                    "notes": ""
                }
            }
        })

        with patch.object(push_helper_mod, "get_db_path", return_value=tmp_db_path):
            push_helper_mod.process_notification(payload)

        conn = sqlite3.connect(tmp_db_path)
        cur = conn.cursor()
        cur.execute("SELECT notes FROM mail_activity_app WHERE odoo_record_id = 602")
        row = cur.fetchone()
        conn.close()
        assert row is not None
        assert row[0] == ""
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)


def test_push_helper_resolves_avatar_for_banner_and_skips_svg():
    """
    Verify push-helper resolves custom raster avatar_128 from res_users_app for both
    in-app payload and OS notification banner card.icon, while skipping Odoo SVG placeholders.
    """
    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as f:
        tmp_db_path = f.name

    with tempfile.TemporaryDirectory() as tmp_cache_dir:
        try:
            conn = sqlite3.connect(tmp_db_path)
            cur = conn.cursor()
            cur.execute("CREATE TABLE users (id INTEGER PRIMARY KEY, is_default INTEGER)")
            cur.execute("INSERT INTO users (id, is_default) VALUES (1, 1)")
            cur.execute(
                "CREATE TABLE res_users_app (id INTEGER PRIMARY KEY, account_id INTEGER, odoo_record_id INTEGER, name TEXT, avatar_128 TEXT, status TEXT)"
            )
            png_avatar = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
            svg_avatar = "PD94bWwgdmVyc2lvbj0iMS4wIj8+PHN2Zy8+"
            cur.execute(
                "INSERT INTO res_users_app (account_id, odoo_record_id, name, avatar_128, status) VALUES (1, 15, 'Jane Photo', ?, '')",
                (png_avatar,)
            )
            cur.execute(
                "INSERT INTO res_users_app (account_id, odoo_record_id, name, avatar_128, status) VALUES (1, 16, 'Bob Svg', ?, '')",
                (svg_avatar,)
            )
            conn.commit()
            conn.close()

            def build_push(rec_id, creator_id):
                return json.dumps({
                    "notification": {
                        "card": {
                            "summary": f"Assigned: Task {rec_id}",
                            "body": "Project: Alpha",
                            "icon": "assets/logo.png",
                            "actions": [f"ubtms://notification?type=Task&id={rec_id}&odoo_id=1"]
                        }
                    },
                    "data": {
                        "record": {
                            "model": "project.task",
                            "record_id": rec_id,
                            "name": f"Task {rec_id}",
                            "project_id": 10,
                            "project_name": "Alpha",
                            "user_id": 20,
                            "create_uid": creator_id,
                            "account_id": 1
                        }
                    }
                })

            with patch.dict(os.environ, {"XDG_CACHE_HOME": tmp_cache_dir}), \
                 patch.object(push_helper_mod, "get_db_path", return_value=tmp_db_path), \
                 patch.object(push_helper_mod, "should_popup_notification", return_value=True), \
                 patch.object(push_helper_mod, "check_client_burst_flood", return_value=(False, False)):
                out_png = json.loads(push_helper_mod.process_notification(build_push(901, 15)))
                out_svg = json.loads(push_helper_mod.process_notification(build_push(902, 16)))

            icon_path = out_png["notification"]["card"]["icon"]
            assert icon_path != "assets/logo.png"
            assert icon_path.endswith(".png")
            assert os.path.exists(icon_path)

            assert out_svg["notification"]["card"]["icon"] == "assets/logo.png"

            conn = sqlite3.connect(tmp_db_path)
            cur = conn.cursor()
            cur.execute("SELECT payload FROM notification WHERE message = 'Project: Alpha' ORDER BY id ASC")
            rows = cur.fetchall()
            conn.close()
            assert len(rows) == 2

            p_png = json.loads(rows[0][0])
            p_svg = json.loads(rows[1][0])
            assert p_png["assigner_avatar"] == png_avatar
            assert p_png["assigner_name"] == "Jane Photo"
            assert p_png["assigner_id"] == 15
            assert "assigner_avatar" not in p_svg
            assert p_svg["assigner_name"] == "Bob Svg"
            assert p_svg["assigner_id"] == 16
        finally:
            if os.path.exists(tmp_db_path):
                os.remove(tmp_db_path)


def test_push_helper_preserves_multiple_task_assignees_and_addon_write_notify():
    """
    Verify multi-assignee tasks store comma-separated user IDs in project_task_app
    and addon write() includes user_ids while notifying creator when assigned by others.
    """
    mod_task = _load_addon_model("odoo-addon/ubtms_push/models/project_task.py", "test_project_task_multi")

    creator = MagicMock(id=177, ubports_push_token="token_creator_177")
    creator.name = "Suraj Yadav"
    colleague = MagicMock(id=248, ubports_push_token="token_colleague_248")
    colleague.name = "Parvathy Nair"

    task = mod_task.ProjectTask()
    task.id = 1620
    task.name = "Test notify3"
    task.description = ""
    task.project_id = MagicMock(id=17)
    task.project_id.name = "Test project"
    task.stage_id = MagicMock(id=1)
    task.stage_id.name = "Analysis"
    task.date_deadline = False
    task.priority = "1"
    task.create_uid = creator
    task.user_ids = [colleague, creator]
    task.env = MagicMock()
    task.env.uid = 248

    with patch("requests.post") as mock_post:
        mock_post.return_value = MagicMock(status_code=200)
        task.write({"user_ids": [(6, 0, [248, 177])]})
        assert mock_post.call_count == 1
        sent_rec = mock_post.call_args.kwargs["json"]["data"]["record"]
        assert mock_post.call_args.kwargs["json"]["token"] == "token_creator_177"
        assert sent_rec["user_id"] == 177
        assert sent_rec["user_ids"] == [248, 177]

    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as f:
        tmp_db_path = f.name

    try:
        conn = sqlite3.connect(tmp_db_path)
        cur = conn.cursor()
        cur.execute("CREATE TABLE users (id INTEGER PRIMARY KEY, is_default INTEGER)")
        cur.execute("INSERT INTO users (id, is_default) VALUES (5, 1)")
        cur.execute("""
            CREATE TABLE project_task_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER,
                name TEXT,
                project_id INTEGER,
                sub_project_id INTEGER,
                parent_id INTEGER,
                start_date date,
                end_date date,
                deadline date,
                initial_planned_hours FLOAT,
                priority TEXT,
                state INTEGER,
                personal_stage INTEGER,
                description TEXT,
                last_modified datetime,
                user_id TEXT,
                create_uid INTEGER,
                status TEXT DEFAULT '',
                has_draft INTEGER DEFAULT 0,
                odoo_record_id INTEGER
            )
        """)
        conn.commit()
        conn.close()

        payload = json.dumps({
            "notification": {
                "card": {
                    "summary": "Assigned: Test notify3",
                    "body": "Project: Test project",
                    "actions": ["ubtms://notification?type=Task&id=1620&odoo_id=1"]
                }
            },
            "data": {
                "record": {
                    "model": "project.task",
                    "record_id": 1620,
                    "name": "Test notify3",
                    "project_id": 17,
                    "project_name": "Test project",
                    "user_id": 177,
                    "user_ids": [248, 177],
                    "assignee_name": "Suraj Yadav",
                    "create_uid": 248,
                    "assigner_id": 248,
                    "assigner_name": "Parvathy Nair",
                    "account_id": 5,
                    "account_user_id": 177
                }
            }
        })

        with patch.object(push_helper_mod, "get_db_path", return_value=tmp_db_path), \
             patch.object(push_helper_mod, "should_popup_notification", return_value=True), \
             patch.object(push_helper_mod, "check_client_burst_flood", return_value=(False, False)):
            push_helper_mod.process_notification(payload)

        conn = sqlite3.connect(tmp_db_path)
        cur = conn.cursor()
        cur.execute("SELECT user_id FROM project_task_app WHERE odoo_record_id = 1620")
        row = cur.fetchone()
        conn.close()
        assert row is not None
        assert str(row[0]) == "248,177"
    finally:
        if os.path.exists(tmp_db_path):
            os.remove(tmp_db_path)






