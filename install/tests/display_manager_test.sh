#!/usr/bin/env bash
# The installer must never start or stop a display manager while it runs:
# starting SDDM takes over the screen mid-install, and stopping the current
# one ends the session the installer runs in. Changes apply at the next boot,
# and SDDM is started at the very end only when nothing graphical is running.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PASS=0
FAIL=0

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

# A sandbox with logging stand-ins for every init tool. "running" lists the
# process names pgrep reports as alive.
sandbox() {
    local sb="$TMP_ROOT/$1"
    rm -rf "$sb"
    mkdir -p "$sb/bin" "$sb/dinit.d/boot.d" "$sb/runit/sv/sddm" "$sb/runit/sv/gdm" "$sb/runit/enabled"
    : > "$sb/calls.log"
    : > "$sb/running"
    touch "$sb/dinit.d/sddm"
    ln -s "$sb/runit/sv/gdm" "$sb/runit/enabled/gdm"
    cat > "$sb/bin/sudo" <<'EOF'
#!/usr/bin/env bash
exec "$@"
EOF
    for tool in systemctl rc-update rc-service dinitctl s6-rc-bundle-update; do
        cat > "$sb/bin/$tool" <<EOF
#!/usr/bin/env bash
echo "$tool \$*" >> "$sb/calls.log"
EOF
    done
    cat > "$sb/bin/pgrep" <<EOF
#!/usr/bin/env bash
[ "\$1" = "-x" ] && shift
grep -qx "\$1" "$sb/running"
EOF
    chmod +x "$sb/bin/"*
    echo "$sb"
}

# Runs a snippet with service.sh loaded inside a sandbox.
run_dm() {
    local sb="$1" snippet="$2"
    env -u WAYLAND_DISPLAY -u DISPLAY \
        PATH="$sb/bin:$PATH" \
        FLUX_DM_PENDING_FILE="$sb/pending" \
        FLUX_DINIT_DIR="$sb/dinit.d" \
        FLUX_RUNIT_SV_ROOTS="$sb/runit/sv" \
        FLUX_RUNIT_SERVICE_DIRS="$sb/runit/enabled" \
        REPO_ROOT="$REPO_ROOT" \
        EXTRA_ENV="${EXTRA_ENV:-}" \
        bash -c '
            set -euo pipefail
            [ -n "$EXTRA_ENV" ] && export $EXTRA_ENV
            t() { printf "%s" "$1"; }
            source "$REPO_ROOT/install/modules/os_release.sh"
            source "$REPO_ROOT/install/modules/service.sh"
            '"$snippet"'
        ' 2>&1
}

# --- systemd: enable and disable only touch the next boot -----------------
SB="$(sandbox systemd)"
run_dm "$SB" 'enable_display_manager_at_boot sddm systemd; disable_display_manager_at_boot gdm systemd' >/dev/null
calls="$(cat "$SB/calls.log")"
assert_contains "systemd enables sddm for boot" "systemctl enable sddm.service" "$calls"
assert_contains "systemd disables gdm for boot" "systemctl disable gdm.service" "$calls"
assert_not_contains "systemd never uses --now" "--now" "$calls"
assert_not_contains "systemd never starts during install" "systemctl start" "$calls"
assert_not_contains "systemd never stops during install" "systemctl stop" "$calls"

# Finishing from a TTY with no display manager running starts SDDM.
run_dm "$SB" 'finish_display_manager_setup systemd' >/dev/null
assert_contains "systemd starts sddm at the end from a tty" "systemctl start --no-block sddm.service" "$(cat "$SB/calls.log")"
[ ! -e "$SB/pending" ] && PASS=$((PASS + 1)) || { echo "FAIL: pending list is cleared"; FAIL=$((FAIL + 1)); }

# Finishing again does nothing: the work was done.
: > "$SB/calls.log"
run_dm "$SB" 'finish_display_manager_setup systemd' >/dev/null
assert_not_contains "nothing pending means nothing started" "start" "$(cat "$SB/calls.log")"

# --- inside a graphical session SDDM waits for the next boot ---------------
SB="$(sandbox graphical)"
out="$(EXTRA_ENV="WAYLAND_DISPLAY=wayland-1" run_dm "$SB" 'enable_display_manager_at_boot sddm systemd; finish_display_manager_setup systemd')"
assert_not_contains "no start inside a graphical session" "systemctl start" "$(cat "$SB/calls.log")"
assert_contains "user is told SDDM comes up after a reboot" "after a reboot" "$out"

# --- in a chroot (flux-iso) SDDM starts on the first boot -------------------
SB="$(sandbox chroot)"
out="$(EXTRA_ENV="FLUX_CHROOT=1" run_dm "$SB" 'enable_display_manager_at_boot sddm systemd; finish_display_manager_setup systemd')"
calls="$(cat "$SB/calls.log")"
assert_contains "a chroot install enables sddm" "systemctl enable sddm.service" "$calls"
assert_not_contains "a chroot install starts no display manager" "systemctl start" "$calls"

