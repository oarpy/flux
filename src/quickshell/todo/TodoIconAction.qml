import QtQuick
import "../"

Rectangle {
    id: root

    property string glyph: ""
    property string tip: ""
    property real size: 32
    property color glyphColor: ThemeBackend.subtext0
    property color hoverColor: ThemeBackend.text
    property color hoverFill: Qt.alpha(ThemeBackend.surface2, 0.6)

    signal activated()

    implicitWidth: size
    implicitHeight: size
    width: size
    height: size
    color: hoverArea.containsMouse ? root.hoverFill : "transparent"
    Behavior on color { ColorAnimation { duration: 120 } }

    Accessible.role: Accessible.Button
    Accessible.name: root.tip

    Text {
        anchors.centerIn: parent
        text: root.glyph
        font.family: ThemeBackend.iconFont
        font.pixelSize: Math.round(root.size * 0.5)
        color: hoverArea.containsMouse ? root.hoverColor : root.glyphColor
        Behavior on color { ColorAnimation { duration: 120 } }
    }

    MouseArea {
        id: hoverArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            if (typeof Sounds !== "undefined") Sounds.playSfx("reusables/iconbutton/click.wav");
            root.activated();
        }
    }
}
