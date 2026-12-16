pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../../"

// Runs package installs for the launcher's Packages tab. It lives outside the
// launcher so an install keeps going (and keeps its output) when the launcher
// is closed and unloaded.
//
// The sudo password only passes through submitPassword(), straight to the
// helper's stdin. It is never stored in a property, logged or put in a
// command line; packages.py forwards it to the pty only while a password
// prompt is waiting with echo off.
Item {
    id: root

    readonly property string scriptPath: (Caching.fluxDir || (Caching.dataDir + "/current/src")) + "/scripts/packages/packages.py"
    readonly property int maxLines: 2000

    // A session is open from install() until dismiss(); the launcher shows
    // the terminal while it is.
    property bool sessionOpen: false
    readonly property bool running: proc.running
    property string packageName: ""
    property string packageSource: ""
    property bool awaitingPassword: false
    property bool passwordRetry: false
    property bool passwordRefused: false
    property bool finished: false
    property int exitCode: -1
    property bool cancelRequested: false
    readonly property bool succeeded: finished && exitCode === 0

    // Finished lines; the line still being written is `partialLine`.
    readonly property ListModel lines: ListModel {}
    property string partialLine: ""

    signal installFinished(string name, bool ok)

    function install(source, target, displayName, cols) {
        if (proc.running) return false;
        if (source !== "repo" && source !== "aur") return false;
        lines.clear();
        partialLine = "";
        packageName = displayName || target;
        packageSource = source;
        awaitingPassword = false;
        passwordRetry = false;
        passwordRefused = false;
        cancelRequested = false;
        finished = false;
        exitCode = -1;
        sessionOpen = true;
        let c = Math.max(40, Math.min(300, Math.floor(cols || 100)));
        proc.command = ["python3", "-I", root.scriptPath, "install", "--cols", String(c), source, target];
        proc.running = true;
        return true;
    }

    function submitPassword(password) {
        if (!proc.running) return;
        let pw = String(password || "").replace(/[\r\n]/g, "");
        passwordRefused = false;
        proc.write("P" + pw + "\n");
        pw = "";
    }

    function cancel() {
        if (!proc.running) return;
        cancelRequested = true;
        proc.write("C\n");
    }

    function dismiss() {
        if (proc.running) return;
        sessionOpen = false;
        lines.clear();
        partialLine = "";
        finished = false;
        exitCode = -1;
        awaitingPassword = false;
    }

    function _pushLine(text) {
        lines.append({ text: text });
        if (lines.count > root.maxLines) lines.remove(0, lines.count - root.maxLines);
    }

    function _notify(titleKey, titleFallback, bodyKey, bodyFallback) {
        if (LauncherController.isVisible || typeof SysNotif === "undefined") return;
        let t = k => (typeof I18n !== "undefined") ? I18n.t(k, { name: root.packageName }) : "";
        let title = t(titleKey);
        let body = t(bodyKey);
        SysNotif.send({
            app: (typeof I18n !== "undefined") ? I18n.t("applauncher.packages.app_name", "Packages") : "Packages",
            title: (title && title !== titleKey) ? title : titleFallback,
            body: (body && body !== bodyKey) ? body : bodyFallback,
            icon: "system-software-install",
            onAction: function() { LauncherController.show(); }
        });
    }

    function _handle(ev) {
        switch (ev.t) {
        case "line":
            root._pushLine(String(ev.d));
            root.partialLine = "";
            break;
        case "partial":
            root.partialLine = String(ev.d);
            break;
        case "prompt":
            if (ev.on) {
                root.passwordRetry = !!ev.retry;
                root.passwordRefused = false;
            }
            root.awaitingPassword = !!ev.on;
            if (ev.on) {
                root._notify("applauncher.packages.notify_password_title", "Password needed",
                             "applauncher.packages.notify_password_body", "Installing " + root.packageName + " needs your password.");
            }
            break;
        case "refused":
            root.passwordRefused = true;
            break;
        case "exit":
            root.exitCode = Number(ev.code);
            break;
        }
    }

    Process {
        id: proc
        running: false
        stdinEnabled: true

        stdout: SplitParser {
            onRead: data => {
                let ev;
                try {
                    ev = JSON.parse(data);
                } catch (e) {
                    return;
                }
                if (ev && typeof ev.t === "string") root._handle(ev);
            }
        }
        stderr: SplitParser {
            onRead: data => root._pushLine(String(data))
        }

        onExited: (code, status) => {
            if (root.partialLine !== "") {
                root._pushLine(root.partialLine);
                root.partialLine = "";
            }
            if (root.exitCode < 0) root.exitCode = code;
            root.awaitingPassword = false;
            root.finished = true;
            let ok = root.exitCode === 0;
            if (ok) {
                root._notify("applauncher.packages.notify_done_title", "Package installed",
                             "applauncher.packages.notify_done_body", root.packageName + " was installed.");
            } else {
                root._notify("applauncher.packages.notify_failed_title", "Install failed",
                             "applauncher.packages.notify_failed_body", root.packageName + " could not be installed.");
            }
            root.installFinished(root.packageName, ok);
        }
    }
}
