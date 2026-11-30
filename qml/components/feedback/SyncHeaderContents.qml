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

/**
 * SyncHeaderContents - PageHeader contents showing the page title inline
 * with a SyncStatusBadge for record form views.
 */
Item {
    id: root
    anchors.fill: parent

    property string title: ""
    property int accountId: -1
    property string modelName: ""
    property int localId: -1
    property string rawStatus: ""
    property bool hasDraft: false

    Label {
        id: headerTitleLabel
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(
            implicitWidth,
            Math.max(0, root.width - (headerSyncBadge.visible ? headerSyncBadge.width + units.gu(1) : 0))
        )
        text: root.title
        color: "white"
        fontSize: "large"
        elide: Text.ElideRight
    }

    SyncStatusBadge {
        id: headerSyncBadge
        anchors.left: headerTitleLabel.right
        anchors.leftMargin: units.gu(1)
        anchors.verticalCenter: parent.verticalCenter
        accountId: root.accountId
        modelName: root.modelName
        localId: root.localId
        rawStatus: root.rawStatus
        hasDraft: root.hasDraft
    }
}
