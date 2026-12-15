# -*- coding: utf-8 -*-
import sys
import pytest
import backend

sync_module = sys.modules["backend.sync"]


class TestSyncLockAndConcurrency:
    def test_sync_background_skips_when_already_in_progress(self, monkeypatch):
        monkeypatch.setattr(sync_module, "sync_in_progress", True)

        result = sync_module.sync_background("test.sqlite", 1)

        # ponytail: should return True so QML attaches to active sync rather than failing
        assert result is True

    def test_start_sync_in_background_alias(self, monkeypatch):
        called = []

        def mock_sync_bg(db, acc_id):
            called.append((db, acc_id))
            return True

        monkeypatch.setattr(sync_module, "sync_background", mock_sync_bg)

        result = sync_module.start_sync_in_background("test.sqlite", 42)

        assert result is True
        assert called == [("test.sqlite", 42)]

    def test_save_push_token_skips_local_and_invalid_accounts(self, monkeypatch, tmp_path):
        import sqlite3

        db_path = str(tmp_path / "test_push_accounts.sqlite")
        conn = sqlite3.connect(db_path)
        cur = conn.cursor()
        cur.execute("""
            CREATE TABLE users (
                id INTEGER PRIMARY KEY,
                name TEXT,
                link TEXT,
                database TEXT,
                username TEXT,
                api_key TEXT
            )
        """)
        cur.execute("""
            CREATE TABLE app_settings (
                key TEXT PRIMARY KEY,
                value TEXT
            )
        """)
        # Account 0: Local Account
        cur.execute("INSERT INTO users (id, name, link, database, username, api_key) VALUES (0, 'Local Account', 'local://', '', '', '')")
        # Account 1: Remote account without api_key
        cur.execute("INSERT INTO users (id, name, link, database, username, api_key) VALUES (1, 'Remote No Key', 'https://odoo.example.com', 'db', 'user', '')")
        # Account 2: Valid remote account
        cur.execute("INSERT INTO users (id, name, link, database, username, api_key) VALUES (2, 'Remote Valid', 'https://odoo.example.com', 'db', 'user', 'valid_key')")
        conn.commit()
        conn.close()

        registered_clients = []

        class MockClient:
            def __init__(self, link, db, username, api_key):
                registered_clients.append((link, db, username, api_key))

            def register_push_device(self, token, bridge_url=None):
                return {"mode": "native"}

        monkeypatch.setattr(sync_module, "OdooClient", MockClient)

        result = sync_module.save_push_token(db_path, "test_token_123")
        assert result is True
        assert len(registered_clients) == 1
        assert registered_clients[0] == ("https://odoo.example.com", "db", "user", "valid_key")

    def test_save_push_token_background_returns_immediately_without_blocking(self, monkeypatch):
        import threading
        import time

        started = threading.Event()
        release = threading.Event()
        calls = []

        def slow_save_push_token(settings_db=None, token=""):
            calls.append((settings_db, token))
            started.set()
            release.wait(timeout=2)
            return True

        monkeypatch.setattr(sync_module, "_push_reg_in_progress", False)
        monkeypatch.setattr(sync_module, "_current_push_token", None)
        monkeypatch.setattr(sync_module, "_pending_push_request", None)
        monkeypatch.setattr(sync_module, "save_push_token", slow_save_push_token)
        monkeypatch.setattr(sync_module, "set_setting", lambda db, k, v: True)

        t0 = time.monotonic()
        res1 = sync_module.save_push_token_background("test.sqlite", "tok123")
        elapsed = time.monotonic() - t0

        assert res1 is True
        assert elapsed < 0.2
        assert started.wait(timeout=1.0)

        # Duplicate call while in progress is skipped safely
        res2 = sync_module.save_push_token_background("test.sqlite", "tok123")
        assert res2 is True
        assert len(calls) == 1

        release.set()
        # Wait briefly for worker thread to reset flag
        for _ in range(20):
            if not sync_module._push_reg_in_progress:
                break
            time.sleep(0.02)
        assert sync_module._push_reg_in_progress is False

    def test_save_push_token_background_queues_and_persists_different_token_while_busy(self, monkeypatch):
        import threading
        import time

        started = threading.Event()
        release = threading.Event()
        calls = []
        saved_settings = {}

        def slow_save_push_token(settings_db=None, token=""):
            calls.append((settings_db, token))
            started.set()
            release.wait(timeout=2)
            return True

        def mock_set_setting(db_path, key, value):
            saved_settings[key] = value
            return True

        monkeypatch.setattr(sync_module, "_push_reg_in_progress", False)
        monkeypatch.setattr(sync_module, "_current_push_token", None)
        monkeypatch.setattr(sync_module, "_pending_push_request", None)
        monkeypatch.setattr(sync_module, "save_push_token", slow_save_push_token)
        monkeypatch.setattr(sync_module, "set_setting", mock_set_setting)

        # 1. Fresh start: called with empty token (fallback registration initiated)
        res1 = sync_module.save_push_token_background("test.sqlite", "")
        assert res1 is True
        assert started.wait(timeout=1.0)
        assert len(calls) == 1
        assert calls[0] == ("test.sqlite", "")

        # 2. Token arrives while first registration is still in progress
        res2 = sync_module.save_push_token_background("test.sqlite", "xyz_real_token")
        assert res2 is True
        # Immediately persisted to SQLite settings
        assert saved_settings.get("push_token") == "xyz_real_token"
        # Not yet executed as second call because thread 1 is still busy
        assert len(calls) == 1

        # 3. Allow thread 1 to finish first iteration
        release.set()

        # Wait for worker thread to process pending request and finish
        for _ in range(30):
            if not sync_module._push_reg_in_progress and len(calls) == 2:
                break
            time.sleep(0.02)

        assert len(calls) == 2
        assert calls[1] == ("test.sqlite", "xyz_real_token")
        assert sync_module._push_reg_in_progress is False


