.import "database.js" as DBCommon
    .import QtQuick.LocalStorage 2.7 as Sql

const TABLE_NAME = "notification";

/**
 * Adds a new notification to the database.
 *
 * @param {int} accountId
 * @param {string} type - One of: 'Activity', 'Task', 'Project', 'Timesheet', 'Sync'
 * @param {string} message - Short summary message
 * @param {object} payload - A JSON-compatible object
 */
function addNotification(accountId, type, message, payload) {
    try {
        var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
        db.transaction(function (tx) {
            tx.executeSql(
                `INSERT INTO ${TABLE_NAME} (account_id, message, type, payload, read_status) VALUES (?, ?, ?, ?, 0)`,
                [accountId, message, type, JSON.stringify(payload)]
            );
        });
    } catch (e) {
        DBCommon.logException("addNotification", e);
    }
}

/**
 * Deletes a notification by ID.
 *
 * @param {int} id - Notification ID
 */
function deleteNotification(id) {
    try {
        var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
        db.transaction(function (tx) {
            tx.executeSql(`DELETE FROM ${TABLE_NAME} WHERE id = ?`, [id]);
        });
    } catch (e) {
        DBCommon.logException("deleteNotification", e);
    }
}

/**
 * Deletes all notifications (for testing/clearing).
 */
function deleteAllNotifications() {
    try {
        var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
        db.transaction(function (tx) {
            tx.executeSql(`DELETE FROM ${TABLE_NAME}`);
        });
        console.log("All notifications deleted");
    } catch (e) {
        DBCommon.logException("deleteAllNotifications", e);
    }
}

/**
 * Gets full details of a single notification.
 *
 * @param {int} id - Notification ID
 * @returns {object|null}
 */
function getDetailsOfNotification(id) {
    try {
        var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
        var result = null;

        db.transaction(function (tx) {
            var rs = tx.executeSql(`SELECT * FROM ${TABLE_NAME} WHERE id = ?`, [id]);
            if (rs.rows.length > 0) {
                result = DBCommon.rowToObject(rs.rows.item(0));
            }
        });

        return result;
    } catch (e) {
        DBCommon.logException("getDetailsOfNotification", e);
        return null;
    }
}

/**
 * Retrieves all unread notifications.
 *
 * @returns {Array<object>}
 */
function getUnreadNotifications() {
    var list = [];

    try {
        var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);

        db.transaction(function (tx) {
            var rs = tx.executeSql(`SELECT * FROM ${TABLE_NAME} WHERE read_status = 0 ORDER BY timestamp DESC`);
            for (var i = 0; i < rs.rows.length; i++) {
                list.push(DBCommon.rowToObject(rs.rows.item(i)));
            }
        });

    } catch (e) {
        DBCommon.logException("getUnreadNotifications", e);
    }

    return list;
}

/**
 * Marks a notification as read.
 *
 * @param {int} id - Notification ID
 */
function markAsRead(id) {
    try {
        var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
        db.transaction(function (tx) {
            tx.executeSql(`UPDATE ${TABLE_NAME} SET read_status = 1 WHERE id = ?`, [id]);
        });
    } catch (e) {
        DBCommon.logException("markAsRead", e);
    }
}

/**
 * Marks all notifications as read.
 */
function markAllAsRead() {
    try {
        var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
        db.transaction(function (tx) {
            tx.executeSql(`UPDATE ${TABLE_NAME} SET read_status = 1 WHERE read_status = 0`);
        });
    } catch (e) {
        DBCommon.logException("markAllAsRead", e);
    }
}

/**
 * Deletes all read notifications.
 */
function deleteAllRead() {
    try {
        var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
        db.transaction(function (tx) {
            tx.executeSql(`DELETE FROM ${TABLE_NAME} WHERE read_status = 1`);
        });
    } catch (e) {
        DBCommon.logException("deleteAllRead", e);
    }
}

/**
 * Gets count of unread notifications.
 *
 * @returns {int} Count of unread notifications
 */
function getUnreadCount() {
    try {
        var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
        var count = 0;
        db.transaction(function (tx) {
            var rs = tx.executeSql(`SELECT COUNT(*) as cnt FROM ${TABLE_NAME} WHERE read_status = 0`);
            if (rs.rows.length > 0) {
                count = rs.rows.item(0).cnt;
            }
        });
        return count;
    } catch (e) {
        DBCommon.logException("getUnreadCount", e);
        return 0;
    }
}

/**
 * Deletes all unread Sync-type notifications.
 * Used to clear stale sync error notifications without affecting
 * assignment notifications (Task, Activity, Project, Timesheet).
 *
 * @param {int} [accountId] - Optional account ID to scope deletion.
 *                            If omitted, clears Sync notifications for all accounts.
 * @returns {int} Number of deleted notifications
 */
