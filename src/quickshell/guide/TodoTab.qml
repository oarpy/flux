import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import "../"
import "../reusables"

GuideTab {
    id: todoTabRoot

    ConfigSection {
        id: todoCfg
        section: "todo"
        defaults: ({
            "position": "right",
            "showDone": true
        })
    }

    readonly property var positions: ["top", "bottom", "left", "right"]
    readonly property string currentPosition: {
        let p = String(todoCfg.values.position !== undefined ? todoCfg.values.position : "right");
        return positions.indexOf(p) !== -1 ? p : "right";
    }
    readonly property bool currentShowDone: Boolean(todoCfg.values.showDone !== undefined ? todoCfg.values.showDone : true)

    onVisibleChanged: {
        if (!visible) {
            todoCfg.flush();
            if (posDropdown.isOpen) posDropdown.closePopup();
        }
    }

    GuideScrollView {
        rootObj: todoTabRoot.rootObj

        SettingsBlob {
            SettingsRow {
                rootObj: todoTabRoot.rootObj
                settingId: "todo_position"
                searchKeywords: "todo tasks task list position edge side top bottom left right placement"
                icon: "󱂬"
                title: I18n.t("guide.todo.position.title", "Screen position")
                description: I18n.t("guide.todo.position.desc", "Select which screen edge the task list slides in from")

                Dropdown {
                    id: posDropdown
                    Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                    implicitWidth: rootObj.s(180)
                    implicitHeight: rootObj.s(32)
                    options: [
                        I18n.t("guide.bar.position.top", "Top"),
                        I18n.t("guide.bar.position.bottom", "Bottom"),
                        I18n.t("guide.bar.position.left", "Left"),
                        I18n.t("guide.bar.position.right", "Right")
                    ]
                    currentIndex: Math.max(0, todoTabRoot.positions.indexOf(todoTabRoot.currentPosition))
                    accentColor: ThemeBackend.mauve
                    baseColor: ThemeBackend.bento ? ThemeBackend.surface1 : ThemeBackend.surface0
                    hoverColor: ThemeBackend.surface1
                    dropdownColor: ThemeBackend.surface0
                    borderColor: Qt.alpha(ThemeBackend.surface2, 0.6)
                    textColor: ThemeBackend.text
                    activeTextColor: ThemeBackend.crust
                    cornerRadius: ThemeBackend.borderRadius
                    fontPixelSize: rootObj.s(11)
                    onValueChanged: function(index, value) {
                        let pos = todoTabRoot.positions[index] || "right";
                        todoCfg.set("position", pos);
                    }
                }
            }

            SettingsRow {
                rootObj: todoTabRoot.rootObj
                settingId: "todo_show_done"
                searchKeywords: "todo tasks completed done finished show hide checked"
                icon: "󰄲"
                title: I18n.t("guide.todo.show_done.title", "Show completed tasks")
                description: I18n.t("guide.todo.show_done.desc", "Keep checked tasks in the list until you clear them")

                Toggle {
                    Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                    checked: todoTabRoot.currentShowDone
                    accentColor: ThemeBackend.mauve
                    baseColor: ThemeBackend.surface1
                    handleColor: ThemeBackend.crust
                    handleOffColor: ThemeBackend.text
                    onToggled: function(val) {
                        todoCfg.set("showDone", val);
                    }
                }
            }

            SettingsRow {
                rootObj: todoTabRoot.rootObj
                settingId: "todo_shortcut"
                searchKeywords: "todo tasks keybind shortcut command fluxsh open toggle"
                icon: "󰌌"
                title: I18n.t("guide.todo.shortcut.title", "Open from a shortcut")
                description: I18n.t("guide.todo.shortcut.desc", "Bind this command in your compositor: fluxsh msg toggle todo")
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: rootObj.s(4)
            Layout.leftMargin: rootObj.s(4)
            Layout.rightMargin: rootObj.s(4)
            spacing: rootObj.s(12)

            Item { Layout.fillWidth: true }

            ClickButton {
                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                implicitHeight: rootObj.s(36)
                horizontalPadding: rootObj.s(16)
                buttonText: I18n.t("guide.todo.test", "Open tasks")
                buttonIcon: "󰝖"
                iconFontSize: rootObj.s(16)
                textFontSize: rootObj.s(12)
                accentColor: ThemeBackend.mauve
                textColor: ThemeBackend.crust
                cornerRadius: ThemeBackend.borderRadius
                onClicked: ShellRouter.toggle("todo")
            }
        }
    }
}
