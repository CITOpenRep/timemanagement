import QtQuick 2.7
import QtTest 1.0
import Lomiri.Components 1.3
import "../../qml/components/feedback"

Item {
    id: testRoot
    width: units.gu(45)
    height: units.gu(70)

    EmptyState {
        id: emptyState
        anchors.centerIn: parent
    }

    SignalSpy {
        id: actionSpy
        target: emptyState
        signalName: "actionTriggered"
    }

    TestCase {
        name: "EmptyStateTests"
        when: windowShown

        function findButton(rootItem) {
            for (var i = 0; i < rootItem.children.length; i++) {
                var child = rootItem.children[i];
                if (child.clicked !== undefined && child.text !== undefined) {
                    return child;
                }
                var nested = findButton(child);
                if (nested) return nested;
            }
            return null;
        }

        function init() {
            emptyState.iconName = "info";
            emptyState.title = "";
            emptyState.subtitle = "";
            emptyState.actionText = "";
            actionSpy.clear();
        }

        function test_rendersTitleSubtitleAndHidesEmptyAction() {
            emptyState.iconName = "calendar";
            emptyState.title = "No activities";
            emptyState.subtitle = "Create one to get started.";

            compare(emptyState.title, "No activities");
            compare(emptyState.subtitle, "Create one to get started.");
            var btn = findButton(emptyState);
            verify(btn !== null);
            compare(btn.visible, false);
        }

        function test_actionButtonEmitsSignal() {
            emptyState.title = "No tasks";
            emptyState.actionText = "Create Task";

            var btn = findButton(emptyState);
            verify(btn !== null);
            compare(btn.visible, true);
            mouseClick(btn);
            compare(actionSpy.count, 1);
        }
    }
}
