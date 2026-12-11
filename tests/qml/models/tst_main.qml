import QtQuick 2.7
import QtTest 1.0
import QtQuick.LocalStorage 2.7 as Sql
import "../../../models/database.js" as DBCommon
import "../../../models/dbinit.js" as DbInit
import "../../../models/utils.js" as Utils
import "../../../models/Main.js" as MainModel

Item {
    width: 200
    height: 200

    TestCase {
        name: "MainModelTests"
        when: windowShown

        function initTestCase() {
            DbInit.initializeDatabase();
        }

        function clearTestData() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql("DELETE FROM account_analytic_line_app WHERE account_id = 999 OR id >= 90000");
                tx.executeSql("DELETE FROM project_task_app WHERE account_id = 999 OR id >= 90000");
                tx.executeSql("DELETE FROM project_project_app WHERE account_id = 999 OR id >= 90000");
            });
        }

        function init() {
            clearTestData();
        }

        function cleanup() {
            clearTestData();
        }

        function test_get_projects_and_tasks_spent_hours() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql("INSERT INTO project_project_app (id, odoo_record_id, name, account_id) VALUES (?, ?, ?, ?)", [90100, 90100, "Project Gamma", 999]);
                tx.executeSql("INSERT INTO project_task_app (id, odoo_record_id, name, account_id, project_id) VALUES (?, ?, ?, ?, ?)", [90200, 90200, "Task Delta", 999, 90100]);
                tx.executeSql(
                    "INSERT INTO account_analytic_line_app (id, account_id, project_id, task_id, unit_amount, record_date, status, user_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                    [90031, 999, 90100, 90200, 5.0, "2026-10-13", "saved", 10]
                );
            });

            var projectsSummary = MainModel.get_projects_spent_hours(999, "2026-10-01", "2026-10-31", 10);
            verify(projectsSummary.length >= 1);
            compare(projectsSummary[0].name, "Project Gamma");
            compare(projectsSummary[0].total, 5.0);

            var tasksSummary = MainModel.get_tasks_spent_hours(999, "2026-10-01", "2026-10-31", 10);
            compare(tasksSummary["Task Delta"], 5.0);
        }
    }
}
