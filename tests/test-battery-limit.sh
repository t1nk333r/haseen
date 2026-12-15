# shellcheck shell=bash
# haseen:covers bin/haseen-battery-limit bin/haseen-setup-battery-limit
# haseen:covers share/haseen/layers/base/lib.sh share/haseen/lib/terminal.sh
# haseen:covers share/haseen/systemd/system-sleep/haseen-charge-limit
# haseen:covers share/haseen/systemd/system/haseen-charge-limit.service
# haseen:covers share/haseen/lib/root-hooks.sh
# haseen:covers share/haseen/migrations/1797370488-root-hooks-by-path.sh
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Plan 060: `haseen battery limit` writes and records the charge window, and
# `restore` (the boot unit, the sleep hook) puts it back after the battery
# controller forgot it. A fake power_supply tree under HASEEN_SYSROOT is the
# hardware; sudo runs the command for real inside the sandbox and logs it.
sandbox battery-limit
export HASEEN_INLINE=1
HOOK_SRC="$HASEEN_PATH/systemd/system-sleep/haseen-charge-limit"
UNIT_FILE="$HASEEN_PATH/systemd/system/haseen-charge-limit.service"
# The router root runs, by absolute path (plan 296): this tree's, links
# resolved, as haseen_router names it.
ROUTER="$(readlink -f "$REPO/bin")/haseen"
# The sleep hook as the setup installs it.
HOOK="$SANDBOX/haseen-charge-limit"
sed "s|@HASEEN_BIN@|$ROUTER|" "$HOOK_SRC" >"$HOOK"
chmod +x "$HOOK"

# root_stat on|off — stat(1) answers root_node_stat (lib/common.sh) as if
# root owned every file, modes kept (tests/test-omarchy-guard.sh does the
# same): the ownership decisions run where user namespaces do not.
REAL_STAT="$(command -v stat)"
root_stat() {
    if [[ $1 == off ]]; then
        rm -f "$SANDBOX/stubs/stat"
        return 0
    fi
    stub stat "$(sed "s|@STAT@|$REAL_STAT|g" <<'EOF'
if [ "$1" = --printf ] && [ "$2" = '%u %a %F\t%n\0' ]; then
    shift 2
    exec @STAT@ --printf '0 %a %F\t%n\0' "$@"
fi
exec @STAT@ "$@"
EOF
)"
}
# plant_tree — this tree's router, the battery commands and what they source
# at their own paths in the sysroot, nothing there writable by group or
# others: with root_stat on, an installed tree only root can change.
plant_tree() {
    local t="$HASEEN_SYSROOT${ROUTER%/bin/haseen}"
    mkdir -p "$t/bin" "$t/share/haseen/lib" "$t/share/haseen/layers/base"
    cp "$REPO/bin/haseen" "$REPO/bin/haseen-battery-limit" "$REPO/bin/haseen-battery-sleep" "$t/bin/"
    cp "$HASEEN_PATH/VERSION" "$t/share/haseen/"
    cp -R "$HASEEN_PATH/lib/"* "$t/share/haseen/lib/"
    cp "$HASEEN_PATH/layers/base/lib.sh" "$t/share/haseen/layers/base/"
    chmod -R go-w "$HASEEN_SYSROOT"
}

# laptop NAME START END — a ThinkPad-like BAT0 holding START-END.
laptop() {
    local root="$SANDBOX/$1" b="$SANDBOX/$1/sys/class/power_supply/BAT0"
    rm -rf "$root"
    mkdir -p "$b" "$root/etc/systemd/system" "$root/sys/class/power_supply/AC"
    printf 'Battery\n' >"$b/type"
    printf '%s\n' "$2" >"$b/charge_control_start_threshold"
    printf '%s\n' "$3" >"$b/charge_control_end_threshold"
    printf 'Mains\n' >"$root/sys/class/power_supply/AC/type"
    export HASEEN_SYSROOT="$root"
    BAT="$b"
}
held() { echo "$(<"$BAT/charge_control_start_threshold") $(<"$BAT/charge_control_end_threshold")"; }
conf() { cat "$HASEEN_SYSROOT/etc/haseen/charge-limit" 2>/dev/null || true; }
# writes — the threshold files sudo wrote, in order, as "start|end".
writes() { sed -n 's#^tee .*/charge_control_\([a-z]*\)_threshold$#\1#p' "$SANDBOX/sudo.log" | paste -sd'|'; }
real_sudo() {
    : >"$SANDBOX/sudo.log"
    stub sudo "printf '%s\n' \"\$*\" >>'$SANDBOX/sudo.log'; exec \"\$@\""
}

