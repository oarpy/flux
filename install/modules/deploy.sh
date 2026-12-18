#!/usr/bin/env bash

EXTRA_CONFIGS=(
    "kitty"
)

get_wallpaper_dir() {
    local settings="${XDG_CONFIG_HOME:-$HOME/.config}/flux/settings.json"
    local saved=""
    if [ -s "$settings" ] && command -v jq &>/dev/null; then
        saved="$(jq -r '[.wallpaperDir, .wallpaper_dir] | map(select(type == "string" and length > 0)) | .[0] // ""' "$settings" 2>/dev/null || true)"
    fi
    if [ -n "$saved" ]; then
        echo "$saved"
        return 0
    fi

    local user_pics=""
    if [ -f "$HOME/.config/user-dirs.dirs" ]; then
        user_pics=$(grep '^XDG_PICTURES_DIR' "$HOME/.config/user-dirs.dirs" 2>/dev/null | cut -d= -f2 | tr -d '"' | sed "s|\$HOME|$HOME|g")
    fi
    if [[ -z "$user_pics" || "$user_pics" == "$HOME" ]]; then
        if command -v xdg-user-dir &>/dev/null; then
            user_pics="$(xdg-user-dir PICTURES 2>/dev/null || true)"
        fi
    fi
    if [[ -z "$user_pics" || "$user_pics" == "$HOME" ]]; then
        user_pics="$HOME/Pictures"
    fi
    user_pics="${user_pics%/}"
    echo "$user_pics/Wallpapers"
}

# The installer no longer ships a wallpaper pack: it downloads one 4K wallpaper
# from Wallhalla so the first session has a background, and the rest are picked
# from the Wallhalla tab of the wallpaper picker.
WALLHALLA_URL="${WALLHALLA_URL:-https://wallhalla.com}"

wallpapers_dir_has_images() {
    local dir="$1"
    [ -n "$(find "$dir" -maxdepth 1 -type f \( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.gif" -o -iname "*.webp" \) -print -quit 2>/dev/null)" ]
}

wallhalla_catalogue_json() {
    curl -fsSL --connect-timeout 15 --retry 3 -A "flux-installer" "$WALLHALLA_URL/api/catalogue/$1?limit=50"
}

wallhalla_download_file() {
    local url="$1" dest="$2"
    curl -fL# --connect-timeout 15 --speed-limit 1024 --speed-time 30 --retry 3 -A "flux-installer" "$url" -o "$dest"
}

