#!/usr/bin/env bash
# Colors for Claude Desktop (src/assets/matugen/apps/claude-desktop/live.sh),
# in a sandbox: a fake install folder with a small app.asar and a binary that
# carries Electron's fuse wire, a fake pacman hooks folder, no sudo. The hook
# that goes into the app runs in node against a stand-in for Electron.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
APP="$REPO_ROOT/src/assets/matugen/apps/claude-desktop"
LIVE="$APP/live.sh"
PASS=0
FAIL=0

check() {
    local label="$1"
    shift
    if "$@"; then
        PASS=$((PASS + 1))
    else
        echo "FAIL: $label"
        FAIL=$((FAIL + 1))
    fi
}

contains() { [[ "$2" == *"$1"* ]]; }

OWN_LAUNCHER='"use strict";require("./index.js");'
TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

# make_app <dir> <launcher text>: an install folder like the package's
make_app() {
    mkdir -p "$1/resources"
    python3 -I - "$1" "$2" <<'PY'
import hashlib, json, struct, sys
from pathlib import Path
root, launcher = Path(sys.argv[1]), sys.argv[2].encode()
files = [("package.json", json.dumps({"name": "@ant/desktop", "main": ".vite/build/launcher.js"}).encode()),
         (".vite/build/launcher.js", launcher),
         (".vite/build/index.js", b"module.exports = 'after the launcher';\n")]
header, body = {"files": {}}, b""
for path, data in files:
    node = header
    for part in path.split("/")[:-1]:
        node = node["files"].setdefault(part, {"files": {}})
    digest = hashlib.sha256(data).hexdigest()
    node["files"][path.split("/")[-1]] = {"size": len(data), "offset": str(len(body)), "integrity": {
        "algorithm": "SHA256", "hash": digest, "blockSize": 4194304, "blocks": [digest]}}
    body += data
blob = json.dumps(header, separators=(",", ":")).encode()
pad = (4 - len(blob) % 4) % 4
payload = 4 + len(blob) + pad
(root / "resources/app.asar").write_bytes(struct.pack("<IIII", 4, 4 + payload, payload, len(blob)) + blob + b"\0" * pad + body)
# fuse wire v1 with 9 fuses; the fifth is EnableEmbeddedAsarIntegrityValidation, on
(root / "claude-desktop").write_bytes(b"\x7fELF fake" + b"dL7pKGdnNz796PbbjQWNKmHXBZaB9tsX" + b"\x01\x09" + b"010011011" + b" rest")
PY
    chmod 755 "$1/claude-desktop"
}

setup() {
    SB="$TMP_ROOT/$1"
    mkdir -p "$SB/home/.config/Claude/logs" "$SB/hooks"
    make_app "$SB/app" "${2:-$OWN_LAUNCHER}"
    cp "$SB/app/resources/app.asar" "$SB/asar.orig"
    cp "$SB/app/claude-desktop" "$SB/bin.orig"
}

live() {
    HOME="$SB/home" FLUX_CLAUDE_APP_DIR="$SB/app" FLUX_PACMAN_HOOKS="$SB/hooks" FLUX_CLAUDE_LIB="$SB/lib" \
        FLUX_SUDO="" FLUX_DIR="" "$@"
}

fuse() { python3 -I -c 'import sys; d=open(sys.argv[1],"rb").read(); i=d.find(b"dL7pKGdnNz796PbbjQWNKmHXBZaB9tsX")+34; print(chr(d[i+4]))' "$SB/app/claude-desktop"; }

launcher() {
    python3 -I - "$SB/app/resources/app.asar" <<'PY'
import json, struct, sys
d = open(sys.argv[1], "rb").read()
h = json.loads(d[16:16 + struct.unpack("<I", d[12:16])[0]])
e = h["files"][".vite"]["files"]["build"]["files"]["launcher.js"]
s = 8 + struct.unpack("<I", d[4:8])[0] + int(e["offset"])
sys.stdout.write(d[s:s + e["size"]].decode())
PY
}

# --- status before anything is changed ----------------------------------------
setup fresh
check "status is off on a fresh app" [ "$(live bash "$LIVE" status)" = off ]
check "status is unsupported without an install folder" \
    [ "$(FLUX_CLAUDE_APP_DIR="$SB/nowhere" bash "$LIVE" status)" = unsupported ]
