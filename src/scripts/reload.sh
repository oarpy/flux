#!/usr/bin/env bash

if [ -n "${FLUX_DIR:-}" ] && [ -f "$FLUX_DIR/scripts/caching.sh" ]; then
    SCRIPT_DIR="$FLUX_DIR/scripts"
elif [[ "${BASH_SOURCE[0]}" == /* && ! -L "${BASH_SOURCE[0]}" ]]; then
    SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
else
    SCRIPT_DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
fi
QS_CACHE_FAST=1 source "$SCRIPT_DIR/caching.sh"
quickshell -p "$MAIN_QML" ipc call main forceReload
