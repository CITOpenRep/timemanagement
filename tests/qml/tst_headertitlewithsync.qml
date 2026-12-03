import QtQuick 2.7
import QtTest 1.0
import Lomiri.Components 1.3
import "../../qml/components/feedback"

MainView {
    id: testRoot
    width: units.gu(45)
    height: units.gu(70)

    QtObject {
        id: mockStartupManager
        property bool isStartingUp: false
        property bool isStartupComplete: false
        property string statusMessage: ""
        property real syncProgress: 0.0
        property bool syncFailed: false
    }

    Item {
        id: mockHeaderContainer
        width: testRoot.width
        height: units.gu(7)
        property color dividerColor: "transparent"

        Item {
            id: contentsSlot
            anchors.fill: parent
            anchors.leftMargin: units.gu(6)
            anchors.rightMargin: units.gu(6)

            HeaderTitleWithSync {
                id: headerTitle
                title: "Dashboard"
                subtitle: "This Week"
                showNormalSubtitle: true
                startupManager: mockStartupManager
            }
        }
    }

    TestCase {
        name: "HeaderTitleWithSyncTests"
        when: windowShown

        function findByText(rootItem, targetText) {
            if (!rootItem) return null;
            if (rootItem.text !== undefined && rootItem.text === targetText) {
                return rootItem;
            }
            for (var i = 0; i < (rootItem.children ? rootItem.children.length : 0); i++) {
                var match = findByText(rootItem.children[i], targetText);
                if (match) return match;
            }
            return null;
        }

        function findIconByName(rootItem, iconName) {
            if (!rootItem) return null;
            if (rootItem.name !== undefined && rootItem.name === iconName) {
                return rootItem;
            }
            for (var i = 0; i < (rootItem.children ? rootItem.children.length : 0); i++) {
                var match = findIconByName(rootItem.children[i], iconName);
                if (match) return match;
            }
            return null;
        }

        function findProgressTrack(container) {
            for (var i = 0; i < (container.children ? container.children.length : 0); i++) {
                var child = container.children[i];
                if (child.objectName === "headerProgressTrack") {
                    return child;
                }
            }
            return null;
        }

        function init() {
            headerTitle.title = "Dashboard";
            headerTitle.subtitle = "This Week";
            headerTitle.showNormalSubtitle = true;
            mockStartupManager.isStartingUp = false;
            mockStartupManager.isStartupComplete = false;
            mockStartupManager.statusMessage = "";
            mockStartupManager.syncProgress = 0.0;
            mockStartupManager.syncFailed = false;
        }

        function test_idleShowsTitleAndNormalSubtitle() {
            compare(headerTitle.showingSyncSubtitle, false);
            compare(headerTitle.hasSubtitleRow, true);
            verify(findByText(headerTitle, "Dashboard") !== null);
            var normalSub = findByText(headerTitle, "This Week");
            verify(normalSub !== null);
            compare(normalSub.visible, true);
        }

        function test_singleLineHeaderShiftsUpWhenSyncStarts() {
            headerTitle.title = "All Tasks";
            headerTitle.subtitle = "";
            headerTitle.showNormalSubtitle = false;
            wait(250);

            var titleLabel = findByText(headerTitle, "All Tasks");
            verify(titleLabel !== null);
            var centeredY = titleLabel.y;

            mockStartupManager.isStartingUp = true;
            mockStartupManager.statusMessage = "Connecting...";
            compare(headerTitle.showingSyncSubtitle, true);
            tryVerify(function() { return titleLabel.y < centeredY; }, 500);
            compare(findIconByName(headerTitle, "sync").visible, true);
        }

        function test_completionAndFailureStatesKeepTitleFixed() {
            mockStartupManager.isStartingUp = true;
            mockStartupManager.isStartupComplete = true;
            mockStartupManager.statusMessage = "Updated";

            tryCompare(findIconByName(headerTitle, "ok"), "visible", true, 500);
            verify(findByText(headerTitle, "Dashboard") !== null);
            compare(findByText(headerTitle, "Updated").text, "Updated");

            mockStartupManager.syncFailed = true;
            mockStartupManager.statusMessage = "Sync failed";
            compare(findIconByName(headerTitle, "warning").visible, true);
        }

        function test_headerBottomProgressTrackVisibilityAndWidth() {
            var track = findProgressTrack(mockHeaderContainer);
            verify(track !== null, "2dp progress track should attach to enclosing headerContainer");
            compare(track.visible, false);

            mockStartupManager.isStartingUp = true;
            mockStartupManager.statusMessage = "Syncing (1/2)...";
            mockStartupManager.syncProgress = 0.5;
            compare(track.visible, true);

            var fillBar = track.children[0];
            tryVerify(function() { return Math.abs(fillBar.width - track.width * 0.5) < 2; }, 500);

            mockStartupManager.isStartingUp = false;
            compare(track.visible, false);
        }
    }
}
