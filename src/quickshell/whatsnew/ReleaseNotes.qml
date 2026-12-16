import QtQuick
import "../"

Item {
    id: root

    readonly property var notes: [
        I18n.t("whatsnew.notes.identity", "New Flux identity: a wordmark written in one continuous stroke"),
        I18n.t("whatsnew.notes.flow_widget", "Flow widget: animated lines that drift across your desktop"),
        I18n.t("whatsnew.notes.installer", "New installer for Arch Linux and its derivatives"),
        I18n.t("whatsnew.notes.cli", "The command-line client is now fluxsh")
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
