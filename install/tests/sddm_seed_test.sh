#!/usr/bin/env bash
# The login screen shows the first wallpaper from the very first boot: the
# installer sets up the folder SDDM reads, fills it from the wallpaper it
# picked, and the first Flux session starts on that same wallpaper.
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

# Run from inside a Flux session, QS_STATE_DIR would point the code under test at the real state.
unset QS_STATE_DIR QS_SETTINGS FLUX_SDDM_DIR
TMP_ROOT="$(mktemp -d)"
[ -n "${KEEP:-}" ] || trap 'rm -rf "$TMP_ROOT"' EXIT

deploy="$(cat "$REPO_ROOT/install/modules/deploy.sh")"
uninstall="$(cat "$REPO_ROOT/install/modules/uninstall.sh")"
contains() { [[ "$1" == *"$2"* ]]; }

check "setup_sddm creates the shared folder for the user" \
    contains "$deploy" 'sudo install -d -m 755 -o "$(id -un)" "$sddm_sync_dir"'
check "setup_sddm links theme.conf.user to the shared folder" \
    contains "$deploy" 'sudo ln -sfn "$sddm_sync_dir/theme.conf.user" "$sddm_theme_dest/theme.conf.user"'
check "uninstall removes the shared folder" contains "$uninstall" 'sudo rm -rf /var/lib/flux/sddm'
check "the config step seeds the login screen (TUI)" \
    contains "$(cat "$REPO_ROOT/install/modules/step_runner.sh")" 'seed_sddm_login "$PROJECT_ROOT"'
check "the config step seeds the login screen (plain)" \
    contains "$(cat "$REPO_ROOT/install/install.sh")" 'seed_sddm_login "$PROJECT_ROOT"'

# A home with an installed tree whose generator and sync scripts log their arguments.
make_home() {
    local home="$TMP_ROOT/$1"
    local theming="$home/.local/share/flux/current/src/scripts/theming"
    mkdir -p "$theming" "$home/.local/share/flux/current/src/assets/matugen" "$home/Pictures/Wallpapers" "$home/.config/flux"
    printf '' > "$home/.local/share/flux/current/src/assets/matugen/config.toml"
    cat > "$theming/matugen_generate.py" <<'EOF'
import sys, os
open(os.environ["LOG"], "a").write("generate " + " ".join(sys.argv[1:]) + "\n")
EOF
    cat > "$theming/sddm_sync.py" <<'EOF'
import sys, os
open(os.environ["LOG"], "a").write("sync " + os.environ.get("FLUX_SDDM_DIR", "") + " " + " ".join(sys.argv[1:]) + "\n")
EOF
    echo "$home"
}

# run_seed <home> <body>: sources deploy.sh and calls seed_sddm_login.
run_seed() {
    local home="$1" body="$2"
    env -u QS_STATE_DIR -u QS_SETTINGS \
    HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" XDG_DATA_HOME="$home/.local/share" \
    LOG="$home/log" FLUX_SDDM_DIR="$home/sddm" OPT_SDDM=true INSTALL_STATE=fresh IS_REINSTALL=false \
    bash -c '
        set -e
        source "'"$REPO_ROOT"'/install/modules/deploy.sh"
        get_wallpaper_dir() { echo "$HOME/Pictures/Wallpapers"; }
        '"$body"'
        seed_sddm_login "'"$REPO_ROOT"'"
    '
}

# Fresh install: the newest image is the one the installer just downloaded.
H="$(make_home fresh)"
touch -d "2020-01-01" "$H/Pictures/Wallpapers/old.png"
touch "$H/Pictures/Wallpapers/new.jpg"
run_seed "$H" ""
STATE="$H/.local/state/flux"
CFG="$H/.local/share/flux/current/src/assets/matugen/config.toml"
check "fresh: palette generated from the newest wallpaper, dark by default" \
    grep -qxF "generate $H/Pictures/Wallpapers/new.jpg dark scheme-tonal-spot $CFG $STATE/matugen/palette.json $STATE" "$H/log"
check "fresh: login screen synced from it" \
    grep -qxF "sync $H/sddm $H/Pictures/Wallpapers/new.jpg $STATE/matugen/palette.json dark" "$H/log"
check "fresh: first session told to use it" \
    [ "$(cat "$STATE/first_wallpaper" 2>/dev/null)" = "$H/Pictures/Wallpapers/new.jpg" ]

# The mode and scheme the settings already name are used.
H="$(make_home light)"
touch "$H/Pictures/Wallpapers/a.png"
printf '{"theme":{"mode":"light","schemeType":"scheme-content"}}' > "$H/.config/flux/settings.json"
run_seed "$H" ""
check "settings mode and scheme are used" grep -q "^generate .* light scheme-content " "$H/log"
check "settings mode reaches the sync" grep -q "^sync .* light$" "$H/log"

# A static preset keeps its colours: no matugen run, the sync uses its palette.
H="$(make_home static)"
touch "$H/Pictures/Wallpapers/a.png"
printf '{"theme":{"matugen":false,"mode":"dark"}}' > "$H/.config/flux/settings.json"
run_seed "$H" ""
check "static preset: no palette generation" bash -c "! grep -q '^generate' '$H/log'"
check "static preset: still synced" grep -q "^sync " "$H/log"

# An update, no SDDM, or no wallpaper: nothing happens.
for case in update nosddm empty; do
    H="$(make_home "$case")"
    [ "$case" = empty ] || touch "$H/Pictures/Wallpapers/a.png"
    body=""
    [ "$case" = update ] && body='INSTALL_STATE=current'
    [ "$case" = nosddm ] && body='OPT_SDDM=false'
    run_seed "$H" "$body"
    check "$case: nothing run" [ ! -e "$H/log" ]
    check "$case: no first wallpaper" [ ! -e "$H/.local/state/flux/first_wallpaper" ]
done

# first_launch.sh starts on the recorded wallpaper, once.
first_launch() {
    local home="$1"
    HOME="$home" QS_STATE_DIR="$home/.local/state/flux" QS_SETTINGS="$home/.config/flux/settings.json" \
        bash "$REPO_ROOT/src/scripts/first_launch.sh" --check
}
H="$TMP_ROOT/launch"
mkdir -p "$H/w" "$H/.config/flux" "$H/.local/state/flux"
printf '{"wallpaperDir":"%s"}' "$H/w" > "$H/.config/flux/settings.json"
for n in 1 2 3 4 5 6 7 8; do touch "$H/w/$n.png"; done
printf '%s' "$H/w/5.png" > "$H/.local/state/flux/first_wallpaper"
out="$(first_launch "$H")"
check "first launch uses the recorded wallpaper" [ "${out%%|*}|$(cut -d'|' -f2 <<< "$out")" = "FIRST|$H/w/5.png" ]
check "first launch removes the record" [ ! -e "$H/.local/state/flux/first_wallpaper" ]

rm -f "$H/.local/state/flux/first_launch.done"
printf '%s' "$H/w/gone.png" > "$H/.local/state/flux/first_wallpaper"
out="$(first_launch "$H")"
picked="$(cut -d'|' -f2 <<< "$out")"
check "a record of a missing file falls back to a random one" [ -f "$picked" ]
check "the stale record is removed" [ ! -e "$H/.local/state/flux/first_wallpaper" ]

echo "sddm_seed_test: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
