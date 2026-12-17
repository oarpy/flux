#!/usr/bin/env bash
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

assert_contains() {
    local label="$1" needle="$2" haystack="$3"
    if [[ "$haystack" == *"$needle"* ]]; then
        PASS=$((PASS + 1))
    else
        echo "FAIL: $label (missing '$needle' in '$haystack')"
        FAIL=$((FAIL + 1))
    fi
}

# Runs a snippet with deps.sh loaded and the package manager stubbed out.
# The stubs record what install_dependencies asks for instead of touching
# the system.
run_deps() {
    local root="$1" snippet="$2"
    PROJECT_ROOT="$root" REPO_ROOT="$REPO_ROOT" OPT_SDDM=false SELF_UPDATE_MODE=true bash -c '
        set -euo pipefail
        t() { printf "%s" "$1"; }
        source "$REPO_ROOT/install/modules/deps.sh"
        PM_EXTRA_PKGS=()
        pm_remove_conflicting_pkg() { :; }
        pm_full_upgrade() { :; }
        pm_sync_repos() { :; }
        pm_bootstrap_helper() { :; }
        pm_missing_pkgs() { printf "%s\n" "$@" > "$PROJECT_ROOT/requested"; printf "%s\n" "$@"; }
        pm_install_batch() { PM_BATCH_LEFT=(); }
        ensure_quickshell_version() { :; }
        install_fonts() { :; }
        configure_qt_icon_theme() { :; }
        '"$snippet"'
    '
}

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

# The catalog shipped with the repo.
names="$(run_deps "$REPO_ROOT" 'optional_catalog_names | tr "\n" " "')"
for wanted in zen-browser-bin teams-for-linux github-cli glab; do
    assert_contains "catalog lists $wanted" " $wanted " " $names"
done

out="$(run_deps "$REPO_ROOT" 'set_optional_pkgs glab not-a-real-pkg github-cli glab 2>/dev/null; printf "%s" "${OPTIONAL_PKGS[*]}"')"
assert_eq "only catalog names are kept, once, in order" "glab github-cli" "$out"

err="$(run_deps "$REPO_ROOT" 'set_optional_pkgs not-a-real-pkg' 2>&1 >/dev/null)"
assert_contains "unknown names are reported" "not-a-real-pkg" "$err"

