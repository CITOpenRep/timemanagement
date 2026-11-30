/*
 * MIT License
 * Copyright (c) 2025
 */

import QtQuick 2.7
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3
import QtQuick.Window 2.2
import Lomiri.Components 1.3
import Lomiri.Components.Popups 1.3
import Lomiri.Content 1.3
import io.thp.pyotherside 1.4
import ".."

Item {
    id: attachmentManager
    width: parent ? parent.width : 0
    height: implicitHeight

    // ----------- Public API -----------
    property int account_id: 0
    property string resource_type: "project.project"
    property int resource_id: 0

    /** Optional: provide your own model. If not set, we use internalModel. */
    property alias model: listView.model

    /** Optional: notifier with .open(msg, ms) (e.g., your infobar). */
    property var notifier: null

    /** Title shown above the list */
    property string title: i18n.dtr("ubtms", "Attachments")

    /** Title color */
    property color titleColor: (theme && theme.palette && theme.palette.normal.backgroundText) ? theme.palette.normal.backgroundText : "black"

    /** Read-only: live transfer (for hint) */
    property var activeTransfer: null

    /** Signals */
    signal uploadStarted
    signal uploadCompleted
    signal uploadFailed
    signal itemClicked(var item)

    // ----------- Internal state -----------
    property list<ContentItem> _importItems
    property bool _busy: false
    property string _statusMessage: ""
    property int _pendingUploadCount: 0
    property bool _isBatchUploading: false

    onUploadStarted: {
        _statusMessage = i18n.dtr("ubtms", "Starting upload...");
        _busy = true;
    }
    onUploadCompleted: {
        if (_pendingUploadCount <= 0) {
            _busy = false;
            _statusMessage = "";
        }
    }
    onUploadFailed: {
        if (_pendingUploadCount <= 0) {
            _busy = false;
            _statusMessage = "";
        }
    }

    // Fallback ListModel
    ListModel {
        id: internalModel
    }

    readonly property bool _usingInternalModel: listView.model === internalModel

    Component.onCompleted: {
        if (!listView.model)
            listView.model = internalModel;
        if (typeof backend_bridge !== "undefined" && backend_bridge.messageReceived) {
            backend_bridge.messageReceived.connect(_handleSyncEvent);
        }
    }

    // ----------- Header + Upload button -----------
    ColumnLayout {
        id: rootLayout
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: units.gu(1)

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: units.gu(1)
            Layout.rightMargin: units.gu(1)
            spacing: units.gu(1)

            Label {
                text: attachmentManager.title
                font.bold: true
                font.pixelSize: units.gu(3)
                color: attachmentManager.titleColor
                Layout.alignment: Qt.AlignVCenter
            }

            Rectangle {
                width: units.gu(3.5)
                height: units.gu(3.5)
                radius: width / 2
                color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#333333" : "#E8EAF6"
                Layout.alignment: Qt.AlignVCenter
                visible: listView.count > 0

                Label {
                    anchors.centerIn: parent
                    text: listView.count
                    font.pixelSize: units.gu(1.8)
                    font.bold: true
                    color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "white" : "#3F51B5"
                }
            }

            Item {
                Layout.fillWidth: true
            }

            Rectangle {
                id: uploadBtn
                width: units.gu(5)
                height: units.gu(5)
                color: uploadMouseArea.pressed ? "#f97316" : "#f97316"
                radius: units.gu(1)
                Layout.alignment: Qt.AlignVCenter

                RowLayout {
                    anchors.centerIn: parent
                    spacing: units.gu(1)
                    Icon {
                        source: "../../images/upload-svgrepo-com.svg"
                        width: units.gu(3)
                        height: units.gu(3)
                        color: "white"
                    }
                }

                MouseArea {
                    id: uploadMouseArea
                    anchors.fill: parent
                    onClicked: openContentPicker()
                }
            }
        }

        // ----------- List of attachments -----------
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: "transparent"
            clip: true

            ListView {
                id: listView
                anchors.fill: parent
                anchors.leftMargin: units.gu(1)
                anchors.rightMargin: units.gu(1)
                anchors.topMargin: units.gu(1)
                clip: true
                spacing: units.gu(1.5)
                
                Scrollbar {
                    flickableItem: listView
                    align: Qt.AlignRight
                }

                // Roles expected: name, url, mimetype, size, created, account_id, odoo_record_id, _raw
                delegate: ListItem {
                    id: attachmentListItem
                    width: listView.width
                    height: units.gu(10)
                    divider.visible: false

                    // Style it to look like the design, placed behind content
                    Rectangle {
                        anchors.fill: parent
                        radius: units.gu(1.5)
                        color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? theme.palette.normal.background : "#F8FAFC"
                        border.color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#555555" : "#FFE4E6"
                        border.width: units.dp(1)
                        z: -1
                    }
                    
                    // Guarded convenience values
                    property string _name: (typeof name !== "undefined" && name) ? name : ((typeof url !== "undefined" && url) ? url : "Unnamed")
                    property string _url: (typeof url !== "undefined" && url) ? url : ""
                    property string _mimetype: (typeof mimetype !== "undefined" && mimetype) ? mimetype : ""
                    property var _size: (typeof size !== "undefined") ? size : 0
                    property string _created: (typeof created !== "undefined" && created) ? created : ""
                    property int _accId: (typeof account_id !== "undefined") ? account_id : attachmentManager.account_id
                    property int _odooId: (typeof odoo_record_id !== "undefined") ? odoo_record_id : 0
                    property var rawData: (typeof _raw !== "undefined") ? _raw : null

                    readonly property var rec: ({
                        name: _name,
                        url: _url,
                        mimetype: _mimetype,
                        size: _size,
                        created: _created,
                        account_id: _accId,
                        odoo_record_id: _odooId,
                        _raw: rawData
                    })

                    leadingActions: ListItemActions {
                        actions: [
                            Action {
                                iconName: "delete"
                                text: i18n.dtr("ubtms", "Delete")
                                onTriggered: attachmentManager._deleteAttachment(attachmentListItem.rec)
                            }
                        ]
                    }

                    trailingActions: ListItemActions {
                        actions: [
                            Action {
                                iconSource: "../../images/show.png"
                                text: i18n.dtr("ubtms", "View")
                                onTriggered: attachmentManager._downloadAndOpen(attachmentListItem.rec)
                            }
                        ]
                    }

                    onClicked: {
                        attachmentManager.itemClicked(rec);
                        attachmentManager._downloadAndOpen(rec);
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: units.gu(1.5)
                        spacing: units.gu(2)

                        Rectangle {
                            width: units.gu(6)
                            height: units.gu(6)
                            radius: units.gu(1)
                            color: _iconLightBgColor(_mimetype)
                            Layout.alignment: Qt.AlignVCenter
                            
                            Icon {
                                anchors.centerIn: parent
                                width: units.gu(3)
                                height: units.gu(3)
                                color: _iconBoxColor(_mimetype)
                                name: _iconName(_mimetype)
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0

                            Label {
                                id: nameLabel
                                text: _name
                                color: theme.palette.normal.baseText
                                font.bold: true
                                elide: Label.ElideRight
                                maximumLineCount: 1
                                Layout.fillWidth: true
                            }

                            Label {
                                text: _metaLineLabel(_mimetype, _size)
                                color: "#888888"
                                font.pixelSize: units.gu(1.8)
                                elide: Label.ElideRight
                                maximumLineCount: 1
                                Layout.fillWidth: true
                            }
                        }
                    }
                }
            }

            // Busy overlay (optional)
            Rectangle {
                anchors.fill: parent
                color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#cc111111" : "#ccffffff"
                visible: attachmentManager._busy
                
                MouseArea {
                    anchors.fill: parent
                    preventStealing: true
                    propagateComposedEvents: false
                }

                Column {
                    anchors.centerIn: parent
                    spacing: units.gu(2)
                    width: parent.width - units.gu(4)

                    BusyIndicator {
                        anchors.horizontalCenter: parent.horizontalCenter
                        running: parent.parent.visible
                        visible: running
                    }
                    
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width
                        text: attachmentManager._statusMessage || i18n.dtr("ubtms", "Processing...")
                        font.pixelSize: units.gu(2)
                        font.bold: true
                        color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "white" : "#333333"
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                    }
                }
            }
        }

        // ----------- ContentHub transfer hint -----------
        ContentTransferHint {
            id: transferHint
            Layout.fillWidth: true
            height: visible ? units.gu(4) : 0
            activeTransfer: attachmentManager.activeTransfer
            visible: attachmentManager.activeTransfer !== null
        }
    }

    // ----------- Python backend -----------
    Python {
        id: python
        Component.onCompleted: {
            addImportPath(Qt.resolvedUrl("../../../src/"));
            importModule("backend", function () {
                console.log("backend imported");
            });
        }
        onReceived: function (data) {
            _handleSyncEvent(data);
        }
        onError: {
            console.log("python error: " + traceback);
            attachmentManager._busy = false;
        }
    }

    // ----------- IMPORT dialog (ContentPickerDialog) -----------
    Component {
        id: contentPickerComponent

        ContentPickerDialog {
            id: dlg
            isExport: false   // importing from device/apps
            onFilesImported: function (files) {
                var mgr = host || attachmentManager;
                if (mgr && typeof mgr.uploadFiles === "function") {
                    mgr.uploadFiles(files, dlg.activeTransfer);
                }
            }

            onComplete: /* dialog auto-closes itself */ {}
        }
    }

    // ----------- Path extraction helper -----------
    function _extractFilePaths(files) {
        if (!files)
            return [];

        if (typeof files === "string") {
            var cleanPath = files.replace(/^file:\/\//, "");
            return cleanPath.length > 0 ? [cleanPath] : [];
        }

        var count = 0;
        if (typeof files.length === "number") {
            count = files.length;
        } else if (typeof files.count === "number") {
            count = files.count;
        }

        var filePaths = [];
        var seenPaths = {};
        for (var i = 0; i < count; i++) {
            var item = (typeof files.get === "function") ? files.get(i) : files[i];
            if (!item)
                continue;
            var rawUrl = (item && item.url !== undefined) ? item.url : item;
            var filePath = (rawUrl || "").toString().replace(/^file:\/\//, "");
            if (!filePath || seenPaths[filePath])
                continue;
            seenPaths[filePath] = true;
            filePaths.push(filePath);
        }

        if (count === 0 && !Array.isArray(files)) {
            var singleUrl = (files.url !== undefined) ? files.url : files;
            var singlePath = (singleUrl || "").toString().replace(/^file:\/\//, "");
            if (singlePath.length > 0 && !seenPaths[singlePath]) {
                filePaths.push(singlePath);
            }
        }

        return filePaths;
    }

    // ----------- Upload handling -----------
    function uploadFiles(files, transfer) {
        if (_busy) {
            console.warn("[AttachmentManager] Upload already in progress, skipping.");
            return;
        }

        if (transfer) {
            attachmentManager.activeTransfer = transfer;
        }

        var filePaths = _extractFilePaths(files);
        if (filePaths.length === 0) {
            console.warn("[AttachmentManager] No valid file paths to upload.");
            return;
        }

        attachmentManager._pendingUploadCount = filePaths.length;
        attachmentManager._isBatchUploading = true;
        attachmentManager.uploadStarted();

        python.call("backend.resolve_qml_db_path", ["ubtms"], function (path) {
            if (!path) {
                attachmentManager._pendingUploadCount = 0;
                attachmentManager._isBatchUploading = false;
                attachmentManager._notify(i18n.dtr("ubtms", "Failed to upload: Database path unresolved"), 3000);
                attachmentManager.uploadFailed();
                return;
            }

            var currentIndex = 0;
            var successCount = 0;
            var failCount = 0;

            function uploadNext() {
                if (currentIndex >= filePaths.length) {
                    attachmentManager._pendingUploadCount = 0;
                    attachmentManager._busy = false;
                    attachmentManager._statusMessage = "";
                    Qt.callLater(function () {
                        attachmentManager._isBatchUploading = false;
                    });

                    if (failCount > 0 && successCount === 0) {
                        attachmentManager._notify(i18n.dtr("ubtms", "Failed to upload attachments"), 4000);
                        attachmentManager.uploadFailed();
                    } else if (failCount > 0) {
                        attachmentManager._notify(i18n.dtr("ubtms", "Uploaded %1 of %2 attachments (%3 failed)").arg(successCount).arg(filePaths.length).arg(failCount), 4000);
                        attachmentManager.uploadCompleted();
                    } else {
                        if (filePaths.length > 1) {
                            attachmentManager._notify(i18n.dtr("ubtms", "All attachments processed"), 3000);
                        } else {
                            attachmentManager._notify(i18n.dtr("ubtms", "Attachment has been processed"), 3000);
                        }
                        attachmentManager.uploadCompleted();
                    }
                    return;
                }

                var currentFilePath = filePaths[currentIndex];
                var fileNum = currentIndex + 1;
                currentIndex++;

                if (filePaths.length > 1) {
                    attachmentManager._statusMessage = i18n.dtr("ubtms", "Uploading %1 of %2...").arg(fileNum).arg(filePaths.length);
                    attachmentManager._notify(attachmentManager._statusMessage, 2000);
                }

                python.call("backend.attachment_upload", [
                    path,
                    attachmentManager.account_id,
                    currentFilePath,
                    attachmentManager.resource_type,
                    attachmentManager.resource_id
                ], function (res) {
                    attachmentManager._pendingUploadCount = filePaths.length - currentIndex;

                    if (res && res > 0) {
                        successCount++;
                        if (currentIndex < filePaths.length) {
                            attachmentManager.uploadCompleted();
                        }
                    } else {
                        failCount++;
                        console.warn("[AttachmentManager] No response or failed attachment_upload for:", currentFilePath);
                    }

                    uploadNext();
                });
            }

            uploadNext();
        });
    }

    // ----------- EXPORT dialog (Open with…) -----------
    Component {
        id: contentExporterComponent

        ContentPickerDialog {
            id: exportDlg
            isExport: true    // exporting a local file to another app
            // fileUrl will be assigned when we open this dialog
        }
    }

    function openContentPicker() {
        Qt.inputMethod.hide();
        if (_busy) {
            return;
        }

        if (account_id !== 0 && resource_id <= 0) {
            _notify(i18n.dtr("ubtms", "Please save first before adding attachments to a server account"), 3500);
            return;
        }

        try {
            PopupUtils.open(contentPickerComponent, attachmentManager, {
                host: attachmentManager
            });
            console.log("[AttachmentManager] ContentPickerDialog (import) opened");
        } catch (e) {
            console.error("[AttachmentManager] Failed to open import dialog:", e);
        }
    }

    // Helper to open a local file via the export dialog
    function openFileWithDialog(fileUrl) {
        try {
            var url = (fileUrl && fileUrl.indexOf("file://") === 0) ? fileUrl : "file://" + fileUrl;
            var inst = PopupUtils.open(contentExporterComponent, {
                host: attachmentManager
            });
            if (inst) {
                inst.fileUrl = url; // pass file to dialog
                console.log("[AttachmentManager] ContentPickerDialog (export) opened for", url);
            } else {
                console.warn("[AttachmentManager] Export dialog instance missing; falling back to Qt.openUrlExternally");
                Qt.openUrlExternally(url);
            }
        } catch (e) {
            console.error("[AttachmentManager] openFileWithDialog error:", e);
            Qt.openUrlExternally(fileUrl);
        }
    }

    // ----------- Wiring: listen to activeTransfer (optional) -----------
    Connections {
        target: attachmentManager.activeTransfer
        onStateChanged: {
            if (!attachmentManager.activeTransfer)
                return;
            if (attachmentManager.activeTransfer.state === ContentTransfer.Charged) {
                _importItems = attachmentManager.activeTransfer.items || [];
                console.log("ImportItems count:", _importItems.length);
                // Uploads already handled in onFilesImported()
            }
        }
    }

    // ----------- Handle backend_bridge events -----------
    function _handleSyncEvent(data) {
        if (!data || !data.event)
            return;

        switch (data.event) {
        case "ondemand_upload_message":
            attachmentManager._statusMessage = data.payload;
            attachmentManager._notify(data.payload, 2500);
            break;
        case "ondemand_upload_completed":
            if (attachmentManager._isBatchUploading || attachmentManager._pendingUploadCount > 0) {
                // Batch upload lifecycle is handled directly by uploadFiles() callbacks
                break;
            }
            if (data.payload === true) {
                attachmentManager._notify(i18n.dtr("ubtms", "Attachment has been processed"), 3000);
                attachmentManager.uploadCompleted();
            } else {
                var errMsg = attachmentManager._statusMessage ? attachmentManager._statusMessage : i18n.dtr("ubtms", "Failed to upload");
                if (errMsg.indexOf("Error") === -1 && errMsg.indexOf("failed") === -1 && errMsg.indexOf("Failed") === -1) {
                    errMsg = i18n.dtr("ubtms", "Failed to upload") + ": " + errMsg;
                }
                attachmentManager._notify(errMsg, 4000);
                attachmentManager.uploadFailed();
            }
            break;
        }
    }

    // ----------- Public list API (internal model only) -----------
    function setAttachments(items) {
        if (!_usingInternalModel) {
            console.warn("[AttachmentManager] setAttachments ignored: external model is bound.");
            return;
        }
        internalModel.clear();
        if (!items || !items.length)
            return;
        var seenKeys = {};
        for (var i = 0; i < items.length; i++) {
            var item = items[i];
            var key = item.odoo_record_id && item.odoo_record_id > 0
                ? ("odoo_" + item.odoo_record_id + "_" + (item.account_id !== undefined ? item.account_id : attachmentManager.account_id))
                : ("local_" + (item.name || "") + "_" + (item.size || 0) + "_" + (item.account_id !== undefined ? item.account_id : attachmentManager.account_id));
            if (!seenKeys[key]) {
                seenKeys[key] = true;
                internalModel.append(_normalizeItem(item));
            }
        }
    }

    function clearAttachments() {
        if (!_usingInternalModel) {
            console.warn("[AttachmentManager] clearAttachments ignored: external model is bound.");
            return;
        }
        internalModel.clear();
    }

    function appendAttachment(item) {
        if (!_usingInternalModel) {
            console.warn("[AttachmentManager] appendAttachment ignored: external model is bound.");
            return;
        }
        internalModel.append(_normalizeItem(item));
    }

    // ----------- Helpers -----------
    function _notify(msg, ms) {
        if (notifier && notifier.open) {
            notifier.open(msg, ms || 2000);
        } else {
            console.log("[AttachmentManager]", msg);
        }
    }

    function _normalizeItem(obj) {
        if (!obj)
            obj = {};
        return {
            id: obj.id !== undefined ? obj.id : obj.attachment_id,
            name: obj.name !== undefined ? obj.name : (obj.filename || obj.title || ""),
            url: obj.url !== undefined ? obj.url : (obj.fileUrl || ""),
            mimetype: obj.mimetype !== undefined ? obj.mimetype : (obj.mime || "application/octet-stream"),
            size: obj.size !== undefined ? obj.size : (obj.bytes || 0),
            created: obj.created !== undefined ? obj.created : (obj.created_at || obj.date || ""),
            account_id: obj.account_id !== undefined ? obj.account_id : attachmentManager.account_id,
            odoo_record_id: obj.odoo_record_id !== undefined ? obj.odoo_record_id : 0,
            _raw: obj
        };
    }

    function _metaLine(mime, sz, createdStr) {
        var parts = [];
        if (mime)
            parts.push(mime);
        if (createdStr)
            parts.push(createdStr);
        return parts.join(" • ");
    }

    function _metaLineLabel(mime, sz) {
        var label = "Document";
        if (mime.indexOf("image/") === 0) label = "Image";
        else if (mime.indexOf("application/pdf") === 0) label = "PDF Document";
        else if (mime.indexOf("audio/") === 0) label = "Audio file";
        else if (mime.indexOf("video/") === 0) label = "Video file";
        else if (mime.indexOf("spreadsheet") !== -1 || mime.indexOf("excel") !== -1 || mime.indexOf("sheet") !== -1) label = "Spreadsheet";

        return label;
    }

    function _fmtSize(bytes) {
        if (typeof bytes !== "number")
            return bytes;
        var thresh = 1024.0;
        if (bytes < thresh)
            return bytes + " B";
        var units = ["KB", "MB", "GB", "TB"];
        var u = -1;
        do {
            bytes /= thresh;
            ++u;
        } while (bytes >= thresh && u < units.length - 1)
        return bytes.toFixed(1) + " " + units[u];
    }

    function _iconBoxColor(mime) {
        if (!mime) return "#607D8B";
        if (mime.indexOf("image/") === 0) return "#009688"; // Teal
        if (mime.indexOf("application/pdf") === 0) return "#D32F2F"; // Red
        if (mime.indexOf("word") !== -1 || mime.indexOf("opendocument.text") === 0 || mime.indexOf("document") !== -1) return "#1976D2"; // Blue
        if (mime.indexOf("audio/") === 0) return "#7B1FA2"; // Purple
        if (mime.indexOf("video/") === 0) return "#388E3C"; // Green
        if (mime.indexOf("spreadsheet") !== -1 || mime.indexOf("excel") !== -1 || mime.indexOf("sheet") !== -1) return "#F57C00"; // Orange
        return "#607D8B";
    }

    function _iconLightBgColor(mime) {
        if (!mime) return "#F5F5F5";
        if (mime.indexOf("image/") === 0) return "#E0F2F1";
        if (mime.indexOf("application/pdf") === 0) return "#FFEBEE";
        if (mime.indexOf("word") !== -1 || mime.indexOf("opendocument.text") === 0 || mime.indexOf("document") !== -1) return "#E3F2FD";
        if (mime.indexOf("audio/") === 0) return "#F3E5F5";
        if (mime.indexOf("video/") === 0) return "#E8F5E9";
        if (mime.indexOf("spreadsheet") !== -1 || mime.indexOf("excel") !== -1 || mime.indexOf("sheet") !== -1) return "#FFF3E0";
        return "#F5F5F5";
    }

    function _iconName(mime) {
        if (!mime)
            return "document-open";
        if (mime.indexOf("image/") === 0)
            return "image-x-generic-symbolic";
        if (mime.indexOf("video/") === 0)
            return "video-x-generic-symbolic";
        if (mime.indexOf("audio/") === 0)
            return "audio-x-generic-symbolic";
        if (mime.indexOf("application/pdf") === 0)
            return "application-pdf-symbolic";
        if (mime.indexOf("spreadsheet") !== -1 || mime.indexOf("excel") !== -1 || mime.indexOf("sheet") !== -1)
            return "x-office-spreadsheet-symbolic";
        if (mime.indexOf("word") !== -1 || mime.indexOf("document") !== -1)
            return "x-office-document-symbolic";
        return "document";
    }

    //  FileSmart(record) – avoids Gallery duplicates for images
    function openFileSmart(record) {
        if (!record) return;

        var fileUrl = record.url || "";
        var url = (fileUrl && fileUrl.indexOf("file://") === 0) ? fileUrl : "file://" + fileUrl;
        var m = record.mimetype || "application/octet-stream";

        // For images, open our in-app preview (no ContentHub duplication)
        if (m.indexOf("image/") === 0) {
            console.log("Showing in builtin image viewer");
            _showImageInApp(record);
            return;
        }

        // For everything else, use the ContentHub export flow (“Open with…”)
        try {
            var inst = PopupUtils.open(contentExporterComponent);
            if (inst) {
                inst.fileUrl = url;
                console.log("[AttachmentManager] ContentPickerDialog (export) opened for", url);
            } else {
                console.warn("[AttachmentManager] Export dialog missing; fallback to external open");
                Qt.openUrlExternally(url);
            }
        } catch (e) {
            console.error("[AttachmentManager] openFileSmart/export error:", e);
            Qt.openUrlExternally(url);
        }
    }

    function _deleteAttachment(rec) {
        if (!rec || !rec.odoo_record_id) {
            _notify(i18n.dtr("ubtms", "Cannot delete: missing Odoo ID"), 2500);
            return;
        }
        
        var dialog = PopupUtils.open(deleteConfirmationComponent, attachmentManager, {
            attachmentName: rec.name,
            attachmentRecord: rec
        });
    }

    Component {
        id: deleteConfirmationComponent
        Dialog {
            id: diag
            property string attachmentName: ""
            property var attachmentRecord: null
            
            title: i18n.dtr("ubtms", "Delete Attachment")
            text: i18n.dtr("ubtms", "Are you sure you want to delete '%1'?").arg(attachmentName)
            
            Button {
                text: i18n.dtr("ubtms", "Cancel")
                onClicked: PopupUtils.close(diag)
            }
            
            Button {
                text: i18n.dtr("ubtms", "Delete")
                color: LomiriColors.red
                onClicked: {
                    PopupUtils.close(diag);
                    _executeDelete(attachmentRecord);
                }
            }
        }
    }

    function _executeDelete(rec) {
        _busy = true;
        _statusMessage = i18n.dtr("ubtms", "Deleting attachment...");
        python.call("backend.resolve_qml_db_path", ["ubtms"], function (path) {
            if (!path) {
                _busy = false;
                _statusMessage = "";
                _notify(i18n.dtr("ubtms", "Database not found"), 2500);
                return;
            }
            python.call("backend.attachment_delete", [path, rec.account_id || attachmentManager.account_id, rec.odoo_record_id], function (res) {
                _busy = false;
                _statusMessage = "";
                if (res && res.success) {
                    _notify(i18n.dtr("ubtms", "Attachment deleted"), 2000);
                    attachmentManager.uploadCompleted(); // Refresh
                } else {
                    var errMsg = (res && res.error) ? res.error : i18n.dtr("ubtms", "Failed to delete attachment");
                    _notify(errMsg, 3500);
                }
            });
        });
    }


    function _showImageInApp(record) {
        try {
            var fileUrl = record.url || "";
            var url = (fileUrl && fileUrl.indexOf("file://") === 0) ? fileUrl : "file://" + fileUrl;

            if (typeof imagePreviewer === "undefined" || !imagePreviewer) {
                console.warn("[AttachmentManager] imagePreviewer not available; opening via export as fallback");
                openFileWithDialog(url);
                return;
            }

            imagePreviewer.imageSource = url;
            imagePreviewer.originalFilename = record.name || "image";
            imagePreviewer.mimetype = record.mimetype || "image/*";

            // hand off IDs so the previewer can track first-save per account/record
            if (typeof imagePreviewer.accountId !== "undefined")
                imagePreviewer.accountId = record.account_id || attachmentManager.account_id;
            if (typeof imagePreviewer.recordId !== "undefined")
                imagePreviewer.recordId = record.odoo_record_id || 0;

            imagePreviewer.notifier = notifier;
            imagePreviewer.visible = true;
        } catch (e) {
            console.error("[AttachmentManager] _showImageInApp error:", e);
        }
    }

    function _downloadAndOpen(rec) {
        if (!rec) return;

        // No Odoo id but we already have a file/url → open directly
        if (rec.odoo_record_id <= 0) {
            if (rec.url && rec.url.toString().length) {
                var u = rec.url.toString();
                if (u.indexOf("http://") === 0 || u.indexOf("https://") === 0) {
                    Qt.openUrlExternally(u);
                } else {
                    // Use smart opener with the full record (handles images vs others)
                    openFileSmart(rec);
                }
                return;
            }
            attachmentManager._notify("Attachment missing identifiers", 2500);
            return;
        }

        var fname = (rec.name && rec.name.length) ? rec.name : "attachment";
        var mime = rec.mimetype || "application/octet-stream";

        python.call("backend.get_existing_attachment_path", [fname, mime], function (existingPath) {
            if (existingPath && existingPath.length) {
                console.log("Local copy found; opening");
                // Build a record so openFileSmart() gets all needed fields
                var existingRec = {
                    name: rec.name,
                    url: (existingPath.indexOf("file://") === 0) ? existingPath : ("file://" + existingPath),
                    mimetype: mime,
                    size: rec.size,
                    created: rec.created,
                    account_id: rec.account_id || attachmentManager.account_id,
                    odoo_record_id: rec.odoo_record_id,
                    _raw: rec._raw
                };
                openFileSmart(existingRec);
                return;
            }
            if ((rec.account_id === 0) || (!rec.account_id && attachmentManager.account_id === 0)) {
                attachmentManager._notify(i18n.dtr("ubtms", "Local file not found on device"), 2500);
                return;
            }

            console.log("Local copy not found; downloading…");

            _busy = true;
            python.call("backend.resolve_qml_db_path", ["ubtms"], function (path) {
                if (!path) {
                    _busy = false;
                    attachmentManager._notify("DB not found.", 2500);
                    return;
                }

                python.call("backend.attachment_ondemand_download",
                    [path, rec.account_id || attachmentManager.account_id, rec.odoo_record_id],
                    function (res) {
                        _busy = false;

                        if (!res) {
                            attachmentManager._notify("No response from ondemand_download", 2500);
                            return;
                        }

                        if (res.success === false) {
                            attachmentManager._notify(res.error || "Attachment could not be downloaded", 3500);
                            return;
                        }

                        if (res.type === "binary" && res.data) {
                            var dlName = (res.name && res.name.length) ? res.name : fname;
                            var dlMime = res.mimetype || mime;

                            python.call("backend.ensure_export_file_from_base64",
                                        [dlName, res.data, dlMime],
                                        function (resultPath) {
                                if (!resultPath || !resultPath.length) {
                                    attachmentManager._notify("Failed to prepare file", 2500);
                                    return;
                                }
                                var rec2 = {
                                    name: dlName,
                                    url: (resultPath.indexOf("file://") === 0) ? resultPath : ("file://" + resultPath),
                                    mimetype: dlMime,
                                    size: rec.size,
                                    created: rec.created,
                                    account_id: rec.account_id || attachmentManager.account_id,
                                    odoo_record_id: rec.odoo_record_id,
                                    _raw: rec._raw
                                };
                                openFileSmart(rec2);
                            });
                        } else if (res.type === "url" && res.url) {
                            Qt.openUrlExternally(res.url);
                        } else {
                            attachmentManager._notify("Attachment has no usable data", 2500);
                        }
                    });
            });
        });
    }

}
