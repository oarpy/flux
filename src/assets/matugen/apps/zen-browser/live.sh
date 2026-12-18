#!/usr/bin/env bash
# live.sh status|enable|disable
#
# Live colors for Zen Browser. Without them Zen reads flux.css only when it
# starts. With them, fx-autoconfig's loader (live/fx-autoconfig, MPL-2.0) runs
# live/flux-zen.sys.mjs in each profile, which loads every new flux.css while
# Zen runs.
#
#   status   prints on, off, unsupported (no install folder Flux can write to,
#            e.g. a Flatpak) or foreign (another autoconfig script is there)
#   enable   asks first, then puts the loader into Zen's install folder with
#            sudo and the module into every profile
#   disable  takes the module out of every profile, and the loader out of the
#            install folder unless something else still uses it
#
# The loader runs whatever sits in a profile's chrome/JS folder with the
# browser's full rights. That is why this is opt-in.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FILES="$HERE/live"
LOADER="$FILES/fx-autoconfig"
MODULE="flux-zen.sys.mjs"
MARKER=".flux"
SUDO="${FLUX_SUDO-sudo}"
[ "$(id -u)" -eq 0 ] && SUDO=""

if [ -n "${FLUX_DIR:-}" ] && [ -f "$FLUX_DIR/scripts/i18n.sh" ]; then
    # shellcheck source=/dev/null
    source "$FLUX_DIR/scripts/i18n.sh" 2>/dev/null || true
fi

# msg key default [NAME=value...]: the translation, or the English default
msg() {
    local key="$1" text="$2" out arg
    shift 2
    if declare -F t >/dev/null; then
        out="$(t "cli.zen_live.$key" "$@")"
        [ -n "$out" ] && [ "$out" != "cli.zen_live.$key" ] && { printf '%s\n' "$out"; return; }
    fi
    for arg in "$@"; do
        text="${text//\{${arg%%=*}\}/${arg#*=}}"
    done
    printf '%s\n' "$text"
}

profiles() {
    local root dir
    for root in ${FLUX_ZEN_ROOTS:-"$HOME/.zen" "${XDG_CONFIG_HOME:-$HOME/.config}/zen"}; do
        for dir in "$root"/*/; do
            [ -f "$dir/prefs.js" ] && printf '%s\n' "${dir%/}"
        done
    done
}

# Zen's install folder: from the launcher on PATH (Arch's packages start
# zen-bin through a small shell script), else the usual places
program_dir() {
    local bin dir
    if [ -n "${FLUX_ZEN_PROGRAM_DIR:-}" ]; then
        grep -qs '^Name=Zen' "$FLUX_ZEN_PROGRAM_DIR/application.ini" || return 1
        printf '%s\n' "$FLUX_ZEN_PROGRAM_DIR"
        return 0
    fi
    for bin in zen-browser zen; do
        bin="$(command -v "$bin")" || continue
        if [ "$(head -c 2 "$bin")" = '#!' ]; then
            dir="$(grep -m1 -o '/[^ "]*/zen-bin' "$bin")"
            dir="${dir%/zen-bin}"
        else
            dir="$(dirname "$(readlink -f "$bin")")"
        fi
        if [ -n "$dir" ] && grep -qs '^Name=Zen' "$dir/application.ini"; then
            printf '%s\n' "$dir"
            return 0
        fi
    done
    for dir in /opt/zen-browser-bin /opt/zen-browser /usr/lib/zen-browser; do
        if grep -qs '^Name=Zen' "$dir/application.ini"; then
            printf '%s\n' "$dir"
            return 0
        fi
    done
    return 1
}

# fx-autoconfig's loader, ours or another copy (sine, lucid) that boots the same way
loader_installed() {
    grep -qs 'chrome://userchromejs/content/boot.sys.mjs' "$1/config.js" \
        && grep -qsE 'general\.config\.filename", *"config\.js"' "$1"/defaults/pref/*.js
}

foreign_config() {
    [ -e "$1/config.js" ] && ! grep -qs 'boot.sys.mjs' "$1/config.js"
}

profile_wired() {
    [ -f "$1/chrome/JS/$MODULE" ] && [ -f "$1/chrome/utils/boot.sys.mjs" ]
}

# Zen holds a lock symlink to host:+pid in the profile while it runs
running() {
    local target pid
    target="$(readlink "$1/lock" 2>/dev/null)" || return 1
    pid="${target##*+}"
    [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null
}

# Zen keeps compiled scripts in its startup cache and runs an old copy until
# that is cleared, which only sticks while Zen is closed
after_change() {
    if running "$1"; then
        RESTART=1
    else
        rm -rf "${XDG_CACHE_HOME:-$HOME/.cache}/zen/${1##*/}/startupCache"
    fi
}

status() {
    local dir list p
    dir="$(program_dir)" || { echo unsupported; return 0; }
    if foreign_config "$dir"; then
        echo foreign
        return 0
    fi
    list="$(profiles)"
    if loader_installed "$dir" && [ -n "$list" ]; then
        while IFS= read -r p; do
            profile_wired "$p" || { echo off; return 0; }
        done <<< "$list"
        echo on
        return 0
    fi
    echo off
}