out="$(run_deps "$REPO_ROOT" 'set_optional_pkgs; printf "%s" "${#OPTIONAL_PKGS[@]}"')"
assert_eq "no names selects nothing" "0" "$out"

# A tree without a catalog offers nothing and never fails.
mkdir -p "$TMP_ROOT/nocat/install"
out="$(run_deps "$TMP_ROOT/nocat" 'set_optional_pkgs glab 2>/dev/null; printf "%s" "${#OPTIONAL_PKGS[@]}"')"
assert_eq "missing catalog selects nothing" "0" "$out"

# Selected optionals are requested together with the required packages.
mkdir -p "$TMP_ROOT/run/install"
cp "$REPO_ROOT/install/optional-packages.json" "$TMP_ROOT/run/install/"
run_deps "$TMP_ROOT/run" 'set_optional_pkgs zen-browser-bin glab; install_dependencies current true hyprland >/dev/null'
requested="$(tr '\n' ' ' < "$TMP_ROOT/run/requested")"
assert_contains "required packages are requested" " quickshell " " $requested"
assert_contains "optional zen-browser-bin is requested" " zen-browser-bin " " $requested"
assert_contains "optional glab is requested" " glab " " $requested"

run_deps "$TMP_ROOT/run" 'install_dependencies current true hyprland >/dev/null'
requested="$(tr '\n' ' ' < "$TMP_ROOT/run/requested")"
if [[ " $requested " == *" glab "* ]]; then
    echo "FAIL: optionals are not installed unless selected"
    FAIL=$((FAIL + 1))
else
    PASS=$((PASS + 1))
fi

# An optional app is skipped when what it provides is already installed
# (e.g. CachyOS ships pdfcraft, which conflicts with artcraft-pdfcraft-bin).
checks="$(run_deps "$REPO_ROOT" 'optional_catalog_checks | tr "\n" " "')"
assert_contains "catalog checks the provided name" " pdfcraft " " $checks"
run_deps "$TMP_ROOT/run" 'pm_missing_pkgs() { local p; for p in "$@"; do [ "$p" = pdfcraft ] || echo "$p"; done; printf "%s\n" "$@" > "$PROJECT_ROOT/requested"; }
    set_optional_pkgs artcraft-pdfcraft-bin glab; install_dependencies current true hyprland >/dev/null'
requested="$(tr '\n' ' ' < "$TMP_ROOT/run/requested")"
if [[ " $requested " == *" artcraft-pdfcraft-bin "* ]]; then
    echo "FAIL: optional app is not reinstalled when its provided name is present ($requested)"
    FAIL=$((FAIL + 1))
else
    PASS=$((PASS + 1))
fi
assert_contains "other optionals are still requested" " glab " " $requested"

# step_runner turns OPTIONAL_PKGS_STR into the validated list.
grep -q 'set_optional_pkgs' "$REPO_ROOT/install/modules/step_runner.sh" \
    && PASS=$((PASS + 1)) || { echo "FAIL: step_runner does not read OPTIONAL_PKGS_STR"; FAIL=$((FAIL + 1)); }

# --- AI agents -------------------------------------------------------------

for wanted in claude-code claude-desktop opencode opencode-desktop gentle-shell gentle-shell-gpui-bin; do
    assert_contains "catalog lists agent $wanted" " $wanted " " $names"
done

out="$(run_deps "$REPO_ROOT" 'set_optional_pkgs gentle-shell-gpui-bin; printf "%s" "${OPTIONAL_PKGS[*]}"')"
assert_eq "Gentle Shell Desktop brings Gentle Shell" "gentle-shell-gpui-bin gentle-shell" "$out"

out="$(run_deps "$REPO_ROOT" 'set_optional_pkgs gentle-shell gentle-shell-gpui-bin; printf "%s" "${OPTIONAL_PKGS[*]}"')"
assert_eq "a required entry already picked is not repeated" "gentle-shell gentle-shell-gpui-bin" "$out"

# npm entries never reach pacman; they are listed with their npm package.
NPM_STUB='pm_missing_pkgs() { printf "%s\n" "$@"; }'
out="$(HOME="$TMP_ROOT/home" run_deps "$REPO_ROOT" "$NPM_STUB"'
    set_optional_pkgs gentle-shell glab; optional_pkgs_to_install | tr "\n" " "')"
assert_eq "npm entries are not pacman packages" "glab " "$out"
out="$(HOME="$TMP_ROOT/home" run_deps "$REPO_ROOT" 'set_optional_pkgs gentle-shell glab; optional_npm_pkgs_to_install')"
assert_eq "npm entries are listed with their npm package and command" "gentle-shell	gentle-pi	gentle-shell" "$out"

out="$(HOME="$TMP_ROOT/home" run_deps "$REPO_ROOT" 'set_optional_pkgs claude-code; optional_support_pkgs | tr "\n" " "')"
assert_eq "an agent that uses engram-bin pulls it in" "engram-bin " "$out"
out="$(HOME="$TMP_ROOT/home" run_deps "$REPO_ROOT" 'set_optional_pkgs gentle-shell; optional_support_pkgs | tr "\n" " "')"
assert_eq "Gentle Shell needs node and npm, not engram-bin" "nodejs npm " "$out"
out="$(HOME="$TMP_ROOT/home" run_deps "$REPO_ROOT" 'set_optional_pkgs glab; optional_support_pkgs | tr "\n" " "')"
assert_eq "no agent, no support packages" "" "$out"

out="$(run_deps "$REPO_ROOT" 'set_optional_pkgs claude-code opencode-desktop gentle-shell-gpui-bin glab; optional_engram_ids | tr "\t\n" ": "')"
assert_eq "engram ids of the picked agents" "claude-code:claude-code opencode-desktop:opencode gentle-shell-gpui-bin:gentle-shell gentle-shell:gentle-shell " "$out"

# An npm app installed in ~/.local/bin counts as installed, without pacman.
mkdir -p "$TMP_ROOT/home/.local/bin"
printf '#!/bin/sh\n' > "$TMP_ROOT/home/.local/bin/gentle-shell"
chmod +x "$TMP_ROOT/home/.local/bin/gentle-shell"
out="$(HOME="$TMP_ROOT/home" run_deps "$REPO_ROOT" "$NPM_STUB"'
    optional_missing_checks | tr "\n" " "')"
if [[ " $out " == *" gentle-shell "* ]]; then
    echo "FAIL: an npm app in ~/.local/bin is reported missing"
    FAIL=$((FAIL + 1))
else
    PASS=$((PASS + 1))
fi
assert_contains "pacman apps are still checked" " claude-code " " $out"
out="$(HOME="$TMP_ROOT/home" run_deps "$REPO_ROOT" 'set_optional_pkgs gentle-shell; optional_npm_pkgs_to_install; optional_support_pkgs')"
assert_eq "an installed npm app is not installed again" "" "$out"
rm -rf "$TMP_ROOT/home"

# install_dependencies requests engram-bin and installs npm apps after pacman.
run_deps "$TMP_ROOT/run" 'set_optional_pkgs claude-code; install_dependencies current true hyprland >/dev/null'
requested="$(tr '\n' ' ' < "$TMP_ROOT/run/requested")"
assert_contains "engram-bin is requested with an agent" " engram-bin " " $requested"

out="$(HOME="$TMP_ROOT/home" run_deps "$TMP_ROOT/run" '
    npm() { printf "%s\n" "$*" > "$PROJECT_ROOT/npm-args"; return 0; }
    set_optional_pkgs gentle-shell; install_dependencies current true hyprland >/dev/null; printf "%s" "${FAILED_PKGS[*]}"')"
assert_eq "a working npm install fails nothing" "" "$out"
assert_eq "npm installs to ~/.local" "install -g --prefix $TMP_ROOT/home/.local gentle-pi" "$(cat "$TMP_ROOT/run/npm-args")"

# The command is linked into the system bin too: a session started by a
# display manager may not have ~/.local/bin in its PATH, and Gentle Shell
# Desktop runs gentle-shell.
FLUX_SYSTEM_PREFIX="$TMP_ROOT/sys" HOME="$TMP_ROOT/home" run_deps "$TMP_ROOT/run" '
    sudo() { "$@"; }
    npm() { mkdir -p "$HOME/.local/bin"; printf "#!/bin/sh\n" > "$HOME/.local/bin/gentle-shell"; chmod +x "$HOME/.local/bin/gentle-shell"; }
    set_optional_pkgs gentle-shell; install_dependencies current true hyprland >/dev/null'
assert_eq "npm command is linked into the system bin" "$TMP_ROOT/home/.local/bin/gentle-shell" \
    "$(readlink "$TMP_ROOT/sys/bin/gentle-shell" 2>/dev/null || true)"
rm -rf "$TMP_ROOT/home"

out="$(HOME="$TMP_ROOT/home" run_deps "$TMP_ROOT/run" '
    npm() { return 1; }
    set_optional_pkgs gentle-shell; install_dependencies current true hyprland >/dev/null; printf "%s" "${FAILED_PKGS[*]}"')"
assert_eq "a failed npm install is reported" "gentle-shell" "$out"

echo "Passed: $PASS, Failed: $FAIL"
[ "$FAIL" -eq 0 ]
