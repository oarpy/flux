#!/usr/bin/env bash
# Moving from the serpantinum-* daemons to flux-core, flux-audio and flux-gamma:
# the session migration (src/scripts/migrate_serpantinum.sh) and the system
# migration that links the new daemons (src/scripts/update/migrations/0001-flux-daemon-links.sh).

set -u

REPO_ROOT="$(dirname "$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")")"
SCRIPT="$REPO_ROOT/src/scripts/migrate_serpantinum.sh"
LINKS="$REPO_ROOT/src/scripts/update/migrations/0001-flux-daemon-links.sh"
SANDBOX="$(mktemp -d)"
STUBS="$SANDBOX/stubs"
PIDS="$SANDBOX/pids"
trap 'xargs -r kill -KILL < "$PIDS" 2>/dev/null; rm -rf "$SANDBOX"' EXIT

failures=0
check() {
    if eval "$2"; then
        echo "ok    $1"
    else
        echo "FAIL  $1"
        failures=$((failures + 1))
    fi
}

mkdir -p "$STUBS"
export XDG_RUNTIME_DIR="$SANDBOX/run"
mkdir -p "$XDG_RUNTIME_DIR"

reset_home() {
    export HOME="$SANDBOX/home-$1"
    unset XDG_STATE_HOME QS_STATE_DIR
    OLD="$HOME/.local/state/serpantinum"
    NEW="$HOME/.local/state/flux"
    MARKER="$NEW/serpantinum-migrated"
    mkdir -p "$HOME"
}

# A process whose command line looks like a running serpantinum daemon
fake_daemon() {
    local name="$1"; shift
    mkdir -p "$SANDBOX/legacy"
    printf '#!/usr/bin/env bash\nwhile :; do sleep 0.2; done\n' > "$SANDBOX/legacy/$name"
    chmod +x "$SANDBOX/legacy/$name"
    "$SANDBOX/legacy/$name" "$@" >/dev/null 2>&1 &
    echo "$!" >> "$PIDS"
    echo "$!"
}

alive() { kill -0 "$1" 2>/dev/null; }

echo "== a session updated from serpantinum"
reset_home update
mkdir -p "$OLD/clipboard" "$NEW/clipboard"
printf 'old history' > "$OLD/clipboard/history.sqlite"
printf 'old wal' > "$OLD/clipboard/history.sqlite-wal"
printf '1 0 0 0 0 0 0 0 0 0 0\n' > "$OLD/audio.state"
printf 'kept' > "$NEW/audio.state"
core="$(fake_daemon serpantinum-core)"
audio="$(fake_daemon serpantinum-audio daemon)"
other="$(fake_daemon flux-core)"
bash "$SCRIPT"
check "the clipboard history is copied" "[ \"\$(cat '$NEW/clipboard/history.sqlite')\" = 'old history' ] && [ -f '$NEW/clipboard/history.sqlite-wal' ]"
check "the old history is left for a rollback" "[ -f '$OLD/clipboard/history.sqlite' ]"
check "a file the new daemons wrote is not overwritten" "[ \"\$(cat '$NEW/audio.state')\" = 'kept' ]"
check "the serpantinum daemons are stopped" "! alive $core && ! alive $audio"
check "other processes keep running" "alive $other"
check "a marker is written" "[ -f '$MARKER' ]"

echo "== it runs once"
printf 'newer' > "$NEW/clipboard/history.sqlite"
printf 'changed' > "$OLD/clipboard/history.sqlite"
bash "$SCRIPT"
check "a second run copies nothing" "[ \"\$(cat '$NEW/clipboard/history.sqlite')\" = 'newer' ]"

echo "== a fresh install"
reset_home fresh
bash "$SCRIPT"
check "only the marker is written" "[ -f '$MARKER' ] && [ ! -e '$OLD' ]"

echo "== XDG_STATE_HOME is followed"
reset_home xdg
export XDG_STATE_HOME="$HOME/state"
mkdir -p "$XDG_STATE_HOME/serpantinum/clipboard"
printf 'x' > "$XDG_STATE_HOME/serpantinum/clipboard/history.sqlite"
bash "$SCRIPT"
check "the history lands in \$XDG_STATE_HOME/flux" "[ -f '$XDG_STATE_HOME/flux/clipboard/history.sqlite' ] && [ -f '$XDG_STATE_HOME/flux/serpantinum-migrated' ]"
unset XDG_STATE_HOME

echo "== the system migration links the new daemons"
reset_home links
base="$HOME/.local/share/flux"
mkdir -p "$base/versions/v1/src" "$base/versions/v1/libexec"
ln -s versions/v1 "$base/current"
printf '#!/usr/bin/env bash\nexec "$@"\n' > "$STUBS/sudo"
chmod +x "$STUBS/sudo"
FLUX_DIR="$base/versions/v1/src" FLUX_SYSTEM_PREFIX="$SANDBOX/prefix" PATH="$STUBS:$PATH" bash "$LINKS"
rc=$?
check "it succeeds" "[ $rc -eq 0 ]"
for name in flux-core flux-audio flux-gamma; do
    check "$name is linked in the system bin" "[ \"\$(readlink '$SANDBOX/prefix/bin/$name')\" = '$base/current/libexec/$name' ]"
    check "$name is linked in ~/.local/bin" "[ \"\$(readlink '$HOME/.local/bin/$name')\" = '$base/current/libexec/$name' ]"
done
FLUX_DIR="$base/versions/v1/src" FLUX_SYSTEM_PREFIX="$SANDBOX/prefix" PATH="$STUBS:$PATH" bash "$LINKS"
check "a second run succeeds" "[ $? -eq 0 ]"

echo "== the system migration leaves a tree outside versions alone"
FLUX_DIR="$REPO_ROOT/src" FLUX_SYSTEM_PREFIX="$SANDBOX/prefix-repo" PATH="$STUBS:$PATH" bash "$LINKS"
check "it succeeds without linking" "[ $? -eq 0 ] && [ ! -e '$SANDBOX/prefix-repo' ]"

echo "$([ "$failures" -eq 0 ] && echo 'all passed' || echo "$failures FAILED")"
[ "$failures" -eq 0 ]
