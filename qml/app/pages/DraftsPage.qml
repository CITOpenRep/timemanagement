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
import Lomiri.Components 1.3
import QtQuick.Layouts 1.3
import "../../components"
import "../../../models/draft_manager.js" as DraftManager
import "../navigation/NavigationRoutes.js" as NavigationRoutes

Page {
    id: draftsPage
    title: i18n.dtr("ubtms", "Unsaved Drafts")

    readonly property bool isMultiColumn: typeof apLayout !== "undefined" && apLayout ? (apLayout.columns > 1) : false
    readonly property bool isDark: typeof theme !== "undefined" && theme && theme.name === "Ubuntu.Components.Themes.SuruDark"

    ListModel {
        id: draftsModel
    }

    function iconForDraftType(draftType) {
        if (draftType === "timesheet") return "alarm-clock";
        if (draftType === "task") return "view-list-symbolic";
        if (draftType === "project") return "folder-symbolic";
        if (draftType === "activity") return "calendar";
        if (draftType === "project_update") return "history";
        return "edit";
    }

    function targetUrlForDraftType(draftType) {
        if (draftType === "timesheet") return NavigationRoutes.pageUrlForNavType("Timesheet");
        if (draftType === "task") return NavigationRoutes.pageUrlForNavType("Task");
        if (draftType === "project") return NavigationRoutes.pageUrlForNavType("Project");
        if (draftType === "activity") return NavigationRoutes.pageUrlForNavType("Activity");
        if (draftType === "project_update") return NavigationRoutes.pageUrlForNavType("ProjectUpdate");
        return "";
    }

    function refreshDrafts() {
        draftsModel.clear();
        var summary = DraftManager.getDraftsSummary(-1);
        var items = summary.detailedList || [];
        for (var i = 0; i < items.length; i++) {
            var item = items[i];
            draftsModel.append({
                "draftId": item.id,
                "draftType": item.type,
                "typeLabel": item.label,
                "title": item.title,
                "recordId": item.recordId !== null && item.recordId !== undefined ? Number(item.recordId) : 0,
                "accountId": item.accountId !== undefined && item.accountId !== null ? Number(item.accountId) : 0,
                "accountName": item.accountName || "Local Account",
                "isNewRecord": Boolean(item.isNewRecord),
                "recordInfo": item.recordInfo || "New",
                "changesSummary": item.changesSummary || "",
                "updatedAt": item.updatedAt || ""
            });
        }
        if (typeof rootApp !== "undefined" && rootApp && typeof rootApp.unsavedDraftCount !== "undefined") {
            rootApp.unsavedDraftCount = items.length;
        }
    }

    function openDraftForm(item) {
        var relUrl = targetUrlForDraftType(item.draftType);
        if (!relUrl || typeof apLayout === "undefined" || !apLayout) {
            return;
        }
        var params = {
            "recordid": item.isNewRecord ? 0 : item.recordId,
            "isReadOnly": false
        };
        if (item.draftType !== "timesheet") {
            params.accountid = item.accountId;
        }
        apLayout.addPageToNextColumn(draftsPage, Qt.resolvedUrl("../../" + relUrl), params);
    }

    function discardDraft(draftId) {
        DraftManager.deleteDraft(draftId);
        refreshDrafts();
        if (typeof mainView !== "undefined" && mainView && typeof mainView.draftsChanged === "function") {
            mainView.draftsChanged();
        }
    }

    function clearAllDrafts() {
        DraftManager.clearAllDrafts();
        refreshDrafts();
        if (typeof mainView !== "undefined" && mainView && typeof mainView.draftsChanged === "function") {
            mainView.draftsChanged();
        }
    }

    header: PageHeader {
        id: pageHeader
        title: draftsPage.title
        StyleHints {
            foregroundColor: "white"
            backgroundColor: LomiriColors.orange
            dividerColor: LomiriColors.slate
        }

        leadingActionBar.actions: [
            Action {
                iconName: "navigation-menu"
                text: i18n.dtr("ubtms", "Menu")
                visible: !draftsPage.isMultiColumn
                onTriggered: {
                    if (typeof apLayout !== "undefined" && apLayout && typeof apLayout.openGlobalDrawer === "function") {
                        apLayout.openGlobalDrawer();
                    }
                }
            }
        ]

        trailingActionBar.actions: [
            Action {
                objectName: "clearAllDraftsAction"
                iconName: "delete"
                text: i18n.dtr("ubtms", "Clear All")
                visible: draftsModel.count > 0
                onTriggered: draftsPage.clearAllDrafts()
            },
            Action {
                iconName: "reload"
                text: i18n.dtr("ubtms", "Refresh")
                onTriggered: draftsPage.refreshDrafts()
            }
        ]
    }

    Connections {
        target: typeof mainView !== "undefined" ? mainView : null
        onDraftsChanged: draftsPage.refreshDrafts()
    }

    Component.onCompleted: refreshDrafts()
    onVisibleChanged: {
        if (visible) {
            refreshDrafts();
        }
    }

    ListView {
        id: draftsListView
        anchors.top: pageHeader.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        clip: true
        model: draftsModel

        delegate: ListItem {
            id: draftRow
            height: draftLayout.height + units.dp(1)
            divider.visible: true
            highlightColor: Qt.rgba(LomiriColors.orange.r, LomiriColors.orange.g, LomiriColors.orange.b, 0.14)

            leadingActions: ListItemActions {
                actions: [
                    Action {
                        iconName: "delete"
                        text: i18n.dtr("ubtms", "Discard")
                        onTriggered: draftsPage.discardDraft(model.draftId)
                    }
                ]
            }

            ListItemLayout {
                id: draftLayout
                anchors.left: parent.left
                anchors.right: parent.right
                padding.top: units.gu(1.2)
                padding.bottom: units.gu(1.2)

                title.text: model.title
                title.font.weight: Font.DemiBold
                title.maximumLineCount: 1
                title.elide: Text.ElideRight

                subtitle.text: model.typeLabel + " \u00b7 " + model.recordInfo + " \u00b7 " + model.accountName
                subtitle.maximumLineCount: 1
                subtitle.elide: Text.ElideRight

                summary.text: model.changesSummary + (model.updatedAt ? (" \u00b7 " + model.updatedAt) : "")
                summary.maximumLineCount: 1
                summary.elide: Text.ElideRight

                Icon {
                    SlotsLayout.position: SlotsLayout.Leading
                    width: units.gu(2.4)
                    height: units.gu(2.4)
                    name: draftsPage.iconForDraftType(model.draftType)
                    color: LomiriColors.orange
                }

                Item {
                    SlotsLayout.position: SlotsLayout.Trailing
                    width: trailingRow.implicitWidth
                    height: trailingRow.implicitHeight

                    RowLayout {
                        id: trailingRow
                        spacing: units.gu(0.6)

                        Item {
                            width: units.gu(3.2)
                            height: units.gu(3.2)
                            Layout.alignment: Qt.AlignVCenter

                            Icon {
                                anchors.centerIn: parent
                                width: units.gu(1.8)
                                height: units.gu(1.8)
                                name: "delete"
                                color: theme.palette.normal.backgroundSecondaryText
                            }

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -units.gu(0.6)
                                cursorShape: Qt.PointingHandCursor
                                onClicked: draftsPage.discardDraft(model.draftId)
                            }
                        }

                        Icon {
                            width: units.gu(1.8)
                            height: units.gu(1.8)
                            name: "go-next"
                            color: theme.palette.normal.backgroundSecondaryText
                            Layout.alignment: Qt.AlignVCenter
                        }
                    }
                }
            }

            onClicked: draftsPage.openDraftForm(model)
        }
    }

    EmptyState {
        anchors.centerIn: draftsListView
        visible: draftsModel.count === 0
        iconName: "edit"
        title: i18n.dtr("ubtms", "No unsaved drafts")
        subtitle: i18n.dtr("ubtms", "Unsaved edits will appear here so you can restore or discard them anytime.")
    }
}
