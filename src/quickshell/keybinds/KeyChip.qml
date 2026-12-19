import QtQuick
import "../"

// One key of a shortcut, drawn like a keycap.
Rectangle {
    id: root

    property var scaleFn: null
    property string label: ""
    property color tint: ThemeBackend.text
    // Bento draws a flat keycap tile in this color.
    property color capColor: ThemeBackend.ground

    readonly property bool bento: ThemeBackend.bento

    function s(v) { return root.scaleFn ? root.scaleFn(v) : Scaler.s(v); }

    implicitHeight: s(bento ? 26 : 24)
    implicitWidth: Math.max(implicitHeight, keyText.implicitWidth + s(14))
    radius: bento ? s(8) : Math.min(s(6), ThemeBackend.borderRadius)
    color: bento ? capColor : Qt.alpha(ThemeBackend.surface1, 0.7)
    border.width: bento ? 0 : 1
    border.color: Qt.alpha(ThemeBackend.surface2, 0.9)

    // The keycap's lower lip.
    Rectangle {
        visible: !root.bento
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: root.s(2)
        radius: root.radius
        color: Qt.alpha(ThemeBackend.crust, 0.35)
    }

    Text {
        id: keyText
        anchors.centerIn: parent
        anchors.verticalCenterOffset: root.bento ? 0 : -root.s(1)
        text: root.label
        font.family: ThemeBackend.fontFamily
        font.pixelSize: root.s(11)
        font.weight: root.bento ? Font.Medium : Font.DemiBold
        color: root.tint
    }
}
