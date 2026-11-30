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
import QtQuick.LocalStorage 2.7 as Sql
import Lomiri.Components 1.3
import Lomiri.Components.Popups 1.3
import Lomiri.Components.ListItems 1.3 as ListItemOld
import io.thp.pyotherside 1.4
import "../../../../models/utils.js" as Utils
import "../../../../models/accounts.js" as Accounts
import "../../../components"
import "../components"

Page {
    id: accountsSettingsPage
    title: i18n.dtr("ubtms", "Connected Accounts")

    header: SettingsHeader {
        id: pageHeader
        title: accountsSettingsPage.title
        trailingActions: [
            Action {
                iconName: "add"
                text: i18n.dtr("ubtms", "Add Account")
                onTriggered: {
                    apLayout.addPageToNextColumn(accountsSettingsPage, Qt.resolvedUrl('Account_Page.qml'));
                }
            },
            Action {
                iconName: "sync"
                text: i18n.dtr("ubtms", "Sync All")
                onTriggered: {
                    if (typeof mainView !== "undefined" && mainView && mainView.startupManager && backendBridge) {
                        mainView.startupManager.syncAllEnabledAccounts(backendBridge);
                    }
                }
            },
            Action {
                iconName: "settings"
                text: i18n.dtr("ubtms", "Sync Settings")
                onTriggered: {
                    apLayout.addPageToNextColumn(accountsSettingsPage, Qt.resolvedUrl('Settings_Sync.qml'));
                }
            }
        ]
    }

    readonly property var backendBridge: (typeof mainView !== "undefined" && mainView.backend_bridge) ? mainView.backend_bridge : ((typeof rootApp !== "undefined" && rootApp.backend_bridge) ? rootApp.backend_bridge : null)

    // Listen for sync timeout from GlobalTimerWidget
    Connections {
        target: typeof globalTimerWidget !== 'undefined' ? globalTimerWidget : null
        onSyncTimedOut: function (accountId) {
            if (syncingAccountId === accountId) {
                syncingAccountId = -1;
                syncTimeoutTimer.stop(); // Stop local timeout timer
                syncStatusChecker.stop(); // Stop status checker
                accountDisplayRefreshTimer.stop(); // Stop display refresh
                // Refresh accounts list when timeout occurs
                fetch_accounts();
            }
        }
    }

    //LISTEN To backend
    Connections {
        target: backendBridge

        onMessageReceived: function (data) {
            if (!data || !data.event)
                return;

            if (data.event === "sync_account_started") {
                var startedId = (data.payload && data.payload.account_id !== undefined) ? Number(data.payload.account_id) : -1;
                if (startedId > 0) {
                    syncingAccountId = startedId;
                }
                fetch_accounts();
            } else if (data.event === "sync_account_finished") {
                var finishedId = (data.payload && data.payload.account_id !== undefined) ? Number(data.payload.account_id) : -1;
                if (syncingAccountId === finishedId || finishedId === -1) {
                    syncingAccountId = -1;
                    syncTimeoutTimer.stop();
                    syncStatusChecker.stop();
                    accountDisplayRefreshTimer.stop();
                }
                fetch_accounts();
            } else if (data.event === "sync_completed") {
                fetch_accounts();
            }
        }
    }

    property int syncingAccountId: -1
    property var lastSyncStatuses: ({})
    property bool globalAutoSyncEnabled: true
    property string globalSyncIntervalMinutes: "15"
    property var accountSyncSettingsMap: ({})

    property int accountToDelete: -1
    property int accountIndexToDelete: -1
    property int accountToConfigureId: -1
    property string accountToConfigureName: ""

    Component {
        id: syncSettingsDialogComponent
        Dialog {
            id: syncSettingsDialog
            title: i18n.dtr("ubtms", "Sync Settings") + (accountToConfigureName ? (": " + accountToConfigureName) : "")

            AccountSyncSettingsFields {
                id: dialogSyncFields
                width: parent.width
                useModalPicker: false
                Component.onCompleted: {
                    if (accountToConfigureId > 0) {
                        loadFromSettings(Accounts.getAccountSyncSettings(accountToConfigureId));
                    }
                }
            }

            Button {
                text: i18n.dtr("ubtms", "Save")
                color: LomiriColors.orange
                onClicked: {
                    if (accountToConfigureId > 0) {
                        var vals = dialogSyncFields.getSelectedValues();
                        Accounts.updateAccountSyncSettings(
                            accountToConfigureId,
                            vals.sync_interval_minutes,
                            vals.sync_direction,
                            vals.autosync_enabled
                        );
                        fetch_accounts();
                        if (typeof mainView !== "undefined" && mainView && typeof mainView.triggerAutoSync === "function") {
                            mainView.triggerAutoSync(false);
                        }
                    }
                    PopupUtils.close(syncSettingsDialog);
                    accountToConfigureId = -1;
                    accountToConfigureName = "";
                }
            }

            Button {
                text: i18n.dtr("ubtms", "Cancel")
                onClicked: {
                    PopupUtils.close(syncSettingsDialog);
                    accountToConfigureId = -1;
                    accountToConfigureName = "";
                }
            }
        }
    }

    // Confirmation Dialog for Account Deletion
    Component {
        id: deleteConfirmationDialogComponent
        Dialog {
            id: deleteConfirmationDialog
            title: i18n.dtr("ubtms", "Delete Account")
            
            Label {
                text: i18n.dtr("ubtms", "Are you sure you want to delete this account? This will permanently remove the account and all associated data including projects, tasks, and timesheets.")
                wrapMode: Text.WordWrap
            }
            
            Button {
                text: i18n.dtr("ubtms", "Cancel")
                onClicked: {
                    PopupUtils.close(deleteConfirmationDialog);
                    accountToDelete = -1;
                    accountIndexToDelete = -1;
                }
            }
            
            Button {
                text: i18n.dtr("ubtms", "Delete")
                color: LomiriColors.red
                onClicked: {
                    if (accountToDelete !== -1) {
                        var deletedId = accountToDelete;
                        var deletedAccountData = null;
                        try {
                            var db = Sql.LocalStorage.openDatabaseSync(DBCommon.NAME, DBCommon.VERSION, DBCommon.DISPLAY_NAME, DBCommon.SIZE);
                            db.readTransaction(function (tx) {
                                var res = tx.executeSql("SELECT id, link, database, username, api_key FROM users WHERE id = ?", [deletedId]);
                                if (res.rows.length > 0) {
                                    deletedAccountData = {
                                        id: res.rows.item(0).id,
                                        link: res.rows.item(0).link,
                                        database: res.rows.item(0).database,
                                        username: res.rows.item(0).username,
                                        api_key: res.rows.item(0).api_key
                                    };
                                }
                            });
                        } catch (e) {}

                        Accounts.deleteAccountAndRelatedData(deletedId);
                        if (accountIndexToDelete !== -1) {
                            accountListModel.remove(accountIndexToDelete);
                        }

                        // Cleanup orphan attachment files and unregister push for deleted account
                        if (backendBridge) {
                            backendBridge.call("backend.resolve_qml_db_path", ["ubtms"], function (path) {
                                var targetDb = path || "app_settings.db";
                                if (deletedAccountData) {
                                    backendBridge.call("backend.unregister_account_push", [targetDb, deletedId, deletedAccountData], function (res) {});
                                }
                                backendBridge.call("backend.cleanup_orphan_attachment_files", [targetDb], function (res) {
                                    // Cleanup completed
                                });
                            });
                        }

                        // Check if the deleted account was the active account or no longer exists
                        var currentActiveId = (typeof accountPicker !== "undefined" && accountPicker) ? accountPicker.selectedAccountId : -1;
                        if (currentActiveId === deletedId || !Accounts.getAccountName(currentActiveId)) {
                            var nextAccountId = Accounts.getDefaultAccountId();
                            if (nextAccountId === -1) nextAccountId = 0;
                            var nextAccountName = Accounts.getAccountName(nextAccountId) || "Local Account";

                            if (typeof accountPicker !== "undefined" && accountPicker) {
                                accountPicker.selectedAccountId = nextAccountId;
                                accountPicker.selectedAccountName = nextAccountName;
                                accountPicker.accepted(nextAccountId, nextAccountName);
                            }
                        } else {
                            if (typeof mainView !== "undefined" && mainView) {
                                mainView.accountDataRefreshRequested(currentActiveId);
                            }
                        }

                        if (typeof mainView !== "undefined" && mainView) {
                            mainView.projectDataChanged();
                            mainView.taskDataChanged();
                        }

                        accountToDelete = -1;
                        accountIndexToDelete = -1;
                    }
                    PopupUtils.close(deleteConfirmationDialog);
                }
            }
        }
    }

    // Simplified timeout timer - only resets local state, GlobalTimerWidget handles its own timeout
    Timer {
        id: syncTimeoutTimer
        interval: 26000 // 26 seconds timeout
        running: false
        repeat: false
        onTriggered: {
            if (syncingAccountId !== -1) {
                var timeoutAccountId = syncingAccountId; // Store before resetting
                syncingAccountId = -1;
                syncStatusChecker.stop(); // Stop status checker
                accountDisplayRefreshTimer.stop(); // Stop display refresh
                //console.log("Settings page: Local sync state timed out for account:", timeoutAccountId);
            }
        }
    }

    // Sync completion checker - polls for sync status updates but doesn't interfere with GlobalTimerWidget
    Timer {
        id: syncStatusChecker
        interval: 2000 // Check every 2 seconds (less frequent to avoid interfering)
        running: false
        repeat: true
        onTriggered: {
            if (syncingAccountId !== -1) {
                // Get current sync status for the syncing account
                var currentStatus = Utils.getLastSyncStatus(syncingAccountId);

                // Get last known status for this account
                var lastStatus = lastSyncStatuses[syncingAccountId] || "";

                // Check if status changed and sync completed successfully or failed
                if (currentStatus !== lastStatus) {
                    lastSyncStatuses[syncingAccountId] = currentStatus;

                    // If sync completed (successful or failed), only refresh accounts list
                    // Let GlobalTimerWidget handle its own timeout and display lifecycle
                    if (currentStatus.indexOf("Successful") !== -1 || currentStatus.indexOf("Failed") !== -1) {
                        //console.log("Sync completed for account:", syncingAccountId, "Status:", currentStatus);

                        // Only reset local sync state and refresh accounts - don't stop GlobalTimerWidget
                        var completedAccountId = syncingAccountId;
                        syncingAccountId = -1;
                        syncTimeoutTimer.stop();
                        syncStatusChecker.stop();
                        accountDisplayRefreshTimer.stop();

                        // Refresh accounts list to show updated status
                        fetch_accounts();

                        // NOTE: Let GlobalTimerWidget handle its own stopSync() through its internal timeout
                        // This preserves the progress indication and success display
                    }
                }
            } else {
                // No sync in progress, stop checking
                syncStatusChecker.stop();
            }
        }
    }

    // Separate timer for refreshing account display during sync (for real-time status updates)
    Timer {
        id: accountDisplayRefreshTimer
        interval: 3000 // Refresh account display every 3 seconds during sync
        running: false
        repeat: true
        onTriggered: {
            if (syncingAccountId !== -1) {
                // Only refresh the accounts list display, don't interfere with sync logic
                fetch_accounts();
            } else {
                // Stop refreshing when no sync is active
                accountDisplayRefreshTimer.stop();
            }
        }
    }

    ListModel {
        id: accountListModel
    }

    function fetch_accounts() {
        accountListModel.clear();
        lastSyncStatuses = {}; // Clear previous sync statuses
        var nextSyncMap = {};

        try {
            var db = Sql.LocalStorage.openDatabaseSync("myDatabase", "1.0", "My Database", 1000000);
            var gEnabled = "true";
            var gInterval = "15";
            db.readTransaction(function (tx) {
                var r1 = tx.executeSql('SELECT value FROM app_settings WHERE key = ?', ["autosync_enabled"]);
                if (r1.rows.length > 0 && r1.rows.item(0).value !== null) {
                    gEnabled = String(r1.rows.item(0).value);
                }
                var r2 = tx.executeSql('SELECT value FROM app_settings WHERE key = ?', ["sync_interval_minutes"]);
                if (r2.rows.length > 0 && r2.rows.item(0).value !== null) {
                    gInterval = String(r2.rows.item(0).value);
                }
            });
            globalAutoSyncEnabled = (gEnabled !== "false");
            globalSyncIntervalMinutes = gInterval;
        } catch (e) {
            globalAutoSyncEnabled = true;
            globalSyncIntervalMinutes = "15";
        }

        var accountsList = Accounts.getAccountsList();
        for (var account = 0; account < accountsList.length; account++) {
            var accountData = accountsList[account];
            nextSyncMap[accountData.id] = {
                autosync_enabled: accountData.autosync_enabled,
                sync_interval_minutes: accountData.sync_interval_minutes,
                sync_direction: accountData.sync_direction
            };
            // Normalize nullable sync columns before appending to ListModel to avoid role type warnings
            accountData.sync_interval_minutes = (accountData.sync_interval_minutes !== null && accountData.sync_interval_minutes !== undefined) ? Number(accountData.sync_interval_minutes) : 0;
            accountData.autosync_enabled = (accountData.autosync_enabled !== null && accountData.autosync_enabled !== undefined) ? Number(accountData.autosync_enabled) : -1;
            accountData.sync_direction = accountData.sync_direction ? String(accountData.sync_direction) : "";
            accountListModel.append(accountData);
            lastSyncStatuses[accountData.id] = Utils.getLastSyncStatus(accountData.id);
        }
        accountSyncSettingsMap = nextSyncMap;

        var appObj = (typeof mainView !== "undefined" && mainView) ? mainView : ((typeof rootApp !== "undefined" && rootApp) ? rootApp : null);
        if (syncingAccountId === -1 && appObj && appObj.startupManager && appObj.startupManager._syncQueueActive && appObj.startupManager._activeQueueAccountId > 0) {
            syncingAccountId = appObj.startupManager._activeQueueAccountId;
        }
    }

    // Format minutes into human-readable interval text
    function formatSyncInterval(minutes) {
        var m = parseInt(minutes);
        if (isNaN(m) || m <= 0) return minutes + " min";
        if (m < 60) return m + " min";
        if (m === 60) return "1 hour";
        if (m < 1440) return (m / 60) + " hours";
        if (m === 1440) return "1 day";
        if (m < 10080) return (m / 1440) + " days";
        if (m === 10080) return "1 week";
        return m + " min";
    }

    function setDefaultAccount(accountId) {
        // Update the local model first
        for (let i = 0; i < accountListModel.count; i++) {
            const account = accountListModel.get(i);
            const isSelected = account.id === accountId ? 1 : 0;
            accountListModel.setProperty(i, "is_default", isSelected);
        }

        // Persist to database
        Accounts.setDefaultAccount(accountId);

        // Refresh the accounts list to ensure consistency
        fetch_accounts();
    }

    Rectangle {
        anchors.top: pageHeader.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#111" : "#f5f5f5"

        ListView {
            id: listView
            anchors.fill: parent
            clip: true
            spacing: 0
            model: accountListModel
            
            delegate: ListItem {
                id: delegateItem
                width: parent.width
                height: delegateColumn.height
                divider.visible: false
                highlightColor: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#252525" : "#e8e8e8"

                onClicked: {
                    if (model.id !== 0) {
                        apLayout.addPageToNextColumn(accountsSettingsPage, Qt.resolvedUrl('Account_Page.qml'), {
                            "accountId": model.id
                        });
                    }
                }
                leadingActions: model.id === 0 ? null : accountLeadingActions

                ListItemActions {
                    id: accountLeadingActions
                    actions: [
                        Action {
                            iconName: "edit"
                            text: i18n.dtr("ubtms", "Edit")
                            onTriggered: {
                                apLayout.addPageToNextColumn(accountsSettingsPage, Qt.resolvedUrl('Account_Page.qml'), {
                                    "accountId": model.id,
                                    "openInEditMode": true
                                });
                            }
                        }
                    ]
                }
                trailingActions: model.id === 0 ? null : accountTrailingActions

                ListItemActions {
                    id: accountTrailingActions
                    actions: [
                        Action {
                            iconName: "settings"
                            text: i18n.dtr("ubtms", "Sync Settings")
                            onTriggered: {
                                accountToConfigureId = model.id;
                                accountToConfigureName = model.name || "";
                                PopupUtils.open(syncSettingsDialogComponent);
                            }
                        },
                        Action {
                            iconName: "note"
                            text: i18n.dtr("ubtms", "Log")
                            onTriggered: {
                                apLayout.addPageToNextColumn(accountsSettingsPage, Qt.resolvedUrl("SyncLog.qml"), {
                                    "recordid": model.id
                                });
                            }
                        },
                        Action {
                            iconName: "delete"
                            text: i18n.dtr("ubtms", "Delete")
                            onTriggered: {
                                accountToDelete = model.id;
                                accountIndexToDelete = index;
                                PopupUtils.open(deleteConfirmationDialogComponent);
                            }
                        }
                    ]
                }

                Column {
                    id: delegateColumn
                    width: parent.width

                    // ── Main content area ──
                    Item {
                        width: parent.width
                        height: contentRow.height + units.gu(2.5)

                        Row {
                            id: contentRow
                            anchors {
                                left: parent.left
                                right: parent.right
                                verticalCenter: parent.verticalCenter
                                leftMargin: units.gu(2)
                                rightMargin: units.gu(2)
                            }
                            spacing: units.gu(1.5)

                            // ── Avatar ──
                            Rectangle {
                                id: avatar
                                width: units.gu(5)
                                height: units.gu(5)
                                radius: units.gu(1)
                                anchors.verticalCenter: parent.verticalCenter
                                color: model.id === 0 ? "#8e8e93"
                                     : model.is_default === 1 ? LomiriColors.orange
                                     : "#335280"

                                Text {
                                    text: model.name.charAt(0).toUpperCase()
                                    anchors.centerIn: parent
                                    color: "#ffffff"
                                    font.pixelSize: units.gu(2.2)
                                    font.weight: Font.DemiBold
                                }

                                // Default indicator dot
                                Rectangle {
                                    visible: model.is_default === 1
                                    width: units.gu(1.4)
                                    height: units.gu(1.4)
                                    radius: width / 2
                                    color: "#ffffff"
                                    border.color: LomiriColors.orange
                                    border.width: units.dp(2)
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.rightMargin: -units.gu(0.3)
                                    anchors.bottomMargin: -units.gu(0.3)

                                    Icon {
                                        anchors.centerIn: parent
                                        width: units.gu(0.8)
                                        height: units.gu(0.8)
                                        name: "tick"
                                        color: LomiriColors.orange
                                    }
                                }
                            }

                            // ── Text Column ──
                            Column {
                                id: textCol
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - avatar.width - actionCol.width - units.gu(3)
                                spacing: units.gu(0.2)

                                // Account name
                                Text {
                                    text: model.name
                                    width: parent.width
                                    font.pixelSize: units.gu(1.9)
                                    font.weight: Font.Medium
                                    color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#f5f5f5" : "#111"
                                    elide: Text.ElideRight
                                }

                                // URL
                                Text {
                                    text: model.link
                                    width: parent.width
                                    font.pixelSize: units.gu(1.2)
                                    color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#888" : "#777"
                                    elide: Text.ElideMiddle
                                }

                                // Sync status line (combined: status + interval)
                                Text {
                                    visible: model.id !== 0
                                    width: parent.width
                                    font.pixelSize: units.gu(1.1)
                                    elide: Text.ElideRight
                                    color: {
                                        if (syncingAccountId === model.id) return LomiriColors.orange;
                                        var s = lastSyncStatuses[model.id] || "";
                                        if (s.indexOf("Successful") !== -1) return theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#66bb6a" : "#43a047";
                                        if (s.indexOf("Failed") !== -1) return theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#ef5350" : "#e53935";
                                        return theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#888" : "#999";
                                    }
                                    text: {
                                        var cfg = accountSyncSettingsMap[model.id] || {};
                                        var acctAutoSyncOff = (cfg.autosync_enabled === 0 || cfg.autosync_enabled === "0" || cfg.autosync_enabled === false);
                                        var syncMeta = "";
                                        if (!globalAutoSyncEnabled) {
                                            syncMeta = i18n.dtr("ubtms", "AutoSync Off (Global)");
                                        } else if (acctAutoSyncOff) {
                                            syncMeta = i18n.dtr("ubtms", "AutoSync Off");
                                        } else if (cfg.sync_interval_minutes !== undefined && cfg.sync_interval_minutes !== null && cfg.sync_interval_minutes !== "" && cfg.sync_interval_minutes !== 0) {
                                            syncMeta = formatSyncInterval(cfg.sync_interval_minutes);
                                        } else {
                                            syncMeta = formatSyncInterval(globalSyncIntervalMinutes);
                                        }
                                        if (syncingAccountId === model.id) {
                                            return i18n.dtr("ubtms", "Syncing...") + "  ·  " + syncMeta;
                                        }
                                        var s = lastSyncStatuses[model.id] || "";
                                        if (s && s.length > 0) {
                                            var shortStatus = s.length > 35 ? s.substring(0, 32) + "…" : s;
                                            return shortStatus + "  ·  " + syncMeta;
                                        }
                                        return "⟳ " + syncMeta;
                                    }
                                }
                            }

                            // ── Right Action Column ──
                            Column {
                                id: actionCol
                                anchors.verticalCenter: parent.verticalCenter
                                width: model.id !== 0 ? units.gu(9.5) : units.gu(4)
                                spacing: units.gu(0.5)

                                Row {
                                    visible: model.id !== 0
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    spacing: units.gu(0.5)

                                    // Per-account AutoSync settings button
                                    Rectangle {
                                        width: units.gu(4)
                                        height: units.gu(4)
                                        radius: width / 2
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#252525" : "#f0f0f0"
                                        border.color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#444" : "#ddd"
                                        border.width: units.dp(1)

                                        Icon {
                                            anchors.centerIn: parent
                                            width: units.gu(2.1)
                                            height: units.gu(2.1)
                                            name: "settings"
                                            color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#ccc" : "#555"
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            onClicked: {
                                                accountToConfigureId = model.id;
                                                accountToConfigureName = model.name || "";
                                                PopupUtils.open(syncSettingsDialogComponent);
                                            }
                                        }
                                    }

                                    // Sync icon button (non-local only)
                                    Item {
                                        width: units.gu(4.5)
                                        height: units.gu(4.5)

                                        property bool syncing: syncingAccountId === model.id

                                        // Sync button
                                        Rectangle {
                                            id: syncCircle
                                            anchors.centerIn: parent
                                            width: units.gu(4)
                                            height: units.gu(4)
                                            radius: width / 2
                                            visible: !parent.syncing
                                            color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#252525" : "#f0f0f0"
                                            border.color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#444" : "#ddd"
                                            border.width: units.dp(1)

                                            Icon {
                                                anchors.centerIn: parent
                                                width: units.gu(2.2)
                                                height: units.gu(2.2)
                                                name: "sync"
                                                color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#ccc" : "#555"
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                onClicked: {
                                                    syncingAccountId = model.id;
                                                    syncTimeoutTimer.start();
                                                    syncStatusChecker.start();
                                                    accountDisplayRefreshTimer.start();

                                                    if (typeof globalTimerWidget !== 'undefined') {
                                                        globalTimerWidget.startSync(model.id, model.name);
                                                    }

                                                    if (!backendBridge) {
                                                        console.warn("Backend bridge not available for sync");
                                                        syncingAccountId = -1;
                                                        syncTimeoutTimer.stop();
                                                        syncStatusChecker.stop();
                                                        accountDisplayRefreshTimer.stop();
                                                        if (typeof globalTimerWidget !== 'undefined') {
                                                            globalTimerWidget.stopSync();
                                                        }
                                                        return;
                                                    }

                                                    backendBridge.call("backend.resolve_qml_db_path", ["ubtms"], function (path) {
                                                        var targetDb = path || "app_settings.db";
                                                        backendBridge.call("backend.start_sync_in_background", [targetDb, model.id, "full", true, false], function (result) {
                                                            if (!result) {
                                                                console.warn("Failed to start sync for account:", model.id);
                                                                syncingAccountId = -1;
                                                                syncTimeoutTimer.stop();
                                                                syncStatusChecker.stop();
                                                                accountDisplayRefreshTimer.stop();
                                                                if (typeof globalTimerWidget !== 'undefined') {
                                                                    globalTimerWidget.stopSync();
                                                                }
                                                            }
                                                        });
                                                    });
                                                }
                                            }
                                        }

                                        // Syncing spinner
                                        Rectangle {
                                            id: syncingIndicator
                                            anchors.centerIn: parent
                                            width: units.gu(4)
                                            height: units.gu(4)
                                            radius: width / 2
                                            visible: parent.syncing
                                            color: LomiriColors.orange

                                            SequentialAnimation {
                                                running: syncingIndicator.visible
                                                loops: Animation.Infinite
                                                PropertyAnimation { target: syncingIndicator; property: "opacity"; from: 1.0; to: 0.4; duration: 600 }
                                                PropertyAnimation { target: syncingIndicator; property: "opacity"; from: 0.4; to: 1.0; duration: 600 }
                                            }

                                            Icon {
                                                anchors.centerIn: parent
                                                width: units.gu(2.2)
                                                height: units.gu(2.2)
                                                name: "sync"
                                                color: "#ffffff"
                                            }
                                        }
                                    }
                                }

                                // Custom checkbox for setting default (non-local only)
                                Item {
                                    visible: model.id !== 0
                                    width: units.gu(2.2)
                                    height: units.gu(2.2)
                                    anchors.horizontalCenter: parent.horizontalCenter

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: units.gu(0.4)
                                        color: model.is_default === 1 ? LomiriColors.orange : "transparent"
                                        border.color: model.is_default === 1 ? LomiriColors.orange
                                                    : (theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#666" : "#aaa")
                                        border.width: units.dp(2)

                                        Icon {
                                            anchors.centerIn: parent
                                            width: units.gu(1.8)
                                            height: units.gu(1.8)
                                            name: "tick"
                                            color: "#ffffff"
                                            visible: model.is_default === 1
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: {
                                            if (model.is_default !== 1) {
                                                setDefaultAccount(model.id);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ── Bottom divider ──
                    Rectangle {
                        width: parent.width - units.gu(4)
                        height: units.dp(1)
                        anchors.horizontalCenter: parent.horizontalCenter
                        color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#2a2a2a" : "#e0e0e0"
                    }
                }
            }
        }
    }

    onVisibleChanged: {
        fetch_accounts();
        if (visible) {
            
        } else {
            // When page is hidden, stop all timers to prevent unnecessary polling
            syncStatusChecker.stop();
            accountDisplayRefreshTimer.stop();
        }
    }
}
