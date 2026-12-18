#!/usr/bin/env bash
# Bash with oh-my-bash and ble.sh (install/modules/bash_shell.sh), in a
# sandbox HOME with no network: a local git repo stands in for oh-my-bash
# and a local tarball for the ble.sh nightly release.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PASS=0
FAIL=0

check() {
    local label="$1"
    shift
    if "$@"; then
        PASS=$((PASS + 1))
    else
        echo "FAIL: $label"
        FAIL=$((FAIL + 1))
    fi
}

contains() { [[ "$2" == *"$1"* ]]; }
count() { grep -cF "$1" "$2"; }

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

# oh-my-bash: a repo with an oh-my-bash.sh that only marks it was loaded
OMB_SRC="$TMP_ROOT/omb-src"
mkdir -p "$OMB_SRC"
printf 'OMB_LOADED=1\n' > "$OMB_SRC/oh-my-bash.sh"
git -C "$OMB_SRC" init -q && git -C "$OMB_SRC" add . \
    && git -C "$OMB_SRC" -c user.name=t -c user.email=t@t commit -qm init

# ble.sh: ble-nightly/ble.sh --install PREFIX copies itself to PREFIX/blesh
mkdir -p "$TMP_ROOT/ble/ble-nightly"
cat > "$TMP_ROOT/ble/ble-nightly/ble.sh" <<'SH'
if [ "${1-}" = --install ]; then
    mkdir -p "$2/blesh" && cp "${BASH_SOURCE[0]}" "$2/blesh/ble.sh"
    exit 0
fi
BLE_LOADED=1
BLE_VERSION=test
bleopt() { BLE_OPTS="$*"; }
ble-face() { :; }
SH
tar -cJf "$TMP_ROOT/ble-nightly.tar.xz" -C "$TMP_ROOT/ble" ble-nightly

setup() {
    SB="$TMP_ROOT/$1"
    mkdir -p "$SB/home"
}

# Runs the snippet (setup_bash_shell by default) in the sandbox.
run() {
    local snippet="${1:-setup_bash_shell}"
    HOME="$SB/home" XDG_DATA_HOME="$SB/home/.local/share" \
        FLUX_OMB_REPO="${OMB_REPO:-$OMB_SRC}" FLUX_BLESH_URL="${BLESH_URL:-file://$TMP_ROOT/ble-nightly.tar.xz}" \
        REPO_ROOT="$REPO_ROOT" bash -c '
        set -uo pipefail
        t_or() { printf "%s" "$2"; }
        FAILED_PKGS=()
        source "$REPO_ROOT/install/modules/bash_shell.sh"
        eval "$1"
        echo "FAILED=${FAILED_PKGS[*]}"
    ' _ "$snippet" 2>&1
}

SKEL=$'#\n# ~/.bashrc\n#\n\n[[ $- != *i* ]] && return\n\nalias ls=\'ls --color=auto\'\nPS1=\'[\\u@\\h \\W]\\$ \'\n'

# A fresh install: both tools land in the home, the block goes at the end
setup fresh
printf '%s' "$SKEL" > "$SB/home/.bashrc"
out="$(run)"
rc="$SB/home/.bashrc"
check "fresh: nothing failed" contains "FAILED=" "$(tail -n1 <<< "$out")"
check "fresh: FAILED is empty" [ "$(tail -n1 <<< "$out")" = "FAILED=" ]
check "fresh: oh-my-bash cloned" [ -f "$SB/home/.oh-my-bash/oh-my-bash.sh" ]
check "fresh: ble.sh installed" [ -f "$SB/home/.local/share/blesh/ble.sh" ]
check "fresh: one block" [ "$(count '# >>> flux bash >>>' "$rc")" = 1 ]
check "fresh: user lines kept" grep -qF "alias ls='ls --color=auto'" "$rc"
check "fresh: block after the user lines" [ "$(grep -n 'alias ls' "$rc" | cut -d: -f1)" -lt "$(grep -n '>>> flux bash' "$rc" | cut -d: -f1)" ]
check "fresh: no oh-my-bash theme" grep -qxF 'OSH_THEME=""' "$rc"

# Run again: nothing changes
before="$(cat "$rc")"
out="$(run)"
check "again: FAILED is empty" [ "$(tail -n1 <<< "$out")" = "FAILED=" ]
check "again: .bashrc untouched" [ "$before" = "$(cat "$rc")" ]

# An interactive shell loads both, and Flux's prompt still loads after them
mkdir -p "$SB/home/.config/bash"
cp "$REPO_ROOT/src/assets/matugen/apps/bash/prompt.sh" "$SB/home/.config/bash/flux-prompt.sh"
printf '# >>> flux theme >>>\n[ -f ~/.config/bash/flux-prompt.sh ] && . ~/.config/bash/flux-prompt.sh\n# <<< flux theme <<<\n' >> "$rc"
loaded="$(HOME="$SB/home" XDG_DATA_HOME="$SB/home/.local/share" bash --rcfile "$rc" -i -c \
    'echo "omb=${OMB_LOADED-} ble=${BLE_LOADED-} opts=${BLE_OPTS-} prompt=$(type -t __flux_prompt)"' 2>/dev/null)"
check "shell: oh-my-bash, ble.sh and the Flux prompt load ($loaded)" \
    [ "$loaded" = "omb=1 ble=1 opts=complete_auto_history=1 complete_auto_delay=50 prompt=function" ]

