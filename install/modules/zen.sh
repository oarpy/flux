# Zen Browser picked in the installer (an optional app whose catalog "theme"
# is zen-browser) comes ready to use:
#
#   - Bitwarden is installed through Zen's enterprise policies
#     (/etc/zen/policies/policies.json). Zen reads that file instead of the
#     one its package ships in <install folder>/distribution, so the package's
#     own policies (DisableAppUpdate) are copied into it.
#   - A first headless start makes Zen's profile now, so the app theme has a
#     profile to write flux.css into before Zen is ever opened, and the
#     profile is told the welcome screen was seen: Zen opens straight into
#     the wallpaper's colors.
#   - Live colors are turned on (live.sh enable), so each new wallpaper
#     recolors Zen while it runs, not only at its next start.
#
# Nothing here stops the install; a step that fails is listed in the summary
# as zen:<step>.

ZEN_BITWARDEN_ID="{446900e4-71c2-419f-a6a7-df9c091e268b}"
ZEN_BITWARDEN_URL="https://addons.mozilla.org/firefox/downloads/latest/bitwarden-password-manager/latest.xpi"
ZEN_WELCOME_PREF='user_pref("zen.welcome-screen.seen", true);'

zen_app_dir() {
    printf '%s/src/assets/matugen/apps/zen-browser' "$1"
}

zen_picked() {
    optional_theme_ids | grep -qx 'zen-browser'
}

zen_bin() {
    local bin
    for bin in zen-browser zen; do
        command -v "$bin" 2>/dev/null && return 0
    done
    return 1
}

