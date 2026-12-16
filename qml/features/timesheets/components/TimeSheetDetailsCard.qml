/*
 * MIT License
 *
 * Copyright (c) 2025 CIT-Services
 *
 * Permission is hereby granted, free of charge, to any person obtaining a copy
 * of this software and associated documentation files (the "Software"), to deal
 * in the Software without restriction, including without limitation the rights
 * to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 * copies of the Software, and to permit persons to whom the Software is
 * furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in all
 * copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 * SOFTWARE.
 */
import QtQuick 2.12
import QtQuick.Controls 2.2
import Lomiri.Components 1.3
import QtQuick.Layouts 1.3
import "../../../../models/utils.js" as Utils
import "../../../../models/constants.js" as AppConst
import "../../../../models/timer_service.js" as TimerService
import "../../../../models/timesheet.js" as Timesheet
import "../../../components"

ListItem {
    id: timesheetItem
    height: cardContainer.height + units.gu(1.0)
    color: "transparent"
    highlightColor: "transparent"
    divider.visible: false

    property string name: ""
    property string project: ""
    property string task: ""
    property string user: ""
    property string date: ""
    property string instance: ""
    property string spentHours: "0"
    property string quadrant: "Do"
    property int recordId: -1
    property int accountId: -1
    property string status: ""
    property bool timer_on: false
    property bool timer_paused: false
    property int colorPallet: 0
    property bool hasDraft: false // Indicates if this timesheet has unsaved draft changes
    property string liveElapsedTime: ""
    property bool _syncedFromTimerService: false

    readonly property bool isDark: typeof theme !== "undefined" && theme && theme.name === "Ubuntu.Components.Themes.SuruDark"
    readonly property bool isPlayPauseInlineVisible: recordId > 0 && (
        timer_on || accountId === 0 || instance === "Local" || instance === "local"
        || status === "draft" || status === "saved" || status === "updated" || status === "active"
    )
    readonly property string rawProjectColor: colorPallet > 0 ? Utils.getColorFromOdooIndex(colorPallet) : "transparent"
    readonly property bool hasAccentColor: timer_on || (rawProjectColor !== "" && rawProjectColor !== "transparent")
    readonly property color accentColor: {
        if (timer_on) return LomiriColors.orange;
        if (hasAccentColor) return rawProjectColor;
        return "transparent";
    }
    readonly property string displayedTimeText: {
        if (liveElapsedTime !== "") return liveElapsedTime;
        if (timer_on && /^\d+:\d{2}$/.test(spentHours)) return spentHours + ":00";
        return spentHours + " H";
    }
    readonly property string normalizedQuadrant: {
        var q = (typeof quadrant === "string") ? quadrant.trim() : "";
        if (!q || q === "Unknown") return "";
        if (q.indexOf("Do First") === 0 || q === "Do") return "Do";
        if (q.indexOf("Do Later") === 0 || q === "Delegate") return "Delegate";
        if (q.indexOf("Don't do") === 0 || q === "Delete") return "Delete";
        return q;
    }
    readonly property string taskDisplayText: (typeof task === "string") ? task.trim() : ""
    readonly property string projectDisplayText: {
        var proj = (project && project.trim() !== "") ? project.trim() : "";
        if (proj !== "") return proj;
        return taskDisplayText === "" ? i18n.dtr("ubtms", "No Project") : "";
    }
    readonly property string accountBadgeText: {
        var inst = (instance && instance.trim() !== "") ? instance.trim() : "";
        if (inst !== "") return inst;
        if (accountId === 0) return i18n.dtr("ubtms", "Local");
        return "";
    }
    readonly property string metaSummaryLine: {
        var who = (user && user.trim() !== "") ? user.trim() : i18n.dtr("ubtms", "Unknown User");
        var when = date ? " \u00b7 " + date : "";
        var quad = normalizedQuadrant ? " \u00b7 " + normalizedQuadrant : "";
        return who + when + quad;
    }
    readonly property string settledStatusText: {
        if (timer_on) return timer_paused ? i18n.dtr("ubtms", "Paused") : i18n.dtr("ubtms", "Running");
        if (status === "draft") return i18n.dtr("ubtms", "Draft");
        if (status === "saved" || accountId === 0 || instance === "Local" || instance === "local") return i18n.dtr("ubtms", "Saved");
        return i18n.dtr("ubtms", "Synced");
    }
    readonly property color settledStatusColor: {
        if (timer_on) return LomiriColors.orange;
        if (status === "draft") return "#F59E0B";
        return LomiriColors.green;
    }

    signal editRequested(int recordId)
    signal viewRequested(int recordId)
    signal deleteRequested(int recordId)
    signal refresh

    function syncTimerState() {
        var activeId = TimerService.getActiveTimesheetId();
        if (recordId > 0 && TimerService.isRunning() && recordId === activeId) {
            _syncedFromTimerService = true;
            timer_on = true;
            timer_paused = TimerService.isPaused();
            liveElapsedTime = TimerService.getElapsedTime();
        } else if (_syncedFromTimerService || (timer_on && TimerService.isRunning() && recordId !== activeId)) {
            _syncedFromTimerService = false;
            timer_on = false;
            timer_paused = false;
            liveElapsedTime = "";
        }
    }

    function _notifyGlobalTimer() {
        if (typeof globalTimerWidget !== "undefined" && globalTimerWidget && typeof globalTimerWidget.refreshDisplay === "function") {
            globalTimerWidget.refreshDisplay();
        }
    }

    function _showError(titleText, msgText) {
        if (typeof notifPopup !== "undefined" && notifPopup) {
            notifPopup.open(titleText, msgText, "error");
        }
    }

    function play_pause_workflow() {
        var result = null;
        if (recordId === TimerService.getActiveTimesheetId() && TimerService.isRunning()) {
            if (!TimerService.isPaused()) {
                TimerService.pause();
            } else {
                result = TimerService.start(recordId);
                if (result && !result.success) {
                    _showError("Error", result.error);
                }
            }
        } else {
            result = TimerService.start(recordId);
            if (result && !result.success) {
                _showError("Error", result.error);
            }
        }
        syncTimerState();
        _notifyGlobalTimer();
    }

    function stop_workflow() {
        if (TimerService.isRunning() && (recordId === TimerService.getActiveTimesheetId())) {
            TimerService.stop();
            if (accountId === 0 || instance === "Local" || instance === "local") {
                Timesheet.markTimesheetAsSavedById(recordId);
            }
            syncTimerState();
            _notifyGlobalTimer();
            timesheetItem.refresh();
        }
    }

    function save_workflow() {
        if (TimerService.isRunning() && (recordId === TimerService.getActiveTimesheetId())) {
            TimerService.stop();
            syncTimerState();
            _notifyGlobalTimer();
        }
        const result = Timesheet.markTimesheetAsReadyById(recordId);
        if (result.success) {
            if (typeof notifPopup !== "undefined" && notifPopup) {
                if (accountId === 0 || instance === "Local" || instance === "local") {
                    notifPopup.open("Saved", "Timesheet has been saved successfully", "success");
                } else {
                    notifPopup.open("Success", "Timesheet is now ready to be synced to Odoo", "success");
                    if (accountId > 0 && typeof mainView !== "undefined" && mainView && typeof mainView.triggerDebouncedSync === "function") {
                        mainView.triggerDebouncedSync(accountId, "account.analytic.line", recordId);
                    }
                }
            }
            timesheetItem.refresh();
        } else {
            _showError("Update needed", result.error || "Both Project and Task must be selected before syncing");
        }
    }

    Component.onCompleted: syncTimerState()
    onRecordIdChanged: syncTimerState()
    onTimer_onChanged: {
        if (timer_on && recordId > 0 && TimerService.isRunning() && recordId === TimerService.getActiveTimesheetId()) {
            liveElapsedTime = TimerService.getElapsedTime();
        } else if (!timer_on) {
            liveElapsedTime = "";
        }
    }

    Timer {
        id: liveSecondTimer
        interval: 1000
        repeat: true
        running: timesheetItem.timer_on && !timesheetItem.timer_paused && timesheetItem.recordId > 0 && timesheetItem.recordId === TimerService.getActiveTimesheetId()
        onTriggered: timesheetItem.syncTimerState()
    }

    Connections {
        target: typeof globalTimerWidget !== "undefined" ? globalTimerWidget : null

        onTimerStopped: syncTimerState()
        onTimerStarted: syncTimerState()
        onTimerPaused: syncTimerState()
        onTimerResumed: syncTimerState()
    }

    leadingActions: ListItemActions {
        actions: [
            Action {
                iconName: "delete"
                onTriggered: deleteRequested(recordId)
            }
        ]
    }

    trailingActions: ListItemActions {
        actions: [
            Action {
                iconName: "edit"
                onTriggered: editRequested(recordId)
            },
            Action {
                id: playpauseaction
                iconSource: {
                    if (timesheetItem.timer_on && !timesheetItem.timer_paused) {
                        return "../../../images/pause.png";
                    }
                    if (recordId === TimerService.getActiveTimesheetId() && TimerService.isRunning() && !TimerService.isPaused()) {
                        return "../../../images/pause.png";
                    }
                    return "../../../images/play.png";
                }
                visible: recordId > 0
                text: i18n.dtr("ubtms", "update Timesheet")
                onTriggered: {
                    play_pause_workflow();
                }
            },
            Action {
                id: startstopaction
                iconSource: "../../../images/stop.png"
                visible: timesheetItem.timer_on || ((recordId === TimerService.getActiveTimesheetId()) && (TimerService.isRunning()))
                text: i18n.dtr("ubtms", "update Timesheet")
                onTriggered: {
                    stop_workflow();
                }
            },
            Action {
                id: readyAction
                visible: !timesheetItem.timer_on && (recordId !== TimerService.getActiveTimesheetId()) && status !== "saved" && status !== "updated" && status !== "synced" && (accountId > 0 || (accountId < 0 && instance !== "Local" && instance !== "local"))
                iconName: "tick"
                text: i18n.dtr("ubtms", "Mark Ready for Sync")
                onTriggered: {
                    save_workflow();
                }
            }
        ]
    }

    clip: true

    Rectangle {
        id: cardContainer
        objectName: "timesheetCardContainer"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: units.gu(1.4)
        anchors.rightMargin: units.gu(1.4)
        anchors.topMargin: units.gu(0.5)
        height: cardContent.implicitHeight + units.gu(2.8)
        radius: units.gu(1.1)
        border.width: units.dp(1)
        border.color: timesheetItem.timer_on
            ? Qt.rgba(LomiriColors.orange.r, LomiriColors.orange.g, LomiriColors.orange.b, timesheetItem.isDark ? 0.55 : 0.45)
            : (timesheetItem.isDark ? "#2E2E32" : "#E5E7EB")
        color: {
            if (timesheetItem.timer_on) {
                return timesheetItem.highlighted
                    ? (timesheetItem.isDark ? "#382414" : "#FFE8D2")
                    : (timesheetItem.isDark ? "#261910" : "#FFF6ED");
            }
            return timesheetItem.highlighted
                ? (timesheetItem.isDark ? "#28282C" : "#F3F4F6")
                : (timesheetItem.isDark ? "#1C1C1E" : "#FFFFFF");
        }

        Rectangle {
            id: coloripalletwidget
            objectName: "accentBar"
            visible: timesheetItem.hasAccentColor
            anchors.left: parent.left
            anchors.leftMargin: units.gu(0.7)
            anchors.top: parent.top
            anchors.topMargin: units.gu(1.3)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: units.gu(1.3)
            width: units.dp(3.5)
            radius: units.dp(1.75)
            color: timesheetItem.accentColor
        }

        ColumnLayout {
            id: cardContent
            objectName: "timesheetCardContent"
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: units.gu(1.9)
            anchors.rightMargin: units.gu(1.8)
            anchors.topMargin: units.gu(1.4)
            spacing: units.gu(0.8)

            RowLayout {
                id: headerRow
                Layout.fillWidth: true
                spacing: units.gu(1.2)

                Label {
                    id: titleLabel
                    objectName: "titleLabel"
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    text: (name && name.trim() !== "") ? name : i18n.dtr("ubtms", "No Description")
                    textFormat: Text.PlainText
                    textSize: Label.Medium
                    font.weight: timer_on ? Font.Bold : Font.DemiBold
                    maximumLineCount: 1
                    elide: Text.ElideRight
                    color: timer_on ? LomiriColors.orange : theme.palette.normal.backgroundText
                }

                RowLayout {
                    id: headerRightRow
                    objectName: "headerRightRow"
                    Layout.alignment: Qt.AlignVCenter
                    spacing: units.gu(0.65)

                    Label {
                        id: timeDisplayLabel
                        objectName: "timeDisplayLabel"
                        Layout.alignment: Qt.AlignVCenter
                        text: timesheetItem.displayedTimeText
                        textSize: Label.Medium
                        font.bold: true
                        color: timesheetItem.timer_on
                            ? LomiriColors.orange
                            : theme.palette.normal.backgroundText
                    }

                    Item {
                        id: inlinePlayPauseButton
                        objectName: "inlinePlayPauseButton"
                        z: 2
                        visible: timesheetItem.isPlayPauseInlineVisible
                        Layout.preferredWidth: units.gu(2.8)
                        Layout.preferredHeight: units.gu(2.8)
                        Layout.alignment: Qt.AlignVCenter

                        Icon {
                            id: inlinePlayPauseIcon
                            objectName: "inlinePlayPauseIcon"
                            anchors.centerIn: parent
                            width: units.gu(1.9)
                            height: units.gu(1.9)
                            name: (timesheetItem.timer_on && !timesheetItem.timer_paused)
                                ? "media-playback-pause"
                                : "media-playback-start"
                            color: timesheetItem.timer_on
                                ? LomiriColors.orange
                                : theme.palette.normal.backgroundText
                        }

                        MouseArea {
                            objectName: "inlinePlayPauseMouseArea"
                            anchors.fill: parent
                            anchors.margins: -units.gu(0.7)
                            cursorShape: Qt.PointingHandCursor
                            onClicked: play_pause_workflow()
                        }
                    }
                }
            }

            ColumnLayout {
                id: contextColumn
                Layout.fillWidth: true
                visible: timesheetItem.taskDisplayText !== "" || timesheetItem.projectDisplayText !== ""
                spacing: units.gu(0.45)

                RowLayout {
                    id: taskRow
                    Layout.fillWidth: true
                    visible: timesheetItem.taskDisplayText !== ""
                    spacing: units.gu(0.6)

                    Icon {
                        Layout.preferredWidth: units.gu(1.5)
                        Layout.preferredHeight: units.gu(1.5)
                        Layout.alignment: Qt.AlignVCenter
                        name: "view-list-symbolic"
                        color: timesheetItem.isDark ? "#A1A1AA" : "#4B5563"
                    }

                    Label {
                        id: taskLabel
                        objectName: "taskLabel"
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        text: timesheetItem.taskDisplayText
                        textFormat: Text.PlainText
                        textSize: Label.Small
                        font.weight: Font.Medium
                        maximumLineCount: 1
                        elide: Text.ElideRight
                        color: timesheetItem.isDark ? "#E5E7EB" : "#1F2937"
                    }
                }

                RowLayout {
                    id: projectRow
                    Layout.fillWidth: true
                    visible: timesheetItem.projectDisplayText !== ""
                    spacing: units.gu(0.6)

                    Icon {
                        Layout.preferredWidth: units.gu(1.4)
                        Layout.preferredHeight: units.gu(1.4)
                        Layout.alignment: Qt.AlignVCenter
                        name: "folder-symbolic"
                        color: theme.palette.normal.backgroundSecondaryText
                    }

                    Label {
                        id: projectLabel
                        objectName: "projectLabel"
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        text: timesheetItem.projectDisplayText
                        textFormat: Text.PlainText
                        textSize: Label.Small
                        maximumLineCount: 1
                        elide: Text.ElideRight
                        color: theme.palette.normal.backgroundSecondaryText
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.topMargin: units.gu(0.15)
                Layout.preferredHeight: units.dp(1)
                color: timesheetItem.isDark ? Qt.rgba(1, 1, 1, 0.07) : Qt.rgba(0, 0, 0, 0.06)
            }

            RowLayout {
                id: footerRow
                objectName: "footerRow"
                Layout.fillWidth: true
                spacing: units.gu(0.75)

                Rectangle {
                    id: accountBadge
                    objectName: "accountBadge"
                    visible: timesheetItem.accountBadgeText !== ""
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: accountBadgeLabel.implicitWidth + units.gu(1.3)
                    Layout.preferredHeight: units.gu(2.3)
                    radius: units.gu(0.6)
                    color: timesheetItem.isDark ? Qt.rgba(1, 1, 1, 0.08) : "#F1F5F9"
                    border.width: units.dp(1)
                    border.color: timesheetItem.isDark ? Qt.rgba(1, 1, 1, 0.14) : "#E2E8F0"

                    Label {
                        id: accountBadgeLabel
                        objectName: "accountBadgeLabel"
                        anchors.centerIn: parent
                        text: timesheetItem.accountBadgeText
                        textFormat: Text.PlainText
                        textSize: Label.XSmall
                        font.weight: Font.DemiBold
                        color: timesheetItem.isDark ? "#D4D4D8" : "#475569"
                    }
                }

                Label {
                    id: metaSummaryLabel
                    objectName: "metaSummaryLabel"
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    text: timesheetItem.metaSummaryLine
                    textFormat: Text.PlainText
                    textSize: Label.XSmall
                    maximumLineCount: 1
                    elide: Text.ElideRight
                    color: theme.palette.normal.backgroundTertiaryText
                }

                RowLayout {
                    id: footerStatusRow
                    objectName: "footerStatusRow"
                    Layout.alignment: Qt.AlignVCenter
                    spacing: units.gu(0.55)

                    Label {
                        id: draftIndicator
                        objectName: "draftIndicator"
                        visible: hasDraft
                        Layout.alignment: Qt.AlignVCenter
                        text: i18n.dtr("ubtms", "DRAFT")
                        textSize: Label.XSmall
                        font.bold: true
                        color: LomiriColors.orange
                    }

                    SyncStatusBadge {
                        id: pendingSyncIndicator
                        Layout.alignment: Qt.AlignVCenter
                        accountId: timesheetItem.accountId
                        modelName: "account.analytic.line"
                        localId: timesheetItem.recordId
                        rawStatus: timesheetItem.status
                        hasDraft: timesheetItem.hasDraft
                    }

                    RowLayout {
                        id: settledStatusRow
                        objectName: "settledStatusRow"
                        visible: !hasDraft && !pendingSyncIndicator.visible
                        Layout.alignment: Qt.AlignVCenter
                        spacing: units.gu(0.5)

                        Rectangle {
                            id: indicator
                            Layout.preferredWidth: units.dp(6)
                            Layout.preferredHeight: units.dp(6)
                            Layout.alignment: Qt.AlignVCenter
                            radius: width / 2
                            color: timesheetItem.settledStatusColor

                            SequentialAnimation on opacity {
                                loops: Animation.Infinite
                                running: timesheetItem.timer_on && !timesheetItem.timer_paused
                                NumberAnimation {
                                    from: 0.35
                                    to: 1.0
                                    duration: 750
                                    easing.type: Easing.InOutQuad
                                }
                                NumberAnimation {
                                    from: 1.0
                                    to: 0.35
                                    duration: 750
                                    easing.type: Easing.InOutQuad
                                }
                            }
                        }

                        Label {
                            Layout.alignment: Qt.AlignVCenter
                            text: timesheetItem.settledStatusText
                            textSize: Label.XSmall
                            font.bold: timesheetItem.timer_on
                            color: timesheetItem.timer_on
                                ? LomiriColors.orange
                                : theme.palette.normal.backgroundSecondaryText
                        }
                    }
                }
            }
        }
    }

    onClicked: viewRequested(recordId)
}
