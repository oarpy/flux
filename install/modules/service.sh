#!/usr/bin/env bash

detect_init_system() {
    if [[ -d /run/systemd/system ]] || command -v systemctl &>/dev/null; then
        echo "systemd"
    elif command -v openrc-init &>/dev/null || [[ -d /run/openrc ]]; then
        echo "openrc"
    elif command -v dinit &>/dev/null || [[ -d /etc/dinit.d ]]; then
        echo "dinit"
    elif command -v runit &>/dev/null || [[ -d /run/runit ]]; then
        echo "runit"
    elif command -v s6-svscan &>/dev/null; then
        echo "s6"
    else
        echo "generic"
    fi
}

enable_system_service() {
    local svc="$1"
    local init_sys="$2"

    case "$init_sys" in
        systemd)
            # Never --now: on flux-iso's first boot the installer runs before
            # multi-user.target is reached, and units ordered after it (such as
            # power-profiles-daemon) would wait for the installer forever.
            # Queue the start instead; it runs as soon as the boot allows it.
            sudo systemctl enable "$svc.service" 2>/dev/null || sudo systemctl enable -f "$svc.service" 2>/dev/null || true
            in_chroot_install || sudo systemctl start --no-block "$svc.service" 2>/dev/null || true
            ;;
        openrc)
            sudo rc-update add "$svc" default 2>/dev/null || true
            sudo rc-service "$svc" start 2>/dev/null || true
            ;;
        dinit)
            sudo dinitctl enable "$svc" 2>/dev/null || sudo dinitctl start "$svc" 2>/dev/null || true
            ;;
        runit)
            # Artix keeps services in /etc/runit/sv, Void in /etc/sv
            local src dest
            if src="$(runit_service_source "$svc")" && dest="$(runit_enabled_dir)"; then
                sudo ln -sfn "$src" "$dest/$svc" 2>/dev/null || true
            fi
            ;;
        s6)
            sudo s6-rc-bundle-update -b add default "$svc" 2>/dev/null || true
            ;;
        *)
            true
            ;;
    esac
}

# --- Display managers ------------------------------------------------------
# Starting a display manager while the installer runs takes over the screen
# and cuts the install short; stopping the current one ends the session the
# installer runs in. So these only change what happens at the next boot, and
# finish_display_manager_setup starts SDDM once the install is over, when
# nothing graphical would be cut off.

dm_pending_file() {
    printf '%s' "${FLUX_DM_PENDING_FILE:-${XDG_RUNTIME_DIR:-/tmp}/flux-installer-dm-$(id -u)}"
}

dm_pending_add() {
    printf '%s %s\n' "$1" "$2" >> "$(dm_pending_file)"
}

clear_display_manager_pending() {
    rm -f "$(dm_pending_file)"
}

# runit starts a service as soon as it is linked, so on runit both halves of
# the switch wait for finish_display_manager_setup.
runit_service_source() {
    local root
    for root in ${FLUX_RUNIT_SV_ROOTS:-/etc/runit/sv /etc/sv}; do
        [ -d "$root/$1" ] && { printf '%s' "$root/$1"; return 0; }
    done
    return 1
}

runit_enabled_dir() {
    local dir
    for dir in ${FLUX_RUNIT_SERVICE_DIRS:-/etc/runit/runsvdir/default /var/service}; do
        [ -d "$dir" ] && { printf '%s' "$dir"; return 0; }
    done
    return 1
}

enable_display_manager_at_boot() {
    local svc="$1" init_sys="$2"
    local dinit_dir="${FLUX_DINIT_DIR:-/etc/dinit.d}"
    case "$init_sys" in
        systemd)
            sudo systemctl enable "$svc.service" 2>/dev/null || sudo systemctl enable -f "$svc.service" 2>/dev/null || true
            ;;
        openrc)
            sudo rc-update add "$svc" default 2>/dev/null || true
            ;;
        dinit)
            # dinitctl enable also starts the service; a boot.d link does not.
            if [ -e "$dinit_dir/$svc" ]; then
                sudo mkdir -p "$dinit_dir/boot.d" && sudo ln -sfn "$dinit_dir/$svc" "$dinit_dir/boot.d/$svc" 2>/dev/null || true
            fi
            ;;
        runit)
            dm_pending_add link "$svc"
            ;;
        s6)
            sudo s6-rc-bundle-update -b add default "$svc" 2>/dev/null || true
            ;;
    esac
    dm_pending_add start "$svc"
}

