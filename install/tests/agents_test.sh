#!/usr/bin/env bash
set -euo pipefail

# The agents step connects the AI agents picked in the installer to Engram.
# engram and gentle-shell are stand-ins that log how they were called, so
# nothing touches the real agents.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PASS=0
FAIL=0

assert_eq() {
    local label="$1" expected="$2" actual="$3"
    if [[ "$expected" == "$actual" ]]; then
        PASS=$((PASS + 1))
    else
        echo "FAIL: $label (expected='$expected', actual='$actual')"
        FAIL=$((FAIL + 1))
    fi
}

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT
STUBS="$TMP_ROOT/bin"
mkdir -p "$STUBS"
# Each stand-in logs its arguments and how many bytes it got on stdin: the
# step must close stdin so no prompt waits for an answer.
for cmd in engram gentle-shell; do
    cat > "$STUBS/$cmd" <<EOF
#!/bin/sh
printf '%s %s stdin=%s\n' "$cmd" "\$*" "\$(cat | wc -c)" >> "\$AGENTS_LOG"
exit "\${STUB_EXIT:-0}"
EOF
    chmod +x "$STUBS/$cmd"
done

# Runs a snippet with deps.sh and agents.sh loaded in a fresh HOME. Every
# package counts as installed. Prints the log of stand-in calls after the
# snippet's own output.
run_agents() {
    local snippet="$1"
    rm -rf "$TMP_ROOT/home"
    mkdir -p "$TMP_ROOT/home"
    : > "$TMP_ROOT/log"
    HOME="$TMP_ROOT/home" XDG_CONFIG_HOME="" AGENTS_LOG="$TMP_ROOT/log" PATH="$STUBS:$PATH" \
        PROJECT_ROOT="$REPO_ROOT" REPO_ROOT="$REPO_ROOT" bash -c '
        set -euo pipefail
        t() { printf "%s" "$1"; }
        t_or() { printf "%s" "$2"; }
        source "$REPO_ROOT/install/modules/deps.sh"
        source "$REPO_ROOT/install/modules/agents.sh"
        pm_is_installed() { return 0; }
        FAILED_PKGS=()
        '"$snippet"'
    ' <<< "y" >/dev/null
}

DESKTOP_CONFIG="$TMP_ROOT/home/.config/Claude/claude_desktop_config.json"

run_agents 'set_optional_pkgs claude-code opencode-desktop opencode; connect_agents_to_engram'
assert_eq "Claude Code and OpenCode run their setup once, with stdin closed" \
    "engram setup claude-code stdin=0
engram setup opencode stdin=0" "$(cat "$TMP_ROOT/log")"

run_agents 'set_optional_pkgs gentle-shell-gpui-bin; connect_agents_to_engram'
assert_eq "Gentle Shell sets up its own home once" "gentle-shell setup stdin=0" "$(cat "$TMP_ROOT/log")"

run_agents 'set_optional_pkgs glab; connect_agents_to_engram'
assert_eq "no agent, nothing runs" "" "$(cat "$TMP_ROOT/log")"

# Claude Desktop: the engram server joins the servers already configured.
run_agents '
    mkdir -p "$HOME/.config/Claude"
    printf "{\"mcpServers\": {\"x\": {\"command\": \"y\"}}, \"theme\": \"dark\"}" > "$HOME/.config/Claude/claude_desktop_config.json"
    set_optional_pkgs claude-desktop
    connect_agents_to_engram
    cp "$HOME/.config/Claude/claude_desktop_config.json" "$HOME/../first.json"
    connect_agents_to_engram
    printf "%s" "${FAILED_PKGS[*]}" > "$HOME/../failed"'
out="$(python3 -I -c '
import json, sys
c = json.load(open(sys.argv[1]))
print(c["mcpServers"]["x"]["command"], c["theme"], c["mcpServers"]["engram"]["command"], c["mcpServers"]["engram"]["args"])
' "$DESKTOP_CONFIG")"
assert_eq "Claude Desktop keeps its servers and gains engram" "y dark $STUBS/engram ['mcp', '--tools=agent']" "$out"
assert_eq "a second run leaves the file as it was" "" "$(cmp -s "$TMP_ROOT/first.json" "$DESKTOP_CONFIG" || echo changed)"
assert_eq "Claude Desktop fails nothing" "" "$(cat "$TMP_ROOT/failed")"

run_agents 'set_optional_pkgs claude-desktop; connect_agents_to_engram'
assert_eq "Claude Desktop without a config gets one" "engram" \
    "$(python3 -I -c 'import json,sys; print(*json.load(open(sys.argv[1]))["mcpServers"])' "$DESKTOP_CONFIG")"

