.import "logger.js" as Logger
.import QtQuick.LocalStorage 2.7 as Sql
.import "database.js" as DBCommon
.import "utils.js" as Utils
.import "accounts.js" as Accounts
.import "draft_manager.js" as DraftManager


function _resolveTimesheetProject(tx, row, projectColorMap) {
    var effProjId = (row.sub_project_id && row.sub_project_id > 0) ? row.sub_project_id : row.project_id;
    var projectName = "Unknown Project";
    var inheritedColor = 0;
    if (effProjId) {
        var acctId = (row.account_id !== undefined && row.account_id !== null) ? row.account_id : null;
        var rs_project = (acctId !== null) ?
            tx.executeSql("SELECT name, parent_id FROM project_project_app WHERE (odoo_record_id = ? OR id = ?) AND account_id = ? LIMIT 1", [effProjId, effProjId, acctId]) :
            tx.executeSql("SELECT name, parent_id FROM project_project_app WHERE (odoo_record_id = ? OR id = ?) LIMIT 1", [effProjId, effProjId]);

        if (rs_project.rows.length > 0) {
            var project_row = rs_project.rows.item(0);
            var parentId = project_row.parent_id || (row.sub_project_id && row.project_id && row.project_id !== effProjId ? row.project_id : null);
            if (parentId && parentId > 0 && parentId !== effProjId) {
                var rs_parent = (acctId !== null) ?
                    tx.executeSql("SELECT name FROM project_project_app WHERE (odoo_record_id = ? OR id = ?) AND account_id = ? LIMIT 1", [parentId, parentId, acctId]) :
                    tx.executeSql("SELECT name FROM project_project_app WHERE (odoo_record_id = ? OR id = ?) LIMIT 1", [parentId, parentId]);
                if (rs_parent.rows.length > 0) {
                    projectName = rs_parent.rows.item(0).name + " / " + project_row.name;
                } else {
                    projectName = project_row.name;
                }
                var parentColorKey = (acctId !== null) ? acctId + ":" + parentId : parentId;
                var effColorKey = (acctId !== null) ? acctId + ":" + effProjId : effProjId;
                inheritedColor = (projectColorMap && (projectColorMap[effColorKey] || projectColorMap[effProjId] || projectColorMap[parentColorKey] || projectColorMap[parentId])) || 0;
            } else {
                projectName = project_row.name;
                var directColorKey = (acctId !== null) ? acctId + ":" + effProjId : effProjId;
                inheritedColor = (projectColorMap && (projectColorMap[directColorKey] || projectColorMap[effProjId])) || 0;
            }
        }
    }
    return { name: projectName, color: inheritedColor };
}

function _resolveTimesheetTask(tx, row, defaultTaskName) {
    var effTaskId = (row.sub_task_id && row.sub_task_id > 0) ? row.sub_task_id : row.task_id;
    var taskName = defaultTaskName !== undefined ? defaultTaskName : "Unknown Task";
    if (effTaskId) {
        var acctId = (row.account_id !== undefined && row.account_id !== null) ? row.account_id : null;
        var rs_task = (acctId !== null) ?
            tx.executeSql("SELECT name, parent_id FROM project_task_app WHERE (odoo_record_id = ? OR id = ?) AND account_id = ? LIMIT 1", [effTaskId, effTaskId, acctId]) :
            tx.executeSql("SELECT name, parent_id FROM project_task_app WHERE (odoo_record_id = ? OR id = ?) LIMIT 1", [effTaskId, effTaskId]);

        if (rs_task.rows.length > 0) {
            var task_row = rs_task.rows.item(0);
            var parentTaskId = task_row.parent_id || (row.sub_task_id && row.task_id && row.task_id !== effTaskId ? row.task_id : null);
            if (parentTaskId && parentTaskId > 0 && parentTaskId !== effTaskId) {
                var rs_parent_task = (acctId !== null) ?
                    tx.executeSql("SELECT name FROM project_task_app WHERE (odoo_record_id = ? OR id = ?) AND account_id = ? LIMIT 1", [parentTaskId, parentTaskId, acctId]) :
                    tx.executeSql("SELECT name FROM project_task_app WHERE (odoo_record_id = ? OR id = ?) LIMIT 1", [parentTaskId, parentTaskId]);
                if (rs_parent_task.rows.length > 0) {
                    taskName = rs_parent_task.rows.item(0).name + " / " + task_row.name;
                } else {
                    taskName = task_row.name;
                }
            } else {
                taskName = task_row.name;
            }
        }
    }
    return taskName;
}

/**
 * Retrieves all non-deleted timesheet entries from the local SQLite database.
 *
 * Joins related data from `project_project_app`, `users`, `res_users_app`, and `project_task_app`
 * to enrich the timesheet list with human-readable project, task, instance, and user names.
 *
 * @returns {Array<Object>} - A list of enriched timesheet entries.
 */
function fetchTimesheetsByStatus(status, accountId) {
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var timesheetList = [];

    try {
        db.transaction(function (tx) {
            // Build map of odoo_record_id and local id -> color_pallet
            var projectColorMap = {};
            var projectResult = tx.executeSql("SELECT id, odoo_record_id, color_pallet FROM project_project_app");
            for (var j = 0; j < projectResult.rows.length; j++) {
                var projectRow = projectResult.rows.item(j);
                if (projectRow.odoo_record_id) {
                    projectColorMap[projectRow.odoo_record_id] = projectRow.color_pallet;
                }
                if (projectRow.id) {
                    projectColorMap[projectRow.id] = projectRow.color_pallet;
                }
            }

            var query = "";
            var params = [];


            if (!status || status.toLowerCase() === "all") {
                query = "SELECT * FROM account_analytic_line_app WHERE account_id = ? AND (status IS NULL OR status != 'deleted') ORDER BY COALESCE(last_modified, record_date) DESC, id DESC";
                params = [accountId];
            } else if (status === "draft") {
                query = "SELECT * FROM account_analytic_line_app WHERE account_id = ? AND (status = 'draft' OR status = 'saved') ORDER BY COALESCE(last_modified, record_date) DESC, id DESC";
                params = [accountId];
            } else {
                query = "SELECT * FROM account_analytic_line_app WHERE account_id = ? AND status = ? ORDER BY COALESCE(last_modified, record_date) DESC, id DESC";
                params = [accountId, status];
            }

            Logger.debug("Timesheet", "Executing fetchTimesheetsByStatus query:", query, "with params:", params)
            var result = tx.executeSql(query, params);
            Logger.debug("Timesheet", "Found", result.rows.length, "timesheets for account:", accountId)

            for (var i = 0; i < result.rows.length; i++) {
                var row = result.rows.item(i);

                var quadrantMap = {
                    0: "Unknown",
                    1: "Do",
                    2: "Plan",
                    3: "Delegate",
                    4: "Delete"
                };

                var projInfo = _resolveTimesheetProject(tx, row, projectColorMap);
                var projectName = projInfo.name;
                var inheritedColor = projInfo.color;
                var taskName = _resolveTimesheetTask(tx, row, "Unknown Task");

                // Resolve instance and user names
                var instanceName = "", userName = "";
                if (row.account_id !== undefined && row.account_id !== null) {
                    var rs_instance = tx.executeSql("SELECT name FROM users WHERE id = ? LIMIT 1", [row.account_id]);
                    if (rs_instance.rows.length > 0) instanceName = rs_instance.rows.item(0).name;
                }

                if (row.user_id !== undefined && row.user_id !== null) {
                    var rs_user = tx.executeSql("SELECT name FROM res_users_app WHERE (odoo_record_id = ? OR id = ?) LIMIT 1", [row.user_id, row.user_id]);
                    if (rs_user.rows.length > 0) userName = rs_user.rows.item(0).name;
                }

                timesheetList.push({
                    id: row.id,
                    instance: instanceName,
                    name: row.name || '',
                    spentHours: Utils.convertDecimalHoursToHHMM(row.unit_amount),
                    project: projectName,
                    quadrant: _QUADRANT_MAP[row.quadrant_id] || "Unknown",
                    date: row.record_date,
                    status: row.status,
                    task: taskName,
                    user: userName,
                    timer_type: row.timer_type || 'manual',
                    color_pallet: parseInt(inheritedColor) || 0,
                    has_draft: row.has_draft || 0
                });
            }
        });
    } catch (e) {
        Logger.error("Timesheet", "Error in fetchTimesheetsByStatus:", e.message)
        DBCommon.logException("fetchTimesheetsByStatus", e);
    }

    return timesheetList;
}
function fetchTimesheetsForAllAccounts(status) {
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var timesheetList = [];

    try {
        db.transaction(function (tx) {
            var projectColorMap = {};
            var projectResult = tx.executeSql("SELECT id, odoo_record_id, color_pallet FROM project_project_app");
            for (var j = 0; j < projectResult.rows.length; j++) {
                var projectRow = projectResult.rows.item(j);
                if (projectRow.odoo_record_id) {
                    projectColorMap[projectRow.odoo_record_id] = projectRow.color_pallet;
                }
                if (projectRow.id) {
                    projectColorMap[projectRow.id] = projectRow.color_pallet;
                }
            }
            var query = "";
            var params = [];

            if (!status || status.toLowerCase() === "all") {
                query = "SELECT * FROM account_analytic_line_app WHERE status IS NULL OR status != 'deleted' ORDER BY COALESCE(last_modified, record_date) DESC, id DESC";
                params = [];
            } else if (status === "draft") {
                query = "SELECT * FROM account_analytic_line_app WHERE (status = 'draft' OR status = 'saved') ORDER BY COALESCE(last_modified, record_date) DESC, id DESC";
                params = [];
            } else {
                query = "SELECT * FROM account_analytic_line_app WHERE status = ? ORDER BY COALESCE(last_modified, record_date) DESC, id DESC";
                params = [status];
            }

            // console.log("Executing fetchTimesheetsForAllAccounts query:", query, "with params:", params);
            var result = tx.executeSql(query, params);
            // console.log("Found", result.rows.length, "timesheets for all accounts");

            for (var i = 0; i < result.rows.length; i++) {
                var row = result.rows.item(i);

                var quadrantMap = {
                    0: "Unknown",
                    1: "Do",
                    2: "Plan",
                    3: "Delegate",
                    4: "Delete"
                };

                var projInfo = _resolveTimesheetProject(tx, row, projectColorMap);
                var projectName = projInfo.name;
                var inheritedColor = projInfo.color;
                var taskName = _resolveTimesheetTask(tx, row, "Unknown Task");

                // Resolve instance and user names
                var instanceName = "", userName = "";
                if (row.account_id !== undefined && row.account_id !== null) {
                    var rs_instance = tx.executeSql("SELECT name FROM users WHERE id = ? LIMIT 1", [row.account_id]);
                    if (rs_instance.rows.length > 0) instanceName = rs_instance.rows.item(0).name;
                }

                if (row.user_id !== undefined && row.user_id !== null) {
                    var rs_user = tx.executeSql("SELECT name FROM res_users_app WHERE (odoo_record_id = ? OR id = ?) LIMIT 1", [row.user_id, row.user_id]);
                    if (rs_user.rows.length > 0) userName = rs_user.rows.item(0).name;
                }

                timesheetList.push({
                    id: row.id,
                    instance: instanceName,
                    name: row.name || '',
                    spentHours: Utils.convertDecimalHoursToHHMM(row.unit_amount),
                    project: projectName,
                    quadrant: _QUADRANT_MAP[row.quadrant_id] || "Unknown",
                    date: row.record_date,
                    status: row.status,
                    task: taskName,
                    user: userName,
                    timer_type: row.timer_type || 'manual',
                    color_pallet: parseInt(inheritedColor) || 0,
                    has_draft: row.has_draft || 0
                });
            }
        });
    } catch (e) {
        Logger.error("Timesheet", "Error in fetchTimesheetsForAllAccounts:", e.message)
        DBCommon.logException("fetchTimesheetsForAllAccounts", e);
    }

    return timesheetList;
}

