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

import QtQuick 2.9
import QtQuick.Controls 2.2
import Lomiri.Components 1.3
import QtQuick.Window 2.2
import QtQml.Models 2.3
import "../../../../models/timesheet.js" as Model
import "../../../../models/timesheet.js" as Timesheet
import "../../../../models/project.js" as Project
import "../../../../models/task.js" as Task
import "../../../../models/utils.js" as Utils
import "../../../../models/accounts.js" as Account
import "../../../../models/global.js" as Global
import "../../../components"
import "../components"

Page {
    property bool isMultiColumn: typeof apLayout !== "undefined" ? apLayout.columns > 1 : false
    property bool _assigneesLoaded: false
    id: task
    title: i18n.dtr("ubtms", "All Tasks")

    header: PageHeader {
        id: taskheader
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
                        apLayout.removePages(task);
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
        title: {
            var titleParts = ["Tasks"];
            if (filterByProject && projectName) {
                titleParts.push(projectName);
            }
            return titleParts.join(" - ");
        }
        contents: HeaderTitleWithSync {
            title: taskheader.title
        }

        trailingActionBar.numberOfSlots: 4
        trailingActionBar.delegate: Component {
            HeaderActionButton {
                action: modelData
            }
        }

        trailingActionBar.actions: [
            Action {
                iconName: "add"
                text: "New"
                onTriggered: {
                    var initialData = {
                        "recordid": 0,
                        "isReadOnly": false
                    };
                    if (!tasklist.flatViewMode && tasklist.currentParentId > 0) {
                        initialData["selectedparentId"] = tasklist.currentParentId;
                        if (tasklist.currentAccountId !== undefined && tasklist.currentAccountId !== null) {
                            initialData["selectedparentAccountId"] = tasklist.currentAccountId;
                        }
                    }
                    apLayout.addPageToNextColumn(task, Qt.resolvedUrl("Tasks.qml"), initialData);
                }
            },
             Action {
                property bool isActive: tasklist.flatViewMode
                iconName: tasklist.flatViewMode ? "view-list-symbolic" : "view-grid-symbolic"
                text: tasklist.flatViewMode ? i18n.dtr("ubtms", "Tree View") : i18n.dtr("ubtms", "Flat View")
                onTriggered: {
                    tasklist.toggleFlatView();
                }
            },
            Action {
                property bool isActive: taskListHeader.showSearchBox || currentSearchQuery !== ""
                iconName: "search"
                text: "Search"
                onTriggered: {
                    taskListHeader.toggleSearchVisibility();
                }
            },
            Action {
                property bool isActive: filterByAssignees && selectedAssigneeIds && selectedAssigneeIds.length > 0
                property int badgeCount: isActive ? selectedAssigneeIds.length : 0
                iconName: (filterByAssignees && selectedAssigneeIds && selectedAssigneeIds.length > 0) ? "contact-group" : "filters"
                text: "Filter by Assignees"
                onTriggered: {
                    assigneeFilterMenu.expanded = !assigneeFilterMenu.expanded;
                }
            }
          

        ]
    }

    // Add properties to track filter and search state
    property string currentFilter: "today"
    property string currentSearchQuery: ""

    // Properties for project filtering
    property bool filterByProject: false
    property int projectOdooRecordId: -1
    property int projectAccountId: -1
    property string projectName: ""

    // Properties for assignee filtering
    property bool filterByAssignees: false
    property var selectedAssigneeIds: []
    property var availableAssignees: []

    // SEPARATED CONCERNS:
    // selectedAccountId - ONLY for filtering/viewing data (from account selector)
    // defaultAccountId - ONLY for creating new records (from default account setting)
    // Use variant so we can hold number or string temporarily, but we will always set numeric values
    property variant selectedAccountId: -1 // initialize with numeric -1 (All accounts)
    property variant defaultAccountId: Account.getDefaultAccountId() // For creating records (DO NOT use for filtering)

    // Function to load available assignees for the current account
    function loadAssignees() {
        try {
            var currentAccountId = tasklist.selectedAccountId;
            if (typeof currentAccountId === "undefined" || currentAccountId === null)
                currentAccountId = -1;

            // When filtering by project, use the project's account for assignee loading
            if (filterByProject && projectAccountId >= 0) {
                // Use the project's account to load assignees
                var rawAssignees = Account.getUsers(projectAccountId);

                // Filter and format assignees like MultiAssigneeSelector does
                var filteredAssignees = [];
                for (var i = 0; i < rawAssignees.length; i++) {
                    var assignee = rawAssignees[i];
                    var id = (projectAccountId === 0) ? assignee.id : assignee.odoo_record_id;
                    if (id > 0) {
                        // Skip invalid/placeholder entries
                        filteredAssignees.push({
                            id: id,
                            odoo_record_id: id,
                            name: assignee.name,
                            email: assignee.email || "",
                            account_name: assignee.account_name || "",
                            account_id: projectAccountId
                        });
                    }
                }

                availableAssignees = filteredAssignees;
                assigneeFilterMenu.showAccountName = false;
                assigneeFilterMenu.assigneeModel = availableAssignees;
            } else if (currentAccountId >= 0) {
                // Use the same method as MultiAssigneeSelector for specific account
                var rawAssignees = Account.getUsers(currentAccountId);

                // Filter and format assignees like MultiAssigneeSelector does
                var filteredAssignees = [];
                for (var i = 0; i < rawAssignees.length; i++) {
                    var assignee = rawAssignees[i];
                    var id = (currentAccountId === 0) ? assignee.id : assignee.odoo_record_id;
                    if (id > 0) {
                        // Skip invalid/placeholder entries
                        filteredAssignees.push({
                            id: id,
                            odoo_record_id: id,
                            name: assignee.name,
                            email: assignee.email || "",
                            account_name: assignee.account_name || "",
                            account_id: currentAccountId
                        });
                    }
                }

                availableAssignees = filteredAssignees;
                assigneeFilterMenu.showAccountName = false;
                assigneeFilterMenu.assigneeModel = availableAssignees;
            } else {
                // For "All Accounts" (-1), load assignees from all accounts that have tasks

                availableAssignees = Task.getAllTaskAssignees(-1); // -1 means all accounts
                assigneeFilterMenu.showAccountName = true;
                assigneeFilterMenu.assigneeModel = availableAssignees;
            }
        } catch (e) {
            console.error("Error loading assignees:", e);
            availableAssignees = [];
            assigneeFilterMenu.assigneeModel = [];
        }
    }

    // Function to restore assignee filter state from global storage
    function restoreAssigneeFilterState() {
        var globalFilter = Global.getAssigneeFilter();

        if (globalFilter.enabled && globalFilter.assigneeIds.length > 0) {
            task.filterByAssignees = true;
            task.selectedAssigneeIds = globalFilter.assigneeIds;
            tasklist.filterByAssignees = true;
            tasklist.selectedAssigneeIds = globalFilter.assigneeIds;
        } else if (!globalFilter.enabled) {
            task.filterByAssignees = false;
            task.selectedAssigneeIds = [];
            tasklist.filterByAssignees = false;
            tasklist.selectedAssigneeIds = [];
        }
    }

    // Function to apply default assignee filter (current logged-in user)
    function applyDefaultAssigneeFilter() {
        try {
            var currentAccountId = tasklist.selectedAccountId;
            if (typeof currentAccountId === "undefined" || currentAccountId === null)
                currentAccountId = -1;

            var userIds = Account.getCurrentUserAssigneeIds(currentAccountId);

            if (userIds && userIds.length > 0) {
                task.filterByAssignees = true;
                task.selectedAssigneeIds = userIds;
                tasklist.filterByAssignees = true;
                tasklist.selectedAssigneeIds = userIds;
                assigneeFilterMenu.selectedAssigneeIds = userIds;

                // Save to global state for persistence
                Global.setAssigneeFilter(true, userIds);
            } else {
                task.filterByAssignees = false;
                task.selectedAssigneeIds = [];
                tasklist.filterByAssignees = false;
                tasklist.selectedAssigneeIds = [];
                assigneeFilterMenu.selectedAssigneeIds = [];
            }
        } catch (e) {
            console.error("applyDefaultAssigneeFilter failed:", e);
        }
    }

    // Add the ListHeader component
    ListHeader {
        id: taskListHeader
        anchors.top: taskheader.bottom
        anchors.left: parent.left
        anchors.right: parent.right

        label1: i18n.dtr("ubtms", "Today")
        label2: i18n.dtr("ubtms", "This Week")
        label3: i18n.dtr("ubtms", "This Month")
        label4: i18n.dtr("ubtms", "Later")
        label5: i18n.dtr("ubtms", "Done")
        label6: i18n.dtr("ubtms", "All")
        label7: ""

        filter1: "today"
        filter2: "this_week"
        filter3: "this_month"
        filter4: "later"
        filter5: "done"
        filter6: "all"
        filter7: ""

        showSearchBox: false
        currentFilter: task.currentFilter

        onFilterSelected: {
            task.currentFilter = filterKey;

            // Restore assignee filter state from global storage
            restoreAssigneeFilterState();

            // Ensure TaskList properties are synchronized after restoration
            tasklist.filterByAssignees = task.filterByAssignees;
            tasklist.selectedAssigneeIds = task.selectedAssigneeIds;

            var activeSearch = (taskListHeader.searchText !== undefined && taskListHeader.searchText !== null)
                ? taskListHeader.searchText
                : (task.currentSearchQuery || "");
            task.currentSearchQuery = activeSearch;
            tasklist.currentSearchQuery = activeSearch;

            // Apply the appropriate filter with assignee filtering
            if (filterByProject) {
                tasklist.applyProjectAndTimeFilter(projectOdooRecordId, projectAccountId, filterKey);
            } else {
                tasklist.applyFilter(filterKey);
            }
        }

        onCustomSearch: {
            task.currentSearchQuery = query;

            // Restore assignee filter state from global storage
            restoreAssigneeFilterState();

            // Ensure TaskList properties are synchronized after restoration
            tasklist.filterByAssignees = task.filterByAssignees;
            tasklist.selectedAssigneeIds = task.selectedAssigneeIds;

            //console.log("   Final TaskList state for search - filterByAssignees:", tasklist.filterByAssignees, "selectedAssigneeIds:", JSON.stringify(tasklist.selectedAssigneeIds));

            // Apply search with assignee filtering
            if (filterByProject) {
                //console.log("   Applying project and search filter:", query);
                tasklist.applyProjectAndSearchFilter(projectOdooRecordId, projectAccountId, query);
            } else {
                tasklist.applySearch(query);
            }
        }
    }

    LomiriShape {
        anchors.top: taskListHeader.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: units.gu(1)
        clip: true

        TaskList {
            id: tasklist
            anchors.fill: parent
            clip: true
            autoLoadOnCompleted: false

            // Pass project filtering parameters
            filterByProject: task.filterByProject
            projectOdooRecordId: task.projectOdooRecordId
            projectAccountId: task.projectAccountId

            // NOTE: selectedAccountId is no longer initialized to default account.
            // It will be set on Component.onCompleted by probing accountFilter,
            // and when the user changes the account in the account selector.
            filterByAccount: true
            // Child component likely expects an int. Initialize to numeric -1.
            selectedAccountId: -1

            onTaskEditRequested: {
                apLayout.addPageToNextColumn(task, Qt.resolvedUrl("Tasks.qml"), {
                    "recordid": recordId,
                    "isReadOnly": false
                });
            }
            onTaskSelected: {
                apLayout.addPageToNextColumn(task, Qt.resolvedUrl("Tasks.qml"), {
                    "recordid": recordId,
                    "isReadOnly": true
                });
            }
            onTaskTimesheetRequested: {
                let result = Timesheet.createTimesheetFromTask(localId);
                if (result.success) {
                    apLayout.addPageToNextColumn(task, Qt.resolvedUrl("../../timesheets/pages/Timesheet.qml"), {
                        "recordid": result.id,
                        "isReadOnly": false
                    });
                } else {
                    notifPopup.open("Error", "Unable to create timesheet", "error");
                }
            }
            onTaskDeleteRequested: {
                var check = Task.checkTaskHasChildren(recordId);
                if (check.hasChildren) {
                    notifPopup.open("Blocked", "This task has child tasks. Please delete them first.", "warning");
                } else {
                    var taskBeforeDelete = Task.getTaskDetails(recordId);
                    var result = Task.markTaskAsDeleted(recordId);
                    if (!result.success) {
                        notifPopup.open("Error", result.message, "error");
                    } else {
                        if (taskBeforeDelete && taskBeforeDelete.account_id > 0 && typeof mainView !== "undefined" && mainView && typeof mainView.triggerDebouncedSync === "function") {
                            mainView.triggerDebouncedSync(taskBeforeDelete.account_id, "project.task", recordId);
                        }
                        notifPopup.open("Deleted", result.message, "success");
                        pageStack.removePages(task);
                        apLayout.addPageToCurrentColumn(task, Qt.resolvedUrl("Task_Page.qml"));
                    }
                }
            }
        }

        EmptyState {
            id: labelNoTask
            anchors.centerIn: parent
            visible: tasklist.currentParentId === -1 && tasklist.itemCount === 0 && !tasklist.isLoading
            iconName: "scope-manager"
            title: i18n.dtr("ubtms", "No tasks found")
            subtitle: currentSearchQuery !== ""
                ? i18n.dtr("ubtms", "Try a different search or filter.")
                : i18n.dtr("ubtms", "Create a new task or adjust your filters.")
            actionText: currentSearchQuery !== ""
                ? i18n.dtr("ubtms", "Clear search")
                : i18n.dtr("ubtms", "Create Task")
            onActionTriggered: {
                if (currentSearchQuery !== "") {
                    currentSearchQuery = "";
                    tasklist.applyFilter(currentFilter);
                } else {
                    apLayout.addPageToNextColumn(task, Qt.resolvedUrl("Tasks.qml"), {
                        "recordid": 0,
                        "isReadOnly": false
                    });
                }
            }
        }
    }

    NotificationPopup {
        id: notifPopup
        width: units.gu(80)
        height: units.gu(80)
    }

    DialerMenu {
        id: fabMenu
        anchors.fill: parent
        z: 9999
        menuModel: [
            {
                label: i18n.dtr("ubtms", "Create Task"),
                iconName: "add"
            }
        ]
        onMenuItemSelected: {
            if (index === 0) {
                apLayout.addPageToNextColumn(task, Qt.resolvedUrl("Tasks.qml"), {
                    "recordid": 0,
                    "isReadOnly": false
                });
            }
        }
    }

    // Assignee Filter Menu
    AssigneeFilterMenu {
        id: assigneeFilterMenu
        anchors.fill: parent
        z: 10

        onFilterApplied: function (assigneeIds) {
            // Always use the signal payload copy to avoid sharing mutable array references.
            var actualSelectedIds = assigneeIds || [];
            //console.log("Assignee filter applied - Reading directly from AssigneeFilterMenu");
            //console.log("   Passed parameter:", JSON.stringify(assigneeIds));
            //console.log("   Actual selected IDs:", JSON.stringify(actualSelectedIds));

            selectedAssigneeIds = actualSelectedIds.slice();
            filterByAssignees = (actualSelectedIds && actualSelectedIds.length > 0);

            // Save to global state for persistence across navigation
            Global.setAssigneeFilter(filterByAssignees, actualSelectedIds.slice());
            //console.log("Assignee filter saved to global state - enabled:", filterByAssignees);

            // Update TaskList properties
            tasklist.filterByAssignees = filterByAssignees;
            tasklist.selectedAssigneeIds = actualSelectedIds.slice();

            //console.log("TaskList properties updated - filterByAssignees:", tasklist.filterByAssignees, "selectedAssigneeIds:", JSON.stringify(tasklist.selectedAssigneeIds));

            // Refresh task list with assignee filter
            if (filterByProject) {
                if (currentSearchQuery) {
                    tasklist.applyProjectAndSearchFilter(projectOdooRecordId, projectAccountId, currentSearchQuery);
                } else {
                    tasklist.applyProjectAndTimeFilter(projectOdooRecordId, projectAccountId, currentFilter);
                }
            } else {
                if (currentSearchQuery) {
                    tasklist.applySearch(currentSearchQuery);
                } else {
                    tasklist.applyFilter(currentFilter);
                }
            }
        }

        onFilterCleared: function () {
            //console.log("Assignee filter cleared");
            selectedAssigneeIds = [];
            filterByAssignees = false;

            // Clear global state
            Global.clearAssigneeFilter();
            //console.log("Assignee filter cleared from global state");

            // Update TaskList properties
            tasklist.filterByAssignees = false;
            tasklist.selectedAssigneeIds = [];

            // Refresh task list without assignee filter
            if (filterByProject) {
                if (currentSearchQuery) {
                    tasklist.applyProjectAndSearchFilter(projectOdooRecordId, projectAccountId, currentSearchQuery);
                } else {
                    tasklist.applyProjectAndTimeFilter(projectOdooRecordId, projectAccountId, currentFilter);
                }
            } else {
                if (currentSearchQuery) {
                    tasklist.applySearch(currentSearchQuery);
                } else {
                    tasklist.applyFilter(currentFilter);
                }
            }
        }
    }

    onVisibleChanged: {
        if (visible) {
            if (!_assigneesLoaded) {
                _assigneesLoaded = true;
                tasklist.selectedAccountId = accountPicker.selectedAccountId;
                loadAssignees();
            }

            // Check if we're coming from a task-related page
            var previousPage = Global.getLastVisitedPage();
            var shouldPreserve = Global.shouldPreserveAssigneeFilter("Task_Page", previousPage);

            //console.log("Task_Page: Page became visible. Previous page:", previousPage, "Should preserve filter:", shouldPreserve);

            if (shouldPreserve) {
                // Restore assignee filter from global state when returning from Tasks detail page
                restoreAssigneeFilterState();

                // Update the AssigneeFilterMenu to reflect current state
                assigneeFilterMenu.selectedAssigneeIds = task.selectedAssigneeIds;

                //console.log("Task_Page: Restored assignee filter - enabled:", task.filterByAssignees);
            } else {
                // Apply default assignee filter (current user) when coming from non-task pages
                applyDefaultAssigneeFilter();

                //console.log("Task_Page: Applied default assignee filter (coming from non-task page)");
            }

            // Update navigation tracking
            Global.setLastVisitedPage("Task_Page");

            if (filterByProject) {
                // Refresh project-filtered task list with current filter/search
                if (currentSearchQuery) {
                    tasklist.applyProjectAndSearchFilter(projectOdooRecordId, projectAccountId, currentSearchQuery);
                } else {
                    tasklist.applyProjectAndTimeFilter(projectOdooRecordId, projectAccountId, currentFilter);
                }
            } else {
                if (currentSearchQuery) {
                    // Reapply search if there was one
                    tasklist.applySearch(currentSearchQuery);
                } else {
                    // Reapply current filter
                    tasklist.applyFilter(currentFilter);
                }
            }
        }
    }

    Connections {
        target: accountPicker
        onAccepted: function (id, name) {
            tasklist.selectedAccountId = id;
            loadAssignees();
            applyDefaultAssigneeFilter();
        }
    }

    Component.onCompleted: {
        // Defer loading assignees and tasks until onVisibleChanged so startup stays responsive.
    }

    // Loading indicator - forward state from TaskList
    LoadingIndicator {
        anchors.fill: parent
        overlayMode: false
        visible: tasklist.isLoading
        message: i18n.dtr("ubtms", "Loading tasks...")
    }
}