# --- set: thresholds written in an order the kernel accepts, then recorded -----
laptop io 0 100
real_sudo
capture haseen battery limit set 80
assert_status "set succeeds" 0 "$STATUS"
assert_eq "the battery holds 75-80" "75 80" "$(held)"
assert_eq "moving down: floor first, then ceiling" "start|end" "$(writes)"
assert_contains "the window is recorded" "$(conf)" "start=75"
assert_contains "with its ceiling" "$(conf)" "end=80"
assert_contains "it says the limit" "$OUTPUT" "charge limit: 75-80%"
assert_contains "and that nothing restores it yet" "$OUTPUT" "haseen setup battery-limit on"

real_sudo
capture haseen battery limit set 90
assert_eq "the window moves up to 85-90" "85 90" "$(held)"
assert_eq "moving up: ceiling first, then floor" "end|start" "$(writes)"

capture haseen battery limit set 60 70
assert_status "a start above the end is refused" 1 "$STATUS"
assert_eq "and nothing changed" "85 90" "$(held)"
capture haseen battery limit set 101
assert_status "an end above 100 is refused" 1 "$STATUS"

capture haseen battery limit off
assert_eq "off charges to 100" "0 100" "$(held)"
assert_contains "off is recorded too" "$(conf)" "end=100"

# --- the controller forgets; restore puts the record back ---------------------
capture haseen battery limit set 80
printf '0\n' >"$BAT/charge_control_start_threshold"
printf '100\n' >"$BAT/charge_control_end_threshold"
real_sudo
capture haseen battery limit restore
assert_status "restore succeeds" 0 "$STATUS"
assert_eq "restore brings 75-80 back" "75 80" "$(held)"
assert_contains "and says so" "$OUTPUT" "restored: 75-80%"
real_sudo
capture haseen battery limit restore
assert_eq "restoring what is already held writes nothing" "" "$(writes)"

# --- save keeps a limit set elsewhere (a power panel's own pkexec) -------------
printf '60\n' >"$BAT/charge_control_start_threshold"
printf '65\n' >"$BAT/charge_control_end_threshold"
capture haseen battery limit save
assert_status "save succeeds" 0 "$STATUS"
assert_contains "save records what the battery holds" "$(conf)" "end=65"
printf '0\n' >"$BAT/charge_control_start_threshold"
printf '100\n' >"$BAT/charge_control_end_threshold"
capture haseen battery limit restore
assert_eq "a saved window round-trips through restore" "60 65" "$(held)"

capture haseen battery limit status
assert_contains "status shows the battery" "$OUTPUT" "battery:   BAT0"
assert_contains "status shows what it holds" "$OUTPUT" "now:       60-65%"
assert_contains "status shows that restore is off" "$OUTPUT" "restore:   off"

# --- the sleep hook restores after resume, never before sleep ------------------
printf '0\n' >"$BAT/charge_control_start_threshold"
printf '100\n' >"$BAT/charge_control_end_threshold"
capture "$HOOK" pre suspend-then-hibernate
assert_eq "pre: the hook does nothing" "0 100" "$(held)"
capture "$HOOK" post suspend-then-hibernate
assert_status "post: the hook succeeds" 0 "$STATUS"
assert_eq "post: the recorded window is back after resume" "60 65" "$(held)"

# --- dry run -------------------------------------------------------------------
laptop dry 0 100
real_sudo
capture haseen battery limit set 80 --dry-run
assert_status "dry-run succeeds" 0 "$STATUS"
assert_contains "it plans the floor write" "$OUTPUT" "DRYRUN: echo 75 | sudo tee $BAT/charge_control_start_threshold"
assert_contains "it plans the record" "$OUTPUT" "DRYRUN: write $HASEEN_SYSROOT/etc/haseen/charge-limit"
assert_eq "dry-run touched nothing" "0 100" "$(held)"
assert_eq "dry-run ran no sudo" "" "$(cat "$SANDBOX/sudo.log")"