/**
 * Paginated version of fetchTimesheetsByStatus for infinite scroll.
 * 
 * @param {string} status - Status filter: 'all', 'active', 'draft', etc.
 * @param {number} accountId - Account ID to filter by.
 * @param {number} limit - Maximum number of items to return.
 * @param {number} offset - Number of items to skip.
 * @returns {Array<Object>} - A list of enriched timesheet entries.
 */
function fetchTimesheetsByStatusPaginated(status, accountId, limit, offset) {
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var timesheetList = [];
    limit = limit || 10;
    offset = offset || 0;

    try {
        db.transaction(function (tx) {
            var projectColorMap = {};
            var projectResult = tx.executeSql("SELECT id, odoo_record_id, color_pallet FROM project_project_app");
            for (var j = 0; j < projectResult.rows.length; j++) {
                var projectRow = projectResult.rows.item(j);
                if (projectRow.odoo_record_id) {
                    projectColorMap[projectRow.odoo_record_id] = projectRow.color_pallet;
                }
                if (projectRow.id) {
                    projectColorMap[projectRow.id] = projectRow.color_pallet;
                }
            }

            var query = "";
            var params = [];

            if (!status || status.toLowerCase() === "all") {
                query = "SELECT * FROM account_analytic_line_app WHERE account_id = ? AND (status IS NULL OR status != 'deleted') ORDER BY COALESCE(last_modified, record_date) DESC, id DESC LIMIT ? OFFSET ?";
                params = [accountId, limit, offset];
            } else if (status === "draft") {
                query = "SELECT * FROM account_analytic_line_app WHERE account_id = ? AND (status = 'draft' OR status = 'saved') ORDER BY COALESCE(last_modified, record_date) DESC, id DESC LIMIT ? OFFSET ?";
                params = [accountId, limit, offset];
            } else {
                query = "SELECT * FROM account_analytic_line_app WHERE account_id = ? AND status = ? ORDER BY COALESCE(last_modified, record_date) DESC, id DESC LIMIT ? OFFSET ?";
                params = [accountId, status, limit, offset];
            }

            var result = tx.executeSql(query, params);

            for (var i = 0; i < result.rows.length; i++) {
                var row = result.rows.item(i);
                var quadrantMap = { 0: "Unknown", 1: "Do", 2: "Plan", 3: "Delegate", 4: "Delete" };

                var projInfo = _resolveTimesheetProject(tx, row, projectColorMap);
                var projectName = projInfo.name;
                var inheritedColor = projInfo.color;
                var taskName = _resolveTimesheetTask(tx, row, "");

                var instanceName = "", userName = "";
                if (row.account_id !== undefined && row.account_id !== null) {
                    var rs_instance = tx.executeSql("SELECT name FROM users WHERE id = ? LIMIT 1", [row.account_id]);
                    if (rs_instance.rows.length > 0) instanceName = rs_instance.rows.item(0).name;
                }
                if (row.user_id !== undefined && row.user_id !== null) {
                    var rs_user = tx.executeSql("SELECT name FROM res_users_app WHERE (odoo_record_id = ? OR id = ?) LIMIT 1", [row.user_id, row.user_id]);
                    if (rs_user.rows.length > 0) userName = rs_user.rows.item(0).name;
                }

                timesheetList.push({
                    id: row.id,
                    instance: instanceName,
                    account_id: (row.account_id !== undefined && row.account_id !== null) ? row.account_id : 0,
                    name: row.name || '',
                    spentHours: Utils.convertDecimalHoursToHHMM(row.unit_amount),
                    project: projectName,
                    quadrant: _QUADRANT_MAP[row.quadrant_id] || "Unknown",
                    date: row.record_date,
                    status: row.status,
                    task: taskName,
                    user: userName,
                    timer_type: row.timer_type || 'manual',
                    color_pallet: parseInt(inheritedColor) || 0,
                    has_draft: row.has_draft || 0
                });
            }
        });
    } catch (e) {
        Logger.error("Timesheet", "Error in fetchTimesheetsByStatusPaginated:", e.message)
        DBCommon.logException("fetchTimesheetsByStatusPaginated", e);
    }

    return timesheetList;
}

/**
 * Paginated version of fetchTimesheetsForAllAccounts for infinite scroll.
 * 
 * @param {string} status - Status filter: 'all', 'active', 'draft', etc.
 * @param {number} limit - Maximum number of items to return.
 * @param {number} offset - Number of items to skip.
 * @returns {Array<Object>} - A list of enriched timesheet entries.
 */
function fetchTimesheetsForAllAccountsPaginated(status, limit, offset) {
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var timesheetList = [];
    limit = limit || 30;
    offset = offset || 0;

    try {
        db.transaction(function (tx) {
            var projectColorMap = {};
            var projectResult = tx.executeSql("SELECT id, odoo_record_id, color_pallet FROM project_project_app");
            for (var j = 0; j < projectResult.rows.length; j++) {
                var projectRow = projectResult.rows.item(j);
                if (projectRow.odoo_record_id) {
                    projectColorMap[projectRow.odoo_record_id] = projectRow.color_pallet;
                }
                if (projectRow.id) {
                    projectColorMap[projectRow.id] = projectRow.color_pallet;
                }
            }

            var query = "";
            var params = [];

            if (!status || status.toLowerCase() === "all") {
                query = "SELECT * FROM account_analytic_line_app WHERE status IS NULL OR status != 'deleted' ORDER BY COALESCE(last_modified, record_date) DESC, id DESC LIMIT ? OFFSET ?";
                params = [limit, offset];
            } else if (status === "draft") {
                query = "SELECT * FROM account_analytic_line_app WHERE (status = 'draft' OR status = 'saved') ORDER BY COALESCE(last_modified, record_date) DESC, id DESC LIMIT ? OFFSET ?";
                params = [limit, offset];
            } else {
                query = "SELECT * FROM account_analytic_line_app WHERE status = ? ORDER BY COALESCE(last_modified, record_date) DESC, id DESC LIMIT ? OFFSET ?";
                params = [status, limit, offset];
            }

            var result = tx.executeSql(query, params);

            for (var i = 0; i < result.rows.length; i++) {
                var row = result.rows.item(i);
                var quadrantMap = { 0: "Unknown", 1: "Do", 2: "Plan", 3: "Delegate", 4: "Delete" };

                var projInfo = _resolveTimesheetProject(tx, row, projectColorMap);
                var projectName = projInfo.name;
                var inheritedColor = projInfo.color;
                var taskName = _resolveTimesheetTask(tx, row, "");

                var instanceName = "", userName = "";
                if (row.account_id !== undefined && row.account_id !== null) {
                    var rs_instance = tx.executeSql("SELECT name FROM users WHERE id = ? LIMIT 1", [row.account_id]);
                    if (rs_instance.rows.length > 0) instanceName = rs_instance.rows.item(0).name;
                }
                if (row.user_id !== undefined && row.user_id !== null) {
                    var rs_user = tx.executeSql("SELECT name FROM res_users_app WHERE (odoo_record_id = ? OR id = ?) LIMIT 1", [row.user_id, row.user_id]);
                    if (rs_user.rows.length > 0) userName = rs_user.rows.item(0).name;
                }

                timesheetList.push({
                    id: row.id,
                    instance: instanceName,
                    account_id: (row.account_id !== undefined && row.account_id !== null) ? row.account_id : 0,
                    name: row.name || '',
                    spentHours: Utils.convertDecimalHoursToHHMM(row.unit_amount),
                    project: projectName,
                    quadrant: _QUADRANT_MAP[row.quadrant_id] || "Unknown",
                    date: row.record_date,
                    status: row.status,
                    task: taskName,
                    user: userName,
                    timer_type: row.timer_type || 'manual',
                    color_pallet: parseInt(inheritedColor) || 0,
                    has_draft: row.has_draft || 0
                });
            }
        });
    } catch (e) {
        Logger.error("Timesheet", "Error in fetchTimesheetsForAllAccountsPaginated:", e.message)
        DBCommon.logException("fetchTimesheetsForAllAccountsPaginated", e);
    }

    return timesheetList;
}

/**
 * Retrieves all non-deleted timesheet entries for a specific task from the local SQLite database.
 *
 * @param {number} taskOdooRecordId - The Odoo record ID of the task.
 * @param {number} accountId - The account ID (optional, if provided will filter by account).
 * @param {string} status - The status filter: 'all', 'active', 'draft', etc.
 * @returns {Array<Object>} - A list of enriched timesheet entries for the task.
 */
function getTimesheetsForTask(taskOdooRecordId, accountId, status, startDate, endDate, userId) {
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var timesheetList = [];

    try {
        db.transaction(function (tx) {
            // Build map of odoo_record_id -> color_pallet
            var projectColorMap = {};
            var projectResult = tx.executeSql("SELECT odoo_record_id, color_pallet FROM project_project_app");
            for (var j = 0; j < projectResult.rows.length; j++) {
                var projectRow = projectResult.rows.item(j);
                projectColorMap[projectRow.odoo_record_id] = projectRow.color_pallet;
            }

            var query = "";
            var params = [];

            // Build query based on status and accountId
            var baseQuery = "SELECT * FROM account_analytic_line_app WHERE task_id = ?";
            var dateCondition = "";
            var hasUserFilter = (userId !== undefined && userId !== null && userId !== -1 && userId !== "-1");

            if (startDate) {
                dateCondition += " AND DATE(record_date) >= DATE(?)";
            }
            if (endDate) {
                dateCondition += " AND DATE(record_date) <= DATE(?)";
            }
            var userFilter = hasUserFilter ? Accounts.buildUserFilterSQL(userId, accountId, "") : { clause: "", params: [] };
            if (userFilter.clause) {
                dateCondition += " AND " + userFilter.clause;
            }

            if (!status || status.toLowerCase() === "all") {
                if (accountId && accountId > 0) {
                    query = baseQuery + " AND account_id = ? AND (status IS NULL OR status != 'deleted')" + dateCondition + " ORDER BY COALESCE(last_modified, record_date) DESC, id DESC";
                    params = [taskOdooRecordId, accountId];
                } else {
                    query = baseQuery + " AND (status IS NULL OR status != 'deleted')" + dateCondition + " ORDER BY COALESCE(last_modified, record_date) DESC, id DESC";
                    params = [taskOdooRecordId];
                }
            } else {
                if (accountId && accountId > 0) {
                    query = baseQuery + " AND account_id = ? AND status = ?" + dateCondition + " ORDER BY COALESCE(last_modified, record_date) DESC, id DESC";
                    params = [taskOdooRecordId, accountId, status];
                } else {
                    query = baseQuery + " AND status = ?" + dateCondition + " ORDER BY COALESCE(last_modified, record_date) DESC, id DESC";
                    params = [taskOdooRecordId, status];
                }
            }

            if (startDate) params.push(startDate);
            if (endDate) params.push(endDate);
            if (userFilter.params && userFilter.params.length > 0) {
                params = params.concat(userFilter.params);
            }

            Logger.debug("Timesheet", "Executing getTimesheetsForTask query:", query, "with params:", params)
            var result = tx.executeSql(query, params);
            Logger.debug("Timesheet", "Found", result.rows.length, "timesheets for task:", taskOdooRecordId)

            for (var i = 0; i < result.rows.length; i++) {
                var row = result.rows.item(i);

                var quadrantMap = {
                    0: "Unknown",
                    1: "Do",
                    2: "Plan",
                    3: "Delegate",
                    4: "Delete"
                };

                var projInfo = _resolveTimesheetProject(tx, row, projectColorMap);
                var projectName = projInfo.name;
                var inheritedColor = projInfo.color;
                var taskName = _resolveTimesheetTask(tx, row, "Unknown Task");

                // Resolve instance and user names
                var instanceName = "", userName = "";
                if (row.account_id !== undefined && row.account_id !== null) {
                    var rs_instance = tx.executeSql("SELECT name FROM users WHERE id = ? LIMIT 1", [row.account_id]);
                    if (rs_instance.rows.length > 0) instanceName = rs_instance.rows.item(0).name;
                }

                if (row.user_id !== undefined && row.user_id !== null) {
                    var rs_user = tx.executeSql("SELECT name, login FROM res_users_app WHERE (odoo_record_id = ? OR id = ?) LIMIT 1", [row.user_id, row.user_id]);
                    if (rs_user.rows.length > 0) {
                        userName = rs_user.rows.item(0).name || rs_user.rows.item(0).login || "";
                    } else if (row.account_id === 0) {
                        userName = "Local User";
                    }
                }

                timesheetList.push({
                    id: row.id,
                    instance: instanceName,
                    name: row.name || '',
                    spentHours: Utils.convertDecimalHoursToHHMM(row.unit_amount),
                    project: projectName,
                    quadrant: _QUADRANT_MAP[row.quadrant_id] || "Unknown",
                    date: row.record_date,
                    status: row.status,
                    task: taskName,
                    user: userName,
                    timer_type: row.timer_type || 'manual',
                    color_pallet: parseInt(inheritedColor) || 0,
                    has_draft: row.has_draft || 0
                });
            }
        });
    } catch (e) {
        Logger.error("Timesheet", "Error in getTimesheetsForTask:", e.message)
        DBCommon.logException("getTimesheetsForTask", e);
    }

    return timesheetList;
}

