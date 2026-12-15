.import "logger.js" as Logger
/*
 * MIT License
 *
 * Copyright (c) 2025 CIT-Services
 *
 * Permission is hereby granted, free of charge, to any person obtaining a copy
 * of this software and associated documentation files (the "Software"), to deal
 * in the Software without restriction, including without limitation the rights
 * to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 * copies of the Software, and to permit persons to whom the Software is
 * furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in all
 * copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 * SOFTWARE.
 */

.import QtQuick.LocalStorage 2.7 as Sql
.import "database.js" as DBCommon
.import "utils.js" as Utils

var DRAFT_TABLES = {
    "task": "project_task_app",
    "timesheet": "account_analytic_line_app",
    "project": "project_project_app",
    "project_update": "project_update_app",
    "activity": "mail_activity_app"
};

var DRAFT_LABELS = {
    "timesheet": "Timesheet",
    "task": "Task",
    "project": "Project",
    "activity": "Activity",
    "project_update": "Project Update"
};

var TYPE_ORDER = ["timesheet", "task", "project", "activity", "project_update"];

function _openDb() {
    return Sql.LocalStorage.openDatabaseSync(
        DBCommon.NAME,
        DBCommon.VERSION,
        DBCommon.DISPLAY_NAME,
        DBCommon.SIZE
    );
}

function _tableForType(draftType) {
    return DRAFT_TABLES[draftType] || null;
}

function getTypeLabel(draftType) {
    return DRAFT_LABELS[draftType] || draftType || "";
}

function _parseJsonSafe(rawText, fallback) {
    if (!rawText || typeof rawText !== "string") {
        return fallback;
    }
    try {
        return JSON.parse(rawText);
    } catch (e) {
        Logger.warn("Draft_manager", "Failed to parse draft JSON payload:", e);
        return fallback;
    }
}

function _extractDraftTitle(draftType, formData) {
    if (!formData || typeof formData !== "object") {
        return "";
    }
    var candidates = [formData.name, formData.summary, formData.title, formData.description, formData.notes];
    for (var i = 0; i < candidates.length; i++) {
        var raw = candidates[i];
        if (typeof raw === "string" && raw.trim() !== "") {
            var cleaned = Utils.cleanText(Utils.stripHtmlTags(raw));
            if (cleaned && cleaned.trim() !== "") {
                return cleaned.trim();
            }
        }
    }
    return "";
}

function _parseDraftRow(row, accountNames) {
    var formData = _parseJsonSafe(row.draft_data, {});
    var originalData = _parseJsonSafe(row.original_data, {});
    var changedFields = _parseJsonSafe(row.field_changes, []);
    var accId = row.account_id !== undefined && row.account_id !== null ? row.account_id : 0;
    var accName = "";
    if (accountNames && accountNames[accId]) {
        accName = accountNames[accId];
    } else if (accId <= 0) {
        accName = "Local Account";
    } else {
        accName = "Account " + accId;
    }

    return {
        id: row.id,
        draftType: row.draft_type,
        typeLabel: getTypeLabel(row.draft_type),
        recordId: row.record_id,
        accountId: accId,
        accountName: accName,
        formData: formData,
        originalData: originalData,
        createdAt: row.created_at,
        updatedAt: row.updated_at,
        changedFields: changedFields,
        changesSummary: getChangesSummary(changedFields),
        title: _extractDraftTitle(row.draft_type, formData),
        isNewRecord: row.is_new_record === 1,
        pageIdentifier: row.page_identifier
    };
}

function _setParentHasDraft(tx, draftType, recordId, flagValue) {
    if (!recordId || recordId <= 0) {
        return;
    }
    var tableName = _tableForType(draftType);
    if (!tableName) {
        return;
    }
    if (flagValue === 0) {
        var remaining = tx.executeSql(
            "SELECT COUNT(*) AS cnt FROM form_drafts WHERE draft_type = ? AND record_id = ?",
            [draftType, recordId]
        );
        if (remaining.rows.length > 0 && remaining.rows.item(0).cnt > 0) {
            return;
        }
    }
    tx.executeSql(
        "UPDATE " + tableName + " SET has_draft = ? WHERE id = ?",
        [flagValue, recordId]
    );
}

function _loadAccountNames(tx) {
    var names = { 0: "Local Account" };
    try {
        var res = tx.executeSql("SELECT id, name FROM users");
        for (var i = 0; i < res.rows.length; i++) {
            var row = res.rows.item(i);
            names[row.id] = row.name || ("Account " + row.id);
        }
    } catch (e) {
        // Standalone tests may not create the users table
    }
    return names;
}

