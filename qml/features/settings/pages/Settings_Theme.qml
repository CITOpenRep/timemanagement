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
import QtQuick.LocalStorage 2.7 as Sql
import Lomiri.Components 1.3
import "../components"
import "../../../components"

Page {
    id: themeSettingsPage
    title: i18n.dtr("ubtms", "Theme Settings")

    readonly property var activeSchemeData: AppTheme.schemes[AppTheme.activeScheme] || AppTheme.schemes["ubuntu"]
    readonly property var themeModes: [
        {
            "themeName": "Ubuntu.Components.Themes.Ambiance",
            "label": i18n.dtr("ubtms", "Light Theme"),
            "previewDark": false
        },
        {
            "themeName": "Ubuntu.Components.Themes.SuruDark",
            "label": i18n.dtr("ubtms", "Dark Theme"),
            "previewDark": true
        }
    ]

    header: SettingsHeader {
        id: pageHeader
        title: themeSettingsPage.title
    }

    function getCurrentTheme() {
        return theme.name;
    }

    function _schemeHeaderBg(scheme, darkMode) {
        if (!scheme)
            return AppTheme.headerBg;
        return darkMode ? (scheme.headerDarkBg || scheme.headerLightBg) : scheme.headerLightBg;
    }

    function _schemeHeaderFg(scheme, darkMode) {
        if (!scheme)
            return AppTheme.headerFg;
        return darkMode ? (scheme.headerDarkFg || scheme.headerLightFg) : scheme.headerLightFg;
    }

    function _schemeAccent(scheme, darkMode) {
        if (!scheme)
            return AppTheme.accent;
        return darkMode ? (scheme.accentDark || scheme.accent) : scheme.accent;
    }

    function _saveSetting(key, value) {
        try {
            var db = Sql.LocalStorage.openDatabaseSync("myDatabase", "1.0", "My Database", 1000000);
            db.transaction(function (tx) {
                tx.executeSql('CREATE TABLE IF NOT EXISTS app_settings (key TEXT PRIMARY KEY, value TEXT)');
                tx.executeSql('INSERT OR REPLACE INTO app_settings (key, value) VALUES (?, ?)', [key, value]);
            });
        } catch (e) {
            console.warn("Error saving setting to database:", key, e);
        }
    }

    function saveThemeToDatabase(themeName) {
        _saveSetting('theme_preference', themeName);
    }

    function setThemePreference(themeName) {
        try {
            if (Theme.name !== themeName) {
                Theme.name = themeName;
            }
            saveThemeToDatabase(themeName);
        } catch (e) {
            console.error("Error setting theme preference:", e);
        }
    }

    function setColorSchemePreference(schemeId) {
        try {
            if (AppTheme.activeScheme !== schemeId) {
                AppTheme.setScheme(schemeId);
            }
            _saveSetting('color_scheme', schemeId);
        } catch (e) {
            console.warn("Error saving color scheme to database:", e);
        }
    }

    Component {
        id: sectionHeaderComponent

        Column {
            id: sectionHeaderCol
            width: parent ? parent.width : 0
            spacing: units.gu(0.35)

            Text {
                width: parent.width
                text: sectionHeaderCol.parent ? sectionHeaderCol.parent.titleText : ""
                font.pixelSize: units.gu(1.9)
                font.bold: true
                color: AppTheme.textPrimary
                wrapMode: Text.WordWrap
            }

            Text {
                width: parent.width
                text: sectionHeaderCol.parent ? sectionHeaderCol.parent.subtitleText : ""
                font.pixelSize: units.gu(1.4)
                color: AppTheme.textSecondary
                wrapMode: Text.WordWrap
            }
        }
    }

    Component {
        id: radioIndicatorComponent

        Rectangle {
            id: radioOuter
            readonly property bool isChecked: radioOuter.parent ? radioOuter.parent.checked : false
            width: units.gu(2.2)
            height: units.gu(2.2)
            radius: width / 2
            color: "transparent"
            border.color: isChecked ? AppTheme.accent : AppTheme.borderColor
            border.width: units.dp(2)

            Rectangle {
                anchors.centerIn: parent
                width: units.gu(1.1)
                height: units.gu(1.1)
                radius: width / 2
                color: AppTheme.accent
                visible: radioOuter.isChecked
            }
        }
    }

    SettingsPageLayout {
        id: pageLayout
        headerItem: pageHeader

        Column {
            id: mainColumn
            width: Math.min(parent.width - units.gu(4), units.gu(68))
            anchors.horizontalCenter: parent.horizontalCenter
            topPadding: units.gu(2.5)
            bottomPadding: units.gu(4)
            spacing: units.gu(3)

            // App Theme Preference (Light / Dark)
            Column {
                width: parent.width
                spacing: units.gu(1.4)

                Loader {
                    width: parent.width
                    sourceComponent: sectionHeaderComponent
                    readonly property string titleText: i18n.dtr("ubtms", "App Theme Preference")
                    readonly property string subtitleText: i18n.dtr("ubtms", "Choose your preferred theme for the application")
                }

                Row {
                    id: themeRow
                    width: parent.width
                    spacing: units.gu(1.5)

                    Repeater {
                        model: themeSettingsPage.themeModes

                        delegate: Rectangle {
                            id: themeCard
                            readonly property var modeData: modelData
                            readonly property bool previewDark: modeData.previewDark
                            readonly property bool selected: AppTheme.isDark === previewDark

                            readonly property color previewPageBg: previewDark ? "#111111" : "#F5F5F7"
                            readonly property color previewCardBg: previewDark ? "#202020" : "#FFFFFF"
                            readonly property color previewCardBorder: previewDark ? "#2E2E2E" : "#E0E0E0"
                            readonly property color previewTextStrong: previewDark ? "#EAEAEA" : "#222222"
                            readonly property color previewTextMuted: previewDark ? "#7F7F7F" : "#9E9E9E"
                            readonly property color previewAccent: themeSettingsPage._schemeAccent(themeSettingsPage.activeSchemeData, previewDark)
                            readonly property color previewHeaderBg: themeSettingsPage._schemeHeaderBg(themeSettingsPage.activeSchemeData, previewDark)
                            readonly property color previewHeaderFg: themeSettingsPage._schemeHeaderFg(themeSettingsPage.activeSchemeData, previewDark)

                            width: (themeRow.width - themeRow.spacing) / 2
                            height: themeCardCol.height + units.gu(2.2)
                            radius: units.gu(1)
                            color: selected ? AppTheme.accentSubtle : (themeMouseArea.containsMouse ? AppTheme.cardAltBg : AppTheme.surfaceBg)
                            border.color: selected ? AppTheme.accent : (themeMouseArea.containsMouse ? AppTheme.textMuted : AppTheme.borderColor)
                            border.width: selected ? units.dp(2) : units.dp(1)

                            scale: themeMouseArea.pressed ? 0.985 : 1.0
                            Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutQuad } }
                            Behavior on color { ColorAnimation { duration: 140 } }
                            Behavior on border.color { ColorAnimation { duration: 140 } }

                            Accessible.role: Accessible.RadioButton
                            Accessible.name: modeData.label
                            Accessible.checked: selected

                            Column {
                                id: themeCardCol
                                width: parent.width - units.gu(2.2)
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.top: parent.top
                                anchors.topMargin: units.gu(1.1)
                                spacing: units.gu(1.1)

                                // Miniature UI preview reflecting Light/Dark surfaces with current color scheme
                                Rectangle {
                                    width: parent.width
                                    height: units.gu(11.6)
                                    radius: units.gu(0.65)
                                    color: themeCard.previewPageBg
                                    border.color: themeCard.previewDark ? "#2D2D2D" : "#DFDFE2"
                                    border.width: units.dp(1)
                                    clip: true

                                    // Mini PageHeader
                                    Rectangle {
                                        id: miniHeader
                                        width: parent.width
                                        height: units.gu(2.4)
                                        color: themeCard.previewHeaderBg

                                        Row {
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.left: parent.left
                                            anchors.leftMargin: units.gu(0.9)
                                            spacing: units.gu(0.6)

                                            Column {
                                                anchors.verticalCenter: parent.verticalCenter
                                                spacing: units.dp(2)
                                                Repeater {
                                                    model: 3
                                                    delegate: Rectangle {
                                                        width: units.gu(1.0)
                                                        height: units.dp(1)
                                                        color: themeCard.previewHeaderFg
                                                        opacity: 0.9
                                                    }
                                                }
                                            }

                                            Rectangle {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: units.gu(5.2)
                                                height: units.gu(0.55)
                                                radius: height / 2
                                                color: themeCard.previewHeaderFg
                                                opacity: 0.95
                                            }
                                        }

                                        Rectangle {
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.right: parent.right
                                            anchors.rightMargin: units.gu(0.9)
                                            width: units.gu(0.8)
                                            height: units.gu(0.8)
                                            radius: width / 2
                                            color: themeCard.previewHeaderFg
                                            opacity: 0.85
                                        }
                                    }

                                    // Mini task rows and switch preview
                                    Column {
                                        anchors.top: miniHeader.bottom
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.margins: units.gu(0.85)
                                        spacing: units.gu(0.65)

                                        // Card 1: Task-style card with left accent bar and duration pill
                                        Rectangle {
                                            width: parent.width
                                            height: units.gu(3.6)
                                            radius: units.gu(0.45)
                                            color: themeCard.previewCardBg
                                            border.color: themeCard.previewCardBorder
                                            border.width: units.dp(1)
                                            clip: true

                                            Rectangle {
                                                anchors.left: parent.left
                                                anchors.leftMargin: units.gu(0.55)
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: units.dp(3)
                                                height: parent.height - units.gu(1.1)
                                                radius: width / 2
                                                color: themeCard.previewAccent
                                            }

                                            Column {
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.left: parent.left
                                                anchors.leftMargin: units.gu(1.4)
                                                anchors.right: miniPill.left
                                                anchors.rightMargin: units.gu(0.8)
                                                spacing: units.gu(0.5)

                                                Rectangle {
                                                    width: Math.min(parent.width, units.gu(6.5))
                                                    height: units.gu(0.55)
                                                    radius: height / 2
                                                    color: themeCard.previewTextStrong
                                                }

                                                Rectangle {
                                                    width: Math.min(parent.width * 0.75, units.gu(4.5))
                                                    height: units.gu(0.42)
                                                    radius: height / 2
                                                    color: themeCard.previewTextMuted
                                                }
                                            }

                                            Rectangle {
                                                id: miniPill
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.right: parent.right
                                                anchors.rightMargin: units.gu(0.8)
                                                width: units.gu(2.4)
                                                height: units.gu(1.2)
                                                radius: height / 2
                                                color: themeCard.previewAccent
                                            }
                                        }

                                        // Card 2: Secondary row with active switch
                                        Rectangle {
                                            width: parent.width
                                            height: units.gu(3.1)
                                            radius: units.gu(0.45)
                                            color: themeCard.previewCardBg
                                            border.color: themeCard.previewCardBorder
                                            border.width: units.dp(1)

                                            Rectangle {
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.left: parent.left
                                                anchors.leftMargin: units.gu(0.9)
                                                width: Math.min(parent.width - miniToggle.width - units.gu(2.6), units.gu(5.6))
                                                height: units.gu(0.5)
                                                radius: height / 2
                                                color: themeCard.previewTextMuted
                                            }

                                            Rectangle {
                                                id: miniToggle
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.right: parent.right
                                                anchors.rightMargin: units.gu(0.8)
                                                width: units.gu(2.3)
                                                height: units.gu(1.2)
                                                radius: height / 2
                                                color: themeCard.previewAccent

                                                Rectangle {
                                                    width: parent.height - units.dp(3)
                                                    height: width
                                                    radius: width / 2
                                                    color: "#FFFFFF"
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    anchors.right: parent.right
                                                    anchors.rightMargin: units.dp(1.5)
                                                }
                                            }
                                        }
                                    }
                                }

                                // Card Footer: Label + Radio Indicator
                                Item {
                                    width: parent.width
                                    height: Math.max(units.gu(3.2), themeModeLabel.implicitHeight)

                                    Text {
                                        id: themeModeLabel
                                        anchors.left: parent.left
                                        anchors.right: themeRadio.left
                                        anchors.rightMargin: units.gu(0.8)
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: themeCard.modeData.label
                                        font.pixelSize: units.gu(1.6)
                                        font.bold: themeCard.selected
                                        color: themeCard.selected ? AppTheme.accent : AppTheme.textPrimary
                                        elide: Text.ElideRight
                                    }

                                    Loader {
                                        id: themeRadio
                                        readonly property bool checked: themeCard.selected
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: units.gu(2.2)
                                        height: units.gu(2.2)
                                        sourceComponent: radioIndicatorComponent
                                    }
                                }
                            }

                            MouseArea {
                                id: themeMouseArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: themeSettingsPage.setThemePreference(themeCard.modeData.themeName)
                            }
                        }
                    }
                }
            }

            // Section Divider
            Rectangle {
                width: parent.width
                height: units.dp(1)
                color: AppTheme.dividerColor
            }

            // Color Scheme (Accent, Header, Dashboard Quadrants, Charts)
            Column {
                width: parent.width
                spacing: units.gu(1.4)

                Loader {
                    width: parent.width
                    sourceComponent: sectionHeaderComponent
                    readonly property string titleText: i18n.dtr("ubtms", "Color Scheme")
                    readonly property string subtitleText: i18n.dtr("ubtms", "Choose an accent and dashboard color palette")
                }

                Column {
                    width: parent.width
                    spacing: units.gu(1.1)

                    Repeater {
                        model: AppTheme.schemeOrder

                        delegate: Rectangle {
                            id: schemeCard
                            readonly property string schemeId: modelData
                            readonly property var schemeData: AppTheme.schemes[schemeId]
                            readonly property bool selected: AppTheme.activeScheme === schemeId
                            readonly property color previewHeaderBg: themeSettingsPage._schemeHeaderBg(schemeData, AppTheme.isDark)
                            readonly property color previewHeaderFg: themeSettingsPage._schemeHeaderFg(schemeData, AppTheme.isDark)
                            readonly property string schemeTitle: schemeId === "ubuntu"
                                ? i18n.dtr("ubtms", schemeData.label) + " (" + i18n.dtr("ubtms", "Default") + ")"
                                : i18n.dtr("ubtms", schemeData.label)

                            width: parent.width
                            height: units.gu(8.4)
                            radius: units.gu(0.9)
                            color: selected ? AppTheme.accentSubtle : (schemeMouseArea.containsMouse ? AppTheme.cardAltBg : AppTheme.surfaceBg)
                            border.color: selected ? AppTheme.accent : (schemeMouseArea.containsMouse ? AppTheme.textMuted : AppTheme.borderColor)
                            border.width: selected ? units.dp(2) : units.dp(1)

                            scale: schemeMouseArea.pressed ? 0.99 : 1.0
                            Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutQuad } }
                            Behavior on color { ColorAnimation { duration: 140 } }
                            Behavior on border.color { ColorAnimation { duration: 140 } }

                            Accessible.role: Accessible.RadioButton
                            Accessible.name: schemeTitle
                            Accessible.checked: selected

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: units.gu(1.4)
                                anchors.rightMargin: units.gu(1.6)
                                spacing: units.gu(1.5)

                                // Miniature app specimen: header bar + 2x2 Eisenhower quadrant tiles
                                Rectangle {
                                    id: specimenBox
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: units.gu(7.4)
                                    height: units.gu(5.6)
                                    radius: units.gu(0.55)
                                    color: AppTheme.isDark ? "#151515" : "#F5F5F7"
                                    border.color: AppTheme.borderSubtle
                                    border.width: units.dp(1)
                                    clip: true

                                    Rectangle {
                                        id: specimenHeader
                                        width: parent.width
                                        height: units.gu(1.45)
                                        color: schemeCard.previewHeaderBg

                                        Rectangle {
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.left: parent.left
                                            anchors.leftMargin: units.gu(0.55)
                                            width: units.gu(2.4)
                                            height: units.gu(0.35)
                                            radius: height / 2
                                            color: schemeCard.previewHeaderFg
                                            opacity: 0.9
                                        }
                                    }

                                    Grid {
                                        anchors.top: specimenHeader.bottom
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        anchors.margins: units.gu(0.45)
                                        columns: 2
                                        rowSpacing: units.dp(2)
                                        columnSpacing: units.dp(2)

                                        readonly property real cellWidth: (width - columnSpacing) / 2
                                        readonly property real cellHeight: (height - rowSpacing) / 2

                                        Rectangle {
                                            width: parent.cellWidth
                                            height: parent.cellHeight
                                            radius: units.dp(2)
                                            color: schemeCard.schemeData.quadrantQ1
                                        }
                                        Rectangle {
                                            width: parent.cellWidth
                                            height: parent.cellHeight
                                            radius: units.dp(2)
                                            color: schemeCard.schemeData.quadrantQ2
                                        }
                                        Rectangle {
                                            width: parent.cellWidth
                                            height: parent.cellHeight
                                            radius: units.dp(2)
                                            color: schemeCard.schemeData.quadrantQ3
                                        }
                                        Rectangle {
                                            width: parent.cellWidth
                                            height: parent.cellHeight
                                            radius: units.dp(2)
                                            color: schemeCard.schemeData.quadrantQ4
                                        }
                                    }
                                }

                                // Scheme title + chart palette strip
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - specimenBox.width - schemeRadio.width - (parent.spacing * 2)
                                    spacing: units.gu(0.7)

                                    Text {
                                        width: parent.width
                                        text: schemeCard.schemeTitle
                                        font.pixelSize: units.gu(1.7)
                                        font.bold: schemeCard.selected
                                        color: schemeCard.selected ? AppTheme.accent : AppTheme.textPrimary
                                        elide: Text.ElideRight
                                    }

                                    // Segmented bar showing primary accent + chart palette tones
                                    Row {
                                        spacing: units.dp(3)

                                        Repeater {
                                            model: (schemeCard.schemeData.chartPalette || []).slice(0, 5)
                                            delegate: Rectangle {
                                                width: index === 0 ? units.gu(2.8) : units.gu(1.4)
                                                height: units.gu(0.65)
                                                radius: height / 2
                                                color: modelData
                                            }
                                        }
                                    }
                                }

                                // Radio indicator matching App Theme Preference
                                Loader {
                                    id: schemeRadio
                                    readonly property bool checked: schemeCard.selected
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: units.gu(2.2)
                                    height: units.gu(2.2)
                                    sourceComponent: radioIndicatorComponent
                                }
                            }

                            MouseArea {
                                id: schemeMouseArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: themeSettingsPage.setColorSchemePreference(schemeCard.schemeId)
                            }
                        }
                    }
                }
            }
        }
    }
}
