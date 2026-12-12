import QtQuick 2.6
import Lomiri.Components 1.3
import QtQuick.Window 2.2
import QtQuick.Layouts 1.11
import "../"
import "navigation" as AppNavigation
import "pages" as AppPages
import "../features/activities/pages" as ActivityPages
import "../features/dashboard/pages" as DashboardPages
import "../features/projects/pages" as ProjectPages
import "../features/settings/pages" as SettingsPages
import "../features/tasks/pages" as TaskPages
import "../features/timesheets/pages" as TimesheetPages
import "../features/updates/pages" as UpdatePages
import "navigation/NavigationRoutes.js" as NavigationRoutes
import "../../models/logger.js" as Logger

AdaptivePageLayout {
    id: apLayout

    property var rootApp
    property var globalDrawer
    property var navigationController
    property bool userCollapsedPreference: false
    readonly property bool canCollapse: columns > 1
    readonly property bool menuCollapsed: canCollapse && userCollapsedPreference

    function toggleMenuCollapsed() {
        userCollapsedPreference = !userCollapsedPreference;
    }

    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom

    property bool isMultiColumn: true
    property Page currentPage: dashboard_page
    property Page thirdPage: dashboard_page2
    property alias dashboardPage: dashboard_page
    property string currentMenuPageUrl: "features/dashboard/pages/Dashboard.qml"

    primaryPage: dashboard_page

    function openGlobalDrawer() {
        if (typeof globalDrawer !== "undefined") {
            globalDrawer.open();
        }
    }

    layouts: [
        PageColumnsLayout {
            when: width > units.gu(80) && width < units.gu(130)

            PageColumn {
                minimumWidth: apLayout.menuCollapsed ? units.gu(8) : units.gu(30)
                maximumWidth: apLayout.menuCollapsed ? units.gu(8) : units.gu(50)
                preferredWidth: apLayout.menuCollapsed ? units.gu(8) : (width > units.gu(90) ? units.gu(20) : units.gu(15))
            }

            PageColumn {
                minimumWidth: units.gu(50)
                maximumWidth: units.gu(80)
                preferredWidth: units.gu(80)
            }
        },

        PageColumnsLayout {
            when: width >= units.gu(130)

            PageColumn {
                minimumWidth: apLayout.menuCollapsed ? units.gu(8) : units.gu(30)
                maximumWidth: apLayout.menuCollapsed ? units.gu(8) : units.gu(50)
                preferredWidth: apLayout.menuCollapsed ? units.gu(8) : units.gu(40)
            }

            PageColumn {
                minimumWidth: units.gu(70)
                maximumWidth: units.gu(100)
                preferredWidth: units.gu(80)
            }

            PageColumn {
                fillWidth: true
            }
        }
    ]

    AppNavigation.MenuPage {
        id: menu_page
        navigationController: apLayout.navigationController
    }

    DashboardPages.Dashboard {
        id: dashboard_page

        Connections {
            target: rootApp
            onAccountDataRefreshRequested: function (accountId) {
                if (dashboard_page.visible && typeof dashboard_page.refreshData === "function") {
                    dashboard_page.refreshData();
                }
            }
        }
    }

    DashboardPages.Dashboard2 {
        id: dashboard_page2

        Connections {
            target: rootApp
            onAccountDataRefreshRequested: function (accountId) {
                Logger.debug("AppLayout", "Refreshing Dashboard2 data for account:", accountId)
                if (dashboard_page2.visible && typeof dashboard_page2.refreshData === "function") {
                    dashboard_page2.refreshData();
                }
            }
        }
    }

    TimesheetPages.Timesheet {
        id: timesheet_page

        Connections {
            target: rootApp
            onAccountDataRefreshRequested: function (accountId) {
                Logger.debug("AppLayout", "Refreshing Timesheet data for account:", accountId)
                if (timesheet_page.visible && typeof timesheet_page.refreshData === "function") {
                    timesheet_page.refreshData();
                }
            }
        }
    }

    ActivityPages.Activity_Page {
        id: activity_page

        Connections {
            target: rootApp
            onAccountDataRefreshRequested: function (accountId) {
                Logger.debug("AppLayout", "Refreshing Activity data for account:", accountId)
                if (activity_page.visible && typeof activity_page.get_activity_list === "function") {
                    activity_page.get_activity_list();
                }
            }
        }
    }

    TaskPages.Task_Page {
        id: task_page

        Connections {
            target: rootApp
            onAccountDataRefreshRequested: function (accountId) {
                Logger.debug("AppLayout", "Refreshing Task data for account:", accountId)
                if (task_page.visible && typeof task_page.getTaskList === "function") {
                    task_page.getTaskList(task_page.currentFilter || "today", "");
                }
            }
        }
    }

    TaskPages.MyTasksPage {
        id: my_tasks_page

        Connections {
            target: rootApp
            onAccountDataRefreshRequested: function(accountId) {
                Logger.debug("AppLayout", "Refreshing My Tasks data for account:", accountId)
                if (my_tasks_page.visible && typeof my_tasks_page.refreshData === "function") {
                    my_tasks_page.refreshData();
                }
            }
        }
    }

    ProjectPages.Project_Page {
        id: project_page

        Connections {
            target: rootApp
            onAccountDataRefreshRequested: function (accountId) {
                Logger.debug("AppLayout", "Refreshing Project data for account:", accountId)
                if (project_page.visible && project_page.projectlist && typeof project_page.projectlist.refresh === "function") {
                    project_page.projectlist.refresh();
                }
            }
        }
    }

    UpdatePages.Updates_Page {
        id: updates_page
    }

    AppPages.AboutPage {
        id: aboutus_page
    }

    AppPages.DraftsPage {
        id: drafts_page
    }

    SettingsPages.Settings_Page {
        id: settings_page
    }

    TimesheetPages.Timesheet_Page {
        id: timesheet_list

        Connections {
            target: rootApp
            onAccountDataRefreshRequested: function (accountId) {
                Logger.debug("AppLayout", "Refreshing Timesheet List data for account:", accountId)
                if (timesheet_list.visible && typeof timesheet_list.fetch_timesheets_list === "function") {
                    timesheet_list.fetch_timesheets_list();
                }
            }
        }
    }

    function setFirstScreen() {
        if (rootApp && !rootApp.init) {
            return;
        }

        switch (columns) {
        case 1:
            primaryPage = dashboard_page;
            currentPage = dashboard_page;
            currentMenuPageUrl = "features/dashboard/pages/Dashboard.qml";
            break;
        case 2:
            primaryPage = menu_page;
            currentPage = dashboard_page;
            currentMenuPageUrl = "features/dashboard/pages/Dashboard.qml";
            addPageToNextColumn(primaryPage, currentPage);
            break;
        case 3:
            primaryPage = menu_page;
            currentPage = dashboard_page;
            currentMenuPageUrl = "features/dashboard/pages/Dashboard.qml";
            addPageToNextColumn(primaryPage, currentPage);
            addPageToNextColumn(currentPage, thirdPage);
            break;
        }

        init = false;

        if (systemIntegration.pendingNavigation) {
            Logger.debug("AppLayout", "setFirstScreen: Pending navigation detected, scheduling with delay")
            systemIntegration.startDelayedNavigation();
        }
    }

    function setPageGlobal(url, pageNum) {
        var targetPage = null;
        var pageKey = NavigationRoutes.resolvePageKey(pageNum, url);

        if (pageKey === "dashboard")
            targetPage = dashboard_page;
        else if (pageKey === "timesheet_list")
            targetPage = timesheet_list || timesheet_page;
        else if (pageKey === "activity")
            targetPage = activity_page;
        else if (pageKey === "task")
            targetPage = task_page;
        else if (pageKey === "my_tasks")
            targetPage = my_tasks_page;
        else if (pageKey === "project")
            targetPage = project_page;
        else if (pageKey === "updates")
            targetPage = updates_page;
        else if (pageKey === "settings")
            targetPage = settings_page;
        else if (pageKey === "about")
            targetPage = aboutus_page;
        else if (pageKey === "drafts")
            targetPage = drafts_page;

        if (targetPage !== null) {
            apLayout.currentPage = targetPage;
        }

        currentMenuPageUrl = url;

        if (apLayout.columns === 1) {
            if (targetPage !== null) {
                if (apLayout.primaryPage === targetPage) {
                    if (typeof apLayout.removePages === "function") {
                        apLayout.removePages(targetPage);
                    }
                } else {
                    apLayout.primaryPage = targetPage;
                }
            } else {
                if (apLayout.primaryPage !== dashboard_page) {
                    apLayout.primaryPage = dashboard_page;
                } else if (typeof apLayout.removePages === "function") {
                    apLayout.removePages(dashboard_page);
                }

                apLayout.addPageToCurrentColumn(dashboard_page, Qt.resolvedUrl("../" + url));
            }
        } else {
            apLayout.primaryPage = menu_page;
            if (targetPage !== null) {
                apLayout.addPageToNextColumn(menu_page, targetPage);
            } else {
                apLayout.addPageToNextColumn(menu_page, Qt.resolvedUrl("../" + url));
            }
        }

        setCurrentPage(pageNum, url);

        if (globalDrawer) {
            globalDrawer.close();
        }
    }

    function setCurrentPage(page, url) {
        Logger.debug("AppLayout", "Setting current page to:", page)
        switch (page) {
        case 0:
            currentPage = dashboard_page;
            thirdPage = dashboard_page2;
            if (apLayout.columns === 3) {
                apLayout.addPageToNextColumn(currentPage, thirdPage);
            }
            break;
        case 1:
            currentPage = timesheet_list || timesheet_page;
            thirdPage = null;
            break;
        case 2:
            currentPage = activity_page;
            thirdPage = null;
            break;
        case 3:
            currentPage = String(url || "").indexOf("MyTasks") >= 0 ? my_tasks_page : task_page;
            thirdPage = null;
            break;
        case 4:
            currentPage = project_page;
            thirdPage = null;
            break;
        case 5:
            currentPage = updates_page;
            thirdPage = null;
            break;
        case 6:
            currentPage = settings_page;
            thirdPage = null;
            break;
        case 7:
            currentPage = aboutus_page;
            thirdPage = null;
            break;
        case 8:
            currentPage = drafts_page;
            thirdPage = null;
            break;
        }
    }

    onColumnsChanged: {
        Logger.debug("AppLayout", "Layout columns changed to:", columns)
        if (init === false) {
            var targetCols = columns;
            Qt.callLater(function () {
                if (apLayout.columns !== targetCols)
                    return;

                switch (targetCols) {
                case 1:
                    if (currentPage) {
                        primaryPage = currentPage;
                    } else {
                        primaryPage = dashboard_page;
                    }
                    break;
                case 2:
                    primaryPage = menu_page;
                    if (currentPage && currentPage !== menu_page) {
                        addPageToNextColumn(menu_page, currentPage);
                    }
                    break;
                case 3:
                    primaryPage = menu_page;
                    if (currentPage && currentPage !== menu_page) {
                        addPageToNextColumn(menu_page, currentPage);
                    }
                    if (currentPage && thirdPage && thirdPage !== currentPage && thirdPage !== menu_page) {
                        addPageToNextColumn(currentPage, thirdPage);
                    }
                    break;
                }
            });
        }
    }

    function reloadApplication() {
        try {
            if (typeof apLayout.removePages === "function") {
                apLayout.removePages(apLayout.primaryPage);
            }

            apLayout.primaryPage = dashboard_page;
            apLayout.currentPage = dashboard_page;
            apLayout.thirdPage = dashboard_page2;

            rootApp.init = true;

            Qt.callLater(function () {
                try {
                    apLayout.setFirstScreen();
                    Qt.callLater(function () {
                        refreshAppData();
                    });
                } catch (layoutError) {
                    Logger.error("AppLayout", "ERROR during setFirstScreen():", layoutError)
                    refreshAppData();
                }
            });
        } catch (e) {
            Logger.error("AppLayout", "ERROR during application reload:", e)
            refreshAppData();
        }
        Logger.debug("AppLayout", "Full application reload completed")
    }

    function refreshAppData() {
        if (dashboard_page && typeof dashboard_page.refreshData === "function") {
            dashboard_page.refreshData();
        }
        if (dashboard_page2 && typeof dashboard_page2.refreshData === "function") {
            dashboard_page2.refreshData();
        }
        if (timesheet_list && typeof timesheet_list.fetch_timesheets_list === "function") {
            timesheet_list.fetch_timesheets_list();
        }
        if (timesheet_page && typeof timesheet_page.refreshData === "function") {
            timesheet_page.refreshData();
        }
        if (activity_page && typeof activity_page.get_activity_list === "function") {
            activity_page.get_activity_list();
        }
        if (task_page && typeof task_page.getTaskList === "function") {
            task_page.getTaskList(task_page.currentFilter || "today", "");
        }
        if (my_tasks_page && typeof my_tasks_page.refreshData === "function") {
            my_tasks_page.refreshData();
        }
        if (project_page && project_page.projectlist && typeof project_page.projectlist.refresh === "function") {
            project_page.projectlist.refresh();
        }
        Qt.callLater(function () {
            forceAllPagesUIRefresh();
        });
    }

    function forceAllPagesUIRefresh() {
        if (timesheet_list && timesheet_list.timesheetlist) {
            timesheet_list.timesheetlist.forceLayout();
        }
        if (task_page && task_page.tasklist) {
            task_page.tasklist.forceLayout();
        }
        if (project_page && project_page.projectlist) {
            project_page.projectlist.forceLayout();
        }
        if (activity_page && activity_page.activitylist) {
            activity_page.activitylist.forceLayout();
        }
    }
}