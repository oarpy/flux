#!/usr/bin/env bash
# Makes Flux's agent skills (src/agents/skills/<name>/SKILL.md) visible to the AI
# agents installed on this machine, by linking each skill folder into the
# folders the agents read skills from:
#
#   ~/.claude/skills  Claude Code and the Code tab of Claude Desktop
#                     (CLAUDE_CONFIG_DIR moves it)
#   ~/.agents/skills  the shared Agent Skills folder: OpenCode, Gentle Shell
#                     and other Pi-based agents, Codex, Gemini CLI
#
# A folder is only used when one of its agents is installed. The links point at
# the deployed tree through ~/.local/share/flux/current, so an update brings new
# skill text without touching them. fluxd runs this on every start, so an agent
# installed after Flux gets the skills at the next login.
#
# The user stays in charge:
# - a skill folder of the same name that is not our link is never touched;
# - a link removed by hand is not put back: every link made is recorded in
#   ${XDG_STATE_HOME:-~/.local/state}/flux/agent-skills.list;
# - links of ours whose skill no longer ships are removed.
#
# --remove takes every link of ours away again (used by the uninstaller).
set -u

data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/flux"
record="$state_dir/agent-skills.list"
own_skills="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../agents/skills" 2>/dev/null && pwd)"

# Prefer the stable path of the deployed tree over the folder of this copy,
# which is a versioned tree that a later update prunes.
skills_src="$own_skills"
[ -d "$data_home/flux/current/src/agents/skills" ] && skills_src="$data_home/flux/current/src/agents/skills"

have() {
    local cmd
    for cmd in "$@"; do
        command -v "$cmd" >/dev/null 2>&1 && return 0
        [ -x "$HOME/.local/bin/$cmd" ] && return 0
    done
    return 1
}

# The skills folder of each agent family that is installed, one per line.
target_dirs() {
    local claude_home="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
    if have claude claude-desktop || [ -d "$claude_home" ]; then
        printf '%s\n' "$claude_home/skills"
    fi
    if have opencode opencode-desktop gentle-shell pi codex gemini \
        || [ -d "$HOME/.agents" ] || [ -d "${XDG_CONFIG_HOME:-$HOME/.config}/opencode" ] || [ -d "$HOME/.pi" ]; then
        printf '%s\n' "$HOME/.agents/skills"
    fi
}

# Whether a link was made by Flux: it points into some Flux tree's skills.
is_ours() {
    [ -L "$1" ] || return 1
    case "$(readlink "$1" 2>/dev/null)" in
        */src/agents/skills/*) return 0 ;;
    esac
    return 1
}

recorded() {
    [ -f "$record" ] && grep -qxF -- "$1" "$record"
}

remember() {
    recorded "$1" && return 0
    mkdir -p "$state_dir" && printf '%s\n' "$1" >> "$record"
}

# Every link of ours in the folders an agent may read, installed or not.
our_links() {
    local dir link
    for dir in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills" "$HOME/.agents/skills"; do
        [ -d "$dir" ] || continue
        for link in "$dir"/*; do
            is_ours "$link" && printf '%s\n' "$link"
        done
    done
}

if [ "${1:-}" = "--remove" ]; then
    while IFS= read -r link; do
        rm -f "$link"
    done < <(our_links)
    rm -f "$record"
    exit 0
fi

[ -n "$own_skills" ] && [ -d "$skills_src" ] || exit 0

# A skill that no longer ships leaves a dangling link behind.
while IFS= read -r link; do
    [ -e "$link" ] || rm -f "$link"
done < <(our_links)

while IFS= read -r dir; do
    for skill in "$skills_src"/*/; do
        skill="${skill%/}"
        [ -f "$skill/SKILL.md" ] || continue
        link="$dir/$(basename "$skill")"
        if [ -L "$link" ]; then
            is_ours "$link" || continue
            [ "$(readlink "$link")" = "$skill" ] || ln -sfn "$skill" "$link"
            remember "$link"
        elif [ -e "$link" ]; then
            continue
        elif ! recorded "$link"; then
            mkdir -p "$dir" && ln -s "$skill" "$link" && remember "$link"
        fi
    done
done < <(target_dirs)
exit 0
