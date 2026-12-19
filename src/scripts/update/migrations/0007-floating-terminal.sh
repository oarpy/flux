#!/usr/bin/env bash
# scope: user
# The terminal (kitty) now opens floating in the middle of the screen, at half its width and
# height, on every compositor: Hyprland config/rules.lua, niri config/layout.kdl, sway
# configDir/window-rules (included all along but never shipped), mango config/layout.conf and
# umbriel config/layout.toml. An update does not deploy compositor configs, so give an existing
# install the shipped file where the deployed one is still exactly a file flux shipped, or is
# missing in the case of sway's window-rules. One the user edited, a link, or a file that cannot be
# written is left alone.
set -u

. "$FLUX_DIR/scripts/update/migrate_lib.sh"

shipped="$(dirname "$FLUX_DIR")/compositors"
cfg="${XDG_CONFIG_HOME:-$HOME/.config}"
changed=0

# install_shipped <source> <target>: copy over the target through a temporary file, so a failed
# copy never leaves half a config behind.
install_shipped() {
    local src="$1" target="$2" tmp
    tmp="$(dirname "$target")/.$(basename "$target").flux-migrate"
    cp "$src" "$tmp" || { rm -f "$tmp"; return 1; }
    if [ -f "$target" ]; then
        chmod --reference="$target" "$tmp" 2>/dev/null || true
    fi
    mv -f "$tmp" "$target" || { rm -f "$tmp"; return 1; }
    changed=1
}

# migrate <shipped compositor> <path under ~/.config> <shipped file> <sha256 of earlier shipped files...>
migrate() {
    local comp="$1" target="$cfg/$2" file="$3" sum
    shift 3
    local src="$shipped/$comp/$file"

    [ -f "$target" ] && [ ! -L "$target" ] && [ -w "$target" ] || return 0
    [ -f "$src" ] || return 0
    cmp -s "$src" "$target" && return 0
    sum="$(sha256sum "$target" | cut -d' ' -f1)" || return 0
    case " $* " in *" $sum "*) ;; *) return 0 ;; esac

    backup_file "$target" || return 0
    install_shipped "$src" "$target" || true
}

migrate hyprland hypr/config/rules.lua config/rules.lua \
    593647a13063f4bc1a572a6e26d5e5dd07845fd2ad97979e40e9a0f159371fec
migrate niri niri/config/layout.kdl config/layout.kdl \
    bce67a11fa727ebee577e44ed47fc40687ac69d9de40a02f4ab3c862d854469d
migrate mango mango/config/layout.conf config/layout.conf \
    426f4748250b6195fcad351664f90ff17a0b07af20901b6a248c5ab151e8c193
migrate umbriel umbriel/config/layout.toml config/layout.toml \
    179e8d818d6e3e0cba9499545be3ecfda57c0fd8ce4652c7a4f975ed97ed8694

# sway's main config has always included configDir/window-rules, but no release shipped it.
sway_rules="$cfg/sway/configDir/window-rules"
if [ -d "$cfg/sway/configDir" ] && [ -w "$cfg/sway/configDir" ] \
    && [ ! -e "$sway_rules" ] && [ ! -L "$sway_rules" ] && [ -f "$shipped/sway/configDir/window-rules" ]; then
    install_shipped "$shipped/sway/configDir/window-rules" "$sway_rules" || true
fi

[ "$changed" -eq 1 ] || exit 0
if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] && command -v hyprctl >/dev/null 2>&1; then
    hyprctl reload >/dev/null 2>&1 || true
fi
if [ -n "${SWAYSOCK:-}" ] && command -v swaymsg >/dev/null 2>&1; then
    swaymsg reload >/dev/null 2>&1 || true
fi
exit 0
