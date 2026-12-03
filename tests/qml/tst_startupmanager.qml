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
            manager.pushRetryCount = 0;
            manager._lastRegisteredPushToken = "";
            manager._pushFallbackCalled = false;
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

            // In 'all' mode, primary (80011) is queued with 'fast' because last_full_sync exists; 80010 and 80012 are skipped
            var qAll = manager._buildStartupQueue(cfg);
            compare(qAll.length, 1);
            compare(qAll[0].id, 80011);
            compare(qAll[0].syncMode, "fast");

            // In 'primary_only' mode, only the first account is queued even when others are due
            cfg.accounts[1].isDue = true;
            cfg.startupScope = "primary_only";
            var qPrimary = manager._buildStartupQueue(cfg);
            compare(qPrimary.length, 1);
            compare(qPrimary[0].id, 80011);
            compare(qPrimary[0].syncMode, "fast");
        }

        function test_formatDraftsMessageUsesPlainTextAndCheckDraftsUsesInfoBar() {
            var formatted = manager.formatDraftsMessage({
                total: 3,
                byType: { timesheet: 1, task: 2 }
            });
            compare(formatted, "1 Timesheet, 2 Tasks");

            var openedMsg = "";
            var openedDuration = 0;
            var modalCalled = false;
            manager.infoBar = {
                open: function(msg, dur) {
                    openedMsg = msg;
                    openedDuration = dur;
                }
            };
            manager.notifPopup = {
                open: function() { modalCalled = true; }
            };

            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql("DELETE FROM form_drafts");
                tx.executeSql("INSERT INTO form_drafts (draft_type, record_id, account_id, page_identifier, draft_data, created_at, updated_at) VALUES ('task', 777, 0, 'test_page', '{}', datetime('now'), datetime('now'))");
            });

            manager.checkForUnsavedDrafts();
            verify(openedMsg.indexOf("1 Task") !== -1);
            compare(openedDuration, 8000);
            compare(modalCalled, false);

            db.transaction(function (tx) {
                tx.executeSql("DELETE FROM form_drafts");
            });
            manager.infoBar = null;
            manager.notifPopup = null;
        }

        function test_initializePushNotificationsSkipsEmptyAndDuplicateTokens() {
            manager._lastRegisteredPushToken = "";
            manager._pushFallbackCalled = false;
            manager.pushRetryCount = 0;

            var currentToken = "";
            manager.notificationSystem = {
                get_push_token: function() { return currentToken; }
            };

            // Empty token on initial attempt should wait for retry without spawning backend calls
            manager.initializePushNotifications(mockBridge);
            compare(testRoot.recordedBridgeCalls.length, 0);

            // Non-empty token registers once and ignores duplicate calls with same token
            currentToken = "tok-abc-12345";
            manager.initializePushNotifications(mockBridge);
            manager.initializePushNotifications(mockBridge);
            compare(testRoot.recordedBridgeCalls.length, 1);
            compare(testRoot.recordedBridgeCalls[0].method, "backend.save_push_token_background");
            compare(testRoot.recordedBridgeCalls[0].args[0], "tok-abc-12345");

            manager.notificationSystem = null;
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
