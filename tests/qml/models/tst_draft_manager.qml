import QtQuick 2.7
import QtTest 1.0
import QtQuick.LocalStorage 2.7 as Sql
import "../../../models/database.js" as DBCommon
import "../../../models/dbinit.js" as DbInit
import "../../../models/draft_manager.js" as DraftManager

Item {
    width: 200
    height: 200

    TestCase {
        name: "DraftManagerTests"
        when: windowShown

        function initTestCase() {
            DbInit.initializeDatabase();
        }

        function init() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function(tx) {
                tx.executeSql("DELETE FROM form_drafts");
            });
        }

        function test_saveDraftValidation() {
            var res = DraftManager.saveDraft({});
            verify(!res.success);
            compare(res.error, "draftType is required");
        }

        function test_valuesAreEqualPrimitives() {
            verify(DraftManager.valuesAreEqual(10, 10));
            verify(!DraftManager.valuesAreEqual(10, 20));

            verify(DraftManager.valuesAreEqual("hello", "hello"));
            verify(!DraftManager.valuesAreEqual("hello", "world"));

            verify(DraftManager.valuesAreEqual(true, true));
            verify(!DraftManager.valuesAreEqual(true, false));

            verify(DraftManager.valuesAreEqual(null, null));
            verify(DraftManager.valuesAreEqual(undefined, undefined));
            verify(DraftManager.valuesAreEqual(null, undefined));
            verify(!DraftManager.valuesAreEqual(null, ""));
            verify(!DraftManager.valuesAreEqual(undefined, ""));
        }

        function test_valuesAreEqualArrays() {
            verify(DraftManager.valuesAreEqual([1, 2, 3], [1, 2, 3]));
            verify(!DraftManager.valuesAreEqual([1, 2, 3], [1, 2]));
            verify(!DraftManager.valuesAreEqual([1, 2, 3], [1, 2, 4]));
            verify(DraftManager.valuesAreEqual([], []));
        }

        function test_valuesAreEqualObjects() {
            verify(DraftManager.valuesAreEqual({a: 1, b: "test"}, {a: 1, b: "test"}));
            verify(!DraftManager.valuesAreEqual({a: 1, b: "test"}, {a: 1, b: "other"}));
            verify(!DraftManager.valuesAreEqual({a: 1}, {a: 1, b: 2}));
        }

        function test_getChangedFields() {
            var original = { title: "Original Title", priority: 1, description: "Desc" };
            var modified = { title: "New Title", priority: 1, description: "Updated Desc" };

            var changed = DraftManager.getChangedFields(modified, original);
            verify(changed !== null);
            compare(changed.length, 2);
            verify(changed.indexOf("title") !== -1);
            verify(changed.indexOf("description") !== -1);
            verify(changed.indexOf("priority") === -1);
        }

        function test_hasUnsavedChanges() {
            var original = { name: "Task A", hours: 2.5 };
            var same = { name: "Task A", hours: 2.5 };
            var changed = { name: "Task B", hours: 2.5 };

            verify(!DraftManager.hasUnsavedChanges(same, original));
            verify(DraftManager.hasUnsavedChanges(changed, original));
        }

        function test_saveAndLoadDraft() {
            var saveParams = {
                draftType: "task",
                recordId: 501,
                accountId: 0,
                pageIdentifier: "task_edit_page",
                formData: { name: "My Draft Task", priority: 3 },
                originalData: { name: "Original Task", priority: 1 }
            };

            var saveRes = DraftManager.saveDraft(saveParams);
            verify(saveRes.success);
            verify(saveRes.hasChanges);
            verify(saveRes.draftId > 0);

            var loadParams = {
                draftType: "task",
                recordId: 501,
                accountId: 0,
                pageIdentifier: "task_edit_page"
            };

            var loadRes = DraftManager.loadDraft(loadParams);
            verify(loadRes.success);
            verify(loadRes.draft !== null);
            compare(loadRes.draft.draftType, "task");
            compare(loadRes.draft.recordId, 501);

            var formData = loadRes.draft.formData;
            compare(formData.name, "My Draft Task");
            compare(formData.priority, 3);
        }

        function test_deleteDraftById() {
            var saveParams = {
                draftType: "timesheet",
                recordId: 601,
                accountId: 0,
                formData: { unit_amount: 4.0 },
                originalData: { unit_amount: 1.0 }
            };

            var saveRes = DraftManager.saveDraft(saveParams);
            verify(saveRes.success);
            var draftId = saveRes.draftId;

            var deleteRes = DraftManager.deleteDraft(draftId);
            verify(deleteRes.success);

            var loaded = DraftManager.loadDraft({
                draftType: "timesheet",
                recordId: 601,
                accountId: 0
            });
            compare(loaded.success, false);
            compare(loaded.draft, null);
        }

        function test_deleteDraftsByParams() {
            DraftManager.saveDraft({
                draftType: "project",
                recordId: 701,
                accountId: 0,
                formData: { name: "Project Draft 1" },
                originalData: { name: "Old" }
            });

            DraftManager.saveDraft({
                draftType: "project",
                recordId: 702,
                accountId: 0,
                formData: { name: "Project Draft 2" },
                originalData: { name: "Old" }
            });

            var countBefore = DraftManager.getAllDrafts(0).length;
            compare(countBefore, 2);

            var delRes = DraftManager.deleteDrafts({
                draftType: "project",
                recordId: 701,
                accountId: 0
            });
            verify(delRes);

            var countAfter = DraftManager.getAllDrafts(0).length;
            compare(countAfter, 1);
        }

        function test_getDraftsSummary() {
            DraftManager.saveDraft({
                draftType: "task",
                recordId: 801,
                accountId: 0,
                formData: { name: "Task 1" },
                originalData: {}
            });

            DraftManager.saveDraft({
                draftType: "timesheet",
                recordId: 802,
                accountId: 0,
                formData: { hours: 5 },
                originalData: {}
            });

            var summary = DraftManager.getDraftsSummary(0);
            verify(summary !== null);
            compare(summary.total, 2);
            compare(summary.byType.task, 1);
            compare(summary.byType.timesheet, 1);
        }

        function test_accountSwitchKeepsDraftKeyedWithoutStranding() {
            var res = DraftManager.saveDraft({
                draftType: "task",
                recordId: 901,
                accountId: 0,
                formData: { name: "Draft Under Account 0" },
                originalData: { name: "Original" }
            });
            verify(res.success);

            var updatedRes = DraftManager.saveDraft({
                draftType: "task",
                recordId: 901,
                accountId: 3,
                formData: { name: "Draft Under Account 3" },
                originalData: { name: "Original" }
            });
            verify(updatedRes.success);
            compare(updatedRes.draftId, res.draftId);
            compare(DraftManager.getAllDrafts(-1).length, 1);

            var loaded = DraftManager.loadDraft({
                draftType: "task",
                recordId: 901,
                accountId: 0
            });
            verify(loaded.success);
            compare(loaded.draft.formData.name, "Draft Under Account 3");
            compare(loaded.draft.accountId, 3);
        }

        function test_singleNewRecordSlotAcrossAccountChanges() {
            var r1 = DraftManager.saveDraft({
                draftType: "timesheet",
                recordId: 0,
                accountId: 0,
                formData: { description: "First draft" },
                originalData: { description: "" }
            });
            var r2 = DraftManager.saveDraft({
                draftType: "timesheet",
                recordId: null,
                accountId: 2,
                formData: { description: "Updated with account 2" },
                originalData: { description: "" }
            });
            verify(r1.success && r2.success);
            compare(r2.draftId, r1.draftId);
            compare(DraftManager.getAllDrafts(-1).length, 1);

            var loaded = DraftManager.loadDraft({ draftId: r2.draftId });
            verify(loaded.success);
            compare(loaded.draft.isNewRecord, true);
            compare(loaded.draft.title, "Updated with account 2");
        }

        function test_cleanupAndSyncAllEntityTypes() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function(tx) {
                tx.executeSql("INSERT OR REPLACE INTO project_project_app (id, name, account_id, status, has_draft) VALUES (711, 'Deleted Proj', 0, 'deleted', 1)");
                tx.executeSql("INSERT OR REPLACE INTO mail_activity_app (id, summary, account_id, status, has_draft) VALUES (712, 'Deleted Act', 0, 'deleted', 1)");
                tx.executeSql("INSERT OR REPLACE INTO project_update_app (id, name, account_id, status, has_draft) VALUES (713, 'Active Update', 0, 'updated', 0)");
            });

            DraftManager.saveDraft({ draftType: "project", recordId: 711, accountId: 0, formData: { name: "X" }, originalData: {} });
            DraftManager.saveDraft({ draftType: "activity", recordId: 712, accountId: 0, formData: { summary: "Y" }, originalData: {} });
            DraftManager.saveDraft({ draftType: "project_update", recordId: 713, accountId: 0, formData: { name: "Z" }, originalData: {} });

            var cleanProj = DraftManager.cleanupDraftsForDeletedRecords("project");
            var cleanAct = DraftManager.cleanupDraftsForDeletedRecords("activity");
            verify(cleanProj.success);
            verify(cleanAct.success);
            compare(cleanProj.deletedCount, 1);
            compare(cleanAct.deletedCount, 1);

            var syncRes = DraftManager.syncHasDraftFlags();
            verify(syncRes.success);
            compare(DraftManager.getAllDrafts(-1).length, 1);

            db.transaction(function(tx) {
                var rsUpdate = tx.executeSql("SELECT has_draft FROM project_update_app WHERE id = 713");
                compare(rsUpdate.rows.item(0).has_draft, 1);
                tx.executeSql("DELETE FROM project_project_app WHERE id = 711");
                tx.executeSql("DELETE FROM mail_activity_app WHERE id = 712");
                tx.executeSql("DELETE FROM project_update_app WHERE id = 713");
            });
        }
    }
}
