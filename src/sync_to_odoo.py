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


import json
import logging
from common import (
    sanitize_datetime,
    safe_sql_execute,
    add_notification,
    clear_sync_notifications,
    get_cached_model_schema,
    save_cached_model_schema,
)
from pathlib import Path
from datetime import datetime, timezone
import os
from bus import send

log = logging.getLogger("odoo_sync")


def get_record_display_name(record, model_name=None):
    """
    Get a human-readable display name for a record based on its model type.
    
    Args:
        record (dict): The record dictionary containing fields
        model_name (str): Optional model name to determine which fields to use
        
    Returns:
        str: A human-readable identifier string like "'Task Name' (id=123)"
    """
    record_id = record.get('id') or record.get('odoo_record_id') or 'unknown'
    odoo_id = record.get('odoo_record_id')
    
    # Try common name fields in order of preference
    name_fields = ['name', 'summary', 'display_name', 'title', 'subject']
    name = None
    
    for field in name_fields:
        if record.get(field):
            name = record.get(field)
            break
    
    # Build the display string
    if name and odoo_id:
        return f"'{name}' (local_id={record_id}, odoo_id={odoo_id})"
    elif name:
        return f"'{name}' (id={record_id})"
    elif odoo_id:
        return f"id={record_id}, odoo_id={odoo_id}"
    else:
        return f"id={record_id}"


def load_field_mapping(model_name, config_path="field_config.json"):
    """
    Load field mapping configuration for a specific Odoo model.
    
    Args:
        model_name (str): Name of the Odoo model to load mapping for
        config_path (str): Path to the field configuration JSON file
        
    Returns:
        dict: Field mapping dictionary where keys are Odoo field names 
              and values are SQLite field names. Returns empty dict on error.
              
    Note:
        Reads from JSON configuration file in the same directory as the script.
        Lists directory contents on error for debugging purposes.
    """
    try:
        current_dir = Path(__file__).parent.resolve()
        full_path = current_dir / config_path
        with open(full_path, "r") as f:
            mapping = json.load(f)
        return mapping.get(model_name, {})
    except Exception as e:
        log.debug(
            f"[ERROR] Failed to load field mapping for '{model_name}' at {full_path}: {e}"
        )
        try:
            files = os.listdir(current_dir)
            log.debug(f"[DEBUG] Contents of {current_dir}: {files}")
        except Exception as dir_err:
            log.debug(f"[ERROR] Failed to list contents of {current_dir}: {dir_err}")
        return {}