function clearSyncNotifications(accountId) {
    try {
        var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
        var deleted = 0;
        db.transaction(function (tx) {
            var sql, params;
            if (accountId !== undefined && accountId !== null) {
                sql = "DELETE FROM " + TABLE_NAME + " WHERE type = 'Sync' AND read_status = 0 AND account_id = ?";
                params = [accountId];
            } else {
                sql = "DELETE FROM " + TABLE_NAME + " WHERE type = 'Sync' AND read_status = 0";
                params = [];
            }
            var rs = tx.executeSql(sql, params);
            deleted = rs.rowsAffected || 0;
        });
        console.log("Cleared " + deleted + " sync notifications");
        return deleted;
    } catch (e) {
        DBCommon.logException("clearSyncNotifications", e);
        return 0;
    }
}

/**
 * Checks if there are any unread Sync-type notifications.
 *
 * @returns {bool} True if there are unread Sync notifications
 */
function hasSyncNotifications() {
    try {
        var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
        var hasSync = false;
        db.transaction(function (tx) {
            var rs = tx.executeSql("SELECT COUNT(*) as cnt FROM " + TABLE_NAME + " WHERE type = 'Sync' AND read_status = 0");
            if (rs.rows.length > 0) {
                hasSync = rs.rows.item(0).cnt > 0;
            }
        });
        return hasSync;
    } catch (e) {
        DBCommon.logException("hasSyncNotifications", e);
        return false;
    }
}

/**
 * Returns true when base64 image data is a real raster photo rather than an Odoo SVG placeholder.
 *
 * @param {string} value
 * @returns {bool}
 */
function isCustomRasterAvatar(value) {
    if (!value || typeof value !== "string") {
        return false;
    }
    var clean = value.replace(/\s+/g, "");
    if (!clean) {
        return false;
    }
    // Skip Odoo auto-generated SVG avatars so UI falls back to colored initials.
    if (clean.indexOf("PD94") === 0 || clean.indexOf("PHN2") === 0 ||
        clean.indexOf("<svg") === 0 || clean.indexOf("<?xml") === 0) {
        return false;
    }
    return true;
}

/**
 * Builds an Image-compatible data URI for a custom base64 avatar, or "" if none/SVG.
 *
 * @param {string} avatarBase64
 * @returns {string}
 */
function avatarDataUri(avatarBase64) {
    if (!isCustomRasterAvatar(avatarBase64)) {
        return "";
    }
    var clean = avatarBase64.replace(/\s+/g, "");
    if (clean.indexOf("data:") === 0) {
        return clean;
    }
    var mime = "image/png";
    if (clean.indexOf("/9j/") === 0) {
        mime = "image/jpeg";
    } else if (clean.indexOf("R0lG") === 0) {
        mime = "image/gif";
    } else if (clean.indexOf("UklG") === 0) {
        mime = "image/webp";
    }
    return "data:" + mime + ";base64," + clean;
}

function enrichPayloadAvatar(tx, rowObj) {
    if (!rowObj || !rowObj.payload) {
        return rowObj;
    }
    var payloadObj;
    try {
        payloadObj = typeof rowObj.payload === "string" ? JSON.parse(rowObj.payload) : rowObj.payload;
    } catch (e) {
        return rowObj;
    }
    if (!payloadObj || typeof payloadObj !== "object") {
        return rowObj;
    }

    var hasCustomAvatar = isCustomRasterAvatar(payloadObj.assigner_avatar);
    var needsName = !payloadObj.assigner_name || String(payloadObj.assigner_name).trim() === "";
    if (hasCustomAvatar && !needsName) {
        return rowObj;
    }
    if (payloadObj.assigner_avatar && !hasCustomAvatar) {
        delete payloadObj.assigner_avatar;
    }

    var accountId = rowObj.account_id || payloadObj.account_id || 0;
    var senderId = parseInt(payloadObj.assigner_id || payloadObj.create_uid || 0, 10);
    if ((!senderId || isNaN(senderId)) && rowObj.type === "ProjectUpdate") {
        senderId = parseInt(payloadObj.user_id || 0, 10);
    }

    try {
        var rs = null;
        if (senderId > 0 && accountId > 0) {
            rs = tx.executeSql(
                "SELECT name, avatar_128 FROM res_users_app WHERE account_id = ? AND odoo_record_id = ? LIMIT 1",
                [accountId, senderId]
            );
        } else if (payloadObj.assigner_name && accountId > 0) {
            rs = tx.executeSql(
                "SELECT name, avatar_128 FROM res_users_app WHERE account_id = ? AND LOWER(name) = LOWER(?) LIMIT 1",
                [accountId, String(payloadObj.assigner_name).trim()]
            );
        } else if (senderId > 0) {
            rs = tx.executeSql(
                "SELECT name, avatar_128 FROM res_users_app WHERE odoo_record_id = ? LIMIT 1",
                [senderId]
            );
        }

        if (rs && rs.rows.length > 0) {
            var uRow = rs.rows.item(0);
            if (needsName && uRow.name) {
                payloadObj.assigner_name = uRow.name;
            }
            if (!hasCustomAvatar && isCustomRasterAvatar(uRow.avatar_128)) {
                payloadObj.assigner_avatar = uRow.avatar_128;
            }
        }
    } catch (lookupErr) {
    }

    rowObj.payload = JSON.stringify(payloadObj);
    return rowObj;
}

