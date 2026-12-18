#!/usr/bin/env bash

uninstall_remove_owned_link() {
    local link="$1"
    local base="$2"
    local use_sudo="${3:-0}"
    [ -L "$link" ] || return 0
    local target
    target="$(readlink "$link" 2>/dev/null || true)"
    case "$target" in
        "$base"/*|*/.local/share/flux/*)
            if [ "$use_sudo" = "1" ]; then
                sudo rm -f "$link" || true
            else
                rm -f "$link"
            fi
            ;;
    esac
}

uninstall_stop_daemons() {
    local target_base="${XDG_DATA_HOME:-$HOME/.local/share}/flux"
    local sys_prefix="${FLUX_SYSTEM_PREFIX:-/usr/local}"

    echo -e "\n\e[36m[ INFO ]\e[0m $(t "installer.uninstall.stopping")"
    if [ -x "$target_base/current/bin/fluxd" ]; then
        "$target_base/current/bin/fluxd" stop >/dev/null 2>&1 || true
    elif [ -x "$target_base/bin/fluxd" ]; then
        "$target_base/bin/fluxd" stop >/dev/null 2>&1 || true
    elif [ -x "$HOME/.local/share/flux/bin/fluxd" ]; then
        "$HOME/.local/share/flux/bin/fluxd" stop >/dev/null 2>&1 || true
    fi
    if [ -x "$target_base/current/libexec/flux-core" ]; then
        "$target_base/current/libexec/flux-core" quit >/dev/null 2>&1 || true
    elif [ -x "$sys_prefix/bin/flux-core" ]; then
        "$sys_prefix/bin/flux-core" quit >/dev/null 2>&1 || true
    fi
    if [ -x "$target_base/current/libexec/flux-audio" ]; then
        "$target_base/current/libexec/flux-audio" ctl quit >/dev/null 2>&1 || true
    elif [ -x "$sys_prefix/bin/flux-audio" ]; then
        "$sys_prefix/bin/flux-audio" ctl quit >/dev/null 2>&1 || true
    fi
    if [ -x "$target_base/current/libexec/flux-gamma" ]; then
        "$target_base/current/libexec/flux-gamma" quit >/dev/null 2>&1 || true
    elif [ -x "$sys_prefix/bin/flux-gamma" ]; then
        "$sys_prefix/bin/flux-gamma" quit >/dev/null 2>&1 || true
    fi
    # Daemons from before flux used its own forks (serpantinum-*): stop whatever is left of them
    pkill -TERM -u "$(id -u)" -f '(^|/)serpantinum-(core|audio|gamma)( |$)' 2>/dev/null || true
    if [ -x "$target_base/current/libexec/flux-todo" ]; then
        "$target_base/current/libexec/flux-todo" quit >/dev/null 2>&1 || true
    elif [ -x "$sys_prefix/bin/flux-todo" ]; then
        "$sys_prefix/bin/flux-todo" quit >/dev/null 2>&1 || true
    fi
}

uninstall_reset_defaults() {
    local project_root="$1"
    local config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
    local state_home="${XDG_STATE_HOME:-$HOME/.local/state}"
    local apps_state="$state_home/flux/matugen/apps-state.json"
    local reset_scheme=false
    local applied=()

    echo -e "\e[36m[ INFO ]\e[0m $(t "installer.uninstall.resetting")"
    if [ -f "$apps_state" ]; then
        mapfile -t applied < <(jq -r '.applied // {} | keys[]' "$apps_state" 2>/dev/null)
        if ! jq -e '[.applied // {} | .[] | .gsettings // {} | keys[]] | any(endswith("color-scheme"))' "$apps_state" >/dev/null 2>&1; then
            reset_scheme=true
        fi
    fi
    if [ ${#applied[@]} -gt 0 ] && command -v python3 >/dev/null 2>&1; then
        python3 "$project_root/src/scripts/theming/apptheme.py" undo "${applied[@]}" >/dev/null 2>&1 || true
    fi
    if [ "$reset_scheme" = true ] && command -v gsettings >/dev/null 2>&1; then
        gsettings reset org.gnome.desktop.interface color-scheme >/dev/null 2>&1 || true
    fi
    rm -f "$config_home/environment.d/flux-qt.conf"
    declare -f bashrc_remove_flux_block >/dev/null && bashrc_remove_flux_block
}

uninstall_remove_files() {
    local project_root="$1"
    local config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
    local data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
    local state_home="${XDG_STATE_HOME:-$HOME/.local/state}"
    local cache_home="${XDG_CACHE_HOME:-$HOME/.cache}"
    local runtime_dir="${XDG_RUNTIME_DIR:-/tmp}"
    local target_base="$data_home/flux"
    local sys_prefix="${FLUX_SYSTEM_PREFIX:-/usr/local}"
    local done_msg name font
    local sddm_backups=()

    done_msg="$(t "installer.uninstall.done")"

    echo -e "\e[36m[ INFO ]\e[0m $(t "installer.uninstall.removing")"
    for name in fluxsh fluxd flux-core flux-audio flux-gamma flux-todo serpantinum-core serpantinum-audio serpantinum-gamma; do
        uninstall_remove_owned_link "$HOME/.local/bin/$name" "$target_base" 0
        uninstall_remove_owned_link "$sys_prefix/bin/$name" "$target_base" 1
    done
    for name in flux-core flux-audio flux-gamma flux-todo serpantinum-core serpantinum-audio serpantinum-gamma; do
        if [ -f "$sys_prefix/bin/$name" ] && [ ! -L "$sys_prefix/bin/$name" ]; then
            sudo rm -f "$sys_prefix/bin/$name" || true
        fi
    done

    sudo rm -rf "$sys_prefix/share/licenses/flux-core" "$sys_prefix/share/licenses/flux-audio" "$sys_prefix/share/licenses/flux-gamma" "$sys_prefix/share/licenses/flux-todo" \
        "$sys_prefix/share/licenses/serpantinum-core" "$sys_prefix/share/licenses/serpantinum-audio" "$sys_prefix/share/licenses/serpantinum-gamma" || true

    if [ -z "${FLUX_SYSTEM_PREFIX:-}" ]; then
        sudo rm -f /etc/pam.d/flux || true

        sudo rm -f /etc/sddm.conf.d/10-material-you.conf || true
        mapfile -t sddm_backups < <(compgen -G "/etc/sddm.conf.backup.*" | sort)
        if [ ${#sddm_backups[@]} -gt 0 ] && [ ! -e /etc/sddm.conf ]; then
            if sudo mv "${sddm_backups[0]}" /etc/sddm.conf; then
                sudo rm -f "${sddm_backups[@]:1}" || true
            fi
        fi
        sudo rm -rf /usr/share/sddm/themes/material-you /usr/local/share/flux || true
        sudo rm -rf /var/lib/flux/sddm || true
        sudo rmdir /var/lib/flux 2>/dev/null || true
        for font in "$project_root/config/sddm/themes/material-you/font/"*.ttf; do
            name="${font##*/}"
            if [ -f "/usr/share/fonts/TTF/$name" ]; then
                sudo rm -f "/usr/share/fonts/TTF/$name" || true
            fi
        done
        fc-cache -f /usr/share/fonts >/dev/null 2>&1 || true
    fi

    remove_settings_desktop_entry
    bash "$project_root/src/scripts/agents/link_skills.sh" --remove >/dev/null 2>&1 || true

    rm -rf "$target_base" "$HOME/.local/share/flux" \
        "$HOME/.config/flux" "$config_home/flux" \
        "$HOME/.local/state/flux" "$state_home/flux/update" "$state_home/flux" \
        "$cache_home/flux/update" "$cache_home/flux" "$cache_home/flux-wallpapers" \
        "$cache_home/flux-fonts" "$cache_home/flux-yay-bin" \
        "$cache_home"/flux-core.* "$cache_home"/flux-audio.* \
        "$cache_home"/serpantinum-core.* "$cache_home"/serpantinum-audio.* "$cache_home"/serpantinum-gamma.* \
        "$state_home/serpantinum" "$cache_home/serpantinum" \
        "$cache_home"/flux-gamma.* "$cache_home"/flux-todo.* "$cache_home"/flux-ski.* "$cache_home"/flux-fily.* \
        "$cache_home"/flux-wallpapers.* \
        "$runtime_dir/flux" "$runtime_dir/flux.sock"

    hash -r
    echo -e "\n\e[32m[ OK ] $done_msg\e[0m\n"

    rm -rf "$cache_home/flux-installer"
}

uninstall_flux() {
    local project_root="$1"
    uninstall_stop_daemons
    uninstall_reset_defaults "$project_root"
    uninstall_remove_files "$project_root"
}
