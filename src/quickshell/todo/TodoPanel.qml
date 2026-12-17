import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import "../"
import "../reusables"

ShellOverlayWindow {
    id: todoWindow

    screen: TodoController.screen

    WlrLayershell.namespace: "qs-todo"
    overlayOpen: TodoController.isVisible
    carveBarHole: true
    barHoleThickness: SurfaceRegistry.barThickness
    dismissOnOutsideClick: true
    focusTarget: addInput
    focusRetryInterval: 80
    maxFocusRetries: 3

    onOutsideClicked: TodoController.hide()
    onEscapeDismissed: TodoController.hide()

    readonly property bool isVisible: TodoController.isVisible
    visible: todoReveal.active

    // Escape first leaves an edit in progress, then closes the panel.
    escapeEnabled: todoWindow.overlayOpen
    function handleEscape() {
        if (todoWindow.editingId !== -1) {
            todoWindow.editingId = -1;
            todoWindow.grabInputFocus();
            return true;
        }
        return false;
    }

    function icon(cp) {
        return String.fromCodePoint(cp);
    }

    // I18n.t takes either a fallback or placeholder values, so a missing key with values falls back here.
    function tr(key, fallback, args) {
        let out = I18n.t(key, args !== undefined ? args : fallback);
        if (out === key) out = fallback;
        if (args) {
            for (let k in args) out = out.split("{" + k + "}").join(String(args[k]));
        }
        return out;
    }

    readonly property string attachEdge: TodoController.position
    readonly property bool isSideAttached: attachEdge === "left" || attachEdge === "right"

    readonly property string barPosition: SurfaceRegistry.barPosition
    readonly property real barInset: SurfaceRegistry.barInset
    readonly property bool isBarAttachable: SurfaceRegistry.isSolidBar || SurfaceRegistry.isFillBar
    readonly property bool barMatchesPanel: isBarAttachable && attachEdge === barPosition && !isBarEffectivelyHidden

    onAttachEdgeChanged: {
        if (mountedReady) TodoController.hide();
    }
    onBarPositionChanged: {
        if (mountedReady) TodoController.hide();
    }

    property int editingId: -1

    readonly property real cornerRadius: ThemeBackend.borderRadius <= 16 ? ThemeBackend.borderRadius * 2 : Math.min(32, 32 - 16 * Math.exp(-(ThemeBackend.borderRadius - 16) / 12))
    readonly property real innerRadius: Math.min(ThemeBackend.borderRadius, s(10))
    readonly property real pad: s(16)
    readonly property real rowHeight: s(44)

    readonly property real panelWidth: isSideAttached
        ? s(380)
        : Math.min(Math.round(width * 0.6), s(620))

    readonly property real headerHeight: s(44)
    readonly property real inputHeight: s(38)
    readonly property real listGap: s(10)

    readonly property real contentHeight: {
        let rows = Math.max(1, TodoController.visibleItems.length);
        let listH = TodoController.visibleItems.length === 0 ? s(120) : rows * (rowHeight + s(4));
        return pad * 2 + headerHeight + inputHeight + listGap * 2 + listH;
    }

    readonly property real panelHeight: isSideAttached
        ? Math.min(Math.round(height * 0.8), Math.max(s(420), contentHeight))
        : Math.min(Math.round(height * 0.6), Math.max(s(260), contentHeight))

    property real animatedHeight: panelHeight
    Behavior on animatedHeight {
        enabled: todoWindow.visible
        NumberAnimation { duration: 250; easing.type: Easing.OutCubic }
    }

    function grabInputFocus() {
        if (typeof addInput.forceInputFocus === "function") addInput.forceInputFocus();
        else addInput.forceActiveFocus();
    }

    onIsVisibleChanged: {
        if (!isVisible) todoWindow.editingId = -1;
    }

    AttachedSurface {
        id: todoSurface
        kind: "todo"
        visible: container.animProgress > 0.001 && container.width > 0 && container.height > 0
        opacity: container.opacity
        rects: [{ x: container.x, y: container.y, w: container.width, h: container.height, r: [bgCard.topLeftRadius, bgCard.topRightRadius, bgCard.bottomRightRadius, bgCard.bottomLeftRadius] }]
        filletRadius: container.dynamicCornerRadius
        attachTo: todoWindow.barMatchesPanel ? ["bar"] : []
        publishShape: todoWindow.barMatchesPanel
        edges: todoWindow.barMatchesPanel ? [] : [todoWindow.attachEdge]
    }

    Item {
        id: container
        readonly property Item glassBackdropItem: todoSurface.backdrop

        MouseArea {
            anchors.fill: parent
        }

        SpringProgress {
            id: todoReveal
            open: todoWindow.mountedReady && todoWindow.isVisible
            openDuration: 520
            closeDuration: 180
        }

        readonly property real animProgress: todoReveal.value
        readonly property real edgeOffset: todoWindow.barMatchesPanel ? todoWindow.barInset : 0

        property real dynamicCornerRadius: Math.round(Math.max(0, Math.min(todoWindow.cornerRadius, (todoWindow.isSideAttached ? width : height) * 0.5)))

        x: {
            if (todoWindow.attachEdge === "left") return edgeOffset;
            if (todoWindow.attachEdge === "right") return todoWindow.width - edgeOffset - width;
            return Math.floor((todoWindow.width - width) / 2);
        }
        y: {
            if (todoWindow.attachEdge === "top") return edgeOffset;
            if (todoWindow.attachEdge === "bottom") return todoWindow.height - edgeOffset - height;
            return Math.floor((todoWindow.height - height) / 2);
        }
        width: todoWindow.isSideAttached ? Math.round(todoWindow.panelWidth * animProgress) : Math.round(todoWindow.panelWidth)
        height: todoWindow.isSideAttached ? todoWindow.animatedHeight : todoWindow.animatedHeight * animProgress

        opacity: (todoWindow.isVisible || animProgress > 0.001) ? 1.0 : 0.0

        Rectangle {
            id: bgCard
            anchors.fill: parent
            color: "transparent"
            clip: true
            radius: container.dynamicCornerRadius
            topLeftRadius: (todoWindow.attachEdge === "top" || todoWindow.attachEdge === "left") ? 0 : container.dynamicCornerRadius
            topRightRadius: (todoWindow.attachEdge === "top" || todoWindow.attachEdge === "right") ? 0 : container.dynamicCornerRadius
            bottomLeftRadius: (todoWindow.attachEdge === "bottom" || todoWindow.attachEdge === "left") ? 0 : container.dynamicCornerRadius
            bottomRightRadius: (todoWindow.attachEdge === "bottom" || todoWindow.attachEdge === "right") ? 0 : container.dynamicCornerRadius

            Item {
                id: content
                // Laid out at full size and revealed by the clipping card, so text never reflows mid-animation.
                width: todoWindow.panelWidth
                height: todoWindow.animatedHeight
                x: todoWindow.attachEdge === "right" ? bgCard.width - width : 0
                y: todoWindow.attachEdge === "bottom" ? bgCard.height - height : 0
                opacity: Math.max(0, Math.min(1, container.animProgress * 1.4 - 0.2))

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: todoWindow.pad
                    spacing: todoWindow.listGap

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: todoWindow.headerHeight
                        spacing: todoWindow.s(10)

                        Rectangle {
                            Layout.preferredWidth: todoWindow.s(36)
                            Layout.preferredHeight: todoWindow.s(36)
                            radius: todoWindow.innerRadius
                            color: Qt.alpha(ThemeBackend.mauve, 0.16)

                            Text {
                                anchors.centerIn: parent
                                text: todoWindow.icon(0xF0756)
                                font.family: ThemeBackend.iconFont
                                font.pixelSize: todoWindow.s(18)
                                color: ThemeBackend.mauve
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0

                            Text {
                                Layout.fillWidth: true
                                text: I18n.t("todo.title", "Tasks")
                                font.family: ThemeBackend.fontFamily
                                font.pixelSize: todoWindow.s(15)
                                font.weight: Font.DemiBold
                                color: ThemeBackend.text
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: {
                                    if (!TodoController.ready && TodoController.lastError !== "") return I18n.t("todo.unavailable", "flux-todo is not running");
                                    if (TodoController.total === 0) return I18n.t("todo.summary_empty", "No tasks yet");
                                    if (TodoController.pending === 0) return I18n.t("todo.summary_all_done", "All done");
                                    return todoWindow.tr("todo.summary_pending", "{count} pending", { count: TodoController.pending });
                                }
                                font.family: ThemeBackend.fontFamily
                                font.pixelSize: todoWindow.s(11)
                                color: ThemeBackend.subtext0
                                elide: Text.ElideRight
                            }
                        }

                        TodoIconAction {
                            visible: TodoController.done > 0
                            glyph: todoWindow.icon(0xF00E2)
                            tip: I18n.t("todo.clear_done", "Clear completed")
                            size: todoWindow.s(32)
                            radius: todoWindow.innerRadius
                            onActivated: TodoController.clearDone()
                        }
                    }

                    Input {
                        id: addInput
                        focus: true
                        isWidgetVisible: todoWindow.visible
                        Layout.fillWidth: true
                        Layout.preferredHeight: todoWindow.inputHeight
                        baseColor: ThemeBackend.surface0
                        bgOpacity: ThemeBackend.glassActive ? 0.0 : 1.0
                        accentColor: ThemeBackend.mauve
                        textColor: ThemeBackend.text
                        subTextColor: ThemeBackend.subtext0
                        borderColor: Qt.alpha(ThemeBackend.surface2, 0.6)
                        cornerRadius: todoWindow.innerRadius
                        fontPixelSize: todoWindow.s(12)
                        maximumLength: 1000
                        leadingIcon: todoWindow.icon(0xF0415)
                        placeholderText: I18n.t("todo.add_placeholder", "Add a task and press Enter")

                        onAccepted: function(finalText) {
                            if (TodoController.add(finalText)) {
                                addInput.clear();
                                taskList.positionViewAtEnd();
                            } else {
                                addInput.triggerShake();
                            }
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        ListView {
                            id: taskList
                            anchors.fill: parent
                            clip: true
                            spacing: todoWindow.s(4)
                            boundsBehavior: Flickable.StopAtBounds
                            model: TodoController.visibleItems
                            visible: count > 0

                            delegate: TodoRow {
                                required property var modelData
                                required property int index
                                width: taskList.width
                                height: todoWindow.rowHeight
                                item: modelData
                                panel: todoWindow
                            }

                            // The styled handle has no fade states: when everything fits it would
                            // sit there at full height, so only show it once the list overflows.
                            ScrollBar.vertical: StyledScrollBar {
                                policy: taskList.contentHeight > taskList.height + 1 ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                            }
                        }

                        ColumnLayout {
                            anchors.centerIn: parent
                            visible: taskList.count === 0
                            spacing: todoWindow.s(6)

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: todoWindow.icon(0xF0756)
                                font.family: ThemeBackend.iconFont
                                font.pixelSize: todoWindow.s(34)
                                color: Qt.alpha(ThemeBackend.subtext0, 0.5)
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: TodoController.total > 0
                                    ? I18n.t("todo.empty_done_hidden", "Completed tasks are hidden")
                                    : I18n.t("todo.empty", "Nothing to do")
                                font.family: ThemeBackend.fontFamily
                                font.pixelSize: todoWindow.s(12)
                                color: ThemeBackend.subtext0
                            }
                        }
                    }
                }
            }
        }
    }
}
