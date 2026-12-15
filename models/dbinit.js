.import "logger.js" as Logger
.import QtQuick.LocalStorage 2.7 as Sql
.import "database.js" as DBCommon
.import "draft_manager.js" as DraftManager

var SCHEMA_VERSION = "1";

function initializeDatabase(force) {
    Logger.debug("Dbinit", "Initializing database...")
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);

    if (!force) {
        var isCurrent = false;
        try {
            db.readTransaction(function (tx) {
                var tblRes = tx.executeSql(
                    "SELECT COUNT(*) AS cnt FROM sqlite_master WHERE type='table' " +
                    "AND name IN ('users','app_settings','form_drafts','project_task_app','attachment_download_app','sync_queue')"
                );
                if (tblRes.rows.item(0).cnt === 6) {
                    var verRes = tx.executeSql("SELECT value FROM app_settings WHERE key = 'db_schema_version'");
                    if (verRes.rows.length > 0 && verRes.rows.item(0).value === SCHEMA_VERSION) {
                        isCurrent = true;
                    }
                }
            });
        } catch (fastErr) {
            isCurrent = false;
        }
        if (isCurrent) {
            Logger.debug("Dbinit", "Database schema is current (v" + SCHEMA_VERSION + "), skipping table migrations");
            return;
        }
    }

    DBCommon.runInSchemaTransaction(function (tx) {

    DBCommon.createOrUpdateTable("sync_report",
                                 'CREATE TABLE IF NOT EXISTS sync_report (' +
                                 'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
                                 'status TEXT, ' +
                                 'account_id INTEGER, ' +
                                 'timestamp TEXT, ' +
                                 'message TEXT)',
                                 ['status TEXT',
                                  'account_id INTEGER',
                                  'timestamp TEXT',
                                  'message TEXT']);

    DBCommon.createOrUpdateTable("users",
                                 'CREATE TABLE IF NOT EXISTS users (\
            id INTEGER PRIMARY KEY AUTOINCREMENT,\
            name TEXT NOT NULL,\
            link TEXT NOT NULL,\
            last_modified datetime,\
            database TEXT NOT NULL,\
            connectwith_id INTEGER,\
            api_key TEXT,\
            username TEXT NOT NULL,\
            is_default INTEGER DEFAULT 0,\
            sync_interval_minutes INTEGER DEFAULT NULL,\
            sync_direction TEXT DEFAULT NULL,\
            autosync_enabled INTEGER DEFAULT NULL,\
            last_synced_at TEXT DEFAULT NULL\
        )',
                                 ['id INTEGER', 'name TEXT', 'link TEXT', 'last_modified datetime', 'database TEXT', 'connectwith_id INTEGER', 'api_key TEXT', 'username TEXT','is_default INTEGER',
                                  'sync_interval_minutes INTEGER DEFAULT NULL', 'sync_direction TEXT DEFAULT NULL', 'autosync_enabled INTEGER DEFAULT NULL', 'last_synced_at TEXT DEFAULT NULL']
                                 );

    //Notification table
    DBCommon.createOrUpdateTable("notification",
        "CREATE TABLE IF NOT EXISTS notification (" +
            "id INTEGER PRIMARY KEY AUTOINCREMENT," +
            "account_id INTEGER," +
            "timestamp TEXT DEFAULT (datetime('now'))," +
            "message TEXT NOT NULL," +
            "type TEXT CHECK(type IN ('Activity', 'Task', 'Project', 'ProjectUpdate', 'Timesheet', 'Sync'))," +
            "payload TEXT NOT NULL," +
            "read_status INTEGER DEFAULT 0," +
            "panel_invoked INTEGER DEFAULT 0" +
        ")",
        [
            "id INTEGER",
            "account_id INTEGER",
            "timestamp TEXT",
            "message TEXT",
            "type TEXT",
            "payload TEXT",
            "read_status INTEGER",
            "panel_invoked INTEGER"
        ]
    );


    // App Settings table for user preferences (theme, autosync, etc.)
    DBCommon.createOrUpdateTable("app_settings",
        'CREATE TABLE IF NOT EXISTS app_settings (' +
            'key TEXT PRIMARY KEY,' +
            'value TEXT' +
        ')',
        [
            "key TEXT",
            "value TEXT"
        ]
    );

    DBCommon.createOrUpdateTable("project_project_app",
        'CREATE TABLE IF NOT EXISTS project_project_app (\
            id INTEGER PRIMARY KEY AUTOINCREMENT,\
            name TEXT NOT NULL,\
            account_id INTEGER,\
            parent_id INTEGER,\
            planned_start_date date,\
            planned_end_date date,\
            allocated_hours FLOAT,\
            remaining_hours FLOAT,\
            favorites INTEGER,\
            last_update_status TEXT,\
            description TEXT,\
            last_modified datetime,\
            color_pallet TEXT,\
            stage INTEGER,\
            status TEXT DEFAULT "",\
            has_draft INTEGER DEFAULT 0,\
            odoo_record_id INTEGER,\
            user_id INTEGER,\
            create_uid INTEGER,\
            base_write_date TEXT,\
            mutation_seq INTEGER DEFAULT 0,\
            UNIQUE (odoo_record_id, account_id)\
        )',
        [
            'id INTEGER',
            'name TEXT',
            'account_id INTEGER',
            'parent_id INTEGER',
            'planned_start_date date',
            'planned_end_date date',
            'allocated_hours FLOAT',
            'remaining_hours FLOAT',
            'favorites INTEGER',
            'last_update_status TEXT',
            'description TEXT',
            'last_modified datetime',
            'color_pallet TEXT',
            'stage INTEGER',
            'status TEXT DEFAULT ""',
            'has_draft INTEGER DEFAULT 0',
            'odoo_record_id INTEGER',
            'user_id INTEGER',
            'create_uid INTEGER',
            'base_write_date TEXT',
            'mutation_seq INTEGER DEFAULT 0'
        ]
    );


    DBCommon.createOrUpdateTable("res_users_app",
                                 "CREATE TABLE IF NOT EXISTS res_users_app (" +
                                 "id INTEGER PRIMARY KEY AUTOINCREMENT, " +
                                 "account_id INTEGER, " +
                                 "name TEXT, " +
                                 "login TEXT, " +
                                 "email TEXT, " +
                                 "work_email TEXT, " +
                                 "mobile_phone TEXT, " +
                                 "job_title TEXT, " +
                                 "company_id INTEGER, " +
                                 "share INTEGER, " +
                                 "active INTEGER, " +
                                 "avatar_128 TEXT, " +
                                 "status TEXT DEFAULT '', " +
                                 "odoo_record_id INTEGER, " +
                                 "UNIQUE (odoo_record_id, account_id)" +
                                 ")",
                                 [
                                     "id INTEGER",
                                     "account_id INTEGER",
                                     "name TEXT",
                                     "login TEXT",
                                     "email TEXT",
                                     "work_email TEXT",
                                     "mobile_phone TEXT",
                                     "job_title TEXT",
                                     "company_id INTEGER",
                                     "share INTEGER",
                                     "active INTEGER",
                                     "avatar_128 TEXT",
                                     "status TEXT DEFAULT ''",
                                     "odoo_record_id INTEGER"
                                 ]
                                 );


    DBCommon.createOrUpdateTable("project_task_app",
                                 'CREATE TABLE IF NOT EXISTS project_task_app (\
            id INTEGER PRIMARY KEY AUTOINCREMENT,\
            name TEXT NOT NULL,\
            account_id INTEGER,\
            project_id INTEGER,\
            sub_project_id INTEGER,\
            parent_id INTEGER,\
            start_date date,\
            end_date date,\
            deadline date,\
            initial_planned_hours FLOAT,\
            priority TEXT,\
            state INTEGER,\
            personal_stage INTEGER,\
            description TEXT,\
            last_modified datetime,\
            user_id INTEGER,\
            create_uid INTEGER,\
            status TEXT DEFAULT "",\
            has_draft INTEGER DEFAULT 0,\
            odoo_record_id INTEGER,\
            base_write_date TEXT,\
            mutation_seq INTEGER DEFAULT 0,\
            UNIQUE (odoo_record_id, account_id)\
        )',
                                 ['id INTEGER', 'name TEXT', 'account_id INTEGER', 'project_id INTEGER', 'sub_project_id INTEGER', 'parent_id INTEGER',
                                  'start_date date', 'end_date date', 'deadline date', 'initial_planned_hours FLOAT', 'priority TEXT', 'state INTEGER',
                                  'personal_stage INTEGER', 'description TEXT', 'last_modified datetime', 'user_id INTEGER', 'create_uid INTEGER', 'status TEXT DEFAULT ""', 'has_draft INTEGER DEFAULT 0', 'odoo_record_id INTEGER',
                                  'base_write_date TEXT', 'mutation_seq INTEGER DEFAULT 0']
                                 );

    DBCommon.createOrUpdateTable("account_analytic_line_app",
                                 'CREATE TABLE IF NOT EXISTS account_analytic_line_app (\
            id INTEGER PRIMARY KEY AUTOINCREMENT,\
            account_id INTEGER,\
            project_id INTEGER,\
            sub_project_id INTEGER,\
            task_id INTEGER,\
            sub_task_id INTEGER,\
            name TEXT,\
            unit_amount FLOAT,\
            last_modified datetime,\
            quadrant_id INTEGER,\
            record_date datetime,\
            user_id INTEGER,\
            status TEXT DEFAULT "",\
            timer_type TEXT DEFAULT "manual",\
            has_draft INTEGER DEFAULT 0,\
            odoo_record_id INTEGER,\
            base_write_date TEXT,\
            mutation_seq INTEGER DEFAULT 0,\
            UNIQUE (odoo_record_id, account_id)\
        )',
                                 ['id INTEGER', 'account_id INTEGER', 'project_id INTEGER', 'sub_project_id INTEGER', 'task_id INTEGER',
                                  'sub_task_id INTEGER', 'name TEXT', 'unit_amount FLOAT', 'last_modified datetime', 'quadrant_id INTEGER',
                                  'record_date datetime','user_id INTEGER' ,'status TEXT DEFAULT ""', 'timer_type TEXT DEFAULT "manual"', 'has_draft INTEGER DEFAULT 0', 'odoo_record_id INTEGER',
                                  'base_write_date TEXT', 'mutation_seq INTEGER DEFAULT 0']
                                 );

    DBCommon.createOrUpdateTable("mail_activity_type_app",
                                 'CREATE TABLE IF NOT EXISTS mail_activity_type_app (\
            id INTEGER PRIMARY KEY AUTOINCREMENT,\
            account_id INTEGER,\
            name TEXT,\
            status TEXT DEFAULT "",\
            odoo_record_id INTEGER,\
            UNIQUE (odoo_record_id, account_id)\
        )',
                                 ['id INTEGER', 'account_id INTEGER', 'name TEXT', 'status TEXT DEFAULT ""', 'odoo_record_id INTEGER']
                                 );

    DBCommon.createOrUpdateTable("ir_model_app",
        'CREATE TABLE IF NOT EXISTS ir_model_app (\
            id INTEGER PRIMARY KEY AUTOINCREMENT,\
            account_id INTEGER,\
            name TEXT,\
            technical_name TEXT,\
            status TEXT DEFAULT "",\
            odoo_record_id INTEGER,\
            UNIQUE (odoo_record_id, account_id)\
        )',
        ['id INTEGER', 'account_id INTEGER', 'name TEXT', 'technical_name TEXT', 'status TEXT DEFAULT ""', 'odoo_record_id INTEGER']
    );


    DBCommon.createOrUpdateTable("mail_activity_app",
                                 'CREATE TABLE IF NOT EXISTS mail_activity_app (\
            id INTEGER PRIMARY KEY AUTOINCREMENT,\
            account_id INTEGER,\
            activity_type_id INTEGER,\
            summary TEXT,\
            due_date DATE,\
            user_id INTEGER,\
            create_uid INTEGER,\
            notes TEXT,\
            odoo_record_id INTEGER,\
            last_modified datetime,\
            link_id INTEGER,\
            project_id INTEGER,\
            task_id INTEGER,\
            resId INTEGER,\
            resModel TEXT,\
            state TEXT,\
            status TEXT DEFAULT "",\
            has_draft INTEGER DEFAULT 0,\
            base_write_date TEXT,\
            mutation_seq INTEGER DEFAULT 0,\
            UNIQUE (odoo_record_id, account_id)\
        )',
                                 ['id INTEGER', 'account_id INTEGER', 'activity_type_id INTEGER', 'summary TEXT', 'due_date DATE', 'user_id INTEGER',
                                  'create_uid INTEGER', 'notes TEXT', 'odoo_record_id INTEGER', 'last_modified datetime', 'link_id INTEGER', 'project_id INTEGER',
                                  'task_id INTEGER', 'resId INTEGER', 'resModel TEXT', 'state TEXT', 'status TEXT DEFAULT ""', 'has_draft INTEGER DEFAULT 0',
                                  'base_write_date TEXT', 'mutation_seq INTEGER DEFAULT 0']
                                 );
    DBCommon.createOrUpdateTable("ir_attachment_app",
        "CREATE TABLE IF NOT EXISTS ir_attachment_app (" +
            "id INTEGER PRIMARY KEY AUTOINCREMENT," +
            "account_id INTEGER," +
            "name TEXT," +
            "description TEXT," +
            "res_model TEXT," +
            "res_id INTEGER," +
            "store_fname TEXT," +
            "file_path TEXT," +
            "file_size INTEGER," +
            "checksum TEXT," +
            "mimetype TEXT," +
            "access_token TEXT," +
            "url TEXT," +
            "image_width INTEGER," +
            "image_height INTEGER," +
            "local_url TEXT," +
            "odoo_record_id INTEGER," +
            "last_modified datetime," +
            "status TEXT DEFAULT ''," +
            "UNIQUE (odoo_record_id, account_id)" +
        ")",
        [
            "id INTEGER",
            "account_id INTEGER",
            "name TEXT",
            "description TEXT",
            "res_model TEXT",
            "res_id INTEGER",
            "store_fname TEXT",
            "file_path TEXT",
            "file_size INTEGER",
            "checksum TEXT",
            "mimetype TEXT",
            "access_token TEXT",
            "url TEXT",
            "image_width INTEGER",
            "image_height INTEGER",
            "local_url TEXT",
            "odoo_record_id INTEGER",
            "last_modified datetime",
            "status TEXT DEFAULT ''"
        ]
    );

    // Task-Assignee relationship table for multiple assignees per task
    DBCommon.createOrUpdateTable("project_task_assignee_app",
                                 'CREATE TABLE IF NOT EXISTS project_task_assignee_app (\
            id INTEGER PRIMARY KEY AUTOINCREMENT,\
            task_id INTEGER,\
            account_id INTEGER,\
            user_id INTEGER,\
            last_modified datetime,\
            status TEXT DEFAULT "",\
            UNIQUE (task_id, account_id, user_id)\
        )',
                                 [
                                     "id INTEGER",
                                     "task_id INTEGER",
                                     "account_id INTEGER", 
                                     "user_id INTEGER",
                                     "last_modified datetime",
                                     "status TEXT DEFAULT ''"
                                 ]
                                 );


    DBCommon.createOrUpdateTable("project_update_app",
        "CREATE TABLE IF NOT EXISTS project_update_app (" +
            "id INTEGER PRIMARY KEY AUTOINCREMENT," +
            "account_id INTEGER," +
            "name TEXT," +
            "project_status TEXT," +
            "progress INTEGER," +
            "user_id INTEGER," +
            "description TEXT," +
            "date TEXT," +
            "project_id INTEGER," +
            "odoo_record_id INTEGER," +
            "last_modified datetime," +
            "status TEXT DEFAULT ''," +   // local sync status
            "has_draft INTEGER DEFAULT 0," +
            "create_uid INTEGER," +
            "base_write_date TEXT," +
            "mutation_seq INTEGER DEFAULT 0," +
            "UNIQUE (odoo_record_id, account_id)" +
        ")",
        [
            "id INTEGER",
            "account_id INTEGER",
            "name TEXT",
            "project_status TEXT",
            "progress INTEGER",
            "user_id INTEGER",
            "description TEXT",
            "date TEXT",
            "project_id INTEGER",
            "odoo_record_id INTEGER",
            "last_modified datetime",
            "status TEXT DEFAULT ''",
            "has_draft INTEGER DEFAULT 0",
            "create_uid INTEGER",
            "base_write_date TEXT",
            "mutation_seq INTEGER DEFAULT 0"
        ]
    );

    DBCommon.createOrUpdateTable("sync_queue",
        "CREATE TABLE IF NOT EXISTS sync_queue (" +
            "id INTEGER PRIMARY KEY AUTOINCREMENT," +
            "account_id INTEGER NOT NULL," +
            "model_name TEXT NOT NULL," +
            "table_name TEXT NOT NULL," +
            "local_id INTEGER NOT NULL," +
            "odoo_record_id INTEGER," +
            "operation TEXT NOT NULL DEFAULT 'upsert'," +
            "dirty_fields TEXT," +
            "base_write_date TEXT," +
            "queued_seq INTEGER DEFAULT 0," +
            "status TEXT NOT NULL DEFAULT 'pending'," +
            "retry_count INTEGER DEFAULT 0," +
            "next_retry_at TEXT," +
            "last_error TEXT," +
            "created_at TEXT DEFAULT (datetime('now'))," +
            "updated_at TEXT DEFAULT (datetime('now'))," +
            "UNIQUE (account_id, model_name, local_id)" +
        ")",
        [
            "id INTEGER",
            "account_id INTEGER",
            "model_name TEXT",
            "table_name TEXT",
            "local_id INTEGER",
            "odoo_record_id INTEGER",
            "operation TEXT",
            "dirty_fields TEXT",
            "base_write_date TEXT",
            "queued_seq INTEGER",
            "status TEXT",
            "retry_count INTEGER",
            "next_retry_at TEXT",
            "last_error TEXT",
            "created_at TEXT",
            "updated_at TEXT"
        ]
    );

    DBCommon.createOrUpdateTable("cached_model_schemas",
        "CREATE TABLE IF NOT EXISTS cached_model_schemas (" +
            "account_id INTEGER NOT NULL," +
            "model_name TEXT NOT NULL," +
            "fields_json TEXT NOT NULL," +
            "fetched_at TEXT NOT NULL," +
            "PRIMARY KEY (account_id, model_name)" +
        ")",
        [
            "account_id INTEGER",
            "model_name TEXT",
            "fields_json TEXT",
            "fetched_at TEXT"
        ]
    );

    DBCommon.createOrUpdateTable("project_task_type_app",
      'CREATE TABLE IF NOT EXISTS project_task_type_app (\
          id INTEGER PRIMARY KEY AUTOINCREMENT,\
          account_id INTEGER NOT NULL,\
          odoo_record_id INTEGER NOT NULL,\
          name TEXT NOT NULL,\
          description TEXT,\
          sequence INTEGER DEFAULT 0,\
          fold INTEGER DEFAULT 0,\
          legend_blocked TEXT,\
          legend_done TEXT,\
          legend_normal TEXT,\
          auto_validation_kanban_state INTEGER DEFAULT 0,\
          mail_template_id INTEGER,\
          sms_template_id INTEGER,\
          rating_template_id INTEGER,\
          user_id INTEGER,\
          active INTEGER DEFAULT 1,\
          create_date DATETIME,\
          write_date DATETIME,\
          __last_update DATETIME,\
          is_global INTEGER DEFAULT 1,\
          status TEXT,\
          favorites INTEGER DEFAULT 0,\
          has_draft INTEGER DEFAULT 0,\
          UNIQUE (odoo_record_id, account_id)\
      )',
      [
        'id INTEGER',
        'account_id INTEGER',
        'odoo_record_id INTEGER',
        'name TEXT',
        'description TEXT',
        'sequence INTEGER',
        'fold INTEGER',
        'legend_blocked TEXT',
        'legend_done TEXT',
        'legend_normal TEXT',
        'auto_validation_kanban_state INTEGER',
        'mail_template_id INTEGER',
        'sms_template_id INTEGER',
        'rating_template_id INTEGER',
        'user_id INTEGER',
        'active INTEGER',
        'create_date DATETIME',
        'write_date DATETIME',
        '__last_update DATETIME',
        'is_global INTEGER',
        'status TEXT',
        'favorites INTEGER DEFAULT 0',
        'has_draft INTEGER DEFAULT 0'
      ]
    );

    DBCommon.createOrUpdateTable("project_project_stage_app",
      'CREATE TABLE IF NOT EXISTS project_project_stage_app (\
          id INTEGER PRIMARY KEY AUTOINCREMENT,\
          account_id INTEGER NOT NULL,\
          odoo_record_id INTEGER NOT NULL,\
          name TEXT NOT NULL,\
          sequence INTEGER DEFAULT 0,\
          fold INTEGER DEFAULT 0,\
          mail_template_id INTEGER,\
          sms_template_id INTEGER,\
          active INTEGER DEFAULT 1,\
          create_date DATETIME,\
          write_date DATETIME,\
          __last_update DATETIME,\
          status TEXT,\
          favorites INTEGER DEFAULT 0,\
          has_draft INTEGER DEFAULT 0,\
          UNIQUE (odoo_record_id, account_id)\
      )',
      [
        'id INTEGER',
        'account_id INTEGER',
        'odoo_record_id INTEGER',
        'name TEXT',
        'sequence INTEGER',
        'fold INTEGER',
        'mail_template_id INTEGER',
        'sms_template_id INTEGER',
        'active INTEGER',
        'create_date DATETIME',
        'write_date DATETIME',
        '__last_update DATETIME',
        'status TEXT',
        'favorites INTEGER DEFAULT 0',
        'has_draft INTEGER DEFAULT 0'
      ]
    );

    DBCommon.createOrUpdateTable("attachment_download_app",
        "CREATE TABLE IF NOT EXISTS attachment_download_app (" +
            "id INTEGER PRIMARY KEY AUTOINCREMENT," +
            "account_id INTEGER NOT NULL," +
            "record_id INTEGER NOT NULL," +      // odoo_record_id or unique local id
            "file_name TEXT," +
            "downloaded INTEGER DEFAULT 0," +    // 0 = not downloaded, 1 = downloaded
            "UNIQUE (record_id, account_id)" +
        ")",
        [
            "id INTEGER",
            "account_id INTEGER",
            "record_id INTEGER",
            "file_name TEXT",
            "downloaded INTEGER"
        ]
    );

    // Form drafts table for auto-save functionality
    // Migrate legacy column names instead of dropping user drafts.
    var needsLegacyDraftMigration = false;
    var hasLegacyDraftTable = false;
    try {
        var legacyTableInfo = tx.executeSql(
            "SELECT name FROM sqlite_master WHERE type='table' AND name='form_drafts_legacy'"
        );
        hasLegacyDraftTable = legacyTableInfo.rows.length > 0;

        // Check if table exists and has wrong column names
        var tableInfo = tx.executeSql("PRAGMA table_info(form_drafts)");
        var hasOldSchema = false;

        for (var i = 0; i < tableInfo.rows.length; i++) {
            var colName = tableInfo.rows.item(i).name;
            if (colName === "form_data" || colName === "changed_fields") {
                hasOldSchema = true;
                break;
            }
        }

        // Preserve legacy table so we can migrate existing draft data.
        if (hasOldSchema) {
            Logger.debug("Dbinit", "Preserving legacy form_drafts table for migration...")
            if (hasLegacyDraftTable) {
                tx.executeSql(
                    "INSERT OR IGNORE INTO form_drafts_legacy " +
                    "(draft_type, record_id, account_id, page_identifier, form_data, original_data, changed_fields, is_new_record, created_at, updated_at) " +
                    "SELECT draft_type, record_id, account_id, page_identifier, form_data, original_data, changed_fields, is_new_record, created_at, updated_at " +
                    "FROM form_drafts"
                );
                tx.executeSql("DROP TABLE IF EXISTS form_drafts");
            } else {
                tx.executeSql("ALTER TABLE form_drafts RENAME TO form_drafts_legacy");
                hasLegacyDraftTable = true;
            }
            needsLegacyDraftMigration = true;
            Logger.debug("Dbinit", "Legacy form_drafts table preserved")
        } else if (hasLegacyDraftTable) {
            needsLegacyDraftMigration = true;
            Logger.debug("Dbinit", "Found existing form_drafts_legacy table, migration will continue")
        }
    } catch (e) {
        Logger.debug("Dbinit", "form_drafts table doesn't exist yet, will create fresh")
    }
    
    DBCommon.createOrUpdateTable("form_drafts",
        "CREATE TABLE IF NOT EXISTS form_drafts (" +
            "id INTEGER PRIMARY KEY AUTOINCREMENT," +
            "draft_type TEXT NOT NULL," +           // task, timesheet, project, activity, project_update
            "record_id INTEGER," +                  // NULL for new records, ID for editing existing
            "account_id INTEGER NOT NULL," +
            "page_identifier TEXT NOT NULL," +      // Unique identifier for page instance
            "draft_data TEXT NOT NULL," +           // JSON serialized form data (matches draft_manager.js)
            "original_data TEXT," +                 // JSON serialized original data
            "field_changes TEXT," +                 // JSON array of changed field names (matches draft_manager.js)
            "is_new_record INTEGER DEFAULT 0," +    // 1 if new record, 0 if editing existing
            "created_at TEXT NOT NULL," +           // ISO timestamp
            "updated_at TEXT NOT NULL," +           // ISO timestamp
            "UNIQUE (draft_type, account_id, page_identifier, record_id)" +
        ")",
        [
            "id INTEGER",
            "draft_type TEXT",
            "record_id INTEGER",
            "account_id INTEGER",
            "page_identifier TEXT",
            "draft_data TEXT",
            "original_data TEXT",
            "field_changes TEXT",
            "is_new_record INTEGER",
            "created_at TEXT",
            "updated_at TEXT"
        ]
    );

    if (needsLegacyDraftMigration || hasLegacyDraftTable) {
        try {
            tx.executeSql(
                "INSERT OR IGNORE INTO form_drafts " +
                "(draft_type, record_id, account_id, page_identifier, draft_data, original_data, field_changes, is_new_record, created_at, updated_at) " +
                "SELECT draft_type, record_id, account_id, page_identifier, form_data, original_data, changed_fields, is_new_record, created_at, updated_at " +
                "FROM form_drafts_legacy"
            );
            var missingRows = tx.executeSql(
                "SELECT COUNT(*) AS missing_count " +
                "FROM form_drafts_legacy legacy " +
                "LEFT JOIN form_drafts current " +
                "ON current.draft_type = legacy.draft_type " +
                "AND current.account_id = legacy.account_id " +
                "AND current.page_identifier = legacy.page_identifier " +
                "AND current.is_new_record = legacy.is_new_record " +
                "AND ((current.record_id = legacy.record_id) OR (current.record_id IS NULL AND legacy.record_id IS NULL)) " +
                "WHERE current.id IS NULL"
            );
            if (missingRows.rows.item(0).missing_count === 0) {
                tx.executeSql("DROP TABLE IF EXISTS form_drafts_legacy");
            } else {
                Logger.warn("Dbinit", "Keeping form_drafts_legacy table because some rows are not migrated yet")
            }
            Logger.debug("Dbinit", "Legacy form drafts migrated successfully")
        } catch (e) {
            Logger.error("Dbinit", "Failed to migrate legacy form drafts:", e)
        }
    }

    // Create indexes for form_drafts table for better query performance
    try {
        tx.executeSql(
            "CREATE INDEX IF NOT EXISTS idx_form_drafts_type_account " +
            "ON form_drafts (draft_type, account_id)"
        );
        tx.executeSql(
            "CREATE INDEX IF NOT EXISTS idx_form_drafts_record " +
            "ON form_drafts (draft_type, record_id, account_id)"
        );
        tx.executeSql(
            "CREATE INDEX IF NOT EXISTS idx_form_drafts_timestamp " +
            "ON form_drafts (created_at, updated_at)"
        );
        Logger.debug("Dbinit", "Form drafts table and indexes created successfully")
    } catch (e) {
        Logger.error("Dbinit", "Error creating form_drafts indexes:", e)
    }

    // Create query performance indexes for multi-account list/filter/chart workloads
    try {
        tx.executeSql(
            "CREATE INDEX IF NOT EXISTS idx_aal_acct_status_mod " +
            "ON account_analytic_line_app (account_id, status, last_modified, record_date)"
        );
        tx.executeSql(
            "CREATE INDEX IF NOT EXISTS idx_aal_status_mod " +
            "ON account_analytic_line_app (status, last_modified, record_date)"
        );
        tx.executeSql(
            "CREATE INDEX IF NOT EXISTS idx_aal_date " +
            "ON account_analytic_line_app (record_date)"
        );
        tx.executeSql(
            "CREATE INDEX IF NOT EXISTS idx_aal_task_sub " +
            "ON account_analytic_line_app (task_id, sub_task_id)"
        );
        tx.executeSql(
            "CREATE INDEX IF NOT EXISTS idx_aal_user " +
            "ON account_analytic_line_app (user_id)"
        );
        tx.executeSql(
            "CREATE INDEX IF NOT EXISTS idx_proj_acct_odoo " +
            "ON project_project_app (account_id, odoo_record_id)"
        );
        tx.executeSql(
            "CREATE INDEX IF NOT EXISTS idx_task_acct_odoo " +
            "ON project_task_app (account_id, odoo_record_id)"
        );
        tx.executeSql(
            "CREATE INDEX IF NOT EXISTS idx_res_users_acct_odoo " +
            "ON res_users_app (account_id, odoo_record_id)"
        );
    } catch (idxErr) {
        Logger.error("Dbinit", "Error creating performance indexes:", idxErr)
    }

    });

    initializeAutoSyncSettings();
    DBCommon.ensureDefaultLocalAccountExists();
    DBCommon.ensureDefaultLocalActivityTypes();
    DBCommon.ensureDefaultLocalTaskStages();
    DBCommon.ensureDefaultLocalProjectStages();

    try {
        db.transaction(function (tx) {
            tx.executeSql(
                "INSERT OR REPLACE INTO app_settings (key, value) VALUES (?, ?)",
                ["db_schema_version", SCHEMA_VERSION]
            );
        });
    } catch (verErr) {
        Logger.warn("Dbinit", "Could not persist db_schema_version:", verErr);
    }

    Logger.debug("Dbinit", "Database initialization complete")
}

