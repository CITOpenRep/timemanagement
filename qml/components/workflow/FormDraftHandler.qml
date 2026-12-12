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
import "../../../models/draft_manager.js" as DraftManager
import "../../../models/logger.js" as Logger

/**
 * FormDraftHandler - Non-destructive draft persistence and crash recovery.
 */
Item {
    id: root

    property string draftType: ""
    property var recordId: null
    property int accountId: 0
    property bool enabled: true
    property int autoSaveInterval: 30000
    property int idleSaveInterval: 2000
    property bool autoRestoreDraft: false

    property bool hasUnsavedChanges: false
    property var currentFormData: ({})
    property var originalData: ({})
    property var changedFields: []
    property string pageIdentifier: "default"
    property var currentDraftId: null

    property bool pendingDraftAvailable: false
    property var pendingDraftData: null
    property var pendingDraftChangedFields: []
    property string pendingDraftUpdatedAt: ""
    property bool pendingDraftServerChanged: false

    property bool _initialized: false
    property bool _preventAutoSave: false
    property bool _pendingDraftSave: false
    property bool trackingSuspended: false
    property string _lastSavedSnapshot: "{}"

    visible: false
    width: 0
    height: 0

    signal draftAvailable(var draftData, var changedFields, bool serverChanged)
    signal draftLoaded(var draftData, var changedFields)
    signal draftSaved(var draftId)
    signal unsavedChangesWarning()
    signal draftCleared()

    Timer {
        id: idleDebounceTimer
        interval: root.idleSaveInterval
        running: false
        repeat: false
        onTriggered: {
            if (root.enabled && root._initialized && root.hasUnsavedChanges && root._pendingDraftSave && !root._preventAutoSave) {
                root.saveDraft();
            }
        }
    }

    Timer {
        id: autoSaveTimer
        interval: root.autoSaveInterval
        running: root.enabled && root._initialized && root.hasUnsavedChanges && root._pendingDraftSave && !root._preventAutoSave
        repeat: true
        onTriggered: {
            if (root.hasUnsavedChanges && root._pendingDraftSave && !root._preventAutoSave) {
                root.saveDraft();
            }
        }
    }

    Connections {
        target: typeof Qt !== "undefined" && Qt.application ? Qt.application : null
        onStateChanged: {
            if (Qt.application.state !== Qt.ApplicationActive &&
                root.enabled && root._initialized && root.hasUnsavedChanges &&
                root._pendingDraftSave && !root._preventAutoSave) {
                root.saveDraft();
            }
        }
    }

    function _notifyGlobalDraftsChanged() {
        if (typeof mainView !== "undefined" && mainView && typeof mainView.draftsChanged === "function") {
            Qt.callLater(mainView.draftsChanged);
        }
    }

    function _clearPendingRestoreState() {
        pendingDraftAvailable = false;
        pendingDraftData = null;
        pendingDraftChangedFields = [];
        pendingDraftUpdatedAt = "";
        pendingDraftServerChanged = false;
    }

    function beginProgrammaticUpdate() {
        trackingSuspended = true;
    }

    function endProgrammaticUpdate() {
        Qt.callLater(function() {
            root.trackingSuspended = false;
        });
    }

    function initialize(originalDataObj) {
        if (!enabled) return;

        idleDebounceTimer.stop();
        _preventAutoSave = false;
        _pendingDraftSave = false;
        currentDraftId = null;
        _clearPendingRestoreState();

        originalData = originalDataObj || {};
        currentFormData = JSON.parse(JSON.stringify(originalData));
        _lastSavedSnapshot = JSON.stringify(currentFormData);
        hasUnsavedChanges = false;
        changedFields = [];
        _initialized = true;

        tryLoadDraft();
    }

    function tryLoadDraft() {
        if (!enabled || !_initialized) return;

        var result = DraftManager.loadDraft({
            draftType: draftType,
            recordId: recordId,
            pageIdentifier: pageIdentifier
        });

        if (result.success && result.draft) {
            var draft = result.draft;
            var draftOriginal = draft.originalData || {};
            var hasSavedBaseline = Object.keys(draftOriginal).length > 0;
            var serverChanged = (!draft.isNewRecord) && hasSavedBaseline && DraftManager.hasUnsavedChanges(originalData, draftOriginal);

            currentDraftId = draft.id;

            if (autoRestoreDraft) {
                _applyLoadedDraft(draft.formData, draft.changedFields);
            } else {
                pendingDraftData = draft.formData;
                pendingDraftChangedFields = draft.changedFields || [];
                pendingDraftUpdatedAt = draft.updatedAt || "";
                pendingDraftServerChanged = serverChanged;
                pendingDraftAvailable = true;
                draftAvailable(draft.formData, pendingDraftChangedFields, serverChanged);
            }
        }
    }

    function _applyLoadedDraft(draftData, loadedChangedFields) {
        currentFormData = JSON.parse(JSON.stringify(draftData || {}));
        changedFields = loadedChangedFields || DraftManager.getChangedFields(currentFormData, originalData);
        hasUnsavedChanges = changedFields.length > 0;
        _lastSavedSnapshot = JSON.stringify(currentFormData);
        _pendingDraftSave = false;
        _clearPendingRestoreState();
        draftLoaded(draftData, changedFields);
    }

    function acceptPendingDraft() {
        if (!pendingDraftAvailable || !pendingDraftData) {
            return false;
        }
        _applyLoadedDraft(pendingDraftData, pendingDraftChangedFields);
        return true;
    }

    function discardPendingDraft() {
        _clearPendingRestoreState();
        clearDraft();
    }

    function markFieldChanged(fieldName, value) {
        if (!enabled || !_initialized || trackingSuspended) {
            return;
        }

        if (_preventAutoSave) {
            _preventAutoSave = false;
        }

        if (pendingDraftAvailable) {
            _clearPendingRestoreState();
        }

        currentFormData[fieldName] = value;
        changedFields = DraftManager.getChangedFields(currentFormData, originalData);
        hasUnsavedChanges = changedFields.length > 0;

        if (hasUnsavedChanges) {
            _pendingDraftSave = true;
            idleDebounceTimer.restart();
        } else {
            _pendingDraftSave = false;
            idleDebounceTimer.stop();
        }
    }

    function saveDraft() {
        if (!enabled || !_initialized) {
            return { success: false, error: "Not initialized" };
        }

        idleDebounceTimer.stop();

        if (!hasUnsavedChanges) {
            _pendingDraftSave = false;
            return { success: true, hasChanges: false };
        }

        var currentSnapshot = JSON.stringify(currentFormData);
        if (currentSnapshot === _lastSavedSnapshot) {
            _pendingDraftSave = false;
            return { success: true, hasChanges: false, skipped: true };
        }

        var result = DraftManager.saveDraft({
            draftType: draftType,
            recordId: recordId,
            accountId: accountId,
            formData: currentFormData,
            originalData: originalData,
            pageIdentifier: pageIdentifier
        });

        if (result.success && result.draftId) {
            currentDraftId = result.draftId;
            _lastSavedSnapshot = currentSnapshot;
            _pendingDraftSave = false;
            draftSaved(result.draftId);
            _notifyGlobalDraftsChanged();
        }

        return result;
    }

    function clearDraft() {
        if (!enabled) return;

        idleDebounceTimer.stop();
        autoSaveTimer.stop();
        _preventAutoSave = true;
        _clearPendingRestoreState();

        if (currentDraftId) {
            DraftManager.deleteDraft(currentDraftId);
        }

        DraftManager.deleteDrafts({
            draftType: draftType,
            recordId: recordId,
            pageIdentifier: pageIdentifier
        });

        currentDraftId = null;
        hasUnsavedChanges = false;
        changedFields = [];
        currentFormData = JSON.parse(JSON.stringify(originalData));
        _lastSavedSnapshot = JSON.stringify(currentFormData);
        _pendingDraftSave = false;

        draftCleared();
        _notifyGlobalDraftsChanged();
    }

    function canLeavePage() {
        if (!enabled || !_initialized) return true;

        if (hasUnsavedChanges) {
            unsavedChangesWarning();
            return false;
        }
        return true;
    }

    function getChangesSummary() {
        return DraftManager.getChangesSummary(changedFields);
    }

    function saveAndLeave() {
        saveDraft();
        hasUnsavedChanges = false;
    }

    function discardAndLeave() {
        clearDraft();
        hasUnsavedChanges = false;
    }

    function updateOriginalData(newOriginalDataObj) {
        idleDebounceTimer.stop();
        var newBaseline = newOriginalDataObj !== undefined ? newOriginalDataObj : currentFormData;
        originalData = JSON.parse(JSON.stringify(newBaseline || {}));
        currentFormData = JSON.parse(JSON.stringify(newBaseline || {}));
        currentDraftId = null;
        hasUnsavedChanges = false;
        changedFields = [];
        _preventAutoSave = false;
        _clearPendingRestoreState();
        _lastSavedSnapshot = JSON.stringify(currentFormData);
        _pendingDraftSave = false;
    }

    function reset() {
        clearDraft();
        originalData = {};
        currentFormData = {};
        hasUnsavedChanges = false;
        changedFields = [];
        _initialized = false;
    }

    Component.onDestruction: {
        if (enabled && _initialized && hasUnsavedChanges && _pendingDraftSave && !_preventAutoSave) {
            saveDraft();
        }
    }
}
