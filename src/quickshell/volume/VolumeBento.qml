import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Pipewire
import "../"
import "../reusables"

// Bento layout of the volume popup: output, input and applications as three
// tiles in one scrolling column. The tabs of the Classic layout scroll to them.
Rectangle {
    id: bento
    required property var popup

    function s(v) { return popup.s(v); }

    anchors.fill: parent
    color: ThemeBackend.ground
    radius: s(24)
    clip: true
    opacity: popup.introMain
    scale: 0.97 + 0.03 * popup.introMain

    readonly property PwNode sink: Audio.effectiveSink
    readonly property PwNode source: Audio.effectiveSource
    readonly property int sinkVol: Audio.sinkVolumePercent
    readonly property bool sinkMute: Audio.sinkMuted
    readonly property int sourceVol: Audio.sourceVolumePercent
    readonly property bool sourceMute: Audio.sourceMuted

    function syncTabIndex(idx) {
        let target = idx === 0 ? outputTile : (idx === 1 ? inputTile : appsTile);
        let y = Math.max(0, Math.min(target.y - s(16), flick.contentHeight - flick.height));
        scrollAnim.stop();
        scrollAnim.to = y;
        scrollAnim.start();
    }

    function pokeGlass() {}

    function volumeGlyph(vol, mute) {
        return mute || vol === 0 ? "󰖁" : (vol > 50 ? "󰕾" : "󰖀");
    }

    function deviceGlyph(node) {
        let d = (Audio.getNodeName(node) || "").toLowerCase();
        return (d.indexOf("headset") !== -1 || d.indexOf("headphones") !== -1) ? "󰋎" : "󰓃";
    }

    // A square button with an icon.
    component IconTile : Rectangle {
        id: it
        property string glyph: ""
        property bool on: false
        signal clicked()
        implicitWidth: bento.s(40)
        implicitHeight: bento.s(40)
        radius: bento.s(13)
        color: on ? ThemeBackend.active : (itMa.containsMouse ? ThemeBackend.surface1 : ThemeBackend.ground)
        Behavior on color { ColorAnimation { duration: 150 } }

        Text {
            anchors.centerIn: parent
            text: it.glyph
            font.family: ThemeBackend.iconFont
            font.pixelSize: bento.s(17)
            color: it.on ? ThemeBackend.onActive : ThemeBackend.text
        }

        MouseArea {
            id: itMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: it.clicked()
        }
    }

    component BentoSlider : Draggable {
        property bool muted: false
        property color fill: ThemeBackend.active
        from: 0.0
        to: 100.0
        backgroundColor: ThemeBackend.ground
        accentColor: muted ? ThemeBackend.surface2 : fill
        handleColor: muted ? ThemeBackend.overlay0 : fill
        handleBorderColor: Qt.rgba(0, 0, 0, 0.2)
        showValueBubble: false
    }

    component SectionLabel : Text {
        font.family: ThemeBackend.fontFamily
        font.pixelSize: bento.s(12)
        color: ThemeBackend.subtext0
        elide: Text.ElideRight
    }

    // A device that can be made the default; the default one is the accent tile.
    component DeviceRow : Rectangle {
        id: dev
        required property var modelData
        property bool isInput: false
        readonly property PwNode node: modelData
        readonly property bool isDefault: !!node && node.name === (isInput ? (Audio.defaultSource ? Audio.defaultSource.name : "") : Audio.activeOutputName)
        readonly property int vol: node && node.audio ? Math.round(node.audio.volume * 100) : 0
        readonly property bool mute: node && node.audio ? node.audio.muted : false

        Layout.fillWidth: true
        implicitHeight: bento.s(52)
        radius: bento.s(16)
        color: isDefault ? ThemeBackend.accentBlock : (devMa.containsMouse ? ThemeBackend.surface1 : ThemeBackend.ground)
        Behavior on color { ColorAnimation { duration: 150 } }

        MouseArea {
            id: devMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: dev.isDefault ? Qt.ArrowCursor : Qt.PointingHandCursor
            onClicked: {
                if (dev.isDefault) return;
                if (dev.isInput) Audio.setDefaultInput(dev.node);
                else Audio.setDefaultOutput(dev.node);
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: bento.s(11)
            anchors.rightMargin: bento.s(12)
            spacing: bento.s(10)

            Rectangle {
                Layout.preferredWidth: bento.s(30)
                Layout.preferredHeight: bento.s(30)
                radius: bento.s(10)
                color: dev.isDefault ? ThemeBackend.tile : ThemeBackend.surface1

                Text {
                    anchors.centerIn: parent
                    text: dev.isInput ? "󰍬" : bento.deviceGlyph(dev.node)
                    font.family: ThemeBackend.iconFont
                    font.pixelSize: bento.s(15)
                    color: ThemeBackend.text
                }
            }

            Text {
                Layout.fillWidth: true
                text: Audio.getNodeName(dev.node)
                elide: Text.ElideRight
                font.family: ThemeBackend.fontFamily
                font.pixelSize: bento.s(13)
                font.weight: Font.Medium
                color: ThemeBackend.text
            }

            Text {
                visible: dev.isDefault
                text: I18n.t("volumepopup.bento.in_use", "In use")
                font.family: ThemeBackend.fontFamily
                font.pixelSize: bento.s(12)
                font.weight: Font.DemiBold
                color: ThemeBackend.text
            }

            // Other devices keep their own volume.
            BentoSlider {
                visible: !dev.isDefault
                Layout.preferredWidth: bento.s(86)
                Layout.preferredHeight: bento.s(14)
                cornerRadius: bento.s(7)
                handleSize: bento.s(16)
                backgroundColor: ThemeBackend.tile
                muted: dev.mute
                value: dev.vol
                onMoved: (val) => Audio.setVolumeAndUnmute(dev.node, Math.max(0, Math.min(100, Math.round(val))), false)
            }
        }
    }

    NumberAnimation {
        id: scrollAnim
        target: flick
        property: "contentY"
        duration: 400
        easing.type: Easing.OutCubic
    }

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: col.implicitHeight + bento.s(32)
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: col
            x: bento.s(16)
            y: bento.s(16)
            width: flick.width - bento.s(32)
            spacing: bento.s(10)

            Text {
                text: I18n.t("volumepopup.bento.title", "Sound")
                font.family: ThemeBackend.fontFamily
                font.pixelSize: bento.s(24)
                font.weight: Font.DemiBold
                color: ThemeBackend.text
            }

            // Output.
            Rectangle {
                id: outputTile
                Layout.fillWidth: true
                implicitHeight: outCol.implicitHeight + bento.s(32)
                radius: bento.s(24)
                color: ThemeBackend.tile

                ColumnLayout {
                    id: outCol
                    anchors.fill: parent
                    anchors.margins: bento.s(16)
                    spacing: bento.s(12)

                    RowLayout {
                        Layout.fillWidth: true
                        SectionLabel {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignBottom
                            text: I18n.t("volumepopup.bento.output", "Output")
                        }
                        Row {
                            Layout.alignment: Qt.AlignBottom
                            Text {
                                id: bigVol
                                text: bento.sink ? bento.sinkVol : "—"
                                font.family: ThemeBackend.fontFamily
                                font.pixelSize: bento.s(40)
                                font.weight: Font.DemiBold
                                color: bento.sinkMute ? ThemeBackend.subtext0 : ThemeBackend.text
                            }
                            Text {
                                visible: !!bento.sink
                                anchors.baseline: bigVol.baseline
                                text: "%"
                                font.family: ThemeBackend.fontFamily
                                font.pixelSize: bento.s(18)
                                font.weight: Font.DemiBold
                                color: bigVol.color
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: bento.s(8)

                        BentoSlider {
                            Layout.fillWidth: true
                            Layout.preferredHeight: bento.s(40)
                            cornerRadius: bento.s(14)
                            handleSize: bento.s(40)
                            muted: bento.sinkMute
                            value: bento.sinkVol
                            enabled: !!bento.sink
                            onMoved: (val) => Audio.setVolumeAndUnmute(bento.sink, Math.max(0, Math.min(100, Math.round(val))), false)
                        }

                        IconTile {
                            glyph: bento.volumeGlyph(bento.sinkVol, bento.sinkMute)
                            on: bento.sinkMute
                            onClicked: Audio.toggleMute(bento.sink)
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: bento.s(6)
                        visible: Audio.outputs.length > 0
                        Repeater {
                            model: Audio.outputs
                            delegate: DeviceRow {}
                        }
                    }
                }
            }

            // Input.
            Rectangle {
                id: inputTile
                Layout.fillWidth: true
                implicitHeight: inCol.implicitHeight + bento.s(32)
                radius: bento.s(24)
                color: ThemeBackend.tile

                ColumnLayout {
                    id: inCol
                    anchors.fill: parent
                    anchors.margins: bento.s(16)
                    spacing: bento.s(10)

                    RowLayout {
                        Layout.fillWidth: true
                        SectionLabel {
                            Layout.fillWidth: true
                            text: bento.source
                                ? I18n.t("volumepopup.bento.input", "Input") + " · " + Audio.getNodeName(bento.source)
                                : I18n.t("volumepopup.bento.input", "Input") + " · " + I18n.t("volumepopup.no_device", "No device")
                        }
                        Text {
                            text: bento.sourceVol + "%"
                            visible: !!bento.source
                            font.family: ThemeBackend.fontFamily
                            font.pixelSize: bento.s(13)
                            font.weight: Font.DemiBold
                            color: ThemeBackend.text
                        }
                        IconTile {
                            implicitWidth: bento.s(36)
                            implicitHeight: bento.s(36)
                            radius: bento.s(12)
                            glyph: bento.sourceMute ? "󰍭" : "󰍬"
                            on: bento.sourceMute
                            onClicked: Audio.toggleMute(bento.source)
                        }
                    }

                    BentoSlider {
                        Layout.fillWidth: true
                        Layout.preferredHeight: bento.s(28)
                        cornerRadius: bento.s(12)
                        handleSize: bento.s(28)
                        fill: ThemeBackend.block2
                        muted: bento.sourceMute
                        value: bento.sourceVol
                        enabled: !!bento.source
                        onMoved: (val) => Audio.setVolumeAndUnmute(bento.source, Math.max(0, Math.min(100, Math.round(val))), false)
                    }

                    // With more than one microphone, pick the default here.
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: bento.s(6)
                        visible: Audio.inputs.length > 1
                        Repeater {
                            model: Audio.inputs.length > 1 ? Audio.inputs : []
                            delegate: DeviceRow { isInput: true }
                        }
                    }
                }
            }

            // Applications.
            Rectangle {
                id: appsTile
                Layout.fillWidth: true
                implicitHeight: appsCol.implicitHeight + bento.s(32)
                radius: bento.s(24)
                color: ThemeBackend.tile

                ColumnLayout {
                    id: appsCol
                    anchors.fill: parent
                    anchors.margins: bento.s(16)
                    spacing: bento.s(14)

                    SectionLabel {
                        Layout.fillWidth: true
                        text: I18n.t("volumepopup.bento.apps", "Applications")
                    }

                    Text {
                        visible: Audio.apps.length === 0
                        text: I18n.t("volumepopup.no_active_streams", "No active streams")
                        font.family: ThemeBackend.fontFamily
                        font.pixelSize: bento.s(13)
                        color: ThemeBackend.subtext0
                    }

                    Repeater {
                        model: Audio.apps

                        delegate: RowLayout {
                            id: app
                            required property var modelData
                            required property int index
                            readonly property PwNode node: modelData
                            readonly property int vol: node && node.audio ? Math.round(node.audio.volume * 100) : 0
                            readonly property bool mute: node && node.audio ? node.audio.muted : false
                            Layout.fillWidth: true
                            spacing: bento.s(12)

                            // The chip mutes the stream.
                            IconTile {
                                implicitWidth: bento.s(34)
                                implicitHeight: bento.s(34)
                                radius: bento.s(11)
                                color: app.mute ? ThemeBackend.surface2 : [ThemeBackend.block3, ThemeBackend.block2, ThemeBackend.surface1][app.index % 3]
                                glyph: app.mute ? "󰖁" : "󰎆"
                                onClicked: Audio.toggleMute(app.node)
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: bento.s(6)

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        Layout.fillWidth: true
                                        text: Audio.getNodeAppName(app.node)
                                        elide: Text.ElideRight
                                        font.family: ThemeBackend.fontFamily
                                        font.pixelSize: bento.s(13)
                                        font.weight: Font.DemiBold
                                        color: ThemeBackend.text
                                    }
                                    Text {
                                        text: app.vol + "%"
                                        font.family: ThemeBackend.fontFamily
                                        font.pixelSize: bento.s(13)
                                        color: ThemeBackend.text
                                    }
                                }

                                BentoSlider {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: bento.s(10)
                                    cornerRadius: bento.s(5)
                                    handleSize: bento.s(16)
                                    muted: app.mute
                                    value: app.vol
                                    onMoved: (val) => Audio.setVolumeAndUnmute(app.node, Math.max(0, Math.min(100, Math.round(val))), false)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
