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

assert_ok() {
    local label="$1"
    shift
    if "$@"; then
        PASS=$((PASS + 1))
    else
        echo "FAIL: $label (command failed: $*)"
        FAIL=$((FAIL + 1))
    fi
}

assert_fail() {
    local label="$1"
    shift
    if "$@"; then
        echo "FAIL: $label (expected failure, got success: $*)"
        FAIL=$((FAIL + 1))
    else
        PASS=$((PASS + 1))
    fi
}

assert_contains() {
    local label="$1" needle="$2" haystack="$3"
    if [[ "$haystack" == *"$needle"* ]]; then
        PASS=$((PASS + 1))
    else
        echo "FAIL: $label (missing '$needle' in '$haystack')"
        FAIL=$((FAIL + 1))
    fi
}

assert_not_contains() {
    local label="$1" needle="$2" haystack="$3"
    if [[ "$haystack" != *"$needle"* ]]; then
        PASS=$((PASS + 1))
    else
        echo "FAIL: $label (unexpected '$needle' in '$haystack')"
        FAIL=$((FAIL + 1))
    fi
}

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

TOOLS_BIN="$TMP_ROOT/tools"
mkdir -p "$TOOLS_BIN"
for tool in bash cat sed grep mkdir rm mv dirname realpath id jq tr cut head awk env uname tee printf test touch chmod sleep setsid xargs whoami; do
    if path="$(command -v "$tool" 2>/dev/null)"; then
        ln -sf "$path" "$TOOLS_BIN/$tool"
    fi
done

source "$REPO_ROOT/install/modules/os_release.sh"

cat > "$TMP_ROOT/single-quoted" <<'EOF'
# comment line
NAME='CachyOS Linux'
ID='cachyos'
ID_LIKE='arch'
PRETTY_NAME='CachyOS'
EOF

assert_eq "single-quoted ID" "cachyos" "$(os_release_get ID "$TMP_ROOT/single-quoted")"
assert_eq "single-quoted PRETTY_NAME" "CachyOS" "$(os_release_get PRETTY_NAME "$TMP_ROOT/single-quoted")"
assert_eq "missing optional key returns empty" "" "$(os_release_get VARIANT_ID "$TMP_ROOT/single-quoted")"

cat > "$TMP_ROOT/complex" <<'EOF'
  # indented comment
  ID="arch"
ID='endeavouros'
ID_LIKE="arch  archlinux"
PRETTY_NAME="EndeavourOS \"Custom\" \\ \$ \` = 1"
SINGLE_ESC='keep \" literal'
CRLF_FIELD='hello'
EMPTY_DQ=""
EMPTY_SQ=''
SINGLE_CHAR="
EOF
printf 'CRLF_KEY='\''crlf-val'\''\r\n' >> "$TMP_ROOT/complex"

assert_eq "last assignment wins for duplicate ID" "endeavouros" "$(os_release_get ID "$TMP_ROOT/complex")"
assert_eq "double-quoted escapes and equals sign" 'EndeavourOS "Custom" \ $ ` = 1' "$(os_release_get PRETTY_NAME "$TMP_ROOT/complex")"
assert_eq "single quotes preserve backslashes literally" 'keep \" literal' "$(os_release_get SINGLE_ESC "$TMP_ROOT/complex")"
assert_eq "CRLF line ending stripped" "crlf-val" "$(os_release_get CRLF_KEY "$TMP_ROOT/complex")"
assert_eq "empty double-quoted value" "" "$(os_release_get EMPTY_DQ "$TMP_ROOT/complex")"
assert_eq "empty single-quoted value" "" "$(os_release_get EMPTY_SQ "$TMP_ROOT/complex")"
assert_eq "unmatched single quote char does not crash" '"' "$(os_release_get SINGLE_CHAR "$TMP_ROOT/complex")"
assert_fail "missing file returns failure" os_release_get ID "$TMP_ROOT/does-not-exist"

cat > "$TMP_ROOT/no-newline" <<'EOF'
ID='arch'
EOF
tr -d '\n' < "$TMP_ROOT/no-newline" > "$TMP_ROOT/no-newline-trimmed"
assert_eq "file without trailing newline" "arch" "$(os_release_get ID "$TMP_ROOT/no-newline-trimmed")"

write_os() {
    local name="$1"
    shift
    printf '%s\n' "$@" > "$TMP_ROOT/os-$name"
    printf '%s\n' "$TMP_ROOT/os-$name"
}