/**
 * Paginated version of getTimesheetsForTask for infinite scroll.
 *
 * @param {number} taskOdooRecordId - The Odoo record ID of the task.
 * @param {number} accountId - The account ID (optional, if provided will filter by account).
 * @param {string} status - The status filter: 'all', 'active', 'draft', etc.
 * @param {number} limit - Maximum number of items to return.
 * @param {number} offset - Number of items to skip.
 * @returns {Array<Object>} - A list of enriched timesheet entries for the task.
 */
function getTimesheetsForTaskPaginated(taskOdooRecordId, accountId, status, limit, offset) {
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var timesheetList = [];
    limit = limit || 30;
    offset = offset || 0;

    try {
        db.transaction(function (tx) {
            // Build map of odoo_record_id -> color_pallet
            var projectColorMap = {};
            var projectResult = tx.executeSql("SELECT odoo_record_id, color_pallet, account_id FROM project_project_app");
            for (var j = 0; j < projectResult.rows.length; j++) {
                var projectRow = projectResult.rows.item(j);
                var colorKey = projectRow.account_id + ":" + projectRow.odoo_record_id;
                projectColorMap[colorKey] = projectRow.color_pallet;
            }

            var query = "";
            var params = [];

            // Build query based on status and accountId with LIMIT/OFFSET
            if (!status || status.toLowerCase() === "all") {
                if (accountId && accountId > 0) {
                    query = "SELECT * FROM account_analytic_line_app WHERE task_id = ? AND account_id = ? AND (status IS NULL OR status != 'deleted') ORDER BY COALESCE(last_modified, record_date) DESC, id DESC LIMIT ? OFFSET ?";
                    params = [taskOdooRecordId, accountId, limit, offset];
                } else {
                    query = "SELECT * FROM account_analytic_line_app WHERE task_id = ? AND (status IS NULL OR status != 'deleted') ORDER BY COALESCE(last_modified, record_date) DESC, id DESC LIMIT ? OFFSET ?";
                    params = [taskOdooRecordId, limit, offset];
                }
            } else {
                if (accountId && accountId > 0) {
                    query = "SELECT * FROM account_analytic_line_app WHERE task_id = ? AND account_id = ? AND status = ? ORDER BY COALESCE(last_modified, record_date) DESC, id DESC LIMIT ? OFFSET ?";
                    params = [taskOdooRecordId, accountId, status, limit, offset];
                } else {
                    query = "SELECT * FROM account_analytic_line_app WHERE task_id = ? AND status = ? ORDER BY COALESCE(last_modified, record_date) DESC, id DESC LIMIT ? OFFSET ?";
                    params = [taskOdooRecordId, status, limit, offset];
                }
            }

            var result = tx.executeSql(query, params);

            for (var i = 0; i < result.rows.length; i++) {
                var row = result.rows.item(i);

                var quadrantMap = {
                    0: "Unknown",
                    1: "Do",
                    2: "Plan",
                    3: "Delegate",
                    4: "Delete"
                };

                var projInfo = _resolveTimesheetProject(tx, row, projectColorMap);
                var projectName = projInfo.name;
                var inheritedColor = projInfo.color;
                var taskName = _resolveTimesheetTask(tx, row, "Unknown Task");

                // Resolve instance and user names
                var instanceName = "", userName = "";
                if (row.account_id !== undefined && row.account_id !== null) {
                    var rs_instance = tx.executeSql("SELECT name FROM users WHERE id = ? LIMIT 1", [row.account_id]);
                    if (rs_instance.rows.length > 0) instanceName = rs_instance.rows.item(0).name;
                }

                if (row.user_id !== undefined && row.user_id !== null) {
                    var rs_user = tx.executeSql("SELECT name FROM res_users_app WHERE (odoo_record_id = ? OR id = ?) LIMIT 1", [row.user_id, row.user_id]);
                    if (rs_user.rows.length > 0) userName = rs_user.rows.item(0).name;
                }

                timesheetList.push({
                    id: row.id,
                    instance: instanceName,
                    name: row.name || '',
                    spentHours: Utils.convertDecimalHoursToHHMM(row.unit_amount),
                    project: projectName,
                    quadrant: _QUADRANT_MAP[row.quadrant_id] || "Unknown",
                    date: row.record_date,
                    status: row.status,
                    task: taskName,
                    user: userName,
                    timer_type: row.timer_type || 'manual',
                    color_pallet: parseInt(inheritedColor) || 0,
                    has_draft: row.has_draft || 0
                });
            }
        });
    } catch (e) {
        Logger.error("Timesheet", "Error in getTimesheetsForTaskPaginated:", e.message)
        DBCommon.logException("getTimesheetsForTaskPaginated", e);
    }

    return timesheetList;
}

function getTimesheetDisplayName(timesheetId) {
    if (!timesheetId || timesheetId <= 0) return "";
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var displayName = "";
    try {
        db.transaction(function (tx) {
            var rs = tx.executeSql(
                "SELECT t.name AS ts_name, p.name AS project_name, tk.name AS task_name " +
                "FROM account_analytic_line_app t " +
                "LEFT JOIN project_project_app p ON (t.project_id = p.odoo_record_id OR t.project_id = p.id) " +
                "LEFT JOIN project_task_app tk ON (t.task_id = tk.odoo_record_id OR t.task_id = tk.id) " +
                "WHERE t.id = ? LIMIT 1",
                [timesheetId]
            );
            if (rs.rows.length > 0) {
                var row = rs.rows.item(0);
                if (row.ts_name && row.ts_name.trim() !== "") {
                    displayName = row.ts_name.trim();
                } else if (row.project_name && row.project_name.trim() !== "") {
                    displayName = row.project_name.trim() + (row.task_name ? " - " + row.task_name.trim() : "");
                } else if (row.task_name && row.task_name.trim() !== "") {
                    displayName = row.task_name.trim();
                }
            }
        });
    } catch (e) {
        DBCommon.logException("getTimesheetDisplayName", e);
    }
    return displayName;
}

function getTimesheetNameById(timesheetId) {
    var displayName = getTimesheetDisplayName(timesheetId);
    if (displayName && displayName.trim() !== "") {
        return displayName;
    }

    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var name = "";
    try {
        db.transaction(function (tx) {
            var rs = tx.executeSql("SELECT name FROM account_analytic_line_app WHERE id = ?", [timesheetId]);
            if (rs.rows.length > 0 && rs.rows.item(0).name) {
                name = rs.rows.item(0).name;
            }
        });
    } catch (e) {
        DBCommon.logException("getTimesheetNameById", e);
    }
    return name;
}

/**
 * Checks if a timesheet is ready to be synced to Odoo.
 * Both project (or sub-project) and task (or sub-task) must be assigned to prevent sync errors.
 *
 * @param {number} timesheetId - The ID of the timesheet to check
 * @returns {boolean} - True if the timesheet has both project and task assigned, false otherwise
 */
function isTimesheetReadyToRecord(timesheetId) {
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var ready = false;

    try {
        db.transaction(function (tx) {
            var rs = tx.executeSql(
                "SELECT project_id, sub_project_id, task_id, sub_task_id FROM account_analytic_line_app WHERE id = ? LIMIT 1",
                [timesheetId]
            );

            if (rs.rows.length > 0) {
                var row = rs.rows.item(0);
                //  console.log("Project id " +row.project_id)
                //  console.log("SubProject id " + row.sub_project_id)
                //  console.log("Task id " +row.task_id  )
                //  console.log("SubTask id " +row.sub_task_id)

                var hasProjectOrSubproject = (row.project_id && row.project_id > 0) ||
                    (row.sub_project_id && row.sub_project_id > 0);

                var hasTaskOrSubtask = (row.task_id && row.task_id > 0) ||
                    (row.sub_task_id && row.sub_task_id > 0);

                // Both project and task are mandatory for sync to prevent sync errors
                ready = hasProjectOrSubproject && hasTaskOrSubtask;
            } else {
                Logger.debug("Timesheet", "Timesheet ID " + timesheetId + " not found in DB.")
            }
        });
    } catch (e) {
        Logger.debug("Timesheet", "isTimesheetReadyToRecord failed:", e)
    }

    return ready;
}

/**
 * Checks if a timesheet is ready to start timer tracking.
 * Only requires a project (or sub-project) to be assigned, allowing draft timesheets to be tracked.
 *
 * @param {number} timesheetId - The ID of the timesheet to check
 * @returns {boolean} - True if the timesheet has a project assigned, false otherwise
 */
function isTimesheetReadyToStartTimer(timesheetId) {
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var ready = false;

    try {
        db.transaction(function (tx) {
            var rs = tx.executeSql(
                "SELECT project_id, sub_project_id FROM account_analytic_line_app WHERE id = ? LIMIT 1",
                [timesheetId]
            );

            if (rs.rows.length > 0) {
                var row = rs.rows.item(0);

                var hasProjectOrSubproject = (row.project_id && row.project_id > 0) ||
                    (row.sub_project_id && row.sub_project_id > 0);

                // Only project is required for timer start - task can be selected later
                ready = hasProjectOrSubproject;
            } else {
                Logger.debug("Timesheet", "Timesheet ID " + timesheetId + " not found in DB.")
            }
        });
    } catch (e) {
        Logger.debug("Timesheet", "isTimesheetReadyToStartTimer failed:", e)
    }

    return ready;
}


