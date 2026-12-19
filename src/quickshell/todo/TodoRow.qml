import QtQuick
import QtQuick.Layouts
import "../"
import "../reusables"

Rectangle {
    id: row

    required property var item
    required property var panel

    readonly property bool editing: panel.editingId === row.item.id
    readonly property bool hovered: rowHover.hovered

    function s(v) { return panel.s(v); }

    readonly property bool bento: ThemeBackend.bento

    // Bento: every task is a tile.
    radius: bento ? s(18) : panel.innerRadius
    color: bento
        ? (row.editing ? ThemeBackend.surface2 : (row.hovered ? ThemeBackend.surface1 : ThemeBackend.tile))
        : (row.editing
            ? Qt.alpha(ThemeBackend.surface1, 0.9)
            : (row.hovered ? Qt.alpha(ThemeBackend.surface0, 0.9) : "transparent"))
    Behavior on color { ColorAnimation { duration: 120 } }

    HoverHandler {
        id: rowHover
    }

    function startEdit() {
        panel.editingId = row.item.id;
        editField.text = row.item.text;
        editField.forceActiveFocus();
        editField.selectAll();
    }

    function commitEdit() {
        if (!row.editing) return;
        let t = editField.text.trim();
        if (t !== "" && t !== row.item.text) TodoController.edit(row.item.id, t);
        panel.editingId = -1;
        panel.grabInputFocus();
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: row.s(row.bento ? 14 : 10)
        anchors.rightMargin: row.s(row.bento ? 10 : 6)
        spacing: row.s(row.bento ? 12 : 10)

        Checkbox {
            Layout.alignment: Qt.AlignVCenter
            size: row.s(row.bento ? 26 : 20)
            cornerRadius: row.bento ? row.s(9) : Math.min(ThemeBackend.borderRadius, size * 0.35)
            checked: row.item.done
            accentColor: ThemeBackend.mauve
            baseColor: row.bento ? ThemeBackend.ground : ThemeBackend.surface1
            onToggled: TodoController.toggleTask(row.item.id)
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Text {
                id: label
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                visible: !row.editing
                text: row.item.text
                elide: Text.ElideRight
                maximumLineCount: 1
                font.family: ThemeBackend.fontFamily
                font.pixelSize: row.s(row.bento ? 14 : 12)
                font.weight: row.bento ? Font.Medium : Font.Normal
                font.strikeout: row.item.done
                color: row.item.done ? Qt.alpha(ThemeBackend.subtext0, 0.8) : ThemeBackend.text
                Behavior on color { ColorAnimation { duration: 150 } }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton
                    onDoubleClicked: row.startEdit()
                }
            }

            TextInput {
                id: editField
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                visible: row.editing
                clip: true
                maximumLength: 1000
                selectByMouse: true
                font.family: ThemeBackend.fontFamily
                font.pixelSize: row.s(row.bento ? 14 : 12)
                color: ThemeBackend.text
                selectionColor: Qt.alpha(ThemeBackend.mauve, 0.4)
                selectedTextColor: ThemeBackend.text
                onAccepted: row.commitEdit()
                onActiveFocusChanged: {
                    if (!activeFocus && row.editing) row.commitEdit();
                }
            }
        }

        TodoIconAction {
            Layout.alignment: Qt.AlignVCenter
            opacity: (row.hovered && !row.editing) ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: 120 } }
            glyph: panel.icon(0xF03EB)
            tip: I18n.t("todo.edit", "Edit")
            size: row.s(28)
            radius: panel.innerRadius
            onActivated: row.startEdit()
        }

        TodoIconAction {
            Layout.alignment: Qt.AlignVCenter
            opacity: (row.hovered && !row.editing) ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: 120 } }
            glyph: panel.icon(0xF09E7)
            tip: I18n.t("todo.delete", "Delete")
            size: row.s(28)
            radius: panel.innerRadius
            hoverColor: ThemeBackend.red
            hoverFill: Qt.alpha(ThemeBackend.red, 0.14)
            onActivated: TodoController.remove(row.item.id)
        }
    }
}
