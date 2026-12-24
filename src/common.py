# -*- coding: utf-8 -*-
# MIT License
#
# Copyright (c) 2025 CIT-Services
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.

from datetime import datetime, timedelta, timezone
import json
import sqlite3
import time
import threading
import os
from pathlib import Path
from logger import setup_logger

log = setup_logger()

# Optional: Global lock if multithreaded write access is expected
db_lock = threading.Lock()
_wal_initialized_dbs = set()
_schema_memory_cache = {}
_schema_cache_lock = threading.Lock()


def open_db_connection(db_path, timeout=10.0, enable_wal=True):
    """Open a SQLite connection configured with busy_timeout and WAL mode."""
    conn = sqlite3.connect(db_path, timeout=timeout, check_same_thread=False)
    try:
        conn.execute("PRAGMA busy_timeout = 5000")
        if enable_wal and db_path != ":memory:":
            resolved = str(Path(db_path).resolve()) if db_path else db_path
            if resolved not in _wal_initialized_dbs:
                conn.execute("PRAGMA journal_mode = WAL")
                _wal_initialized_dbs.add(resolved)
    except Exception as pragma_err:
        log.debug(f"[DB] PRAGMA configuration skipped for {db_path}: {pragma_err}")
    return conn


def ensure_sync_schema(db_path):
    """
    Ensure sync_queue, cached_model_schemas, and optimistic-lock columns exist.
    Safe and idempotent for Python-first test databases or older schemas.
    """
    with db_lock:
        conn = open_db_connection(db_path)
        try:
            cur = conn.cursor()
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS sync_queue (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    account_id INTEGER NOT NULL,
                    model_name TEXT NOT NULL,
                    table_name TEXT NOT NULL,
                    local_id INTEGER NOT NULL,
                    odoo_record_id INTEGER,
                    operation TEXT NOT NULL DEFAULT 'upsert',
                    dirty_fields TEXT,
                    base_write_date TEXT,
                    queued_seq INTEGER DEFAULT 0,
                    status TEXT NOT NULL DEFAULT 'pending',
                    retry_count INTEGER DEFAULT 0,
                    next_retry_at TEXT,
                    last_error TEXT,
                    created_at TEXT DEFAULT (datetime('now')),
                    updated_at TEXT DEFAULT (datetime('now')),
                    UNIQUE (account_id, model_name, local_id)
                )
                """
            )
            cur.execute(
                """
                CREATE INDEX IF NOT EXISTS idx_sync_queue_pending
                ON sync_queue (account_id, status, next_retry_at)
                """
            )
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS cached_model_schemas (
                    account_id INTEGER NOT NULL,
                    model_name TEXT NOT NULL,
                    fields_json TEXT NOT NULL,
                    fetched_at TEXT NOT NULL,
                    PRIMARY KEY (account_id, model_name)
                )
                """
            )
            for tbl in (
                "project_project_app",
                "project_task_app",
                "account_analytic_line_app",
                "mail_activity_app",
                "project_update_app",
            ):
                cur.execute(f"PRAGMA table_info({tbl})")
                cols = {row[1] for row in cur.fetchall()}
                if cols:
                    if "base_write_date" not in cols:
                        cur.execute(f"ALTER TABLE {tbl} ADD COLUMN base_write_date TEXT")
                    if "mutation_seq" not in cols:
                        cur.execute(f"ALTER TABLE {tbl} ADD COLUMN mutation_seq INTEGER DEFAULT 0")
            conn.commit()
        finally:
            conn.close()


def _schema_cache_key(db_path, account_id, model_name):
    resolved = str(Path(db_path).resolve()) if db_path and db_path != ":memory:" else str(db_path)
    return (resolved, int(account_id) if account_id is not None else -1, model_name)


