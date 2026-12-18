#!/usr/bin/env bash

if ! declare -f os_release_get >/dev/null; then
    source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/os_release.sh"
fi

# Exit status tui.py uses when it cannot open a terminal; the installer then
# falls back to the plain line-based flow below.
TUI_NO_TERMINAL=75

ui_color_depth() {
    local term="${TERM:-}" colorterm="${COLORTERM:-}" prog="${TERM_PROGRAM:-}"
    term="${term,,}"
    colorterm="${colorterm,,}"
    prog="${prog,,}"
    if [ -n "${NO_COLOR:-}" ] || [ "$term" = "dumb" ]; then
        echo 0
    elif [ "$colorterm" = "truecolor" ] || [ "$colorterm" = "24bit" ]; then
        echo 24
    else
        case "$term" in
            *kitty*|*foot*|*alacritty*|*ghostty*|*wezterm*|*direct*) echo 24; return ;;
        esac
        case "$prog" in
            wezterm|ghostty|iterm.app|vscode|hyper) echo 24; return ;;
        esac
        case "$term" in
            *256color*) echo 8 ;;
            *) echo 4 ;;
        esac
    fi
}

UI_DEPTH="$(ui_color_depth)"

# ui_fg R G B BASIC: foreground escape for the detected colour depth.
ui_fg() {
    local r="$1" g="$2" b="$3" basic="$4"
    case "$UI_DEPTH" in
        24) printf '\e[38;2;%d;%d;%dm' "$r" "$g" "$b" ;;
        8)
            local ri=$(( (r * 5 + 127) / 255 )) gi=$(( (g * 5 + 127) / 255 )) bi=$(( (b * 5 + 127) / 255 ))
            printf '\e[38;5;%dm' $(( 16 + 36 * ri + 6 * gi + bi ))
            ;;
        4) printf '\e[%dm' "$basic" ;;
        *) ;;
    esac
}

FLUX_RGB_CYAN=(34 211 238)
FLUX_RGB_VIOLET=(139 92 246)

if [ "$UI_DEPTH" -gt 0 ]; then
    RESET=$'\e[0m'
    BOLD=$'\e[1m'
    DIM=$'\e[2m'
else
    RESET=""
    BOLD=""
    DIM=""
fi
C_ACCENT="$(ui_fg 34 211 238 96)"
C_VIOLET="$(ui_fg 139 92 246 95)"
C_MUTED="$(ui_fg 148 163 184 90)"
C_OK="$(ui_fg 52 211 153 92)"
C_WARN="$(ui_fg 251 191 36 93)"
C_ERR="$(ui_fg 248 113 113 91)"
C_RULE="$(ui_fg 71 85 105 90)"
C_BLUE="$C_ACCENT"
C_CYAN="$C_ACCENT"
C_GREEN="$C_OK"
C_YELLOW="$C_WARN"
C_RED="$C_ERR"
C_MAGENTA="$C_VIOLET"

FLUX_MARK_TOP="█▀▀ █   █ █ ▀▄▀"
FLUX_MARK_BOT="█▀  █▄▄ █▄█ ▄▀▄"

# ui_gradient TEXT: paint TEXT with the cyan -> violet brand gradient.
ui_gradient() {
    local text="$1" len="${#1}" i ch r g b out=""
    if [ "$UI_DEPTH" -lt 8 ] || [ "$len" -le 1 ]; then
        printf '%s%s%s%s' "$BOLD" "$C_ACCENT" "$text" "$RESET"
        return
    fi
    for (( i = 0; i < len; i++ )); do
        ch="${text:i:1}"
        if [ "$ch" = " " ]; then
            out+=" "
            continue
        fi
        r=$(( FLUX_RGB_CYAN[0] + (FLUX_RGB_VIOLET[0] - FLUX_RGB_CYAN[0]) * i / (len - 1) ))
        g=$(( FLUX_RGB_CYAN[1] + (FLUX_RGB_VIOLET[1] - FLUX_RGB_CYAN[1]) * i / (len - 1) ))
        b=$(( FLUX_RGB_CYAN[2] + (FLUX_RGB_VIOLET[2] - FLUX_RGB_CYAN[2]) * i / (len - 1) ))
        out+="$(ui_fg "$r" "$g" "$b" 96)$ch"
    done
    printf '%s%s%s' "$BOLD" "$out" "$RESET"
}

