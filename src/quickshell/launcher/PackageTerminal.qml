import QtQuick
import QtQuick.Layouts
import Quickshell
import "../"
import "../reusables"

// Embedded terminal for the Packages tab: shows the install output from
// PackageInstaller and asks for the sudo password in a masked field.
Item {
    id: root

    required property var host
    property alias passwordField: passwordInput
    function s(v) { return root.host.s(v); }

    readonly property bool running: PackageInstaller.running
    readonly property bool awaiting: PackageInstaller.awaitingPassword
    readonly property color accent: Festive.decorations ? Festive.gold : ThemeBackend.mauve

    signal backRequested()

    function focusInput() {
        if (root.awaiting) passwordInput.forceInputFocus();
        else outputView.forceActiveFocus();
    }

    function tr(key, fallback, args) {
        if (typeof I18n === "undefined") return fallback;
        if (args) {
            let t = I18n.t(key, args);
            return t === key ? fallback : t;
        }
        return I18n.t(key, fallback);
    }

    onAwaitingChanged: {
        if (root.awaiting && root.visible) passwordInput.forceInputFocus();
    }
    onVisibleChanged: {
        if (root.visible) Qt.callLater(root.focusInput);
    }

    Connections {
        target: PackageInstaller
        function onAwaitingPasswordChanged() {
            if (PackageInstaller.awaitingPassword && PackageInstaller.passwordRetry) passwordInput.markError();
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: root.s(8)

        RowLayout {
            Layout.fillWidth: true
            layoutDirection: I18n.layoutDirection
            spacing: root.s(8)

            Text {
                text: root.running ? "󰏔" : (PackageInstaller.succeeded ? "󰄬" : "󰅖")
                font.family: ThemeBackend.iconFont
                font.pixelSize: root.s(16)
                color: root.running ? root.accent : (PackageInstaller.succeeded ? ThemeBackend.green : ThemeBackend.red)
            }

            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                horizontalAlignment: I18n.textAlignment
                font.family: ThemeBackend.fontFamily
                font.pixelSize: root.s(12)
                font.weight: Font.Bold
                color: ThemeBackend.text
                text: {
                    let _lang = (typeof I18n !== "undefined") ? I18n.currentLang : "";
                    let n = PackageInstaller.packageName;
                    if (root.running) {
                        if (PackageInstaller.cancelRequested) return root.tr("applauncher.packages.cancelling", "Cancelling…");
                        return root.tr("applauncher.packages.installing", "Installing " + n, { name: n });
                    }
                    if (PackageInstaller.succeeded) return root.tr("applauncher.packages.installed_ok", n + " installed", { name: n });
                    return root.tr("applauncher.packages.install_failed", "Could not install " + n + " (exit code " + PackageInstaller.exitCode + ")",
                                   { name: n, code: PackageInstaller.exitCode });
                }
            }

            Rectangle {
                Layout.preferredHeight: root.s(18)
                Layout.preferredWidth: sourceLabel.implicitWidth + root.s(14)
                radius: height / 2
                color: Qt.alpha(PackageInstaller.packageSource === "aur" ? ThemeBackend.peach : ThemeBackend.blue, 0.18)
                Text {
                    id: sourceLabel
                    anchors.centerIn: parent
                    text: PackageInstaller.packageSource === "aur"
                          ? root.tr("applauncher.packages.badge_aur", "AUR")
                          : root.tr("applauncher.packages.badge_official", "Official")
                    font.family: ThemeBackend.fontFamily
                    font.pixelSize: root.s(9)
                    font.weight: Font.Bold
                    color: PackageInstaller.packageSource === "aur" ? ThemeBackend.peach : ThemeBackend.blue
                }
            }

            ClickButton {
                Layout.preferredHeight: root.s(26)
                buttonText: root.running
                            ? root.tr("applauncher.packages.cancel", "Cancel")
                            : root.tr("applauncher.packages.back", "Back to results")
                buttonIcon: root.running ? "󰜺" : "󰁍"
                enabled: !(root.running && PackageInstaller.cancelRequested)
                opacity: enabled ? 1.0 : 0.5
                accentColor: ThemeBackend.surface0
                textColor: ThemeBackend.text
                cornerRadius: ThemeBackend.borderRadius
                horizontalPadding: root.s(10)
                textFontSize: root.s(11)
                iconFontSize: root.s(13)
                onTriggered: {
                    if (root.running) {
                        PackageInstaller.cancel();
                    } else {
                        PackageInstaller.dismiss();
                        root.backRequested();
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: ThemeBackend.borderRadius
            color: Qt.alpha(ThemeBackend.crust, ThemeBackend.glassActive ? 0.55 : 0.9)
            border.width: 1
            border.color: Qt.alpha(ThemeBackend.surface2, 0.5)
            clip: true

            FontMetrics {
                id: monoMetrics
                font.family: "monospace"
                font.pixelSize: root.s(10)
            }

            ListView {
                id: outputView
                anchors.fill: parent
                anchors.margins: root.s(8)
                clip: true
                focus: false
                boundsBehavior: Flickable.StopAtBounds
                model: PackageInstaller.lines
                property bool followTail: true

                onMovementEnded: followTail = atYEnd
                onCountChanged: if (followTail) Qt.callLater(() => outputView.positionViewAtEnd())
                onContentHeightChanged: if (followTail) Qt.callLater(() => outputView.positionViewAtEnd())

                delegate: Text {
                    width: ListView.view ? ListView.view.width : 0
                    text: model.text
                    textFormat: Text.PlainText
                    wrapMode: Text.WrapAnywhere
                    font.family: "monospace"
                    font.pixelSize: root.s(10)
                    color: ThemeBackend.text
                }

                footer: Item {
                    width: ListView.view ? ListView.view.width : 0
                    height: partialText.text === "" ? 0 : partialText.implicitHeight
                    Text {
                        id: partialText
                        width: parent.width
                        text: PackageInstaller.partialLine
                        textFormat: Text.PlainText
                        wrapMode: Text.WrapAnywhere
                        font.family: "monospace"
                        font.pixelSize: root.s(10)
                        color: ThemeBackend.text
                    }
                }
            }
        }

        PasswordInput {
            id: passwordInput
            Layout.fillWidth: true
            Layout.preferredHeight: root.s(34)
            visible: root.running

            // Always masked: no reveal toggle and no remembered reveal state.
            persistReveal: false
            isRevealed: false
            showLockIcon: false
            showSubmitButton: true
            enabled: root.awaiting

            baseColor: ThemeBackend.surface0
            accentColor: root.accent
            textColor: ThemeBackend.text
            subTextColor: ThemeBackend.subtext0
            errorColor: ThemeBackend.red
            cornerRadius: ThemeBackend.borderRadius
            horizontalPadding: root.s(10)
            fontFamily: ThemeBackend.fontFamily
            fontPixelSize: root.s(12)
            isWidgetVisible: root.visible
            hasError: PackageInstaller.passwordRefused

            placeholderText: {
                let _lang = (typeof I18n !== "undefined") ? I18n.currentLang : "";
                if (!root.awaiting) return root.tr("applauncher.packages.password_idle", "Your password will be asked for here when needed");
                if (PackageInstaller.passwordRetry) return root.tr("applauncher.packages.password_retry", "Wrong password, try again");
                return root.tr("applauncher.packages.password_prompt", "sudo password");
            }

            onAccepted: function(finalText) {
                if (!root.awaiting || finalText === "") return;
                PackageInstaller.submitPassword(finalText);
                passwordInput.clear();
            }

            Keys.onEscapePressed: function(event) {
                root.host.closeLauncher();
                event.accepted = true;
            }
        }
    }

    // Columns that fit the output area, so progress bars do not wrap.
    readonly property int columns: Math.max(40, Math.floor((outputView.width - root.s(4)) / Math.max(1, monoMetrics.averageCharacterWidth)))
}
