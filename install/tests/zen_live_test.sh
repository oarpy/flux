#!/usr/bin/env bash
# Live colours for Zen (src/assets/matugen/apps/zen-browser/live.sh), in a
# sandbox: a fake install folder and fake profiles, no sudo.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
APP="$REPO_ROOT/src/assets/matugen/apps/zen-browser"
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

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

setup() {
    SB="$TMP_ROOT/$1"
    mkdir -p "$SB/zen/defaults/pref" "$SB/home/.config/zen/a.Default" "$SB/home/.config/zen/b.Work" \
        "$SB/home/.config/zen/empty" "$SB/cache"
    printf '[App]\nName=Zen\n' > "$SB/zen/application.ini"
    printf 'pref("app.update.channel", "release");\n' > "$SB/zen/defaults/pref/channel-prefs.js"
    : > "$SB/home/.config/zen/a.Default/prefs.js"
    : > "$SB/home/.config/zen/b.Work/prefs.js"
    PA="$SB/home/.config/zen/a.Default"
    PB="$SB/home/.config/zen/b.Work"
}

live() {
    HOME="$SB/home" XDG_CONFIG_HOME="$SB/home/.config" XDG_CACHE_HOME="$SB/cache" \
        FLUX_ZEN_PROGRAM_DIR="$SB/zen" FLUX_SUDO="" FLUX_DIR="" "$@"
}

# --- status before anything is installed -------------------------------------
setup fresh
check "status is off with profiles and no loader" [ "$(live bash "$LIVE" status)" = off ]
check "status is unsupported without an install folder" \
    [ "$(FLUX_ZEN_PROGRAM_DIR="$SB/nowhere" bash "$LIVE" status)" = unsupported ]

# --- enable needs a yes -------------------------------------------------------
out="$(live bash "$LIVE" enable </dev/null 2>&1)"
check "enable without a terminal changes nothing" [ ! -e "$SB/zen/config.js" ]
check "enable without a terminal says so" contains "Nothing was changed" "$out"
check "enable warns about the loader's rights" contains "full rights" "$out"

# --- enable -------------------------------------------------------------------
mkdir -p "$SB/cache/zen/a.Default/startupCache"
out="$(live env FLUX_ZEN_YES=1 bash "$LIVE" enable 2>&1)"; code=$?
check "enable succeeds" [ "$code" -eq 0 ]
check "the loader goes into the install folder" cmp -s "$APP/live/fx-autoconfig/program/config.js" "$SB/zen/config.js"
check "the loader's prefs go next to it" \
    cmp -s "$APP/live/fx-autoconfig/program/defaults/pref/config-prefs.js" "$SB/zen/defaults/pref/config-prefs.js"
check "Zen's own prefs stay" [ -f "$SB/zen/defaults/pref/channel-prefs.js" ]
for p in "$PA" "$PB"; do
    check "${p##*/}: module installed" cmp -s "$APP/live/flux-zen.sys.mjs" "$p/chrome/JS/flux-zen.sys.mjs"
    check "${p##*/}: fx-autoconfig utils installed" [ -f "$p/chrome/utils/boot.sys.mjs" ]
    check "${p##*/}: utils marked as Flux's" [ -f "$p/chrome/utils/.flux" ]
done
check "a folder without prefs.js is not a profile" [ ! -e "$SB/home/.config/zen/empty/chrome" ]
check "the startup cache of a closed Zen is cleared" [ ! -e "$SB/cache/zen/a.Default/startupCache" ]
check "enable asks for a restart" contains "Restart Zen" "$out"
check "status is on" [ "$(live bash "$LIVE" status)" = on ]

# --- a profile added later ----------------------------------------------------
mkdir -p "$SB/home/.config/zen/c.New" && : > "$SB/home/.config/zen/c.New/prefs.js"
check "status is off while a profile lacks the module" [ "$(live bash "$LIVE" status)" = off ]
live env FLUX_ZEN_YES=1 bash "$LIVE" enable >/dev/null 2>&1
check "enabling again wires the new profile" [ -f "$SB/home/.config/zen/c.New/chrome/JS/flux-zen.sys.mjs" ]
check "status is on again" [ "$(live bash "$LIVE" status)" = on ]

