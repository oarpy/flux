#!/usr/bin/env bash
# live.sh status|enable|disable
#
# Colors for Claude Desktop. The app is a frame around claude.ai with no
# theme or user-style hook, so the flux-theme.css this app theme renders does
# nothing on its own. live/patch.py puts live/hook.js into the app's main
# process: it inserts that file into every Claude window and again whenever it
# changes, so a new wallpaper recolors Claude while it runs.
#
#   status   prints on, off or unsupported (no install folder Flux knows,
#            e.g. a Flatpak)
#   enable   asks first, then patches resources/app.asar with sudo, turns its
#            bundle integrity check off, and on Arch adds a pacman hook that
#            patches it again after every claude-desktop upgrade
#   disable  puts the app back as it was and removes the pacman hook
#
# Turning the integrity check off means Claude no longer refuses a changed
# app.asar. That is why this is opt-in.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PATCH="$HERE/live/patch.py"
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
        out="$(t "cli.claude_live.$key" "$@")"
        [ -n "$out" ] && [ "$out" != "cli.claude_live.$key" ] && { printf '%s\n' "$out"; return; }
    fi
    for arg in "$@"; do
        text="${text//\{${arg%%=*}\}/${arg#*=}}"
    done
    printf '%s\n' "$text"
}

patch() {
    python3 -I "$PATCH" "$@"
}

# sudo drops the environment; the folder override has to travel along
patch_root() {
    $SUDO env ${FLUX_CLAUDE_APP_DIR:+FLUX_CLAUDE_APP_DIR="$FLUX_CLAUDE_APP_DIR"} \
        ${FLUX_PACMAN_HOOKS:+FLUX_PACMAN_HOOKS="$FLUX_PACMAN_HOOKS"} \
        ${FLUX_CLAUDE_LIB:+FLUX_CLAUDE_LIB="$FLUX_CLAUDE_LIB"} \
        python3 -I "$PATCH" "$@"
}

running() {
    pgrep -f '(^|/)claude-desktop( |$)' >/dev/null 2>&1
}

confirm() {
    local answer
    [ "${FLUX_CLAUDE_YES:-0}" = 1 ] && return 0
    [ -t 0 ] || return 1
    read -r -p "$(msg confirm 'Continue? [y/N]') " answer || return 1
    case "${answer,,}" in
        y|yes|s|si|sí|j|ja|o|oui|d|da) return 0 ;;
    esac
    return 1
}

enable() {
    local state
    state="$(patch status)"
    if [ "$state" = unsupported ]; then
        msg unsupported "Claude Desktop's install folder was not found. A Flatpak Claude can't be patched." >&2
        return 2
    fi
    if [ "$state" != on ]; then
        msg title "Colors for Claude Desktop"
        echo
        msg patch "Flux will add a small loader to Claude Desktop's app and turn off its bundle integrity check. This needs sudo."
        msg warning "The loader only reads ~/.config/Claude/flux-theme.css and inserts it into Claude's windows. An upgrade of the package is patched again by a pacman hook."
        echo
        if ! confirm; then
            msg cancelled "Nothing was changed."
            return 1
        fi
    fi
    if ! patch_root install; then
        msg failed "Could not change Claude Desktop's app." >&2
        return 1
    fi
    msg enabled "Claude Desktop follows Flux's colors."
    running && msg restart "Restart Claude Desktop if it is open."
    return 0
}

disable() {
    local state
    state="$(patch status)"
    [ "$state" = unsupported ] && { msg disabled "Claude Desktop is back to its own colors."; return 0; }
    if ! patch_root uninstall; then
        msg failed "Could not change Claude Desktop's app." >&2
        return 1
    fi
    msg disabled "Claude Desktop is back to its own colors."
    running && msg restart "Restart Claude Desktop if it is open."
    return 0
}

case "${1:-}" in
    status) patch status ;;
    enable) enable ;;
    disable) disable ;;
    *)
        echo "usage: live.sh status|enable|disable" >&2
        exit 64
        ;;
esac
