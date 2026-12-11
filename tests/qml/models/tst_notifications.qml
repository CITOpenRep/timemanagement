import QtQuick 2.7
import QtTest 1.0
import QtQuick.LocalStorage 2.7 as Sql
import "../../../models/database.js" as DBCommon
import "../../../models/dbinit.js" as DbInit
import "../../../models/notifications.js" as NotificationsModel

Item {
    width: 200
    height: 200

    TestCase {
        name: "NotificationsModelTests"
        when: windowShown

        function initTestCase() {
            DbInit.initializeDatabase();
        }

        function clearTestData() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql("DELETE FROM notification WHERE account_id = 999 OR id >= 90000");
                tx.executeSql("DELETE FROM res_users_app WHERE account_id = 999");
            });
        }

        function init() {
            clearTestData();
        }

        function insertTestNotification(accountId, type, message, payload) {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql(
                    "INSERT INTO notification (account_id, message, type, payload, read_status) VALUES (?, ?, ?, ?, 0)",
                    [accountId, message, type, JSON.stringify(payload)]
                );
            });
        }

        function cleanup() {
            clearTestData();
        }

        // --- 1. Sync vs Normal Notifications ---

        function test_syncVsNormalNotifications() {
            insertTestNotification(999, "Task", "Normal task notification", { id: 1 });
            insertTestNotification(999, "Sync", "Sync failed on network timeout", { error: "timeout" });

            var normalList = NotificationsModel.getUnreadNormalNotifications();
            verify(normalList.length >= 1);
            compare(normalList[0].type !== "Sync", true);

            var syncList = NotificationsModel.getUnreadSyncNotifications();
            verify(syncList.length >= 1);
            compare(syncList[0].type, "Sync");

            var normalCount = NotificationsModel.getUnreadNormalCount();
            var syncCount = NotificationsModel.getUnreadSyncCount();
            verify(normalCount >= 1);
            verify(syncCount >= 1);

            // Clear sync notifications for account 999
            var cleared = NotificationsModel.clearSyncNotifications(999);
            verify(cleared >= 1);
            compare(NotificationsModel.getUnreadSyncCount(), 0);

            // Normal notifications should remain
            compare(NotificationsModel.getUnreadNormalCount(), normalCount);
        }

        // --- 2. Deletion ---

        function test_deleteNotification_and_deleteAll() {
            insertTestNotification(999, "Task", "Task to delete", {});
            var unread = NotificationsModel.getUnreadNotifications();
            verify(unread.length > 0);

            var beforeCount = unread.length;
            var noteId = unread[0].id;
            NotificationsModel.deleteNotification(noteId);
            compare(NotificationsModel.getUnreadNotifications().length, beforeCount - 1);

            insertTestNotification(999, "Task", "Task A", {});
            insertTestNotification(999, "Task", "Task B", {});
            NotificationsModel.deleteAllNotifications();
            compare(NotificationsModel.getUnreadNotifications().length, 0);
        }

        function test_avatarDataUri_and_dbEnrichment() {
            var pngB64 = "iVBORw0KGgoAAAANSUhEUg==";
            var jpgB64 = "/9j/4AAQSkZJRgAB";
            var svgB64 = "PD94bWwgdmVyc2lvbj0iMS4wIj8+";

            compare(NotificationsModel.avatarDataUri(pngB64), "data:image/png;base64," + pngB64);
            compare(NotificationsModel.avatarDataUri(jpgB64), "data:image/jpeg;base64," + jpgB64);
            compare(NotificationsModel.avatarDataUri(svgB64), "");
            compare(NotificationsModel.avatarDataUri(""), "");

            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql(
                    "INSERT INTO res_users_app (account_id, odoo_record_id, name, avatar_128, active) VALUES (?, ?, ?, ?, 1)",
                    [999, 501, "Alice Photo", jpgB64]
                );
                tx.executeSql(
                    "INSERT INTO res_users_app (account_id, odoo_record_id, name, avatar_128, active) VALUES (?, ?, ?, ?, 1)",
                    [999, 502, "Bob Placeholder", svgB64]
                );
            });

            insertTestNotification(999, "Task", "Task Photo", { assigner_id: 501 });
            insertTestNotification(999, "Task", "Task SVG", { assigner_id: 502, assigner_avatar: svgB64 });

            var list = NotificationsModel.getUnreadNormalNotifications();
            var photoItem = null;
            var svgItem = null;
            for (var i = 0; i < list.length; i++) {
                if (list[i].account_id === 999 && list[i].message === "Task Photo") photoItem = list[i];
                if (list[i].account_id === 999 && list[i].message === "Task SVG") svgItem = list[i];
            }
            verify(photoItem !== null);
            verify(svgItem !== null);

            var photoPayload = JSON.parse(photoItem.payload);
            compare(photoPayload.assigner_name, "Alice Photo");
            compare(photoPayload.assigner_avatar, jpgB64);

            var svgPayload = JSON.parse(svgItem.payload);
            compare(svgPayload.assigner_name, "Bob Placeholder");
            compare(svgPayload.assigner_avatar === undefined, true);
        }
    }
}