ui_width() {
    local cols="${COLUMNS:-}"
    [ -n "$cols" ] || cols="$(tput cols 2>/dev/null || echo 80)"
    [ "$cols" -gt 0 ] 2>/dev/null || cols=80
    local w=$(( cols - 4 ))
    [ "$w" -gt 72 ] && w=72
    [ "$w" -lt 20 ] && w=20
    echo "$w"
}

ui_rule() {
    local w line=""
    w="$(ui_width)"
    printf -v line '%*s' "$w" ''
    printf '  %s%s%s\n' "$C_RULE" "${line// /─}" "$RESET"
}

# ui_msg KIND TEXT, KIND is one of info, ok, warn, error.
ui_msg() {
    local kind="$1" text="$2" glyph color
    case "$kind" in
        ok) glyph="●"; color="$C_OK" ;;
        warn) glyph="▲"; color="$C_WARN" ;;
        error) glyph="✕"; color="$C_ERR" ;;
        *) glyph="◆"; color="$C_ACCENT" ;;
    esac
    printf '  %s%s%s %s\n' "$color" "$glyph" "$RESET" "$text"
}

ui_kv() {
    local label="${1%:}" value="$2"
    printf '  %s%-22s%s %s\n' "$C_MUTED" "$label" "$RESET" "$value"
}

ENABLE_TELEMETRY=true
INSTALL_FULL_WALLPAPERS=true
SELECTED_COMPOSITORS=()
DETECTED_COMPOSITOR_LABEL=""
MULTIPLE_COMPOSITORS_DETECTED=false
UNSUPPORTED_COMPOSITOR_DETECTED=false
IS_REINSTALL=false
DO_UNINSTALL=false
TUI_HANDLED=false
PLAIN_UI_ACTIVE=false

OPT_SDDM=true
REPLACE_DM=false
SDDM_WAYLAND=false

USER_NAME="${USER:-$(whoami)}"
OS_NAME="$(os_release_get PRETTY_NAME || true)"
[[ -z "$OS_NAME" ]] && OS_NAME="$(os_release_get NAME || true)"
[[ -z "$OS_NAME" ]] && OS_NAME="$(t "installer.os.default_os")"
ui_squash_spaces() {
    local -a words=()
    read -r -d '' -a words || true
    printf '%s' "${words[*]}"
}

CPU_INFO=$(grep -m 1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2 | ui_squash_spaces || true)
[[ -z "$CPU_INFO" ]] && CPU_INFO="$(t "installer.os.unknown_cpu")"

GPU_RAW=$(lspci -nn 2>/dev/null | grep -iE 'vga|3d|display' || true)
GPU_INFO=$(printf '%s\n' "$GPU_RAW" | cut -d: -f3 | sed -E 's/ \(rev [0-9a-f]+\)//g' | ui_squash_spaces || true)
[[ -z "$GPU_INFO" ]] && GPU_INFO="$(t "installer.os.unknown_gpu")"

ui_os_label() {
    if [[ "${OS_NAME,,}" == *arch* ]]; then
        printf '%s' "$OS_NAME"
    else
        printf '%s %s(Arch Linux)%s' "$OS_NAME" "$C_MUTED" "$RESET"
    fi
}

ui_banner() {
    local ver="${1:-$TARGET_VERSION}" commit="${2:-$TARGET_COMMIT}"
    local meta="${BOLD}Flux${RESET}"
    [ -n "$ver" ] && meta+=" ${C_ACCENT}v${ver}${RESET}"
    [ -n "$commit" ] && meta+=" ${C_MUTED}(${commit})${RESET}"
    printf '\n  %s   %s\n' "$(ui_gradient "$FLUX_MARK_TOP")" "$meta"
    printf '  %s   %s◆%s %s\n\n' "$(ui_gradient "$FLUX_MARK_BOT")" "$C_ACCENT" "$RESET" "$(ui_os_label)"
}

cleanup_terminal() {
    if [ -t 1 ]; then printf "\e[?25h" 2>/dev/null || true; fi
    stty echo icanon 2>/dev/null || true
}
trap cleanup_terminal EXIT INT TERM

ui_has_tty() {
    if [ -t 0 ] && [ -t 1 ]; then
        return 0
    fi
    ( exec 3<>/dev/tty ) 2>/dev/null
}

