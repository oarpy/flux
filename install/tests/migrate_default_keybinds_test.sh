#!/usr/bin/env bash

set -u

REPO_ROOT="$(dirname "$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")")"
SCRIPT="$REPO_ROOT/src/scripts/update/migrations/0006-default-keybinds.sh"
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
LAYOUTS='hyprland hypr/config/keybinds.lua config/keybinds.lua
niri niri/config/keybinds.kdl config/keybinds.kdl
sway sway/configDir/keybinds configDir/keybinds
mango mango/config/keybinds.conf config/keybinds.conf
umbriel umbriel/config/keybinds.toml config/keybinds.toml'

# The keybinds files as release 0.1.2 deployed them (commit 7020dd8, before the new defaults).
reset_home() {
    export HOME="$SANDBOX/home-$1"
    export XDG_CONFIG_HOME="$HOME/.config"
    export FLUX_BACKUP_DIR="$SANDBOX/backup-$1"
    local comp target file
    while read -r comp target file; do
        mkdir -p "$(dirname "$XDG_CONFIG_HOME/$target")"
        git -C "$REPO_ROOT" show "7020dd8:compositors/$comp/$file" > "$XDG_CONFIG_HOME/$target"
    done <<< "$LAYOUTS"
}

echo "== every compositor of a 0.1.2 install"
reset_home old
check "the old hyprland keybinds open the launcher on Super+D" \
    "grep -qF '\" + D\", hl.dsp.exec_cmd(\"fluxsh msg toggle launcher\")' '$XDG_CONFIG_HOME/hypr/config/keybinds.lua'"
bash "$SCRIPT"; rc=$?
check "the migration succeeds" "[ $rc -eq 0 ]"
while read -r comp target file; do
    check "$comp: keybinds match the shipped ones" \
        "cmp -s '$XDG_CONFIG_HOME/$target' '$REPO_ROOT/compositors/$comp/$file'"
    check "$comp: old keybinds backed up" "[ -f '$FLUX_BACKUP_DIR$XDG_CONFIG_HOME/$target' ]"
done <<< "$LAYOUTS"
check "umbriel keybinds are still valid TOML" \
    "python3 -c 'import sys,tomllib; tomllib.load(open(sys.argv[1],\"rb\"))' '$XDG_CONFIG_HOME/umbriel/config/keybinds.toml'"

echo "== running it again changes nothing"
bash "$SCRIPT"
check "hyprland keybinds still the shipped ones" \
    "cmp -s '$XDG_CONFIG_HOME/hypr/config/keybinds.lua' '$REPO_ROOT/compositors/hyprland/config/keybinds.lua'"

echo "== an install from before fily gets them too"
reset_home ski
git -C "$REPO_ROOT" show "59c7eb7:compositors/hyprland/config/keybinds.lua" > "$XDG_CONFIG_HOME/hypr/config/keybinds.lua"
bash "$SCRIPT"
check "hyprland keybinds replaced" \
    "cmp -s '$XDG_CONFIG_HOME/hypr/config/keybinds.lua' '$REPO_ROOT/compositors/hyprland/config/keybinds.lua'"

echo "== keybinds the user edited are left alone"
reset_home edited
printf 'hl.bind("SUPER + T", hl.dsp.exec_cmd("kitty"))\n' >> "$XDG_CONFIG_HOME/hypr/config/keybinds.lua"
cp "$XDG_CONFIG_HOME/hypr/config/keybinds.lua" "$SANDBOX/before"
bash "$SCRIPT"
check "edited hyprland keybinds untouched" "cmp -s '$XDG_CONFIG_HOME/hypr/config/keybinds.lua' '$SANDBOX/before'"
check "no backup of a file left alone" "[ ! -e '$FLUX_BACKUP_DIR$XDG_CONFIG_HOME/hypr/config/keybinds.lua' ]"
check "other compositors still migrated" \
    "cmp -s '$XDG_CONFIG_HOME/niri/config/keybinds.kdl' '$REPO_ROOT/compositors/niri/config/keybinds.kdl'"

echo "== keybinds the user manages are left alone"
reset_home linked
mkdir -p "$SANDBOX/dots"
mv "$XDG_CONFIG_HOME/sway/configDir/keybinds" "$SANDBOX/dots/keybinds"
ln -s "$SANDBOX/dots/keybinds" "$XDG_CONFIG_HOME/sway/configDir/keybinds"
cp "$SANDBOX/dots/keybinds" "$SANDBOX/before"
bash "$SCRIPT"
check "linked sway keybinds untouched" "cmp -s '$SANDBOX/dots/keybinds' '$SANDBOX/before'"

echo "== a compositor that is not installed is skipped"
reset_home partial
rm -rf "$XDG_CONFIG_HOME/mango"
bash "$SCRIPT"; rc=$?
check "the migration succeeds" "[ $rc -eq 0 ]"
check "no mango folder is created" "[ ! -e '$XDG_CONFIG_HOME/mango' ]"

echo "== without a backup folder nothing changes"
reset_home nobackup
unset FLUX_BACKUP_DIR
cp "$XDG_CONFIG_HOME/hypr/config/keybinds.lua" "$SANDBOX/before"
bash "$SCRIPT"
check "hyprland keybinds untouched" "cmp -s '$XDG_CONFIG_HOME/hypr/config/keybinds.lua' '$SANDBOX/before'"

[ "$failures" -eq 0 ] && echo "all passed" || { echo "$failures failed"; exit 1; }