# --- another display manager still running: leave it alone -----------------
SB="$(sandbox otherdm)"
echo gdm > "$SB/running"
run_dm "$SB" 'enable_display_manager_at_boot sddm systemd; finish_display_manager_setup systemd' >/dev/null
assert_not_contains "no start while gdm runs" "systemctl start" "$(cat "$SB/calls.log")"

# --- sddm already running (reinstall/update): nothing to start -------------
SB="$(sandbox running)"
echo sddm > "$SB/running"
run_dm "$SB" 'enable_display_manager_at_boot sddm systemd; finish_display_manager_setup systemd' >/dev/null
assert_not_contains "running sddm is not restarted" "systemctl start" "$(cat "$SB/calls.log")"

# --- openrc ----------------------------------------------------------------
SB="$(sandbox openrc)"
run_dm "$SB" 'enable_display_manager_at_boot sddm openrc; disable_display_manager_at_boot gdm openrc' >/dev/null
calls="$(cat "$SB/calls.log")"
assert_contains "openrc adds sddm to the default runlevel" "rc-update add sddm default" "$calls"
assert_contains "openrc removes gdm from the default runlevel" "rc-update del gdm default" "$calls"
assert_not_contains "openrc never starts or stops during install" "rc-service" "$calls"
run_dm "$SB" 'finish_display_manager_setup openrc' >/dev/null
assert_contains "openrc starts sddm at the end" "rc-service sddm start" "$(cat "$SB/calls.log")"

# --- dinit: dinitctl enable would start it, so link boot.d instead ---------
SB="$(sandbox dinit)"
ln -s "$SB/dinit.d/gdm" "$SB/dinit.d/boot.d/gdm"
run_dm "$SB" 'enable_display_manager_at_boot sddm dinit; disable_display_manager_at_boot gdm dinit' >/dev/null
[ -L "$SB/dinit.d/boot.d/sddm" ] && PASS=$((PASS + 1)) || { echo "FAIL: dinit boot.d link for sddm"; FAIL=$((FAIL + 1)); }
[ ! -e "$SB/dinit.d/boot.d/gdm" ] && [ ! -L "$SB/dinit.d/boot.d/gdm" ] && PASS=$((PASS + 1)) || { echo "FAIL: dinit boot.d link for gdm removed"; FAIL=$((FAIL + 1)); }
assert_not_contains "dinit never calls dinitctl during install" "dinitctl" "$(cat "$SB/calls.log")"
run_dm "$SB" 'finish_display_manager_setup dinit' >/dev/null
assert_contains "dinit starts sddm at the end" "dinitctl start sddm" "$(cat "$SB/calls.log")"

# --- runit: linking a service starts it, so the switch waits for the end ---
SB="$(sandbox runit)"
run_dm "$SB" 'enable_display_manager_at_boot sddm runit; disable_display_manager_at_boot gdm runit' >/dev/null
[ ! -e "$SB/runit/enabled/sddm" ] && PASS=$((PASS + 1)) || { echo "FAIL: runit must not link sddm during install"; FAIL=$((FAIL + 1)); }
[ -L "$SB/runit/enabled/gdm" ] && PASS=$((PASS + 1)) || { echo "FAIL: runit must not unlink gdm during install"; FAIL=$((FAIL + 1)); }
run_dm "$SB" 'finish_display_manager_setup runit' >/dev/null
[ -L "$SB/runit/enabled/sddm" ] && PASS=$((PASS + 1)) || { echo "FAIL: runit links sddm at the end"; FAIL=$((FAIL + 1)); }
[ ! -e "$SB/runit/enabled/gdm" ] && [ ! -L "$SB/runit/enabled/gdm" ] && PASS=$((PASS + 1)) || { echo "FAIL: runit unlinks gdm at the end"; FAIL=$((FAIL + 1)); }

# Inside a graphical session runit can't switch without ending it: the
# installer says how to do it from a TTY instead.
SB="$(sandbox runit_graphical)"
out="$(EXTRA_ENV="DISPLAY=:0" run_dm "$SB" 'enable_display_manager_at_boot sddm runit; disable_display_manager_at_boot gdm runit; finish_display_manager_setup runit')"
[ ! -e "$SB/runit/enabled/sddm" ] && [ -L "$SB/runit/enabled/gdm" ] && PASS=$((PASS + 1)) || { echo "FAIL: runit switch is left for a tty"; FAIL=$((FAIL + 1)); }
assert_contains "runit prints the commands to switch" "$SB/runit/enabled/sddm" "$out"

# --- the installer uses these helpers for the display manager --------------
deploy="$(cat "$REPO_ROOT/install/modules/deploy.sh")"
assert_contains "setup_sddm enables sddm for boot only" 'enable_display_manager_at_boot "sddm"' "$deploy"
assert_contains "setup_sddm disables old managers for boot only" 'disable_display_manager_at_boot "$dm"' "$deploy"
assert_not_contains "setup_sddm no longer starts sddm" 'enable_system_service "sddm"' "$deploy"
assert_not_contains "setup_sddm no longer stops old managers" 'disable_system_service "$dm"' "$deploy"

echo "Passed: $PASS, Failed: $FAIL"
[ "$FAIL" -eq 0 ]
