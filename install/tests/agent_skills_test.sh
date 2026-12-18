#!/usr/bin/env bash
set -euo pipefail

# Flux's agent skills are linked into the skills folders of the AI agents that
# are installed. Agents are stand-in commands on a PATH that holds nothing else,
# so the agents of the machine running the test are never seen.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
LINKER="$REPO_ROOT/src/scripts/agents/link_skills.sh"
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
SYSBIN="$TMP_ROOT/sysbin"
mkdir -p "$SYSBIN"
for tool in bash dirname basename readlink grep mkdir ln rm cat; do
    ln -s "$(command -v "$tool")" "$SYSBIN/$tool"
done
BASH_BIN="$(command -v bash)"

H="$TMP_ROOT/home"
CURRENT="$H/.local/share/flux/current/src/agents/skills"

# A fresh home with a deployed tree that ships the given skills, and stand-ins
# for the given agent commands.
fresh_home() {
    local skills="$1"
    shift
    rm -rf "$H" "$TMP_ROOT/agents"
    mkdir -p "$H" "$TMP_ROOT/agents"
    for skill in $skills; do
        mkdir -p "$CURRENT/$skill"
        printf -- '---\nname: %s\n---\n' "$skill" > "$CURRENT/$skill/SKILL.md"
    done
    for cmd in "$@"; do
        printf '#!/bin/sh\n' > "$TMP_ROOT/agents/$cmd"
        chmod +x "$TMP_ROOT/agents/$cmd"
    done
}

link() {
    HOME="$H" XDG_DATA_HOME="" XDG_STATE_HOME="" XDG_CONFIG_HOME="" CLAUDE_CONFIG_DIR="${CLAUDE_DIR:-}" \
        PATH="$TMP_ROOT/agents:$SYSBIN" "$BASH_BIN" "$LINKER" "$@"
}

target_of() {
    readlink "$1" 2>/dev/null || echo none
}

fresh_home "flux-shell"
link
assert_eq "no agent, no skills folder" "none none" \
    "$(target_of "$H/.claude/skills/flux-shell") $(target_of "$H/.agents/skills/flux-shell")"

fresh_home "flux-shell" claude
link
assert_eq "Claude Code gets the skill through the current tree" "$CURRENT/flux-shell" "$(target_of "$H/.claude/skills/flux-shell")"
assert_eq "Claude Code alone leaves the shared folder alone" "none" "$(target_of "$H/.agents/skills/flux-shell")"

for agent in opencode gentle-shell codex; do
    fresh_home "flux-shell" "$agent"
    link
    assert_eq "$agent gets the skill in the shared folder" "$CURRENT/flux-shell" "$(target_of "$H/.agents/skills/flux-shell")"
done

# Gentle Shell installed by npm lives in ~/.local/bin, which may not be in PATH.
fresh_home "flux-shell"
mkdir -p "$H/.local/bin"
printf '#!/bin/sh\n' > "$H/.local/bin/gentle-shell"
chmod +x "$H/.local/bin/gentle-shell"
link
assert_eq "an agent in ~/.local/bin is found" "$CURRENT/flux-shell" "$(target_of "$H/.agents/skills/flux-shell")"

# Claude Desktop's Code tab reads ~/.claude even without the claude command.
fresh_home "flux-shell"
mkdir -p "$H/.claude"
link
assert_eq "an existing ~/.claude counts as Claude" "$CURRENT/flux-shell" "$(target_of "$H/.claude/skills/flux-shell")"

fresh_home "flux-shell" claude
CLAUDE_DIR="$H/claude-elsewhere" link
assert_eq "CLAUDE_CONFIG_DIR moves the Claude folder" "$CURRENT/flux-shell" "$(target_of "$H/claude-elsewhere/skills/flux-shell")"

fresh_home "flux-shell flux-extra" claude opencode
link
assert_eq "every shipped skill is linked" "flux-extra flux-shell" "$(ls "$H/.claude/skills" | xargs)"
link
assert_eq "a second run changes nothing" "flux-extra flux-shell" "$(ls "$H/.agents/skills" | xargs)"

# A skill folder of the user's own with the same name is kept.
fresh_home "flux-shell" claude
mkdir -p "$H/.claude/skills/flux-shell"
printf 'mine' > "$H/.claude/skills/flux-shell/SKILL.md"
link
assert_eq "the user's own skill folder is kept" "mine" "$(cat "$H/.claude/skills/flux-shell/SKILL.md")"

fresh_home "flux-shell" claude
mkdir -p "$H/.claude/skills" "$H/dotfiles/flux-shell"
ln -s "$H/dotfiles/flux-shell" "$H/.claude/skills/flux-shell"
link
assert_eq "the user's own link is kept" "$H/dotfiles/flux-shell" "$(target_of "$H/.claude/skills/flux-shell")"