def get_cached_model_schema(db_path, account_id, model_name, max_age_hours=24):
    """
    Return cached Odoo field metadata dict ({field_name: {'type': ...}}) if fresh,
    checking in-memory cache first and SQLite cached_model_schemas second.
    """
    if not db_path or db_path == ":memory:" or account_id is None:
        return None

    key = _schema_cache_key(db_path, account_id, model_name)
    now_utc = datetime.now(timezone.utc)
    max_age = timedelta(hours=max_age_hours)

    with _schema_cache_lock:
        cached_entry = _schema_memory_cache.get(key)
        if cached_entry is not None:
            fields_dict, fetched_dt = cached_entry
            if now_utc - fetched_dt < max_age:
                return fields_dict
            _schema_memory_cache.pop(key, None)

    try:
        rows = safe_sql_execute(
            db_path,
            "SELECT fields_json, fetched_at FROM cached_model_schemas WHERE account_id = ? AND model_name = ? LIMIT 1",
            (int(account_id), model_name),
            fetch=True,
            commit=False,
        )
        if rows and len(rows) > 0:
            fields_json, fetched_at_str = rows[0]
            if fetched_at_str:
                fetched_dt = datetime.fromisoformat(fetched_at_str.replace("Z", "+00:00"))
                if fetched_dt.tzinfo is None:
                    fetched_dt = fetched_dt.replace(tzinfo=timezone.utc)
                if now_utc - fetched_dt < max_age:
                    fields_dict = json.loads(fields_json)
                    if isinstance(fields_dict, dict) and fields_dict:
                        with _schema_cache_lock:
                            _schema_memory_cache[key] = (fields_dict, fetched_dt)
                        return fields_dict
    except Exception as e:
        log.debug(f"[SCHEMA_CACHE] Read miss/skip for {model_name}: {e}")
    return None


def save_cached_model_schema(db_path, account_id, model_name, fields_dict):
    """Persist Odoo fields_get metadata dict into memory and cached_model_schemas."""
    if not fields_dict or not isinstance(fields_dict, dict):
        return
    if not db_path or db_path == ":memory:" or account_id is None:
        return

    now_utc = datetime.now(timezone.utc)
    now_str = now_utc.strftime("%Y-%m-%dT%H:%M:%SZ")
    key = _schema_cache_key(db_path, account_id, model_name)

    with _schema_cache_lock:
        _schema_memory_cache[key] = (fields_dict, now_utc)

    try:
        ensure_sync_schema(db_path)
        safe_sql_execute(
            db_path,
            "INSERT OR REPLACE INTO cached_model_schemas (account_id, model_name, fields_json, fetched_at) VALUES (?, ?, ?, ?)",
            (int(account_id), model_name, json.dumps(fields_dict), now_str),
            commit=True,
        )
    except Exception as e:
        log.debug(f"[SCHEMA_CACHE] Save skipped for {model_name}: {e}")


def invalidate_cached_model_schema(db_path, account_id=None, model_name=None):
    """Invalidate cached model schema from memory and SQLite."""
    with _schema_cache_lock:
        resolved = str(Path(db_path).resolve()) if db_path and db_path != ":memory:" else str(db_path)
        keys_to_remove = [
            k for k in _schema_memory_cache
            if k[0] == resolved
            and (account_id is None or k[1] == int(account_id))
            and (model_name is None or k[2] == model_name)
        ]
        for k in keys_to_remove:
            _schema_memory_cache.pop(k, None)

    if not db_path or db_path == ":memory:":
        return
    try:
        if account_id is not None and model_name is not None:
            safe_sql_execute(
                db_path,
                "DELETE FROM cached_model_schemas WHERE account_id = ? AND model_name = ?",
                (int(account_id), model_name),
            )
        elif account_id is not None:
            safe_sql_execute(
                db_path,
                "DELETE FROM cached_model_schemas WHERE account_id = ?",
                (int(account_id),),
            )
        elif model_name is not None:
            safe_sql_execute(
                db_path,
                "DELETE FROM cached_model_schemas WHERE model_name = ?",
                (model_name,),
            )
        else:
            safe_sql_execute(db_path, "DELETE FROM cached_model_schemas")
    except Exception as e:
        log.debug(f"[SCHEMA_CACHE] Invalidate skipped: {e}")


