import QtQuick
import "../../"

// Animated flux lines: a bundle of ribbons drifting through a slow field.
// Everything is computed in flow.frag; this item only advances time.
Item {
    id: root

    property color color: "white"
    property color accentColor: root.color
    property real shadowStrength: 0.56
    property bool running: false
    property bool renderStaticFrame: false
    property real unit: 1
    property int lines: 5
    property real speed: 1
    // 0 draws edge to edge; >0 fades the ribbons out over that share of the width
    property real edgeFade: 0

    // Area the ribbons can reach, in item coordinates.
    readonly property real _thickness: 7 * root.unit
    readonly property real _amplitude: Math.min(root.height * 0.22, 120 * root.unit)
    readonly property real _spacing: Math.min(root.height * 0.5 / Math.max(1, root.lines), 34 * root.unit)
    readonly property rect flowRect: {
        const reach = root._amplitude * 1.25 + root._spacing * (root.lines - 1) / 2 + root._thickness * 2;
        const top = Math.max(0, root.height / 2 - reach);
        return Qt.rect(0, top, root.width, Math.min(root.height, root.height / 2 + reach) - top);
    }

    // Start at a random point of the field so two instances never look alike.
    property real time: Math.random() * 600

    FrameAnimation {
        running: root.running && root.visible && root.width > 0 && root.height > 0
        onTriggered: root.time += frameTime * root.speed
    }

    ShaderEffect {
        anchors.fill: parent
        visible: root.running || root.renderStaticFrame

        property vector2d itemSize: Qt.vector2d(width, height)
        property color fillColor: root.color
        property color accentColor: root.accentColor
        property vector4d params: Qt.vector4d(root.time, Math.max(1, Math.min(9, root.lines)), root._thickness, root.shadowStrength)
        property vector4d shape: Qt.vector4d(root._amplitude, root._spacing, Math.max(240, root.width * 0.55), root.edgeFade)

        fragmentShader: "file://" + Caching.fluxDir + "/assets/shaders/widgets/flow.frag.qsb"
    }
}