run_agents '
    mkdir -p "$HOME/.config/Claude"
    printf "{not json" > "$HOME/.config/Claude/claude_desktop_config.json"
    set_optional_pkgs claude-desktop
    connect_agents_to_engram
    printf "%s" "${FAILED_PKGS[*]}" > "$HOME/../failed"'
assert_eq "a broken Claude Desktop config is left alone" "{not json" "$(cat "$DESKTOP_CONFIG")"
assert_eq "a broken Claude Desktop config is reported" "engram:claude-desktop" "$(cat "$TMP_ROOT/failed")"

# The config is replaced whole, never left half written; a symlinked config
# (dotfiles) stays a symlink.
run_agents '
    mkdir -p "$HOME/dotfiles" "$HOME/.config/Claude"
    printf "{\"theme\": \"dark\"}" > "$HOME/dotfiles/claude.json"
    ln -s "$HOME/dotfiles/claude.json" "$HOME/.config/Claude/claude_desktop_config.json"
    set_optional_pkgs claude-desktop
    connect_agents_to_engram
    [ -L "$HOME/.config/Claude/claude_desktop_config.json" ] && echo link > "$HOME/../kind"
    python3 -I -c "import json,sys; print(*json.load(open(sys.argv[1]))[\"mcpServers\"])" "$HOME/dotfiles/claude.json" > "$HOME/../servers"
    ls -A "$HOME/dotfiles" > "$HOME/../leftovers"'
assert_eq "a symlinked Claude Desktop config stays a symlink" "link" "$(cat "$TMP_ROOT/kind" 2>/dev/null)"
assert_eq "the symlink target gains engram" "engram" "$(cat "$TMP_ROOT/servers")"
assert_eq "no temporary file is left behind" "claude.json" "$(cat "$TMP_ROOT/leftovers")"

# A config that can't be written is reported, without a Python traceback.
run_agents '
    mkdir -p "$HOME/.config"
    printf "x" > "$HOME/.config/Claude"
    set_optional_pkgs claude-desktop
    connect_agents_to_engram > "$HOME/../output" 2>&1
    printf "%s" "${FAILED_PKGS[*]}" > "$HOME/../failed"'
assert_eq "an unwritable config is reported" "engram:claude-desktop" "$(cat "$TMP_ROOT/failed")"
assert_eq "an unwritable config prints no traceback" "0" "$(grep -c Traceback "$TMP_ROOT/output" || true)"

# An agent whose package failed is skipped without a second failure.
run_agents '
    set_optional_pkgs claude-code
    FAILED_PKGS=(claude-code)
    connect_agents_to_engram
    printf "%s" "${FAILED_PKGS[*]}" > "$HOME/../failed"'
assert_eq "a failed agent is not set up" "" "$(cat "$TMP_ROOT/log")"
assert_eq "a failed agent is reported once" "claude-code" "$(cat "$TMP_ROOT/failed")"

# A failing setup is reported and the step goes on.
STUB_EXIT=1 run_agents '
    set_optional_pkgs opencode claude-code
    connect_agents_to_engram
    printf "%s" "${FAILED_PKGS[*]}" > "$HOME/../failed"'
assert_eq "failed setups are reported" "engram:opencode engram:claude-code" "$(cat "$TMP_ROOT/failed")"

# Without the engram binary the system-Engram agents are reported, while
# Gentle Shell, which brings its own Engram, still runs.
rm "$STUBS/engram"
run_agents '
    set_optional_pkgs claude-code gentle-shell
    connect_agents_to_engram
    printf "%s" "${FAILED_PKGS[*]}" > "$HOME/../failed"'
assert_eq "no engram binary, Claude Code is reported" "engram:claude-code" "$(cat "$TMP_ROOT/failed")"
assert_eq "no engram binary, Gentle Shell still runs" "gentle-shell setup stdin=0" "$(cat "$TMP_ROOT/log")"

# The step is wired into both installer paths.
grep -qE '^    agents\)' "$REPO_ROOT/install/modules/step_runner.sh" \
    && PASS=$((PASS + 1)) || { echo "FAIL: step_runner has no agents step"; FAIL=$((FAIL + 1)); }
grep -q 'connect_agents_to_engram' "$REPO_ROOT/install/install.sh" \
    && PASS=$((PASS + 1)) || { echo "FAIL: plain install does not connect agents"; FAIL=$((FAIL + 1)); }

echo "Passed: $PASS, Failed: $FAIL"
[ "$FAIL" -eq 0 ]
