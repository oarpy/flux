#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PASS=0
FAIL=0

assert_eq() {
    local label="$1" expected="$2" actual="$3"
    if [[ "$expected" == "$actual" ]]; then
        PASS=$((PASS + 1))
    else
        echo "FAIL: $label (expected='$expected', actual='$actual')"
        FAIL=$((FAIL + 1))
    fi
}

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

FIXTURES="$TMP_ROOT/fixtures"
mkdir -p "$FIXTURES"
U_GOOD="11111111-1111-4111-8111-111111111111"
U_QHD="22222222-2222-4222-8222-222222222222"
U_CCBY="33333333-3333-4333-8333-333333333333"
U_WIDE="44444444-4444-4444-8444-444444444444"
U_ODD="55555555-5555-4555-8555-555555555555"
cat > "$FIXTURES/best.json" <<JSON
{"items":[
 {"uuid":"$U_QHD","title":"Small One","width":2560,"height":1440,"license":null,"original":{"ext":"png"}},
 {"uuid":"$U_CCBY","title":"Needs Credit","width":3840,"height":2160,"license":"CC-BY","original":{"ext":"png"}},
 {"uuid":"$U_WIDE","title":"Ultra Wide","width":5120,"height":2160,"license":null,"original":{"ext":"png"}},
 {"uuid":"../../etc","title":"Traversal","width":3840,"height":2160,"license":null,"original":{"ext":"png"}},
 {"uuid":"$U_GOOD","title":"Starlit Meadow!","width":3840,"height":2160,"license":null,"original":{"ext":"png"}}
]}
JSON
cat > "$FIXTURES/none.json" <<JSON
{"items":[{"uuid":"$U_QHD","title":"Small One","width":2560,"height":1440,"license":null,"original":{"ext":"png"}}]}
JSON
cat > "$FIXTURES/odd.json" <<JSON
{"items":[{"uuid":"$U_ODD","title":"★★★","width":5120,"height":2880,"license":null,"original":{"ext":"../sh"}}]}
JSON
printf '\x89PNG\r\n\x1a\n%01024d' 0 > "$FIXTURES/image.png"
printf '<html>blocked</html>' > "$FIXTURES/page.html"

# run_install <home> <log> <body>: sources deploy.sh with stubs and calls install_wallpapers.
run_install() {
    local home="$1" log="$2" body="$3"
    HOME="$home" XDG_CACHE_HOME="$home/.cache" XDG_STATE_HOME="$home/.local/state" \
    I18N_DIR="$REPO_ROOT/src/assets/languages" FLUX_DIR="$REPO_ROOT/src" \
    FIXTURES="$FIXTURES" LOG="$log" U_GOOD="$U_GOOD" \
    bash -c '
        set -e
        source "'"$REPO_ROOT"'/src/scripts/i18n.sh"
        source "'"$REPO_ROOT"'/install/modules/deploy.sh"
        get_wallpaper_dir() { echo "$HOME/Pictures/Wallpapers"; }
        '"$body"'
        install_wallpapers
    '
}

count_walls() { find "$1/Pictures/Wallpapers" -maxdepth 1 -type f 2>/dev/null | wc -l; }
count_work() { find "$1/.cache" -maxdepth 1 -name 'flux-wallpapers*' 2>/dev/null | wc -l; }

H="$TMP_ROOT/case_fresh"
LOG="$TMP_ROOT/case_fresh.log"; : > "$LOG"
mkdir -p "$H/.cache/flux-wallpapers"
touch "$H/.cache/flux-wallpapers/legacy"
run_install "$H" "$LOG" '
    wallhalla_catalogue_json() { echo "catalogue $1" >> "$LOG"; cat "$FIXTURES/best.json"; }
    wallhalla_download_file() { echo "download $1" >> "$LOG"; cp "$FIXTURES/image.png" "$2"; }
' > "$TMP_ROOT/case_fresh.out"
assert_eq "fresh install downloads exactly one wallpaper" "1" "$(count_walls "$H")"
assert_eq "only a 16:9 4K wallpaper without a named license is picked" "1" "$([ -f "$H/Pictures/Wallpapers/starlit-meadow.png" ] && echo 1 || echo 0)"
assert_eq "download asks for the original 4K size" "1" "$(grep -c "download .*/api/wallpapers/uuid/$U_GOOD/download?w=3840&h=2160" "$LOG")"
assert_eq "best section is tried first and is enough" "catalogue best" "$(grep '^catalogue' "$LOG")"
assert_eq "temp and legacy cache dirs are removed" "0" "$(count_work "$H")"
assert_eq "success message names the file" "1" "$(grep -c 'starlit-meadow.png' "$TMP_ROOT/case_fresh.out")"

: > "$LOG"
run_install "$H" "$LOG" '
    wallhalla_catalogue_json() { echo "catalogue $1" >> "$LOG"; cat "$FIXTURES/best.json"; }
    wallhalla_download_file() { echo "download $1" >> "$LOG"; cp "$FIXTURES/image.png" "$2"; }
' >/dev/null
assert_eq "existing wallpapers skip the catalogue and the download" "0" "$(wc -l < "$LOG")"
assert_eq "existing wallpapers are left alone" "1" "$(count_walls "$H")"