class TestOdooSyncActiveUsersContext:
    def test_fetch_odoo_records_res_users_includes_inactive_context(self, monkeypatch):
        import sync_from_odoo
        from unittest.mock import MagicMock

        mock_client = MagicMock()
        mock_client.db = "testdb"
        mock_client.uid = 1
        mock_client.password = "secret"
        monkeypatch.setattr(sync_from_odoo, "get_model_fields", lambda client, model: ["id", "name", "active", "write_date"])

        mock_client.models.execute_kw.return_value = [{"id": 1, "name": "Inactive User", "active": False}]

        records = sync_from_odoo.fetch_odoo_records(mock_client, "res.users", ["id", "name", "active"])

        assert len(records) == 1
        called_args, called_kwargs = mock_client.models.execute_kw.call_args
        # execute_kw signature: (db, uid, pwd, model, method, args, kwargs)
        assert called_args[3] == "res.users"
        assert called_args[4] == "search_read"
        read_options = called_args[6]
        assert read_options.get("context") == {"active_test": False}

    def test_fetch_odoo_records_other_models_exclude_inactive_context(self, monkeypatch):
        import sync_from_odoo
        from unittest.mock import MagicMock

        mock_client = MagicMock()
        mock_client.db = "testdb"
        mock_client.uid = 1
        mock_client.password = "secret"
        monkeypatch.setattr(sync_from_odoo, "get_model_fields", lambda client, model: ["id", "name", "write_date"])

        mock_client.models.execute_kw.return_value = [{"id": 1, "name": "Task 1"}]

        records = sync_from_odoo.fetch_odoo_records(mock_client, "project.task", ["id", "name"])

        assert len(records) == 1
        called_args, called_kwargs = mock_client.models.execute_kw.call_args
        assert called_args[3] == "project.task"
        assert called_args[4] == "search_read"
        read_options = called_args[6]
        assert "context" not in read_options

    def test_fetch_batched_res_users_passes_inactive_context(self, monkeypatch):
        import sync_from_odoo
        from unittest.mock import MagicMock

        mock_client = MagicMock()
        mock_client.db = "testdb"
        mock_client.uid = 1
        mock_client.password = "secret"

        def mock_execute_kw(db, uid, pwd, model, method, args, *extra_args):
            if method == "search":
                # Check search_options kwargs
                assert extra_args[0].get("context") == {"active_test": False}
                return [101]
            if method == "read":
                assert extra_args[0].get("context") == {"active_test": False}
                return [{"id": 101, "name": "Archived User", "active": False}]
            return []

        mock_client.models.execute_kw.side_effect = mock_execute_kw

        records = sync_from_odoo._fetch_odoo_records_batched(mock_client, "res.users", ["id", "name", "active"], batch_size=1)
        assert len(records) == 1
        assert records[0]["id"] == 101


