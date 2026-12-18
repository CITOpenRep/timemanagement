import QtQuick 2.7
import QtTest 1.0
import Lomiri.Components 1.3
import "../../qml/components/base"

MainView {
    id: testRoot
    width: units.gu(50)
    height: units.gu(70)

    Action {
        id: deleteAction
        iconName: "delete"
        text: "Delete"
    }

    Action {
        id: editAction
        iconName: "edit"
        text: "Edit"
    }

    Action {
        id: playAction
        iconName: "media-playback-start"
        text: "Play"
    }

    Action {
        id: hiddenAction
        iconName: "tick"
        visible: false
        text: "Hidden"
    }

    SwipeListItem {
        id: swipeItem
        width: testRoot.width
        height: units.gu(9)
        triggerActionOnMouseRelease: true
        showActionHighlight: true
        leftSideAction: deleteAction
        rightSideActions: [editAction, playAction, hiddenAction]

        Label {
            anchors.centerIn: parent
            text: "Swipe Row Content"
        }
    }

    SignalSpy {
        id: clickedSpy
        target: swipeItem
        signalName: "clicked"
    }

    SignalSpy {
        id: deleteSpy
        target: deleteAction
        signalName: "triggered"
    }

    SignalSpy {
        id: editSpy
        target: editAction
        signalName: "triggered"
    }

    SignalSpy {
        id: playSpy
        target: playAction
        signalName: "triggered"
    }

    TestCase {
        name: "SwipeListItemTests"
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

        function init() {
            swipeItem.locked = false;
            swipeItem.swipeEnabled = true;
            swipeItem.triggerActionOnMouseRelease = true;
            swipeItem.showActionHighlight = true;
            editAction.visible = true;
            playAction.visible = true;
            hiddenAction.visible = false;
            swipeItem.resetSwipe();
            wait(50);

            clickedSpy.clear();
            deleteSpy.clear();
            editSpy.clear();
            playSpy.clear();
        }

        function test_initialStateAndVisibleActionFiltering() {
            compare(swipeItem.swipeState, "Normal");
            compare(swipeItem.activeAction, null);
            compare(swipeItem.leftActionHighlighted, false);
            compare(swipeItem.showDivider, true);
            compare(swipeItem._visibleRightSideActions.length, 2);

            hiddenAction.visible = true;
            compare(swipeItem._visibleRightSideActions.length, 3);
            hiddenAction.visible = false;
            compare(swipeItem._visibleRightSideActions.length, 2);
        }

        function test_clickEmitsClickedSignalWhenClosed() {
            mouseClick(swipeItem, swipeItem.width / 2, swipeItem.height / 2);
            compare(clickedSpy.count, 1);
            compare(deleteSpy.count, 0);
            compare(editSpy.count, 0);
        }

        function test_rightToLeftSwipeHighlightsAndTriggersOnRelease() {
            var mainItem = findChildByObjectName(swipeItem, "swipeMainItem");
            verify(mainItem !== null);

            var startX = swipeItem.width - units.gu(4);
            var y = swipeItem.height / 2;
            mousePress(swipeItem, startX, y, Qt.LeftButton);
            mouseMove(swipeItem, startX - units.gu(2.5), y, 10, Qt.LeftButton);
            mouseMove(swipeItem, startX - units.gu(7.0), y, 10, Qt.LeftButton);
            compare(swipeItem.swipeState, "RightToLeft");
            compare(swipeItem.activeAction, editAction);

            mouseRelease(swipeItem, startX - units.gu(7.0), y, Qt.LeftButton);
            tryCompare(editSpy, "count", 1, 1500);
            tryCompare(mainItem, "x", 0, 1500);
            compare(swipeItem.swipeState, "Normal");

            // Now slide past the first action onto the second action (playAction) and release
            mousePress(swipeItem, startX, y, Qt.LeftButton);
            mouseMove(swipeItem, startX - units.gu(2.5), y, 10, Qt.LeftButton);
            mouseMove(swipeItem, startX - units.gu(7.0), y, 10, Qt.LeftButton);
            compare(swipeItem.activeAction, editAction);

            mouseMove(swipeItem, startX - units.gu(13.0), y, 10, Qt.LeftButton);
            compare(swipeItem.activeAction, playAction);

            mouseRelease(swipeItem, startX - units.gu(13.0), y, Qt.LeftButton);
            tryCompare(playSpy, "count", 1, 1500);
            tryCompare(mainItem, "x", 0, 1500);
        }

        function test_leftToRightSwipeHighlightsAndTriggersDeleteActionOnRelease() {
            var mainItem = findChildByObjectName(swipeItem, "swipeMainItem");
            var highlightBar = findChildByObjectName(swipeItem, "leftActionHighlightBar");
            verify(mainItem !== null && highlightBar !== null);

            var startX = units.gu(3);
            var y = swipeItem.height / 2;
            mousePress(swipeItem, startX, y, Qt.LeftButton);
            mouseMove(swipeItem, startX + units.gu(2), y, 10, Qt.LeftButton);
            mouseMove(swipeItem, startX + units.gu(6.5), y, 10, Qt.LeftButton);

            compare(swipeItem.swipeState, "LeftToRight");
            compare(swipeItem.leftActionHighlighted, true);
            compare(highlightBar.visible, true);

            mouseRelease(swipeItem, startX + units.gu(6.5), y, Qt.LeftButton);
            compare(deleteSpy.count, 1);
            tryCompare(mainItem, "x", 0, 1500);
        }

        function test_shortSwipeBelowThresholdSnapsBackWithoutTriggering() {
            var mainItem = findChildByObjectName(swipeItem, "swipeMainItem");
            verify(mainItem !== null);

            var startX = units.gu(4);
            var y = swipeItem.height / 2;
            mousePress(swipeItem, startX, y, Qt.LeftButton);
            mouseMove(swipeItem, startX + units.gu(2), y, 10, Qt.LeftButton);
            mouseMove(swipeItem, startX + units.gu(2.5), y, 10, Qt.LeftButton);
            compare(swipeItem.leftActionHighlighted, false);

            mouseRelease(swipeItem, startX + units.gu(2.5), y, Qt.LeftButton);
            compare(deleteSpy.count, 0);
            tryCompare(mainItem, "x", 0, 1500);
        }

        function test_fullRightToLeftSwipeKeepsActionsOpenWithoutTriggering() {
            var mainItem = findChildByObjectName(swipeItem, "swipeMainItem");
            var rightActionsView = findChildByObjectName(swipeItem, "swipeRightActionsView");
            verify(mainItem !== null && rightActionsView !== null);

            var startX = swipeItem.width - units.gu(3);
            var y = swipeItem.height / 2;
            mousePress(swipeItem, startX, y, Qt.LeftButton);
            mouseMove(swipeItem, startX - units.gu(2.5), y, 10, Qt.LeftButton);
            mouseMove(swipeItem, startX - units.gu(13.0), y, 10, Qt.LeftButton);
            compare(swipeItem.activeAction, playAction);

            // Continue swiping all the way past the action tray to cancel auto-trigger
            mouseMove(swipeItem, units.gu(2), y, 10, Qt.LeftButton);
            compare(swipeItem.activeAction, null);

            mouseRelease(swipeItem, units.gu(2), y, Qt.LeftButton);
            wait(100);
            compare(editSpy.count, 0);
            compare(playSpy.count, 0);
            var expectedOpenX = -(rightActionsView.width - swipeItem.actionSpacing);
            tryCompare(mainItem, "x", expectedOpenX, 1500);
            compare(swipeItem.swipeState, "RightToLeft");

            // Tapping on the row closes the open tray without triggering actions
            mouseClick(swipeItem, units.gu(4), y);
            tryCompare(mainItem, "x", 0, 1500);
            compare(swipeItem.swipeState, "Normal");
            compare(editSpy.count, 0);
            compare(playSpy.count, 0);
        }

        function test_fullLeftToRightSwipeKeepsActionOpenWithoutTriggering() {
            var mainItem = findChildByObjectName(swipeItem, "swipeMainItem");
            verify(mainItem !== null);

            var startX = units.gu(3);
            var y = swipeItem.height / 2;
            mousePress(swipeItem, startX, y, Qt.LeftButton);
            mouseMove(swipeItem, startX + units.gu(2), y, 10, Qt.LeftButton);
            mouseMove(swipeItem, startX + units.gu(6.5), y, 10, Qt.LeftButton);
            compare(swipeItem.leftActionHighlighted, true);

            // Continue swiping all the way past the leading action to cancel auto-trigger
            mouseMove(swipeItem, swipeItem.width - units.gu(2), y, 10, Qt.LeftButton);
            compare(swipeItem.leftActionHighlighted, false);

            mouseRelease(swipeItem, swipeItem.width - units.gu(2), y, Qt.LeftButton);
            wait(100);
            compare(deleteSpy.count, 0);
            tryCompare(mainItem, "x", swipeItem.leftActionWidth, 1500);
            compare(swipeItem.swipeState, "LeftToRight");

            // Tapping on the row closes the open leading action without triggering
            mouseClick(swipeItem, swipeItem.width - units.gu(4), y);
            tryCompare(mainItem, "x", 0, 1500);
            compare(swipeItem.swipeState, "Normal");
            compare(deleteSpy.count, 0);
        }
    }
}