# A link the user removed stays removed.
fresh_home "flux-shell" claude
link
rm "$H/.claude/skills/flux-shell"
link
assert_eq "a removed link is not put back" "none" "$(target_of "$H/.claude/skills/flux-shell")"

# A link into an older tree is moved to the current one.
fresh_home "flux-shell" claude
mkdir -p "$H/.claude/skills" "$H/.local/share/flux/versions/old/src/agents/skills/flux-shell"
ln -s "$H/.local/share/flux/versions/old/src/agents/skills/flux-shell" "$H/.claude/skills/flux-shell"
link
assert_eq "an old tree's link follows the current tree" "$CURRENT/flux-shell" "$(target_of "$H/.claude/skills/flux-shell")"

# A skill that no longer ships loses its link.
fresh_home "flux-shell flux-old" claude
link
rm -rf "$CURRENT/flux-old"
link
assert_eq "a skill that is gone loses its link" "flux-shell" "$(ls "$H/.claude/skills" | xargs)"

# Without a deployed tree (git checkout, package) the script's own tree is used.
fresh_home "" claude
rm -rf "$H/.local/share/flux"
link
assert_eq "without a deployed tree the repo's skills are linked" "$REPO_ROOT/src/agents/skills/flux-shell" \
    "$(target_of "$H/.claude/skills/flux-shell")"

# --remove takes only Flux's links away.
fresh_home "flux-shell" claude opencode
mkdir -p "$H/.claude/skills/mine"
link
link --remove
assert_eq "--remove takes Flux's links" "none none" \
    "$(target_of "$H/.claude/skills/flux-shell") $(target_of "$H/.agents/skills/flux-shell")"
assert_eq "--remove keeps the user's skills" "mine" "$(ls "$H/.claude/skills" | xargs)"
link
assert_eq "after --remove a new install links again" "$CURRENT/flux-shell" "$(target_of "$H/.claude/skills/flux-shell")"

# The shipped skills are valid Agent Skills.
for skill_md in "$REPO_ROOT"/src/agents/skills/*/SKILL.md; do
    dir="$(basename "$(dirname "$skill_md")")"
    out="$(python3 -I - "$skill_md" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
m = re.match(r"---\n(.*?)\n---\n", text, re.S)
fields = dict(line.split(": ", 1) for line in m.group(1).splitlines()) if m else {}
name, desc = fields.get("name", ""), fields.get("description", "")
ok_name = re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", name) and len(name) <= 64
print(name, bool(ok_name), desc.startswith("Use when"), 0 < len(desc) <= 1024)
PY
)"
    assert_eq "$dir: valid name and description" "$dir True True True" "$out"
done

python3 -I "$REPO_ROOT/install/tests/agent_skills_reference.py" --check \
    && PASS=$((PASS + 1)) || { echo "FAIL: the settings reference is stale"; FAIL=$((FAIL + 1)); }

# The skills ship with every release.
out="$(cd "$REPO_ROOT/src/scripts/update" && python3 -I -c '
import sys; sys.path.insert(0, ".")
from manifest import is_in_scope
print(is_in_scope("src/agents/skills/flux-shell/SKILL.md"), is_in_scope("src/scripts/agents/link_skills.sh"))')"
assert_eq "skills and linker are part of a release" "True True" "$out"

# Wired into the installer, the daemon and the uninstaller.
grep -q 'link_agent_skills "$PROJECT_ROOT"' "$REPO_ROOT/install/install.sh" \
    && PASS=$((PASS + 1)) || { echo "FAIL: plain install does not link skills"; FAIL=$((FAIL + 1)); }
grep -q 'link_agent_skills "$PROJECT_ROOT"' "$REPO_ROOT/install/modules/step_runner.sh" \
    && PASS=$((PASS + 1)) || { echo "FAIL: step_runner does not link skills"; FAIL=$((FAIL + 1)); }
grep -q 'scripts/agents/link_skills.sh"$' "$REPO_ROOT/bin/fluxd" \
    && PASS=$((PASS + 1)) || { echo "FAIL: fluxd does not link skills"; FAIL=$((FAIL + 1)); }
grep -q 'link_skills.sh" --remove' "$REPO_ROOT/install/modules/uninstall.sh" \
    && PASS=$((PASS + 1)) || { echo "FAIL: uninstall does not remove skills"; FAIL=$((FAIL + 1)); }

echo "Passed: $PASS, Failed: $FAIL"
[ "$FAIL" -eq 0 ]
