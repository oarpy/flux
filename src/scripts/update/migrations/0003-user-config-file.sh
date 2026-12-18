#!/usr/bin/env bash
# scope: user
# Each compositor config now has a file of the user's own (Hyprland config/user.lua, niri
# config/user.kdl, sway configDir/user, mango config/user.conf, umbriel config/user.toml) that
# its main config loads last. An update does not deploy compositor configs, so give an existing
# install the shipped empty file and the line that loads it. A user file that is already there is
# kept, and a main config that is a link, not writable, or not in the shipped shape is left alone.
set -u

. "$FLUX_DIR/scripts/update/migrate_lib.sh"

shipped="$(dirname "$FLUX_DIR")/compositors"
cfg="${XDG_CONFIG_HOME:-$HOME/.config}"

# Write the new main config next to the old one, then swap it in.
replace_main() {
    local main="$1" new="$2" tmp
    tmp="$(dirname "$main")/.$(basename "$main").flux-migrate"
    printf '%s' "$new" > "$tmp" || { rm -f "$tmp"; return 1; }
    chmod --reference="$main" "$tmp" 2>/dev/null || true
    mv -f "$tmp" "$main" || { rm -f "$tmp"; return 1; }
}

# migrate <shipped compositor> <deployed folder> <main file> <user file> <include line>
migrate() {
    local comp="$1" dir="$cfg/$2" main="$cfg/$2/$3" user="$4" line="$5"
    local src="$shipped/$comp/$user" text new

    [ -f "$main" ] && [ ! -L "$main" ] && [ -w "$main" ] || return 0
    [ -f "$src" ] || return 0
    [ -d "$(dirname "$dir/$user")" ] || return 0
    text="$(cat "$main")" || return 0

    if [ "$comp" = umbriel ]; then
        grep -qxF '  "config/user.toml",' "$main" && new="" || {
            # The include list is TOML: add the file after the shipped user-keybinds entry.
            grep -qxF '  "config/user-keybinds.toml",' "$main" || return 0
            new="$(printf '%s\n' "$text" | sed 's#^  "config/user-keybinds.toml",$#&\n  "config/user.toml",#')"
        }
    else
        grep -qxF -- "$line" "$main" && new="" || new="$text"$'\n'"$line"
    fi

    if [ -n "$new" ]; then
        backup_file "$main" || return 0
    fi
    if [ ! -e "$dir/$user" ] && [ ! -L "$dir/$user" ]; then
        cp "$src" "$dir/$user" || return 0
    fi
    [ -n "$new" ] || return 0
    replace_main "$main" "$new"$'\n' || true
}

migrate hyprland hypr hyprland.lua config/user.lua 'require("config/user")'
migrate niri niri config.kdl config/user.kdl 'include "config/user.kdl"'
migrate sway sway config configDir/user 'include configDir/user'
migrate mango mango config.conf config/user.conf 'source=./config/user.conf'
migrate umbriel umbriel config.toml config/user.toml '"config/user.toml",'
exit 0
