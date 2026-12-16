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
import QtQuick.Layouts 1.3
import Lomiri.Components 1.3
import Lomiri.Components.Popups 1.3
import "../../../../models/global.js" as Global
import "../../../components"

Page {
    id: dashboard
    title: i18n.dtr("ubtms", "Charts")
    property int lastRefreshAccountId: -999999
    property bool _pendingRefresh: false
    property bool isMultiColumn: typeof apLayout !== "undefined" && apLayout.columns > 1
    header: PageHeader {
        id: pageHeader
        StyleHints {
            foregroundColor: AppTheme.headerFg
            backgroundColor: AppTheme.headerBg
            dividerColor: AppTheme.headerDivider
        }

        contents: FilterableHeaderContents {
            id: headerContents
            title: dashboard.isMultiColumn ? dashboard.title : i18n.dtr("ubtms", "Charts")
            showSubtitle: !dashboard.isMultiColumn
            
            onDateRangeChanged: refreshData(true)
            
            Component.onCompleted: {
                if (typeof headerContents.dateFilter !== "undefined" && dashboard.isMultiColumn) {
                    headerContents.showDateFilter = false;
                }
            }
        }

        trailingActionBar.delegate: Component {
            HeaderActionButton {
                action: modelData
            }
        }
        trailingActionBar.actions: [
            Action {
                id: infoAction
                iconName: "info"
                text: i18n.dtr("ubtms", "Chart Info")
                visible: !headerContents.showDateFilter
                onTriggered: {
                    PopupUtils.open(Qt.resolvedUrl("../components/ChartInfoPopup.qml"))
                }
            },
            Action {
                id: filterAction
                property bool isActive: typeof headerContents.dateFilter !== "undefined" && !!headerContents.dateFilter.isFiltered
                iconName: "filters"
                text: (typeof headerContents.dateFilter !== "undefined" && headerContents.dateFilter.isFiltered) ? 
                      i18n.dtr("ubtms", "Filter (Active)") : 
                      i18n.dtr("ubtms", "Filter")
                visible: !dashboard.isMultiColumn && !headerContents.showDateFilter
                onTriggered: {
                    headerContents.showDateFilter = true;
                }
            }
        ]
    }

    Timer {
        id: debounceRefreshTimer
        interval: 100
        repeat: false
        onTriggered: _doRefreshCharts()
    }

    onVisibleChanged: {
        if (visible && (_pendingRefresh || lastRefreshAccountId === -999999)) {
            _pendingRefresh = false;
            refreshData(true);
        }
    }

    function refreshData(force) {
        if (!dashboard.visible) {
            _pendingRefresh = true;
            return;
        }
        var accountId = typeof accountPicker !== "undefined" ? accountPicker.selectedAccountId : -1;
        if (!force && lastRefreshAccountId === accountId) {
            return;
        }
        debounceRefreshTimer.restart();
    }

    function _doRefreshCharts() {
        var accountId = typeof accountPicker !== "undefined" ? accountPicker.selectedAccountId : -1;
        lastRefreshAccountId = accountId;
        console.log("Refreshing Dashboard2 charts for account: " + accountId);
        var filterData = Global.getDateRangeFilter();
        var sDate = (filterData && filterData.isFiltered) ? filterData.startDate : "";
        var eDate = (filterData && filterData.isFiltered) ? filterData.endDate : "";
        var userFilter = Global.getDashboardUserFilter();
        var uid = userFilter ? userFilter.userId : -1;
        if (load3.item && typeof load3.item.reloadData === "function") {
            load3.item.selectedAccountId = accountId;
            load3.item.selectedUserId = uid;
            load3.item.reloadData(sDate, eDate, accountId, uid);
        }
        if (load4.item && typeof load4.item.reloadData === "function") {
            load4.item.selectedAccountId = accountId;
            load4.item.selectedUserId = uid;
            load4.item.reloadData(sDate, eDate, accountId, uid);
        }
    }

    Connections {
        target: typeof accountPicker !== "undefined" ? accountPicker : null
        onSelectedAccountIdChanged: refreshData(true)
        onAccepted: function (accountId, accountName) {
            refreshData(true);
        }
    }

    Connections {
        target: (typeof mainView !== "undefined" && mainView) ? mainView : ((typeof rootApp !== "undefined" && rootApp) ? rootApp : null)
        onGlobalAccountChanged: function (accountId, accountName) {
            refreshData(true);
        }
        onAccountDataRefreshRequested: function (accountId) {
            refreshData(true);
        }
        onGlobalDashboardUserChanged: function (userId, userName) {
            refreshData(true);
        }
    }

    Connections {
        target: typeof mainView !== "undefined" ? mainView : null
        onGlobalDateRangeChanged: function (presetId, startDate, endDate, presetLabel) {
            refreshData(true);
        }
    }

    Flickable {
        id: flick1
        anchors.top: pageHeader.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Qt.inputMethod.visible ? Qt.inputMethod.keyboardRectangle.height : 0
        contentWidth: parent.width
        contentHeight: contentColumn.height + units.gu(4)
        flickableDirection: Flickable.VerticalFlick
        clip: true

        rebound: Transition {
            NumberAnimation {
                properties: "x,y"
                duration: 1000
                easing.type: Easing.OutBounce
            }
        }

        Column {
            id: contentColumn
            width: flick1.width
            spacing: units.gu(2)

            Item {
                width: parent.width
                height: units.gu(1)
            }

            Rectangle {
                width: parent.width - units.gu(2)
                height: load3.item ? load3.item.implicitHeight : units.gu(40)
                anchors.horizontalCenter: parent.horizontalCenter
                color: "transparent"

                Loader {
                    id: load3
                    anchors.fill: parent
                    source: "../charts/Charts3.qml"
                    onLoaded: {
                        if (item) {
                            item.autoRefreshOnAccountChange = false;
                            var accId = typeof accountPicker !== "undefined" ? accountPicker.selectedAccountId : -1;
                            item.selectedAccountId = accId;
                            var filterData = Global.getDateRangeFilter();
                            var sDate = (filterData && filterData.isFiltered) ? filterData.startDate : "";
                            var eDate = (filterData && filterData.isFiltered) ? filterData.endDate : "";
                            var userFilter = Global.getDashboardUserFilter();
                            var uid = userFilter ? userFilter.userId : -1;
                            item.selectedUserId = uid;
                            item.reloadData(sDate, eDate, accId, uid);
                        }
                    }
                }
            }

            Rectangle {
                width: parent.width - units.gu(2)
                height: load4.item ? load4.item.implicitHeight : units.gu(80)
                anchors.horizontalCenter: parent.horizontalCenter
                color: "transparent"

                Loader {
                    id: load4
                    anchors.fill: parent
                    source: "../charts/Charts4.qml"
                    onLoaded: {
                        if (item) {
                            item.autoRefreshOnAccountChange = false;
                            var accId = typeof accountPicker !== "undefined" ? accountPicker.selectedAccountId : -1;
                            item.selectedAccountId = accId;
                            var filterData = Global.getDateRangeFilter();
                            var sDate = (filterData && filterData.isFiltered) ? filterData.startDate : "";
                            var eDate = (filterData && filterData.isFiltered) ? filterData.endDate : "";
                            var userFilter = Global.getDashboardUserFilter();
                            var uid = userFilter ? userFilter.userId : -1;
                            item.selectedUserId = uid;
                            item.reloadData(sDate, eDate, accId, uid);
                        }
                    }
                }
            }

            Item {
                width: parent.width
                height: units.gu(2)
            }
        }


    }

    Scrollbar {
        flickableItem: flick1
        align: Qt.AlignTrailing
    }
}
