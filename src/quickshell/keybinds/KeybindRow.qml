import QtQuick
import QtQuick.Layouts
import "../"
import "../reusables"
import "../reusables/buttons"

// One shortcut: its keys, what it does, and for the user's own binds a delete
// button that asks for a second click.
Rectangle {
    id: root

    property var scaleFn: null
    property var bind: ({})
    property bool editable: true
    readonly property bool isUser: bind.source === "user"
    readonly property string title: Keybinds.labelOf(bind)
    readonly property string detail: {
        let cmd = bind.command || "";
        if (cmd !== "" && cmd !== root.title && root.title.indexOf(cmd) === -1) return cmd;
        // A native action is already the title, only reworded: don't repeat it.
        let plain = String(bind.action || "").replace(/[-_.]+/g, " ").replace(/\s+/g, " ").trim().toLowerCase();
        if (cmd === "" && plain !== "" && plain !== root.title.toLowerCase()) return bind.action;
        return "";
    }
    property bool armed: false

    signal removeRequested(string id)

    function s(v) { return root.scaleFn ? root.scaleFn(v) : Scaler.s(v); }

    implicitHeight: Math.max(s(46), content.implicitHeight + s(14))
    radius: Math.min(s(10), ThemeBackend.borderRadius)
    color: rowMa.containsMouse ? Qt.alpha(ThemeBackend.surface0, 0.75) : Qt.alpha(ThemeBackend.surface0, 0.35)
    Behavior on color { ColorAnimation { duration: 90 } }

    MouseArea {
        id: rowMa
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
    }

    Timer {
        id: disarm
        interval: 3000
        onTriggered: root.armed = false
    }

    RowLayout {
        id: content
        layoutDirection: I18n.layoutDirection
        anchors.fill: parent
        anchors.leftMargin: root.s(12)
        anchors.rightMargin: root.s(8)
        spacing: root.s(12)

        Flow {
            Layout.preferredWidth: Math.min(root.s(230), root.width * 0.32)
            Layout.alignment: Qt.AlignVCenter
            spacing: root.s(4)
            layoutDirection: I18n.rtl ? Qt.RightToLeft : Qt.LeftToRight

            Repeater {
                model: root.bind.keys || []
                delegate: KeyChip {
                    required property var modelData
                    scaleFn: root.scaleFn
                    label: modelData
                    tint: root.isUser ? ThemeBackend.mauve : ThemeBackend.text
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: root.s(1)

            Text {
                Layout.fillWidth: true
                text: root.title
                elide: Text.ElideRight
                horizontalAlignment: I18n.textAlignment
                font.family: ThemeBackend.fontFamily
                font.pixelSize: root.s(12)
                font.weight: Font.Medium
                color: ThemeBackend.text
            }

            Text {
                visible: root.detail !== ""
                Layout.fillWidth: true
                text: root.detail
                elide: Text.ElideMiddle
                horizontalAlignment: I18n.textAlignment
                font.family: ThemeBackend.fontFamily
                font.pixelSize: root.s(10)
                color: ThemeBackend.subtext0
            }
        }

        Rectangle {
            visible: !!root.bind.replaces
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredHeight: root.s(22)
            Layout.preferredWidth: replacesText.implicitWidth + root.s(16)
            radius: height / 2
            color: Qt.alpha(ThemeBackend.blue, 0.16)

            Text {
                id: replacesText
                anchors.centerIn: parent
                text: I18n.t("guide.keybinds.replaces", "Replaces {ACTION}").replace("{ACTION}", root.bind.replaces || "")
                font.family: ThemeBackend.fontFamily
                font.pixelSize: root.s(10)
                color: ThemeBackend.blue
            }
        }

        Rectangle {
            visible: !!root.bind.conflict
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredHeight: root.s(22)
            Layout.preferredWidth: conflictText.implicitWidth + root.s(16)
            radius: height / 2
            color: Qt.alpha(ThemeBackend.peach, 0.16)

            Text {
                id: conflictText
                anchors.centerIn: parent
                text: I18n.t("guide.keybinds.conflict", "Also bound by flux")
                font.family: ThemeBackend.fontFamily
                font.pixelSize: root.s(10)
                color: ThemeBackend.peach
            }
        }

        Rectangle {
            visible: root.isUser
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredHeight: root.s(22)
            Layout.preferredWidth: mineText.implicitWidth + root.s(16)
            radius: height / 2
            color: Qt.alpha(ThemeBackend.mauve, 0.16)

            Text {
                id: mineText
                anchors.centerIn: parent
                text: I18n.t("guide.keybinds.mine", "Yours")
                font.family: ThemeBackend.fontFamily
                font.pixelSize: root.s(10)
                color: ThemeBackend.mauve
            }
        }

        IconButton {
            visible: root.isUser && root.editable
            size: root.s(30)
            Layout.preferredWidth: root.s(30)
            Layout.preferredHeight: root.s(30)
            Layout.alignment: Qt.AlignVCenter
            cornerRadius: ThemeBackend.borderRadius
            buttonIcon: root.armed ? "󰄬" : "󰆴"
            iconFontSize: root.s(15)
            glassShadow: 0
            accentColor: root.armed ? ThemeBackend.red : Qt.alpha(ThemeBackend.surface1, 0.6)
            textColor: root.armed ? ThemeBackend.crust : ThemeBackend.red
            onClicked: {
                if (root.armed) {
                    root.armed = false;
                    disarm.stop();
                    root.removeRequested(root.bind.id);
                } else {
                    root.armed = true;
                    disarm.restart();
                }
            }
        }
    }
}
