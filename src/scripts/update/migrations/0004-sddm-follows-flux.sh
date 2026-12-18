#!/usr/bin/env bash
# scope: system
# The SDDM login screen now shows the Flux wallpaper and palette. The greeter cannot read the
# user's home, so Flux copies both into /var/lib/flux/sddm, a folder the user owns and everyone
# can read, and the theme reads theme.conf.user from there through a link. Give an install that
# already uses the Flux login theme the new theme files, that folder, the link and a first copy.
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
sudo install -d -m 755 "${sync_dir%/*}" || exit 1
sudo install -d -m 755 -o "$(id -un)" "$sync_dir" || exit 1
sudo ln -sfn "$sync_dir/theme.conf.user" "$theme/theme.conf.user" || exit 1

# A first copy, so the login screen matches before the shell next changes its palette.
state="${QS_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/flux}"
image="${XDG_CACHE_HOME:-$HOME/.cache}/flux/wallpaper/current_wallpaper.png"
palette="$state/matugen/palette.json"
settings="${XDG_CONFIG_HOME:-$HOME/.config}/flux/settings.json"
mode="dark"
if [ -s "$settings" ] && command -v jq >/dev/null 2>&1; then
    mode="$(jq -r '.theme.mode // "dark"' "$settings" 2>/dev/null || echo dark)"
fi
if [ -f "$image" ] && [ -f "$palette" ]; then
    FLUX_SDDM_DIR="$sync_dir" python3 "$FLUX_DIR/scripts/theming/sddm_sync.py" "$image" "$palette" "$mode" >/dev/null 2>&1 || true
fi
exit 0