/**
/**
 * Marks a timesheet entry as deleted in the local SQLite database by setting its `status` to `'deleted'`.
 *
 * This is a soft delete and does not remove the record from the database.
 *
 * @param {number} taskId - The ID of the timesheet entry to be marked as deleted.
 * @returns {Object} - An object with `success` (boolean) and `message` (string) indicating the result.
 */
function markTimesheetAsDeleted(taskId) {
    try {
        var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);

        db.transaction(function (tx) {
            var metaRs = tx.executeSql(
                "SELECT account_id, odoo_record_id FROM account_analytic_line_app WHERE id = ? LIMIT 1",
                [taskId]
            );
            tx.executeSql(
                "UPDATE account_analytic_line_app SET status = 'deleted' WHERE id = ?",
                [taskId]
            );
            if (metaRs.rows.length > 0 && metaRs.rows.item(0).account_id > 0) {
                DBCommon.enqueueSyncOperation(tx, {
                    accountId: metaRs.rows.item(0).account_id,
                    modelName: "account.analytic.line",
                    tableName: "account_analytic_line_app",
                    localId: taskId,
                    operation: "delete",
                    odooRecordId: metaRs.rows.item(0).odoo_record_id
                });
            }
        });

        DBCommon.log("Timesheet marked as deleted (id: " + taskId + ")");

        // Clean up any drafts for this deleted timesheet
        try {
            DraftManager.cleanupDraftsForDeletedRecords("timesheet", [taskId]);
        } catch (draftError) {
            Logger.warn("Timesheet", "Failed to cleanup timesheet draft:", draftError)
            // Don't fail the deletion if draft cleanup fails
        }

        return { success: true, message: "Timesheet marked as deleted." };

    } catch (e) {
        DBCommon.logException("markTimesheetAsDeleted", e);
        return { success: false, message: "Failed to mark as deleted: " + e.message };
    }
}

/**
 * Retrieves details of a specific timesheet entry by its local database ID.
 *
 * The returned object includes project/task associations, recorded hours,
 * quadrant classification, and a formatted record date.
 *
 * @param {number} record_id - The local database ID of the timesheet entry.
 * @returns {Object} - A timesheet detail object, or an empty object if not found.
 */
function getTimeSheetDetails(record_id, accountId) {
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var timesheet_detail = {};

    try {
        db.transaction(function (tx) {
            var query = 'SELECT * FROM account_analytic_line_app WHERE id = ?';
            var params = [record_id];


            if (accountId !== undefined && accountId !== null && accountId !== -1) {
                query += ' AND account_id = ?';
                params.push(accountId);
                Logger.debug("Timesheet", "Applying security filter - accountId:", accountId)
            } else {
                Logger.debug("Timesheet", "WARNING: No account filter applied - this may be a security risk")
            }

            Logger.debug("Timesheet", "Executing query:", query, "with params:", params)

            var timesheet = tx.executeSql(query, params);

            if (timesheet.rows.length) {
                var row = timesheet.rows.item(0);
                Logger.debug("Timesheet", "Found record with account_id:", row.account_id)
                Logger.debug("Timesheet", "getTimeSheetDetails: Raw user_id from DB:", row.user_id)

                timesheet_detail = {
                    'id': row.id,
                    'instance_id': row.account_id,
                    'account_id': row.account_id,
                    'status': row.status || 'draft',
                    'project_id': row.project_id,
                    'sub_project_id': row.sub_project_id,
                    'task_id': row.task_id,
                    'sub_task_id': row.sub_task_id,
                    'name': row.name,
                    'spentHours': Utils.convertDecimalHoursToHHMM(row.unit_amount),
                    'quadrant_id': row.quadrant_id,
                    'record_date': Utils.formatDate(new Date(row.record_date)),
                    'timer_type': row.timer_type || 'manual',
                    'user_id': row.user_id,
                    'has_draft': row.has_draft || 0,
                    'odoo_record_id': row.odoo_record_id
                };

                Logger.debug("Timesheet", "getTimeSheetDetails: Returning timesheet_detail:", JSON.stringify(timesheet_detail))
            } else {
                Logger.debug("Timesheet", "No matching record found for id:", record_id, "accountId:", accountId)


                var debugCheck = tx.executeSql('SELECT account_id FROM account_analytic_line_app WHERE id = ?', [record_id]);
                if (debugCheck.rows.length) {
                    Logger.debug("Timesheet", "Record exists but has account_id:", debugCheck.rows.item(0).account_id,
                        "Expected:", accountId);
                } else {
                    Logger.debug("Timesheet", "Record with id", record_id, "does not exist in database")
                }
            }
        });
    } catch (e) {
        Logger.error("Timesheet", "Error in getTimeSheetDetails:", e.message)
        DBCommon.logException("getTimeSheetDetails", e);
    }

    return timesheet_detail;
}

/**
 * Retrieves timesheet details by Odoo record ID (stable identifier).
 * This is used for deep link navigation from notifications.
 *
 * @param {number} odoo_record_id - The Odoo record ID of the timesheet entry.
 * @param {number} [accountId] - Optional account ID to narrow the search.
 * @returns {Object} - A timesheet detail object, or an empty object if not found.
 */
function getTimeSheetDetailsByOdooId(odoo_record_id, accountId) {
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var timesheet_detail = {};

    try {
        db.transaction(function (tx) {
            var query = 'SELECT * FROM account_analytic_line_app WHERE odoo_record_id = ?';
            var params = [odoo_record_id];

            if (accountId !== undefined && accountId !== null && accountId >= 0) {
                query += ' AND account_id = ?';
                params.push(accountId);
            }

            query += ' LIMIT 1';
            var timesheet = tx.executeSql(query, params);

            if (timesheet.rows.length) {
                var row = timesheet.rows.item(0);

                timesheet_detail = {
                    'id': row.id,
                    'instance_id': row.account_id,
                    'account_id': row.account_id,
                    'status': row.status || 'draft',
                    'project_id': row.project_id,
                    'sub_project_id': row.sub_project_id,
                    'task_id': row.task_id,
                    'sub_task_id': row.sub_task_id,
                    'name': row.name,
                    'spentHours': Utils.convertDecimalHoursToHHMM(row.unit_amount),
                    'quadrant_id': row.quadrant_id,
                    'record_date': Utils.formatDate(new Date(row.record_date)),
                    'timer_type': row.timer_type || 'manual',
                    'user_id': row.user_id,
                    'has_draft': row.has_draft || 0,
                    'odoo_record_id': row.odoo_record_id
                };

                Logger.debug("Timesheet", "getTimeSheetDetailsByOdooId found timesheet id:", row.id, "for odoo_record_id:", odoo_record_id)
            } else {
                Logger.error("Timesheet", "No timesheet found for odoo_record_id:", odoo_record_id)
            }
        });
    } catch (e) {
        Logger.error("Timesheet", "Error in getTimeSheetDetailsByOdooId:", e.message)
        DBCommon.logException("getTimeSheetDetailsByOdooId", e);
    }

    return timesheet_detail;
}

/**
 * Creates a new timesheet entry or updates an existing one in the local SQLite database.
 *
 * The function decides whether to insert or update based on the presence of a valid `id` in `data`.
 * Duration is parsed based on whether the entry is manually recorded or tracked automatically.
 *
 * @param {Object} data - An object representing the timesheet fields:
 *                        - `id`, `instance_id`, `record_date`, `project`, `task`, `description`,
 *                        - `subprojectId`, `subTask`, `quadrant`, `spenthours`, `manualSpentHours`,
 *                        - `isManualTimeRecord`, `status`, `user_id`
 * @returns {Object} - An object containing `success` (boolean) and `error` (string, if any).
 */
function saveTimesheet(data) {
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var timestamp = Utils.getFormattedTimestampUTC();
    var result = { success: false, error: "", id: null };

    // Validation: Ensure ID is provided
    if (!data.id || data.id <= 0) {
        result.error = "Invalid timesheet ID for update.";
        return result;
    }

    try {
        Logger.debug("Timesheet", "saveTimesheet: Saving timesheet data:", JSON.stringify(data))
        db.transaction(function (tx) {
            var targetAccountId = (data.instance_id !== undefined && data.instance_id !== null)
                ? data.instance_id
                : ((data.account_id !== undefined && data.account_id !== null) ? data.account_id : null);
            var targetRecordDate = data.record_date || Utils.getToday();
            var targetDescription = data.description || "";
            var targetUnitAmount = data.unit_amount || 0;
            var targetStatus = data.status || "draft";
            var targetUserId = (data.user_id !== undefined && data.user_id !== null && data.user_id !== "")
                ? data.user_id
                : ((data.instance_id === 0 || data.account_id === 0) ? 1 : null);

            var oldRs = tx.executeSql(
                "SELECT account_id, record_date, project_id, task_id, name, sub_project_id, sub_task_id, quadrant_id, unit_amount, user_id, odoo_record_id, status FROM account_analytic_line_app WHERE id = ? LIMIT 1",
                [data.id]
            );
            var oldRow = oldRs.rows.length > 0 ? oldRs.rows.item(0) : null;

            tx.executeSql(`UPDATE account_analytic_line_app SET
                          account_id = ?,
                          record_date = ?,
                          project_id = ?,
                          task_id = ?,
                          name = ?,
                          sub_project_id = ?,
                          sub_task_id = ?,
                          quadrant_id = ?,
                          unit_amount = ?,
                          last_modified = ?,
                          status = ?,
                          timer_type = ?,
                          user_id = ?,
                          has_draft = 0
                          WHERE id = ?`,
                [
                    targetAccountId,
                    targetRecordDate,
                    data.project || null,
                    data.task || null,
                    targetDescription,
                    data.subprojectId || null,
                    data.subTask || null,
                    data.quadrant || null,
                    targetUnitAmount,
                    timestamp,
                    targetStatus,
                    data.timer_type || "manual",
                    targetUserId,
                    data.id
                ]);

            if (targetAccountId && targetAccountId > 0 && (targetStatus === "updated" || targetStatus === "created")) {
                var dirtyFields = null;
                if (oldRow && oldRow.odoo_record_id) {
                    dirtyFields = DBCommon.computeDirtyFields(oldRow, {
                        record_date: targetRecordDate,
                        project_id: data.project || null,
                        task_id: data.task || null,
                        name: targetDescription,
                        sub_project_id: data.subprojectId || null,
                        sub_task_id: data.subTask || null,
                        quadrant_id: data.quadrant || null,
                        unit_amount: targetUnitAmount,
                        user_id: targetUserId
                    });
                }
                if (!oldRow || !oldRow.odoo_record_id || (dirtyFields && dirtyFields.length > 0) || oldRow.status === "draft" || oldRow.status === "active") {
                    DBCommon.enqueueSyncOperation(tx, {
                        accountId: targetAccountId,
                        modelName: "account.analytic.line",
                        tableName: "account_analytic_line_app",
                        localId: data.id,
                        operation: "upsert",
                        dirtyFields: dirtyFields,
                        baseValues: oldRow ? DBCommon.rowToObject(oldRow) : null
                    });
                }
            }

            result.success = true;
            result.id = data.id;
        });
    } catch (err) {
        result.error = err.message;
    }

    return result;
}

