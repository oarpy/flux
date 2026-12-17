#!/usr/bin/env bash
# scope: system
# flux-core, flux-audio and flux-gamma replace the serpantinum-* daemons. A script install reaches
# its daemons through links in the system and user bin folders, so add links under the new names.
# The serpantinum-* links stay: they lead nowhere in this release, and work again after a rollback.
set -u

tree="$(dirname "$FLUX_DIR")"
# Only a script install keeps its trees in <base>/versions; the installer links everything itself
[ "$(basename "$(dirname "$tree")")" = "versions" ] || exit 0
base="$(dirname "$(dirname "$tree")")"
[ -L "$base/current" ] || exit 0

sys_bin="${FLUX_SYSTEM_PREFIX:-/usr/local}/bin"
user_bin="$HOME/.local/bin"

link() {
    local dir="$1" name="$2" use_sudo="$3" target="$base/current/libexec/$2"
    [ -L "$dir/$name" ] && [ "$(readlink "$dir/$name")" = "$target" ] && return 0
    if [ "$use_sudo" = 1 ]; then
        sudo mkdir -p "$dir" && sudo ln -sfn "$target" "$dir/$name"
    else
        mkdir -p "$dir" && ln -sfn "$target" "$dir/$name"
    fi
}

for name in flux-core flux-audio flux-gamma; do
    link "$sys_bin" "$name" 1 || exit 1
    link "$user_bin" "$name" 0 || exit 1
done
