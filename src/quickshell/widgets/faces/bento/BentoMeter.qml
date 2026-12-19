import QtQuick
import "../../../"

// Bento: a flat bar, the track on the ground and the value in the active color.
Rectangle {
    id: meter
    property real value: 0
    property color fillColor: ThemeBackend.active

    radius: height / 2
    color: ThemeBackend.ground

    Rectangle {
        width: Math.max(parent.height, parent.width * Math.max(0, Math.min(1, meter.value)))
        visible: meter.value > 0.001
        height: parent.height
        radius: parent.radius
        color: meter.fillColor
    }
}