disable_display_manager_at_boot() {
    local svc="$1" init_sys="$2"
    local dinit_dir="${FLUX_DINIT_DIR:-/etc/dinit.d}"
    case "$init_sys" in
        systemd)
            sudo systemctl disable "$svc.service" 2>/dev/null || true
            ;;
        openrc)
            sudo rc-update del "$svc" default 2>/dev/null || true
            ;;
        dinit)
            sudo rm -f "$dinit_dir/boot.d/$svc" 2>/dev/null || true
            ;;
        runit)
            dm_pending_add unlink "$svc"
            ;;
        s6)
            sudo s6-rc-bundle-update delete default "$svc" 2>/dev/null || true
            ;;
    esac
}

display_manager_running() {
    local dm
    for dm in sddm gdm gdm3 lightdm lxdm ly greetd emptty; do
        pgrep -x "$dm" >/dev/null 2>&1 && return 0
    done
    return 1
}

# Starting SDDM is only safe from a text console with no display manager
# running: in a graphical session it would grab the screen or fight the
# manager that owns it.
# FLUX_CHROOT=1: the installer runs inside a system that is not booted (flux-iso
# installs Flux before the first boot). Nothing may start: services only get
# enabled, and they start on the boot that follows.
in_chroot_install() {
    [ "${FLUX_CHROOT:-0}" = 1 ]
}

display_manager_can_start_now() {
    ! in_chroot_install && [ -z "${WAYLAND_DISPLAY:-}" ] && [ -z "${DISPLAY:-}" ] && ! display_manager_running
}

start_display_manager_now() {
    local svc="$1" init_sys="$2"
    case "$init_sys" in
        systemd) sudo systemctl start --no-block "$svc.service" 2>/dev/null || true ;;
        openrc) sudo rc-service "$svc" start 2>/dev/null || true ;;
        dinit) sudo dinitctl start "$svc" 2>/dev/null || true ;;
        s6) sudo s6-rc -u change "$svc" 2>/dev/null || true ;;
        runit) : ;;  # linking it in finish_display_manager_setup starts it
    esac
}

