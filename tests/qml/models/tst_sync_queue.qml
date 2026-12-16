import QtQuick 2.7
import QtTest 1.0
import QtQuick.LocalStorage 2.7 as Sql
import "../../../models/database.js" as DBCommon
import "../../../models/dbinit.js" as DbInit
import "../../../models/task.js" as TaskModel
import "../../../models/timesheet.js" as TimesheetModel
import "../../../models/activity.js" as ActivityModel
import "../../../models/project.js" as ProjectModel

Item {
    width: 200
    height: 200

    TestCase {
        name: "SyncQueueModelTests"
        when: windowShown

        function initTestCase() {
            DbInit.initializeDatabase();
        }

        function cleanup() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function(tx) {
                tx.executeSql("DELETE FROM sync_queue");
                tx.executeSql("DELETE FROM project_task_app WHERE account_id = 777");
                tx.executeSql("DELETE FROM account_analytic_line_app WHERE account_id = 777");
                tx.executeSql("DELETE FROM mail_activity_app WHERE account_id = 777");
                tx.executeSql("DELETE FROM project_project_app WHERE account_id = 777");
                tx.executeSql("DELETE FROM project_update_app WHERE account_id = 777");
                tx.executeSql("DELETE FROM users WHERE id = 777");
            });
        }

        function seedRemoteAccount() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function(tx) {
                tx.executeSql(
                    "INSERT OR REPLACE INTO users (id, name, link, database, username, api_key) VALUES (777, 'RemoteTest', 'https://odoo.test', 'db', 'u', 'k')"
                );
            });
        }

        function test_computeDirtyFields_normalizesEmptyAndChanged() {
            var oldRow = {
                name: "Task A",
                description: null,
                priority: "1",
                state: 5,
                deadline: "2026-11-30"
            };
            var newVals = {
                name: "Task A",
                description: "",
                priority: 1,
                state: 6,
                deadline: ""
            };
            var dirty = DBCommon.computeDirtyFields(oldRow, newVals);
            verify(dirty.indexOf("name") === -1);
            verify(dirty.indexOf("description") === -1);
            verify(dirty.indexOf("priority") === -1);
            verify(dirty.indexOf("state") !== -1);
            verify(dirty.indexOf("deadline") !== -1);
        }

        function test_saveOrUpdateTask_tracksDirtyFieldsAndCoalescesQueue() {
            seedRemoteAccount();
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            var taskId = 0;

            db.transaction(function(tx) {
                tx.executeSql(
                    "INSERT INTO project_task_app (account_id, name, project_id, priority, description, state, odoo_record_id, base_write_date, status, mutation_seq) " +
                    "VALUES (777, 'Synced Task', 10, '0', 'Initial desc', 1, 9001, '2026-11-26 10:00:00', '', 0)"
                );
                taskId = tx.executeSql("SELECT last_insert_rowid() as id").rows.item(0).id;
            });

            // Edit ONLY description via saveOrUpdateTask
            var res = TaskModel.saveOrUpdateTask({
                record_id: taskId,
                accountId: 777,
                name: "Synced Task",
                projectId: 10,
                parentId: 0,
                plannedHours: 0,
                priority: "0",
                description: "Edited desc",
                assigneeUserId: null,
                subProjectId: null,
                startDate: null,
                endDate: null,
                deadline: null,
                stageOdooRecordId: 1,
                personalStageOdooRecordId: null,
                status: "updated"
            });
            verify(res.success);

            // Follow up with priority change
            TaskModel.setTaskPriority(taskId, "3", "updated");

            db.transaction(function(tx) {
                var qRs = tx.executeSql(
                    "SELECT operation, dirty_fields, base_write_date, queued_seq, status FROM sync_queue WHERE account_id = 777 AND model_name = 'project.task' AND local_id = ?",
                    [taskId]
                );
                compare(qRs.rows.length, 1);
                compare(qRs.rows.item(0).operation, "upsert");
                compare(qRs.rows.item(0).base_write_date, "2026-11-26 10:00:00");
                compare(qRs.rows.item(0).queued_seq, 2);
                compare(qRs.rows.item(0).status, "pending");

                var dirtyParsed = JSON.parse(qRs.rows.item(0).dirty_fields);
                var dirty = Array.isArray(dirtyParsed) ? dirtyParsed : dirtyParsed.fields;
                verify(dirty.indexOf("description") !== -1);
                verify(dirty.indexOf("priority") !== -1);
                verify(dirty.indexOf("name") === -1);
                verify(dirtyParsed.base !== undefined);
                compare(dirtyParsed.base.description, "Initial desc");
            });
        }

        function test_localAccountAndDraftTimersNeverEnqueue() {
            seedRemoteAccount();
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);

            // Local account task must NOT enqueue
            var localRes = TaskModel.saveOrUpdateTask({
                accountId: 0,
                name: "Personal Local Task",
                projectId: 1,
                parentId: 0,
                plannedHours: 0,
                priority: "0",
                description: "",
                assigneeUserId: null,
                subProjectId: null,
                startDate: null,
                endDate: null,
                deadline: null,
                stageOdooRecordId: -1,
                status: "saved"
            });
            verify(localRes.success);

            // Draft timer on remote account must NOT enqueue
            var tsCreate = TimesheetModel.createTimesheet(777, 1);
            verify(tsCreate.success);
            TimesheetModel.saveTimesheet({
                id: tsCreate.id,
                instance_id: 777,
                project: 10,
                task: 20,
                description: "Draft work",
                unit_amount: 0.5,
                status: "draft"
            });

            db.transaction(function(tx) {
                var cnt = tx.executeSql("SELECT COUNT(*) as c FROM sync_queue").rows.item(0).c;
                compare(cnt, 0);
            });
        }

        function test_deleteUnsyncedDropsQueueAndDeleteSyncedEnqueuesUnlink() {
            seedRemoteAccount();
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);

            // Unsynced task: create then delete -> queue entry removed cleanly
            var unsynced = TaskModel.saveOrUpdateTask({
                accountId: 777,
                name: "Temp Task",
                projectId: 10,
                parentId: 0,
                plannedHours: 0,
                priority: "0",
                description: "",
                assigneeUserId: null,
                subProjectId: null,
                startDate: null,
                endDate: null,
                deadline: null,
                stageOdooRecordId: null,
                status: "updated"
            });
            verify(unsynced.success);
            TaskModel.markTaskAsDeleted(unsynced.taskId, true);

            // Synced update -> mark deleted -> enqueues delete operation
            var updId = 0;
            db.transaction(function(tx) {
                tx.executeSql(
                    "INSERT INTO project_update_app (account_id, project_id, name, odoo_record_id, status) VALUES (777, 10, 'Synced Update', 404, '')"
                );
                updId = tx.executeSql("SELECT last_insert_rowid() as id").rows.item(0).id;
            });
            ProjectModel.markProjectUpdateAsDeleted(updId);

            db.transaction(function(tx) {
                var taskQueue = tx.executeSql("SELECT COUNT(*) as c FROM sync_queue WHERE model_name = 'project.task' AND local_id = ?", [unsynced.taskId]).rows.item(0).c;
                compare(taskQueue, 0);

                var updQueue = tx.executeSql("SELECT operation, odoo_record_id FROM sync_queue WHERE model_name = 'project.update' AND local_id = ?", [updId]);
                compare(updQueue.rows.length, 1);
                compare(updQueue.rows.item(0).operation, "delete");
                compare(updQueue.rows.item(0).odoo_record_id, 404);
            });
        }

        function test_activityDoneAndProjectFavoriteEnqueueSpecialOperations() {
            seedRemoteAccount();
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            var actId = 0;
            var projId = 0;

            db.transaction(function(tx) {
                tx.executeSql(
                    "INSERT INTO mail_activity_app (account_id, summary, state, odoo_record_id, status) VALUES (777, 'Call', 'planned', 601, '')"
                );
                actId = tx.executeSql("SELECT last_insert_rowid() as id").rows.item(0).id;

                tx.executeSql(
                    "INSERT INTO project_project_app (account_id, name, favorites, odoo_record_id, status) VALUES (777, 'Proj', 0, 701, '')"
                );
                projId = tx.executeSql("SELECT last_insert_rowid() as id").rows.item(0).id;
            });

            ActivityModel.markAsDone(777, actId);
            ProjectModel.toggleProjectFavorite(projId, true, "updated");

            db.transaction(function(tx) {
                var actQ = tx.executeSql("SELECT operation, dirty_fields FROM sync_queue WHERE model_name = 'mail.activity' AND local_id = ?", [actId]);
                compare(actQ.rows.item(0).operation, "action_done");

                var projQ = tx.executeSql("SELECT operation, dirty_fields FROM sync_queue WHERE model_name = 'project.project' AND local_id = ?", [projId]);
                compare(projQ.rows.item(0).operation, "favorite");
                compare(JSON.parse(projQ.rows.item(0).dirty_fields)[0], "favorites");
            });
        }

        function test_activityRichTextSaveAndFollowupPreserveHtmlAndDirtyFields() {
            seedRemoteAccount();
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            var actId = 0;

            db.transaction(function(tx) {
                tx.executeSql(
                    "INSERT INTO project_task_app (account_id, name, project_id, odoo_record_id, status) " +
                    "VALUES (777, 'Linked Task', 10, 500, '')"
                );
                tx.executeSql(
                    "INSERT INTO mail_activity_app (account_id, activity_type_id, summary, due_date, user_id, notes, resModel, resId, task_id, project_id, link_id, state, odoo_record_id, base_write_date, status, mutation_seq) " +
                    "VALUES (777, 1, 'Spec review', '2026-12-01', 5, '<p>Original note</p>', 'project.task', 101, 500, -1, 500, 'today', 602, '2026-12-01 09:00:00', '', 0)"
                );
                actId = tx.executeSql("SELECT last_insert_rowid() as id").rows.item(0).id;
            });

            var richHtml = '<p>Updated <b>bold</b> and <span class="colour" style="color:#ff0000;">red</span> note</p>';
            var saveRes = ActivityModel.saveActivityData({
                updatedAccount: 777,
                updatedActivity: 1,
                updatedSummary: "Spec review",
                updatedUserId: 5,
                updatedDate: "2026-12-01",
                updatedNote: richHtml,
                resModel: "project.task",
                resId: 101,
                link_id: 500,
                task_id: 500,
                state: "today",
                project_id: -1,
                status: "updated"
            }, actId);
            verify(saveRes.success);

            var updated = ActivityModel.getActivityById(actId, 777);
            compare(updated.notes, richHtml);
            compare(updated.state, "today");

            db.transaction(function(tx) {
                var actQ = tx.executeSql("SELECT operation, dirty_fields, base_write_date FROM sync_queue WHERE model_name = 'mail.activity' AND local_id = ?", [actId]);
                compare(actQ.rows.length, 1);
                compare(actQ.rows.item(0).operation, "upsert");
                compare(actQ.rows.item(0).base_write_date, "2026-12-01 09:00:00");

                var parsed = JSON.parse(actQ.rows.item(0).dirty_fields);
                var dirty = Array.isArray(parsed) ? parsed : parsed.fields;
                compare(dirty.length, 1);
                compare(dirty[0], "notes");
                compare(parsed.base.notes, "<p>Original note</p>");
            });

            var followupRes = ActivityModel.createFollowupActivity(777, actId);
            verify(followupRes.success);
            verify(followupRes.record_id > 0);

            var followup = ActivityModel.getActivityById(followupRes.record_id, 777);
            compare(followup.notes, richHtml);
            compare(followup.status, "updated");

            db.transaction(function(tx) {
                var fq = tx.executeSql("SELECT operation, status FROM sync_queue WHERE model_name = 'mail.activity' AND local_id = ?", [followupRes.record_id]);
                compare(fq.rows.length, 1);
                compare(fq.rows.item(0).operation, "upsert");
                compare(fq.rows.item(0).status, "pending");
            });
        }

        function test_task_assignees_and_activity_draft_and_noop_save() {
            seedRemoteAccount();
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            var taskId = 0;

            db.transaction(function(tx) {
                tx.executeSql("INSERT INTO ir_model_app (account_id, name, technical_name, odoo_record_id) VALUES (777, 'Task', 'project.task', 101)");
                tx.executeSql(
                    "INSERT INTO project_task_app (account_id, name, project_id, parent_id, initial_planned_hours, priority, description, user_id, sub_project_id, start_date, end_date, deadline, state, personal_stage, odoo_record_id, status) " +
                    "VALUES (777, 'Existing Task', 10, 0, 2.0, '1', 'Desc', '5', 0, '', '', '', 1, NULL, 555, '')"
                );
                taskId = tx.executeSql("SELECT last_insert_rowid() as id").rows.item(0).id;
            });

            // 1. No-op save on synced task should preserve clean status and skip enqueue
            var noopRes = TaskModel.saveOrUpdateTask({
                record_id: taskId,
                accountId: 777,
                name: "Existing Task",
                projectId: 10,
                parentId: 0,
                plannedHours: 2.0,
                priority: "1",
                description: "Desc",
                assigneeUserId: "5",
                subProjectId: 0,
                startDate: "",
                endDate: "",
                deadline: "",
                stageOdooRecordId: 1,
                personalStageOdooRecordId: null,
                status: "updated"
            });
            verify(noopRes.success);
            compare(TaskModel.getTaskDetails(taskId).status, "");

            // 2. setTaskAssignees marks updated and enqueues dirtyFields=["user_id"]
            var assignRes = TaskModel.setTaskAssignees(taskId, 777, [{ id: 5 }, { id: 8 }]);
            verify(assignRes.success);
            compare(TaskModel.getTaskDetails(taskId).status, "updated");
            db.transaction(function(tx) {
                var q = tx.executeSql("SELECT dirty_fields FROM sync_queue WHERE model_name = 'project.task' AND local_id = ?", [taskId]);
                compare(q.rows.length, 1);
                var parsed = JSON.parse(q.rows.item(0).dirty_fields);
                var fields = Array.isArray(parsed) ? parsed : parsed.fields;
                compare(fields[0], "user_id");
            });

            // 3. createActivityFromProjectOrTask creates draft with ir.model resId and does not queue until saved
            var actCreate = ActivityModel.createActivityFromProjectOrTask(false, 777, 555);
            verify(actCreate.success);
            var draftAct = ActivityModel.getActivityById(actCreate.record_id, 777);
            compare(draftAct.status, "draft");
            compare(draftAct.resId, 101);
            db.transaction(function(tx) {
                var q2 = tx.executeSql("SELECT id FROM sync_queue WHERE model_name = 'mail.activity' AND local_id = ?", [actCreate.record_id]);
                compare(q2.rows.length, 0);
            });
        }
    }
}