ARCH_OS="$(write_os arch 'NAME="Arch Linux"' 'ID=arch' 'PRETTY_NAME="Arch Linux"')"
ARCH_MIXED_OS="$(write_os arch-mixed "NAME='Arch Linux'" "ID='Arch'" "PRETTY_NAME='Arch Linux'")"
CACHY_OS="$TMP_ROOT/single-quoted"
ENDEAVOUR_OS="$TMP_ROOT/complex"
MANJARO_OS="$(write_os manjaro 'NAME="Manjaro Linux"' 'ID="manjaro"' 'ID_LIKE="arch"')"
GARUDA_OS="$(write_os garuda 'NAME="Garuda Linux"' 'ID=garuda' 'ID_LIKE=arch')"
ARTIX_OS="$(write_os artix 'NAME="Artix Linux"' 'ID="artix"' 'ID_LIKE="arch"')"
UBUNTU_OS="$(write_os ubuntu "NAME='Ubuntu'" "ID='ubuntu'" "ID_LIKE='debian'")"
FEDORA_OS="$(write_os fedora 'NAME="Fedora Linux"' 'ID=fedora')"
GENTOO_OS="$(write_os gentoo 'NAME=Gentoo' 'ID=gentoo')"
LOOKALIKE_OS="$(write_os lookalike 'ID=archery' 'ID_LIKE="search monarch"')"

for os_file in "$ARCH_OS" "$ARCH_MIXED_OS" "$CACHY_OS" "$ENDEAVOUR_OS" "$MANJARO_OS" "$GARUDA_OS" "$ARTIX_OS"; do
    assert_ok "os_release_is_arch accepts $(basename "$os_file")" os_release_is_arch "$os_file"
done
for os_file in "$UBUNTU_OS" "$FEDORA_OS" "$GENTOO_OS" "$LOOKALIKE_OS" "$TMP_ROOT/does-not-exist"; do
    assert_fail "os_release_is_arch rejects $(basename "$os_file")" os_release_is_arch "$os_file"
done

assert_eq "t_or falls back to the default without i18n" "Hello Arch" "$(t_or "installer.ui.__missing__" "Hello {name}" "name=Arch")"
assert_eq "t_or uses the translation when present" "Done" "$(
    I18N_DIR="$REPO_ROOT/src/assets/languages" FLUX_DIR="$REPO_ROOT/src" LANG="en_US.UTF-8" bash -c '
        source "'"$REPO_ROOT"'/src/scripts/i18n.sh"
        source "'"$REPO_ROOT"'/install/modules/os_release.sh"
        t_or installer.ui.done "fallback"
    '
)"

PM_BIN="$TMP_ROOT/pm_bin"
mkdir -p "$PM_BIN"
printf '#!/usr/bin/env bash\nexit 0\n' > "$PM_BIN/pacman"
chmod +x "$PM_BIN/pacman"

assert_eq "pm.sh always loads the pacman backend" "pacman:yes" "$(
    PATH="$PM_BIN:$TOOLS_BIN" bash -c '
        source "'"$REPO_ROOT"'/install/modules/pm.sh"
        declare -F pm_install_batch >/dev/null && echo "$PM_NAME:yes"
    '
)"

run_check_os() {
    PATH="$PM_BIN:$TOOLS_BIN" OS_RELEASE_FILE="$1" \
    I18N_DIR="$REPO_ROOT/src/assets/languages" FLUX_DIR="$REPO_ROOT/src" LANG="en_US.UTF-8" \
    bash -e -c '
        source "'"$REPO_ROOT"'/src/scripts/i18n.sh"
        source "'"$REPO_ROOT"'/install/modules/pm.sh"
        source "'"$REPO_ROOT"'/install/modules/deps.sh"
        check_supported_os
        echo SUPPORTED_OK
    ' 2>&1
}

for os_file in "$CACHY_OS" "$ARCH_MIXED_OS" "$MANJARO_OS" "$ARTIX_OS"; do
    assert_contains "check_supported_os accepts $(basename "$os_file") under set -e" "SUPPORTED_OK" "$(run_check_os "$os_file")"
done

UNSUP_OUT="$(run_check_os "$UBUNTU_OS" || true)"
assert_contains "unsupported OS error strips single quotes from ID" "Unsupported OS (ubuntu)." "$UNSUP_OUT"
assert_contains "unsupported OS error names Arch Linux" "Arch Linux" "$UNSUP_OUT"
assert_not_contains "unsupported OS stops the installer" "SUPPORTED_OK" "$UNSUP_OUT"
GENTOO_OUT="$(run_check_os "$GENTOO_OS" || true)"
assert_contains "Gentoo is rejected" "Unsupported OS (gentoo)." "$GENTOO_OUT"
assert_not_contains "Gentoo stops the installer" "SUPPORTED_OK" "$GENTOO_OUT"
MISSING_OUT="$(run_check_os "$TMP_ROOT/does-not-exist" || true)"
assert_contains "missing os-release is reported" "/etc/os-release" "$MISSING_OUT"

