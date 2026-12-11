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
import QtQuick.Layouts 1.1
import QtQuick.LocalStorage 2.7 as Sql
import Lomiri.Components 1.3
import Lomiri.Components.Popups 1.3
import "../../../../models/database.js" as DBCommon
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
                onTriggered: accountsSettingsPage.openSubPage("Account_Page.qml")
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
                onTriggered: accountsSettingsPage.openSubPage("Settings_Sync.qml")
            }
        ]
    }

    readonly property var backendBridge: (typeof mainView !== "undefined" && mainView.backend_bridge) ? mainView.backend_bridge : ((typeof rootApp !== "undefined" && rootApp.backend_bridge) ? rootApp.backend_bridge : null)

    readonly property bool isDark: theme.name === "Ubuntu.Components.Themes.SuruDark"
    readonly property color pageBgColor: isDark ? "#111111" : "#f5f5f5"
    readonly property color rowBgColor: isDark ? "#1e1e1e" : "#ffffff"
    readonly property color rowPressedColor: isDark ? "#2a2a2a" : "#f0f0f0"
    readonly property color rowActiveColor: isDark ? "#2b241b" : "#fff1de"
    readonly property color textColor: isDark ? "#e0e0e0" : "#333333"
    readonly property color secondaryTextColor: isDark ? "#8e8e93" : "#6e7178"
    readonly property color dividerColor: isDark ? "#333333" : "#e8e8e8"
    readonly property color chevronColor: isDark ? "#666666" : "#c7c7cc"
    readonly property color mutedSurfaceColor: isDark ? "#2a2d33" : "#eceff3"
    readonly property color defaultBadgeBgColor: isDark ? "#3d2a18" : "#ffe4cc"
    readonly property color statusSuccessColor: isDark ? "#66bb6a" : "#2e7d32"
    readonly property color statusErrorColor: isDark ? "#ef5350" : "#c62828"
    readonly property color statusMutedColor: isDark ? "#8e8e93" : "#767980"

    function resetSyncState() {
        syncingAccountId = -1;
        syncTimeoutTimer.stop();
        syncStatusChecker.stop();
        accountDisplayRefreshTimer.stop();
    }

    // Listen for sync timeout from GlobalTimerWidget
    Connections {
        target: typeof globalTimerWidget !== 'undefined' ? globalTimerWidget : null
        onSyncTimedOut: function (accountId) {
            if (syncingAccountId === accountId) {
                resetSyncState();
                fetch_accounts();
            }
        }
    }

    // LISTEN To backend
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
                    resetSyncState();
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

    function openSubPage(pageFile, params) {
        if (typeof apLayout === "undefined" || !apLayout) {
            return;
        }
        if (params) {
            apLayout.addPageToNextColumn(accountsSettingsPage, Qt.resolvedUrl(pageFile), params);
        } else {
            apLayout.addPageToNextColumn(accountsSettingsPage, Qt.resolvedUrl(pageFile));
        }
    }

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

    Timer {
        id: syncTimeoutTimer
        interval: 26000
        running: false
        repeat: false
        onTriggered: {
            if (syncingAccountId !== -1) {
                resetSyncState();
            }
        }
    }

    Timer {
        id: syncStatusChecker
        interval: 2000
        running: false
        repeat: true
        onTriggered: {
            if (syncingAccountId === -1) {
                syncStatusChecker.stop();
                return;
            }
            var currentStatus = Utils.getLastSyncStatus(syncingAccountId);
            var lastStatus = lastSyncStatuses[syncingAccountId] || "";
            if (currentStatus !== lastStatus) {
                lastSyncStatuses[syncingAccountId] = currentStatus;
                if (currentStatus.indexOf("Successful") !== -1 || currentStatus.indexOf("Failed") !== -1) {
                    resetSyncState();
                    fetch_accounts();
                }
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
        var nextStatuses = {};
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
            nextStatuses[accountData.id] = Utils.getLastSyncStatus(accountData.id);
            accountListModel.append(accountData);
        }
        lastSyncStatuses = nextStatuses;
        accountSyncSettingsMap = nextSyncMap;

        var appObj = (typeof mainView !== "undefined" && mainView) ? mainView : ((typeof rootApp !== "undefined" && rootApp) ? rootApp : null);
        if (syncingAccountId === -1 && appObj && appObj.startupManager && appObj.startupManager._syncQueueActive && appObj.startupManager._activeQueueAccountId > 0) {
            syncingAccountId = appObj.startupManager._activeQueueAccountId;
        }
    }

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

    function formatSyncStatusText(accountId) {
        if (syncingAccountId === accountId) {
            return i18n.dtr("ubtms", "Syncing now...");
        }
        var raw = lastSyncStatuses[accountId] || "";
        if (!raw) {
            return i18n.dtr("ubtms", "Not synced yet");
        }
        if (raw.indexOf("Successful @ ") === 0) {
            return i18n.dtr("ubtms", "Synced") + " " + raw.substring(13);
        }
        if (raw.indexOf("Failed @ ") === 0) {
            return i18n.dtr("ubtms", "Sync failed") + " · " + raw.substring(9);
        }
        if (raw.indexOf("In Progress @ ") === 0) {
            return i18n.dtr("ubtms", "Sync in progress...");
        }
        return raw.length > 36 ? raw.substring(0, 33) + "..." : raw;
    }

    function getSyncStatusColor(accountId) {
        if (syncingAccountId === accountId) {
            return LomiriColors.orange;
        }
        var raw = lastSyncStatuses[accountId] || "";
        if (raw.indexOf("Successful") !== -1) {
            return statusSuccessColor;
        }
        if (raw.indexOf("Failed") !== -1) {
            return statusErrorColor;
        }
        return statusMutedColor;
    }

    function formatAutoSyncLabel(accountId) {
        var cfg = accountSyncSettingsMap[accountId] || {};
        var acctAutoSyncOff = (cfg.autosync_enabled === 0 || cfg.autosync_enabled === "0" || cfg.autosync_enabled === false);
        if (!globalAutoSyncEnabled) {
            return i18n.dtr("ubtms", "AutoSync Off (Global)");
        }
        if (acctAutoSyncOff) {
            return i18n.dtr("ubtms", "AutoSync Off");
        }
        var hasCustomInterval = (cfg.sync_interval_minutes !== undefined && cfg.sync_interval_minutes !== null && cfg.sync_interval_minutes !== "" && Number(cfg.sync_interval_minutes) > 0);
        return formatSyncInterval(hasCustomInterval ? cfg.sync_interval_minutes : globalSyncIntervalMinutes);
    }

    function startAccountSync(accountId, accountName) {
        if (syncingAccountId === accountId) {
            return;
        }
        syncingAccountId = accountId;
        syncTimeoutTimer.start();
        syncStatusChecker.start();
        accountDisplayRefreshTimer.start();

        if (typeof globalTimerWidget !== "undefined") {
            globalTimerWidget.startSync(accountId, accountName);
        }

        if (!backendBridge) {
            console.warn("Backend bridge not available for sync");
            resetSyncState();
            if (typeof globalTimerWidget !== "undefined") {
                globalTimerWidget.stopSync();
            }
            return;
        }

        backendBridge.call("backend.resolve_qml_db_path", ["ubtms"], function (path) {
            var targetDb = path || "app_settings.db";
            backendBridge.call("backend.start_sync_in_background", [targetDb, accountId, "full", true, false], function (result) {
                if (!result) {
                    console.warn("Failed to start sync for account:", accountId);
                    resetSyncState();
                    if (typeof globalTimerWidget !== "undefined") {
                        globalTimerWidget.stopSync();
                    }
                }
            });
        });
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
        color: accountsSettingsPage.pageBgColor

        ListView {
            id: accountsListView
            anchors.fill: parent
            clip: true
            spacing: 0
            model: accountListModel

            header: Item {
                width: accountsListView.width
                height: units.gu(1)
            }

            footer: SettingsListItem {
                id: addAccountFooterItem
                objectName: "addAccountFooterItem"
                width: accountsListView.width
                iconName: "add"
                iconColor: LomiriColors.orange
                text: i18n.dtr("ubtms", "Add Odoo Account")
                showDivider: false
                onClicked: accountsSettingsPage.openSubPage("Account_Page.qml")
            }

            delegate: ListItem {
                id: delegateItem
                width: accountsListView.width
                height: model.id === 0 ? units.gu(6.8) : units.gu(7.8)
                divider.visible: false
                highlightColor: "transparent"

                onClicked: {
                    if (model.id !== 0) {
                        accountsSettingsPage.openSubPage("Account_Page.qml", { "accountId": model.id });
                    }
                }
                leadingActions: model.id === 0 ? null : accountLeadingActions

                ListItemActions {
                    id: accountLeadingActions
                    actions: [
                        Action {
                            iconName: "delete"
                            text: i18n.dtr("ubtms", "Delete")
                            onTriggered: {
                                accountsSettingsPage.accountToDelete = model.id;
                                accountsSettingsPage.accountIndexToDelete = index;
                                PopupUtils.open(deleteConfirmationDialogComponent);
                            }
                        }
                    ]
                }
                trailingActions: model.id === 0 ? null : accountTrailingActions

                ListItemActions {
                    id: accountTrailingActions
                    actions: [
                        Action {
                            iconName: "edit"
                            text: i18n.dtr("ubtms", "Edit")
                            onTriggered: accountsSettingsPage.openSubPage("Account_Page.qml", {
                                "accountId": model.id,
                                "openInEditMode": true
                            })
                        },
                        Action {
                            iconName: "settings"
                            text: i18n.dtr("ubtms", "Sync Settings")
                            onTriggered: {
                                accountsSettingsPage.accountToConfigureId = model.id;
                                accountsSettingsPage.accountToConfigureName = model.name || "";
                                PopupUtils.open(syncSettingsDialogComponent);
                            }
                        },
                        Action {
                            iconName: "note"
                            text: i18n.dtr("ubtms", "Log")
                            onTriggered: accountsSettingsPage.openSubPage("SyncLog.qml", {
                                "recordid": model.id
                            })
                        }
                    ]
                }

                Rectangle {
                    id: rowBackground
                    anchors.fill: parent
                    readonly property bool isDefaultRemote: model.id !== 0 && model.is_default === 1
                    color: (delegateItem.pressed && model.id !== 0)
                        ? accountsSettingsPage.rowPressedColor
                        : (isDefaultRemote ? accountsSettingsPage.rowActiveColor : accountsSettingsPage.rowBgColor)

                    Behavior on color {
                        ColorAnimation { duration: 120 }
                    }

                    // Active default left bar matching SettingsListItem
                    Rectangle {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: units.dp(3)
                        height: parent.height - units.gu(1.6)
                        radius: units.dp(2)
                        color: LomiriColors.orange
                        visible: rowBackground.isDefaultRemote
                    }

                    Item {
                        anchors.fill: parent
                        anchors.leftMargin: units.gu(2)
                        anchors.rightMargin: units.gu(1.5)

                        // Leading monogram aligned with SettingsListItem icon slot (4 gu)
                        Item {
                            id: leadingSlot
                            anchors.left: parent.left
                            width: units.gu(4)
                            height: parent.height

                            Rectangle {
                                anchors.centerIn: parent
                                width: units.gu(3.6)
                                height: units.gu(3.6)
                                radius: width / 2
                                color: rowBackground.isDefaultRemote
                                    ? accountsSettingsPage.defaultBadgeBgColor
                                    : accountsSettingsPage.mutedSurfaceColor

                                Text {
                                    text: (model.name && model.name.length > 0) ? model.name.charAt(0).toUpperCase() : "?"
                                    anchors.centerIn: parent
                                    font.pixelSize: units.gu(1.65)
                                    font.weight: Font.DemiBold
                                    color: rowBackground.isDefaultRemote
                                        ? LomiriColors.orange
                                        : (model.id === 0 ? accountsSettingsPage.secondaryTextColor : accountsSettingsPage.textColor)
                                }
                            }
                        }

                        // Trailing controls
                        Item {
                            id: rightSlot
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: model.id !== 0 ? remoteActionsRow.width : offlineLabel.implicitWidth + units.gu(1)
                            height: parent.height

                            property bool syncing: syncingAccountId === model.id

                            Text {
                                id: offlineLabel
                                visible: model.id === 0
                                anchors.right: parent.right
                                anchors.rightMargin: units.gu(0.5)
                                anchors.verticalCenter: parent.verticalCenter
                                text: i18n.dtr("ubtms", "Offline")
                                font.pixelSize: units.gu(1.2)
                                color: accountsSettingsPage.secondaryTextColor
                            }

                            Row {
                                id: remoteActionsRow
                                visible: model.id !== 0
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: units.gu(0.2)

                                // Default radio indicator
                                Item {
                                    width: units.gu(3.8)
                                    height: units.gu(4.6)
                                    anchors.verticalCenter: parent.verticalCenter

                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: units.gu(2.0)
                                        height: units.gu(2.0)
                                        radius: width / 2
                                        color: model.is_default === 1
                                            ? LomiriColors.orange
                                            : (defaultRadioArea.pressed ? accountsSettingsPage.rowPressedColor : "transparent")
                                        border.color: model.is_default === 1
                                            ? LomiriColors.orange
                                            : (accountsSettingsPage.isDark ? "#55555c" : "#b8bcc4")
                                        border.width: units.dp(1.5)

                                        Icon {
                                            anchors.centerIn: parent
                                            width: units.gu(1.3)
                                            height: units.gu(1.3)
                                            name: "tick"
                                            color: "#ffffff"
                                            visible: model.is_default === 1
                                        }
                                    }

                                    MouseArea {
                                        id: defaultRadioArea
                                        anchors.fill: parent
                                        onClicked: {
                                            if (model.is_default !== 1) {
                                                setDefaultAccount(model.id);
                                            }
                                        }
                                    }
                                }

                                // Sync button
                                Item {
                                    width: units.gu(3.8)
                                    height: units.gu(4.6)
                                    anchors.verticalCenter: parent.verticalCenter

                                    Rectangle {
                                        visible: !rightSlot.syncing && syncMouseArea.pressed
                                        anchors.centerIn: parent
                                        width: units.gu(3.4)
                                        height: units.gu(3.4)
                                        radius: width / 2
                                        color: accountsSettingsPage.rowPressedColor
                                    }

                                    Icon {
                                        visible: !rightSlot.syncing
                                        anchors.centerIn: parent
                                        width: units.gu(2.0)
                                        height: units.gu(2.0)
                                        name: "sync"
                                        color: accountsSettingsPage.secondaryTextColor
                                    }

                                    Icon {
                                        id: syncingIndicator
                                        visible: rightSlot.syncing
                                        anchors.centerIn: parent
                                        width: units.gu(2.0)
                                        height: units.gu(2.0)
                                        name: "sync"
                                        color: LomiriColors.orange

                                        SequentialAnimation {
                                            running: syncingIndicator.visible
                                            loops: Animation.Infinite
                                            PropertyAnimation { target: syncingIndicator; property: "opacity"; from: 1.0; to: 0.35; duration: 600 }
                                            PropertyAnimation { target: syncingIndicator; property: "opacity"; from: 0.35; to: 1.0; duration: 600 }
                                        }
                                    }

                                    MouseArea {
                                        id: syncMouseArea
                                        anchors.fill: parent
                                        onClicked: accountsSettingsPage.startAccountSync(model.id, model.name)
                                    }
                                }

                                // Progression chevron matching SettingsListItem
                                Item {
                                    width: units.gu(2.4)
                                    height: units.gu(4.6)
                                    anchors.verticalCenter: parent.verticalCenter

                                    Text {
                                        anchors.centerIn: parent
                                        text: "›"
                                        font.pixelSize: units.gu(2.8)
                                        color: rowBackground.isDefaultRemote ? LomiriColors.orange : accountsSettingsPage.chevronColor
                                    }
                                }
                            }
                        }

                        // Text block aligned with SettingsListItem (leftMargin 2gu + leading 4gu + 2gu gap = 8gu)
                        Column {
                            id: infoCol
                            anchors.left: leadingSlot.right
                            anchors.leftMargin: units.gu(2)
                            anchors.right: rightSlot.left
                            anchors.rightMargin: units.gu(1)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: units.gu(0.2)

                            RowLayout {
                                width: parent.width
                                spacing: units.gu(0.7)

                                Text {
                                    text: model.name || ""
                                    Layout.fillWidth: false
                                    Layout.maximumWidth: Math.max(0, parent.width - (defaultBadge.visible ? defaultBadge.width + units.gu(0.7) : 0))
                                    font.pixelSize: units.gu(1.8)
                                    color: rowBackground.isDefaultRemote ? LomiriColors.orange : accountsSettingsPage.textColor
                                    elide: Text.ElideRight
                                }

                                Rectangle {
                                    id: defaultBadge
                                    visible: rowBackground.isDefaultRemote
                                    Layout.alignment: Qt.AlignVCenter
                                    implicitWidth: defaultBadgeLabel.implicitWidth + units.gu(1.1)
                                    implicitHeight: units.gu(1.85)
                                    radius: units.gu(0.45)
                                    color: accountsSettingsPage.defaultBadgeBgColor

                                    Text {
                                        id: defaultBadgeLabel
                                        anchors.centerIn: parent
                                        text: i18n.dtr("ubtms", "Default")
                                        font.pixelSize: units.gu(1.0)
                                        font.weight: Font.DemiBold
                                        color: LomiriColors.orange
                                    }
                                }

                                Item {
                                    Layout.fillWidth: true
                                }
                            }

                            Text {
                                width: parent.width
                                text: model.id === 0 ? i18n.dtr("ubtms", "Stored on this device") : (model.link || "")
                                font.pixelSize: units.gu(1.2)
                                color: accountsSettingsPage.secondaryTextColor
                                elide: Text.ElideMiddle
                            }

                            Row {
                                visible: model.id !== 0
                                width: parent.width
                                spacing: units.gu(0.55)

                                Rectangle {
                                    width: units.gu(0.7)
                                    height: units.gu(0.7)
                                    radius: width / 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: accountsSettingsPage.getSyncStatusColor(model.id)
                                }

                                Text {
                                    width: Math.max(0, parent.width - units.gu(1.25))
                                    anchors.verticalCenter: parent.verticalCenter
                                    font.pixelSize: units.gu(1.1)
                                    elide: Text.ElideRight
                                    color: accountsSettingsPage.getSyncStatusColor(model.id)
                                    text: accountsSettingsPage.formatSyncStatusText(model.id) + " · " + accountsSettingsPage.formatAutoSyncLabel(model.id)
                                }
                            }
                        }
                    }

                    // Bottom divider indented to match SettingsListItem
                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                        anchors.leftMargin: units.gu(8)
                        anchors.right: parent.right
                        height: units.dp(1)
                        color: accountsSettingsPage.dividerColor
                    }
                }
            }
        }
    }

    onVisibleChanged: {
        fetch_accounts();
        if (!visible) {
            syncStatusChecker.stop();
            accountDisplayRefreshTimer.stop();
        }
    }
}