wire_profile() {
    local p="$1" chrome="$1/chrome" f changed=0
    mkdir -p "$chrome/JS" "$chrome/CSS" "$chrome/resources" || return 1
    # someone's own fx-autoconfig loads JS/ the same way and is left alone
    if [ ! -e "$chrome/utils/boot.sys.mjs" ] || [ -f "$chrome/utils/$MARKER" ]; then
        mkdir -p "$chrome/utils" || return 1
        for f in "$LOADER/utils/"*; do
            cmp -s "$f" "$chrome/utils/${f##*/}" || { cp "$f" "$chrome/utils/" || return 1; changed=1; }
        done
        : > "$chrome/utils/$MARKER"
    fi
    if ! cmp -s "$FILES/$MODULE" "$chrome/JS/$MODULE"; then
        cp "$FILES/$MODULE" "$chrome/JS/$MODULE" || return 1
        changed=1
    fi
    [ "$changed" -eq 1 ] && after_change "$p"
    return 0
}

unwire_profile() {
    local p="$1" chrome="$1/chrome" f changed=0
    if [ -f "$chrome/JS/$MODULE" ]; then
        rm -f "$chrome/JS/$MODULE"
        changed=1
    fi
    if [ -f "$chrome/utils/$MARKER" ]; then
        for f in "$LOADER/utils/"*; do
            rm -f "$chrome/utils/${f##*/}"
        done
        rm -f "$chrome/utils/$MARKER"
        rmdir "$chrome/utils" 2>/dev/null
        changed=1
    fi
    for f in JS CSS resources; do
        rmdir "$chrome/$f" 2>/dev/null
    done
    [ "$changed" -eq 1 ] && after_change "$p"
    return 0
}

confirm() {
    local answer
    [ "${FLUX_ZEN_YES:-0}" = 1 ] && return 0
    [ -t 0 ] || return 1
    read -r -p "$(msg confirm 'Continue? [y/N]') " answer || return 1
    case "${answer,,}" in
        y|yes|s|si|sí|j|ja|o|oui|d|da) return 0 ;;
    esac
    return 1
}

enable() {
    local dir list p
    if ! dir="$(program_dir)"; then
        msg unsupported "Zen's install folder was not found. A Flatpak Zen can't load scripts, so its colors apply when Zen restarts." >&2
        return 2
    fi
    if foreign_config "$dir"; then
        msg foreign "{FILE} is another autoconfig script. Flux leaves it alone." FILE="$dir/config.js" >&2
        return 3
    fi
    list="$(profiles)"
    if [ -z "$list" ]; then
        msg no_profile "Zen has no profile yet. Start Zen once, then try again." >&2
        return 1
    fi
    msg title "Live colors for Zen Browser"
    echo
    if ! loader_installed "$dir"; then
        msg loader "Flux will put fx-autoconfig's loader into {DIR}. This needs sudo." DIR="$dir"
    fi
    msg warning "The loader runs any script in a Zen profile's chrome/JS folder with the browser's full rights."
    echo
    if ! confirm; then
        msg cancelled "Nothing was changed."
        return 1
    fi
    RESTART=0
    if ! loader_installed "$dir"; then
        $SUDO install -m644 "$LOADER/program/config.js" "$dir/config.js" \
            && $SUDO install -Dm644 "$LOADER/program/defaults/pref/config-prefs.js" "$dir/defaults/pref/config-prefs.js" \
            || { msg failed "Could not change {DIR}." DIR="$dir" >&2; return 1; }
        # the loader is read when Zen starts
        RESTART=1
    fi
    while IFS= read -r p; do
        wire_profile "$p" || { msg failed "Could not change {DIR}." DIR="$p/chrome" >&2; return 1; }
    done <<< "$list"
    msg enabled "Live colors are on."
    [ "$RESTART" = 1 ] && msg restart "Restart Zen if it is open."
    return 0
}

disable() {
    local dir list p f shared=0
    RESTART=0
    list="$(profiles)"
    if [ -n "$list" ]; then
        while IFS= read -r p; do
            unwire_profile "$p"
            # a fx-autoconfig that isn't Flux's still needs the loader
            [ -f "$p/chrome/utils/boot.sys.mjs" ] && shared=1
        done <<< "$list"
    fi
    if dir="$(program_dir)" && cmp -s "$LOADER/program/config.js" "$dir/config.js"; then
        if [ "$shared" -eq 1 ]; then
            msg kept "The loader in {DIR} stays: a profile still uses its own scripts." DIR="$dir"
        else
            f="$dir/defaults/pref/config-prefs.js"
            if cmp -s "$LOADER/program/defaults/pref/config-prefs.js" "$f"; then
                $SUDO rm -f "$f" || { msg failed "Could not change {DIR}." DIR="$dir" >&2; return 1; }
            fi
            $SUDO rm -f "$dir/config.js" || { msg failed "Could not change {DIR}." DIR="$dir" >&2; return 1; }
            RESTART=1
        fi
    fi
    msg disabled "Live colors are off."
    [ "$RESTART" = 1 ] && msg restart "Restart Zen if it is open."
    return 0
}

case "${1:-}" in
    status) status ;;
    enable) enable ;;
    disable) disable ;;
    # for the installer (install/modules/zen.sh): Zen's install folder
    dir) program_dir ;;
    *)
        echo "usage: live.sh status|enable|disable" >&2
        exit 64
        ;;
esac
