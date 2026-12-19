#!/usr/bin/env bash
# scope: system
# The login theme learned the Bento style, which reaches it as style= in theme.conf.user.
# Give an install that uses the Flux login theme the new theme files, and sync again so the
# greeter takes the style chosen in settings.json. The theme.conf.user link stays as it is.
# A package install gets the theme from its package, and a machine without the theme is left alone.
set -u

tree="$(dirname "$FLUX_DIR")"
theme="${FLUX_SDDM_THEME_DIR:-/usr/share/sddm/themes/material-you}"
sync_dir="${FLUX_SDDM_DIR:-/var/lib/flux/sddm}"
theme_src="$tree/config/sddm/themes/material-you"

[ -f "$tree/package-managed" ] && exit 0
[ -d "$theme" ] || exit 0
[ -f "$theme_src/Main.qml" ] || exit 0

sudo cp -r "$theme_src/." "$theme/" || exit 1
sudo chmod -R 755 "$theme" || exit 1

# Without the shared folder the login screen does not follow Flux yet: nothing to sync.
[ -d "$sync_dir" ] || exit 0

state="${QS_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/flux}"
image="${XDG_CACHE_HOME:-$HOME/.cache}/flux/wallpaper/current_wallpaper.png"
palette="$state/matugen/palette.json"
settings="${XDG_CONFIG_HOME:-$HOME/.config}/flux/settings.json"
mode="dark"
if [ -s "$settings" ] && command -v jq >/dev/null 2>&1; then
    mode="$(jq -r '.theme.mode // "dark"' "$settings" 2>/dev/null || echo dark)"
fi
if [ -f "$image" ] && [ -f "$palette" ]; then
    FLUX_SDDM_DIR="$sync_dir" QS_SETTINGS="$settings" python3 "$FLUX_DIR/scripts/theming/sddm_sync.py" "$image" "$palette" "$mode" >/dev/null 2>&1 || true
fi
exit 0