# Runs once the whole install is done (after the summary, or at the end of the
# plain installer). Applies what had to wait and starts SDDM when safe.
finish_display_manager_setup() {
    local init_sys="${1:-$(detect_init_system)}"
    local pending
    pending="$(dm_pending_file)"
    [ -s "$pending" ] || { rm -f "$pending"; return 0; }

    local op svc to_start="" links=() unlinks=()
    while read -r op svc; do
        case "$op" in
            start) to_start="$svc" ;;
            link) links+=("$svc") ;;
            unlink) unlinks+=("$svc") ;;
        esac
    done < "$pending"
    rm -f "$pending"

    # Already up (an update or reinstall): nothing to do.
    if [ -n "$to_start" ] && pgrep -x "$to_start" >/dev/null 2>&1 && [ ${#links[@]} -eq 0 ]; then
        return 0
    fi

    if ! display_manager_can_start_now; then
        if [ ${#links[@]} -gt 0 ] || [ ${#unlinks[@]} -gt 0 ]; then
            local enabled src cmds=()
            enabled="$(runit_enabled_dir)" || enabled="/etc/runit/runsvdir/default"
            for svc in "${unlinks[@]}"; do cmds+=("sudo rm -f $enabled/$svc"); done
            for svc in "${links[@]}"; do
                src="$(runit_service_source "$svc")" || src="/etc/runit/sv/$svc"
                cmds+=("sudo ln -s $src $enabled/$svc")
            done
            echo -e "\n\e[33m[ INFO ]\e[0m $(t_or "installer.deploy.sddm_runit_manual" "To switch to SDDM, log out and run these from a text console:")"
            printf '         %s\n' "${cmds[@]}"
        elif [ -n "$to_start" ]; then
            echo -e "\n\e[36m[ INFO ]\e[0m $(t_or "installer.deploy.sddm_next_boot" "SDDM is enabled and will show the login screen after a reboot.")"
        fi
        return 0
    fi

    if [ ${#links[@]} -gt 0 ] || [ ${#unlinks[@]} -gt 0 ]; then
        local enabled src
        if enabled="$(runit_enabled_dir)"; then
            for svc in "${unlinks[@]}"; do sudo rm -f "$enabled/$svc" 2>/dev/null || true; done
            for svc in "${links[@]}"; do
                src="$(runit_service_source "$svc")" && sudo ln -sfn "$src" "$enabled/$svc" 2>/dev/null || true
            done
        fi
    fi

    if [ -n "$to_start" ]; then
        echo -e "\n\e[36m[ INFO ]\e[0m $(t_or "installer.deploy.sddm_starting" "Starting the SDDM login screen...")"
        start_display_manager_now "$to_start" "$init_sys"
    fi
}

disable_system_service() {
    local svc="$1"
    local init_sys="$2"

    case "$init_sys" in
        systemd)
            sudo systemctl disable --now "$svc.service" 2>/dev/null || sudo systemctl disable "$svc.service" 2>/dev/null || sudo systemctl disable "$svc" 2>/dev/null || true
            ;;
        openrc)
            sudo rc-service "$svc" stop 2>/dev/null || true
            sudo rc-update del "$svc" default 2>/dev/null || true
            ;;
        dinit)
            sudo dinitctl stop "$svc" 2>/dev/null || true
            sudo dinitctl disable "$svc" 2>/dev/null || true
            ;;
        runit)
            if [ -L "/var/service/$svc" ] || [ -d "/var/service/$svc" ]; then
                sudo rm -f "/var/service/$svc" 2>/dev/null || true
            fi
            ;;
        s6)
            sudo s6-rc-bundle-update -b del default "$svc" 2>/dev/null || true
            ;;
        *)
            true
            ;;
    esac
}

enable_user_service() {
    local svc="$1"
    local init_sys="$2"

    case "$init_sys" in
        systemd)
            systemctl --user daemon-reload 2>/dev/null || true
            systemctl --user enable --now "$svc.service" 2>/dev/null || systemctl --user enable "$svc.service" 2>/dev/null || true
            ;;
        dinit)
            dinitctl --user enable "$svc" 2>/dev/null || dinitctl --user start "$svc" 2>/dev/null || true
            ;;
        *)
            true
            ;;
    esac
}