# Reads a catalogue page on stdin and prints one random 16:9 wallpaper of at
# least 3840x2160 as "uuid<TAB>width<TAB>height<TAB>slug<TAB>ext". Items with a
# named license (e.g. CC-BY) are skipped because they need attribution.
wallhalla_pick_4k() {
    jq -r '
        [.items[]?
            | select(.license == null)
            | select((.uuid // "") | test("^[0-9a-f-]{36}$"))
            | select((.width // 0) >= 3840 and (.height // 0) >= 2160 and (.width * 9) == (.height * 16))]
        | .[]
        | ((.title // "") | ascii_downcase | gsub("[^a-z0-9]+"; "-") | gsub("^-+|-+$"; "")) as $slug
        | ((.original.ext // "") | ascii_downcase) as $ext
        | [.uuid, (.width | tostring), (.height | tostring),
           (if $slug == "" then "wallhalla-" + .uuid[0:8] else $slug end),
           (if ($ext | test("^(png|jpg|jpeg|webp)$")) then $ext else "png" end)]
        | @tsv
    ' 2>/dev/null | shuf -n 1
}

wallpaper_file_is_image() {
    local head
    head="$(od -An -tx1 -N12 "$1" 2>/dev/null | tr -d ' \n')"
    case "$head" in
        ffd8ff*|89504e470d0a1a0a*|52494646????????57454250) return 0 ;;
    esac
    return 1
}

install_wallpapers() {
    local wallpaper_dir
    wallpaper_dir=$(get_wallpaper_dir)
    mkdir -p "$wallpaper_dir"

    local cache="${XDG_CACHE_HOME:-$HOME/.cache}"
    rm -rf "$cache/flux-wallpapers"

    if wallpapers_dir_has_images "$wallpaper_dir"; then
        echo -e "\e[32m  $(t "installer.wallpapers.already_present")\e[0m"
        return 0
    fi

    echo -e "\n\e[36m[ INFO ]\e[0m $(t "installer.wallpapers.downloading")"

    local pick="" section json
    for section in best recent; do
        json="$(wallhalla_catalogue_json "$section" 2>/dev/null || true)"
        [ -n "$json" ] || continue
        pick="$(wallhalla_pick_4k <<< "$json" || true)"
        [ -n "$pick" ] && break
    done

    local uuid="" width="" height="" slug="" ext=""
    if [ -n "$pick" ]; then
        IFS=$'\t' read -r uuid width height slug ext <<< "$pick"
    fi
    case "$ext" in
        png|jpg|jpeg|webp) ;;
        *) ext="png" ;;
    esac
    [[ "$slug" =~ ^[a-z0-9-]+$ ]] || slug="wallhalla-${uuid:0:8}"

    local work="" name="$slug.$ext" ok=false
    if [ -n "$uuid" ]; then
        mkdir -p "$cache"
        work="$(mktemp -d "$cache/flux-wallpapers.XXXXXX")"
        if wallhalla_download_file "$WALLHALLA_URL/api/wallpapers/uuid/$uuid/download?w=$width&h=$height" "$work/$name" \
            && wallpaper_file_is_image "$work/$name" \
            && { mv -f "$work/$name" "$wallpaper_dir/$name" 2>/dev/null || cp "$work/$name" "$wallpaper_dir/$name" 2>/dev/null; }; then
            ok=true
        fi
        rm -rf "$work"
    fi

    if [ "$ok" = true ]; then
        echo -e "\e[32m[ OK ]\e[0m $(t "installer.wallpapers.installed" "name=$name")"
    else
        echo -e "\e[33m[ WARN ]\e[0m $(t "installer.wallpapers.download_failed")"
    fi
    return 0
}

resolve_sddm_backend() {
    local requested_wayland="${1:-false}"
    local wayland_cmd="" bin

    if bin="$(find_sddm_binary weston)"; then
        wayland_cmd="$bin --shell=kiosk"
    elif bin="$(find_sddm_binary kwin_wayland)"; then
        wayland_cmd="$bin --no-global-shortcuts --no-lockscreen --locale1"
    fi

    local has_xorg=false
    if sddm_has_xorg; then
        has_xorg=true
    fi

    if [ "$requested_wayland" = true ]; then
        if [ -n "$wayland_cmd" ]; then
            printf 'wayland\n%s\n' "$wayland_cmd"
            return 0
        elif [ "$has_xorg" = true ]; then
            echo -e "  \e[33m[ WARN ]\e[0m $(t "installer.deploy.sddm_no_wayland_compositor")" >&2
            echo "x11"
            return 0
        fi
    else
        if [ "$has_xorg" = true ]; then
            echo "x11"
            return 0
        elif [ -n "$wayland_cmd" ]; then
            echo -e "  \e[33m[ WARN ]\e[0m $(t "installer.deploy.sddm_no_xorg" "compositor=${wayland_cmd%% *}")" >&2
            printf 'wayland\n%s\n' "$wayland_cmd"
            return 0
        fi
    fi

    echo -e "  \e[31m[ ERROR ]\e[0m $(t "installer.deploy.sddm_no_backend")" >&2
    return 1
}

setup_sddm() {
    local project_root="$1"
    local install_state="${2:-$INSTALL_STATE}"
    local is_reinstall="${3:-$IS_REINSTALL}"

    if [ "$OPT_SDDM" != true ]; then
        return 0
    fi

    local sddm_display_server=""
    local sddm_compositor_cmd=""
    local backend_output=""
    if ! backend_output=$(resolve_sddm_backend "$SDDM_WAYLAND"); then
        echo -e "  \e[33m[ WARN ]\e[0m $(t "installer.deploy.sddm_skipped")" >&2
        return 0
    fi

    {
        read -r sddm_display_server
        read -r sddm_compositor_cmd || true
    } <<< "$backend_output"

    local is_update=false
    if [[ "$install_state" == "current" && "$is_reinstall" != "true" ]]; then
        is_update=true
    fi

    local init_sys="generic"
    if declare -f detect_init_system >/dev/null; then
        init_sys=$(detect_init_system)
    fi

    echo -e "\n\e[36m[ INFO ]\e[0m $(t "installer.deploy.configuring_sddm")"

    if [ "$is_update" != true ] && [ "$REPLACE_DM" = true ]; then
        local dms=("gdm" "gdm3" "lightdm" "lxdm" "lxdm-gtk3" "ly" "greetd" "emptty")
        for dm in "${dms[@]}"; do
            # Off at the next boot, but left running: stopping it now would
            # end the session this installer may be running in.
            if declare -f disable_display_manager_at_boot >/dev/null; then
                disable_display_manager_at_boot "$dm" "$init_sys"
            fi
            if pm_is_installed "$dm"; then
                echo "  $(t "installer.deploy.disabling_dm" "dm=$dm")"
                pm_remove_pkg "$dm"
            fi
        done
    fi

    sudo rm -rf /usr/share/sddm/themes/matugen-minimal
    sudo rm -rf /usr/share/sddm/themes/material-you
    sudo rm -f /etc/sddm.conf.d/*matugen*.conf
    sudo rm -f /etc/sddm.conf.d/*material-you*.conf

    if [ "$is_update" != true ] && [ -f /etc/sddm.conf ]; then
        sudo cp -a /etc/sddm.conf "/etc/sddm.conf.backup.$(date +%Y%m%d_%H%M%S)" 2>/dev/null || true
        sudo rm -f /etc/sddm.conf
    fi

    local sddm_theme_src="$project_root/config/sddm/themes/material-you"
    local sddm_theme_dest="/usr/share/sddm/themes/material-you"

    if [ -d "$sddm_theme_src" ]; then
        sudo mkdir -p "$sddm_theme_dest"
        sudo cp -r "$sddm_theme_src/." "$sddm_theme_dest/"
        sudo chmod -R 755 "$sddm_theme_dest"
        if [ -d "$sddm_theme_src/font" ]; then
            sudo mkdir -p /usr/share/fonts/TTF
            sudo cp -r "$sddm_theme_src/font/"*.ttf /usr/share/fonts/TTF/ 2>/dev/null || true
            sudo fc-cache /usr/share/fonts/TTF >/dev/null 2>&1 || fc-cache /usr/share/fonts/TTF >/dev/null 2>&1 || true
        fi
    fi

    # The greeter cannot read the user's home, so Flux copies its wallpaper and
    # palette into a folder the user owns and everyone can read (sddm_sync.py).
    # SDDM reads theme.conf.user over theme.conf, and that file lives there.
    local sddm_sync_dir="/var/lib/flux/sddm"
    sudo install -d -m 755 "${sddm_sync_dir%/*}"
    sudo install -d -m 755 -o "$(id -un)" "$sddm_sync_dir"
    if [ -d "$sddm_theme_dest" ]; then
        sudo ln -sfn "$sddm_sync_dir/theme.conf.user" "$sddm_theme_dest/theme.conf.user"
    fi

    sudo mkdir -p /etc/sddm.conf.d

    if [ "$sddm_display_server" = "wayland" ]; then
        cat <<EOF | sudo tee /etc/sddm.conf.d/10-material-you.conf > /dev/null
[Theme]
Current=material-you
ThemeDir=/usr/share/sddm/themes

[General]
DisplayServer=wayland
GreeterEnvironment=QT_WAYLAND_DISABLE_WINDOWDECORATION=1
InputMethod=

[Wayland]
CompositorCommand=$sddm_compositor_cmd
EOF
    else
        cat <<EOF | sudo tee /etc/sddm.conf.d/10-material-you.conf > /dev/null
[Theme]
Current=material-you
ThemeDir=/usr/share/sddm/themes

[General]
DisplayServer=x11
InputMethod=
EOF
    fi

    # Enabled for the next boot only. Starting it now would take over the
    # screen mid-install; finish_display_manager_setup starts it at the end.
    enable_display_manager_at_boot "sddm" "$init_sys"

    echo -e "  \e[32m$(t "installer.deploy.sddm_success")\e[0m"
}

# seed_sddm_login <project_root>: on a new install the login screen shows the
# wallpaper Flux will start on from the very first boot. Picks the newest
# image in the wallpaper folder (the one install_wallpapers just downloaded),
# derives the palette the way the shell does, hands both to the login screen
# and records the image so the first session starts on it too.
seed_sddm_login() {
    local project_root="$1"
    [ "${OPT_SDDM:-false}" = true ] || return 0
    if [[ "${INSTALL_STATE:-}" == "current" && "${IS_REINSTALL:-false}" != "true" ]]; then
        return 0
    fi

    local wallpaper_dir image
    wallpaper_dir="$(get_wallpaper_dir)"
    image="$(find "$wallpaper_dir" -maxdepth 1 -type f \( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.webp" \) -printf '%T@ %p\n' 2>/dev/null \
        | sort -rn | head -n 1 | cut -d' ' -f2-)"
    [ -n "$image" ] || return 0

    local src="${XDG_DATA_HOME:-$HOME/.local/share}/flux/current/src"
    [ -f "$src/scripts/theming/sddm_sync.py" ] || src="$project_root/src"
    local state_dir="${QS_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/flux}"
    local palette="$state_dir/matugen/palette.json"
    local settings="${XDG_CONFIG_HOME:-$HOME/.config}/flux/settings.json"
    local mode="dark" scheme="scheme-tonal-spot" use_matugen="true"
    if [ -s "$settings" ] && command -v jq >/dev/null 2>&1; then
        mode="$(jq -r '.theme.mode // "dark"' "$settings" 2>/dev/null || echo dark)"
        scheme="$(jq -r '.theme.schemeType // "scheme-tonal-spot"' "$settings" 2>/dev/null || echo scheme-tonal-spot)"
        use_matugen="$(jq -r 'if .theme.matugen == false then "false" else "true" end' "$settings" 2>/dev/null || echo true)"
    fi
    case "$mode" in dark|light) ;; *) mode="dark" ;; esac

    mkdir -p "$state_dir/matugen"
    if [ "$use_matugen" = true ]; then
        QS_STATE_DIR="$state_dir" python3 "$src/scripts/theming/matugen_generate.py" \
            "$image" "$mode" "$scheme" "$src/assets/matugen/config.toml" "$palette" "$state_dir" >/dev/null 2>&1 || true
    fi
    python3 "$src/scripts/theming/sddm_sync.py" "$image" "$palette" "$mode" >/dev/null 2>&1 || true
    printf '%s' "$image" > "$state_dir/first_wallpaper"
}

setup_pam_service() {
    local pam_dir="/etc/pam.d"
    local target="$pam_dir/flux"
    local base=""

    [ -d "$pam_dir" ] || return 0

    for candidate in system-auth login; do
        if [ -f "$pam_dir/$candidate" ]; then
            base="$candidate"
            break
        fi
    done
    [ -n "$base" ] || return 0

    local content=""
    if ! grep -qs "pam_fprintd" "$pam_dir/$base"; then
        content+="-auth       sufficient   pam_fprintd.so"$'\n'
    fi
    content+="auth        include      $base"$'\n'
    content+="account     include      $base"$'\n'

    if [ -f "$target" ] && [ "$(cat "$target" 2>/dev/null)" = "${content%$'\n'}" ]; then
        return 0
    fi

    printf '%s' "$content" | sudo tee "$target" >/dev/null 2>&1 || true
    sudo chmod 644 "$target" 2>/dev/null || true
}

remove_settings_desktop_entry() {
    local data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
    local apps_dir="$data_home/applications"
    local icons_dir="$data_home/icons/hicolor"

    if [ -f "$apps_dir/flux-settings.desktop" ]; then
        rm -f "$apps_dir/flux-settings.desktop"
        if command -v update-desktop-database >/dev/null 2>&1; then
            update-desktop-database "$apps_dir" >/dev/null 2>&1 || true
        fi
    fi

    if [ -f "$icons_dir/scalable/apps/flux-settings.svg" ]; then
        rm -f "$icons_dir/scalable/apps/flux-settings.svg"
        if command -v gtk-update-icon-cache >/dev/null 2>&1; then
            gtk-update-icon-cache -qf "$icons_dir" >/dev/null 2>&1 || true
        fi
    fi
}

ensure_bin_symlink() {
    local link_path="$1"
    local target="$2"
    local use_sudo="${3:-0}"

    if [ -L "$link_path" ] && [ "$(readlink "$link_path" 2>/dev/null || true)" = "$target" ]; then
        return 0
    fi

    if [ "$use_sudo" = "1" ]; then
        sudo mkdir -p "$(dirname "$link_path")" 2>/dev/null || true
        sudo ln -sfn "$target" "$link_path"
    else
        mkdir -p "$(dirname "$link_path")"
        ln -sfn "$target" "$link_path"
    fi
}

copy_config_tree() {
    local src_dir="${1%/}"
    local target_dir="${2%/}"

    local src_sub rel_sub dest_sub
    while IFS= read -r -d '' src_sub; do
        rel_sub="${src_sub#$src_dir/}"
        dest_sub="$target_dir/$rel_sub"
        if [ -L "$dest_sub" ]; then
            if [ ! -d "$dest_sub" ] || [ ! -w "$dest_sub" ]; then
                rm -f "$dest_sub"
                mkdir -p "$dest_sub"
            fi
        elif [ -e "$dest_sub" ] && [ ! -d "$dest_sub" ]; then
            rm -f "$dest_sub"
            mkdir -p "$dest_sub"
        else
            mkdir -p "$dest_sub"
        fi
    done < <(find -H "$src_dir" -mindepth 1 -type d -print0)

    local src_file rel_file dest_file
    while IFS= read -r -d '' src_file; do
        rel_file="${src_file#$src_dir/}"
        dest_file="$target_dir/$rel_file"
        if [ -d "$dest_file" ] && [ ! -L "$dest_file" ]; then
            rm -rf "$dest_file"
        fi
        cp -P --remove-destination "$src_file" "$dest_file"
    done < <(find -H "$src_dir" -mindepth 1 \( -type f -o -type l \) -print0)
}

deploy_extra_config() {
    local src_cfg="${1%/}"
    local dest_cfg="${2%/}"

    if [ -d "$src_cfg" ]; then
        if [ -L "$dest_cfg" ]; then
            if [ ! -d "$dest_cfg" ] || [ ! -w "$dest_cfg" ]; then
                rm -f "$dest_cfg"
                mkdir -p "$dest_cfg"
            fi
        elif [ -e "$dest_cfg" ] && [ ! -d "$dest_cfg" ]; then
            rm -f "$dest_cfg"
            mkdir -p "$dest_cfg"
        else
            mkdir -p "$dest_cfg"
        fi
        copy_config_tree "$src_cfg" "$dest_cfg"
    elif [ -f "$src_cfg" ]; then
        mkdir -p "$(dirname "$dest_cfg")"
        if [ -d "$dest_cfg" ] && [ ! -L "$dest_cfg" ]; then
            rm -rf "$dest_cfg"
        fi
        cp -P --remove-destination "$src_cfg" "$dest_cfg"
    fi
}

# The user's own file in each compositor config, loaded last by its main
# config. flux ships an empty one and never replaces it once it is there.
USER_CONFIG_FILES=(config/user.lua config/user.kdl configDir/user config/user.conf config/user.toml)

deploy_compositor_config() {
    local src_dir="${1%/}"
    local target_dir="${2%/}"
    local backup_dir="${3%/}"

    if [ -d "$target_dir" ] && [ -n "$(ls -A "$target_dir" 2>/dev/null)" ]; then
        mkdir -p "$backup_dir"
        cp -a "$target_dir/." "$backup_dir/" 2>/dev/null || true
        chmod -R u+w "$backup_dir" 2>/dev/null || true
    elif [ -f "$target_dir" ]; then
        mkdir -p "$backup_dir"
        cp -aL "$target_dir" "$backup_dir/" 2>/dev/null || true
        chmod -R u+w "$backup_dir" 2>/dev/null || true
    fi

    local is_symlink_root=false
    if [ -L "$target_dir" ]; then
        if [ -d "$target_dir" ] && [ -w "$target_dir" ]; then
            is_symlink_root=true
        else
            rm -f "$target_dir"
        fi
    elif [ -e "$target_dir" ] && [ ! -d "$target_dir" ]; then
        rm -f "$target_dir"
    fi

    if [ "$is_symlink_root" != true ]; then
        mkdir -p "$target_dir"
    fi

    # Set the user's own files aside: the copy below would write the shipped
    # empty ones over them, also through a linked config/ folder.
    local kept_dir user_rel
    kept_dir="$(mktemp -d)"
    for user_rel in "${USER_CONFIG_FILES[@]}"; do
        if [ -e "$src_dir/$user_rel" ] && { [ -f "$target_dir/$user_rel" ] || [ -L "$target_dir/$user_rel" ]; }; then
            mkdir -p "$kept_dir/$(dirname "$user_rel")"
            cp -P "$target_dir/$user_rel" "$kept_dir/$user_rel"
        fi
    done

    copy_config_tree "$src_dir" "$target_dir"

    if [ "$is_symlink_root" != true ]; then
        local dest_file rel_path
        while IFS= read -r -d '' dest_file; do
            rel_path="${dest_file#$target_dir/}"
            if [ ! -e "$src_dir/$rel_path" ] && [ ! -L "$src_dir/$rel_path" ]; then
                rm -f "$dest_file"
            fi
        done < <(find "$target_dir" -mindepth 1 \( -type f -o -type l \) -print0)

        find "$target_dir" -mindepth 1 -depth -type d -empty -delete 2>/dev/null || true
    fi

    for user_rel in "${USER_CONFIG_FILES[@]}"; do
        if [ -f "$kept_dir/$user_rel" ] || [ -L "$kept_dir/$user_rel" ]; then
            cp -P --remove-destination "$kept_dir/$user_rel" "$target_dir/$user_rel"
        fi
    done
    rm -rf "$kept_dir"
}

deploy_package() {
    local REPO_ROOT="$1"
    local OLD_COMMIT="$2"
    local NEW_COMMIT="$3"
    local IS_REINSTALL="$4"
    local INSTALL_STATE="$5"
    shift 5
    local COMPOSITORS=("$@")

    local TARGET_BASE="${XDG_DATA_HOME:-$HOME/.local/share}/flux"
    local CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
    CONFIG_HOME="${CONFIG_HOME%/}"
    local STATE_DIR="${QS_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/flux}"
    local BIN_DIR="$HOME/.local/bin"
    local SYS_BIN="${FLUX_SYSTEM_PREFIX:-/usr/local}/bin"

    local is_update=false
    if [[ "$INSTALL_STATE" == "current" && "$IS_REINSTALL" != "true" ]]; then
        is_update=true
    fi

    local target_ver
    target_ver="${TARGET_VERSION:-$(cat "$REPO_ROOT/version.txt" 2>/dev/null | xargs)}"
    [ -n "$target_ver" ] || target_ver="0.1.0"

    local libexec_dir
    libexec_dir="$(daemon_libexec_dir)"

    local deploy_args=(
        deploy-local
        --root "$REPO_ROOT"
        --version "$target_ver"
        --commit "$NEW_COMMIT"
        --libexec "$libexec_dir"
        --base "$TARGET_BASE"
        --state "$STATE_DIR"
        --wait-message "$(t "installer.deploy.waiting_lock")"
        --activate
    )
    if [[ "$INSTALL_STATE" == "fresh" ]]; then
        deploy_args+=(--fresh)
    fi

    python3 -I "$REPO_ROOT/src/scripts/update/engine.py" "${deploy_args[@]}" >/dev/null

    if [ "$is_update" != "true" ]; then
        for cfg in "${EXTRA_CONFIGS[@]}"; do
            deploy_extra_config "$REPO_ROOT/config/$cfg" "$CONFIG_HOME/$cfg"
        done

        for comp in "${COMPOSITORS[@]}"; do
            local target_config_name
            case "$comp" in
                hyprland) target_config_name="hypr" ;;
                niri) target_config_name="niri" ;;
                sway) target_config_name="sway" ;;
                *) target_config_name="$comp" ;;
            esac

            local TARGET_CONFIG_DIR="$CONFIG_HOME/$target_config_name"
            local BACKUP_BASE="$CONFIG_HOME/${target_config_name}_backup"
            local BACKUP_DIR="$BACKUP_BASE/backup_$(date +%Y%m%d_%H%M%S)"

            local SRC_COMP_DIR=""
            if [ -d "$REPO_ROOT/compositors/$comp" ] && [ "$(ls -A "$REPO_ROOT/compositors/$comp" 2>/dev/null)" ]; then
                SRC_COMP_DIR="$REPO_ROOT/compositors/$comp"
            elif [ -d "$REPO_ROOT/compositor/$comp" ] && [ "$(ls -A "$REPO_ROOT/compositor/$comp" 2>/dev/null)" ]; then
                SRC_COMP_DIR="$REPO_ROOT/compositor/$comp"
            fi

            if [ -n "$SRC_COMP_DIR" ]; then
                deploy_compositor_config "$SRC_COMP_DIR" "$TARGET_CONFIG_DIR" "$BACKUP_DIR"
            fi
        done

        # The configs just copied carry empty user-keybinds files: write the
        # user's own shortcuts (~/.config/flux/keybinds.json) back into them.
        if [ -f "$REPO_ROOT/src/scripts/keybinds/keybinds.py" ]; then
            FLUX_KEYBINDS_NO_RELOAD=1 XDG_CONFIG_HOME="$CONFIG_HOME" \
                python3 -I "$REPO_ROOT/src/scripts/keybinds/keybinds.py" apply --compositor all >/dev/null 2>&1 || true
        fi
    fi

    local pair name rel target links_failed=false
    for pair in \
        "fluxsh:bin/fluxsh" \
        "fluxd:bin/fluxd" \
        "flux-core:libexec/flux-core" \
        "flux-audio:libexec/flux-audio" \
        "flux-gamma:libexec/flux-gamma" \
        "flux-todo:libexec/flux-todo"
    do
        name="${pair%%:*}"
        rel="${pair#*:}"
        target="$TARGET_BASE/current/$rel"
        ensure_bin_symlink "$BIN_DIR/$name" "$target" 0
        if ! ensure_bin_symlink "$SYS_BIN/$name" "$target" 1 2>/dev/null; then
            links_failed=true
        fi
    done
    if [ "$links_failed" = true ]; then
        echo -e "\e[33m[ WARN ]\e[0m $(t "installer.deploy.links_failed" "dir=$SYS_BIN")"
        FAILED_PKGS+=("flux-links")
    fi

    hash -r
    restart_daemon_if_running flux-core '(^|/)flux-core$' quit
    restart_daemon_if_running flux-audio '(^|/)flux-audio daemon$' ctl quit

    remove_settings_desktop_entry

    setup_pam_service
}
