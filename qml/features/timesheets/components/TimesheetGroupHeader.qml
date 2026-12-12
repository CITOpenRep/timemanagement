/*
 * MIT License
 *
 * Copyright (c) 2025 CIT-Services
 */
import QtQuick 2.7
import QtQuick.Layouts 1.3
import Lomiri.Components 1.3

Item {
    id: root
    width: parent ? parent.width : units.gu(45)
    implicitHeight: units.gu(5.6)
    height: implicitHeight

    property string groupKey: ""
    property string groupTitle: ""
    property int itemCount: 0
    property string totalHours: "0:00"
    property string groupBy: "none"
    property bool isExpanded: true

    signal toggled(string groupKey)

    readonly property bool isDark: typeof theme !== "undefined"
        ? (theme.name === "Ubuntu.Components.Themes.SuruDark")
        : false

    readonly property string groupIconName: {
        if (groupBy === "week" || groupBy === "month" || groupBy === "year") return "calendar";
        if (groupBy === "project") return "folder-symbolic";
        if (groupBy === "task") return "view-list-symbolic";
        if (groupBy === "user") return "account";
        return "folder-symbolic";
    }

    Rectangle {
        anchors.fill: parent
        anchors.leftMargin: units.gu(1)
        anchors.rightMargin: units.gu(1)
        anchors.topMargin: units.gu(0.4)
        anchors.bottomMargin: units.gu(0.3)
        radius: units.gu(0.9)
        color: root.isDark ? "#28282C" : "#F0F2F5"
        border.width: units.dp(1)
        border.color: root.isDark ? "#3A3A3E" : "#DCDFE4"

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: units.gu(1.2)
            anchors.rightMargin: units.gu(1.2)
            spacing: units.gu(1)

            Icon {
                name: root.groupIconName
                width: units.gu(2.2)
                height: units.gu(2.2)
                color: "#FF6B35"
            }

            Label {
                Layout.fillWidth: true
                text: root.groupTitle
                font.pixelSize: units.gu(1.6)
                font.bold: true
                color: root.isDark ? "#FFFFFF" : "#222222"
                elide: Text.ElideRight
            }

            Rectangle {
                width: countText.implicitWidth + units.gu(1.4)
                height: units.gu(2.6)
                radius: height / 2
                color: root.isDark ? "#3A3A3F" : "#E1E4E8"

                Label {
                    id: countText
                    anchors.centerIn: parent
                    text: String(root.itemCount)
                    font.pixelSize: units.gu(1.25)
                    font.bold: true
                    color: root.isDark ? "#D1D1D6" : "#444444"
                }
            }

            Label {
                text: root.totalHours + " H"
                font.pixelSize: units.gu(1.5)
                font.bold: true
                color: "#FF6B35"
            }

            Icon {
                name: root.isExpanded ? "go-down" : "go-next"
                width: units.gu(2)
                height: units.gu(2)
                color: root.isDark ? "#AEAEB2" : "#666666"
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.toggled(root.groupKey)
        }
    }
}