nm_uses_iwd_backend() {
    local root="${NM_CONFIG_ROOT:-}"
    local backend="" file line val

    for file in \
        "$root/usr/lib/NetworkManager/conf.d"/*.conf \
        "$root/run/NetworkManager/conf.d"/*.conf \
        "$root/etc/NetworkManager/NetworkManager.conf" \
        "$root/etc/NetworkManager/conf.d"/*.conf; do
        [ -f "$file" ] && [ -r "$file" ] || continue
        while IFS= read -r line || [ -n "$line" ]; do
            line="${line%%[#;]*}"
            if [[ "$line" =~ ^[[:space:]]*wifi\.backend[[:space:]]*=[[:space:]]*([^[:space:]]+) ]]; then
                val="${BASH_REMATCH[1]}"
                backend="${val,,}"
            fi
        done < "$file"
    done

    [ "$backend" = "iwd" ]
}

systemd_unit_enabled() {
    local out
    out="$(systemctl is-enabled "$1" 2>/dev/null)" || return 1
    case "$out" in
        enabled|enabled-runtime|"") return 0 ;;
        *) return 1 ;;
    esac
}

systemd_unit_active_or_enabled() {
    systemctl is-active "$1" &>/dev/null || systemd_unit_enabled "$1"
}

systemd_is_conflicting_network_unit() {
    local unit="$1"
    local nm_present="$2"
    local nm_iwd="$3"

    case "$unit" in
        systemd-networkd.service|dhcpcd.service|dhcpcd@*.service|netctl.service|netctl@*.service|netctl-auto@*.service|netctl-ifplugd@*.service|connman.service|wpa_supplicant@*.service|wpa_supplicant-nl80211@*.service|wpa_supplicant-wired@*.service)
            return 0
            ;;
        iwd.service)
            [ "$nm_iwd" != true ]
            return
            ;;
        wpa_supplicant.service)
            [ "$nm_present" != true ]
            return
            ;;
        *)
            return 1
            ;;
    esac
}

systemd_conflicting_network_managers() {
    command -v systemctl &>/dev/null || return 0

    local nm_present=false
    if systemd_unit_active_or_enabled "NetworkManager.service"; then
        nm_present=true
    fi

    local nm_iwd=false
    if [ "$nm_present" = true ] && nm_uses_iwd_backend; then
        nm_iwd=true
    fi

    local -A seen=()
    local -a conflicts=()
    local unit existing prefix skip

    for unit in systemd-networkd.service dhcpcd.service iwd.service netctl.service connman.service wpa_supplicant.service; do
        if systemd_unit_active_or_enabled "$unit" && systemd_is_conflicting_network_unit "$unit" "$nm_present" "$nm_iwd"; then
            if [ -z "${seen[$unit]:-}" ]; then
                seen["$unit"]=1
                conflicts+=("$unit")
            fi
        fi
    done

    while IFS= read -r unit; do
        [ -n "$unit" ] || continue
        if systemd_is_conflicting_network_unit "$unit" "$nm_present" "$nm_iwd"; then
            if [ -z "${seen[$unit]:-}" ]; then
                seen["$unit"]=1
                conflicts+=("$unit")
            fi
        fi
    done < <(systemctl list-units --type=service --state=active,activating --plain --no-legend --no-pager 2>/dev/null | awk '{print $1}')

    while IFS= read -r unit; do
        [ -n "$unit" ] || continue
        if systemd_is_conflicting_network_unit "$unit" "$nm_present" "$nm_iwd"; then
            if [ -n "${seen[$unit]:-}" ]; then
                continue
            fi
            skip=false
            if [[ "$unit" == *@.service ]]; then
                prefix="${unit%@.service}@"
                for existing in "${conflicts[@]}"; do
                    if [[ "$existing" == "${prefix}"*.service ]]; then
                        skip=true
                        break
                    fi
                done
            fi
            if [ "$skip" != true ]; then
                seen["$unit"]=1
                conflicts+=("$unit")
            fi
        fi
    done < <(systemctl list-unit-files --type=service --state=enabled,enabled-runtime --no-legend --no-pager \
        'systemd-networkd.service' 'dhcpcd.service' 'dhcpcd@*.service' 'iwd.service' \
        'netctl.service' 'netctl@*.service' 'netctl-auto@*.service' 'netctl-ifplugd@*.service' \
        'connman.service' 'wpa_supplicant.service' 'wpa_supplicant@*.service' \
        'wpa_supplicant-nl80211@*.service' 'wpa_supplicant-wired@*.service' 2>/dev/null | awk '{print $1}')

    if [ ${#conflicts[@]} -gt 0 ]; then
        printf '%s\n' "${conflicts[@]}"
    fi
}

openrc_unit_present() {
    local svc="$1"
    if command -v rc-service &>/dev/null && rc-service "$svc" status &>/dev/null; then
        return 0
    fi
    if command -v rc-update &>/dev/null && rc-update show 2>/dev/null | grep -Eq "^[[:space:]]*${svc}[[:space:]]*\|"; then
        return 0
    fi
    return 1
}

openrc_conflicting_network_managers() {
    local init_d_dir="${OPENRC_INIT_D_DIR:-/etc/init.d}"
    local nm_present=false
    if openrc_unit_present "NetworkManager"; then
        nm_present=true
    fi

    local nm_iwd=false
    if [ "$nm_present" = true ] && nm_uses_iwd_backend; then
        nm_iwd=true
    fi

    local -A seen=()
    local -a conflicts=()
    local svc

    for svc in dhcpcd connmand connman; do
        if openrc_unit_present "$svc" && [ -z "${seen[$svc]:-}" ]; then
            seen["$svc"]=1
            conflicts+=("$svc")
        fi
    done

    if [ "$nm_iwd" != true ] && openrc_unit_present "iwd" && [ -z "${seen[iwd]:-}" ]; then
        seen["iwd"]=1
        conflicts+=("iwd")
    fi

    if [ "$nm_present" != true ] && openrc_unit_present "wpa_supplicant" && [ -z "${seen[wpa_supplicant]:-}" ]; then
        seen["wpa_supplicant"]=1
        conflicts+=("wpa_supplicant")
    fi

    for svc in "$init_d_dir"/net.*; do
        [ -e "$svc" ] || continue
        svc="${svc##*/}"
        [ "$svc" = "net.lo" ] && continue
        if openrc_unit_present "$svc" && [ -z "${seen[$svc]:-}" ]; then
            seen["$svc"]=1
            conflicts+=("$svc")
        fi
    done

    if command -v rc-update &>/dev/null; then
        while IFS= read -r svc; do
            [ -n "$svc" ] || continue
            [ "$svc" = "net.lo" ] && continue
            if [[ "$svc" == net.* ]] && [ -z "${seen[$svc]:-}" ]; then
                seen["$svc"]=1
                conflicts+=("$svc")
            fi
        done < <(rc-update show 2>/dev/null | awk -F'|' '{gsub(/^[[:space:]]+|[[:space:]]+$/, "", $1); print $1}')
    fi

    if [ ${#conflicts[@]} -gt 0 ]; then
        printf '%s\n' "${conflicts[@]}"
    fi
}

dinit_unit_present() {
    local svc="$1"
    local boot_dir="${DINIT_BOOT_DIR:-/etc/dinit.d/boot.d}"
    if command -v dinitctl &>/dev/null && dinitctl is-started "$svc" &>/dev/null; then
        return 0
    fi
    [ -e "$boot_dir/$svc" ] || [ -L "$boot_dir/$svc" ]
}

dinit_conflicting_network_managers() {
    local nm_present=false
    if dinit_unit_present "NetworkManager"; then
        nm_present=true
    fi

    local nm_iwd=false
    if [ "$nm_present" = true ] && nm_uses_iwd_backend; then
        nm_iwd=true
    fi

    local -a conflicts=()
    local svc

    for svc in dhcpcd connmand connman; do
        dinit_unit_present "$svc" && conflicts+=("$svc")
    done

    if [ "$nm_iwd" != true ] && dinit_unit_present "iwd"; then
        conflicts+=("iwd")
    fi

    if [ "$nm_present" != true ] && dinit_unit_present "wpa_supplicant"; then
        conflicts+=("wpa_supplicant")
    fi

    if [ ${#conflicts[@]} -gt 0 ]; then
        printf '%s\n' "${conflicts[@]}"
    fi
}

runit_unit_present() {
    local svc="$1"
    local sv_dir="${RUNIT_SERVICE_DIR:-/var/service}"
    local etc_sv="${RUNIT_SV_DIR:-/etc/sv}"
    if [ -e "$sv_dir/$svc" ] || [ -L "$sv_dir/$svc" ]; then
        [ ! -e "$etc_sv/$svc/down" ] && [ ! -e "$sv_dir/$svc/down" ] && return 0
    fi
    return 1
}

runit_conflicting_network_managers() {
    local nm_present=false
    if runit_unit_present "NetworkManager"; then
        nm_present=true
    fi

    local nm_iwd=false
    if [ "$nm_present" = true ] && nm_uses_iwd_backend; then
        nm_iwd=true
    fi

    local -a conflicts=()
    local svc

    for svc in dhcpcd connmand connman; do
        runit_unit_present "$svc" && conflicts+=("$svc")
    done

    if [ "$nm_iwd" != true ] && runit_unit_present "iwd"; then
        conflicts+=("iwd")
    fi

    if [ "$nm_present" != true ] && runit_unit_present "wpa_supplicant"; then
        conflicts+=("wpa_supplicant")
    fi

    if [ ${#conflicts[@]} -gt 0 ]; then
        printf '%s\n' "${conflicts[@]}"
    fi
}

s6_conflicting_network_managers() {
    command -v s6-rc &>/dev/null || return 0
    local active
    active="$(s6-rc -a list 2>/dev/null || true)"
    [ -n "$active" ] || return 0

    local nm_present=false
    if printf '%s\n' "$active" | grep -qxF "NetworkManager"; then
        nm_present=true
    fi

    local nm_iwd=false
    if [ "$nm_present" = true ] && nm_uses_iwd_backend; then
        nm_iwd=true
    fi

    local -a conflicts=()
    local svc

    for svc in dhcpcd connmand connman; do
        printf '%s\n' "$active" | grep -qxF "$svc" && conflicts+=("$svc")
    done

    if [ "$nm_iwd" != true ] && printf '%s\n' "$active" | grep -qxF "iwd"; then
        conflicts+=("iwd")
    fi

    if [ "$nm_present" != true ] && printf '%s\n' "$active" | grep -qxF "wpa_supplicant"; then
        conflicts+=("wpa_supplicant")
    fi

    if [ ${#conflicts[@]} -gt 0 ]; then
        printf '%s\n' "${conflicts[@]}"
    fi
}

detect_conflicting_network_managers() {
    local init_sys="$1"
    case "$init_sys" in
        systemd) systemd_conflicting_network_managers ;;
        openrc) openrc_conflicting_network_managers ;;
        dinit) dinit_conflicting_network_managers ;;
        runit) runit_conflicting_network_managers ;;
        s6) s6_conflicting_network_managers ;;
        *) return 0 ;;
    esac
}

setup_network_manager() {
    local init_sys="$1"
    local conflicts=()
    local line

    while IFS= read -r line; do
        [ -n "$line" ] && conflicts+=("$line")
    done < <(detect_conflicting_network_managers "$init_sys")

    if [ ${#conflicts[@]} -gt 0 ]; then
        local list="" item
        for item in "${conflicts[@]}"; do
            list="${list:+$list, }$item"
        done
        echo -e "\e[33m[ WARN ]\e[0m $(t "installer.service.network_conflict" "services=$list")"
        return 0
    fi

    enable_system_service "NetworkManager" "$init_sys"
}

# --- Bluetooth --------------------------------------------------------------
# The shell talks to BlueZ over D-Bus, so bluetoothd has to run. Installing
# bluez does not enable it. Artix ships the service in bluez-<init>, named
# bluetoothd.

bluetooth_service_name() {
    local init_sys="$1" root="${FLUX_SERVICE_ROOT:-}" name
    case "$init_sys" in
        systemd)
            printf 'bluetooth'
            return 0
            ;;
        openrc)
            for name in bluetoothd bluetooth; do
                [ -e "$root/etc/init.d/$name" ] && { printf '%s' "$name"; return 0; }
            done
            ;;
        dinit)
            for name in bluetoothd bluetooth; do
                [ -e "${FLUX_DINIT_DIR:-$root/etc/dinit.d}/$name" ] && { printf '%s' "$name"; return 0; }
            done
            ;;
        runit)
            for name in bluetoothd bluetooth; do
                runit_service_source "$name" >/dev/null && { printf '%s' "$name"; return 0; }
            done
            ;;
        s6)
            for name in bluetoothd-srv bluetoothd; do
                [ -e "$root/etc/s6/sv/$name" ] && { printf '%s' "$name"; return 0; }
            done
            ;;
    esac
    return 1
}

