/*
 * MIT License
 *
 * Copyright (c) 2026 CIT-Services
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

import QtQuick 2.7
import QtFeedback 5.0
import Lomiri.Components 1.3
import Lomiri.Components.ListItems 1.3 as ListItem
import ".."

Item {
    id: root

    property Action leftSideAction: null
    property list<Action> rightSideActions
    property color color: "transparent"
    property color highlightColor: Qt.rgba(AppTheme.accent.r, AppTheme.accent.g, AppTheme.accent.b, 0.14)
    property bool locked: false
    property bool swipeEnabled: true
    property bool triggerActionOnMouseRelease: true
    property bool showActionHighlight: true
    property bool showDivider: true
    property alias divider: divider
    property Action activeAction: null
    property var activeItem: null
    default property alias contents: mainContents.data

    readonly property real actionWidth: units.gu(4.2)
    readonly property real actionSpacing: units.gu(1.8)
    readonly property real actionThreshold: actionWidth * 0.4
    readonly property real leftActionWidth: units.gu(10)
    readonly property real leftThreshold: 0.45
    readonly property real leftTriggerX: leftActionWidth * leftThreshold
    readonly property bool leftActionEnabled: leftSideAction !== null && leftSideAction.visible && leftSideAction.enabled
    property bool leftActionHighlighted: false
    readonly property string swipeState: main.x === 0 ? "Normal" : (main.x > 0 ? "LeftToRight" : "RightToLeft")
    readonly property bool swiping: mainItemMoving.running || mouseArea.drag.active
    readonly property bool highlighted: mouseArea.pressed && !mouseArea.drag.active
    readonly property bool _showActions: mouseArea.pressed || swipeState !== "Normal" || swiping || triggerAction.running

    property var _visibleRightSideActions: []

    signal clicked(var mouse)
    signal doubleClicked(var mouse)
    signal pressAndHold(var mouse)

    width: parent ? parent.width : units.gu(40)
    height: units.gu(8)
    clip: true

    function _syncVisibleActions() {
        var visibleList = [];
        for (var i = 0; i < rightSideActions.length; i++) {
            var act = rightSideActions[i];
            if (act && act.visible && act.enabled) {
                visibleList.push(act);
            }
        }
        _visibleRightSideActions = visibleList;
    }

    function returnToBoundsRTL() {
        var actionFullWidth = actionWidth + actionSpacing;
        var xOffset = Math.abs(main.x);
        var count = _visibleRightSideActions.length;
        var index = count > 0 ? Math.min(Math.floor(xOffset / actionFullWidth), count) : 0;

        if (index < 1) {
            main.x = 0;
        } else if (index === count) {
            main.x = -(rightActionsView.width - actionSpacing);
        } else {
            main.x = -(actionFullWidth * index);
        }
    }

    function returnToBoundsLTR() {
        if (main.x >= leftTriggerX && leftActionEnabled) {
            main.x = leftActionWidth;
        } else {
            main.x = 0;
        }
    }

    function returnToBounds() {
        if (main.x < 0) {
            returnToBoundsRTL();
        } else if (main.x > 0) {
            returnToBoundsLTR();
        }
    }

    function _containsPoint(item, point, marginX) {
        if (!item) return false;
        var startX = item.x - marginX;
        var endX = item.x + item.width + marginX;
        return (point.x >= startX) && (point.x <= endX)
            && (point.y >= item.y) && (point.y <= (item.y + item.height));
    }

    function _getRightActionIndexAt(point) {
        if (!_containsPoint(rightActionsView, point, 0)) return -1;
        var mapped = root.mapToItem(rightActionsView, point.x, point.y);
        for (var i = 0; i < rightActionsRepeater.count; i++) {
            var child = rightActionsRepeater.itemAt(i);
            if (child && _containsPoint(child, mapped, units.gu(1))) {
                return i;
            }
        }
        return -1;
    }

    function updateActiveAction() {
        var actionFullWidth = actionWidth + actionSpacing;
        var activationOffset = actionFullWidth * 0.55;
        var xOffset = Math.abs(main.x);

        root.leftActionHighlighted = root.leftActionEnabled
            && main.x >= root.leftTriggerX
            && main.x <= (root.leftActionWidth + root.actionThreshold);

        if (main.x < 0 && _visibleRightSideActions.length > 0 && xOffset >= activationOffset) {
            var index = Math.floor((xOffset - activationOffset) / actionFullWidth);
            if (index < _visibleRightSideActions.length) {
                root.activeItem = rightActionsRepeater.itemAt(index);
                root.activeAction = _visibleRightSideActions[index];
                return;
            }
        }
        root.activeItem = null;
        root.activeAction = null;
    }

    function resetSwipe() {
        main.x = 0;
        root.activeItem = null;
        root.activeAction = null;
        root.leftActionHighlighted = false;
    }

    Component.onCompleted: _syncVisibleActions()
    onRightSideActionsChanged: _syncVisibleActions()
    onLeftActionHighlightedChanged: {
        if (leftActionHighlighted && mouseArea.pressed && root.showActionHighlight) {
            clickEffect.start();
        }
    }

    // Observe action.visible/enabled changes on declared rightSideActions
    Item {
        visible: false
        Repeater {
            model: root.rightSideActions
            Item {
                property bool vis: modelData ? modelData.visible : false
                property bool ena: modelData ? modelData.enabled : false
                onVisChanged: root._syncVisibleActions()
                onEnaChanged: root._syncVisibleActions()
            }
        }
    }

    HapticsEffect {
        id: clickEffect
        attackIntensity: 0.0
        attackTime: 50
        intensity: 1.0
        duration: 10
        fadeTime: 50
        fadeIntensity: 0.0
    }

    Rectangle {
        id: leftActionView
        objectName: "swipeLeftActionView"
        anchors {
            top: parent.top
            bottom: parent.bottom
            bottomMargin: divider.visible ? divider.height : 0
            right: main.left
        }
        width: Math.max(root.leftActionWidth + root.actionThreshold, main.x)
        visible: root.leftActionEnabled
        color: root.leftActionHighlighted
            ? LomiriColors.red
            : Qt.rgba(LomiriColors.red.r, LomiriColors.red.g, LomiriColors.red.b, 0.65)

        Behavior on color {
            ColorAnimation { duration: 120 }
        }

        Icon {
            id: leftActionIcon
            anchors {
                centerIn: parent
                horizontalCenterOffset: root.actionThreshold / 2
            }
            name: root.leftSideAction && root._showActions ? root.leftSideAction.iconName : ""
            color: "white"
            height: root.leftActionHighlighted ? units.gu(3.3) : units.gu(2.8)
            width: height

            Behavior on height {
                LomiriNumberAnimation {
                    duration: LomiriAnimation.SnapDuration
                    easing.type: Easing.OutBack
                }
            }
        }

        Rectangle {
            id: leftUnderscore
            objectName: "leftActionHighlightBar"
            width: units.gu(4.2)
            height: units.gu(0.22)
            anchors {
                horizontalCenter: leftActionIcon.horizontalCenter
                bottom: parent.bottom
                bottomMargin: units.gu(1.4)
            }
            color: "white"
            visible: root.leftActionHighlighted && root.showActionHighlight
        }
    }

    Item {
        id: rightActionsView
        objectName: "swipeRightActionsView"
        anchors {
            top: main.top
            left: main.right
            bottom: main.bottom
        }
        visible: root._visibleRightSideActions.length > 0
        width: root._visibleRightSideActions.length > 0
            ? root._visibleRightSideActions.length * (root.actionWidth + root.actionSpacing) + root.actionThreshold + root.actionSpacing
            : 0

        Row {
            anchors {
                top: parent.top
                left: parent.left
                leftMargin: root.actionSpacing
                right: parent.right
                rightMargin: root.actionSpacing
                bottom: parent.bottom
            }
            spacing: root.actionSpacing

            Repeater {
                id: rightActionsRepeater
                model: root._showActions ? root._visibleRightSideActions : []

                Item {
                    id: actItem
                    property alias image: img

                    height: rightActionsView.height
                    width: root.actionWidth

                    Icon {
                        id: img
                        anchors.centerIn: parent
                        width: units.gu(2.8)
                        height: units.gu(2.8)
                        source: modelData.iconSource ? modelData.iconSource : ""
                        name: modelData.iconName ? modelData.iconName : ""
                        color: root.activeAction === modelData || !root.triggerActionOnMouseRelease
                            ? AppTheme.accent
                            : theme.palette.normal.backgroundSecondaryText
                    }

                    Rectangle {
                        id: underscore
                        width: actItem.width
                        height: units.gu(0.22)
                        anchors {
                            bottom: actItem.bottom
                            bottomMargin: units.gu(1.4)
                        }
                        color: AppTheme.accent
                        visible: root.activeAction === modelData && root.showActionHighlight
                        onVisibleChanged: {
                            if (visible) {
                                clickEffect.start();
                            }
                        }
                    }
                }
            }
        }
    }

    Item {
        id: main
        objectName: "swipeMainItem"
        anchors {
            top: parent.top
            bottom: parent.bottom
            bottomMargin: divider.visible ? divider.height : 0
        }
        width: parent.width

        onXChanged: {
            if (mouseArea.pressed && x < 0) {
                root.updateActiveAction();
            }
        }

        Rectangle {
            anchors.fill: parent
            color: root.highlighted ? root.highlightColor : root.color
        }

        Item {
            id: mainContents
            anchors.fill: parent
        }

        Behavior on x {
            enabled: !mouseArea.drag.active
            LomiriNumberAnimation {
                id: mainItemMoving
                easing.type: Easing.OutElastic
                duration: LomiriAnimation.SlowDuration
            }
        }
    }

    SequentialAnimation {
        id: triggerAction

        property var currentItem: root.activeItem ? root.activeItem.image : null

        running: false

        ParallelAnimation {
            LomiriNumberAnimation {
                target: triggerAction.currentItem
                property: "opacity"
                from: 1.0
                to: 0.0
                duration: LomiriAnimation.BriskDuration
                easing.type: Easing.InOutBack
            }
            LomiriNumberAnimation {
                target: triggerAction.currentItem
                properties: "width,height"
                from: units.gu(2.8)
                to: root.actionWidth
                duration: LomiriAnimation.BriskDuration
                easing.type: Easing.InOutBack
            }
        }

        PropertyAction {
            target: triggerAction.currentItem
            properties: "width,height"
            value: units.gu(2.8)
        }
        PropertyAction {
            target: triggerAction.currentItem
            property: "opacity"
            value: 1.0
        }

        ScriptAction {
            script: {
                if (root.activeAction) {
                    var actionToFire = root.activeAction;
                    root.activeAction = null;
                    root.activeItem = null;
                    actionToFire.trigger(root);
                }
            }
        }

        PauseAnimation {
            duration: 220
        }

        LomiriNumberAnimation {
            target: main
            property: "x"
            to: 0
            easing.type: Easing.OutElastic
            duration: LomiriAnimation.SlowDuration
        }
    }

    MouseArea {
        id: mouseArea
        objectName: "swipeMouseArea"

        readonly property bool isLocked: root.locked || !root.swipeEnabled
            || (!root.leftActionEnabled && root._visibleRightSideActions.length === 0)

        acceptedButtons: Qt.LeftButton | Qt.RightButton
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        z: -1

        drag {
            target: (mouseArea.isLocked || triggerAction.running) ? null : main
            axis: Drag.XAxis
            minimumX: rightActionsView.visible ? -root.width : 0
            maximumX: leftActionView.visible ? root.width : 0
            threshold: root.actionThreshold
        }

        onPressed: {
            root._syncVisibleActions();
        }

        onPositionChanged: {
            if (mouseArea.pressed) {
                root.updateActiveAction();
            }
        }

        onReleased: {
            if (root.triggerActionOnMouseRelease && root.swipeState === "RightToLeft" && root.activeAction) {
                clickEffect.start();
                triggerAction.start();
            } else if (root.triggerActionOnMouseRelease && root.swipeState === "LeftToRight" && root.leftActionHighlighted) {
                clickEffect.start();
                var leftAct = root.leftSideAction;
                root.resetSwipe();
                if (leftAct) {
                    leftAct.trigger(root);
                }
            } else {
                root.returnToBounds();
                root.activeAction = null;
                root.activeItem = null;
                root.leftActionHighlighted = false;
            }
        }

        onCanceled: {
            root.returnToBounds();
            root.activeAction = null;
            root.activeItem = null;
            root.leftActionHighlighted = false;
        }

        onClicked: {
            clickEffect.start();
            if (main.x === 0) {
                root.clicked(mouse);
            } else if (main.x > 0) {
                if (_containsPoint(leftActionView, Qt.point(mouse.x, mouse.y), 0) && root.leftActionEnabled) {
                    var leftAct = root.leftSideAction;
                    root.resetSwipe();
                    leftAct.trigger(root);
                    return;
                }
                root.resetSwipe();
            } else {
                var actionIndex = _getRightActionIndexAt(Qt.point(mouse.x, mouse.y));
                if (actionIndex !== -1) {
                    root.activeItem = rightActionsRepeater.itemAt(actionIndex);
                    root.activeAction = root._visibleRightSideActions[actionIndex];
                    triggerAction.start();
                    return;
                }
                root.resetSwipe();
            }
        }

        onDoubleClicked: {
            clickEffect.start();
            if (main.x === 0) {
                root.doubleClicked(mouse);
            }
        }

        onPressAndHold: {
            if (main.x === 0) {
                root.pressAndHold(mouse);
            }
        }
    }

    ListItem.ThinDivider {
        id: divider
        visible: root.showDivider
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
        }
    }
}
