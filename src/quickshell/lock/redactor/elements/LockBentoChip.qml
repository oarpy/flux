import QtQuick
import "../../../"

// Bento face of the user and lock-status pills: a tile with a colored icon chip and its label.
Item {
    id: chip

    property bool plain: false
    property string icon: ""
    property string label: ""
    property color chipColor: ThemeBackend.accentBlock
    property color iconColor: ThemeBackend.text
    property color textColor: ThemeBackend.text

    signal clicked()

    Rectangle {
        anchors.fill: parent
        radius: Math.min(Scaler.s(16), height / 2)
        color: chip.plain ? "transparent" : (ma.containsMouse ? ThemeBackend.surface1 : ThemeBackend.tile)
        Behavior on color { ColorAnimation { duration: 150 } }
    }

    Row {
        anchors.left: parent.left
        anchors.leftMargin: chip.plain ? 0 : Math.round((chip.height - iconBox.height) / 2)
        anchors.right: parent.right
        anchors.rightMargin: Scaler.s(12)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Scaler.s(10)

        Rectangle {
            id: iconBox
            width: Math.round(chip.height * 0.68)
            height: width
            radius: Math.round(width * 0.34)
            color: chip.chipColor

            Text {
                anchors.centerIn: parent
                text: chip.icon
                font.family: ThemeBackend.iconFont
                font.pixelSize: Math.round(iconBox.height * 0.52)
                color: chip.iconColor
            }
        }

        Text {
            width: parent.width - iconBox.width - parent.spacing
            anchors.verticalCenter: parent.verticalCenter
            text: chip.label
            elide: Text.ElideRight
            font.family: ThemeBackend.fontFamily
            font.pixelSize: Scaler.s(13)
            font.weight: Font.DemiBold
            color: chip.textColor
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: chip.clicked()
    }
}