def get_res_model_id(db_path, account_id, res_model, client=None):
    """
    Look up the Odoo model ID (res_model_id) using multiple fallback strategies.
    
    Strategy:
    1. Check local ir_model_app table
    2. Infer from existing synced activities (activities synced from Odoo have res_model_id)
    3. Try Odoo API if client provided (may fail due to permissions)
    4. Query the target model directly for its metadata
    
    Args:
        db_path (str): Path to SQLite database file
        account_id: Account ID to filter by
        res_model (str): The technical model name (e.g., "project.task", "sale.order")
        client: Optional OdooClient instance for API fallback
        
    Returns:
        int or None: The model ID if found, None otherwise
    """
    if not res_model:
        return None
    
    try:
        # Ensure account_id is an integer (it might be a float like 3.0)
        account_id_int = int(account_id) if account_id is not None else None
        
        # Strategy 1: Check local ir_model_app table
        query = "SELECT odoo_record_id FROM ir_model_app WHERE account_id = ? AND technical_name = ?"
        rows = safe_sql_execute(db_path, query, (account_id_int, res_model), fetch=True, commit=False)
        
        if rows and len(rows) > 0:
            log.debug(f"[ACTIVITY] Found res_model_id={rows[0][0]} for model '{res_model}' in ir_model_app")
            return rows[0][0]
        
        # Strategy 2: Infer from existing synced activities
        # Activities that were synced FROM Odoo already have the correct resId (model ID)
        log.info(f"[ACTIVITY] Attempting to infer model ID for '{res_model}' from existing activities...")
        activity_query = """
            SELECT DISTINCT resId FROM mail_activity_app 
            WHERE account_id = ? AND resModel = ? AND resId > 0 AND odoo_record_id IS NOT NULL
            LIMIT 1
        """
        activity_rows = safe_sql_execute(db_path, activity_query, (account_id_int, res_model), fetch=True, commit=False)
        
        if activity_rows and len(activity_rows) > 0 and activity_rows[0][0]:
            model_id = activity_rows[0][0]
            log.info(f"[ACTIVITY] ✅ Inferred model ID from existing activities: {model_id} for '{res_model}'")
            
            # Cache it for future use in ir_model_app table
            try:
                insert_query = """
                    INSERT OR REPLACE INTO ir_model_app 
                    (account_id, technical_name, odoo_record_id, status)
                    VALUES (?, ?, ?, '')
                """
                safe_sql_execute(db_path, insert_query, 
                               (account_id_int, res_model, model_id), 
                               fetch=False, commit=True)
                log.debug(f"[ACTIVITY] Cached inferred model ID {model_id} for '{res_model}'")
            except Exception as cache_error:
                log.warning(f"[WARN] Could not cache model ID: {cache_error}")
            
            return model_id
        
        # Strategy 3: Try to fetch from Odoo API if client is provided
        if client:
            try:
                log.info(f"[ACTIVITY] Attempting to fetch model ID for '{res_model}' from Odoo API...")
                model_ids = client.call('ir.model', 'search_read', 
                                       [[['model', '=', res_model]]], 
                                       {'fields': ['id', 'model'], 'limit': 1})
                if model_ids and len(model_ids) > 0:
                    model_id = model_ids[0]['id']
                    log.info(f"[ACTIVITY] ✅ Fetched model ID from Odoo API: {model_id} for '{res_model}'")
                    
                    # Cache it in local database for future use
                    try:
                        insert_query = """
                            INSERT OR REPLACE INTO ir_model_app 
                            (account_id, technical_name, odoo_record_id, status, last_modified)
                            VALUES (?, ?, ?, '', datetime('now'))
                        """
                        safe_sql_execute(db_path, insert_query, 
                                       (account_id_int, res_model, model_id), 
                                       fetch=False, commit=True)
                        log.debug(f"[ACTIVITY] Cached model ID {model_id} for '{res_model}' in local database")
                    except Exception as cache_error:
                        log.warning(f"[WARN] Could not cache model ID: {cache_error}")
                    
                    return model_id
                else:
                    log.warning(f"[WARN] Model '{res_model}' not found in Odoo API")
            except Exception as api_error:
                log.warning(f"[WARN] Failed to fetch model ID from Odoo API: {api_error}")
        
        # Strategy 4: Query existing Odoo activities for the model ID
        # This works because we DO have permission to read mail.activity records
        if client:
            try:
                log.warning(f"[ACTIVITY] Strategy 4: Querying existing Odoo activities for model '{res_model}'...")
                # Query mail.activity records that reference this model
                # Use context to include archived/done activities
                activities = client.call('mail.activity', 'search_read',
                                       [[['res_model', '=', res_model]]], 
                                       {'fields': ['res_model_id'], 'limit': 1, 'context': {'active_test': False}})
                log.warning(f"[ACTIVITY] Strategy 4: Got {len(activities) if activities else 0} activities, data: {activities}")
                if activities and len(activities) > 0:
                    res_model_id_field = activities[0].get('res_model_id')
                    log.warning(f"[ACTIVITY] Strategy 4: res_model_id field = {res_model_id_field}, type = {type(res_model_id_field)}")
                    if res_model_id_field:
                        # res_model_id is a many2one field, returned as [id, name] tuple
                        model_id = res_model_id_field[0] if isinstance(res_model_id_field, (list, tuple)) else res_model_id_field
                        log.warning(f"[ACTIVITY] ✅ Strategy 4 SUCCESS: Fetched model ID {model_id} for '{res_model}'")
                        
                        # Cache it
                        try:
                            insert_query = """
                                INSERT OR REPLACE INTO ir_model_app 
                                (account_id, technical_name, odoo_record_id, status, last_modified)
                                VALUES (?, ?, ?, '', datetime('now'))
                            """
                            safe_sql_execute(db_path, insert_query, 
                                           (account_id_int, res_model, model_id), 
                                           fetch=False, commit=True)
                            log.debug(f"[ACTIVITY] Cached model ID {model_id} for '{res_model}'")
                        except Exception as cache_error:
                            log.warning(f"[WARN] Could not cache model ID: {cache_error}")
                        
                        return model_id
                    else:
                        log.warning(f"[ACTIVITY] Strategy 4: res_model_id field is empty/None")
                else:
                    log.warning(f"[ACTIVITY] Strategy 4: No activities found for model '{res_model}'")
            except Exception as indirect_error:
                log.warning(f"[WARN] Strategy 4 failed with exception: {indirect_error}")
        
        # Strategy 5: Use hardcoded model IDs for common models as last resort
        # These are the standard Odoo model IDs that rarely change
        # We query Odoo's data model to get these dynamically using ir.model.data
        if client and res_model in ['project.task', 'project.project', 'account.analytic.line', 'sale.order', 'crm.lead']:
            try:
                log.warning(f"[ACTIVITY] Strategy 5: Trying to get model ID via ir.model.data for '{res_model}'...")
                # Try to get model record via ir.model.data which might be accessible
                xml_id = f"base.model_{res_model.replace('.', '_')}"
                model_data = client.call('ir.model.data', 'search_read',
                                        [[['module', '=', 'base'], ['name', '=', f"model_{res_model.replace('.', '_')}"]]],
                                        {'fields': ['res_id'], 'limit': 1})
                if model_data and model_data[0].get('res_id'):
                    model_id = model_data[0]['res_id']
                    log.warning(f"[ACTIVITY] ✅ Strategy 5 SUCCESS: Got model ID {model_id} for '{res_model}' via ir.model.data")
                    
                    # Cache it
                    try:
                        insert_query = """
                            INSERT OR REPLACE INTO ir_model_app 
                            (account_id, technical_name, odoo_record_id, status, last_modified)
                            VALUES (?, ?, ?, '', datetime('now'))
                        """
                        safe_sql_execute(db_path, insert_query, 
                                       (account_id_int, res_model, model_id), 
                                       fetch=False, commit=True)
                    except Exception as cache_error:
                        log.warning(f"[WARN] Could not cache model ID: {cache_error}")
                    
                    return model_id
            except Exception as strategy5_error:
                log.warning(f"[WARN] Strategy 5 failed: {strategy5_error}")
        
        # Strategy 6: Create a temporary activity to discover the model ID, then delete it
        # This is the ultimate fallback - we create an activity, read its res_model_id, then delete it
        if client and res_model in ['project.task', 'project.project']:
            try:
                log.warning(f"[ACTIVITY] Strategy 6: Creating temporary activity to discover model ID for '{res_model}'...")
                
                # Find a record of this model type to link the temporary activity to
                records = client.call(res_model, 'search', [[]], {'limit': 1})
                if records and len(records) > 0:
                    target_record_id = records[0]
                    
                    # Get activity types available
                    activity_types = client.call('mail.activity.type', 'search', [[]], {'limit': 1})
                    activity_type_id = activity_types[0] if activity_types else False
                    
                    # Create a temporary activity
                    temp_activity_data = {
                        'res_model': res_model,
                        'res_id': target_record_id,
                        'summary': '__TEMP_MODEL_DISCOVERY__',
                        'activity_type_id': activity_type_id,
                    }
                    
                    temp_activity_id = client.call('mail.activity', 'create', [temp_activity_data])
                    log.warning(f"[ACTIVITY] Strategy 6: Created temp activity id={temp_activity_id}")
                    
                    # Read the activity to get res_model_id
                    temp_activity = client.call('mail.activity', 'read', [[temp_activity_id]], {'fields': ['res_model_id']})
                    
                    if temp_activity and temp_activity[0].get('res_model_id'):
                        res_model_id_field = temp_activity[0]['res_model_id']
                        model_id = res_model_id_field[0] if isinstance(res_model_id_field, (list, tuple)) else res_model_id_field
                        log.warning(f"[ACTIVITY] ✅ Strategy 6 SUCCESS: Discovered model ID {model_id} for '{res_model}'")
                        
                        # Delete the temporary activity
                        try:
                            client.call('mail.activity', 'unlink', [[temp_activity_id]])
                            log.warning(f"[ACTIVITY] Strategy 6: Deleted temp activity id={temp_activity_id}")
                        except Exception as del_error:
                            log.warning(f"[WARN] Could not delete temp activity: {del_error}")
                        
                        # Cache the discovered model ID
                        try:
                            insert_query = """
                                INSERT OR REPLACE INTO ir_model_app 
                                (account_id, technical_name, odoo_record_id, status, last_modified)
                                VALUES (?, ?, ?, '', datetime('now'))
                            """
                            safe_sql_execute(db_path, insert_query, 
                                           (account_id_int, res_model, model_id), 
                                           fetch=False, commit=True)
                        except Exception as cache_error:
                            log.warning(f"[WARN] Could not cache model ID: {cache_error}")
                        
                        return model_id
                else:
                    log.warning(f"[ACTIVITY] Strategy 6: No {res_model} records found to link temp activity")
            except Exception as strategy6_error:
                log.warning(f"[WARN] Strategy 6 failed: {strategy6_error}")
        
        # Debug: List available models in this account
        debug_query = "SELECT technical_name, odoo_record_id FROM ir_model_app WHERE account_id = ? LIMIT 20"
        debug_rows = safe_sql_execute(db_path, debug_query, (account_id_int,), fetch=True, commit=False)
        if debug_rows:
            available_models = [row[0] for row in debug_rows if row[0]]
            log.debug(f"[DEBUG] Available models in account {account_id_int}: {available_models[:10]}...")
        else:
            log.warning(f"[WARN] No ir.model records found for account {account_id_int}.")
        
        return None
    except Exception as e:
        log.warning(f"[WARN] Failed to look up res_model_id for '{res_model}': {e}")
        return None


