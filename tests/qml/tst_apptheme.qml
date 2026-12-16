import QtQuick 2.7
import QtTest 1.0
import Lomiri.Components 1.3
import "../../qml/components"

MainView {
    id: testRoot
    width: units.gu(40)
    height: units.gu(60)

    TestCase {
        name: "AppThemeTests"
        when: windowShown

        function cleanup() {
            Theme.name = "Ubuntu.Components.Themes.Ambiance"
            AppTheme.setScheme("ocean_teal")
        }

        function test_default_ocean_teal_light_tokens() {
            Theme.name = "Ubuntu.Components.Themes.Ambiance"
            compare(AppTheme.isDark, false, "Ambiance should not be dark")
            compare(AppTheme.activeScheme, "ocean_teal")
            verify(Qt.colorEqual(AppTheme.accent, "#0E6F90"))
            verify(Qt.colorEqual(AppTheme.accentFg, "#FFFFFF"))
            verify(Qt.colorEqual(AppTheme.headerBg, "#0E6F90"))
            verify(Qt.colorEqual(AppTheme.headerFg, "#FFFFFF"))
            verify(Qt.colorEqual(AppTheme.quadrantQ1, "#0E6F90"))
            verify(Qt.colorEqual(AppTheme.quadrantQ2, "#06AED4"))
            verify(Qt.colorEqual(AppTheme.quadrantQ3, "#67E3F9"))
            verify(Qt.colorEqual(AppTheme.quadrantQ4, "#CFF9FE"))
            verify(Qt.colorEqual(AppTheme.quadrantQ1Fg, "#FFFFFF"))
            verify(Qt.colorEqual(AppTheme.quadrantQ3Fg, "#155B75"))
            verify(Qt.colorEqual(AppTheme.quadrantQ4Fg, "#155B75"))
        }

        function test_ubuntu_scheme_switch() {
            AppTheme.setScheme("ubuntu")
            compare(AppTheme.activeScheme, "ubuntu")
            verify(Qt.colorEqual(AppTheme.accent, "#E95420"))
            verify(Qt.colorEqual(AppTheme.headerBg, "#E95420"))
            verify(Qt.colorEqual(AppTheme.quadrantQ3Fg, "#FFFFFF"))
        }

        function test_dark_mode_reactive_switch() {
            Theme.name = "Ubuntu.Components.Themes.SuruDark"
            compare(AppTheme.isDark, true, "SuruDark should flip isDark to true")
            verify(Qt.colorEqual(AppTheme.pageBg, "#111111"))
            verify(Qt.colorEqual(AppTheme.cardBg, "#202020"))
            verify(Qt.colorEqual(AppTheme.textPrimary, "#F5F5F5"))
            verify(Qt.colorEqual(AppTheme.borderColor, "#383838"))

            Theme.name = "Ubuntu.Components.Themes.Ambiance"
            compare(AppTheme.isDark, false, "Returning to Ambiance should flip isDark back")
            verify(Qt.colorEqual(AppTheme.pageBg, "#FFFFFF"))
        }

        function test_unknown_scheme_is_ignored() {
            AppTheme.setScheme("does-not-exist")
            compare(AppTheme.activeScheme, "ocean_teal")
        }

        function test_semantic_status_tokens_distinct_from_accent() {
            verify(AppTheme.success !== AppTheme.accent, "Success color stays distinct from accent")
            verify(AppTheme.danger !== AppTheme.accent, "Danger color stays distinct from accent")
            verify(AppTheme.info !== AppTheme.accent, "Info color stays distinct from accent")
        }
    }
}
