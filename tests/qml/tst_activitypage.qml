import QtQuick 2.7
import QtTest 1.0
import Lomiri.Components 1.3
import QtQuick.LocalStorage 2.7 as Sql
import "../../qml/features/activities/pages"
import "../../models/dbinit.js" as DbInit
import "../../models/database.js" as DBCommon
import "../../models/global.js" as Global

MainView {
    id: mainView
    width: units.gu(50)
    height: units.gu(80)

    signal accountDataRefreshRequested(int accountId)
    signal globalAccountChanged(int accountId, string accountName)

    Item {
        id: accountPicker
        property int selectedAccountId: 901
        signal accepted(int id, string name)
    }

    Activity_Page {
        id: activityPage
        anchors.fill: parent
    }

    TestCase {
        name: "ActivityPageAccountFilterTests"
        when: windowShown

        function todayIso() {
            var d = new Date();
            var m = d.getMonth() + 1;
            var day = d.getDate();
            return d.getFullYear() + "-" + (m < 10 ? "0" + m : m) + "-" + (day < 10 ? "0" + day : day);
        }

        function findListModel(item) {
            if (!item) {
                return null;
            }
            if (typeof item.model !== "undefined" && item.model && typeof item.model.get === "function") {
                return item.model;
            }
            var kids = item.children || [];
            for (var i = 0; i < kids.length; i++) {
                var found = findListModel(kids[i]);
                if (found) {
                    return found;
                }
            }
            return null;
        }

        function collectAccountIds() {
            var model = findListModel(activityPage);
            verify(model !== null);
            var ids = [];
            for (var i = 0; i < model.count; i++) {
                ids.push(model.get(i).account_id);
            }
            return ids;
        }

        function collectSummaries() {
            var model = findListModel(activityPage);
            verify(model !== null);
            var summaries = [];
            for (var i = 0; i < model.count; i++) {
                summaries.push(model.get(i).summary);
            }
            return summaries;
        }

        function clearTestData() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql("DELETE FROM mail_activity_app WHERE id >= 90000 OR account_id >= 900");
                tx.executeSql("DELETE FROM project_task_app WHERE account_id >= 900");
                tx.executeSql("DELETE FROM project_project_app WHERE account_id >= 900");
                tx.executeSql("DELETE FROM res_users_app WHERE account_id >= 900");
                tx.executeSql("DELETE FROM users WHERE id >= 900");
            });
            Global.clearAssigneeFilter();
            Global.setLastVisitedPage("");
        }

        function seedTwoAccountsAndActivities() {
            clearTestData();
            var today = todayIso();
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql(
                    "INSERT INTO users (id, name, link, database, username, is_default) VALUES (?, ?, ?, ?, ?, ?)",
                    [901, "Account 901", "https://one.example.com", "db1", "alice901", 1]
                );
                tx.executeSql(
                    "INSERT INTO users (id, name, link, database, username, is_default) VALUES (?, ?, ?, ?, ?, ?)",
                    [902, "Account 902", "https://two.example.com", "db2", "bob902", 0]
                );
                tx.executeSql(
                    "INSERT INTO res_users_app (account_id, odoo_record_id, name, login, active) VALUES (?, ?, ?, ?, ?)",
                    [901, 501, "Alice", "alice901", 1]
                );
                tx.executeSql(
                    "INSERT INTO res_users_app (account_id, odoo_record_id, name, login, active) VALUES (?, ?, ?, ?, ?)",
                    [902, 502, "Bob", "bob902", 1]
                );
                tx.executeSql(
                    "INSERT INTO mail_activity_app (id, account_id, activity_type_id, summary, due_date, user_id, notes, odoo_record_id, state) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    [90101, 901, 1, "Account 901 Activity", today, 501, "", 90101, "planned"]
                );
                tx.executeSql(
                    "INSERT INTO mail_activity_app (id, account_id, activity_type_id, summary, due_date, user_id, notes, odoo_record_id, state) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    [90201, 902, 1, "Account 902 Activity", today, 502, "", 90201, "planned"]
                );
            });
        }

        function waitForActivitiesLoaded() {
            tryCompare(activityPage, "isLoading", false, 3000);
        }

        function initTestCase() {
            DbInit.initializeDatabase();
        }

        function init() {
            seedTwoAccountsAndActivities();
            activityPage.filterByProject = false;
            activityPage.filterByTasks = false;
            activityPage.projectAccountId = -1;
            activityPage.currentFilter = "all";
            activityPage.currentSearchQuery = "";
            activityPage.visible = true;
            accountPicker.selectedAccountId = 901;
            activityPage.handleAccountChange(901);
            waitForActivitiesLoaded();
        }

        function cleanup() {
            clearTestData();
        }

        function test_syncRefreshDoesNotResetSingleAccountSelection() {
            compare(activityPage.selectedAccountId, 901);
            compare(activityPage.filterByAccount, true);
            compare(collectAccountIds(), [901]);

            // Sync completion broadcasts -1 to reload data across accounts.
            mainView.accountDataRefreshRequested(-1);

            compare(activityPage.selectedAccountId, 901);
            compare(activityPage.filterByAccount, true);
            waitForActivitiesLoaded();
            compare(collectAccountIds(), [901]);

            // Settings updates for another account must not hijack the active account.
            mainView.accountDataRefreshRequested(902);
            compare(activityPage.selectedAccountId, 901);
            compare(activityPage.filterByAccount, true);
            waitForActivitiesLoaded();
            compare(collectAccountIds(), [901]);
        }

        function test_allAccountsAndPickerSwitch() {
            accountPicker.selectedAccountId = -1;
            accountPicker.accepted(-1, "All Accounts");
            waitForActivitiesLoaded();

            compare(activityPage.selectedAccountId, -1);
            compare(activityPage.filterByAccount, false);
            var ids = collectAccountIds();
            verify(ids.indexOf(901) !== -1);
            verify(ids.indexOf(902) !== -1);
        }

        function test_visibilityChangeSyncsPickerAccount() {
            activityPage.visible = false;
            accountPicker.selectedAccountId = 902;

            activityPage.visible = true;
            waitForActivitiesLoaded();

            compare(activityPage.selectedAccountId, 902);
            compare(activityPage.filterByAccount, true);
            compare(collectAccountIds(), [902]);
        }

        function test_taskAndProjectDoneTabsShowOnlyDoneActivities() {
            var today = todayIso();
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql(
                    "INSERT INTO project_project_app (id, account_id, name, odoo_record_id, status) VALUES (?, ?, ?, ?, ?)",
                    [9010, 901, "Scoped Project", 701, ""]
                );
                tx.executeSql(
                    "INSERT INTO project_task_app (id, account_id, name, project_id, odoo_record_id, status) VALUES (?, ?, ?, ?, ?, ?)",
                    [9011, 901, "Scoped Task", 701, 801, ""]
                );
                tx.executeSql(
                    "INSERT INTO mail_activity_app (id, account_id, activity_type_id, summary, due_date, user_id, resModel, link_id, state, odoo_record_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    [90301, 901, 1, "Task Open Activity", today, 501, "project.task", 801, "planned", 90301]
                );
                tx.executeSql(
                    "INSERT INTO mail_activity_app (id, account_id, activity_type_id, summary, due_date, user_id, resModel, link_id, state, odoo_record_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    [90302, 901, 1, "Task Done Activity", today, 501, "project.task", 801, "done", 90302]
                );
                tx.executeSql(
                    "INSERT INTO mail_activity_app (id, account_id, activity_type_id, summary, due_date, user_id, resModel, link_id, state, odoo_record_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    [90303, 901, 1, "Other Task Done Activity", today, 501, "project.task", 802, "done", 90303]
                );
                tx.executeSql(
                    "INSERT INTO mail_activity_app (id, account_id, activity_type_id, summary, due_date, user_id, resModel, link_id, state, odoo_record_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    [90304, 901, 1, "Project Open Activity", today, 501, "project.project", 701, "planned", 90304]
                );
                tx.executeSql(
                    "INSERT INTO mail_activity_app (id, account_id, activity_type_id, summary, due_date, user_id, resModel, link_id, state, odoo_record_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    [90305, 901, 1, "Project Done Activity", today, 501, "project.project", 701, "done", 90305]
                );
            });

            // Task-level Done tab must show only done activities for that task.
            activityPage.filterByProject = false;
            activityPage.filterByTasks = true;
            activityPage.taskOdooRecordId = 801;
            activityPage.projectAccountId = 901;
            activityPage.currentFilter = "done";
            activityPage.get_activity_list();
            waitForActivitiesLoaded();
            compare(collectSummaries(), ["Task Done Activity"]);

            // Task-level All tab must continue to show only incomplete activities.
            activityPage.currentFilter = "all";
            activityPage.get_activity_list();
            waitForActivitiesLoaded();
            compare(collectSummaries(), ["Task Open Activity"]);

            // Project-level Done tab must show only done activities for that project.
            activityPage.filterByTasks = false;
            activityPage.filterByProject = true;
            activityPage.projectOdooRecordId = 701;
            activityPage.currentFilter = "done";
            activityPage.get_activity_list();
            waitForActivitiesLoaded();
            compare(collectSummaries(), ["Project Done Activity"]);
        }
    }
}