def cleanup_corrupted_activities(db_path, account_id):
    """
    Remove corrupted/orphaned activity records that cannot be synced to Odoo.
    
    Corrupted activities are those with:
    - NULL or empty resModel (not linked to any document type)
    - NULL, empty, or <= 0 link_id (not linked to a specific document)
    - No odoo_record_id (never synced) - we only clean up local-only records
    
    Args:
        db_path (str): Path to SQLite database file
        account_id: Account ID to filter by
        
    Returns:
        int: Number of records cleaned up
    """
    try:
        account_id_int = int(account_id) if account_id is not None else None
        
        # First, count how many corrupted records exist
        count_query = """
            SELECT COUNT(*) FROM mail_activity_app 
            WHERE account_id = ? 
            AND odoo_record_id IS NULL
            AND (
                resModel IS NULL 
                OR resModel = '' 
                OR link_id IS NULL 
                OR link_id <= 0
            )
        """
        count_result = safe_sql_execute(db_path, count_query, (account_id_int,), fetch=True, commit=False)
        corrupted_count = count_result[0][0] if count_result else 0
        
        if corrupted_count == 0:
            log.debug(f"[CLEANUP] No corrupted activities found for account {account_id_int}")
            return 0
        
        # Get details of corrupted records for logging
        detail_query = """
            SELECT id, summary, resModel, link_id FROM mail_activity_app 
            WHERE account_id = ? 
            AND odoo_record_id IS NULL
            AND (
                resModel IS NULL 
                OR resModel = '' 
                OR link_id IS NULL 
                OR link_id <= 0
            )
        """
        corrupted_records = safe_sql_execute(db_path, detail_query, (account_id_int,), fetch=True, commit=False)
        
        for record in corrupted_records:
            summary = record[1] or '(no summary)'
            res_model = record[2] or '(not linked to any model)'
            link_id = record[3]
            link_issue = "not linked to any document" if not link_id or link_id <= 0 else f"linked to {res_model} id={link_id}"
            log.warning(f"[CLEANUP] Removing corrupted activity: '{summary}' (id={record[0]}) - Issue: {link_issue}")
        
        # Delete the corrupted records
        delete_query = """
            DELETE FROM mail_activity_app 
            WHERE account_id = ? 
            AND odoo_record_id IS NULL
            AND (
                resModel IS NULL 
                OR resModel = '' 
                OR link_id IS NULL 
                OR link_id <= 0
            )
        """
        safe_sql_execute(db_path, delete_query, (account_id_int,))
        
        log.info(f"[CLEANUP] Removed {corrupted_count} corrupted activity records for account {account_id_int}")
        return corrupted_count
        
    except Exception as e:
        log.error(f"[ERROR] Failed to cleanup corrupted activities: {e}")
        return 0


def get_local_records(
    table_name,
    model_name,
    account_id,
    db_path="app_settings.db",
    config_path="field_config.json",
    statuses=None,
    record_ids=None,
):
    """
    Retrieve local records from SQLite database for a specific table and account.
    
    Args:
        table_name (str): Name of the SQLite table to query
        model_name (str): Name of the Odoo model (for field mapping)
        account_id: Account ID to filter records by
        db_path (str): Path to SQLite database file
        config_path (str): Path to field configuration JSON file
        statuses (iterable|None): Optional status values to filter in SQL (e.g. ('updated', 'deleted'))
        record_ids (iterable|None): Optional local row IDs to filter in SQL
        
    Returns:
        list: List of records (dictionaries) from the local SQLite table
    """
    field_map = load_field_mapping(model_name, config_path)
    sqlite_fields = list(field_map.values())

    try:
        pragma_rows = safe_sql_execute(
            db_path, f"PRAGMA table_info({table_name})", fetch=True, commit=False
        )
        existing_cols = {row[1] for row in pragma_rows} if pragma_rows else set()

        extra_fields = []
        if table_name == "account_analytic_line_app":
            extra_fields = ["sub_project_id", "sub_task_id"]
        if "base_write_date" in existing_cols:
            extra_fields.append("base_write_date")
        if "mutation_seq" in existing_cols:
            extra_fields.append("mutation_seq")

        fields = ["id"] + sqlite_fields + extra_fields + ["status", "odoo_record_id"]
        where_clauses = ["account_id = ?"]
        params = [account_id]

        if statuses is not None:
            status_list = list(statuses)
            if not status_list:
                return []
            placeholders = ", ".join(["?"] * len(status_list))
            where_clauses.append(f"LOWER(TRIM(COALESCE(status, ''))) IN ({placeholders})")
            params.extend(str(s).strip().lower() for s in status_list)

        if record_ids is not None:
            id_list = [int(rid) for rid in record_ids]
            if not id_list:
                return []
            placeholders = ", ".join(["?"] * len(id_list))
            where_clauses.append(f"id IN ({placeholders})")
            params.extend(id_list)

        query = f"SELECT {', '.join(fields)} FROM {table_name} WHERE {' AND '.join(where_clauses)}"
        rows = safe_sql_execute(db_path, query, tuple(params), fetch=True, commit=False)
        records = [dict(zip(fields, row)) for row in rows] if rows else []
        return records
    except Exception as e:
        log.error(f"[ERROR] Failed to fetch local records from '{table_name}': {e}")
        add_notification(
            db_path=db_path,
            account_id=account_id,
            notif_type="Sync",
            message=f"Failed to fetch local records from '{table_name}'",
            payload={}
        )
        return []


