#!/usr/bin/env bash

TODO_REPO="oarpy/flux-todo"
TODO_PREFIX="${FLUX_SYSTEM_PREFIX:-/usr/local}"

todo_release_json() {
    local tag="$1"
    local url="${FLUX_TODO_RELEASE_URL:-https://api.github.com/repos/$TODO_REPO/releases/tags/$tag}"
    curl -fsSL --connect-timeout 15 --retry 3 "$url"
}

todo_installed_version() {
    command -v flux-todo >/dev/null 2>&1 || return 0
    flux-todo --version 2>/dev/null | awk '{print $2}'
}

todo_install_from_archive() {
    local work="$1" archive="$2" dest_dir="$3"
    if ! (cd "$work" && grep -F " ${archive##*/}" SHA256SUMS | sha256sum -c --quiet -); then
        echo -e "\e[31m[ FAILED ]\e[0m $(t "installer.todo.checksum_failed")"
        return 1
    fi

    mkdir -p "$work/stage"
    tar -xzf "$archive" -C "$work/stage" || return 1
    "$work/stage/usr/bin/flux-todo" --version >/dev/null 2>&1 || return 1

    install -Dm755 "$work/stage/usr/bin/flux-todo" "$dest_dir/flux-todo" || return 1
}

todo_install_prebuilt() {
    local json="$1" work="$2" dest_dir="$3" tarball_url sums_url archive

    {
        IFS= read -r tarball_url
        IFS= read -r sums_url
    } < <(
        jq -r '
            ([.assets[]? | select(.name | test("-x86_64-linux\\.tar\\.gz$"))][0].browser_download_url // ""),
            ([.assets[]? | select(.name == "SHA256SUMS")][0].browser_download_url // "")
        ' <<< "$json"
    )
    [ -n "$tarball_url" ] && [ -n "$sums_url" ] || return 1

    archive="$work/${tarball_url##*/}"
    curl --fail-early -fsSL --connect-timeout 15 --retry 3 "$tarball_url" -o "$archive" "$sums_url" -o "$work/SHA256SUMS" || return 1
    todo_install_from_archive "$work" "$archive" "$dest_dir"
}

install_todo_daemon() {
    local current pinned json tag work dest_dir existing_bin

    echo -e "\n\e[36m[ INFO ]\e[0m $(t "installer.todo.installing")"
    current="$(todo_installed_version)"
    pinned="$(pinned_daemon_version todo)"
    dest_dir="$(daemon_libexec_dir)"

    if [ "$(uname -m)" != "x86_64" ]; then
        echo -e "\e[33m[ WARN ]\e[0m $(t "installer.todo.unsupported_arch")"
        [ -n "$current" ] || FAILED_PKGS+=("flux-todo")
        return 0
    fi

    if [ -z "$pinned" ]; then
        echo -e "\e[33m[ WARN ]\e[0m $(t "installer.todo.download_failed")"
        [ -n "$current" ] || FAILED_PKGS+=("flux-todo")
        return 0
    fi

    if [ -n "$current" ] && [ "$pinned" = "$current" ]; then
        existing_bin="$(command -v flux-todo 2>/dev/null || true)"
        if [ -n "$existing_bin" ] && [ -f "$existing_bin" ]; then
            install -Dm755 "$(realpath "$existing_bin")" "$dest_dir/flux-todo" 2>/dev/null || true
        fi
        echo -e "\e[32m  $(t "installer.todo.up_to_date" "version=$current")\e[0m"
        return 0
    fi

    tag="v$pinned"
    if ! json="$(todo_release_json "$tag")" || [ -z "$json" ]; then
        echo -e "\e[33m[ WARN ]\e[0m $(t "installer.todo.download_failed")"
        [ -n "$current" ] || FAILED_PKGS+=("flux-todo")
        return 0
    fi

    local cache="${XDG_CACHE_HOME:-$HOME/.cache}"
    mkdir -p "$cache"
    work="$(mktemp -d "$cache/flux-todo.XXXXXX")"

    if todo_install_prebuilt "$json" "$work" "$dest_dir"; then
        echo -e "\e[32m[ OK ] $(t "installer.todo.installed" "version=$pinned")\e[0m"
    else
        echo -e "\e[31m[ FAILED ] $(t "installer.todo.install_failed")\e[0m"
        FAILED_PKGS+=("flux-todo")
    fi
    rm -rf "$work"
}
