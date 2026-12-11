import QtQuick 2.7
import QtTest 1.0
import QtQuick.LocalStorage 2.7 as Sql
import Lomiri.Components 1.3
import "../../qml/features/settings/pages"
import "../../models/database.js" as DBCommon
import "../../models/dbinit.js" as DbInit
import "../../models/accounts.js" as AccountsModel

MainView {
    id: mainView
    width: units.gu(45)
    height: units.gu(80)

    Settings_Accounts {
        id: accountsPage
        anchors.fill: parent
    }

    TestCase {
        name: "SettingsAccountsTests"
        when: windowShown

        function collectTexts(item, out) {
            if (!item) {
                return;
            }
            if (item.visible && typeof item.text === "string" && item.text.length > 0) {
                out.push(item.text);
            }
            var kids = item.children || [];
            for (var i = 0; i < kids.length; i++) {
                collectTexts(kids[i], out);
            }
        }

        function findChild(item, predicate) {
            if (!item) {
                return null;
            }
            if (predicate(item)) {
                return item;
            }
            var kids = item.children || [];
            for (var i = 0; i < kids.length; i++) {
                var found = findChild(kids[i], predicate);
                if (found) {
                    return found;
                }
            }
            return null;
        }

        function seedAccounts() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql("DELETE FROM sync_report WHERE account_id >= 91000");
                tx.executeSql("DELETE FROM users WHERE id >= 91000");
                tx.executeSql("DELETE FROM app_settings WHERE key IN ('autosync_enabled', 'sync_interval_minutes')");
                tx.executeSql("INSERT OR REPLACE INTO app_settings (key, value) VALUES ('autosync_enabled', 'true')");
                tx.executeSql("INSERT OR REPLACE INTO app_settings (key, value) VALUES ('sync_interval_minutes', '15')");
                tx.executeSql("UPDATE users SET is_default = 0");
                tx.executeSql(
                    "INSERT INTO users (id, name, link, database, username, api_key, is_default, autosync_enabled, sync_interval_minutes) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    [91001, "CIT Parvathy Nair", "https://cit-services.eu", "cit", "p.nair", "k1", 1, -1, 0]
                );
                tx.executeSql(
                    "INSERT INTO users (id, name, link, database, username, api_key, is_default, autosync_enabled, sync_interval_minutes) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    [91002, "Demo Marc", "https://curq.rsreehari.com", "demo", "marc", "k2", 0, 1, 60]
                );
                tx.executeSql(
                    "INSERT INTO sync_report (account_id, status, message, timestamp) VALUES (?, ?, ?, ?)",
                    [91001, "Successful", "ok", "2026-12-04T09:08:00"]
                );
                tx.executeSql(
                    "INSERT INTO sync_report (account_id, status, message, timestamp) VALUES (?, ?, ?, ?)",
                    [91002, "Failed", "timeout", "2026-12-04T09:07:00"]
                );
            });
        }

        function cleanupTestData() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql("DELETE FROM sync_report WHERE account_id >= 91000");
                tx.executeSql("DELETE FROM users WHERE id >= 91000");
                tx.executeSql("DELETE FROM app_settings WHERE key IN ('autosync_enabled', 'sync_interval_minutes')");
                tx.executeSql("UPDATE users SET is_default = 1 WHERE id = 0");
            });
        }

        function initTestCase() {
            DbInit.initializeDatabase();
        }

        function init() {
            seedAccounts();
            accountsPage.syncingAccountId = -1;
            accountsPage.fetch_accounts();
            wait(50);
        }

        function cleanup() {
            cleanupTestData();
        }

        function test_statusAndAutoSyncFormatters() {
            verify(accountsPage.formatSyncStatusText(91001).indexOf("Synced ") === 0);
            verify(accountsPage.formatSyncStatusText(91002).indexOf("Sync failed") === 0);
            compare(accountsPage.formatSyncStatusText(99999), "Not synced yet");

            accountsPage.syncingAccountId = 91001;
            compare(accountsPage.formatSyncStatusText(91001), "Syncing now...");
            accountsPage.syncingAccountId = -1;

            compare(accountsPage.formatAutoSyncLabel(91001), "15 min");
            compare(accountsPage.formatAutoSyncLabel(91002), "1 hour");

            accountsPage.accountSyncSettingsMap = { 91002: { autosync_enabled: 0 } };
            compare(accountsPage.formatAutoSyncLabel(91002), "AutoSync Off");

            accountsPage.globalAutoSyncEnabled = false;
            compare(accountsPage.formatAutoSyncLabel(91001), "AutoSync Off (Global)");
        }

        function test_renderedCardsAndDefaultSwitching() {
            var model = findChild(accountsPage, function (item) {
                return typeof item.model !== "undefined" && item.model && typeof item.model.get === "function";
            });
            verify(model !== null);
            verify(model.count >= 3);

            var texts = [];
            collectTexts(accountsPage, texts);

            verify(texts.indexOf("Local") !== -1);
            verify(texts.indexOf("Stored on this device") !== -1);
            verify(texts.indexOf("Offline") !== -1);
            verify(texts.indexOf("local://") === -1);
            verify(texts.indexOf("CIT Parvathy Nair") !== -1);
            verify(texts.indexOf("Demo Marc") !== -1);
            verify(texts.indexOf("Default") !== -1);
            verify(texts.indexOf("Add Odoo Account") !== -1);

            accountsPage.setDefaultAccount(91002);
            wait(30);
            compare(AccountsModel.getDefaultAccountId(), 91002);
        }

        function test_swipeActionsAcrossNarrowAndWideLayouts() {
            var listView = findChild(accountsPage, function (item) {
                return item.toString().indexOf("QQuickListView") !== -1;
            });
            verify(listView !== null);
            listView.forceLayout();
            wait(20);

            listView.currentIndex = 0;
            var localItem = listView.currentItem;
            verify(localItem !== null);
            compare(localItem.leadingActions, null);
            compare(localItem.trailingActions, null);

            listView.currentIndex = 1;
            var remoteItem = listView.currentItem;
            verify(remoteItem !== null);
            verify(remoteItem.leadingActions !== null);
            verify(remoteItem.trailingActions !== null);
            compare(remoteItem.leadingActions.actions.length, 1);
            compare(remoteItem.leadingActions.actions[0].iconName, "delete");
            compare(remoteItem.trailingActions.actions.length, 3);
            compare(remoteItem.trailingActions.actions[0].iconName, "edit");
            compare(remoteItem.trailingActions.actions[1].iconName, "settings");
            compare(remoteItem.trailingActions.actions[2].iconName, "note");

            mainView.width = units.gu(90);
            wait(30);
            listView.forceLayout();
            verify(remoteItem.leadingActions !== null);
            verify(remoteItem.trailingActions !== null);

            var dragY = remoteItem.height / 2;
            var startX = remoteItem.width * 0.65;
            mousePress(remoteItem, startX, dragY);
            for (var step = 1; step <= 8; step++) {
                mouseMove(remoteItem, startX - units.gu(step * 3), dragY, 15);
            }
            mouseRelease(remoteItem, startX - units.gu(24), dragY);
            wait(250);

            verify(remoteItem.swiped);
            verify(remoteItem.contentItem.x < 0);

            var wideTexts = [];
            collectTexts(accountsPage, wideTexts);
            verify(wideTexts.indexOf("Add Odoo Account") !== -1);

            mainView.width = units.gu(45);
            wait(20);
        }
    }
}
