/*
 * MIT License
 *
 * Copyright (c) 2025 CIT-Services
 */
import QtQuick 2.7
import QtQuick.Layouts 1.3
import Lomiri.Components 1.3
import "../../../components"

Item {
    id: root
    width: parent ? parent.width : units.gu(45)
    implicitHeight: units.gu(5.0)
    height: implicitHeight

    property string groupKey: ""
    property string groupTitle: ""
    property int itemCount: 0
    property string totalHours: "0:00"
    property string groupBy: "none"
    property bool isExpanded: true

    signal toggled(string groupKey)

    readonly property bool isDark: AppTheme.isDark

    readonly property string groupIconName: {
        if (groupBy === "week" || groupBy === "month" || groupBy === "year") return "calendar";
        if (groupBy === "project") return "folder-symbolic";
        if (groupBy === "task") return "view-list-symbolic";
        if (groupBy === "user") return "account";
        return "folder-symbolic";
    }

    ListItem {
        anchors.fill: parent
        height: root.height
        color: AppTheme.groupHeaderBg
        highlightColor: AppTheme.accentSubtle
        divider.visible: true

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: units.gu(2.0)
            anchors.rightMargin: units.gu(2.0)
            spacing: units.gu(0.9)

            Icon {
                name: root.groupIconName
                width: units.gu(1.9)
                height: units.gu(1.9)
                color: AppTheme.accent
            }

            Label {
                Layout.fillWidth: true
                text: root.groupTitle
                textFormat: Text.PlainText
                textSize: Label.Small
                font.weight: Font.DemiBold
                color: theme.palette.normal.backgroundText
                elide: Text.ElideRight
            }

            Label {
                text: String(root.itemCount)
                textSize: Label.Small
                color: theme.palette.normal.backgroundSecondaryText
            }

            Label {
                text: "\u00b7"
                textSize: Label.Small
                color: theme.palette.normal.backgroundSecondaryText
            }

            Label {
                text: root.totalHours + " H"
                textSize: Label.Small
                font.bold: true
                color: AppTheme.accent
            }

            Icon {
                name: root.isExpanded ? "go-down" : "go-next"
                width: units.gu(1.7)
                height: units.gu(1.7)
                color: theme.palette.normal.backgroundSecondaryText
            }
        }

        onClicked: root.toggled(root.groupKey)
    }
}