/**
 * Saves current form state as a draft.
 * Existing records key on (draft_type, record_id, page_identifier); new records
 * share one slot per (draft_type, page_identifier) so changing account mid-form
 * updates the same draft instead of stranding orphaned rows.
 */
function saveDraft(params) {
    var draftType = params.draftType;
    var recordId = params.recordId || null;
    var accountId = params.accountId || 0;
    var formData = params.formData || {};
    var originalData = params.originalData || {};
    var pageIdentifier = params.pageIdentifier || "default";

    var result = {
        success: false,
        draftId: null,
        hasChanges: false,
        changedFields: [],
        error: ""
    };

    if (!draftType) {
        result.error = "draftType is required";
        Logger.error("Draft_manager", "Draft save failed:", result.error);
        return result;
    }

    try {
        var changedFields = getChangedFields(formData, originalData);
        result.changedFields = changedFields;
        result.hasChanges = changedFields.length > 0;

        if (!result.hasChanges) {
            result.success = true;
            return result;
        }

        var db = _openDb();
        var timestamp = Utils.getFormattedTimestampUTC();
        var isNewRecord = (recordId === null || recordId === 0 || recordId === undefined) ? 1 : 0;
        var storedRecordId = isNewRecord ? null : recordId;

        db.transaction(function(tx) {
            var checkQuery = "SELECT id FROM form_drafts WHERE draft_type = ? AND page_identifier = ?";
            var checkParams = [draftType, pageIdentifier];

            if (!isNewRecord) {
                checkQuery += " AND record_id = ?";
                checkParams.push(storedRecordId);
            } else {
                checkQuery += " AND is_new_record = 1";
            }
            checkQuery += " ORDER BY updated_at DESC, id DESC";

            var existingDraft = tx.executeSql(checkQuery, checkParams);
            var formDataJson = JSON.stringify(formData);
            var originalDataJson = JSON.stringify(originalData);
            var changedFieldsJson = JSON.stringify(changedFields);

            if (existingDraft.rows.length > 0) {
                result.draftId = existingDraft.rows.item(0).id;
                tx.executeSql(
                    "UPDATE form_drafts SET " +
                    "account_id = ?, " +
                    "draft_data = ?, " +
                    "original_data = ?, " +
                    "updated_at = ?, " +
                    "field_changes = ? " +
                    "WHERE id = ?",
                    [accountId, formDataJson, originalDataJson, timestamp, changedFieldsJson, result.draftId]
                );

                for (var d = 1; d < existingDraft.rows.length; d++) {
                    tx.executeSql("DELETE FROM form_drafts WHERE id = ?", [existingDraft.rows.item(d).id]);
                }
            } else {
                var insertResult = tx.executeSql(
                    "INSERT INTO form_drafts " +
                    "(draft_type, record_id, account_id, draft_data, original_data, created_at, updated_at, field_changes, is_new_record, page_identifier) " +
                    "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    [draftType, storedRecordId, accountId, formDataJson, originalDataJson, timestamp, timestamp, changedFieldsJson, isNewRecord, pageIdentifier]
                );
                result.draftId = parseInt(insertResult.insertId, 10);
            }

            if (!isNewRecord) {
                _setParentHasDraft(tx, draftType, storedRecordId, 1);
            }
        });

        result.success = true;
    } catch (e) {
        result.error = e.toString();
        Logger.error("Draft_manager", "Error saving draft:", result.error);
        DBCommon.logException("saveDraft", e);
    }

    return result;
}

/**
 * Loads an existing draft either by draftId or by form lookup key.
 */
function loadDraft(params) {
    params = params || {};
    var draftId = params.draftId || null;
    var draftType = params.draftType;
    var recordId = params.recordId || null;
    var pageIdentifier = params.pageIdentifier || "default";

    var result = {
        success: false,
        draft: null,
        message: ""
    };

    if (!draftId && !draftType) {
        result.message = "draftType is required";
        Logger.error("Draft_manager", "Draft load failed:", result.message);
        return result;
    }

    try {
        var db = _openDb();
        db.readTransaction(function(tx) {
            var queryResult;
            if (draftId) {
                queryResult = tx.executeSql("SELECT * FROM form_drafts WHERE id = ? LIMIT 1", [draftId]);
            } else {
                var query = "SELECT * FROM form_drafts WHERE draft_type = ? AND page_identifier = ?";
                var queryParams = [draftType, pageIdentifier];

                if (recordId !== null && recordId !== 0 && recordId !== undefined) {
                    query += " AND record_id = ?";
                    queryParams.push(recordId);
                } else {
                    query += " AND is_new_record = 1";
                }
                query += " ORDER BY updated_at DESC, id DESC LIMIT 1";
                queryResult = tx.executeSql(query, queryParams);
            }

            if (queryResult.rows.length > 0) {
                var accountNames = _loadAccountNames(tx);
                result.draft = _parseDraftRow(queryResult.rows.item(0), accountNames);
                result.success = true;
                result.message = "Draft loaded successfully";
            } else {
                result.message = "No draft found";
            }
        });
    } catch (e) {
        result.message = e.toString();
        Logger.error("Draft_manager", "Error loading draft:", result.message);
        DBCommon.logException("loadDraft", e);
    }

    return result;
}

