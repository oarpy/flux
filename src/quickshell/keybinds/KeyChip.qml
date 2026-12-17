import QtQuick
import "../"

// One key of a shortcut, drawn like a keycap.
Rectangle {
    id: root

    property var scaleFn: null
    property string label: ""
    property color tint: ThemeBackend.text

    function s(v) { return root.scaleFn ? root.scaleFn(v) : Scaler.s(v); }

    implicitHeight: s(24)
    implicitWidth: Math.max(implicitHeight, keyText.implicitWidth + s(14))
    radius: Math.min(s(6), ThemeBackend.borderRadius)
    color: Qt.alpha(ThemeBackend.surface1, 0.7)
    border.width: 1
    border.color: Qt.alpha(ThemeBackend.surface2, 0.9)

    // The keycap's lower lip.
    Rectangle {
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
        anchors.verticalCenterOffset: -root.s(1)
        text: root.label
        font.family: ThemeBackend.fontFamily
        font.pixelSize: root.s(11)
        font.weight: Font.DemiBold
        color: root.tint
    }
}
