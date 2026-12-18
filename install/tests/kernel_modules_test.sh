#!/usr/bin/env bash
# The running kernel's modules after a full upgrade replaced the kernel:
# restored from the pacman cache, and dropped again after the reboot.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PASS=0
FAIL=0

check() {
    local label="$1"
    shift
    if "$@"; then
        PASS=$((PASS + 1))
    else
        echo "FAIL: $label"
        FAIL=$((FAIL + 1))
    fi
}

contains() { [[ "$2" == *"$1"* ]]; }
lacks() { [[ "$2" != *"$1"* ]]; }

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

OLD=7.3.7-2-test
NEW=7.3.8-1-test

# A sandbox with the old kernel installed and running. Its pacman stub
# replaces the kernel on -Syu when MOCK_UPGRADE_KERNEL is set.
setup_sandbox() {
    local sb="$TMP_ROOT/$1"
    rm -rf "$sb"
    mkdir -p "$sb/bin" "$sb/modules/$OLD/kernel" "$sb/cache"
    : > "$sb/calls.log"

    cat > "$sb/bin/sudo" <<'EOF'
#!/usr/bin/env bash
exec "$@"
EOF
    cat > "$sb/bin/uname" <<EOF
#!/usr/bin/env bash
echo "$OLD"
EOF
    cat > "$sb/bin/pacman" <<EOF
#!/usr/bin/env bash
echo "pacman \$*" >> "$sb/calls.log"
case "\$1" in
    -Qqo) [ "\$2" = "$sb/modules/$OLD" ] && [ -d "\$2" ] && echo linux-test ;;
    -Q) [ "\$2" = linux-test ] && echo "linux-test 7.3.7-2" ;;
    -Syu)
        if [ -n "\${MOCK_UPGRADE_KERNEL:-}" ]; then
            rm -rf "$sb/modules/$OLD"
            mkdir -p "$sb/modules/$NEW"
        fi
        ;;
esac
exit 0
EOF
    for tool in depmod modprobe; do
        printf '#!/usr/bin/env bash\necho "%s $*" >> "%s/calls.log"\n' "$tool" "$sb" > "$sb/bin/$tool"
    done
    chmod +x "$sb/bin/"*
    printf '%s' "$sb"
}

# The old kernel's package, with a signature and a headers package beside it.
add_cached_kernel() {
    local sb="$1" src="$TMP_ROOT/pkgsrc"
    rm -rf "$src"
    mkdir -p "$src/usr/lib/modules/$OLD/kernel/drivers/hid"
    : > "$src/usr/lib/modules/$OLD/kernel/drivers/hid/uhid.ko"
    bsdtar -czf "$sb/cache/linux-test-7.3.7-2-x86_64.pkg.tar.gz" -C "$src" usr
    : > "$sb/cache/linux-test-7.3.7-2-x86_64.pkg.tar.gz.sig"
    : > "$sb/cache/linux-test-headers-7.3.7-2-x86_64.pkg.tar.gz"
}

run_upgrade() {
    local sb="$1"
    shift
    env PATH="$sb/bin:$PATH" FLUX_MODULES_DIR="$sb/modules" FLUX_PACMAN_CACHE_DIRS="$sb/cache" \
        I18N_DIR="$REPO_ROOT/src/assets/languages" FLUX_DIR="$REPO_ROOT/src" LANG=C "$@" bash -c '
        set -euo pipefail
        source "'"$REPO_ROOT"'/src/scripts/i18n.sh"
        source "'"$REPO_ROOT"'/install/modules/os_release.sh"
        source "'"$REPO_ROOT"'/install/modules/pm/pacman.sh"
        pm_full_upgrade
        echo "restored=${KERNEL_MODULES_RESTORED:-false}"
    '
}

# --- The upgrade replaced the kernel, its package is cached ------------------

SB="$(setup_sandbox restored)"
add_cached_kernel "$SB"
OUT="$(run_upgrade "$SB" MOCK_UPGRADE_KERNEL=1)"
CALLS="$(cat "$SB/calls.log")"
check "the running kernel's modules are back" test -f "$SB/modules/$OLD/kernel/drivers/hid/uhid.ko"
check "the restored folder is marked for cleanup" test -e "$SB/modules/$OLD/.flux-restored"
check "the new kernel's modules stay" test -d "$SB/modules/$NEW"
check "nothing else is extracted" test ! -e "$SB/modules/usr"
check "the module index is rebuilt for the running kernel" contains "depmod $OLD" "$CALLS"
check "uhid is loaded" contains "modprobe uhid" "$CALLS"
check "the restore is reported" contains "modules were restored" "$OUT"
check "the restore is flagged for the bluetooth setup" contains "restored=true" "$OUT"

# --- In a chroot (flux-iso) the running kernel is the live system's ----------

SB="$(setup_sandbox chroot)"
add_cached_kernel "$SB"
OUT="$(run_upgrade "$SB" MOCK_UPGRADE_KERNEL=1 FLUX_CHROOT=1)"
CALLS="$(cat "$SB/calls.log")"
check "a chroot install restores no kernel modules" test ! -e "$SB/modules/$OLD"
check "a chroot install loads no module" lacks "modprobe" "$CALLS"
check "a chroot install reports no restore" contains "restored=false" "$OUT"

# --- The upgrade replaced the kernel, nothing cached ------------------------

SB="$(setup_sandbox no_cache)"
OUT="$(run_upgrade "$SB" MOCK_UPGRADE_KERNEL=1)"
CALLS="$(cat "$SB/calls.log")"
check "without a cached package the upgrade still succeeds" contains "restored=false" "$OUT"
check "without a cached package nothing is loaded" lacks "modprobe" "$CALLS"

# --- The upgrade left the kernel alone --------------------------------------

SB="$(setup_sandbox same_kernel)"
add_cached_kernel "$SB"
OUT="$(run_upgrade "$SB")"
CALLS="$(cat "$SB/calls.log")"
check "a kept kernel is not touched" lacks "depmod" "$CALLS"
check "a kept kernel gets no marker" test ! -e "$SB/modules/$OLD/.flux-restored"
check "a kept kernel is not reported" lacks "modules were restored" "$OUT"

# --- After the reboot -------------------------------------------------------

SB="$(setup_sandbox cleanup)"
mkdir -p "$SB/modules/$NEW" "$SB/modules/6.0.0-other"
: > "$SB/modules/$OLD/.flux-restored"
run_cleanup() {
    env PATH="$SB/bin:$PATH" FLUX_MODULES_DIR="$SB/modules" FLUX_KERNEL_RELEASE="$1" bash -c '
        source "'"$REPO_ROOT"'/install/modules/service.sh"
        cleanup_restored_kernel_modules
    '
}
run_cleanup "$OLD"
check "restored modules stay while their kernel still runs" test -d "$SB/modules/$OLD"
run_cleanup "$NEW"
check "restored modules go once the new kernel runs" test ! -e "$SB/modules/$OLD"
check "the running kernel's modules stay" test -d "$SB/modules/$NEW"
check "modules the installer did not restore stay" test -d "$SB/modules/6.0.0-other"

echo "Passed: $PASS, Failed: $FAIL"
[ "$FAIL" -eq 0 ]
