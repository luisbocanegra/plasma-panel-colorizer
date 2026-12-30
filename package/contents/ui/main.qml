pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.taskmanager as TaskManager
import org.kde.notification
import org.kde.draganddrop as DragDrop

import "code/utils.js" as Utils
import "code/globals.js" as Globals
import "code/enum.js" as Enum
import "code/version.js" as VersionUtil
import "./components/" as Components

PlasmoidItem {
    id: main
    property int panelLayoutCount: panelLayout?.children.length || 0
    property int trayGridViewCount: trayGridView?.count || 0
    property var panelPosition: {
        var location;
        var screen = main.screen;
        switch (Plasmoid.location) {
        case PlasmaCore.Types.TopEdge:
            location = "top";
            break;
        case PlasmaCore.Types.BottomEdge:
            location = "bottom";
            break;
        case PlasmaCore.Types.LeftEdge:
            location = "left";
            break;
        case PlasmaCore.Types.RightEdge:
            location = "right";
            break;
        }
        return {
            screen,
            location
        };
    }
    property bool horizontal: Plasmoid.formFactor === PlasmaCore.Types.Horizontal
    property bool editMode: Plasmoid.containment.corona?.editMode ?? false
    property bool onDesktop: Plasmoid.location === PlasmaCore.Types.Floating
    property bool isWayland: Qt.platform.pluginName.includes("wayland")
    property string iconName: (onDesktop || !runningLatest) ? "error" : "icon"
    property string icon: Qt.resolvedUrl("../icons/" + iconName + ".svg").toString().replace("file://", "")
    property bool hideWidget: Plasmoid.configuration.hideWidget
    property bool fixedSidePaddingEnabled: isEnabled && panelBgItem !== null && panelBgItem.cfg.padding.enabled
    property bool floatingDialogs: main.isEnabled ? cfg.nativePanel.floatingDialogs : false
    property bool floatingDialogsAllowOverride: main.isEnabled ? cfg.nativePanel.floatingDialogsAllowOverride : false
    property bool fillAreaOnDeFloat: main.isEnabled ? cfg.nativePanel.fillAreaOnDeFloat : false
    property bool isEnabled: Plasmoid.configuration.isEnabled
    property bool wasEnabled: true
    property bool nativePanelBackgroundEnabled: (isEnabled ? cfg.nativePanel.background.enabled : true) || (doPanelClickFix && main.plasmaVersion.isLowerThan("6.9.0"))
    property real nativePanelBackgroundOpacity: isEnabled ? cfg.nativePanel.background.opacity : 1.0
    property bool nativePanelBackgroundShadowEnabled: isEnabled ? cfg.nativePanel.background.shadow : true
    property bool configureFromAllWidgets: Plasmoid.configuration.configureFromAllWidgets
    property var panelWidgets: []
    // keep track of these to allow others to follow their color
    property Components.CustomBackground panelBgItem
    property Components.CustomBackground trayWidgetBgItem
    property Components.RectangularGrid editingGridItem: null
    property Components.ConfiguringIndicator configuringIndicatorItem: null
    property string lastPreset
    property var presetContent: ""
    property bool animatePropertyChanges: Plasmoid.configuration.animatePropertyChanges
    property int animationDuration: Plasmoid.configuration.animationDuration
    property int animationEasingType: Easing.OutCubic
    property bool islandSeparatorPairing: Plasmoid.configuration.islandSeparatorPairing
    property string islandSeparatorWidget: Plasmoid.configuration.islandSeparatorWidget
    property bool blacklistIslandSeparator: Plasmoid.configuration.blacklistIslandSeparator
    property bool islandsEnabled: Plasmoid.configuration.islandsEnabled
    property var panelState: {
        "fullscreenWindow": tasksModel.fullscreenExists,
        "maximized": tasksModel.maximizedExists,
        "touchingWindow": panelElement && panelElement.touchingWindow,
        "activeWindow": tasksModel.activeExists,
        "visibleWindows": tasksModel.visibleExists,
        "floating": panelElement && panelElement.floatingness > 0,
        "activity": activityInfo.currentActivity
    }
    property var widgetsDoingBlur: ({})
    property var trayItemsDoingBlur: ({})

    property var anyWidgetDoingBlur: {
        return Object.values(widgetsDoingBlur).some(state => state);
    }
    property var anyTrayItemDoingBlur: {
        return Object.values(trayItemsDoingBlur).some(state => state);
    }

    // custom background disabled or blacklisted widgets
    property var noBgTracker: new Set()
    // hidden widgets Plasmoid.status === PlasmaCore.Types.HiddenStatus
    property var hiddenTracker: new Set()

    property bool doPanelClickFix: false

    property var cfg: {
        let globalSettings;
        try {
            globalSettings = JSON.parse(Plasmoid.configuration.globalSettings);
        } catch (e) {
            console.error(e, e.stack);
            globalSettings = Globals.defaultConfig;
        }

        Utils.fixGlobalSettingsV3(globalSettings);
        return Utils.mergeConfigs(Globals.defaultConfig, globalSettings);
    }
    onCfgChanged: Qt.callLater(main.saveMigratedSettings)
    function saveMigratedSettings() {
        const configStr = JSON.stringify(cfg);
        if (Plasmoid.configuration.globalSettings !== configStr) {
            Plasmoid.configuration.globalSettings = configStr;
            Plasmoid.configuration.writeConfig();
        }
    }
    property var presetAutoloading: {
        try {
            return JSON.parse(Plasmoid.configuration.presetAutoloading);
        } catch (e) {
            console.error(e, e.stack);
            return {};
        }
    }
    property var configurationOverrides: {
        let globalOverrides = {};
        try {
            globalOverrides = JSON.parse(Plasmoid.configuration.configurationOverrides);
        } catch (e) {
            console.error(e, e.stack);
        }
        if (!("overrides" in globalOverrides)) {
            globalOverrides.overrides = {};
        }
        Utils.fixConfigurationOverridesV3(globalOverrides.overrides);
        globalOverrides = Utils.mergeConfigs(Globals.defaultConfig.configurationOverrides, globalOverrides);
        return globalOverrides;
    }
    onConfigurationOverridesChanged: Qt.callLater(main.saveMigratedOverrides)
    function saveMigratedOverrides() {
        const configStr = JSON.stringify(configurationOverrides);
        if (Plasmoid.configuration.configurationOverrides !== configStr) {
            Plasmoid.configuration.configurationOverrides = configStr;
            Plasmoid.configuration.writeConfig();
        }
    }
    property var forceForegroundColor: {
        try {
            return JSON.parse(Plasmoid.configuration.forceForegroundColor);
        } catch (e) {
            console.error(e, e.stack);
            return {};
        }
    }
    property var panelSettings: cfg.panel
    property var widgetSettings: cfg.widgets
    property var trayWidgetSettings: cfg.trayWidgets
    property var stockPanelSettings: cfg.stockPanelSettings

    property var widgetsSpacing: {
        let spacing;
        if (islandWidgetTypes.length) {
            spacing = Utils.makeEven(widgetSettings?.normal?.spacing ?? 4);
        } else {
            spacing = widgetSettings?.normal?.spacing ?? 4;
        }
        // on Plasma 6.8.2 and older the panel will freeze when dragging widgets
        // if the spacing is set to 0
        // https://bugs.kde.org/show_bug.cgi?id=528228
        return (panelContainsDrag || editMode) ? Math.max(1, spacing) : spacing;
    }

    property bool panelContainsDrag: false
    property var islandWidgetTypes: []
    property var widgetTypes: []
    property var forceRecolorList: Utils.clearOldWidgetConfig(forceForegroundColor?.widgets ?? [])
    property int forceRecolorInterval: forceForegroundColor?.reloadInterval ?? 0
    property int forceRecolorCount: forceRecolorList.length
    property bool requiresRefresh: forceRecolorList.some(w => w.reload)
    property var panelColorizer: null
    property var blurMask: panelColorizer?.mask ?? null
    property var floatingness: panelElement?.floatingness ?? 0
    property bool panelIsFloating: (panelElement?.floating ?? false) && (floatingness !== 0)
    property var panelWidth: panelElement?.width ?? 0
    property var panelHeight: panelElement?.height ?? 0
    property bool debug: Plasmoid.configuration.enableDebug
    property var plasmaVersion: new VersionUtil.Version("999.999.999") // to assume latest
    property var editModeGridCfg: JSON.parse(Plasmoid.configuration.editModeGridSettings)
    property bool showEditingGrid: (editModeGridCfg?.enabled ?? false) && Plasmoid.userConfiguring
    property bool logSystemTrayIconChanges: Plasmoid.configuration.logSystemTrayIconChanges
    property bool systemTrayIconsReplacementEnabled: Plasmoid.configuration.systemTrayIconsReplacementEnabled
    property var systemTrayIconUserReplacements: {
        let replacements = [];
        try {
            replacements = JSON.parse(Plasmoid.configuration.systemTrayIconUserReplacements);
        } catch (e) {
            console.error(e.message, "\n", e.stack);
        }
        return replacements;
    }
    // Used by Utils.pointToPixel()
    // https://invent.kde.org/plasma/plasma-workspace/-/blob/d5ca4251661b5adfdb9b87a4c932ed6971376cbe/applets/digital-clock/DigitalClock.qml#L133
    property real pixelsPerInch: Screen.pixelDensity * 25.4
    signal recolorCountChanged
    signal refreshNeeded
    signal updateIslands
    signal updateMasks

    property Timer updateIslandsTimer: Timer {
        interval: 50
        onTriggered: {
            const o = Utils.updateIslandWidgetTypes(main.panelLayout, main.noBgTracker, main.hiddenTracker, main.islandSeparatorWidget, main.islandsEnabled, main.islandSeparatorPairing);
            main.islandWidgetTypes = o.islandTypes;
            main.widgetTypes = o.widgetTypes;
        }
    }

    Connections {
        target: main
        function onUpdateIslands() {
            main.updateIslandsTimer.restart();
        }
    }

    onIslandSeparatorPairingChanged: updateIslands()
    onIslandSeparatorWidgetChanged: updateIslands()
    onIslandsEnabledChanged: updateIslands()

    property var switchPresets: JSON.parse(Plasmoid.configuration.switchPresets)
    property var panelView: null

    property var cfg_hiddenWidgets: Plasmoid.configuration.hiddenWidgets
    property var hiddenWidgets: {
        try {
            return JSON.parse(cfg_hiddenWidgets);
        } catch (e) {
            console.error(e, e.stack);
            return {
                widgets: []
            };
        }
    }

    property var blacklistedWidgets: {
        try {
            return JSON.parse(Plasmoid.configuration.blacklistedWidgets);
        } catch (e) {
            console.error(e, e.stack);
            return {
                widgets: []
            };
        }
    }

    function updateScreenEdgeMargin() {
        if (!panelView || !panelColorizer || !isWayland)
            return;
        const offset = cfg.nativePanel.screenEdgeMargin ?? 0;
        if (!isEnabled || offset === 0) {
            panelColorizer.clearScreenEdgeMargin();
            return;
        }
        panelColorizer.setScreenEdgeMargin(panelView, offset);
    }

    // TODO: try to decouple scripting, edge margin and visibility
    function applyStockPanelSettings() {
        let script = Utils.setPanelModeScript(Plasmoid.containment.id, stockPanelSettings);
        dbusEvaluateScript.arguments = [script.toString().replace(/\n/g, ' ').trim()];
        dbusEvaluateScript.call();
        updateScreenEdgeMargin();
        // HACK: in some cases the panel does not hide on startup
        // setting visibility in the next event loop iteration makes it work
        // https://github.com/luisbocanegra/plasma-panel-colorizer/issues/609
        Qt.callLater(updatePanelVisibility);
    }

    function updatePanelVisibility() {
        if (!panelView)
            return;
        if (editMode || !isEnabled) {
            panelView.visible = true;
            return;
        }
        if (stockPanelSettings.visible.enabled) {
            panelView.visible = stockPanelSettings.visible.value;
            return;
        }
        if (cfg.nativePanel.hideWhenNoWidgetsAreVisible ?? false) {
            panelView.visible = widgetTypes.some(w => !w.hidden);
            return;
        }
        panelView.visible = true;
    }

    // qmlformat off
    readonly property string stockPanelSettingsDeps: JSON.stringify([
        stockPanelSettings,
        isEnabled,
        editMode,
        main.cfg.nativePanel.hideWhenNoWidgetsAreVisible ?? false,
        main.cfg.nativePanel.screenEdgeMargin ?? 0,
        widgetTypes.some(w => !w.hidden)
    ]);
    // qmlformat on

    onStockPanelSettingsDepsChanged: Qt.callLater(applyStockPanelSettings)
    onPanelViewChanged: {
        if (!panelView)
            return;
        Qt.callLater(() => {
            Qt.callLater(() => {
                updateScreenEdgeMargin();
                updatePanelVisibility();
            });
        });
    }

    onForceRecolorCountChanged: {
        // console.error("onForceRecolorCountChanged ->", forceRecolorCount)
        recolorCountChanged();
    }

    // HACK: temporary enable panel mask on geometry change
    // to fix broken clickable area
    // https://github.com/luisbocanegra/plasma-panel-colorizer/issues/100
    // maybe also related to https://bugs.kde.org/show_bug.cgi?id=489086

    function runPanelClickFix() {
        doPanelClickFix = true;
        doPanelClickFix = false;
    }

    onPanelWidthChanged: {
        Qt.callLater(runPanelClickFix);
        updateMasks();
    }

    onPanelHeightChanged: {
        Qt.callLater(runPanelClickFix);
        updateMasks();
    }

    onFloatingnessChanged: {
        updateMasks();
        // fixes the mask getting stuck a couple of pixels off for some reason
        if ((main.floatingness === 1 || main.floatingness === 0) && !editMode) {
            Utils.delay(10, () => {
                updateMasks();
            }, main);
        }
    }

    property Component repaintDebugComponent: Components.RepaintDebug {}

    property Component colorEffectComponent: Components.ColorEffect {}

    property Component backgroundComponent: Components.CustomBackground {
        main: main
    }

    // Search the actual gridLayout of the panel
    property Item panelLayout: {
        let candidate = main.parent;
        while (candidate) {
            if (candidate instanceof GridLayout) {
                return candidate;
            }
            candidate = candidate.parent;
        }
        return null;
    }

    property var dropArea: {
        let candidate = panelLayout;
        while (candidate) {
            if (candidate instanceof DragDrop.DropArea) {
                return candidate;
            }
            candidate = candidate.parent;
        }
    }

    Timer {
        id: containsDragTimer
        interval: 1000
        onTriggered: main.panelContainsDrag = false
    }

    Connections {
        target: main.dropArea
        enabled: main.plasmaVersion.isLowerThan("6.8.3")
        ignoreUnknownSignals: true
        function onContainsDragChanged() {
            if (main.dropArea.containsDrag) {
                containsDragTimer.stop();
                main.panelContainsDrag = main.dropArea.containsDrag;
            } else {
                containsDragTimer.start();
            }
        }
    }

    property Item panelLayoutContainer: {
        if (!panelLayout)
            return null;
        return panelLayout.parent;
    }

    Binding {
        target: main.panelLayoutContainer
        property: "anchors.leftMargin"
        value: main.fixedSidePaddingEnabled ? main.panelBgItem.cfg.padding.side.left : 0
        when: main.fixedSidePaddingEnabled
        delayed: true
    }

    Binding {
        target: main.panelLayoutContainer
        property: "anchors.rightMargin"
        value: main.fixedSidePaddingEnabled ? main.panelBgItem.cfg.padding.side.right : 0
        when: main.fixedSidePaddingEnabled
        delayed: true
    }

    Binding {
        target: main.panelLayoutContainer
        property: "anchors.topMargin"
        value: main.fixedSidePaddingEnabled ? main.panelBgItem.cfg.padding.side.top : 0
        when: main.fixedSidePaddingEnabled
        delayed: true
    }

    Binding {
        target: main.panelLayoutContainer
        property: "anchors.bottomMargin"
        value: main.fixedSidePaddingEnabled ? main.panelBgItem.cfg.padding.side.bottom : 0
        when: main.fixedSidePaddingEnabled
        delayed: true
    }

    Binding {
        target: main.panelElement
        property: "panelMask"
        value: main.blurMask
        when: (main.panelColorizer !== null && main.blurMask && main.panelColorizer?.hasRegions && (main.panelBgItem.cfg.blurBehind || main.anyWidgetDoingBlur || main.anyTrayItemDoingBlur))
    }

    Binding {
        target: main.panelElement
        property: "topShadowMargin"
        value: main.panelView !== null ? -main.panelView.height - 8 : 0
        when: (!main.nativePanelBackgroundShadowEnabled && main.panelView !== null)
    }

    Binding {
        target: main.panelElement
        property: "bottomShadowMargin"
        value: main.panelView !== null ? -main.panelView.height - 8 : 0
        when: (!main.nativePanelBackgroundShadowEnabled && main.panelView !== null)
    }

    Binding {
        target: main.panelLayout
        property: "columnSpacing"
        value: main.widgetsSpacing
    }

    Binding {
        target: main.panelLayout
        property: "rowSpacing"
        value: main.widgetsSpacing
    }

    property QtObject panelBg: {
        if (!panelLayoutContainer)
            return null;
        return panelLayoutContainer.parent;
    }

    property GridView trayGridView: {
        if (!panelLayout?.children)
            return null;
        for (let i in panelLayout.children) {
            const child = panelLayout.children[i];
            // name may not be available while gragging into the panel and
            // other situations
            if (!child.applet?.plasmoid?.pluginName)
                continue;
            const name = child.applet.Plasmoid.pluginName;
            if (name === "org.kde.plasma.systemtray") {
                return Utils.findTrayGridView(child);
            }
        }
        return null;
    }

    // The popup uses separate delegates, with layout and backgrounds managed by Plasma.
    Instantiator {
        id: hiddenIcons
        active: main.isEnabled && main.systemTrayIconsReplacementEnabled
        readonly property GridView grid: {
            const tray = main.trayWidgetBgItem?.target?.applet;
            return tray?.hiddenLayout ?? tray?.internalSystray?.hiddenLayout ?? null;
        }
        readonly property var items: {
            const result = {};
            if (!active || !grid) {
                return result;
            }
            // A new delegate can appear in children before itemAtIndex() finds it.
            for (const child of grid.contentItem.children) {
                if (child.item?.model?.itemType === "StatusNotifier") {
                    result[child.index] = child;
                }
            }
            return result;
        }

        model: grid?.model ?? null
        delegate: Components.TrayIconReplacement {
            required property int index

            controller: main
            trayItem: hiddenIcons.items[index]
            widgetProperties: trayItem ? Utils.getWidgetProperties(trayItem, PlasmaCore.Types, false, main.plasmaVersion, true, main.panelColorizer) : null
        }
    }

    property QtObject trayExpandArrow: {
        if (trayGridView?.parent) {
            return Utils.findTrayExpandArrow(trayGridView.parent);
        }
        return null;
    }

    Binding {
        target: main.trayExpandArrow
        property: "iconSize"
        value: (main.horizontal ? main.trayGridView?.cellWidth : main.trayGridView?.cellHeight) ?? 0
        when: main.trayGridView !== null && (main.trayWidgetSettings.wideTrayArrow ?? false)
        delayed: true
    }

    // Search for the element containing the panel background
    property var panelElement: {
        let candidate = main.parent;
        while (candidate) {
            if (candidate.hasOwnProperty("floating")) {
                return candidate;
            }
            candidate = candidate.parent;
        }
        return null;
    }

    property var containmentItem: Plasmoid.containment

    onPanelElementChanged: {
        Utils.panelOpacity(panelElement, isEnabled, nativePanelBackgroundOpacity);
    }

    property Component gridComponent: Components.RectangularGrid {
        id: gridComponent
        property var gridConfig: main.editModeGridCfg
        backgroundColor: gridConfig.background.color
        backgroundOpacity: gridConfig.background.alpha

        minorLineColor: gridConfig.minorLine.color
        minorLineOpacity: gridConfig.minorLine.alpha

        majorLineColor: gridConfig.majorLine.color
        majorLineOpacity: gridConfig.majorLine.alpha

        spacing: gridConfig.spacing
        majorLineEvery: gridConfig.majorLineEvery
    }

    property Component configuringIndicatorComponent: Components.ConfiguringIndicator {}

    onNativePanelBackgroundOpacityChanged: {
        Utils.panelOpacity(panelElement, isEnabled, nativePanelBackgroundOpacity);
    }

    Behavior on nativePanelBackgroundOpacity {
        enabled: main.animatePropertyChanges
        NumberAnimation {
            duration: main.animationDuration
            easing.type: main.animationEasingType
        }
    }

    onNativePanelBackgroundEnabledChanged: {
        Utils.toggleTransparency(containmentItem, nativePanelBackgroundEnabled);
        Utils.panelOpacity(panelElement, isEnabled, nativePanelBackgroundOpacity);
    }

    onFloatingDialogsChanged: {
        setFloatingApplets();
    }

    onFloatingDialogsAllowOverrideChanged: {
        setFloatingApplets();
    }

    // inspired by https://invent.kde.org/plasma/plasma-desktop/-/merge_requests/1912
    function setFloatingApplets() {
        if (!containmentItem)
            return;
        // Plasma 6.4 now has a floating applets option, but we are overriding it,
        // so let's require the user to enable it before forcing one state of the other
        if (main.plasmaVersion.isGreaterThan("6.3.5") && !floatingDialogsAllowOverride) {
            return;
        }
        if (floatingDialogs) {
            containmentItem.Plasmoid.containmentDisplayHints |= PlasmaCore.Types.ContainmentPrefersFloatingApplets;
        } else {
            containmentItem.Plasmoid.containmentDisplayHints &= ~PlasmaCore.Types.ContainmentPrefersFloatingApplets;
        }
    }

    onContainmentItemChanged: {
        Utils.toggleTransparency(containmentItem, nativePanelBackgroundEnabled);
        setFloatingApplets();
        if (!containmentItem)
            return;
        containmentItem.Plasmoid.onContainmentDisplayHintsChanged.connect(setFloatingApplets);
    }

    onPanelLayoutCountChanged: {
        // console.log("onPanelLayoutCountChanged")
        Qt.callLater(initAll);
        // re-apply customizations after the widget stops being dragged around
        if (!panelLayout?.children.length) {
            return;
        }
        for (var i = 0; i < panelLayout.children.length; i++) {
            var item = panelLayout.children[i];
            if (!item || (!item.hasOwnProperty("draggingChanged")))
                return;
            item.draggingChanged.disconnect(initAll);
            item.draggingChanged.connect(initAll);
        }
    }

    function initAll() {
        if (!panelLayout || panelLayoutCount === 0)
            return;
        updateTray();
        Utils.showWidgets(panelLayout, backgroundComponent, Plasmoid);
        showPanelBg(panelBg);
        updateIslands();
    }

    onEditModeChanged: {
        if (editMode)
            return;
        Qt.callLater(updatePlasmoidStatus);
        Qt.callLater(initAll);
    }

    onTrayGridViewCountChanged: {
        if (trayGridViewCount === 0)
            return;
        Qt.callLater(updateTray);
    }

    function switchPreset() {
        const nextPresetDir = Utils.getPresetName(panelState, presetAutoloading);
        if (nextPresetDir && nextPresetDir !== lastPreset)
            applyPreset(nextPresetDir);
    }

    function applyPreset(presetDir) {
        if (!presetDir || presetDir === lastPreset)
            return;
        console.log("Reading preset:", presetDir);
        runCommand.exec("cat '" + presetDir + "/settings.json'");
        lastPreset = presetDir;
    }

    onPanelStateChanged: {
        if (!isEnabled)
            return;
        switchPreset();
    }

    onPresetAutoloadingChanged: {
        if (!isEnabled)
            return;
        switchPreset();
    }

    Binding {
        target: main.trayGridView
        property: "cellWidth"
        value: main.trayWidgetSettings.customCellSize
        when: (main.trayWidgetSettings.customCellSizeEnabled ?? false) && main.horizontal
    }

    Binding {
        target: main.trayGridView
        property: "cellHeight"
        value: main.trayWidgetSettings.customCellSize
        when: (main.trayWidgetSettings.customCellSizeEnabled ?? false) && !main.horizontal
    }

    function updateTray() {
        if (trayGridView && trayGridViewCount !== 0) {
            Utils.showTrayAreas(trayGridView, backgroundComponent);
        }
    }

    DBusMethodCall {
        id: dbusEvaluateScript
        service: "org.kde.plasmashell"
        objectPath: "/PlasmaShell"
        iface: "org.kde.PlasmaShell"
        method: "evaluateScript"
        arguments: []
        signature: null
        inSignature: null
        useGdbus: true
    }

    // https://github.com/olib14/pinpanel/blob/2d126f0f3ac3e35a725f05b0060a3dd5c924cbe7/package/contents/ui/main.qml#L58 ♥
    Item {
        onWindowChanged: window => {
            main.panelView = window;
        }
    }

    onShowEditingGridChanged: {
        if (showEditingGrid) {
            editingGridItem = gridComponent.createObject(main.panelView, {
                "z": -999
            });
        } else if (!showEditingGrid && editingGridItem !== null) {
            editingGridItem.destroy();
            editingGridItem = null;
        }
    }

    Plasmoid.onUserConfiguringChanged: {
        if (Plasmoid.userConfiguring) {
            updateCurrentWidgets();
            if (configuringIndicatorItem == null) {
                configuringIndicatorItem = configuringIndicatorComponent.createObject(main.panelBg, {
                    "z": 999
                });
            }
        } else if (!Plasmoid.userConfiguring && configuringIndicatorItem !== null) {
            configuringIndicatorItem.destroy();
            configuringIndicatorItem = null;
        }
    }

    function updateCurrentWidgets() {
        if (!Plasmoid.userConfiguring)
            return;
        panelWidgets = [];
        panelWidgets = Utils.findWidgets(panelLayout, panelWidgets);
        if (trayGridView) {
            panelWidgets = Utils.findWidgetsTray(trayGridView, panelWidgets);
            panelWidgets = Utils.findWidgetsTray(trayGridView.parent, panelWidgets);
        }
        const newPanelWidgets = JSON.stringify(panelWidgets, null, null);
        if (Plasmoid.configuration.panelWidgets !== newPanelWidgets) {
            Plasmoid.configuration.panelWidgets = newPanelWidgets;
            Plasmoid.configuration.writeConfig();
        }
    }

    PlasmaCore.Action {
        id: configureAction
        text: Plasmoid.internalAction("configure").text
        objectName: "panelColorizerConfigureAction"
        icon.name: "configure"
        onTriggered: Plasmoid.internalAction("configure").trigger()
    }

    onConfigureFromAllWidgetsChanged: {
        updateContextualActions(configureFromAllWidgets);
    }

    function updateContextualActions(enabled) {
        Plasmoid.containment.contextualActions = Plasmoid.containment.contextualActions.filter(item => {
            if (item && item.objectName === "panelColorizerConfigureAction") {
                return false;
            }
            return true;
        });
        if (enabled) {
            Plasmoid.containment.contextualActions.push(configureAction);
        }
    }

    function showPanelBg(panelBg) {
        if (!panelBg || Utils.getBgManaged(panelBg)) {
            return;
        }
        panelBgItem = backgroundComponent.createObject(panelBg, {
            "z": -1,
            "target": panelBg,
            "itemType": Enums.ItemType.PanelBgItem
        });
    }

    Component.onCompleted: {
        updatePlasmoidStatus();
        runCommand.exec("plasmashell --version");
        let pluginFound = false;
        try {
            panelColorizer = Qt.createQmlObject("import org.kde.plasma.panelcolorizer 1.0; PanelColorizer { id: panelColorizer }", main);
            console.log("QML Plugin org.kde.plasma.panelcolorizer loaded");
            pluginFound = true;
        } catch (err) {
            console.warn("QML Plugin org.kde.plasma.panelcolorizer not found. Custom blur background will not work.");
        }
        if (Plasmoid.configuration.pluginFound !== pluginFound) {
            Plasmoid.configuration.pluginFound = pluginFound;
            Plasmoid.configuration.writeConfig();
        }
        Qt.callLater(applyStockPanelSettings);
        Utils.delay(500, () => {
            updateContextualActions(configureFromAllWidgets);
        }, main);
    }

    TasksModel {
        id: tasksModel
        screenGeometry: Plasmoid.containment.screenGeometry
        filterByActive: main.presetAutoloading.filterByActive ?? false
        filterByScreen: main.presetAutoloading.filterByScreen ?? true
        trackLastActive: main.presetAutoloading.trackLastActive ?? false
    }

    RunCommand {
        id: runCommand
    }

    Connections {
        target: runCommand
        function onExited(cmd, exitCode, exitStatus, stdout, stderr, liveUpdate) {
            if (exitCode !== 0) {
                console.error(cmd, exitCode, exitStatus, stdout, stderr);
                return;
            }
            stdout = stdout.trim();
            if (cmd.startsWith("cat")) {
                try {
                    main.presetContent = JSON.parse(stdout);
                } catch (e) {
                    console.error(`Error reading preset (${cmd}): ${e}`);
                    return;
                }
                Utils.loadPreset(main.presetContent, Plasmoid.configuration, Globals.ignoredConfigs, Globals.defaultConfig, true);
                Plasmoid.configuration.lastPreset = main.lastPreset;
                Plasmoid.configuration.writeConfig();
            }
            if (cmd === "plasmashell --version") {
                const parts = stdout.split(" ");
                if (parts.length < 2)
                    return;
                main.plasmaVersion = new VersionUtil.Version(parts[1]);
            }
        }
    }

    Timer {
        running: main.requiresRefresh
        repeat: true
        interval: main.forceRecolorInterval
        onTriggered: {
            main.refreshNeeded();
        }
    }

    activationTogglesExpanded: false
    onExpandedChanged: {
        if (Plasmoid.configuration.widgetClickMode !== Enum.WidgetClickModes.ShowPopup) {
            main.expanded = false;
        }
    }

    function widgetClickAction() {
        switch (Plasmoid.configuration.widgetClickMode) {
        case (Enum.WidgetClickModes.TogglePanelColorizer):
            console.log("Toggle Pane Colorizer");
            Plasmoid.configuration.isEnabled = !Plasmoid.configuration.isEnabled;
            Plasmoid.configuration.writeConfig();
            break;
        case (Enum.WidgetClickModes.SwitchPresets):
            console.log("Switch presets");
            Plasmoid.configuration.switchPresetsIndex = (Plasmoid.configuration.switchPresetsIndex + 1) % main.switchPresets.length;
            console.log(Plasmoid.configuration.switchPresetsIndex);
            Plasmoid.configuration.writeConfig();
            main.applyPreset(main.switchPresets[Plasmoid.configuration.switchPresetsIndex]);
            break;
        case (Enum.WidgetClickModes.ShowPopup):
            console.log("Popup");
            main.expanded = !main.expanded;
            break;
        }
    }

    preferredRepresentation: compactRepresentation

    compactRepresentation: CompactRepresentation {
        icon: main.icon
        onWidgetClicked: {
            main.widgetClickAction();
        }
    }

    // toolTipMainText: onDesktop ? "" :
    toolTipSubText: {
        let text = "";
        if (onDesktop) {
            text = `<font color="${Kirigami.Theme.neutralTextColor}">` + i18n("This widget must be placed in a panel to work!") + "</font>";
        } else if (Plasmoid.configuration.isEnabled) {
            const name = Plasmoid.configuration.lastPreset.split("/");
            if (name.length) {
                text = i18n("Last preset loaded:") + " " + name[name.length - 1];
            }
        }
        return text;
    }
    toolTipTextFormat: Text.RichText

    function updatePlasmoidStatus() {
        Plasmoid.status = (editMode || !hideWidget || !runningLatest) ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.HiddenStatus;
    }

    onHideWidgetChanged: updatePlasmoidStatus()

    PlasmaCore.Action {
        id: hideWidgetAction
        text: i18n("Hide widget (visible in panel Edit Mode)")
        checkable: true
        icon.name: "visibility-symbolic"
        checked: Plasmoid.configuration.hideWidget
        onTriggered: checked => {
            Plasmoid.configuration.hideWidget = checked;
            Plasmoid.configuration.writeConfig();
        }
    }

    Plasmoid.contextualActions: [hideWidgetAction]

    property var localVersion: new VersionUtil.Version("999.999.999") // to assume latest
    property string metadataFile: Qt.resolvedUrl("../../metadata.json").toString().substring(7)
    property string localVersionCmd: `cat '${metadataFile}' | grep \\"Version | sed 's/.* //;s/[",]//g'`
    property bool runningLatest: true
    RunCommand {
        id: versionChecker
        onExited: (cmd, exitCode, exitStatus, stdout, stderr) => {
            if (exitCode !== 0) {
                console.error(cmd, exitCode, exitStatus, stdout, stderr);
                return;
            }
            if (stdout) {
                main.localVersion = new VersionUtil.Version(stdout.trim());
                main.runningLatest = main.localVersion.isEqual(Plasmoid.metaData.version);
            }
        }
    }
    Timer {
        running: true
        interval: 5000
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            versionChecker.exec(main.localVersionCmd);
        }
    }

    property Component popupView: Components.PopupView {
        main: main
    }
    property Component desktopView: Components.DesktopView {
        main: main
    }

    fullRepresentation: onDesktop ? desktopView : popupView

    DBusServiceModel {
        id: serviceModel
        enabled: Plasmoid.configuration.enableDBusService
    }

    DBusSignalMonitor {
        enabled: Plasmoid.configuration.enableDBusService
        service: Plasmoid.metaData.pluginId + ".c" + Plasmoid.containment.id + ".w" + Plasmoid.id
        path: "preset"
        method: "property_changed"
        onSignalReceived: message => {
            if (message) {
                const [path, ...value] = message.split(" ");
                Utils.editProperty(main.cfg, path, value.join(" "));
                Plasmoid.configuration.globalSettings = JSON.stringify(main.cfg);
            }
        }
        instanceId: Plasmoid.id
    }

    DBusSignalMonitor {
        enabled: Plasmoid.configuration.enableDBusService
        service: Plasmoid.metaData.pluginId + ".c" + Plasmoid.containment.id + ".w" + Plasmoid.id
        path: "preset"
        method: "preset_changed"
        onSignalReceived: message => {
            if (message) {
                main.applyPreset(message);
            }
        }
        instanceId: Plasmoid.id
    }
    TaskManager.ActivityInfo {
        id: activityInfo
        readonly property string nullUuid: "00000000-0000-0000-0000-000000000000"
    }

    Plasmoid.onActivated: {
        main.widgetClickAction();
    }

    // Disable panel colorizer when the widget is about to be removed
    // using containment because:
    // Component.onDestroyed is fired too late
    // Plasmoid.destroyedChanged is also fired when the panel is removed
    Connections {
        target: Plasmoid.containment
        function onAppletAboutToBeRemoved(applet) {
            if (Plasmoid.id === applet.id) {
                main.wasEnabled = main.isEnabled;
                Plasmoid.configuration.isEnabled = false;
                main.updatePanelVisibility();
                main.updateContextualActions(false);
                widgetRemovedNotification.sendEvent();
            }
        }

        function onAppletAdded(applet) {
            if (Plasmoid.id === applet.id) {
                Plasmoid.configuration.isEnabled = main.wasEnabled;
                main.updatePanelVisibility();
                main.updateContextualActions(main.configureFromAllWidgets);
                widgetRemovedNotification.close();
            }
        }
    }

    Notification {
        id: widgetRemovedNotification
        componentName: "plasma_workspace"
        eventId: "notification"
        title: Plasmoid.metaData.name
        text: i18n("A Plasmashell restart is required to remove all the modifications made by %1. Run systemctl restart --user plasma-plasmashell or log out and log back in.", Plasmoid.metaData.name)
        flags: Notification.Persistent
        iconName: main.icon
    }
}
