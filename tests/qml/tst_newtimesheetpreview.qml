import QtQuick 2.7
import QtTest 1.12
import Lomiri.Components 1.3
import "../../qml/components"
import "../../qml/features/timesheets/components"

MainView {
    id: testRoot
    width: units.gu(45)
    height: units.gu(80)

    NewTimesheetPreview {
        id: preview
        width: testRoot.width
        height: testRoot.height
        accountName: "CIT Account"
    }

    TestCase {
        name: "NewTimesheetPreviewTests"
        when: windowShown

        function findByText(rootItem, targetText) {
            if (!rootItem) return null;
            if (rootItem.text !== undefined && String(rootItem.text) === targetText) {
                return rootItem;
            }
            for (var i = 0; i < (rootItem.children ? rootItem.children.length : 0); i++) {
                var found = findByText(rootItem.children[i], targetText);
                if (found) return found;
            }
            return null;
        }

        function findByObjectName(rootItem, name) {
            if (!rootItem) return null;
            if (rootItem.objectName === name) {
                return rootItem;
            }
            for (var i = 0; i < (rootItem.children ? rootItem.children.length : 0); i++) {
                var found = findByObjectName(rootItem.children[i], name);
                if (found) return found;
            }
            return null;
        }

        function init() {
            preview.accountName = "CIT Account";
            theme.name = "Ubuntu.Components.Themes.Ambiance";
        }

        function test_rendersTimesheetSectionsAndAccountName() {
            verify(findByText(preview, "Timesheet") !== null);
            verify(findByText(preview, "Account") !== null);
            verify(findByText(preview, "CIT Account") !== null);
            verify(findByText(preview, "Project") !== null);
            verify(findByText(preview, "Priority") !== null);
            verify(findByText(preview, "Time Tracking") !== null);
            verify(findByText(preview, "01:00") !== null);
            verify(findByText(preview, "Date") !== null);
            verify(findByText(preview, "Description") !== null);
        }

        function test_accountNameUpdatesDynamically() {
            preview.accountName = "Personal Odoo";
            waitForRendering(preview);
            verify(findByText(preview, "Personal Odoo") !== null);
        }

        function test_formBodyIsNonInteractiveForDragPassthrough() {
            var body = findByObjectName(preview, "previewFormBody");
            verify(body !== null);
            compare(body.enabled, false);
        }

        function test_followsAppThemeColors() {
            theme.name = "Ubuntu.Components.Themes.SuruDark";
            waitForRendering(preview);
            compare(AppTheme.isDark, true);
            compare(preview.header.title, "Timesheet");

            theme.name = "Ubuntu.Components.Themes.Ambiance";
            waitForRendering(preview);
            compare(AppTheme.isDark, false);
        }
    }
}
