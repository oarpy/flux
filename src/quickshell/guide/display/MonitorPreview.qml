import QtQuick
import QtQuick.Layouts
import "../../"

// A drawing of the monitor at its real aspect (portrait when rotated), with
// the model, size, current mode and what the panel supports.
RowLayout {
    id: root
    required property var rootObj
    required property var mon

    readonly property bool rotated: (mon.transform || 0) % 2 === 1
    readonly property real aspect: {
        let w = mon.width || 16;
        let h = mon.height || 9;
        return rotated ? h / w : w / h;
    }
    readonly property string title: (mon.model && mon.model !== "") ? mon.model : mon.name
    readonly property string subtitle: {
        let parts = [];
        if (mon.make) parts.push(mon.make);
        parts.push(mon.name);
        return parts.join(" • ");
    }

    spacing: rootObj.s(16)

    Item {
        id: drawing
        readonly property real boxW: rootObj.s(170)
        readonly property real boxH: rootObj.s(104)
        readonly property real screenW: Math.min(boxW, boxH * root.aspect)
        readonly property real screenH: screenW / root.aspect
        Layout.preferredWidth: boxW
        Layout.preferredHeight: boxH + rootObj.s(16)
        Layout.alignment: Qt.AlignVCenter

        Rectangle {
            id: bezel
            width: drawing.screenW
            height: drawing.screenH
            anchors.horizontalCenter: parent.horizontalCenter
            y: drawing.boxH - height
            radius: rootObj.s(6)
            color: ThemeBackend.crust
            border.width: rootObj.s(1)
            border.color: Qt.alpha(ThemeBackend.surface2, 0.6)

            Behavior on width { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
            Behavior on height { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }

            Rectangle {
                anchors.fill: parent
                anchors.margins: rootObj.s(4)
                radius: rootObj.s(3)
                opacity: root.mon.active === false ? 0.25 : 1.0
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: Qt.alpha(ThemeBackend.mauve, 0.55) }
                    GradientStop { position: 1.0; color: Qt.alpha(ThemeBackend.blue, 0.35) }
                }

                Column {
                    anchors.centerIn: parent
                    spacing: rootObj.s(1)

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.mon.active === false ? I18n.t("guide.display.preview.off", "Off") : ((root.rotated ? root.mon.height : root.mon.width) + " × " + (root.rotated ? root.mon.width : root.mon.height))
                        font.family: ThemeBackend.fontFamily
                        font.pixelSize: rootObj.s(11)
                        font.bold: true
                        color: ThemeBackend.text
                    }
                    Text {
                        visible: root.mon.active !== false
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.mon.framerate + " Hz"
                        font.family: ThemeBackend.fontFamily
                        font.pixelSize: rootObj.s(10)
                        color: ThemeBackend.subtext1
                    }
                }
            }
        }

        // Stand
        Rectangle {
            width: rootObj.s(6)
            height: rootObj.s(10)
            anchors.horizontalCenter: bezel.horizontalCenter
            anchors.top: bezel.bottom
            color: ThemeBackend.surface2
        }
        Rectangle {
            width: Math.min(bezel.width * 0.4, rootObj.s(56))
            height: rootObj.s(4)
            radius: height / 2
            anchors.horizontalCenter: bezel.horizontalCenter
            anchors.top: bezel.bottom
            anchors.topMargin: rootObj.s(10)
            color: ThemeBackend.surface2
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        spacing: rootObj.s(4)

        Text {
            Layout.fillWidth: true
            text: root.title
            elide: Text.ElideRight
            font.family: ThemeBackend.fontFamily
            font.pixelSize: rootObj.s(16)
            font.bold: true
            color: ThemeBackend.text
        }

        Text {
            Layout.fillWidth: true
            text: root.subtitle
            elide: Text.ElideRight
            font.family: ThemeBackend.fontFamily
            font.pixelSize: rootObj.s(11)
            color: ThemeBackend.subtext0
        }

        Text {
            Layout.fillWidth: true
            text: {
                let parts = [];
                if (root.mon.diagonal) parts.push(root.mon.diagonal.toFixed(0) + "″");
                parts.push(root.mon.width + " × " + root.mon.height);
                parts.push(root.mon.framerate + " Hz");
                parts.push(I18n.t("guide.display.preview.scale", "Scale") + " " + Number(root.mon.scale).toFixed(2).replace(/0+$/, "").replace(/\.$/, ""));
                return parts.join("  •  ");
            }
            elide: Text.ElideRight
            font.family: ThemeBackend.fontFamily
            font.pixelSize: rootObj.s(12)
            color: ThemeBackend.subtext1
        }

        Flow {
            Layout.fillWidth: true
            Layout.topMargin: rootObj.s(4)
            spacing: rootObj.s(6)

            Repeater {
                model: [
                    { label: "HDR", supported: !!(root.mon.caps && root.mon.caps.hdr), on: root.mon.cm === "hdr" || root.mon.cm === "hdredid" },
                    { label: "VRR", supported: !!(root.mon.caps && root.mon.caps.vrr), on: (root.mon.vrr || 0) > 0 },
                    { label: I18n.t("guide.display.preview.wide", "Wide color"), supported: !!(root.mon.caps && root.mon.caps.wide), on: root.mon.cm === "wide" || root.mon.cm === "hdr" || root.mon.cm === "hdredid" },
                    { label: "10-bit", supported: true, on: root.mon.bitdepth === 10 }
                ]
                delegate: Rectangle {
                    required property var modelData
                    visible: modelData.supported
                    height: rootObj.s(20)
                    width: chipText.implicitWidth + rootObj.s(16)
                    radius: height / 2
                    color: modelData.on ? ThemeBackend.mauve : Qt.alpha(ThemeBackend.surface1, 0.5)
                    border.width: modelData.on ? 0 : rootObj.s(1)
                    border.color: Qt.alpha(ThemeBackend.surface2, 0.6)

                    Behavior on color { ColorAnimation { duration: 200 } }

                    Text {
                        id: chipText
                        anchors.centerIn: parent
                        text: modelData.label
                        font.family: ThemeBackend.fontFamily
                        font.pixelSize: rootObj.s(10)
                        font.bold: modelData.on
                        color: modelData.on ? ThemeBackend.crust : ThemeBackend.subtext0
                    }
                }
            }
        }
    }
}
