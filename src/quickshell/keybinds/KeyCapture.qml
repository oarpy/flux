import QtQuick
import QtQuick.Layouts
import "../"

// Records one key combination. Click it (or tab to it) and press the keys:
// Escape alone cancels, Backspace alone clears. `combo` is the canonical form
// keybinds.py takes ("Super+Shift+K"); `parts` is what to show.
Item {
    id: root

    property var scaleFn: null
    property string combo: ""
    property var parts: []
    readonly property bool capturing: catcher.activeFocus

    signal captured(string combo)

    function s(v) { return root.scaleFn ? root.scaleFn(v) : Scaler.s(v); }

    function start() { catcher.forceActiveFocus(); }
    function stop() { catcher.focus = false; }
    function reset() { root.combo = ""; root.parts = []; }

    implicitHeight: s(40)
    implicitWidth: s(260)

    // Qt key -> [xkb name, label]. Shifted symbols map back to their key on a
    // US layout, because compositors bind the key, not the character.
    readonly property var keyNames: {
        let m = {};
        m[Qt.Key_Return] = ["Return", "Enter"]; m[Qt.Key_Enter] = ["Return", "Enter"];
        m[Qt.Key_Space] = ["space", "Space"]; m[Qt.Key_Tab] = ["Tab", "Tab"]; m[Qt.Key_Backtab] = ["Tab", "Tab"];
        m[Qt.Key_Escape] = ["Escape", "Esc"]; m[Qt.Key_Backspace] = ["BackSpace", "Backspace"];
        m[Qt.Key_Delete] = ["Delete", "Delete"]; m[Qt.Key_Insert] = ["Insert", "Insert"];
        m[Qt.Key_Home] = ["Home", "Home"]; m[Qt.Key_End] = ["End", "End"];
        m[Qt.Key_PageUp] = ["Prior", "Page Up"]; m[Qt.Key_PageDown] = ["Next", "Page Down"];
        m[Qt.Key_Left] = ["Left", "←"]; m[Qt.Key_Right] = ["Right", "→"]; m[Qt.Key_Up] = ["Up", "↑"]; m[Qt.Key_Down] = ["Down", "↓"];
        m[Qt.Key_Print] = ["Print", "Print"];
        m[Qt.Key_Slash] = ["slash", "/"]; m[Qt.Key_Question] = ["slash", "/"];
        m[Qt.Key_Backslash] = ["backslash", "\\"]; m[Qt.Key_Bar] = ["backslash", "\\"];
        m[Qt.Key_Comma] = ["comma", ","]; m[Qt.Key_Less] = ["comma", ","];
        m[Qt.Key_Period] = ["period", "."]; m[Qt.Key_Greater] = ["period", "."];
        m[Qt.Key_Semicolon] = ["semicolon", ";"]; m[Qt.Key_Colon] = ["semicolon", ";"];
        m[Qt.Key_Apostrophe] = ["apostrophe", "'"]; m[Qt.Key_QuoteDbl] = ["apostrophe", "'"];
        m[Qt.Key_Minus] = ["minus", "-"]; m[Qt.Key_Underscore] = ["minus", "-"];
        m[Qt.Key_Equal] = ["equal", "="]; m[Qt.Key_Plus] = ["equal", "="];
        m[Qt.Key_QuoteLeft] = ["grave", "`"]; m[Qt.Key_AsciiTilde] = ["grave", "`"];
        m[Qt.Key_BracketLeft] = ["bracketleft", "["]; m[Qt.Key_BraceLeft] = ["bracketleft", "["];
        m[Qt.Key_BracketRight] = ["bracketright", "]"]; m[Qt.Key_BraceRight] = ["bracketright", "]"];
        const shiftedDigits = [Qt.Key_ParenRight, Qt.Key_Exclam, Qt.Key_At, Qt.Key_NumberSign, Qt.Key_Dollar,
                               Qt.Key_Percent, Qt.Key_AsciiCircum, Qt.Key_Ampersand, Qt.Key_Asterisk, Qt.Key_ParenLeft];
        for (let d = 0; d < 10; d++) m[shiftedDigits[d]] = [String(d), String(d)];
        m[Qt.Key_VolumeUp] = ["XF86AudioRaiseVolume", "Volume up"];
        m[Qt.Key_VolumeDown] = ["XF86AudioLowerVolume", "Volume down"];
        m[Qt.Key_VolumeMute] = ["XF86AudioMute", "Mute"];
        m[Qt.Key_MediaPlay] = ["XF86AudioPlay", "Play"]; m[Qt.Key_MediaTogglePlayPause] = ["XF86AudioPlay", "Play"];
        m[Qt.Key_MediaNext] = ["XF86AudioNext", "Next track"]; m[Qt.Key_MediaPrevious] = ["XF86AudioPrev", "Previous track"];
        m[Qt.Key_MonBrightnessUp] = ["XF86MonBrightnessUp", "Brightness up"];
        m[Qt.Key_MonBrightnessDown] = ["XF86MonBrightnessDown", "Brightness down"];
        m[Qt.Key_Calculator] = ["XF86Calculator", "Calculator"];
        return m;
    }

    readonly property var modifierKeys: [Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_AltGr, Qt.Key_Meta,
                                         Qt.Key_Super_L, Qt.Key_Super_R, Qt.Key_Hyper_L, Qt.Key_Hyper_R, Qt.Key_CapsLock]

    function nameFor(key) {
        if (key >= Qt.Key_A && key <= Qt.Key_Z) {
            let c = String.fromCharCode(key);
            return [c, c];
        }
        if (key >= Qt.Key_0 && key <= Qt.Key_9) {
            let d = String.fromCharCode(key);
            return [d, d];
        }
        if (key >= Qt.Key_F1 && key <= Qt.Key_F24) {
            let f = "F" + (key - Qt.Key_F1 + 1);
            return [f, f];
        }
        return root.keyNames[key] || null;
    }

    function handle(event) {
        event.accepted = true;
        if (root.modifierKeys.indexOf(event.key) !== -1) return;
        let mods = [];
        if (event.modifiers & Qt.MetaModifier) mods.push("Super");
        if (event.modifiers & Qt.ControlModifier) mods.push("Ctrl");
        if (event.modifiers & Qt.AltModifier) mods.push("Alt");
        if (event.modifiers & Qt.ShiftModifier) mods.push("Shift");
        if (mods.length === 0 && event.key === Qt.Key_Escape) {
            root.stop();
            return;
        }
        if (mods.length === 0 && event.key === Qt.Key_Backspace) {
            root.reset();
            root.captured("");
            return;
        }
        let name = root.nameFor(event.key);
        if (!name) return;
        root.combo = mods.concat([name[0]]).join("+");
        root.parts = mods.concat([name[1]]);
        root.stop();
        root.captured(root.combo);
    }

    Rectangle {
        anchors.fill: parent
        radius: Math.min(height / 2, ThemeBackend.borderRadius)
        color: root.capturing ? Qt.alpha(ThemeBackend.mauve, 0.12) : Qt.alpha(ThemeBackend.surface0, 0.8)
        border.width: 1
        border.color: root.capturing ? ThemeBackend.mauve : Qt.alpha(ThemeBackend.surface2, 0.6)
        Behavior on color { ColorAnimation { duration: 120 } }

        Item {
            id: catcher
            anchors.fill: parent
            focus: false
            activeFocusOnTab: true
            Keys.onShortcutOverride: (event) => { event.accepted = true; }
            Keys.onPressed: (event) => root.handle(event)
        }

        RowLayout {
            layoutDirection: I18n.layoutDirection
            anchors.fill: parent
            anchors.leftMargin: root.s(12)
            anchors.rightMargin: root.s(12)
            spacing: root.s(6)

            Text {
                text: "󰌌"
                font.family: ThemeBackend.iconFont
                font.pixelSize: root.s(16)
                color: root.capturing ? ThemeBackend.mauve : ThemeBackend.subtext0
            }

            Repeater {
                model: root.capturing ? [] : root.parts
                delegate: KeyChip {
                    required property var modelData
                    scaleFn: root.scaleFn
                    label: modelData
                }
            }

            Text {
                visible: root.capturing || root.parts.length === 0
                Layout.fillWidth: true
                text: root.capturing
                    ? I18n.t("guide.keybinds.capture.listening", "Press the keys… (Esc to stop)")
                    : I18n.t("guide.keybinds.capture.idle", "Click and press a shortcut")
                font.family: ThemeBackend.fontFamily
                font.pixelSize: root.s(12)
                color: root.capturing ? ThemeBackend.mauve : ThemeBackend.subtext0
                elide: Text.ElideRight
                horizontalAlignment: I18n.textAlignment
            }

            Item { visible: !root.capturing && root.parts.length > 0; Layout.fillWidth: true }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.start()
        }
    }
}
