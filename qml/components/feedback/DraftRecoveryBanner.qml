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

import QtQuick 2.7
import QtQuick.Layouts 1.3
import Lomiri.Components 1.3

/**
 * DraftRecoveryBanner - Inline non-destructive prompt to restore or discard a form draft.
 */
Item {
    id: root

    property var draftHandler: null
    readonly property bool active: Boolean(draftHandler && draftHandler.pendingDraftAvailable && draftHandler.enabled)
    readonly property bool isDark: typeof theme !== "undefined" && theme && theme.name === "Ubuntu.Components.Themes.SuruDark"
    readonly property bool serverChanged: Boolean(draftHandler && draftHandler.pendingDraftServerChanged)
    readonly property int changedCount: (draftHandler && draftHandler.pendingDraftChangedFields) ? draftHandler.pendingDraftChangedFields.length : 0

    visible: active
    width: parent ? parent.width : units.gu(40)
    implicitHeight: active ? (contentLayout.implicitHeight + units.gu(2.2)) : 0
    height: implicitHeight

    Rectangle {
        anchors.fill: parent
        color: root.isDark
            ? (root.serverChanged ? "#2D2118" : "#1F2329")
            : (root.serverChanged ? "#FFF4EB" : "#F3F6FA")
    }

    Rectangle {
        width: units.dp(3.5)
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        color: root.serverChanged ? LomiriColors.orange : LomiriColors.blue
    }

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: units.dp(1)
        color: theme.palette.normal.base
    }

    RowLayout {
        id: contentLayout
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: units.gu(2.0)
        anchors.rightMargin: units.gu(1.5)
        spacing: units.gu(1.0)

        ColumnLayout {
            Layout.fillWidth: true
            spacing: units.gu(0.25)

            Label {
                Layout.fillWidth: true
                text: {
                    if (root.serverChanged) {
                        return i18n.dtr("ubtms", "Updated on server since draft saved");
                    }
                    return i18n.dtr("ubtms", "Unsaved draft available");
                }
                textSize: Label.Small
                font.weight: Font.DemiBold
                color: root.serverChanged ? LomiriColors.orange : theme.palette.normal.backgroundText
                elide: Text.ElideRight
            }

            Label {
                Layout.fillWidth: true
                text: {
                    var fieldsText = (root.draftHandler && root.draftHandler.pendingDraftChangedFields && root.draftHandler.pendingDraftChangedFields.length > 0)
                        ? root.draftHandler.pendingDraftChangedFields.join(", ")
                        : "";
                    var updated = (root.draftHandler && root.draftHandler.pendingDraftUpdatedAt)
                        ? root.draftHandler.pendingDraftUpdatedAt
                        : "";
                    if (fieldsText && updated) {
                        return fieldsText + " · " + updated;
                    }
                    return fieldsText || updated || i18n.dtr("ubtms", "Tap Restore to apply draft changes.");
                }
                textSize: Label.XSmall
                color: theme.palette.normal.backgroundSecondaryText
                elide: Text.ElideRight
                maximumLineCount: 2
                wrapMode: Text.Wrap
            }
        }

        Button {
            objectName: "draftRestoreButton"
            text: i18n.dtr("ubtms", "Restore")
            color: LomiriColors.orange
            Layout.preferredHeight: units.gu(3.6)
            onClicked: {
                if (root.draftHandler && typeof root.draftHandler.acceptPendingDraft === "function") {
                    root.draftHandler.acceptPendingDraft();
                }
            }
        }

        Button {
            objectName: "draftDiscardButton"
            text: i18n.dtr("ubtms", "Discard")
            color: theme.palette.normal.base
            Layout.preferredHeight: units.gu(3.6)
            onClicked: {
                if (root.draftHandler && typeof root.draftHandler.discardPendingDraft === "function") {
                    root.draftHandler.discardPendingDraft();
                }
            }
        }
    }
}