H="$TMP_ROOT/case_fallback"
LOG="$TMP_ROOT/case_fallback.log"; : > "$LOG"
run_install "$H" "$LOG" '
    wallhalla_catalogue_json() {
        echo "catalogue $1" >> "$LOG"
        case "$1" in best) cat "$FIXTURES/none.json" ;; recent) cat "$FIXTURES/best.json" ;; esac
    }
    wallhalla_download_file() { cp "$FIXTURES/image.png" "$2"; }
' >/dev/null
assert_eq "falls back to recent when best has no 4K wallpaper" "2" "$(grep -c '^catalogue' "$LOG")"
assert_eq "fallback installs the 4K wallpaper" "1" "$([ -f "$H/Pictures/Wallpapers/starlit-meadow.png" ] && echo 1 || echo 0)"

H="$TMP_ROOT/case_odd"
run_install "$H" /dev/null '
    wallhalla_catalogue_json() { cat "$FIXTURES/odd.json"; }
    wallhalla_download_file() { cp "$FIXTURES/image.png" "$2"; }
' >/dev/null
assert_eq "title without ascii letters and bad ext get safe defaults" "1" "$([ -f "$H/Pictures/Wallpapers/wallhalla-55555555.png" ] && echo 1 || echo 0)"
assert_eq "5K 16:9 counts as 4K" "1" "$(count_walls "$H")"

H="$TMP_ROOT/case_offline"
set +e
OUT="$(run_install "$H" /dev/null '
    wallhalla_catalogue_json() { return 22; }
    wallhalla_download_file() { echo unexpected; return 1; }
')"
RC=$?
set -e
assert_eq "offline install does not fail the step" "0" "$RC"
assert_eq "offline install writes no files" "0" "$(count_walls "$H")"
assert_eq "offline install never tries a download" "0" "$(grep -c unexpected <<< "$OUT" || true)"
assert_eq "offline install warns with the picker hint" "1" "$(grep -c 'WARN' <<< "$OUT")"

H="$TMP_ROOT/case_not_image"
run_install "$H" /dev/null '
    wallhalla_catalogue_json() { cat "$FIXTURES/best.json"; }
    wallhalla_download_file() { cp "$FIXTURES/page.html" "$2"; }
' >/dev/null
assert_eq "a non-image response is not installed" "0" "$(count_walls "$H")"
assert_eq "a non-image response leaves no temp dir" "0" "$(count_work "$H")"

H="$TMP_ROOT/case_download_fail"
set +e
run_install "$H" /dev/null '
    wallhalla_catalogue_json() { cat "$FIXTURES/best.json"; }
    wallhalla_download_file() { printf partial > "$2"; return 22; }
' >/dev/null
RC=$?
set -e
assert_eq "failed download does not fail the step" "0" "$RC"
assert_eq "failed download leaves no partial file" "0" "$(count_walls "$H")"
assert_eq "failed download leaves no temp dir" "0" "$(count_work "$H")"

wallpaper_dir_for() {
    HOME="$1" XDG_CONFIG_HOME="${2:-$1/.config}" bash -c '
        source "'"$REPO_ROOT"'/install/modules/deploy.sh"
        get_wallpaper_dir
    '
}

H="$TMP_ROOT/case_dir_xdg"
mkdir -p "$H/.config"
printf 'XDG_PICTURES_DIR="$HOME/Изображения"\n' > "$H/.config/user-dirs.dirs"
assert_eq "no saved dir follows XDG pictures dir" "$H/Изображения/Wallpapers" "$(wallpaper_dir_for "$H")"

H="$TMP_ROOT/case_dir_saved"
mkdir -p "$H/.config/flux"
printf 'XDG_PICTURES_DIR="$HOME/Изображения"\n' > "$H/.config/user-dirs.dirs"
printf '{"wallpaperDir":"%s"}' "$H/Pictures/Wallpapers" > "$H/.config/flux/settings.json"
assert_eq "saved wallpaperDir wins over XDG pictures dir" "$H/Pictures/Wallpapers" "$(wallpaper_dir_for "$H")"

printf '{"wallpaperDir":"","wallpaper_dir":"%s"}' "$H/legacy" > "$H/.config/flux/settings.json"
assert_eq "empty wallpaperDir falls back to legacy wallpaper_dir" "$H/legacy" "$(wallpaper_dir_for "$H")"

printf '{"wallpaperDir":""}' > "$H/.config/flux/settings.json"
assert_eq "empty saved dir falls back to XDG pictures dir" "$H/Изображения/Wallpapers" "$(wallpaper_dir_for "$H")"

printf 'not json' > "$H/.config/flux/settings.json"
assert_eq "unreadable settings fall back to XDG pictures dir" "$H/Изображения/Wallpapers" "$(wallpaper_dir_for "$H")"

H="$TMP_ROOT/case_dir_xdg_config"
mkdir -p "$H/cfg/flux"
printf '{"wallpaperDir":"%s"}' "$H/custom" > "$H/cfg/flux/settings.json"
assert_eq "saved dir is read from XDG_CONFIG_HOME" "$H/custom" "$(wallpaper_dir_for "$H" "$H/cfg")"

echo "Passed: $PASS, Failed: $FAIL"
[ "$FAIL" -eq 0 ]
