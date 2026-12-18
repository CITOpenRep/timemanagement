import QtQuick 2.6
import QtQuick.LocalStorage 2.7 as Sql
import Lomiri.Components 1.3
import "../../models/draft_manager.js" as DraftManager
import "../../models/notifications.js" as Notifications
import "../../models/logger.js" as Logger
import "../components"

Item {
    id: startupManager
    visible: false

    property var notifPopup
    property var infoBar
    property var notificationSystem
    property var handleDeepLinkCallback
    property var backendBridge: null

    property bool isStartingUp: false
    property bool isStartupComplete: false
    property string statusMessage: ""
    property real syncProgress: 0.0
    property bool syncFailed: false
    property bool _connectedToBridge: false

    property var startupSyncQueue: []
    property int startupSyncQueueIndex: 0
    property int startupSyncSuccessCount: 0
    property int startupSyncFailCount: 0
    property bool _syncQueueActive: false
    property int _activeQueueAccountId: -1
    property bool _handledAccountFinishedEvent: false
    property int preferredAccountId: -1
    property var _lastAttemptMsByAccount: ({})
    property var _lastFailedMsByAccount: ({})

    signal startupStarted()
    signal startupFinished()
    signal draftsRequested()

    Timer {
        id: startupDismissTimer
        repeat: false
        onTriggered: {
            startupManager.isStartingUp = false;
            startupManager.isStartupComplete = false;
            startupSafetyTimer.stop();
            startupManager.startupFinished();
        }
    }

    Timer {
        id: startupSafetyTimer
        interval: 15000
        repeat: false
        onTriggered: {
            Logger.debug("StartupManager", "Startup safety timeout reached, fading out status indicator");
            scheduleStartupFinish(false, 300);
        }
    }

    function startStartup(bridge) {
        isStartingUp = true;
        isStartupComplete = false;
        syncFailed = false;
        syncProgress = 0.0;
        startupSyncQueue = [];
        startupSyncQueueIndex = 0;
        startupSyncSuccessCount = 0;
        startupSyncFailCount = 0;
        statusMessage = i18n.dtr("ubtms", "Connecting...");
        startupSafetyTimer.restart();
        startupStarted();

        if (bridge) {
            connectToBridge(bridge);
        }
    }

    function scheduleStartupFinish(success, delayMs) {
        startupDismissTimer.interval = delayMs || 900;
        startupDismissTimer.restart();
    }

    function connectToBridge(bridge) {
        if (!bridge || _connectedToBridge)
            return;

        backendBridge = bridge;
        try {
            if (typeof bridge.messageReceived !== "undefined") {
                bridge.messageReceived.connect(handleSyncMessage);
                _connectedToBridge = true;
            }
        } catch (e) {
            Logger.warn("StartupManager", "Could not connect to bridge messages:", e);
        }
    }

    function syncNextAccountInQueue() {
        if (!backendBridge || startupSyncQueueIndex >= startupSyncQueue.length) {
            finishStartupSyncQueue();
            return;
        }

        var currentAcc = startupSyncQueue[startupSyncQueueIndex];
        var total = startupSyncQueue.length;
        var currentNum = startupSyncQueueIndex + 1;
        _syncQueueActive = true;
        _activeQueueAccountId = currentAcc.id;
        _handledAccountFinishedEvent = false;
        var attempts = _lastAttemptMsByAccount || {};
        attempts[currentAcc.id] = Date.now();
        _lastAttemptMsByAccount = attempts;

        if (isStartingUp) {
            if (total > 1) {
                statusMessage = i18n.dtr("ubtms", "Syncing") + " " + currentAcc.name + " (" + currentNum + "/" + total + ")...";
            } else {
                statusMessage = i18n.dtr("ubtms", "Syncing...");
            }
            syncProgress = total > 1 ? (startupSyncQueueIndex / total) : 0.0;
        }

        var syncMode = currentAcc.syncMode || "fast";
        backendBridge.call("backend.resolve_qml_db_path", ["ubtms"], function (dbPath) {
            var targetDb = dbPath || "app_settings.db";
            backendBridge.call("backend.start_sync_in_background", [targetDb, currentAcc.id, syncMode, false, true], function (res) {
                Logger.info("StartupManager", "Queue sync initiated for account " + currentAcc.id + " (" + currentAcc.name + ", mode=" + syncMode + "): " + res);
                if (res === false) {
                    onCurrentAccountSyncCompleted(false);
                }
            });
        });
    }

    function onCurrentAccountSyncCompleted(success) {
        if (!isStartingUp && !_syncQueueActive)
            return;

        if (success) {
            startupSyncSuccessCount++;
            if (_activeQueueAccountId > 0 && _lastFailedMsByAccount && _lastFailedMsByAccount[_activeQueueAccountId]) {
                var cleared = Object.assign({}, _lastFailedMsByAccount);
                delete cleared[_activeQueueAccountId];
                _lastFailedMsByAccount = cleared;
            }
        } else {
            startupSyncFailCount++;
            if (_activeQueueAccountId > 0) {
                var failedMap = Object.assign({}, _lastFailedMsByAccount || {});
                failedMap[_activeQueueAccountId] = Date.now();
                _lastFailedMsByAccount = failedMap;
            }
        }

        _activeQueueAccountId = -1;
        startupSyncQueueIndex++;

        if (startupSyncQueueIndex < startupSyncQueue.length) {
            syncNextAccountInQueue();
        } else {
            finishStartupSyncQueue();
        }
    }

    function finishStartupSyncQueue() {
        _syncQueueActive = false;
        _activeQueueAccountId = -1;

        if (!isStartingUp) {
            return;
        }

        var total = startupSyncQueue.length;
        if (total === 0) {
            isStartupComplete = true;
            syncFailed = false;
            statusMessage = i18n.dtr("ubtms", "Ready");
            scheduleStartupFinish(true, 900);
            return;
        }

        if (startupSyncFailCount === 0) {
            isStartupComplete = true;
            syncFailed = false;
            syncProgress = 1.0;
            statusMessage = i18n.dtr("ubtms", "Updated");
            scheduleStartupFinish(true, 900);
        } else if (startupSyncSuccessCount > 0) {
            isStartupComplete = true;
            syncFailed = false;
            syncProgress = 1.0;
            if (startupSyncFailCount === 1) {
                statusMessage = i18n.dtr("ubtms", "Updated (1 failed)");
            } else {
                statusMessage = i18n.dtr("ubtms", "Updated (" + startupSyncFailCount + " failed)");
            }
            scheduleStartupFinish(true, 1800);
        } else {
            syncFailed = true;
            syncProgress = 0.0;
            statusMessage = i18n.dtr("ubtms", "Sync failed");
            scheduleStartupFinish(false, 1800);
        }
    }

    function handleSyncMessage(data) {
        if ((!isStartingUp && !_syncQueueActive) || !data || !data.event)
            return;

        switch (data.event) {
        case "sync_progress":
            if (!isStartingUp)
                break;
            var progress = (data.payload || 0) / 100.0;
            if (startupSyncQueue.length > 1) {
                var overallProgress = (startupSyncQueueIndex + Math.max(0.0, Math.min(1.0, progress))) / startupSyncQueue.length;
                syncProgress = Math.max(0.0, Math.min(1.0, overallProgress));
            } else {
                syncProgress = Math.max(0.0, Math.min(1.0, progress));
            }
            break;
        case "sync_account_finished":
            var payloadObj = data.payload || {};
            var finishedId = payloadObj.account_id !== undefined ? Number(payloadObj.account_id) : -1;
            if (_activeQueueAccountId > 0 && finishedId !== -1 && finishedId !== _activeQueueAccountId) {
                break;
            }
            _handledAccountFinishedEvent = true;
            onCurrentAccountSyncCompleted(payloadObj.success === true);
            break;
        case "sync_completed":
            if (_handledAccountFinishedEvent) {
                _handledAccountFinishedEvent = false;
                break;
            }
            var isSuccess = (data.payload === true);
            onCurrentAccountSyncCompleted(isSuccess);
            break;
        case "sync_error":
            onCurrentAccountSyncCompleted(false);
            break;
        }
    }

    function checkStartupArguments(args) {
        Logger.debug("StartupManager", "Startup arguments:", JSON.stringify(args))

        for (var i = 0; i < args.length; i++) {
            var arg = args[i];
            Logger.debug("StartupManager", "Checking argument:", arg)

            if (arg.indexOf("ubtms://") === 0) {
                Logger.debug("StartupManager", "Found deep link URL:", arg)
                if (handleDeepLinkCallback)
                    handleDeepLinkCallback(arg);
                return;
            }

            var deepLinkIndex = arg.indexOf("ubtms://");
            if (deepLinkIndex > 0) {
                var extractedDeepLink = arg.substring(deepLinkIndex);
                Logger.debug("StartupManager", "Extracted deep link URL:", extractedDeepLink)
                if (handleDeepLinkCallback)
                    handleDeepLinkCallback(extractedDeepLink);
                return;
            }
        }
    }

    property int pushRetryCount: 0
    property string _lastRegisteredPushToken: ""
    property bool _pushFallbackCalled: false

    Timer {
        id: pushRetryTimer
        interval: 2500
        repeat: false
        onTriggered: {
            if (startupManager.pushRetryCount < 3) {
                startupManager.pushRetryCount++;
                Logger.info("StartupManager", "Retrying push token retrieval (attempt " + startupManager.pushRetryCount + ")...");
                var bridge = startupManager.backendBridge || ((typeof mainView !== "undefined" && mainView.backend_bridge) ? mainView.backend_bridge : null);
                startupManager.initializePushNotifications(bridge);
            }
        }
    }

    function initializePushNotifications(backendBridge) {
        if (!backendBridge || !backendBridge.ready)
            return;

        connectToBridge(backendBridge);

        try {
            var token = (notificationSystem && typeof notificationSystem.get_push_token === "function") ? notificationSystem.get_push_token() : "";
            if (token && token.length > 0) {
                pushRetryTimer.stop();
                if (token === _lastRegisteredPushToken) {
                    return;
                }
                _lastRegisteredPushToken = token;
                Logger.info("StartupManager", "Push token obtained, registering with backend: " + token.substring(0, 8) + "...");
                backendBridge.call("backend.save_push_token_background", [token], function (res) {
                    Logger.info("StartupManager", "Push token background registration initiated: " + res);
                });
            } else if (pushRetryCount < 3) {
                pushRetryTimer.start();
            } else if (!_pushFallbackCalled) {
                _pushFallbackCalled = true;
                Logger.debug("StartupManager", "No immediate push token returned after retries, registering with saved settings fallback");
                backendBridge.call("backend.save_push_token_background", [""], function (res) {
                    Logger.info("StartupManager", "Push registration fallback initiated: " + res);
                });
            }
        } catch (e) {
            Logger.warn("StartupManager", "Could not initialize push notifications:", e);
        }
    }

    function _parseUtcTimestampMs(tsStr) {
        if (!tsStr)
            return 0;
        var s = String(tsStr).trim();
        if (!s)
            return 0;
        if (s.indexOf("T") === -1 && s.indexOf(" ") !== -1) {
            s = s.replace(" ", "T") + "Z";
        }
        var ms = Date.parse(s);
        return isNaN(ms) ? 0 : ms;
    }

    function _isAccountDue(lastSyncedAt, intervalMinutes, nowMs, accountId) {
        var effectiveNow = nowMs !== undefined ? nowMs : Date.now();
        var effectiveMin = Math.max(1, parseInt(intervalMinutes) || 15);
        var intervalMs = effectiveMin * 60 * 1000;

        if (accountId !== undefined && accountId > 0) {
            if (_lastFailedMsByAccount && _lastFailedMsByAccount[accountId]) {
                var failCooldownMs = Math.max(intervalMs, 5 * 60 * 1000);
                if ((effectiveNow - _lastFailedMsByAccount[accountId]) < failCooldownMs) {
                    return false;
                }
            }
            if (_lastAttemptMsByAccount && _lastAttemptMsByAccount[accountId]) {
                if ((effectiveNow - _lastAttemptMsByAccount[accountId]) < intervalMs) {
                    return false;
                }
            }
        }

        var lastMs = _parseUtcTimestampMs(lastSyncedAt);
        if (lastMs <= 0)
            return true;
        return (effectiveNow - lastMs) >= intervalMs;
    }

    function _collectSyncConfig(nowMs) {
        var db = Sql.LocalStorage.openDatabaseSync("myDatabase", "1.0", "My Database", 1000000);
        var autoSyncEnabled = "true";
        var syncIntervalMinutes = 15;
        var startupSyncScope = "all";
        var fullSyncMap = {};
        var accountsToSync = [];

        db.transaction(function (tx) {
            tx.executeSql("CREATE TABLE IF NOT EXISTS app_settings (key TEXT PRIMARY KEY, value TEXT)");
            var res = tx.executeSql("SELECT value FROM app_settings WHERE key = ?", ["autosync_enabled"]);
            if (res.rows.length > 0) {
                autoSyncEnabled = res.rows.item(0).value;
            }
            var intRes = tx.executeSql("SELECT value FROM app_settings WHERE key = ?", ["sync_interval_minutes"]);
            if (intRes.rows.length > 0 && parseInt(intRes.rows.item(0).value) > 0) {
                syncIntervalMinutes = parseInt(intRes.rows.item(0).value);
            }
            var scopeRes = tx.executeSql("SELECT value FROM app_settings WHERE key = ?", ["startup_sync_scope"]);
            if (scopeRes.rows.length > 0 && scopeRes.rows.item(0).value) {
                startupSyncScope = scopeRes.rows.item(0).value;
            }

            var fullRes = tx.executeSql("SELECT key, value FROM app_settings WHERE key LIKE 'last_full_sync_%'");
            for (var f = 0; f < fullRes.rows.length; f++) {
                var fKey = String(fullRes.rows.item(f).key || "");
                var accIdPart = fKey.replace("last_full_sync_", "");
                if (accIdPart && fullRes.rows.item(f).value) {
                    fullSyncMap[accIdPart] = true;
                }
            }

            if (autoSyncEnabled !== "false") {
                var accListRes = tx.executeSql(
                    "SELECT id, name, is_default, autosync_enabled, sync_interval_minutes, last_synced_at " +
                    "FROM users WHERE id > 0 ORDER BY is_default DESC, COALESCE(last_synced_at, '') ASC, id ASC"
                );
                for (var i = 0; i < accListRes.rows.length; i++) {
                    var item = accListRes.rows.item(i);
                    var isExplicitlyDisabled = (
                        item.autosync_enabled === 0 ||
                        item.autosync_enabled === "0" ||
                        item.autosync_enabled === "false" ||
                        item.autosync_enabled === false
                    );
                    if (!isExplicitlyDisabled) {
                        var effectiveInterval = (
                            item.sync_interval_minutes !== undefined &&
                            item.sync_interval_minutes !== null &&
                            parseInt(item.sync_interval_minutes) > 0
                        ) ? parseInt(item.sync_interval_minutes) : syncIntervalMinutes;
                        var hasFullSync = !!fullSyncMap[String(item.id)];
                        accountsToSync.push({
                            id: item.id,
                            name: item.name || ("Account " + item.id),
                            isDefault: item.is_default === 1,
                            intervalMinutes: effectiveInterval,
                            lastSyncedAt: item.last_synced_at || "",
                            hasFullSync: hasFullSync,
                            isDue: _isAccountDue(item.last_synced_at, effectiveInterval, nowMs, item.id)
                        });
                    }
                }
            }
        });

        // Prioritize currently selected remote account first if configured
        if (preferredAccountId > 0 && accountsToSync.length > 1) {
            for (var p = 0; p < accountsToSync.length; p++) {
                if (accountsToSync[p].id === preferredAccountId) {
                    if (p > 0) {
                        var picked = accountsToSync.splice(p, 1)[0];
                        accountsToSync.unshift(picked);
                    }
                    break;
                }
            }
        }

        return {
            globalEnabled: autoSyncEnabled !== "false",
            globalInterval: syncIntervalMinutes,
            startupScope: startupSyncScope,
            accounts: accountsToSync
        };
    }

    function _enqueueAccounts(items, appendToActive) {
        if (!items || items.length === 0)
            return;

        if (appendToActive && _syncQueueActive) {
            var existingIds = {};
            for (var i = startupSyncQueueIndex; i < startupSyncQueue.length; i++) {
                existingIds[startupSyncQueue[i].id] = true;
            }
            var updated = startupSyncQueue.slice();
            for (var j = 0; j < items.length; j++) {
                if (!existingIds[items[j].id]) {
                    updated.push(items[j]);
                    existingIds[items[j].id] = true;
                }
            }
            startupSyncQueue = updated;
            return;
        }

        startupSyncQueue = items;
        startupSyncQueueIndex = 0;
        startupSyncSuccessCount = 0;
        startupSyncFailCount = 0;
        syncNextAccountInQueue();
    }

    function _buildStartupQueue(config) {
        var accounts = config.accounts || [];
        if (accounts.length === 0)
            return [];

        if (config.startupScope === "primary_only") {
            var primary = accounts[0];
            return [{
                id: primary.id,
                name: primary.name,
                syncMode: primary.hasFullSync ? "fast" : "auto"
            }];
        }

        var queue = [];
        for (var i = 0; i < accounts.length; i++) {
            var acc = accounts[i];
            if (i === 0 || acc.isDue || !acc.hasFullSync) {
                queue.push({
                    id: acc.id,
                    name: acc.name,
                    syncMode: acc.hasFullSync ? "fast" : "auto"
                });
            }
        }
        return queue;
    }

    function triggerDueAccountSyncs(bridge) {
        var activeBridge = bridge || backendBridge;
        if (!activeBridge)
            return;
        connectToBridge(activeBridge);

        try {
            var config = _collectSyncConfig();
            if (!config.globalEnabled || config.accounts.length === 0)
                return;

            var dueQueue = [];
            for (var i = 0; i < config.accounts.length; i++) {
                var acc = config.accounts[i];
                if (acc.isDue) {
                    dueQueue.push({
                        id: acc.id,
                        name: acc.name,
                        syncMode: acc.hasFullSync ? "fast" : "auto"
                    });
                }
            }
            if (dueQueue.length > 0) {
                _enqueueAccounts(dueQueue, true);
            }
        } catch (e) {
            Logger.warn("StartupManager", "Failed to schedule due account syncs:", e);
        }
    }

    function syncAllEnabledAccounts(bridge) {
        var activeBridge = bridge || backendBridge;
        if (!activeBridge)
            return false;
        connectToBridge(activeBridge);

        try {
            var config = _collectSyncConfig();
            if (config.accounts.length === 0)
                return false;

            var queue = [];
            for (var i = 0; i < config.accounts.length; i++) {
                var acc = config.accounts[i];
                queue.push({
                    id: acc.id,
                    name: acc.name,
                    syncMode: acc.hasFullSync ? "fast" : "auto"
                });
            }
            _enqueueAccounts(queue, _syncQueueActive);
            return true;
        } catch (e) {
            Logger.warn("StartupManager", "Failed to queue all enabled accounts:", e);
            return false;
        }
    }

    function triggerAutoSync(backendBridge, onSyncConfiguredCallback, forceResumeSync) {
        if (!backendBridge)
            return;

        connectToBridge(backendBridge);

        try {
            var config = _collectSyncConfig();

            if (!config.globalEnabled || config.accounts.length === 0) {
                Logger.debug("StartupManager", "AutoSync disabled or no eligible accounts found");
                if (typeof onSyncConfiguredCallback === "function") {
                    onSyncConfiguredCallback(false, 0, -1);
                }
                if (isStartingUp) {
                    isStartupComplete = true;
                    syncFailed = false;
                    statusMessage = i18n.dtr("ubtms", "Ready");
                    scheduleStartupFinish(true, 900);
                }
                return;
            }

            var primaryAccountId = config.accounts[0].id;
            Logger.info("StartupManager", "Configuring AutoSync for " + config.accounts.length + " accounts (primary ID=" + primaryAccountId + ", defaultInterval=" + config.globalInterval + "m, scope=" + config.startupScope + ")");
            if (typeof onSyncConfiguredCallback === "function") {
                onSyncConfiguredCallback(true, config.globalInterval, primaryAccountId);
            }

            if (isStartingUp) {
                if (_syncQueueActive) {
                    return;
                }
                var startupQueue = _buildStartupQueue(config);
                if (startupQueue.length > 0) {
                    _enqueueAccounts(startupQueue, false);
                } else {
                    isStartupComplete = true;
                    syncFailed = false;
                    statusMessage = i18n.dtr("ubtms", "Ready");
                    scheduleStartupFinish(true, 900);
                }
            } else if (forceResumeSync) {
                triggerDueAccountSyncs(backendBridge);
            }
        } catch (e) {
            Logger.warn("StartupManager", "Failed to initialize startup sync queue:", e);
            if (isStartingUp) {
                syncFailed = true;
                statusMessage = i18n.dtr("ubtms", "Sync failed");
                scheduleStartupFinish(false, 1800);
            }
        }
    }

    function updateSystemBadge() {
        try {
            var unreadList = Notifications.getUnreadNotifications();
            var count = unreadList.length;
            if (notificationSystem)
                notificationSystem.updateCount(count);
        } catch (e) {
        }
    }

    function checkForUnsavedDrafts() {
        try {
            var summary = DraftManager.getDraftsSummary(-1);

            if (summary.total > 0) {
                var summaryText = formatDraftsMessage(summary);
                var message = i18n.dtr("ubtms", "Unsaved drafts: %1.").arg(summaryText);
                if (infoBar && typeof infoBar.open === "function") {
                    infoBar.open(message, 8000, i18n.dtr("ubtms", "Review"), function () {
                        draftsRequested();
                    });
                } else if (notifPopup) {
                    notifPopup.open(i18n.dtr("ubtms", "Unsaved Drafts Found"), message, "info");
                }
            }
        } catch (e) {
            Logger.error("StartupManager", "Error checking for unsaved drafts:", e.toString())
        }
    }

    function cleanupDeletedRecordDrafts() {
        try {
            var types = DraftManager.TYPE_ORDER;
            for (var i = 0; i < types.length; i++) {
                DraftManager.cleanupDraftsForDeletedRecords(types[i]);
            }
        } catch (e) {
        }
    }

    function formatDraftsMessage(summary) {
        if (!summary || !summary.byType)
            return "";

        var parts = [];
        var typeOrder = DraftManager.TYPE_ORDER;

        for (var i = 0; i < typeOrder.length; i++) {
            var type = typeOrder[i];
            var count = summary.byType[type];
            if (!count)
                continue;
            var label = DraftManager.getTypeLabel(type);
            parts.push(count + " " + label + (count > 1 ? "s" : ""));
        }
        return parts.join(", ");
    }

    function loadAndApplyTheme() {
        try {
            var savedTheme = getSavedThemePreference();
            if (savedTheme !== "" && savedTheme !== null && savedTheme !== undefined) {
                Theme.name = savedTheme;
            } else {
                var defaultTheme = "Ubuntu.Components.Themes.Ambiance";
                Theme.name = defaultTheme;
                saveThemePreference(defaultTheme);
            }
        } catch (e) {
            Theme.name = "Ubuntu.Components.Themes.Ambiance";
        }

        try {
            var savedScheme = getSavedColorScheme();
            if (savedScheme !== "" && AppTheme.schemes.hasOwnProperty(savedScheme)) {
                AppTheme.setScheme(savedScheme);
            } else {
                AppTheme.setScheme("ubuntu");
            }
        } catch (e) {
            AppTheme.setScheme("ubuntu");
        }
    }

    function getSavedColorScheme() {
        try {
            var db = Sql.LocalStorage.openDatabaseSync("myDatabase", "1.0", "My Database", 1000000);
            var schemeName = "";
            db.transaction(function (tx) {
                tx.executeSql("CREATE TABLE IF NOT EXISTS app_settings (key TEXT PRIMARY KEY, value TEXT)");
                var result = tx.executeSql("SELECT value FROM app_settings WHERE key = ?", ["color_scheme"]);
                if (result.rows.length > 0) {
                    schemeName = result.rows.item(0).value;
                }
            });
            return schemeName;
        } catch (e) {
            return "";
        }
    }

    function getSavedThemePreference() {
        try {
            var db = Sql.LocalStorage.openDatabaseSync("myDatabase", "1.0", "My Database", 1000000);
            var themeName = "";
            db.transaction(function (tx) {
                tx.executeSql("CREATE TABLE IF NOT EXISTS app_settings (key TEXT PRIMARY KEY, value TEXT)");
                var result = tx.executeSql("SELECT value FROM app_settings WHERE key = ?", ["theme_preference"]);
                if (result.rows.length > 0) {
                    themeName = result.rows.item(0).value;
                }
            });
            return themeName;
        } catch (e) {
            return "";
        }
    }

    function saveThemePreference(themeName) {
        try {
            var db = Sql.LocalStorage.openDatabaseSync("myDatabase", "1.0", "My Database", 1000000);
            db.transaction(function (tx) {
                tx.executeSql("CREATE TABLE IF NOT EXISTS app_settings (key TEXT PRIMARY KEY, value TEXT)");
                tx.executeSql("INSERT OR REPLACE INTO app_settings (key, value) VALUES (?, ?)", ["theme_preference", themeName]);
            });
        } catch (e) {
        }
    }
}