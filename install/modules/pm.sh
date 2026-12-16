#!/usr/bin/env bash

# Flux targets Arch Linux and its derivatives only, so pacman (plus an
# optional AUR helper) is the one and only package backend.

PM_MODULES_DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")/pm"

if ! declare -f os_release_get >/dev/null; then
    source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/os_release.sh"
fi

PM_NAME="pacman"
PM_EXTRA_PKGS=()
PM_AUDIO_BUILD_PKGS=()

source "$PM_MODULES_DIR/pacman.sh"
