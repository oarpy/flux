pragma Singleton
import QtQuick
import Quickshell
import "../../"

ScreenToggleController {
    id: root

    readonly property var defaults: ({
        "position": "right",
        "showDone": true
    })

    readonly property var settings: {
        let raw = (typeof Config !== "undefined" && Config.rawSettings) ? Config.rawSettings.todo : null;
        return (raw && typeof raw === "object") ? raw : root.defaults;
    }

    readonly property string position: {
        let p = root.settings.position;
        return (p === "top" || p === "bottom" || p === "left" || p === "right") ? p : root.defaults.position;
    }
    readonly property bool showDone: root.settings.showDone !== undefined ? Boolean(root.settings.showDone) : root.defaults.showDone

    property var items: []
    property int pending: 0
    property int done: 0
    property int total: 0
    property bool ready: false
    property string lastError: ""

    readonly property var visibleItems: root.showDone ? root.items : root.items.filter(function(i) { return !i.done; })

    function applyState(state) {
        if (!state || !Array.isArray(state.items)) return;
        root.items = state.items;
        root.pending = Number(state.pending) || 0;
        root.done = Number(state.done) || 0;
        root.total = Number(state.total) || 0;
        root.ready = true;
    }

    JsonStreamProcess {
        id: feed
        active: root.isVisible
        command: ["flux-todo", "watch"]
        restartInterval: 2000
        maxRetries: 5
        messageHandler: function(state) {
            root.lastError = "";
            root.applyState(state);
        }
        onExited: function(code) {
            if (code !== 0) root.lastError = "flux-todo";
        }
    }

    function run(args) {
        Quickshell.execDetached(["flux-todo"].concat(args));
    }

    function add(text) {
        let t = String(text || "").trim();
        if (t === "") return false;
        root.run(["add", t]);
        return true;
    }

    // Not "toggle": that is ScreenToggleController.toggle(), which opens and closes the panel.
    function toggleTask(id) {
        root.run(["toggle", String(id)]);
    }

    function edit(id, text) {
        let t = String(text || "").trim();
        if (t === "") return false;
        root.run(["edit", String(id), t]);
        return true;
    }

    function remove(id) {
        root.run(["delete", String(id)]);
    }

    function moveTo(id, index) {
        root.run(["move", String(id), String(Math.max(0, index))]);
    }

    function clearDone() {
        root.run(["clear-done"]);
    }
}
