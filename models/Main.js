.import "database.js" as DBCommon
.import QtQuick.LocalStorage 2.7 as Sql
.import "accounts.js" as Account
.import "../models/dbinit.js" as DbInit

DbInit.initializeDatabase();

/* Name: get_projects_spent_hours
* This function will return total of spent time based on project from timesheet entries
* return format {<project name>: <spent hours>}
*/

function get_projects_spent_hours(account, startDate, endDate, userId) {
    var project_details = [];

    try {
        var db = Sql.LocalStorage.openDatabaseSync(
            DBCommon.NAME,
            DBCommon.VERSION,
            DBCommon.DISPLAY_NAME,
            DBCommon.SIZE
        );

        db.transaction(function (tx) {
            var params = [];
            var conditions = [
                "(a.status IS NULL OR a.status != 'deleted')",
                "a.unit_amount > 0",
                "(a.project_id IS NOT NULL OR a.sub_project_id IS NOT NULL)"
            ];
            var query =
                "SELECT p.name AS entity_name, parent.name AS parent_name, SUM(a.unit_amount) AS total, s.name AS stage_name " +
                "FROM account_analytic_line_app a " +
                "JOIN project_project_app p ON (" +
                "  (p.odoo_record_id = COALESCE(NULLIF(a.sub_project_id, 0), a.project_id) OR " +
                "   (a.account_id = 0 AND p.id = COALESCE(NULLIF(a.sub_project_id, 0), a.project_id))) " +
                "  AND p.account_id = a.account_id " +
                ") " +
                "LEFT JOIN project_project_app parent ON (" +
                "  (parent.odoo_record_id = p.parent_id OR (a.account_id = 0 AND parent.id = p.parent_id)) " +
                "  AND parent.account_id = p.account_id " +
                ") " +
                "LEFT JOIN project_project_stage_app s ON (" +
                "  (s.odoo_record_id = p.stage OR (a.account_id = 0 AND s.id = p.stage)) " +
                "  AND s.account_id = p.account_id " +
                ") ";

            if (account !== -1 && account !== undefined && account !== null) {
                conditions.push("a.account_id = ?");
                params.push(account);
            }
            if (startDate) {
                conditions.push("DATE(a.record_date) >= DATE(?)");
                params.push(startDate);
            }
            if (endDate) {
                conditions.push("DATE(a.record_date) <= DATE(?)");
                params.push(endDate);
            }
            if (userId !== undefined && userId !== null && userId !== -1 && userId !== "-1") {
                var userFilter = Account.buildUserFilterSQL(userId, account, "a");
                if (userFilter.clause) {
                    conditions.push(userFilter.clause);
                    params = params.concat(userFilter.params);
                }
            }

            query += "WHERE " + conditions.join(" AND ") + " ";
            query += "GROUP BY p.account_id, p.id, p.name, parent.name, s.name ORDER BY total DESC";

            var result = tx.executeSql(query, params);
            for (var i = 0; i < result.rows.length; i++) {
                var row = result.rows.item(i);
                var name = row.parent_name ? (row.parent_name + " / " + row.entity_name) : (row.entity_name || "Unknown Project");
                project_details.push({
                    name: name,
                    total: row.total,
                    stage_name: row.stage_name
                });
            }
        });
    } catch (e) {
        DBCommon.logException("get_projects_spent_hours", e);
    }

    return project_details;
}

/* Name: get_tasks_spent_hours
* This function will return total of spent time based on task from timesheet entries
* return format {<task name>: <spent hours>}
*/

function get_tasks_spent_hours(account, startDate, endDate, userId) {
    var task_details = {};

    try {
        var db = Sql.LocalStorage.openDatabaseSync(
            DBCommon.NAME,
            DBCommon.VERSION,
            DBCommon.DISPLAY_NAME,
            DBCommon.SIZE
        );

        db.transaction(function (tx) {
            var params = [];
            var conditions = [
                "(a.status IS NULL OR a.status != 'deleted')",
                "a.unit_amount > 0",
                "a.task_id IS NOT NULL"
            ];
            var query =
                "SELECT t.name AS entity_name, SUM(a.unit_amount) AS total " +
                "FROM account_analytic_line_app a " +
                "JOIN project_task_app t ON (" +
                "  (t.odoo_record_id = a.task_id OR (a.account_id = 0 AND t.id = a.task_id)) " +
                "  AND t.account_id = a.account_id " +
                ") ";

            if (account !== -1 && account !== undefined && account !== null) {
                conditions.push("a.account_id = ?");
                params.push(account);
            }
            if (startDate) {
                conditions.push("DATE(a.record_date) >= DATE(?)");
                params.push(startDate);
            }
            if (endDate) {
                conditions.push("DATE(a.record_date) <= DATE(?)");
                params.push(endDate);
            }
            if (userId !== undefined && userId !== null && userId !== -1 && userId !== "-1") {
                var userFilterTask = Account.buildUserFilterSQL(userId, account, "a");
                if (userFilterTask.clause) {
                    conditions.push(userFilterTask.clause);
                    params = params.concat(userFilterTask.params);
                }
            }

            query += "WHERE " + conditions.join(" AND ") + " ";
            query += "GROUP BY a.task_id, t.name ORDER BY total DESC";

            var result = tx.executeSql(query, params);
            for (var i = 0; i < result.rows.length; i++) {
                var row = result.rows.item(i);
                var name = row.entity_name || "Unknown Task";
                task_details[name] = row.total;
            }
        });
    } catch (e) {
        DBCommon.logException("get_tasks_spent_hours", e);
    }

    return task_details;
}
