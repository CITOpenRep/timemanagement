import QtQuick 2.7
import QtTest 1.0
import Lomiri.Components 1.3
import "../../qml/features/timesheets/components"

MainView {
    id: testRoot
    width: units.gu(50)
    height: units.gu(70)

    TimesheetFilterPanel {
        id: panel
        width: testRoot.width
    }

    TimesheetGroupHeader {
        id: groupHeader
        width: testRoot.width
        groupKey: "2026-12-07"
        groupTitle: "W50 (Dec 07 - Dec 13, 2026)"
        itemCount: 8
        totalHours: "33:18"
        groupBy: "week"
        isExpanded: true
    }

    SignalSpy {
        id: filterChangedSpy
        target: panel
        signalName: "filterStateChanged"
    }

    SignalSpy {
        id: clearSearchSpy
        target: panel
        signalName: "clearSearchRequested"
    }

    SignalSpy {
        id: clearAllSpy
        target: panel
        signalName: "clearAllRequested"
    }

    SignalSpy {
        id: groupToggleSpy
        target: groupHeader
        signalName: "toggled"
    }

    TestCase {
        name: "TimesheetFilterPanelTests"
        when: windowShown

        function init() {
            panel.expanded = false;
            panel.onlyMyTimesheets = false;
            panel.datePreset = "all";
            panel.customStartDate = "";
            panel.customEndDate = "";
            panel.groupBy = "none";
            panel.searchQuery = "";
            panel.totalCount = 0;
            panel.totalHours = "0:00";

            filterChangedSpy.clear();
            clearSearchSpy.clear();
            clearAllSpy.clear();
            groupToggleSpy.clear();
        }

        function test_initialAndActiveCounts() {
            compare(panel.activeFilterCount, 0);
            compare(panel.hasAnySummaryBar, false);

            panel.onlyMyTimesheets = true;
            compare(panel.activeFilterCount, 1);
            compare(panel.hasAnySummaryBar, true);

            panel.selectDatePreset("last_month");
            compare(panel.activeFilterCount, 2);
            compare(filterChangedSpy.count, 1);

            panel.groupBy = "month";
            compare(panel.activeFilterCount, 3);
            compare(panel.activeFacets.length, 3);

            panel.searchQuery = "review";
            compare(panel.activeFacets.length, 4);
        }

        function test_dismissFacetsAndResetAll() {
            panel.onlyMyTimesheets = true;
            panel.datePreset = "this_week";
            panel.groupBy = "project";
            panel.searchQuery = "bugfix";
            compare(panel.activeFacets.length, 4);

            panel.dismissFacet("my");
            compare(panel.onlyMyTimesheets, false);
            compare(filterChangedSpy.count, 1);

            panel.dismissFacet("date");
            compare(panel.datePreset, "all");
            compare(filterChangedSpy.count, 2);

            panel.dismissFacet("group");
            compare(panel.groupBy, "none");
            compare(filterChangedSpy.count, 3);

            panel.dismissFacet("search");
            compare(clearSearchSpy.count, 1);

            panel.onlyMyTimesheets = true;
            panel.datePreset = "today";
            panel.groupBy = "year";
            panel.resetOdooFilters();
            compare(panel.onlyMyTimesheets, false);
            compare(panel.datePreset, "all");
            compare(panel.groupBy, "none");
            compare(clearAllSpy.count, 1);
        }

        function test_groupHeaderIconAndToggle() {
            compare(groupHeader.groupIconName, "calendar");
            groupHeader.groupBy = "project";
            compare(groupHeader.groupIconName, "folder-symbolic");
            groupHeader.groupBy = "task";
            compare(groupHeader.groupIconName, "view-list-symbolic");
            groupHeader.groupBy = "user";
            compare(groupHeader.groupIconName, "account");

            groupHeader.toggled("2026-12-07");
            compare(groupToggleSpy.count, 1);
            compare(groupToggleSpy.signalArguments[0][0], "2026-12-07");
        }

        function test_expandCollapseUpdatesVisibilityAndHeight() {
            compare(panel.visible, false);
            compare(panel.height, 0);

            panel.expanded = true;
            wait(50);
            compare(panel.visible, true);
            verify(panel.height > units.gu(15), "Expanded drawer should expand panel height, got " + panel.height);
            var openHeight = panel.height;

            panel.onlyMyTimesheets = true;
            panel.expanded = false;
            wait(50);
            compare(panel.visible, true);
            verify(panel.height > 0 && panel.height < openHeight, "Summary strip should remain visible when filter active");

            panel.resetOdooFilters();
            wait(50);
            compare(panel.visible, false);
            compare(panel.height, 0);
        }
    }
}
