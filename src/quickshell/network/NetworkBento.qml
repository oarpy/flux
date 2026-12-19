import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import "../"
import "../reusables"

// Bento layout of the network popup: a header with airplane mode and power, the
// connection type as a segmented pill, the connected item as an accent tile with
// its details, and the available networks or devices as a list of tiles.
Rectangle {
    id: bento
    required property var window

    function s(v) { return window.s(v); }

    readonly property real intro: window.easeOut(window.animWin(window.introState, 0.0, 0.3))
    readonly property string mode: window.activeMode
    readonly property string modeName: mode === "eth" ? I18n.t("network.tabs.ethernet", "Ethernet")
        : (mode === "bt" ? I18n.t("network.tabs.bluetooth", "Bluetooth") : I18n.t("network.tabs.wifi", "Wi-Fi"))
    readonly property string modeIcon: mode === "eth" ? "󰈀" : (mode === "bt" ? "󰂯" : "󰤨")

    anchors.fill: parent
    color: ThemeBackend.ground
    radius: s(24)
    clip: true
    opacity: window.exitOpacity * intro
    scale: 0.97 + 0.03 * intro

    function copyText(value) {
        if (!value) return;
        Sounds.playSfx("network/switch.wav");
        Quickshell.execDetached(["bash", "-c", "printf '%s' " + window.shEsc(value) + " | wl-copy"]);
    }

    function signalOf(id) {
        let list = window.wifiList || [];
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].id === id) return parseInt(list[i].signal || "0", 10) || 0;
        }
        return 0;
    }

    function btGlyph(icon) {
        if (icon === "🎧") return "󰋋";
        if (icon === "📻") return "󰓃";
        if (icon === "📱") return "󰏲";
        if (icon === "⌨️") return "󰌌";
        if (icon === "🎮") return "󰊴";
        if (icon === "󰍽") return "󰍽";
        return "󰂯";
    }

    function itemId(obj) {
        if (!obj) return "";
        return mode === "wifi" ? (obj.ssid || "") : (mode === "eth" ? (obj.id || "") : (obj.mac || ""));
    }

    function subtitleOf(obj) {
        if (!obj) return "";
        if (mode === "eth") return [obj.speed, obj.ip].filter(v => !!v).join(" · ");
        if (mode === "wifi") return [obj.freq, obj.security].filter(v => !!v).join(" · ");
        return obj.profile && obj.profile !== "Connected" ? obj.profile : "";
    }

    // The details of a connected item, as small tiles under it.
    function detailsOf(obj) {
        let d = [];
        if (!obj) return d;
        if (mode === "eth") {
            d.push({ label: I18n.t("network.bento.ip", "IP address"), value: obj.ip || I18n.t("network.status.no_ip", "No IP"), copy: obj.ip || "" });
            d.push({ label: I18n.t("network.bento.speed", "Speed"), value: obj.speed || I18n.t("network.status.unknown", "Unknown") });
            d.push({ label: I18n.t("network.bento.mac", "MAC"), value: obj.mac || I18n.t("network.status.unknown", "Unknown") });
        } else if (mode === "wifi") {
            d.push({ label: I18n.t("network.bento.signal", "Signal"), value: obj.signal !== undefined ? obj.signal + "%" : I18n.t("network.status.calculating", "Calculating...") });
            d.push({ label: I18n.t("network.bento.security", "Security"), value: obj.security || I18n.t("network.status.open", "Open") });
            if (obj.ip) d.push({ label: I18n.t("network.bento.ip", "IP address"), value: obj.ip, copy: obj.ip });
            if (obj.freq) d.push({ label: I18n.t("network.bento.frequency", "Frequency"), value: obj.freq });
        } else {
            d.push({ label: I18n.t("network.bento.battery", "Battery"), value: (obj.battery || "0") + "%" });
            if (obj.profile) d.push({ label: I18n.t("network.bento.profile", "Profile"), value: obj.profile });
            d.push({ label: I18n.t("network.bento.mac", "MAC"), value: obj.mac || I18n.t("network.status.unknown", "Unknown") });
        }
        return d;
    }

    // A flat button: a filled tile with a label and an optional icon.
    component TileButton : Rectangle {
        id: tb
        property string text: ""
        property string icon: ""
        property bool filled: false
        property bool danger: false
        property color fill: ThemeBackend.tile
        property real fontSize: bento.s(13)
        signal clicked()

        implicitHeight: bento.s(40)
        implicitWidth: tbRow.implicitWidth + bento.s(28)
        radius: bento.s(13)
        color: filled ? ThemeBackend.active : (tbMa.containsMouse ? Qt.lighter(fill, 1.12) : fill)
        Behavior on color { ColorAnimation { duration: 150 } }

        Row {
            id: tbRow
            anchors.centerIn: parent
            spacing: bento.s(7)

            Text {
                visible: tb.icon !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: tb.icon
                font.family: ThemeBackend.iconFont
                font.pixelSize: tb.fontSize + bento.s(2)
                color: tbLabel.color
            }

            Text {
                id: tbLabel
                visible: tb.text !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: tb.text
                font.family: ThemeBackend.fontFamily
                font.pixelSize: tb.fontSize
                font.weight: Font.DemiBold
                color: tb.filled ? ThemeBackend.onActive : (tb.danger ? ThemeBackend.red : ThemeBackend.text)
            }
        }

        MouseArea {
            id: tbMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: tb.clicked()
        }
    }

    // A small square with an icon on a colored background.
    component IconChip : Rectangle {
        property string glyph: ""
        property color glyphColor: ThemeBackend.text
        property real glyphSize: bento.s(20)
        width: bento.s(48)
        height: width
        radius: bento.s(16)

        Text {
            anchors.centerIn: parent
            text: parent.glyph
            font.family: ThemeBackend.iconFont
            font.pixelSize: parent.glyphSize
            color: parent.glyphColor
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: bento.s(18)
        spacing: bento.s(12)

        RowLayout {
            Layout.fillWidth: true
            spacing: bento.s(8)

            Text {
                Layout.fillWidth: true
                text: I18n.t("network.bento.title", "Network")
                elide: Text.ElideRight
                font.family: ThemeBackend.fontFamily
                font.pixelSize: bento.s(24)
                font.weight: Font.DemiBold
                color: ThemeBackend.text
            }

            TileButton {
                text: I18n.t("syspanel.quick.airplane", "Airplane mode")
                icon: "󰀝"
                filled: Connectivity.airplaneMode
                onClicked: {
                    Sounds.playSfx("system/quick_click.wav");
                    Connectivity.toggleAirplaneMode();
                }
            }

            TileButton {
                id: powerBtn
                icon: window.currentPowerPending ? "󰑮" : "󰐥"
                text: bento.modeName + " · " + (window.currentPower ? I18n.t("syspanel.quick.on", "On") : I18n.t("syspanel.quick.off", "Off"))
                filled: window.currentPower
                onClicked: window.togglePower()
            }
        }

        Switch {
            id: tabs
            Layout.fillWidth: true
            Layout.preferredHeight: bento.s(44)
            visible: availableModes.length > 0
            fontPixelSize: bento.s(13)
            cornerRadius: bento.s(14)
            smallRadius: bento.s(14)
            accentColor: ThemeBackend.active
            baseColor: ThemeBackend.tile
            textColor: ThemeBackend.text
            activeTextColor: ThemeBackend.onActive
            switchSound: "network/switch.wav"

            readonly property var availableModes: {
                let m = [];
                if (window.ethPresent) m.push({ mode: "eth", label: "󰈀  " + I18n.t("network.tabs.ethernet", "Ethernet") });
                if (window.wifiPresent) m.push({ mode: "wifi", label: "󰤨  " + I18n.t("network.tabs.wifi", "Wi-Fi") });
                if (window.btPresent) m.push({ mode: "bt", label: "󰂯  " + I18n.t("network.tabs.bluetooth", "Bluetooth") });
                return m;
            }

            options: availableModes.map(m => m.label)

            Binding on currentIndex {
                value: {
                    let modes = tabs.availableModes;
                    for (let i = 0; i < modes.length; i++) {
                        if (modes[i].mode === window.activeMode) return i;
                    }
                    return 0;
                }
            }

            onToggled: val => {
                let modes = tabs.availableModes;
                if (typeof val === "number" && val >= 0 && val < modes.length) window.selectMode(modes[val].mode);
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: bento.s(12)

            // Left: the connected items, the password prompt or the state.
            Flickable {
                id: leftFlick
                Layout.preferredWidth: bento.s(300)
                Layout.fillHeight: true
                contentHeight: leftCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: leftCol
                    width: leftFlick.width
                    spacing: bento.s(8)

                    // Asks for the password of a secured network.
                    Rectangle {
                        Layout.fillWidth: true
                        visible: window.pendingWifiId !== "" && bento.mode === "wifi"
                        implicitHeight: pwdCol.implicitHeight + bento.s(32)
                        radius: bento.s(22)
                        color: ThemeBackend.accentBlock

                        ColumnLayout {
                            id: pwdCol
                            anchors.fill: parent
                            anchors.margins: bento.s(16)
                            spacing: bento.s(12)

                            RowLayout {
                                spacing: bento.s(14)
                                IconChip { glyph: "󰌾"; color: ThemeBackend.active; glyphColor: ThemeBackend.onActive }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: bento.s(2)
                                    Text {
                                        text: I18n.t("network.bento.password", "Password")
                                        font.family: ThemeBackend.fontFamily
                                        font.pixelSize: bento.s(12)
                                        color: ThemeBackend.text
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: window.pendingWifiSsid
                                        elide: Text.ElideRight
                                        font.family: ThemeBackend.fontFamily
                                        font.pixelSize: bento.s(18)
                                        font.weight: Font.DemiBold
                                        color: ThemeBackend.text
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: bento.s(42)
                                radius: bento.s(13)
                                color: ThemeBackend.tile
                                border.width: pwdField.activeFocus ? bento.s(2) : 0
                                border.color: ThemeBackend.active

                                TextInput {
                                    id: pwdField
                                    anchors.fill: parent
                                    anchors.leftMargin: bento.s(14)
                                    anchors.rightMargin: bento.s(14)
                                    verticalAlignment: TextInput.AlignVCenter
                                    font.family: ThemeBackend.fontFamily
                                    font.pixelSize: bento.s(14)
                                    color: ThemeBackend.text
                                    echoMode: TextInput.Password
                                    clip: true
                                    function submit() {
                                        if (text.trim() === "") return;
                                        window.connectDevice(window.activeMode, window.pendingWifiId, window.pendingWifiSsid, text);
                                        window.pendingWifiId = ""; window.pendingWifiSsid = ""; text = "";
                                        window.forceActiveFocus();
                                    }
                                    onAccepted: submit()
                                    Keys.onEscapePressed: { window.pendingWifiId = ""; window.pendingWifiSsid = ""; text = ""; window.forceActiveFocus(); }
                                }

                                Connections {
                                    target: window
                                    function onPendingWifiIdChanged() {
                                        pwdField.text = "";
                                        if (window.pendingWifiId !== "") pwdFocus.restart();
                                    }
                                }

                                Timer { id: pwdFocus; interval: 50; onTriggered: pwdField.forceActiveFocus() }
                            }

                            RowLayout {
                                Layout.alignment: Qt.AlignRight
                                spacing: bento.s(8)
                                TileButton {
                                    text: I18n.t("network.bento.cancel", "Cancel")
                                    onClicked: { window.pendingWifiId = ""; window.pendingWifiSsid = ""; window.forceActiveFocus(); }
                                }
                                TileButton {
                                    text: I18n.t("network.bento.connect", "Connect")
                                    filled: true
                                    onClicked: pwdField.submit()
                                }
                            }
                        }
                    }

                    // The radio is off.
                    Rectangle {
                        Layout.fillWidth: true
                        visible: !window.currentPower && window.pendingWifiId === ""
                        implicitHeight: offCol.implicitHeight + bento.s(32)
                        radius: bento.s(22)
                        color: ThemeBackend.tile

                        ColumnLayout {
                            id: offCol
                            anchors.fill: parent
                            anchors.margins: bento.s(16)
                            spacing: bento.s(12)

                            RowLayout {
                                spacing: bento.s(14)
                                IconChip { glyph: bento.modeIcon; color: ThemeBackend.ground }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: bento.s(2)
                                    Text {
                                        text: bento.modeName
                                        font.family: ThemeBackend.fontFamily
                                        font.pixelSize: bento.s(12)
                                        color: ThemeBackend.subtext0
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: window.currentPowerPending ? I18n.t("network.status.powering_on", "Powering on...") : I18n.t("network.bento.off", "Turned off")
                                        elide: Text.ElideRight
                                        font.family: ThemeBackend.fontFamily
                                        font.pixelSize: bento.s(18)
                                        font.weight: Font.DemiBold
                                        color: ThemeBackend.text
                                    }
                                }
                            }

                            TileButton {
                                Layout.alignment: Qt.AlignRight
                                text: I18n.t("network.bento.turn_on", "Turn on")
                                filled: true
                                onClicked: window.togglePower()
                            }
                        }
                    }

                    // On, nothing connected.
                    Rectangle {
                        Layout.fillWidth: true
                        visible: window.currentPower && !window.currentConn && window.pendingWifiId === ""
                        implicitHeight: bento.s(80)
                        radius: bento.s(22)
                        color: ThemeBackend.tile

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: bento.s(16)
                            spacing: bento.s(14)
                            IconChip { glyph: bento.modeIcon; color: ThemeBackend.ground }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: bento.s(2)
                                Text {
                                    text: bento.modeName
                                    font.family: ThemeBackend.fontFamily
                                    font.pixelSize: bento.s(12)
                                    color: ThemeBackend.subtext0
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: I18n.t("network.status.disconnected", "Disconnected")
                                    elide: Text.ElideRight
                                    font.family: ThemeBackend.fontFamily
                                    font.pixelSize: bento.s(18)
                                    font.weight: Font.DemiBold
                                    color: ThemeBackend.text
                                }
                            }
                        }
                    }

                    Repeater {
                        model: (window.currentPower && window.pendingWifiId === "") ? window.currentObjList : []

                        delegate: ColumnLayout {
                            id: connItem
                            required property var modelData
                            readonly property string myId: bento.itemId(modelData)
                            readonly property bool disconnecting: !!window.disconnectingDevices[myId]
                            Layout.fillWidth: true
                            spacing: bento.s(8)

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: connCol.implicitHeight + bento.s(32)
                                radius: bento.s(22)
                                color: ThemeBackend.accentBlock

                                ColumnLayout {
                                    id: connCol
                                    anchors.fill: parent
                                    anchors.margins: bento.s(16)
                                    spacing: bento.s(12)

                                    RowLayout {
                                        spacing: bento.s(14)
                                        IconChip {
                                            glyph: bento.mode === "bt" ? bento.btGlyph(connItem.modelData.icon) : bento.modeIcon
                                            color: ThemeBackend.active
                                            glyphColor: ThemeBackend.onActive
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: bento.s(1)
                                            Text {
                                                text: connItem.disconnecting ? I18n.t("network.status.disconnecting", "Disconnecting...") : I18n.t("network.status.connected", "Connected")
                                                font.family: ThemeBackend.fontFamily
                                                font.pixelSize: bento.s(12)
                                                color: ThemeBackend.text
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: connItem.modelData.name || connItem.modelData.ssid || connItem.modelData.id || ""
                                                elide: Text.ElideRight
                                                font.family: ThemeBackend.fontFamily
                                                font.pixelSize: bento.s(18)
                                                font.weight: Font.DemiBold
                                                color: ThemeBackend.text
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                visible: text !== ""
                                                text: bento.subtitleOf(connItem.modelData)
                                                elide: Text.ElideRight
                                                font.family: ThemeBackend.fontFamily
                                                font.pixelSize: bento.s(12)
                                                color: ThemeBackend.text
                                            }
                                        }
                                    }

                                    RowLayout {
                                        Layout.alignment: Qt.AlignRight
                                        spacing: bento.s(8)
                                        TileButton {
                                            visible: bento.mode === "bt"
                                            text: I18n.t("network.actions.unpair", "Unpair")
                                            danger: true
                                            onClicked: window.forgetBtDevice(connItem.myId)
                                        }
                                        TileButton {
                                            visible: bento.mode === "wifi" && window.connectivityState === "portal"
                                            text: I18n.t("network.actions.sign_in", "Sign in")
                                            onClicked: AppMatcher.execDetached(["sh", "-c", "command -v xdg-open >/dev/null 2>&1 && xdg-open " + window.shEsc(window.portalProbeUrl)])
                                        }
                                        TileButton {
                                            text: I18n.t("network.bento.disconnect", "Disconnect")
                                            opacity: connItem.disconnecting ? 0.5 : 1
                                            onClicked: if (!connItem.disconnecting) window.disconnectDevice(connItem.myId)
                                        }
                                    }
                                }
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                rowSpacing: bento.s(8)
                                columnSpacing: bento.s(8)

                                Repeater {
                                    id: detailRep
                                    model: bento.detailsOf(connItem.modelData)

                                    delegate: Rectangle {
                                        id: detail
                                        required property var modelData
                                        required property int index
                                        readonly property bool copyable: !!modelData.copy
                                        // An odd last tile takes the whole row.
                                        Layout.columnSpan: (index === detailRep.count - 1 && detailRep.count % 2 === 1) ? 2 : 1
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        implicitHeight: bento.s(62)
                                        radius: bento.s(16)
                                        color: detailMa.containsMouse && copyable ? ThemeBackend.surface1 : ThemeBackend.tile

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: bento.s(12)
                                            spacing: bento.s(2)
                                            Text {
                                                Layout.fillWidth: true
                                                text: detail.modelData.label + (detail.copyable ? "  󰆏" : "")
                                                elide: Text.ElideRight
                                                font.family: ThemeBackend.fontFamily
                                                font.pixelSize: bento.s(11)
                                                color: ThemeBackend.subtext0
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: detail.modelData.value
                                                elide: Text.ElideRight
                                                font.family: ThemeBackend.fontFamily
                                                font.pixelSize: bento.s(14)
                                                font.weight: Font.DemiBold
                                                color: ThemeBackend.text
                                            }
                                        }

                                        MouseArea {
                                            id: detailMa
                                            anchors.fill: parent
                                            enabled: detail.copyable
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: bento.copyText(detail.modelData.copy)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Right: what can be connected.
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: bento.s(8)

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: bento.s(4)
                    Layout.rightMargin: bento.s(4)

                    Text {
                        Layout.fillWidth: true
                        text: bento.mode === "bt" ? I18n.t("network.bento.devices", "Devices")
                            : (bento.mode === "eth" ? I18n.t("network.bento.interfaces", "Interfaces") : I18n.t("network.bento.networks", "Available networks"))
                        font.family: ThemeBackend.fontFamily
                        font.pixelSize: bento.s(12)
                        color: ThemeBackend.subtext0
                    }

                    Text {
                        readonly property bool scanning: window.currentPower && (bento.mode === "bt"
                            ? !!(Bluetooth.defaultAdapter && Bluetooth.defaultAdapter.discovering)
                            : (bento.mode === "wifi" && !!(window.wifiDevice && window.wifiDevice.scannerEnabled)))
                        visible: scanning
                        text: I18n.t("network.bento.scanning", "Scanning…")
                        font.family: ThemeBackend.fontFamily
                        font.pixelSize: bento.s(12)
                        color: ThemeBackend.subtext0
                    }
                }

                ListView {
                    id: list
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: bento.s(6)
                    boundsBehavior: Flickable.StopAtBounds
                    visible: window.currentPower
                    model: bento.mode === "eth" ? ethModel : (bento.mode === "bt" ? window.btListModelRef : window.wifiListModelRef)

                    delegate: Rectangle {
                        id: row
                        required property var model
                        readonly property string rowId: model.id || ""
                        readonly property bool isEth: bento.mode === "eth"
                        readonly property bool connected: isEth ? window.isEthConn : false
                        readonly property bool busy: window.connectingId === rowId || !!window.busyTasks[rowId]
                        readonly property bool failed: window.failedId === rowId
                        readonly property int signal: bento.mode === "wifi" ? bento.signalOf(rowId) : 0
                        readonly property int bars: signal >= 67 ? 3 : (signal >= 34 ? 2 : 1)

                        width: ListView.view.width
                        height: visible ? bento.s(62) : 0
                        visible: rowId !== "action_settings"
                        radius: bento.s(18)
                        color: rowMa.containsMouse ? ThemeBackend.surface1 : ThemeBackend.tile
                        Behavior on color { ColorAnimation { duration: 150 } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: bento.s(12)
                            anchors.rightMargin: bento.s(14)
                            spacing: bento.s(12)

                            Rectangle {
                                Layout.preferredWidth: bento.s(38)
                                Layout.preferredHeight: bento.s(38)
                                radius: bento.s(12)
                                color: ThemeBackend.ground

                                // Signal strength as three bars.
                                Row {
                                    visible: bento.mode === "wifi"
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: bento.s(10)
                                    spacing: bento.s(2)
                                    Repeater {
                                        model: 3
                                        Rectangle {
                                            required property int index
                                            anchors.bottom: parent.bottom
                                            width: bento.s(4)
                                            height: bento.s(6 + index * 4)
                                            radius: bento.s(2)
                                            color: index < row.bars ? ThemeBackend.text : ThemeBackend.surface2
                                        }
                                    }
                                }

                                Text {
                                    visible: bento.mode !== "wifi"
                                    anchors.centerIn: parent
                                    text: bento.mode === "eth" ? "󰈀" : bento.btGlyph(row.model.icon || "")
                                    font.family: ThemeBackend.iconFont
                                    font.pixelSize: bento.s(17)
                                    color: ThemeBackend.text
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: bento.s(2)
                                Text {
                                    Layout.fillWidth: true
                                    text: row.model.name || row.rowId
                                    elide: Text.ElideRight
                                    font.family: ThemeBackend.fontFamily
                                    font.pixelSize: bento.s(14)
                                    font.weight: Font.DemiBold
                                    color: ThemeBackend.text
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: {
                                        if (row.isEth) return row.connected ? I18n.t("network.status.connected", "Connected") : I18n.t("network.status.disconnected", "Disconnected");
                                        if (bento.mode === "wifi") {
                                            let parts = [row.model.security || I18n.t("network.status.open", "Open"), row.signal + "%"];
                                            if (row.model.action === "") parts.push(I18n.t("network.bento.saved", "Saved"));
                                            return parts.join(" · ");
                                        }
                                        return row.model.action === "Pair" ? I18n.t("network.bento.new_device", "New device") : I18n.t("network.bento.paired", "Paired");
                                    }
                                    elide: Text.ElideRight
                                    font.family: ThemeBackend.fontFamily
                                    font.pixelSize: bento.s(12)
                                    color: ThemeBackend.subtext0
                                }
                            }

                            Text {
                                text: {
                                    if (row.failed) return I18n.t("network.bento.failed", "Failed");
                                    if (row.busy) return I18n.t("network.bento.connecting", "Connecting…");
                                    if (row.isEth) return row.connected ? I18n.t("network.bento.disconnect", "Disconnect") : I18n.t("network.bento.connect", "Connect");
                                    if (row.model.action === "Pair") return I18n.t("network.bento.pair", "Pair");
                                    return I18n.t("network.bento.connect", "Connect");
                                }
                                font.family: ThemeBackend.fontFamily
                                font.pixelSize: bento.s(12)
                                font.weight: Font.DemiBold
                                color: row.failed ? ThemeBackend.red : ThemeBackend.subtext0
                            }
                        }

                        MouseArea {
                            id: rowMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (row.busy) return;
                                if (row.isEth) {
                                    if (row.connected) window.disconnectDevice(row.rowId);
                                    else window.connectDevice("eth", row.rowId, row.rowId, "");
                                    return;
                                }
                                window.activateNetwork(row.rowId, row.model.ssid || "", row.model.mac || "", row.model.security || "");
                            }
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: !window.currentPower
                }
            }
        }
    }

    ListModel { id: ethModel }

    // The wired interface as the only row of the Ethernet list.
    function syncEth() {
        ethModel.clear();
        if (window.ethPresent && window.ethDeviceName !== "")
            ethModel.append({ id: window.ethDeviceName, name: window.ethDeviceName, ssid: "", mac: "", icon: "", security: "", action: "" });
    }

    Connections {
        target: window
        function onEthDeviceNameChanged() { bento.syncEth(); }
        function onEthPresentChanged() { bento.syncEth(); }
    }

    Component.onCompleted: syncEth()
}