def safe_sql_execute(
    db_path,
    sql,
    values=(),
    retries=5,
    delay=0.2,
    commit=True,
    fetch=False,
    many=False,
):
    """
    Execute SQL statements safely with automatic retry on database locks.
    
    Args:
        db_path (str): Path to the SQLite database file
        sql (str): SQL statement to execute
        values (tuple): Parameter values for the SQL statement
        retries (int): Number of retry attempts on database lock, defaults to 5
        delay (float): Delay in seconds between retry attempts, defaults to 0.2
        commit (bool): Whether to commit the transaction, defaults to True
        fetch (bool): Whether to fetch and return results, defaults to False
        many (bool): Whether to use executemany for bulk operations, defaults to False
        
    Returns:
        list or None: Query results if fetch=True, None otherwise
        
    Raises:
        sqlite3.OperationalError: If database remains locked after all retries
        Exception: For other database-related errors
        
    Note:
        Uses thread-safe database access with global lock to prevent concurrency issues.
        Automatically retries on database lock errors with exponential backoff.
    """
    for attempt in range(retries):
        try:
            with db_lock:  # Ensures thread-safe access
                conn = open_db_connection(db_path)
                cursor = conn.cursor()
                if many:
                    cursor.executemany(sql, values)
                else:
                    cursor.execute(sql, values)

                result = cursor.fetchall() if fetch else None

                if commit:
                    conn.commit()
                conn.close()
                return result

        except sqlite3.OperationalError as e:
            if "locked" in str(e).lower() and attempt < retries - 1:
                log.debug("database is locked, delaying")
                time.sleep(delay * (attempt + 1))
                continue
            raise e
        except Exception as e:
            raise e


def sanitize_datetime(value):
    """
    Sanitize and validate datetime string values for database storage.
    
    Args:
        value: Input value to sanitize (typically string)
        
    Returns:
        str or None: Valid ISO format datetime string if input is valid, None otherwise
        
    Note:
        Validates datetime strings by attempting to parse them with fromisoformat().
        Returns None for invalid dates, empty strings, or "0" values.
    """
    try:
        if isinstance(value, str) and value.strip() and value != "0":
            # Try parsing to validate
            datetime.fromisoformat(value)
            return value
    except Exception:
        pass
    return None  # Invalid datetime replaced with NULL


def check_table_exists(db_path, table_name):
    """
    Check if a specific table exists in the SQLite database.
    
    Args:
        db_path (str): Path to the SQLite database file
        table_name (str): Name of the table to check for
        
    Returns:
        bool: True if table exists, False otherwise
        
    Note:
        Queries sqlite_master table to get list of all tables.
        Prints debug information about available tables.
    """
    try:
        conn = sqlite3.connect(db_path)
        cursor = conn.cursor()
        cursor.execute("SELECT name FROM sqlite_master WHERE type='table';")
        tables = [row[0] for row in cursor.fetchall()]
        print(f"[DEBUG] Tables in DB: {tables}")
        conn.close()
        return table_name in tables
    except Exception as e:
        print(f"[ERROR] Failed to inspect DB: {e}")
        return False


def write_sync_report_to_db(db_path, account_id, status, message=""):
    """
    Write synchronization report to the database with current status and logs.
    
    Args:
        db_path (str): Path to the SQLite database file
        account_id (int): Account ID associated with the sync operation
        status (str): Current sync status (e.g., "In Progress", "Successful", "Failed")
        message (str): Additional message or description, defaults to empty string
        
    Note:
        Creates sync_report table if it doesn't exist.
        Deletes previous sync reports for the same account_id before inserting new one.
        Stores JSON log output from the logger as the message field.
        Uses UTC timestamp in ISO format with 'Z' suffix.
    """
    log_output = log.json_handler.get_json_string()
    conn = sqlite3.connect(db_path)
    cursor = conn.cursor()

    # Ensure table exists
    cursor.execute(
        """
        CREATE TABLE IF NOT EXISTS sync_report (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            status TEXT,
            account_id INTEGER,
            timestamp TEXT,
            message TEXT
        )
    """
    )

    cursor.execute(
            "DELETE FROM sync_report WHERE account_id = ?",
            (account_id,)
        )

    # Insert report
    cursor.execute(
        """
        INSERT INTO sync_report (status, account_id, timestamp, message)
        VALUES (?, ?, ?, ?)
    """,
        (status, account_id, datetime.utcnow().isoformat() + "Z", log_output),
    )

    conn.commit()
    conn.close()


def _normalize_notification_identity_value(value):
    """Normalize payload identifiers for duplicate detection."""
    if value in (None, "", 0, "0"):
        return None
    if isinstance(value, bool):
        return None
    try:
        return int(value)
    except (TypeError, ValueError):
        text = str(value).strip()
        return text or None


def _extract_notification_identity(payload):
    """Extract a stable per-record identity from a notification payload."""
    if not isinstance(payload, dict):
        return None

    for key in ("odoo_record_id", "record_id", "id"):
        normalized = _normalize_notification_identity_value(payload.get(key))
        if normalized is not None:
            return f"{key}:{normalized}"

    return None