function performPostStartupMaintenance() {
    Logger.debug("Dbinit", "Performing post-startup database maintenance...")
    syncDraftFlags();
    cleanupOrphanAccountData();
    Logger.debug("Dbinit", "Post-startup database maintenance complete")
}

/**
 * Initializes default AutoSync settings if they don't exist.
 * Called during database initialization to ensure settings are available.
 */
function initializeAutoSyncSettings() {
    try {
        var db = Sql.LocalStorage.openDatabaseSync(
            DBCommon.NAME,
            DBCommon.VERSION,
            DBCommon.DISPLAY_NAME,
            DBCommon.SIZE
        );

        db.transaction(function (tx) {
            // Default settings - only insert if key doesn't exist
            var defaults = {
                "autosync_enabled": "true",
                "sync_interval_minutes": "15",
                "sync_direction": "both",  // "both", "download_only", "upload_only"
                "startup_sync_scope": "all"  // "all", "primary_only"
            };

            for (var key in defaults) {
                if (defaults.hasOwnProperty(key)) {
                    var existing = tx.executeSql(
                        "SELECT value FROM app_settings WHERE key = ?",
                        [key]
                    );
                    if (existing.rows.length === 0) {
                        tx.executeSql(
                            "INSERT INTO app_settings (key, value) VALUES (?, ?)",
                            [key, defaults[key]]
                        );
                        Logger.debug("Dbinit", "Initialized setting: "+ key + "= "+ defaults[key])
                    }
                }
            }
        });

        Logger.debug("Dbinit", "AutoSync settings initialized")
    } catch (e) {
        Logger.error("Dbinit", "Error initializing AutoSync settings:", e)
    }
}

