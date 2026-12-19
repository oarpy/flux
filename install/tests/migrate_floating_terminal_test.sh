#!/usr/bin/env bash

set -u

REPO_ROOT="$(dirname "$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")")"
SCRIPT="$REPO_ROOT/src/scripts/update/migrations/0007-floating-terminal.sh"
SANDBOX="$(mktemp -d)"
trap 'rm -rf "$SANDBOX"' EXIT
export FLUX_DIR="$REPO_ROOT/src"
unset SWAYSOCK HYPRLAND_INSTANCE_SIGNATURE

failures=0
check() {
    if eval "$2"; then
        echo "ok    $1"
    else
        echo "FAIL  $1"
        failures=$((failures + 1))
    fi
}

# compositor  path under ~/.config  shipped file
LAYOUTS='hyprland hypr/config/rules.lua config/rules.lua
niri niri/config/layout.kdl config/layout.kdl
mango mango/config/layout.conf config/layout.conf
umbriel umbriel/config/layout.toml config/layout.toml'
SWAY_RULES='sway/configDir/window-rules'

# The files as release 0.1.3 deployed them (commit 5fa9d07), sway without window-rules.
reset_home() {
    export HOME="$SANDBOX/home-$1"
    export XDG_CONFIG_HOME="$HOME/.config"
    export FLUX_BACKUP_DIR="$SANDBOX/backup-$1"
    local comp target file
    while read -r comp target file; do
        mkdir -p "$(dirname "$XDG_CONFIG_HOME/$target")"
        git -C "$REPO_ROOT" show "5fa9d07:compositors/$comp/$file" > "$XDG_CONFIG_HOME/$target"
    done <<< "$LAYOUTS"
    mkdir -p "$XDG_CONFIG_HOME/sway/configDir"
}

echo "== every compositor of a 0.1.3 install"
reset_home old
check "the old hyprland rules do not float kitty" "! grep -qF 'kitty' '$XDG_CONFIG_HOME/hypr/config/rules.lua'"
bash "$SCRIPT"; rc=$?
check "the migration succeeds" "[ $rc -eq 0 ]"
while read -r comp target file; do
    check "$comp: file matches the shipped one" \
        "cmp -s '$XDG_CONFIG_HOME/$target' '$REPO_ROOT/compositors/$comp/$file'"
    check "$comp: old file backed up" "[ -f '$FLUX_BACKUP_DIR$XDG_CONFIG_HOME/$target' ]"
done <<< "$LAYOUTS"
check "sway: window-rules created from the shipped one" \
    "cmp -s '$XDG_CONFIG_HOME/$SWAY_RULES' '$REPO_ROOT/compositors/sway/configDir/window-rules'"
check "umbriel layout is still valid TOML" \
    "python3 -c 'import sys,tomllib; tomllib.load(open(sys.argv[1],\"rb\"))' '$XDG_CONFIG_HOME/umbriel/config/layout.toml'"

echo "== running it again changes nothing"
cp "$XDG_CONFIG_HOME/hypr/config/rules.lua" "$SANDBOX/before"
bash "$SCRIPT"
check "hyprland rules unchanged" "cmp -s '$XDG_CONFIG_HOME/hypr/config/rules.lua' '$SANDBOX/before'"

echo "== files the user edited are left alone"
reset_home edited
printf 'hl.window_rule({ name = "mine", match = { class = "^mpv$" }, float = true })\n' >> "$XDG_CONFIG_HOME/hypr/config/rules.lua"
printf 'for_window [app_id="^mpv$"] floating enable\n' > "$XDG_CONFIG_HOME/$SWAY_RULES"
cp "$XDG_CONFIG_HOME/hypr/config/rules.lua" "$SANDBOX/before"
bash "$SCRIPT"
check "edited hyprland rules untouched" "cmp -s '$XDG_CONFIG_HOME/hypr/config/rules.lua' '$SANDBOX/before'"
check "no backup of a file left alone" "[ ! -e '$FLUX_BACKUP_DIR$XDG_CONFIG_HOME/hypr/config/rules.lua' ]"
check "sway window-rules of the user's own kept" \
    "[ \"\$(cat '$XDG_CONFIG_HOME/$SWAY_RULES')\" = 'for_window [app_id=\"^mpv\$\"] floating enable' ]"
check "other compositors still migrated" \
    "cmp -s '$XDG_CONFIG_HOME/niri/config/layout.kdl' '$REPO_ROOT/compositors/niri/config/layout.kdl'"

echo "== files the user manages are left alone"
reset_home linked
mkdir -p "$SANDBOX/dots"
mv "$XDG_CONFIG_HOME/niri/config/layout.kdl" "$SANDBOX/dots/layout.kdl"
ln -s "$SANDBOX/dots/layout.kdl" "$XDG_CONFIG_HOME/niri/config/layout.kdl"
cp "$SANDBOX/dots/layout.kdl" "$SANDBOX/before"
bash "$SCRIPT"
check "linked niri layout untouched" "cmp -s '$SANDBOX/dots/layout.kdl' '$SANDBOX/before'"

echo "== a compositor that is not installed is skipped"
reset_home partial
rm -rf "$XDG_CONFIG_HOME/mango" "$XDG_CONFIG_HOME/sway"
bash "$SCRIPT"; rc=$?
check "the migration succeeds" "[ $rc -eq 0 ]"
check "no mango folder is created" "[ ! -e '$XDG_CONFIG_HOME/mango' ]"
check "no sway folder is created" "[ ! -e '$XDG_CONFIG_HOME/sway' ]"

echo "== without a backup folder nothing is replaced"
reset_home nobackup
unset FLUX_BACKUP_DIR
cp "$XDG_CONFIG_HOME/hypr/config/rules.lua" "$SANDBOX/before"
bash "$SCRIPT"
check "hyprland rules untouched" "cmp -s '$XDG_CONFIG_HOME/hypr/config/rules.lua' '$SANDBOX/before'"

[ "$failures" -eq 0 ] && echo "all passed" || { echo "$failures failed"; exit 1; }
