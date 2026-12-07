import QtQuick
import org.kde.kirigami as Kirigami

Item {
    id: scope

    property Item target
    property bool active: false
    property color foreground
    property var theme: null
    property bool applied: false
    property int originalColorSet
    property bool refreshing: false

    visible: false

    function updateTheme() {
        if (applied && (!active || !target || theme !== target.Kirigami.Theme)) {
            releaseTheme();
        }
        if (active && target && !applied) {
            theme = target.Kirigami.Theme;
            originalColorSet = theme.colorSet;
            applied = true;
        }
    }

    function releaseTheme() {
        if (!applied)
            return;
        if (theme) {
            theme.textColor = undefined;
            // HACK: Setting textColor to undefined results in the text becoming transparent
            // Force the theme to refresh its colors by toggling the color set
            refreshing = true;
            refreshing = false;
        }
        applied = false;
        theme = null;
    }

    onActiveChanged: updateTheme()
    onTargetChanged: updateTheme()
    Component.onCompleted: updateTheme()
    Component.onDestruction: releaseTheme()

    Binding {
        target: scope.theme
        property: "inherit"
        value: false
        when: scope.applied
    }
    Binding {
        target: scope.theme
        property: "colorSet"
        value: scope.refreshing ? (scope.originalColorSet === Kirigami.Theme.Window ? Kirigami.Theme.View : Kirigami.Theme.Window) : scope.originalColorSet
        when: scope.applied
    }
    Binding {
        target: scope.theme
        property: "textColor"
        value: scope.foreground
        when: scope.applied
        delayed: true
        restoreMode: Binding.RestoreNone
    }
}
