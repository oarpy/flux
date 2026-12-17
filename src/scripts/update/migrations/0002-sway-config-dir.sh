#!/usr/bin/env bash
# scope: user
# The sway config shipped until now included `config/<file>`, but `config` is the main file itself
# and the modular files live in `configDir/`. Sway skips an include it cannot find without a word,
# so variables, input, layout, autostart and keybinds were never loaded. Point those lines at
# configDir/. Only lines of the exact shipped form are changed, and only when configDir/ exists.
set -u

dir="${XDG_CONFIG_HOME:-$HOME/.config}/sway"
config="$dir/config"

[ -f "$config" ] || exit 0
[ -L "$config" ] && exit 0
[ -d "$dir/configDir" ] || exit 0
[ -w "$config" ] && [ -w "$dir" ] || exit 0
grep -qE '^include config/[A-Za-z0-9_.-]+[[:space:]]*$' "$config" || exit 0

if [ -n "${FLUX_BACKUP_DIR:-}" ]; then
    mkdir -p "$FLUX_BACKUP_DIR" && cp -p "$config" "$FLUX_BACKUP_DIR/sway-config" || exit 0
fi

tmp="$dir/.config.flux-migrate"
sed -E 's#^include config/([A-Za-z0-9_.-]+)[[:space:]]*$#include configDir/\1#' "$config" > "$tmp" || { rm -f "$tmp"; exit 0; }

# The files now load for the first time: keep the old config if sway rejects them.
if command -v sway >/dev/null 2>&1 && ! sway -C -c "$tmp" >/dev/null 2>&1; then
    rm -f "$tmp"
    exit 0
fi

chmod --reference="$config" "$tmp" 2>/dev/null || true
mv -f "$tmp" "$config" || { rm -f "$tmp"; exit 0; }

if [ -n "${SWAYSOCK:-}" ] && command -v swaymsg >/dev/null 2>&1; then
    swaymsg reload >/dev/null 2>&1 || true
fi
exit 0