# ble.sh that declines to load (no BLE_VERSION): its settings are skipped quietly
sed -i 's/^BLE_VERSION=test$//' "$SB/home/.local/share/blesh/ble.sh"
errs="$(HOME="$SB/home" XDG_DATA_HOME="$SB/home/.local/share" bash --rcfile "$rc" -i -c 'echo "opts=${BLE_OPTS-}"' 2>&1 >/dev/null | grep -v 'job control\|process group')"
check "shell: no errors without ble.sh loaded ($errs)" [ -z "$errs" ]

# An oh-my-bash theme takes the prompt back from Flux
sed -i 's/^OSH_THEME=""$/OSH_THEME="font"/' "$rc"
loaded="$(HOME="$SB/home" XDG_DATA_HOME="$SB/home/.local/share" bash --rcfile "$rc" -i -c \
    'echo "prompt=$(type -t __flux_prompt)"' 2>/dev/null)"
check "shell: an oh-my-bash theme keeps Flux's prompt out ($loaded)" [ "$loaded" = "prompt=" ]

# Flux's theme block is already there: the block goes right before it
setup theme
printf '%s\n# >>> flux theme >>>\n[ -f x ] && . x\n# <<< flux theme <<<\nalias after=1\n' "$SKEL" > "$SB/home/.bashrc"
run > /dev/null
rc="$SB/home/.bashrc"
check "theme: block before Flux's theme block" [ "$(grep -n '<<< flux bash' "$rc" | cut -d: -f1)" -lt "$(grep -n '>>> flux theme' "$rc" | cut -d: -f1)" ]
check "theme: theme block kept once" [ "$(count '>>> flux theme >>>' "$rc")" = 1 ]
check "theme: lines after it kept" grep -qxF 'alias after=1' "$rc"

# A .bashrc that loads oh-my-bash by itself is left alone
setup own
printf '%s\nsource ~/.oh-my-bash/oh-my-bash.sh\n' "$SKEL" > "$SB/home/.bashrc"
before="$(cat "$SB/home/.bashrc")"
out="$(run)"
check "own: .bashrc untouched" [ "$before" = "$(cat "$SB/home/.bashrc")" ]
check "own: said so" contains "left as it is" "$out"
check "own: not a failure" [ "$(tail -n1 <<< "$out")" = "FAILED=" ]

# No .bashrc at all: one is made, guarded for non-interactive shells
setup none
run > /dev/null
rc="$SB/home/.bashrc"
check "none: .bashrc made" [ -f "$rc" ]
check "none: non-interactive guard first" grep -qxF '[[ $- != *i* ]] && return' "$rc"
check "none: has the block" grep -qF '# >>> flux bash >>>' "$rc"

# A symlinked .bashrc stays a symlink
setup link
printf '%s' "$SKEL" > "$SB/dotfile"
ln -s "$SB/dotfile" "$SB/home/.bashrc"
run > /dev/null
check "link: still a symlink" [ -L "$SB/home/.bashrc" ]
check "link: target has the block" grep -qF '# >>> flux bash >>>' "$SB/dotfile"

# Downloads fail: listed in the summary, the block is still written
setup offline
printf '%s' "$SKEL" > "$SB/home/.bashrc"
out="$(OMB_REPO="$TMP_ROOT/missing" BLESH_URL="file://$TMP_ROOT/missing.tar.xz" run)"
check "offline: both failures listed" [ "$(tail -n1 <<< "$out")" = "FAILED=bash:oh-my-bash bash:ble.sh" ]
check "offline: no half-cloned folder" [ ! -e "$SB/home/.oh-my-bash" ]
check "offline: block written" grep -qF '# >>> flux bash >>>' "$SB/home/.bashrc"
before="$(cat "$SB/home/.bashrc")"
out="$(run)"
check "offline then online: installed" [ "$(tail -n1 <<< "$out")" = "FAILED=" ]
check "offline then online: .bashrc untouched" [ "$before" = "$(cat "$SB/home/.bashrc")" ]

# A ~/.oh-my-bash that is something else is not replaced
setup foreign
printf '%s' "$SKEL" > "$SB/home/.bashrc"
mkdir -p "$SB/home/.oh-my-bash" && echo mine > "$SB/home/.oh-my-bash/notes"
out="$(run)"
check "foreign: failure listed" contains "bash:oh-my-bash" "$(tail -n1 <<< "$out")"
check "foreign: folder kept" [ "$(cat "$SB/home/.oh-my-bash/notes")" = mine ]

# Uninstall: the block goes, the rest of .bashrc and both folders stay
setup uninstall
printf '%s' "$SKEL" > "$SB/home/.bashrc"
run > /dev/null
printf 'alias after=1\n' >> "$SB/home/.bashrc"
run bashrc_remove_flux_block > /dev/null
rc="$SB/home/.bashrc"
check "uninstall: block gone" bash -c "! grep -qF 'flux bash' '$rc'"
check "uninstall: user lines kept" grep -qxF 'alias after=1' "$rc"
check "uninstall: back to the original plus the user's line" [ "$(cat "$rc")" = "$(printf '%s\nalias after=1' "$SKEL")" ]
check "uninstall: oh-my-bash kept" [ -f "$SB/home/.oh-my-bash/oh-my-bash.sh" ]

echo "bash_shell_test: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