class TestTimesheetNestedMappingSyncToOdoo:
    def test_push_record_to_odoo_timesheet_creates_with_subproject_and_subtask(self, monkeypatch):
        import sync_to_odoo
        from unittest.mock import MagicMock

        mock_client = MagicMock()
        mock_client.call.return_value = 999

        field_map = {
            "project_id": "project_id",
            "task_id": "task_id",
            "name": "name",
            "unit_amount": "unit_amount",
            "date": "record_date",
            "id": "odoo_record_id"
        }
        field_info = {
            "project_id": {"type": "many2one"},
            "task_id": {"type": "many2one"},
            "name": {"type": "char"},
            "unit_amount": {"type": "float"},
            "date": {"type": "date"},
            "id": {"type": "integer"}
        }
        monkeypatch.setattr(sync_to_odoo, "load_field_mapping", lambda model, path: field_map)
        monkeypatch.setattr(sync_to_odoo, "fetch_odoo_field_info", lambda client, model: field_info)
        monkeypatch.setattr(sync_to_odoo, "safe_sql_execute", lambda *args, **kwargs: None)

        record = {
            "id": 12,
            "account_id": 1,
            "project_id": 59,
            "sub_project_id": 60,
            "task_id": 100,
            "sub_task_id": 101,
            "name": "Nested timesheet work",
            "unit_amount": 1.5,
            "record_date": "2026-11-11",
            "table_name": "account_analytic_line_app",
            "db_path": ":memory:",
            "odoo_record_id": None
        }

        created_id = sync_to_odoo.push_record_to_odoo(mock_client, "account.analytic.line", record)
        assert created_id == 999

        mock_client.call.assert_called_once()
        call_model, call_method, call_args = mock_client.call.call_args[0]
        assert call_model == "account.analytic.line"
        assert call_method == "create"
        payload = call_args[0]
        # Child project and child task IDs must be sent to Odoo
        assert payload["project_id"] == 60
        assert payload["task_id"] == 101
        assert payload["name"] == "Nested timesheet work"

    def test_push_record_to_odoo_timesheet_creates_with_parent_project_only(self, monkeypatch):
        import sync_to_odoo
        from unittest.mock import MagicMock

        mock_client = MagicMock()
        mock_client.call.return_value = 888

        field_map = {
            "project_id": "project_id",
            "task_id": "task_id",
            "name": "name",
            "id": "odoo_record_id"
        }
        field_info = {
            "project_id": {"type": "many2one"},
            "task_id": {"type": "many2one"},
            "name": {"type": "char"},
            "id": {"type": "integer"}
        }
        monkeypatch.setattr(sync_to_odoo, "load_field_mapping", lambda model, path: field_map)
        monkeypatch.setattr(sync_to_odoo, "fetch_odoo_field_info", lambda client, model: field_info)
        monkeypatch.setattr(sync_to_odoo, "safe_sql_execute", lambda *args, **kwargs: None)

        record = {
            "id": 13,
            "account_id": 1,
            "project_id": 59,
            "sub_project_id": None,
            "task_id": 100,
            "sub_task_id": None,
            "name": "Top-level work",
            "table_name": "account_analytic_line_app",
            "db_path": ":memory:",
            "odoo_record_id": None
        }

        created_id = sync_to_odoo.push_record_to_odoo(mock_client, "account.analytic.line", record)
        assert created_id == 888

        call_model, call_method, call_args = mock_client.call.call_args[0]
        payload = call_args[0]
        assert payload["project_id"] == 59
        assert payload["task_id"] == 100

    def test_construct_changes_timesheet_detects_subproject_and_subtask_updates(self):
        import sync_to_odoo

        field_map = {
            "project_id": "project_id",
            "task_id": "task_id",
            "name": "name"
        }
        field_info = {
            "project_id": {"type": "many2one"},
            "task_id": {"type": "many2one"},
            "name": {"type": "char"}
        }
        record = {
            "id": 14,
            "project_id": 59,
            "sub_project_id": 60,
            "task_id": 100,
            "sub_task_id": 101,
            "name": "Updated name",
            "last_modified": "2026-11-11T14:00:00Z"
        }
        existing_data = {
            "project_id": [59, "Old Parent"],
            "task_id": [100, "Old Task"],
            "name": "Old name",
            "write_date": "2026-11-11T13:00:00Z"
        }

        changes = sync_to_odoo.construct_changes(field_map, field_info, record, existing_data, model_name="account.analytic.line")
        assert changes["project_id"] == 60
        assert changes["task_id"] == 101
        assert changes["name"] == "Updated name"

    def test_construct_changes_timesheet_skips_when_ids_match_remote(self):
        import sync_to_odoo

        field_map = {
            "project_id": "project_id",
            "task_id": "task_id",
            "name": "name"
        }
        field_info = {
            "project_id": {"type": "many2one"},
            "task_id": {"type": "many2one"},
            "name": {"type": "char"}
        }
        record = {
            "id": 15,
            "project_id": 59,
            "sub_project_id": 60,
            "task_id": 100,
            "sub_task_id": 101,
            "name": "Same name",
            "last_modified": "2026-11-11T14:00:00Z"
        }
        existing_data = {
            "project_id": [60, "Subproject Name"],
            "task_id": [101, "Subtask Name"],
            "name": "Same name",
            "write_date": "2026-11-11T13:00:00Z"
        }

        changes = sync_to_odoo.construct_changes(field_map, field_info, record, existing_data, model_name="account.analytic.line")
        assert changes == {}

    def test_get_local_records_timesheet_includes_subproject_and_subtask(self, tmp_path):
        import sqlite3
        import sync_to_odoo

        db_path = str(tmp_path / "test_get_local.db")
        conn = sqlite3.connect(db_path)
        cur = conn.cursor()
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
                odoo_record_id INTEGER
            )
        """)
        cur.execute("""
            INSERT INTO account_analytic_line_app
            (id, account_id, project_id, sub_project_id, task_id, sub_task_id, name, unit_amount, status, odoo_record_id)
            VALUES (1, 1, 59, 60, 100, 101, 'Nested timesheet entry', 2.5, 'to_create', NULL)
        """)
        conn.commit()
        conn.close()

        records = sync_to_odoo.get_local_records(
            table_name="account_analytic_line_app",
            model_name="account.analytic.line",
            account_id=1,
            db_path=db_path,
            config_path="field_config.json"
        )

        assert len(records) == 1
        record = records[0]
        assert record["id"] == 1
        assert record["project_id"] == 59
        assert record["sub_project_id"] == 60
        assert record["task_id"] == 100
        assert record["sub_task_id"] == 101
        assert record["name"] == "Nested timesheet entry"
        assert record["unit_amount"] == 2.5
        assert record["status"] == "to_create"
        assert record["odoo_record_id"] is None

    def test_automated_timesheet_retains_nested_hierarchy_on_sync(self, tmp_path):
        import sqlite3
        import sync_to_odoo

        db_path = str(tmp_path / "test_automated.db")
        conn = sqlite3.connect(db_path)
        cur = conn.cursor()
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
                odoo_record_id INTEGER
            )
        """)
        cur.execute("""
            INSERT INTO account_analytic_line_app
            (id, account_id, project_id, sub_project_id, task_id, sub_task_id, name, unit_amount, timer_type, status, odoo_record_id)
            VALUES (1, 1, 59, 60, 100, 101, 'Automated timer session', 1.25, 'automatic', 'to_create', NULL)
        """)
        conn.commit()
        conn.close()

        records = sync_to_odoo.get_local_records(
            table_name="account_analytic_line_app",
            model_name="account.analytic.line",
            account_id=1,
            db_path=db_path,
            config_path="field_config.json"
        )

        assert len(records) == 1
        record = records[0]
        assert record["project_id"] == 59
        assert record["sub_project_id"] == 60
        assert record["task_id"] == 100
        assert record["sub_task_id"] == 101
        assert record["unit_amount"] == 1.25


