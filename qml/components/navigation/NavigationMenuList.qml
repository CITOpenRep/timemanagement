import QtQuick 2.6
import Lomiri.Components 1.3
import "../../features/settings/components" as SettingsComponents
import ".."

Column {
    id: root
    width: parent ? parent.width : 0

    property var menuItems: []
    property bool collapsed: false
    property string selectedPageUrl: ""
    property int unsavedDraftCount: 0
    signal itemSelected(var item)

    Repeater {
        model: root.menuItems

        SettingsComponents.SettingsListItem {
            width: root.width
            collapsed: root.collapsed
            iconName: modelData.iconName
            iconColor: modelData.iconColor
            text: i18n.dtr("ubtms", modelData.textKey)
            badgeCount: modelData.pageNum === 8 ? root.unsavedDraftCount : 0
            showDivider: modelData.showDivider === undefined ? true : modelData.showDivider
            active: modelData.pageUrl === root.selectedPageUrl
            onClicked: root.itemSelected(modelData)
        }
    }
}
