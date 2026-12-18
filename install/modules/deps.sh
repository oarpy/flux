#!/usr/bin/env bash

if ! declare -f os_release_get >/dev/null; then
    source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/os_release.sh"
fi

REQUIRED_PKGS=(
    "kitty" "zbar" "tesseract" "tesseract-data-eng"
    "wl-clipboard" "qt6-multimedia"
    "jq" "ddcutil" "curl" "git"
    "bluez" "bluez-utils" "networkmanager" "matugen"
    "pipewire" "wireplumber" "pipewire-pulse" "pipewire-alsa" "libpulse" "python"
    "imagemagick" "file"
    "ffmpeg" "fastfetch" "quickshell"
    "grim" "playerctl" "satty" "xdg-desktop-portal-gtk" "power-profiles-daemon" "qt6-wayland"
    "qt6ct" "adwaita-icon-theme" "gpu-screen-recorder" "wf-recorder" "adw-gtk-theme"
    "noto-fonts-emoji"
)

FAILED_PKGS=()

suppress_tty_sleep() {
    setterm -blank 0 -powerdown 0 2>/dev/null || true
    printf '\033[9;0]' 2>/dev/null || true
}

check_supported_os() {
    if [ "$EUID" -eq 0 ]; then
        echo "$(t_or "installer.os.error_root" "Error: Do not run this script directly with root/sudo. Run as normal user.")" >&2
        exit 1
    fi

    local os_release
    os_release="$(os_release_path)"
    if [ ! -f "$os_release" ]; then
        echo "$(t_or "installer.os.error_not_found" "Cannot detect OS. /etc/os-release not found.")" >&2
        exit 1
    fi

    if os_release_is_arch "$os_release"; then
        return 0
    fi

    local detected_os
    detected_os="$(os_release_get ID "$os_release")"
    echo "$(t_or "installer.os.error_unsupported_arch" \
        "Unsupported OS ({os}). Flux supports only Arch Linux and Arch-based distributions such as CachyOS, EndeavourOS, Manjaro and Garuda." \
        "os=${detected_os:-unknown}")" >&2
    exit 1
}

