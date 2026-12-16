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

import QtQuick 2.6
import Lomiri.Components 1.3
import "../models/dbinit.js" as DbInit
import "../models/draft_manager.js" as DraftManager
import "app"
import "app/navigation"
MainView {
    id: mainView

    objectName: "TS"
    applicationName: "ubtms"
    property bool init: true
    property var rootApp: mainView
    property alias globalTimerWidget: globalWidgets.globalTimerWidget
    property alias modelDownloadTimerWidget: globalWidgets.modelDownloadTimerWidget
    property alias backend_bridge: globalWidgets.backend_bridge
    property alias imagePreviewer: globalWidgets.imagePreviewer
    property alias accountPicker: globalWidgets.accountPicker
    property alias notifPopup: globalWidgets.notifPopup
    property alias infobar: globalWidgets.infobar
    property alias startupManager: startupManager
    property alias syncStateStore: syncStateStore
    property alias optionPicker: globalWidgets.optionPicker

    property int currentAccountId: -1
    property string currentAccountName: ""
    property var lastResumeSyncTime: 0
    property int _pendingMutationAccountId: -1
    property int unsavedDraftCount: 0

    NavigationController {
        id: navigationController
        apLayout: apLayout
        globalDrawer: globalDrawer
    }


    SystemIntegrationManager {
        id: systemIntegration
        rootApp: mainView
        apLayout: apLayout
        navigationController: navigationController
    }

    StartupManager {
        id: startupManager
        notifPopup: globalWidgets.notifPopup
        infoBar: globalWidgets.infobar
        notificationSystem: systemIntegration.notificationSystem
        handleDeepLinkCallback: handleDeepLink
        preferredAccountId: mainView.currentAccountId
        onDraftsRequested: navigationController.navigateTo("app/pages/DraftsPage.qml", 8)
    }

    SyncStateStore {
        id: syncStateStore
    }
    width: units.gu(50)
    //  width: Screen.desktopAvailableWidth < units.gu(130) ? units.gu(40) : units.gu(130)
    // width: units.gu(50) //GM: for testing with only one column
    // height: units.gu(95)

    signal globalAccountChanged(int accountId, string accountName)
    signal accountDataRefreshRequested(int accountId)
    signal globalDateRangeChanged(int presetId, string startDate, string endDate, string presetLabel)
    signal globalDashboardUserChanged(var userId, string userName)
    signal projectDataChanged()
    signal taskDataChanged()
    signal draftsChanged()
    onDraftsChanged: refreshUnsavedDraftCount()
    // Keep-alive heartbeat: Ensures Qt SceneGraph render thread remains active to safely process
    // EGL surface recreation during convergence / external monitor display output migration.
    // Prevents QtWebEngine / QSG crash when monitor is attached while app is idle.
    Rectangle {
        id: sceneGraphKeepAlive
        width: 1
        height: 1
        opacity: 0.01
        visible: true
        z: -9999

        SequentialAnimation on opacity {
            loops: Animation.Infinite
            running: true
            NumberAnimation { from: 0.01; to: 0.02; duration: 1000 }
            NumberAnimation { from: 0.02; to: 0.01; duration: 1000 }
        }
    }

    GlobalWidgets {
        id: globalWidgets
        rootApp: mainView
    }
    AppLayout {
        id: apLayout
        rootApp: mainView
        globalDrawer: globalDrawer
        navigationController: navigationController
        
        
    }

    

    

    

    Connections {
        target: backend_bridge
        onReadyChanged: {
            if (backend_bridge && backend_bridge.ready) {
                startupManager.connectToBridge(backend_bridge);
                syncStateStore.connectToBridge(backend_bridge);
                startupManager.initializePushNotifications(backend_bridge);
                triggerAutoSync();
                wakePendingSyncQueue(-1);
            }
        }
        onMessageReceived: function (evt) {
            if (evt && evt.event === "sync_completed" && evt.payload === true) {
                mainView.accountDataRefreshRequested(-1);
            } else if (evt && evt.event === "queue_synced" && evt.payload && evt.payload.pushed > 0) {
                var syncedAcct = evt.payload.account_id !== undefined ? Number(evt.payload.account_id) : -1;
                mainView.accountDataRefreshRequested(isNaN(syncedAcct) ? -1 : syncedAcct);
            } else if (evt && evt.event === "queue_discarded" && evt.payload) {
                var discAcct = evt.payload.account_id !== undefined ? Number(evt.payload.account_id) : -1;
                mainView.accountDataRefreshRequested(isNaN(discAcct) ? -1 : discAcct);
            }
        }
    }

    Connections {
        target: Qt.application
        onStateChanged: {
            if (Qt.application.state === Qt.ApplicationActive) {
                var now = Date.now();
                if (now - lastResumeSyncTime > 15 * 1000) {
                    lastResumeSyncTime = now;
                    triggerAutoSync(true);
                    wakePendingSyncQueue(-1);
                }
            }
        }
    }

    function showFirstScreen() {
        var wasInit = rootApp.init;
        apLayout.setFirstScreen();
        if (wasInit) {
            checkForUnsavedDrafts();
        }
    }

    Component.onCompleted: {
        lastResumeSyncTime = Date.now();
        loadAndApplyTheme();
        DbInit.initializeDatabase();
        startupManager.startStartup(backend_bridge);

        updateSystemBadge();
        if (backend_bridge && backend_bridge.ready) {
            syncStateStore.connectToBridge(backend_bridge);
            startupManager.initializePushNotifications(backend_bridge);
            triggerAutoSync();
            wakePendingSyncQueue(-1);
        }
        cleanupDeletedRecordDrafts();
        refreshUnsavedDraftCount();
        checkStartupArguments();

        Qt.callLater(function () {
            showFirstScreen();
        });

        postStartupMaintenanceTimer.start();
    }

    Timer {
        id: postStartupMaintenanceTimer
        interval: 1500
        repeat: false
        onTriggered: {
            DbInit.performPostStartupMaintenance();
        }
    }

    Timer {
        id: foregroundAutoSyncTimer
        interval: 60 * 1000
        repeat: true
        running: false
        property int syncAccountId: -1
        onTriggered: {
            if (backend_bridge && backend_bridge.ready) {
                startupManager.triggerDueAccountSyncs(backend_bridge);
            }
        }
    }

    Timer {
        id: mutationSyncDebounceTimer
        interval: 150
        repeat: false
        onTriggered: {
            var targetAccId = _pendingMutationAccountId > 0 ? _pendingMutationAccountId : (currentAccountId > 0 ? currentAccountId : foregroundAutoSyncTimer.syncAccountId);
            wakePendingSyncQueue(targetAccId);
            _pendingMutationAccountId = -1;
        }
    }

    function wakePendingSyncQueue(accountId) {
        if (!backend_bridge || !backend_bridge.ready) {
            return;
        }
        var targetAcc = (accountId !== undefined && accountId !== null && accountId > 0) ? accountId : -1;
        backend_bridge.call("backend.resolve_qml_db_path", ["ubtms"], function (dbPath) {
            var targetDb = dbPath || "app_settings.db";
            backend_bridge.call("backend.wake_sync_queue", [targetDb, targetAcc], function (res) {
            });
        });
    }

    function triggerDebouncedSync(accountId, modelName, localId) {
        if (accountId !== undefined && accountId !== null && accountId > 0) {
            _pendingMutationAccountId = accountId;
            if (modelName && localId !== undefined && localId !== null && localId > 0) {
                syncStateStore.markPending(accountId, modelName, localId);
            }
        }
        mutationSyncDebounceTimer.restart();
    }

    function triggerAutoSync(forceResumeSync) {
        if (backend_bridge && backend_bridge.ready) {
            startupManager.triggerAutoSync(backend_bridge, function(enabled, intervalMinutes, accountId) {
                if (enabled && intervalMinutes > 0 && accountId > 0) {
                    foregroundAutoSyncTimer.syncAccountId = accountId;
                    foregroundAutoSyncTimer.interval = 60 * 1000;
                    foregroundAutoSyncTimer.restart();
                } else {
                    foregroundAutoSyncTimer.stop();
                }
            }, !!forceResumeSync);
        }
    }

    function checkStartupArguments() {
        startupManager.checkStartupArguments(Qt.application.arguments);
    }

    function handleDeepLink(uri) {
        if (systemIntegration && typeof systemIntegration.handleDeepLink === "function") {
            systemIntegration.handleDeepLink(uri);
        } else {
            console.warn("Deep link handler unavailable:", uri);
        }
    }

    function updateSystemBadge() {
        startupManager.updateSystemBadge();
    }

    function checkForUnsavedDrafts() {
        startupManager.checkForUnsavedDrafts();
    }

    function cleanupDeletedRecordDrafts() {
        startupManager.cleanupDeletedRecordDrafts();
        refreshUnsavedDraftCount();
    }

    function refreshUnsavedDraftCount() {
        try {
            unsavedDraftCount = DraftManager.getAllDrafts(-1).length;
        } catch (e) {
            unsavedDraftCount = 0;
        }
    }

    function loadAndApplyTheme() {
        startupManager.loadAndApplyTheme();
    }

    AppDrawer {
        id: globalDrawer
        apLayout: apLayout
        navigationController: navigationController
    }
}
