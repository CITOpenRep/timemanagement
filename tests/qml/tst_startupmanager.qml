import QtQuick 2.7
import QtTest 1.0
import QtQuick.LocalStorage 2.7 as Sql
import Lomiri.Components 1.3
import "../../models/database.js" as DBCommon
import "../../models/dbinit.js" as DbInit
import "../../qml/app"
import "../../qml/features/settings/components"

MainView {
    id: testRoot
    width: units.gu(50)
    height: units.gu(80)

    property var recordedBridgeCalls: []

    QtObject {
        id: mockBridge
        property bool ready: true
        signal messageReceived(var data)

        function call(method, args, callback) {
            testRoot.recordedBridgeCalls.push({ method: method, args: args });
            if (method === "backend.resolve_qml_db_path") {
                if (callback) callback("test_db.sqlite");
                return;
            }
            if (method === "backend.start_sync_in_background") {
                if (callback) callback(true);
                return;
            }
        }
    }

    StartupManager {
        id: manager
    }

    AccountSyncSettingsFields {
        id: syncFields
        width: units.gu(36)
        useModalPicker: false
    }

    TestCase {
        name: "StartupManagerAndSyncSettingsTests"
        when: windowShown

        function _resetDbState() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql("DELETE FROM users WHERE id > 0");
                tx.executeSql("DELETE FROM app_settings WHERE key LIKE 'last_full_sync_%'");
                tx.executeSql("INSERT OR REPLACE INTO app_settings (key, value) VALUES ('autosync_enabled', 'true')");
                tx.executeSql("INSERT OR REPLACE INTO app_settings (key, value) VALUES ('sync_interval_minutes', '15')");
                tx.executeSql("INSERT OR REPLACE INTO app_settings (key, value) VALUES ('startup_sync_scope', 'all')");
            });
        }

        function initTestCase() {
            DbInit.initializeDatabase();
        }

        function init() {
            _resetDbState();
            testRoot.recordedBridgeCalls = [];
            manager.isStartingUp = false;
            manager._syncQueueActive = false;
            manager._activeQueueAccountId = -1;
            manager.startupSyncQueue = [];
            manager.startupSyncQueueIndex = 0;
            manager.preferredAccountId = -1;
            manager._lastAttemptMsByAccount = ({});
            manager._lastFailedMsByAccount = ({});
        }

        function cleanup() {
            _resetDbState();
        }

        function test_queueContinuesAfterStartupBannerDismissed() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql("INSERT INTO users (id, name, link, database, username, is_default, autosync_enabled) VALUES (80001, 'Acc One', 'https://one.test', 'db1', 'u1', 1, 1)");
                tx.executeSql("INSERT INTO users (id, name, link, database, username, is_default, autosync_enabled) VALUES (80002, 'Acc Two', 'https://two.test', 'db2', 'u2', 0, 1)");
                tx.executeSql("INSERT INTO users (id, name, link, database, username, is_default, autosync_enabled) VALUES (80003, 'Acc Off', 'https://off.test', 'db3', 'u3', 0, 0)");
            });

            manager.startStartup(mockBridge);
            manager.triggerAutoSync(mockBridge, null, false);

            // Account 80003 is disabled; only 80001 and 80002 should be queued
            compare(manager.startupSyncQueue.length, 2);
            compare(manager.startupSyncQueue[0].id, 80001);
            compare(manager.startupSyncQueue[1].id, 80002);
            compare(manager._activeQueueAccountId, 80001);

            // Simulate the 15s safety timeout hiding the startup banner
            manager.isStartingUp = false;

            // Unrelated manual sync finish for account 89999 must not advance the queue
            mockBridge.messageReceived({
                event: "sync_account_finished",
                payload: { account_id: 89999, success: true }
            });
            compare(manager._activeQueueAccountId, 80001);

            // Account 80001 finishes -> queue must advance to 80002 even though isStartingUp is false
            mockBridge.messageReceived({
                event: "sync_account_finished",
                payload: { account_id: 80001, success: true }
            });
            compare(manager._syncQueueActive, true);
            compare(manager._activeQueueAccountId, 80002);

            // Account 80002 finishes -> queue completes cleanly
            mockBridge.messageReceived({
                event: "sync_account_finished",
                payload: { account_id: 80002, success: true }
            });
            compare(manager._syncQueueActive, false);
            compare(manager._activeQueueAccountId, -1);
        }

        function test_dueIntervalAndStartupScopeFiltering() {
            var nowMs = Date.UTC(2026, 10, 30, 12, 0, 0);
            compare(manager._isAccountDue("", 15, nowMs), true);
            compare(manager._isAccountDue("2026-11-30 11:50:00", 15, nowMs), false);
            compare(manager._isAccountDue("2026-11-30 11:40:00", 15, nowMs), true);
            compare(manager._isAccountDue("2026-11-30 11:40:00", 30, nowMs), false);

            // Failed account must respect cooldown even if last_synced_at is empty
            manager._lastFailedMsByAccount = { 80099: nowMs - (60 * 1000) };
            compare(manager._isAccountDue("", 1, nowMs, 80099), false);
            manager._lastFailedMsByAccount = { 80099: nowMs - (16 * 60 * 1000) };
            compare(manager._isAccountDue("", 15, nowMs, 80099), true);

            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql("INSERT INTO users (id, name, link, database, username, is_default, autosync_enabled, sync_interval_minutes, last_synced_at) VALUES (80010, 'Primary', 'https://p.test', 'dbp', 'up', 1, 1, 15, '2099-01-01 00:00:00')");
                tx.executeSql("INSERT INTO users (id, name, link, database, username, is_default, autosync_enabled, sync_interval_minutes, last_synced_at) VALUES (80011, 'Preferred', 'https://pref.test', 'dbpref', 'upref', 0, 1, 60, '2020-01-01 00:00:00')");
                tx.executeSql("INSERT INTO users (id, name, link, database, username, is_default, autosync_enabled, sync_interval_minutes, last_synced_at) VALUES (80012, 'Recent', 'https://rec.test', 'dbrec', 'urec', 0, 1, 60, '2099-01-01 00:00:00')");
                tx.executeSql("INSERT OR REPLACE INTO app_settings (key, value) VALUES ('last_full_sync_80010', '2026-11-30T10:00:00Z')");
                tx.executeSql("INSERT OR REPLACE INTO app_settings (key, value) VALUES ('last_full_sync_80011', '2026-11-30T10:00:00Z')");
                tx.executeSql("INSERT OR REPLACE INTO app_settings (key, value) VALUES ('last_full_sync_80012', '2026-11-30T10:00:00Z')");
            });

            manager.preferredAccountId = 80011;
            var cfg = manager._collectSyncConfig(nowMs);
            compare(cfg.accounts.length, 3);
            compare(cfg.accounts[0].id, 80011);

            // In 'all' mode, primary (80011) is queued; 80010 and 80012 are not due and already have full sync
            var qAll = manager._buildStartupQueue(cfg);
            compare(qAll.length, 1);
            compare(qAll[0].id, 80011);

            // In 'primary_only' mode, only the first account is queued even when others are due
            cfg.accounts[1].isDue = true;
            cfg.startupScope = "primary_only";
            var qPrimary = manager._buildStartupQueue(cfg);
            compare(qPrimary.length, 1);
            compare(qPrimary[0].id, 80011);
        }

        function test_accountSyncSettingsFieldsRoundTrip() {
            syncFields.loadFromSettings({
                autosync_enabled: null,
                sync_interval_minutes: null,
                sync_direction: null
            });
            var defaults = syncFields.getSelectedValues();
            compare(defaults.autosync_enabled, null);
            compare(defaults.sync_interval_minutes, null);
            compare(defaults.sync_direction, null);

            syncFields.loadFromSettings({
                autosync_enabled: 0,
                sync_interval_minutes: 60,
                sync_direction: "upload_only"
            });
            var custom = syncFields.getSelectedValues();
            compare(custom.autosync_enabled, 0);
            compare(custom.sync_interval_minutes, 60);
            compare(custom.sync_direction, "upload_only");
        }
    }
}
