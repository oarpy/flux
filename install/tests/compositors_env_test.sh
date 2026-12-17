#!/usr/bin/env bash
# FLUX_COMPOSITORS fixes the compositor(s) the installer targets, without
# detection. Used by flux-iso's first boot, where no compositor runs yet.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PASS=0
FAIL=0

assert_eq() {
    local label="$1" expected="$2" actual="$3"
    if [[ "$expected" == "$actual" ]]; then
        PASS=$((PASS + 1))
    else
        echo "FAIL: $label (expected '$expected', got '$actual')"
        FAIL=$((FAIL + 1))
    fi
}

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

# Runs init_compositor_detection in a clean shell after evaluating $1.
detect() {
    REPO_ROOT="$REPO_ROOT" STATE="$TMP_ROOT" ASSIGN="$1" bash -c '
        t() { printf "%s" "$1"; }
        pm_is_installed() { return 1; }
        pgrep() { return 1; }
        source "$REPO_ROOT/install/modules/deps.sh"
        source "$REPO_ROOT/install/modules/ui.sh"
        unset XDG_CURRENT_DESKTOP DESKTOP_SESSION HYPRLAND_INSTANCE_SIGNATURE SWAYSOCK MANGO_INSTANCE_SIGNATURE UMBRIEL_SOCKET FLUX_COMPOSITORS
        export XDG_STATE_HOME="$STATE/state"
        eval "$ASSIGN"
        init_compositor_detection
        printf "%s|%s|%s" "${SELECTED_COMPOSITORS[*]}" "$DETECTED_COMPOSITOR_LABEL" "$UNSUPPORTED_COMPOSITOR_DETECTED"
    '
}

assert_eq "single"             "mango|mango|false"                  "$(detect 'FLUX_COMPOSITORS=mango')"
assert_eq "several"            "hyprland niri|hyprland,niri|false"  "$(detect 'FLUX_COMPOSITORS="hyprland niri"')"
assert_eq "dedupe+lowercase"   "hyprland|hyprland|false"            "$(detect 'FLUX_COMPOSITORS="Hyprland hyprland"')"
assert_eq "unknown dropped"    "sway|sway|false"                    "$(detect 'FLUX_COMPOSITORS="kde sway"')"
assert_eq "only unknown=unset" "$(detect '')"                       "$(detect 'FLUX_COMPOSITORS=kde')"
assert_eq "empty=unset"        "$(detect '')"                       "$(detect 'FLUX_COMPOSITORS=')"
assert_eq "beats running"      "niri|niri|false"                    "$(detect 'FLUX_COMPOSITORS=niri; HYPRLAND_INSTANCE_SIGNATURE=x')"

echo "compositors_env_test: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
