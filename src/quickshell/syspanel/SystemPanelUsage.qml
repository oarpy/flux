import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../"
import "../reusables"

// Bento: a row of tiles with CPU, RAM and GPU use and the CPU temperature.
RowLayout {
    id: usageRow
    required property var panel

    readonly property bool watching: panel.visible && visible

    Layout.fillWidth: true
    Layout.minimumHeight: panel.s(80)
    Layout.preferredHeight: panel.s(80)
    Layout.maximumHeight: panel.s(80)
    spacing: panel.s(6)
    opacity: panel.introTop
    transform: Translate { x: (panel.isLeftAnchored ? -panel.rowSlideDistance : panel.rowSlideDistance) * (1.0 - panel.introTop) }

    SubscriptionGate {
        target: SysData
        wanted: usageRow.watching
    }

    // The GPU's use, from the kernel's amdgpu counter. With several GPUs, the
    // busiest one counts; -1 means no GPU reports it (NVIDIA, for one).
    property int gpuPercent: -1

    Process {
        id: gpuProc
        command: ["sh", "-c", "cat /sys/class/drm/card*/device/gpu_busy_percent 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                let best = -1;
                let lines = (this.text || "").split("\n");
                for (let i = 0; i < lines.length; i++) {
                    let v = parseInt(lines[i], 10);
                    if (!isNaN(v) && v > best) best = v;
                }
                usageRow.gpuPercent = best;
            }
        }
    }

    Timer {
        interval: 2000
        repeat: true
        triggeredOnStart: true
        running: usageRow.watching
        onTriggered: if (!gpuProc.running) gpuProc.running = true
    }

    component UsageTile : Rectangle {
        id: tile
        property string title: ""
        property string valueText: ""
        property real fraction: -1
        property string note: ""
        property bool accent: false

        Layout.fillWidth: true
        Layout.fillHeight: true
        radius: usageRow.panel.cardRadius
        color: accent ? ThemeBackend.accentBlock : ThemeBackend.tile

        Column {
            anchors.fill: parent
            anchors.margins: usageRow.panel.s(10)
            spacing: usageRow.panel.s(4)

            Text {
                text: tile.title
                font.family: ThemeBackend.fontFamily
                font.pixelSize: usageRow.panel.s(11)
                color: tile.accent ? ThemeBackend.text : ThemeBackend.subtext0
            }

            Text {
                text: tile.valueText
                font.family: ThemeBackend.fontFamily
                font.pixelSize: usageRow.panel.s(20)
                font.weight: Font.DemiBold
                color: ThemeBackend.text
            }

            Rectangle {
                visible: tile.fraction >= 0
                width: parent.width
                height: usageRow.panel.s(5)
                radius: height / 2
                color: ThemeBackend.ground

                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, tile.fraction))
                    height: parent.height
                    radius: parent.radius
                    color: ThemeBackend.active
                    Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
                }
            }

            Text {
                visible: tile.fraction < 0 && tile.note !== ""
                text: tile.note
                font.family: ThemeBackend.fontFamily
                font.pixelSize: usageRow.panel.s(11)
                color: ThemeBackend.text
            }
        }
    }

    UsageTile {
        title: I18n.t("syspanel.usage.cpu", "CPU")
        valueText: SysData.cpu + "%"
        fraction: SysData.cpu / 100
    }

    UsageTile {
        title: I18n.t("syspanel.usage.ram", "RAM")
        valueText: SysData.ramPercent + "%"
        fraction: SysData.ramPercent / 100
    }

    UsageTile {
        title: I18n.t("syspanel.usage.gpu", "GPU")
        valueText: usageRow.gpuPercent >= 0 ? usageRow.gpuPercent + "%" : "—"
        fraction: usageRow.gpuPercent >= 0 ? usageRow.gpuPercent / 100 : 0
    }

    UsageTile {
        accent: true
        title: I18n.t("syspanel.usage.temp", "Temp.")
        valueText: SysData.temp + "°"
        note: SysData.temp >= 85 ? I18n.t("syspanel.usage.hot", "hot") : I18n.t("syspanel.usage.normal", "normal")
    }
}