def _get_cached_field_info(client, model_name, db_path=None, account_id=None, force_refresh=False):
    """Fetch Odoo field types with SQLite/memory caching when db_path and account_id are supplied."""
    if not force_refresh and db_path and account_id is not None:
        cached = get_cached_model_schema(db_path, account_id, model_name)
        if cached:
            return cached

    info = fetch_odoo_field_info(client, model_name)
    if info and db_path and account_id is not None:
        save_cached_model_schema(db_path, account_id, model_name, info)
    return info



def fetch_odoo_field_info(client, model_name):
    """
    Fetch field information from an Odoo model.
    
    Args:
        client: OdooClient instance for making API calls
        model_name (str): Name of the Odoo model to fetch field info for
        
    Returns:
        dict: Dictionary containing field information with field types.
              Returns empty dict on error.
              
    Note:
        Uses the fields_get method to retrieve field attributes,
        specifically the 'type' attribute for each field.
    """
    try:
        return client.call(model_name, "fields_get", [], {"attributes": ["type"]})
    except Exception as e:
        log.error(
            f"[ERROR] Could not fetch field types for model '{model_name}': {e}. "
            f"Please verify the model exists, you have access rights, and required modules are installed."
        )
        return {}


def parse_local_value(field_type, value):
    """
    Parse and convert local SQLite values to Odoo-compatible format.
    
    Args:
        field_type (str): The Odoo field type (e.g., 'many2one', 'many2many', 'datetime')
        value: The raw value from SQLite database
        
    Returns:
        Converted value appropriate for the Odoo field type.
        - many2one: Returns int or False
        - many2many: Returns list in format [(6, 0, [ids])]
        - datetime/date: Returns sanitized datetime string
        - other: Returns original value
        
    Note:
        Handles various input formats for many2many fields including
        comma-separated strings, lists, and single integers.
    """
    if field_type == "many2one":
        return int(value) if value and int(value) > 0 else False
    elif field_type == "many2many":
        if isinstance(value, str):
            try:
                ids = [int(x.strip()) for x in value.split(",") if x.strip().isdigit()]
                return [(6, 0, ids)]
            except Exception:
                return [(6, 0, [])]
        elif isinstance(value, list):
            return [(6, 0, value)]
        elif isinstance(value, int):
            return [(6, 0, [value])]
        else:
            return [(6, 0, [])]
    elif field_type in ["datetime", "date"]:
        return sanitize_datetime(value)
    elif field_type == "selection":
        # Odoo selection fields expect the selection key (usually a string).
        # Convert numeric local values to string keys to avoid ValueError on create/write.
        try:
            if value is None:
                return None
            # Preserve existing string values
            if isinstance(value, str):
                return value
            # Convert ints/floats to string representation
            if isinstance(value, (int, float)):
                return str(int(value))
            # Fallback to string conversion
            return str(value)
        except Exception:
            return str(value)
    else:
        return value


def _parse_utc_timestamp(ts_str):
    if not ts_str or not isinstance(ts_str, str):
        return None
    dt = datetime.fromisoformat(ts_str.strip().replace("Z", "+00:00"))
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt


def _timestamps_match(ts_a, ts_b):
    if not ts_a or not ts_b:
        return False
    try:
        dt_a = _parse_utc_timestamp(ts_a)
        dt_b = _parse_utc_timestamp(ts_b)
        return dt_a is not None and dt_b is not None and dt_a == dt_b
    except Exception:
        return str(ts_a).strip() == str(ts_b).strip()


def _values_equal_for_field(val_a, val_b):
    empty_vals = (None, False, "")
    if val_a in empty_vals and val_b in empty_vals:
        return True
    return val_a == val_b


def should_push_field(local_val, remote_val, local_ts, remote_ts, base_ts=None, has_baseline_val=False, baseline_val=None):
    """
    Determine if a field should be synchronized based on value, 3-way merge baseline,
    write_date baseline, and timestamp comparison.

    When has_baseline_val is True and remote_val equals baseline_val, the remote side
    did not change this field since our local edit began — safe to push immediately.
    """
    log.debug(
        f"[COMPARE] Value comparison: local='{local_val}' vs remote='{remote_val}' | "
        f"Timestamps: local_ts='{local_ts}', remote_ts='{remote_ts}', base_ts='{base_ts}'"
    )

    if local_val == remote_val:
        return False

    if not remote_ts:
        return True

    if has_baseline_val and _values_equal_for_field(baseline_val, remote_val):
        return True

    if base_ts and _timestamps_match(base_ts, remote_ts):
        return True

    if not local_ts:
        return False

    if local_val is None and remote_val is False:
        log.debug("[COMPARE] Local is None, remote is False — syncing anyway.")
        return True

    try:
        local_dt = _parse_utc_timestamp(local_ts)
        remote_dt = _parse_utc_timestamp(remote_ts)

        if local_dt >= remote_dt:
            log.debug(
                f"[COMPARE] Local record is newer — syncing. Local:{local_val} Remote:{remote_val}"
            )
            return True
        else:
            log.debug(
                f"[COMPARE] Remote record is newer — skipping sync. Local:{local_val} Remote:{remote_val}"
            )
            return False
    except Exception as e:
        log.warning(
            f"[COMPARE] Failed to parse timestamps — syncing by default. Error: {e}"
        )
        return True