class TestTimesheetNestedMappingSyncFromOdoo:
    def test_insert_record_timesheet_decomposes_child_project_and_subtask(self, tmp_path):
        import sqlite3
        import sync_from_odoo

        db_path = str(tmp_path / "test_nested.db")
        conn = sqlite3.connect(db_path)
        cur = conn.cursor()

        cur.execute("""
            CREATE TABLE project_project_app (
                id INTEGER PRIMARY KEY,
                account_id INTEGER,
                name TEXT,
                parent_id INTEGER,
                odoo_record_id INTEGER
            )
        """)
        cur.execute("""
            CREATE TABLE project_task_app (
                id INTEGER PRIMARY KEY,
                account_id INTEGER,
                name TEXT,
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
                odoo_record_id INTEGER,
                UNIQUE (odoo_record_id, account_id)
            )
        """)

        # Insert parent project 59 and subproject 60
        cur.execute("INSERT INTO project_project_app (id, account_id, name, parent_id, odoo_record_id) VALUES (1, 1, 'Parent Proj', NULL, 59)")
        cur.execute("INSERT INTO project_project_app (id, account_id, name, parent_id, odoo_record_id) VALUES (2, 1, 'Child Proj', 59, 60)")

        # Insert parent task 100 and subtask 101
        cur.execute("INSERT INTO project_task_app (id, account_id, name, project_id, sub_project_id, parent_id, odoo_record_id) VALUES (1, 1, 'Parent Task', 60, NULL, NULL, 100)")
        cur.execute("INSERT INTO project_task_app (id, account_id, name, project_id, sub_project_id, parent_id, odoo_record_id) VALUES (2, 1, 'Sub Task', 60, NULL, 100, 101)")
        conn.commit()

        odoo_record = {
            "id": 505,
            "project_id": [60, "Child Proj"],
            "task_id": [101, "Sub Task"],
            "name": "Nested task log",
            "unit_amount": 2.0,
            "date": "2026-11-11",
            "write_date": "2026-11-11T12:00:00"
        }

        sync_from_odoo.insert_record(
            "account_analytic_line_app",
            "account.analytic.line",
            account_id=1,
            record=odoo_record,
            db_path=db_path,
            connection=conn
        )
        conn.commit()

        cur.execute("SELECT project_id, sub_project_id, task_id, sub_task_id, name, odoo_record_id FROM account_analytic_line_app WHERE odoo_record_id = 505")
        row = cur.fetchone()
        assert row is not None
        assert row[0] == 59   # project_id resolved to Parent Project
        assert row[1] == 60   # sub_project_id resolved to Child Project
        assert row[2] == 100  # task_id resolved to Parent Task
        assert row[3] == 101  # sub_task_id resolved to Child Task
        assert row[4] == "Nested task log"
        assert row[5] == 505

        conn.close()

    def test_insert_record_timesheet_top_level_project_and_task(self, tmp_path):
        import sqlite3
        import sync_from_odoo

        db_path = str(tmp_path / "test_toplevel.db")
        conn = sqlite3.connect(db_path)
        cur = conn.cursor()

        cur.execute("""
            CREATE TABLE project_project_app (
                id INTEGER PRIMARY KEY,
                account_id INTEGER,
                name TEXT,
                parent_id INTEGER,
                odoo_record_id INTEGER
            )
        """)
        cur.execute("""
            CREATE TABLE project_task_app (
                id INTEGER PRIMARY KEY,
                account_id INTEGER,
                name TEXT,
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
                odoo_record_id INTEGER,
                UNIQUE (odoo_record_id, account_id)
            )
        """)

        cur.execute("INSERT INTO project_project_app (id, account_id, name, parent_id, odoo_record_id) VALUES (1, 1, 'Top Proj', NULL, 59)")
        cur.execute("INSERT INTO project_task_app (id, account_id, name, project_id, sub_project_id, parent_id, odoo_record_id) VALUES (1, 1, 'Top Task', 59, NULL, NULL, 100)")
        conn.commit()

        odoo_record = {
            "id": 506,
            "project_id": [59, "Top Proj"],
            "task_id": [100, "Top Task"],
            "name": "Top level log",
            "unit_amount": 1.0,
            "date": "2026-11-11",
            "write_date": "2026-11-11T12:00:00"
        }

        sync_from_odoo.insert_record(
            "account_analytic_line_app",
            "account.analytic.line",
            account_id=1,
            record=odoo_record,
            db_path=db_path,
            connection=conn
        )
        conn.commit()

        cur.execute("SELECT project_id, sub_project_id, task_id, sub_task_id FROM account_analytic_line_app WHERE odoo_record_id = 506")
        row = cur.fetchone()
        assert row is not None
        assert row[0] == 59
        assert row[1] is None
        assert row[2] == 100
        assert row[3] is None

        conn.close()