function createTimesheet(instance_id, userid) {
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var timestamp = Utils.getFormattedTimestampUTC();
    var result = { success: false, error: "", id: null };

    var acctId = (instance_id !== undefined && instance_id !== null) ? parseInt(instance_id) : -1;
    if (isNaN(acctId) || acctId < 0) {
        result.error = "Invalid instance_id provided";
        return result;
    }

    var uid = (userid !== undefined && userid !== null) ? parseInt(userid) : 0;
    if (acctId === 0) {
        if (isNaN(uid) || uid <= 0) {
            uid = 1;
        }
    } else {
        if (isNaN(uid) || uid <= 0) {
            result.error = "Invalid user_id provided";
            return result;
        }
    }

    try {
        db.transaction(function (tx) {
            tx.executeSql(`INSERT INTO account_analytic_line_app
                          (account_id, record_date, project_id, task_id, name, sub_project_id,
                          sub_task_id, quadrant_id, unit_amount, last_modified, status, timer_type, user_id, has_draft)
                          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)`,
                [
                    acctId,                    // account_id
                    Utils.getToday(),      // record_date, fallback to today
                    null,                      // project_id
                    null,                      // task_id
                    "",                        // name/description
                    null,                      // sub_project_id
                    null,                      // sub_task_id
                    0,                      // quadrant_id
                    0,                         // unit_amount
                    timestamp,                 // last_modified
                    "draft",                   // status
                    "manual",                  // timer_type - default to manual
                    uid                        // user_id
                ]);

            // Retrieve the last inserted ID
            var rs = tx.executeSql("SELECT last_insert_rowid() as id");
            if (rs.rows.length > 0) {
                result.id = rs.rows.item(0).id;
                result.success = true;
            } else {
                result.error = "Unable to retrieve the inserted record ID.";
            }
        });
    } catch (err) {
        Logger.debug("Timesheet", err.message)
        result.error = err.message;
    }

    return result;
}


/**
 * Creates a new timesheet entry from a given task by directly querying the local SQLite task table,
 * then inserting using createOrSaveTimesheet.
 *
 * @param {number} taskRecordId - The ID of the task to link to the new timesheet.
 * @returns {Object} - { success: boolean, id: number | null, error: string }
 */function createTimesheetFromTask(taskRecordId) {
    Logger.debug("Timesheet", "Creating time sheet for " + taskRecordId)
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var result = { success: false, id: null, error: "" };

    try {
        if (!taskRecordId || taskRecordId <= 0) {
            result.error = "Invalid taskRecordId provided.";
            return result;
        }

        var task = null;
        db.readTransaction(function (tx) {
            var rs = tx.executeSql("SELECT * FROM project_task_app WHERE (odoo_record_id = ? OR id = ?)", [taskRecordId, taskRecordId]);
            if (rs.rows.length > 0) {
                task = rs.rows.item(0);
            }
        });

        if (!task) {
            result.error = "Task not found in local DB." + taskRecordId;
            return result;
        }

        if (!task.project_id || task.account_id === undefined || task.account_id === null || task.account_id < 0) {
            result.error = "Task missing required project/account linkage.";
            return result;
        }

        // Always use the current logged-in user for timesheet creation
        // Even if task has an assigned user, the timesheet should belong to who is creating it
        var userId = Accounts.getCurrentUserOdooId(task.account_id);
        if (task.account_id === 0 && (!userId || userId <= 0)) {
            userId = 1;
        }
        if (!userId || userId <= 0) {
            result.error = "Unable to determine current user for account " + task.account_id;
            return result;
        }
        Logger.debug("Timesheet", "Creating timesheet for current user:", userId)

        // Use createTimesheet(instance_id, user_id) to create the empty record
        var tsResult = createTimesheet(task.account_id, userId);

        if (!tsResult.success) {
            result.error = tsResult.error || "Failed to create base timesheet record.";
            return result;
        }

        var timesheetId = tsResult.id;

        // Now update the created empty timesheet with project, task, description, etc.
        var today = Utils.getToday(); // ensure "yyyy-MM-dd"
        var effectiveTaskId = (task.account_id === 0 || !task.odoo_record_id) ? task.id : task.odoo_record_id;

        var timesheet_data = {
            id: timesheetId,
            instance_id: task.account_id,
            record_date: today,
            project: task.project_id,
            task: effectiveTaskId,
            subprojectId: task.sub_project_id || null,
            subTask: null,
            description: "Timesheet (" + today + ") " + (task.name || ""),
            unit_amount: 0,
            timer_type: "manual", // Default to manual when created from task
            status: "draft",
            user_id: userId  // Use the resolved user ID
        };

        Logger.debug("Timesheet", "Updating created timesheet ID " + timesheetId + " with task data.")

        var updateResult = saveTimesheet(timesheet_data);

        if (updateResult.success) {
            result.success = true;
            result.id = timesheetId;
        } else {
            result.error = updateResult.error || "Failed to update timesheet with task data.";
        }

    } catch (e) {
        result.error = e.toString();
    }

    return result;
}


function createTimesheetFromProject(projectRecordId) {
    Logger.debug("Timesheet", "Creating timesheet for project " + projectRecordId)
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var result = { success: false, id: null, error: "" };

    try {
        var project = null;
        db.readTransaction(function (tx) {
            var rs = tx.executeSql("SELECT * FROM project_project_app WHERE (odoo_record_id = ? OR id = ?)", [projectRecordId, projectRecordId]);
            if (rs.rows.length > 0) {
                project = rs.rows.item(0);
                Logger.debug("Timesheet", "Project data:", JSON.stringify(project))
                Logger.debug("Timesheet", "Account ID:", project.account_id)
                Logger.debug("Timesheet", "User ID:", project.user_id)
            }
        });

        if (!project) {
            result.error = "Project not found in local DB: " + projectRecordId;
            return result;
        }

        if (project.account_id === undefined || project.account_id === null || project.account_id < 0) {
            result.error = "Project missing required account_id. Current value: " + project.account_id;
            return result;
        }

        // Always use the current logged-in user for timesheet creation
        // Projects don't have assigned users, so use whoever is creating the timesheet
        var userId = Accounts.getCurrentUserOdooId(project.account_id);
        if (project.account_id === 0 && (!userId || userId <= 0)) {
            userId = 1;
        }
        if (!userId || userId <= 0) {
            result.error = "Unable to determine current user for account " + project.account_id;
            return result;
        }
        Logger.debug("Timesheet", "Creating timesheet for current user:", userId)

        // Create empty timesheet
        var tsResult = createTimesheet(project.account_id, userId);
        if (!tsResult.success) {
            result.error = tsResult.error || "Failed to create base timesheet record.";
            return result;
        }

        var timesheetId = tsResult.id;
        var today = Utils.getToday();
        var effectiveProjectId = (project.account_id === 0 || !project.odoo_record_id) ? project.id : project.odoo_record_id;

        // Update timesheet with project data
        var timesheet_data = {
            id: timesheetId,
            instance_id: project.account_id,
            record_date: today,
            project: effectiveProjectId,
            task: null, // No specific task for project-level timesheet
            subprojectId: null,
            subTask: null,
            description: "Project Timesheet (" + today + ") " + (project.name || ""),
            unit_amount: 0,
            timer_type: "manual", // Default to manual when created from project
            status: "draft",
            user_id: userId // Use the resolved user ID
        };

        var updateResult = saveTimesheet(timesheet_data);
        if (updateResult.success) {
            result.success = true;
            result.id = timesheetId;
        } else {
            result.error = updateResult.error || "Failed to update timesheet with project data.";
        }

    } catch (e) {
        result.error = e.toString();
    }

    return result;
}


function doesProjectIdMatchSheetInActive(projectId, sheetId) {
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var matches = false;

    try {
        db.transaction(function (tx) {
            var rs = tx.executeSql(
                "SELECT id FROM account_analytic_line_app WHERE id = ? AND status = ? AND (project_id = ? OR sub_project_id = ?) LIMIT 1",
                [sheetId, "active", projectId, projectId]
            );
            if (rs.rows.length > 0) {
                matches = true;
            }
        });
    } catch (e) {
        Logger.debug("Timesheet", "doesProjectIdMatchSheetInActive failed:", e)
    }

    return matches;
}

function doesTaskIdMatchSheetInActive(taskId, sheetId) {
    //console.log("Checking if sheet ID " + sheetId + " has task ID " + taskId + " in DRAFT status...");

    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var matches = false;

    try {
        db.transaction(function (tx) {
            var rs = tx.executeSql(
                "SELECT id FROM account_analytic_line_app WHERE id = ? AND status = ? AND (task_id = ? OR sub_task_id = ?) LIMIT 1",
                [sheetId, "active", taskId, taskId]
            );

            if (rs.rows.length > 0) {
                Logger.debug("Timesheet", "Sheet ID " + sheetId + " with task ID " + taskId + " found in DRAFT timesheets.")
                matches = true;
            }
        });
    } catch (e) {
        Logger.debug("Timesheet", "doesTaskIdMatchSheetInDraft failed:", e)
    }

    return matches;
}


function updateTimesheetWithDuration(timesheetId, durationHours) {
    Logger.debug("Timesheet", "Updating timesheet " + timesheetId + " with hours " + durationHours)

    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var timestamp = Utils.getFormattedTimestampUTC();
    var time_taken = Utils.convertHHMMtoDecimalHours(durationHours)
    Logger.debug("Timesheet", "Updating duration : " + time_taken)

    try {
        db.transaction(function (tx) {
            // Only update duration and timestamp, preserve existing status
            tx.executeSql(
                "UPDATE account_analytic_line_app SET unit_amount = ?, last_modified = ? WHERE id = ?",
                [time_taken, timestamp, timesheetId]
            );
        });
    } catch (e) {
        Logger.debug("Timesheet", "updateTimesheetWithDuration failed:", e)
    }
}

function markTimesheetAsActiveById(timesheetId) {
    Logger.debug("Timesheet", "Marking timesheet " + timesheetId + " as active")

    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var timestamp = Utils.getFormattedTimestampUTC();

    try {
        db.transaction(function (tx) {
            // Revert any other timesheets previously marked 'active' to 'draft'
            tx.executeSql(
                "UPDATE account_analytic_line_app SET last_modified = ?, status = 'draft' WHERE status = 'active' AND id != ?",
                [timestamp, timesheetId]
            );
            // Mark target timesheet as active
            tx.executeSql(
                "UPDATE account_analytic_line_app SET last_modified = ?, status = ? WHERE id = ?",
                [timestamp, "active", timesheetId]
            );
        });
        Logger.debug("Timesheet", "Timesheet " + timesheetId + " marked as active successfully.")
    } catch (e) {
        Logger.debug("Timesheet", "markTimesheetAsActiveById failed:", e)
    }
}

/**
 * Retrieves the account_id for a given timesheet record.
 *
 * @param {number} timesheetId - The ID of the timesheet
 * @returns {number} - The account ID or -1 if not found
 */
function getTimesheetAccountId(timesheetId) {
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var accountId = -1;
    try {
        db.readTransaction(function (tx) {
            var rs = tx.executeSql("SELECT account_id FROM account_analytic_line_app WHERE id = ? LIMIT 1", [timesheetId]);
            if (rs.rows.length > 0) {
                var raw = rs.rows.item(0).account_id;
                accountId = (raw !== undefined && raw !== null) ? parseInt(raw) : 0;
            }
        });
    } catch (e) {
        Logger.debug("Timesheet", "getTimesheetAccountId failed:", e);
    }
    return accountId;
}