FLUX_CLAUDE_APP_DIR="$SB/nowhere" bash "$LIVE" enable >/dev/null 2>&1
check "enable without an install folder exits 2" [ $? -eq 2 ]

# --- enable needs a yes ---------------------------------------------------------
out="$(live bash "$LIVE" enable </dev/null 2>&1)"
check "enable without a terminal changes nothing" cmp -s "$SB/app/resources/app.asar" "$SB/asar.orig"
check "enable without a terminal says so" contains "Nothing was changed" "$out"
check "enable says the integrity check goes off" contains "integrity check" "$out"

# --- enable ---------------------------------------------------------------------
out="$(live env FLUX_CLAUDE_YES=1 bash "$LIVE" enable 2>&1)"; code=$?
check "enable succeeds" [ "$code" -eq 0 ]
check "enable reports it" contains "follows Flux's colors" "$out"
check "status is on" [ "$(live bash "$LIVE" status)" = on ]
check "the integrity fuse is off" [ "$(fuse)" = 0 ]
check "the launcher starts with the hook" contains "flux-claude-theme-hook v2" "$(launcher | head -1)"
check "the app's own launcher follows the hook" contains '"use strict";require("./index.js");' "$(launcher)"
check "the binary keeps its mode" [ -x "$SB/app/claude-desktop" ]
check "the pacman hook is in place" grep -q "patch.py apply" "$SB/hooks/flux-claude-desktop.hook"
check "the pacman hook watches the app" grep -q "Target = ${SB#/}/app/resources/app.asar" "$SB/hooks/flux-claude-desktop.hook"
check "the pacman hook has its own copy of the patcher" cmp -s "$APP/live/patch.py" "$SB/lib/patch.py"
check "the other files of the archive are untouched" python3 -I - "$SB/asar.orig" "$SB/app/resources/app.asar" <<'PY'
import json, struct, sys
def get(p):
    d = open(p, "rb").read()
    h = json.loads(d[16:16 + struct.unpack("<I", d[12:16])[0]])
    s = 8 + struct.unpack("<I", d[4:8])[0]
    out = {}
    for name in ("package.json",):
        e = h["files"][name]; out[name] = d[s + int(e["offset"]):s + int(e["offset"]) + e["size"]]
    e = h["files"][".vite"]["files"]["build"]["files"]["index.js"]
    out["index.js"] = d[s + int(e["offset"]):s + int(e["offset"]) + e["size"]]
    return out
sys.exit(0 if get(sys.argv[1]) == get(sys.argv[2]) else 1)
PY
before="$(sha256sum "$SB/app/resources/app.asar")"
live env FLUX_CLAUDE_YES=1 bash "$LIVE" enable >/dev/null 2>&1
check "enable again changes nothing" [ "$(sha256sum "$SB/app/resources/app.asar")" = "$before" ]

# --- the hook in a stand-in for Electron -----------------------------------------
if command -v node >/dev/null; then
    mkdir -p "$SB/node/node_modules/electron"
    cat > "$SB/node/node_modules/electron/index.js" <<'JS'
const { EventEmitter } = require("events");
const app = new EventEmitter();            // Electron's app has no getAllWebContents
const all = [];
module.exports = { app, webContents: { getAllWebContents: () => all.slice() }, __all: all };
JS
    launcher | sed '/flux-claude-theme-hook end/q' > "$SB/node/hook.js"
    cat > "$SB/node/run.js" <<'JS'
const E = require("electron"), fs = require("fs"), { EventEmitter } = require("events");
const css = process.env.HOME + "/.config/Claude/flux-theme.css", calls = [];
fs.writeFileSync(css, "/* one */");
class WC extends EventEmitter {
    constructor() { super(); this.id = 1; }
    isDestroyed() { return false; }
    getURL() { return "https://claude.ai/new"; }
    async insertCSS(c) { calls.push("insert " + c); return "key" + calls.length; }
    async removeInsertedCSS(k) { calls.push("remove " + k); }
}
require("./hook.js");
const wc = new WC(); E.__all.push(wc); E.app.emit("web-contents-created", {}, wc); wc.emit("dom-ready");
setTimeout(() => { fs.writeFileSync(css + ".new", "/* two */"); fs.renameSync(css + ".new", css); }, 200);
setTimeout(() => { console.log(JSON.stringify(calls)); process.exit(0); }, 900);
JS
    out="$(cd "$SB/node" && HOME="$SB/home" node run.js)"
    check "the hook inserts the theme when a page loads" contains '"insert /* one */"' "$out"
    check "the hook swaps in a changed theme" contains '"remove key1","insert /* two */"' "$out"
    check "the hook keeps a log" grep -q "css changed, reinjecting" "$SB/home/.config/Claude/logs/flux-theme-hook.log"
