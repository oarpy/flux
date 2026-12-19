import QtQuick
import QtQuick.Layouts
import "../"
import "../reusables"
import "../reusables/buttons"

// The keybindings overlay: `fluxsh msg toggle keybinds`.
HostedPanel {
    id: window

    handlesEscape: true
    property real intro: 0

    function handleEscape() {
        if (bodyLoader.item && bodyLoader.item.view.handleEscape()) return true;
        window.dismissRequested();
        return true;
    }

    function startExit(onFinished) {
        introAnim.stop();
        exitCallback = onFinished;
        if (!window.visible) {
            window.finishExit();
            return;
        }
        exitAnim.restart();
    }

    onVisibleChanged: {
        if (visible) {
            exitAnim.stop();
            window.intro = 0;
            introAnim.restart();
            Qt.callLater(function() { if (bodyLoader.item) bodyLoader.item.view.focusSearch(); });
        } else {
            introAnim.stop();
            exitAnim.stop();
            window.intro = 0;
        }
    }

    NumberAnimation { id: introAnim; target: window; property: "intro"; from: 0; to: 1; duration: 500; easing.type: Easing.OutExpo }

    SequentialAnimation {
        id: exitAnim
        NumberAnimation { target: window; property: "intro"; to: 0; duration: 150; easing.type: Easing.InQuart }
        ScriptAction { script: window.finishExit() }
    }

    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Escape) {
            window.handleEscape();
            event.accepted = true;
        } else if (event.key === Qt.Key_F && (event.modifiers & Qt.ControlModifier)) {
            if (bodyLoader.item) bodyLoader.item.view.focusSearch();
            event.accepted = true;
        }
    }

    Loader {
        id: bodyLoader
        anchors.fill: parent
        active: window.visible
        sourceComponent: Item {
            property alias view: keybindsView
            anchors.fill: parent
            scale: 0.96 + 0.04 * window.intro
            opacity: window.intro
            transform: Translate { y: window.s(16) * (1 - window.intro) }

            Rectangle {
                anchors.fill: parent
                radius: ThemeBackend.bento ? window.s(28) : ThemeBackend.borderRadius
                color: ThemeBackend.bento ? ThemeBackend.ground : Qt.alpha(ThemeBackend.base, ThemeBackend.elementOpacity)
                border.width: ThemeBackend.bento ? 0 : 1
                border.color: Qt.alpha(ThemeBackend.surface1, 0.6)
                clip: true

                WallpaperBlur {
                    z: -1
                    anchors.fill: parent
                    surfaceEnabled: window.visible
                    topLeftRadius: parent.radius
                    topRightRadius: parent.radius
                    bottomLeftRadius: parent.radius
                    bottomRightRadius: parent.radius
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: window.s(ThemeBackend.bento ? 24 : 20)
                    spacing: window.s(ThemeBackend.bento ? 16 : 14)

                    RowLayout {
                        layoutDirection: I18n.layoutDirection
                        Layout.fillWidth: true
                        spacing: window.s(12)

                        Text {
                            visible: !ThemeBackend.bento
                            text: "󰌌"
                            font.family: ThemeBackend.iconFont
                            font.pixelSize: window.s(22)
                            color: ThemeBackend.mauve
                        }

                        // Bento: the icon in a chip.
                        Rectangle {
                            visible: ThemeBackend.bento
                            Layout.preferredWidth: window.s(40)
                            Layout.preferredHeight: window.s(40)
                            radius: window.s(13)
                            color: ThemeBackend.accentBlock

                            Text {
                                anchors.centerIn: parent
                                text: "󰌌"
                                font.family: ThemeBackend.iconFont
                                font.pixelSize: window.s(20)
                                color: ThemeBackend.text
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            horizontalAlignment: I18n.textAlignment
                            text: I18n.t("guide.tabs.keybinds", "Keybindings")
                            font.family: ThemeBackend.fontFamily
                            font.pixelSize: window.s(ThemeBackend.bento ? 26 : 17)
                            font.bold: !ThemeBackend.bento
                            font.weight: ThemeBackend.bento ? Font.DemiBold : Font.Bold
                            color: ThemeBackend.text
                        }

                        IconButton {
                            size: window.s(ThemeBackend.bento ? 40 : 32)
                            Layout.preferredWidth: window.s(ThemeBackend.bento ? 40 : 32)
                            Layout.preferredHeight: window.s(ThemeBackend.bento ? 40 : 32)
                            cornerRadius: ThemeBackend.bento ? window.s(13) : ThemeBackend.borderRadius
                            buttonIcon: "󰒓"
                            iconFontSize: window.s(15)
                            glassShadow: 0
                            accentColor: ThemeBackend.bento ? ThemeBackend.tile : Qt.alpha(ThemeBackend.surface0, 0.7)
                            textColor: ThemeBackend.text
                            onClicked: ShellRouter.open("settings", "keybinds")
                        }

                        IconButton {
                            size: window.s(ThemeBackend.bento ? 40 : 32)
                            Layout.preferredWidth: window.s(ThemeBackend.bento ? 40 : 32)
                            Layout.preferredHeight: window.s(ThemeBackend.bento ? 40 : 32)
                            cornerRadius: ThemeBackend.bento ? window.s(13) : ThemeBackend.borderRadius
                            buttonIcon: "󰅖"
                            iconFontSize: window.s(15)
                            glassShadow: 0
                            accentColor: ThemeBackend.bento ? ThemeBackend.tile : Qt.alpha(ThemeBackend.surface0, 0.7)
                            textColor: ThemeBackend.text
                            onClicked: window.dismissRequested()
                        }
                    }

                    KeybindsView {
                        id: keybindsView
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        scaleFn: window.s
                    }
                }
            }
        }
    }
}
