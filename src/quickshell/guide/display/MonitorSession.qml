pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../../"

// Live monitor changes for Settings > Display on Hyprland, with Keep / Revert.
//
// apply() puts a spec on screen right away and starts a countdown. If nobody
// presses Keep before it runs out, every monitor changed since the last Keep
// goes back to the spec it had before its first change. Keep writes the specs
// to monitors.lua so they survive a restart. It lives in a singleton so a
// countdown keeps running when the Display tab or the settings window closes:
// a mode the screen cannot show still reverts on its own.
Item {
    id: root

    readonly property string scriptPath: (Caching.fluxDir || (Caching.dataDir + "/current/src")) + "/scripts/display/monitors.py"
    readonly property int timeoutSeconds: 15

    // name -> { before: spec, after: spec }
    property var pending: ({})
    readonly property bool active: Object.keys(pending).length > 0
    property int secondsLeft: 0
    // Bumped after every apply, revert or save finishes, so the tab re-reads the monitors.
    property int revision: 0
    property string lastError: ""

    property var _queue: []

    signal applied()

    function _clone(o) {
        return JSON.parse(JSON.stringify(o));
    }

    function pendingSpec(name) {
        let p = root.pending[name];
        return p ? p.after : null;
    }

    function apply(name, beforeSpec, nextSpec) {
        if (!name || !beforeSpec || !nextSpec) return;
        let map = _clone(root.pending);
        let entry = map[name];
        if (!entry) {
            entry = { before: _clone(beforeSpec) };
        }
        entry.after = _clone(nextSpec);
        map[name] = entry;
        root.pending = map;
        root.lastError = "";
        root._enqueue(["apply", JSON.stringify(nextSpec)]);
        root.secondsLeft = root.timeoutSeconds;
        countdown.restart();
    }

    function keep() {
        countdown.stop();
        let map = root.pending;
        root.pending = ({});
        root.secondsLeft = 0;
        for (let name in map) {
            root._enqueue(["save", JSON.stringify(map[name].after)]);
        }
    }

    function revert() {
        countdown.stop();
        let map = root.pending;
        root.pending = ({});
        root.secondsLeft = 0;
        for (let name in map) {
            root._enqueue(["apply", JSON.stringify(map[name].before)]);
        }
    }

    function _enqueue(args) {
        let q = root._queue.slice();
        // A newer apply for the same monitor replaces one that has not started.
        if (args[0] === "apply") {
            let name = JSON.parse(args[1]).name;
            q = q.filter(function(a) { return !(a[0] === "apply" && JSON.parse(a[1]).name === name); });
        }
        q.push(args);
        root._queue = q;
        root._next();
    }

    function _next() {
        if (proc.running || root._queue.length === 0) return;
        let q = root._queue.slice();
        let args = q.shift();
        root._queue = q;
        proc.currentAction = args[0];
        proc.command = ["python3", "-I", root.scriptPath].concat(args);
        proc.running = true;
    }

    Process {
        id: proc
        property string currentAction: ""
        running: false
        stderr: StdioCollector { id: errOut }
        onExited: function(code) {
            if (code !== 0) {
                let msg = (errOut.text || "").trim();
                root.lastError = msg !== "" ? msg : ("monitors.py " + proc.currentAction + " failed");
                console.warn("[Display] " + root.lastError);
            }
            root.revision++;
            root.applied();
            Qt.callLater(root._next);
        }
    }

    Timer {
        id: countdown
        interval: 1000
        repeat: true
        onTriggered: {
            root.secondsLeft = Math.max(0, root.secondsLeft - 1);
            if (root.secondsLeft === 0) {
                root.revert();
            }
        }
    }
}
