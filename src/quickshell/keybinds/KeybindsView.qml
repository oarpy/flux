import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import "../"
import "../reusables"
import "../reusables/buttons"

// Every keybinding of the running compositor, searchable and grouped, with a
// form to add shortcuts of your own. Used by Settings > Keybindings and by the
// keybindings overlay (`fluxsh msg toggle keybinds`).
Item {
    id: root

    property var scaleFn: null
    // Show the "Add shortcut" button and the delete buttons.
    property bool editable: true
    property alias flickable: listFlick
    property alias form: addForm

    property string query: ""
    property string category: "all"
    property bool adding: false
    property string notice: ""
    property bool noticeIsError: false

    readonly property bool bento: ThemeBackend.bento

    function s(v) { return root.scaleFn ? root.scaleFn(v) : Scaler.s(v); }

    function focusSearch() { searchInput.forceInputFocus(); }

    // Escape: stop recording, close the form, clear the search. True if handled.
    function handleEscape() {
        if (addForm.capturing) { addForm.stopCapture(); return true; }
        if (root.adding) { root.closeForm(); return true; }
        if (root.query !== "") { searchInput.clear(); root.query = ""; return true; }
        return false;
    }

    function openForm() {
        root.adding = true;
        root.notice = "";
        addForm.reset();
        Qt.callLater(addForm.startCapture);
    }

    function closeForm() {
        root.adding = false;
        addForm.reset();
    }

    function showNotice(text, isError) {
        root.notice = text;
        root.noticeIsError = isError;
        noticeTimer.restart();
    }

    Component.onCompleted: Keybinds.refresh()
    onVisibleChanged: if (visible) Keybinds.refresh()

    Connections {
        target: Keybinds
        function onEdited(message) {
            if (root.adding && addForm.saving) {
                root.closeForm();
                root.showNotice(message !== "" ? message : I18n.t("guide.keybinds.added", "Shortcut added"), message !== "");
            } else {
                root.showNotice(message !== "" ? message : I18n.t("guide.keybinds.removed", "Shortcut removed"), message !== "");
            }
            addForm.saving = false;
        }
        function onFailed(message) {
            addForm.saving = false;
            if (root.adding) addForm.error = message;
            else root.showNotice(message, true);
        }
    }

    Timer {
        id: noticeTimer
        interval: 4000
        onTriggered: root.notice = ""
    }

    // [{ id, label, binds: [...] }] for the categories that have a match.
    readonly property var sections: {
        let all = Keybinds.binds;
        let groups = {};
        for (let i = 0; i < all.length; i++) {
            let b = all[i];
            let cat = Keybinds.categoryOf(b);
            if (root.category !== "all" && cat !== root.category) continue;
            if (!Keybinds.matches(b, root.query)) continue;
            if (!groups[cat]) groups[cat] = [];
            groups[cat].push(b);
        }
        let out = [];
        let order = Keybinds.categories;
        for (let j = 0; j < order.length; j++) {
            if (groups[order[j]]) out.push({ id: order[j], label: Keybinds.categoryLabel(order[j]), binds: groups[order[j]] });
        }
        return out;
    }

    readonly property int matchCount: {
        let n = 0;
        for (let i = 0; i < sections.length; i++) n += sections[i].binds.length;
        return n;
    }

    // Bento lays the sections out as tiles in columns, each one added to the
    // shortest column so far.
    readonly property int bentoColumnCount: width >= s(820) ? 3 : (width >= s(520) ? 2 : 1)
    readonly property var bentoColumns: {
        let cols = [];
        let heights = [];
        for (let c = 0; c < root.bentoColumnCount; c++) { cols.push([]); heights.push(0); }
        for (let i = 0; i < root.sections.length; i++) {
            let best = 0;
            for (let c = 1; c < heights.length; c++) if (heights[c] < heights[best]) best = c;
            cols[best].push(root.sections[i]);
            heights[best] += root.sections[i].binds.length + 2;
        }
        return cols;
    }

    function sectionTileColor(id) {
        if (id === "shell") return ThemeBackend.accentBlock;
        if (id === "custom") return ThemeBackend.block2;
        return ThemeBackend.tile;
    }

    // The filter chips: "all" and every category that has a bind.
    readonly property var chips: {
        let present = {};
        for (let i = 0; i < Keybinds.binds.length; i++) present[Keybinds.categoryOf(Keybinds.binds[i])] = true;
        let out = [{ id: "all", label: I18n.t("guide.keybinds.category.all", "All") }];
        for (let j = 0; j < Keybinds.categories.length; j++) {
            let c = Keybinds.categories[j];
            if (present[c]) out.push({ id: c, label: Keybinds.categoryLabel(c) });
        }
        return out;
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: root.s(10)

        RowLayout {
            layoutDirection: I18n.layoutDirection
            Layout.fillWidth: true
            spacing: root.s(8)

            Input {
                id: searchInput
                Layout.fillWidth: true
                Layout.preferredHeight: root.s(root.bento ? 48 : 38)
                leadingIcon: "󰍉"
                showClearButton: true
                placeholderText: I18n.t("guide.keybinds.search", "Search by key, action or command")
                accentColor: ThemeBackend.mauve
                baseColor: root.bento ? ThemeBackend.tile : Qt.alpha(ThemeBackend.surface0, 0.8)
                borderColor: root.bento ? ThemeBackend.tile : ThemeBackend.surface1
                cornerRadius: root.bento ? root.s(16) : ThemeBackend.borderRadius
                fontPixelSize: root.s(root.bento ? 14 : 12)
                onTextEdited: (t) => root.query = t
                onCleared: root.query = ""
            }

            ClickButton {
                visible: root.editable
                Layout.preferredHeight: root.s(root.bento ? 48 : 38)
                horizontalPadding: root.s(root.bento ? 18 : 14)
                buttonText: I18n.t("guide.keybinds.add", "Add shortcut")
                buttonIcon: root.adding ? "󰅖" : "󰐕"
                iconFontSize: root.s(16)
                textFontSize: root.s(root.bento ? 13 : 12)
                accentColor: root.adding ? (root.bento ? ThemeBackend.tile : ThemeBackend.surface1) : ThemeBackend.mauve
                textColor: root.adding ? ThemeBackend.text : (root.bento ? ThemeBackend.onActive : ThemeBackend.crust)
                cornerRadius: root.bento ? root.s(16) : ThemeBackend.borderRadius
                onClicked: root.adding ? root.closeForm() : root.openForm()
            }
        }

        Flow {
            Layout.fillWidth: true
            spacing: root.s(6)
            layoutDirection: I18n.rtl ? Qt.RightToLeft : Qt.LeftToRight

            Repeater {
                model: root.chips
                delegate: Rectangle {
                    id: chip
                    required property var modelData
                    readonly property bool active: root.category === modelData.id
                    height: root.s(root.bento ? 34 : 28)
                    width: chipText.implicitWidth + root.s(root.bento ? 24 : 22)
                    radius: root.bento ? root.s(11) : Math.min(height / 2, ThemeBackend.borderRadius)
                    color: active ? ThemeBackend.mauve : (root.bento
                        ? (chipMa.containsMouse ? ThemeBackend.surface1 : ThemeBackend.tile)
                        : (chipMa.containsMouse ? Qt.alpha(ThemeBackend.surface1, 0.8) : Qt.alpha(ThemeBackend.surface0, 0.7)))
                    Behavior on color { ColorAnimation { duration: 100 } }

                    Text {
                        id: chipText
                        anchors.centerIn: parent
                        text: chip.modelData.label
                        font.family: ThemeBackend.fontFamily
                        font.pixelSize: root.s(root.bento ? 12 : 11)
                        font.weight: chip.active && root.bento ? Font.DemiBold : Font.Medium
                        color: chip.active ? (root.bento ? ThemeBackend.onActive : ThemeBackend.crust) : ThemeBackend.text
                    }

                    MouseArea {
                        id: chipMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.category = chip.modelData.id
                    }
                }
            }
        }

        KeybindForm {
            id: addForm
            Layout.fillWidth: true
            visible: root.adding
            scaleFn: root.scaleFn
            onCancelled: root.closeForm()
        }

        Rectangle {
            visible: root.notice !== ""
            Layout.fillWidth: true
            Layout.preferredHeight: root.s(34)
            radius: Math.min(height / 2, ThemeBackend.borderRadius)
            color: Qt.alpha(root.noticeIsError ? ThemeBackend.red : ThemeBackend.green, 0.14)

            Text {
                anchors.fill: parent
                anchors.leftMargin: root.s(14)
                anchors.rightMargin: root.s(14)
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: I18n.textAlignment
                text: root.notice
                elide: Text.ElideRight
                font.family: ThemeBackend.fontFamily
                font.pixelSize: root.s(12)
                color: root.noticeIsError ? ThemeBackend.red : ThemeBackend.green
            }
        }

        Flickable {
            id: listFlick
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: (root.bento ? bentoGrid.implicitHeight : listCol.implicitHeight) + root.s(12)
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: StyledScrollBar {}

            Row {
                id: bentoGrid
                visible: root.bento
                width: listFlick.width
                spacing: root.s(14)
                layoutDirection: I18n.rtl ? Qt.RightToLeft : Qt.LeftToRight
                readonly property real columnWidth: (width - spacing * (root.bentoColumnCount - 1)) / root.bentoColumnCount

                Repeater {
                    model: root.bento ? root.bentoColumns : []
                    delegate: Column {
                        id: bentoCol
                        required property var modelData
                        width: bentoGrid.columnWidth
                        spacing: root.s(14)

                        Repeater {
                            model: bentoCol.modelData
                            delegate: Rectangle {
                                id: tile
                                required property var modelData
                                readonly property bool tinted: modelData.id === "shell" || modelData.id === "custom"
                                width: bentoCol.width
                                height: tileCol.implicitHeight + root.s(32)
                                radius: root.s(24)
                                color: root.sectionTileColor(modelData.id)

                                Column {
                                    id: tileCol
                                    x: root.s(16)
                                    y: root.s(16)
                                    width: parent.width - root.s(32)
                                    spacing: root.s(4)

                                    Text {
                                        width: parent.width
                                        bottomPadding: root.s(4)
                                        horizontalAlignment: I18n.textAlignment
                                        text: tile.modelData.label + "  ·  " + tile.modelData.binds.length
                                        elide: Text.ElideRight
                                        font.family: ThemeBackend.fontFamily
                                        font.pixelSize: root.s(15)
                                        font.weight: Font.DemiBold
                                        color: ThemeBackend.text
                                    }

                                    Repeater {
                                        model: tile.modelData.binds
                                        delegate: KeybindRow {
                                            required property var modelData
                                            width: tileCol.width
                                            scaleFn: root.scaleFn
                                            bind: modelData
                                            editable: root.editable
                                            capColor: tile.tinted ? ThemeBackend.tile : ThemeBackend.ground
                                            onRemoveRequested: (id) => Keybinds.remove(id)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Column {
                id: listCol
                visible: !root.bento
                width: listFlick.width
                spacing: root.s(14)

                Repeater {
                    model: root.bento ? [] : root.sections
                    delegate: Column {
                        id: section
                        required property var modelData
                        width: listCol.width
                        spacing: root.s(4)

                        Text {
                            width: parent.width
                            leftPadding: root.s(6)
                            rightPadding: root.s(6)
                            bottomPadding: root.s(2)
                            horizontalAlignment: I18n.textAlignment
                            text: section.modelData.label.toUpperCase() + "  ·  " + section.modelData.binds.length
                            font.family: ThemeBackend.fontFamily
                            font.pixelSize: root.s(10)
                            font.weight: Font.Bold
                            font.letterSpacing: root.s(1)
                            color: ThemeBackend.subtext0
                        }

                        Repeater {
                            model: section.modelData.binds
                            delegate: KeybindRow {
                                required property var modelData
                                width: section.width
                                scaleFn: root.scaleFn
                                bind: modelData
                                editable: root.editable
                                onRemoveRequested: (id) => Keybinds.remove(id)
                            }
                        }
                    }
                }
            }
        }

        ColumnLayout {
            visible: Keybinds.loaded && root.matchCount === 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: root.s(6)

            Item { Layout.fillHeight: true }
            Text {
                Layout.alignment: Qt.AlignHCenter
                text: "󰌐"
                font.family: ThemeBackend.iconFont
                font.pixelSize: root.s(34)
                color: ThemeBackend.surface2
            }
            Text {
                Layout.alignment: Qt.AlignHCenter
                text: Keybinds.binds.length === 0
                    ? I18n.t("guide.keybinds.empty_config", "No keybindings found for this compositor")
                    : I18n.t("guide.keybinds.no_match", "No shortcut matches your search")
                font.family: ThemeBackend.fontFamily
                font.pixelSize: root.s(13)
                color: ThemeBackend.subtext0
            }
            Item { Layout.fillHeight: true }
        }

        Text {
            Layout.fillWidth: true
            horizontalAlignment: I18n.textAlignment
            visible: Keybinds.loaded
            text: I18n.t("guide.keybinds.footer", "{COUNT} shortcuts · {COMPOSITOR}")
                .replace("{COUNT}", root.matchCount)
                .replace("{COMPOSITOR}", Keybinds.compositor)
            font.family: ThemeBackend.fontFamily
            font.pixelSize: root.s(10)
            color: ThemeBackend.overlay1
        }
    }
}
