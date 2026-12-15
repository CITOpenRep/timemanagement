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
import QtQuick.Layouts 1.3
import QtQuick.Window 2.2
import Qt.labs.settings 1.0
import Lomiri.Components 1.3
import Lomiri.Components.Popups 1.3
import Lomiri.Components.Pickers 1.3
import "../../../../models/utils.js" as Utils
import "../../../../models/project.js" as Project
import "../../../../models/accounts.js" as Accounts
import "../../../../models/global.js" as Global
import "../../../components"
import "../../../components/richtext"
import "../../../../models/logger.js" as Logger

Page {
    id: updateDetailsPage
    title: i18n.dtr("ubtms", "Project Update")
    
    property var recordid: 0
    property var accountid: 0
    property bool isOdooRecordId: false // If true, recordid is an odoo_record_id, not local id
    property bool isReadOnly: true
    property var currentUpdate: {
        "name": "",
        "description": "",
        "project_status": "",
        "progress": 0,
        "project_id": -1,
        "user_id": -1,
        "date": ""
    }
    
    // Status list
    property var projectUpdateStatus: ["on_track", "at_risk", "off_track", "on_hold"]
    
    // Track if the update has been saved at least once
    property bool hasBeenSaved: false
    // Track if we're navigating to ReadMorePage
    property bool navigatingToReadMore: false
    // Flag to prevent tracking changes during initialization
    property bool isInitializing: true
    // Track if form is fully initialized (to defer draft restoration)
    property bool formFullyInitialized: false
    // Flag to suppress change tracking during draft restoration
    property bool isRestoringFromDraft: false
    
    // Flag to indicate if project selection is needed (new update without pre-selected project)
    // This is set on page load and updated after save
    property bool needsProjectSelection: false
    
    // Display names for account and project (tracked by QML for proper binding updates)
    property string displayAccountName: ""
    property string displayProjectName: ""
    
    // Function to update display names
    function updateDisplayNames() {
        displayAccountName = Accounts.getAccountName(currentUpdate.account_id) || i18n.dtr("ubtms", "Unknown Account");
        displayProjectName = Project.getProjectName(currentUpdate.project_id, currentUpdate.account_id) || i18n.dtr("ubtms", "Unknown Project");
    }
    
    // Handle hardware back button presses
    Keys.onReleased: {
        if (event.key === Qt.Key_Back || event.key === Qt.Key_Escape) {
            event.accepted = true;
            handleBackNavigation();
        }
    }
    
    function handleBackNavigation() {
        // Check if we're navigating to ReadMore page
        if (navigatingToReadMore) {
            navigateBack();
            return;
        }
        
        // Check if we have unsaved changes
        if (!isReadOnly && draftHandler.hasUnsavedChanges) {
            saveDiscardDialog.open();
            return;
        }
        
        // No unsaved changes, navigate back normally
        navigateBack();
    }
    
    header: PageHeader {
        id: header
        title: updateDetailsPage.title + (draftHandler.hasUnsavedChanges ? " •" : "")
        contents: SyncHeaderContents {
            title: updateDetailsPage.title + (draftHandler.hasUnsavedChanges ? " •" : "")
            accountId: (currentUpdate && currentUpdate.account_id !== undefined && currentUpdate.account_id !== null) ? Number(currentUpdate.account_id) : Number(accountid)
            modelName: "project.update"
            localId: (currentUpdate && currentUpdate.id) ? Number(currentUpdate.id) : Number(recordid)
            rawStatus: (currentUpdate && currentUpdate.status) ? String(currentUpdate.status) : ""
            hasDraft: draftHandler.hasUnsavedChanges
        }
        StyleHints {
            foregroundColor: "white"
            backgroundColor: LomiriColors.orange
            dividerColor: LomiriColors.slate
        }
        trailingActionBar.numberOfSlots: 4
        trailingActionBar.delegate: Component {
            HeaderActionButton {
                action: modelData
            }
        }
        trailingActionBar.actions: [
            Action {
                objectName: "draftRestoreAction"
                iconName: "undo"
                text: i18n.dtr("ubtms", "Restore")
                visible: draftHandler.pendingDraftAvailable && draftHandler.enabled
                onTriggered: draftHandler.acceptPendingDraft()
            },
            Action {
                objectName: "draftDiscardAction"
                iconName: "delete"
                text: i18n.dtr("ubtms", "Discard")
                visible: draftHandler.pendingDraftAvailable && draftHandler.enabled
                onTriggered: draftHandler.discardPendingDraft()
            },
            Action {
                iconName: "tick"
                visible: !isReadOnly
                text: i18n.dtr("ubtms", "Save")
                onTriggered: {
                    saveUpdateData();
                }
            },
            Action {
                iconName: "edit"
                visible: isReadOnly && recordid !== 0
                text: i18n.dtr("ubtms", "Edit")
                onTriggered: {
                    switchToEditMode();
                }
            }, 
            Action{
                iconName: "close"
                text: i18n.dtr("ubtms", "Close")
                visible: draftHandler.hasUnsavedChanges 
                onTriggered: {
                    restoreFormToOriginal();  // Restore form to original values
            draftHandler.clearDraft(); // Clear the draft from database
             Qt.callLater(navigateBack);
                }
            }
        ]
        
        leadingActionBar.actions: [
            Action {
                iconName: "back"
                text: i18n.dtr("ubtms", "Back")
                onTriggered: {
                    handleBackNavigation();
                }
            }
        ]
    }
    
    NotificationPopup {
        id: notifPopup
        width: units.gu(80)
        height: units.gu(80)
    }
    
    // Draft Handler for auto-save and crash recovery
    FormDraftHandler {
        id: draftHandler
        draftType: "project_update"
        recordId: recordid
        accountId: accountid
        enabled: !isReadOnly
        autoSaveInterval: 30000 // 30 seconds
        
        onDraftLoaded: function(draftData, changedFields) {
            Logger.debug("Updates", "Updates.qml: Draft loaded with", changedFields.length, "changed fields")
            if (formFullyInitialized) {
                restoreFormFromDraft(draftData);
            } else {
                Qt.callLater(function() {
                    if (formFullyInitialized) {
                        restoreFormFromDraft(draftData);
                    }
                });
            }
        }
        
        onDraftSaved: function(draftId) {
            Logger.debug("Updates", "Updates.qml: Draft saved with ID:", draftId)
        }
        
        onDraftCleared: function() {
            Logger.debug("Updates", "Updates.qml: Draft cleared")
        }
    }
    
    SaveDiscardDialog {
        id: saveDiscardDialog
        onSaveRequested: {
            saveUpdateData();
            // After successful save, navigate back
            if (hasBeenSaved) {
                navigateBack();
            }
        }
        onDiscardRequested: {
            // For new updates that haven't been saved, delete them
            if (recordid > 0 && !hasBeenSaved && !isReadOnly) {
                Project.markProjectUpdateAsDeleted(recordid);
            }
            
      
                restoreFormToOriginal();
         
            
            // Clear draft when discarding
            draftHandler.clearDraft();
            navigateBack();
        }
        onCancelled: {
            // User wants to stay and continue editing
        }
    }
    
    function restoreFormFromDraft(draftData) {
        Logger.debug("Updates", "Restoring form from draft data...")
        
        isRestoringFromDraft = true;
        
        // Restore project/account/user selection from draft
        var draftProjectId = -1;
        var draftAccountId = -1;
        if (draftData.account_id !== undefined && draftData.account_id > 0) {
            currentUpdate.account_id = draftData.account_id;
            draftAccountId = draftData.account_id;
        }
        if (draftData.project_id !== undefined && draftData.project_id > 0) {
            currentUpdate.project_id = draftData.project_id;
            draftProjectId = draftData.project_id;
        }
        if (draftData.user_id !== undefined && draftData.user_id > 0) {
            currentUpdate.user_id = draftData.user_id;
        }
        
        if (draftData.name !== undefined) {
            name_text.text = draftData.name;
        }
        if (draftData.description !== undefined) {
            description_text.setContent(draftData.description);
        }
        if (draftData.project_status !== undefined) {
            var statusIndex = updateDetailsPage.projectUpdateStatus.indexOf(draftData.project_status);
            if (statusIndex !== -1) {
                statusSelector.applyDeferredSelection(statusIndex, false);
            }
        }
        if (draftData.progress !== undefined) {
            progressSlider.value = draftData.progress;
        }
        
        // Update display names after restoring project/account
        updateDisplayNames();
        
        // Re-initialize WorkItemSelector with draft project/account values.
        // loadAccounts emits AccountSelected synchronously which resets project_id to -1,
        // and loadProjects (via finalizeLoading) does NOT emit ProjectSelected.
        // So we must restore project_id AFTER the initialization settles.
        if (needsProjectSelection && workItemSelector.isInitialized) {
            workItemSelector.initializeWorkItemSelector();
            // Restore project_id after loadAccounts' AccountSelected reset and loadProjects' Qt.callLater
            if (draftProjectId > 0) {
                Qt.callLater(function() {
                    Qt.callLater(function() {
                        currentUpdate.project_id = draftProjectId;
                        if (draftAccountId > 0) {
                            currentUpdate.account_id = draftAccountId;
                        }
                        updateDisplayNames();
                    });
                });
            }
        }
        
        Qt.callLater(function() {
            isRestoringFromDraft = false;
            Logger.debug("Updates", "Draft restoration complete - tracking re-enabled")
        });
    }
    
    function restoreFormToOriginal() {
        Logger.debug("Updates", "Restoring form to original values...")
        
        var originalData = draftHandler.originalData;
        if (originalData.name !== undefined) name_text.text = originalData.name;
        if (originalData.description !== undefined) description_text.setContent(originalData.description);
        if (originalData.project_status !== undefined) {
            var statusIndex = updateDetailsPage.projectUpdateStatus.indexOf(originalData.project_status);
            if (statusIndex !== -1) {
                statusSelector.applyDeferredSelection(statusIndex, false);
            }
        }
        if (originalData.progress !== undefined) progressSlider.value = originalData.progress;
    }
    
    DraftRecoveryBanner {
        id: draftRecoveryBanner
        draftHandler: draftHandler
        anchors.top: header.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        z: 10
    }

    Flickable {
        id: flickable
        anchors.fill: parent
        anchors.topMargin: units.gu(6) + draftRecoveryBanner.height
        contentHeight: parent.height + units.gu(100)
        flickableDirection: Flickable.VerticalFlick
        
        width: parent.width
        
        Column {
            width: parent.width
            spacing: units.gu(2)
            topPadding: units.gu(2)
            
            // WorkItemSelector for new updates without pre-selected project
            WorkItemSelector {
                id: workItemSelector
                width: parent.width - units.gu(2)
                anchors.horizontalCenter: parent.horizontalCenter
                
                // Only visible for new updates that need project selection
                visible: needsProjectSelection && !isReadOnly
                
                // Only show Account and Project selectors
                showAccountSelector: true
                showProjectSelector: true
                showSubProjectSelector: false
                showTaskSelector: false
                showSubTaskSelector: false
                showAssigneeSelector: false
                
                readOnly: isReadOnly
                
                property bool isInitialized: false

                onStateChanged: function(newState, data) {
                    Logger.debug("Updates", "Updates.qml: WorkItemSelector state:", newState, JSON.stringify(data))
                    
                    if (newState === "AccountSelected") {
                        currentUpdate.account_id = data.id;
                        // Reset project and author when account changes so stale IDs aren't reused
                        currentUpdate.project_id = -1;
                        if (!isRestoringFromDraft) {
                            currentUpdate.user_id = -1;
                        }
                        
                        if (!isInitializing) {
                            draftHandler.markFieldChanged("account_id", data.id);
                        }
                    } else if (newState === "ProjectSelected") {
                        currentUpdate.project_id = data.id;
                        
                        // Also update user_id to current user for this account
                        currentUpdate.user_id = Accounts.getCurrentUserOdooId(currentUpdate.account_id);
                        
                        if (!isInitializing) {
                            draftHandler.markFieldChanged("project_id", data.id);
                        }
                    }
                }
                
                // Initialize the selector when it becomes visible for the first time
                onVisibleChanged: {
                    if (visible && !isInitialized) {
                        isInitialized = true;
                        initializeWorkItemSelector();
                    }
                }
                
                function initializeWorkItemSelector() {
                    Logger.debug("Updates", "Initializing WorkItemSelector for project selection")
                    
                    // Get the default account ID
                    var defaultAccountId = Accounts.getDefaultAccountId();
                    
                    // If currentUpdate doesn't have a valid account, use default
                    if (currentUpdate.account_id < 0 || currentUpdate.account_id === undefined) {
                        currentUpdate.account_id = defaultAccountId >= 0 ? defaultAccountId : 0;
                    }
                    
                    // Load accounts with the default account pre-selected
                    var accountToSelect = currentUpdate.account_id >= 0 ? currentUpdate.account_id : defaultAccountId;
                    // Capture project_id BEFORE loadAccounts resets it via AccountSelected
                    var projectToSelect = (currentUpdate.project_id && currentUpdate.project_id > 0) ? currentUpdate.project_id : -1;
                    loadAccounts(accountToSelect);
                    
                    // After loading accounts, load projects for the selected account
                    if (accountToSelect >= 0) {
                        Qt.callLater(function() {
                            loadProjects(accountToSelect, projectToSelect);
                        });
                    }
                }
            }
            
            // Project Info (Read-only display) - shown when project is already selected or in read-only mode
            Row {
                width: parent.width
                leftPadding: units.gu(1)
                visible: !needsProjectSelection || isReadOnly
                
                Column {
                    width: parent.width - units.gu(2)
                    spacing: units.gu(1)
                    
                    // Account Display
                    Row {
                        width: parent.width
                        spacing: units.gu(1)
                        
                        TSLabel {
                            text: i18n.dtr("ubtms", "Account:")
                            width: units.gu(12)
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        
                        Text {
                            text: displayAccountName
                            font.pixelSize: units.gu(2)
                            width: parent.width - units.gu(13)
                            anchors.verticalCenter: parent.verticalCenter
                            color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "white" : "black"
                        }
                    }
                    
                    // Project Display
                    Row {
                        width: parent.width
                        spacing: units.gu(1)
                        
                        TSLabel {
                            text: i18n.dtr("ubtms", "Project:")
                            width: units.gu(12)
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        
                        Text {
                            text: displayProjectName
                            font.pixelSize: units.gu(2)
                            width: parent.width - units.gu(13)
                            anchors.verticalCenter: parent.verticalCenter
                            color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "white" : "black"
                            wrapMode: Text.WordWrap
                        }
                    }
                }
            }
            
            // Update Name
            Row {
                width: parent.width
                leftPadding: units.gu(1)
                
                Column {
                    width: parent.width - units.gu(2)
                    
                    TSLabel {
                        text: i18n.dtr("ubtms", "Update Title")
                        width: parent.width
                    }
                    
                    TextArea {
                        id: name_text
                        textFormat: Text.PlainText
                        readOnly: isReadOnly
                        width: parent.width
                        height: units.gu(5)
                        text: currentUpdate.name
                        
                        onTextChanged: {
                            if (!isInitializing) {
                                draftHandler.markFieldChanged("name", text);
                            }
                        }
                        
                        Rectangle {
                            anchors.fill: parent
                            color: "transparent"
                            radius: units.gu(0.5)
                            border.width: parent.activeFocus ? units.gu(0.2) : units.gu(0.1)
                            border.color: parent.activeFocus ? LomiriColors.orange : (theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#d3d1d1" : "#999")
                        }
                    }
                }
            }
            
            // Status Selector
            Row {
                width: parent.width
                leftPadding: units.gu(1)
                
                Column {
                    width: parent.width - units.gu(2)
                    
                    InlineOptionSelector {
                        id: statusSelector
                        width: parent.width
                        labelText: i18n.dtr("ubtms", "Project Status")
                        selectorType: "project_status"
                        modelData: [
                            {id: 0, name: i18n.dtr("ubtms", "On Track")},
                            {id: 1, name: i18n.dtr("ubtms", "At Risk")},
                            {id: 2, name: i18n.dtr("ubtms", "Off Track")},
                            {id: 3, name: i18n.dtr("ubtms", "On Hold")}
                        ]
                        selectedId: updateDetailsPage.projectUpdateStatus.indexOf(currentUpdate.project_status) >= 0 ? updateDetailsPage.projectUpdateStatus.indexOf(currentUpdate.project_status) : 0
                        readOnly: isReadOnly
                        enabledState: !isReadOnly
                        
                        onSelectionMade: {
                            if (!isInitializing && id >= 0) {
                                draftHandler.markFieldChanged("project_status", updateDetailsPage.projectUpdateStatus[id]);
                            }
                        }
                    }
                }
            }
            
            // Progress Slider
            Row {
                width: parent.width
                leftPadding: units.gu(1)
                
                Column {
                    width: parent.width - units.gu(2)
                    
                    Row {
                        width: parent.width
                        
                        TSLabel {
                            text: i18n.dtr("ubtms", "Progress")
                            width: parent.width * 0.7
                        }
                        
                        Text {
                            text: Math.round(progressSlider.value) + "%"
                            font.pixelSize: units.gu(2)
                            width: parent.width * 0.3
                            horizontalAlignment: Text.AlignRight
                            color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "white" : "black"
                        }
                    }
                    
                    Slider {
                        id: progressSlider
                        width: parent.width
                        minimumValue: 0
                        maximumValue: 100
                        stepSize: 5
                        value: currentUpdate.progress
                        enabled: !isReadOnly
                        live: true
                        
                        onValueChanged: {
                            if (!isInitializing) {
                                draftHandler.markFieldChanged("progress", value);
                            }
                        }
                    }
                }
            }
            
            // Description
            Row {
                width: parent.width
                leftPadding: units.gu(1)
                height: units.gu(30)
                
                Column {
                    width: parent.width - units.gu(2)
                    height: parent.height
                    
                    Item {
                        width: parent.width
                        height: parent.height
                        
                        RichTextPreview {
                            id: description_text
                            anchors.fill: parent
                            title: i18n.dtr("ubtms", "Description")
                            text: ""
                            is_read_only: isReadOnly
                            onClicked: {
                                Global.description_temporary_holder = description_text.getFormattedText();
                                Global.description_context = "update_description";
                                navigatingToReadMore = true;
                                description_text.liveSyncActive = true;
                                apLayout.addPageToNextColumn(updateDetailsPage, Qt.resolvedUrl("../../../components/richtext/ReadMorePage.qml"), {
                                    isReadOnly: isReadOnly,
                                    parentDraftHandler: draftHandler
                                });
                            }
                            onContentChanged: function(content) {
                                if (!isInitializing) {
                                    draftHandler.markFieldChanged("description", content);
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    
    // Timer to end initialization phase
    Timer {
        id: initializationTimer
        interval: 500
        repeat: false
        onTriggered: {
            isInitializing = false;
            Logger.debug("Updates", "Updates.qml: Initialization complete, draft tracking now active")
        }
    }
    
    function switchToEditMode() {
        if (recordid !== 0) {
            Logger.debug("Updates", "Updates.qml: Switching to edit mode")
            isReadOnly = false;
            
            var originalUpdateData = getCurrentFormData();
            draftHandler.initialize(originalUpdateData);
        }
    }
    
    function getCurrentFormData() {
        var formData = {
            name: name_text.text || "",
            description: description_text.getFormattedText() || "",
            project_status: (statusSelector.selectedId >= 0 && statusSelector.selectedId < updateDetailsPage.projectUpdateStatus.length) ? updateDetailsPage.projectUpdateStatus[statusSelector.selectedId] : "",
            progress: progressSlider.value || 0,
            account_id: currentUpdate.account_id || 0,
            project_id: currentUpdate.project_id || -1,
            user_id: (currentUpdate.user_id && currentUpdate.user_id > 0) ? currentUpdate.user_id : -1
        };
        
        return formData;
    }
    
    function navigateBack() {
        Logger.debug("Updates", "Attempting to navigate back...")
        
        try {
            if (typeof apLayout !== "undefined" && apLayout !== null) {
                apLayout.removePages(updateDetailsPage);
                Logger.debug("Updates", "Navigated back using apLayout.removePages")
                return;
            }
        } catch (e) {
            Logger.warn("Updates", "apLayout.removePages failed:", e)
        }
        
        try {
            if (typeof pageStack !== "undefined" && pageStack && pageStack.pop) {
                pageStack.pop();
                Logger.debug("Updates", "Navigated back using pageStack.pop")
                return;
            }
        } catch (e) {
            Logger.warn("Updates", "pageStack.pop failed:", e)
        }
        
        Logger.warn("Updates", "No navigation method found!")
    }
    
    function saveUpdateData() {
        // Get project_id from WorkItemSelector if it was used, otherwise from currentUpdate
        var projectId = currentUpdate.project_id;
        var accountId = currentUpdate.account_id;
        
        // If WorkItemSelector was used, get values from it
        if (needsProjectSelection && workItemSelector.visible) {
            var ids = workItemSelector.getIds();
            if (ids.project_id && ids.project_id > 0) {
                projectId = ids.project_id;
            }
            if (ids.account_id !== null && ids.account_id >= 0) {
                accountId = ids.account_id;
            }
        }
        
        if (!projectId || projectId <= 0) {
            notifPopup.open("Error", "Project is required", "error");
            return;
        }
        
        if (name_text.text.trim() === "") {
            notifPopup.open("Error", "Please enter an update title", "error");
            return;
        }
        
        if (statusSelector.selectedId < 0 || statusSelector.selectedId >= updateDetailsPage.projectUpdateStatus.length) {
            notifPopup.open("Error", "Please select a project status", "error");
            return;
        }
        
        // Resolve valid author ID (-1 is truthy in JS, so check > 0 explicitly)
        var resolvedUserId = (currentUpdate.user_id && currentUpdate.user_id > 0)
            ? currentUpdate.user_id
            : Accounts.getCurrentUserOdooId(accountId);

        const updateData = {
            account_id: accountId,
            project_id: projectId,
            name: Utils.cleanText(name_text.text),
            project_status: updateDetailsPage.projectUpdateStatus[statusSelector.selectedId],
            progress: progressSlider.value,
            description: Utils.cleanText(description_text.getFormattedText()),
            user_id: resolvedUserId
        };
        
        // Update currentUpdate with the values used for saving
        currentUpdate.account_id = accountId;
        currentUpdate.project_id = projectId;
        if (resolvedUserId && resolvedUserId > 0) {
            currentUpdate.user_id = resolvedUserId;
        }
        
        Logger.debug("Updates", "Saving update data:", JSON.stringify(updateData))
        
        const result = Project.createUpdateSnapShot(updateData, recordid);
        if (!result.is_success) {
            notifPopup.open("Error", "Unable to save the Project Update", "error");
        } else {
            hasBeenSaved = true;
            var newBaseline = getCurrentFormData();
            
            // If this was a new record (recordid was 0), update recordid with the new ID
            if (recordid === 0 && result.record_id) {
                recordid = result.record_id;
            }
            
            // Project selection is no longer needed after save - show the read-only display
            needsProjectSelection = false;
            
            // Update display names with the saved values
            updateDisplayNames();
            
            // Clear draft after successful save
            draftHandler.clearDraft();
            
            // Update original data in draft handler
            draftHandler.updateOriginalData(newBaseline);
            
            isReadOnly = true;
            notifPopup.open("Saved", "Project Update has been saved successfully", "success");
            if (accountid > 0 && typeof mainView !== "undefined" && mainView && typeof mainView.triggerDebouncedSync === "function") {
                mainView.triggerDebouncedSync(accountid);
            }
        }
    }
    
    function triggerQuietBackgroundSync() {
        if (typeof mainView !== "undefined" && mainView.backend_bridge) {
            mainView.backend_bridge.call("backend.resolve_qml_db_path", ["ubtms"], function (dbPath) {
                var targetDb = dbPath || "app_settings.db";
                var acctId = (accountid && accountid > 0) ? accountid : Accounts.getDefaultRemoteAccountId();
                mainView.backend_bridge.call("backend.start_sync_in_background", [targetDb, acctId, "fast"], function (res) {
                    console.log("Updates: Quiet background sync initiated for pre-populated record:", res);
                });
            });
        }
    }
    
    Component.onCompleted: {
        isInitializing = true;
        
        if (recordid != 0) {
            // Load existing update - project selection is not needed
            needsProjectSelection = false;
            
            // Resolve odoo_record_id to local id if needed (from notification deep link)
            if (isOdooRecordId) {
                currentUpdate = Project.getProjectUpdateByOdooId(recordid, accountid);
                if (currentUpdate && currentUpdate.id) {
                    recordid = currentUpdate.id;
                    accountid = currentUpdate.account_id || accountid;
                    isOdooRecordId = false;
                    triggerQuietBackgroundSync();
                } else {
                    // Update not yet synced locally — show error and navigate back
                    Logger.warn("Updates", "ProjectUpdate with odoo_record_id="+ recordid + "not found locally. Not yet synced?")
                    notifPopup.open("Not Found", "This project update has not been synced yet. Please sync and try again.", "error");
                    isInitializing = false;
                    Qt.callLater(navigateBack);
                    return;
                }
            } else {
                currentUpdate = Project.getProjectUpdateById(recordid, accountid);
            }
            hasBeenSaved = true;
            
            // Populate form fields FIRST (before draft handler init)
            name_text.text = currentUpdate.name || "";
            description_text.setContent(currentUpdate.description || "");
            var statusIndex = updateDetailsPage.projectUpdateStatus.indexOf(currentUpdate.project_status || "");
            statusSelector.applyDeferredSelection(statusIndex >= 0 ? statusIndex : 0, false);
            progressSlider.value = currentUpdate.progress || 0;
            
            // Update display names for existing update
            updateDisplayNames();
            
            // Mark form as fully initialized
            formFullyInitialized = true;
            
            // Initialize draft handler AFTER all form fields are populated
            // This ensures tryLoadDraft() can properly restore draft data
            draftHandler.initialize({
                name: currentUpdate.name || "",
                description: currentUpdate.description || "",
                project_status: currentUpdate.project_status || "",
                progress: currentUpdate.progress || 0,
                account_id: currentUpdate.account_id || 0,
                project_id: currentUpdate.project_id || -1,
                user_id: (currentUpdate.user_id && currentUpdate.user_id > 0) ? currentUpdate.user_id : -1
            });
        } else {
            // New update - check if project is pre-selected or needs selection
            hasBeenSaved = false;
            
            // Determine if we need project selection (no valid project_id provided)
            needsProjectSelection = (!currentUpdate.project_id || currentUpdate.project_id <= 0);
            
            if (needsProjectSelection) {
                Logger.debug("Updates", "Creating update - project selection needed")
            } else {
                Logger.debug("Updates", "Creating update with pre-selected project:", currentUpdate.project_id)
                // Update display names for pre-selected project
                updateDisplayNames();
            }
            
            // Set initial values FIRST
            name_text.text = "";
            description_text.setContent("");
            statusSelector.applyDeferredSelection(0, false);
            progressSlider.value = 0;
            
            // Mark form as fully initialized
            formFullyInitialized = true;
            
            // Initialize draft handler AFTER form fields are populated
            draftHandler.initialize({
                name: currentUpdate.name || "",
                description: currentUpdate.description || "",
                project_status: currentUpdate.project_status || "on_track",
                progress: currentUpdate.progress || 0,
                account_id: currentUpdate.account_id || 0,
                project_id: currentUpdate.project_id || -1,
                user_id: (currentUpdate.user_id && currentUpdate.user_id > 0) ? currentUpdate.user_id : -1
            });
        }
        
        // Start timer to end initialization phase
        initializationTimer.start();
    }
    
    onVisibleChanged: {
        if (visible) {
            Global.setLastVisitedPage("Updates");
            navigatingToReadMore = false;

            // Stop live sync — content is already up-to-date via the timer
            description_text.liveSyncActive = false;
            
            if (recordid != 0 && !draftHandler.hasUnsavedChanges) {
                currentUpdate = Project.getProjectUpdateById(recordid, accountid);
            }
            
            if (Global.description_context === "update_description") {
                var wasInitializing = isInitializing;
                isInitializing = true;
                description_text.setContent(Global.description_temporary_holder);
                isInitializing = wasInitializing;
                
                draftHandler.markFieldChanged("description", Global.description_temporary_holder);
                
                Global.description_temporary_holder = "";
                Global.description_context = "";
            }
        } else {
            if (!isReadOnly && draftHandler.hasUnsavedChanges) {
                draftHandler.saveDraft();
            }

            var isNavigatingToReadMore = navigatingToReadMore || (Global.description_context === "update_description");
            
            if (!isNavigatingToReadMore) {
                Global.description_temporary_holder = "";
                Global.description_context = "";
            }
        }
    }
}