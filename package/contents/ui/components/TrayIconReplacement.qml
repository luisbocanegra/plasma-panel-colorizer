pragma ComponentBehavior: Bound

import QtQuick
import org.kde.plasma.plasmoid
import "../code/utils.js" as Utils
import "../code/statusNotifierItemIconRules.js" as SNIIconRules

Binding {
    id: replacement

    required property var controller
    required property var trayItem
    required property var widgetProperties

    readonly property string customIcon: {
        if (!widgetProperties || !controller?.isEnabled || !controller.systemTrayIconsReplacementEnabled) {
            return "";
        }
        const userIcon = Utils.getTrayIconFromRules(controller.systemTrayIconUserReplacements, widgetProperties);
        if (userIcon) {
            return userIcon;
        }
        return Plasmoid.configuration.systemTrayIconBuiltinReplacementsEnabled ? Utils.getTrayIconFromRules(SNIIconRules.rules, widgetProperties) : "";
    }

    // StatusNotifierItem.qml exposes the icon as the first child of iconContainer.
    target: trayItem?.item?.iconContainer?.children[0] ?? null
    property: "source"
    value: replacement.customIcon
    when: replacement.target !== null && replacement.customIcon !== ""
}