bluetooth_service_enabled() {
    local svc="$1" init_sys="$2" dest
    case "$init_sys" in
        systemd) systemd_unit_enabled "$svc.service" ;;
        openrc) openrc_unit_present "$svc" ;;
        dinit) dinit_unit_present "$svc" ;;
        runit) dest="$(runit_enabled_dir)" && [ -e "$dest/$svc" ] ;;
        *) return 1 ;;
    esac
}

# A full upgrade can replace the running kernel. Its modules then leave the
# disk, and the kernel can no longer load uhid, which BlueZ needs for
# Bluetooth LE keyboards and mice: they pair and show as connected, but no
# key or click reaches the system until a reboot.
# The package manager puts those modules back when it can (see
# pm_restore_running_kernel_modules); this only says whether they are missing.
kernel_modules_dir() {
    printf '%s' "${FLUX_MODULES_DIR:-${FLUX_SERVICE_ROOT:-}/usr/lib/modules}"
}

kernel_update_pending() {
    local mods release
    mods="$(kernel_modules_dir)"
    release="${FLUX_KERNEL_RELEASE:-$(uname -r 2>/dev/null)}"
    [ -n "$release" ] && [ -d "$mods" ] || return 1
    [ ! -d "$mods/$release" ]
}

# Modules restored for a kernel that no longer runs belong to no package:
# drop them once the computer has restarted into the new kernel.
cleanup_restored_kernel_modules() {
    local mods release dir
    mods="$(kernel_modules_dir)"
    release="${FLUX_KERNEL_RELEASE:-$(uname -r 2>/dev/null)}"
    [ -n "$release" ] && [ -d "$mods" ] || return 0
    for dir in "$mods"/*/; do
        dir="${dir%/}"
        [ -e "$dir/.flux-restored" ] || continue
        [ "${dir##*/}" = "$release" ] && continue
        sudo rm -rf -- "$dir" 2>/dev/null || true
    done
}

