#!/usr/bin/env bash

set -u

REPO_ROOT="$(dirname "$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")")"
SCRIPT="$REPO_ROOT/src/scripts/update/migrations/0002-sway-config-dir.sh"
SANDBOX="$(mktemp -d)"
STUBS="$SANDBOX/stubs"
REAL_PATH="$PATH"
trap 'rm -rf "$SANDBOX"' EXIT

failures=0
check() {
    if eval "$2"; then
        echo "ok    $1"
    else
        echo "FAIL  $1"
        failures=$((failures + 1))
    fi
}

mkdir -p "$STUBS"
# A sway that accepts every config, unless the test says otherwise.
cat > "$STUBS/sway" <<'EOF'
#!/bin/sh
[ -n "${STUB_SWAY_REJECT:-}" ] && exit 1
exit 0
EOF
chmod +x "$STUBS/sway"
export PATH="$STUBS:$REAL_PATH"
unset SWAYSOCK

OLD_CONFIG='include config/variables
include config/input
include config/output
include config/layout
include config/autostart
include config/window-rules
include config/keybinds
include configDir/user-keybinds'

reset_home() {
    export HOME="$SANDBOX/home-$1"
    export XDG_CONFIG_HOME="$HOME/.config"
    export FLUX_BACKUP_DIR="$SANDBOX/backup-$1"
    SWAY_DIR="$XDG_CONFIG_HOME/sway"
    CONFIG="$SWAY_DIR/config"
    mkdir -p "$SWAY_DIR"
    cp -r "$REPO_ROOT/compositors/sway/configDir" "$SWAY_DIR/"
    printf '%s\n' "$OLD_CONFIG" > "$CONFIG"
}

echo "== an installed config with the old includes"
reset_home old
printf 'bar {\n    position top\n}\ninclude config/mine extra\n' >> "$CONFIG"
bash "$SCRIPT"; rc=$?
check "the migration succeeds" "[ $rc -eq 0 ]"
check "no include points at config/ any more" "! grep -qE '^include config/[A-Za-z0-9_.-]+$' '$CONFIG'"
check "the keybinds include points at configDir/" "grep -qx 'include configDir/keybinds' '$CONFIG'"
check "every shipped include is rewritten" "[ \"\$(grep -c '^include configDir/' '$CONFIG')\" -eq 8 ]"
check "other lines are kept" "grep -qx '    position top' '$CONFIG' && grep -qx 'include config/mine extra' '$CONFIG'"
check "a backup of the old file is kept" "grep -qx 'include config/keybinds' '$FLUX_BACKUP_DIR/sway-config'"
check "no temp file is left" "[ ! -e '$SWAY_DIR/.config.flux-migrate' ]"

echo "== running it again changes nothing"
before="$(cat "$CONFIG")"
bash "$SCRIPT"
check "the config is unchanged" "[ \"\$(cat '$CONFIG')\" = \"\$before\" ]"

echo "== the shipped config needs no migration"
reset_home shipped
cp "$REPO_ROOT/compositors/sway/config" "$CONFIG"
bash "$SCRIPT"
check "the shipped config has no config/ include" "! grep -q '^include config/' '$CONFIG'"
check "it is left as shipped" "cmp -s '$CONFIG' '$REPO_ROOT/compositors/sway/config'"

echo "== sway rejects the migrated config"
reset_home rejected
STUB_SWAY_REJECT=1 bash "$SCRIPT"; rc=$?
check "the migration still succeeds" "[ $rc -eq 0 ]"
check "the old config is kept" "[ \"\$(cat '$CONFIG')\" = \"\$OLD_CONFIG\" ]"
check "no temp file is left" "[ ! -e '$SWAY_DIR/.config.flux-migrate' ]"

echo "== a different layout without configDir/"
reset_home nodir
rm -rf "$SWAY_DIR/configDir"
bash "$SCRIPT"
check "the config is left alone" "[ \"\$(cat '$CONFIG')\" = \"\$OLD_CONFIG\" ]"

echo "== a symlinked config (dotfiles)"
reset_home link
mv "$CONFIG" "$SANDBOX/dotfiles-config"
ln -s "$SANDBOX/dotfiles-config" "$CONFIG"
bash "$SCRIPT"
check "the linked file is left alone" "[ \"\$(cat '$SANDBOX/dotfiles-config')\" = \"\$OLD_CONFIG\" ]"

echo "== no sway config at all"
export HOME="$SANDBOX/home-none" XDG_CONFIG_HOME="$SANDBOX/home-none/.config"
bash "$SCRIPT"; rc=$?
check "the migration succeeds without a config" "[ $rc -eq 0 ]"
check "nothing is created" "[ ! -e '$XDG_CONFIG_HOME/sway' ]"

echo
if [ "$failures" -eq 0 ]; then
    echo "All checks passed."
else
    echo "$failures check(s) failed."
    exit 1
fi
