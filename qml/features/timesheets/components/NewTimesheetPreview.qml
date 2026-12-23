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
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3
import Lomiri.Components 1.3
import "../../../components"

/**
 * Non-interactive preview matching Timesheet.qml while dragging the Dashboard BottomEdge.
 * Avoids inserting draft rows into SQLite until the user commits the gesture.
 */
Page {
    id: root

    property string accountName: i18n.dtr("ubtms", "Local Account")

    title: i18n.dtr("ubtms", "Timesheet")

    Rectangle {
        anchors.fill: parent
        color: AppTheme.pageBg
        z: -1
    }

    header: PageHeader {
        id: previewHeader

        StyleHints {
            foregroundColor: AppTheme.headerFg
            backgroundColor: AppTheme.headerBg
            dividerColor: AppTheme.headerDivider
        }

        title: root.title
        contents: SyncHeaderContents {
            title: root.title
            accountId: -1
            modelName: "account.analytic.line"
            localId: 0
            rawStatus: ""
            hasDraft: false
        }

        leadingActionBar.actions: [
            Action {
                iconName: "back"
                text: i18n.dtr("ubtms", "Back")
            }
        ]

        trailingActionBar.numberOfSlots: 1
        trailingActionBar.delegate: Component {
            HeaderActionButton {
                action: modelData
            }
        }
        trailingActionBar.actions: [
            Action {
                iconName: "tick"
                text: i18n.dtr("ubtms", "Save")
            }
        ]
    }

    Item {
        id: previewFormBody
        objectName: "previewFormBody"
        anchors {
            top: parent.top
            topMargin: previewHeader.height
            left: parent.left
            right: parent.right
            bottom: parent.bottom
        }
        enabled: false
        clip: true

        Column {
            id: formColumn
            anchors {
                top: parent.top
                topMargin: units.gu(2.5)
                left: parent.left
                right: parent.right
                leftMargin: units.gu(1)
                rightMargin: units.gu(1)
            }
            spacing: units.gu(1.5)

            Column {
                id: selectorColumn
                width: parent.width
                spacing: units.gu(1)

                Repeater {
                    model: [
                        { label: i18n.dtr("ubtms", "Account"), enabled: true },
                        { label: i18n.dtr("ubtms", "Project"), enabled: true },
                        { label: i18n.dtr("ubtms", "Subproject"), enabled: false },
                        { label: i18n.dtr("ubtms", "Task"), enabled: false },
                        { label: i18n.dtr("ubtms", "Subtask"), enabled: false }
                    ]

                    delegate: Item {
                        id: selectorSlot
                        readonly property var spec: modelData
                        width: selectorColumn.width
                        height: selectorPreview.height

                        InlineOptionSelector {
                            id: selectorPreview
                            width: parent.width
                            labelText: selectorSlot.spec ? selectorSlot.spec.label : ""
                            selectedName: index === 0 ? root.accountName : ""
                            enabledState: selectorSlot.spec ? selectorSlot.spec.enabled : false
                            readOnly: false
                        }
                    }
                }
            }

            Column {
                width: parent.width
                spacing: units.gu(1)

                Row {
                    spacing: units.gu(1.5)

                    Label {
                        id: priorityLabel
                        text: i18n.dtr("ubtms", "Priority")
                        width: units.gu(7)
                        verticalAlignment: Text.AlignVCenter
                        horizontalAlignment: Text.AlignLeft
                    }

                    Icon {
                        name: "help"
                        width: units.gu(2.5)
                        height: units.gu(2.5)
                        color: theme.palette.normal.backgroundText
                        anchors.verticalCenter: priorityLabel.verticalCenter
                    }
                }

                Grid {
                    columns: 2
                    spacing: units.gu(0.5)
                    width: parent.width

                    Repeater {
                        model: [
                            i18n.dtr("ubtms", "Important, Urgent (1)"),
                            i18n.dtr("ubtms", "Important, Not Urgent (2)"),
                            i18n.dtr("ubtms", "Urgent, Not Important (3)"),
                            i18n.dtr("ubtms", "Not Urgent, Not Important (4)")
                        ]

                        delegate: RadioButton {
                            id: priorityBtn
                            text: modelData
                            checked: index === 0
                            contentItem: Text {
                                text: priorityBtn.text
                                font.pixelSize: units.gu(1.5)
                                color: theme.palette.normal.backgroundText
                                leftPadding: priorityBtn.indicator.width + priorityBtn.spacing
                                verticalAlignment: Text.AlignVCenter
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }
            }

            Column {
                width: parent.width
                spacing: units.gu(0.8)

                Label {
                    text: i18n.dtr("ubtms", "Time Tracking")
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    font.bold: true
                    color: AppTheme.textSecondary
                }

                RowLayout {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: units.gu(1)

                    Repeater {
                        model: [
                            i18n.dtr("ubtms", "Manual"),
                            i18n.dtr("ubtms", "Automated")
                        ]

                        delegate: RadioButton {
                            id: modeRadio
                            text: modelData
                            checked: index === 0
                            contentItem: Text {
                                text: modeRadio.text
                                color: theme.palette.normal.backgroundText
                                leftPadding: modeRadio.indicator.width + modeRadio.spacing
                                verticalAlignment: Text.AlignVCenter
                            }
                        }
                    }
                }

                TSButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: units.gu(10)
                    text: "01:00"
                }
            }

            InlineOptionSelector {
                width: parent.width
                labelText: i18n.dtr("ubtms", "Date")
                selectedName: i18n.dtr("ubtms", "Today") + " (" + Qt.formatDate(new Date(), "dd-MM-yyyy") + ")"
                enabledState: true
                readOnly: false
            }

            Column {
                width: parent.width
                spacing: units.gu(1)

                Label {
                    text: i18n.dtr("ubtms", "Description")
                    anchors.left: parent.left
                    anchors.leftMargin: units.gu(1)
                }

                Rectangle {
                    width: parent.width
                    height: units.gu(14)
                    color: "transparent"
                    radius: units.gu(0.5)
                    border.width: units.gu(0.1)
                    border.color: AppTheme.borderColor

                    Rectangle {
                        width: units.gu(3)
                        height: units.gu(3)
                        radius: units.gu(0.5)
                        color: AppTheme.accent
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: units.gu(1)

                        Icon {
                            name: "microphone"
                            width: units.gu(1.5)
                            height: units.gu(1.5)
                            anchors.centerIn: parent
                            color: "white"
                        }
                    }
                }
            }
        }
    }
}