# --- a machine without thresholds: restore is a quiet no-op ------------------
rm -rf "$SANDBOX/desktop"
mkdir -p "$SANDBOX/desktop/sys/class/power_supply/AC" "$SANDBOX/desktop/etc/haseen"
printf 'start=75\nend=80\n' >"$SANDBOX/desktop/etc/haseen/charge-limit"
export HASEEN_SYSROOT="$SANDBOX/desktop"
real_sudo
capture haseen battery limit restore
assert_status "restore on a desktop succeeds" 0 "$STATUS"
assert_eq "and does nothing" "" "$OUTPUT"
capture "$HOOK" post suspend
assert_status "the hook on a desktop succeeds" 0 "$STATUS"
capture haseen battery limit set 80
assert_status "set on a desktop is refused" 1 "$STATUS"
assert_contains "with the reason" "$OUTPUT" "no battery with charge_control thresholds"
capture haseen battery limit status
assert_contains "status says why" "$OUTPUT" "no charge_control thresholds"
capture haseen setup battery-limit on --yes
assert_status "setup on a desktop is refused" 1 "$STATUS"
assert_eq "without running sudo" "" "$(cat "$SANDBOX/sudo.log")"

# --- setup battery-limit: off by default, installs unit and hook --------------
laptop setup 75 80
real_sudo
capture haseen setup battery-limit status
assert_contains "off by default: not installed" "$OUTPUT" "installed: no"
assert_contains "off by default: not enabled" "$OUTPUT" "enabled:   no"
# Root runs this haseen at boot, resume and a power change: never from a
# checkout its owner can edit (plan 296). This one is not in the sysroot.
capture haseen setup battery-limit on --dry-run --yes
assert_status "from a checkout the setup is refused" 1 "$STATUS"
assert_contains "saying it must be an installed tree" "$OUTPUT" "must come from an installed haseen only root can change"
assert_not_contains "and planning nothing" "$OUTPUT" "DRYRUN:"
plant_tree
root_stat on
capture haseen setup battery-limit on --dry-run
assert_status "setup dry-run succeeds" 0 "$STATUS"
assert_dry_pure "setup battery-limit on" "$OUTPUT"
assert_contains "it installs the unit" "$OUTPUT" "DRYRUN: write /etc/systemd/system/haseen-charge-limit.service (mode 0644):"
assert_contains "whose start runs this haseen by path" "$OUTPUT" "    | ExecStart=$ROUTER battery limit restore"
assert_contains "and so does its stop" "$OUTPUT" "    | ExecStop=$ROUTER battery limit save"
assert_contains "it installs the sleep hook" "$OUTPUT" "DRYRUN: write /usr/lib/systemd/system-sleep/haseen-charge-limit (mode 0755):"
assert_contains "which runs this haseen by path" "$OUTPUT" "exec $ROUTER battery limit restore"
assert_contains "and the udev rule" "$OUTPUT" "DRYRUN: write /etc/udev/rules.d/90-haseen-charge-limit.rules (mode 0644):"
assert_contains "which does too" "$OUTPUT" "PATH=/usr/bin:/bin $ROUTER battery limit rearm"
assert_eq "nothing root runs looks haseen up on PATH" "" \
    "$(grep -E '^    \| [^#]' <<<"$OUTPUT" | grep -E '(^|[ =|])haseen battery' || true)"
assert_contains "it records the current window" "$OUTPUT" "DRYRUN: write $HASEEN_SYSROOT/etc/haseen/charge-limit"
assert_contains "it enables the unit" "$OUTPUT" "DRYRUN: sudo systemctl enable --now haseen-charge-limit.service"
assert_eq "setup dry-run ran no sudo" "" "$(cat "$SANDBOX/sudo.log")"
# Anything on the way root does not own alone is refused, and named.
lib_real="${ROUTER%/bin/haseen}/share/haseen/layers/base/lib.sh"
chmod g+w "$HASEEN_SYSROOT$lib_real"
capture haseen setup battery-limit on --dry-run --yes
assert_status "a library the command sources that its group can write is refused" 1 "$STATUS"
assert_contains "and named" "$OUTPUT" "$lib_real is writable by its group or by others"
chmod g-w "$HASEEN_SYSROOT$lib_real"

# --- refresh: an install from before plan 296 gets the path --------------------
mkdir -p "$HASEEN_SYSROOT/etc/systemd/system/multi-user.target.wants" "$HASEEN_SYSROOT/usr/lib/systemd/system-sleep" \
    "$HASEEN_SYSROOT/etc/udev/rules.d"
