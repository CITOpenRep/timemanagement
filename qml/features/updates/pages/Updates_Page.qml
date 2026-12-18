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
import QtQuick.Controls 2.2
import Lomiri.Components 1.3
import QtQuick.Window 2.2
import Ubuntu.Components 1.3 as Ubuntu
import QtQuick.LocalStorage 2.7
import "../../../../models/project.js" as Project
import "../../../../models/accounts.js" as Account
import "../../../../models/global.js" as Global
import "../../../components"
import "../../../../models/timer_service.js" as TimerService

Page {
    property bool isMultiColumn: typeof apLayout !== "undefined" ? apLayout.columns > 1 : false
    id: updates
    title: i18n.dtr("ubtms", "Project Updates")

    // Properties for filtering by project
    property bool filterByProject: false
    property var projectOdooRecordId: ""
    property var projectRecordId: projectOdooRecordId
    property int projectAccountId: accountPicker.selectedAccountId
    property string projectName: ""

    readonly property var effectiveProjectId: (projectRecordId !== undefined && projectRecordId !== "" && projectRecordId !== null)
                                              ? projectRecordId
                                              : projectOdooRecordId

    // Use numeric -1 as default (All accounts). Do NOT initialize from default account (that's for creation only).
    property int selectedAccountId: accountPicker.selectedAccountId
    
    // Search and filter properties
    property string currentSearchQuery: ""
    property string currentStatusFilter: "all"

    // Loading state property
    property bool isLoading: false

    header: PageHeader {
        id: updatesheader
        title: filterByProject ? "Updates - " + projectName : updates.title
        contents: HeaderTitleWithSync {
            title: updatesheader.title
        }
        StyleHints {
            foregroundColor: AppTheme.headerFg
            backgroundColor: AppTheme.headerBg
            dividerColor: AppTheme.headerDivider
        }

        leadingActionBar.actions: [
            Action {
                id: backAction
                iconName: "back"
                text: i18n.dtr("ubtms", "Back")
                visible: filterByProject
                onTriggered: {
                    if (typeof apLayout !== "undefined" && apLayout && apLayout.removePages) {
                        apLayout.removePages(updates);
                    } else if (typeof pageStack !== "undefined" && pageStack && pageStack.pop) {
                        pageStack.pop();
                    }
                }
            },
            Action {
                id: drawerAction
                iconName: "navigation-menu"
                text: i18n.dtr("ubtms", "Menu")
                visible: !filterByProject && !isMultiColumn
                onTriggered: {
                    apLayout.openGlobalDrawer()
                }
            }
        ]

        trailingActionBar.delegate: Component {
            HeaderActionButton {
                action: modelData
            }
        }
        trailingActionBar.actions: [
            Action {
                property bool isActive: updatesListHeader.showSearchBox || currentSearchQuery !== ""
                iconName: "search"
                text: i18n.dtr("ubtms", "Search")
                onTriggered: {
                    updatesListHeader.toggleSearchVisibility();
                }
            },
            Action {
                iconName: "add"
                text: i18n.dtr("ubtms", "New")
                onTriggered: {
                    if (filterByProject && effectiveProjectId && projectAccountId >= 0) {
                        // Direct creation when viewing updates for a specific project
                        var newUpdate = {
                            account_id: projectAccountId,
                            project_id: effectiveProjectId,
                            name: "",
                            description: "",
                            project_status: "on_track",
                            progress: 0,
                            user_id: Account.getCurrentUserOdooId(projectAccountId)
                        };
                        
                        apLayout.addPageToNextColumn(updates, Qt.resolvedUrl("Updates.qml"), {
                            "recordid": 0,
                            "accountid": projectAccountId,
                            "currentUpdate": newUpdate,
                            "isReadOnly": false
                        });
                    } else {
                        // Navigate to Updates.qml with no pre-selected project
                        // The form will show WorkItemSelector to choose Account and Project
                        // Use selected account from filter, or default account
                        var defaultAcctId = Account.getDefaultAccountId();
                        var accountToUse = selectedAccountId >= 0 ? selectedAccountId : (defaultAcctId >= 0 ? defaultAcctId : 0);
                        
                        var emptyUpdate = {
                            account_id: accountToUse,
                            project_id: -1,
                            name: "",
                            description: "",
                            project_status: "on_track",
                            progress: 0,
                            user_id: -1
                        };
                        
                        apLayout.addPageToNextColumn(updates, Qt.resolvedUrl("Updates.qml"), {
                            "recordid": 0,
                            "accountid": accountToUse,
                            "currentUpdate": emptyUpdate,
                            "isReadOnly": false
                        });
                    }
                }
            }
        ]
    }

    // React to global account changes (numeric normalization)
    Connections {
        target: typeof accountPicker !== "undefined" ? accountPicker : null

        onAccepted: function (id, name) {
            if (!filterByProject) {
                selectedAccountId = id;
                fetchupdates();
            }
        }

        onSelectedAccountIdChanged: {
            if (!filterByProject && typeof accountPicker !== "undefined" && accountPicker) {
                var activeId = accountPicker.selectedAccountId;
                if (selectedAccountId !== activeId) {
                    selectedAccountId = activeId;
                    fetchupdates();
                }
            }
        }
    }

    function normalizeAccountId(accountId) {
        if (typeof accountId === "undefined" || accountId === null) {
            return -1;
        }
        var maybe = Number(accountId);
        return isNaN(maybe) ? -1 : maybe;
    }

    Connections {
        target: typeof mainView !== "undefined" ? mainView : null

        onAccountDataRefreshRequested: function (accountId) {
            if (!updates.visible) {
                return;
            }
            var acctNum = normalizeAccountId(accountId);
            var effectiveAccountId = (filterByProject && projectAccountId >= 0) ? projectAccountId : selectedAccountId;
            if (acctNum === -1 || effectiveAccountId === -1 || acctNum === effectiveAccountId) {
                fetchupdates();
            }
        }

        onGlobalAccountChanged: function (accountId, accountName) {
            if (filterByProject) {
                return;
            }
            var acctNum = normalizeAccountId(accountId);
            var accountChanged = (selectedAccountId !== acctNum);
            selectedAccountId = acctNum;
            if (updates.visible && accountChanged) {
                fetchupdates();
            }
        }
    }

 

    NotificationPopup {
        id: notifPopup
        width: units.gu(80)
        height: units.gu(80)
    }

    ListModel {
        id: updatesModel
    }
    
    // Timer for deferred loading - gives UI time to render loading indicator
    Timer {
        id: loadingTimer
        interval: 50  // 50ms delay to ensure UI renders
        repeat: false
        onTriggered: _doLoadUpdates()
    }

    function fetchupdates() {
        isLoading = true;
        updatesModel.clear();
        // Use Timer to defer the actual data loading,
        // giving QML time to render the loading indicator first
        loadingTimer.start();
    }

    function _doLoadUpdates() {
        var updates_list = [];
        var filterAccountId = (filterByProject && projectAccountId >= 0) ? projectAccountId : selectedAccountId;

        try {
            if (filterByProject && effectiveProjectId && filterAccountId >= 0) {
                updates_list = Project.getProjectUpdatesByProject(effectiveProjectId, filterAccountId);
            } else {
                updates_list = Project.getAllProjectUpdates(filterAccountId);
            }
        } catch (e) {
            console.error("Error fetching updates:", e);
            updates_list = [];
        }

        var statusFilter = currentStatusFilter || "all";
        var searchQuery = (currentSearchQuery || "").toLowerCase().trim();

        for (var index = 0; index < updates_list.length; index++) {
            var u = updates_list[index] || {};

            if (statusFilter !== "all" && u.project_status !== statusFilter) {
                continue;
            }

            if (searchQuery !== "") {
                var nameText = (u.name || "").toLowerCase();
                var descText = (u.description || "").toLowerCase();
                var statusText = (u.project_status || "").toLowerCase();
                var projectNameText = (Project.getProjectName(u.project_id, u.account_id) || "").toLowerCase();

                if (nameText.indexOf(searchQuery) === -1
                        && descText.indexOf(searchQuery) === -1
                        && statusText.indexOf(searchQuery) === -1
                        && projectNameText.indexOf(searchQuery) === -1) {
                    continue;
                }
            }

            updatesModel.append({
                'name': u.name,
                'id': u.id,
                'date': u.date,
                'account_id': u.account_id,
                'status': u.project_status,
                'progress': u.progress,
                'description': u.description,
                'project_id': u.project_id,
                'user': u.user_id,
                'hasDraft': u.has_draft,
                'sync_status': u.status || ""
            });
        }

        isLoading = false;
    }
    
    // ListHeader for search and status filtering
    ListHeader {
        id: updatesListHeader
        anchors.top: updatesheader.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        
        showSearchBox: false
        currentFilter: updates.currentStatusFilter
        
        // Status filter labels
        label1: i18n.dtr("ubtms", "All")
        label2: i18n.dtr("ubtms", "On Track")
        label3: i18n.dtr("ubtms", "At Risk")
        label4: i18n.dtr("ubtms", "Off Track")
        label5: i18n.dtr("ubtms", "On Hold")
        label6: ""
        label7: ""
        
        // Status filter keys (matching project_status values)
        filter1: "all"
        filter2: "on_track"
        filter3: "at_risk"
        filter4: "off_track"
        filter5: "on_hold"
        filter6: ""
        filter7: ""
        
        onFilterSelected: {
            updates.currentStatusFilter = filterKey;
            var activeSearch = (updatesListHeader.searchText !== undefined && updatesListHeader.searchText !== null)
                ? updatesListHeader.searchText
                : (updates.currentSearchQuery || "");
            updates.currentSearchQuery = activeSearch;
            fetchupdates();
        }
        
        onCustomSearch: {
            updates.currentSearchQuery = query;
            fetchupdates();
        }
    }

    ListView {
        id: timesheetlist
        anchors.top: updatesListHeader.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: units.gu(1)
        model: updatesModel
        clip: true

        delegate: UpdatesDetailsCard {
            width: parent.width
            name: model.name
            account_id: model.account_id
            project_id: model.project_id
            user: model.user
            status: model.status
            description: model.description
            date: model.date
            progress: model.progress
            recordId: model.id
            hasDraft: model.hasDraft
            syncStatus: model.sync_status || ""

            onEditRequested: function(accountId, recordId) {
                apLayout.addPageToNextColumn(updates, Qt.resolvedUrl("Updates.qml"), {
                    "recordid": recordId,
                    "accountid": accountId,
                    "isReadOnly": false
                });
            }

            onViewRequested: function(accountId, recordId) {
                apLayout.addPageToNextColumn(updates, Qt.resolvedUrl("Updates.qml"), {
                    "recordid": recordId,
                    "accountid": accountId,
                    "isReadOnly": true
                });
            }

            onShowDescription: {
                Global.description_temporary_holder = description;
                Global.description_context = "update_description";
                apLayout.addPageToNextColumn(updates, Qt.resolvedUrl("../../../components/richtext/ReadMorePage.qml"), {
                    "isReadOnly": true
                });
            }

            onDeleteRequested: {
                var deletedUpdateId = model.id;
                var deletedAccountId = model.account_id;
                var result = Project.markProjectUpdateAsDeleted(deletedUpdateId);
                if (!result.success) {
                    notifPopup.open("Error", result.message, "error");
                } else {
                    if (deletedAccountId > 0 && typeof mainView !== "undefined" && mainView && typeof mainView.triggerDebouncedSync === "function") {
                        mainView.triggerDebouncedSync(deletedAccountId, "project.update", deletedUpdateId);
                    }
                    notifPopup.open("Deleted", result.message, "success");
                    fetchupdates();
                }
            }
        }

        EmptyState {
            anchors.centerIn: parent
            visible: updatesModel.count === 0 && !isLoading
            iconName: "note"
            title: i18n.dtr("ubtms", "No updates yet")
            subtitle: i18n.dtr("ubtms", "Project updates and status notes will appear here.")
        }
    }

    onVisibleChanged: {
        if (visible) {
            if (!filterByProject && typeof accountPicker !== "undefined" && accountPicker) {
                selectedAccountId = accountPicker.selectedAccountId;
            }
            fetchupdates();
        }
    }

    Component.onCompleted: {
        // Defer updates query until onVisibleChanged.
    }

    // Loading indicator overlay
    LoadingIndicator {
        anchors.fill: parent
        overlayMode: false
        visible: isLoading
        message: i18n.dtr("ubtms", "Loading updates...")
    }
}
