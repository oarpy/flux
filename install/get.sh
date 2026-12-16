#!/usr/bin/env bash
# Flux installer bootstrap, served at https://flux.oarpy.com/install:
#
#   curl -fsSL https://flux.oarpy.com/install | bash
#
# Fetches install/install.sh, which clones the repository and runs the
# installer. Everything sits in main(), so a download cut short runs nothing.
# FLUX_BRANCH picks another branch, REPO_SLUG a fork.
set -e

main() {
    local slug="${REPO_SLUG:-oarpy/flux}"
    local branch="${FLUX_BRANCH:-trunk}"
    local dir
    dir="$(mktemp -d)"
    trap 'rm -rf "$dir"' EXIT
    curl -fsSL "https://raw.githubusercontent.com/${slug}/${branch}/install/install.sh" -o "$dir/install.sh"
    export REPO_SLUG="$slug" FLUX_BRANCH="$branch"
    # piped into bash, stdin is this script: the installer's prompts read the terminal
    if [ -t 0 ]; then
        bash "$dir/install.sh" "$@"
    elif [ -r /dev/tty ]; then
        bash "$dir/install.sh" "$@" < /dev/tty
    else
        bash "$dir/install.sh" "$@"
    fi
}

main "$@"