function syncDraftFlags() {
    try {
        var result = DraftManager.syncHasDraftFlags();
        if (result && result.success) {
            Logger.debug("Dbinit", "Draft flags synchronized at startup:", result.message)
        }
    } catch (e) {
        // Fallback: Direct implementation if import fails
        try {
            var db = Sql.LocalStorage.openDatabaseSync(
                DBCommon.NAME,
                DBCommon.VERSION,
                DBCommon.DISPLAY_NAME,
                DBCommon.SIZE
            );
            
            var updatedCount = 0;
            
            db.transaction(function(tx) {
                // Get all drafts with record IDs
                var drafts = tx.executeSql(
                    "SELECT DISTINCT draft_type, record_id FROM form_drafts WHERE record_id IS NOT NULL AND record_id > 0"
                );
                
                Logger.debug("Dbinit", "Syncing has_draft flags for "+ drafts.rows.length + "records...")
                
                // Set has_draft=1 for all records that have drafts
                for (var i = 0; i < drafts.rows.length; i++) {
                    var draft = drafts.rows.item(i);
                    var recordId = draft.record_id;
                    var draftType = draft.draft_type;
                    
                    var tableName = null;
                    if (draftType === "task") {
                        tableName = "project_task_app";
                    } else if (draftType === "timesheet") {
                        tableName = "account_analytic_line_app";
                    }
                    
                    if (tableName) {
                        tx.executeSql(
                            "UPDATE " + tableName + " SET has_draft = 1 WHERE id = ?",
                            [recordId]
                        );
                        updatedCount++;
                    }
                }
                
                // Clear has_draft=0 for tasks that don't have drafts
                var taskIds = tx.executeSql(
                    "SELECT id FROM project_task_app WHERE has_draft = 1 AND id NOT IN (SELECT record_id FROM form_drafts WHERE draft_type = 'task' AND record_id IS NOT NULL)"
                );
                for (var j = 0; j < taskIds.rows.length; j++) {
                    tx.executeSql(
                        "UPDATE project_task_app SET has_draft = 0 WHERE id = ?",
                        [taskIds.rows.item(j).id]
                    );
                    updatedCount++;
                }
                
                // Clear has_draft=0 for timesheets that don't have drafts
                var timesheetIds = tx.executeSql(
                    "SELECT id FROM account_analytic_line_app WHERE has_draft = 1 AND id NOT IN (SELECT record_id FROM form_drafts WHERE draft_type = 'timesheet' AND record_id IS NOT NULL)"
                );
                for (var k = 0; k < timesheetIds.rows.length; k++) {
                    tx.executeSql(
                        "UPDATE account_analytic_line_app SET has_draft = 0 WHERE id = ?",
                        [timesheetIds.rows.item(k).id]
                    );
                    updatedCount++;
                }
            });
            
            Logger.debug("Dbinit", "Synchronized "+ updatedCount + "has_draft flag(s) at startup")
        } catch (syncError) {
            Logger.error("Dbinit", "Error syncing draft flags:", syncError)
        }
    }
}

