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
import QtCharts 2.0
import QtQuick.Controls 2.2
import "../../../models/utils.js" as Utils
import "../../../models/project.js" as Project
import "../../../models/accounts.js" as Account
import "../../../models/global.js" as Global
import "../../features/dashboard/js/chartUtils.js" as ChartUtils
import ".."

Item {
    id: root
    width: parent.width
    implicitHeight: chartTitle.height + pieChart.height + customLegend.height + units.gu(2)

    // account used to fetch data; numeric -1 indicates "all accounts"
    property int selectedAccountId: accountPicker.selectedAccountId
    property var selectedUserId: -1
    property bool autoRefreshOnAccountChange: true
    property bool autoLoadOnCompleted: true

    property alias chartTitleText: chartTitle.text
    property alias series: pieSeries

    // Custom styled title overlay
    Text {
        id: chartTitle
        text: i18n.dtr("ubtms", "Most Time-Consuming Projects")
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        font.pixelSize: units.gu(2)
        color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "White" : "#444"
        padding: units.gu(1.5)
    }

    // Main ChartView below the title
    ChartView {
        id: pieChart
        anchors.top: chartTitle.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        height: width

        backgroundColor: "transparent"

        antialiasing: true
        title: ""
        legend.visible: false
        legend.alignment: Qt.AlignBottom
        legend.labelColor: "black"
        legend.font.pixelSize: units.gu(1.3)

        margins.top: 1
        margins.bottom: 1
        margins.left: 1
        margins.right: 1

        PieSeries {
            id: pieSeries
            size: 0.6
            holeSize: 0.3
            horizontalPosition: 0.5
            verticalPosition: 0.45
            
            onHovered: {
                if (state) {
                    hoverText.text = slice.label + " — " + ChartUtils.formatLogDuration(slice.value);
                    slice.exploded = true;

                    // Compute dynamic tool-tip position based on slice radius, angles, and aspect ratio sizing
                    var r = spanAreaSize() / 2;
                    var angle = (slice.startAngle + slice.angleSpan / 2) * Math.PI / 180;
                    
                    var cx = pieChart.plotArea.x + pieChart.plotArea.width * pieSeries.horizontalPosition;
                    var cy = pieChart.plotArea.y + pieChart.plotArea.height * (1.0 - pieSeries.verticalPosition);

                    var intendedX = cx + (r * Math.cos(angle)) - hoverInfo.width / 2;
                    var intendedY = cy - (r * Math.sin(angle)) - hoverInfo.height;
                    
                    if (intendedX < 0) intendedX = units.gu(1);
                    if (intendedX + hoverInfo.width > pieChart.width) intendedX = pieChart.width - hoverInfo.width - units.gu(1);
                    if (intendedY < 0) intendedY = units.gu(1);
                    
                    hoverInfo.x = intendedX;
                    hoverInfo.y = intendedY;

                } else {
                    hoverText.text = "";
                    slice.exploded = false;
                }
            }

            function spanAreaSize() {
                var w = pieChart.plotArea.width;
                var h = pieChart.plotArea.height;
                var baseRadius = pieSeries.size * Math.min(w, h);
                return baseRadius
            }
        }
    }

    Rectangle {
        id: hoverInfo
        x: pieChart.width / 2 - width / 2
        y: units.gu(2)
        width: Math.min(hoverText.implicitWidth + units.gu(3), parent.width - units.gu(2))
        height: hoverText.implicitHeight + units.gu(1.5)
        color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#555" : "#FFF"
        border.color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#888" : "#ccc"
        border.width: 1
        radius: units.gu(0.5)
        opacity: hoverText.text !== "" ? 0.95 : 0.0
        Behavior on opacity { NumberAnimation { duration: 150 } }
        Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
        Behavior on y { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
        z: 100

        Label {
            id: hoverText
            anchors.centerIn: parent
            width: parent.width - units.gu(2)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: ""
            color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "White" : "Black"
            font.weight: Font.Light
            font.pixelSize: units.gu(2)
        }
    }

    ListModel {
        id: legendModel
    }

    Column {
        id: customLegend
        anchors.top: pieChart.bottom
        width: parent.width
        spacing: units.gu(1)
        padding: units.gu(1.5)

        Repeater {
            model: legendModel
            delegate: legendDelegate
        }
    }

    Component {
        id: legendDelegate
        Rectangle {
            id: rect
            width: parent.width - units.gu(3) //2 times padding
            height: units.gu(6)
            color: "transparent"
            border.color: "#ccc"
            radius: units.gu(0.5)

            Row {
                anchors.fill: parent
                anchors.margins: units.gu(1.5)
                spacing: units.gu(1.5)

                Rectangle {
                    width: units.gu(2)
                    height: units.gu(2)
                    color: model.color
                }

                Text {
                    id: label
                    text: Utils.truncateText(model.label, 35)
                    font.pixelSize: units.gu(1.8)
                    color: theme.name === "Ubuntu.Components.Themes.SuruDark" ? "white" : "#333"
                    wrapMode: Text.WordWrap
                    elide: Text.ElideRight
                    maximumLineCount: 2
                    width: parent.width - units.gu(4)
                }
            }
        }
    }

    function load(data) {
        pieSeries.clear();
        legendModel.clear();

        if (!data || data.length === 0) {
            chartTitle.text = i18n.dtr("ubtms", "Most Time-Consuming Projects(No Data)");
            return;
        }
        chartTitle.text = i18n.dtr("ubtms", "Most Time-Consuming Projects");

        data.sort(function (a, b) {
            return b.spentHours - a.spentHours;
        });

        var topCount = 10;
        var topProjects = data.slice(0, topCount);
        var otherTotal = 0;

        for (var i = topCount; i < data.length; i++) {
            otherTotal += data[i].spentHours;
        }

        var total = topProjects.reduce(function (sum, p) {
            return sum + p.spentHours;
        }, 0) + otherTotal;

        // 🎨 Vibrant color palette
        var colors = ["#F94144", "#F3722C", "#F8961E", "#F9844A", "#F9C74F", "#90BE6D", "#43AA8B", "#577590", "#277DA1", "#8E44AD"];

        for (var i = 0; i < topProjects.length; i++) {
            var item = topProjects[i];
            var percent = ((item.spentHours / total) * 100).toFixed(1);
            var colorStr = colors[i % colors.length];  // Get the hex color as string

            var slice = pieSeries.append(item.name, item.spentHours);
            slice.label = item.name + " (" + percent + "%)";
            slice.labelPosition = PieSlice.LabelInsideHorizontal;
            slice.labelVisible = false;
            slice.color = colorStr;

            // ❗ Use the known color string here
            legendModel.append({
                label: slice.label,
                color: colorStr
            });
        }

        if (otherTotal > 0) {
            var percent = ((otherTotal / total) * 100).toFixed(1);
            var slice = pieSeries.append("Others", otherTotal);
            slice.label = "Others (" + percent + "%)";
            slice.labelPosition = PieSlice.LabelInsideHorizontal;
            slice.labelVisible = false;
            slice.color = "#BDC3C7";

            legendModel.append({
                label: slice.label,
                color: "#BDC3C7"
            });
        }
    }

    // Fetch-and-load helper using the new project API signature
    function refreshForAccount(accountId, startDate, endDate, userId) {
        if (userId !== undefined && userId !== null) {
            selectedUserId = userId;
        } else {
            var userFilter = Global.getDashboardUserFilter();
            if (userFilter && userFilter.userId !== undefined) {
                selectedUserId = userFilter.userId;
            }
        }

        // call project API with account param, date range and userId
        try {
            var data = Project.getProjectSpentHoursList(true, accountId, startDate, endDate, selectedUserId);
            // data should be an array; load chart
            load(data || []);
        } catch (e) {
            console.error("ProjectPieChart: error fetching project spent hours: BAD", e);
            load([]);
        }
    }

    Component.onCompleted: {
        if (!autoLoadOnCompleted) {
            return;
        }
        var filterData = Global.getDateRangeFilter();
        var sDate = (filterData && filterData.isFiltered) ? filterData.startDate : "";
        var eDate = (filterData && filterData.isFiltered) ? filterData.endDate : "";
        var userFilter = Global.getDashboardUserFilter();
        var uid = (root.selectedUserId !== undefined && root.selectedUserId !== null && root.selectedUserId !== -1) ? root.selectedUserId : (userFilter ? userFilter.userId : -1);
        refreshForAccount(accountPicker.selectedAccountId, sDate, eDate, uid);
    }

    // Re-fetch when the account selector changes
    Connections {
        target: autoRefreshOnAccountChange ? accountPicker : null
        onAccepted: function (accountId, accountName) {
            var filterData = Global.getDateRangeFilter();
            var sDate = (filterData && filterData.isFiltered) ? filterData.startDate : "";
            var eDate = (filterData && filterData.isFiltered) ? filterData.endDate : "";
            var userFilter = Global.getDashboardUserFilter();
            var uid = (root.selectedUserId !== undefined && root.selectedUserId !== null && root.selectedUserId !== -1) ? root.selectedUserId : (userFilter ? userFilter.userId : -1);
            refreshForAccount(accountId, sDate, eDate, uid);
        }
    }

    Connections {
        target: (typeof mainView !== "undefined" && mainView) ? mainView : ((typeof rootApp !== "undefined" && rootApp) ? rootApp : null)
        onGlobalDashboardUserChanged: function (userId, userName) {
            var filterData = Global.getDateRangeFilter();
            var sDate = (filterData && filterData.isFiltered) ? filterData.startDate : "";
            var eDate = (filterData && filterData.isFiltered) ? filterData.endDate : "";
            var accId = typeof accountPicker !== "undefined" ? accountPicker.selectedAccountId : root.selectedAccountId;
            refreshForAccount(accId, sDate, eDate, userId);
        }
    }
}