printf 'ExecStart=/usr/bin/env haseen battery limit restore\n' >"$HASEEN_SYSROOT/etc/systemd/system/haseen-charge-limit.service"
touch "$HASEEN_SYSROOT/etc/systemd/system/multi-user.target.wants/haseen-charge-limit.service"
sed "s|@HASEEN_BIN@|$ROUTER|" "$HOOK_SRC" >"$HASEEN_SYSROOT/usr/lib/systemd/system-sleep/haseen-charge-limit"
real_sudo
capture haseen setup battery-limit refresh --dry-run
assert_status "refresh dry-run succeeds" 0 "$STATUS"
assert_contains "it rewrites the stale unit" "$OUTPUT" "DRYRUN: write /etc/systemd/system/haseen-charge-limit.service (mode 0644):"
assert_not_contains "but not a current hook" "$OUTPUT" "write /usr/lib/systemd/system-sleep/haseen-charge-limit"
assert_not_contains "nor a rule that is not installed" "$OUTPUT" "90-haseen-charge-limit.rules"
assert_contains "and reloads systemd" "$OUTPUT" "DRYRUN: sudo systemctl daemon-reload"
assert_not_contains "enabling nothing" "$OUTPUT" "systemctl enable"
assert_eq "refresh dry-run ran no sudo" "" "$(cat "$SANDBOX/sudo.log")"
capture haseen setup battery-limit on --dry-run --yes
assert_not_contains "a stale install is not 'already on'" "$OUTPUT" "already on"
# The migration does the same on an upgraded machine, for both setups.
mkdir -p "$HASEEN_SYSROOT/usr/lib/systemd/system-sleep"
printf '#!/bin/sh\nexec haseen battery sleep record "$1" "$2"\n' >"$HASEEN_SYSROOT/usr/lib/systemd/system-sleep/haseen-sleep-stats"
MIGRATION="$HASEEN_PATH/migrations/1797370488-root-hooks-by-path.sh"
capture env DRY_RUN=true HASEEN_MIGRATION=1797370488-root-hooks-by-path bash -Eeuo pipefail -c 'source "$1"' _ "$MIGRATION"
assert_status "the migration's dry run succeeds" 0 "$STATUS"
assert_dry_pure "root hooks migration" "$OUTPUT"
assert_contains "it rewrites the stale unit" "$OUTPUT" "    | ExecStart=$ROUTER battery limit restore"
assert_contains "and the stale sleep stats hook" "$OUTPUT" "DRYRUN: write /usr/lib/systemd/system-sleep/haseen-sleep-stats (mode 0755):"
assert_eq "the migration's dry run ran no sudo" "" "$(cat "$SANDBOX/sudo.log")"
rm -f "$HASEEN_SYSROOT/usr/lib/systemd/system-sleep/haseen-sleep-stats"
root_stat off
capture haseen setup battery-limit refresh --dry-run
assert_status "refresh from a tree root may not run still succeeds" 0 "$STATUS"
assert_contains "and says what to do" "$OUTPUT" "turn the restore off (haseen setup battery-limit off)"
assert_not_contains "writing nothing" "$OUTPUT" "DRYRUN:"
rm -rf "$HASEEN_SYSROOT/etc/systemd/system/multi-user.target.wants" "$HASEEN_SYSROOT/etc/systemd/system/haseen-charge-limit.service" \
    "$HASEEN_SYSROOT/usr/lib/systemd/system-sleep/haseen-charge-limit"

unit="$(cat "$UNIT_FILE")"
assert_contains "the unit restores at start" "$unit" "ExecStart=@HASEEN_BIN@ battery limit restore"
assert_contains "the unit records at stop" "$unit" "ExecStop=@HASEEN_BIN@ battery limit save"
assert_contains "the unit is a lasting oneshot" "$unit" "RemainAfterExit=yes"

mkdir -p "$HASEEN_SYSROOT/etc/systemd/system/multi-user.target.wants"
touch "$HASEEN_SYSROOT/etc/systemd/system/multi-user.target.wants/haseen-charge-limit.service"
capture haseen battery limit status
assert_contains "status sees an enabled restore" "$OUTPUT" "restore:   on"