/**
 * Marks a timesheet as saved in the local SQLite database by setting its status to 'saved'.
 * Used for local account timesheets that do not require Odoo sync.
 *
 * @param {number} timesheetId - The ID of the timesheet
 * @returns {Object} - Result with success and error
 */
function markTimesheetAsSavedById(timesheetId) {
    var result = { success: false, error: "", id: timesheetId };
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var timestamp = Utils.getFormattedTimestampUTC();

    try {
        db.transaction(function (tx) {
            tx.executeSql(
                "UPDATE account_analytic_line_app SET last_modified = ?, status = ? WHERE id = ?",
                [timestamp, "saved", timesheetId]
            );
        });
        Logger.debug("Timesheet", "Timesheet " + timesheetId + " marked as saved successfully.");
        result.success = true;
    } catch (e) {
        Logger.error("Timesheet", "markTimesheetAsSavedById failed:", e);
        result.error = e.message;
    }
    return result;
}

/**
 * Marks a timesheet as ready to be synced to Odoo by setting its status to "updated",
 * or as "saved" if it belongs to a local account.
 *
 * @param {number} timesheetId - The ID of the timesheet
 * @returns {Object} - An object with `success` (boolean) and `error` (string) indicating the result
 */
function markTimesheetAsReadyById(timesheetId) {
    var result = { success: false, error: "", id: null };

    // For local accounts, mark directly as 'saved' without Odoo sync validation
    var accountId = getTimesheetAccountId(timesheetId);
    if (accountId === 0) {
        return markTimesheetAsSavedById(timesheetId);
    }

    if (!isTimesheetReadyToRecord(timesheetId)) {
        result.success = false;
        result.error = "Timesheet not ready - both project and task must be selected";
        return result;
    }

    Logger.debug("Timesheet", "Marking timesheet " + timesheetId + " as updated for sync")

    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var timestamp = Utils.getFormattedTimestampUTC();

    try {
        db.transaction(function (tx) {

            tx.executeSql(
                "UPDATE account_analytic_line_app SET last_modified = ?, status = ? WHERE id = ?",
                [timestamp, "updated", timesheetId]
            );
            if (accountId > 0) {
                DBCommon.enqueueSyncOperation(tx, {
                    accountId: accountId,
                    modelName: "account.analytic.line",
                    tableName: "account_analytic_line_app",
                    localId: timesheetId,
                    operation: "upsert",
                    dirtyFields: null
                });
            }
        });
        Logger.debug("Timesheet", "Timesheet " + timesheetId + " marked as updated successfully.")
        result.success = true;
    } catch (e) {
        Logger.debug("Timesheet", "markTimesheetAsReadyById failed:", e)
        result.success = false;
        result.error = e.message;
    }
    return result;
}

/**
 * Checks if a timesheet is finalized (has "updated" or "saved" status).
 *
 * @param {number} timesheetId - The ID of the timesheet to check
 * @returns {boolean} - True if the timesheet is finalized, false otherwise
 */
function isTimesheetFinalized(timesheetId) {
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var isFinalized = false;

    try {
        db.transaction(function (tx) {
            var result = tx.executeSql("SELECT status FROM account_analytic_line_app WHERE id = ?", [timesheetId]);
            if (result.rows.length > 0) {
                var status = result.rows.item(0).status;
                isFinalized = (status === "updated" || status === "saved");
                Logger.debug("Timesheet", "Timesheet", timesheetId, "status:", status, "finalized:", isFinalized)
            }
        });
    } catch (e) {
        Logger.error("Timesheet", "Error checking timesheet finalization status:", e)
    }

    return isFinalized;
}

function markTimesheetAsDraftById(timesheetId) {
    var result = { success: false, error: "", id: null };

    Logger.debug("Timesheet", "Marking timesheet " + timesheetId + " as draft")

    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var timestamp = Utils.getFormattedTimestampUTC();

    try {
        db.transaction(function (tx) {
            tx.executeSql(
                "UPDATE account_analytic_line_app SET last_modified = ?, status = ? WHERE id = ?",
                [timestamp, "draft", timesheetId]
            );
        });
        Logger.debug("Timesheet", "Timesheet " + timesheetId + " marked as draft successfully.")
        result.success = true;
    } catch (e) {
        Logger.debug("Timesheet", "markTimesheetAsDraftById failed:", e)
        result.success = false;
        result.error = e.message;
    }
    return result;
}

function getTimesheetUnitAmount(timesheetId) {
    var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
    var unitAmount = 0;
    try {
        db.transaction(function (tx) {
            var rs = tx.executeSql("SELECT unit_amount FROM account_analytic_line_app WHERE id = ?", [timesheetId]);
            if (rs.rows.length > 0 && rs.rows.item(0).unit_amount !== null) {
                unitAmount = parseFloat(rs.rows.item(0).unit_amount);
            }
        });
    } catch (e) {
        DBCommon.logException("getTimesheetUnitAmount", e);
    }
    return unitAmount;
}

function _padTwo(num) {
    return num < 10 ? "0" + num : String(num);
}

/**
 * Formats a Date object as a local YYYY-MM-DD calendar string.
 */
function formatLocalISODate(dateObj) {
    if (!dateObj || isNaN(dateObj.getTime())) {
        return "";
    }
    return dateObj.getFullYear() + "-" + _padTwo(dateObj.getMonth() + 1) + "-" + _padTwo(dateObj.getDate());
}

/**
 * Parses a YYYY-MM-DD (or YYYY-MM-DD HH:MM:SS) date string into a local Date
 * without timezone shifting.
 */
function parseLocalISODate(dateStr) {
    if (!dateStr || typeof dateStr !== "string") {
        return null;
    }
    var trimmed = dateStr.trim();
    if (trimmed.length < 10) {
        return null;
    }
    var datePart = trimmed.substring(0, 10);
    var match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(datePart);
    if (!match) {
        return null;
    }
    var year = parseInt(match[1], 10);
    var month = parseInt(match[2], 10) - 1;
    var day = parseInt(match[3], 10);
    var parsed = new Date(year, month, day);
    if (isNaN(parsed.getTime()) || parsed.getFullYear() !== year || parsed.getMonth() !== month || parsed.getDate() !== day) {
        return null;
    }
    return parsed;
}

/**
 * Resolves Odoo-style preset date bounds (Monday-start weeks).
 */
function getDateRangeForPreset(presetKey, referenceDate) {
    var base = referenceDate ? new Date(referenceDate.getFullYear(), referenceDate.getMonth(), referenceDate.getDate()) : new Date();
    base.setHours(0, 0, 0, 0);

    var key = String(presetKey || "all");
    var start = null;
    var end = null;
    var label = "All Time";

    if (key === "today") {
        start = new Date(base);
        end = new Date(base);
        label = "Today";
    } else if (key === "this_week") {
        var dow = base.getDay();
        var daysFromMon = dow === 0 ? 6 : dow - 1;
        start = new Date(base);
        start.setDate(base.getDate() - daysFromMon);
        end = new Date(start);
        end.setDate(start.getDate() + 6);
        label = "This Week";
    } else if (key === "this_month") {
        start = new Date(base.getFullYear(), base.getMonth(), 1);
        end = new Date(base.getFullYear(), base.getMonth() + 1, 0);
        label = "This Month";
    } else if (key === "last_month") {
        start = new Date(base.getFullYear(), base.getMonth() - 1, 1);
        end = new Date(base.getFullYear(), base.getMonth(), 0);
        label = "Last Month";
    } else if (key === "this_year") {
        start = new Date(base.getFullYear(), 0, 1);
        end = new Date(base.getFullYear(), 11, 31);
        label = "This Year";
    }

    return {
        presetKey: key,
        startDate: start ? formatLocalISODate(start) : "",
        endDate: end ? formatLocalISODate(end) : "",
        label: label
    };
}

function _formatDecimalHoursHHMM(decimalHours) {
    var totalMinutes = Math.max(0, Math.round((Number(decimalHours) || 0) * 60));
    var hours = Math.floor(totalMinutes / 60);
    var mins = totalMinutes % 60;
    return hours + ":" + _padTwo(mins);
}

function _getISOWeekInfo(dateObj) {
    // Shift to nearest Thursday to determine ISO week-year accurately across New Year
    var d = new Date(dateObj.getFullYear(), dateObj.getMonth(), dateObj.getDate());
    var dayNum = d.getDay() || 7; // Mon=1 .. Sun=7
    var monday = new Date(d);
    monday.setDate(d.getDate() - dayNum + 1);
    var sunday = new Date(monday);
    sunday.setDate(monday.getDate() + 6);

    d.setDate(d.getDate() + 4 - dayNum);
    var yearStart = new Date(d.getFullYear(), 0, 1);
    var weekNo = Math.ceil((((d - yearStart) / 86400000) + 1) / 7);
    return {
        isoYear: d.getFullYear(),
        weekNo: weekNo,
        monday: monday,
        sunday: sunday
    };
}

var _SHORT_MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
var _FULL_MONTHS = [
    "January", "February", "March", "April", "May", "June",
    "July", "August", "September", "October", "November", "December"
];
var _QUADRANT_MAP = { 0: "Unknown", 1: "Do", 2: "Plan", 3: "Delegate", 4: "Delete" };

function _formatShortMonthDay(dateObj, includeYear) {
    var base = _SHORT_MONTHS[dateObj.getMonth()] + " " + _padTwo(dateObj.getDate());
    return includeYear ? (base + ", " + dateObj.getFullYear()) : base;
}

/**
 * Computes deterministic groupKey, human-readable groupTitle, and sortRank
 * matching Odoo's Week / Month / Year / Project / Task / User groupings.
 */
function getGroupInfoForTimesheet(entry, groupBy) {
    var mode = String(groupBy || "none");

    if (mode === "week" || mode === "month" || mode === "year") {
        var parsedDate = parseLocalISODate(entry.date);
        if (!parsedDate) {
            return {
                groupKey: "__no_date__",
                groupTitle: "No Date",
                isEmptyBucket: true,
                sortKey: ""
            };
        }

        if (mode === "year") {
            var yKey = String(parsedDate.getFullYear());
            return {
                groupKey: yKey,
                groupTitle: yKey,
                isEmptyBucket: false,
                sortKey: yKey
            };
        }

        if (mode === "month") {
            var mKey = parsedDate.getFullYear() + "-" + _padTwo(parsedDate.getMonth() + 1);
            return {
                groupKey: mKey,
                groupTitle: _FULL_MONTHS[parsedDate.getMonth()] + " " + parsedDate.getFullYear(),
                isEmptyBucket: false,
                sortKey: mKey
            };
        }

        var weekInfo = _getISOWeekInfo(parsedDate);
        var monIso = formatLocalISODate(weekInfo.monday);
        var crossYear = weekInfo.monday.getFullYear() !== weekInfo.sunday.getFullYear();
        var rangeText = crossYear
            ? (_formatShortMonthDay(weekInfo.monday, true) + " - " + _formatShortMonthDay(weekInfo.sunday, true))
            : (_formatShortMonthDay(weekInfo.monday, false) + " - " + _formatShortMonthDay(weekInfo.sunday, false) + ", " + weekInfo.sunday.getFullYear());
        return {
            groupKey: monIso,
            groupTitle: "W" + _padTwo(weekInfo.weekNo) + " (" + rangeText + ")",
            isEmptyBucket: false,
            sortKey: monIso
        };
    }

    if (mode === "project") {
        var hasProj = entry.hasProject === true;
        var pName = hasProj ? String(entry.project || "").trim() : "";
        if (!pName) {
            return {
                groupKey: "__no_project__",
                groupTitle: "No Project",
                isEmptyBucket: true,
                sortKey: ""
            };
        }
        return {
            groupKey: "proj:" + pName.toLowerCase(),
            groupTitle: pName,
            isEmptyBucket: false,
            sortKey: pName.toLowerCase()
        };
    }

    if (mode === "task") {
        var tName = String(entry.task || "").trim();
        if (!tName) {
            return {
                groupKey: "__no_task__",
                groupTitle: "No Task",
                isEmptyBucket: true,
                sortKey: ""
            };
        }
        return {
            groupKey: "task:" + tName.toLowerCase(),
            groupTitle: tName,
            isEmptyBucket: false,
            sortKey: tName.toLowerCase()
        };
    }

    if (mode === "user") {
        var uName = String(entry.user || "").trim();
        if (!uName) {
            return {
                groupKey: "__no_user__",
                groupTitle: "Unassigned",
                isEmptyBucket: true,
                sortKey: ""
            };
        }
        return {
            groupKey: "user:" + uName.toLowerCase(),
            groupTitle: uName,
            isEmptyBucket: false,
            sortKey: uName.toLowerCase()
        };
    }

    return {
        groupKey: "all",
        groupTitle: "",
        isEmptyBucket: false,
        sortKey: ""
    };
}

