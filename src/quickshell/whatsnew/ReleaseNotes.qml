import QtQuick
import "../"

Item {
    id: root

    readonly property var notes: [
        I18n.t("whatsnew.notes.keybindings", "Settings › Keybindings and a Super+/ cheat sheet: search every shortcut and add your own"),
        I18n.t("whatsnew.notes.tasks", "Task list panel, also from fluxsh msg toggle todo"),
        I18n.t("whatsnew.notes.display", "Monitor modes, VRR and HDR in Settings › Display, applied live with Keep or Revert"),
        I18n.t("whatsnew.notes.packages", "Packages tab in the launcher to search and install from the official repositories and the AUR"),
        I18n.t("whatsnew.notes.wallhalla", "Browse Wallhalla wallpapers from the picker")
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
