#!/usr/bin/env bash

pinned_daemon_version() {
    local name="$1"
    local root="${2:-${PROJECT_ROOT:-}}"
    [ -n "$root" ] || return 1
    local req_file="$root/install/requirements.json"
    [ -f "$req_file" ] || return 1
    python3 -c 'import json, re, sys
v = json.load(open(sys.argv[1])).get("daemons", {}).get(sys.argv[2], "")
sys.exit(0 if re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", v) and print(v) is None else 1)' "$req_file" "$name"
}

daemon_libexec_dir() {
    local dir="${FLUX_STAGE_LIBEXEC_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/flux-installer/libexec}"
    mkdir -p "$dir"
    echo "$dir"
}

restart_daemon_if_running() {
    local name="$1" pattern="$2" pids pid count
    shift 2
    [ "${FLUX_SKIP_DAEMON_RESTART:-0}" = "1" ] && return 0
    # A chroot install has no session of its own: never touch other processes.
    [ "${FLUX_CHROOT:-0}" = "1" ] && return 0
    command -v "$name" >/dev/null 2>&1 || return 0
    pids="$(pgrep -u "$(id -u)" -f "$pattern" 2>/dev/null)" || return 0
    "$name" "$@" >/dev/null 2>&1 || true
    for pid in $pids; do
        count=0
        while kill -0 "$pid" 2>/dev/null && [ "$count" -lt 40 ]; do
            sleep 0.05
            count=$((count + 1))
        done
    done
    "$name" start >/dev/null 2>&1 || true
}