function _resolveCurrentUserOdooIdInTx(tx, accountId) {
    if (accountId === 0) {
        return 1;
    }
    var userRow = tx.executeSql("SELECT username FROM users WHERE id = ? LIMIT 1", [accountId]);
    if (userRow.rows.length === 0) {
        return null;
    }
    var username = userRow.rows.item(0).username || "";
    var matchRs = tx.executeSql(
        "SELECT odoo_record_id FROM res_users_app WHERE (LOWER(login) = LOWER(?) OR LOWER(email) = LOWER(?) OR LOWER(work_email) = LOWER(?)) AND account_id = ? LIMIT 1",
        [username, username, username, accountId]
    );
    if (matchRs.rows.length > 0 && matchRs.rows.item(0).odoo_record_id > 0) {
        return matchRs.rows.item(0).odoo_record_id;
    }
    var fallbackRs = tx.executeSql(
        "SELECT odoo_record_id FROM res_users_app WHERE account_id = ? AND (active = 1 OR active IS NULL) AND odoo_record_id IS NOT NULL AND odoo_record_id > 0 ORDER BY id ASC LIMIT 1",
        [accountId]
    );
    if (fallbackRs.rows.length > 0) {
        return fallbackRs.rows.item(0).odoo_record_id;
    }
    return null;
}

function _buildMyTimesheetsSQL(tx, accountId) {
    if (accountId >= 0) {
        if (accountId === 0) {
            return { clause: "(a.user_id = 1 OR a.user_id IS NULL)", params: [] };
        }
        var uid = _resolveCurrentUserOdooIdInTx(tx, accountId);
        if (uid && uid > 0) {
            return { clause: "a.user_id = ?", params: [uid] };
        }
        return { clause: "1 = 0", params: [] };
    }

    var acctRs = tx.executeSql("SELECT id FROM users");
    var branches = [];
    var params = [];
    for (var i = 0; i < acctRs.rows.length; i++) {
        var aid = acctRs.rows.item(i).id;
        if (aid === 0) {
            branches.push("(a.account_id = 0 AND (a.user_id = 1 OR a.user_id IS NULL))");
        } else {
            var remoteUid = _resolveCurrentUserOdooIdInTx(tx, aid);
            if (remoteUid && remoteUid > 0) {
                branches.push("(a.account_id = ? AND a.user_id = ?)");
                params.push(aid, remoteUid);
            }
        }
    }
    if (branches.length === 0) {
        return { clause: "1 = 0", params: [] };
    }
    return { clause: "(" + branches.join(" OR ") + ")", params: params };
}

function _collectUniqueKeys(objMap) {
    var keys = [];
    for (var k in objMap) {
        if (objMap.hasOwnProperty(k)) keys.push(objMap[k]);
    }
    return keys;
}

function _buildPlaceholders(count) {
    var parts = [];
    for (var i = 0; i < count; i++) parts.push("?");
    return parts.join(",");
}

function _fetchRowsByDualIds(tx, fullSql, odooSqlPrefix, localSqlPrefix, idList, onRow) {
    if (!idList || idList.length === 0) return;
    if (idList.length > 400) {
        var fullRs = tx.executeSql(fullSql);
        for (var f = 0; f < fullRs.rows.length; f++) onRow(fullRs.rows.item(f));
        return;
    }
    var seenRowIds = {};
    var chunkSize = 200;
    for (var start = 0; start < idList.length; start += chunkSize) {
        var chunk = idList.slice(start, start + chunkSize);
        var ph = _buildPlaceholders(chunk.length);
        var sql = odooSqlPrefix.replace("__IDS__", ph) + " UNION " + localSqlPrefix.replace("__IDS__", ph);
        var rs = tx.executeSql(sql, chunk.concat(chunk));
        for (var r = 0; r < rs.rows.length; r++) {
            var item = rs.rows.item(r);
            if (!seenRowIds[item.id]) {
                seenRowIds[item.id] = true;
                onRow(item);
            }
        }
    }
}

function _buildTargetedLookupMaps(tx, rows) {
    var projMap = {};
    var projFallback = {};
    var taskMap = {};
    var taskFallback = {};
    var acctMap = {};
    var userMap = {};
    var userFallback = {};

    if (!rows || rows.length === 0) {
        return {
            projMap: projMap,
            projFallback: projFallback,
            taskMap: taskMap,
            taskFallback: taskFallback,
            acctMap: acctMap,
            userMap: userMap,
            userFallback: userFallback
        };
    }

    var neededProjIds = {};
    var neededTaskIds = {};
    var neededUserIds = {};
    for (var i = 0; i < rows.length; i++) {
        var row = rows[i];
        if (row.project_id > 0) neededProjIds[row.project_id] = row.project_id;
        if (row.sub_project_id > 0) neededProjIds[row.sub_project_id] = row.sub_project_id;
        if (row.task_id > 0) neededTaskIds[row.task_id] = row.task_id;
        if (row.sub_task_id > 0) neededTaskIds[row.sub_task_id] = row.sub_task_id;
        if (row.account_id !== 0 && row.user_id > 0) neededUserIds[row.user_id] = row.user_id;
    }

    var acctRs = tx.executeSql("SELECT id, name FROM users");
    for (var k = 0; k < acctRs.rows.length; k++) {
        var ar = acctRs.rows.item(k);
        acctMap[ar.id] = ar.name || "";
    }

    var extraProjParents = {};
    function storeProjectRow(pr) {
        var pInfo = {
            name: pr.name || "",
            parent_id: pr.parent_id || 0,
            color: parseInt(pr.color_pallet, 10) || 0
        };
        if (pr.odoo_record_id) {
            projMap[pr.account_id + ":" + pr.odoo_record_id] = pInfo;
            if (!projFallback[pr.odoo_record_id]) projFallback[pr.odoo_record_id] = pInfo;
        }
        if (pr.id) {
            projMap[pr.account_id + ":" + pr.id] = pInfo;
            if (!projFallback[pr.id]) projFallback[pr.id] = pInfo;
        }
        if (pr.parent_id > 0 && !neededProjIds[pr.parent_id]) {
            extraProjParents[pr.parent_id] = pr.parent_id;
        }
    }

    var projIdList = _collectUniqueKeys(neededProjIds);
    _fetchRowsByDualIds(
        tx,
        "SELECT id, account_id, odoo_record_id, name, parent_id, color_pallet FROM project_project_app",
        "SELECT id, account_id, odoo_record_id, name, parent_id, color_pallet FROM project_project_app WHERE odoo_record_id IN (__IDS__)",
        "SELECT id, account_id, odoo_record_id, name, parent_id, color_pallet FROM project_project_app WHERE id IN (__IDS__)",
        projIdList,
        storeProjectRow
    );
    if (projIdList.length <= 400) {
        _fetchRowsByDualIds(
            tx,
            "SELECT id, account_id, odoo_record_id, name, parent_id, color_pallet FROM project_project_app",
            "SELECT id, account_id, odoo_record_id, name, parent_id, color_pallet FROM project_project_app WHERE odoo_record_id IN (__IDS__)",
            "SELECT id, account_id, odoo_record_id, name, parent_id, color_pallet FROM project_project_app WHERE id IN (__IDS__)",
            _collectUniqueKeys(extraProjParents),
            storeProjectRow
        );
    }

    var extraTaskParents = {};
    function storeTaskRow(tr) {
        var tInfo = { name: tr.name || "", parent_id: tr.parent_id || 0 };
        if (tr.odoo_record_id) {
            taskMap[tr.account_id + ":" + tr.odoo_record_id] = tInfo;
            if (!taskFallback[tr.odoo_record_id]) taskFallback[tr.odoo_record_id] = tInfo;
        }
        if (tr.id) {
            taskMap[tr.account_id + ":" + tr.id] = tInfo;
            if (!taskFallback[tr.id]) taskFallback[tr.id] = tInfo;
        }
        if (tr.parent_id > 0 && !neededTaskIds[tr.parent_id]) {
            extraTaskParents[tr.parent_id] = tr.parent_id;
        }
    }

    var taskIdList = _collectUniqueKeys(neededTaskIds);
    _fetchRowsByDualIds(
        tx,
        "SELECT id, account_id, odoo_record_id, name, parent_id FROM project_task_app",
        "SELECT id, account_id, odoo_record_id, name, parent_id FROM project_task_app WHERE odoo_record_id IN (__IDS__)",
        "SELECT id, account_id, odoo_record_id, name, parent_id FROM project_task_app WHERE id IN (__IDS__)",
        taskIdList,
        storeTaskRow
    );
    if (taskIdList.length <= 400) {
        _fetchRowsByDualIds(
            tx,
            "SELECT id, account_id, odoo_record_id, name, parent_id FROM project_task_app",
            "SELECT id, account_id, odoo_record_id, name, parent_id FROM project_task_app WHERE odoo_record_id IN (__IDS__)",
            "SELECT id, account_id, odoo_record_id, name, parent_id FROM project_task_app WHERE id IN (__IDS__)",
            _collectUniqueKeys(extraTaskParents),
            storeTaskRow
        );
    }

    _fetchRowsByDualIds(
        tx,
        "SELECT id, account_id, odoo_record_id, name, login FROM res_users_app",
        "SELECT id, account_id, odoo_record_id, name, login FROM res_users_app WHERE odoo_record_id IN (__IDS__)",
        "SELECT id, account_id, odoo_record_id, name, login FROM res_users_app WHERE id IN (__IDS__)",
        _collectUniqueKeys(neededUserIds),
        function (ur) {
            var uDisplay = ur.name || ur.login || "";
            if (ur.odoo_record_id) {
                userMap[ur.account_id + ":" + ur.odoo_record_id] = uDisplay;
                if (!userFallback[ur.odoo_record_id]) userFallback[ur.odoo_record_id] = uDisplay;
            }
            if (ur.id) {
                userMap[ur.account_id + ":" + ur.id] = uDisplay;
            }
        }
    );

    return {
        projMap: projMap,
        projFallback: projFallback,
        taskMap: taskMap,
        taskFallback: taskFallback,
        acctMap: acctMap,
        userMap: userMap,
        userFallback: userFallback
    };
}

