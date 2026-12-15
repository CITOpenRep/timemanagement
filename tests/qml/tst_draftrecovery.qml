import QtQuick 2.7
import QtTest 1.0
import Lomiri.Components 1.3
import QtQuick.LocalStorage 2.7 as Sql
import "../../qml/components/feedback"
import "../../qml/components/workflow"
import "../../qml/app/pages"
import "../../models/database.js" as DBCommon
import "../../models/dbinit.js" as DbInit
import "../../models/draft_manager.js" as DraftManager

Item {
    width: units.gu(45)
    height: units.gu(70)

    FormDraftHandler {
        id: mockHandler
        draftType: "timesheet"
        recordId: 401
        accountId: 1
    }

    Page {
        id: mockPage
        anchors.fill: parent
        header: PageHeader {
            id: mockHeader
            title: "Mock Form"
            trailingActionBar.numberOfSlots: 4
            trailingActionBar.actions: [
                Action {
                    objectName: "draftRestoreAction"
                    iconName: "undo"
                    text: "Restore"
                    visible: mockHandler.pendingDraftAvailable && mockHandler.enabled
                    onTriggered: mockHandler.acceptPendingDraft()
                },
                Action {
                    objectName: "draftDiscardAction"
                    iconName: "delete"
                    text: "Discard"
                    visible: mockHandler.pendingDraftAvailable && mockHandler.enabled
                    onTriggered: mockHandler.discardPendingDraft()
                }
            ]
        }

        DraftRecoveryBanner {
            id: banner
            draftHandler: mockHandler
            anchors.top: mockHeader.bottom
            anchors.left: parent.left
            anchors.right: parent.right
        }
    }

    DraftsPage {
        id: draftsPage
        width: parent.width
        height: parent.height
        visible: false
    }

    TestCase {
        name: "DraftRecoveryUiTests"
        when: windowShown

        function findChildByObjectName(rootItem, name) {
            var queue = [rootItem];
            while (queue.length > 0) {
                var item = queue.shift();
                if (!item) continue;
                if (item.objectName === name) return item;
                if (item.children) {
                    for (var i = 0; i < item.children.length; i++) {
                        queue.push(item.children[i]);
                    }
                }
            }
            return null;
        }

        function initTestCase() {
            DbInit.initializeDatabase();
        }

        function init() {
            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
            db.transaction(function(tx) {
                tx.executeSql("DELETE FROM form_drafts");
            });
            mockHandler.reset();
        }

        function test_bannerHiddenWithoutPendingDraftAndRestoresOnClick() {
            mockHandler.initialize({ description: "Original" });
            compare(banner.visible, false);

            mockHandler.markFieldChanged("description", "Recovered Edit");
            mockHandler.saveDraft();
            mockHandler.initialize({ description: "Server Updated" });

            compare(banner.visible, true);
            compare(banner.serverChanged, true);

            var restoreAction = findChildByObjectName(mockHeader, "draftRestoreAction");
            verify(restoreAction !== null);
            compare(restoreAction.visible, true);
            restoreAction.trigger();

            compare(banner.visible, false);
            compare(mockHandler.hasUnsavedChanges, true);
            compare(mockHandler.currentFormData.description, "Recovered Edit");
        }

        function test_bannerDiscardDeletesDraft() {
            mockHandler.initialize({ description: "Original" });
            mockHandler.markFieldChanged("description", "To Discard");
            mockHandler.saveDraft();
            mockHandler.initialize({ description: "Original" });

            compare(banner.visible, true);
            var discardAction = findChildByObjectName(mockHeader, "draftDiscardAction");
            verify(discardAction !== null);
            compare(discardAction.visible, true);
            discardAction.trigger();

            compare(banner.visible, false);
            compare(DraftManager.getAllDrafts(-1).length, 0);
        }

        function test_draftsPageListsDiscardsAndClearsDrafts() {
            DraftManager.saveDraft({
                draftType: "task",
                recordId: 0,
                accountId: 0,
                formData: { name: "New Task Draft" },
                originalData: { name: "" }
            });
            DraftManager.saveDraft({
                draftType: "timesheet",
                recordId: 888,
                accountId: 1,
                formData: { description: "Edited Timesheet" },
                originalData: { description: "Old" }
            });

            draftsPage.refreshDrafts();
            compare(DraftManager.getDraftsSummary(-1).total, 2);

            var drafts = DraftManager.getAllDrafts(-1);
            draftsPage.discardDraft(drafts[0].id);
            compare(DraftManager.getAllDrafts(-1).length, 1);

            draftsPage.clearAllDrafts();
            compare(DraftManager.getAllDrafts(-1).length, 0);
        }
    }
}
