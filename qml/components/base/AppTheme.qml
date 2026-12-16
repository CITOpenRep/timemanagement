pragma Singleton
import QtQuick 2.7
import Lomiri.Components 1.3

QtObject {
    id: appTheme

    readonly property bool isDark: Theme.name === "Ubuntu.Components.Themes.SuruDark"

    property string activeScheme: "ubuntu"

    readonly property var schemes: ({
        "ubuntu": {
            "accent": "#E95420",
            "accentPressed": "#C94618",
            "accentDarkPressed": "#D3481B",
            "accentHover": "#D3481B",
            "headerLightBg": "#E95420",
            "headerLightFg": "#FFFFFF",
            "headerLightDivider": "#C94618",
            "headerDarkBg": "#E95420",
            "headerDarkFg": "#FFFFFF",
            "headerDarkDivider": "#C94618"
        }
    })

    readonly property var _scheme: schemes[activeScheme] || schemes["ubuntu"]

    // Brand & interactive accent tokens
    readonly property color accent: _scheme.accent
    readonly property color accentPressed: isDark ? _scheme.accentDarkPressed : _scheme.accentPressed
    readonly property color accentHover: _scheme.accentHover
    readonly property color accentSoft: isDark ? Qt.rgba(accent.r, accent.g, accent.b, 0.20)
                                               : Qt.rgba(accent.r, accent.g, accent.b, 0.12)
    readonly property color accentSubtle: isDark ? Qt.rgba(accent.r, accent.g, accent.b, 0.12)
                                                 : Qt.rgba(accent.r, accent.g, accent.b, 0.08)
    readonly property color accentFg: "#FFFFFF"
    readonly property color accentDisabled: isDark ? "#555555" : "#B0B0B0"

    // Page header tokens (decoupled from accent so headers can be tuned separately)
    readonly property color headerBg: isDark ? _scheme.headerDarkBg : _scheme.headerLightBg
    readonly property color headerFg: isDark ? _scheme.headerDarkFg : _scheme.headerLightFg
    readonly property color headerDivider: isDark ? _scheme.headerDarkDivider : _scheme.headerLightDivider
    readonly property color headerSubtleBg: isDark ? "#252525" : "#FAFAFA"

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
    readonly property color stickyNoteBg: isDark ? "#262626" : "#F5F5F5"
    readonly property color overlayBg: Qt.rgba(0, 0, 0, isDark ? 0.65 : 0.45)

    // Borders & dividers
    readonly property color borderColor: isDark ? "#383838" : "#D6D6D6"
    readonly property color borderSubtle: isDark ? "#2E2E2E" : "#E5E5E5"
    readonly property color dividerColor: isDark ? "#2A2A2A" : "#EBEBEB"
    readonly property color shadowColor: isDark ? "#66000000" : "#33000000"

    // Text hierarchy
    readonly property color textPrimary: isDark ? "#F5F5F5" : "#111111"
    readonly property color textSecondary: isDark ? "#BBBBBB" : "#555555"
    readonly property color textTertiary: isDark ? "#8E8E8E" : "#6E6E6E"
    readonly property color textMuted: isDark ? "#757575" : "#8E8E8E"
    readonly property color textOnDark: "#FFFFFF"

    // Semantic status colors (independent of brand accent)
    readonly property color success: LomiriColors.green
    readonly property color warning: "#F59E0B"
    readonly property color danger: LomiriColors.red
    readonly property color info: LomiriColors.blue

    readonly property color successBg: isDark ? Qt.rgba(success.r, success.g, success.b, 0.16)
                                              : Qt.rgba(success.r, success.g, success.b, 0.10)
    readonly property color warningBg: isDark ? Qt.rgba(warning.r, warning.g, warning.b, 0.18)
                                              : Qt.rgba(warning.r, warning.g, warning.b, 0.10)
    readonly property color dangerBg: isDark ? Qt.rgba(danger.r, danger.g, danger.b, 0.18)
                                             : Qt.rgba(danger.r, danger.g, danger.b, 0.10)
    readonly property color infoBg: isDark ? Qt.rgba(info.r, info.g, info.b, 0.18)
                                           : Qt.rgba(info.r, info.g, info.b, 0.10)

    // Task priority quadrants
    readonly property color quadrantQ1: "#E53935"
    readonly property color quadrantQ2: "#1E88E5"
    readonly property color quadrantQ3: "#43A047"
    readonly property color quadrantQ4: "#757575"

    function setScheme(name) {
        if (schemes.hasOwnProperty(name))
            activeScheme = name
    }
}
