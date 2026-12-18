pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../../"

// The compositor's keybindings and the user's own, for Settings > Keybindings
// and the keybindings overlay. scripts/keybinds/keybinds.py does the reading and
// writing; this keeps one copy of its answer so both views show the same list.
Item {
    id: root

    readonly property string scriptPath: (Caching.fluxDir || (Caching.dataDir + "/current/src")) + "/scripts/keybinds/keybinds.py"

    property var binds: []
    property var catalog: []
    property string compositor: ""
    property string userFile: ""
    property bool loaded: false
    property string lastError: ""
    readonly property bool busy: listProc.running || editProc.running

    // Shown in this order; "custom" holds the user's own binds.
    readonly property var categories: ["custom", "shell", "apps", "windows", "workspaces", "media", "system", "other"]

    signal edited(string message)
    signal failed(string message)

    function refresh() {
        if (listProc.running) {
            root._refreshAgain = true;
            return;
        }
        listProc.command = ["python3", "-I", root.scriptPath, "list"];
        listProc.running = true;
    }

    property bool _refreshAgain: false
    property var _queue: []

    // action: a catalog id, or "" with a command. replace: take a key flux binds.
    function add(key, action, command, label, replace) {
        let args = ["add", "--key", key];
        if (action) args.push("--action", action);
        else args.push("--command", command);
        if (label) args.push("--label", label);
        if (replace) args.push("--replace");
        root._run(args);
    }

    function remove(id) {
        if (!id) return;
        root._run(["remove", id]);
    }

    function _run(args) {
        let q = root._queue.slice();
        q.push(args);
        root._queue = q;
        root._next();
    }

    function _next() {
        if (editProc.running || root._queue.length === 0) return;
        let q = root._queue.slice();
        let args = q.shift();
        root._queue = q;
        root.lastError = "";
        editProc.verb = args[0];
        editProc.command = ["python3", "-I", root.scriptPath].concat(args);
        editProc.running = true;
    }

    function categoryOf(bind) {
        return bind.source === "user" ? "custom" : (bind.category || "other");
    }

    function labelOf(bind) {
        if (!bind) return "";
        if (bind.catalog) return I18n.t("guide.keybinds.catalog." + bind.catalog, bind.label);
        return bind.label || bind.command || bind.action || "";
    }

    function categoryLabel(cat) {
        const names = {
            "custom": "Your shortcuts",
            "shell": "Shell",
            "apps": "Apps",
            "windows": "Windows",
            "workspaces": "Workspaces",
            "media": "Media and hardware",
            "system": "System",
            "other": "Other"
        };
        return I18n.t("guide.keybinds.category." + cat, names[cat] || cat);
    }

    function catalogLabel(entry) {
        return entry ? I18n.t("guide.keybinds.catalog." + entry.id, entry.label) : "";
    }

    // Case-insensitive match on the keys, the label, the command and the action.
    function matches(bind, query) {
        let q = String(query || "").trim().toLowerCase();
        if (q === "") return true;
        let hay = [
            (bind.keys || []).join(" "),
            (bind.keys || []).join("+"),
            bind.key || "",
            root.labelOf(bind),
            bind.label || "",
            bind.command || "",
            bind.action || "",
            root.categoryLabel(root.categoryOf(bind))
        ].join(" ").toLowerCase();
        let words = q.split(/\s+/);
        for (let i = 0; i < words.length; i++) {
            if (hay.indexOf(words[i]) === -1) return false;
        }
        return true;
    }

    // The bind (flux's or the user's) already on this canonical key, or null.
    function bindOn(key) {
        let k = String(key || "").toLowerCase();
        if (k === "") return null;
        for (let i = 0; i < root.binds.length; i++) {
            if (String(root.binds[i].key).toLowerCase() === k) return root.binds[i];
        }
        return null;
    }

    Process {
        id: listProc
        running: false
        stdout: StdioCollector { id: listOut }
        stderr: StdioCollector { id: listErr }
        onExited: function(code) {
            if (code === 0) {
                try {
                    let data = JSON.parse(listOut.text);
                    root.binds = data.binds || [];
                    root.catalog = data.catalog || [];
                    root.compositor = data.compositor || "";
                    root.userFile = data.userFile || "";
                    root.loaded = true;
                } catch (e) {
                    root.lastError = "keybinds.py list: " + e;
                }
            } else {
                root.lastError = (listErr.text || "").trim() || "keybinds.py list failed";
            }
            if (root.lastError !== "") console.warn("[Keybinds] " + root.lastError);
            if (root._refreshAgain) {
                root._refreshAgain = false;
                Qt.callLater(root.refresh);
            }
        }
    }

    Process {
        id: editProc
        property string verb: ""
        running: false
        stdout: StdioCollector { id: editOut }
        stderr: StdioCollector { id: editErr }
        onExited: function(code) {
            if (code === 0) {
                let message = "";
                try {
                    let data = JSON.parse(editOut.text);
                    let applied = data.applied || {};
                    let current = applied[root.compositor] || "";
                    if (current === "invalid") message = I18n.t("guide.keybinds.status.invalid", "The compositor rejected the new config, so it was not changed");
                    else if (current === "no-include") message = I18n.t("guide.keybinds.status.no_include", "Saved, but the compositor config could not be updated to load it");
                } catch (e) {}
                root.edited(message);
            } else {
                root.lastError = (editErr.text || "").trim() || ("keybinds.py " + editProc.verb + " failed");
                console.warn("[Keybinds] " + root.lastError);
                root.failed(root.lastError);
            }
            root.refresh();
            Qt.callLater(root._next);
        }
    }
}
