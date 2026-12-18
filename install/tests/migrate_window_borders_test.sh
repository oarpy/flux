#!/usr/bin/env bash

set -u

REPO_ROOT="$(dirname "$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")")"
SCRIPT="$REPO_ROOT/src/scripts/update/migrations/0005-window-borders-theme.sh"
SANDBOX="$(mktemp -d)"
trap 'rm -rf "$SANDBOX"' EXIT
export FLUX_DIR="$REPO_ROOT/src"
unset SWAYSOCK HYPRLAND_INSTANCE_SIGNATURE QS_SETTINGS QS_STATE_DIR QS_RUN_DIR

failures=0
check() {
    if eval "$2"; then
        echo "ok    $1"
    else
        echo "FAIL  $1"
        failures=$((failures + 1))
    fi
}

# reset_home <name> <settings.json text, or empty for none>
reset_home() {
    export HOME="$SANDBOX/home-$1"
    export XDG_CONFIG_HOME="$HOME/.config"
    export XDG_STATE_HOME="$HOME/.local/state"
    export FLUX_BACKUP_DIR="$SANDBOX/backup-$1"
    SETTINGS="$XDG_CONFIG_HOME/flux/settings.json"
    mkdir -p "$XDG_CONFIG_HOME/flux"
    [ -z "$2" ] || printf '%s\n' "$2" > "$SETTINGS"
}

apps() { python3 -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1]))["theme"].get("apps")))' "$SETTINGS"; }

reset_home chosen '{"theme": {"apps": ["kitty", "gtk"], "mode": "dark"}, "dock": {"x": 1}}'
bash "$SCRIPT"
check "borders joins a list the user chose" '[ "$(apps)" = "[\"kitty\", \"gtk\", \"borders\"]" ]'
check "other settings stay" '[ "$(python3 -c "import json;d=json.load(open(\"$SETTINGS\"));print(d[\"dock\"][\"x\"], d[\"theme\"][\"mode\"])")" = "1 dark" ]'
check "the old settings are backed up" 'grep -q "\"gtk\"\]" "$FLUX_BACKUP_DIR$SETTINGS" && ! grep -q borders "$FLUX_BACKUP_DIR$SETTINGS"'
bash "$SCRIPT"
check "a second run adds nothing" '[ "$(apps)" = "[\"kitty\", \"gtk\", \"borders\"]" ]'

reset_home defaults '{"theme": {"mode": "dark"}}'
before="$(cat "$SETTINGS")"
bash "$SCRIPT"
check "no list of its own: left to the defaults" '[ "$(cat "$SETTINGS")" = "$before" ]'

reset_home removed '{"theme": {"apps": []}}'
bash "$SCRIPT"
check "an empty list the user chose still gets borders" '[ "$(apps)" = "[\"borders\"]" ]'

reset_home broken '{"theme": '
bash "$SCRIPT"
check "a broken settings file is not touched" '[ "$(cat "$SETTINGS")" = "{\"theme\": " ]'

reset_home missing ''
bash "$SCRIPT"
check "no settings file: nothing is created" '[ ! -e "$SETTINGS" ]'

reset_home nobackup '{"theme": {"apps": ["kitty"]}}'
unset FLUX_BACKUP_DIR
bash "$SCRIPT"
check "without a backup folder nothing changes" '[ "$(apps)" = "[\"kitty\"]" ]'

[ "$failures" -eq 0 ] && echo "all passed" || { echo "$failures failed"; exit 1; }
