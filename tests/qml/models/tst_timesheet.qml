import QtQuick 2.7
import QtTest 1.0
import QtQuick.LocalStorage 2.7 as Sql
import "../../../models/database.js" as DBCommon
import "../../../models/dbinit.js" as DbInit
import "../../../models/utils.js" as Utils
import "../../../models/timesheet.js" as TimesheetModel

Item {
    width: 200
    height: 200

    TestCase {
        name: "TimesheetModelTests"
        when: windowShown

        function initTestCase() {
            DbInit.initializeDatabase();
        }

        function clearTestData() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql("DELETE FROM account_analytic_line_app WHERE account_id IN (998, 999) OR id >= 90000");
                tx.executeSql("DELETE FROM project_task_app WHERE account_id IN (998, 999) OR id >= 90000");
                tx.executeSql("DELETE FROM project_project_app WHERE account_id IN (998, 999) OR id >= 90000");
                tx.executeSql("DELETE FROM res_users_app WHERE account_id IN (998, 999) OR id >= 90000");
                tx.executeSql("DELETE FROM users WHERE id IN (998, 999)");
            });
        }

        function init() {
            clearTestData();
        }

        function cleanup() {
            clearTestData();
        }

        // --- 1. Creation and Details ---

        function test_createTimesheet_and_getTimeSheetDetails() {
            var createRes = TimesheetModel.createTimesheet(999, 10);
            verify(createRes.success);
            var sheetId = createRes.id;
            verify(sheetId > 0);

            var details = TimesheetModel.getTimeSheetDetails(sheetId, 999);
            verify(details !== null);
            compare(details.id, sheetId);
            compare(details.instance_id, 999);
            compare(details.user_id, 10);
            compare(details.status, "draft");
        }

        function test_createTimesheet_invalidAccount() {
            var res = TimesheetModel.createTimesheet(-1, 10);
            verify(!res.success);
        }

        // --- 2. Readiness and Finalization ---

        function test_readinessChecks() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                // Neither project nor task
                tx.executeSql(
                    "INSERT INTO account_analytic_line_app (id, account_id, project_id, task_id, status) VALUES (?, ?, ?, ?, ?)",
                    [90010, 999, null, null, "draft"]
                );
                // Project only
                tx.executeSql(
                    "INSERT INTO account_analytic_line_app (id, account_id, project_id, task_id, status) VALUES (?, ?, ?, ?, ?)",
                    [90011, 999, 101, null, "draft"]
                );
                // Project and task
                tx.executeSql(
                    "INSERT INTO account_analytic_line_app (id, account_id, project_id, task_id, status) VALUES (?, ?, ?, ?, ?)",
                    [90012, 999, 101, 201, "draft"]
                );
            });

            // Timer ready requires project only
            verify(!TimesheetModel.isTimesheetReadyToStartTimer(90010));
            verify(TimesheetModel.isTimesheetReadyToStartTimer(90011));
            verify(TimesheetModel.isTimesheetReadyToStartTimer(90012));

            // Record/sync ready requires both project and task
            verify(!TimesheetModel.isTimesheetReadyToRecord(90010));
            verify(!TimesheetModel.isTimesheetReadyToRecord(90011));
            verify(TimesheetModel.isTimesheetReadyToRecord(90012));
        }

        function test_isTimesheetFinalized() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql("INSERT INTO account_analytic_line_app (id, account_id, status) VALUES (?, ?, ?)", [90020, 999, "draft"]);
                tx.executeSql("INSERT INTO account_analytic_line_app (id, account_id, status) VALUES (?, ?, ?)", [90021, 999, "active"]);
                tx.executeSql("INSERT INTO account_analytic_line_app (id, account_id, status) VALUES (?, ?, ?)", [90022, 999, "updated"]);
                tx.executeSql("INSERT INTO account_analytic_line_app (id, account_id, status) VALUES (?, ?, ?)", [90023, 999, "saved"]);
            });

            verify(!TimesheetModel.isTimesheetFinalized(90020));
            verify(!TimesheetModel.isTimesheetFinalized(90021));
            verify(TimesheetModel.isTimesheetFinalized(90022));
            verify(TimesheetModel.isTimesheetFinalized(90023));
        }

        // --- 3. Save, Duration, and Deletion ---

        function test_saveTimesheet() {
            var createRes = TimesheetModel.createTimesheet(999, 10);
            verify(createRes.success);
            var sheetId = createRes.id;

            var updateData = {
                id: sheetId,
                instance_id: 999,
                description: "Work on QML Unit Tests",
                project: 101,
                task: 201,
                unit_amount: 2.5,
                status: "draft"
            };

            var saveRes = TimesheetModel.saveTimesheet(updateData);
            verify(saveRes.success);

            var details = TimesheetModel.getTimeSheetDetails(sheetId, 999);
            compare(details.name, "Work on QML Unit Tests");
            compare(details.project_id, 101);
            compare(details.task_id, 201);
            compare(details.spentHours, "2:30");
        }

        function test_updateDuration_and_getUnitAmount() {
            var createRes = TimesheetModel.createTimesheet(999, 10);
            var sheetId = createRes.id;

            TimesheetModel.updateTimesheetWithDuration(sheetId, "01:45");
            var amount = TimesheetModel.getTimesheetUnitAmount(sheetId);
            compare(amount, 1.75);
        }

        function test_markTimesheetAsDeleted() {
            var createRes = TimesheetModel.createTimesheet(999, 10);
            var sheetId = createRes.id;

            var res = TimesheetModel.markTimesheetAsDeleted(sheetId);
            verify(res.success);

            var details = TimesheetModel.getTimeSheetDetails(sheetId, 999);
            compare(details.status, "deleted");
        }

        // --- 4. Status Transitions ---

        function test_statusTransitions() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql(
                    "INSERT INTO account_analytic_line_app (id, account_id, project_id, task_id, status) VALUES (?, ?, ?, ?, ?)",
                    [90030, 999, 101, 201, "draft"]
                );
                tx.executeSql(
                    "INSERT INTO account_analytic_line_app (id, account_id, project_id, task_id, status) VALUES (?, ?, ?, ?, ?)",
                    [90031, 999, 101, 201, "draft"]
                );
            });

            // Mark 90030 as active
            TimesheetModel.markTimesheetAsActiveById(90030);
            var d1 = TimesheetModel.getTimeSheetDetails(90030, 999);
            compare(d1.status, "active");

            // Mark 90031 as active -> 90030 should revert to draft
            TimesheetModel.markTimesheetAsActiveById(90031);
            var d1Reverted = TimesheetModel.getTimeSheetDetails(90030, 999);
            var d2Active = TimesheetModel.getTimeSheetDetails(90031, 999);
            compare(d1Reverted.status, "draft");
            compare(d2Active.status, "active");

            // Mark 90030 as saved
            TimesheetModel.markTimesheetAsSavedById(90030);
            var d1Saved = TimesheetModel.getTimeSheetDetails(90030, 999);
            compare(d1Saved.status, "saved");

            // Mark 90030 as draft
            TimesheetModel.markTimesheetAsDraftById(90030);
            var d1Draft = TimesheetModel.getTimeSheetDetails(90030, 999);
            compare(d1Draft.status, "draft");

            // Mark 90030 as ready (with project and task present)
            var readyRes = TimesheetModel.markTimesheetAsReadyById(90030);
            verify(readyRes.success);
            var d1Ready = TimesheetModel.getTimeSheetDetails(90030, 999);
            compare(d1Ready.status, "updated");
        }

        // --- 5. Display Names and Matching ---

        function test_getTimesheetDisplayName_and_Matching() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql("INSERT INTO project_project_app (id, odoo_record_id, name, account_id) VALUES (?, ?, ?, ?)", [90101, 90101, "Test Project", 999]);
                tx.executeSql("INSERT INTO project_task_app (id, odoo_record_id, name, account_id) VALUES (?, ?, ?, ?)", [90201, 90201, "Test Task", 999]);
                tx.executeSql(
                    "INSERT INTO account_analytic_line_app (id, account_id, project_id, task_id, name, status) VALUES (?, ?, ?, ?, ?, ?)",
                    [90040, 999, 90101, 90201, "Custom Work Description", "active"]
                );
                tx.executeSql(
                    "INSERT INTO account_analytic_line_app (id, account_id, project_id, task_id, name, status) VALUES (?, ?, ?, ?, ?, ?)",
                    [90041, 999, 90101, 90201, "", "draft"]
                );
            });

            // When name is present, display name is the description
            var name1 = TimesheetModel.getTimesheetDisplayName(90040);
            compare(name1, "Custom Work Description");

            // When name is empty, display name falls back to "Project - Task"
            var name2 = TimesheetModel.getTimesheetDisplayName(90041);
            compare(name2, "Test Project - Test Task");

            // Matching active sheet
            verify(TimesheetModel.doesProjectIdMatchSheetInActive(90101, 90040));
            verify(!TimesheetModel.doesProjectIdMatchSheetInActive(99999, 90040));

            verify(TimesheetModel.doesTaskIdMatchSheetInActive(90201, 90040));
            verify(!TimesheetModel.doesTaskIdMatchSheetInActive(99999, 90040));

            // getTimesheetAccountId
            compare(TimesheetModel.getTimesheetAccountId(90040), 999);
        }

        // --- 6. Fetching by Status ---

        function test_fetchTimesheetsByStatus() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql(
                    "INSERT INTO account_analytic_line_app (id, account_id, status, record_date) VALUES (?, ?, ?, ?)",
                    [90051, 999, "draft", "2026-10-13"]
                );
                tx.executeSql(
                    "INSERT INTO account_analytic_line_app (id, account_id, status, record_date) VALUES (?, ?, ?, ?)",
                    [90052, 999, "saved", "2026-10-13"]
                );
                tx.executeSql(
                    "INSERT INTO account_analytic_line_app (id, account_id, status, record_date) VALUES (?, ?, ?, ?)",
                    [90053, 999, "deleted", "2026-10-13"]
                );
            });

            var drafts = TimesheetModel.fetchTimesheetsByStatus("draft", 999);
            // In fetchTimesheetsByStatus, status === "draft" matches both "draft" and "saved"
            compare(drafts.length, 2);

            var all = TimesheetModel.fetchTimesheetsByStatus("all", 999);
            // "all" returns non-deleted records
            compare(all.length, 2);
        }

        // --- 7. Odoo Date Presets, Filtering, Search, and Grouping ---

        function test_odooDatePresetsAndLocalParsing() {
            var ref = new Date(2026, 0, 14); // Wed Jan 14, 2026
            compare(TimesheetModel.getDateRangeForPreset("today", ref).startDate, "2026-01-14");
            compare(TimesheetModel.getDateRangeForPreset("this_week", ref).startDate, "2026-01-12");
            compare(TimesheetModel.getDateRangeForPreset("this_week", ref).endDate, "2026-01-18");

            // Sunday boundary check: Sun Jan 18 stays in Mon Jan 12..Sun Jan 18
            var sun = new Date(2026, 0, 18);
            compare(TimesheetModel.getDateRangeForPreset("this_week", sun).startDate, "2026-01-12");

            // Last month from January rolls cleanly back to December of previous year
            var lastMonth = TimesheetModel.getDateRangeForPreset("last_month", ref);
            compare(lastMonth.startDate, "2025-12-01");
            compare(lastMonth.endDate, "2025-12-31");

            var thisYear = TimesheetModel.getDateRangeForPreset("this_year", ref);
            compare(thisYear.startDate, "2026-01-01");
            compare(thisYear.endDate, "2026-12-31");

            var parsed = TimesheetModel.parseLocalISODate("2026-02-28 14:30:00");
            verify(parsed !== null);
            compare(parsed.getFullYear(), 2026);
            compare(parsed.getMonth(), 1);
            compare(parsed.getDate(), 28);
            compare(TimesheetModel.parseLocalISODate("2026-02-31"), null);
        }

        function test_queryTimesheets_myFilterDateAndSearch() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql("INSERT INTO users (id, name, link, database, username) VALUES (?, ?, ?, ?, ?)",
                    [998, "RemoteAcct", "https://odoo.example.com", "db1", "alice"]);
                tx.executeSql("INSERT INTO res_users_app (id, account_id, odoo_record_id, name, login, active) VALUES (?, ?, ?, ?, ?, 1)",
                    [90801, 998, 501, "Alice Dev", "alice"]);
                tx.executeSql("INSERT INTO res_users_app (id, account_id, odoo_record_id, name, login, active) VALUES (?, ?, ?, ?, ?, 1)",
                    [90802, 998, 502, "Bob QA", "bob"]);

                tx.executeSql("INSERT INTO project_project_app (id, account_id, odoo_record_id, name) VALUES (?, ?, ?, ?)",
                    [90810, 998, 1001, "Mobile App"]);
                tx.executeSql("INSERT INTO project_task_app (id, account_id, odoo_record_id, name, project_id) VALUES (?, ?, ?, ?, ?)",
                    [90820, 998, 2001, "Odoo Filters", 1001]);

                // Alice recent entry
                tx.executeSql(
                    "INSERT INTO account_analytic_line_app (id, account_id, project_id, task_id, user_id, name, unit_amount, record_date, status) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    [90901, 998, 1001, 2001, 501, "Build search bar", 2.5, "2026-12-10", "updated"]
                );
                // Bob entry on same day
                tx.executeSql(
                    "INSERT INTO account_analytic_line_app (id, account_id, project_id, task_id, user_id, name, unit_amount, record_date, status) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    [90902, 998, 1001, 2001, 502, "Write QA checklist", 1.25, "2026-12-10", "updated"]
                );
                // Alice older month entry
                tx.executeSql(
                    "INSERT INTO account_analytic_line_app (id, account_id, project_id, task_id, user_id, name, unit_amount, record_date, status) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    [90903, 998, 1001, 2001, 501, "Legacy fix", 3.0, "2026-11-15", "draft"]
                );
            });

            // All entries in account 998
            var resAll = TimesheetModel.queryTimesheets({ accountId: 998 });
            compare(resAll.totalCount, 3);
            compare(resAll.totalHours, "6:45");

            // My Timesheets filter returns only Alice (501)
            var resMine = TimesheetModel.queryTimesheets({ accountId: 998, onlyMyTimesheets: true });
            compare(resMine.totalCount, 2);
            compare(resMine.totalHours, "5:30");

            // Date bounds combined with My Timesheets
            var resDecMine = TimesheetModel.queryTimesheets({
                accountId: 998,
                onlyMyTimesheets: true,
                startDate: "2026-12-01",
                endDate: "2026-12-31"
            });
            compare(resDecMine.totalCount, 1);
            compare(resDecMine.items[0].id, 90901);

            // Search matches description, task name, project name, or user
            var resDescSearch = TimesheetModel.queryTimesheets({ accountId: 998, searchQuery: "checklist" });
            compare(resDescSearch.totalCount, 1);
            compare(resDescSearch.items[0].id, 90902);

            var resTaskSearch = TimesheetModel.queryTimesheets({ accountId: 998, searchQuery: "Odoo Filters" });
            compare(resTaskSearch.totalCount, 3);

            var resProjSearch = TimesheetModel.queryTimesheets({ accountId: 998, searchQuery: "mobile app" });
            compare(resProjSearch.totalCount, 3);

            // Task drilldown filter respects My Timesheets + Date filters
            var resTaskDrill = TimesheetModel.queryTimesheets({
                accountId: 998,
                taskOdooRecordId: 2001,
                taskAccountId: 998,
                onlyMyTimesheets: true,
                startDate: "2026-12-01",
                endDate: "2026-12-31"
            });
            compare(resTaskDrill.totalCount, 1);
            compare(resTaskDrill.items[0].id, 90901);
        }

        function test_queryTimesheets_groupingModes() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql("INSERT INTO users (id, name, link, database, username) VALUES (?, ?, ?, ?, ?)",
                    [998, "RemoteAcct", "https://odoo.example.com", "db1", "alice"]);
                tx.executeSql("INSERT INTO res_users_app (id, account_id, odoo_record_id, name, login, active) VALUES (?, ?, ?, ?, ?, 1)",
                    [90801, 998, 501, "Alice Dev", "alice"]);
                tx.executeSql("INSERT INTO res_users_app (id, account_id, odoo_record_id, name, login, active) VALUES (?, ?, ?, ?, ?, 1)",
                    [90802, 998, 502, "Bob QA", "bob"]);
                tx.executeSql("INSERT INTO project_project_app (id, account_id, odoo_record_id, name) VALUES (?, ?, ?, ?)",
                    [90810, 998, 1001, "Alpha"]);
                tx.executeSql("INSERT INTO project_project_app (id, account_id, odoo_record_id, name) VALUES (?, ?, ?, ?)",
                    [90811, 998, 1002, "Beta"]);
                tx.executeSql("INSERT INTO project_task_app (id, account_id, odoo_record_id, name, project_id) VALUES (?, ?, ?, ?, ?)",
                    [90820, 998, 2001, "Task One", 1001]);

                // Cross-year ISO week (Mon Dec 29 2025 .. Sun Jan 04 2026)
                tx.executeSql("INSERT INTO account_analytic_line_app (id, account_id, project_id, task_id, user_id, name, unit_amount, record_date, status) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    [90910, 998, 1001, 2001, 501, "Year-end log", 2.0, "2025-12-30", "updated"]);
                tx.executeSql("INSERT INTO account_analytic_line_app (id, account_id, project_id, task_id, user_id, name, unit_amount, record_date, status) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    [90911, 998, 1002, 0, 502, "Jan 2 log", 1.5, "2026-01-02", "updated"]);
                tx.executeSql("INSERT INTO account_analytic_line_app (id, account_id, project_id, task_id, user_id, name, unit_amount, record_date, status) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    [90912, 998, 0, 0, 501, "Undated log", 0.5, "", "draft"]);
            });

            // Week grouping combines Dec 30 2025 & Jan 2 2026 in the same Mon-Sun week; No Date sorts last
            var byWeek = TimesheetModel.queryTimesheets({ accountId: 998, groupBy: "week" });
            compare(byWeek.groups.length, 2);
            compare(byWeek.groups[0].groupKey, "2025-12-29");
            compare(byWeek.groups[0].count, 2);
            compare(byWeek.groups[0].totalHours, "3:30");
            compare(byWeek.groups[1].groupTitle, "No Date");

            // Month grouping: Jan 2026 first, then Dec 2025, then No Date
            var byMonth = TimesheetModel.queryTimesheets({ accountId: 998, groupBy: "month" });
            compare(byMonth.groups.length, 3);
            compare(byMonth.groups[0].groupTitle, "January 2026");
            compare(byMonth.groups[1].groupTitle, "December 2025");
            compare(byMonth.groups[2].groupTitle, "No Date");

            // Year grouping
            var byYear = TimesheetModel.queryTimesheets({ accountId: 998, groupBy: "year" });
            compare(byYear.groups[0].groupTitle, "2026");
            compare(byYear.groups[1].groupTitle, "2025");
            compare(byYear.groups[2].groupTitle, "No Date");

            // Project grouping (Alpha, Beta, No Project)
            var byProject = TimesheetModel.queryTimesheets({ accountId: 998, groupBy: "project" });
            compare(byProject.groups.length, 3);
            compare(byProject.groups[0].groupTitle, "Alpha");
            compare(byProject.groups[1].groupTitle, "Beta");
            compare(byProject.groups[2].groupTitle, "No Project");

            // Task grouping (Task One, No Task)
            var byTask = TimesheetModel.queryTimesheets({ accountId: 998, groupBy: "task" });
            compare(byTask.groups.length, 2);
            compare(byTask.groups[0].groupTitle, "Task One");
            compare(byTask.groups[1].groupTitle, "No Task");
            compare(byTask.groups[1].totalHours, "2:00");

            // User grouping (Alice Dev 2:30, Bob QA 1:30)
            var byUser = TimesheetModel.queryTimesheets({ accountId: 998, groupBy: "user" });
            compare(byUser.groups.length, 2);
            compare(byUser.groups[0].groupTitle, "Alice Dev");
            compare(byUser.groups[0].totalHours, "2:30");
            compare(byUser.groups[1].groupTitle, "Bob QA");
            compare(byUser.groups[1].totalHours, "1:30");
        }

        function test_queryTimesheets_allAccountsPaginationAndGrouping() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql("INSERT INTO users (id, name, link, database, username) VALUES (?, ?, ?, ?, ?)",
                    [998, "AcctA", "https://a.example.com", "dba", "alice"]);
                tx.executeSql("INSERT INTO users (id, name, link, database, username) VALUES (?, ?, ?, ?, ?)",
                    [999, "AcctB", "https://b.example.com", "dbb", "bob"]);
                tx.executeSql("INSERT INTO res_users_app (id, account_id, odoo_record_id, name, login, active) VALUES (?, ?, ?, ?, ?, 1)",
                    [90801, 998, 501, "Alice Dev", "alice"]);
                tx.executeSql("INSERT INTO res_users_app (id, account_id, odoo_record_id, name, login, active) VALUES (?, ?, ?, ?, ?, 1)",
                    [90802, 999, 502, "Bob QA", "bob"]);
                tx.executeSql("INSERT INTO project_project_app (id, account_id, odoo_record_id, name, color_pallet) VALUES (?, ?, ?, ?, ?)",
                    [90810, 998, 1001, "ParentProj", 4]);
                tx.executeSql("INSERT INTO project_project_app (id, account_id, odoo_record_id, name, parent_id) VALUES (?, ?, ?, ?, ?)",
                    [90811, 998, 1002, "ChildProj", 1001]);
                tx.executeSql("INSERT INTO project_task_app (id, account_id, odoo_record_id, name, project_id) VALUES (?, ?, ?, ?, ?)",
                    [90820, 999, 2001, "Shared Task", 1001]);

                tx.executeSql("INSERT INTO account_analytic_line_app (id, account_id, project_id, task_id, user_id, name, unit_amount, record_date, last_modified, status) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    [90920, 998, 1002, 0, 501, "Log A1", 1.0, "2099-01-05", "2099-01-05 10:00:00", "updated"]);
                tx.executeSql("INSERT INTO account_analytic_line_app (id, account_id, project_id, task_id, user_id, name, unit_amount, record_date, last_modified, status) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    [90921, 998, 1002, 0, 501, "Log A2", 2.0, "2099-01-06", "2099-01-06 10:00:00", "updated"]);
                tx.executeSql("INSERT INTO account_analytic_line_app (id, account_id, project_id, task_id, user_id, name, unit_amount, record_date, last_modified, status) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    [90922, 999, 1001, 2001, 502, "Log B1", 1.5, "2099-01-07", "2099-01-07 10:00:00", "updated"]);
            });

            var p1 = TimesheetModel.queryTimesheets({
                accountId: -1,
                startDate: "2099-01-01",
                endDate: "2099-01-31",
                includeTotals: false,
                limit: 2,
                offset: 0
            });
            compare(p1.items.length, 2);
            compare(p1.hasMore, true);
            compare(p1.items[0].task, "Shared Task");
            compare(p1.items[1].project, "ParentProj / ChildProj");

            var p2 = TimesheetModel.queryTimesheets({
                accountId: -1,
                startDate: "2099-01-01",
                endDate: "2099-01-31",
                includeTotals: false,
                limit: 2,
                offset: 2
            });
            compare(p2.items.length, 1);
            compare(p2.hasMore, false);
            compare(p2.items[0].color_pallet, 4);

            var weekRes = TimesheetModel.queryTimesheets({
                accountId: -1,
                startDate: "2099-01-01",
                endDate: "2099-01-31",
                groupBy: "week"
            });
            compare(weekRes.totalCount, 3);
            compare(weekRes.totalHours, "4:30");
            compare(weekRes.groups.length, 1);
            compare(weekRes.groups[0].groupKey, "2099-01-05");
        }

        function test_queryTimesheets_ordersByRecordDateDescFirst() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function (tx) {
                tx.executeSql("INSERT INTO account_analytic_line_app (id, account_id, name, unit_amount, record_date, last_modified, status) VALUES (?, ?, ?, ?, ?, ?, ?)",
                    [90930, 999, "Old entry touched by Odoo", 1.0, "2025-05-19", "2026-12-14 17:38:00", ""]);
                tx.executeSql("INSERT INTO account_analytic_line_app (id, account_id, name, unit_amount, record_date, last_modified, status) VALUES (?, ?, ?, ?, ?, ?, ?)",
                    [90931, 999, "Latest log earlier edit", 2.0, "2026-12-11", "2026-12-13 08:00:00", ""]);
                tx.executeSql("INSERT INTO account_analytic_line_app (id, account_id, name, unit_amount, record_date, last_modified, status) VALUES (?, ?, ?, ?, ?, ?, ?)",
                    [90932, 999, "Latest log newer edit", 1.5, "2026-12-11", "2026-12-13 09:00:00", ""]);
            });

            var res = TimesheetModel.queryTimesheets({ accountId: 999 });
            compare(res.items.length, 3);
            compare(res.items[0].name, "Latest log newer edit");
            compare(res.items[1].name, "Latest log earlier edit");
            compare(res.items[2].name, "Old entry touched by Odoo");
        }
    }
}