def sync_project_favorite(client, record, db_path):
    """
    Sync project favorite status to Odoo by manipulating favorite_user_ids.
    
    In Odoo, is_favorite is a computed field based on whether the current user
    is in the favorite_user_ids many2many field. To toggle favorite, we need
    to add/remove the current user from favorite_user_ids.
    
    Args:
        client: OdooClient instance for making API calls
        record (dict): Local project record containing 'favorites' and 'odoo_record_id'
        db_path (str): Path to SQLite database file
        
    Returns:
        bool: True if sync successful, False otherwise
    """
    try:
        odoo_record_id = record.get("odoo_record_id")
        local_favorite = record.get("favorites")
        
        if not odoo_record_id:
            log.debug("[SKIP] No odoo_record_id for project favorite sync")
            return False
        
        # Convert local favorite value to boolean
        is_local_favorite = bool(local_favorite) if local_favorite is not None else False
        
        # Read current state from Odoo
        existing = client.call(
            "project.project",
            "read",
            [[odoo_record_id]],
            {"fields": ["is_favorite", "favorite_user_ids"]},
        )
        
        if not existing:
            project_name = record.get('name') or '(unknown project)'
            log.warning(f"[SKIP] Project '{project_name}' (odoo_id={odoo_record_id}) not found in Odoo")
            return False
        
        existing_data = existing[0]
        remote_is_favorite = existing_data.get("is_favorite", False)
        project_name = record.get('name') or existing_data.get('name') or '(unknown project)'
        
        log.debug(f"[FAVORITE] Project '{project_name}' (odoo_id={odoo_record_id}): local_favorite={is_local_favorite}, remote_favorite={remote_is_favorite}")
        
        # Only sync if there's a difference
        if is_local_favorite == remote_is_favorite:
            log.debug(f"[SKIP] Favorite status already in sync for project '{project_name}' (odoo_id={odoo_record_id})")
            return True
        
        # Get current user ID from the client
        current_user_id = client.uid
        
        if is_local_favorite:
            # Add current user to favorite_user_ids using (4, id) command
            client.call(
                "project.project",
                "write",
                [[odoo_record_id], {"favorite_user_ids": [(4, current_user_id)]}]
            )
            log.info(f"[FAVORITE] Added project '{project_name}' (odoo_id={odoo_record_id}) to favorites")
        else:
            # Remove current user from favorite_user_ids using (3, id) command
            client.call(
                "project.project",
                "write",
                [[odoo_record_id], {"favorite_user_ids": [(3, current_user_id)]}]
            )
            log.info(f"[FAVORITE] Removed project '{project_name}' (odoo_id={odoo_record_id}) from favorites")
        
        return True
        
    except Exception as e:
        project_name = record.get('name') or '(unknown project)'
        log.error(f"[ERROR] Failed to sync favorite for project '{project_name}' (odoo_id={record.get('odoo_record_id')}): {e}")
        return False


def _is_field_dirty(dirty_set, odoo_field, sqlite_field, model_name):
    """Check whether a field should be considered modified for push."""
    if dirty_set is None:
        return True
    if odoo_field in dirty_set or sqlite_field in dirty_set:
        return True
    if model_name == "account.analytic.line":
        if odoo_field == "project_id" and "sub_project_id" in dirty_set:
            return True
        if odoo_field == "task_id" and "sub_task_id" in dirty_set:
            return True
    return False


def construct_changes(
    field_map,
    field_info,
    record,
    existing_data,
    model_name=None,
    dirty_fields=None,
    base_values=None,
):
    """
    Construct a dictionary of changes to be applied to an Odoo record.

    When dirty_fields is supplied, restricts change calculation to only those
    fields so untouched fields edited remotely on Odoo are preserved.
    When base_values is supplied, enables 3-way field merge if remote did not change that field.
    """
    # Fields that should not be pushed to Odoo (computed/readonly fields)
    SKIP_FIELDS = {"last_update_status", "is_favorite", "create_uid", "write_date", "id"}
    dirty_set = set(dirty_fields) if dirty_fields is not None else None
    base_map = base_values if isinstance(base_values, dict) else {}

    changes = {}
    remote_write_date = existing_data.get("write_date")
    local_last_modified = record.get("last_modified")
    base_write_date = record.get("base_write_date")

    log.debug(f"[DEBUG] Starting construct_changes for record id={record['id']}")
    log.debug(f"[DEBUG] Comparing fields: {list(field_map.items())}")

    for odoo_field, sqlite_field in field_map.items():
        if odoo_field not in field_info:
            log.debug(f"[SKIP] Field '{odoo_field}' not found in field_info.")
            continue

        if odoo_field in SKIP_FIELDS:
            log.debug(f"[SKIP] Field '{odoo_field}' is in SKIP_FIELDS (computed/readonly).")
            continue

        if not sqlite_field:
            log.warning(f"[SKIP] sqlite_field is None for '{odoo_field}' — skipping.")
            continue

        if not _is_field_dirty(dirty_set, odoo_field, sqlite_field, model_name):
            continue

        try:
            local_val = record.get(sqlite_field)
            has_base_val = sqlite_field in base_map or odoo_field in base_map
            raw_base_val = base_map.get(sqlite_field, base_map.get(odoo_field))

            if model_name == "account.analytic.line":
                if odoo_field == "project_id":
                    sub_proj = record.get("sub_project_id")
                    if sub_proj and int(sub_proj) > 0:
                        local_val = sub_proj
                elif odoo_field == "task_id":
                    sub_task = record.get("sub_task_id")
                    if sub_task and int(sub_task) > 0:
                        local_val = sub_task

            remote_val = existing_data.get(odoo_field)
            field_type = field_info[odoo_field]["type"]

            log.debug(f"[DEBUG] Checking field: {odoo_field} ←→ {sqlite_field}")
            log.debug(f"[DEBUG] Local={local_val}, Remote={remote_val}, Type={field_type}")

            parsed_val = parse_local_value(field_type, local_val)
            parsed_base_val = parse_local_value(field_type, raw_base_val) if has_base_val else None

            # Normalize selection comparisons: ensure both sides are strings for fair comparison
            try:
                if field_type == "selection":
                    remote_norm = None if remote_val is None or remote_val is False else str(remote_val)
                    parsed_norm = None if parsed_val is None or parsed_val is False else str(parsed_val)
                    base_norm = None if (not has_base_val or parsed_base_val is None or parsed_base_val is False) else str(parsed_base_val)
                    log.debug(f"[COMPARE_SELECTION] Field {odoo_field} local='{parsed_norm}' remote='{remote_norm}'")
                    if should_push_field(
                        parsed_norm,
                        remote_norm,
                        local_last_modified,
                        remote_write_date,
                        base_ts=base_write_date,
                        has_baseline_val=has_base_val,
                        baseline_val=base_norm,
                    ):
                        changes[odoo_field] = parsed_val
                elif field_type == "many2one":
                    remote_id = remote_val[0] if isinstance(remote_val, (list, tuple)) and len(remote_val) > 0 else (remote_val if isinstance(remote_val, int) else False)
                    if should_push_field(
                        parsed_val,
                        remote_id,
                        local_last_modified,
                        remote_write_date,
                        base_ts=base_write_date,
                        has_baseline_val=has_base_val,
                        baseline_val=parsed_base_val,
                    ):
                        changes[odoo_field] = parsed_val
                else:
                    if should_push_field(
                        parsed_val,
                        remote_val,
                        local_last_modified,
                        remote_write_date,
                        base_ts=base_write_date,
                        has_baseline_val=has_base_val,
                        baseline_val=parsed_base_val,
                    ):
                        changes[odoo_field] = parsed_val
            except Exception as e:
                log.error(f"[ERROR] Normalization failed for {odoo_field}: {e}")

        except Exception as e:
            log.error(f"[ERROR] Failed to compare field '{odoo_field}': {e}")

    return changes