fi

# --- disable ---------------------------------------------------------------------
out="$(live bash "$LIVE" disable 2>&1)"; code=$?
check "disable succeeds" [ "$code" -eq 0 ]
check "disable reports it" contains "back to its own colors" "$out"
check "status is off again" [ "$(live bash "$LIVE" status)" = off ]
check "the archive is back byte for byte" cmp -s "$SB/app/resources/app.asar" "$SB/asar.orig"
check "the binary is back byte for byte" cmp -s "$SB/app/claude-desktop" "$SB/bin.orig"
check "the pacman hook is gone" [ ! -e "$SB/hooks/flux-claude-desktop.hook" ]
check "its copy of the patcher is gone" [ ! -e "$SB/lib" ]

# --- an older hook (before the end marker) is replaced ----------------------------
setup old '/* flux-claude-theme-hook */
(()=>{try{require("electron").app.getAllWebContents()}catch(_){}})();
"use strict";require("./index.js");
'
check "an older hook counts as off" [ "$(live bash "$LIVE" status)" = off ]
live env FLUX_CLAUDE_YES=1 bash "$LIVE" enable >/dev/null 2>&1
check "enable replaces an older hook" [ "$(live bash "$LIVE" status)" = on ]
check "only one hook is in the launcher" [ "$(launcher | grep -c 'flux-claude-theme-hook v2')" -eq 1 ]
live bash "$LIVE" disable >/dev/null 2>&1
check "disable leaves the app's own launcher" [ "$(launcher)" = '"use strict";require("./index.js");' ]

# --- the installer (install/modules/claude_desktop.sh) ---------------------------
# Runs setup_claude_desktop with the given optional picks.
installer() {
    mkdir -p "$SB/bin"
    printf '#!/bin/sh\nexit 0\n' > "$SB/bin/claude-desktop"
    chmod +x "$SB/bin/claude-desktop"
    HOME="$SB/home" XDG_STATE_HOME="$SB/home/.local/state" PATH="$SB/bin:$PATH" \
        FLUX_CLAUDE_APP_DIR="${APP_DIR:-$SB/app}" FLUX_PACMAN_HOOKS="$SB/hooks" FLUX_CLAUDE_LIB="$SB/lib" \
        FLUX_SUDO="" FLUX_DIR="" PROJECT_ROOT="$REPO_ROOT" REPO_ROOT="$REPO_ROOT" bash -c '
        set -uo pipefail
        t() { printf "%s" "$1"; }
        t_or() { printf "%s" "$2"; }
        FAILED_PKGS=()
        source "$REPO_ROOT/install/modules/deps.sh"
        source "$REPO_ROOT/install/modules/claude_desktop.sh"
        set_optional_pkgs "$@" 2>/dev/null
        setup_claude_desktop "$REPO_ROOT"
        echo "FAILED=${FAILED_PKGS[*]}"
    ' _ "$@"
}

setup installer
out="$(installer firefox 2>&1)"
check "not picked: the app is left alone" cmp -s "$SB/app/resources/app.asar" "$SB/asar.orig"
check "not picked: nothing is printed" [ "$out" = "FAILED=" ]
out="$(installer claude-desktop 2>&1)"
check "picked: Claude follows the wallpaper" [ "$(live bash "$LIVE" status)" = on ]
check "picked: the installer says so" contains "changes colors with the wallpaper" "$out"
check "picked: no failure listed" [ "$(tail -1 <<< "$out")" = "FAILED=" ]
out="$(APP_DIR="$SB/nowhere" installer claude-desktop 2>&1)"
check "no install folder: skipped quietly" [ "$(tail -1 <<< "$out")" = "FAILED=" ]
setup readonly
chmod a-w "$SB/app/resources" "$SB/app"
out="$(installer claude-desktop 2>&1)"
chmod u+w "$SB/app/resources" "$SB/app"
check "a failed patch is listed in the summary" [ "$(tail -1 <<< "$out")" = "FAILED=claude-desktop:live" ]
check "a failed patch says what to run" contains "fluxsh set theme live claude-desktop on" "$out"

echo "claude_live_test: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
