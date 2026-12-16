#!/usr/bin/env bash

os_release_path() {
    if [ -n "${OS_RELEASE_FILE+x}" ]; then
        printf '%s\n' "$OS_RELEASE_FILE"
    elif [ -f /etc/os-release ]; then
        printf '%s\n' "/etc/os-release"
    elif [ -f /usr/lib/os-release ]; then
        printf '%s\n' "/usr/lib/os-release"
    else
        printf '%s\n' "/etc/os-release"
    fi
}

os_release_get() {
    local key="$1"
    local file="${2:-$(os_release_path)}"
    [ -f "$file" ] || return 1

    local line val="" found=false
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        line="${line#"${line%%[![:space:]]*}"}"
        case "$line" in
            ""|\#*) continue ;;
            "${key}="*)
                val="${line#"${key}="}"
                found=true
                ;;
        esac
    done < "$file"

    [ "$found" = true ] || return 0

    val="${val%"${val##*[![:space:]]}"}"

    if [ "${#val}" -ge 2 ] && [ "${val:0:1}" = '"' ] && [ "${val: -1}" = '"' ]; then
        val="${val:1:${#val}-2}"
        if [[ "$val" == *\\* ]]; then
            local out="" i=0 len=${#val} ch next
            while [ "$i" -lt "$len" ]; do
                ch="${val:$i:1}"
                if [ "$ch" = '\' ] && [ $((i + 1)) -lt "$len" ]; then
                    next="${val:$((i + 1)):1}"
                    case "$next" in
                        \"|\\|\$|\`)
                            out+="$next"
                            i=$((i + 2))
                            continue
                            ;;
                    esac
                fi
                out+="$ch"
                i=$((i + 1))
            done
            val="$out"
        fi
    elif [ "${#val}" -ge 2 ] && [ "${val:0:1}" = "'" ] && [ "${val: -1}" = "'" ]; then
        val="${val:1:${#val}-2}"
    fi

    printf '%s\n' "$val"
}

os_release_is_arch() {
    local file="${1:-$(os_release_path)}"
    [ -f "$file" ] || return 1

    local id like tok
    local -a like_tokens=()
    id="$(os_release_get ID "$file")"
    like="$(os_release_get ID_LIKE "$file")"

    [ "${id,,}" = "arch" ] && return 0

    read -r -a like_tokens <<< "${like,,}"
    for tok in "${like_tokens[@]}"; do
        case "$tok" in
            arch|archlinux) return 0 ;;
        esac
    done
    return 1
}

# Translate a key, falling back to an English default when the key is
# missing from the language files or jq is not available yet.
t_or() {
    local key="$1" fallback="$2" out="" arg
    shift 2
    if declare -f t >/dev/null; then
        out="$(t "$key" "$@")"
    fi
    if [ -z "$out" ] || [ "$out" = "$key" ]; then
        out="$fallback"
        for arg in "$@"; do
            out="${out//\{${arg%%=*}\}/${arg#*=}}"
        done
    fi
    printf '%s' "$out"
}
