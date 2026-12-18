#!/usr/bin/env bash
# fluxsh browser [url...]: open the system's default web browser, the one
# `xdg-settings get default-web-browser` names (Zen, Firefox, ...), with any
# URLs given. Keybindings use it so they follow the user's choice instead of
# naming one browser.

_browser_id="$(xdg-settings get default-web-browser 2>/dev/null)"
if [[ "$_browser_id" == *.desktop ]]; then
    IFS=: read -ra _browser_dirs <<< "${XDG_DATA_HOME:-$HOME/.local/share}:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
    for _dir in "${_browser_dirs[@]}"; do
        if [[ -f "$_dir/applications/$_browser_id" ]]; then
            exec gio launch "$_dir/applications/$_browser_id" "$@"
        fi
    done
fi

if [[ $# -gt 0 ]]; then
    exec xdg-open "$1"
fi
for _fallback in zen-browser zen firefox chromium; do
    command -v "$_fallback" >/dev/null 2>&1 && exec "$_fallback"
done
echo "fluxsh browser: no default web browser found" >&2
exit 1