def add_notification(db_path, account_id, notif_type, message, payload, panel_invoked=0):
    """
    Insert a notification record into the notification table.

    Args:
        db_path (str): Path to the SQLite database file
        account_id (int): The account associated with this notification
        notif_type (str): Type of notification ('Activity', 'Task', 'Project', 'Timesheet', 'Sync')
        message (str): The main message body of the notification
        payload (dict or list): Any JSON-serializable metadata payload
        panel_invoked (int|bool): Whether this notification has already been
            invoked to the system panel (1) or is still deferred (0)

    Note:
        Creates notification table if it doesn't exist with proper schema constraints.
        Sets read_status to 0 (unread) by default.
        Stores payload as JSON string and adds UTC timestamp.
        Uses safe_sql_execute for thread-safe database operations.
        Prevents duplicate notifications with same message within 60 seconds.
    """
    # Ensure table exists
    create_table_sql = """
        CREATE TABLE IF NOT EXISTS notification (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            account_id INTEGER,
            timestamp TEXT DEFAULT (datetime('now')),
            message TEXT NOT NULL,
            type TEXT CHECK(type IN ('Activity', 'Task', 'Project', 'ProjectUpdate', 'Timesheet', 'Sync')),
            payload TEXT NOT NULL,
            read_status INTEGER DEFAULT 0,
            panel_invoked INTEGER DEFAULT 0
        )
    """

    safe_sql_execute(db_path, create_table_sql)

    try:
        conn = sqlite3.connect(db_path)
        cursor = conn.cursor()
        cursor.execute(
            """
            SELECT message, payload
            FROM notification
            WHERE account_id = ? AND type = ? AND read_status = 0
            """,
            (account_id, notif_type)
        )
        unread_rows = cursor.fetchall()
        conn.close()

        incoming_identity = _extract_notification_identity(payload)
        incoming_message = (message or "").strip()

        for existing_message, existing_payload_json in unread_rows:
            if incoming_identity is not None:
                try:
                    existing_payload = json.loads(existing_payload_json) if existing_payload_json else {}
                except Exception:
                    existing_payload = {}

                if _extract_notification_identity(existing_payload) == incoming_identity:
                    return
            elif (existing_message or "").strip() == incoming_message:
                return
    except Exception as e:
        # If check fails, proceed with insert (better to have duplicate than miss notification)
        pass

    insert_sql = """
        INSERT INTO notification (account_id, timestamp, message, type, payload, read_status, panel_invoked)
        VALUES (?, ?, ?, ?, ?, 0, ?)
    """

    timestamp = datetime.utcnow().isoformat() + "Z"
    payload_json = json.dumps(payload)

    # Auto-expire old Sync notifications (older than 72 hours)
    # This prevents indefinite accumulation of stale sync errors
    if notif_type == "Sync":
        try:
            expire_sql = """
                DELETE FROM notification 
                WHERE type = 'Sync' AND read_status = 0 
                AND timestamp < datetime('now', '-72 hours')
            """
            safe_sql_execute(db_path, expire_sql)
        except Exception:
            pass  # Don't fail the insert if cleanup fails

    try:
        safe_sql_execute(
            db_path,
            insert_sql,
            (account_id, timestamp, message, notif_type, payload_json, 1 if panel_invoked else 0)
        )
    except sqlite3.OperationalError as e:
        # Upgrade path: old databases may not yet include panel_invoked.
        if "no column named panel_invoked" in str(e).lower():
            safe_sql_execute(
                db_path,
                "ALTER TABLE notification ADD COLUMN panel_invoked INTEGER DEFAULT 0"
            )
            safe_sql_execute(
                db_path,
                insert_sql,
                (account_id, timestamp, message, notif_type, payload_json, 1 if panel_invoked else 0)
            )
        else:
            raise


