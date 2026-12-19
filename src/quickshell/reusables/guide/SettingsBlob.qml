import QtQuick
import QtQuick.Layouts
import "../../"
import "../"

Rectangle {
    id: root
    Layout.fillWidth: true

    readonly property bool isSettingsBlob: true

    // Bento: a section is an opaque tile with a bigger radius and some inner padding.
    readonly property real bentoPad: ThemeBackend.bento ? Scaler.s(6) : 0

    property real cornerRadius: ThemeBackend.bento ? Scaler.s(24) : ThemeBackend.borderRadius
    property color baseColor: ThemeBackend.bento ? ThemeBackend.tile : Qt.alpha(ThemeBackend.surface0, 0.4)

    default property alias content: blobCol.data

    radius: root.cornerRadius
    color: blobGlass.active ? "transparent" : root.baseColor
    clip: true

    implicitHeight: blobCol.implicitHeight + root.bentoPad * 2
    Layout.preferredHeight: implicitHeight

    GlassFill {
        id: blobGlass
        anchors.fill: parent
        radius: root.cornerRadius
        tintColor: ThemeBackend.surface0
        tintAmount: 0.26
    }

    ColumnLayout {
        id: blobCol
        readonly property bool isBlobColumn: true
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: root.bentoPad
        spacing: 0
    }
}
