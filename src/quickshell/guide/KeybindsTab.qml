import QtQuick
import QtQuick.Layouts
import "../"
import "../reusables"
import "../reusables/buttons"
import "../keybinds"

GuideTab {
    id: keybindsTabRoot

    primaryFlickable: keybindsView.flickable

    onVisibleChanged: {
        if (!visible) keybindsView.closeForm();
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: rootObj.s(8)
        spacing: rootObj.s(12)

        RowLayout {
            layoutDirection: I18n.layoutDirection
            Layout.fillWidth: true
            spacing: rootObj.s(12)

            Text {
                Layout.fillWidth: true
                horizontalAlignment: I18n.textAlignment
                wrapMode: Text.Wrap
                text: I18n.t("guide.keybinds.intro", "Every shortcut of your compositor. Add your own to run a flux action or any command.")
                font.family: ThemeBackend.fontFamily
                font.pixelSize: rootObj.s(12)
                color: ThemeBackend.subtext0
            }

            ClickButton {
                Layout.preferredHeight: rootObj.s(32)
                horizontalPadding: rootObj.s(12)
                buttonText: I18n.t("guide.keybinds.overlay", "Open overlay")
                buttonIcon: "󰌌"
                iconFontSize: rootObj.s(15)
                textFontSize: rootObj.s(11)
                accentColor: Qt.alpha(ThemeBackend.surface1, 0.8)
                textColor: ThemeBackend.text
                cornerRadius: ThemeBackend.borderRadius
                onClicked: ShellRouter.toggle("keybinds")
            }
        }

        KeybindsView {
            id: keybindsView
            Layout.fillWidth: true
            Layout.fillHeight: true
            scaleFn: keybindsTabRoot.rootObj.s
        }
    }
}