/**
 * Deletes a draft by ID and clears has_draft if no other draft remains.
 */
function deleteDraft(draftId) {
    var result = {
        success: false,
        message: ""
    };

    if (!draftId || draftId <= 0) {
        result.message = "Invalid draftId";
        return result;
    }

    try {
        var db = _openDb();
        db.transaction(function(tx) {
            var draftInfo = tx.executeSql(
                "SELECT draft_type, record_id FROM form_drafts WHERE id = ?",
                [draftId]
            );
            tx.executeSql("DELETE FROM form_drafts WHERE id = ?", [draftId]);

            if (draftInfo.rows.length > 0) {
                var row = draftInfo.rows.item(0);
                _setParentHasDraft(tx, row.draft_type, row.record_id, 0);
            }
        });

        result.success = true;
        result.message = "Draft deleted successfully";
    } catch (e) {
        result.message = e.toString();
        Logger.error("Draft_manager", "Error deleting draft:", result.message);
        DBCommon.logException("deleteDraft", e);
    }

    return result;
}

function _buildCriteriaWhere(params) {
    var clauses = ["1=1"];
    var args = [];
    var matchSpecificRecord = params.recordId !== undefined && params.recordId !== null && params.recordId !== 0;
    var matchNewRecordDraft = params.recordId === null || params.recordId === 0;

    if (params.draftType) {
        clauses.push("draft_type = ?");
        args.push(params.draftType);
    }
    if (matchSpecificRecord) {
        clauses.push("record_id = ?");
        args.push(params.recordId);
    } else if (matchNewRecordDraft) {
        clauses.push("is_new_record = 1");
    }
    if (params.accountId !== undefined) {
        clauses.push("account_id = ?");
        args.push(params.accountId);
    }
    if (params.pageIdentifier) {
        clauses.push("page_identifier = ?");
        args.push(params.pageIdentifier);
    }
    return {
        whereSql: " WHERE " + clauses.join(" AND "),
        args: args
    };
}

/**
 * Deletes all drafts matching criteria.
 */
function deleteDrafts(params) {
    params = params || {};
    var result = {
        success: false,
        deletedCount: 0,
        message: ""
    };

    try {
        var db = _openDb();
        var filter = _buildCriteriaWhere(params);

        db.transaction(function(tx) {
            var draftsToDelete = tx.executeSql(
                "SELECT draft_type, record_id FROM form_drafts" + filter.whereSql,
                filter.args
            );
            var deleteResult = tx.executeSql(
                "DELETE FROM form_drafts" + filter.whereSql,
                filter.args
            );
            result.deletedCount = deleteResult.rowsAffected;

            for (var i = 0; i < draftsToDelete.rows.length; i++) {
                var row = draftsToDelete.rows.item(i);
                _setParentHasDraft(tx, row.draft_type, row.record_id, 0);
            }
        });

        result.success = true;
        result.message = "Deleted " + result.deletedCount + " draft(s)";
    } catch (e) {
        result.message = e.toString();
        Logger.error("Draft_manager", "Error deleting drafts:", result.message);
        DBCommon.logException("deleteDrafts", e);
    }

    return result;
}

/**
 * Deletes all stored drafts and clears has_draft across all tracked tables.
 */
function clearAllDrafts() {
    var result = {
        success: false,
        deletedCount: 0,
        message: ""
    };

    try {
        var db = _openDb();
        db.transaction(function(tx) {
            var del = tx.executeSql("DELETE FROM form_drafts");
            result.deletedCount = del.rowsAffected;

            var types = Object.keys(DRAFT_TABLES);
            for (var i = 0; i < types.length; i++) {
                var tableName = DRAFT_TABLES[types[i]];
                tx.executeSql("UPDATE " + tableName + " SET has_draft = 0 WHERE has_draft = 1");
            }
        });
        result.success = true;
        result.message = "Cleared " + result.deletedCount + " draft(s)";
    } catch (e) {
        result.message = e.toString();
        Logger.error("Draft_manager", "Error clearing all drafts:", result.message);
        DBCommon.logException("clearAllDrafts", e);
    }

    return result;
}