def push_record_to_odoo(
    client,
    model_name,
    record,
    config_path="field_config.json",
    field_info=None,
    dirty_fields=None,
    sync_context=None,
    base_values=None,
):
    """
    Push a single record from SQLite to Odoo, either creating or updating.

    Args:
        client: OdooClient instance for making API calls
        model_name (str): Name of the Odoo model to push to
        record (dict): Record data from SQLite including metadata
        config_path (str): Path to field configuration JSON file
        field_info (dict|None): Optional pre-fetched schema metadata
        dirty_fields (iterable|None): Optional modified fields for disjoint-edit merging
        sync_context (dict|None): Optional mutable status dict populated for queue callers

    Returns:
        int or None: Odoo record ID if successful, None if failed
    """
    field_map = load_field_mapping(model_name, config_path)
    if field_info is None:
        field_info = fetch_odoo_field_info(client, model_name)

    if sync_context is not None:
        sync_context.setdefault("status", "ok")

    missing_fields = []
    for field in field_map.keys():
        if field not in field_info:
            missing_fields.append(field)
    
    if missing_fields:
        fields_str = ', '.join(missing_fields)
        log.warning(
            f"[CONFIG] Model '{model_name}' is missing {len(missing_fields)} field(s): {fields_str}. "
            f"Please configure these fields in your Odoo instance or update field_config.json."
        )

    if record.get("odoo_record_id"):
        try:
            # XXXX Special Case: Mark mail.activity as done XXXXX
            if model_name == "mail.activity" and record.get("state") == "done":
                activity_name = record.get('summary') or '(no summary)'
                log.info(f"[ACTIVITY_SYNC_TO] Marking activity as done: '{activity_name}' (local_id={record['id']}, odoo_id={record['odoo_record_id']})")
                try:
                    client.call("mail.activity", "action_done", [[record["odoo_record_id"]]])
                    log.info(f"[ACTIVITY_SYNC_TO] Activity '{activity_name}' (odoo_id={record['odoo_record_id']}) marked as done on server.")

                    if sync_context is None:
                        safe_sql_execute(
                            record["db_path"],
                            f"UPDATE {record['table_name']} SET status = '' WHERE id = ? AND account_id = ?",
                            (record["id"], record["account_id"])
                        )
                    else:
                        sync_context["status"] = "ok"
                        sync_context["action_done"] = True
                    log.info(f"[ACTIVITY_SYNC_TO] Kept local activity '{activity_name}' (id={record['id']}) with state=done")

                    return record["odoo_record_id"]
                except Exception as e:
                    error_str = str(e)
                    log.error(f"[ERROR] Failed to mark activity '{activity_name}' (odoo_id={record['odoo_record_id']}) as done: {e}")
                    if 'Record does not exist' in error_str or 'has been deleted' in error_str:
                        log.warning(f"[ACTIVITY_SYNC_TO] Activity '{activity_name}' (odoo_id={record['odoo_record_id']}) no longer exists on server. Clearing local sync status.")
                        if sync_context is None:
                            safe_sql_execute(
                                record["db_path"],
                                f"UPDATE {record['table_name']} SET status = '' WHERE id = ? AND account_id = ?",
                                (record["id"], record["account_id"])
                            )
                        else:
                            sync_context["status"] = "conflict_deleted"
                            sync_context["error"] = error_str
                    elif sync_context is not None:
                        sync_context["status"] = "error"
                        sync_context["error"] = error_str
                    return None

            valid_fields = [f for f in field_map.keys() if f in field_info]
            if "write_date" in field_info and "write_date" not in valid_fields:
                valid_fields.append("write_date")

            existing = client.call(
                model_name,
                "read",
                [[record["odoo_record_id"]]],
                {"fields": valid_fields},
            )
            if not existing:
                display_name = get_record_display_name(record, model_name)
                log.warning(
                    f"[SKIP] Record {display_name} not found in Odoo - may have been deleted on server."
                )
                if sync_context is not None:
                    sync_context["status"] = "conflict_deleted"
                return None

            existing_data = existing[0]
            if sync_context is not None:
                sync_context["remote_record"] = existing_data
                sync_context["remote_write_date"] = existing_data.get("write_date")

            changes = construct_changes(
                field_map,
                field_info,
                record,
                existing_data,
                model_name=model_name,
                dirty_fields=dirty_fields,
                base_values=base_values,
            )


            # Sanitize date fields for project.task to avoid Odoo validation errors

            try:
                if model_name == "project.task":
                    start_key = "planned_date_start" if "planned_date_start" in field_map else None
                    end_key = "planned_date_end" if "planned_date_end" in field_map else None

                    if start_key and end_key:
                        start_val = changes.get(start_key, existing_data.get(start_key))
                        end_val = changes.get(end_key, existing_data.get(end_key))

                        if start_val and end_val:
                            try:
                                s_dt = datetime.fromisoformat(start_val)
                                e_dt = datetime.fromisoformat(end_val.replace("Z", "+00:00") if end_val.endswith("Z") else end_val)
                                if e_dt < s_dt:
                                    changes[end_key] = start_val
                                    log.debug(f"[SANITIZE] Adjusted {end_key} to match {start_key} for record id={record['id']}")
                            except Exception:
                                if end_key in changes:
                                    del changes[end_key]
                                    log.debug(f"[SANITIZE] Removed invalid {end_key} from changes for record id={record['id']}")
            except Exception as e:
                log.debug(f"[SANITIZE] Date sanitization skipped due to error: {e}")


            if changes:
                client.call(model_name, "write", [[record["odoo_record_id"]], changes])
                display_name = get_record_display_name(record, model_name)
                log.info(
                    f"[UPDATE] {model_name}: {display_name} updated with fields: {list(changes.keys())}"
                )
                if sync_context is None:
                    # Atomic status reset: only clear if status is still 'updated'
                    safe_sql_execute(
                        record["db_path"],
                        f"UPDATE {record['table_name']} SET status = '' WHERE id = ? AND account_id = ? AND status = 'updated'",
                        (record["id"], record["account_id"])
                    )
                    log.debug(f"[SYNC] Reset status for {model_name} id={record['id']} after update.")
                else:
                    sync_context["pushed_fields"] = list(changes.keys())
                    try:
                        refreshed = client.call(
                            model_name, "read", [[record["odoo_record_id"]]], {"fields": ["write_date"]}
                        )
                        if refreshed and isinstance(refreshed, list):
                            sync_context["new_write_date"] = refreshed[0].get("write_date")
                    except Exception:
                        pass
            elif sync_context is not None:
                sync_context["pushed_fields"] = []
                sync_context["new_write_date"] = existing_data.get("write_date")

            # Handle favorites sync for project.project (is_favorite is computed in Odoo)
            if model_name == "project.project":
                if dirty_fields is None or "favorites" in dirty_fields or "is_favorite" in dirty_fields:
                    fav_ok = sync_project_favorite(client, record, record.get("db_path", "app_settings.db"))
                    if not fav_ok:
                        if sync_context is not None:
                            sync_context["status"] = "error"
                            sync_context["error"] = "Failed to sync project favorite status"
                        return None

            return record["odoo_record_id"]

        except Exception as e:
            display_name = get_record_display_name(record, model_name)
            log.error(
                f"[ERROR] Failed to update {model_name} record {display_name}: {e}"
            )
            if sync_context is not None:
                err_str = str(e)
                if "does not exist" in err_str.lower() or "has been deleted" in err_str.lower():
                    sync_context["status"] = "conflict_deleted"
                else:
                    sync_context["status"] = "error"
                sync_context["error"] = err_str
            return None

    else:
        SKIP_FIELDS = {"last_update_status", "is_favorite", "create_uid", "write_date", "id", "remaining_hours"}

        odoo_data = {}
        for odoo_field, sqlite_field in field_map.items():
            if odoo_field not in field_info or odoo_field in SKIP_FIELDS:
                continue

            raw_val = record.get(sqlite_field)
            if model_name == "account.analytic.line":
                if odoo_field == "project_id":
                    sub_proj = record.get("sub_project_id")
                    if sub_proj and int(sub_proj) > 0:
                        raw_val = sub_proj
                elif odoo_field == "task_id":
                    sub_task = record.get("sub_task_id")
                    if sub_task and int(sub_task) > 0:
                        raw_val = sub_task

            parsed_val = parse_local_value(field_info[odoo_field]["type"], raw_val)
            odoo_data[odoo_field] = parsed_val

        # Models where user_id is mandatory in Odoo and defaults to the authenticated user.
        # Sending user_id=False overrides Odoo's default and triggers a required-field Fault.
        resolved_author_id = None
        if model_name in ("project.update", "mail.activity") and not odoo_data.get("user_id"):
            client_uid = getattr(client, "uid", None)
            if isinstance(client_uid, int) and not isinstance(client_uid, bool) and client_uid > 0:
                odoo_data["user_id"] = client_uid
                resolved_author_id = client_uid
                log.debug(f"[{model_name.upper()}] Defaulted missing/invalid user_id to authenticated client.uid={client_uid}")
            else:
                odoo_data.pop("user_id", None)
                log.debug(f"[{model_name.upper()}] Omitted unset user_id so Odoo uses server default")

        try:
            # Sanitize dates for create as well (project.task)

            if model_name == "project.task":
                start_key = "planned_date_start" if "planned_date_start" in field_map else None
                end_key = "planned_date_end" if "planned_date_end" in field_map else None
                if start_key and end_key:
                    start_val = odoo_data.get(start_key)
                    end_val = odoo_data.get(end_key)
                    if start_val and end_val:
                        try:
                            s_dt = datetime.fromisoformat(start_val)
                            e_dt = datetime.fromisoformat(end_val.replace("Z","+00:00") if isinstance(end_val, str) and end_val.endswith("Z") else end_val)
                            if e_dt < s_dt:
                                odoo_data[end_key] = start_val
                                log.debug(f"[SANITIZE] Adjusted create {end_key} to match {start_key}")
                        except Exception:
                            # If parsing fails, drop end date from payload
                            if end_key in odoo_data:
                                del odoo_data[end_key]
                                log.debug(f"[SANITIZE] Removed invalid create {end_key} from payload")

            # Special handling for mail.activity: res_model_id lookup and validation
            if model_name == "mail.activity":
                res_model = odoo_data.get("res_model")
                res_id = odoo_data.get("res_id")
                activity_summary = record.get('summary') or '(no summary)'
                
                # Validate res_model and res_id are set
                if not res_model or not res_id or res_id <= 0:
                    log.error(
                        f"[ERROR] Activity '{activity_summary}' (id={record.get('id')}) cannot be synced - not linked to any document. "
                        f"res_model={res_model or '(empty)'}, res_id={res_id or '(empty)'}. "
                        f"Activities must be linked to a Task, Project, or other document. Please edit or delete this activity in the app."
                    )
                    return None
                
                # Look up res_model_id from ir_model_app table, with API fallback
                res_model_id = get_res_model_id(record["db_path"], record["account_id"], res_model, client)
                if not res_model_id:
                    log.error(
                        f"[ERROR] Activity '{activity_summary}' (id={record.get('id')}) references unknown model '{res_model}'. "
                        f"Model not found in local database and could not be fetched from Odoo API. "
                        f"Please check your Odoo permissions or sync FROM Odoo first."
                    )
                    return None
                
                # Add res_model_id to the Odoo data
                odoo_data["res_model_id"] = res_model_id
                log.debug(f"[ACTIVITY] Resolved res_model_id={res_model_id} for res_model='{res_model}'")

            new_id = client.call(model_name, "create", [odoo_data])
            display_name = get_record_display_name(record, model_name)
            log.info(f"[CREATE] {model_name}: {display_name} created successfully (new odoo_id={new_id})")

            if model_name == "project.project" and record.get("favorites"):
                fav_record = dict(record)
                fav_record["odoo_record_id"] = new_id
                sync_project_favorite(client, fav_record, record.get("db_path", "app_settings.db"))

            if sync_context is None:
                # Atomic status reset: only clear if status is still 'updated' to prevent race conditions
                # where user makes changes during sync and those changes would be lost
                if resolved_author_id is not None:
                    safe_sql_execute(
                        record["db_path"],
                        f"UPDATE {record['table_name']} SET odoo_record_id = ?, user_id = ?, status = '' WHERE id = ? AND account_id = ? AND status = 'updated'",
                        (new_id, resolved_author_id, record["id"], record["account_id"])
                    )
                else:
                    safe_sql_execute(
                        record["db_path"],
                        f"UPDATE {record['table_name']} SET odoo_record_id = ?, status = '' WHERE id = ? AND account_id = ? AND status = 'updated'",
                        (new_id, record["id"], record["account_id"])
                    )
                log.debug(f"[SYNC] Reset status for {model_name} id={record['id']} after creation.")
            else:
                sync_context["new_odoo_id"] = new_id
                sync_context["resolved_author_id"] = resolved_author_id
                try:
                    refreshed = client.call(
                        model_name, "read", [[new_id]], {"fields": ["write_date"]}
                    )
                    if refreshed and isinstance(refreshed, list):
                        sync_context["new_write_date"] = refreshed[0].get("write_date")
                except Exception:
                    pass

            return new_id

        except Exception as e:
            display_name = get_record_display_name(record, model_name)
            log.error(f"[ERROR] Failed to create {model_name} record {display_name}: {e}")
            # Log key fields for debugging
            key_fields = {k: v for k, v in record.items() if k in ['name', 'summary', 'display_name', 'id', 'odoo_record_id', 'res_model', 'res_id', 'project_id', 'task_id']}
            if key_fields:
                log.error(f"[ERROR]   → Key fields: {key_fields}")
            if sync_context is not None:
                sync_context["status"] = "error"
                sync_context["error"] = str(e)
            return None

