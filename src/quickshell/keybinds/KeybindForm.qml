import QtQuick
import QtQuick.Layouts
import "../"
import "../reusables"
import "../reusables/buttons"

// Add a shortcut: record the keys, then pick a flux action or type a command.
Rectangle {
    id: root

    property var scaleFn: null
    property string combo: ""
    property int actionIndex: 0
    property string command: ""
    property string label: ""
    property string error: ""
    property bool saving: false
    readonly property bool capturing: capture.capturing
    property alias capture: capture

    // The catalog, then one "Custom command" entry at the end.
    readonly property var catalog: Keybinds.catalog
    readonly property bool isCustom: actionIndex >= catalog.length
    readonly property var actionOptions: {
        let out = [];
        for (let i = 0; i < catalog.length; i++) out.push(Keybinds.catalogLabel(catalog[i]));
        out.push(I18n.t("guide.keybinds.form.custom", "Custom command…"));
        return out;
    }
    readonly property var clash: root.combo !== "" ? Keybinds.bindOn(root.combo) : null
    // A key of flux's own can be taken over; a key of the user's cannot.
    readonly property bool replacesFlux: !!root.clash && root.clash.source !== "user"
    readonly property bool canSave: !root.saving && root.combo !== ""
        && (!root.clash || root.replacesFlux)
        && (!root.isCustom || root.command.trim() !== "")

    signal cancelled()

    function s(v) { return root.scaleFn ? root.scaleFn(v) : Scaler.s(v); }

    function reset() {
        capture.reset();
        capture.stop();
        root.combo = "";
        root.actionIndex = 0;
        actionDropdown.currentIndex = 0;
        root.command = "";
        root.label = "";
        commandInput.clear();
        labelInput.clear();
        root.error = "";
        root.saving = false;
    }

    function startCapture() { capture.start(); }
    function stopCapture() { capture.stop(); }

    function save() {
        if (!root.canSave) return;
        root.error = "";
        root.saving = true;
        if (root.isCustom) {
            Keybinds.add(root.combo, "", root.command.trim(), root.label.trim(), root.replacesFlux);
        } else {
            Keybinds.add(root.combo, root.catalog[root.actionIndex].id, "", "", root.replacesFlux);
        }
    }

    implicitHeight: form.implicitHeight + s(28)
    radius: Math.min(s(14), ThemeBackend.borderRadius)
    color: Qt.alpha(ThemeBackend.surface0, 0.55)
    border.width: 1
    border.color: Qt.alpha(ThemeBackend.mauve, 0.35)

    component FieldLabel: Text {
        Layout.preferredWidth: root.s(110)
        Layout.alignment: Qt.AlignVCenter
        horizontalAlignment: I18n.textAlignment
        font.family: ThemeBackend.fontFamily
        font.pixelSize: root.s(12)
        font.weight: Font.Medium
        color: ThemeBackend.subtext1
    }

    ColumnLayout {
        id: form
        anchors.fill: parent
        anchors.margins: root.s(14)
        spacing: root.s(10)

        RowLayout {
            layoutDirection: I18n.layoutDirection
            Layout.fillWidth: true
            spacing: root.s(12)

            FieldLabel { text: I18n.t("guide.keybinds.form.shortcut", "Shortcut") }

            KeyCapture {
                id: capture
                Layout.fillWidth: true
                Layout.preferredHeight: root.s(38)
                scaleFn: root.scaleFn
                onCaptured: (c) => { root.combo = c; root.error = ""; }
            }
        }

        Text {
            visible: !!root.clash
            Layout.fillWidth: true
            Layout.leftMargin: root.s(122)
            horizontalAlignment: I18n.textAlignment
            wrapMode: Text.Wrap
            text: !root.clash ? ""
                : root.replacesFlux
                ? I18n.t("guide.keybinds.form.replaces", "Used by flux for {ACTION}. Yours will replace it.").replace("{ACTION}", Keybinds.labelOf(root.clash))
                : I18n.t("guide.keybinds.form.taken", "Already used: {ACTION}").replace("{ACTION}", Keybinds.labelOf(root.clash))
            font.family: ThemeBackend.fontFamily
            font.pixelSize: root.s(11)
            color: ThemeBackend.peach
        }

        RowLayout {
            layoutDirection: I18n.layoutDirection
            Layout.fillWidth: true
            spacing: root.s(12)

            FieldLabel { text: I18n.t("guide.keybinds.form.action", "Action") }

            Dropdown {
                id: actionDropdown
                Layout.fillWidth: true
                Layout.preferredHeight: root.s(34)
                options: root.actionOptions
                currentIndex: root.actionIndex
                accentColor: ThemeBackend.mauve
                baseColor: ThemeBackend.surface0
                hoverColor: ThemeBackend.surface1
                dropdownColor: ThemeBackend.surface0
                borderColor: Qt.alpha(ThemeBackend.surface2, 0.6)
                textColor: ThemeBackend.text
                activeTextColor: ThemeBackend.crust
                cornerRadius: ThemeBackend.borderRadius
                fontPixelSize: root.s(11)
                onValueChanged: function(index, value) { root.actionIndex = index; }
            }
        }

        RowLayout {
            visible: root.isCustom
            layoutDirection: I18n.layoutDirection
            Layout.fillWidth: true
            spacing: root.s(12)

            FieldLabel { text: I18n.t("guide.keybinds.form.command", "Command") }

            Input {
                id: commandInput
                Layout.fillWidth: true
                Layout.preferredHeight: root.s(34)
                placeholderText: I18n.t("guide.keybinds.form.command_hint", "e.g. kitty -e btop")
                accentColor: ThemeBackend.mauve
                cornerRadius: ThemeBackend.borderRadius
                fontPixelSize: root.s(12)
                maximumLength: 500
                onTextEdited: (t) => root.command = t
                onCleared: root.command = ""
                onAccepted: root.save()
            }
        }

        RowLayout {
            visible: root.isCustom
            layoutDirection: I18n.layoutDirection
            Layout.fillWidth: true
            spacing: root.s(12)

            FieldLabel { text: I18n.t("guide.keybinds.form.name", "Name") }

            Input {
                id: labelInput
                Layout.fillWidth: true
                Layout.preferredHeight: root.s(34)
                placeholderText: I18n.t("guide.keybinds.form.name_hint", "Optional, shown instead of the command")
                accentColor: ThemeBackend.mauve
                cornerRadius: ThemeBackend.borderRadius
                fontPixelSize: root.s(12)
                maximumLength: 80
                onTextEdited: (t) => root.label = t
                onCleared: root.label = ""
                onAccepted: root.save()
            }
        }

        Text {
            visible: root.error !== ""
            Layout.fillWidth: true
            horizontalAlignment: I18n.textAlignment
            wrapMode: Text.Wrap
            text: root.error
            font.family: ThemeBackend.fontFamily
            font.pixelSize: root.s(11)
            color: ThemeBackend.red
        }

        RowLayout {
            layoutDirection: I18n.layoutDirection
            Layout.fillWidth: true
            spacing: root.s(8)

            Text {
                Layout.fillWidth: true
                horizontalAlignment: I18n.textAlignment
                wrapMode: Text.Wrap
                text: I18n.t("guide.keybinds.form.note", "Saved in ~/.config/flux/keybinds.json and added to every installed compositor.")
                font.family: ThemeBackend.fontFamily
                font.pixelSize: root.s(10)
                color: ThemeBackend.overlay1
            }

            ClickButton {
                Layout.preferredHeight: root.s(34)
                horizontalPadding: root.s(14)
                buttonText: I18n.t("common.cancel", "Cancel")
                textFontSize: root.s(12)
                accentColor: Qt.alpha(ThemeBackend.surface1, 0.8)
                textColor: ThemeBackend.text
                cornerRadius: ThemeBackend.borderRadius
                onClicked: root.cancelled()
            }

            ClickButton {
                Layout.preferredHeight: root.s(34)
                horizontalPadding: root.s(14)
                opacity: root.canSave ? 1.0 : 0.45
                enabled: root.canSave
                buttonText: root.saving ? I18n.t("guide.keybinds.form.saving", "Saving…") : I18n.t("guide.keybinds.form.save", "Save")
                buttonIcon: "󰄬"
                iconFontSize: root.s(15)
                textFontSize: root.s(12)
                accentColor: ThemeBackend.mauve
                textColor: ThemeBackend.crust
                cornerRadius: ThemeBackend.borderRadius
                onClicked: root.save()
            }
        }
    }
}
