#!/usr/bin/env bash

set -u

REPO_ROOT="$(dirname "$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")")"
SCRIPT="$REPO_ROOT/src/scripts/update/migrations/0003-user-config-file.sh"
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

# compositor shipped-folder deployed-folder main user-file include-line
LAYOUTS='hyprland hypr hyprland.lua config/user.lua require("config/user")
niri niri config.kdl config/user.kdl include "config/user.kdl"
sway sway config configDir/user include configDir/user
mango mango config.conf config/user.conf source=./config/user.conf
umbriel umbriel config.toml config/user.toml "config/user.toml",'

# A config as releases before the user file deployed it: no user file, no include.
reset_home() {
    export HOME="$SANDBOX/home-$1"
    export XDG_CONFIG_HOME="$HOME/.config"
    export FLUX_BACKUP_DIR="$SANDBOX/backup-$1"
    mkdir -p "$XDG_CONFIG_HOME"
    local comp dir main user line
    while read -r comp dir main user line; do
        cp -r "$REPO_ROOT/compositors/$comp" "$XDG_CONFIG_HOME/$dir"
        rm -f "$XDG_CONFIG_HOME/$dir/$user"
        grep -vxF -- "$line" "$XDG_CONFIG_HOME/$dir/$main" | grep -vxF -- "  $line" > "$SANDBOX/main.tmp"
        cat "$SANDBOX/main.tmp" > "$XDG_CONFIG_HOME/$dir/$main"
    done <<< "$LAYOUTS"
}

echo "== every compositor of an older install"
reset_home old
check "the old hyprland.lua has no require" "! grep -qF 'config/user\")' '$XDG_CONFIG_HOME/hypr/hyprland.lua'"
bash "$SCRIPT"; rc=$?
check "the migration succeeds" "[ $rc -eq 0 ]"
while read -r comp dir main user line; do
    check "$comp: user file created from the shipped one" \
        "cmp -s '$XDG_CONFIG_HOME/$dir/$user' '$REPO_ROOT/compositors/$comp/$user'"
    check "$comp: main config matches the shipped one" \
        "cmp -s '$XDG_CONFIG_HOME/$dir/$main' '$REPO_ROOT/compositors/$comp/$main'"
    check "$comp: main config backed up" "[ -f '$FLUX_BACKUP_DIR$XDG_CONFIG_HOME/$dir/$main' ]"
done <<< "$LAYOUTS"
check "umbriel config is still valid TOML" \
    "python3 -c 'import sys,tomllib; tomllib.load(open(sys.argv[1],\"rb\"))' '$XDG_CONFIG_HOME/umbriel/config.toml'"

echo "== running it again changes nothing"
cp "$XDG_CONFIG_HOME/hypr/hyprland.lua" "$SANDBOX/before"
bash "$SCRIPT"
check "hyprland.lua unchanged" "cmp -s '$XDG_CONFIG_HOME/hypr/hyprland.lua' '$SANDBOX/before'"

echo "== a user file that is already there is kept"
reset_home kept
printf 'hl.window_rule({ name = "mine" })\n' > "$XDG_CONFIG_HOME/hypr/config/user.lua"
bash "$SCRIPT"
check "user.lua keeps its content" "[ \"\$(cat '$XDG_CONFIG_HOME/hypr/config/user.lua')\" = 'hl.window_rule({ name = \"mine\" })' ]"
check "the require is still added" "grep -qxF 'require(\"config/user\")' '$XDG_CONFIG_HOME/hypr/hyprland.lua'"

echo "== a main config the user manages is left alone"
reset_home linked
mkdir -p "$SANDBOX/dots"
mv "$XDG_CONFIG_HOME/hypr/hyprland.lua" "$SANDBOX/dots/hyprland.lua"
ln -s "$SANDBOX/dots/hyprland.lua" "$XDG_CONFIG_HOME/hypr/hyprland.lua"
cp "$SANDBOX/dots/hyprland.lua" "$SANDBOX/before"
bash "$SCRIPT"
check "linked hyprland.lua untouched" "cmp -s '$SANDBOX/dots/hyprland.lua' '$SANDBOX/before'"
check "no user.lua without its require" "[ ! -e '$XDG_CONFIG_HOME/hypr/config/user.lua' ]"
check "other compositors still migrated" "grep -qxF 'include \"config/user.kdl\"' '$XDG_CONFIG_HOME/niri/config.kdl'"

echo "== an umbriel include list in another shape is left alone"
reset_home umbriel
printf '[include]\nfiles = ["config/keybinds.toml"]\n' > "$XDG_CONFIG_HOME/umbriel/config.toml"
bash "$SCRIPT"
check "umbriel config untouched" "[ \"\$(cat '$XDG_CONFIG_HOME/umbriel/config.toml')\" = \"\$(printf '[include]\nfiles = [\"config/keybinds.toml\"]')\" ]"
check "no umbriel user file without its include" "[ ! -e '$XDG_CONFIG_HOME/umbriel/config/user.toml' ]"

echo "== without a backup folder nothing is changed"
reset_home nobackup
unset FLUX_BACKUP_DIR
cp "$XDG_CONFIG_HOME/hypr/hyprland.lua" "$SANDBOX/before"
bash "$SCRIPT"; rc=$?
check "the migration succeeds" "[ $rc -eq 0 ]"
check "hyprland.lua untouched" "cmp -s '$XDG_CONFIG_HOME/hypr/hyprland.lua' '$SANDBOX/before'"
check "no user.lua without its require" "[ ! -e '$XDG_CONFIG_HOME/hypr/config/user.lua' ]"

echo "== no compositor installed"
reset_home none
rm -rf "$XDG_CONFIG_HOME"/*
bash "$SCRIPT"; rc=$?
check "the migration succeeds" "[ $rc -eq 0 ]"
check "nothing created" "[ -z \"\$(ls -A '$XDG_CONFIG_HOME')\" ]"

echo
if [ "$failures" -eq 0 ]; then
    echo "All checks passed."
else
    echo "$failures check(s) failed."
    exit 1
fi