def clear_sync_notifications(db_path, account_id, model_name=None):
    """
    Clear unread Sync error notifications for an account after a successful sync.
    
    When a model syncs successfully, any previous error notifications for that
    model+account should be removed so users don't see stale errors.
    
    Args:
        db_path (str): Path to the SQLite database file
        account_id (int): The account ID to clear notifications for
        model_name (str, optional): Odoo model name (e.g. 'project.task').
            If provided, only clears notifications matching that model.
            If None, clears ALL Sync notifications for the account.
    """
    try:
        if model_name:
            # Build a label matching the notification message format:
            # "Sync failed for Project Task on MTG: ..." or "Failed to sync project.task: ..."
            model_label = model_name.replace('.', ' ').title()  # e.g. "Project Task"
            
            # Delete notifications that match either format
            delete_sql = """
                DELETE FROM notification 
                WHERE account_id = ? AND type = 'Sync' AND read_status = 0
                AND (message LIKE ? OR message LIKE ? OR message LIKE ?)
            """
            safe_sql_execute(
                db_path, delete_sql,
                (account_id,
                 f"%{model_label}%",        # "Sync failed for Project Task on ..."
                 f"%{model_name}%",          # "Failed to sync project.task: ..."
                 f"%{model_name.replace('.', '_')}_app%")  # "Failed to fetch local records from 'project_task_app'"
            )
        else:
            # Clear all Sync notifications for this account
            delete_sql = """
                DELETE FROM notification 
                WHERE account_id = ? AND type = 'Sync' AND read_status = 0
            """
            safe_sql_execute(db_path, delete_sql, (account_id,))
        
        log.info(f"[NOTIFY] Cleared sync error notifications for account {account_id}" +
                 (f" model {model_name}" if model_name else ""))
    except Exception as e:
        log.warning(f"[NOTIFY] Failed to clear sync notifications: {e}")


# =============================================================================
# TIMEZONE AND NOTIFICATION SCHEDULE UTILITIES
# =============================================================================

def get_system_timezone():
    """
    Get the system's current timezone.
    
    Returns:
        str: Timezone name (e.g., "America/New_York") or "UTC" if detection fails
    """
    import os
    import subprocess
    
    try:
        # Primary method: Use timedatectl (most reliable on Ubuntu Touch/Linux)
        # This correctly detects the timezone even when /etc/timezone is wrong
        try:
            result = subprocess.run(
                ['timedatectl', 'show', '--value', '-p', 'Timezone'],
                capture_output=True, text=True, timeout=5
            )
            if result.returncode == 0 and result.stdout.strip():
                tz = result.stdout.strip()
                if tz and tz != "n/a":
                    log.debug(f"[COMMON] Timezone from timedatectl: {tz}")
                    return tz
        except (FileNotFoundError, subprocess.TimeoutExpired, PermissionError, OSError):
            pass  # timedatectl not available or restricted by AppArmor, try other methods
        
        # Secondary: Try to read from /etc/localtime symlink resolving full canonical path
        if os.path.exists('/etc/localtime'):
            real_target = os.path.realpath('/etc/localtime')
            if 'zoneinfo/' in real_target:
                parts = real_target.split('zoneinfo/')
                if len(parts) > 1:
                    return parts[1]
        
        # Tertiary: Try to read from /etc/timezone (may be outdated on Ubuntu Touch)
        if os.path.exists('/etc/timezone'):
            with open('/etc/timezone', 'r') as f:
                tz = f.read().strip()
                # Skip if it's just "Etc/UTC" as this is often a default/wrong value
                if tz and tz not in ("Etc/UTC", "UTC"):
                    return tz
        
        # Fallback: try using Python's time module
        import time
        tz_name = time.tzname[0]
        if tz_name:
            return tz_name
            
    except Exception as e:
        log.warning(f"[COMMON] Failed to detect system timezone: {e}")
    
    return "UTC"


def get_current_time_in_timezone(timezone_str):
    """
    Get the current time in a specific timezone.
    
    Args:
        timezone_str: Timezone string (e.g., "America/New_York", "Europe/London")
        
    Returns:
        datetime: Current time in the specified timezone, or UTC if timezone is invalid
    """
    from datetime import timezone as tz
    
    try:
        # Try using zoneinfo (Python 3.9+)
        try:
            from zoneinfo import ZoneInfo
            now = datetime.now(ZoneInfo(timezone_str))
            return now
        except ImportError:
            pass
        
        # Fallback: try using pytz if available
        try:
            import pytz
            tz_obj = pytz.timezone(timezone_str)
            now = datetime.now(tz_obj)
            return now
        except ImportError:
            pass
        
        # Last fallback: use local system time with timezone
        return datetime.now().astimezone()
        
    except Exception as e:
        log.error(f"[COMMON] Failed to get time in timezone {timezone_str}: {e}")
        return datetime.now().astimezone()


