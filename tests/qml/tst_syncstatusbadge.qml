import QtQuick 2.12
import QtTest 1.0
import Lomiri.Components 1.3
import "../../qml/app"
import "../../qml/components"

Item {
    id: root
    width: units.gu(40)
    height: units.gu(20)

    SyncStateStore {
        id: store
    }

    SyncStatusBadge {
        id: liveBadge
        syncStateStore: store
        accountId: 10
        modelName: "project.task"
        localId: 42
        rawStatus: "updated"
        hasDraft: false
    }

    SyncStatusBadge {
        id: fallbackBadge
        syncStateStore: null
        accountId: 10
        modelName: "project.task"
        localId: 42
        rawStatus: "updated"
        hasDraft: false
    }

    Item {
        width: units.gu(30)
        height: units.gu(6)

        SyncHeaderContents {
            id: headerContents
            title: "Task"
            accountId: 10
            modelName: "project.task"
            localId: 42
            rawStatus: "updated"
            hasDraft: false
        }
    }

    TestCase {
        name: "SyncStatusBadgeTests"
        when: windowShown

        function init() {
            store._states = ({});
            store.revision += 1;
            liveBadge.accountId = 10;
            liveBadge.modelName = "project.task";
            liveBadge.localId = 42;
            liveBadge.rawStatus = "updated";
            liveBadge.hasDraft = false;
        }

        function test_storeTransitionsUpdateBadgeWithoutRebuild() {
            compare(liveBadge.badgeState, "pending");
            compare(liveBadge.visible, true);

            store.handleEvent({
                "event": "queue_item_state",
                "payload": {
                    "account_id": 10,
                    "model_name": "project.task",
                    "local_id": 42,
                    "state": "in_flight"
                }
            });
            compare(liveBadge.badgeState, "in_flight");
            compare(liveBadge.isUploading, true);
            compare(liveBadge.visible, true);

            store.handleEvent({
                "event": "queue_item_state",
                "payload": {
                    "account_id": 10,
                    "model_name": "project.task",
                    "local_id": 42,
                    "state": "synced"
                }
            });
            // Cleared even though stale ListModel row still holds rawStatus = "updated"
            compare(liveBadge.badgeState, "none");
            compare(liveBadge.visible, false);
        }

        function test_errorConflictAndMidflightRequeueStates() {
            store.handleEvent({
                "event": "queue_item_state",
                "payload": {
                    "account_id": 10,
                    "model_name": "project.task",
                    "local_id": 42,
                    "state": "failed",
                    "error": "Missing required field"
                }
            });
            compare(liveBadge.badgeState, "failed");
            compare(liveBadge.isError, true);
            compare(liveBadge.errorText, "Missing required field");

            store.handleEvent({
                "event": "queue_item_state",
                "payload": {
                    "account_id": 10,
                    "model_name": "project.task",
                    "local_id": 42,
                    "state": "conflict",
                    "error": "Deleted remotely"
                }
            });
            compare(liveBadge.badgeState, "conflict");
            compare(liveBadge.isError, true);
            compare(liveBadge.errorText, "Deleted remotely");

            store.markPending(10, "project.task", 42);
            compare(liveBadge.badgeState, "pending");
            compare(liveBadge.isError, false);
            compare(liveBadge.errorText, "");
        }

        function test_hydrateReconcilesRemovedQueueEntries() {
            store.applyHydratedItems([
                {
                    "account_id": 10,
                    "model_name": "project.task",
                    "local_id": 42,
                    "state": "in_flight",
                    "error": "",
                    "next_retry_at": ""
                }
            ], 10);
            compare(liveBadge.badgeState, "in_flight");

            store.applyHydratedItems([], 10);
            compare(liveBadge.badgeState, "none");
            compare(liveBadge.visible, false);
        }

        function test_localAccountAndDraftSuppressBadge() {
            store.markPending(10, "project.task", 42);
            compare(liveBadge.badgeState, "pending");

            liveBadge.hasDraft = true;
            compare(liveBadge.badgeState, "none");

            liveBadge.hasDraft = false;
            liveBadge.accountId = 0;
            compare(liveBadge.badgeState, "none");
        }

        function test_standaloneFallbackWithoutStore() {
            compare(fallbackBadge.badgeState, "pending");
            compare(fallbackBadge.visible, true);

            fallbackBadge.rawStatus = "";
            compare(fallbackBadge.badgeState, "none");
            compare(fallbackBadge.visible, false);
        }

        function test_syncHeaderContentsRendersBadgeForPendingRecord() {
            var badge = null;
            var label = null;
            function walk(item) {
                if (!item) return;
                if (item.objectName === "pendingSyncIndicator") badge = item;
                if (item.hasOwnProperty("text") && item.text === "Task" && item.hasOwnProperty("elide")) label = item;
                var kids = item.children || [];
                for (var i = 0; i < kids.length; i++) walk(kids[i]);
            }
            walk(headerContents);
            verify(badge !== null && label !== null);
            compare(badge.visible, true);
            compare(badge.badgeState, "pending");
            verify(label.x + label.width <= badge.x);

            headerContents.hasDraft = true;
            compare(badge.visible, false);

            headerContents.hasDraft = false;
            headerContents.localId = 0;
            headerContents.rawStatus = "";
            compare(badge.visible, false);
        }

        function test_queueFlushFinishedTriggersHydrateWithoutBridge() {
            store.setItemState(10, "project.project", 77, "failed", "Project/Administrator required", "");
            compare(store.resolveBadgeState(10, "project.project", 77, "updated", false, store.revision), "failed");
            compare(store.getErrorText(10, "project.project", 77, store.revision), "Project/Administrator required");

            // Ensures queue_flush_finished handler executes safely even without a connected bridge
            store.handleEvent({ event: "queue_flush_finished", payload: { account_id: 10, pushed: 0, failed: 1 } });
            compare(store.resolveBadgeState(10, "project.project", 77, "updated", false, store.revision), "failed");
        }

        function test_pendingWithErrorIsActionableAndDiscardClearsState() {
            store.handleEvent({
                "event": "queue_item_state",
                "payload": {
                    "account_id": 10,
                    "model_name": "project.task",
                    "local_id": 42,
                    "state": "pending",
                    "error": "Login timed out - check network connection"
                }
            });
            compare(liveBadge.badgeState, "pending");
            compare(liveBadge.isError, false);
            compare(liveBadge.errorText, "Login timed out - check network connection");

            store.retryItem(10, "project.task", 42);
            compare(liveBadge.badgeState, "pending");
            compare(liveBadge.errorText, "");

            store.handleEvent({
                "event": "queue_item_state",
                "payload": {
                    "account_id": 10,
                    "model_name": "project.task",
                    "local_id": 42,
                    "state": "failed",
                    "error": "Project/Administrator required"
                }
            });
            compare(liveBadge.badgeState, "failed");
            store.discardItem(10, "project.task", 42);
            compare(liveBadge.badgeState, "none");
            compare(liveBadge.visible, false);
            compare(liveBadge.errorText, "");
        }
    }
}
