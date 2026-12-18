pragma Singleton
import QtQuick 2.7
import Lomiri.Components 1.3

QtObject {
    id: appTheme

    readonly property bool isDark: Theme.name === "Ubuntu.Components.Themes.SuruDark"

    property string activeScheme: "ubuntu"

    readonly property var schemeOrder: ["ubuntu", "ocean_teal"]

    readonly property var schemes: ({
        "ubuntu": {
            "label": "Ubuntu Orange",
            "accent": "#E95420",
            "accentPressed": "#C94618",
            "accentDarkPressed": "#D3481B",
            "accentHover": "#D3481B",
            "headerLightBg": "#E95420",
            "headerLightFg": "#FFFFFF",
            "headerLightDivider": "#C94618",
            "quadrantQ1": "#E53935",
            "quadrantQ2": "#1E88E5",
            "quadrantQ3": "#43A047",
            "quadrantQ4": "#757575",
            "chartPalette": [
                "#E95420", "#3498DB", "#2ECC71", "#E74C3C", "#9B59B6",
                "#F39C12", "#1ABC9C", "#E67E22", "#16A085", "#D35400"
            ]
        },
        "ocean_teal": {
            "label": "Ocean Teal",
            "accent": "#0E6F90",
            "accentDark": "#0E94BA",
            "accentPressed": "#09526B",
            "accentDarkPressed": "#0B7898",
            "accentHover": "#0B5E7A",
            "headerLightBg": "#0E6F90",
            "headerLightFg": "#FFFFFF",
            "headerLightDivider": "#09526B",
            "headerDarkBg": "#0B4F68",
            "headerDarkFg": "#FFFFFF",
            "headerDarkDivider": "#07394C",
            "quadrantQ1": "#0E6F90",
            "quadrantQ2": "#06AED4",
            "quadrantQ3": "#67E3F9",
            "quadrantQ4": "#CFF9FE",
            "quadrantQ1Fg": "#FFFFFF",
            "quadrantQ2Fg": "#FFFFFF",
            "quadrantQ3Fg": "#155B75",
            "quadrantQ4Fg": "#155B75",
            "quadrantQ1Label": "#0E6F90",
            "quadrantQ2Label": "#0587A8",
            "quadrantQ3Label": "#155B75",
            "quadrantQ4Label": "#4E7484",
            "quadrantQ1DarkLabel": "#38C6E4",
            "quadrantQ2DarkLabel": "#5CD6EE",
            "quadrantQ3DarkLabel": "#8BE9FA",
            "quadrantQ4DarkLabel": "#9BB8C2",
            "chartPalette": [
                "#0E6F90", "#06AED4", "#67E3F9", "#155B75", "#0284C7",
                "#22D3EE", "#0D9488", "#38BDF8", "#0369A1", "#99F6E4"
            ]
        }
    })

    readonly property var _scheme: schemes[activeScheme] || schemes["ubuntu"]

    // Brand & interactive accent tokens
    readonly property color accent: isDark ? (_scheme.accentDark || _scheme.accent) : _scheme.accent
    readonly property color accentPressed: isDark ? _scheme.accentDarkPressed : _scheme.accentPressed
    readonly property color accentHover: _scheme.accentHover
    readonly property color accentSoft: isDark ? Qt.rgba(accent.r, accent.g, accent.b, 0.20)
                                               : Qt.rgba(accent.r, accent.g, accent.b, 0.12)
    readonly property color accentSubtle: isDark ? Qt.rgba(accent.r, accent.g, accent.b, 0.12)
                                                 : Qt.rgba(accent.r, accent.g, accent.b, 0.08)
    readonly property color accentFg: "#FFFFFF"
    readonly property color accentDisabled: isDark ? "#555555" : "#B0B0B0"

    // Page header tokens (decoupled from accent so headers can be tuned separately)
    readonly property color headerBg: isDark ? (_scheme.headerDarkBg || _scheme.headerLightBg) : _scheme.headerLightBg
    readonly property color headerFg: isDark ? (_scheme.headerDarkFg || _scheme.headerLightFg) : _scheme.headerLightFg
    readonly property color headerDivider: isDark ? (_scheme.headerDarkDivider || _scheme.headerLightDivider) : _scheme.headerLightDivider

    // Surface hierarchy
    readonly property color pageBg: isDark ? "#111111" : "#FFFFFF"
    readonly property color listBg: isDark ? "#111111" : "#F7F7F7"
    readonly property color surfaceBg: isDark ? "#1E1E1E" : "#FFFFFF"
    readonly property color cardBg: isDark ? "#202020" : "#FFFFFF"
    readonly property color cardAltBg: isDark ? "#262626" : "#FAFAFA"
    readonly property color cardPressedBg: isDark ? "#2C2C2C" : "#F2F2F2"
    readonly property color groupHeaderBg: isDark ? "#242424" : "#F5F5F5"
    readonly property color inputBg: isDark ? "#252525" : "#F5F5F5"
    readonly property color pillBg: isDark ? "#2C2C2C" : "#EAEAEA"
    readonly property color subtleBg: isDark ? "#262626" : "#F0F0F0"

    // Borders & dividers
    readonly property color borderColor: isDark ? "#383838" : "#D6D6D6"
    readonly property color borderSubtle: isDark ? "#2E2E2E" : "#E5E5E5"
    readonly property color dividerColor: isDark ? "#2A2A2A" : "#EBEBEB"

    // Text hierarchy
    readonly property color textPrimary: isDark ? "#F5F5F5" : "#111111"
    readonly property color textSecondary: isDark ? "#BBBBBB" : "#555555"
    readonly property color textMuted: isDark ? "#757575" : "#8E8E8E"
    readonly property color textOnDark: "#FFFFFF"

    // Semantic status colors (independent of brand accent)
    readonly property color success: LomiriColors.green
    readonly property color warning: "#F59E0B"
    readonly property color danger: LomiriColors.red
    readonly property color info: LomiriColors.blue

    // Task priority quadrants
    readonly property color quadrantQ1: _scheme.quadrantQ1
    readonly property color quadrantQ2: _scheme.quadrantQ2
    readonly property color quadrantQ3: _scheme.quadrantQ3
    readonly property color quadrantQ4: _scheme.quadrantQ4
    readonly property color quadrantQ1Fg: _scheme.quadrantQ1Fg || "#FFFFFF"
    readonly property color quadrantQ2Fg: _scheme.quadrantQ2Fg || "#FFFFFF"
    readonly property color quadrantQ3Fg: _scheme.quadrantQ3Fg || "#FFFFFF"
    readonly property color quadrantQ4Fg: _scheme.quadrantQ4Fg || "#FFFFFF"
    readonly property color quadrantQ1Label: isDark ? (_scheme.quadrantQ1DarkLabel || _scheme.quadrantQ1) : (_scheme.quadrantQ1Label || _scheme.quadrantQ1)
    readonly property color quadrantQ2Label: isDark ? (_scheme.quadrantQ2DarkLabel || _scheme.quadrantQ2) : (_scheme.quadrantQ2Label || _scheme.quadrantQ2)
    readonly property color quadrantQ3Label: isDark ? (_scheme.quadrantQ3DarkLabel || _scheme.quadrantQ3) : (_scheme.quadrantQ3Label || _scheme.quadrantQ3)
    readonly property color quadrantQ4Label: isDark ? (_scheme.quadrantQ4DarkLabel || _scheme.quadrantQ4) : (_scheme.quadrantQ4Label || _scheme.quadrantQ4)
    readonly property var chartPalette: _scheme.chartPalette

    function setScheme(name) {
        if (schemes.hasOwnProperty(name))
            activeScheme = name
    }
}
