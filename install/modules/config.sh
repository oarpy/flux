CONFIG_DIR="$HOME/.config/flux"
CONFIG_FILE="$CONFIG_DIR/settings.json"

# Turns on the app theme of each optional app the user picked that Flux can
# theme (optional_theme_ids), so Zen picked here follows the wallpaper without
# a trip to Theme > Apps. While theme.apps is unset the shell themes the apps
# marked "default"; those stay on when the list is first written.
enable_optional_app_themes() {
    local project_root="$1" ids=()
    mapfile -t ids < <(optional_theme_ids)
    [ ${#ids[@]} -gt 0 ] && [ -s "$CONFIG_FILE" ] || return 0
    python3 -I - "$CONFIG_FILE" "$project_root/src/assets/matugen/apps" "${ids[@]}" <<'PY' || true
import json, re, sys
from pathlib import Path

path, apps_dir, ids = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3:]
try:
    settings = json.loads(path.read_text(encoding="utf-8"))
except (OSError, ValueError):
    sys.exit(0)
if not isinstance(settings, dict):
    sys.exit(0)
theme = settings.get("theme")
if not isinstance(theme, dict):
    theme = {}
apps = theme.get("apps")
if not isinstance(apps, list):
    apps = []
    for f in sorted(apps_dir.glob("*/app.json")):
        try:
            if json.loads(f.read_text(encoding="utf-8")).get("default") is True:
                apps.append(f.parent.name)
        except (OSError, ValueError, AttributeError):
            pass
added = [i for i in dict.fromkeys(ids)
         if re.fullmatch(r"[a-z0-9][a-z0-9_-]{0,63}", i)
         and (apps_dir / i / "app.json").is_file()
         and i not in apps]
if not added:
    sys.exit(0)
theme["apps"] = apps + added
settings["theme"] = theme
# written through, like the rest of the installer, so a symlink stays
path.write_text(json.dumps(settings, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
PY
}

init_flux_config() {
    local project_root="$1"
    local wallpaper_dir="$2"
    local install_state="$3"
    local is_reinstall="$4"
    local template_json="$project_root/config/flux/settings.json"
    local script_path="$project_root/src/scripts/location.sh"

    if [[ "$install_state" == "current" && "$is_reinstall" != "true" ]]; then
        return 0
    fi

    mkdir -p "$CONFIG_DIR"

    local sys_lang="en"
    command -v detect_system_language &>/dev/null && sys_lang="$(detect_system_language)"

    if [ -f "$template_json" ]; then
        if [ -f "$CONFIG_FILE" ] && [ -s "$CONFIG_FILE" ]; then
            local merged_json
            merged_json=$(jq -s --arg wp "$wallpaper_dir" --arg lang "$sys_lang" '
                (.[0] * .[1])
                * (if ($wp | length > 0) then {wallpaperDir: $wp} else {} end)
                * (if (.[1].general.language // null) == null then {general: {language: $lang}} else {} end)
            ' "$template_json" "$CONFIG_FILE" 2>/dev/null)
            if [ -n "$merged_json" ]; then
                echo "$merged_json" > "$CONFIG_FILE"
            fi
        else
            local initial_json
            initial_json=$(jq --arg wp "$wallpaper_dir" --arg lang "$sys_lang" '
                . * (if ($wp | length > 0) then {wallpaperDir: $wp} else {} end)
                  * {general: {language: $lang}}
            ' "$template_json" 2>/dev/null)
            if [ -n "$initial_json" ]; then
                echo "$initial_json" > "$CONFIG_FILE"
            else
                cp "$template_json" "$CONFIG_FILE"
            fi
        fi
    elif [ ! -f "$CONFIG_FILE" ]; then
        if [ -n "$wallpaper_dir" ]; then
            echo "{\"wallpaperDir\": \"$wallpaper_dir\"}" > "$CONFIG_FILE"
        else
            echo "{}" > "$CONFIG_FILE"
        fi
    fi

    if [[ "$is_reinstall" == "true" || "$install_state" == "fresh" || "$install_state" == "legacy" ]]; then
        if [ -f "$script_path" ]; then
            bash "$script_path" --refresh >/dev/null 2>&1 || true
        elif [ -f "${XDG_DATA_HOME:-$HOME/.local/share}/flux/current/src/scripts/location.sh" ]; then
            bash "${XDG_DATA_HOME:-$HOME/.local/share}/flux/current/src/scripts/location.sh" --refresh >/dev/null 2>&1 || true
        fi
    fi
}
