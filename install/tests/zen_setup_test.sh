#!/usr/bin/env bash
# Zen picked in the installer (install/modules/zen.sh), in a sandbox: a fake
# install folder, a fake policies path, no sudo. A stub zen-browser makes the
# profile; with ZEN_REAL=1 the real Zen does, in a throwaway HOME.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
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
BW='{446900e4-71c2-419f-a6a7-df9c091e268b}'

setup() {
    SB="$TMP_ROOT/$1"
    mkdir -p "$SB/zen/distribution" "$SB/home/.config" "$SB/bin" "$SB/etc"
    printf '[App]\nName=Zen\n' > "$SB/zen/application.ini"
    printf '{"policies": {"DisableAppUpdate": true}}\n' > "$SB/zen/distribution/policies.json"
    # stands in for Zen: --screenshot makes the default profile and quits
    cat > "$SB/bin/zen-browser" <<'SH'
#!/usr/bin/env bash
[ "$1" = --headless ] && [ "$2" = --screenshot ] || exit 9
dir="$XDG_CONFIG_HOME/zen/abcd.Default (release)"
mkdir -p "$dir"
printf 'user_pref("browser.startup.homepage_override.mstone", "1");\n' > "$dir/prefs.js"
SH
    chmod +x "$SB/bin/zen-browser"
}

# Runs setup_zen_browser (or the snippet given) with the given optional picks.
run() {
    local snippet="$1"
    shift
    HOME="$SB/home" XDG_CONFIG_HOME="$SB/home/.config" XDG_STATE_HOME="$SB/home/.local/state" \
        XDG_CACHE_HOME="$SB/home/.cache" \
        PATH="$SB/bin:$PATH" FLUX_ZEN_PROGRAM_DIR="$SB/zen" FLUX_ZEN_POLICIES="$SB/etc/zen/policies.json" \
        FLUX_SUDO="" FLUX_DIR="" PROJECT_ROOT="$REPO_ROOT" REPO_ROOT="$REPO_ROOT" bash -c '
        set -uo pipefail
        t() { printf "%s" "$1"; }
        t_or() { printf "%s" "$2"; }
        FAILED_PKGS=()
        source "$REPO_ROOT/install/modules/deps.sh"
        source "$REPO_ROOT/install/modules/zen.sh"
        set_optional_pkgs "${@:2}" 2>/dev/null
        eval "$1"
        echo "FAILED=${FAILED_PKGS[*]}"
    ' _ "$snippet" "$@"
}

POL() { jq -c "$1" "$SB/etc/zen/policies.json"; }
PROFILE() { printf '%s' "$SB/home/.config/zen/abcd.Default (release)"; }

# --- not picked: nothing happens ---------------------------------------------
setup none
out="$(run 'setup_zen_browser "$PROJECT_ROOT"' firefox)"
check "zen not picked writes no policies" [ ! -e "$SB/etc/zen/policies.json" ]
check "zen not picked makes no profile" [ ! -d "$SB/home/.config/zen" ]