ui_os_name() {
    PATH="$PM_BIN:$TOOLS_BIN" OS_RELEASE_FILE="$1" \
    I18N_DIR="$REPO_ROOT/src/assets/languages" FLUX_DIR="$REPO_ROOT/src" LANG="en_US.UTF-8" \
    bash -e -c '
        source "'"$REPO_ROOT"'/src/scripts/i18n.sh"
        source "'"$REPO_ROOT"'/install/modules/pm.sh"
        source "'"$REPO_ROOT"'/install/modules/ui.sh"
        trap - EXIT INT TERM
        printf "%s\n" "$OS_NAME"
    '
}

assert_eq "ui.sh parses single-quoted PRETTY_NAME" "CachyOS" "$(ui_os_name "$CACHY_OS")"
NAME_ONLY_OS="$(write_os name-only "ID='garuda'" "NAME='Garuda Linux'" "ID_LIKE='arch'")"
assert_eq "ui.sh falls back to single-quoted NAME" "Garuda Linux" "$(ui_os_name "$NAME_ONLY_OS")"

TEL_BIN="$TMP_ROOT/tel_bin"
mkdir -p "$TEL_BIN"
TEL_PAYLOAD="$TMP_ROOT/tel_payload.json"
cat > "$TEL_BIN/curl" <<'EOF'
#!/usr/bin/env bash
while [[ "$#" -gt 0 ]]; do
    if [[ "$1" == "-d" ]]; then
        printf '%s' "$2" > "$MOCK_PAYLOAD_FILE"
        exit 0
    fi
    shift
done
EOF
chmod +x "$TEL_BIN/curl"

PATH="$TEL_BIN:$PATH" MOCK_PAYLOAD_FILE="$TEL_PAYLOAD" OS_RELEASE_FILE="$CACHY_OS" \
    bash "$REPO_ROOT/install/modules/telemetry.sh" \
    --mode init --version "2.5.4" --id "1033a555-8580-43ba-893a-07abbb58f633" --enabled true
for _ in 1 2 3 4 5 6 7 8 9 10; do
    [ -s "$TEL_PAYLOAD" ] && break
    sleep 0.05
done
assert_eq "telemetry.sh parses single-quoted PRETTY_NAME" "CachyOS" "$(jq -r '.os' "$TEL_PAYLOAD")"

BOOT_LOG="$TMP_ROOT/boot.log"
BOOT_BIN="$TMP_ROOT/boot_bin"
BOOT_BIN_NO_PACMAN="$TMP_ROOT/boot_bin_no_pacman"
mkdir -p "$BOOT_BIN" "$BOOT_BIN_NO_PACMAN"
for dir in "$BOOT_BIN" "$BOOT_BIN_NO_PACMAN"; do
    cat > "$dir/sudo" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$BOOT_LOG"
exit 97
EOF
    chmod +x "$dir/sudo"
done
cat > "$BOOT_BIN/pacman" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$BOOT_BIN/pacman"

cp "$REPO_ROOT/install/install.sh" "$TMP_ROOT/standalone-install.sh"
: > "$BOOT_LOG"
set +e
PATH="$BOOT_BIN:$TOOLS_BIN" BOOT_LOG="$BOOT_LOG" HOME="$TMP_ROOT/home" \
    bash "$TMP_ROOT/standalone-install.sh" >/dev/null 2>&1
BOOT_RC=$?
set -e
assert_eq "install.sh bootstrap installs git with pacman" "97" "$BOOT_RC"
assert_contains "install.sh bootstrap invokes pacman for git" "pacman -Sy --noconfirm --needed git" "$(cat "$BOOT_LOG")"

: > "$BOOT_LOG"
set +e
BOOT_OUT="$(PATH="$BOOT_BIN_NO_PACMAN:$TOOLS_BIN" BOOT_LOG="$BOOT_LOG" HOME="$TMP_ROOT/home" bash "$TMP_ROOT/standalone-install.sh" 2>&1)"
BOOT_RC=$?
set -e
assert_eq "install.sh refuses to bootstrap without pacman" "1" "$BOOT_RC"
assert_contains "install.sh explains the Arch-only requirement" "Arch Linux" "$BOOT_OUT"
assert_eq "install.sh does not call sudo without pacman" "" "$(cat "$BOOT_LOG")"

echo "Passed: $PASS, Failed: $FAIL"
[ "$FAIL" -eq 0 ]