bootstrap_installer_deps() {
    suppress_tty_sleep
    pm_prepare_repos

    local missing=()
    for tool in "${PM_BOOTSTRAP_TOOLS[@]}"; do
        if ! command -v "$tool" &>/dev/null; then
            missing+=("$tool")
        fi
    done

    if [ ${#missing[@]} -gt 0 ]; then
        pm_bootstrap_install "${missing[@]}"
    fi
}

install_fonts() {
    local target_fonts_dir="$HOME/.local/share/fonts/IosevkaNerdFont"
    local installed_new=false
    if [ ! -d "$target_fonts_dir" ] || [ -z "$(ls -A "$target_fonts_dir" 2>/dev/null | grep -i "\.ttf")" ]; then
        local font_cache="${XDG_CACHE_HOME:-"$HOME/.cache"}/flux-fonts"
        mkdir -p "$target_fonts_dir"
        echo -e "\n\e[36m[ INFO ]\e[0m Downloading Iosevka Nerd Font..."
        local prefetched=false
        if declare -f prefetch_wait >/dev/null && prefetch_wait fast fonts; then
            local pdir
            pdir="$(prefetch_dir)"
            if compgen -G "$pdir/fonts.ready/*.ttf" >/dev/null 2>&1; then
                echo -e "\e[36m[ INFO ]\e[0m Unpacking fonts..."
                mv -f "$pdir/fonts.ready"/*.ttf "$target_fonts_dir/" 2>/dev/null || true
                rm -rf "$pdir/fonts.ready"
                prefetched=true
                installed_new=true
            fi
        fi
        if [ "$prefetched" != true ]; then
            mkdir -p "$font_cache"
            if declare -f download_iosevka_fonts >/dev/null && download_iosevka_fonts "$font_cache"; then
                echo -e "\e[36m[ INFO ]\e[0m Unpacking fonts..."
                mv -f "$font_cache"/*.ttf "$target_fonts_dir/" 2>/dev/null || true
                installed_new=true
            elif ! declare -f download_iosevka_fonts >/dev/null && curl -# -L --connect-timeout 15 --retry 3 "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/Iosevka.zip" -o "$font_cache/Iosevka.zip"; then
                if [ -f "$font_cache/Iosevka.zip" ]; then
                    echo -e "\e[36m[ INFO ]\e[0m Unpacking fonts..."
                    unzip -qo "$font_cache/Iosevka.zip" '*.ttf' -x '*Mono*.ttf' -d "$target_fonts_dir/" 2>/dev/null || true
                    installed_new=true
                fi
            else
                echo -e "\e[33m[ WARN ]\e[0m Failed to download fonts, skipping..."
            fi
            rm -rf "$font_cache"
        fi
        if [ "$installed_new" = true ]; then
            sudo mkdir -p /usr/share/fonts/IosevkaNerdFont
            sudo cp -r "$target_fonts_dir/"* /usr/share/fonts/IosevkaNerdFont/ 2>/dev/null || true
        fi
    fi

    find "$HOME/.local/share/fonts" -type f -exec chmod 644 {} + 2>/dev/null || true
    find "$HOME/.local/share/fonts" -type d -exec chmod 755 {} + 2>/dev/null || true

    if command -v fc-cache &>/dev/null; then
        fc-cache "$HOME/.local/share/fonts" >/dev/null 2>&1 || true
    fi
}

configure_qt_icon_theme() {
    local icon_theme="Adwaita"
    local config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
    local qtct

    for qtct in qt6ct; do
        local conf="$config_home/$qtct/$qtct.conf"
        [ -d "$config_home/$qtct" ] || mkdir -p "$config_home/$qtct" 2>/dev/null || continue
        if [ ! -f "$conf" ]; then
            printf '[Appearance]\nicon_theme=%s\n' "$icon_theme" > "$conf"
        elif grep -q '^icon_theme=.\+' "$conf"; then
            continue
        elif grep -q '^icon_theme=' "$conf"; then
            sed -i "s|^icon_theme=.*|icon_theme=$icon_theme|" "$conf"
        elif grep -q '^\[Appearance\]' "$conf"; then
            sed -i "/^\[Appearance\]/a icon_theme=$icon_theme" "$conf"
        else
            printf '\n[Appearance]\nicon_theme=%s\n' "$icon_theme" >> "$conf"
        fi
    done

    local env_dir="$config_home/environment.d"
    local env_file="$env_dir/flux-qt.conf"
    if [ -z "${QT_QPA_PLATFORMTHEME:-}" ] && ! grep -rqs '^QT_QPA_PLATFORMTHEME=' "$env_dir" 2>/dev/null; then
        mkdir -p "$env_dir"
        printf 'QT_QPA_PLATFORMTHEME=qt6ct\n' > "$env_file"
    fi
}

compositor_package_name() {
    case "$1" in
        mango) echo "mangowm" ;;
        *) echo "$1" ;;
    esac
}

find_sddm_binary() {
    local name="$1" dir
    local IFS=:
    for dir in ${SDDM_SEARCH_PATH:-/usr/local/bin:/usr/bin:/bin}; do
        if [ -x "$dir/$name" ]; then
            echo "$dir/$name"
            return 0
        fi
    done
    return 1
}

sddm_has_xorg() {
    find_sddm_binary Xorg >/dev/null || find_sddm_binary X >/dev/null
}

sddm_packages() {
    printf '%s\n' sddm qt6-declarative qt6-svg
    if [ "$SDDM_WAYLAND" = true ] \
        && ! find_sddm_binary kwin_wayland >/dev/null \
        && ! find_sddm_binary weston >/dev/null; then
        echo weston
    fi
}

MIN_QUICKSHELL_VERSION="0.3.0"

quickshell_version() {
    quickshell --version 2>/dev/null | sed -n 's/^[Qq]uickshell \([0-9][0-9.]*\).*/\1/p' | head -n 1
}

quickshell_is_current() {
    local version
    version="$(quickshell_version)"
    [ -n "$version" ] && [ "$(printf '%s\n%s\n' "$MIN_QUICKSHELL_VERSION" "$version" | sort -V | head -n 1)" = "$MIN_QUICKSHELL_VERSION" ]
}

ensure_quickshell_version() {
    command -v quickshell >/dev/null 2>&1 || return 0
    quickshell_is_current && return 0

    echo -e "\n\e[33m  $(t "installer.deps.quickshell_outdated" "version=$(quickshell_version)" "minimum=$MIN_QUICKSHELL_VERSION")\e[0m"
    pm_upgrade_quickshell || true
    hash -r

    if ! quickshell_is_current; then
        echo -e "\n\e[31m  $(t "installer.deps.quickshell_still_old" "minimum=$MIN_QUICKSHELL_VERSION")\e[0m"
    fi
}

# Optional apps the user picked in the installer (install/optional-packages.json).
OPTIONAL_PKGS=()

optional_catalog_file() {
    printf '%s/install/optional-packages.json' "${PROJECT_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
}

# One "name<TAB>check<TAB>npm" line per optional app: the package to install,
# the name whose presence means it is already installed (its "provides", or
# the name itself), and the npm package for an app installed with npm instead
# of pacman (empty otherwise). A missing or broken catalog offers nothing.
optional_catalog_entries() {
    local catalog
    catalog="$(optional_catalog_file)"
    [ -f "$catalog" ] || return 0
    python3 -I - "$catalog" <<'PY' 2>/dev/null || true
import json, sys
try:
    with open(sys.argv[1], encoding="utf-8") as fh:
        data = json.load(fh)
except (OSError, ValueError):
    sys.exit(0)
for cat in data.get("categories", []) if isinstance(data, dict) else []:
    for pkg in cat.get("packages", []):
        if isinstance(pkg, dict) and pkg.get("name"):
            npm = pkg.get("npm") if isinstance(pkg.get("npm"), str) else ""
            print(f"{pkg['name']}\t{pkg.get('provides') or pkg['name']}\t{npm}")
PY
}

# The app theme (src/assets/matugen/apps/<id>) of each picked optional app
# that names one in the catalog with "theme".
optional_theme_ids() {
    [ ${#OPTIONAL_PKGS[@]} -gt 0 ] || return 0
    local catalog
    catalog="$(optional_catalog_file)"
    [ -f "$catalog" ] || return 0
    python3 -I - "$catalog" "${OPTIONAL_PKGS[@]}" <<'PY' 2>/dev/null || true
import json, sys
try:
    with open(sys.argv[1], encoding="utf-8") as fh:
        data = json.load(fh)
except (OSError, ValueError):
    sys.exit(0)
picked = set(sys.argv[2:])
for cat in data.get("categories", []) if isinstance(data, dict) else []:
    for pkg in cat.get("packages", []):
        if isinstance(pkg, dict) and pkg.get("name") in picked and isinstance(pkg.get("theme"), str):
            print(pkg["theme"])
PY
}

# One "name<TAB>value" line per picked catalog entry (in the order given) that
# sets <field>; a list field gives one line per item.
optional_catalog_field() {
    local field="$1"
    shift
    [ $# -gt 0 ] || return 0
    local catalog
    catalog="$(optional_catalog_file)"
    [ -f "$catalog" ] || return 0
    python3 -I - "$catalog" "$field" "$@" <<'PY' 2>/dev/null || true
import json, sys
try:
    with open(sys.argv[1], encoding="utf-8") as fh:
        data = json.load(fh)
except (OSError, ValueError):
    sys.exit(0)
field, picked = sys.argv[2], sys.argv[3:]
by_name = {}
for cat in data.get("categories", []) if isinstance(data, dict) else []:
    for pkg in cat.get("packages", []):
        if isinstance(pkg, dict) and isinstance(pkg.get("name"), str):
            by_name.setdefault(pkg["name"], pkg)
for name in picked:
    value = by_name.get(name, {}).get(field)
    for item in value if isinstance(value, list) else [value]:
        if isinstance(item, str) and item:
            print(f"{name}\t{item}")
PY
}

optional_catalog_names() {
    optional_catalog_entries | cut -f1
}

optional_catalog_checks() {
    optional_catalog_entries | cut -f2
}

# Whether an optional app is installed: an npm app by its command, in the
# PATH or in ~/.local/bin where the installer puts it; anything else by its
# package.
optional_entry_installed() {
    local check="$1" npm="${2:-}"
    if [ -n "$npm" ]; then
        command -v "$check" >/dev/null 2>&1 || [ -x "$HOME/.local/bin/$check" ]
    else
        pm_is_installed "$check"
    fi
}

# The check name of every catalog app that is not installed, for the package
# overview.
optional_missing_checks() {
    local name check npm pm_checks=()
    while IFS=$'\t' read -r name check npm; do
        [ -n "$name" ] || continue
        if [ -n "$npm" ]; then
            optional_entry_installed "$check" "$npm" || printf '%s\n' "$check"
        else
            pm_checks+=("$check")
        fi
    done < <(optional_catalog_entries)
    [ ${#pm_checks[@]} -eq 0 ] || pm_missing_pkgs "${pm_checks[@]}"
    return 0
}

# Selected optional apps that are not installed yet. One whose provided name
# is already present (e.g. CachyOS's pdfcraft for artcraft-pdfcraft-bin) is
# left alone instead of clashing with it. npm apps are left to
# install_optional_npm_pkgs.
optional_pkgs_to_install() {
    [ ${#OPTIONAL_PKGS[@]} -gt 0 ] || return 0
    local -A check_of=() npm_of=() missing=()
    local name check npm checks=()
    while IFS=$'\t' read -r name check npm; do
        [ -n "$name" ] || continue
        check_of["$name"]="$check"
        npm_of["$name"]="$npm"
    done < <(optional_catalog_entries)
    for name in "${OPTIONAL_PKGS[@]}"; do
        [ -z "${npm_of[$name]:-}" ] && checks+=("${check_of[$name]:-$name}")
    done
    [ ${#checks[@]} -gt 0 ] || return 0
    while IFS= read -r check; do
        [ -n "$check" ] && missing["$check"]=1
    done < <(pm_missing_pkgs "${checks[@]}")
    for name in "${OPTIONAL_PKGS[@]}"; do
        [ -z "${npm_of[$name]:-}" ] || continue
        [ -n "${missing[${check_of[$name]:-$name}]:-}" ] && printf '%s\n' "$name"
    done
    return 0
}

# "name<TAB>npm package<TAB>command" of each selected npm app that is not
# installed yet.
optional_npm_pkgs_to_install() {
    [ ${#OPTIONAL_PKGS[@]} -gt 0 ] || return 0
    local -A check_of=() npm_of=()
    local name check npm
    while IFS=$'\t' read -r name check npm; do
        [ -n "$name" ] || continue
        check_of["$name"]="$check"
        npm_of["$name"]="$npm"
    done < <(optional_catalog_entries)
    for name in "${OPTIONAL_PKGS[@]}"; do
        npm="${npm_of[$name]:-}"
        [ -n "$npm" ] || continue
        optional_entry_installed "${check_of[$name]}" "$npm" || printf '%s\t%s\t%s\n' "$name" "$npm" "${check_of[$name]}"
    done
    return 0
}

# "name<TAB>id" of each selected AI agent: the Engram integration that the
# agents step runs for it (install/modules/agents.sh).
optional_engram_ids() {
    [ ${#OPTIONAL_PKGS[@]} -gt 0 ] || return 0
    optional_catalog_field engram "${OPTIONAL_PKGS[@]}"
}

# Packages the selected apps need without being apps themselves: Engram for
# the agents that use the system one (Gentle Shell brings its own), Node and
# npm for npm apps.
optional_support_pkgs() {
    local name id need_engram=false
    while IFS=$'\t' read -r name id; do
        [ -n "$id" ] && [ "$id" != "gentle-shell" ] && need_engram=true
    done < <(optional_engram_ids)
    [ "$need_engram" = true ] && printf 'engram-bin\n'
    [ -z "$(optional_npm_pkgs_to_install)" ] || printf 'nodejs\nnpm\n'
    return 0
}

# Installs the selected npm apps into ~/.local, without sudo. A failure is
# listed in the summary and never stops the install. The command is linked
# into the system bin as well, like fluxsh: a session started by a display
# manager may not have ~/.local/bin in its PATH, and Gentle Shell Desktop runs
# gentle-shell.
install_optional_npm_pkgs() {
    local line name pkg cmd todo=()
    local sys_bin="${FLUX_SYSTEM_PREFIX:-/usr/local}/bin"
    mapfile -t todo < <(optional_npm_pkgs_to_install)
    for line in "${todo[@]}"; do
        IFS=$'\t' read -r name pkg cmd <<< "$line"
        echo -e "\n\e[34m::\e[0m \e[1m$(t "installer.deps.installing_pkg" "pkg=$name")\e[0m"
        if npm install -g --prefix "$HOME/.local" "$pkg"; then
            if [ -x "$HOME/.local/bin/$cmd" ]; then
                sudo mkdir -p "$sys_bin" 2>/dev/null || true
                sudo ln -sfn "$HOME/.local/bin/$cmd" "$sys_bin/$cmd" 2>/dev/null || true
            fi
            echo -e "\n\e[32m[ OK ] $(t "installer.deps.install_ok" "pkg=$name")\e[0m"
        else
            echo -e "\n\e[31m[ FAILED ] $(t "installer.deps.install_failed" "pkg=$name")\e[0m"
            FAILED_PKGS+=("$name")
        fi
    done
}

_optional_pkgs_add() {
    [[ " ${OPTIONAL_PKGS[*]} " == *" $1 "* ]] || OPTIONAL_PKGS+=("$1")
}

# Sets OPTIONAL_PKGS to the given names that are in the catalog, without
# duplicates, each followed by the entries it requires (Gentle Shell Desktop
# runs Gentle Shell). Anything else is skipped with a warning, so a typo never
# turns into an arbitrary package install.
set_optional_pkgs() {
    OPTIONAL_PKGS=()
    [ $# -gt 0 ] || return 0
    local -A known=() requires=()
    local name dep picked=()
    while IFS= read -r name; do
        [ -n "$name" ] && known["$name"]=1
    done < <(optional_catalog_names)
    for name in "$@"; do
        [ -n "$name" ] || continue
        if [ -z "${known[$name]:-}" ]; then
            echo -e "\e[33m[ WARN ]\e[0m $(t_or "installer.deps.optional_unknown" "Skipping {pkg}: it is not in the optional package list." "pkg=$name")" >&2
        else
            picked+=("$name")
        fi
    done
    [ ${#picked[@]} -gt 0 ] || return 0
    while IFS=$'\t' read -r name dep; do
        [ -n "${known[$dep]:-}" ] && requires["$name"]+="$dep "
    done < <(optional_catalog_field requires "${picked[@]}")
    for name in "${picked[@]}"; do
        _optional_pkgs_add "$name"
        for dep in ${requires[$name]:-}; do
            _optional_pkgs_add "$dep"
        done
    done
}

install_dependencies() {
    local install_state="${1:-$INSTALL_STATE}"
    local is_reinstall="${2:-$IS_REINSTALL}"
    shift 2 2>/dev/null || true
    local compositors=("$@")

    pm_remove_conflicting_pkg "quickshell-git"

    local target_list=("${REQUIRED_PKGS[@]}")
    for comp in "${compositors[@]}"; do
        target_list+=("$(compositor_package_name "$comp")")
    done

    if [ "$OPT_SDDM" = true ]; then
        local sddm_pkgs=()
        mapfile -t sddm_pkgs < <(sddm_packages)
        target_list+=("${sddm_pkgs[@]}")
    fi
    target_list+=("${PM_EXTRA_PKGS[@]}")
    local optional_todo=()
    mapfile -t optional_todo < <(optional_pkgs_to_install; optional_support_pkgs)
    target_list+=("${optional_todo[@]}")

    if [[ ("$install_state" == "fresh" || "$install_state" == "legacy") && "$is_reinstall" != "true" ]]; then
        pm_full_upgrade
    fi

    local missing_raw
    missing_raw=$(pm_missing_pkgs "${target_list[@]}")

    local MISSING_PKGS=()
    while IFS= read -r pkg; do
        [[ -n "$pkg" ]] && MISSING_PKGS+=("$pkg")
    done <<< "$missing_raw"

    FAILED_PKGS=()

    if [ ${#MISSING_PKGS[@]} -eq 0 ]; then
        echo -e "\n\e[32m  $(t "installer.deps.all_installed")\e[0m\n"
        [ "${SELF_UPDATE_MODE:-false}" = true ] || pm_bootstrap_helper
    else
        echo -e "\n\e[33m  $(t "installer.deps.missing_count" "count=${#MISSING_PKGS[@]}")\e[0m"
        echo -e "\n\e[36m[ INFO ]\e[0m $(t "installer.deps.installing_title")\n"

        pm_sync_repos

        local SAFE_JOBS=$(( $(nproc) / 2 ))
        [[ $SAFE_JOBS -lt 1 ]] && SAFE_JOBS=1
        [[ $SAFE_JOBS -gt 4 ]] && SAFE_JOBS=4

        pm_install_batch "${MISSING_PKGS[@]}"
        MISSING_PKGS=("${PM_BATCH_LEFT[@]}")

        [ "${SELF_UPDATE_MODE:-false}" = true ] || pm_bootstrap_helper

        for pkg in "${MISSING_PKGS[@]}"; do
            echo -e "\n\e[36m=================================================================\e[0m"
            echo -e "\e[34m::\e[0m \e[1m$(t "installer.deps.installing_pkg" "pkg=$pkg")\e[0m"
            echo -e "\e[36m=================================================================\e[0m"

            if pm_install_pkg "$pkg" "$SAFE_JOBS"; then
                echo -e "\n\e[32m[ OK ] $(t "installer.deps.install_ok" "pkg=$pkg")\e[0m"
            else
                echo -e "\n\e[31m[ FAILED ] $(t "installer.deps.install_failed" "pkg=$pkg")\e[0m"
                FAILED_PKGS+=("$pkg")
            fi
        done
    fi

    install_optional_npm_pkgs

    ensure_quickshell_version
    install_fonts
    configure_qt_icon_theme
}
