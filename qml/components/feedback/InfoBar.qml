import QtQuick 2.7
import Lomiri.Components 1.3
import ".."

Item {
    id: root
    width: parent ? parent.width : units.gu(40)
    height: container.height
    visible: false
    z: 99999

    property alias text: message.text
    property int autoCloseMs: 10000
    property bool autoCloseEnabled: true
    property string actionText: ""
    property var _actionCallback: null

    signal opened
    signal closed
    signal actionTriggered

    function open(msg, durationMs, btnText, btnCallback) {
        if (msg !== undefined && msg !== null) {
            message.text = String(msg);
        }
        actionText = (btnText !== undefined && btnText !== null) ? String(btnText) : "";
        _actionCallback = (typeof btnCallback === "function") ? btnCallback : null;
        visible = true;
        opened();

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
        _actionCallback = null;
        actionText = "";
        if (visible) {
            visible = false;
            closed();
        }
    }

    function setText(t) {
        message.text = String(t);
    }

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
                width: parent.width - closeIcon.width - parent.spacing - (actionItem.visible ? (actionItem.width + parent.spacing) : 0)
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignLeft
                verticalAlignment: Text.AlignVCenter
                text: ""
                wrapMode: Text.WordWrap
                font.pixelSize: units.gu(1.75)
                color: "white"
            }

            Item {
                id: actionItem
                visible: root.actionText !== ""
                width: actionLabel.implicitWidth + units.gu(1.6)
                height: Math.max(units.gu(3.2), actionLabel.implicitHeight + units.gu(0.8))
                anchors.verticalCenter: parent.verticalCenter

                Rectangle {
                    anchors.fill: parent
                    radius: units.gu(0.6)
                    color: Qt.rgba(LomiriColors.orange.r, LomiriColors.orange.g, LomiriColors.orange.b, 0.24)
                    border.width: units.dp(1)
                    border.color: LomiriColors.orange
                }

                Label {
                    id: actionLabel
                    anchors.centerIn: parent
                    text: root.actionText
                    textSize: Label.Small
                    font.bold: true
                    color: LomiriColors.orange
                }

                MouseArea {
                    objectName: "infoBarActionArea"
                    anchors.fill: parent
                    anchors.margins: -units.gu(0.6)
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        var cb = root._actionCallback;
                        root.close();
                        if (typeof cb === "function") {
                            cb();
                        }
                        root.actionTriggered();
                    }
                }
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

    Timer {
        id: autoCloseTimer
        repeat: false
        onTriggered: root.close()
    }
}
