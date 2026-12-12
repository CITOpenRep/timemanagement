.pragma library

var _menuItems = [
    { textKey: "Dashboard", iconName: "home", iconColor: "#3498db", pageUrl: "features/dashboard/pages/Dashboard.qml", pageNum: 0 },
    { textKey: "Timesheet", iconName: "alarm-clock", iconColor: "#e67e22", pageUrl: "features/timesheets/pages/Timesheet_Page.qml", pageNum: 1 },
    { textKey: "Activities", iconName: "calendar", iconColor: "#e74c3c", pageUrl: "features/activities/pages/Activity_Page.qml", pageNum: 2 },
    { textKey: "My Tasks", iconName: "scope-manager", iconColor: "#2ecc71", pageUrl: "features/tasks/pages/MyTasksPage.qml", pageNum: 3 },
    { textKey: "All Tasks", iconName: "view-list-symbolic", iconColor: "#1abc9c", pageUrl: "features/tasks/pages/Task_Page.qml", pageNum: 3 },
    { textKey: "Projects", iconName: "folder-symbolic", iconColor: "#9b59b6", pageUrl: "features/projects/pages/Project_Page.qml", pageNum: 4 },
    { textKey: "Project Updates", iconName: "history", iconColor: "#f39c12", pageUrl: "features/updates/pages/Updates_Page.qml", pageNum: 5 },
    { textKey: "Unsaved Drafts", iconName: "edit", iconColor: "#e67e22", pageUrl: "app/pages/DraftsPage.qml", pageNum: 8 },
    { textKey: "About Us", iconName: "info", iconColor: "#2980b9", pageUrl: "app/pages/AboutPage.qml", pageNum: 7 },
    { textKey: "Settings", iconName: "settings", iconColor: "#7f8c8d", pageUrl: "features/settings/pages/Settings_Page.qml", pageNum: 6, showDivider: false }
];

var _deepLinkPages = {
    "Task": "features/tasks/pages/Tasks.qml",
    "Activity": "features/activities/pages/Activities.qml",
    "ProjectUpdate": "features/updates/pages/Updates.qml",
    "Project": "features/projects/pages/Projects.qml",
    "Timesheet": "features/timesheets/pages/Timesheet.qml"
};

function menuItems() {
    return _menuItems.slice(0);
}

function resolvePageKey(pageNum, pageUrl) {
    if (pageNum === 0)
        return "dashboard";
    if (pageNum === 1)
        return "timesheet_list";
    if (pageNum === 2)
        return "activity";
    if (pageNum === 3)
        return String(pageUrl || "").indexOf("MyTasks") === -1 ? "task" : "my_tasks";
    if (pageNum === 4)
        return "project";
    if (pageNum === 5)
        return "updates";
    if (pageNum === 6)
        return "settings";
    if (pageNum === 7)
        return "about";
    if (pageNum === 8)
        return "drafts";
    return "dynamic";
}

function pageUrlForNavType(navType) {
    return _deepLinkPages[navType] || "";
}
