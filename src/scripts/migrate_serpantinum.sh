#!/usr/bin/env bash
# Moves a session over from the serpantinum-* daemons to flux-core, flux-audio and flux-gamma.
# fluxd runs this once, before it starts anything, so no flux daemon holds the files yet.
#   - stops whatever serpantinum daemon is still running (they would keep the old clipboard
#     watcher and audio sink alive next to the new ones)
#   - copies their state (clipboard history, equalizer state) from $XDG_STATE_HOME/serpantinum
#     to $XDG_STATE_HOME/flux, where the forks keep it. It is copied, not moved, so a rollback
#     to a release that still uses serpantinum finds its data, and nothing the new daemons
#     already wrote is overwritten.

STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
MARKER="${QS_STATE_DIR:-$STATE_HOME/flux}/serpantinum-migrated"
[ -f "$MARKER" ] && exit 0

SCRIPT_DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
QS_CACHE_FAST=1 source "$SCRIPT_DIR/caching.sh"
MARKER="$QS_STATE_DIR/serpantinum-migrated"
[ -f "$MARKER" ] && exit 0

LEGACY_PATTERN='(^|/)serpantinum-(core|audio|gamma)( |$)'
self_uid="$(id -u)"
if pgrep -u "$self_uid" -f "$LEGACY_PATTERN" >/dev/null 2>&1; then
    pkill -TERM -u "$self_uid" -f "$LEGACY_PATTERN" 2>/dev/null
    for _ in $(seq 1 40); do
        pgrep -u "$self_uid" -f "$LEGACY_PATTERN" >/dev/null 2>&1 || break
        sleep 0.05
    done
    pkill -KILL -u "$self_uid" -f "$LEGACY_PATTERN" 2>/dev/null
fi

old_state="$STATE_HOME/serpantinum"
if [ -d "$old_state" ]; then
    mkdir -p "$QS_STATE_DIR"
    cp -a --update=none "$old_state/." "$QS_STATE_DIR/" || exit 1
fi

: > "$MARKER"
