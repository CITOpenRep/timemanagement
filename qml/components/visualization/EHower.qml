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
import Lomiri.Components 1.3
import QtQuick.Layouts 1.11
import QtGraphicalEffects 1.0
import Qt.labs.settings 1.0
import "../../../models/constants.js" as AppConst
import QtQuick.LocalStorage 2.7 as Sql
import ".."
import "../../../models/accounts.js" as Accounts
import "../../../models/global.js" as Global
import "../../features/dashboard/js/chartUtils.js" as ChartUtils

Item {
    id: ehoverMatrix
    width: parent.width
    height: parent.height
    signal quadrantClicked(int quadrant)
    property int selectedAccountId: (typeof accountPicker !== "undefined" && accountPicker && accountPicker.selectedAccountId !== undefined) ? accountPicker.selectedAccountId : -1
    property var selectedUserId: -1
    property bool autoRefreshOnAccountChange: true
    property bool autoLoadOnCompleted: true
    property bool autoRefreshOnVisible: true
    property string quadrant1Hours: "0"
    property string quadrant2Hours: "0"
    property string quadrant3Hours: "0"
    property string quadrant4Hours: "0"

    function refreshQuadrants(startDate, endDate, userId, accountId) {
        if (accountId !== undefined && accountId !== null) {
            selectedAccountId = Number(accountId);
        } else if (typeof accountPicker !== "undefined" && accountPicker && accountPicker.selectedAccountId !== undefined) {
            selectedAccountId = Number(accountPicker.selectedAccountId);
        }
        if (userId !== undefined && userId !== null) {
            selectedUserId = userId;
        } else {
            var userFilter = Global.getDashboardUserFilter();
            if (userFilter && userFilter.userId !== undefined && userFilter.userId !== null) {
                selectedUserId = userFilter.userId;
            }
        }
        var sDate = startDate;
        var eDate = endDate;
        if (sDate === undefined || eDate === undefined) {
            var filterData = Global.getDateRangeFilter();
            sDate = (filterData && filterData.isFiltered) ? filterData.startDate : "";
            eDate = (filterData && filterData.isFiltered) ? filterData.endDate : "";
        }
        var result = getQuadrantHoursFromAllInstances(selectedAccountId, sDate, eDate, selectedUserId);
        quadrant1Hours = result[1] + "H";
        quadrant2Hours = result[2] + "H";
        quadrant3Hours = result[3] + "H";
        quadrant4Hours = result[4] + "H";
    }

    // TODO: Move it to Utils
    function getQuadrantHoursFromAllInstances(accountId, startDate, endDate, userId) {
        var db = Sql.LocalStorage.openDatabaseSync("myDatabase", "1.0", "My Database", 1000000);
        var quadrantHours = {
            1: 0.0,
            2: 0.0,
            3: 0.0,
            4: 0.0
        };

        try {
            db.transaction(function (tx) {
                var rs;
                var conditions = ["(status IS NULL OR status != 'deleted')"];
                var params = [];

                var targetAccountId = (accountId !== undefined && accountId !== null) ? accountId : selectedAccountId;
                if (targetAccountId !== -1 && targetAccountId !== "-1" && targetAccountId !== undefined && targetAccountId !== null) {
                    conditions.push("account_id = ?");
                    params.push(Number(targetAccountId));
                }
                if (startDate) {
                    conditions.push("DATE(record_date) >= DATE(?)");
                    params.push(startDate);
                }
                if (endDate) {
                    conditions.push("DATE(record_date) <= DATE(?)");
                    params.push(endDate);
                }
                var uid = (userId !== undefined && userId !== null) ? userId : selectedUserId;
                if (uid !== -1 && uid !== "-1") {
                    var userFilter = Accounts.buildUserFilterSQL(uid, targetAccountId, "");
                    if (userFilter.clause) {
                        conditions.push(userFilter.clause);
                        params = params.concat(userFilter.params);
                    }
                }

                var query = "SELECT quadrant_id, SUM(unit_amount) as total FROM account_analytic_line_app WHERE " + conditions.join(" AND ") + " GROUP BY quadrant_id";
                rs = tx.executeSql(query, params);

                for (var i = 0; i < rs.rows.length; i++) {
                    var qid = rs.rows.item(i).quadrant_id;
                    var total = rs.rows.item(i).total;
                    if (qid === null || qid < 1 || qid > 4)
                        qid = 1;
                    if (qid >= 1 && qid <= 4 && total !== null) {
                        quadrantHours[qid] += parseFloat(total);
                    }
                }
            });
        } catch (err) {
            console.error("ERROR during quadrant aggregation:", err);
        }

        return {
            1: ChartUtils.formatWholeHours(quadrantHours[1]),
            2: ChartUtils.formatWholeHours(quadrantHours[2]),
            3: ChartUtils.formatWholeHours(quadrantHours[3]),
            4: ChartUtils.formatWholeHours(quadrantHours[4])
        };
    }

    Text {
        id: headlabel
        text: i18n.dtr("ubtms","Time spent based on priorities")
        font.pixelSize: units.gu(2)
        color: AppTheme.textSecondary
        anchors.topMargin: 5
        horizontalAlignment: Text.AlignHCenter
        anchors.horizontalCenter: parent.horizontalCenter
    }

    ColumnLayout {
        anchors.top: headlabel.bottom
        anchors.bottom: parent.bottom
        anchors.leftMargin: units.gu(-3)
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 1
        spacing: 1

        // Horizontal Axis Labels
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: units.gu(4)
            spacing: 10

            // Spacer for left vertical axis
            Rectangle {
                width: units.gu(5)
                color: "transparent"
            }

            Text {
                text: i18n.dtr("ubtms", "URGENT")
                font.bold: true
                font.pixelSize: units.gu(2)
                color: AppTheme.textPrimary
                horizontalAlignment: Text.AlignHCenter
                Layout.alignment: Qt.AlignHCenter
                Layout.fillWidth: true
            }

            Text {
                text: i18n.dtr("ubtms", "NOT URGENT")
                font.bold: true
                font.pixelSize: units.gu(2)
                color: AppTheme.textPrimary
                horizontalAlignment: Text.AlignHCenter
                Layout.alignment: Qt.AlignHCenter
                Layout.fillWidth: true
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            // Vertical Axis Labels
            ColumnLayout {
                Layout.preferredWidth: units.gu(6)
                Layout.fillHeight: true

                Rectangle {
                    Layout.fillHeight: true
                    color: "transparent"

                    Text {
                        text: i18n.dtr("ubtms", "IMPORTANT")
                        font.bold: true
                        font.pixelSize: units.gu(2)
                        color: AppTheme.textPrimary
                        anchors.verticalCenter: parent.verticalCenter
                        //anchors.horizontalCenter: parent.horizontalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: units.gu(-1)
                        rotation: -90
                    }
                }

                Rectangle {
                    Layout.fillHeight: true
                    color: "transparent"

                    Text {
                        text: i18n.dtr("ubtms", "NOT IMPORTANT")
                        font.bold: true
                        font.pixelSize: units.gu(2)
                        color: AppTheme.textPrimary
                        anchors.verticalCenter: parent.verticalCenter
                        //anchors.horizontalCenter: parent.horizontalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: units.gu(-3)
                        rotation: -90
                    }
                }
            }

            // The Eisenhower Matrix Grid
            GridLayout {
                id: matrix
                Layout.fillWidth: true
                Layout.fillHeight: true
                //Layout.margins:  units.gu(1)
                columns: 2
                rowSpacing: 5
                columnSpacing: 5

                // Q1 - Urgent & Important
                Rectangle {
                    id: q1Rect
                    color: AppTheme.quadrantQ1
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: units.gu(1)
                    scale: 1.0
                    transformOrigin: Item.Center

                    Behavior on scale {
                        NumberAnimation {
                            duration: 100
                            easing.type: Easing.InOutQuad
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        onPressed: q1Rect.scale = 0.97
                        onReleased: {
                            q1Rect.scale = 1.0;
                            ehoverMatrix.quadrantClicked(1);
                        }
                        onCanceled: q1Rect.scale = 1.0
                    }

                    Column {
                        anchors.centerIn: parent
                        width: parent.width - units.gu(2)
                        spacing: units.gu(1)
                        Item {
                            width: units.gu(4)
                            height: units.gu(4)
                            anchors.horizontalCenter: parent.horizontalCenter

                            Image {
                                id: q1IconImg
                                anchors.fill: parent
                                source: "../../images/q1.png"
                                fillMode: Image.PreserveAspectFit
                                visible: false
                            }

                            ColorOverlay {
                                anchors.fill: q1IconImg
                                source: q1IconImg
                                color: AppTheme.quadrantQ1Fg
                            }
                        }

                        Text {
                            text: i18n.dtr("ubtms", "Do First")
                            font.bold: true
                            font.pixelSize: units.gu(1.5)
                            color: AppTheme.quadrantQ1Fg
                            horizontalAlignment: Text.AlignHCenter
                            anchors.horizontalCenter: parent.horizontalCenter
                        }

                        Text {
                            width: parent.width
                            text: quadrant1Hours
                            font.pixelSize: units.gu(5)
                            minimumPixelSize: units.gu(2)
                            fontSizeMode: Text.HorizontalFit
                            font.bold: true
                            color: AppTheme.quadrantQ1Fg
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }
                }

                // Q2 - Not Urgent & Important
                Rectangle {
                    id: q2Rect
                    color: AppTheme.quadrantQ2
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: units.gu(1)
                    scale: 1.0
                    transformOrigin: Item.Center

                    Behavior on scale {
                        NumberAnimation {
                            duration: 100
                            easing.type: Easing.InOutQuad
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        onPressed: q2Rect.scale = 0.97
                        onReleased: {
                            q2Rect.scale = 1.0;
                            ehoverMatrix.quadrantClicked(2);
                        }
                        onCanceled: q2Rect.scale = 1.0
                    }

                    Column {
                        anchors.centerIn: parent
                        width: parent.width - units.gu(2)
                        spacing: units.gu(1)
                        Item {
                            width: units.gu(4)
                            height: units.gu(4)
                            anchors.horizontalCenter: parent.horizontalCenter

                            Image {
                                id: q2IconImg
                                anchors.fill: parent
                                source: "../../images/q2.png"
                                fillMode: Image.PreserveAspectFit
                                visible: false
                            }

                            ColorOverlay {
                                anchors.fill: q2IconImg
                                source: q2IconImg
                                color: AppTheme.quadrantQ2Fg
                            }
                        }
                        Text {
                            text: i18n.dtr("ubtms", "Do Next")
                            font.bold: true
                            font.pixelSize: units.gu(1.5)
                            color: AppTheme.quadrantQ2Fg
                            horizontalAlignment: Text.AlignHCenter
                            anchors.horizontalCenter: parent.horizontalCenter
                        }

                        Text {
                            width: parent.width
                            text: quadrant2Hours
                            font.pixelSize: units.gu(5)
                            minimumPixelSize: units.gu(2)
                            fontSizeMode: Text.HorizontalFit
                            font.bold: true
                            color: AppTheme.quadrantQ2Fg
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }
                }

                // Q3 - Urgent & Not Important
                Rectangle {
                    id: q3Rect
                    color: AppTheme.quadrantQ3
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: units.gu(1)
                    scale: 1.0
                    transformOrigin: Item.Center

                    Behavior on scale {
                        NumberAnimation {
                            duration: 100
                            easing.type: Easing.InOutQuad
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        onPressed: q3Rect.scale = 0.97
                        onReleased: {
                            q3Rect.scale = 1.0;
                            ehoverMatrix.quadrantClicked(3);
                        }
                        onCanceled: q3Rect.scale = 1.0
                    }

                    Column {
                        anchors.centerIn: parent
                        width: parent.width - units.gu(2)
                        spacing: units.gu(1)
                        Item {
                            width: units.gu(4)
                            height: units.gu(4)
                            anchors.horizontalCenter: parent.horizontalCenter

                            Image {
                                id: q3IconImg
                                anchors.fill: parent
                                source: "../../images/q3.png"
                                fillMode: Image.PreserveAspectFit
                                visible: false
                            }

                            ColorOverlay {
                                anchors.fill: q3IconImg
                                source: q3IconImg
                                color: AppTheme.quadrantQ3Fg
                            }
                        }

                        Text {
                            text: i18n.dtr("ubtms", "Do Later")
                            font.bold: true
                            font.pixelSize: units.gu(1.5)
                            color: AppTheme.quadrantQ3Fg
                            horizontalAlignment: Text.AlignHCenter
                            anchors.horizontalCenter: parent.horizontalCenter
                        }

                        Text {
                            width: parent.width
                            text: quadrant3Hours
                            font.pixelSize: units.gu(5)
                            minimumPixelSize: units.gu(2)
                            fontSizeMode: Text.HorizontalFit
                            font.bold: true
                            color: AppTheme.quadrantQ3Fg
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }
                }

                // Q4 - Not Urgent & Not Important
                Rectangle {
                    id: q4Rect
                    color: AppTheme.quadrantQ4
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: units.gu(1)
                    scale: 1.0
                    transformOrigin: Item.Center

                    Behavior on scale {
                        NumberAnimation {
                            duration: 100
                            easing.type: Easing.InOutQuad
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        onPressed: q4Rect.scale = 0.97
                        onReleased: {
                            q4Rect.scale = 1.0;
                            ehoverMatrix.quadrantClicked(4);
                        }
                        onCanceled: q4Rect.scale = 1.0
                    }

                    Column {
                        anchors.centerIn: parent
                        width: parent.width - units.gu(2)
                        spacing: units.gu(1)
                        Item {
                            width: units.gu(4)
                            height: units.gu(4)
                            anchors.horizontalCenter: parent.horizontalCenter

                            Image {
                                id: q4IconImg
                                anchors.fill: parent
                                source: "../../images/q4.png"
                                fillMode: Image.PreserveAspectFit
                                visible: false
                            }

                            ColorOverlay {
                                anchors.fill: q4IconImg
                                source: q4IconImg
                                color: AppTheme.quadrantQ4Fg
                            }
                        }
                        Text {
                            text: i18n.dtr("ubtms", "Don't do")
                            font.bold: true
                            font.pixelSize: units.gu(1.5)
                            color: AppTheme.quadrantQ4Fg
                            horizontalAlignment: Text.AlignHCenter
                            anchors.horizontalCenter: parent.horizontalCenter
                        }

                        Text {
                            width: parent.width
                            text: quadrant4Hours
                            font.pixelSize: units.gu(5)
                            minimumPixelSize: units.gu(2)
                            fontSizeMode: Text.HorizontalFit
                            font.bold: true
                            color: AppTheme.quadrantQ4Fg
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }
                }
            }
        }
    }

    Connections {
        target: autoRefreshOnAccountChange ? accountPicker : null

        onAccepted: function (id, name) {
            ehoverMatrix.selectedAccountId = id;
            refreshQuadrants();
        }
    }

    Connections {
        target: (typeof mainView !== "undefined" && mainView) ? mainView : ((typeof rootApp !== "undefined" && rootApp) ? rootApp : null)
        onGlobalDashboardUserChanged: function (userId, userName) {
            var filterData = Global.getDateRangeFilter();
            var sDate = (filterData && filterData.isFiltered) ? filterData.startDate : "";
            var eDate = (filterData && filterData.isFiltered) ? filterData.endDate : "";
            var accId = (typeof accountPicker !== "undefined" && accountPicker.selectedAccountId !== undefined) ? accountPicker.selectedAccountId : selectedAccountId;
            refreshQuadrants(sDate, eDate, userId, accId);
        }
    }

    Component.onCompleted: {
        if (autoLoadOnCompleted) {
            refreshQuadrants();
        }
    }
    onVisibleChanged: {
        if (visible && autoRefreshOnVisible) {
            refreshQuadrants();
        }
    }
}