# Every profile folder Zen has started in (it holds prefs.js)
zen_profiles() {
    local root dir
    for root in ${FLUX_ZEN_ROOTS:-"$HOME/.zen" "${XDG_CONFIG_HOME:-$HOME/.config}/zen"}; do
        for dir in "$root"/*/; do
            [ -f "$dir/prefs.js" ] && printf '%s\n' "${dir%/}"
        done
    done
}

# Adds Bitwarden to the system policies, keeping every policy already there
# and an ExtensionSettings entry for Bitwarden someone set up themselves.
# Returns 3 when Zen has no install folder Flux knows (a Flatpak).
zen_install_bitwarden() {
    local project_root="$1" program_dir target tmp code sudo="${FLUX_SUDO-sudo}"
    [ "$(id -u)" -eq 0 ] && sudo=""
    target="${FLUX_ZEN_POLICIES:-/etc/zen/policies/policies.json}"
    # a Flatpak Zen has no install folder here and doesn't read /etc
    program_dir="$(bash "$(zen_app_dir "$project_root")/live.sh" dir 2>/dev/null)" || return 3
    tmp="$(mktemp)" || return 1
    python3 -I - "$target" "$program_dir/distribution/policies.json" "$tmp" \
        "$ZEN_BITWARDEN_ID" "$ZEN_BITWARDEN_URL" <<'PY'
import json, sys
from pathlib import Path

target, shipped, out = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
ext_id, url = sys.argv[4], sys.argv[5]

def policies_of(path):
    if not path.is_file():
        return None
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict) or not isinstance(data.get("policies", {}), dict):
        raise ValueError(f"{path}: no policies object")
    return data

try:
    current = policies_of(target)
    package = policies_of(shipped) or {}
except (OSError, ValueError) as exc:
    print(exc, file=sys.stderr)
    sys.exit(2)

data = dict(current) if current is not None else {}
# Zen stops reading the package's file once this one exists
policies = dict(package.get("policies", {}))
policies.update((current or {}).get("policies", {}))
settings = policies.get("ExtensionSettings", {})
if not isinstance(settings, dict):
    print(f"{target}: ExtensionSettings is not an object", file=sys.stderr)
    sys.exit(2)
settings = dict(settings)
settings.setdefault(ext_id, {
    "installation_mode": "normal_installed",
    "install_url": url,
    "default_area": "navbar",
})
policies["ExtensionSettings"] = settings
data["policies"] = policies
if current == data:
    sys.exit(1)
out.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
PY
    code=$?
    if [ "$code" -eq 0 ]; then
        $sudo install -Dm644 "$tmp" "$target" || code=1
    elif [ "$code" -eq 1 ]; then
        code=0
    fi
    rm -f "$tmp"
    return "$code"
}

# Starts Zen once without a window when no profile exists yet. Zen makes its
# profile and quits after the screenshot, which goes to a throwaway folder.
zen_first_run() {
    local bin tmp
    [ -z "$(zen_profiles)" ] || return 0
    bin="$(zen_bin)" || return 1
    tmp="$(mktemp -d)" || return 1
    MOZ_NO_REMOTE=1 timeout "${FLUX_ZEN_FIRST_RUN_TIMEOUT:-60}" \
        "$bin" --headless --screenshot "$tmp/first-run.png" about:blank </dev/null >/dev/null 2>&1
    rm -rf "$tmp"
    [ -n "$(zen_profiles)" ]
}

# Zen shows its welcome screen until a profile has this pref. A profile Zen
# has never opened a window in doesn't, so it gets it through user.js.
zen_skip_welcome() {
    local p
    while IFS= read -r p; do
        [ -n "$p" ] || continue
        grep -qsF 'zen.welcome-screen.seen", true' "$p/prefs.js" "$p/user.js" && continue
        {
            [ -s "$p/user.js" ] && [ -n "$(tail -c1 "$p/user.js")" ] && echo
            echo "// Flux: Zen opens straight into the wallpaper's colors"
            echo "$ZEN_WELCOME_PREF"
        } >> "$p/user.js" || return 1
    done < <(zen_profiles)
    return 0
}

# Writes the theme into the new profile when the wallpaper's colors already
# exist (a reinstall); on a first install the shell does it once it has them.
zen_apply_theme() {
    local project_root="$1" state="${XDG_STATE_HOME:-$HOME/.local/state}/flux"
    [ -f "$state/matugen/palette.json" ] || return 0
    python3 "$project_root/src/scripts/theming/apptheme.py" apply --only zen-browser >/dev/null 2>&1 || true
}

# Turns on live colors (live.sh): fx-autoconfig's loader in Zen's install
# folder and flux-zen.sys.mjs in every profile, so a new wallpaper recolors
# Zen while it runs instead of at its next start. Picking Zen in the installer
# is the consent live.sh would otherwise ask for. Returns 3 when Zen can't
# load scripts (a Flatpak) or another autoconfig script owns its folder.
zen_enable_live() {
    local project_root="$1" code
    FLUX_ZEN_YES=1 bash "$(zen_app_dir "$project_root")/live.sh" enable </dev/null >/dev/null 2>&1
    code=$?
    case "$code" in
        0) return 0 ;;
        2|3) return 3 ;;
    esac
    return 1
}

setup_zen_browser() {
    local project_root="$1" code
    zen_picked || return 0
    zen_bin >/dev/null || return 0

    echo -e "\n\e[36m[ INFO ]\e[0m $(t_or "installer.zen.setting_up" "Setting up Zen Browser...")"
    zen_install_bitwarden "$project_root"
    code=$?
    if [ "$code" -eq 0 ]; then
        echo -e "\e[32m[ OK ] $(t_or "installer.zen.bitwarden" "Zen installs Bitwarden when it starts.")\e[0m"
    elif [ "$code" -ne 3 ]; then
        echo -e "\e[33m[ WARN ]\e[0m $(t_or "installer.zen.bitwarden_failed" "Could not add Bitwarden to Zen. Install it from addons.mozilla.org.")"
        FAILED_PKGS+=("zen:bitwarden")
    fi

    if zen_first_run && zen_skip_welcome; then
        zen_apply_theme "$project_root"
        echo -e "\e[32m[ OK ] $(t_or "installer.zen.profile" "Zen opens in the wallpaper's colors, without the welcome screen.")\e[0m"
    else
        echo -e "\e[33m[ WARN ]\e[0m $(t_or "installer.zen.profile_failed" "Could not prepare Zen's profile. Its colors apply after Zen starts and the wallpaper changes.")"
        FAILED_PKGS+=("zen:profile")
        return 0
    fi

    zen_enable_live "$project_root"
    code=$?
    if [ "$code" -eq 0 ]; then
        echo -e "\e[32m[ OK ] $(t_or "installer.zen.live" "Zen changes colors with the wallpaper while it runs.")\e[0m"
    elif [ "$code" -ne 3 ]; then
        echo -e "\e[33m[ WARN ]\e[0m $(t_or "installer.zen.live_failed" "Could not turn on Zen's live colors. Run: fluxsh set theme live zen-browser on")"
        FAILED_PKGS+=("zen:live")
    fi
    return 0
}
