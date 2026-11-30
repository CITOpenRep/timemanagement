/*
 * MIT License
 *
 * Copyright (c) 2026 CIT-Services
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
import QtQuick.LocalStorage 2.7 as Sql
import Lomiri.Components 1.3
import Lomiri.Components.Themes.Ambiance 1.3
import "../../../components"
import "../components"

Page {
    id: syncSettingsPage
    title: i18n.dtr("ubtms", "Sync & AutoSync")

    header: SettingsHeader {
        id: pageHeader
        title: syncSettingsPage.title
    }

    property bool autoSyncEnabled: true
    property int syncIntervalMinutes: 15
    property string syncDirection: "both"
    property string startupSyncScope: "all"
    property bool _loadingSettings: false

    readonly property bool isDarkTheme: theme.name === "Ubuntu.Components.Themes.SuruDark"
    readonly property color cardBgColor: isDarkTheme ? "#1a1a1a" : "#ffffff"
    readonly property color cardBorderColor: isDarkTheme ? "#3a3a3f" : "#dddddd"
    readonly property color primaryTextColor: isDarkTheme ? "#e0e0e0" : "#333333"
    readonly property color secondaryTextColor: isDarkTheme ? "#b0b0b0" : "#666666"

    readonly property var intervalOptions: [
        { id: 5, name: i18n.dtr("ubtms", "5 minutes") },
        { id: 15, name: i18n.dtr("ubtms", "15 minutes") },
        { id: 30, name: i18n.dtr("ubtms", "30 minutes") },
        { id: 60, name: i18n.dtr("ubtms", "1 hour") },
        { id: 240, name: i18n.dtr("ubtms", "4 hours") },
        { id: 1440, name: i18n.dtr("ubtms", "1 day") }
    ]

    readonly property var directionOptions: [
        { id: 0, value: "both", name: i18n.dtr("ubtms", "Both (Upload & Download)") },
        { id: 1, value: "download_only", name: i18n.dtr("ubtms", "Download Only") },
        { id: 2, value: "upload_only", name: i18n.dtr("ubtms", "Upload Only") }
    ]

    readonly property var startupScopeOptions: [
        { id: 0, value: "all", name: i18n.dtr("ubtms", "All Enabled Due Accounts") },
        { id: 1, value: "primary_only", name: i18n.dtr("ubtms", "Active / Default Account Only") }
    ]

    function _readSetting(key, fallback) {
        try {
            var db = Sql.LocalStorage.openDatabaseSync("myDatabase", "1.0", "My Database", 1000000);
            var result = fallback;
            db.transaction(function (tx) {
                tx.executeSql("CREATE TABLE IF NOT EXISTS app_settings (key TEXT PRIMARY KEY, value TEXT)");
                var rs = tx.executeSql("SELECT value FROM app_settings WHERE key = ?", [key]);
                if (rs.rows.length > 0 && rs.rows.item(0).value !== null && rs.rows.item(0).value !== undefined) {
                    result = String(rs.rows.item(0).value);
                }
            });
            return result;
        } catch (e) {
            return fallback;
        }
    }

    function _writeSetting(key, value, triggerDueNow) {
        try {
            var db = Sql.LocalStorage.openDatabaseSync("myDatabase", "1.0", "My Database", 1000000);
            db.transaction(function (tx) {
                tx.executeSql("CREATE TABLE IF NOT EXISTS app_settings (key TEXT PRIMARY KEY, value TEXT)");
                tx.executeSql("INSERT OR REPLACE INTO app_settings (key, value) VALUES (?, ?)", [key, String(value)]);
            });
            if (typeof mainView !== "undefined" && mainView && typeof mainView.triggerAutoSync === "function") {
                mainView.triggerAutoSync(!!triggerDueNow);
            }
        } catch (e) {
            console.warn("Error saving sync setting:", key, e);
        }
    }

    function _optionIdForValue(options, val) {
        for (var i = 0; i < options.length; i++) {
            if (options[i].value === val) {
                return options[i].id;
            }
        }
        return 0;
    }

    function _optionValueForId(options, id) {
        for (var i = 0; i < options.length; i++) {
            if (options[i].id === id) {
                return options[i].value;
            }
        }
        return options[0].value;
    }

    function reloadSettings() {
        _loadingSettings = true;
        autoSyncEnabled = (_readSetting("autosync_enabled", "true") !== "false");
        var parsedInterval = parseInt(_readSetting("sync_interval_minutes", "15"));
        syncIntervalMinutes = (!isNaN(parsedInterval) && parsedInterval > 0) ? parsedInterval : 15;
        syncDirection = _readSetting("sync_direction", "both");
        startupSyncScope = _readSetting("startup_sync_scope", "all");

        intervalSelector.applyDeferredSelection(syncIntervalMinutes, false);
        directionSelector.applyDeferredSelection(_optionIdForValue(directionOptions, syncDirection), false);
        startupScopeSelector.applyDeferredSelection(_optionIdForValue(startupScopeOptions, startupSyncScope), false);
        _loadingSettings = false;
    }

    Component.onCompleted: reloadSettings()
    onVisibleChanged: {
        if (visible) {
            reloadSettings();
        }
    }

    SettingsPageLayout {
        headerItem: pageHeader

        Column {
            width: parent.width - units.gu(4)
            anchors.horizontalCenter: parent.horizontalCenter
            topPadding: units.gu(2)
            bottomPadding: units.gu(4)
            spacing: units.gu(2)

            Rectangle {
                width: parent.width
                height: autoSyncSection.height + units.gu(3)
                color: syncSettingsPage.cardBgColor
                border.color: syncSettingsPage.cardBorderColor
                border.width: 1
                radius: units.gu(1)

                Column {
                    id: autoSyncSection
                    width: parent.width - units.gu(3)
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: units.gu(1.5)
                    spacing: units.gu(1.5)

                    Text {
                        text: i18n.dtr("ubtms", "Background AutoSync")
                        font.pixelSize: units.gu(2)
                        font.bold: true
                        color: syncSettingsPage.primaryTextColor
                    }

                    Row {
                        width: parent.width
                        spacing: units.gu(2)

                        Column {
                            width: parent.width - autoSyncSwitch.width - units.gu(2)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: units.gu(0.3)

                            Text {
                                width: parent.width
                                text: i18n.dtr("ubtms", "Enable AutoSync")
                                font.pixelSize: units.gu(1.7)
                                color: syncSettingsPage.primaryTextColor
                                wrapMode: Text.WordWrap
                            }

                            Text {
                                width: parent.width
                                text: i18n.dtr("ubtms", "Automatically sync enabled accounts at startup and on their configured intervals")
                                font.pixelSize: units.gu(1.3)
                                color: syncSettingsPage.secondaryTextColor
                                wrapMode: Text.WordWrap
                            }
                        }

                        Switch {
                            id: autoSyncSwitch
                            checked: syncSettingsPage.autoSyncEnabled
                            anchors.verticalCenter: parent.verticalCenter
                            style: Component {
                                SwitchStyle {
                                    checkedBackgroundColor: LomiriColors.orange
                                }
                            }
                            onClicked: {
                                syncSettingsPage.autoSyncEnabled = checked;
                                syncSettingsPage._writeSetting("autosync_enabled", checked ? "true" : "false", checked);
                            }
                        }
                    }

                    InlineOptionSelector {
                        id: intervalSelector
                        width: parent.width
                        labelText: i18n.dtr("ubtms", "Default Interval")
                        selectorType: "globalSyncInterval"
                        modelData: syncSettingsPage.intervalOptions
                        selectedId: syncSettingsPage.syncIntervalMinutes
                        enabledState: syncSettingsPage.autoSyncEnabled
                        pickerThreshold: 1
                        onSelectionMade: {
                            if (syncSettingsPage._loadingSettings) return;
                            syncSettingsPage.syncIntervalMinutes = id;
                            syncSettingsPage._writeSetting("sync_interval_minutes", id, false);
                        }
                    }

                    InlineOptionSelector {
                        id: directionSelector
                        width: parent.width
                        labelText: i18n.dtr("ubtms", "Default Direction")
                        selectorType: "globalSyncDirection"
                        modelData: syncSettingsPage.directionOptions
                        selectedId: syncSettingsPage._optionIdForValue(syncSettingsPage.directionOptions, syncSettingsPage.syncDirection)
                        enabledState: syncSettingsPage.autoSyncEnabled
                        pickerThreshold: 1
                        onSelectionMade: {
                            if (syncSettingsPage._loadingSettings) return;
                            var val = syncSettingsPage._optionValueForId(syncSettingsPage.directionOptions, id);
                            syncSettingsPage.syncDirection = val;
                            syncSettingsPage._writeSetting("sync_direction", val, false);
                        }
                    }

                    InlineOptionSelector {
                        id: startupScopeSelector
                        width: parent.width
                        labelText: i18n.dtr("ubtms", "Startup Sync")
                        selectorType: "startupSyncScope"
                        modelData: syncSettingsPage.startupScopeOptions
                        selectedId: syncSettingsPage._optionIdForValue(syncSettingsPage.startupScopeOptions, syncSettingsPage.startupSyncScope)
                        enabledState: syncSettingsPage.autoSyncEnabled
                        pickerThreshold: 1
                        onSelectionMade: {
                            if (syncSettingsPage._loadingSettings) return;
                            var val = syncSettingsPage._optionValueForId(syncSettingsPage.startupScopeOptions, id);
                            syncSettingsPage.startupSyncScope = val;
                            syncSettingsPage._writeSetting("startup_sync_scope", val, false);
                        }
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: multiAccountTipCol.height + units.gu(3)
                color: syncSettingsPage.cardBgColor
                border.color: syncSettingsPage.cardBorderColor
                border.width: 1
                radius: units.gu(1)

                Column {
                    id: multiAccountTipCol
                    width: parent.width - units.gu(3)
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: units.gu(1.5)
                    spacing: units.gu(1)

                    Text {
                        text: i18n.dtr("ubtms", "Per-Account Overrides")
                        font.pixelSize: units.gu(1.8)
                        font.bold: true
                        color: syncSettingsPage.primaryTextColor
                    }

                    Text {
                        width: parent.width
                        text: i18n.dtr("ubtms", "You can enable, disable, or set custom sync intervals for individual accounts in Connected Accounts.")
                        font.pixelSize: units.gu(1.4)
                        color: syncSettingsPage.secondaryTextColor
                        wrapMode: Text.WordWrap
                    }

                    TSButton {
                        text: i18n.dtr("ubtms", "Open Connected Accounts")
                        width: parent.width
                        height: units.gu(4.5)
                        onClicked: {
                            apLayout.addPageToNextColumn(syncSettingsPage, Qt.resolvedUrl("Settings_Accounts.qml"));
                        }
                    }
                }
            }
        }
    }
}