function getChangedFields(currentData, originalData) {
    var changedFields = [];
    if (!currentData || !originalData) {
        return changedFields;
    }

    try {
        for (var key in currentData) {
            if (currentData.hasOwnProperty(key) && !valuesAreEqual(currentData[key], originalData[key])) {
                changedFields.push(key);
            }
        }
        for (var origKey in originalData) {
            if (originalData.hasOwnProperty(origKey) && !currentData.hasOwnProperty(origKey)) {
                changedFields.push(origKey);
            }
        }
    } catch (e) {
        Logger.error("Draft_manager", "Error comparing fields:", e.toString());
    }

    return changedFields;
}

function valuesAreEqual(val1, val2) {
    if (val1 === val2) return true;
    if (val1 == null && val2 == null) return true;
    if (val1 == null || val2 == null) return false;
    if (typeof val1 !== typeof val2) return false;

    if (Array.isArray(val1) && Array.isArray(val2)) {
        if (val1.length !== val2.length) return false;
        for (var i = 0; i < val1.length; i++) {
            if (!valuesAreEqual(val1[i], val2[i])) return false;
        }
        return true;
    }

    if (typeof val1 === "object" && typeof val2 === "object") {
        var keys1 = Object.keys(val1);
        var keys2 = Object.keys(val2);
        if (keys1.length !== keys2.length) return false;
        for (var k = 0; k < keys1.length; k++) {
            var key = keys1[k];
            if (!valuesAreEqual(val1[key], val2[key])) return false;
        }
        return true;
    }

    return val1 === val2;
}

function hasUnsavedChanges(currentData, originalData) {
    return getChangedFields(currentData, originalData).length > 0;
}

/**
 * Gets all drafts, optionally filtered by accountId (-1 or undefined for all accounts).
 */
function getAllDrafts(accountId) {
    var draftList = [];

    try {
        var db = _openDb();
        db.readTransaction(function(tx) {
            var accountNames = _loadAccountNames(tx);
            var query = "SELECT * FROM form_drafts";
            var queryParams = [];

            if (accountId !== undefined && accountId !== -1) {
                query += " WHERE account_id = ?";
                queryParams.push(accountId);
            }
            query += " ORDER BY updated_at DESC, id DESC";

            var queryResult = tx.executeSql(query, queryParams);
            for (var i = 0; i < queryResult.rows.length; i++) {
                draftList.push(_parseDraftRow(queryResult.rows.item(i), accountNames));
            }
        });
    } catch (e) {
        Logger.error("Draft_manager", "Error getting all drafts:", e.toString());
        DBCommon.logException("getAllDrafts", e);
    }

    return draftList;
}

function getChangesSummary(changedFields) {
    if (!changedFields || changedFields.length === 0) {
        return "No changes";
    }
    if (changedFields.length === 1) {
        return "1 field changed: " + changedFields[0];
    }
    return changedFields.length + " fields changed: " + changedFields.join(", ");
}

/**
 * Cleans up drafts whose parent records are marked deleted or missing from the local table.
 */
function cleanupDraftsForDeletedRecords(draftType, recordIds) {
    var result = {
        success: false,
        deletedCount: 0,
        message: ""
    };

    if (!draftType) {
        result.message = "draftType is required";
        return result;
    }

    var tableName = _tableForType(draftType);
    if (!tableName) {
        result.message = "Unsupported draft type: " + draftType;
        return result;
    }

    try {
        var db = _openDb();
        db.transaction(function(tx) {
            var query = "";
            var params = [];

            if (recordIds && recordIds.length > 0) {
                var placeholders = recordIds.map(function() { return "?"; }).join(",");
                query = "DELETE FROM form_drafts WHERE draft_type = ? AND record_id IN (" + placeholders + ")";
                params = [draftType].concat(recordIds);
                tx.executeSql(
                    "UPDATE " + tableName + " SET has_draft = 0 WHERE id IN (" + placeholders + ")",
                    recordIds
                );
            } else {
                query = "DELETE FROM form_drafts WHERE draft_type = ? AND is_new_record = 0 AND record_id IS NOT NULL AND (" +
                        "record_id IN (SELECT id FROM " + tableName + " WHERE status = 'deleted') OR " +
                        "record_id NOT IN (SELECT id FROM " + tableName + "))";
                params = [draftType];
                tx.executeSql(
                    "UPDATE " + tableName + " SET has_draft = 0 WHERE status = 'deleted' AND has_draft = 1"
                );
            }

            var deleteResult = tx.executeSql(query, params);
            result.deletedCount = deleteResult.rowsAffected;
        });

        result.success = true;
        result.message = "Cleaned up " + result.deletedCount + " draft(s) for deleted " + draftType + "(s)";
    } catch (e) {
        result.message = e.toString();
        Logger.error("Draft_manager", "Error cleaning up drafts for deleted records:", result.message);
        DBCommon.logException("cleanupDraftsForDeletedRecords", e);
    }

    return result;
}

