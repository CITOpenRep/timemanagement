import QtQuick 2.7
import QtQuick.Controls 2.2 as Controls
import Lomiri.Components 1.3

/**
 * HeaderActionButton - Shared PageHeader trailingActionBar delegate.
 * Keeps standard flat Lomiri icon styling while adding a minimalist bottom-right
 * corner dot when action.isActive is true.
 */
AbstractButton {
    id: button

    readonly property bool isActive: !!(action && action.isActive === true)

    width: units.gu(5)
    height: parent ? parent.height : units.gu(5)
    activeFocusOnTab: true
    objectName: (action && action.objectName ? action.objectName : "header_action") + "_button"

    Controls.ToolTip.visible: hovered && action && action.text !== ""
    Controls.ToolTip.text: action ? action.text : ""
    Controls.ToolTip.delay: 400

    Rectangle {
        anchors.centerIn: parent
        width: units.gu(4.2)
        height: units.gu(4.2)
        radius: width / 2
        color: button.pressed
            ? Qt.rgba(1.0, 1.0, 1.0, 0.28)
            : (button.hovered ? Qt.rgba(1.0, 1.0, 1.0, 0.14) : "transparent")

        Behavior on color {
            ColorAnimation { duration: 120 }
        }
    }

    Icon {
        id: actionIcon
        anchors.centerIn: parent
        width: units.gu(2.4)
        height: units.gu(2.4)
        color: button.enabled ? "white" : Qt.rgba(1.0, 1.0, 1.0, 0.45)
        name: (button.action && (!button.action.iconSource || button.action.iconSource.toString() === ""))
            ? button.action.iconName
            : ""
        source: (button.action && button.action.iconSource && button.action.iconSource.toString() !== "")
            ? button.action.iconSource
            : ""
    }

    Rectangle {
        id: activeBadge
        objectName: "activeBadge"
        visible: button.isActive
        width: units.gu(1.25)
        height: units.gu(1.25)
        radius: width / 2
        color: "#22c55e"
        border.width: units.dp(1)
        border.color: "white"
        anchors.bottom: actionIcon.bottom
        anchors.right: actionIcon.right
        anchors.bottomMargin: -units.dp(2)
        anchors.rightMargin: -units.dp(3)
    }
}
