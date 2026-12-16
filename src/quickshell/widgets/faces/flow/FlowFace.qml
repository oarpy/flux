import QtQuick
import "../../../reusables"
import "../../../"

Item {
    id: root
    anchors.fill: parent
    clip: true

    property bool previewMode: false
    property string widgetId: ""
    readonly property bool inputPassthrough: true
    readonly property Item inputItem: hitArea
    property int flowLines: 5
    property real flowSpeed: 1

    property real minWidth: root.previewMode ? 50 : Math.round(Screen.width * Math.SQRT1_2 / 2)
    property real minHeight: root.previewMode ? 50 : Math.round(Screen.height * Math.SQRT1_2 / 2)
    property real maxWidth: 99999
    property real maxHeight: 99999
    property real minAspect: 0
    property real maxAspect: 99999

    // Only the band the ribbons travel through takes input; the rest of the
    // widget lets clicks reach the desktop.
    Item {
        id: hitArea
        x: flow.flowRect.x
        y: flow.flowRect.y
        width: flow.flowRect.width
        height: flow.flowRect.height
    }

    FluxField {
        id: flow
        anchors.fill: parent
        running: root.visible && !root.previewMode
        renderStaticFrame: root.previewMode
        lines: root.flowLines
        speed: root.flowSpeed
        edgeFade: 0.12
        unit: root.previewMode ? Math.min(1, Math.min(root.width, root.height) / 360) : 1
        color: Festive.decorations ? Festive.green : ThemeBackend.primary
        accentColor: Festive.decorations ? Festive.red : ThemeBackend.mauve
        shadowStrength: (0.299 * ThemeBackend.base.r + 0.587 * ThemeBackend.base.g + 0.114 * ThemeBackend.base.b) < 0.5 ? 0.56 : 0.36
    }
}
