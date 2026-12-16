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

echo "Passed: $PASS, Failed: $FAIL"
[ "$FAIL" -eq 0 ]
