import QtQuick
import QtQuick.Layouts
import Quickshell
import "../"
import "../reusables"

Item {
    id: view
    required property var panel
    property alias nightLight: nightLightBtn
    property alias coffee: coffeeBtn

    readonly property var idleService: ShellRouter.idleService

    component QuickActionBtn : Rectangle {
        id: qaBtn
        Layout.fillWidth: true
        Layout.fillHeight: true
        radius: view.panel.cardRadius

        property bool isActive: false
        property string iconText: ""
        property color activeColor: ThemeBackend.blue
        // Bento shows each toggle as a tile with its name and state.
        property string label: ""
        property string stateText: isActive ? I18n.t("syspanel.quick.on", "On") : I18n.t("syspanel.quick.off", "Off")
        readonly property color fillColor: ThemeBackend.bento ? ThemeBackend.active : activeColor
        readonly property bool isHovered: qaMa.containsMouse
        property real customFontSize: 0
        property string customFontFamily: ""
        property string actionId: ""
        property color festiveBulbColor: Festive.gold
        property int festiveSeed: 1
        property bool festiveShowHat: false
        property bool festiveShowHolly: false

        property real togglePulse: 0.0

        onIsActiveChanged: {
            if (qaGlass.active) togglePulseAnim.restart();
        }

        SequentialAnimation {
            id: togglePulseAnim
            NumberAnimation { target: qaBtn; property: "togglePulse"; to: 1.0; duration: 90; easing.type: Easing.OutQuad }
            NumberAnimation { target: qaBtn; property: "togglePulse"; to: 0.0; duration: 560; easing.type: Easing.OutCubic }
        }

        signal leftClicked()
        signal rightClicked()

        color: qaGlass.active ? "transparent" : (isActive ? fillColor : ThemeBackend.faded(qaMa.containsMouse ? ThemeBackend.surface1 : Qt.darker(ThemeBackend.surface0, 1.04)))

        GlassFill {
            id: qaGlass
            anchors.fill: parent
            radius: parent.radius
            tintColor: qaBtn.isActive ? qaBtn.activeColor : (qaMa.containsMouse ? ThemeBackend.surface1 : ThemeBackend.surface0)
            tintAmount: qaBtn.isActive ? 0.6 : 0.3
            shadow: 1
            press: qaMa.pressed ? 1 : (qaMa.containsMouse ? 0.25 : 0)
            pulse: qaBtn.togglePulse
            Behavior on press { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
            Behavior on tintAmount { NumberAnimation { duration: 150 } }
        }
        Behavior on color {
            enabled: view.panel.visible
            ColorAnimation { duration: 150 }
        }

        scale: qaMa.pressed ? 0.95 : (qaMa.containsMouse ? 1.01 : 1.0)
        Behavior on scale {
            enabled: view.panel.visible
            NumberAnimation { duration: 250; easing.type: Easing.OutQuart }
        }

        Loader {
            anchors.fill: parent
            active: Festive.decorations && view.panel.visible
            sourceComponent: Component {
                Item {
                    id: qaUnder
                    anchors.fill: parent
                    enabled: false
                    readonly property bool running: view.panel.visible && visible
                    readonly property bool glowing: qaBtn.actionId === "nightlight" && qaBtn.isActive
                    readonly property bool brewing: qaBtn.actionId === "caffeine" && qaBtn.isActive

                    Rectangle {
                        anchors.fill: parent
                        radius: qaBtn.radius
                        visible: !qaBtn.isActive
                        color: Qt.rgba(Festive.green.r, Festive.green.g, Festive.green.b, qaGlass.active ? 0.08 : 0.1)
                    }

                    Rectangle {
                        id: nightHalo
                        anchors.centerIn: parent
                        property real pulse: 0
                        width: Math.min(parent.width, parent.height) * (0.62 + 0.16 * pulse)
                        height: width
                        radius: width / 2
                        visible: qaUnder.glowing
                        color: Qt.rgba(Festive.gold.r, Festive.gold.g, Festive.gold.b, 1)
                        opacity: 0.18 + 0.14 * pulse

                        SequentialAnimation on pulse {
                            running: nightHalo.visible && qaUnder.running
                            loops: Animation.Infinite
                            NumberAnimation { to: 1; duration: 1100; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 0; duration: 1100; easing.type: Easing.InOutSine }
                        }
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: Math.min(parent.width, parent.height) * 0.64
                        height: width
                        radius: width / 2
                        visible: qaUnder.brewing
                        color: Qt.rgba(Festive.gold.r, Festive.gold.g, Festive.gold.b, 0.18)
                    }
                }
            }
        }

        Row {
            visible: ThemeBackend.bento
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: view.panel.s(9)
            anchors.rightMargin: view.panel.s(9)
            spacing: view.panel.s(10)

            Rectangle {
                id: qaChip
                width: view.panel.s(38)
                height: width
                radius: view.panel.s(12)
                color: qaBtn.isActive ? ThemeBackend.accentBlock : ThemeBackend.ground

                Text {
                    anchors.centerIn: parent
                    font.family: ThemeBackend.iconFont
                    font.pixelSize: view.panel.s(17)
                    color: ThemeBackend.text
                    text: qaBtn.iconText
                }
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - qaChip.width - parent.spacing
                spacing: view.panel.s(1)

                Text {
                    width: parent.width
                    text: qaBtn.label
                    elide: Text.ElideRight
                    font.family: ThemeBackend.fontFamily
                    font.pixelSize: view.panel.s(13)
                    font.weight: Font.DemiBold
                    color: qaBtn.isActive ? ThemeBackend.onActive : ThemeBackend.text
                }

                Text {
                    width: parent.width
                    text: qaBtn.stateText
                    elide: Text.ElideRight
                    font.family: ThemeBackend.fontFamily
                    font.pixelSize: view.panel.s(11)
                    opacity: 0.8
                    color: qaBtn.isActive ? ThemeBackend.onActive : ThemeBackend.subtext0
                }
            }
        }

        Text {
            visible: !ThemeBackend.bento
            anchors.centerIn: parent
            font.family: qaBtn.customFontFamily !== "" ? qaBtn.customFontFamily : ThemeBackend.iconFont
            font.pixelSize: qaBtn.customFontSize > 0 ? qaBtn.customFontSize : view.panel.s(18)
            font.weight: qaBtn.customFontSize > 0 ? Font.Bold : Font.Normal
            color: (qaBtn.isActive && !qaGlass.active) ? ThemeBackend.crust : ((qaBtn.isActive || qaMa.containsMouse) ? ThemeBackend.text : ThemeBackend.subtext0)
            text: qaBtn.iconText
            Behavior on color {
                enabled: view.panel.visible
                ColorAnimation { duration: 150 }
            }
        }

        MouseArea {
            id: qaMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: (mouse) => {
                if (mouse.button === Qt.RightButton) qaBtn.rightClicked();
                else qaBtn.leftClicked();
            }
        }

        Loader {
            z: 3
            anchors.fill: parent
            active: Festive.decorations && view.panel.visible
            sourceComponent: Component {
                SystemPanelQuickActionChristmasDecor {
                    panel: view.panel
                    actionId: qaBtn.actionId
                    isActive: qaBtn.isActive
                    isHovered: qaBtn.isHovered
                    cornerRadius: qaBtn.radius
                    bulbColor: qaBtn.festiveBulbColor
                    seed: qaBtn.festiveSeed
                    showHat: qaBtn.festiveShowHat
                    showHolly: qaBtn.festiveShowHolly
                }
            }
        }
    }

    z: 5
    Layout.fillWidth: true
    // Bento: two columns of tiles, three rows.
    readonly property real bentoHeight: view.panel.s(58) * 3 + view.panel.s(6) * 2
    Layout.minimumHeight: ThemeBackend.bento ? bentoHeight : 0
    Layout.preferredHeight: ThemeBackend.bento ? bentoHeight : view.panel.s(73)
    Layout.maximumHeight: ThemeBackend.bento ? bentoHeight : view.panel.s(73)
    opacity: view.panel.introQuickActions
    transform: Translate { x: (view.panel.isLeftAnchored ? -view.panel.rowSlideDistance : view.panel.rowSlideDistance) * (1.0 - view.panel.introQuickActions) }

    GridLayout {
        anchors.fill: parent
        columns: ThemeBackend.bento ? 2 : 5
        rowSpacing: view.panel.s(6)
        columnSpacing: view.panel.s(6)

        QuickActionBtn {
            id: nightLightBtn
            actionId: "nightlight"
            label: I18n.t("syspanel.quick.nightlight", "Night light")
            festiveBulbColor: Festive.gold
            festiveSeed: 3
            festiveShowHat: true
            iconText: "󰖔"
            activeColor: ThemeBackend.peach
            isActive: Gamma.anyEnabled

            onLeftClicked: {
                Sounds.playSfx("system/quick_click.wav");
                Gamma.toggleAll();
            }

            onRightClicked: {
                ShellRouter.toggle("settings", "display");
            }
        }

        QuickActionBtn {
            id: coffeeBtn
            actionId: "caffeine"
            label: I18n.t("syspanel.quick.caffeine", "Caffeine")
            festiveBulbColor: Festive.green
            festiveSeed: 7
            activeColor: Qt.tint(ThemeBackend.peach, "#5c3016")

            isActive: view.idleService ? view.idleService.caffeineActive : false
            readonly property double coffeeEndTime: view.idleService ? view.idleService.caffeineEndTime : 0
            readonly property int remainingSeconds: view.idleService ? view.idleService.caffeineSecondsLeft : 0

            readonly property string remainingTimeString: {
                if (isActive && coffeeEndTime <= 0) return "∞";
                let secs = remainingSeconds;
                if (secs <= 0) return "< 1m";
                let h = Math.floor(secs / 3600);
                let m = Math.floor((secs % 3600) / 60);
                if (h > 0) {
                    return h + "h " + (m < 10 ? "0" + m : m) + "m";
                }
                return Math.max(1, m) + "m";
            }

            stateText: isActive ? remainingTimeString : I18n.t("syspanel.quick.off", "Off")
            iconText: (isActive && isHovered && !ThemeBackend.bento) ? remainingTimeString : "󰅶"
            customFontSize: (isActive && isHovered && !ThemeBackend.bento) ? view.panel.s(12) : 0
            customFontFamily: (isActive && isHovered && !ThemeBackend.bento) ? ThemeBackend.fontFamily : ""

            onLeftClicked: {
                Sounds.playSfx("system/quick_click.wav");
                if (view.idleService) view.idleService.toggleCaffeine();
            }

            onRightClicked: {
                Sounds.playSfx("system/quick_click.wav");
                if (view.idleService) view.idleService.increaseCaffeine(60);
            }
        }

        QuickActionBtn {
            actionId: "wifi"
            label: I18n.t("syspanel.quick.wifi", "Wi-Fi")
            festiveBulbColor: Festive.blue
            festiveSeed: 11
            iconText: isActive ? "󰤨" : "󰤮"
            activeColor: ThemeBackend.blue
            isActive: Connectivity.wifiEnabled
            onLeftClicked: {
                Sounds.playSfx("system/quick_click.wav");
                Connectivity.setWifiEnabled(!Connectivity.wifiEnabled);
            }
            onRightClicked: {
                ShellRouter.toggle("network", "wifi");
            }
        }

        QuickActionBtn {
            actionId: "bluetooth"
            label: I18n.t("syspanel.quick.bluetooth", "Bluetooth")
            festiveBulbColor: Festive.gold
            festiveSeed: 23
            iconText: isActive ? "󰂯" : "󰂲"
            activeColor: ThemeBackend.mauve
            isActive: Connectivity.bluetoothEnabled
            onLeftClicked: {
                Sounds.playSfx("system/quick_click.wav");
                Connectivity.setBluetoothEnabled(!Connectivity.bluetoothEnabled);
            }
            onRightClicked: {
                ShellRouter.toggle("network", "bt");
            }
        }

        QuickActionBtn {
            actionId: "airplane"
            label: I18n.t("syspanel.quick.airplane", "Airplane mode")
            festiveBulbColor: Festive.red
            festiveSeed: 31
            festiveShowHolly: true
            iconText: "󰀝"
            activeColor: ThemeBackend.red
            Layout.columnSpan: ThemeBackend.bento ? 2 : 1
            isActive: Connectivity.airplaneMode
            onLeftClicked: {
                Sounds.playSfx("system/quick_click.wav");
                Connectivity.toggleAirplaneMode();
            }
        }
    }
}
