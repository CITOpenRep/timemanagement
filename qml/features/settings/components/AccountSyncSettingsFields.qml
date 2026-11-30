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
import Lomiri.Components 1.3
import "../../../components"

/**
 * AccountSyncSettingsFields - Reusable per-account sync configuration selectors.
 * Uses null values to indicate "Use Global Default".
 */
Column {
    id: root
    width: parent ? parent.width : units.gu(36)
    spacing: units.gu(1.5)

    property var autoSyncOverride: null       // null (global), 1 (enabled), 0 (disabled)
    property var intervalOverride: null       // null (global), or integer minutes
    property var directionOverride: null      // null (global), "both", "download_only", "upload_only"
    property bool readOnly: false
    property bool useModalPicker: true
    property bool _suppressSignals: false

    signal settingsChanged()

    readonly property var autoSyncOptions: [
        { id: -1, name: i18n.dtr("ubtms", "Use Global Default") },
        { id: 1, name: i18n.dtr("ubtms", "Enabled") },
        { id: 0, name: i18n.dtr("ubtms", "Disabled") }
    ]

    readonly property var intervalOptions: [
        { id: -1, name: i18n.dtr("ubtms", "Use Global Default") },
        { id: 5, name: i18n.dtr("ubtms", "5 minutes") },
        { id: 15, name: i18n.dtr("ubtms", "15 minutes") },
        { id: 30, name: i18n.dtr("ubtms", "30 minutes") },
        { id: 60, name: i18n.dtr("ubtms", "1 hour") },
        { id: 240, name: i18n.dtr("ubtms", "4 hours") },
        { id: 1440, name: i18n.dtr("ubtms", "1 day") }
    ]

    readonly property var directionOptions: [
        { id: 0, value: null, name: i18n.dtr("ubtms", "Use Global Default") },
        { id: 1, value: "both", name: i18n.dtr("ubtms", "Both (Upload & Download)") },
        { id: 2, value: "download_only", name: i18n.dtr("ubtms", "Download Only") },
        { id: 3, value: "upload_only", name: i18n.dtr("ubtms", "Upload Only") }
    ]

    function _directionIdForValue(dirVal) {
        if (!dirVal) return 0;
        for (var i = 1; i < directionOptions.length; i++) {
            if (directionOptions[i].value === dirVal) {
                return directionOptions[i].id;
            }
        }
        return 0;
    }

    function _directionValueForId(id) {
        for (var i = 0; i < directionOptions.length; i++) {
            if (directionOptions[i].id === id) {
                return directionOptions[i].value;
            }
        }
        return null;
    }

    function loadFromSettings(settingsObj) {
        _suppressSignals = true;
        var s = settingsObj || {};

        if (s.autosync_enabled === null || s.autosync_enabled === undefined) {
            autoSyncOverride = null;
        } else {
            autoSyncOverride = (s.autosync_enabled === 1 || s.autosync_enabled === true || s.autosync_enabled === "1" || s.autosync_enabled === "true") ? 1 : 0;
        }

        var parsedInt = parseInt(s.sync_interval_minutes);
        intervalOverride = (!isNaN(parsedInt) && parsedInt > 0) ? parsedInt : null;
        directionOverride = (s.sync_direction && String(s.sync_direction).trim() !== "") ? String(s.sync_direction) : null;

        autoSyncSelector.applyDeferredSelection(autoSyncOverride === null ? -1 : autoSyncOverride, false);
        intervalSelector.applyDeferredSelection(intervalOverride === null ? -1 : intervalOverride, false);
        directionSelector.applyDeferredSelection(_directionIdForValue(directionOverride), false);
        _suppressSignals = false;
    }

    function getSelectedValues() {
        return {
            autosync_enabled: autoSyncOverride,
            sync_interval_minutes: intervalOverride,
            sync_direction: directionOverride
        };
    }

    InlineOptionSelector {
        id: autoSyncSelector
        width: parent.width
        labelText: i18n.dtr("ubtms", "AutoSync")
        selectorType: "accountAutoSync"
        modelData: root.autoSyncOptions
        selectedId: root.autoSyncOverride === null ? -1 : root.autoSyncOverride
        readOnly: root.readOnly
        enabledState: !root.readOnly
        useModalPicker: root.useModalPicker
        pickerThreshold: 1
        onAboutToExpand: {
            intervalSelector.collapse();
            directionSelector.collapse();
        }
        onSelectionMade: {
            if (root._suppressSignals) return;
            root.autoSyncOverride = (id === -1) ? null : id;
            root.settingsChanged();
        }
    }

    InlineOptionSelector {
        id: intervalSelector
        width: parent.width
        labelText: i18n.dtr("ubtms", "Sync Interval")
        selectorType: "accountSyncInterval"
        modelData: root.intervalOptions
        selectedId: root.intervalOverride === null ? -1 : root.intervalOverride
        readOnly: root.readOnly
        enabledState: !root.readOnly && root.autoSyncOverride !== 0
        useModalPicker: root.useModalPicker
        pickerThreshold: 1
        onAboutToExpand: {
            autoSyncSelector.collapse();
            directionSelector.collapse();
        }
        onSelectionMade: {
            if (root._suppressSignals) return;
            root.intervalOverride = (id === -1) ? null : id;
            root.settingsChanged();
        }
    }

    InlineOptionSelector {
        id: directionSelector
        width: parent.width
        labelText: i18n.dtr("ubtms", "Sync Direction")
        selectorType: "accountSyncDirection"
        modelData: root.directionOptions
        selectedId: root._directionIdForValue(root.directionOverride)
        readOnly: root.readOnly
        enabledState: !root.readOnly && root.autoSyncOverride !== 0
        useModalPicker: root.useModalPicker
        pickerThreshold: 1
        onAboutToExpand: {
            autoSyncSelector.collapse();
            intervalSelector.collapse();
        }
        onSelectionMade: {
            if (root._suppressSignals) return;
            root.directionOverride = root._directionValueForId(id);
            root.settingsChanged();
        }
    }
}
