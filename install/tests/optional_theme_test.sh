#!/usr/bin/env bash
# An optional app the installer can theme (a "theme" id in
# install/optional-packages.json) is added to theme.apps when it is picked.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PASS=0
FAIL=0

assert_eq() {
    local label="$1" expected="$2" actual="$3"
    if [[ "$expected" == "$actual" ]]; then
        PASS=$((PASS + 1))
    else
        echo "FAIL: $label (expected='$expected', actual='$actual')"
        FAIL=$((FAIL + 1))
    fi
}

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

# Runs enable_optional_app_themes with the given optional picks against a
# settings.json holding $2 (empty: no file). Prints the file afterwards.
run_themes() {
    local root="$1" settings="$2"
    shift 2
    local home="$TMP_ROOT/home"
    rm -rf "$home"
    mkdir -p "$home/.config/flux"
    [ -n "$settings" ] && printf '%s\n' "$settings" > "$home/.config/flux/settings.json"
    HOME="$home" XDG_CONFIG_HOME="$home/.config" PROJECT_ROOT="$root" REPO_ROOT="$REPO_ROOT" bash -c '
        set -euo pipefail
        t() { printf "%s" "$1"; }
        t_or() { printf "%s" "$2"; }
        source "$REPO_ROOT/install/modules/deps.sh"
        source "$REPO_ROOT/install/modules/config.sh"
        set_optional_pkgs "$@" 2>/dev/null
        enable_optional_app_themes "$PROJECT_ROOT"
    ' _ "$@"
    [ -f "$home/.config/flux/settings.json" ] && cat "$home/.config/flux/settings.json"
    return 0
}

apps_of() { jq -c '.theme.apps' <<< "$1"; }

# The shipped catalog maps Zen to its theme.
out="$(run_themes "$REPO_ROOT" '{"theme": {"matugen": true, "mode": "dark"}, "dock": {"x": 1}}' zen-browser-bin)"
assert_eq "zen joins the default apps" '["bash","borders","cava","gtk","kitty","qt","zen-browser"]' "$(apps_of "$out")"
assert_eq "other theme keys stay" 'true dark' "$(jq -r '"\(.theme.matugen) \(.theme.mode)"' <<< "$out")"
assert_eq "other settings stay" '1' "$(jq -r '.dock.x' <<< "$out")"

out="$(run_themes "$REPO_ROOT" '{"theme": {"apps": ["kitty"]}}' zen-browser-bin)"
assert_eq "a chosen list keeps its choice" '["kitty","zen-browser"]' "$(apps_of "$out")"

out="$(run_themes "$REPO_ROOT" '{"theme": {"apps": ["zen-browser", "gtk"]}}' zen-browser-bin)"
assert_eq "zen is not added twice" '["zen-browser","gtk"]' "$(apps_of "$out")"

before='{"theme": {"apps": ["kitty"]}}'
out="$(run_themes "$REPO_ROOT" "$before" firefox glab)"
assert_eq "picks without a theme change nothing" "$(jq -c . <<< "$before")" "$(jq -c . <<< "$out")"

out="$(run_themes "$REPO_ROOT" '{"theme": {}}')"
assert_eq "no picks change nothing" '{"theme":{}}' "$(jq -c . <<< "$out")"

out="$(run_themes "$REPO_ROOT" '' zen-browser-bin)"
assert_eq "no settings file is left alone" '' "$out"

# A theme id with no app behind it is skipped.
fake="$TMP_ROOT/fake"
mkdir -p "$fake/install" "$fake/src/assets/matugen/apps/real/"
cp -r "$REPO_ROOT/src/assets/matugen/apps/kitty" "$fake/src/assets/matugen/apps/"
printf '{"name": "Real", "templates": []}\n' > "$fake/src/assets/matugen/apps/real/app.json"
cat > "$fake/install/optional-packages.json" <<'JSON'
{"categories": [{"id": "x", "label": "X", "packages": [
  {"name": "real-bin", "theme": "real"},
  {"name": "ghost-bin", "theme": "ghost"},
  {"name": "odd-bin", "theme": "../kitty"}
]}]}
JSON
out="$(run_themes "$fake" '{}' real-bin ghost-bin odd-bin)"
assert_eq "only themes that exist are added" '["kitty","real"]' "$(apps_of "$out")"

echo "optional_theme_test: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
