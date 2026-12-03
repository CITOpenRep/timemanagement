import QtQuick 2.7
import Lomiri.Components 1.3
import ".."

Item {
    id: root
    width: parent ? parent.width : units.gu(40)
    height: container.height
    visible: false
    z: 99999

    // --- Config ---
    property alias text: message.text
    property int autoCloseMs: 10000
    property bool autoCloseEnabled: true

    signal opened
    signal closed

    // --- Public API ---
    function open(msg, durationMs) {
        if (msg !== undefined && msg !== null) {
            message.text = String(msg);
        }
        visible = true;
        opened();
        // restart timer if enabled
        if (autoCloseEnabled) {
            autoCloseTimer.interval = (durationMs === 0 || durationMs === undefined || durationMs === null) ? autoCloseMs : durationMs;
            if (autoCloseTimer.interval > 0) {
                autoCloseTimer.restart();
            } else {
                autoCloseTimer.stop();
            }
        } else {
            autoCloseTimer.stop();
        }
    }

    function close() {
        autoCloseTimer.stop();
        if (visible) {
            visible = false;
            closed();
        }
    }

    function setText(t) {
        message.text = String(t);
    }

    // --- UI ---
    Item {
        id: container
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Qt.inputMethod.visible ? units.gu(1) : units.gu(2)
        width: Math.min(parent ? parent.width - units.gu(3) : units.gu(40), units.gu(56))
        height: Math.max(units.gu(5.6), toastRow.implicitHeight + units.gu(2.2))

        Behavior on anchors.bottomMargin {
            NumberAnimation { duration: 200; easing.type: Easing.OutQuad }
        }

        Rectangle {
            anchors.fill: parent
            radius: units.gu(1.2)
            color: (typeof theme !== "undefined" && theme.name === "Ubuntu.Components.Themes.SuruDark")
                ? Qt.rgba(0.16, 0.16, 0.19, 0.96)
                : Qt.rgba(0.14, 0.14, 0.17, 0.94)
            border.color: Qt.rgba(1.0, 1.0, 1.0, 0.22)
            border.width: units.dp(1)

            MouseArea {
                anchors.fill: parent
                onClicked: root.close()
            }
        }

        Row {
            id: toastRow
            anchors.centerIn: parent
            width: parent.width - units.gu(3)
            spacing: units.gu(1.2)

            Text {
                id: message
                width: parent.width - closeIcon.width - parent.spacing
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignLeft
                verticalAlignment: Text.AlignVCenter
                text: ""
                wrapMode: Text.WordWrap
                font.pixelSize: units.gu(1.75)
                color: "white"
            }

            Icon {
                id: closeIcon
                name: "close"
                width: units.gu(1.8)
                height: units.gu(1.8)
                color: Qt.rgba(1.0, 1.0, 1.0, 0.75)
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    // --- Auto-close timer ---
    Timer {
        id: autoCloseTimer
        repeat: false
        onTriggered: root.close()
    }
}
