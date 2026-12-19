import QtQuick
import "../"

Item {
    id: root

    readonly property var notes: [
        I18n.t("whatsnew.notes.bento", "Bento, a new interface style: flat tiles, big type and one accent. Choose it in Settings › Theme"),
        I18n.t("whatsnew.notes.bento_everywhere", "In Bento the bar, launcher, panels, dock, widgets and Settings are laid out as tiles"),
        I18n.t("whatsnew.notes.system_usage", "With Bento, the system panel shows CPU, RAM, GPU and temperature at a glance"),
        I18n.t("whatsnew.notes.lock_login", "The lock screen and the login screen follow the style you choose"),
        I18n.t("whatsnew.notes.terminal", "The terminal opens floating in the middle of the screen")
    ]

    implicitHeight: notesColumn.implicitHeight

    Column {
        id: notesColumn
        width: parent.width
        spacing: Scaler.s(10)

        Repeater {
            model: root.notes

            delegate: Row {
                required property string modelData
                width: notesColumn.width
                spacing: Scaler.s(10)
                layoutDirection: I18n.rtl ? Qt.RightToLeft : Qt.LeftToRight

                Rectangle {
                    y: Scaler.s(7)
                    width: Scaler.s(6)
                    height: Scaler.s(6)
                    radius: width / 2
                    color: ThemeBackend.mauve
                }

                Text {
                    width: parent.width - Scaler.s(16)
                    text: modelData
                    color: ThemeBackend.text
                    font.family: ThemeBackend.fontFamily
                    font.pixelSize: Scaler.s(14)
                    wrapMode: Text.WordWrap
                    horizontalAlignment: I18n.rtl ? Text.AlignRight : Text.AlignLeft
                }
            }
        }
    }
}
