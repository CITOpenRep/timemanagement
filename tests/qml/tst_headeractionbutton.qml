import QtQuick 2.7
import QtTest 1.0
import Lomiri.Components 1.3
import "../../qml/components/navigation"

MainView {
    id: testRoot
    width: units.gu(40)
    height: units.gu(40)

    Action {
        id: filterAction
        property bool isActive: false
        iconName: "filters"
        text: "Filter"
    }

    Action {
        id: plainAction
        iconName: "info"
        text: "Info"
    }

    Item {
        width: units.gu(20)
        height: units.gu(6)

        HeaderActionButton {
            id: filterButton
            action: filterAction
        }

        HeaderActionButton {
            id: plainButton
            anchors.left: filterButton.right
            action: plainAction
        }
    }

    SignalSpy {
        id: filterTriggeredSpy
        target: filterAction
        signalName: "triggered"
    }

    TestCase {
        name: "HeaderActionButtonTests"
        when: windowShown

        function findBadge(btn) {
            for (var i = 0; i < btn.children.length; i++) {
                if (btn.children[i].objectName === "activeBadge") {
                    return btn.children[i];
                }
            }
            return null;
        }

        function init() {
            filterAction.isActive = false;
            filterTriggeredSpy.clear();
        }

        function test_idleAndPlainActionHaveNoActiveBadge() {
            compare(filterButton.isActive, false);
            compare(plainButton.isActive, false);

            var filterBadge = findBadge(filterButton);
            var plainBadge = findBadge(plainButton);
            verify(filterBadge !== null);
            verify(plainBadge !== null);
            compare(filterBadge.visible, false);
            compare(plainBadge.visible, false);
        }

        function test_activeDotVisibility() {
            var badge = findBadge(filterButton);
            verify(badge !== null);

            filterAction.isActive = true;
            compare(badge.visible, true);

            filterAction.isActive = false;
            compare(badge.visible, false);
        }

        function test_clickTriggersAction() {
            mouseClick(filterButton);
            compare(filterTriggeredSpy.count, 1);
        }
    }
}