function cleanupOrphanAccountData() {
    try {
        var db = Sql.LocalStorage.openDatabaseSync(
            DBCommon.NAME,
            DBCommon.VERSION,
            DBCommon.DISPLAY_NAME,
            DBCommon.SIZE
        );
        db.transaction(function (tx) {
            var tables = [
                "sync_report",
                "project_project_app",
                "project_task_app",
                "account_analytic_line_app",
                "res_users_app",
                "mail_activity_type_app",
                "ir_model_app",
                "mail_activity_app",
                "ir_attachment_app",
                "project_task_assignee_app",
                "project_update_app",
                "project_task_type_app",
                "project_project_stage_app",
                "attachment_download_app",
                "form_drafts",
                "notification",
                "sync_queue",
                "cached_model_schemas"
            ];

            for (var i = 0; i < tables.length; i++) {
                try {
                    tx.executeSql("DELETE FROM " + tables[i] + " WHERE account_id NOT IN (SELECT id FROM users)");
                } catch (tableErr) {
                    Logger.debug("Dbinit", "Could not purge orphan data from " + tables[i] + ": " + tableErr);
                }
            }
        });
        Logger.debug("Dbinit", "Orphan account data cleanup complete");
    } catch (e) {
        Logger.error("Dbinit", "cleanupOrphanAccountData failed:", e);
    }
}

