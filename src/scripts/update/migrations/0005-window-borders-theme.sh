#!/usr/bin/env bash
# scope: user
# Window borders are now an app of App theming, on by default: a 2 px border around the active
# window in the palette's primary color. A theme.apps list the user already chose does not pick up
# new defaults, so add "borders" to it once, then theme the borders right away. A missing or
# unreadable settings file, or one with no list of its own, is left alone: the defaults apply there.
set -u

. "$FLUX_DIR/scripts/update/migrate_lib.sh"

settings="${XDG_CONFIG_HOME:-$HOME/.config}/flux/settings.json"
[ -f "$settings" ] && [ ! -L "$settings" ] && [ -w "$settings" ] || exit 0

# add_borders <check|write> <settings>: check exits 0 only when the list lacks "borders".
add_borders() {
    python3 -I - "$@" <<'EOF'
import json, os, sys, tempfile

action, path = sys.argv[1:3]
try:
    with open(path, encoding="utf-8") as handle:
        data = json.load(handle)
except (OSError, ValueError):
    sys.exit(1)
theme = data.get("theme") if isinstance(data, dict) else None
apps = theme.get("apps") if isinstance(theme, dict) else None
if not isinstance(apps, list) or "borders" in apps:
    sys.exit(1)
if action == "write":
    apps.append("borders")
    fd, tmp = tempfile.mkstemp(prefix=".settings.", suffix=".tmp", dir=os.path.dirname(path))
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        json.dump(data, handle, indent=2, ensure_ascii=False)
        handle.write("\n")
    os.chmod(tmp, os.stat(path).st_mode & 0o777)
    os.replace(tmp, path)
EOF
}

add_borders check "$settings" || exit 0
backup_file "$settings" || exit 0
add_borders write "$settings" || exit 0
python3 "$FLUX_DIR/scripts/theming/apptheme.py" apply --only borders >/dev/null 2>&1 || true
exit 0
