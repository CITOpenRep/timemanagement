import QtQuick 2.7
import QtQuick.Controls 2.2
import Lomiri.Components 1.3
import "../../../models/accounts.js" as Accounts
import "../../../models/project.js" as Project
import "../../../models/task.js" as Task
import QtQml 2.7
import ".."

Rectangle {
    id: workItemSelector
    width: parent ? parent.width : Screen.width
    height: contentColumn.implicitHeight
    color: "transparent"

    // External API remains unchanged
    property bool showAccountSelector: true
    property bool showProjectSelector: true
    property bool showSubProjectSelector: true
    property bool showTaskSelector: true
    property bool showSubTaskSelector: true
    property bool showAssigneeSelector: true
    property bool enableMultipleAssignees: false  // When true, shows MultiAssigneeSelector instead of single assignee

    property bool readOnly: false
    property bool restrictAccountToLocalOnly: false  // When true, only show local account for new project creation

    // Add flag to prevent auto-loading when deferred loading is planned
    property bool deferredLoadingPlanned: false

    // Add counter to track when all deferred loading is complete
    property int deferredLoadingCounter: 0
    property int expectedDeferredLoads: 0
    property var taskSelectorCacheByAccount: ({})

    // Watch for readOnly property changes and update all selectors
    onReadOnlyChanged: {
        updateAllSelectorStates();
    }

    function updateAllSelectorStates() {

        if (account_component) {
            // Special handling for account selector when restricted to local only
            if (restrictAccountToLocalOnly && !readOnly) {
                account_component.setEnabled(true);
            } else {
                account_component.setEnabled(!readOnly && account_component.modelData.length > 1);
            }
        }
        if (project_component) {
            // For deferred loading (editing existing records), enable if has data
            var shouldEnableProject = false;
            if (deferredLoadingPlanned && !readOnly && project_component.modelData.length > 1) {
                shouldEnableProject = true;
            } else if (restrictAccountToLocalOnly && currentState === "Init") {
                shouldEnableProject = false;
            } else {
                shouldEnableProject = !readOnly && project_component.modelData.length > 1;
            }
            project_component.setEnabled(shouldEnableProject);
        }
        if (subproject_compoent) {
            var shouldEnableSubproject = !readOnly && subproject_compoent.modelData.length > 1;
            if (deferredLoadingPlanned && !readOnly && subproject_compoent.modelData.length > 1) {
                shouldEnableSubproject = true;
            }
            subproject_compoent.setEnabled(shouldEnableSubproject);
        }
        if (task_component) {
            var shouldEnableTask = !readOnly && task_component.modelData.length > 1;
            if (deferredLoadingPlanned && !readOnly && task_component.modelData.length > 1) {
                shouldEnableTask = true;
            }
            task_component.setEnabled(shouldEnableTask);
        }
        if (subtask_component) {
            var shouldEnableSubtask = !readOnly && subtask_component.modelData.length > 1;
            if (deferredLoadingPlanned && !readOnly && subtask_component.modelData.length > 1) {
                shouldEnableSubtask = true;
            }
            subtask_component.setEnabled(shouldEnableSubtask);
        }
        if (assignee_component) {
            var shouldEnableAssignee = false;
            if (deferredLoadingPlanned && !readOnly && assignee_component.modelData.length > 1) {
                shouldEnableAssignee = true;
            } else if (restrictAccountToLocalOnly && currentState === "Init") {
                shouldEnableAssignee = false;
            } else {
                shouldEnableAssignee = !readOnly && assignee_component.modelData.length > 1;
            }
            assignee_component.setEnabled(shouldEnableAssignee);
        }

        // Handle MultiAssigneeSelector enabling
        if (multiAssignee_component && enableMultipleAssignees) {
            var shouldEnableMultiAssignee = false;
            if (deferredLoadingPlanned && !readOnly && multiAssignee_component.availableAssignees.length > 0) {
                shouldEnableMultiAssignee = true;
            } else if (restrictAccountToLocalOnly && currentState === "Init") {
                shouldEnableMultiAssignee = false;
            } else {
                shouldEnableMultiAssignee = !readOnly && multiAssignee_component.availableAssignees.length > 0;
            }
            multiAssignee_component.setEnabled(shouldEnableMultiAssignee);
        }
    }

    // Timer to handle delayed state updates on real devices
    Timer {
        id: stateUpdateTimer
        interval: 20 // 200ms delay should be sufficient for real devices
        repeat: false
        onTriggered: {
            updateAllSelectorStates();
            // Reset deferredLoadingPlanned flag after states are updated
            if (deferredLoadingPlanned) {
                deferredLoadingPlanned = false;
            }
        }
    }

    property string accountLabelText: i18n.dtr("ubtms", "Account")
    property string projectLabelText: i18n.dtr("ubtms", "Project")
    property string subProjectLabelText: i18n.dtr("ubtms", "Subproject")
    property string taskLabelText: i18n.dtr("ubtms", "Task")
    property string subTaskLabelText: i18n.dtr("ubtms", "Subtask")
    property string assigneeLabelText: i18n.dtr("ubtms", "Assignee")

    signal stateChanged(string newState, var data)
    signal multiAssigneesChanged(var assignees)

    // Selected IDs
    property alias selectedAccountId: account_component.selectedId
    property int selectedProjectId: -1
    property int selectedSubProjectId: -1
    property int selectedTaskId: -1
    property int selectedSubTaskId: -1
    property int selectedAssigneeId: -1

    property string currentState: "Init"

    //The model for each selector
    property var selectorModelMap: {
        "Account": [],
        "Project": [],
        "Subproject": [],
        "Task": [],
        "Subtask": [],
        "Assignee": []
    }

    function transitionTo(newState, data) {
        currentState = newState;
        stateChanged(newState, data);
    }

    function handleSelection(id, name, selectorType) {
        let payload = {
            id: id,
            name: name
        };
        if (selectorType === "Account") {
            selectedAccountId = id;
            transitionTo("AccountSelected", payload);
        } else if (selectorType === "Project") {
            selectedProjectId = id;
            
            // Clear child selections when project changes
            if (subproject_compoent) {
                subproject_compoent.selectedId = -1;
                subproject_compoent.update_label("Select");
            }
            if (task_component) {
                task_component.selectedId = -1;
                task_component.update_label("Select");
            }
            if (subtask_component) {
                subtask_component.selectedId = -1;
                subtask_component.update_label("Select");
            }
            
            transitionTo("ProjectSelected", payload);
        } else if (selectorType === "Subproject") {
            if (id !== -1) {
                selectedSubProjectId = id;
                transitionTo("SubprojectSelected", payload);
            } else {
                selectedSubProjectId = project_component.selectedId;
                transitionTo("ProjectSelected", payload);
            }
        } else if (selectorType === "Task" || selectorType === taskLabelText) {
            // Match both "Task" and custom taskLabelText (e.g., "Parent Task")
            selectedTaskId = id;
            
            // Clear child selections when task changes
            if (subtask_component) {
                subtask_component.selectedId = -1;
                subtask_component.update_label("Select");
            }
            selectedSubTaskId = -1;
            
            transitionTo("TaskSelected", payload);
        } else if (selectorType === "Subtask") {
            if (id !== -1) {
                selectedSubTaskId = id;
                transitionTo("SubtaskSelected", payload);
            } else {
                selectedSubTaskId = -1;
                transitionTo("TaskSelected", payload);
            }
        } else if (selectorType === "Assignee") {
            selectedAssigneeId = id;
            transitionTo("AssigneeSelected", payload);
        }
    }

    //Functions to populate the models starts here
    function finalizeLoading(selectorType, component, list, default_id, default_name, selectedId, transitionState) {

        selectorModelMap[selectorType] = list;
        component.modelData = list;

        // Always set the selection first
        if (selectedId !== -1 && list.length > 1) {
            component.applyDeferredSelection(default_id);
        }

        // Track completion of deferred loading
        if (deferredLoadingPlanned) {
            deferredLoadingCounter++;

            // If all expected loads are complete, trigger state update
            if (deferredLoadingCounter >= expectedDeferredLoads) {
                stateUpdateTimer.start();
            }
        } else {
            // For non-deferred loading, use standard enable logic
            var shouldEnable = !readOnly && list.length > 1;
            component.setEnabled(shouldEnable);
        }
    }

    function deferredLoadExistingRecordSet(accountId, projectId, subProjectId, taskId, subTaskId, assigneeId) {

        // Set flag to prevent auto-loading and reset counters
        deferredLoadingPlanned = true;
        deferredLoadingCounter = 0;
        expectedDeferredLoads = 0;

        // Count expected loads
        if (showAccountSelector && accountId !== -1)
            expectedDeferredLoads++;
        if (showProjectSelector && accountId !== -1)
            expectedDeferredLoads++; // Projects
        if (showSubProjectSelector && accountId !== -1 && projectId !== -1)
            expectedDeferredLoads++; // Subprojects
        if (showTaskSelector && accountId !== -1 && (projectId !== -1 || subProjectId !== -1))
            expectedDeferredLoads++; // Tasks
        if (showSubTaskSelector && accountId !== -1 && taskId !== -1)
            expectedDeferredLoads++; // Subtasks
        if (showAssigneeSelector && accountId !== -1)
            expectedDeferredLoads++; // Assignees


        if (showAccountSelector && accountId !== -1) {
            loadAccounts(accountId);
        }

        // Load Projects under account with selected projectId
        if (showProjectSelector && accountId !== -1) {
            loadProjects(accountId, projectId);
        }

        // Load Subprojects under project with selected subProjectId
        if (showSubProjectSelector && accountId !== -1 && projectId !== -1) {
            loadSubProjects(accountId, projectId, subProjectId);
        }

        // Load Tasks under project/subproject with selected taskId
        if (showTaskSelector && accountId !== -1 && (projectId !== -1 || subProjectId !== -1)) {
            // Use subproject ID if available, otherwise use project ID
            var parentIdForTasks = subProjectId !== -1 ? subProjectId : projectId;
            loadTasks(accountId, parentIdForTasks, taskId);
        }

        // Load Subtasks under task with selected subTaskId
        if (showSubTaskSelector && accountId !== -1 && taskId !== -1) {
            loadSubTasks(accountId, taskId, subTaskId);
        }

        // Load Assignees with selected assigneeId
        if (showAssigneeSelector && accountId !== -1) {
            loadAssignees(accountId, assigneeId);

            // Also load assignees for MultiAssigneeSelector if enabled
            if (enableMultipleAssignees && multiAssignee_component) {
                multiAssignee_component.loadAssignees(accountId);
            }
        }

        // Fallback timer in case something goes wrong with counting
        fallbackTimer.start();
    }

    // Fallback timer for real device compatibility
    Timer {
        id: fallbackTimer
        interval: 1000 // 1 second fallback
        repeat: false
        onTriggered: {
            if (deferredLoadingPlanned) {
                updateAllSelectorStates();
                deferredLoadingPlanned = false;
            }
        }
    }

    function getIds() {
        function normalize(id) {
            return id === -1 ? null : id;
        }

        var result = {
            account_id: normalize(account_component.selectedId),
            project_id: normalize(project_component.selectedId),
            subproject_id: normalize(subproject_compoent.selectedId),
            task_id: normalize(task_component.selectedId),
            subtask_id: normalize(subtask_component.selectedId),
            assignee_id: normalize(assignee_component.selectedId)
        };

        // Add multiple assignees if multi-assignee mode is enabled
        if (enableMultipleAssignees && multiAssignee_component) {
            result.multiple_assignees = multiAssignee_component.getSelectedAssignees();
            result.assignee_ids = multiAssignee_component.getSelectedAssigneeIds();
        }

        return result;
    }

    // Public function to set multiple assignees
    function setMultipleAssignees(assignees) {
        if (enableMultipleAssignees && multiAssignee_component) {
            multiAssignee_component.setSelectedAssignees(assignees);
        }
    }

    // Public function to get multiple assignees
    function getMultipleAssignees() {
        if (enableMultipleAssignees && multiAssignee_component) {
            return multiAssignee_component.getSelectedAssignees();
        }
        return [];
    }

    //load accounts
    function loadAccounts(selectedId = -1) {
        let default_id;
        if (selectedId === -1) {
            // When restricted to local only, always default to local account (id === 0)
            if (restrictAccountToLocalOnly) {
                default_id = 0;
            } else {
                default_id = Accounts.getDefaultAccountId();
            }
        } else {
            default_id = selectedId;
        }

        let default_name = "";
        const accounts = Accounts.getAccountsList();
        let accountList = [];

        for (let i = 0; i < accounts.length; i++) {
            // If restrictAccountToLocalOnly is true, only include local account (id === 0)
            if (restrictAccountToLocalOnly && accounts[i].id !== 0) {
                continue;
            }

            if (accounts[i].id === default_id) {
                default_name = accounts[i].name;
            }
            accountList.push({
                id: accounts[i].id,
                name: accounts[i].name,
                database: accounts[i].database,
                link: accounts[i].link,
                username: accounts[i].username,
                is_default: accounts[i].is_default || 0
            });
        }

        // Fallback to the first available account if default_id was invalid/unmatched
        if (default_name === "" && accountList.length > 0) {
            default_id = accountList[0].id;
            default_name = accountList[0].name;
        }

        selectorModelMap["Account"] = accountList;
        account_component.modelData = accountList;
        account_component.applyDeferredSelection(default_id);

        // Special handling for account selector when restricted to local only
        if (restrictAccountToLocalOnly && !readOnly) {
            // Always enable account selector when restricted to show local account is selected
            account_component.setEnabled(true);
        } else {
            // Use standard logic: enable only if more than 1 option and not read-only
            account_component.setEnabled(!readOnly && accountList.length > 1);
        }

        // Only auto-select and trigger state transitions for new records (not during deferred loading)
        if (!deferredLoadingPlanned && (selectedId === -1 || default_id !== -1)) {
            transitionTo("AccountSelected", {
                id: default_id,
                name: default_name
            });
        }
    }

    //load projects
    function loadProjects(accountId, selectedId = -1) {
        // console.log("Loading projects for account:", accountId);

        const rawProjects = Project.getProjectsForAccount(accountId);
        let projectList = [];

        let default_id = -1;
        let default_name = "Select";

        // Always add default "Select"
        projectList.push({
            id: default_id,
            name: default_name,
            parent_id: null
        });

        // Build a set of all accessible project IDs to detect "orphan" child projects
        // An orphan child is a project whose parent_id points to a project the user doesn't have access to
        let accessibleProjectIds = new Set();
        for (let i = 0; i < rawProjects.length; i++) {
            let id = (accountId === 0) ? rawProjects[i].id : rawProjects[i].odoo_record_id;
            accessibleProjectIds.add(id);
        }

        for (let i = 0; i < rawProjects.length; i++) {
            let id = (accountId === 0) ? rawProjects[i].id : rawProjects[i].odoo_record_id;
            let name = rawProjects[i].name;
            let parentId = rawProjects[i].parent_id;

            // Include project in main list if:
            // 1. It's a root project (no parent), OR
            // 2. It's an "orphan" child - its parent is not in accessible projects list
            //    (This handles the case where user has access to child but not parent due to access rights)
            let isRootProject = (parentId === null || parentId === 0);
            let isOrphanChild = (parentId !== null && parentId !== 0 && !accessibleProjectIds.has(parentId));

            if (isRootProject || isOrphanChild) {
                // Add visual indicator for orphan child projects to show they are nested
                let displayName = isOrphanChild ? "↳ " + name : name;

                projectList.push({
                    id: id,
                    name: displayName,
                    parent_id: parentId,
                    isOrphanChild: isOrphanChild  // Flag for potential future use
                });

                if (selectedId === id) {
                    default_id = id;
                    default_name = displayName;
                }
            } else if (selectedId !== -1 && selectedId === id) {
                // Special case: if this project matches selectedId but is a sub-project,
                // still add it so it can be displayed (deferred loading scenario).
                // console.log("Warning: Selected project", id, "is a sub-project. Adding to list for display.");
                projectList.push({
                    id: id,
                    name: name,
                    parent_id: parentId
                });
                default_id = id;
                default_name = name;
            }
        }

        finalizeLoading("Project", project_component, projectList, default_id, default_name, selectedId, "ProjectSelected");
    }

    // Load subprojects for a given account and parent project
    function loadSubProjects(accountId, parentProjectId, selectedId = -1) {
        const rawProjects = Project.getProjectsForAccount(accountId);
        let subProjectList = [];

        // Always add default "No Subproject"
        subProjectList.push({
            id: -1,
            name: "Select",
            parent_id: null
        });

        let default_id = -1;
        let default_name = "Select";

        for (let i = 0; i < rawProjects.length; i++) {
            let id = (accountId === 0) ? rawProjects[i].id : rawProjects[i].odoo_record_id;
            let name = rawProjects[i].name;
            let parentId = rawProjects[i].parent_id;

            // Add only if this project is a child of the parentProjectId
            if (parentId === parentProjectId) {
                subProjectList.push({
                    id: id,
                    name: name,
                    parent_id: parentId
                });

                if (selectedId === id) {
                    default_id = id;
                    default_name = name;
                }
            } else if (selectedId !== -1 && selectedId === id) {
                // Special case: if this subproject matches selectedId but doesn't match current filter,
                // still add it so it can be displayed.
                //  console.log("Warning: Selected sub-project", id, "doesn't belong to current parent project", parentProjectId, ". Adding to list for display.");
                subProjectList.push({
                    id: id,
                    name: name,
                    parent_id: parentId
                });
                default_id = id;
                default_name = name;
            }
        }

        finalizeLoading("Subproject", subproject_compoent, subProjectList, default_id, default_name, selectedId, "SubprojectSelected");
    }

    function loadTasks(accountId, projectIdOrSubprojectId, selectedId = -1) {
        // console.log("Loading tasks for account:", accountId, "parentId (project/subproject):", projectIdOrSubprojectId, "selectedId:", selectedId);

        const rawTasks = taskSelectorCacheByAccount[accountId] || Task.getTaskSelectorDataForAccount(accountId);
        taskSelectorCacheByAccount[accountId] = rawTasks;
        let taskList = [];

        // Always add "No Task" entry
        taskList.push({
            id: -1,
            name: "Select",
            parent_id: null
        });

        let default_id = -1;
        let default_name = "Select";
        let filteredCount = 0;

        // Build a set of all accessible task IDs to detect "orphan" child tasks
        // An orphan child is a task whose parent_id points to a task the user doesn't have access to
        let accessibleTaskIds = new Set();
        for (let i = 0; i < rawTasks.length; i++) {
            // Use local id for local account, odoo_record_id for remote accounts
            let id = (accountId === 0) ? rawTasks[i].id : rawTasks[i].odoo_record_id;
            accessibleTaskIds.add(id);
        }

        for (let i = 0; i < rawTasks.length; i++) {
            // Use local id for local account, odoo_record_id for remote accounts
            let id = (accountId === 0) ? rawTasks[i].id : rawTasks[i].odoo_record_id;
            let name = rawTasks[i].name;
            let projectParentId = rawTasks[i].project_id;
            let subProjectParentId = rawTasks[i].sub_project_id;
            let parentId = rawTasks[i].parent_id;

            // Check if task belongs to the selected project/subproject
            let belongsToSelectedProject = (projectParentId === projectIdOrSubprojectId || subProjectParentId === projectIdOrSubprojectId);

            // Check if this is a root task (no parent task) or an orphan child task
            let isRootTask = (parentId === null || parentId === 0);
            let isOrphanChildTask = (parentId !== null && parentId !== 0 && !accessibleTaskIds.has(parentId));

            // Include task if it belongs to selected project AND is either root or orphan child
            if (belongsToSelectedProject && (isRootTask || isOrphanChildTask)) {
                // Add visual indicator for orphan child tasks
                let displayName = isOrphanChildTask ? "↳ " + name : name;

                taskList.push({
                    id: id,
                    name: displayName,
                    parent_id: projectParentId || subProjectParentId,
                    isOrphanChild: isOrphanChildTask
                });
                filteredCount++;

                if (selectedId === id) {
                    default_id = id;
                    default_name = displayName;
                }
            } else if (selectedId !== -1 && selectedId === id) {
                // Special case: if this task matches selectedId but doesn't match current filter,
                // still add it so it can be displayed, but log a warning
                // console.log("Warning: Selected task", id, "doesn't belong to current project/subproject", projectIdOrSubprojectId);
                taskList.push({
                    id: id,
                    name: name,
                    parent_id: projectParentId || subProjectParentId
                });
                default_id = id;
                default_name = name;//+ " (from different project)";
            }
        }

        /// console.log("Task filtering complete: found", filteredCount, "tasks for project/subproject", projectIdOrSubprojectId);

        finalizeLoading("Task", task_component, taskList, default_id, default_name, selectedId, "TaskSelected");
    }

    function loadSubTasks(accountId, parentTaskId, selectedId = -1) {
        const rawTasks = taskSelectorCacheByAccount[accountId] || Task.getTaskSelectorDataForAccount(accountId);
        taskSelectorCacheByAccount[accountId] = rawTasks;
        let subTaskList = [];

        // Always add "No Subtask" entry
        subTaskList.push({
            id: -1,
            name: "Select",
            parent_id: null
        });

        let default_id = -1;
        let default_name = "Select";

        for (let i = 0; i < rawTasks.length; i++) {
            // Use local id for local account, odoo_record_id for remote accounts
            let id = (accountId === 0) ? rawTasks[i].id : rawTasks[i].odoo_record_id;
            let name = rawTasks[i].name;
            let parentId = rawTasks[i].parent_id;  // Subtasks link via parent_id to their parent task

            if (selectedId !== -1) {
                // Skip filtering if we are doing deferred loading
                subTaskList.push({
                    id: id,
                    name: name,
                    parent_id: parentId
                });

                if (selectedId === id) {
                    default_id = id;
                    default_name = name;
                }
            } else {
                // Normal workflow filtering
                if (parentId === parentTaskId) {
                    subTaskList.push({
                        id: id,
                        name: name,
                        parent_id: parentId
                    });

                    if (selectedId === id) {
                        default_id = id;
                        default_name = name;
                    }
                }
            }
        }

        finalizeLoading("Subtask", subtask_component, subTaskList, default_id, default_name, selectedId, "SubtaskSelected");
    }

    function loadAssignees(accountId, selectedId = -1) {
        const rawAssignees = Accounts.getUsers(accountId);
        let assigneeList = [];

        // Always add "Unassigned"
        assigneeList.push({
            id: -1,
            name: "Select Assignee",
            parent_id: null
        });

        let default_id = -1;
        let default_name = "Unassigned";

        for (let i = 0; i < rawAssignees.length; i++) {
            let id = (accountId === 0) ? rawAssignees[i].id : rawAssignees[i].odoo_record_id;
            let name = rawAssignees[i].name;

            if (!id || id <= 0 || !name || String(name).trim() === "") {
                continue;
            }

            let cleanName = String(name).trim();
            assigneeList.push({
                id: id,
                name: cleanName,
                parent_id: null // no hierarchy for assignees
            });

            if (selectedId === id) {
                default_id = id;
                default_name = cleanName;
            }
        }

        finalizeLoading("Assignee", assignee_component, assigneeList, default_id, default_name, selectedId, "AssigneeSelected");
        //disable the subprojects, tasks,subtasks buttons
        if (selectedId === -1) {
            subproject_compoent.setEnabled(false);
            subtask_component.setEnabled(false);
            task_component.setEnabled(false);
        }
    }

    //End functions (Quiet a long one :D )

    function _collapseAllExcept(activeSelector) {
        var selectors = [account_component, project_component, subproject_compoent, task_component, subtask_component, assignee_component];
        for (var i = 0; i < selectors.length; i++) {
            if (selectors[i] && selectors[i] !== activeSelector && typeof selectors[i].collapse === "function") {
                selectors[i].collapse();
            }
        }
    }

    Column {
        id: contentColumn
        width: parent.width
        spacing: units.gu(1)

        // Account Selector
        SelectionButton {
            id: account_component
            selectorType: accountLabelText
            labelText: accountLabelText
            enabledState: !readOnly
            readOnly: readOnly
            onAboutToExpand: workItemSelector._collapseAllExcept(account_component)
            onSelectionMade: handleSelection(id, name, selectorType)
            Component.onCompleted:
            // Only auto-load accounts for new records (when deferred loading is not planned)
            // if (!deferredLoadingPlanned) {
            //     console.log("[WorkItemSelector] Account component initializing - auto-loading accounts");
            //     loadAccounts(-1);
            // } else {
            //     console.log("[WorkItemSelector] Account component initializing - skipping auto-load (deferred loading planned)");
            // }
            {}
        }

        // Project Selector
        SelectionButton {
            id: project_component
            selectorType: projectLabelText
            labelText: projectLabelText
            enabledState: !readOnly
            readOnly: readOnly
            visible: showProjectSelector
            onAboutToExpand: workItemSelector._collapseAllExcept(project_component)
            onSelectionMade: handleSelection(id, name, selectorType)

            Connections {
                target: workItemSelector
                onStateChanged: {
                    if (newState === "AccountSelected") {
                        project_component.update_label("Select");

                        loadProjects(data.id, -1); //load projects of the selected account

                        // Enable project selector after account is selected
                        if (!readOnly) {
                            project_component.setEnabled(true);
                        }
                    } else if (newState === "ProjectSelected") {
                        // Enable subproject and task selectors after project is selected
                        if (!readOnly) {
                            if (subproject_compoent && showSubProjectSelector) {
                                subproject_compoent.setEnabled(true);
                            }
                            if (task_component && showTaskSelector) {
                                task_component.setEnabled(true);
                            }
                        }
                    }
                }
            }
            Component.onCompleted: {
                // Start disabled - will be enabled when account is selected
                project_component.setEnabled(false);
            }
        }

        // Subproject Selector
        SelectionButton {
            id: subproject_compoent
            selectorType: subProjectLabelText
            labelText: subProjectLabelText
            enabledState: !readOnly
            readOnly: readOnly
            onAboutToExpand: workItemSelector._collapseAllExcept(subproject_compoent)
            onSelectionMade: handleSelection(id, name, selectorType)
            visible: showSubProjectSelector
            Connections {
                target: workItemSelector
                onStateChanged: {
                    if (newState === "ProjectSelected") {
                        subproject_compoent.update_label("Select");

                        loadSubProjects(account_component.selectedId, data.id, -1);
                    }
                }
            }
            Component.onCompleted: {
                // Start disabled - will be enabled when project is selected
                subproject_compoent.setEnabled(false);
            }
        }

        // Task Selector
        SelectionButton {
            id: task_component
            selectorType: taskLabelText
            labelText: taskLabelText
            enabledState: !readOnly
            readOnly: readOnly
            visible: showTaskSelector
            onAboutToExpand: workItemSelector._collapseAllExcept(task_component)
            onSelectionMade: handleSelection(id, name, selectorType)

            Connections {
                target: workItemSelector
                onStateChanged: {
                    if (newState === "ProjectSelected" || newState === "SubprojectSelected") {
                        task_component.update_label("Select");

                        loadTasks(account_component.selectedId, data.id, -1);
                    }
                }
            }
            Component.onCompleted: {
                // Start disabled - will be enabled when project is selected
                task_component.setEnabled(false);
            }
        }

        // Subtask Selector
        SelectionButton {
            id: subtask_component
            selectorType: subTaskLabelText
            labelText: subTaskLabelText
            enabledState: !readOnly
            readOnly: readOnly
            visible: showSubTaskSelector
            onAboutToExpand: workItemSelector._collapseAllExcept(subtask_component)
            onSelectionMade: handleSelection(id, name, selectorType)

            Connections {
                target: workItemSelector
                onStateChanged: {
                    if (newState === "TaskSelected") {
                        subtask_component.update_label("Select");

                        loadSubTasks(account_component.selectedId, data.id, -1);
                    }
                }
            }
            Component.onCompleted: {
                // Start disabled - will be enabled when task is selected
                subtask_component.setEnabled(false);
            }
        }

        // Assignee Selector - Single or Multiple based on enableMultipleAssignees
        SelectionButton {
            id: assignee_component
            visible: showAssigneeSelector && !enableMultipleAssignees
            selectorType: "Assignee"
            labelText: assigneeLabelText
            enabledState: !readOnly
            readOnly: readOnly
            onAboutToExpand: workItemSelector._collapseAllExcept(assignee_component)
            onSelectionMade: handleSelection(id, name, selectorType)

            Connections {
                target: workItemSelector
                onStateChanged: {
                    if (newState === "AccountSelected") {
                        loadAssignees(data.id, -1);

                        // Enable assignee selector after account is selected
                        if (!readOnly) {
                            assignee_component.setEnabled(true);
                        }
                    }
                }
            }
            Component.onCompleted: {
                // Start disabled - will be enabled when account is selected
                assignee_component.setEnabled(false);
            }
        }

        // Multi-Assignee Selector
        MultiAssigneeSelector {
            id: multiAssignee_component
            visible: showAssigneeSelector && enableMultipleAssignees
            labelText: assigneeLabelText
            readOnly: readOnly
            enabledState: !readOnly
            width: parent.width
            onOpeningPicker: workItemSelector._collapseAllExcept(null)

            onAssigneesChanged: {
                // Emit signal when assignees change
                workItemSelector.multiAssigneesChanged(assignees);
            }

            Connections {
                target: workItemSelector
                onStateChanged: {
                    if (newState === "AccountSelected") {
                        multiAssignee_component.loadAssignees(data.id);
                    }
                }
            }
        }
    }
}
/*
---------------------------------------------------------------
WorkItemSelector.qml – Detailed Workflow and Architecture Notes
---------------------------------------------------------------

Purpose:
-------------
This QML component provides a *stateful cascading selector UI* for:
- Account
- Project
- Subproject
- Task
- Subtask
- Assignee

It enables *dynamic loading* of related entities from Odoo (via local DB sync)
using **state transitions** without requiring external state management.

Core Concepts:
--------------------
*  Uses a **state machine**:
    - `currentState` tracks the selector state.
    - `stateChanged(newState, data)` is emitted for each transition.
    - Each `SelectionButton` listens to relevant states and triggers data loading.

*  Uses **selectorModelMap**:
    Holds the current data for each selector type, making updates traceable.

*  Uses **deferredLoadExistingRecordSet**:
    Allows loading an existing timesheet (or related record) into the selector stack
    without state propagation.

*  Uses **finalizeLoading(...)**:
    Centralized helper to:
      • Assign models to selectors
      • Enable/disable based on data length
      • Apply deferred selection if needed.

*  Uses **SelectionButton.qml**:
    Encapsulates label+button with popover list selection, reducing repetitive UI code.

Workflow:
--------------
- User starts with Account selection:
    → Loads Accounts using `loadAccounts()`.
    → On selection, triggers `"AccountSelected"`, loading Projects.

- Project selection:
    → Loads Projects for selected Account using `loadProjects()`.
    → On selection, triggers `"ProjectSelected"`, loading Subprojects and Tasks.

- Subproject selection:
    → Loads Subprojects for Project using `loadSubProjects()`.
    → On selection, triggers `"SubprojectSelected"`, loading Tasks for Subproject.

- Task selection:
    → Loads Tasks for selected Project or Subproject using `loadTasks()`.
    → On selection, triggers `"TaskSelected"`, loading Subtasks.

- Subtask selection:
    → Loads Subtasks for Task using `loadSubTasks()`.

- Assignee selection:
    → Loads Assignees for Account using `loadAssignees()`.

Advantages:
----------------
*  Highly modular and testable.
*  Minimal coupling between selectors.
*  State transitions remain visible and traceable.
*  Future extensibility (e.g., auto-sync, role-based filtering) is straightforward.
*  Clear separation of UI and data logic.

---------------------------------
This documentation ensures any developer maintaining
or extending this component will understand its design,
responsibilities, and how data flows between the selectors.

Last updated: [2025-07-01]
---------------------------------
*/
