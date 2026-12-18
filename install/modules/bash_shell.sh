#!/usr/bin/env bash
# Every Flux install sets up Bash with oh-my-bash and ble.sh, which brings
# zsh-style autosuggestions (the rest of a past command, in grey, taken with
# → or End), syntax highlighting and a better completion menu.
#
#   - Both live in the user's home (~/.oh-my-bash and
#     $XDG_DATA_HOME/blesh), so they update themselves without sudo:
#     upgrade_oh_my_bash and ble-update. One already there is kept as is.
#   - ~/.bashrc gets one marked block that loads them. It is written once and
#     then left alone, so the user can edit it or delete it to turn both off.
#     A .bashrc that already loads oh-my-bash or ble.sh gets no block.
#   - The Flux prompt (app theme "bash") stays the prompt: the block sets
#     OSH_THEME="" and goes before Flux's theme block when one is there
#     (flux-prompt.sh steps aside only for an oh-my-bash theme).
#
# Nothing here stops the install; a step that fails is listed in the summary
# as bash:<step>. Uninstalling removes the block and keeps both folders.

BASH_SHELL_OMB_REPO="${FLUX_OMB_REPO:-https://github.com/ohmybash/oh-my-bash.git}"
BASH_SHELL_BLESH_URL="${FLUX_BLESH_URL:-https://github.com/akinomyoga/ble.sh/releases/download/nightly/ble-nightly.tar.xz}"
BASH_SHELL_BEGIN="# >>> flux bash >>>"
BASH_SHELL_END="# <<< flux bash <<<"

bash_shell_omb_dir() {
    printf '%s/.oh-my-bash' "$HOME"
}

bash_shell_blesh_dir() {
    printf '%s/blesh' "${XDG_DATA_HOME:-$HOME/.local/share}"
}

install_oh_my_bash() {
    local dir
    dir="$(bash_shell_omb_dir)"
    [ -f "$dir/oh-my-bash.sh" ] && return 0
    # a folder of the same name that isn't oh-my-bash is not ours to replace
    [ -e "$dir" ] && [ -n "$(ls -A "$dir" 2>/dev/null)" ] && return 1
    rm -rf "$dir"
    git clone --quiet --depth=1 "$BASH_SHELL_OMB_REPO" "$dir" >/dev/null 2>&1 && [ -f "$dir/oh-my-bash.sh" ] && return 0
    rm -rf "$dir"
    return 1
}

# The nightly release is ble.sh already built: no make or gawk needed.
install_blesh() {
    local data_home="${XDG_DATA_HOME:-$HOME/.local/share}" work code=1
    [ -f "$(bash_shell_blesh_dir)/ble.sh" ] && return 0
    work="$(mktemp -d)" || return 1
    if curl -fsSL --connect-timeout 15 --retry 3 -o "$work/ble.tar.xz" "$BASH_SHELL_BLESH_URL" \
        && tar -xJf "$work/ble.tar.xz" -C "$work" \
        && [ -f "$work/ble-nightly/ble.sh" ]; then
        mkdir -p "$data_home"
        bash "$work/ble-nightly/ble.sh" --install "$data_home" >/dev/null 2>&1 \
            && [ -f "$(bash_shell_blesh_dir)/ble.sh" ] && code=0
    fi
    rm -rf "$work"
    return "$code"
}

bash_shell_block() {
    cat <<'EOF'
# >>> flux bash >>>
# oh-my-bash, plus ble.sh for zsh-style autosuggestions: → or End takes the
# suggestion, Ctrl+→ or Alt+f one word of it. Set up by the Flux installer,
# which never rewrites this block: change it freely, or delete it.
export OSH="$HOME/.oh-my-bash"
# Empty, so Flux draws the prompt in the wallpaper's colors. Name a theme
# from $OSH/themes to use that one instead.
OSH_THEME=""
OMB_USE_SUDO=false
completions=(git ssh system)
aliases=(general)
plugins=(git bashmarks sudo)
[[ $- == *i* && -f $OSH/oh-my-bash.sh ]] && source "$OSH/oh-my-bash.sh"
if [[ $- == *i* && -f ${XDG_DATA_HOME:-$HOME/.local/share}/blesh/ble.sh ]]; then
  source -- "${XDG_DATA_HOME:-$HOME/.local/share}/blesh/ble.sh"
  # ble.sh doesn't load in every shell (bash -ic, a dumb terminal)
  if [[ ${BLE_VERSION-} ]]; then
    bleopt complete_auto_history=1 complete_auto_delay=50
    ble-face -s auto_complete fg=242
  fi
fi
# <<< flux bash <<<
EOF
}

