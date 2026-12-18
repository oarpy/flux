#!/usr/bin/env python3
"""Builds the flux-shell skill's settings reference from the documentation.

src/agents/skills/flux-shell/reference/settings.md is the "Options" section of
docs/configure/Configure.md, with links to other doc pages pointed at the
website, since the docs folder is not deployed with the skill.

  python3 install/tests/agent_skills_reference.py          rewrite the file
  python3 install/tests/agent_skills_reference.py --check  exit 1 if stale
"""
import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SOURCE = REPO / "docs" / "configure" / "Configure.md"
TARGET = REPO / "src" / "agents" / "skills" / "flux-shell" / "reference" / "settings.md"
SITE = "https://flux.oarpy.com"

HEADER = """# Flux settings reference

<!-- Generated from docs/configure/Configure.md by install/tests/agent_skills_reference.py. Do not edit. -->

Every key of `~/.config/flux/settings.json`. Set one with `fluxsh config set <key> <value>` (values are parsed as JSON, then as a plain string); it applies live. Read one with `fluxsh config get <key>`.
"""


def slug_of(page: Path) -> str:
    match = re.search(r"^slug:\s*(\S+)\s*$", page.read_text(encoding="utf-8"), re.M)
    if not match:
        raise SystemExit(f"{page} has no slug")
    return match.group(1)


def to_site(match: re.Match) -> str:
    text, target = match.group(1), match.group(2)
    page, _, anchor = target.partition("#")
    url = SITE + slug_of((SOURCE.parent / page).resolve())
    return f"[{text}]({url}{'#' + anchor if anchor else ''})"


def build() -> str:
    text = SOURCE.read_text(encoding="utf-8")
    start = text.index("\n## Options\n") + len("\n## Options\n")
    body = re.sub(r"\[([^\]]*)\]\((\.{1,2}/[^)\s]+\.md(?:#[^)\s]*)?)\)", to_site, text[start:])
    return HEADER + body


def main() -> int:
    wanted = build()
    if "--check" in sys.argv[1:]:
        current = TARGET.read_text(encoding="utf-8") if TARGET.exists() else ""
        if current != wanted:
            print(f"{TARGET.relative_to(REPO)} is stale: run python3 install/tests/agent_skills_reference.py")
            return 1
        return 0
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    TARGET.write_text(wanted, encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
