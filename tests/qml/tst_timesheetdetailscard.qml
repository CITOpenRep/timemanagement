import QtQuick 2.7
import QtTest 1.0
import Lomiri.Components 1.3
import "../../qml/features/timesheets/components"

MainView {
    id: testRoot
    width: units.gu(50)
    height: units.gu(70)

    Item {
        id: globalTimerWidget
        signal timerStopped()
        signal timerStarted()
        signal timerPaused()
        signal timerResumed()
    }

    TimeSheetDetailsCard {
        id: testCard
        width: testRoot.width
    }

    SignalSpy {
        id: editRequestedSpy
        target: testCard
        signalName: "editRequested"
    }

    SignalSpy {
        id: viewRequestedSpy
        target: testCard
        signalName: "viewRequested"
    }

    SignalSpy {
        id: deleteRequestedSpy
        target: testCard
        signalName: "deleteRequested"
    }

    SignalSpy {
        id: refreshSpy
        target: testCard
        signalName: "refresh"
    }

    TestCase {
        name: "TimeSheetDetailsCardTests"
        when: windowShown

        function init() {
            testCard.name = "";
            testCard.project = "";
            testCard.task = "";
            testCard.user = "";
            testCard.date = "";
            testCard.instance = "";
            testCard.spentHours = "0";
            testCard.quadrant = "Do";
            testCard.recordId = -1;
            testCard.accountId = -1;
            testCard.status = "";
            testCard.timer_on = false;
            testCard.timer_paused = false;
            testCard.colorPallet = 0;
            testCard.hasDraft = false;
            testCard.liveElapsedTime = "";

            editRequestedSpy.clear();
            viewRequestedSpy.clear();
            deleteRequestedSpy.clear();
            refreshSpy.clear();
        }

        function cleanup() {
            editRequestedSpy.clear();
            viewRequestedSpy.clear();
            deleteRequestedSpy.clear();
            refreshSpy.clear();
        }

        function test_initialProperties() {
            compare(testCard.name, "");
            compare(testCard.project, "");
            compare(testCard.task, "");
            compare(testCard.user, "");
            compare(testCard.spentHours, "0");
            compare(testCard.quadrant, "Do");
            compare(testCard.recordId, -1);
            compare(testCard.accountId, -1);
            compare(testCard.timer_on, false);
            compare(testCard.timer_paused, false);
            compare(testCard.hasDraft, false);
            verify(testCard.height >= units.gu(8));
            compare(testCard.divider.visible, true);
        }

        function test_propertyAssignments() {
            testCard.name = "Refactor components";
            testCard.project = "TMM App";
            testCard.task = "Sprint Planning";
            testCard.user = "Developer";
            testCard.date = "2026-10-16";
            testCard.instance = "Production";
            testCard.spentHours = "3:30";
            testCard.quadrant = "Schedule";
            testCard.recordId = 456;
            testCard.accountId = 2;
            testCard.status = "draft";
            testCard.hasDraft = true;

            compare(testCard.name, "Refactor components");
            compare(testCard.project, "TMM App");
            compare(testCard.task, "Sprint Planning");
            compare(testCard.user, "Developer");
            compare(testCard.date, "2026-10-16");
            compare(testCard.instance, "Production");
            compare(testCard.spentHours, "3:30");
            compare(testCard.quadrant, "Schedule");
            compare(testCard.recordId, 456);
            compare(testCard.accountId, 2);
            compare(testCard.status, "draft");
            compare(testCard.hasDraft, true);
        }

        function test_signalsEmission() {
            testCard.recordId = 789;

            compare(editRequestedSpy.count, 0);
            testCard.editRequested(789);
            compare(editRequestedSpy.count, 1);
            compare(editRequestedSpy.signalArguments[0][0], 789);

            compare(viewRequestedSpy.count, 0);
            testCard.viewRequested(789);
            compare(viewRequestedSpy.count, 1);
            compare(viewRequestedSpy.signalArguments[0][0], 789);

            compare(deleteRequestedSpy.count, 0);
            testCard.deleteRequested(789);
            compare(deleteRequestedSpy.count, 1);
            compare(deleteRequestedSpy.signalArguments[0][0], 789);

            compare(refreshSpy.count, 0);
            testCard.refresh();
            compare(refreshSpy.count, 1);
        }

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

        function test_nativeLomiriRowFieldsStatusAndInlinePlayPause() {
            var rowContent = findChildByObjectName(testCard, "timesheetRowContent");
            var titleLabel = findChildByObjectName(testCard, "titleLabel");
            var taskLabel = findChildByObjectName(testCard, "taskLabel");
            var projectLabel = findChildByObjectName(testCard, "projectLabel");
            var accountBadge = findChildByObjectName(testCard, "accountBadge");
            var accountBadgeLabel = findChildByObjectName(testCard, "accountBadgeLabel");
            var metaLabel = findChildByObjectName(testCard, "metaSummaryLabel");
            var statusRow = findChildByObjectName(testCard, "settledStatusRow");
            var playBtn = findChildByObjectName(testCard, "inlinePlayPauseButton");
            var playIcon = findChildByObjectName(testCard, "inlinePlayPauseIcon");
            var draftLabel = findChildByObjectName(testCard, "draftIndicator");
            var accentBar = findChildByObjectName(testCard, "accentBar");
            var timeLabel = findChildByObjectName(testCard, "timeDisplayLabel");
            verify(rowContent !== null && titleLabel !== null && taskLabel !== null
                   && projectLabel !== null && accountBadge !== null && accountBadgeLabel !== null
                   && metaLabel !== null && statusRow !== null && playBtn !== null
                   && playIcon !== null && draftLabel !== null && accentBar !== null
                   && timeLabel !== null);

            testCard.recordId = 101;
            testCard.accountId = 2;
            testCard.status = "";
            testCard.instance = "CIT";
            testCard.project = "UT Time Management";
            testCard.task = "Implement List View";
            testCard.user = "Suraj Yadav";
            testCard.date = "2026-11-26";
            testCard.spentHours = "1:45";
            testCard.quadrant = "Unknown";
            testCard.colorPallet = 0;
            compare(accentBar.visible, false);
            compare(timeLabel.text, "1:45 H");
            compare(testCard.normalizedQuadrant, "");
            verify(metaLabel.text.indexOf("Unknown") === -1);
            compare(taskLabel.text, "Implement List View");
            compare(projectLabel.text, "UT Time Management");
            verify(projectLabel.text.indexOf("CIT") === -1);
            compare(accountBadge.visible, true);
            compare(accountBadgeLabel.text, "CIT");
            compare(statusRow.visible, true);
            compare(playBtn.visible, false);

            testCard.task = "";
            compare(testCard.taskDisplayText, "");
            compare(projectLabel.text, "UT Time Management");
            testCard.project = "";
            compare(testCard.projectDisplayText, "No Project");
            testCard.task = "Standalone Task";
            compare(testCard.projectDisplayText, "");

            testCard.accountId = 0;
            testCard.instance = "";
            compare(accountBadge.visible, true);
            compare(accountBadgeLabel.text, "Local");

            testCard.accountId = 2;
            testCard.instance = "";
            compare(accountBadge.visible, false);

            testCard.colorPallet = 12; // 12 maps to transparent in Odoo color palette
            compare(accentBar.visible, false);
            testCard.colorPallet = 2;
            compare(accentBar.visible, true);

            testCard.quadrant = "Delegate";
            testCard.status = "draft";
            compare(testCard.normalizedQuadrant, "Delegate");
            verify(metaLabel.text.indexOf("Delegate") !== -1);
            compare(playBtn.visible, true);
            compare(playIcon.name, "media-playback-start");

            testCard.hasDraft = true;
            compare(draftLabel.visible, true);
            compare(statusRow.visible, false);

            testCard.hasDraft = false;
            testCard.status = "";
            testCard.colorPallet = 0;
            testCard.timer_on = true;
            compare(accentBar.visible, true);
            compare(playBtn.visible, true);
            compare(statusRow.visible, true);
            compare(playIcon.name, "media-playback-pause");
            compare(timeLabel.text, "1:45:00");

            testCard.liveElapsedTime = "01:45:23";
            compare(timeLabel.text, "01:45:23");

            testCard.timer_paused = true;
            compare(playIcon.name, "media-playback-start");
            compare(timeLabel.text, "01:45:23");
        }

        function test_nativeLomiriRowSpacingAndFooterPlacement() {
            var rowContent = findChildByObjectName(testCard, "timesheetRowContent");
            var titleLabel = findChildByObjectName(testCard, "titleLabel");
            var taskLabel = findChildByObjectName(testCard, "taskLabel");
            var projectLabel = findChildByObjectName(testCard, "projectLabel");
            var headerRightRow = findChildByObjectName(testCard, "headerRightRow");
            var progressionIcon = findChildByObjectName(testCard, "progressionIcon");
            var accountBadge = findChildByObjectName(testCard, "accountBadge");
            var footerStatusRow = findChildByObjectName(testCard, "footerStatusRow");
            verify(rowContent !== null && titleLabel !== null && taskLabel !== null
                   && projectLabel !== null && headerRightRow !== null && progressionIcon !== null
                   && accountBadge !== null && footerStatusRow !== null);

            testCard.name = "Analysing the Project and Project Creation";
            testCard.project = "UT App Development [Parent] / UT Time Management App";
            testCard.task = "Project Analysis";
            testCard.instance = "CIT";
            testCard.user = "Suraj Yadav";
            testCard.date = "2025-05-19";
            testCard.spentHours = "5:54";
            testCard.colorPallet = 2;
            waitForRendering(testCard);
            wait(50);

            verify(rowContent.x >= units.gu(2.0));
            verify(testCard.width - (rowContent.x + rowContent.width) >= units.gu(1.8));
            verify(rowContent.y >= units.gu(1.6));
            verify(testCard.height - (rowContent.y + rowContent.height) >= units.gu(1.6));

            var titlePos = titleLabel.mapToItem(rowContent, 0, 0);
            var hoursPos = headerRightRow.mapToItem(rowContent, 0, 0);
            var taskPos = taskLabel.mapToItem(rowContent, 0, 0);
            var projPos = projectLabel.mapToItem(rowContent, 0, 0);
            var chevPos = progressionIcon.mapToItem(rowContent, 0, 0);
            var badgePos = accountBadge.mapToItem(rowContent, 0, 0);
            var statusPos = footerStatusRow.mapToItem(rowContent, 0, 0);

            verify(hoursPos.x > titlePos.x + titleLabel.width);
            verify(taskPos.y - (titlePos.y + titleLabel.height) >= units.gu(0.6));
            verify(projPos.y - (taskPos.y + taskLabel.height) >= units.gu(0.35));
            verify(chevPos.y > hoursPos.y);
            verify(chevPos.y + progressionIcon.height < statusPos.y);
            verify(chevPos.x >= taskPos.x + taskLabel.width);
            verify(badgePos.y - (projPos.y + projectLabel.height) >= units.gu(0.8));
            verify(statusPos.x > badgePos.x + accountBadge.width);
            verify(Math.abs(statusPos.y - badgePos.y) <= units.gu(1));
        }

        function test_dekkoSwipeActionsConfigured() {
            compare(testCard.triggerActionOnMouseRelease, true);
            compare(testCard.showActionHighlight, true);
            verify(testCard.leftSideAction !== null);
            compare(testCard.leftSideAction.iconName, "delete");
            verify(testCard.rightSideActions.length >= 4);

            testCard.recordId = 101;
            testCard.accountId = 2;
            testCard.status = "draft";
            testCard.timer_on = false;
            compare(testCard._visibleRightSideActions.length, 3);

            testCard.status = "synced";
            compare(testCard._visibleRightSideActions.length, 2);

            testCard.leftSideAction.trigger();
            compare(deleteRequestedSpy.count, 1);
            compare(deleteRequestedSpy.signalArguments[0][0], 101);
        }
    }
}