# --- a running Zen keeps its startup cache ------------------------------------
rm -f "$PA/chrome/JS/flux-zen.sys.mjs"
mkdir -p "$SB/cache/zen/a.Default/startupCache"
ln -s "host:+$$" "$PA/lock"
out="$(live env FLUX_ZEN_YES=1 bash "$LIVE" enable 2>&1)"
check "a running Zen's startup cache stays" [ -d "$SB/cache/zen/a.Default/startupCache" ]
check "a running Zen is asked to restart" contains "Restart Zen" "$out"
rm -f "$PA/lock"

# --- disable ------------------------------------------------------------------
out="$(live bash "$LIVE" disable 2>&1)"; code=$?
check "disable succeeds" [ "$code" -eq 0 ]
check "disable reports it" contains "Live colors are off" "$out"
check "the loader leaves the install folder" [ ! -e "$SB/zen/config.js" ]
check "its prefs leave too" [ ! -e "$SB/zen/defaults/pref/config-prefs.js" ]
check "Zen's own prefs stay after disable" [ -f "$SB/zen/defaults/pref/channel-prefs.js" ]
for p in "$PA" "$PB"; do
    check "${p##*/}: module removed" [ ! -e "$p/chrome/JS/flux-zen.sys.mjs" ]
    check "${p##*/}: utils removed" [ ! -e "$p/chrome/utils" ]
    check "${p##*/}: empty loader folders removed" [ ! -e "$p/chrome/JS" ]
done
check "status is off after disable" [ "$(live bash "$LIVE" status)" = off ]

# --- someone else's fx-autoconfig ---------------------------------------------
setup shared
mkdir -p "$PB/chrome/utils" "$PB/chrome/JS"
echo "their boot" > "$PB/chrome/utils/boot.sys.mjs"
echo "their script" > "$PB/chrome/JS/theirs.uc.js"
live env FLUX_ZEN_YES=1 bash "$LIVE" enable >/dev/null 2>&1
check "their utils are left alone" [ "$(cat "$PB/chrome/utils/boot.sys.mjs")" = "their boot" ]
check "their profile still gets the module" [ -f "$PB/chrome/JS/flux-zen.sys.mjs" ]
check "their utils are not marked" [ ! -e "$PB/chrome/utils/.flux" ]
out="$(live bash "$LIVE" disable 2>&1)"
check "the loader stays while their scripts need it" [ -f "$SB/zen/config.js" ]
check "disable says why the loader stays" contains "stays" "$out"
check "their utils survive disable" [ "$(cat "$PB/chrome/utils/boot.sys.mjs")" = "their boot" ]
check "their scripts survive disable" [ -f "$PB/chrome/JS/theirs.uc.js" ]
check "our module is gone from their profile" [ ! -e "$PB/chrome/JS/flux-zen.sys.mjs" ]

# --- another autoconfig script ------------------------------------------------
setup foreign
echo '// skip 1st line
lockPref("browser.startup.homepage", "about:blank");' > "$SB/zen/config.js"
check "status is foreign" [ "$(live bash "$LIVE" status)" = foreign ]
live env FLUX_ZEN_YES=1 bash "$LIVE" enable >/dev/null 2>&1; code=$?
check "enable refuses to replace it" [ "$code" -eq 3 ]
check "the other script is untouched" contains "lockPref" "$(cat "$SB/zen/config.js")"
check "no profile is wired" [ ! -e "$PA/chrome/JS/flux-zen.sys.mjs" ]

# --- no profile yet -----------------------------------------------------------
setup noprofile
rm -f "$PA/prefs.js" "$PB/prefs.js"
out="$(live env FLUX_ZEN_YES=1 bash "$LIVE" enable 2>&1)"; code=$?
check "enable without a profile fails" [ "$code" -ne 0 ]
check "and says to start Zen once" contains "Start Zen once" "$out"
check "and installs no loader" [ ! -e "$SB/zen/config.js" ]

echo "Passed: $PASS, Failed: $FAIL"
[ "$FAIL" -eq 0 ]
