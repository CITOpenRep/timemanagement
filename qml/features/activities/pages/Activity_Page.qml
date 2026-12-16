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
import "../../../../models/timesheet.js" as Model
import "../../../../models/project.js" as Project
import "../../../../models/task.js" as Task
import "../../../../models/activity.js" as Activity
import "../../../../models/utils.js" as Utils
import "../../../../models/accounts.js" as Accounts
import "../../../../models/global.js" as Global
import "../../../components"

Page {
    property bool isMultiColumn: typeof apLayout !== "undefined" ? apLayout.columns > 1 : false
    property bool _assigneesLoaded: false
    id: activity
    title: i18n.dtr("ubtms", "Activities")
    header: PageHeader {
        id: taskheader
        title: filterByProject ? "Activities - " + projectName : activity.title
        contents: HeaderTitleWithSync {
            title: taskheader.title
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
                visible: filterByProject || filterByTasks
                onTriggered: {
                    if (typeof apLayout !== "undefined" && apLayout && apLayout.removePages) {
                        apLayout.removePages(activity);
                    } else if (typeof pageStack !== "undefined" && pageStack && pageStack.pop) {
                        pageStack.pop();
                    }
                }
            },
            Action {
                id: drawerAction
                iconName: "navigation-menu"
                text: i18n.dtr("ubtms", "Menu")
                visible: !filterByProject && !filterByTasks && !isMultiColumn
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
                property bool isActive: listheader.showSearchBox || currentSearchQuery !== ""
                iconName: "search"
                text: "Search"
                onTriggered: {
                    listheader.toggleSearchVisibility();
                }
            },
            Action {
                iconName: "add"
                text: "New"
                onTriggered: {
                    apLayout.addPageToNextColumn(activity, Qt.resolvedUrl("Activities.qml"), {
                        "isReadOnly": false
                    });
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

    property string currentFilter: "today"
    property string currentSearchQuery: ""

    property bool filterByProject: false
    property bool filterByTasks : false
    property int taskOdooRecordId : -1
    property int projectOdooRecordId: -1
    property int projectAccountId: -1
    property string projectName: ""

    property bool filterByAccount: selectedAccountId >= 0
    property int selectedAccountId: (typeof accountPicker !== "undefined" && accountPicker) ? accountPicker.selectedAccountId : -1

    // Properties for assignee filtering
    property bool filterByAssignees: false
    property var selectedAssigneeIds: []
    property var availableAssignees: []

    // Loading state property
    property bool isLoading: false

    // Pagination properties
    property int pageSize: 30
    property int currentOffset: 0
    property bool hasMoreItems: true
    property bool isLoadingMore: false

    NotificationPopup {
        id: notifPopup
        width: units.gu(80)
        height: units.gu(80)
    }

    // Timer for deferred loading - gives UI time to render loading indicator
    Timer {
        id: loadingTimer
        interval: 50  // 50ms delay to ensure UI renders
        repeat: false
        onTriggered: _doLoadActivities()
    }

    Connections {
        target: typeof accountPicker !== "undefined" ? accountPicker : null

        onAccepted: function (id, name) {
            if (!filterByProject && !filterByTasks && normalizeAccountId(id) !== selectedAccountId) {
                handleAccountChange(id);
            }
        }

        onSelectedAccountIdChanged: {
            if (!filterByProject && !filterByTasks && typeof accountPicker !== "undefined" && accountPicker) {
                var activeId = normalizeAccountId(accountPicker.selectedAccountId);
                if (activeId !== selectedAccountId) {
                    handleAccountChange(activeId);
                }
            }
        }
    }

    function normalizeAccountId(accountId) {
        if (typeof accountId === "undefined" || accountId === null) {
            return -1;
        }
        var maybeNum = Number(accountId);
        return isNaN(maybeNum) ? -1 : maybeNum;
    }

    function shouldRefreshForAccount(accountId) {
        var refreshId = normalizeAccountId(accountId);
        var activeId = (filterByProject || filterByTasks) ? projectAccountId : selectedAccountId;
        return refreshId === -1 || activeId === -1 || refreshId === activeId;
    }

    function applySelectedAccount(accountId) {
        selectedAccountId = normalizeAccountId(accountId);
        loadAssignees();
        assigneeFilterMenu.expanded = false;
    }

    function handleAccountChange(accountId) {
        // -1 means "All Accounts" - don't fall back to default, keep it as -1
        applySelectedAccount(accountId);

        // Reset assignee selection for the new account so stale IDs from the
        // previous account do not make the refreshed list appear empty/stale.
        applyDefaultAssigneeFilter();

        if (activity.visible) {
            get_activity_list();
        }
    }

    function shouldIncludeItem(item) {
        const filter = activity.currentFilter || "all";
        const searchQuery = activity.currentSearchQuery || "";
        const currentDate = new Date();

        const dueDateOk = (filter === "all") || passesDateFilter(item.due_date, filter, currentDate);
        const searchOk = (!searchQuery) || passesSearchFilter(item, searchQuery);

        return dueDateOk && searchOk;
    }

    function getProjectDetails(projectId) {
        try {
            return Project.getProjectDetails(projectId);
        } catch (e) {
            console.error("Error getting project details:", e);
            return null;
        }
    }

    // Helper function to get task details
    function getTaskDetails(taskId) {
        try {
            return Task.getTaskDetails(taskId);
        } catch (e) {
            console.error("Error getting task details:", e);
            return {
                name: "Unknown Task"
            };
        }
    }

    function get_activity_list() {
        //console.log("Starting get_activity_list - setting isLoading to true");
        isLoading = true;
        currentOffset = 0;
        hasMoreItems = false;
        activityListModel.clear();
        // Use Timer to defer the actual data loading,
        // giving QML time to render the loading indicator first
        loadingTimer.start();
    }

    function _doLoadActivities() {
        //console.log("_doLoadActivities - starting data fetch, offset:", currentOffset);
        try {
            var allActivities = [];
            var currentAccountId = selectedAccountId;
            var isPaginated = false;

                // Avoid paginating project/task views when client-side date/search filters are active,
                // otherwise matches outside the current page can be missed.
                var hasClientSideScopedFilters = (filterByProject || filterByTasks)
                    && ((currentFilter && currentFilter !== "all")
                    || (currentSearchQuery && currentSearchQuery.trim() !== ""));

                    // Done/search are expected to be globally accurate on first attempt.
                    // Keep them on full-load path to avoid pagination edge cases.
                    var hasActiveSearch = currentSearchQuery && currentSearchQuery.trim() !== "";
                    var isDoneFilter = currentFilter === "done";

                // Keep pagination only when assignee filtering is not active and scoped client-side filters are not active.
                var canPaginate = (!hasClientSideScopedFilters)
                        && (!hasActiveSearch)
                        && (!isDoneFilter)
                    && (!filterByAssignees || !assigneeFilterMenu.selectedAssigneeIds || assigneeFilterMenu.selectedAssigneeIds.length === 0);

            if (canPaginate) {
                isPaginated = true;
                
                if (filterByProject) {
                    // Paginated project-filtered activities
                    var result = Activity.getActivitiesForProjectPaginated(
                        projectOdooRecordId, projectAccountId, pageSize, currentOffset);
                    allActivities = result.activities;
                    hasMoreItems = result.hasMore && allActivities.length >= pageSize;
                } else if (filterByTasks) {
                    // Paginated task-filtered activities
                    var result = Activity.getActivitiesForTaskPaginated(
                        taskOdooRecordId, projectAccountId, pageSize, currentOffset);
                    allActivities = result.activities;
                    hasMoreItems = result.hasMore && allActivities.length >= pageSize;
                } else {
                    var accountIdForFilter = (filterByAccount && currentAccountId >= 0) ? currentAccountId : -1;
                    
                    // Use the paginated function that handles all filters with date filtering
                    var result = Activity.getFilteredActivitiesPaginated(
                        currentFilter, 
                        currentSearchQuery, 
                        accountIdForFilter, 
                        pageSize, 
                        currentOffset
                    );
                    
                    allActivities = result.activities;
                    hasMoreItems = result.hasMore && allActivities.length >= pageSize;
                }
                
            } else {
                // Full-load path when assignee/scoped filters, done filter, or active search are used
                hasMoreItems = false; 

                if (filterByProject) {
                    allActivities = Activity.getActivitiesForProject(projectOdooRecordId, projectAccountId, isDoneFilter);
                } else if (filterByTasks) {
                    allActivities = Activity.getActivitiesForTask(taskOdooRecordId, projectAccountId, isDoneFilter);
                } else {
                    var accountIdForFilter = (filterByAccount && currentAccountId >= 0) ? currentAccountId : -1;
                    allActivities = Activity.getFilteredActivities(currentFilter, currentSearchQuery, accountIdForFilter);
                }
            }

            // Apply assignee filtering if enabled (Only for legacy path)
            var menuSelectedIds = assigneeFilterMenu.selectedAssigneeIds || [];
            if (!isPaginated && filterByAssignees && menuSelectedIds && menuSelectedIds.length > 0) {
                var assigneeFilteredActivities = [];
                for (let i = 0; i < allActivities.length; i++) {
                    var item = allActivities[i];
                    var matchesSelectedAssignee = false;
                    var itemUserId = (item.user_id !== undefined && item.user_id !== null && item.user_id !== "") ? parseInt(item.user_id) : -1;
                    var itemAccountId = (item.account_id !== undefined && item.account_id !== null && item.account_id !== "") ? parseInt(item.account_id) : -1;

                    for (let j = 0; j < menuSelectedIds.length; j++) {
                        var selectedId = menuSelectedIds[j];
                        var selUserId = -1;
                        var selAccountId = -1;

                        if (typeof selectedId === 'object' && selectedId !== null) {
                            selUserId = (selectedId.user_id !== undefined && selectedId.user_id !== null && selectedId.user_id !== "") ? parseInt(selectedId.user_id) : -1;
                            selAccountId = (selectedId.account_id !== undefined && selectedId.account_id !== null && selectedId.account_id !== "") ? parseInt(selectedId.account_id) : -1;
                        } else if (selectedId !== undefined && selectedId !== null && selectedId !== "") {
                            selUserId = parseInt(selectedId);
                        }

                        if (selUserId === -1) {
                            continue;
                        }

                        // Check account match if account was specified in selection
                        var accountMatches = (selAccountId === -1 || itemAccountId === -1 || itemAccountId === selAccountId);

                        // Check user match (handle local account where user_id could be 1 or -1)
                        var userMatches = (itemUserId !== -1 && (
                            itemUserId === selUserId ||
                            (itemAccountId === 0 && (itemUserId === 1 || itemUserId === -1) && (selUserId === 1 || selUserId === -1))
                        ));

                        if (accountMatches && userMatches) {
                            matchesSelectedAssignee = true;
                            break;
                        }
                    }
                    if (matchesSelectedAssignee) {
                        assigneeFilteredActivities.push(item);
                    }
                }
                allActivities = assigneeFilteredActivities;
            }

            var filteredActivities = [];

            // Main processing loop
            for (let i = 0; i < allActivities.length; i++) {
                var item = allActivities[i];

                var safeTaskId = (typeof item.task_id !== "undefined" && item.task_id !== null) ? item.task_id : -1;
                var safeResId = (typeof item.resId !== "undefined" && item.resId !== null) ? item.resId : 0;

                if ((filterByProject || filterByTasks) && !shouldIncludeItem(item)) {
                    continue;
                }

                var projectDetails = (item.project_id && item.project_id > 0) ? getProjectDetails(item.project_id) : null;
                var projectName = projectDetails && projectDetails.name ? projectDetails.name : "No Project";
                var taskDetails = (safeTaskId && safeTaskId > 0) ? getTaskDetails(safeTaskId) : null;
                var taskName = taskDetails && taskDetails.name ? taskDetails.name : "No Task";
                var user = Accounts.getUserNameByOdooId(item.user_id);

                filteredActivities.push({
                    id: item.id,
                    summary: item.summary,
                    due_date: item.due_date,
                    notes: item.notes,
                    activity_type_name: Activity.getActivityTypeName(item.activity_type_id, item.account_id),
                    state: item.state,
                    task_id: safeTaskId,
                    task_name: taskName,
                    project_name: projectName,
                    odoo_record_id: item.odoo_record_id || 0,
                    user: user,
                    account_id: item.account_id,
                    resId: safeResId,
                    resModel: item.resModel,
                    last_modified: item.last_modified,
                    color_pallet: (typeof item.color_pallet !== "undefined" && item.color_pallet !== null && item.color_pallet !== "") ? Number(item.color_pallet) : 0,
                    hasDraft: item.has_draft === 1,
                    status: item.status || ""
                });
            }

            filteredActivities.sort(function (a, b) {
                if (!a.due_date || !b.due_date) {
                    return (a.summary || "").localeCompare(b.summary || "");
                }
                return new Date(a.due_date) - new Date(b.due_date);
            });

            for (let j = 0; j < filteredActivities.length; j++) {
                activityListModel.append(filteredActivities[j]);
            }

            //console.log("Populated activityListModel with", activityListModel.count, "items");
            isLoading = false;
            isLoadingMore = false;
        } catch (e) {
            console.error("Error in _doLoadActivities:", e);
            isLoading = false;
            isLoadingMore = false;
        }
    }

    function loadMoreActivities() {
        if (isLoadingMore || !hasMoreItems) return;
        
        //console.log("Loading more activities, offset:", currentOffset + pageSize);
        isLoadingMore = true;
        currentOffset += pageSize;
        _doLoadActivities();
        // Note: isLoadingMore will be reset in _doLoadActivities
    }

  

    // Function to load available assignees for the current account
    function loadAssignees() {
        try {
            var currentAccountId = selectedAccountId;
            if (typeof currentAccountId === "undefined" || currentAccountId === null)
                currentAccountId = -1;

            // When filtering by project, use the project's account for assignee loading
            if (filterByProject && projectAccountId >= 0) {
                // Use the project's account to load assignees
                var rawAssignees = Accounts.getUsers(projectAccountId);

                // Filter and format assignees like MultiAssigneeSelector does
                var filteredAssignees = [];
                for (var i = 0; i < rawAssignees.length; i++) {
                    var assignee = rawAssignees[i];
                    var id = (projectAccountId === 0) ? assignee.id : assignee.odoo_record_id;
                    if (id > 0 && assignee.name && String(assignee.name).trim() !== "") {
                        filteredAssignees.push({
                            id: id,
                            odoo_record_id: id,
                            name: String(assignee.name).trim(),
                            email: assignee.email || "",
                            account_name: assignee.account_name || "",
                            account_id: projectAccountId
                        });
                    }
                }

                availableAssignees = filteredAssignees;
                assigneeFilterMenu.showAccountName = false;
                assigneeFilterMenu.assigneeModel = availableAssignees;
            } else if (filterByAccount && currentAccountId >= 0) {
                // Use the same method as MultiAssigneeSelector for specific account
                var rawAssignees = Accounts.getUsers(currentAccountId);

                // Filter and format assignees like MultiAssigneeSelector does
                var filteredAssignees = [];
                for (var i = 0; i < rawAssignees.length; i++) {
                    var assignee = rawAssignees[i];
                    var id = (currentAccountId === 0) ? assignee.id : assignee.odoo_record_id;
                    if (id > 0 && assignee.name && String(assignee.name).trim() !== "") {
                        filteredAssignees.push({
                            id: id,
                            odoo_record_id: id,
                            name: String(assignee.name).trim(),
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
                // For "All Accounts" (-1), load assignees from all accounts that have activities
                availableAssignees = Activity.getAllActivityAssignees(-1); // -1 means all accounts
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
            activity.filterByAssignees = true;
            activity.selectedAssigneeIds = globalFilter.assigneeIds;
            assigneeFilterMenu.selectedAssigneeIds = globalFilter.assigneeIds;
        } else if (!globalFilter.enabled) {
            activity.filterByAssignees = false;
            activity.selectedAssigneeIds = [];
            assigneeFilterMenu.selectedAssigneeIds = [];
        }
    }

    // Function to apply default assignee filter (current logged-in user)
    function applyDefaultAssigneeFilter() {
        try {
            var currentAccountId = selectedAccountId;
            if (typeof currentAccountId === "undefined" || currentAccountId === null)
                currentAccountId = -1;

            var userIds = Accounts.getCurrentUserAssigneeIds(currentAccountId);

            if (userIds && userIds.length > 0) {
                activity.filterByAssignees = true;
                activity.selectedAssigneeIds = userIds;
                assigneeFilterMenu.selectedAssigneeIds = userIds;

                // Save to global state for persistence
                Global.setAssigneeFilter(true, userIds);
            } else {
                activity.filterByAssignees = false;
                activity.selectedAssigneeIds = [];
                assigneeFilterMenu.selectedAssigneeIds = [];
                Global.clearAssigneeFilter();
            }
        } catch (e) {
            console.error("applyDefaultAssigneeFilter failed:", e);
            activity.filterByAssignees = false;
            activity.selectedAssigneeIds = [];
            assigneeFilterMenu.selectedAssigneeIds = [];
            Global.clearAssigneeFilter();
        }
    }

    /*
    Todo :   - Refactor the date filter logic to be more modular and reusable. And Move to Activity.js
    */

    function passesDateFilter(dueDateStr, filter, currentDate) {
        // Handle "all" and "done" filters - show everything (done activities are already filtered by state)
        if (filter === "all" || filter === "done") {
            return true;
        }

        // Activities without dates should only appear in "all" filter
        if (!dueDateStr) {
            return false;
        }

        var dueDate = new Date(dueDateStr);
        var today = new Date(currentDate.getFullYear(), currentDate.getMonth(), currentDate.getDate());
        var itemDate = new Date(dueDate.getFullYear(), dueDate.getMonth(), dueDate.getDate());

        // Check if item is overdue
        var isOverdue = itemDate < today;

        switch (filter) {
        case "today":
            // Show activities due today only
            return itemDate.getTime() <= today.getTime();
        case "week":
            var weekStart = new Date(today);
            // JavaScript getDay(): 0=Sunday, 1=Monday, 2=Tuesday, 3=Wednesday, 4=Thursday, 5=Friday, 6=Saturday
            weekStart.setDate(today.getDate() - today.getDay());
            var weekEnd = new Date(weekStart);
            weekEnd.setDate(weekStart.getDate() + 6);

            // Show if due this week (excluding overdue activities)
            return (itemDate >= weekStart && itemDate <= weekEnd) && !isOverdue;
        case "month":
            var isThisMonth = itemDate.getFullYear() === today.getFullYear() && itemDate.getMonth() === today.getMonth();

            // Show if due this month (excluding overdue activities)
            return isThisMonth && !isOverdue;
        case "later":
            // Show activities due after this month (and not overdue)
            var monthEnd = new Date(today.getFullYear(), today.getMonth() + 1, 0); // Last day of current month
            var monthEndDay = new Date(monthEnd.getFullYear(), monthEnd.getMonth(), monthEnd.getDate());

            // Show if due after this month and not overdue
            return itemDate > monthEndDay && !isOverdue;
        case "overdue":
            // Show only overdue activities
            return isOverdue;
        default:
            return true;
        }
    }

    function passesSearchFilter(item, searchQuery) {
        if (!searchQuery || searchQuery.trim() === "")
            return true;

        var query = searchQuery.toLowerCase().trim();

        // Search in summary
        if (item.summary && item.summary.toLowerCase().indexOf(query) >= 0) {
            return true;
        }

        // Search in notes
        if (item.notes && item.notes.toLowerCase().indexOf(query) >= 0) {
            return true;
        }

        // Search in activity type name
        var activityTypeName = Activity.getActivityTypeName(item.activity_type_id, item.account_id);
        if (activityTypeName && activityTypeName.toLowerCase().indexOf(query) >= 0) {
            return true;
        }

        // Search in user name
        var user = Accounts.getUserNameByOdooId(item.user_id);
        if (user && user.toLowerCase().indexOf(query) >= 0) {
            return true;
        }

        // Search in project name
        var projectDetails = item.project_id ? getProjectDetails(item.project_id) : null;
        var projectName = projectDetails && projectDetails.name ? projectDetails.name : "";
        if (projectName && projectName.toLowerCase().indexOf(query) >= 0) {
            return true;
        }

        // Search in task name
        var taskName = item.task_id ? getTaskDetails(item.task_id).name : "";
        if (taskName && taskName.toLowerCase().indexOf(query) >= 0) {
            return true;
        }

        return false;
    }

    ListModel {
        id: activityListModel
    }

    ListHeader {
        id: listheader
        anchors.top: taskheader.bottom
        anchors.left: parent.left
        anchors.right: parent.right



        label1: i18n.dtr("ubtms", "Today")
        label2: i18n.dtr("ubtms", "This Week")
        label3: i18n.dtr("ubtms", "This Month")
        label4: i18n.dtr("ubtms", "Later")
        label5: i18n.dtr("ubtms", "OverDue")
        label6: i18n.dtr("ubtms", "All")
        label7: i18n.dtr("ubtms", "Done")
        
        showSearchBox: false
        currentFilter: activity.currentFilter

        filter1: "today"
        filter2: "week"
        filter3: "month"
        filter4: "later"
        filter5: "overdue"
        filter6: "all"
        filter7: "done"

        onFilterSelected: {
            var nextFilter = (filterKey && filterKey !== "") ? filterKey : (activity.currentFilter || "all");
            if (activity.currentFilter === nextFilter) {
                return;
            }

            activity.currentFilter = nextFilter;
            var activeSearch = (listheader.searchText !== undefined && listheader.searchText !== null)
                ? listheader.searchText
                : (activity.currentSearchQuery || "");
            activity.currentSearchQuery = activeSearch;

            get_activity_list();
        }
        onCustomSearch: {
            activity.currentSearchQuery = query;

            get_activity_list();
        }
    }

    LomiriShape {
        anchors.top: listheader.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        clip: true

        LomiriListView {
            id: activitylist
            anchors.fill: parent
            clip: true
            model: activityListModel
            
            footer: LoadMoreFooter {
                isLoading: isLoadingMore
                hasMore: hasMoreItems
                onLoadMore: loadMoreActivities()
            }

            onAtYEndChanged: {
                if (activitylist.atYEnd && !isLoadingMore && hasMoreItems) {
                    loadMoreActivities();
                }
            }

            delegate: ActivityDetailsCard {
                id: activityCard
                // Use model.id for local database ID (used for navigation to Activities.qml)
                // Use model.odoo_record_id for the Odoo record ID
                odoo_record_id: model.id  // This is the local DB id, used for navigating to Activities.qml
                notes: model.notes
                activity_type_name: model.activity_type_name
                summary: model.summary
                user: model.user
                account_id: model.account_id
                due_date: model.due_date
                state: model.state
                colorPallet: model.color_pallet || 0
                hasDraft: model.hasDraft || false
                status: model.status || ""


                onCardClicked: function (accountid, recordid) {
                    apLayout.addPageToNextColumn(activity, Qt.resolvedUrl("Activities.qml"), {
                        "recordid": recordid,
                        "accountid": accountid,
                        "isReadOnly": true
                    });
                }
                onEditRequested: function (accountid, recordid) {
                    // Don't allow editing activities marked as done
                    var isActivityDone = model.state === "done";
                    apLayout.addPageToNextColumn(activity, Qt.resolvedUrl("Activities.qml"), {
                        "recordid": recordid,
                        "accountid": accountid,
                        "isReadOnly": isActivityDone ? true : false
                    });
                }
                onViewRequested: function (accountid, recordid) {
                    apLayout.addPageToNextColumn(activity, Qt.resolvedUrl("Activities.qml"), {
                        "recordid": recordid,
                        "accountid": accountid,
                        "isReadOnly": true
                    });
                }
                onMarkAsDone: function (accountid, recordid) {
                    Activity.markAsDone(accountid, recordid);
                    get_activity_list();
                    if (accountid > 0 && typeof mainView !== "undefined" && mainView && typeof mainView.triggerDebouncedSync === "function") {
                        mainView.triggerDebouncedSync(accountid, "mail.activity", recordid);
                    }
                }
                onDateChanged: function (accountid, recordid, newDate) {
                    //console.log("Activity_Page: Changing activity date for record ID:", recordid, "to:", newDate);
                    Activity.updateActivityDate(accountid, recordid, newDate);
                    get_activity_list();
                    if (accountid > 0 && typeof mainView !== "undefined" && mainView && typeof mainView.triggerDebouncedSync === "function") {
                        mainView.triggerDebouncedSync(accountid, "mail.activity", recordid);
                    }
                }

                onCreateFollowup: function (accountid, recordid) {
                    //first mark this activity as Done and create a followup activity
                    Activity.markAsDone(accountid, recordid);
                    var result = Activity.createFollowupActivity(accountid, recordid);
                    if (accountid > 0 && typeof mainView !== "undefined" && mainView && typeof mainView.triggerDebouncedSync === "function") {
                        mainView.triggerDebouncedSync(accountid, "mail.activity", recordid);
                    }
                    if (result.success === true) {
                        if (accountid > 0 && typeof mainView !== "undefined" && mainView && typeof mainView.triggerDebouncedSync === "function") {
                            mainView.triggerDebouncedSync(accountid, "mail.activity", result.record_id);
                        }
                        apLayout.addPageToNextColumn(activity, Qt.resolvedUrl("Activities.qml"), {
                            "recordid": result.record_id,
                            "accountid": accountid,
                            "isReadOnly": false
                        });
                    } else {
                        notifPopup.open("Error", "Failed to create a followup activity.", "error");
                    }

                    get_activity_list();
                }
            }
            currentIndex: 0
            onCurrentIndexChanged: {}
        }

        EmptyState {
            id: labelNoActivity
            anchors.centerIn: parent
            visible: activityListModel.count === 0 && !isLoading
            iconName: "calendar"
            title: i18n.dtr("ubtms", "No activities")
            subtitle: i18n.dtr("ubtms", "Create a new activity or adjust your filter.")
            actionText: i18n.dtr("ubtms", "New Activity")
            onActionTriggered: {
                apLayout.addPageToNextColumn(activity, Qt.resolvedUrl("Activities.qml"), {
                    "isReadOnly": false
                });
            }
        }
    }

    onVisibleChanged: {
        if (visible) {
            if (!_assigneesLoaded) {
                _assigneesLoaded = true;
                loadAssignees();
            }
            var accountChangedWhileHidden = false;
            if (!filterByProject && !filterByTasks && typeof accountPicker !== "undefined" && accountPicker) {
                var pickerAccountId = normalizeAccountId(accountPicker.selectedAccountId);
                if (pickerAccountId !== selectedAccountId) {
                    applySelectedAccount(pickerAccountId);
                    accountChangedWhileHidden = true;
                }
            }

            // Check if we're coming from an activity-related page
            var previousPage = Global.getLastVisitedPage();
            var shouldPreserve = !accountChangedWhileHidden && Global.shouldPreserveAssigneeFilter("Activity_Page", previousPage);

            if (shouldPreserve) {
                // Restore assignee filter from global state when returning from Activities detail page
                restoreAssigneeFilterState();
            } else {
                // Apply default assignee filter (current user) when coming from non-activity pages
                applyDefaultAssigneeFilter();
            }

            // Update navigation tracking
            Global.setLastVisitedPage("Activity_Page");

            get_activity_list();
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
            //console.log("Activity_Page: Assignee filter applied - Reading directly from AssigneeFilterMenu");
            //console.log("   Passed parameter:", JSON.stringify(assigneeIds));
            //console.log("   Actual selected IDs:", JSON.stringify(actualSelectedIds));

            selectedAssigneeIds = actualSelectedIds.slice();
            filterByAssignees = (actualSelectedIds && actualSelectedIds.length > 0);

            // Save to global state for persistence across navigation
            Global.setAssigneeFilter(filterByAssignees, actualSelectedIds.slice());
            //console.log("Activity_Page: Assignee filter saved to global state - enabled:", filterByAssignees);

            get_activity_list();
        }

        onFilterCleared: function () {
            //console.log("Activity_Page: Assignee filter cleared");
            selectedAssigneeIds = [];
            filterByAssignees = false;

            // Clear global state
            Global.clearAssigneeFilter();
            //console.log("Activity_Page: Assignee filter cleared from global state");

            get_activity_list();
        }
    }

    // Account Filter component removed to prevent interference with PageHeader clicks
    // Account filtering is now handled through global mainView connections

    Connections {
        target: typeof mainView !== "undefined" ? mainView : null

        onAccountDataRefreshRequested: function (accountId) {
            // Sync completion emits -1 to reload data; keep the selected account filter intact.
            if (activity.visible && shouldRefreshForAccount(accountId)) {
                get_activity_list();
            }
        }

        onGlobalAccountChanged: function (accountId, accountName) {
            if (!filterByProject && !filterByTasks && accountId >= -1 && normalizeAccountId(accountId) !== selectedAccountId) {
                handleAccountChange(accountId);
            }
        }
    }


    Component.onCompleted: {
        // Defer loading assignees and activities until the page becomes visible.
    }

    // Loading indicator overlay
    LoadingIndicator {
        anchors.fill: parent
        overlayMode: false
        visible: isLoading
        message: i18n.dtr("ubtms", "Loading activities...")
    }
}