# Restarts a service only if it is running.
restart_running_service() {
    local svc="$1" init_sys="$2"
    case "$init_sys" in
        systemd) sudo systemctl try-restart "$svc.service" 2>/dev/null || true ;;
        openrc) sudo rc-service --ifstarted "$svc" restart 2>/dev/null || true ;;
        dinit) dinitctl is-started "$svc" &>/dev/null && { sudo dinitctl restart "$svc" 2>/dev/null || true; } ;;
        *) true ;;
    esac
}

setup_bluetooth() {
    local init_sys="$1" svc
    [ "$init_sys" = "generic" ] && return 0
    if kernel_update_pending; then
        echo -e "\e[33m[ WARN ]\e[0m $(t_or "installer.service.bluetooth_kernel_pending" "The kernel was updated. Restart the computer: until then, Bluetooth keyboards and mice connect but do not work.")"
    fi
    if ! svc="$(bluetooth_service_name "$init_sys")"; then
        echo -e "\e[33m[ WARN ]\e[0m $(t_or "installer.service.bluetooth_missing" "Bluetooth has no {init} service. Install bluez-{init} to use it." "init=$init_sys")"
        return 0
    fi
    local first=1
    bluetooth_service_enabled "$svc" "$init_sys" && first=0
    # A bluetoothd started while the modules were missing could not open
    # its RFCOMM servers (headsets): restart it now that they are back.
    [ "${KERNEL_MODULES_RESTORED:-false}" = true ] && restart_running_service "$svc" "$init_sys"
    enable_system_service "$svc" "$init_sys"
    # A soft block (an earlier rfkill, a laptop's radio switch) keeps the
    # adapter off. Lift it only the first time: once Bluetooth was set up,
    # a block (airplane mode) is the user's choice and an update keeps it.
    if [ "$first" -eq 1 ] && ! in_chroot_install && command -v rfkill &>/dev/null; then
        sudo rfkill unblock bluetooth 2>/dev/null || true
    fi
}

setup_services() {
    local init_sys
    init_sys=$(detect_init_system)

    # In a chroot there is no user manager to talk to; the pipewire packages
    # already enable their sockets for every user.
    if [[ "$init_sys" == "systemd" ]] && ! in_chroot_install; then
        systemctl --user enable pipewire.socket pipewire-pulse.socket wireplumber.service 2>/dev/null || true
        systemctl --user start pipewire.socket pipewire-pulse.socket wireplumber.service 2>/dev/null || true
    fi

    cleanup_restored_kernel_modules
    setup_network_manager "$init_sys"
    setup_bluetooth "$init_sys"
    enable_system_service "power-profiles-daemon" "$init_sys"
}