class TestProjectUpdateSyncToOdoo:
    def test_push_record_to_odoo_project_update_defaults_invalid_user_id_to_client_uid(self, monkeypatch):
        import sync_to_odoo
        from unittest.mock import MagicMock

        mock_client = MagicMock()
        mock_client.uid = 42
        mock_client.call.return_value = 701

        field_map = {
            "name": "name",
            "status": "project_status",
            "progress": "progress",
            "user_id": "user_id",
            "description": "description",
            "date": "date",
            "project_id": "project_id",
            "create_uid": "create_uid",
            "id": "odoo_record_id",
        }
        field_info = {
            "name": {"type": "char"},
            "status": {"type": "selection"},
            "progress": {"type": "integer"},
            "user_id": {"type": "many2one"},
            "description": {"type": "html"},
            "date": {"type": "date"},
            "project_id": {"type": "many2one"},
            "create_uid": {"type": "many2one"},
            "id": {"type": "integer"},
        }
        sql_calls = []
        monkeypatch.setattr(sync_to_odoo, "load_field_mapping", lambda model, path: field_map)
        monkeypatch.setattr(sync_to_odoo, "fetch_odoo_field_info", lambda client, model: field_info)
        monkeypatch.setattr(sync_to_odoo, "safe_sql_execute", lambda db, sql, params=(): sql_calls.append((sql, params)))

        record = {
            "id": 398,
            "account_id": 10,
            "name": "project notify 17 test from phone",
            "project_status": "on_track",
            "progress": 50,
            "user_id": -1,
            "description": "<p>Update</p>",
            "date": "2026-11-12",
            "project_id": 59,
            "create_uid": None,
            "odoo_record_id": None,
            "table_name": "project_update_app",
            "db_path": ":memory:",
        }

        created_id = sync_to_odoo.push_record_to_odoo(mock_client, "project.update", record)
        assert created_id == 701

        call_model, call_method, call_args = mock_client.call.call_args[0]
        assert call_model == "project.update"
        assert call_method == "create"
        payload = call_args[0]
        assert payload["user_id"] == 42
        assert payload["project_id"] == 59
        assert "create_uid" not in payload
        assert len(sql_calls) == 1
        assert sql_calls[0][1] == (701, 42, 398, 10)

    def test_push_record_to_odoo_project_update_omits_user_id_when_no_valid_uid(self, monkeypatch):
        import sync_to_odoo
        from unittest.mock import MagicMock

        mock_client = MagicMock()
        mock_client.uid = None
        mock_client.call.return_value = 702

        field_map = {
            "name": "name",
            "user_id": "user_id",
            "project_id": "project_id",
        }
        field_info = {
            "name": {"type": "char"},
            "user_id": {"type": "many2one"},
            "project_id": {"type": "many2one"},
        }
        monkeypatch.setattr(sync_to_odoo, "load_field_mapping", lambda model, path: field_map)
        monkeypatch.setattr(sync_to_odoo, "fetch_odoo_field_info", lambda client, model: field_info)
        monkeypatch.setattr(sync_to_odoo, "safe_sql_execute", lambda *args, **kwargs: None)

        record = {
            "id": 399,
            "account_id": 10,
            "name": "Update without local user",
            "user_id": None,
            "project_id": 59,
            "odoo_record_id": None,
            "table_name": "project_update_app",
            "db_path": ":memory:",
        }

        created_id = sync_to_odoo.push_record_to_odoo(mock_client, "project.update", record)
        assert created_id == 702

        payload = mock_client.call.call_args[0][2][0]
        assert "user_id" not in payload

    def test_sync_to_odoo_does_not_clear_notifications_when_push_returns_none(self, monkeypatch):
        import sync_to_odoo
        from unittest.mock import MagicMock

        mock_client = MagicMock()
        mock_client.call.return_value = []

        monkeypatch.setattr(
            sync_to_odoo,
            "get_local_records",
            lambda *args, **kwargs: [
                {"id": 398, "name": "Broken update", "status": "updated", "odoo_record_id": None}
            ],
        )
        monkeypatch.setattr(sync_to_odoo, "push_record_to_odoo", lambda *args, **kwargs: None)

        notifications = []
        cleared = []
        monkeypatch.setattr(sync_to_odoo, "add_notification", lambda **kwargs: notifications.append(kwargs))
        monkeypatch.setattr(sync_to_odoo, "clear_sync_notifications", lambda *args: cleared.append(args))

        sync_to_odoo.sync_to_odoo(mock_client, "project.update", "project_update_app", account_id=10, db_path=":memory:")

        assert len(notifications) == 1
        assert notifications[0]["notif_type"] == "Sync"
        assert "project.update" in notifications[0]["message"]
        assert cleared == []

    def test_sync_to_odoo_clears_notifications_when_all_pushes_succeed(self, monkeypatch):
        import sync_to_odoo
        from unittest.mock import MagicMock

        mock_client = MagicMock()
        mock_client.call.return_value = []

        monkeypatch.setattr(
            sync_to_odoo,
            "get_local_records",
            lambda *args, **kwargs: [
                {"id": 398, "name": "Good update", "status": "updated", "odoo_record_id": None}
            ],
        )
        monkeypatch.setattr(sync_to_odoo, "push_record_to_odoo", lambda *args, **kwargs: 705)

        notifications = []
        cleared = []
        monkeypatch.setattr(sync_to_odoo, "add_notification", lambda **kwargs: notifications.append(kwargs))
        monkeypatch.setattr(sync_to_odoo, "clear_sync_notifications", lambda *args: cleared.append(args))

        sync_to_odoo.sync_to_odoo(mock_client, "project.update", "project_update_app", account_id=10, db_path=":memory:")

        assert notifications == []
        assert cleared == [(":memory:", 10, "project.update")]


