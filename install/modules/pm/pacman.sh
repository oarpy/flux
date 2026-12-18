#!/usr/bin/env bash

PM_BOOTSTRAP_TOOLS=(python jq curl git lspci)
PM_EXTRA_PKGS=(unzip fontconfig base-devel)
PM_AUDIO_BUILD_PKGS=(base-devel pkgconf pipewire)

declare -A PM_PKG_MAP=(
    [lspci]="pciutils"
)

PM_PACMAN_NEEDS_SYNC=true
PM_YAY_PRECLONE_DIR=""
PM_YAY_PRECLONE_PID=""

pm_resolve_name() {
    echo "${PM_PKG_MAP[$1]:-$1}"
}

pm_prepare_repos() {
    if [ -f /etc/pacman.conf ]; then
        if grep -q "^#\[multilib\]" /etc/pacman.conf; then
            sudo sed -i '/^#\[multilib\]/{s/^#//;n;s/^#//}' /etc/pacman.conf
            sudo pacman -Sy --noconfirm >/dev/null 2>&1 || true
            PM_PACMAN_NEEDS_SYNC=false
        fi
    fi
}

pm_sync_repos() {
    if [ "$PM_PACMAN_NEEDS_SYNC" = true ]; then
        sudo pacman -Sy --noconfirm >/dev/null 2>&1 || true
        PM_PACMAN_NEEDS_SYNC=false
    fi
}

