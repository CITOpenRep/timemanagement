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
import "../../../components"

/*
 * SettingsPageLayout - Provides the standard layout wrapper for settings sub-pages.
 * Handles top anchoring below the PageHeader and themed background.
 *
 * Usage:
 *   SettingsPageLayout {
 *       headerItem: pageHeader
 *       Column {
 *           // page content here
 *       }
 *   }
 */
Rectangle {
    id: root

    // Required: set this to the page's PageHeader instance
    property Item headerItem

    anchors.top: headerItem ? headerItem.bottom : parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom

    color: AppTheme.isDark ? AppTheme.pageBg : "transparent"

    // Default property so children are placed inside the Flickable
    default property alias contentChildren: contentColumn.data

    Flickable {
        id: flickable
        anchors.fill: parent
        contentHeight: contentColumn.height
        flickableDirection: Flickable.VerticalFlick
        clip: true

        Column {
            id: contentColumn
            width: parent.width
        }
    }
}
