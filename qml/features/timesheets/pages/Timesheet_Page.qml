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
import "../../../../models/timesheet.js" as Model
import "../../../../models/project.js" as Project
import "../../../../models/accounts.js" as Account
import "../../../../models/global.js" as Global
import "../../../../models/timer_service.js" as TimerService
import "../../../components"
import "../components"

Page {
    property bool isMultiColumn: typeof apLayout !== "undefined" ? apLayout.columns > 1 : false
    id: timesheets
    title: i18n.dtr("ubtms", "Timesheets")

    property string currentFilter: "all"
    property string currentSearchQuery: ""
    property bool workpersonaSwitchState: true

    // Group expand/collapse state and cached grouped results
    property var expandedGroups: ({})
    property var groupPageLimits: ({})
    property var groupedResultCache: []

    readonly property bool hasAnyFilterOrSearch: currentSearchQuery !== "" || filterPanel.activeFilterCount > 0

    // SEPARATED CONCERNS:
    // 1. selectedAccountId - ONLY for filtering/viewing data (from account selector)
    // 2. defaultAccountId - ONLY for creating new records (from default account setting)
    property int selectedAccountId: accountPicker.selectedAccountId // Stays bound to accountPicker
    property int defaultAccountId: Account.getDefaultAccountId() // For creating records

    // Properties for filtering by task
    property bool filterByTask: false
    property int taskOdooRecordId: -1
    property int taskAccountId: -1
    property string taskName: ""

    // Loading state property
    property bool isLoading: false
    property bool hasLoaded: false

    // Pagination properties
    property int pageSize: 30
    property int currentOffset: 0
    property bool hasMoreItems: true
    property bool isLoadingMore: false

    function createNewTimesheet() {
        var targetAccountId = (selectedAccountId >= 0) ? selectedAccountId : defaultAccountId;
        if (targetAccountId < 0) {
            targetAccountId = 0;
        }
        var targetUserId = Account.getCurrentUserOdooId(targetAccountId);
        if (targetAccountId === 0 && (!targetUserId || targetUserId <= 0)) {
            targetUserId = 1;
        }
        var result = Model.createTimesheet(targetAccountId, targetUserId);
        if (result.success) {
            apLayout.addPageToNextColumn(timesheets, Qt.resolvedUrl("Timesheet.qml"), {
                "recordid": result.id,
                "isReadOnly": false
            });
        } else {
            notifPopup.open("Error", result.error, "error");
        }
    }

    header: PageHeader {
        id: timesheetsheader
        title: filterByTask ? i18n.dtr("ubtms", "Timesheets") + " - " + taskName : timesheets.title
        contents: HeaderTitleWithSync {
            objectName: "timesheetHeaderTitleWithSync"
            title: timesheetsheader.title
            subtitle: filterPanel.summaryText
            showNormalSubtitle: timesheets.hasLoaded && filterPanel.summaryText !== ""

            MouseArea {
                objectName: "timesheetHeaderSubtitleTapArea"
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: filterPanel.expanded = !filterPanel.expanded
            }
        }
        StyleHints {
            foregroundColor: "white"
            backgroundColor: LomiriColors.orange
            dividerColor: LomiriColors.slate
        }

        leadingActionBar.actions: [
            Action {
                id: drawerAction
                iconName: "navigation-menu"
                text: i18n.dtr("ubtms", "Menu")
                visible: !isMultiColumn
                onTriggered: {
                    apLayout.openGlobalDrawer()
                }
            }
        ]

        trailingActionBar.numberOfSlots: 3
        trailingActionBar.delegate: Component {
            HeaderActionButton {
                action: modelData
            }
        }
        trailingActionBar.actions: [
            Action {
                iconName: "reminder-new"
                text: i18n.dtr("ubtms", "New")
                onTriggered: timesheets.createNewTimesheet()
            },
            Action {
                property bool isActive: timesheetListHeader.showSearchBox || currentSearchQuery !== ""
                iconName: "search"
                text: i18n.dtr("ubtms", "Search")
                onTriggered: timesheetListHeader.toggleSearchVisibility()
            },
            Action {
                objectName: "timesheet_filters_action"
                property bool isActive: filterPanel.expanded || filterPanel.activeFilterCount > 0
                iconName: "filters"
                text: i18n.dtr("ubtms", "Filters & Group By")
                onTriggered: filterPanel.expanded = !filterPanel.expanded
            }
        ]
    }

    Connections {
        target: globalTimerWidget
        onTimerStopped: {
            fetch_timesheets_list();
        }
        onTimerStarted: {
            fetch_timesheets_list();
        }
        onTimerPaused: {
            fetch_timesheets_list();
        }
        onTimerResumed: {
            fetch_timesheets_list();
        }
    }

    // Keep selectedAccountId in sync when user changes account in picker
    Connections {
        target: accountPicker
        onAccepted: function (id, name) {
            selectedAccountId = id;
            fetch_timesheets_list();
        }
    }

    // Keep account-data-refresh handler but accept permissive signal signature
    Connections {
        target: mainView
        onAccountDataRefreshRequested: function (accountId) {
            // If accountId isn't passed by signal, accountId will be undefined -> refresh if our filter is "-1" or always refresh
            if (typeof accountId === "undefined" || accountId === null) {
                fetch_timesheets_list();
            } else {
                // selectedAccountId is int: -1 means "All Accounts"
                if (selectedAccountId === -1 || selectedAccountId === accountId) {
                    fetch_timesheets_list();
                }
            }
        }
    }

    NotificationPopup {
        id: notifPopup
        width: units.gu(80)
        height: units.gu(80)
    }

    // Add ListHeader filter here
    ListHeader {
        id: timesheetListHeader
        anchors.top: timesheetsheader.bottom
        anchors.left: parent.left
        anchors.right: parent.right

        label1: i18n.dtr("ubtms","All")
        label2: i18n.dtr("ubtms","Active")
        label3: i18n.dtr("ubtms","Draft")

        filter1: "all"
        filter2: "active"
        filter3: "draft"
        // Hide unused labels/filters
        label4: ""
        label5: ""
        label6: ""
        label7: ""

        filter4: ""
        filter5: ""
        filter6: ""
        filter7: ""

        showSearchBox: false
        searchPlaceholderText: i18n.dtr("ubtms", "Search description, project, or task...")
        currentFilter: timesheets.currentFilter

        onFilterSelected: {
            timesheets.currentFilter = filterKey;
            fetch_timesheets_list();
        }
        onCustomSearch: {
            var nextQuery = (query || "").trim();
            if (timesheets.currentSearchQuery !== nextQuery) {
                timesheets.currentSearchQuery = nextQuery;
                fetch_timesheets_list();
            }
        }
    }

    TimesheetFilterPanel {
        id: filterPanel
        z: 5
        anchors.top: timesheetListHeader.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        searchQuery: timesheets.currentSearchQuery
        onFilterStateChanged: {
            timesheets.groupPageLimits = ({});
            fetch_timesheets_list();
        }
        onClearAllRequested: {
            timesheets.currentSearchQuery = "";
            timesheetListHeader.searchText = "";
            timesheets.expandedGroups = ({});
            timesheets.groupPageLimits = ({});
        }
    }

    ListModel {
        id: timesheetModel
    }

    // Timer for deferred loading - gives UI time to render loading indicator
    Timer {
        id: loadingTimer
        interval: 50  // 50ms delay to ensure UI renders
        repeat: false
        onTriggered: _doLoadTimesheets()
    }

    function fetch_timesheets_list() {
        isLoading = true;
        currentOffset = 0;  // Reset offset for fresh load
        hasMoreItems = true; // Reset hasMore flag
        timesheetModel.clear();
        // Use Timer to defer the actual data loading,
        // giving QML time to render the loading indicator first
        loadingTimer.start();
    }

    function _appendEntryRow(t) {
        var row = t || {};
        timesheetModel.append({
            'itemType': "entry",
            'groupKey': "",
            'groupTitle': "",
            'groupCount': 0,
            'groupTotalHours': "0:00",
            'isExpanded': false,
            'remainingCount': 0,
            'name': row.name || "",
            'id': row.id || -1,
            'instance': row.instance || "",
            'account_id': row.account_id !== undefined ? row.account_id : -1,
            'project': row.project || "",
            'spentHours': row.spentHours || "0:00",
            'quadrant': row.quadrant || "Do",
            'task': row.task || "",
            'date': row.date || "",
            'user': row.user || "",
            'status': row.status || "",
            'activetimer': (currentFilter === "active" || currentFilter === "all") && (String(TimerService.getActiveTimesheetId()) === String(row.id)) && row.status === "active",
            'color_pallet': (typeof row.color_pallet !== "undefined" && row.color_pallet !== null && row.color_pallet !== "") ? Number(row.color_pallet) : 0,
            'has_draft': row.has_draft || 0
        });
    }

    function _rebuildGroupedModel() {
        timesheetModel.clear();
        for (var g = 0; g < groupedResultCache.length; g++) {
            var grp = groupedResultCache[g];
            var expanded = expandedGroups[grp.groupKey] !== false;
            timesheetModel.append({
                'itemType': "groupHeader",
                'groupKey': grp.groupKey,
                'groupTitle': grp.groupTitle,
                'groupCount': grp.count,
                'groupTotalHours': grp.totalHours,
                'isExpanded': expanded,
                'remainingCount': 0,
                'name': "",
                'id': -1,
                'instance': "",
                'account_id': -1,
                'project': "",
                'spentHours': "0:00",
                'quadrant': "Do",
                'task': "",
                'date': "",
                'user': "",
                'status': "",
                'activetimer': false,
                'color_pallet': 0,
                'has_draft': 0
            });

            if (expanded) {
                var groupLimit = groupPageLimits[grp.groupKey] || pageSize;
                var visibleCount = Math.min(groupLimit, grp.items.length);
                for (var idx = 0; idx < visibleCount; idx++) {
                    _appendEntryRow(grp.items[idx]);
                }
                if (grp.items.length > visibleCount) {
                    timesheetModel.append({
                        'itemType': "loadMoreGroup",
                        'groupKey': grp.groupKey,
                        'groupTitle': "",
                        'groupCount': grp.items.length - visibleCount,
                        'groupTotalHours': "0:00",
                        'isExpanded': true,
                        'remainingCount': grp.items.length - visibleCount,
                        'name': "",
                        'id': -1,
                        'instance': "",
                        'account_id': -1,
                        'project': "",
                        'spentHours': "0:00",
                        'quadrant': "Do",
                        'task': "",
                        'date': "",
                        'user': "",
                        'status': "",
                        'activetimer': false,
                        'color_pallet': 0,
                        'has_draft': 0
                    });
                }
            }
        }
    }

    function toggleGroupExpanded(groupKey) {
        var next = Object.assign({}, expandedGroups);
        next[groupKey] = (next[groupKey] === false);
        expandedGroups = next;
        _rebuildGroupedModel();
    }

    function loadMoreInGroup(groupKey) {
        var next = Object.assign({}, groupPageLimits);
        next[groupKey] = (next[groupKey] || pageSize) + pageSize;
        groupPageLimits = next;
        _rebuildGroupedModel();
    }

    function _doLoadTimesheets() {
        var rawAccountId = selectedAccountId;
        var filterAccountId = parseInt(rawAccountId, 10);
        if (isNaN(filterAccountId)) filterAccountId = -1;
        if (currentFilter === undefined || currentFilter === null || String(currentFilter) === "") {
            currentFilter = "all";
        }

        var bounds = filterPanel.currentDateBounds();
        var res = Model.queryTimesheets({
            accountId: filterAccountId,
            status: currentFilter,
            taskOdooRecordId: (filterByTask && taskOdooRecordId > 0) ? taskOdooRecordId : -1,
            taskAccountId: (filterByTask && taskOdooRecordId > 0) ? taskAccountId : -1,
            onlyMyTimesheets: filterPanel.onlyMyTimesheets,
            startDate: bounds.startDate,
            endDate: bounds.endDate,
            searchQuery: currentSearchQuery,
            groupBy: filterPanel.groupBy,
            limit: pageSize,
            offset: currentOffset
        });

        filterPanel.totalCount = res.totalCount;
        filterPanel.totalHours = res.totalHours;

        if (filterPanel.groupBy !== "none") {
            groupedResultCache = res.groups || [];
            var nextExpanded = Object.assign({}, expandedGroups);
            var expandAllByDefault = (res.totalCount <= 25 || groupedResultCache.length <= 1);
            for (var g = 0; g < groupedResultCache.length; g++) {
                var key = groupedResultCache[g].groupKey;
                if (nextExpanded[key] === undefined) {
                    nextExpanded[key] = expandAllByDefault || (g === 0);
                }
            }
            expandedGroups = nextExpanded;
            hasMoreItems = false;
            _rebuildGroupedModel();
        } else {
            groupedResultCache = [];
            var items = res.items || [];
            for (var i = 0; i < items.length; i++) {
                _appendEntryRow(items[i]);
            }
            hasMoreItems = res.hasMore;
        }

        hasLoaded = true;
        isLoading = false;
        isLoadingMore = false;
    }

    // Function to load more items for infinite scroll
    function loadMoreTimesheets() {
        if (isLoadingMore || !hasMoreItems) return;
        isLoadingMore = true;
        currentOffset += pageSize;
        //console.log("Loading more timesheets, offset:", currentOffset);
        _doLoadTimesheets();
    }

    ListView {
        id: timesheetlist
        anchors.top: filterPanel.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: units.gu(0.5)
        model: timesheetModel
        clip: true

        footer: LoadMoreFooter {
            visible: filterPanel.groupBy === "none"
            isLoading: isLoadingMore
            hasMore: hasMoreItems && filterPanel.groupBy === "none"
            onLoadMore: loadMoreTimesheets()
        }

        onAtYEndChanged: {
            if (timesheetlist.atYEnd && filterPanel.groupBy === "none" && !isLoadingMore && !isLoading && hasMoreItems) {
                loadMoreTimesheets();
            }
        }

        delegate: Item {
            id: rowWrapper
            width: ListView.view ? ListView.view.width : timesheetlist.width
            height: delegateLoader.item ? delegateLoader.item.height : 0

            Loader {
                id: delegateLoader
                width: rowWrapper.width
                sourceComponent: model.itemType === "groupHeader"
                    ? groupHeaderComponent
                    : (model.itemType === "loadMoreGroup" ? loadMoreGroupComponent : cardComponent)
            }

            Component {
                id: groupHeaderComponent
                TimesheetGroupHeader {
                    width: rowWrapper.width
                    groupKey: model.groupKey
                    groupTitle: model.groupTitle
                    itemCount: model.groupCount
                    totalHours: model.groupTotalHours
                    groupBy: filterPanel.groupBy
                    isExpanded: model.isExpanded
                    onToggled: function(key) {
                        timesheets.toggleGroupExpanded(key);
                    }
                }
            }

            Component {
                id: loadMoreGroupComponent
                Item {
                    width: rowWrapper.width
                    height: units.gu(4.6)

                    Rectangle {
                        anchors.fill: parent
                        anchors.leftMargin: units.gu(2)
                        anchors.rightMargin: units.gu(2)
                        anchors.topMargin: units.gu(0.4)
                        anchors.bottomMargin: units.gu(0.4)
                        radius: units.gu(0.8)
                        color: filterPanel.isDark ? "#2C2C2E" : "#F2F2F7"

                        Label {
                            anchors.centerIn: parent
                            text: i18n.dtr("ubtms", "Show more (%1 remaining)").arg(model.remainingCount)
                            color: LomiriColors.blue
                            font.bold: true
                            font.pixelSize: units.gu(1.4)
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: timesheets.loadMoreInGroup(model.groupKey)
                        }
                    }
                }
            }

            Component {
                id: cardComponent
                Item {
                    width: rowWrapper.width
                    height: entryCard.height

                    TimeSheetDetailsCard {
                        id: entryCard
                        width: parent.width
                        name: model.name
                        instance: model.instance
                        accountId: model.account_id
                        project: model.project
                        spentHours: model.spentHours
                        date: model.date || ""
                        quadrant: model.quadrant
                        task: model.task
                        recordId: model.id
                        user: model.user
                        status: model.status
                        timer_on: model.activetimer
                        colorPallet: model.color_pallet
                        hasDraft: model.has_draft === 1

                        onEditRequested: {
                            apLayout.addPageToNextColumn(timesheets, Qt.resolvedUrl("Timesheet.qml"), {
                                "recordid": model.id,
                                "isReadOnly": false
                            });
                        }
                        onViewRequested: {
                            apLayout.addPageToNextColumn(timesheets, Qt.resolvedUrl("Timesheet.qml"), {
                                "recordid": model.id,
                                "isReadOnly": true
                            });
                        }
                        onDeleteRequested: {
                            var result = Model.markTimesheetAsDeleted(model.id);
                            if (!result.success) {
                                notifPopup.open("Error", result.message, "error");
                            } else {
                                notifPopup.open("Deleted", result.message, "success");
                                fetch_timesheets_list();
                            }
                        }
                        onRefresh: {
                            fetch_timesheets_list();
                        }
                    }
                }
            }
        }
    }

    EmptyState {
        anchors.centerIn: timesheetlist
        visible: timesheetModel.count === 0 && !isLoading
        iconName: "alarm-clock"
        title: i18n.dtr("ubtms", "No timesheets")
        subtitle: timesheets.hasAnyFilterOrSearch
            ? i18n.dtr("ubtms", "Try adjusting your search or active filters.")
            : i18n.dtr("ubtms", "Log work hours by creating a new timesheet.")
        actionText: timesheets.hasAnyFilterOrSearch
            ? i18n.dtr("ubtms", "Clear filters")
            : i18n.dtr("ubtms", "New Timesheet")
        onActionTriggered: {
            if (timesheets.hasAnyFilterOrSearch) {
                filterPanel.resetOdooFilters();
            } else {
                fabMenu.menuItemSelected(0);
            }
        }
    }

    DialerMenu {
        id: fabMenu
        anchors.fill: parent
        z: 9999
        menuModel: [
            {
                label: i18n.dtr("ubtms", "Create Timesheet"),
                iconName: "alarm-clock"
            }
        ]
        onMenuItemSelected: {
            if (index === 0) {
                timesheets.createNewTimesheet();
            }
        }
    }

    onVisibleChanged: {
        if (visible) {
            // Update navigation tracking when Timesheet_Page becomes visible
            Global.setLastVisitedPage("Timesheet_Page");

            fetch_timesheets_list();
        }
    }

    // Update default account when it changes in settings
    Component.onCompleted: {
        // selectedAccountId is already bound to accountPicker.selectedAccountId;
        // defer fetching list rows until onVisibleChanged.
        currentFilter = "all";
    }

    // Loading indicator overlay
    LoadingIndicator {
        anchors.fill: parent
        overlayMode: false
        visible: isLoading
        message: i18n.dtr("ubtms", "Loading timesheets...")
    }
}