/**
 * Retrieves all unread NON-Sync notifications (Task, Activity, Project, Timesheet).
 *
 * @returns {Array<object>}
 */
function getUnreadNormalNotifications() {
    var list = [];
    try {
        var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
        db.transaction(function (tx) {
            var rs = tx.executeSql(
                "SELECT * FROM " + TABLE_NAME + " WHERE read_status = 0 AND type != 'Sync' ORDER BY timestamp DESC"
            );
            for (var i = 0; i < rs.rows.length; i++) {
                list.push(enrichPayloadAvatar(tx, DBCommon.rowToObject(rs.rows.item(i))));
            }
        });
    } catch (e) {
        DBCommon.logException("getUnreadNormalNotifications", e);
    }
    return list;
}

/**
 * Retrieves all unread Sync-type notifications.
 *
 * @returns {Array<object>}
 */
function getUnreadSyncNotifications() {
    var list = [];
    try {
        var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
        db.transaction(function (tx) {
            var rs = tx.executeSql(
                "SELECT * FROM " + TABLE_NAME + " WHERE read_status = 0 AND type = 'Sync' ORDER BY timestamp DESC"
            );
            for (var i = 0; i < rs.rows.length; i++) {
                list.push(DBCommon.rowToObject(rs.rows.item(i)));
            }
        });
    } catch (e) {
        DBCommon.logException("getUnreadSyncNotifications", e);
    }
    return list;
}

/**
 * Gets count of unread NON-Sync notifications.
 *
 * @returns {int}
 */
function getUnreadNormalCount() {
    try {
        var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
        var count = 0;
        db.transaction(function (tx) {
            var rs = tx.executeSql(
                "SELECT COUNT(*) as cnt FROM " + TABLE_NAME + " WHERE read_status = 0 AND type != 'Sync'"
            );
            if (rs.rows.length > 0) {
                count = rs.rows.item(0).cnt;
            }
        });
        return count;
    } catch (e) {
        DBCommon.logException("getUnreadNormalCount", e);
        return 0;
    }
}

/**
 * Gets count of unread Sync-type notifications.
 *
 * @returns {int}
 */
function getUnreadSyncCount() {
    try {
        var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
        var count = 0;
        db.transaction(function (tx) {
            var rs = tx.executeSql(
                "SELECT COUNT(*) as cnt FROM " + TABLE_NAME + " WHERE read_status = 0 AND type = 'Sync'"
            );
            if (rs.rows.length > 0) {
                count = rs.rows.item(0).cnt;
            }
        });
        return count;
    } catch (e) {
        DBCommon.logException("getUnreadSyncCount", e);
        return 0;
    }
}

/**
 * Retrieves the most recent cached push notification for an Odoo record.
 * Used for deep-link fallback display when the full record is not yet in SQLite.
 *
 * @param {number} odooRecordId - The remote record ID
 * @param {string} notifType - Notification type (e.g. 'Task', 'Activity')
 * @returns {Object|null} Cached notification summary and message, or null
 */
function getCachedNotificationForRecord(odooRecordId, notifType) {
    var notif = null;
    try {
        var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
        db.transaction(function (tx) {
            var sql = "SELECT id, message, type, payload FROM " + TABLE_NAME + " WHERE (type = ? OR ? = '') ORDER BY id DESC LIMIT 20";
            var rs = tx.executeSql(sql, [notifType || "", notifType || ""]);
            for (var i = 0; i < rs.rows.length; i++) {
                var row = rs.rows.item(i);
                try {
                    var payload = JSON.parse(row.payload || "{}");
                    var recId = payload.odoo_record_id || payload.id || 0;
                    if (parseInt(recId) === parseInt(odooRecordId)) {
                        notif = {
                            id: row.id,
                            message: row.message,
                            summary: payload.summary || row.message,
                            type: row.type,
                            payload: payload
                        };
                        break;
                    }
                } catch (parseErr) {
                }
            }
        });
    } catch (e) {
        DBCommon.logException("getCachedNotificationForRecord", e);
    }
    return notif;
}
