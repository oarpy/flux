#!/usr/bin/env bash
# An install with the Flux login theme gets the theme files that know the Bento
# style, and a sync that carries the style chosen in settings.json.
set -u

REPO_ROOT="$(dirname "$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")")"
SCRIPT="$REPO_ROOT/src/scripts/update/migrations/0008-sddm-bento.sh"
SANDBOX="$(mktemp -d)"
trap 'rm -rf "$SANDBOX"' EXIT
unset QS_STATE_DIR QS_SETTINGS FLUX_SDDM_DIR FLUX_SDDM_THEME_DIR

failures=0
check() {
    if eval "$2"; then
        echo "ok    $1"
    else
        echo "FAIL  $1"
        failures=$((failures + 1))
    fi
}

# sudo runs the command as is, or fails when the test asks it to.
mkdir -p "$SANDBOX/stubs"
cat > "$SANDBOX/stubs/sudo" <<'EOF'
#!/bin/sh
[ -n "${STUB_SUDO_FAIL:-}" ] && exit 1
exec "$@"
EOF
chmod +x "$SANDBOX/stubs/sudo"
export PATH="$SANDBOX/stubs:$PATH"

PNG_HEX="89504e470d0a1a0a0000000d4948445200000001000000010806000000\
1f15c4890000000d49444154789c6360f8cfc0f01f0005000201e221bc330000000049454e44ae426082"

palette_json() {
    local out='{"colors":{' sep='' name
    for name in on_surface primary surface_container surface_container_high surface_container_highest on_primary error; do
        out+="$sep\"$name\":{\"dark\":{\"color\":\"#112233\"},\"light\":{\"color\":\"#ddeeff\"},\"default\":{\"color\":\"#112233\"}}"
        sep=','
    done
    printf '%s}}' "$out"
}

# setup <name>: a home with a wallpaper snapshot and a palette, an old theme folder.
setup() {
    export HOME="$SANDBOX/home-$1"
    export XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache" XDG_STATE_HOME="$HOME/.local/state"
    export FLUX_SDDM_THEME_DIR="$SANDBOX/theme-$1" FLUX_SDDM_DIR="$SANDBOX/sync-$1/sddm"
    export FLUX_DIR="$REPO_ROOT/src" FLUX_BACKUP_DIR="$SANDBOX/backup-$1"
    mkdir -p "$XDG_CACHE_HOME/flux/wallpaper" "$XDG_STATE_HOME/flux/matugen" "$XDG_CONFIG_HOME/flux" "$FLUX_SDDM_THEME_DIR"
    python3 -c "import sys; open(sys.argv[2], 'wb').write(bytes.fromhex(sys.argv[1]))" "$PNG_HEX" "$XDG_CACHE_HOME/flux/wallpaper/current_wallpaper.png"
    palette_json > "$XDG_STATE_HOME/flux/matugen/palette.json"
    printf '{"theme":{"mode":"light","style":"bento"}}' > "$XDG_CONFIG_HOME/flux/settings.json"
    printf 'old theme\n' > "$FLUX_SDDM_THEME_DIR/Main.qml"
    mkdir -p "$FLUX_SDDM_DIR"
    printf 'old conf\n' > "$FLUX_SDDM_DIR/theme.conf.user"
    ln -s "$FLUX_SDDM_DIR/theme.conf.user" "$FLUX_SDDM_THEME_DIR/theme.conf.user"
}

setup updated
bash "$SCRIPT"
rc=$?
check "migration succeeds" '[ "$rc" -eq 0 ]'
check "theme files refreshed" 'cmp -s "$FLUX_SDDM_THEME_DIR/Main.qml" "$REPO_ROOT/config/sddm/themes/material-you/Main.qml"'
check "the link is kept" '[ "$(readlink "$FLUX_SDDM_THEME_DIR/theme.conf.user")" = "$FLUX_SDDM_DIR/theme.conf.user" ]'
check "the sync carries the Bento style" 'grep -qx "style=\"bento\"" "$FLUX_SDDM_DIR/theme.conf.user"'
check "the sync keeps the settings mode" 'grep -qx "mode=\"light\"" "$FLUX_SDDM_DIR/theme.conf.user"'

setup classic
printf '{"theme":{"mode":"dark"}}' > "$XDG_CONFIG_HOME/flux/settings.json"
bash "$SCRIPT"
check "no style in settings: Classic" 'grep -qx "style=\"classic\"" "$FLUX_SDDM_DIR/theme.conf.user"'

setup again
bash "$SCRIPT" && bash "$SCRIPT"
rc=$?
check "running twice is fine" '[ "$rc" -eq 0 ] && [ -f "$FLUX_SDDM_THEME_DIR/theme.conf.user" ]'

setup nofolder
rm -f "$FLUX_SDDM_THEME_DIR/theme.conf.user"
rm -rf "$FLUX_SDDM_DIR"
bash "$SCRIPT"
rc=$?
check "no shared folder: theme refreshed, nothing synced" '[ "$rc" -eq 0 ] && cmp -s "$FLUX_SDDM_THEME_DIR/Main.qml" "$REPO_ROOT/config/sddm/themes/material-you/Main.qml" && [ ! -e "$FLUX_SDDM_DIR" ]'

setup nosddm
rm -rf "$FLUX_SDDM_THEME_DIR"
bash "$SCRIPT"
rc=$?
check "no login theme: succeeds and leaves the conf" '[ "$rc" -eq 0 ] && [ ! -e "$FLUX_SDDM_THEME_DIR" ] && grep -qx "old conf" "$FLUX_SDDM_DIR/theme.conf.user"'

setup package
mkdir -p "$SANDBOX/pkgtree/src"
touch "$SANDBOX/pkgtree/package-managed"
FLUX_DIR="$SANDBOX/pkgtree/src" bash "$SCRIPT"
rc=$?
check "package install: left to the package" '[ "$rc" -eq 0 ] && grep -qx "old theme" "$FLUX_SDDM_THEME_DIR/Main.qml"'

setup nosudo
STUB_SUDO_FAIL=1 bash "$SCRIPT"
rc=$?
check "sudo refused: the migration fails so it runs again" '[ "$rc" -ne 0 ]'

[ "$failures" -eq 0 ] && echo "migrate_sddm_bento_test: all passed"
exit "$failures"
