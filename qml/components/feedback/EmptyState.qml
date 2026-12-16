import QtQuick 2.7
import Lomiri.Components 1.3
import ".."

Item {
    id: root

    property string iconName: "info"
    property string title: ""
    property string subtitle: ""
    property string actionText: ""

    signal actionTriggered()

    width: parent ? Math.min(parent.width - units.gu(4), units.gu(44)) : units.gu(36)
    height: column.implicitHeight

    Column {
        id: column
        anchors.centerIn: parent
        width: parent.width
        spacing: units.gu(1.2)

        Icon {
            name: root.iconName
            width: units.gu(5)
            height: units.gu(5)
            color: theme.palette.normal.backgroundSecondaryText
            opacity: 0.7
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.iconName !== ""
        }

        Label {
            text: root.title
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            fontSize: "large"
            font.weight: Font.DemiBold
            color: theme.palette.normal.backgroundText
            visible: root.title !== ""
        }

        Label {
            text: root.subtitle
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            fontSize: "small"
            color: theme.palette.normal.backgroundSecondaryText
            visible: root.subtitle !== ""
        }

        Item {
            width: 1
            height: units.gu(0.6)
            visible: actionButton.visible
        }

        Button {
            id: actionButton
            visible: root.actionText !== ""
            width: Math.max(units.gu(18), actionLabel.implicitWidth + units.gu(4))
            height: units.gu(5)
            anchors.horizontalCenter: parent.horizontalCenter
            color: AppTheme.accent
            onClicked: root.actionTriggered()

            Label {
                id: actionLabel
                anchors.centerIn: parent
                text: root.actionText
                font.weight: Font.DemiBold
                color: AppTheme.accentFg
            }
        }
    }
}
