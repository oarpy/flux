#!/usr/bin/env bash

SCRIPT_DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
FLUX_DIR="$(dirname "$SCRIPT_DIR")"

source "$SCRIPT_DIR/caching.sh" 2>/dev/null || true
source "$SCRIPT_DIR/config.sh" 2>/dev/null || true

STATE_DIR="${QS_STATE_DIR:-$HOME/.local/state/flux}"
FLAG_FILE="$STATE_DIR/first_launch.done"
CHECKED_FILE="$STATE_DIR/first-launch-checked"
FIRST_WP_FILE="$STATE_DIR/first_wallpaper"

check_status() {
    mkdir -p "$STATE_DIR"
    if [ -f "$FLAG_FILE" ]; then
        echo "SKIP"
        exit 0
    fi

    touch "$FLAG_FILE"

    WP_DIR=""
    if type get_setting >/dev/null 2>&1; then
        WP_DIR="$(get_setting "wallpaperDir" "")"
        [ -z "$WP_DIR" ] && WP_DIR="$(get_setting "wallpaper_dir" "")"
    fi

    # The installer records the wallpaper the login screen already shows, so
    # the first session starts on that one instead of a random pick.
    RANDOM_WP=""
    if [ -f "$FIRST_WP_FILE" ]; then
        RANDOM_WP="$(head -n 1 "$FIRST_WP_FILE" 2>/dev/null)"
        rm -f "$FIRST_WP_FILE"
        [ -f "$RANDOM_WP" ] || RANDOM_WP=""
    fi
    if [ -z "$RANDOM_WP" ] && [ -n "$WP_DIR" ] && [ -d "$WP_DIR" ]; then
        RANDOM_WP="$(find "$WP_DIR" -maxdepth 1 -type f \( -iname "*.png" -o -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.webp" -o -iname "*.mp4" -o -iname "*.mkv" -o -iname "*.mov" -o -iname "*.webm" \) 2>/dev/null | shuf -n 1)"
    fi

    START_QML=""
    if [ -f "$FLUX_DIR/quickshell/flux/Start.qml" ]; then
        START_QML="$FLUX_DIR/quickshell/flux/Start.qml"
    elif [ -f "$FLUX_DIR/quickshell/Start.qml" ]; then
        START_QML="$FLUX_DIR/quickshell/Start.qml"
    else
        START_QML="$(find "$FLUX_DIR/quickshell" -type f -name "Start.qml" 2>/dev/null | head -n 1)"
    fi

    echo "FIRST|$RANDOM_WP|$START_QML"
}

open_guide() {
    local script_path="$FLUX_DIR/scripts/qs_manager.sh"
    if [ -f "$script_path" ]; then
        bash "$script_path" open settings welcome
    fi
}

skip_if_already_used() {
    [ -f "$CHECKED_FILE" ] && return
    mkdir -p "$STATE_DIR"
    local marker
    for marker in niri-overview-migrated easyeffects-migrated cliphist-migrated; do
        if [ ! -f "$FLAG_FILE" ] && [ -f "$STATE_DIR/$marker" ]; then
            touch "$FLAG_FILE"
        fi
    done
    touch "$CHECKED_FILE"
}

reset_state() {
    rm -f "$FLAG_FILE"
}

case "$1" in
    --check)
        check_status
        ;;
    --skip-if-already-used)
        skip_if_already_used
        ;;
    --open-guide)
        open_guide
        ;;
    --reset)
        reset_state
        ;;
    *)
        exit 1
        ;;
esac