# --- fresh install -------------------------------------------------------------
setup fresh
out="$(run 'setup_zen_browser "$PROJECT_ROOT"' zen-browser-bin)"
check "nothing failed" contains "FAILED=" "$out"
check "nothing failed (empty)" [ "$(grep '^FAILED=' <<< "$out")" = "FAILED=" ]
check "bitwarden is installed by policy" \
    [ "$(POL ".policies.ExtensionSettings[\"$BW\"].installation_mode")" = '"normal_installed"' ]
check "bitwarden comes from AMO" \
    contains "addons.mozilla.org/firefox/downloads/latest/bitwarden-password-manager" "$(POL ".policies.ExtensionSettings[\"$BW\"].install_url")"
check "bitwarden is pinned to the toolbar" \
    [ "$(POL ".policies.ExtensionSettings[\"$BW\"].default_area")" = '"navbar"' ]
check "the package's policies carry over" [ "$(POL '.policies.DisableAppUpdate')" = true ]
check "a profile was made" [ -f "$(PROFILE)/prefs.js" ]
check "the welcome is marked seen" grep -qxF 'user_pref("zen.welcome-screen.seen", true);' "$(PROFILE)/user.js"
check "live colors: the loader is in the install folder" \
    cmp -s "$REPO_ROOT/src/assets/matugen/apps/zen-browser/live/fx-autoconfig/program/config.js" "$SB/zen/config.js"
check "live colors: the profile loads each new flux.css" [ -f "$(PROFILE)/chrome/JS/flux-zen.sys.mjs" ]
check "live colors: the profile has the loader's utils" [ -f "$(PROFILE)/chrome/utils/boot.sys.mjs" ]
check "live colors are on" [ "$(run 'bash "$(zen_app_dir "$PROJECT_ROOT")/live.sh" status' zen-browser-bin | head -1)" = on ]

# --- a second run changes nothing ---------------------------------------------
before="$(cat "$SB/etc/zen/policies.json" "$(PROFILE)/user.js")"
touch -d '2000-01-01' "$SB/etc/zen/policies.json"
run 'setup_zen_browser "$PROJECT_ROOT"' zen-browser-bin >/dev/null
check "rerun leaves policies and user.js as they were" [ "$before" = "$(cat "$SB/etc/zen/policies.json" "$(PROFILE)/user.js")" ]
check "rerun doesn't rewrite policies" [ "$(stat -c %Y "$SB/etc/zen/policies.json")" = "$(date -d '2000-01-01' +%s)" ]

# --- policies someone already has ---------------------------------------------
setup existing
mkdir -p "$SB/etc/zen"
cat > "$SB/etc/zen/policies.json" <<JSON
{"policies": {"DisableAppUpdate": false, "DisableTelemetry": true,
  "ExtensionSettings": {"uBlock0@raymondhill.net": {"installation_mode": "force_installed"},
                        "$BW": {"installation_mode": "blocked"}}}}
JSON
out="$(run 'zen_install_bitwarden "$PROJECT_ROOT"; echo "code=$?"' zen-browser-bin)"
check "existing file: success" contains "code=0" "$out"
check "existing policies win over the package's" [ "$(POL '.policies.DisableAppUpdate')" = false ]
check "other policies stay" [ "$(POL '.policies.DisableTelemetry')" = true ]
check "other extensions stay" [ "$(POL '.policies.ExtensionSettings["uBlock0@raymondhill.net"].installation_mode')" = '"force_installed"' ]
check "a Bitwarden choice of someone's own stays" [ "$(POL ".policies.ExtensionSettings[\"$BW\"].installation_mode")" = '"blocked"' ]

# --- a broken file is left alone ------------------------------------------------
setup broken
mkdir -p "$SB/etc/zen"
printf '{not json' > "$SB/etc/zen/policies.json"
out="$(run 'setup_zen_browser "$PROJECT_ROOT"' zen-browser-bin 2>&1)"
check "broken policies are reported" contains "zen:bitwarden" "$out"
check "broken policies are left alone" [ "$(cat "$SB/etc/zen/policies.json")" = '{not json' ]
check "the profile is still made" [ -f "$(PROFILE)/user.js" ]

# --- no install folder (Flatpak): skipped quietly --------------------------------
setup flatpak
out="$(run 'FLUX_ZEN_PROGRAM_DIR="$HOME/nowhere" setup_zen_browser "$PROJECT_ROOT"' zen-browser-bin 2>&1)"
check "no install folder writes no policies" [ ! -e "$SB/etc/zen/policies.json" ]
check "no install folder is not a failure" [ "$(grep '^FAILED=' <<< "$out")" = "FAILED=" ]
check "no install folder: no live colors in the profile" [ ! -e "$(PROFILE)/chrome/JS/flux-zen.sys.mjs" ]

# --- another autoconfig script in the install folder is left alone ----------------
setup foreign
printf '// someone else\n' > "$SB/zen/config.js"
out="$(run 'setup_zen_browser "$PROJECT_ROOT"' zen-browser-bin 2>&1)"
check "foreign config.js stays" [ "$(cat "$SB/zen/config.js")" = '// someone else' ]
check "foreign config.js is not a failure" [ "$(grep '^FAILED=' <<< "$out")" = "FAILED=" ]
check "foreign config.js: no live colors in the profile" [ ! -e "$(PROFILE)/chrome/JS/flux-zen.sys.mjs" ]

# --- a profile Zen already uses keeps its welcome state -------------------------------
setup used
mkdir -p "$SB/home/.config/zen/used.Default"
printf 'user_pref("zen.welcome-screen.seen", true);\n' > "$SB/home/.config/zen/used.Default/prefs.js"
printf 'user_pref("a.b", 1);' > "$SB/home/.config/zen/used.Default/user.js"
run 'setup_zen_browser "$PROJECT_ROOT"' zen-browser-bin >/dev/null
check "an existing profile means no first run" [ ! -d "$(PROFILE)" ]
check "a profile that saw the welcome keeps its user.js" [ "$(cat "$SB/home/.config/zen/used.Default/user.js")" = 'user_pref("a.b", 1);' ]
printf 'user_pref("other", 1);\n' > "$SB/home/.config/zen/used.Default/prefs.js"
run 'zen_skip_welcome' zen-browser-bin >/dev/null
check "user.js without a final newline gets one first" \
    [ "$(sed -n 1p "$SB/home/.config/zen/used.Default/user.js")" = 'user_pref("a.b", 1);' ]
check "and then the welcome pref" grep -qxF 'user_pref("zen.welcome-screen.seen", true);' "$SB/home/.config/zen/used.Default/user.js"

# --- the real Zen, when asked ---------------------------------------------------
if [ "${ZEN_REAL:-0}" = 1 ] && command -v zen-browser >/dev/null; then
    setup real
    rm "$SB/bin/zen-browser"
    out="$(HOME="$SB/home" XDG_CACHE_HOME="$SB/home/.cache" run 'zen_first_run && zen_skip_welcome; echo "code=$?"' zen-browser-bin)"
    check "real zen: first run succeeds" contains "code=0" "$out"
    prof="$(ls -d "$SB/home/.config/zen/"*/prefs.js 2>/dev/null | head -1)"
    check "real zen: a profile with prefs.js" [ -n "$prof" ]
    check "real zen: welcome pref in user.js" grep -qsF 'zen.welcome-screen.seen", true' "$(dirname "$prof")/user.js"
    left=""
    for pid in $(pgrep -x 'zen-bin|zen|zen-browser'); do
        tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null | grep -qxF "HOME=$SB/home" && left+=" $pid"
    done
    check "real zen: no zen left running" [ -z "$left" ]
fi

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