class TestMultiAccountBackgroundQueue:
    def test_sync_background_queues_manual_sync_when_busy(self, monkeypatch):
        import threading
        import time

        started_first = threading.Event()
        release_first = threading.Event()
        synced_accounts = []
        emitted_events = []

        monkeypatch.setattr(sync_module, "sync_in_progress", False)
        monkeypatch.setattr(sync_module, "_pending_manual_sync", None)
        monkeypatch.setattr(sync_module, "send", lambda ev, payload=None: emitted_events.append((ev, payload)))
        monkeypatch.setattr(sync_module, "write_sync_report_to_db", lambda *args, **kwargs: None)
        monkeypatch.setattr(sync_module, "update_last_synced_at", lambda *args, **kwargs: True)
        monkeypatch.setattr(sync_module, "get_setting", lambda *args, **kwargs: "")
        monkeypatch.setattr(sync_module, "get_account_sync_settings", lambda *args, **kwargs: {"sync_direction": "both"})
        monkeypatch.setattr(sync_module, "flush_sync_queue", lambda *args, **kwargs: None)
        monkeypatch.setattr(sync_module, "sync_all_to_odoo", lambda *args, **kwargs: None)
        monkeypatch.setattr(
            sync_module,
            "get_all_accounts",
            lambda db: [
                {"id": 1, "name": "Acc1", "link": "https://one.example.com", "database": "db1", "username": "u1", "api_key": "k1"},
                {"id": 2, "name": "Acc2", "link": "https://two.example.com", "database": "db2", "username": "u2", "api_key": "k2"},
            ],
        )

        class MockClient:
            def __init__(self, link, db, user, key):
                self.link = link

        def fake_pull(client, account_id, *args, **kwargs):
            synced_accounts.append(account_id)
            if account_id == 1:
                started_first.set()
                release_first.wait(timeout=2.0)

        monkeypatch.setattr(sync_module, "OdooClient", MockClient)
        monkeypatch.setattr(sync_module, "sync_all_from_odoo", fake_pull)

        assert sync_module.sync_background("test.sqlite", 1, sync_mode="fast") is True
        assert started_first.wait(timeout=1.0)

        # Manual sync while busy queues account 2 instead of dropping it
        assert sync_module.start_sync_in_background("test.sqlite", 2, sync_mode="full", queue_if_busy=True) is True
        release_first.set()

        for _ in range(50):
            if len(synced_accounts) >= 2 and not sync_module.sync_in_progress:
                break
            time.sleep(0.02)

        assert synced_accounts == [1, 2]
        assert ("sync_account_finished", {"account_id": 1, "success": True}) in emitted_events
        assert ("sync_account_finished", {"account_id": 2, "success": True}) in emitted_events

    def test_sync_background_fast_fails_when_server_unreachable(self, monkeypatch):
        import time

        emitted_events = []
        reports = []
        client_constructed = []

        monkeypatch.setattr(sync_module, "sync_in_progress", False)
        monkeypatch.setattr(sync_module, "_pending_manual_sync", None)
        monkeypatch.setattr(sync_module, "send", lambda ev, payload=None: emitted_events.append((ev, payload)))
        monkeypatch.setattr(sync_module, "write_sync_report_to_db", lambda db, acc, st, msg: reports.append((acc, st, msg)))
        monkeypatch.setattr(
            sync_module,
            "get_all_accounts",
            lambda db: [
                {"id": 5, "name": "Offline", "link": "https://offline.example.com", "database": "db", "username": "u", "api_key": "k"},
            ],
        )
        monkeypatch.setattr(sync_module, "OdooClient", lambda *args, **kwargs: client_constructed.append(True))

        import backend.auth as auth_mod
        monkeypatch.setattr(auth_mod, "check_server_reachability", lambda url, timeout=3: False)

        assert sync_module.start_sync_in_background("test.sqlite", 5, sync_mode="fast", check_reachability=True) is True

        for _ in range(40):
            if not sync_module.sync_in_progress and ("sync_completed", False) in emitted_events:
                break
            time.sleep(0.02)

        assert client_constructed == []
        assert ("sync_account_finished", {"account_id": 5, "success": False}) in emitted_events
        assert ("sync_completed", False) in emitted_events
        assert any(r[0] == 5 and r[1] == "Failed" and "unreachable" in r[2].lower() for r in reports)

    def test_save_push_token_runs_legacy_cleanup_once_per_db(self, monkeypatch, tmp_path):
        import sqlite3

        db_path = str(tmp_path / "test_cleanup_once.sqlite")
        conn = sqlite3.connect(db_path)
        cur = conn.cursor()
        cur.execute("CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT, link TEXT, database TEXT, username TEXT, api_key TEXT)")
        cur.execute("CREATE TABLE app_settings (key TEXT PRIMARY KEY, value TEXT)")
        conn.commit()
        conn.close()

        cleanup_calls = []
        monkeypatch.setattr(sync_module, "cleanup_legacy_daemon", lambda: cleanup_calls.append(True))

        assert sync_module.save_push_token(db_path, "tok_one") is True
        assert sync_module.save_push_token(db_path, "tok_two") is True
        assert len(cleanup_calls) == 1

    def test_process_odoo_records_pulls_updates_when_has_draft(self, tmp_path, monkeypatch):
        import sqlite3
        import sync_from_odoo

        db_path = str(tmp_path / "test_pull_has_draft.sqlite")
        conn = sqlite3.connect(db_path)
        cur = conn.cursor()
        cur.execute("""
            CREATE TABLE project_task_app (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT,
                account_id INTEGER,
                last_modified TEXT,
                status TEXT DEFAULT '',
                has_draft INTEGER DEFAULT 0,
                odoo_record_id INTEGER,
                UNIQUE (odoo_record_id, account_id)
            )
        """)
        cur.execute("""
            CREATE TABLE sync_queue (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                account_id INTEGER NOT NULL,
                model_name TEXT NOT NULL,
                table_name TEXT NOT NULL,
                local_id INTEGER NOT NULL,
                odoo_record_id INTEGER,
                operation TEXT NOT NULL DEFAULT 'upsert',
                status TEXT NOT NULL DEFAULT 'pending'
            )
        """)
        cur.execute("""
            INSERT INTO project_task_app (name, account_id, last_modified, status, has_draft, odoo_record_id)
            VALUES ('Old Server Name', 1, '2026-12-01 09:00:00', 'synced', 1, 700)
        """)
        conn.commit()
        conn.close()

        monkeypatch.setattr(
            sync_from_odoo,
            "load_field_mapping",
            lambda m, cfg: {"id": "odoo_record_id", "name": "name", "write_date": "last_modified"},
        )

        fetched = sync_from_odoo.process_odoo_records(
            records=[{"id": 700, "name": "Updated On Odoo", "write_date": "2026-12-10 12:00:00"}],
            table_name="project_task_app",
            model_name="project.task",
            account_id=1,
            config_path="unused.json",
            db_path=db_path,
        )
        assert 700 in fetched

        conn = sqlite3.connect(db_path)
        cur = conn.cursor()
        cur.execute("SELECT name, has_draft FROM project_task_app WHERE odoo_record_id = 700")
        row = cur.fetchone()
        conn.close()

        assert row == ("Updated On Odoo", 1)