def normalized_status(record):
    """
    Normalize a record's status field for consistent comparison.
    
    Args:
        record (dict): Record dictionary containing status field
        
    Returns:
        str: Normalized status string (stripped and lowercase)
             Returns empty string if status is None or missing
    """
    return (record.get("status") or "").strip().lower()

def sync_to_odoo(
    client,
    model_name,
    table_name,
    account_id,
    db_path="app_settings.db",
    config_path="field_config.json",
):
    """
    Synchronize records from SQLite to Odoo for a specific model and account.
    
    Args:
        client: OdooClient instance for making API calls
        model_name (str): Name of the Odoo model to sync to
        table_name (str): Name of the SQLite table to sync from
        account_id: Account ID to filter records by
        db_path (str): Path to SQLite database file
        config_path (str): Path to field configuration JSON file
        
    Behavior:
        - Processes records with status 'updated' for creation/modification
        - Processes records with status 'deleted' for deletion
        - Handles both local and remote deletions
        - Updates record status after successful operations
        - Logs comprehensive sync statistics
        - For mail.activity: automatically cleans up corrupted/orphaned records
        
    Note:
        Records marked as 'deleted' are removed from both Odoo and local SQLite.
        Handles cases where Odoo records are already deleted remotely.
    """
    # Special handling for mail.activity: cleanup corrupted records before sync
    if model_name == "mail.activity":
        cleanup_corrupted_activities(db_path, account_id)

    all_records = get_local_records(
        table_name,
        model_name,
        account_id,
        db_path,
        config_path,
        statuses=("updated", "created", "deleted"),
    )

    local_records = [r for r in all_records if normalized_status(r) in ("updated", "created")]
    deleted_records = [r for r in all_records if normalized_status(r) == "deleted"]

    if not local_records and not deleted_records:
        clear_sync_notifications(db_path, account_id, model_name)
        return

    # Handle explicitly deleted records
    for record in deleted_records:
        display_name = get_record_display_name(record, model_name)
        try:
            if record.get("odoo_record_id"):
                client.call(model_name, "unlink", [[record["odoo_record_id"]]])
                log.info(f"[DELETE] {model_name}: {display_name} deleted from Odoo")
        except Exception as e:
            if "does not exist or has been deleted" in str(e):
                log.warning(f"[SKIP] {model_name}: {display_name} was already deleted on Odoo")
            else:
                log.error(f"[ERROR] Failed to delete {model_name}: {display_name} - {e}")
                return  # Exit early — don't delete locally

        safe_sql_execute(
            db_path,
            f"DELETE FROM {table_name} WHERE id = ?",
            (record["id"],)
        )
        log.debug(f"[CLEANUP] Local record removed: {display_name}")

    cached_field_info = None
    if local_records:
        cached_field_info = _get_cached_field_info(
            client, model_name, db_path=db_path, account_id=account_id
        )

    has_errors = False
    conflict_ids = set()
    try:
        conflict_rows = safe_sql_execute(
            db_path,
            "SELECT local_id FROM sync_queue WHERE account_id = ? AND model_name = ? AND status = 'conflict'",
            (account_id, model_name),
            fetch=True,
            commit=False,
        )
        if conflict_rows:
            conflict_ids = {r[0] for r in conflict_rows}
    except Exception:
        pass

    for record in local_records:
        if record.get("id") in conflict_ids:
            log.info(f"[SKIP_CONFLICT] {model_name} local_id={record.get('id')} is marked conflict in sync_queue")
            continue
        record["db_path"] = db_path
        record["table_name"] = table_name
        record["account_id"] = account_id
        try:
            pushed_id = push_record_to_odoo(
                client,
                model_name,
                record,
                config_path,
                field_info=cached_field_info,
            )
            if pushed_id is None:
                has_errors = True
                record_name = record.get('name') or record.get('summary') or f"Record #{record.get('id')}"
                add_notification(
                    db_path=db_path,
                    account_id=account_id,
                    notif_type="Sync",
                    message=f"Failed to sync {model_name}: {record_name}",
                    payload={"record_id": record.get("id"), "record_name": record_name}
                )
        except Exception as e:
            has_errors = True
            display_name = get_record_display_name(record, model_name)
            log.error(f"[ERROR] Failed to sync {model_name}: {display_name} - {e}")
            # Create user-friendly notification message
            record_name = record.get('name') or record.get('summary') or f"Record #{record.get('id')}"
            add_notification(
                db_path=db_path,
                account_id=account_id,
                notif_type="Sync",
                message=f"Failed to sync {model_name}: {record_name}",
                payload={"record_id": record.get("id"), "record_name": record_name}
            )

    log.info(
        f"[SYNC] {model_name}: {len(local_records)} updated, {len(deleted_records)} deleted."
    )

    # SUCCESS: Clear any previous sync error notifications for this model
    # Only clear if we had no errors during this sync cycle
    if not has_errors:
        clear_sync_notifications(db_path, account_id, model_name)


def sync_all_to_odoo(
    client, account_id, db_path="app_settings.db", config_path="field_config.json"
):

    """ We do not support Project Creation , Deletion or Updation Thats why disabled this.
    models = {
        "project.project": "project_project_app",
        "project.task": "project_task_app",
        "account.analytic.line": "account_analytic_line_app",
        "mail.activity.type": "mail_activity_type_app",
        "mail.activity": "mail_activity_app",
        "res.users": "res_users_app",
    }
    """
    models = {
        "project.project": "project_project_app",
        "project.task": "project_task_app",
        "account.analytic.line": "account_analytic_line_app",
        "mail.activity": "mail_activity_app",
        "project.update":"project_update_app",
    }


    for model, table in models.items():
        send("sync_message",f"Syncing to Server {model}")
        sync_to_odoo(client, model, table, account_id, db_path, config_path)
