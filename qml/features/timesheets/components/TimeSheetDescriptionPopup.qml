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
import Lomiri.Components.Popups 1.3
import Lomiri.Components 1.3
import "../../../../models/timesheet.js" as Model
import "../../../../models/accounts.js" as Accounts
import "../../../components"
import "../../../../models/utils.js" as Utils

Item {
    id: popupWrapper
    width: 0
    height: 0

    // Public properties
    property int timesheetId: 0
    property string timesheetName: ""
    property string elapsedTime: ""
    property bool hasTask: false
    property bool isLocalAccount: false

    // Signals
    signal saved(string description, string status)
    signal finalized(bool success, string message)
    signal cancelled

    Component {
        id: dialogComponent

        Dialog {
            id: popupDialog
            title: i18n.dtr("ubtms", "Add Description to Timesheet")

            // Dark mode friendly styling
            StyleHints {
                backgroundColor: theme.palette.normal.background
                foregroundColor: theme.palette.normal.backgroundText
            }

            // Content
            Column {
                width: units.gu(50)
                spacing: units.gu(2)

                // Show elapsed time
                Row {
                    spacing: units.gu(1)
                    Label {
                        text: "Time Recorded:"
                        font.bold: true
                    }
                    Label {
                        text: popupWrapper.elapsedTime
                        color: AppTheme.accent
                        font.bold: true
                    }
                }

                // Description label
                Label {
                    text: "Description/Notes:"
                    font.bold: true
                }

                // Description text area
                ScrollView {
                    width: parent.width
                    height: units.gu(15)

                    TextArea {
                        id: descriptionText
                        placeholderText: "Enter a description for this timesheet entry..."
                        text: popupWrapper.timesheetName
                        wrapMode: TextArea.Wrap
                        selectByMouse: true

                        // Style for better visibility
                        color: theme.palette.normal.backgroundText

                        Component.onCompleted: {
                            // Focus and select all text for easy editing
                            forceActiveFocus();
                            selectAll();
                        }
                    }
                }

                // Help text
                Label {
                    text: popupWrapper.isLocalAccount ? "• Save as Draft: Keeps timesheet as draft for later editing\n• Finalize: Marks timesheet as saved" : (popupWrapper.hasTask ? "• Save: Keeps timesheet as draft for later editing\n• Finalize: Marks timesheet as ready for sync" : "• Save: Keeps timesheet as draft for later editing\n• Note: Finalize is only available for timesheets with tasks")
                    color: theme.palette.normal.backgroundText
                    opacity: 0.7
                    font.pixelSize: units.gu(1.8)
                    wrapMode: Text.WordWrap
                    width: parent.width
                }
            }

            // Buttons
            Button {
                id: saveButton
                text: "Save as Draft"
                color: LomiriColors.blue
                onClicked: {
                    var description = descriptionText.text.trim();
                    var result = updateTimesheetDescription(description, "draft");
                    if (result.success) {
                        popupWrapper.saved(description, "draft");
                        PopupUtils.close(popupDialog);
                    } else {
                        console.error("Failed to save timesheet:", result.error);
                        popupWrapper.finalized(false, result.error || "Failed to save draft");
                    }
                }
            }

            Button {
                id: finalizeButton
                text: popupWrapper.isLocalAccount ? "Save & Finalize" : "Finalize"
                color: LomiriColors.green
                visible: popupWrapper.isLocalAccount || popupWrapper.hasTask
                onClicked: {
                    var description = descriptionText.text.trim();
                    var targetStatus = popupWrapper.isLocalAccount ? "saved" : "updated";
                    var result = updateTimesheetDescription(description, targetStatus);
                    if (result.success) {
                        popupWrapper.saved(description, targetStatus);
                        popupWrapper.finalized(true, popupWrapper.isLocalAccount ? "Timesheet has been saved successfully" : "Timesheet is now ready to be synced to Odoo");
                        PopupUtils.close(popupDialog);
                    } else {
                        console.error("Failed to finalize timesheet:", result.error);
                        popupWrapper.finalized(false, result.error || "Both Project and Task must be selected before syncing");
                    }
                }
            }

            Button {
                text: "Cancel"
                color: LomiriColors.warmGrey
                onClicked: {
                    popupWrapper.cancelled();
                    PopupUtils.close(popupDialog);
                }
            }
        }
    }

    // Function to update timesheet description and status
    function updateTimesheetDescription(description, status) {
        if (!popupWrapper.timesheetId || popupWrapper.timesheetId <= 0) {
            return {
                success: false,
                error: "Invalid timesheet ID"
            };
        }

        try {
            // Get current timesheet details (without account filter for now)
            var currentDetails = Model.getTimeSheetDetails(popupWrapper.timesheetId);
            console.log("TimeSheetDescriptionPopup: Retrieved timesheet details:", JSON.stringify(currentDetails));

            if (!currentDetails || currentDetails.instance_id === undefined || currentDetails.instance_id === null) {
                return {
                    success: false,
                    error: "Could not retrieve timesheet details"
                };
            }

            // Determine user_id with fallback
            var userId = currentDetails.user_id;
            if (currentDetails.instance_id === 0) {
                if (!userId || userId <= 0) userId = 1;
            } else if (!userId || userId <= 0) {
                userId = Accounts.getCurrentUserOdooId(currentDetails.instance_id);
                console.log("TimeSheetDescriptionPopup: Using fallback current user:", userId);
            } else {
                console.log("TimeSheetDescriptionPopup: Using existing user_id:", userId);
            }

            // Convert date from display format (M/d/yyyy) to ISO format (yyyy-MM-dd) for sync compatibility
            var isoDate = Utils.convertToISODate(currentDetails.record_date);

            // Update the timesheet with new description
            var timesheet_data = {
                'id': popupWrapper.timesheetId,
                'instance_id': currentDetails.instance_id,
                'record_date': isoDate,
                'project': currentDetails.project_id,
                'task': currentDetails.task_id,
                'subprojectId': currentDetails.sub_project_id,
                'subTask': currentDetails.sub_task_id,
                'description': description,
                'unit_amount': Utils.convertHHMMtoDecimalHours(popupWrapper.elapsedTime),
                'quadrant': currentDetails.quadrant_id || 1,
                'status': status,
                'timer_type': currentDetails.timer_type || "manual",
                'user_id': userId
            };

            console.log("TimeSheetDescriptionPopup: Saving timesheet data:", JSON.stringify(timesheet_data));

            // Use the appropriate function based on status
            if (status === "updated" || status === "saved") {
                // For finalize: first save the description, then mark as ready/saved
                var saveResult = Model.saveTimesheet(timesheet_data);
                if (saveResult.success) {
                    if (currentDetails.instance_id === 0 || status === "saved") {
                        return Model.markTimesheetAsSavedById(popupWrapper.timesheetId);
                    } else {
                        return Model.markTimesheetAsReadyById(popupWrapper.timesheetId);
                    }
                } else {
                    return saveResult;
                }
            } else {
                // For draft status, just save
                var result = Model.saveTimesheet(timesheet_data);
                return result;
            }
        } catch (e) {
            console.error("Error updating timesheet description:", e);
            return {
                success: false,
                error: e.toString()
            };
        }
    }

    // Public function to open the popup
    function open(timesheetId, timesheetName, elapsedTime) {
        popupWrapper.timesheetId = timesheetId || 0;
        popupWrapper.timesheetName = timesheetName || "";
        popupWrapper.elapsedTime = elapsedTime || "00:00";

        // Check if timesheet has a task to determine if Finalize button should be shown
        if (popupWrapper.timesheetId > 0) {
            var timesheetDetails = Model.getTimeSheetDetails(popupWrapper.timesheetId);
            popupWrapper.isLocalAccount = (timesheetDetails.instance_id === 0);
            popupWrapper.hasTask = (timesheetDetails.task_id && timesheetDetails.task_id > 0) || (timesheetDetails.sub_task_id && timesheetDetails.sub_task_id > 0);
            console.log("TimeSheetDescriptionPopup: Timesheet", popupWrapper.timesheetId, "isLocalAccount:", popupWrapper.isLocalAccount, "hasTask:", popupWrapper.hasTask, "task_id:", timesheetDetails.task_id, "sub_task_id:", timesheetDetails.sub_task_id);
        } else {
            popupWrapper.isLocalAccount = false;
            popupWrapper.hasTask = false;
        }

        PopupUtils.open(dialogComponent);
    }
}