def parse_time_string(time_str):
    """
    Parse a time string in HH:MM format to hours and minutes.
    
    Args:
        time_str: Time string in "HH:MM" format
        
    Returns:
        tuple: (hour, minute) as integers, or (0, 0) if parsing fails
    """
    try:
        parts = time_str.strip().split(':')
        if len(parts) >= 2:
            hour = int(parts[0])
            minute = int(parts[1])
            # Validate ranges
            if 0 <= hour <= 23 and 0 <= minute <= 59:
                return (hour, minute)
    except Exception as e:
        log.warning(f"[COMMON] Failed to parse time string '{time_str}': {e}")
    
    return (0, 0)


def is_within_active_hours(timezone_str, active_start, active_end):
    """
    Check if the current time is within the user's active notification hours.
    
    This function supports schedules that wrap around midnight.
    For example, active_start="22:00" and active_end="06:00" means 
    notifications are allowed from 10 PM to 6 AM.
    
    Args:
        timezone_str: User's timezone (e.g., "America/New_York") or empty for system default
        active_start: Start time of active hours in "HH:MM" format
        active_end: End time of active hours in "HH:MM" format
        
    Returns:
        bool: True if current time is within active hours, False otherwise
    """
    try:
        # Get effective timezone
        effective_tz = timezone_str if timezone_str else get_system_timezone()
        
        # Get current time in user's timezone
        current_time = get_current_time_in_timezone(effective_tz)
        current_hour = current_time.hour
        current_minute = current_time.minute
        
        # Parse start and end times
        start_hour, start_minute = parse_time_string(active_start)
        end_hour, end_minute = parse_time_string(active_end)
        
        # Convert to minutes since midnight for easier comparison
        current_mins = current_hour * 60 + current_minute
        start_mins = start_hour * 60 + start_minute
        end_mins = end_hour * 60 + end_minute
        
        # Handle normal case (start < end) and overnight case (start > end)
        if start_mins <= end_mins:
            # Normal case: e.g., 09:00 to 18:00
            is_active = start_mins <= current_mins <= end_mins
        else:
            # Overnight case: e.g., 22:00 to 06:00
            # Active if current time is after start OR before end
            is_active = current_mins >= start_mins or current_mins <= end_mins
        
        log.debug(f"[COMMON] Active hours check: tz={effective_tz}, current={current_hour:02d}:{current_minute:02d}, "
                  f"range={active_start}-{active_end}, is_active={is_active}")
        
        return is_active
        
    except Exception as e:
        log.error(f"[COMMON] Failed to check active hours: {e}")
        # On error, default to allowing notifications
        return True


def get_notification_schedule_settings(db_path):
    """
    Get all notification schedule settings from the database.
    
    Args:
        db_path: Path to the SQLite database
        
    Returns:
        dict: Settings with keys:
            - notifications_enabled (bool): Master notification toggle
            - schedule_enabled (bool): Whether notification scheduling is enabled
            - timezone (str): User's preferred timezone
            - active_start (str): Start of active hours in HH:MM format
            - active_end (str): End of active hours in HH:MM format
            - working_days (list[int]): List of working day numbers (0=Sun,1=Mon,...,6=Sat)
    """
    from config import get_setting, DEFAULT_SETTINGS
    
    try:
        notifications_enabled = get_setting(db_path, "notifications_enabled",
                                            DEFAULT_SETTINGS.get("notifications_enabled", "true"))
        schedule_enabled = get_setting(db_path, "notification_schedule_enabled", 
                                        DEFAULT_SETTINGS.get("notification_schedule_enabled", "false"))
        timezone = get_setting(db_path, "notification_timezone", 
                               DEFAULT_SETTINGS.get("notification_timezone", ""))
        active_start = get_setting(db_path, "notification_active_start", 
                                   DEFAULT_SETTINGS.get("notification_active_start", "09:00"))
        active_end = get_setting(db_path, "notification_active_end", 
                                 DEFAULT_SETTINGS.get("notification_active_end", "18:00"))
        working_days_str = get_setting(db_path, "notification_working_days",
                                       DEFAULT_SETTINGS.get("notification_working_days", "1,2,3,4,5"))
        
        # Parse working days CSV string to list of ints
        try:
            working_days = [int(d.strip()) for d in working_days_str.split(",") if d.strip()]
        except (ValueError, AttributeError):
            working_days = [1, 2, 3, 4, 5]  # Default Mon-Fri
        
        return {
            "notifications_enabled": notifications_enabled.lower() == "true",
            "schedule_enabled": schedule_enabled.lower() == "true",
            "timezone": timezone,
            "active_start": active_start,
            "active_end": active_end,
            "working_days": working_days
        }
    except Exception as e:
        log.error(f"[COMMON] Failed to get notification schedule settings: {e}")
        return {
            "notifications_enabled": True,
            "schedule_enabled": False,
            "timezone": "",
            "active_start": "09:00",
            "active_end": "18:00",
            "working_days": [1, 2, 3, 4, 5]
        }


