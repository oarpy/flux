#!/usr/bin/env bash

# Connects the AI agents picked in the installer to Engram, Gentleman
# Programming's persistent memory, so each one remembers across sessions. The
# catalog's "engram" field (install/optional-packages.json) names the
# integration; deps.sh lists them with optional_engram_ids. Every setup runs
# with stdin closed, so a prompt takes its default answer instead of waiting.

engram_claude_desktop_config() {
    printf '%s/Claude/claude_desktop_config.json' "${XDG_CONFIG_HOME:-$HOME/.config}"
}

# Claude Code plugin and MCP server.
engram_connect_claude_code() {
    engram setup claude-code </dev/null
}

# OpenCode plugin and MCP server, shared by the terminal and desktop apps.
engram_connect_opencode() {
    engram setup opencode </dev/null
}

# Claude Desktop has no setup command: its MCP servers live in
# claude_desktop_config.json. The engram server is added next to the ones
# already there; a file that is not valid JSON is left alone. The file is
# replaced whole, so an interrupted install never leaves it half written, and
# a symlinked config (dotfiles) is updated through its link.
engram_connect_claude_desktop() {
    local engram_bin
    engram_bin="$(command -v engram)" || return 1
    python3 -I - "$(engram_claude_desktop_config)" "$engram_bin" <<'PY'
import json, os, sys, tempfile
from pathlib import Path

path, engram = Path(sys.argv[1]).resolve(), sys.argv[2]
try:
    text = path.read_text(encoding="utf-8") if path.exists() else ""
    config = json.loads(text) if text.strip() else {}
except (OSError, ValueError):
    sys.exit(1)
if not isinstance(config, dict):
    sys.exit(1)
servers = config.get("mcpServers", {})
if not isinstance(servers, dict):
    sys.exit(1)
wanted = {"command": engram, "args": ["mcp", "--tools=agent"]}
if servers.get("engram") == wanted:
    sys.exit(0)
servers["engram"] = wanted
config["mcpServers"] = servers
tmp = None
try:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        fh.write(json.dumps(config, indent=2) + "\n")
    if path.exists():
        os.chmod(tmp, path.stat().st_mode & 0o777)
    os.replace(tmp, path)
except OSError:
    if tmp:
        Path(tmp).unlink(missing_ok=True)
    sys.exit(1)
PY
}

# Gentle Shell brings its own Engram: its setup provisions its home with the
# Gentle AI companion packages, memory included, as its first run would.
engram_connect_gentle_shell() {
    local bin
    bin="$(command -v gentle-shell 2>/dev/null || printf '%s/.local/bin/gentle-shell' "$HOME")"
    [ -x "$bin" ] || return 1
    "$bin" setup </dev/null
}

# Links Flux's agent skills (src/agents/skills) into the skills folders of the
# agents installed on this machine; fluxd repeats it on every start. Never
# stops the install.
link_agent_skills() {
    bash "$1/src/scripts/agents/link_skills.sh" >/dev/null 2>&1 || true
}

# Runs the integration of each picked agent that is installed, once per
# integration (OpenCode and OpenCode Desktop share one). An agent whose
# package failed was reported already and is skipped. A failed integration is
# listed in the summary as engram:<id> and never stops the install.
connect_agents_to_engram() {
    [ ${#OPTIONAL_PKGS[@]} -gt 0 ] || return 0
    local -A done_ids=() check_of=() npm_of=() label_of=()
    local name id check npm label
    while IFS=$'\t' read -r name check npm; do
        [ -n "$name" ] || continue
        check_of["$name"]="$check"
        npm_of["$name"]="$npm"
    done < <(optional_catalog_entries)
    while IFS=$'\t' read -r name label; do
        label_of["$name"]="$label"
    done < <(optional_catalog_field label "${OPTIONAL_PKGS[@]}")

    while IFS=$'\t' read -r name id; do
        [ -n "$id" ] || continue
        [[ " ${FAILED_PKGS[*]} " == *" $name "* ]] && continue
        optional_entry_installed "${check_of[$name]:-$name}" "${npm_of[$name]:-}" || continue
        [ -z "${done_ids[$id]:-}" ] || continue
        done_ids["$id"]=1
        label="${label_of[$name]:-$name}"

        echo -e "\n\e[36m[ INFO ]\e[0m $(t "installer.agents.connecting" "agent=$label")"
        if [ "$id" != "gentle-shell" ] && ! command -v engram >/dev/null 2>&1; then
            echo -e "\e[33m[ WARN ]\e[0m $(t "installer.agents.no_engram" "agent=$label")"
            FAILED_PKGS+=("engram:$id")
            continue
        fi
        if declare -f "engram_connect_${id//-/_}" >/dev/null && "engram_connect_${id//-/_}"; then
            echo -e "\e[32m[ OK ] $(t "installer.agents.connected" "agent=$label")\e[0m"
        else
            echo -e "\e[31m[ FAILED ] $(t "installer.agents.failed" "agent=$label")\e[0m"
            FAILED_PKGS+=("engram:$id")
        fi
    done < <(optional_engram_ids)
    return 0
}