function _lookupHierarchyName(primaryId, parentFallbackId, accountId, scopedMap, fallbackMap, fallbackDefault) {
    if (!primaryId) {
        return { found: false, label: fallbackDefault, color: 0 };
    }
    var item = scopedMap[accountId + ":" + primaryId] || fallbackMap[primaryId];
    if (!item) {
        return { found: false, label: fallbackDefault, color: 0 };
    }
    var parentId = item.parent_id || (parentFallbackId && parentFallbackId !== primaryId ? parentFallbackId : 0);
    var color = item.color || 0;
    if (parentId && parentId > 0 && parentId !== primaryId) {
        var parentItem = scopedMap[accountId + ":" + parentId] || fallbackMap[parentId];
        if (parentItem && parentItem.name) {
            color = color || parentItem.color || 0;
            return { found: true, label: parentItem.name + " / " + item.name, color: color };
        }
    }
    return { found: true, label: item.name, color: color };
}

function _enrichTimesheetRow(row, maps) {
    var acctId = (row.account_id !== undefined && row.account_id !== null) ? row.account_id : 0;

    var effProjId = (row.sub_project_id && row.sub_project_id > 0) ? row.sub_project_id : row.project_id;
    var projInfo = _lookupHierarchyName(
        effProjId,
        row.sub_project_id ? row.project_id : 0,
        acctId,
        maps.projMap,
        maps.projFallback,
        "Unknown Project"
    );

    var effTaskId = (row.sub_task_id && row.sub_task_id > 0) ? row.sub_task_id : row.task_id;
    var taskInfo = _lookupHierarchyName(
        effTaskId,
        row.sub_task_id ? row.task_id : 0,
        acctId,
        maps.taskMap,
        maps.taskFallback,
        ""
    );

    var userName = "";
    if (acctId === 0) {
        userName = "Local User";
    } else if (row.user_id !== undefined && row.user_id !== null) {
        userName = maps.userMap[acctId + ":" + row.user_id] || maps.userFallback[row.user_id] || "";
    }

    var decHours = Number(row.unit_amount);
    if (isNaN(decHours) || decHours < 0) decHours = 0;

    return {
        id: row.id,
        instance: maps.acctMap[acctId] || "",
        account_id: acctId,
        name: row.name || "",
        spentHours: _formatDecimalHoursHHMM(decHours),
        unit_amount: decHours,
        project: projInfo.label,
        hasProject: projInfo.found,
        quadrant: _QUADRANT_MAP[row.quadrant_id] || "Unknown",
        date: row.record_date || "",
        status: row.status || "",
        task: taskInfo.label,
        hasTask: taskInfo.found,
        user: userName,
        timer_type: row.timer_type || "manual",
        color_pallet: projInfo.color,
        has_draft: row.has_draft || 0
    };
}

/**
 * Unified Odoo-style query supporting status tabs, account scope, task scope,
 * "My Timesheets", date bounds, text search (description/project/task/user),
 * accurate totals, and Week/Month/Year/Project/Task/User grouping.
 */
function queryTimesheets(options) {
    options = options || {};
    var accountId = (options.accountId !== undefined && options.accountId !== null) ? parseInt(options.accountId, 10) : -1;
    if (isNaN(accountId)) accountId = -1;
    var status = options.status ? String(options.status).toLowerCase() : "all";
    var taskOdooRecordId = options.taskOdooRecordId ? parseInt(options.taskOdooRecordId, 10) : -1;
    var taskAccountId = (options.taskAccountId !== undefined && options.taskAccountId !== null) ? parseInt(options.taskAccountId, 10) : -1;
    var onlyMyTimesheets = options.onlyMyTimesheets === true;
    var startDate = options.startDate ? String(options.startDate).trim() : "";
    var endDate = options.endDate ? String(options.endDate).trim() : "";
    var searchQuery = options.searchQuery ? String(options.searchQuery).trim().toLowerCase() : "";
    var groupBy = options.groupBy ? String(options.groupBy) : "none";
    var limit = options.limit ? parseInt(options.limit, 10) : 30;
    var offset = options.offset ? parseInt(options.offset, 10) : 0;
    var includeTotals = options.includeTotals !== false;

    var out = {
        items: [],
        groups: [],
        totalCount: 0,
        totalDecimalHours: 0,
        totalHours: "0:00",
        hasMore: false
    };

    try {
        var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
        db.readTransaction(function (tx) {
            var clauses = [];
            var params = [];

            if (taskOdooRecordId > 0) {
                clauses.push("(a.task_id = ? OR a.sub_task_id = ?)");
                params.push(taskOdooRecordId, taskOdooRecordId);
                if (taskAccountId >= 0) {
                    clauses.push("a.account_id = ?");
                    params.push(taskAccountId);
                }
            } else if (accountId >= 0) {
                clauses.push("a.account_id = ?");
                params.push(accountId);
            }

            if (!status || status === "all") {
                clauses.push("(a.status IS NULL OR a.status != 'deleted')");
            } else if (status === "draft") {
                clauses.push("(a.status = 'draft' OR a.status = 'saved')");
            } else {
                clauses.push("a.status = ?");
                params.push(status);
            }

            if (onlyMyTimesheets) {
                var effectiveAcct = (taskOdooRecordId > 0 && taskAccountId >= 0) ? taskAccountId : accountId;
                var mySql = _buildMyTimesheetsSQL(tx, effectiveAcct);
                clauses.push(mySql.clause);
                for (var u = 0; u < mySql.params.length; u++) {
                    params.push(mySql.params[u]);
                }
            }

            if (startDate !== "") {
                clauses.push("a.record_date IS NOT NULL AND a.record_date != '' AND DATE(a.record_date) >= DATE(?)");
                params.push(startDate);
            }
            if (endDate !== "") {
                clauses.push("a.record_date IS NOT NULL AND a.record_date != '' AND DATE(a.record_date) <= DATE(?)");
                params.push(endDate);
            }

            var whereSQL = clauses.length > 0 ? ("WHERE " + clauses.join(" AND ")) : "";
            var orderSQL = (groupBy === "week" || groupBy === "month" || groupBy === "year")
                ? "ORDER BY COALESCE(a.record_date, '') DESC, COALESCE(a.last_modified, a.record_date) DESC, a.id DESC"
                : "ORDER BY COALESCE(a.last_modified, a.record_date) DESC, a.id DESC";

            // Fast SQL-paginated path when neither search nor grouping requires full scan
            if (groupBy === "none" && searchQuery === "") {
                var fetchLimit = includeTotals ? limit : (limit + 1);
                if (includeTotals) {
                    var aggRs = tx.executeSql("SELECT COUNT(*) AS cnt, COALESCE(SUM(a.unit_amount), 0) AS sum_hrs FROM account_analytic_line_app a " + whereSQL, params);
                    if (aggRs.rows.length > 0) {
                        out.totalCount = aggRs.rows.item(0).cnt || 0;
                        out.totalDecimalHours = Number(aggRs.rows.item(0).sum_hrs || 0);
                        out.totalHours = _formatDecimalHoursHHMM(out.totalDecimalHours);
                    }
                }

                var pageParams = params.concat([fetchLimit, offset]);
                var pageRs = tx.executeSql("SELECT a.* FROM account_analytic_line_app a " + whereSQL + " " + orderSQL + " LIMIT ? OFFSET ?", pageParams);
                var pageCount = Math.min(pageRs.rows.length, limit);
                var pageRawRows = [];
                for (var r = 0; r < pageCount; r++) {
                    pageRawRows.push(pageRs.rows.item(r));
                }
                var maps = _buildTargetedLookupMaps(tx, pageRawRows);
                for (var rr = 0; rr < pageRawRows.length; rr++) {
                    out.items.push(_enrichTimesheetRow(pageRawRows[rr], maps));
                }
                out.hasMore = includeTotals
                    ? ((offset + out.items.length) < out.totalCount)
                    : (pageRs.rows.length > limit);
                return;
            }

            var fullRs = tx.executeSql("SELECT a.* FROM account_analytic_line_app a " + whereSQL + " " + orderSQL, params);
            var fullRawRows = [];
            for (var fi = 0; fi < fullRs.rows.length; fi++) {
                fullRawRows.push(fullRs.rows.item(fi));
            }
            var fullMaps = _buildTargetedLookupMaps(tx, fullRawRows);
            var matched = [];
            var sumHours = 0;

            for (var i = 0; i < fullRawRows.length; i++) {
                var enriched = _enrichTimesheetRow(fullRawRows[i], fullMaps);
                if (searchQuery !== "") {
                    var matchesDesc = enriched.name.toLowerCase().indexOf(searchQuery) !== -1;
                    var matchesProj = (enriched.hasProject && enriched.project.toLowerCase().indexOf(searchQuery) !== -1);
                    var matchesTask = (enriched.hasTask && enriched.task.toLowerCase().indexOf(searchQuery) !== -1);
                    var matchesUser = (enriched.user && enriched.user.toLowerCase().indexOf(searchQuery) !== -1);
                    if (!matchesDesc && !matchesProj && !matchesTask && !matchesUser) {
                        continue;
                    }
                }
                matched.push(enriched);
                sumHours += enriched.unit_amount;
            }

            out.totalCount = matched.length;
            out.totalDecimalHours = sumHours;
            out.totalHours = _formatDecimalHoursHHMM(sumHours);

            if (groupBy === "none") {
                out.items = matched.slice(offset, offset + limit);
                out.hasMore = (offset + out.items.length) < out.totalCount;
                return;
            }

            var groupIndex = {};
            var groupList = [];
            var dateGroupCache = {};
            var isTimeGroup = (groupBy === "week" || groupBy === "month" || groupBy === "year");
            for (var g = 0; g < matched.length; g++) {
                var entry = matched[g];
                var info;
                if (isTimeGroup) {
                    var dKey = entry.date ? String(entry.date).trim().substring(0, 10) : "";
                    info = dateGroupCache[dKey];
                    if (!info) {
                        info = getGroupInfoForTimesheet(entry, groupBy);
                        dateGroupCache[dKey] = info;
                    }
                } else {
                    info = getGroupInfoForTimesheet(entry, groupBy);
                }
                var bucket = groupIndex[info.groupKey];
                if (!bucket) {
                    bucket = {
                        groupKey: info.groupKey,
                        groupTitle: info.groupTitle,
                        isEmptyBucket: info.isEmptyBucket,
                        sortKey: info.sortKey,
                        count: 0,
                        totalDecimalHours: 0,
                        totalHours: "0:00",
                        items: []
                    };
                    groupIndex[info.groupKey] = bucket;
                    groupList.push(bucket);
                }
                bucket.items.push(entry);
                bucket.count += 1;
                bucket.totalDecimalHours += entry.unit_amount;
            }

            for (var b = 0; b < groupList.length; b++) {
                groupList[b].totalHours = _formatDecimalHoursHHMM(groupList[b].totalDecimalHours);
            }

            var isTimeGroup = (groupBy === "week" || groupBy === "month" || groupBy === "year");
            groupList.sort(function (a, b) {
                if (a.isEmptyBucket !== b.isEmptyBucket) {
                    return a.isEmptyBucket ? 1 : -1;
                }
                if (isTimeGroup) {
                    return b.sortKey.localeCompare(a.sortKey);
                }
                return a.sortKey.localeCompare(b.sortKey);
            });

            out.groups = groupList;
        });
    } catch (e) {
        Logger.error("Timesheet", "Error in queryTimesheets:", e.message);
        DBCommon.logException("queryTimesheets", e);
    }

    return out;
}
