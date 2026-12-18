#!/usr/bin/env bash
# scope: user
# New default keybinds: Super+Space opens the launcher (Super+D before) and Super+Shift+P opens it
# on the Packages tab, Super+Shift+N the tasks, Super+Shift+B the default web browser,
# Super+Shift+S an area screenshot and Super+Escape the system panel (Super+B before). Media
# play/pause stays on the media keys only. An update does not deploy compositor configs, so give an
# existing install the shipped keybinds file, but only where the deployed one is still exactly a
# file flux shipped: one the user edited, a link, or a file that cannot be written is left alone.
set -u

. "$FLUX_DIR/scripts/update/migrate_lib.sh"

shipped="$(dirname "$FLUX_DIR")/compositors"
cfg="${XDG_CONFIG_HOME:-$HOME/.config}"
changed=0

# migrate <shipped compositor> <path under ~/.config> <keybinds file> <sha256 of earlier shipped files...>
migrate() {
    local comp="$1" target="$cfg/$2" file="$3" sum tmp
    shift 3
    local src="$shipped/$comp/$file"

    [ -f "$target" ] && [ ! -L "$target" ] && [ -w "$target" ] || return 0
    [ -f "$src" ] || return 0
    cmp -s "$src" "$target" && return 0
    sum="$(sha256sum "$target" | cut -d' ' -f1)" || return 0
    case " $* " in *" $sum "*) ;; *) return 0 ;; esac

    backup_file "$target" || return 0
    tmp="$(dirname "$target")/.$(basename "$target").flux-migrate"
    cp "$src" "$tmp" || { rm -f "$tmp"; return 0; }
    chmod --reference="$target" "$tmp" 2>/dev/null || true
    mv -f "$tmp" "$target" || { rm -f "$tmp"; return 0; }
    changed=1
}

migrate hyprland hypr/config/keybinds.lua config/keybinds.lua \
    e1387bfdb4e03a87f39aa068a52128b053ebbbe4745d27b0bed8711044642b30 \
    151cc82693b7e833069a478675a47a92475d3a71e0956d85b474d55f986b0cee \
    16f292e03d66e45b418ddd699f050e22856b73fbc74fd3af9cc064b6f2a60669 \
    17e48890733ba48a8d626567630c2e1b7010a203beccdc944b69580851e54a25
migrate niri niri/config/keybinds.kdl config/keybinds.kdl \
    52286de91e06127ed294edf413be570ed6a0b6240fb66d8ee443338f8b0b3ed4 \
    d6d30e869669a21fe24409a49efe7c7ffd12f56dfc8ac544fc7f4c35a517dde8 \
    067dfd844e55baf633736f161ad74109d68bfcdc52c18b50aa0148bee7f5f27e \
    1d950b3ad8d45d24d67b05c16d09aa4d19b926cf688b848a7fa0fbb61c47d952
migrate sway sway/configDir/keybinds configDir/keybinds \
    edd5d3c92ae7db19a42154ba496be8dcec920be53abb4a7d0eb5bdd7dca99891 \
    b4da5ecd6f8e7986ea19c1d62e3ae03a39abf46ed419d030f66b494343b7a540 \
    ce6898180955c666853d1ec293258986c54b5082b80d293ac0204f3e8d3211b1 \
    8b2494432846373c18376a5c666808f9b9aba864cc4fa124c471b4d4fc1d863f
migrate mango mango/config/keybinds.conf config/keybinds.conf \
    99999b8a921362f9ed69e0e09b57d3ced0004276c811207bcff281e40852019c \
    62ffb55c740cce3926c6f16eda9529eb368408267ea378b5f825288a39bf6396 \
    e4fcf0ef605a5a8bc1b4bd4dc0291409a93a08aa80e348e2ebe1ede66c3dc377 \
    652927001c1b1d9c923f08fa2f4cc7869fb50e8d551d68a27361c48c2970d0ec
migrate umbriel umbriel/config/keybinds.toml config/keybinds.toml \
    1f22c1945e97ae3bb5aefbeaabf6ec57155eeb45c9abe1312ee3f786137b7f9d \
    ae7b14db91cc5807989f76256ddb62c3670f7526c8e69fb96f870f9d544633b5 \
    9bd7d6e54b29f78537696372f9055fc876cdf33df708f17fec06fb01991858d9 \
    300e5a91c8e860592156edda903d3b31d43ef7220fd7c33af51b68309971d8b5

[ "$changed" -eq 1 ] || exit 0
# Shortcuts of the user's own that replace or clash with a flux key are worked out against the
# shipped file, so write them again against the new one.
if [ -f "$cfg/flux/keybinds.json" ]; then
    python3 -I "$FLUX_DIR/scripts/keybinds/keybinds.py" apply >/dev/null 2>&1 || true
fi
if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] && command -v hyprctl >/dev/null 2>&1; then
    hyprctl reload >/dev/null 2>&1 || true
fi
if [ -n "${SWAYSOCK:-}" ] && command -v swaymsg >/dev/null 2>&1; then
    swaymsg reload >/dev/null 2>&1 || true
fi
exit 0
