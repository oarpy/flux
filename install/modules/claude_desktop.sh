# Claude Desktop picked in the installer (an optional app whose catalog
# "theme" is claude-desktop) follows the wallpaper. Its app theme is turned on
# with the other optional apps (enable_optional_app_themes), but the app has
# no way to load a theme file, so live.sh enable puts a small hook into its
# app.asar that does, and a pacman hook keeps it there across upgrades.
# Picking Claude Desktop in the installer is the consent live.sh would
# otherwise ask for.
#
# Nothing here stops the install; a failure is listed in the summary as
# claude-desktop:live.

claude_desktop_app_dir() {
    printf '%s/src/assets/matugen/apps/claude-desktop' "$1"
}

claude_desktop_picked() {
    optional_theme_ids | grep -qx 'claude-desktop'
}

# Writes the theme file when the wallpaper's colors already exist (a
# reinstall); on a first install the shell does it once it has them.
claude_desktop_apply_theme() {
    local project_root="$1" state="${XDG_STATE_HOME:-$HOME/.local/state}/flux"
    [ -f "$state/matugen/palette.json" ] || return 0
    python3 "$project_root/src/scripts/theming/apptheme.py" apply --only claude-desktop >/dev/null 2>&1 || true
}

# Returns 3 when Claude Desktop has no install folder Flux knows (a Flatpak).
claude_desktop_enable_live() {
    local project_root="$1" code
    FLUX_CLAUDE_YES=1 bash "$(claude_desktop_app_dir "$project_root")/live.sh" enable </dev/null >/dev/null 2>&1
    code=$?
    case "$code" in
        0) return 0 ;;
        2) return 3 ;;
    esac
    return 1
}

setup_claude_desktop() {
    local project_root="$1" code
    claude_desktop_picked || return 0
    command -v claude-desktop >/dev/null 2>&1 || return 0

    echo -e "\n\e[36m[ INFO ]\e[0m $(t_or "installer.claude_desktop.setting_up" "Setting up Claude Desktop...")"
    claude_desktop_apply_theme "$project_root"
    claude_desktop_enable_live "$project_root"
    code=$?
    if [ "$code" -eq 0 ]; then
        echo -e "\e[32m[ OK ] $(t_or "installer.claude_desktop.live" "Claude Desktop changes colors with the wallpaper.")\e[0m"
    elif [ "$code" -ne 3 ]; then
        echo -e "\e[33m[ WARN ]\e[0m $(t_or "installer.claude_desktop.live_failed" "Could not give Claude Desktop Flux's colors. Run: fluxsh set theme live claude-desktop on")"
        FAILED_PKGS+=("claude-desktop:live")
    fi
    return 0
}
