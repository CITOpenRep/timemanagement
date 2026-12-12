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
import QtCharts 2.0
import "../../../../models/Main.js" as Model
import "../../../../models/global.js" as Global
import "../js/chartUtils.js" as ChartUtils

Item {
    id: root
    width: parent ? parent.width : units.gu(48)
    
    property int categoryCount: 1
    property int displayLimit: 10
    property int totalProjects: 0
    implicitHeight: mainCol.implicitHeight
    height: implicitHeight
    
    property bool autoRefreshOnAccountChange: true
    property int selectedAccountId: typeof accountPicker !== "undefined" ? accountPicker.selectedAccountId : -1
    property var selectedUserId: -1

    property string filterStartDate: ""
    property string filterEndDate: ""

    function reloadData(startDate, endDate, accountId, userId) {
        if (startDate !== undefined) filterStartDate = startDate || "";
        if (endDate !== undefined) filterEndDate = endDate || "";
        if (accountId !== undefined && accountId !== null) {
            selectedAccountId = accountId;
        } else if (selectedAccountId < 0 && typeof accountPicker !== "undefined") {
            selectedAccountId = accountPicker.selectedAccountId;
        }
        if (userId !== undefined && userId !== null) {
            selectedUserId = userId;
        }

        var t_proj = [];
        var maxVal = 0;
        var data = Model.get_projects_spent_hours(root.selectedAccountId, filterStartDate, filterEndDate, root.selectedUserId);

        root.totalProjects = data.length;
        var limit = Math.min(root.displayLimit, data.length);

        for (var i = 0; i < limit; i++) {
            var proj = data[i];
            var projName = proj.name;
            // Ensure unique names in QtCharts BarCategoryAxis by appending spaces if needed
            while(t_proj.indexOf(projName) !== -1) {
                projName += " ";
            }
            
            t_proj.push(projName);
            if (proj.total > maxVal) maxVal = proj.total;
        }

        root.categoryCount = Math.max(1, t_proj.length);
        mySeries.clear();

        if (t_proj && t_proj.length > 0) {
            for (var i = 0; i < limit; i++) {
                var proj = data[i];
                var values = [];
                for (var j = 0; j < limit; j++) {
                    values.push(0);
                }
                values[i] = proj.total;

                var barSet = mySeries.append(proj.name, values);
                if (barSet) {
                    var stageName = proj.stage_name ? proj.stage_name.toLowerCase() : "";
                    var barColor = LomiriColors.blue;
                    
                    if (stageName.indexOf("done") !== -1 || stageName.indexOf("completed") !== -1) {
                        barColor = "#388E3C"; // Green
                    } else if (stageName.indexOf("cancel") !== -1) {
                        barColor = "#D32F2F"; // Red
                    } else if (stageName.indexOf("hold") !== -1 || stageName.indexOf("pause") !== -1) {
                        barColor = "#F57C00"; // Orange
                    }
                    
                    barSet.color = barColor;
                    barSet.borderColor = "transparent";
                }
            }
            mySeries.axisY.categories = t_proj;
            var rawMax = maxVal > 0 ? maxVal * 1.15 : 40;
            mySeries.axisX.max = Math.max(4, Math.ceil(rawMax / 4) * 4);
        } else {
            mySeries.axisY.categories = [""];
            mySeries.axisX.max = 40;
        }
    }

    Component.onCompleted: {
        var filterData = Global.getDateRangeFilter();
        var sDate = (filterData && filterData.isFiltered) ? filterData.startDate : "";
        var eDate = (filterData && filterData.isFiltered) ? filterData.endDate : "";
        var accId = typeof accountPicker !== "undefined" ? accountPicker.selectedAccountId : root.selectedAccountId;
        var userFilter = Global.getDashboardUserFilter();
        var uid = (root.selectedUserId !== undefined && root.selectedUserId !== null && root.selectedUserId !== -1) ? root.selectedUserId : (userFilter ? userFilter.userId : -1);
        reloadData(sDate, eDate, accId, uid);
    }

    Connections {
        target: root.autoRefreshOnAccountChange && typeof accountPicker !== "undefined" ? accountPicker : null
        onSelectedAccountIdChanged: {
            root.selectedAccountId = accountPicker.selectedAccountId;
            root.displayLimit = 10;
            reloadData(root.filterStartDate, root.filterEndDate, accountPicker.selectedAccountId);
        }
        onAccepted: function (accountId, accountName) {
            root.selectedAccountId = accountId;
            root.displayLimit = 10; // Reset to top 10 on account change
            reloadData(root.filterStartDate, root.filterEndDate, accountId);
        }
    }

    Connections {
        target: (typeof mainView !== "undefined" && mainView) ? mainView : ((typeof rootApp !== "undefined" && rootApp) ? rootApp : null)
        onGlobalAccountChanged: function (accountId, accountName) {
            if (root.autoRefreshOnAccountChange) {
                root.selectedAccountId = accountId;
                root.displayLimit = 10;
                reloadData(root.filterStartDate, root.filterEndDate, accountId);
            }
        }
        onAccountDataRefreshRequested: function (accountId) {
            if (root.autoRefreshOnAccountChange) {
                root.selectedAccountId = accountId;
                reloadData(root.filterStartDate, root.filterEndDate, accountId);
            }
        }
        onGlobalDashboardUserChanged: function (userId, userName) {
            root.selectedUserId = userId;
            var filterData = Global.getDateRangeFilter();
            var sDate = (filterData && filterData.isFiltered) ? filterData.startDate : "";
            var eDate = (filterData && filterData.isFiltered) ? filterData.endDate : "";
            var accId = (typeof accountPicker !== "undefined") ? accountPicker.selectedAccountId : root.selectedAccountId;
            reloadData(sDate, eDate, accId, userId);
        }
    }

    Column {
        id: mainCol
        width: parent.width
        spacing: units.gu(2)

        // Card Background
        Rectangle {
            id: cardBg
            width: parent.width
            height: Math.max(units.gu(28), root.categoryCount * units.gu(6) + units.gu(14))
            radius: units.gu(1.5)
            color: Theme.name === "Ubuntu.Components.Themes.SuruDark" ? Qt.rgba(1, 1, 1, 0.05) : Qt.rgba(0, 0, 0, 0.03)
            border.color: Theme.name === "Ubuntu.Components.Themes.SuruDark" ? Qt.rgba(1, 1, 1, 0.1) : Qt.rgba(0, 0, 0, 0.1)
            border.width: units.dp(1)

            Label {
                id: chartTitle
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.topMargin: units.gu(2)
                anchors.leftMargin: units.gu(2)
                anchors.rightMargin: units.gu(2)
                text: i18n.dtr("ubtms", "Projectwise Time Spent")
                color: Theme.name === "Ubuntu.Components.Themes.SuruDark" ? "White" : "#333333"
                font.pixelSize: units.dp(15)
                font.bold: true
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
            }

            ChartView {
                id: chart3
                title: ""

                anchors.top: chartTitle.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                margins {
                    top: units.gu(1)
                    bottom: units.gu(1.5)
                    left: units.gu(1)
                    right: units.gu(2)
                }
                legend.alignment: Qt.AlignBottom
                antialiasing: true

                backgroundColor: "transparent"
                legend.labelColor: Theme.name === "Ubuntu.Components.Themes.SuruDark" ? "White" : "#444"
                legend.font.pixelSize: units.dp(12)

                HorizontalStackedBarSeries {
                    id: mySeries
                    barWidth: root.categoryCount <= 2 ? 0.35 : 0.6
                    onHovered: function(status, index, barset) {
                        if (status) {
                            var cat = mySeries.axisY.categories[index];
                            var val = barset.at(index);
                            // Avoid showing tooltip for the 0-value bars
                            if (val <= 0) return;
                            
                            hoverText.text = cat.trim() + " — " + ChartUtils.formatLogDuration(val);

                            var barCount = Math.max(1, mySeries.axisY.categories.length);
                            var barHeight = chart3.plotArea.height / barCount;
                            
                            var intendedY = chart3.plotArea.y + chart3.plotArea.height - (index + 0.5) * barHeight - hoverInfo.height / 2;
                            
                            if (intendedY < chart3.plotArea.y) intendedY = chart3.plotArea.y + units.gu(1);
                            if (intendedY + hoverInfo.height > chart3.plotArea.y + chart3.plotArea.height) intendedY = chart3.plotArea.y + chart3.plotArea.height - hoverInfo.height - units.gu(1);
                            
                            var intendedX = chart3.plotArea.x + chart3.plotArea.width - hoverInfo.width - units.gu(1);
                            
                            hoverInfo.x = intendedX;
                            hoverInfo.y = intendedY;
                        } else {
                            hoverText.text = "";
                        }
                    }
                    
                    axisX: ValueAxis {
                        min: 0
                        max: 50
                        tickCount: 5
                        labelsColor: Theme.name === "Ubuntu.Components.Themes.SuruDark" ? "White" : "#444"
                        gridLineColor: Theme.name === "Ubuntu.Components.Themes.SuruDark" ? Qt.rgba(1, 1, 1, 0.1) : Qt.rgba(0, 0, 0, 0.1)
                        labelFormat: "%.0f"
                    }
                    
                    axisY: BarCategoryAxis {
                        labelsColor: Theme.name === "Ubuntu.Components.Themes.SuruDark" ? "White" : "#444"
                        gridLineColor: "transparent"
                    }
                }
            }
        }

        // Show More / Collapse Buttons
        Row {
            visible: root.totalProjects > 10
            width: parent.width - units.gu(6)
            height: units.gu(5)
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: units.gu(2)
            
            property bool showFewer: root.displayLimit > 10
            property bool showMore: root.displayLimit < root.totalProjects

            Rectangle {
                visible: parent.showFewer
                width: parent.showMore ? (parent.width - parent.spacing) / 2 : parent.width
                height: parent.height
                radius: units.gu(1.2)
                color: Theme.name === "Ubuntu.Components.Themes.SuruDark" ? Qt.rgba(1,1,1,0.05) : Qt.rgba(0,0,0,0.05)

                Label {
                    anchors.centerIn: parent
                    text: i18n.dtr("ubtms", "Show fewer ↑")
                    color: LomiriColors.blue
                    font.bold: true
                    font.pixelSize: units.dp(13)
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        root.displayLimit = Math.max(10, root.displayLimit - 10);
                        root.reloadData(root.filterStartDate, root.filterEndDate);
                    }
                }
            }

            Rectangle {
                visible: parent.showMore
                width: parent.showFewer ? (parent.width - parent.spacing) / 2 : parent.width
                height: parent.height
                radius: units.gu(1.2)
                color: Theme.name === "Ubuntu.Components.Themes.SuruDark" ? Qt.rgba(1,1,1,0.05) : Qt.rgba(0,0,0,0.05)

                Label {
                    anchors.centerIn: parent
                    property int remaining: root.totalProjects - root.displayLimit
                    text: i18n.dtr("ubtms", "Show next %1 ↓").arg(Math.min(10, remaining))
                    color: LomiriColors.blue
                    font.bold: true
                    font.pixelSize: units.dp(13)
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        root.displayLimit += 10;
                        root.reloadData(root.filterStartDate, root.filterEndDate);
                    }
                }
            }
        }
    }

    Rectangle {
        id: hoverInfo
        width: Math.min(hoverText.implicitWidth + units.gu(3), root.width - units.gu(4))
        height: hoverText.implicitHeight + units.gu(1.5)
        color: Theme.name === "Ubuntu.Components.Themes.SuruDark" ? "#333" : "#FFF"
        border.color: LomiriColors.blue
        border.width: units.dp(1)
        radius: units.gu(0.8)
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
            color: Theme.name === "Ubuntu.Components.Themes.SuruDark" ? "White" : "Black"
            font.weight: Font.DemiBold
            font.pixelSize: units.dp(13)
        }
    }
}