def should_send_notification(db_path):
    """
    Determine if a notification should be sent based on current schedule settings.
    
    Checks:
    1. Whether notifications are enabled (master toggle)
    2. If scheduling is enabled, whether the current day is a working day
    3. If scheduling is enabled, whether the current time falls within active hours
    
    Args:
        db_path: Path to the SQLite database
        
    Returns:
        tuple: (should_send: bool, reason: str)
            - should_send: True if notification should be sent
            - reason: Human-readable explanation for the decision
    """
    try:
        settings = get_notification_schedule_settings(db_path)
        
        # Check master notification toggle first
        if not settings["notifications_enabled"]:
            return (False, "Notifications are disabled by user")
        
        # If scheduling is disabled, always send notifications
        if not settings["schedule_enabled"]:
            return (True, "Notification scheduling is disabled")
        
        # Get effective timezone and current time for day-of-week check
        effective_tz = settings["timezone"] if settings["timezone"] else get_system_timezone()
        current_time = get_current_time_in_timezone(effective_tz)
        
        # Check if today is a working day
        # Python weekday(): Mon=0..Sun=6 -> We store as 0=Sun,1=Mon,...,6=Sat
        # Convert Python weekday to our format: (py_weekday + 1) % 7 maps Mon=1,Tue=2,...,Sun=0
        py_weekday = current_time.weekday()  # Mon=0, Tue=1, ..., Sun=6
        our_day = (py_weekday + 1) % 7       # Sun=0, Mon=1, ..., Sat=6
        
        if our_day not in settings["working_days"]:
            day_names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
            working_day_names = [day_names[d] for d in sorted(settings["working_days"]) if 0 <= d <= 6]
            return (False, f"Today is {day_names[our_day]}, not a working day. "
                          f"Working days: {', '.join(working_day_names)}")
        
        # Check if current time is within active hours
        is_active = is_within_active_hours(
            settings["timezone"],
            settings["active_start"],
            settings["active_end"]
        )
        
        if is_active:
            return (True, f"Current time is within active hours ({settings['active_start']}-{settings['active_end']})")
        else:
            return (False, f"Outside active hours. Current time: {current_time.strftime('%H:%M')} ({effective_tz}), "
                          f"Active: {settings['active_start']}-{settings['active_end']}")
        
    except Exception as e:
        log.error(f"[COMMON] Error checking notification schedule: {e}")
        # On error, default to sending notifications
        return (True, f"Error checking schedule: {e}")


def get_record_display_name(record, model_name=None):
    """Return a concise identifier string for a record dictionary."""
    record_id = record.get("id") or record.get("odoo_record_id") or "unknown"
    odoo_id = record.get("odoo_record_id")

    name = None
    for field in ("name", "summary", "display_name", "title", "subject"):
        if record.get(field):
            name = record.get(field)
            break

    if name and odoo_id:
        return f"'{name}' (local_id={record_id}, odoo_id={odoo_id})"
    if name:
        return f"'{name}' (id={record_id})"
    if odoo_id:
        return f"id={record_id}, odoo_id={odoo_id}"
    return f"id={record_id}"


def load_field_mapping(model_name, config_path="field_config.json"):
    """Load Odoo-to-SQLite field mapping for a model from JSON config."""
    current_dir = Path(__file__).parent.resolve()
    full_path = current_dir / config_path
    try:
        with open(full_path, "r") as f:
            mapping = json.load(f)
        return mapping.get(model_name, {})
    except Exception as e:
        log.debug(f"[ERROR] Failed to load field mapping for '{model_name}' at {full_path}: {e}")
        try:
            log.debug(f"[DEBUG] Contents of {current_dir}: {os.listdir(current_dir)}")
        except Exception as dir_err:
            log.debug(f"[ERROR] Failed to list contents of {current_dir}: {dir_err}")
        return {}
