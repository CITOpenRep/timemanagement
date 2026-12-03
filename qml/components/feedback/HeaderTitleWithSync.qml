import QtQuick 2.7
import Lomiri.Components 1.3

/**
 * HeaderTitleWithSync - Inline PageHeader title/subtitle that morphs the
 * subtitle row into a Telegram-style startup/sync status indicator with a
 * full-width 2dp progress strip along the enclosing PageHeader bottom edge.
 */
Item {
    id: root
    anchors.fill: parent

    property string title: ""
    property string subtitle: ""
    property bool showNormalSubtitle: subtitle !== ""
    property var startupManager: (typeof mainView !== "undefined" && mainView && mainView.startupManager) ? mainView.startupManager : null
    property Item headerContainer: _resolveHeaderContainer(root.parent)

    readonly property bool syncActive: startupManager ? !!startupManager.isStartingUp : false
    readonly property bool syncComplete: startupManager ? !!startupManager.isStartupComplete : false
    readonly property bool syncFailed: startupManager ? !!startupManager.syncFailed : false
    readonly property string syncStatusText: startupManager ? String(startupManager.statusMessage || "") : ""
    readonly property real syncProgress: startupManager ? Number(startupManager.syncProgress || 0.0) : 0.0
    readonly property bool showingSyncSubtitle: syncActive && syncStatusText !== ""
    readonly property bool hasSubtitleRow: showingSyncSubtitle || (showNormalSubtitle && subtitle !== "")

    function _resolveHeaderContainer(startParent) {
        var p = startParent;
        for (var i = 0; i < 4 && p; i++) {
            if (p.trailingActionBar !== undefined || p.dividerColor !== undefined) {
                return p;
            }
            p = p.parent;
        }
        return startParent || root;
    }

    Label {
        id: titleLabel
        anchors.left: parent.left
        anchors.right: parent.right
        y: root.hasSubtitleRow
            ? Math.max(0, (root.height - (height + subtitleSlot.height)) / 2)
            : Math.max(0, (root.height - height) / 2)
        text: root.title
        color: "white"
        fontSize: "large"
        elide: Text.ElideRight

        Behavior on y {
            NumberAnimation {
                duration: 200
                easing.type: Easing.OutCubic
            }
        }
    }

    Item {
        id: subtitleSlot
        anchors.top: titleLabel.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        height: Math.max(normalSubtitleLabel.implicitHeight, syncRow.implicitHeight)

        Label {
            id: normalSubtitleLabel
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: root.subtitle
            color: "white"
            fontSize: "small"
            elide: Text.ElideRight
            opacity: (!root.showingSyncSubtitle && root.showNormalSubtitle && root.subtitle !== "") ? 0.82 : 0.0
            visible: opacity > 0.0

            Behavior on opacity {
                NumberAnimation {
                    duration: 180
                    easing.type: Easing.OutCubic
                }
            }
        }

        Row {
            id: syncRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: units.gu(0.6)
            opacity: root.showingSyncSubtitle ? 1.0 : 0.0
            visible: opacity > 0.0

            Behavior on opacity {
                NumberAnimation {
                    duration: 180
                    easing.type: Easing.OutCubic
                }
            }

            Icon {
                id: syncSpinnerIcon
                name: "sync"
                width: units.gu(1.6)
                height: units.gu(1.6)
                color: "white"
                anchors.verticalCenter: parent.verticalCenter
                visible: root.syncActive && !root.syncComplete && !root.syncFailed

                RotationAnimator on rotation {
                    from: 0
                    to: 360
                    duration: 900
                    loops: Animation.Infinite
                    running: syncSpinnerIcon.visible && root.visible
                }
            }

            Icon {
                id: completeIcon
                name: "ok"
                width: units.gu(1.6)
                height: units.gu(1.6)
                color: "#dcfce7"
                anchors.verticalCenter: parent.verticalCenter
                visible: root.syncComplete && !root.syncFailed
            }

            Icon {
                id: failedIcon
                name: "warning"
                width: units.gu(1.6)
                height: units.gu(1.6)
                color: "#fef08a"
                anchors.verticalCenter: parent.verticalCenter
                visible: root.syncFailed
            }

            Label {
                id: syncStatusLabel
                width: Math.max(0, syncRow.width - units.gu(2.2))
                text: root.syncStatusText
                color: "white"
                opacity: 0.95
                fontSize: "small"
                elide: Text.ElideRight
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    Rectangle {
        id: headerProgressTrack
        objectName: "headerProgressTrack"
        parent: root.headerContainer || root
        anchors.left: parent ? parent.left : undefined
        anchors.right: parent ? parent.right : undefined
        anchors.bottom: parent ? parent.bottom : undefined
        height: units.dp(2)
        color: Qt.rgba(1.0, 1.0, 1.0, 0.25)
        z: 10
        visible: root.syncActive && !root.syncComplete && !root.syncFailed && root.syncProgress > 0.0 && root.syncProgress < 1.0

        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: parent.width * Math.max(0.0, Math.min(1.0, root.syncProgress))
            color: Qt.rgba(1.0, 1.0, 1.0, 0.92)

            Behavior on width {
                NumberAnimation {
                    duration: 180
                    easing.type: Easing.OutCubic
                }
            }
        }
    }
}