compositor_display_name() {
    case "$1" in
        hyprland) echo "Hyprland" ;;
        niri) echo "Niri" ;;
        sway) echo "Sway" ;;
        mango) echo "Mango" ;;
        umbriel) echo "Umbriel" ;;
        *) echo "$1" ;;
    esac
}

init_compositor_detection() {
    # FLUX_COMPOSITORS (space-separated ids) is set by flux-iso's first boot,
    # where no compositor runs yet. It wins over detection when it names a known id.
    local forced=() id known requested=()
    read -r -a requested <<< "${FLUX_COMPOSITORS:-}"
    for id in "${requested[@]}"; do
        id="${id,,}"
        case "$id" in hyprland|niri|sway|mango|umbriel) ;; *) continue ;; esac
        for known in "${forced[@]}"; do [[ "$known" == "$id" ]] && continue 2; done
        forced+=("$id")
    done
    if [ ${#forced[@]} -gt 0 ]; then
        SELECTED_COMPOSITORS=("${forced[@]}")
        DETECTED_COMPOSITOR_LABEL="$(IFS=, ; echo "${forced[*]}")"
        MULTIPLE_COMPOSITORS_DETECTED=false
        UNSUPPORTED_COMPOSITOR_DETECTED=false
        return 0
    fi

    local installed=()
    for comp in hyprland niri sway mango umbriel; do
        if command -v "$comp" &>/dev/null || pm_is_installed "$(compositor_package_name "$comp")"; then
            installed+=("$comp")
        fi
    done

    local running=""
    local de="${XDG_CURRENT_DESKTOP,,}"
    local session="${DESKTOP_SESSION,,}"

    if [[ -n "$MANGO_INSTANCE_SIGNATURE" ]] || pgrep -x "mango" &>/dev/null || [[ "$de" == *"mango"* ]] || [[ "$session" == *"mango"* ]]; then
        running="mango"
    elif [[ -n "$HYPRLAND_INSTANCE_SIGNATURE" ]] || pgrep -x "Hyprland" &>/dev/null || pgrep -x "hyprland" &>/dev/null || [[ "$de" == *"hyprland"* ]] || [[ "$session" == *"hyprland"* ]]; then
        running="hyprland"
    elif [[ -n "$SWAYSOCK" ]] || pgrep -x "sway" &>/dev/null || [[ "$de" == *"sway"* ]] || [[ "$session" == *"sway"* ]]; then
        running="sway"
    elif pgrep -x "niri" &>/dev/null || [[ "$de" == *"niri"* ]] || [[ "$session" == *"niri"* ]]; then
        running="niri"
    elif [[ -n "$UMBRIEL_SOCKET" ]] || pgrep -x "umbriel" &>/dev/null || [[ "$de" == *"umbriel"* ]] || [[ "$session" == *"umbriel"* ]]; then
        running="umbriel"
    fi

    if [ -n "$running" ]; then
        SELECTED_COMPOSITORS=("$running")
        DETECTED_COMPOSITOR_LABEL="$running"
    elif [ -f "${XDG_STATE_HOME:-$HOME/.local/state}/flux/version" ]; then
        local saved_comps
        saved_comps=$(awk -F= '/^SELECTED_COMPOSITORS=/{gsub(/"/, "", $2); print $2}' "${XDG_STATE_HOME:-$HOME/.local/state}/flux/version" 2>/dev/null || true)
        if [ -n "$saved_comps" ]; then
            read -r -a SELECTED_COMPOSITORS <<< "$saved_comps"
            DETECTED_COMPOSITOR_LABEL="$(IFS=, ; echo "${SELECTED_COMPOSITORS[*]}")"
        fi
    fi

    if [ ${#SELECTED_COMPOSITORS[@]} -eq 0 ]; then
        if [ ${#installed[@]} -gt 1 ]; then
            MULTIPLE_COMPOSITORS_DETECTED=true
            SELECTED_COMPOSITORS=()
        elif [ ${#installed[@]} -eq 1 ]; then
            SELECTED_COMPOSITORS=("${installed[0]}")
            DETECTED_COMPOSITOR_LABEL="${installed[0]}"
        else
            UNSUPPORTED_COMPOSITOR_DETECTED=true
            DETECTED_COMPOSITOR_LABEL="$(t "installer.ui.unsupported_compositor")"
            SELECTED_COMPOSITORS=()
        fi
    fi
}

detect_current_dm() {
    local dms=("gdm" "gdm3" "lightdm" "sddm" "lxdm" "lxdm-gtk3" "ly" "greetd" "emptty")
    local dm
    for dm in "${dms[@]}"; do
        if command -v systemctl &>/dev/null; then
            if systemctl is-enabled "$dm.service" &>/dev/null || systemctl is-active "$dm.service" &>/dev/null; then
                echo "$dm"
                return 0
            fi
        elif [ -L "/var/service/$dm" ] || [ -d "/var/service/$dm" ]; then
            echo "$dm"
            return 0
        elif command -v rc-service &>/dev/null && rc-service "$dm" status &>/dev/null; then
            echo "$dm"
            return 0
        fi
    done
    echo ""
}

plain_steps_init() {
    PLAIN_STEP_IDX=0
    PLAIN_STEP_TOTAL=10
    if [[ "$INSTALL_STATE" == "legacy" || "$INSTALL_STATE" == "fresh" || "$IS_REINSTALL" == true ]]; then
        PLAIN_STEP_TOTAL=$((PLAIN_STEP_TOTAL + 1))
    fi
    if [ "$OPT_SDDM" = true ]; then
        PLAIN_STEP_TOTAL=$((PLAIN_STEP_TOTAL + 1))
    fi
    if [ -n "$(optional_engram_ids)" ]; then
        PLAIN_STEP_TOTAL=$((PLAIN_STEP_TOTAL + 1))
    fi
}

plain_step_begin() {
    local label="$2"
    PLAIN_STEP_IDX=$(( ${PLAIN_STEP_IDX:-0} + 1 ))
    [ "${PLAIN_STEP_TOTAL:-0}" -lt "$PLAIN_STEP_IDX" ] && PLAIN_STEP_TOTAL="$PLAIN_STEP_IDX"
    printf '\n  %s %s%d/%d%s  %s%s%s\n' "$(ui_gradient "▍")" "$C_MUTED" "$PLAIN_STEP_IDX" "$PLAIN_STEP_TOTAL" "$RESET" "$BOLD" "$label" "$RESET"
    ui_rule
    return 0
}

run_plain_ui() {
    PLAIN_UI_ACTIVE=true
    TUI_HANDLED=false
    cleanup_terminal

    ui_banner "$TARGET_VERSION" "$TARGET_COMMIT"

    local mode_label comps_label="" comp sddm_label tel_label pkgs_label
    mode_label="$(t "installer.ui.mode_${INSTALL_STATE:-fresh}")"
    for comp in "${SELECTED_COMPOSITORS[@]}"; do
        comps_label="${comps_label:+$comps_label, }$(compositor_display_name "$comp")"
    done
    [ -n "$comps_label" ] || comps_label="${C_ERR}$(t "installer.ui.status_none_selected")${RESET}"

    if [ "$OPT_SDDM" = true ]; then
        sddm_label="${C_OK}●${RESET} $(t "installer.ui.status_enabled")"
        if [ "$SDDM_WAYLAND" = true ]; then
            sddm_label+=" ${C_MUTED}· $(t "installer.ui.status_wayland")${RESET}"
        else
            sddm_label+=" ${C_MUTED}· $(t "installer.ui.status_x11")${RESET}"
        fi
    else
        sddm_label="${C_MUTED}○ $(t "installer.ui.status_disabled")${RESET}"
    fi
    if [ "$ENABLE_TELEMETRY" = true ]; then
        tel_label="$(t "installer.ui.status_enabled")"
    else
        tel_label="$(t "installer.ui.status_disabled")"
    fi

    local pkg_targets=("${REQUIRED_PKGS[@]}" "${PM_EXTRA_PKGS[@]}") missing_count=0 line
    for comp in "${SELECTED_COMPOSITORS[@]}"; do
        pkg_targets+=("$(compositor_package_name "$comp")")
    done
    mapfile -t -O "${#pkg_targets[@]}" pkg_targets < <(optional_support_pkgs)
    while IFS= read -r line; do
        [ -n "$line" ] && missing_count=$((missing_count + 1))
    done < <(pm_missing_pkgs "${pkg_targets[@]}"; optional_pkgs_to_install; optional_npm_pkgs_to_install)
    if [ "$missing_count" -gt 0 ]; then
        pkgs_label="${C_WARN}$(t "installer.ui.status_missing_count" "missing=$missing_count")${RESET}"
    else
        pkgs_label="${C_OK}$(t "installer.ui.status_all_installed")${RESET}"
    fi

    ui_kv "$(t "installer.ui.install_mode")" "$mode_label"
    ui_kv "$(t "installer.ui.compositors_row")" "$comps_label"
    ui_kv "$(t "installer.ui.packages_row")" "$pkgs_label"
    if [ ${#OPTIONAL_PKGS[@]} -gt 0 ]; then
        ui_kv "$(t_or "installer.ui.pkg_tab_optional" "Optional")" "${C_ACCENT}${OPTIONAL_PKGS[*]}${RESET}"
    fi
    ui_kv "$(t "installer.ui.menu_sddm")" "$sddm_label"
    ui_kv "$(t "installer.ui.menu_telemetry")" "$tel_label"
    printf '\n'

    if [ ${#SELECTED_COMPOSITORS[@]} -eq 0 ]; then
        ui_msg error "$(t "installer.ui.error_no_compositor")"
        exit 1
    fi

    if [ "${FLUX_ASSUME_YES:-0}" = "1" ]; then
        return 0
    fi

    if [ -t 0 ]; then
        local reply=""
        printf '  %s❯%s %s ' "$C_ACCENT" "$RESET" "$(t_or "installer.ui.plain_confirm" "Continue with these settings? [Y/n]")"
        read -r reply || reply="n"
        case "${reply,,}" in
            ""|y|yes|s|si|sí) return 0 ;;
            *) exit 0 ;;
        esac
    fi

    ui_msg error "$(t_or "installer.ui.plain_noninteractive" "No interactive terminal found. Re-run with FLUX_ASSUME_YES=1 to install with the settings above.")"
    exit 1
}

run_installer_ui() {
    if [ "${FLUX_PLAIN_UI:-0}" = "1" ] || [ "${TERM:-}" = "dumb" ] || ! ui_has_tty; then
        run_plain_ui
        return 0
    fi

    local current_dm
    current_dm="$(detect_current_dm)"

    local comp_installed_pairs=""
    local comp pkg
    for comp in hyprland niri sway mango umbriel; do
        pkg="$(compositor_package_name "$comp")"
        if command -v "$comp" &>/dev/null || pm_is_installed "$pkg"; then
            comp_installed_pairs+="${comp}=1"$'\n'
        else
            comp_installed_pairs+="${comp}=0"$'\n'
        fi
    done

    local base_sddm_pkgs=(sddm qt6-declarative qt6-svg)
    local sddm_needs_weston=false
    if ! find_sddm_binary kwin_wayland >/dev/null && ! find_sddm_binary weston >/dev/null; then
        sddm_needs_weston=true
    fi

    local all_candidates=("${REQUIRED_PKGS[@]}" "${base_sddm_pkgs[@]}" "${PM_EXTRA_PKGS[@]}" "weston")
    for comp in hyprland niri sway mango umbriel; do
        all_candidates+=("$(compositor_package_name "$comp")")
    done
    local missing_raw
    missing_raw="$(pm_missing_pkgs "${all_candidates[@]}")"

    # Optional apps are checked on their own: an npm app is installed when its
    # command is, whatever pacman says.
    local optional_names=()
    mapfile -t optional_names < <(optional_catalog_checks)
    all_candidates+=("${optional_names[@]}" engram-bin nodejs npm)
    missing_raw+=$'\n'"$(optional_missing_checks; pm_missing_pkgs engram-bin nodejs npm)"

    local ctx_file res_file
    ctx_file="$(mktemp)"
    res_file="$(mktemp)"

    CTX_FILE="$ctx_file" \
    CTX_PROJECT_ROOT="$PROJECT_ROOT" \
    CTX_MODULES_DIR="$MODULES_DIR" \
    CTX_REPO_SLUG="$REPO_SLUG" \
    CTX_INSTALL_STATE="$INSTALL_STATE" \
    CTX_OLD_VERSION="$OLD_VERSION" \
    CTX_TARGET_VERSION="$TARGET_VERSION" \
    CTX_TARGET_COMMIT="$TARGET_COMMIT" \
    CTX_OLD_COMMIT="$OLD_COMMIT" \
    CTX_USER_NAME="$USER_NAME" \
    CTX_OS_NAME="$OS_NAME" \
    CTX_CPU_INFO="$CPU_INFO" \
    CTX_GPU_INFO="$GPU_INFO" \
    CTX_TELEMETRY_ID="$TELEMETRY_ID" \
    CTX_ENABLE_TELEMETRY="$ENABLE_TELEMETRY" \
    CTX_OPT_SDDM="$OPT_SDDM" \
    CTX_REPLACE_DM="$REPLACE_DM" \
    CTX_SDDM_WAYLAND="$SDDM_WAYLAND" \
    CTX_INSTALL_FULL_WALLPAPERS="$INSTALL_FULL_WALLPAPERS" \
    CTX_SELECTED_COMPOSITORS="$(printf '%s\n' "${SELECTED_COMPOSITORS[@]}")" \
    CTX_DETECTED_COMPOSITOR_LABEL="$DETECTED_COMPOSITOR_LABEL" \
    CTX_MULTIPLE_COMPOSITORS="$MULTIPLE_COMPOSITORS_DETECTED" \
    CTX_UNSUPPORTED_COMPOSITOR="$UNSUPPORTED_COMPOSITOR_DETECTED" \
    CTX_CURRENT_DM="$current_dm" \
    CTX_COMP_INSTALLED="$comp_installed_pairs" \
    CTX_REQUIRED_PKGS="$(printf '%s\n' "${REQUIRED_PKGS[@]}")" \
    CTX_PM_EXTRA_PKGS="$(printf '%s\n' "${PM_EXTRA_PKGS[@]}")" \
    CTX_OPTIONAL_SELECTED="$(printf '%s\n' "${OPTIONAL_PKGS[@]}")" \
    CTX_SDDM_PKGS="$(printf '%s\n' "${base_sddm_pkgs[@]}")" \
    CTX_SDDM_NEEDS_WESTON="$sddm_needs_weston" \
    CTX_ALL_CANDIDATES="$(printf '%s\n' "${all_candidates[@]}")" \
    CTX_MISSING_PKGS="$missing_raw" \
    python3 -c '
import json, os

def lines(name):
    return [x for x in os.environ.get(name, "").splitlines() if x]

def to_bool(name):
    return os.environ.get(name, "").lower() == "true"

missing = set(lines("CTX_MISSING_PKGS"))
pkg_status = {p: (p not in missing) for p in lines("CTX_ALL_CANDIDATES")}

comp_installed = {}
for item in lines("CTX_COMP_INSTALLED"):
    if "=" in item:
        k, v = item.split("=", 1)
        comp_installed[k] = (v == "1")

payload = {
    "project_root": os.environ["CTX_PROJECT_ROOT"],
    "modules_dir": os.environ["CTX_MODULES_DIR"],
    "repo_slug": os.environ["CTX_REPO_SLUG"],
    "install_state": os.environ["CTX_INSTALL_STATE"],
    "old_version": os.environ["CTX_OLD_VERSION"],
    "target_version": os.environ["CTX_TARGET_VERSION"],
    "target_commit": os.environ["CTX_TARGET_COMMIT"],
    "old_commit": os.environ["CTX_OLD_COMMIT"],
    "user_name": os.environ["CTX_USER_NAME"],
    "os_name": os.environ["CTX_OS_NAME"],
    "cpu_info": os.environ["CTX_CPU_INFO"],
    "gpu_info": os.environ["CTX_GPU_INFO"],
    "telemetry_id": os.environ["CTX_TELEMETRY_ID"],
    "enable_telemetry": to_bool("CTX_ENABLE_TELEMETRY"),
    "opt_sddm": to_bool("CTX_OPT_SDDM"),
    "replace_dm": to_bool("CTX_REPLACE_DM"),
    "sddm_wayland": to_bool("CTX_SDDM_WAYLAND"),
    "install_full_wallpapers": to_bool("CTX_INSTALL_FULL_WALLPAPERS"),
    "selected_compositors": lines("CTX_SELECTED_COMPOSITORS"),
    "detected_compositor_label": os.environ["CTX_DETECTED_COMPOSITOR_LABEL"],
    "multiple_compositors_detected": to_bool("CTX_MULTIPLE_COMPOSITORS"),
    "unsupported_compositor_detected": to_bool("CTX_UNSUPPORTED_COMPOSITOR"),
    "current_dm": os.environ["CTX_CURRENT_DM"],
    "compositor_installed": comp_installed,
    "required_pkgs": lines("CTX_REQUIRED_PKGS"),
    "pm_extra_pkgs": lines("CTX_PM_EXTRA_PKGS"),
    "optional_selected": lines("CTX_OPTIONAL_SELECTED"),
    "sddm_pkgs": lines("CTX_SDDM_PKGS"),
    "sddm_needs_weston": to_bool("CTX_SDDM_NEEDS_WESTON"),
    "package_installed": pkg_status,
}

with open(os.environ["CTX_FILE"], "w", encoding="utf-8") as fh:
    json.dump(payload, fh)
'

    local tui_status=0
    python3 "$INSTALL_DIR/tui.py" --context "$ctx_file" --result "$res_file" || tui_status=$?

    if [ "$tui_status" -eq "$TUI_NO_TERMINAL" ]; then
        rm -f "$ctx_file" "$res_file"
        run_plain_ui
        return 0
    fi

    local action="exit"
    if [ -s "$res_file" ]; then
        action="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1])).get("action", "exit"))' "$res_file" 2>/dev/null || echo "exit")"
    fi

    rm -f "$ctx_file" "$res_file"
    TUI_HANDLED=true

    if [ "$tui_status" -ne 0 ]; then
        exit "$tui_status"
    fi

    if [ "$action" = "reboot" ] && [ "${FLUX_CHROOT:-0}" != 1 ]; then
        # SDDM is already enabled for the boot that follows.
        clear_display_manager_pending
        sudo reboot now
    fi
    finish_display_manager_setup
}

draw_completion_screen() {
    local target_ver="$1"
    local target_commit="$2"
    cleanup_terminal

    printf '\n  %s   %s✓%s %s%s%s\n' "$(ui_gradient "$FLUX_MARK_TOP")" "$C_OK" "$RESET" "$BOLD" "$(t "installer.ui.complete_title_install")" "$RESET"
    printf '  %s   %s◆%s %s\n\n' "$(ui_gradient "$FLUX_MARK_BOT")" "$C_ACCENT" "$RESET" "$(ui_os_label)"
    ui_rule
    printf '  %s%s%s\n' "$C_OK" "$(t "installer.ui.installed_success" "ver=$target_ver" "commit=$target_commit")" "$RESET"

    if [ ${#FAILED_PKGS[@]} -gt 0 ]; then
        printf '\n'
        ui_msg warn "$(t "installer.ui.failed_packages")"
        printf '    %s%s%s\n' "$C_WARN" "$(IFS=, ; echo "${FAILED_PKGS[*]}" | sed 's/,/, /g')" "$RESET"
    fi

    local comps_label="" comp
    for comp in "${SELECTED_COMPOSITORS[@]}"; do
        comps_label="${comps_label:+$comps_label, }$(compositor_display_name "$comp")"
    done

    printf '\n  %s%s%s\n' "$BOLD" "$(t_or "installer.ui.next_steps" "Next steps")" "$RESET"
    if kernel_update_pending; then
        printf '  %s›%s %s\n' "$C_WARN" "$RESET" "$(t_or "installer.ui.next_reboot_kernel" "The kernel was updated. Restart the computer so Bluetooth keyboards and mice work.")"
    fi
    printf '  %s›%s %s\n' "$C_ACCENT" "$RESET" "$(t "installer.ui.restart_prompt")"
    if [ -n "$comps_label" ]; then
        printf '  %s›%s %s\n' "$C_ACCENT" "$RESET" "$(t_or "installer.ui.next_login" "Log out and choose {compositor} on the login screen." "compositor=$comps_label")"
    fi
    printf '  %s›%s %s\n' "$C_ACCENT" "$RESET" "$(t_or "installer.ui.next_cli" "Control the shell from a terminal with fluxsh --help.")"
    printf '  %s›%s %s\n\n' "$C_ACCENT" "$RESET" "$(t "installer.ui.self_update_hint")"
}
