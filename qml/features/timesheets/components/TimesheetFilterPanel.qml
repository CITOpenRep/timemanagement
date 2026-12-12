/*
 * MIT License
 *
 * Copyright (c) 2025 CIT-Services
 */
import QtQuick 2.7
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3
import Lomiri.Components 1.3
import Lomiri.Components.Popups 1.3
import Lomiri.Components.Pickers 1.3
import "../../../../models/timesheet.js" as TimesheetModel

Item {
    id: root
    width: parent ? parent.width : units.gu(45)
    clip: true
    visible: expanded || hasAnySummaryBar
    implicitHeight: (expanded ? drawerRect.height : 0) + (hasAnySummaryBar ? summaryRect.height : 0)
    height: implicitHeight

    property bool expanded: false
    property bool onlyMyTimesheets: false
    property string datePreset: "all"
    property string customStartDate: ""
    property string customEndDate: ""
    property string groupBy: "none"
    property string searchQuery: ""
    property int totalCount: 0
    property string totalHours: "0:00"

    readonly property bool isDark: typeof theme !== "undefined"
        ? (theme.name === "Ubuntu.Components.Themes.SuruDark")
        : false

    readonly property int activeFilterCount: (onlyMyTimesheets ? 1 : 0)
        + (datePreset !== "all" ? 1 : 0)
        + (groupBy !== "none" ? 1 : 0)

    readonly property bool hasAnySummaryBar: activeFilterCount > 0 || searchQuery !== ""

    readonly property string activeDateLabel: {
        if (datePreset === "custom" && (customStartDate !== "" || customEndDate !== "")) {
            return (customStartDate || "...") + " - " + (customEndDate || "...");
        }
        return TimesheetModel.getDateRangeForPreset(datePreset).label;
    }

    readonly property string activeGroupLabel: {
        var labels = {
            "none": i18n.dtr("ubtms", "None"),
            "week": i18n.dtr("ubtms", "Week"),
            "month": i18n.dtr("ubtms", "Month"),
            "year": i18n.dtr("ubtms", "Year"),
            "project": i18n.dtr("ubtms", "Project"),
            "task": i18n.dtr("ubtms", "Task"),
            "user": i18n.dtr("ubtms", "User")
        };
        return labels[groupBy] || groupBy;
    }

    readonly property var activeFacets: {
        var facets = [];
        var orangeBg = root.isDark ? Qt.rgba(0.91, 0.33, 0.13, 0.25) : "#FFF0EA";
        var orangeText = root.isDark ? "#FFB396" : "#C84312";
        if (root.onlyMyTimesheets) {
            facets.push({ key: "my", label: i18n.dtr("ubtms", "My Timesheets"), bg: orangeBg, border: "#FF6B35", fg: orangeText });
        }
        if (root.datePreset !== "all") {
            facets.push({ key: "date", label: root.activeDateLabel, bg: orangeBg, border: "#FF6B35", fg: orangeText });
        }
        if (root.groupBy !== "none") {
            facets.push({
                key: "group",
                label: i18n.dtr("ubtms", "Group: %1").arg(root.activeGroupLabel),
                bg: root.isDark ? Qt.rgba(0.1, 0.45, 0.85, 0.25) : "#EAF4FF",
                border: LomiriColors.blue,
                fg: root.isDark ? "#90C8FF" : LomiriColors.blue
            });
        }
        if (root.searchQuery !== "") {
            facets.push({
                key: "search",
                label: "\"" + root.searchQuery + "\"",
                bg: root.isDark ? "#333336" : "#EFEFF4",
                border: root.isDark ? "#555" : "#C7C7CC",
                fg: root.isDark ? "#E5E5EA" : "#333333"
            });
        }
        return facets;
    }

    signal filterStateChanged()
    signal clearSearchRequested()
    signal clearAllRequested()

    function dismissFacet(facetKey) {
        if (facetKey === "my") {
            onlyMyTimesheets = false;
            filterStateChanged();
        } else if (facetKey === "date") {
            datePreset = "all";
            customStartDate = "";
            customEndDate = "";
            filterStateChanged();
        } else if (facetKey === "group") {
            groupBy = "none";
            filterStateChanged();
        } else if (facetKey === "search") {
            clearSearchRequested();
        }
    }

    function currentDateBounds() {
        if (datePreset === "custom") {
            return {
                startDate: customStartDate,
                endDate: customEndDate
            };
        }
        var range = TimesheetModel.getDateRangeForPreset(datePreset);
        return {
            startDate: range.startDate,
            endDate: range.endDate
        };
    }

    function selectDatePreset(presetKey) {
        if (presetKey === "custom") {
            PopupUtils.open(customRangeDialogComponent, root);
            return;
        }
        datePreset = presetKey;
        customStartDate = "";
        customEndDate = "";
        filterStateChanged();
    }

    function resetOdooFilters() {
        onlyMyTimesheets = false;
        datePreset = "all";
        customStartDate = "";
        customEndDate = "";
        groupBy = "none";
        clearAllRequested();
        filterStateChanged();
    }

    Column {
        id: contentColumn
        width: parent.width
        spacing: 0

        // Expandable Odoo-style Filter & Group By drawer
        Rectangle {
            id: drawerRect
            width: parent.width
            visible: root.expanded
            height: root.expanded ? (panelCol.implicitHeight + units.gu(2.5)) : 0
            color: root.isDark ? "#232326" : "#F6F6F7"

            Column {
                id: panelCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: units.gu(1.2)
                spacing: units.gu(1.2)

                // Quick filter: My Timesheets
                RowLayout {
                    width: parent.width
                    spacing: units.gu(1)

                    Label {
                        text: i18n.dtr("ubtms", "Filters")
                        font.pixelSize: units.gu(1.4)
                        font.bold: true
                        color: root.isDark ? "#E5E5EA" : "#444444"
                        Layout.fillWidth: true
                    }

                    Rectangle {
                        visible: root.activeFilterCount > 0 || root.searchQuery !== ""
                        width: clearLinkLabel.implicitWidth + units.gu(1.6)
                        height: units.gu(3)
                        radius: height / 2
                        color: "transparent"

                        Label {
                            id: clearLinkLabel
                            anchors.centerIn: parent
                            text: i18n.dtr("ubtms", "Reset all")
                            font.pixelSize: units.gu(1.3)
                            font.bold: true
                            color: "#FF6B35"
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.resetOdooFilters()
                        }
                    }
                }

                Flow {
                    width: parent.width
                    spacing: units.gu(0.8)

                    Repeater {
                        model: [
                            { key: "my_timesheets", label: i18n.dtr("ubtms", "My Timesheets"), type: "toggle" },
                            { key: "all", label: i18n.dtr("ubtms", "All Time"), type: "date" },
                            { key: "today", label: i18n.dtr("ubtms", "Today"), type: "date" },
                            { key: "this_week", label: i18n.dtr("ubtms", "This Week"), type: "date" },
                            { key: "this_month", label: i18n.dtr("ubtms", "This Month"), type: "date" },
                            { key: "last_month", label: i18n.dtr("ubtms", "Last Month"), type: "date" },
                            { key: "this_year", label: i18n.dtr("ubtms", "This Year"), type: "date" },
                            { key: "custom", label: root.datePreset === "custom" ? root.activeDateLabel : i18n.dtr("ubtms", "Custom Range..."), type: "date" }
                        ]

                        delegate: Rectangle {
                            readonly property bool selected: modelData.type === "toggle"
                                ? root.onlyMyTimesheets
                                : (root.datePreset === modelData.key)
                            width: chipText.implicitWidth + units.gu(2.2)
                            height: units.gu(3.6)
                            radius: height / 2
                            color: selected ? "#FF6B35" : (root.isDark ? "#353538" : "#FFFFFF")
                            border.width: units.dp(1)
                            border.color: selected ? "#FF6B35" : (root.isDark ? "#4C4C50" : "#D1D1D6")

                            Label {
                                id: chipText
                                anchors.centerIn: parent
                                text: modelData.label
                                font.pixelSize: units.gu(1.4)
                                font.bold: selected
                                color: selected ? "white" : (root.isDark ? "#E5E5EA" : "#333333")
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (modelData.type === "toggle") {
                                        root.onlyMyTimesheets = !root.onlyMyTimesheets;
                                        root.filterStateChanged();
                                    } else {
                                        root.selectDatePreset(modelData.key);
                                    }
                                }
                            }
                        }
                    }
                }

                // Divider between Filters and Group By
                Rectangle {
                    width: parent.width
                    height: units.dp(1)
                    color: root.isDark ? "#3A3A3D" : "#E2E2E6"
                }

                Label {
                    text: i18n.dtr("ubtms", "Group By")
                    font.pixelSize: units.gu(1.4)
                    font.bold: true
                    color: root.isDark ? "#E5E5EA" : "#444444"
                }

                Flow {
                    width: parent.width
                    spacing: units.gu(0.8)

                    Repeater {
                        model: [
                            { key: "none", label: i18n.dtr("ubtms", "None") },
                            { key: "week", label: i18n.dtr("ubtms", "Week") },
                            { key: "month", label: i18n.dtr("ubtms", "Month") },
                            { key: "year", label: i18n.dtr("ubtms", "Year") },
                            { key: "project", label: i18n.dtr("ubtms", "Project") },
                            { key: "task", label: i18n.dtr("ubtms", "Task") },
                            { key: "user", label: i18n.dtr("ubtms", "User") }
                        ]

                        delegate: Rectangle {
                            readonly property bool selected: root.groupBy === modelData.key
                            width: grpLabel.implicitWidth + units.gu(2.2)
                            height: units.gu(3.6)
                            radius: height / 2
                            color: selected ? LomiriColors.blue : (root.isDark ? "#353538" : "#FFFFFF")
                            border.width: units.dp(1)
                            border.color: selected ? LomiriColors.blue : (root.isDark ? "#4C4C50" : "#D1D1D6")

                            Label {
                                id: grpLabel
                                anchors.centerIn: parent
                                text: modelData.label
                                font.pixelSize: units.gu(1.4)
                                font.bold: selected
                                color: selected ? "white" : (root.isDark ? "#E5E5EA" : "#333333")
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (root.groupBy !== modelData.key) {
                                        root.groupBy = modelData.key;
                                        root.filterStateChanged();
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: units.dp(1)
                color: root.isDark ? "#3A3A3D" : "#DCDCE0"
            }
        }

        // Active Odoo-style facet chips + aggregate total strip
        Rectangle {
            id: summaryRect
            width: parent.width
            visible: root.hasAnySummaryBar
            height: root.hasAnySummaryBar ? units.gu(4.6) : 0
            color: root.isDark ? "#1C1C1E" : "#FAFAFC"

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: units.gu(1.2)
                anchors.rightMargin: units.gu(1.2)
                spacing: units.gu(1)

                Flickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentWidth: facetRow.implicitWidth
                    contentHeight: height
                    clip: true
                    flickableDirection: Flickable.HorizontalFlick

                    Row {
                        id: facetRow
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: units.gu(0.7)

                        Repeater {
                            model: root.activeFacets
                            delegate: Rectangle {
                                width: facetLabel.implicitWidth + units.gu(3.2)
                                height: units.gu(3.1)
                                radius: height / 2
                                color: modelData.bg
                                border.width: units.dp(1)
                                border.color: modelData.border

                                Row {
                                    anchors.centerIn: parent
                                    spacing: units.gu(0.6)
                                    Label {
                                        id: facetLabel
                                        text: modelData.label
                                        font.pixelSize: units.gu(1.3)
                                        color: modelData.fg
                                    }
                                    Icon {
                                        name: "close"
                                        width: units.gu(1.4)
                                        height: units.gu(1.4)
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: modelData.fg
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: root.dismissFacet(modelData.key)
                                }
                            }
                        }
                    }
                }

                // Aggregate entry count and hours
                Label {
                    text: root.totalCount + " • " + root.totalHours + " H"
                    font.pixelSize: units.gu(1.3)
                    font.bold: true
                    color: root.isDark ? "#D1D1D6" : "#555555"
                }
            }

            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: units.dp(1)
                color: root.isDark ? "#2C2C2E" : "#E5E5EA"
            }
        }
    }

    Component {
        id: customRangeDialogComponent

        Dialog {
            id: customDialog
            title: i18n.dtr("ubtms", "Custom Date Range")

            property date tempStart: root.customStartDate !== ""
                ? (TimesheetModel.parseLocalISODate(root.customStartDate) || new Date())
                : new Date()
            property date tempEnd: root.customEndDate !== ""
                ? (TimesheetModel.parseLocalISODate(root.customEndDate) || new Date())
                : new Date()

            ColumnLayout {
                width: parent.width
                spacing: units.gu(1.5)

                RowLayout {
                    Layout.fillWidth: true
                    spacing: units.gu(1)

                    Label {
                        text: i18n.dtr("ubtms", "From:")
                        Layout.preferredWidth: units.gu(6)
                    }

                    TextField {
                        Layout.fillWidth: true
                        readOnly: true
                        text: Qt.formatDate(customDialog.tempStart, "yyyy-MM-dd")

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                var picker = PickerPanel.openDatePicker(customDialog, "tempStart", "Years|Months|Days");
                                if (picker && picker.picker) {
                                    picker.picker.minimum = new Date(2000, 0, 1);
                                }
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: units.gu(1)

                    Label {
                        text: i18n.dtr("ubtms", "To:")
                        Layout.preferredWidth: units.gu(6)
                    }

                    TextField {
                        Layout.fillWidth: true
                        readOnly: true
                        text: Qt.formatDate(customDialog.tempEnd, "yyyy-MM-dd")

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                var picker = PickerPanel.openDatePicker(customDialog, "tempEnd", "Years|Months|Days");
                                if (picker && picker.picker) {
                                    picker.picker.minimum = new Date(2000, 0, 1);
                                }
                            }
                        }
                    }
                }
            }

            Button {
                text: i18n.dtr("ubtms", "Apply Range")
                color: LomiriColors.orange
                onClicked: {
                    var s = customDialog.tempStart;
                    var e = customDialog.tempEnd;
                    if (s.getTime() > e.getTime()) {
                        var tmp = s;
                        s = e;
                        e = tmp;
                    }
                    root.datePreset = "custom";
                    root.customStartDate = Qt.formatDate(s, "yyyy-MM-dd");
                    root.customEndDate = Qt.formatDate(e, "yyyy-MM-dd");
                    PopupUtils.close(customDialog);
                    root.filterStateChanged();
                }
            }

            Button {
                text: i18n.dtr("ubtms", "Cancel")
                onClicked: PopupUtils.close(customDialog)
            }
        }
    }
}