pm_bootstrap_install() {
    local pkgs=() seen=" " tool resolved
    for tool in "$@"; do
        resolved="$(pm_resolve_name "$tool")"
        if [[ "$seen" != *" $resolved "* ]]; then
            pkgs+=("$resolved")
            seen+="$resolved "
        fi
    done
    [ ${#pkgs[@]} -gt 0 ] || return 0
    sudo pacman -Sy --noconfirm --needed "${pkgs[@]}"
    PM_PACMAN_NEEDS_SYNC=false
}

pm_start_helper_preclone() {
    if ! command -v yay &>/dev/null && ! command -v paru &>/dev/null && command -v git &>/dev/null; then
        local cache_build="${XDG_CACHE_HOME:-"$HOME/.cache"}/flux-yay-bin"
        rm -rf "$cache_build"
        mkdir -p "$cache_build"
        PM_YAY_PRECLONE_DIR="$cache_build"
        git clone --depth 1 -q https://aur.archlinux.org/yay-bin.git "$cache_build" >/dev/null 2>&1 &
        PM_YAY_PRECLONE_PID=$!
    fi
}

pm_bootstrap_helper() {
    if ! command -v yay &>/dev/null && ! command -v paru &>/dev/null; then
        local cache_build="${XDG_CACHE_HOME:-"$HOME/.cache"}/flux-yay-bin"
        local precloned=false
        if [ -n "$PM_YAY_PRECLONE_PID" ]; then
            if wait "$PM_YAY_PRECLONE_PID" 2>/dev/null && [ -f "$PM_YAY_PRECLONE_DIR/PKGBUILD" ]; then
                cache_build="$PM_YAY_PRECLONE_DIR"
                precloned=true
            fi
            PM_YAY_PRECLONE_PID=""
            PM_YAY_PRECLONE_DIR=""
        fi
        if [ "$precloned" != true ]; then
            rm -rf "$cache_build"
            mkdir -p "$cache_build"
            git clone --depth 1 https://aur.archlinux.org/yay-bin.git "$cache_build"
        fi
        pacman -Q base-devel &>/dev/null || sudo pacman -S --noconfirm --needed base-devel
        (cd "$cache_build" && makepkg -si --noconfirm)
        rm -rf "$cache_build"
    elif [ -n "$PM_YAY_PRECLONE_PID" ]; then
        kill "$PM_YAY_PRECLONE_PID" 2>/dev/null || true
        wait "$PM_YAY_PRECLONE_PID" 2>/dev/null || true
        [ -n "$PM_YAY_PRECLONE_DIR" ] && rm -rf "$PM_YAY_PRECLONE_DIR"
        PM_YAY_PRECLONE_PID=""
        PM_YAY_PRECLONE_DIR=""
    fi
}

# --- Running kernel ---------------------------------------------------------
# A full upgrade can replace the running kernel, and pacman then deletes its
# modules. Until a reboot the kernel cannot load any module it has not loaded
# yet: uhid among them, which BlueZ needs for Bluetooth LE keyboards and mice.
# They pair and show as connected, but nothing they send arrives. So the
# installer notes which package owns the running kernel before upgrading and,
# when the upgrade took its modules, puts them back from the package cache.

pm_modules_dir() {
    printf '%s' "${FLUX_MODULES_DIR:-/usr/lib/modules}"
}

# Prints "release package version" for the running kernel.
pm_running_kernel() {
    local release dir owner ver
    release="$(uname -r 2>/dev/null)"
    dir="$(pm_modules_dir)/$release"
    [ -n "$release" ] && [ -d "$dir" ] || return 1
    owner="$(pacman -Qqo "$dir" 2>/dev/null | head -n 1)"
    [ -n "$owner" ] || return 1
    ver="$(pacman -Q "$owner" 2>/dev/null | awk '{print $2}')"
    [ -n "$ver" ] || return 1
    printf '%s %s %s\n' "$release" "$owner" "$ver"
}

pm_cache_dirs() {
    if [ -n "${FLUX_PACMAN_CACHE_DIRS:-}" ]; then
        printf '%s\n' $FLUX_PACMAN_CACHE_DIRS
    else
        pacman-conf CacheDir 2>/dev/null || printf '/var/cache/pacman/pkg/\n'
    fi
}

pm_cached_package() {
    local name="$1" ver="$2" dir file
    while IFS= read -r dir; do
        [ -n "$dir" ] || continue
        for file in "${dir%/}/$name-$ver"-*.pkg.tar.*; do
            [[ "$file" == *.sig ]] && continue
            [ -f "$file" ] && { printf '%s' "$file"; return 0; }
        done
    done < <(pm_cache_dirs)
    return 1
}

# Takes what pm_running_kernel printed before the upgrade.
pm_restore_running_kernel_modules() {
    local release name ver modules pkg
    read -r release name ver <<< "${1:-}"
    [ -n "$ver" ] || return 0
    modules="$(pm_modules_dir)"
    [ -d "$modules/$release" ] && return 0
    if ! pkg="$(pm_cached_package "$name" "$ver")"; then
        return 0
    fi
    sudo bsdtar -xf "$pkg" -C "$modules" --strip-components 3 "usr/lib/modules/$release" 2>/dev/null || true
    [ -d "$modules/$release" ] || return 0
    # Marks the folder as the installer's, for the cleanup after the reboot.
    sudo touch "$modules/$release/.flux-restored" 2>/dev/null || true
    sudo depmod "$release" 2>/dev/null || true
    sudo modprobe uhid 2>/dev/null || true
    KERNEL_MODULES_RESTORED=true
    echo -e "\e[36m[ INFO ]\e[0m $(t_or "installer.deps.kernel_modules_restored" "The upgrade replaced the running kernel. Its modules were restored, so Bluetooth keyboards and mice work until the next reboot.")"
}

pm_full_upgrade() {
    local kernel=""
    # In a chroot (flux-iso) the running kernel is the live system's: nothing to keep.
    [ "${FLUX_CHROOT:-0}" = 1 ] || kernel="$(pm_running_kernel || true)"
    echo -e "\n\e[36m[ INFO ]\e[0m $(t "installer.deps.syncing")"
    sudo pacman -Syu --noconfirm
    PM_PACMAN_NEEDS_SYNC=false
    pm_restore_running_kernel_modules "$kernel"
}

pm_missing_pkgs() {
    local resolved=() pkg
    for pkg in "$@"; do
        resolved+=("$(pm_resolve_name "$pkg")")
    done
    pacman -T "${resolved[@]}" 2>/dev/null || true
}

pm_is_installed() {
    pacman -Q "$(pm_resolve_name "$1")" &>/dev/null
}

pm_install_batch() {
    PM_BATCH_LEFT=("$@")
    [ $# -gt 0 ] || return 0

    local resolved_list=() pkg resolved
    for pkg in "$@"; do
        resolved_list+=("$(pm_resolve_name "$pkg")")
    done

    local -A repo_pkgs=()
    local line
    while IFS= read -r line; do
        [ -n "$line" ] && repo_pkgs["$line"]=1
    done < <(pacman -Slq 2>/dev/null | grep -Fxf <(printf '%s\n' "${resolved_list[@]}") || true)

    local batch=() rest=()
    for pkg in "$@"; do
        resolved="$(pm_resolve_name "$pkg")"
        if [ -n "${repo_pkgs[$resolved]:-}" ]; then
            batch+=("$resolved")
        else
            rest+=("$pkg")
        fi
    done

    [ ${#batch[@]} -gt 0 ] || return 0
    [ "${SELF_UPDATE_MODE:-false}" = true ] || pm_start_helper_preclone
    if sudo pacman -S --noconfirm --needed "${batch[@]}"; then
        local ok_tpl
        ok_tpl="$(t "installer.deps.install_ok" "pkg=__FLUX_PKG__")"
        for pkg in "${batch[@]}"; do
            echo -e "\n\e[32m[ OK ] ${ok_tpl//__FLUX_PKG__/$pkg}\e[0m"
        done
        PM_BATCH_LEFT=("${rest[@]}")
    fi
}

pm_install_pkg() {
    local pkg="$1"
    local safe_jobs="$2"

    if pacman -Si "$pkg" &>/dev/null; then
        sudo pacman -S --noconfirm --needed "$pkg"
    elif command -v yay &>/dev/null; then
        env CARGO_BUILD_JOBS="$safe_jobs" MAKEFLAGS="-j$safe_jobs" yay -S --noconfirm --needed "$pkg"
    elif command -v paru &>/dev/null; then
        env CARGO_BUILD_JOBS="$safe_jobs" MAKEFLAGS="-j$safe_jobs" paru -S --noconfirm --needed "$pkg"
    else
        sudo pacman -S --noconfirm --needed "$pkg"
    fi
}

pm_upgrade_quickshell() {
    local kernel ok=false
    kernel="$(pm_running_kernel || true)"
    sudo pacman -Syu --noconfirm --needed --ask=4 quickshell && ok=true
    pm_restore_running_kernel_modules "$kernel"
    if [ "$ok" = true ] && quickshell_is_current; then
        return 0
    fi

    local helper
    for helper in yay paru; do
        command -v "$helper" &>/dev/null || continue
        "$helper" -S --noconfirm --needed --ask=4 quickshell-git && quickshell_is_current && return 0
        break
    done
    return 0
}

pm_remove_pkg() {
    sudo pacman -Rns --noconfirm "$1" >/dev/null 2>&1 || true
}

pm_remove_conflicting_pkg() {
    local pkg="$1"
    if pm_is_installed "$pkg"; then
        yay -R --noconfirm "$pkg" 2>/dev/null || sudo pacman -Rdd --noconfirm "$pkg" 2>/dev/null || true
    fi
}