/**
 * Gets a summary of drafts grouped by type with ordered labels and detailed list items.
 */
function getDraftsSummary(accountId) {
    var summary = {
        total: 0,
        byType: {},
        formattedMessage: "",
        detailedList: []
    };

    try {
        var drafts = getAllDrafts(accountId);
        summary.total = drafts.length;

        if (drafts.length === 0) {
            summary.formattedMessage = "No unsaved drafts";
            return summary;
        }

        var typeCounts = {};
        for (var i = 0; i < drafts.length; i++) {
            var draft = drafts[i];
            var draftType = draft.draftType;
            typeCounts[draftType] = (typeCounts[draftType] || 0) + 1;

            var recordInfo = draft.isNewRecord ? "New" : "#" + draft.recordId;
            summary.detailedList.push({
                id: draft.id,
                type: draftType,
                label: draft.typeLabel,
                title: draft.title || (draft.isNewRecord ? ("New " + draft.typeLabel) : (draft.typeLabel + " #" + draft.recordId)),
                recordId: draft.recordId,
                accountId: draft.accountId,
                accountName: draft.accountName,
                isNewRecord: draft.isNewRecord,
                recordInfo: recordInfo,
                changedFields: draft.changedFields,
                changesSummary: draft.changesSummary,
                updatedAt: draft.updatedAt
            });
        }

        summary.byType = typeCounts;

        var parts = [];
        var remainingTypes = Object.keys(typeCounts);
        for (var o = 0; o < TYPE_ORDER.length; o++) {
            var orderedType = TYPE_ORDER[o];
            var count = typeCounts[orderedType];
            if (count) {
                var label = getTypeLabel(orderedType);
                parts.push(count + " " + label + (count > 1 ? "s" : ""));
            }
        }
        for (var r = 0; r < remainingTypes.length; r++) {
            var extraType = remainingTypes[r];
            if (TYPE_ORDER.indexOf(extraType) === -1) {
                var extraCount = typeCounts[extraType];
                parts.push(extraCount + " " + getTypeLabel(extraType) + (extraCount > 1 ? "s" : ""));
            }
        }

        if (parts.length === 1) {
            summary.formattedMessage = parts[0];
        } else if (parts.length === 2) {
            summary.formattedMessage = parts[0] + " and " + parts[1];
        } else {
            var last = parts.pop();
            summary.formattedMessage = parts.join(", ") + ", and " + last;
        }
    } catch (e) {
        Logger.error("Draft_manager", "Error getting drafts summary:", e.toString());
        summary.formattedMessage = "Error loading drafts";
    }

    return summary;
}

/**
 * Reconciles has_draft flags across all registered draft tables.
 */
function syncHasDraftFlags() {
    var result = {
        success: false,
        updatedCount: 0,
        message: ""
    };

    try {
        var db = _openDb();
        db.transaction(function(tx) {
            var types = Object.keys(DRAFT_TABLES);
            for (var i = 0; i < types.length; i++) {
                var draftType = types[i];
                var tableName = DRAFT_TABLES[draftType];

                var setRes = tx.executeSql(
                    "UPDATE " + tableName + " SET has_draft = 1 " +
                    "WHERE has_draft != 1 AND id IN (" +
                    "SELECT DISTINCT record_id FROM form_drafts WHERE draft_type = ? AND record_id IS NOT NULL AND record_id > 0)",
                    [draftType]
                );
                result.updatedCount += setRes.rowsAffected;

                var clearRes = tx.executeSql(
                    "UPDATE " + tableName + " SET has_draft = 0 " +
                    "WHERE has_draft = 1 AND id NOT IN (" +
                    "SELECT record_id FROM form_drafts WHERE draft_type = ? AND record_id IS NOT NULL AND record_id > 0)",
                    [draftType]
                );
                result.updatedCount += clearRes.rowsAffected;
            }
        });

        result.success = true;
        result.message = "Synchronized " + result.updatedCount + " has_draft flag(s)";
    } catch (e) {
        result.message = e.toString();
        Logger.error("Draft_manager", "Error syncing has_draft flags:", result.message);
        DBCommon.logException("syncHasDraftFlags", e);
    }

    return result;
}