# Adds the block to ~/.bashrc, before Flux's theme block if there is one.
# Returns 3 when the file already loads oh-my-bash or ble.sh by itself.
bashrc_add_flux_block() {
    local rc="$HOME/.bashrc" tmp
    if [ ! -f "$rc" ]; then
        { printf '# If not running interactively, don'\''t do anything\n[[ $- != *i* ]] && return\n\n'; bash_shell_block; } > "$rc" || return 1
        return 0
    fi
    grep -qF "$BASH_SHELL_BEGIN" "$rc" && return 0
    grep -qE 'oh-my-bash\.sh|blesh/ble\.sh' "$rc" && return 3
    tmp="$(mktemp)" || return 1
    if grep -qF '>>> flux theme >>>' "$rc"; then
        awk -v block="$(bash_shell_block)" '
            !done && index($0, ">>> flux theme >>>") { print block; print ""; done = 1 }
            { print }
        ' "$rc" > "$tmp"
    else
        { cat "$rc"; [ -n "$(tail -c1 "$rc")" ] && echo; echo; bash_shell_block; } > "$tmp"
    fi
    # cat > keeps the file's owner, mode and a symlinked .bashrc
    cat "$tmp" > "$rc" && rm -f "$tmp" && return 0
    rm -f "$tmp"
    return 1
}

bashrc_remove_flux_block() {
    local rc="$HOME/.bashrc" tmp
    [ -f "$rc" ] && grep -qF "$BASH_SHELL_BEGIN" "$rc" || return 0
    tmp="$(mktemp)" || return 1
    awk -v b="$BASH_SHELL_BEGIN" -v e="$BASH_SHELL_END" '
        $0 == b { skip = 1; next }
        skip && $0 == e { skip = 0; drop_blank = 1; next }
        skip { next }
        drop_blank && $0 == "" { drop_blank = 0; next }
        { drop_blank = 0; print }
    ' "$rc" > "$tmp" && cat "$tmp" > "$rc"
    rm -f "$tmp"
}

setup_bash_shell() {
    local code
    command -v bash >/dev/null 2>&1 || return 0

    echo -e "\n\e[36m[ INFO ]\e[0m $(t_or "installer.bash.setting_up" "Setting up Bash with oh-my-bash and autosuggestions...")"
    if ! install_oh_my_bash; then
        echo -e "\e[33m[ WARN ]\e[0m $(t_or "installer.bash.omb_failed" "Could not install oh-my-bash.")"
        FAILED_PKGS+=("bash:oh-my-bash")
    fi
    if ! install_blesh; then
        echo -e "\e[33m[ WARN ]\e[0m $(t_or "installer.bash.blesh_failed" "Could not install ble.sh: Bash has no autosuggestions.")"
        FAILED_PKGS+=("bash:ble.sh")
    fi

    bashrc_add_flux_block
    code=$?
    if [ "$code" -eq 0 ]; then
        echo -e "\e[32m[ OK ] $(t_or "installer.bash.ready" "New terminals open with oh-my-bash and autosuggestions.")\e[0m"
    elif [ "$code" -eq 3 ]; then
        echo -e "\e[36m[ INFO ]\e[0m $(t_or "installer.bash.kept" "~/.bashrc already loads oh-my-bash or ble.sh: left as it is.")"
    else
        echo -e "\e[33m[ WARN ]\e[0m $(t_or "installer.bash.bashrc_failed" "Could not update ~/.bashrc.")"
        FAILED_PKGS+=("bash:bashrc")
    fi
    return 0
}
