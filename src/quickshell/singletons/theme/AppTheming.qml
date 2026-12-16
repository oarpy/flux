pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../../"

Item {
    id: root

    property var apps: []
    property string userDir: ""
    property bool loaded: false
    readonly property bool busy: applyProcess.running
    readonly property bool listing: listProcess.running
    readonly property bool liveLaunching: liveProcess.running || livePoll.running

    property bool _applyPending: false
    property bool _forcePending: false
    property bool _listPending: false
    property bool _colorSchemePending: false
    property string _pendingEnabled: ""

    readonly property string scriptPath: (Caching.fluxDir || (Caching.dataDir + "/current/src")) + "/scripts/theming/apptheme.py"
    readonly property var processEnv: ({
        "QS_STATE_DIR": Caching.stateDir,
        "QS_SETTINGS": Config.settingsJsonPath
    })

    signal applied(var result)

    function _enabledList() {
        let out = [];
        for (let i = 0; i < apps.length; i++) {
            if (apps[i].enabled) out.push(apps[i].id);
        }
        return out;
    }

    function requestColorSchemeSync() {
        _colorSchemePending = true;
    }

    function apply(force) {
        if (force) _forcePending = true;
        if (applyProcess.running) {
            _applyPending = true;
            return;
        }
        _startApply();
    }

    function _startApply() {
        let cmd = ["python3", scriptPath, "apply"];
        if (_pendingEnabled !== "") {
            cmd.push("--enabled=" + (_pendingEnabled === "-" ? "" : _pendingEnabled));
            _pendingEnabled = "";
        }
        if (_forcePending) {
            cmd.push("--force");
            _forcePending = false;
        }
        if (_colorSchemePending) {
            cmd.push("--sync-color-scheme");
            _colorSchemePending = false;
        }
        _applyPending = false;
        applyProcess.command = cmd;
        applyProcess.running = true;
    }

    function refresh() {
        if (listProcess.running) {
            _listPending = true;
            return;
        }
        listProcess.running = true;
    }

    function setEnabled(appId, on) {
        let enabled = _enabledList().filter(id => id !== appId);
        if (on) enabled.push(appId);
        enabled.sort();
        let next = [];
        for (let i = 0; i < apps.length; i++) {
            let entry = Object.assign({}, apps[i]);
            if (entry.id === appId) entry.enabled = on;
            next.push(entry);
        }
        apps = next;
        let theme = Config.getSetting("theme", {});
        theme.apps = enabled;
        Config.setSetting("theme", theme);
        Config.flushWrite();
        _pendingEnabled = enabled.length > 0 ? enabled.join(",") : "-";
        apply(false);
    }

    function openFolder(path) {
        AppMatcher.execDetached(["bash", "-c", "mkdir -p \"$1\" && xdg-open \"$1\"", "_", path || userDir]);
    }

    function _runAction(kind, args) {
        if (actionProcess.running) return false;
        actionProcess.kind = kind;
        actionProcess.command = ["python3", scriptPath].concat(args);
        actionProcess.running = true;
        return true;
    }

    function customize(appId) {
        _runAction("customize", ["customize", appId]);
    }

    function reset(appId) {
        _runAction("reset", ["reset", appId]);
    }

    // Live reload changes files outside the user's home (Zen's install
    // folder), so it runs in a terminal where sudo can ask for a password.
    // The list is polled until the app reports the new state.
    function setLive(appId, on) {
        if (liveLaunching || !Updater.terminalScript) return;
        livePoll.appId = appId;
        livePoll.target = on ? "on" : "off";
        livePoll.ticks = 0;
        liveProcess.environment = AppMatcher.launchEnvironment;
        liveProcess.command = [
            "bash",
            Updater.terminalScript,
            Updater.launcherTerminalCommand(),
            I18n.t("updater.terminal.close_prompt") || "Press Enter to close this window.",
            Updater.cliPath,
            "set", "theme", "live", appId, on ? "on" : "off"
        ];
        liveProcess.running = true;
    }

    function _liveState(appId) {
        for (let i = 0; i < apps.length; i++) {
            if (apps[i].id === appId) return apps[i].live || "";
        }
        return "";
    }

    Process {
        id: liveProcess
        running: false
        onExited: function(code, status) {
            if (code === 0) livePoll.start();
        }
    }

    Timer {
        id: livePoll
        property string appId: ""
        property string target: ""
        property int ticks: 0
        interval: 2000
        repeat: true
        onTriggered: {
            ticks++;
            if (root._liveState(appId) === target || ticks > 90) {
                stop();
                return;
            }
            root.refresh();
        }
    }


    Process {
        id: applyProcess
        environment: root.processEnv
        stdout: StdioCollector {
            id: applyOut
            onStreamFinished: {
                let result = null;
                try { result = JSON.parse(applyOut.text); } catch (e) {}
                root.applied(result);
            }
        }
        onExited: {
            if (root._applyPending || root._forcePending) {
                root._startApply();
            } else if (root.loaded) {
                root.refresh();
            }
        }
    }

    Process {
        id: listProcess
        command: ["python3", root.scriptPath, "list"]
        environment: root.processEnv
        stdout: StdioCollector {
            id: listOut
            onStreamFinished: {
                try {
                    let data = JSON.parse(listOut.text);
                    if (data && Array.isArray(data.apps)) {
                        root.apps = data.apps;
                        root.userDir = data.userDir || "";
                        root.loaded = true;
                    }
                } catch (e) {}
            }
        }
        onExited: {
            if (root._listPending) {
                root._listPending = false;
                listProcess.running = true;
            }
        }
    }

    Process {
        id: actionProcess
        property string kind: ""
        environment: root.processEnv
        stdout: StdioCollector {
            id: actionOut
            onStreamFinished: {
                let data = null;
                try { data = JSON.parse(actionOut.text); } catch (e) {}
                if (data && data.ok) {
                    if (actionProcess.kind === "customize") root.openFolder(data.dir);
                    root.apply(true);
                }
            }
        }
    }
}
