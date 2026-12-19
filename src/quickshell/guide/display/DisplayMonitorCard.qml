import QtQuick
import QtQuick.Layouts
import "../../"
import "../../reusables"
import "../../reusables/guide"

Rectangle {
    id: monDelegate
    required property var tab
    required property var modelData
    required property int index
    readonly property var rootObj: tab.rootObj

    Layout.fillWidth: true
    clip: true
    radius: ThemeBackend.borderRadius

    property string monName: modelData.name
    property var monSettings: (monDelegate.tab && monDelegate.tab.displaySettings && monDelegate.tab.displaySettings.monitors && monDelegate.tab.displaySettings.monitors[monName]) ? monDelegate.tab.displaySettings.monitors[monName] : ({})

    property bool monitorPowered: modelData && modelData.active !== undefined ? modelData.active : true
    property bool filterEnabled: monSettings && monSettings.enabled !== undefined ? monSettings.enabled : false
    property bool filterAuto: monSettings && monSettings.auto !== undefined ? monSettings.auto : false
    property real currentTemp: monSettings && monSettings.temperature !== undefined ? monSettings.temperature : 50
    property real currentScale: modelData.scale !== undefined ? modelData.scale : 1.0

    readonly property color cardTint: monitorPowered ? (ThemeBackend.bento ? ThemeBackend.tile : Qt.alpha(ThemeBackend.surface0, 0.4)) : Qt.darker((ThemeBackend.bento ? ThemeBackend.tile : Qt.alpha(ThemeBackend.surface0, 0.4)), 1.1)
    color: monDelegateGlass.active ? "transparent" : cardTint

    GlassFill {
        id: monDelegateGlass
        anchors.fill: parent
        radius: parent.radius
        tintColor: monDelegate.cardTint
        tintAmount: 0.25
    }

    property real targetHeight: boxLayout.implicitHeight + rootObj.s(24)
    property bool appeared: !tab.animateCards

    property real appearProgress: appeared ? 1 : 0
    implicitHeight: targetHeight * appearProgress
    opacity: appeared ? 1.0 : 0.0

    Behavior on appearProgress { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
    Behavior on opacity { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
    Behavior on color { ColorAnimation { duration: 250 } }

    Component.onCompleted: {
        appeared = true;
        Qt.callLater(syncControls);
    }

    property var resDims: modelData.dimensions ? modelData.dimensions.split("x") : ["1920", "1080"]
    property int monWidth: parseInt(resDims[0]) || 1920
    property int monHeight: parseInt(resDims[1]) || 1080
    property var validScales: monDelegate.tab.validScalesForResolution(monWidth, monHeight)
    readonly property int currentScaleIndex: {
        let i = validScales.indexOf(currentScale);
        if (i >= 0) return i;
        let nearest = monDelegate.tab.nearestValidScaleFromList(validScales, currentScale);
        let ni = validScales.indexOf(nearest);
        return ni >= 0 ? ni : 0;
    }

    // Hyprland: modes, capabilities and a spec come from scripts/display/monitors.py.
    readonly property bool advanced: monDelegate.tab.compositor === "hyprland" && modelData.spec !== undefined && modelData.modes !== undefined
    readonly property bool advancedActive: advanced && monitorPowered
    readonly property var caps: modelData.caps || ({})
    readonly property var modes: advanced ? modelData.modes : []
    // A change waiting for Keep / Revert shows what was asked for; otherwise what
    // the compositor reports.
    readonly property var effectiveSpec: {
        let p = MonitorSession.pending;
        return (p[monName] && p[monName].after) ? p[monName].after : (modelData.spec || ({}));
    }
    readonly property bool hdrOn: effectiveSpec.cm === "hdr" || effectiveSpec.cm === "hdredid"
    property int selectedResIndex: 0
    readonly property var rateList: (modes[selectedResIndex] && modes[selectedResIndex].rates) ? modes[selectedResIndex].rates : []
    readonly property var otherMonitors: monDelegate.tab.monitorsList.filter(m => m.name !== monName && m.active !== false).map(m => m.name)

    function formatRate(r) {
        let n = Number(r);
        return (Math.abs(n - Math.round(n)) < 0.005 ? Math.round(n).toString() : n.toFixed(2)) + " Hz";
    }

    function parseMode(mode) {
        let m = /^(\d+)x(\d+)(?:@([\d.]+))?$/.exec(String(mode || ""));
        if (!m) return { width: modelData.width || 0, height: modelData.height || 0, rate: modelData.refresh || 0 };
        return { width: parseInt(m[1]), height: parseInt(m[2]), rate: m[3] !== undefined ? parseFloat(m[3]) : (modelData.refresh || 0) };
    }

    function resIndexFor(w, h) {
        for (let i = 0; i < modes.length; i++) {
            if (modes[i].width === w && modes[i].height === h) return i;
        }
        return 0;
    }

    function rateIndexFor(rates, rate) {
        if (!rates || rates.length === 0) return 0;
        let best = 0;
        for (let i = 1; i < rates.length; i++) {
            if (Math.abs(rates[i] - rate) < Math.abs(rates[best] - rate)) best = i;
        }
        return best;
    }

    function modeString(w, h, rate) {
        return w + "x" + h + "@" + Number(rate).toFixed(2);
    }

    function syncControls() {
        if (!advanced) return;
        let m = parseMode(effectiveSpec.mode);
        selectedResIndex = resIndexFor(m.width, m.height);
        resolutionDropdown.currentIndex = selectedResIndex;
        let rates = modes[selectedResIndex] ? modes[selectedResIndex].rates : [];
        rateDropdown.currentIndex = rateIndexFor(rates, m.rate);
        rotationDropdown.currentIndex = effectiveSpec.transform || 0;
        vrrDropdown.currentIndex = effectiveSpec.vrr || 0;
        let mi = effectiveSpec.mirror ? otherMonitors.indexOf(effectiveSpec.mirror) : -1;
        mirrorDropdown.currentIndex = mi >= 0 ? mi + 1 : 0;
    }

    function change(patch) {
        monDelegate.tab.changeMonitor(monName, patch);
    }

    onEffectiveSpecChanged: Qt.callLater(syncControls)

    Connections {
        target: monDelegate.tab
        function onMonitorsReloaded() { Qt.callLater(monDelegate.syncControls); }
    }

    onMonSettingsChanged: {
        if (!monSettings) return;
        filterEnabled = monSettings.enabled !== undefined ? monSettings.enabled : false;
        filterAuto = monSettings.auto !== undefined ? monSettings.auto : false;
        if (monDelegate.tab.pendingMonName !== monName && !temperatureSlider.pressed) {
            currentTemp = monSettings.temperature !== undefined ? monSettings.temperature : 50;
        }
    }

    onModelDataChanged: {
        if (modelData.active !== undefined) {
            monitorPowered = modelData.active;
        }
        if (monDelegate.tab.pendingMonScaleName !== monName) {
            currentScale = modelData.scale !== undefined ? modelData.scale : 1.0;
        }
    }

    ColumnLayout {
        id: boxLayout
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: rootObj.s(12)
        spacing: rootObj.s(6)

        MonitorPreview {
            visible: monDelegate.advanced
            Layout.fillWidth: true
            Layout.bottomMargin: rootObj.s(8)
            Layout.leftMargin: rootObj.s(4)
            Layout.rightMargin: rootObj.s(4)
            rootObj: monDelegate.rootObj
            mon: monDelegate.modelData
        }

        RowLayout {
            visible: !monDelegate.advanced
            Layout.fillWidth: true
            Layout.bottomMargin: rootObj.s(6)
            Layout.leftMargin: rootObj.s(4)
            Layout.rightMargin: rootObj.s(4)
            spacing: rootObj.s(8)

            Text {
                text: modelData.name
                font.family: ThemeBackend.fontFamily
                font.pixelSize: rootObj.s(16)
                font.bold: true
                color: ThemeBackend.text
            }

            Item { Layout.fillWidth: true }

            Text {
                text: modelData.dimensions + " • " + modelData.framerate + "Hz"
                font.family: ThemeBackend.fontFamily
                font.pixelSize: rootObj.s(12)
                color: ThemeBackend.subtext0
            }
        }

        SettingsRow {
            visible: monDelegate.tab.monitorsList.length > 1
            rootObj: monDelegate.rootObj
            settingId: "display_monitor_enable_" + monDelegate.monName
            section: monDelegate.monName
            searchKeywords: "display monitor screen output enable disable power on off " + monDelegate.monName
            baseColor: ThemeBackend.bento ? ThemeBackend.ground : Qt.alpha(ThemeBackend.surface1, 0.35)
            icon: "󰐥"
            title: I18n.t("guide.display.enable.title", "Enable Monitor")
            description: I18n.t("guide.display.enable.desc", "Turn display output on or off")

            Toggle {
                id: powerToggle
                checked: monDelegate.monitorPowered
                accentColor: ThemeBackend.mauve
                baseColor: ThemeBackend.surface1
                handleColor: ThemeBackend.crust
                handleOffColor: ThemeBackend.text
                onToggled: function(c) {
                    monDelegate.monitorPowered = c;
                    monDelegate.tab.applyMonitorPower(monDelegate.monName, c);
                }

                Binding {
                    target: powerToggle
                    property: "checked"
                    value: monDelegate.monitorPowered
                }
            }
        }

        SettingsRow {
            visible: monDelegate.advancedActive
            rootObj: monDelegate.rootObj
            settingId: "display_resolution_" + monDelegate.monName
            section: monDelegate.monName
            searchKeywords: "display resolution mode size pixels 4k 1440p 1080p " + monDelegate.monName
            baseColor: ThemeBackend.bento ? ThemeBackend.ground : Qt.alpha(ThemeBackend.surface1, 0.35)
            icon: "󰹑"
            title: I18n.t("guide.display.resolution.title", "Resolution")
            description: I18n.t("guide.display.resolution.desc", "Pixels the monitor shows")

            Dropdown {
                id: resolutionDropdown
                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                implicitWidth: rootObj.s(180)
                implicitHeight: rootObj.s(32)
                fuzzySearch: false
                options: monDelegate.modes.map(m => m.width + " × " + m.height)
                accentColor: ThemeBackend.mauve
                baseColor: ThemeBackend.bento ? ThemeBackend.surface1 : ThemeBackend.surface0
                hoverColor: ThemeBackend.surface1
                dropdownColor: ThemeBackend.surface0
                borderColor: Qt.alpha(ThemeBackend.surface2, 0.6)
                textColor: ThemeBackend.text
                activeTextColor: ThemeBackend.crust
                fontPixelSize: rootObj.s(11)
                onValueChanged: function(index, value) {
                    let target = monDelegate.modes[index];
                    if (!target) return;
                    monDelegate.selectedResIndex = index;
                    let current = monDelegate.parseMode(monDelegate.effectiveSpec.mode);
                    let rate = target.rates[monDelegate.rateIndexFor(target.rates, current.rate)];
                    monDelegate.change({ "mode": monDelegate.modeString(target.width, target.height, rate) });
                }
            }
        }

        SettingsRow {
            visible: monDelegate.advancedActive
            rootObj: monDelegate.rootObj
            settingId: "display_refresh_" + monDelegate.monName
            section: monDelegate.monName
            searchKeywords: "display refresh rate hz frequency fps 144 120 60 " + monDelegate.monName
            baseColor: ThemeBackend.bento ? ThemeBackend.ground : Qt.alpha(ThemeBackend.surface1, 0.35)
            icon: "󰓅"
            title: I18n.t("guide.display.refresh.title", "Refresh rate")
            description: I18n.t("guide.display.refresh.desc", "Times per second the screen redraws")

            Dropdown {
                id: rateDropdown
                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                implicitWidth: rootObj.s(180)
                implicitHeight: rootObj.s(32)
                fuzzySearch: false
                options: monDelegate.rateList.map(r => monDelegate.formatRate(r))
                accentColor: ThemeBackend.mauve
                baseColor: ThemeBackend.bento ? ThemeBackend.surface1 : ThemeBackend.surface0
                hoverColor: ThemeBackend.surface1
                dropdownColor: ThemeBackend.surface0
                borderColor: Qt.alpha(ThemeBackend.surface2, 0.6)
                textColor: ThemeBackend.text
                activeTextColor: ThemeBackend.crust
                fontPixelSize: rootObj.s(11)
                onValueChanged: function(index, value) {
                    let target = monDelegate.modes[monDelegate.selectedResIndex];
                    if (!target || target.rates[index] === undefined) return;
                    monDelegate.change({ "mode": monDelegate.modeString(target.width, target.height, target.rates[index]) });
                }
            }
        }

        SettingsRow {
            visible: monDelegate.tab.compositor !== "mango"
            rootObj: monDelegate.rootObj
            settingId: "display_uiscale_" + monDelegate.monName
            section: monDelegate.monName
            searchKeywords: "display ui scale scaling hidpi dpi fractional zoom monitor " + monDelegate.monName
            baseColor: ThemeBackend.bento ? ThemeBackend.ground : Qt.alpha(ThemeBackend.surface1, 0.35)
            icon: "󰍍"
            title: I18n.t("guide.display.uiscale.title")
            description: I18n.t("guide.display.uiscale.desc")
            controlSpacing: rootObj.s(4)

            LoaderIcon {
                id: scaleLoader
                Layout.preferredWidth: rootObj.s(32)
                Layout.preferredHeight: rootObj.s(32)
                Layout.alignment: Qt.AlignVCenter
                running: monDelegate.tab.scaleDebounceTimer.running && monDelegate.tab.pendingMonScaleName === monDelegate.monName
                accentColor: ThemeBackend.mauve
            }

            Draggable {
                id: uiScaleSlider
                implicitWidth: rootObj.s(220)
                implicitHeight: rootObj.s(18)
                from: 0
                to: Math.max(0, monDelegate.validScales.length - 1)
                stepSize: 1
                defaultValue: monDelegate.validScales.indexOf(1.0) >= 0 ? monDelegate.validScales.indexOf(1.0) : 0
                showValueBubble: true
                showTooltip: true
                alwaysShowHandle: false
                valueFormatter: function(idx) {
                    let i = Math.round(idx);
                    let s = monDelegate.validScales[i] !== undefined ? monDelegate.validScales[i] : 1.0;
                    return s.toFixed(3).replace(/0+$/,'').replace(/\.$/,'.0');
                }
                value: monDelegate.currentScaleIndex
                backgroundColor: ThemeBackend.bento ? ThemeBackend.surface1 : ThemeBackend.surface0
                accentColor: ThemeBackend.mauve
                handleColor: ThemeBackend.text
                handleBorderColor: ThemeBackend.mantle
                onMoved: function(idx) {
                    let i = Math.round(idx);
                    let s = monDelegate.validScales[i] !== undefined ? monDelegate.validScales[i] : 1.0;
                    if (monDelegate.currentScale !== s) {
                        monDelegate.currentScale = s;
                        monDelegate.tab.pendingMonScaleName = monDelegate.monName;
                        monDelegate.tab.pendingMonScaleVal = s;
                        monDelegate.tab.scaleDebounceTimer.restart();
                    }
                }
                onDragFinished: {
                    monDelegate.tab.scaleDebounceTimer.stop();
                    if (monDelegate.tab.pendingMonScaleName !== "") {
                        monDelegate.tab.applyMonitorScale(monDelegate.tab.pendingMonScaleName, monDelegate.tab.pendingMonScaleVal);
                        monDelegate.tab.updateMonitorSetting(monDelegate.tab.pendingMonScaleName, "scale", monDelegate.tab.pendingMonScaleVal);
                        monDelegate.tab.pendingMonScaleName = "";
                    }
                }
            }
        }

        SettingsRow {
            visible: monDelegate.advancedActive
            rootObj: monDelegate.rootObj
            settingId: "display_rotation_" + monDelegate.monName
            section: monDelegate.monName
            searchKeywords: "display rotation rotate orientation portrait landscape flip transform " + monDelegate.monName
            baseColor: ThemeBackend.bento ? ThemeBackend.ground : Qt.alpha(ThemeBackend.surface1, 0.35)
            icon: "󰑵"
            title: I18n.t("guide.display.rotation.title", "Rotation")
            description: I18n.t("guide.display.rotation.desc", "Turn or flip the picture")

            Dropdown {
                id: rotationDropdown
                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                implicitWidth: rootObj.s(180)
                implicitHeight: rootObj.s(32)
                fuzzySearch: false
                options: [
                    I18n.t("guide.display.rotation.normal", "Normal"),
                    I18n.t("guide.display.rotation.r90", "90°"),
                    I18n.t("guide.display.rotation.r180", "180°"),
                    I18n.t("guide.display.rotation.r270", "270°"),
                    I18n.t("guide.display.rotation.flipped", "Flipped"),
                    I18n.t("guide.display.rotation.flipped90", "Flipped, 90°"),
                    I18n.t("guide.display.rotation.flipped180", "Flipped, 180°"),
                    I18n.t("guide.display.rotation.flipped270", "Flipped, 270°")
                ]
                accentColor: ThemeBackend.mauve
                baseColor: ThemeBackend.bento ? ThemeBackend.surface1 : ThemeBackend.surface0
                hoverColor: ThemeBackend.surface1
                dropdownColor: ThemeBackend.surface0
                borderColor: Qt.alpha(ThemeBackend.surface2, 0.6)
                textColor: ThemeBackend.text
                activeTextColor: ThemeBackend.crust
                fontPixelSize: rootObj.s(11)
                onValueChanged: function(index, value) {
                    monDelegate.change({ "transform": index });
                }
            }
        }

        SettingsRow {
            visible: monDelegate.advancedActive && monDelegate.caps.vrr === true
            rootObj: monDelegate.rootObj
            settingId: "display_vrr_" + monDelegate.monName
            section: monDelegate.monName
            searchKeywords: "display vrr variable refresh rate adaptive sync freesync g-sync gsync tearing " + monDelegate.monName
            baseColor: ThemeBackend.bento ? ThemeBackend.ground : Qt.alpha(ThemeBackend.surface1, 0.35)
            icon: "󰑓"
            title: I18n.t("guide.display.vrr.title", "Variable refresh rate")
            description: I18n.t("guide.display.vrr.desc", "Match the refresh rate to the frame rate (FreeSync / G-Sync)")

            Dropdown {
                id: vrrDropdown
                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                implicitWidth: rootObj.s(180)
                implicitHeight: rootObj.s(32)
                fuzzySearch: false
                options: [
                    I18n.t("guide.display.vrr.off", "Off"),
                    I18n.t("guide.display.vrr.on", "Always"),
                    I18n.t("guide.display.vrr.fullscreen", "Fullscreen only"),
                    I18n.t("guide.display.vrr.content", "Games and video only")
                ]
                accentColor: ThemeBackend.mauve
                baseColor: ThemeBackend.bento ? ThemeBackend.surface1 : ThemeBackend.surface0
                hoverColor: ThemeBackend.surface1
                dropdownColor: ThemeBackend.surface0
                borderColor: Qt.alpha(ThemeBackend.surface2, 0.6)
                textColor: ThemeBackend.text
                activeTextColor: ThemeBackend.crust
                fontPixelSize: rootObj.s(11)
                onValueChanged: function(index, value) {
                    monDelegate.change({ "vrr": index });
                }
            }
        }

        SettingsGroup {
            visible: monDelegate.advancedActive && monDelegate.caps.hdr === true
            rootObj: monDelegate.rootObj
            settingId: "display_hdr_" + monDelegate.monName
            section: monDelegate.monName
            searchKeywords: "display hdr high dynamic range color brightness luminance " + monDelegate.monName
            icon: "󰵽"
            title: I18n.t("guide.display.hdr.title", "HDR")
            description: I18n.t("guide.display.hdr.desc", "High dynamic range: brighter highlights and more color")
            expanded: monDelegate.hdrOn

            Toggle {
                id: hdrToggle
                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                checked: monDelegate.hdrOn
                accentColor: ThemeBackend.mauve
                baseColor: ThemeBackend.surface1
                handleColor: ThemeBackend.crust
                handleOffColor: ThemeBackend.text
                onToggled: function(c) {
                    monDelegate.change(c ? { "cm": "hdr", "bitdepth": 10 } : { "cm": "srgb" });
                }

                Binding {
                    target: hdrToggle
                    property: "checked"
                    value: monDelegate.hdrOn
                }
            }

            subSettings: [
                SettingsRow {
                    rootObj: monDelegate.rootObj
                    settingId: "display_hdr_sdrbrightness_" + monDelegate.monName
                    section: monDelegate.monName
                    searchKeywords: "display hdr sdr brightness desktop " + monDelegate.monName
                    baseColor: ThemeBackend.bento ? ThemeBackend.ground : Qt.alpha(ThemeBackend.surface1, 0.35)
                    icon: "󰃠"
                    title: I18n.t("guide.display.sdrbrightness.title", "SDR brightness")
                    description: I18n.t("guide.display.sdrbrightness.desc", "Brightness of regular content while HDR is on")

                        Draggable {
                            id: sdrBrightnessSlider
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            Layout.rightMargin: rootObj.s(8)
                            implicitWidth: rootObj.s(220)
                            implicitHeight: rootObj.s(18)
                            from: 0.5
                            to: 2.0
                            stepSize: 0.05
                            defaultValue: 1
                            showValueBubble: true
                            valueFormatter: function(v) { return Number(v).toFixed(2) }
                            value: monDelegate.effectiveSpec.sdrbrightness !== undefined ? monDelegate.effectiveSpec.sdrbrightness : 1
                            backgroundColor: ThemeBackend.bento ? ThemeBackend.surface1 : ThemeBackend.surface0
                            accentColor: ThemeBackend.mauve
                            handleColor: ThemeBackend.text
                            handleBorderColor: ThemeBackend.mantle
                            onDragFinished: {
                                let v = Math.round(sdrBrightnessSlider.value * 100) / 100;
                                if (v !== monDelegate.effectiveSpec.sdrbrightness) monDelegate.change({ "sdrbrightness": v });
                            }
                        }
                },

                SettingsRow {
                    rootObj: monDelegate.rootObj
                    settingId: "display_hdr_sdrsaturation_" + monDelegate.monName
                    section: monDelegate.monName
                    searchKeywords: "display hdr sdr saturation color " + monDelegate.monName
                    baseColor: ThemeBackend.bento ? ThemeBackend.ground : Qt.alpha(ThemeBackend.surface1, 0.35)
                    icon: "󰏘"
                    title: I18n.t("guide.display.sdrsaturation.title", "SDR saturation")
                    description: I18n.t("guide.display.sdrsaturation.desc", "Color strength of regular content while HDR is on")

                        Draggable {
                            id: sdrSaturationSlider
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            Layout.rightMargin: rootObj.s(8)
                            implicitWidth: rootObj.s(220)
                            implicitHeight: rootObj.s(18)
                            from: 0.5
                            to: 1.5
                            stepSize: 0.05
                            defaultValue: 1
                            showValueBubble: true
                            valueFormatter: function(v) { return Number(v).toFixed(2) }
                            value: monDelegate.effectiveSpec.sdrsaturation !== undefined ? monDelegate.effectiveSpec.sdrsaturation : 1
                            backgroundColor: ThemeBackend.bento ? ThemeBackend.surface1 : ThemeBackend.surface0
                            accentColor: ThemeBackend.mauve
                            handleColor: ThemeBackend.text
                            handleBorderColor: ThemeBackend.mantle
                            onDragFinished: {
                                let v = Math.round(sdrSaturationSlider.value * 100) / 100;
                                if (v !== monDelegate.effectiveSpec.sdrsaturation) monDelegate.change({ "sdrsaturation": v });
                            }
                        }
                }
            ]
        }

        SettingsRow {
            visible: monDelegate.advancedActive && monDelegate.caps.wide === true && !monDelegate.hdrOn
            rootObj: monDelegate.rootObj
            settingId: "display_widecolor_" + monDelegate.monName
            section: monDelegate.monName
            searchKeywords: "display wide color gamut bt2020 dci p3 colour " + monDelegate.monName
            baseColor: ThemeBackend.bento ? ThemeBackend.ground : Qt.alpha(ThemeBackend.surface1, 0.35)
            icon: "󰸌"
            title: I18n.t("guide.display.widecolor.title", "Wide color gamut")
            description: I18n.t("guide.display.widecolor.desc", "Use the panel's full color range instead of sRGB")

            Toggle {
                id: wideToggle
                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                checked: monDelegate.effectiveSpec.cm === "wide"
                accentColor: ThemeBackend.mauve
                baseColor: ThemeBackend.surface1
                handleColor: ThemeBackend.crust
                handleOffColor: ThemeBackend.text
                onToggled: function(c) {
                    monDelegate.change({ "cm": c ? "wide" : "srgb" });
                }

                Binding {
                    target: wideToggle
                    property: "checked"
                    value: monDelegate.effectiveSpec.cm === "wide"
                }
            }
        }

        SettingsRow {
            visible: monDelegate.advancedActive
            rootObj: monDelegate.rootObj
            settingId: "display_bitdepth_" + monDelegate.monName
            section: monDelegate.monName
            searchKeywords: "display 10 bit color depth bitdepth banding " + monDelegate.monName
            baseColor: ThemeBackend.bento ? ThemeBackend.ground : Qt.alpha(ThemeBackend.surface1, 0.35)
            icon: "󰆧"
            title: I18n.t("guide.display.bitdepth.title", "10-bit color")
            description: I18n.t("guide.display.bitdepth.desc", "Smoother gradients, needed for HDR on most panels")

            Toggle {
                id: bitdepthToggle
                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                checked: monDelegate.effectiveSpec.bitdepth === 10
                accentColor: ThemeBackend.mauve
                baseColor: ThemeBackend.surface1
                handleColor: ThemeBackend.crust
                handleOffColor: ThemeBackend.text
                onToggled: function(c) {
                    monDelegate.change({ "bitdepth": c ? 10 : 8 });
                }

                Binding {
                    target: bitdepthToggle
                    property: "checked"
                    value: monDelegate.effectiveSpec.bitdepth === 10
                }
            }
        }

        SettingsRow {
            visible: monDelegate.advancedActive && monDelegate.otherMonitors.length > 0
            rootObj: monDelegate.rootObj
            settingId: "display_mirror_" + monDelegate.monName
            section: monDelegate.monName
            searchKeywords: "display mirror duplicate clone same image screen " + monDelegate.monName
            baseColor: ThemeBackend.bento ? ThemeBackend.ground : Qt.alpha(ThemeBackend.surface1, 0.35)
            icon: "󰍺"
            title: I18n.t("guide.display.mirror.title", "Mirror")
            description: I18n.t("guide.display.mirror.desc", "Show the same picture as another monitor")

            Dropdown {
                id: mirrorDropdown
                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                implicitWidth: rootObj.s(180)
                implicitHeight: rootObj.s(32)
                fuzzySearch: false
                options: [I18n.t("guide.display.mirror.none", "Don't mirror")].concat(monDelegate.otherMonitors)
                accentColor: ThemeBackend.mauve
                baseColor: ThemeBackend.bento ? ThemeBackend.surface1 : ThemeBackend.surface0
                hoverColor: ThemeBackend.surface1
                dropdownColor: ThemeBackend.surface0
                borderColor: Qt.alpha(ThemeBackend.surface2, 0.6)
                textColor: ThemeBackend.text
                activeTextColor: ThemeBackend.crust
                fontPixelSize: rootObj.s(11)
                onValueChanged: function(index, value) {
                    monDelegate.change({ "mirror": index === 0 ? "" : monDelegate.otherMonitors[index - 1] });
                }
            }
        }

        SettingsGroup {
            rootObj: monDelegate.rootObj
            settingId: "display_gamma_" + monDelegate.monName
            section: monDelegate.monName
            searchKeywords: "display night light blue light filter gamma redshift warm eye care " + monDelegate.monName
            icon: "󰖔"
            title: I18n.t("guide.display.gamma.title")
            description: I18n.t("guide.display.gamma.desc")
            expanded: monDelegate.filterEnabled

            Toggle {
                id: filterToggle
                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                checked: monDelegate.filterEnabled
                accentColor: ThemeBackend.mauve
                baseColor: ThemeBackend.surface1
                handleColor: ThemeBackend.crust
                handleOffColor: ThemeBackend.text
                onToggled: function(c) {
                    monDelegate.filterEnabled = c;
                    Gamma.setEnabled(monDelegate.monName, c);
                    monDelegate.tab.refreshDisplaySettings();
                }

                Binding {
                    target: filterToggle
                    property: "checked"
                    value: monDelegate.filterEnabled
                }
            }

            subSettings: [
                SettingsRow {
                    rootObj: monDelegate.rootObj
                    settingId: "display_gamma_schedule_" + monDelegate.monName
                    section: monDelegate.monName
                    searchKeywords: "display night light blue light gamma schedule sunset sunrise automatic " + monDelegate.monName
                    baseColor: ThemeBackend.bento ? ThemeBackend.ground : Qt.alpha(ThemeBackend.surface1, 0.35)
                    icon: "󰥔"
                    title: I18n.t("guide.display.schedule.title")
                    description: I18n.t("guide.display.schedule.desc") + " " + monDelegate.tab.scheduleDescription

                    Toggle {
                        id: autoToggle
                        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                        checked: monDelegate.filterAuto
                        accentColor: ThemeBackend.mauve
                        baseColor: ThemeBackend.surface1
                        handleColor: ThemeBackend.crust
                        handleOffColor: ThemeBackend.text
                        onToggled: function(c) {
                            monDelegate.filterAuto = c;
                            Gamma.setAuto(monDelegate.monName, c);
                            monDelegate.tab.refreshDisplaySettings();
                        }

                        Binding {
                            target: autoToggle
                            property: "checked"
                            value: monDelegate.filterAuto
                        }
                    }
                },

                Item {
                    id: tempSectionWrapper
                    Layout.fillWidth: true
                    property bool isOpen: !monDelegate.filterAuto
                    clip: true
                    visible: implicitHeight > 0
                    opacity: isOpen ? 1.0 : 0.0
                    property real openProgress: isOpen ? 1 : 0
                    implicitHeight: tempInnerBox.implicitHeight * openProgress

                    Behavior on opacity { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
                    Behavior on openProgress { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }

                    SettingsRow {
                        id: tempInnerBox
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        rootObj: monDelegate.rootObj
                        settingId: "display_gamma_temp_" + monDelegate.monName
                        section: monDelegate.monName
                        searchKeywords: "display color temperature kelvin warm night light blue light gamma " + monDelegate.monName
                        baseColor: ThemeBackend.bento ? ThemeBackend.ground : Qt.alpha(ThemeBackend.surface1, 0.35)
                        icon: "󰔏"
                        title: I18n.t("guide.display.temperature.title")
                        description: I18n.t("guide.display.temperature.desc")

                        Draggable {
                            id: temperatureSlider
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            Layout.rightMargin: rootObj.s(8)
                            implicitWidth: rootObj.s(220)
                            implicitHeight: rootObj.s(18)
                            from: 0
                            to: 100
                            stepSize: 1
                            defaultValue: 50
                            showValueBubble: true
                            valueFormatter: function(v) { return Math.round(v).toString() }
                            value: monDelegate.currentTemp
                            backgroundColor: ThemeBackend.bento ? ThemeBackend.surface1 : ThemeBackend.surface0
                            accentColor: ThemeBackend.mauve
                            handleColor: ThemeBackend.text
                            handleBorderColor: ThemeBackend.mantle
                            onMoved: function(val) {
                                let rounded = Math.round(val);
                                if (monDelegate.currentTemp !== rounded) {
                                    monDelegate.currentTemp = rounded;
                                    monDelegate.tab.updateMonitorSettingDebounced(monDelegate.monName, rounded);
                                }
                            }
                            onDragFinished: {
                                monDelegate.tab.flushMonitorSetting(monDelegate.monName);
                            }
                        }
                    }
                }
            ]
        }

    }
}
