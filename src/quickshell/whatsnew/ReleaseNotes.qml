import QtQuick
import "../"

Item {
    id: root

    readonly property var notes: [
        I18n.t("whatsnew.notes.login_screen", "The login screen shows your wallpaper and colors, from the very first boot"),
        I18n.t("whatsnew.notes.shortcuts", "New shortcuts: Super+Space for the launcher, Super+Shift+B for the browser, Super+Escape for the system panel"),
        I18n.t("whatsnew.notes.borders", "A thin border in your wallpaper's color marks the active window"),
        I18n.t("whatsnew.notes.user_config", "A config file of your own in every compositor, kept when you reinstall"),
        I18n.t("whatsnew.notes.bash", "Bash comes with oh-my-bash and suggestions as you type")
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
