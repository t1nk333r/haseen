# shellcheck shell=bash
# haseen:covers bin/haseen-battery-history bin/haseen-battery-sleep bin/haseen-setup-sleep-stats
# haseen:covers bin/haseen-battery-limit bin/haseen-setup-battery-limit bin/haseen-battery-status
# haseen:covers share/haseen/default/udev/90-haseen-charge-limit.rules
# haseen:covers share/haseen/systemd/system-sleep/haseen-sleep-stats
# haseen:covers share/haseen/omarchy/bin/omarchy-battery-limit
# haseen:covers share/haseen/shell/plugins/haseen.battery/** tools/fake-upower.py
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Plan 213, Omarchy 4.6's battery work: the charge history from UPower's own
# GetHistory (`haseen battery history`, a stub busctl and the fake UPower),
# a charge to 100% once that the udev rule's `rearm` ends (`haseen battery
# limit once`), the opt-in sleep-drain record (`haseen battery sleep`, the
# system-sleep hook, `haseen setup sleep-stats`), the health and the new
# keys of `haseen battery status --shell`, the panel's pure model under the
# real Qt JS engine, the panel itself in the real Quickshell engine against
# the fake UPower, and the two Omarchy 4.6 fixes haseen was checked for
# (#11161, #19046). Fake power_supply trees under HASEEN_SYSROOT are the
# hardware; sudo runs the command for real inside the sandbox and logs it.

PLUGIN="$HASEEN_PATH/shell/plugins/haseen.battery"
RULE_SRC="$HASEEN_PATH/default/udev/90-haseen-charge-limit.rules"
SLEEP_HOOK_SRC="$HASEEN_PATH/systemd/system-sleep/haseen-sleep-stats"
SHIM="$HASEEN_PATH/omarchy/bin/omarchy-battery-limit"
# The router root runs, by absolute path (plan 296), as haseen_router names it.
ROUTER="$(readlink -f "$REPO/bin")/haseen"

sandbox omarchy46-battery
export HASEEN_INLINE=1
# The sleep hook as the setup installs it.
SLEEP_HOOK="$SANDBOX/haseen-sleep-stats"
sed "s|@HASEEN_BIN@|$ROUTER|" "$SLEEP_HOOK_SRC" >"$SLEEP_HOOK"
chmod +x "$SLEEP_HOOK"

# root_stat on|off — stat(1) answers root_node_stat (lib/common.sh) as if
# root owned every file, modes kept (tests/test-omarchy-guard.sh does the
# same); plant_tree — this tree's router, the battery commands and what they
# source at their own paths in the sysroot, nothing writable by group or
# others. Together: an installed tree only root can change, which the
# setups need before they let root run it (plan 296).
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
plant_tree() {
    local t="$HASEEN_SYSROOT${ROUTER%/bin/haseen}"
    mkdir -p "$t/bin" "$t/share/haseen/lib" "$t/share/haseen/layers/base"
    cp "$REPO/bin/haseen" "$REPO/bin/haseen-battery-limit" "$REPO/bin/haseen-battery-sleep" "$t/bin/"
    cp "$HASEEN_PATH/VERSION" "$t/share/haseen/"
    cp -R "$HASEEN_PATH/lib/"* "$t/share/haseen/lib/"
    cp "$HASEEN_PATH/layers/base/lib.sh" "$t/share/haseen/layers/base/"
    chmod -R go-w "$HASEEN_SYSROOT"
}

# laptop NAME START END [STATUS CAPACITY ONLINE] — a ThinkPad-like BAT0
# holding START-END, and a mains supply.
laptop() {
    local root="$SANDBOX/$1" b="$SANDBOX/$1/sys/class/power_supply/BAT0" ac="$SANDBOX/$1/sys/class/power_supply/AC"
    rm -rf "$root"
    mkdir -p "$b" "$ac" "$root/etc/systemd/system"
    printf 'Battery\n' >"$b/type"
    printf '%s\n' "${4:-Charging}" >"$b/status"
    printf '%s\n' "${5:-60}" >"$b/capacity"
    printf '%s\n' "$2" >"$b/charge_control_start_threshold"
    printf '%s\n' "$3" >"$b/charge_control_end_threshold"
    printf 'Mains\n' >"$ac/type"
    printf '%s\n' "${6:-1}" >"$ac/online"
    export HASEEN_SYSROOT="$root"
    BAT="$b" AC="$ac"
}
held() { echo "$(<"$BAT/charge_control_start_threshold") $(<"$BAT/charge_control_end_threshold")"; }
conf() { cat "$HASEEN_SYSROOT/etc/haseen/charge-limit" 2>/dev/null || true; }
# once — the charge once mark is there (yes/no).
once() { [[ -e $HASEEN_SYSROOT/etc/haseen/charge-once ]] && echo yes || echo no; }
real_sudo() {
    : >"$SANDBOX/sudo.log"
    stub sudo "printf '%s\n' \"\$*\" >>'$SANDBOX/sudo.log'; exec \"\$@\""
}
# restore_on — what `haseen setup battery-limit on` leaves: the rule and the
# enabled unit.
restore_on() {
    mkdir -p "$HASEEN_SYSROOT/etc/udev/rules.d" "$HASEEN_SYSROOT/etc/systemd/system/multi-user.target.wants"
    cp "$RULE_SRC" "$HASEEN_SYSROOT/etc/udev/rules.d/90-haseen-charge-limit.rules"
    touch "$HASEEN_SYSROOT/etc/systemd/system/multi-user.target.wants/haseen-charge-limit.service"
}

# --- once: refused without the rule that ends it, or without a limit ----------
laptop once-off 75 80
real_sudo
capture haseen battery limit once
assert_status "once without 'setup battery-limit on' is refused" 1 "$STATUS"
assert_contains "naming the setup" "$OUTPUT" "haseen setup battery-limit on"
assert_eq "and nothing changed" "75 80" "$(held)"
assert_eq "without running sudo" "" "$(cat "$SANDBOX/sudo.log")"
laptop once-nocap 0 100
restore_on
capture haseen battery limit once
assert_status "once with no limit to lift is refused" 1 "$STATUS"
assert_contains "saying so" "$OUTPUT" "no charge limit to lift"

# --- once: 0-100 now, the limit recorded and the charge once marked -----------
laptop once 75 80 Charging 70 1
restore_on
real_sudo
capture haseen battery limit once --dry-run
assert_status "once --dry-run succeeds" 0 "$STATUS"
assert_contains "it plans the ceiling write" "$OUTPUT" "DRYRUN: echo 100 | sudo tee $BAT/charge_control_end_threshold"
assert_contains "and the mark the rule tests for" "$OUTPUT" "DRYRUN: write $HASEEN_SYSROOT/etc/haseen/charge-once"
assert_eq "dry-run touched nothing" "75 80" "$(held)"
assert_eq "dry-run ran no sudo" "" "$(cat "$SANDBOX/sudo.log")"
capture haseen battery limit once
assert_status "once succeeds" 0 "$STATUS"
assert_eq "the battery charges to 100" "0 100" "$(held)"
assert_contains "the limit to come back to is recorded" "$(conf)" "start=75"
assert_contains "with its ceiling" "$(conf)" "end=80"
assert_eq "and the pending charge is marked" yes "$(once)"
assert_contains "it says when the limit returns" "$OUTPUT" "back to 75-80% when full or unplugged"
capture haseen battery limit status
assert_contains "status shows the charge once" "$OUTPUT" "once:      charging to 100%; back to 75-80% when full or unplugged"
capture haseen battery status --shell
assert_contains "--shell: limit_once" "$OUTPUT" "limit_once	1"
assert_contains "--shell: the limit it returns to" "$OUTPUT" "limit_cap	75-80%"
assert_contains "--shell: the rule is installed" "$OUTPUT" "limit_rearm	1"
assert_contains "--shell: the battery holds 0-100 meanwhile" "$OUTPUT" "threshold	0-100%"

# Charging on the charger: nothing ends it, not save at shutdown nor restore
# at boot or resume.
real_sudo
capture env HASEEN_REARM_SETTLE=0 haseen battery limit rearm
assert_status "rearm while charging succeeds" 0 "$STATUS"
assert_eq "and keeps 0-100" "0 100" "$(held)"
capture haseen battery limit save
assert_eq "save keeps the pending charge" yes "$(once)"
assert_contains "and the limit it returns to" "$(conf)" "end=80"
capture env HASEEN_REARM_SETTLE=0 haseen battery limit restore
assert_eq "restore on the charger keeps charging to 100" "0 100" "$(held)"
assert_eq "none of the three wrote anything" "" "$(cat "$SANDBOX/sudo.log")"

# A charger that drops out for a moment (USB-C renegotiating) is not an unplug.
printf '0\n' >"$AC/online"
(
    sleep 0.3
    printf '1\n' >"$AC/online"
) &
capture env HASEEN_REARM_SETTLE=1 haseen battery limit rearm
wait
assert_eq "a charger back within the settle time keeps the charge" "0 100" "$(held)"

# Full: the limit comes back.
printf 'Full\n' >"$BAT/status"
printf '100\n' >"$BAT/capacity"
real_sudo
capture env HASEEN_REARM_SETTLE=0 haseen battery limit rearm
assert_status "rearm when full succeeds" 0 "$STATUS"
assert_eq "full: the limit is back" "75 80" "$(held)"
assert_eq "and the mark is gone" no "$(once)"
assert_contains "it says so" "$OUTPUT" "charge limit back: 75-80%"
real_sudo
capture env HASEEN_REARM_SETTLE=0 haseen battery limit rearm
assert_eq "rearm without a pending charge writes nothing" "" "$(cat "$SANDBOX/sudo.log")"

# Unplugged: the limit comes back too, after the settle time.
printf 'Charging\n' >"$BAT/status"
printf '85\n' >"$BAT/capacity"
capture haseen battery limit once
printf 'Discharging\n' >"$BAT/status"
printf '0\n' >"$AC/online"
capture env HASEEN_REARM_SETTLE=0 haseen battery limit rearm
assert_eq "unplugged: the limit is back" "75 80" "$(held)"
assert_eq "unplugged: once cleared" no "$(once)"

# set during a charge once ends it.
printf '1\n' >"$AC/online"
capture haseen battery limit once
capture haseen battery limit set 60
assert_eq "set during a charge once applies" "55 60" "$(held)"
assert_eq "and clears the charge once" no "$(once)"

# The controller forgot (0-100) but a limit is recorded: once lifts that one.
laptop once-forgot 0 100
restore_on
mkdir -p "$HASEEN_SYSROOT/etc/haseen"
printf 'start=60\nend=65\n' >"$HASEEN_SYSROOT/etc/haseen/charge-limit"
capture haseen battery limit once
assert_status "once over a recorded limit succeeds" 0 "$STATUS"
assert_contains "the recorded limit is kept" "$(conf)" "end=65"
assert_eq "with once" yes "$(once)"

# Omarchy's toggle turns a pending charge once off.
capture "$SHIM" toggle
assert_status "omarchy-battery-limit toggle during once succeeds" 0 "$STATUS"
assert_eq "toggle: charges to 100 for good" "0 100" "$(held)"
assert_eq "toggle: once cleared" no "$(once)"

# --- the udev rule and setup battery-limit -------------------------------------
rule="$(cat "$RULE_SRC")"
assert_contains "the rule watches a charger going offline" "$rule" 'ATTR{type}=="Mains|USB", ATTR{online}=="0"'
assert_contains "and a battery reporting full" "$rule" 'ATTR{status}=="Full|Not charging"'
assert_eq "both only while a charge once is marked" 2 "$(grep -c 'TEST=="/etc/haseen/charge-once"' "$RULE_SRC")"
assert_eq "both run rearm as root, haseen by the absolute path the setup fills in" 2 "$(grep -c 'RUN+="/usr/bin/env HOME=/root PATH=/usr/bin:/bin @HASEEN_BIN@ battery limit rearm"' "$RULE_SRC")"
laptop setup 75 80
plant_tree
root_stat on
real_sudo
capture haseen setup battery-limit on --dry-run
assert_contains "setup installs the rule" "$OUTPUT" "DRYRUN: write /etc/udev/rules.d/90-haseen-charge-limit.rules (mode 0644):"
assert_contains "naming this haseen by path" "$OUTPUT" "PATH=/usr/bin:/bin $ROUTER battery limit rearm\""
assert_contains "and reloads udev" "$OUTPUT" "DRYRUN: sudo udevadm control --reload"
assert_eq "setup dry-run ran no sudo" "" "$(cat "$SANDBOX/sudo.log")"
# An install from before plan 213: the unit and hook, enabled, no rule.
mkdir -p "$HASEEN_SYSROOT/etc/systemd/system/multi-user.target.wants" "$HASEEN_SYSROOT/usr/lib/systemd/system-sleep"
touch "$HASEEN_SYSROOT/etc/systemd/system/haseen-charge-limit.service" \
    "$HASEEN_SYSROOT/usr/lib/systemd/system-sleep/haseen-charge-limit" \
    "$HASEEN_SYSROOT/etc/systemd/system/multi-user.target.wants/haseen-charge-limit.service"
capture haseen setup battery-limit on --dry-run --yes
assert_not_contains "an older install is not 'already on'" "$OUTPUT" "already on"
assert_contains "it gets the rule" "$OUTPUT" "/etc/udev/rules.d/90-haseen-charge-limit.rules"
capture haseen setup battery-limit status
assert_contains "status: an older install counts as not installed" "$OUTPUT" "installed: no"
capture haseen setup battery-limit off --dry-run --yes
assert_contains "off removes the rule with the unit and hook" "$OUTPUT" \
    "DRYRUN: sudo rm -f /etc/systemd/system/haseen-charge-limit.service /usr/lib/systemd/system-sleep/haseen-charge-limit /etc/udev/rules.d/90-haseen-charge-limit.rules"
assert_contains "and reloads udev" "$OUTPUT" "DRYRUN: sudo udevadm control --reload"
mkdir -p "$HASEEN_SYSROOT/etc/haseen"
printf 'start=75\nend=80\n' >"$HASEEN_SYSROOT/etc/haseen/charge-limit"
: >"$HASEEN_SYSROOT/etc/haseen/charge-once"
capture haseen setup battery-limit off --dry-run --yes
assert_contains "off during a charge once puts the recorded limit back first" "$OUTPUT" "charge_control_end_threshold"
assert_contains "and ends the charge once" "$OUTPUT" "charge-once"
end_at="$(grep -n 'charge_control_end_threshold' <<<"$OUTPUT" | head -n 1 | cut -d: -f1)"
rule_at="$(grep -n 'rm -f .*90-haseen-charge-limit.rules' <<<"$OUTPUT" | head -n 1 | cut -d: -f1)"
assert_eq "the limit comes back before the rule goes" yes "$([[ -n $end_at && -n $rule_at && $end_at -lt $rule_at ]] && echo yes || echo no)"
assert_contains "at the recorded end" "$OUTPUT" "80"
printf 'start=75\nend=0\n' >"$HASEEN_SYSROOT/etc/haseen/charge-limit"
capture haseen setup battery-limit off --dry-run --yes
assert_status "a record edited into nonsense does not stop off" 0 "$STATUS"
assert_contains "it warns" "$OUTPUT" "could not put the recorded limit back"
assert_contains "and still removes the rule" "$OUTPUT" "90-haseen-charge-limit.rules"
printf 'start=75\nend=80\n' >"$HASEEN_SYSROOT/etc/haseen/charge-limit"
rm -f "$HASEEN_SYSROOT/etc/haseen/charge-once"
rm -f "$HASEEN_SYSROOT/etc/systemd/system/multi-user.target.wants/haseen-charge-limit.service" \
    "$HASEEN_SYSROOT/etc/systemd/system/haseen-charge-limit.service"
capture haseen setup battery-limit off --dry-run --yes
assert_contains "a lone leftover hook is still removed" "$OUTPUT" "DRYRUN: sudo rm -f"
root_stat off

# --- haseen battery status: health, and #19046 ---------------------------------
laptop health 75 80 Charging 50 1
printf '41000000\n' >"$BAT/energy_full"
printf '50000000\n' >"$BAT/energy_full_design"
printf '20500000\n' >"$BAT/energy_now"
printf '0\n' >"$BAT/power_now"
capture haseen battery status --shell
assert_contains "health: full against design" "$OUTPUT" "health	82%"
assert_not_contains "no rule, no limit_rearm" "$OUTPUT" "limit_rearm"
assert_not_contains "no charge once, no limit_once" "$OUTPUT" "limit_once"
# Omarchy #19046 (shell/plugins/panels/power/Model.js@v4.6.0-rc2): just after
# plugging in, a battery still reports the charge rate from before, 0 W,
# and Omarchy took that for a threshold holding the charge. haseen holds only
# at or above the limit's ceiling, so a stale 0 W at 50% is still charging.
assert_contains "#19046: a stale 0 W far below the limit is charging" "$OUTPUT" "state	charging"
rm "$BAT/energy_full_design" "$BAT/energy_full" "$BAT/energy_now"
printf '3000000\n' >"$BAT/charge_full"
printf '4000000\n' >"$BAT/charge_full_design"
printf '1500000\n' >"$BAT/charge_now"
printf '12000000\n' >"$BAT/voltage_now"
capture haseen battery status --shell
assert_contains "health from charge files" "$OUTPUT" "health	75%"
printf '4200000\n' >"$BAT/charge_full"
capture haseen battery status --shell
assert_contains "health caps at 100%" "$OUTPUT" "health	100%"

# --- haseen battery sleep: the drain of the last sleep -------------------------
laptop sleep 0 100 Discharging 80 0
printf '50000000\n' >"$BAT/energy_full"
printf '40000000\n' >"$BAT/energy_now"
mkdir -p "$HASEEN_SYSROOT/sys/power/suspend_stats"
printf '[s2idle] deep\n' >"$HASEEN_SYSROOT/sys/power/mem_sleep"
RUN="$HASEEN_SYSROOT/run/haseen"
real_sudo
capture haseen battery sleep record pre suspend --dry-run
assert_contains "pre --dry-run plans the note" "$OUTPUT" "DRYRUN: write $RUN/sleep-pre"
assert_eq "and writes nothing" no "$([[ -e $RUN/sleep-pre ]] && echo yes || echo no)"
capture "$SLEEP_HOOK" pre suspend
assert_status "the hook's pre succeeds" 0 "$STATUS"
assert_contains "pre notes the energy" "$(cat "$RUN/sleep-pre")" "energy_uwh	40000000"
assert_contains "and the charger" "$(cat "$RUN/sleep-pre")" "ac_plugged	0"
# 7 h 20 min asleep, 1.5 Wh (3%) used, 62% of it in the deepest state.
sed -i "s/^at\t.*/at\t$(($(date +%s) - 26400))/" "$RUN/sleep-pre"
printf '38500000\n' >"$BAT/energy_now"
printf '%s\n' "$((26400 * 62 / 100 * 1000000))" >"$HASEEN_SYSROOT/sys/power/suspend_stats/last_hw_sleep"
capture "$SLEEP_HOOK" post suspend
assert_status "the hook's post succeeds" 0 "$STATUS"
last="$(cat "$RUN/last-sleep" 2>/dev/null)"
assert_contains "post: the mode the kernel used" "$last" "mode	s2idle"
assert_contains "post: 3% used" "$last" "delta_pct	3"
assert_contains "post: per hour" "$last" "drain_pct_hr	0.4"
assert_contains "post: in watts" "$last" "drain_w	0.2"
assert_contains "post: the deepest-state share" "$last" "s0ix_pct	62"
assert_eq "post: the note is gone" no "$([[ -e $RUN/sleep-pre ]] && echo yes || echo no)"
capture haseen battery sleep
assert_eq "status: one line" "Last sleep 7h 20m (s2idle): -3%, 0.4%/h, 0.2W, deepest state 62%" "$OUTPUT"
capture haseen battery status --shell
assert_contains "--shell: sleep duration" "$OUTPUT" "sleep_duration	7h 20m"
assert_contains "--shell: drain" "$OUTPUT" "sleep_drain_pct	3%"
assert_contains "--shell: per hour" "$OUTPUT" "sleep_drain_pct_hr	0.4%/h"
assert_contains "--shell: watts" "$OUTPUT" "sleep_drain_w	0.2W"
assert_contains "--shell: deepest state" "$OUTPUT" "sleep_s0ix	62%"
assert_contains "--shell: mode" "$OUTPUT" "sleep_mode	s2idle"
capture "$SLEEP_HOOK" post suspend
assert_eq "post without a note changes nothing" "$last" "$(cat "$RUN/last-sleep")"
capture "$SLEEP_HOOK" thaw
assert_status "an unknown hook phase is a no-op" 0 "$STATUS"

# On the charger, or under 5 minutes: not the sleep's own drain, not shown.
capture "$SLEEP_HOOK" pre hibernate
printf '1\n' >"$AC/online"
sed -i "s/^at\t.*/at\t$(($(date +%s) - 26400))/" "$RUN/sleep-pre"
capture "$SLEEP_HOOK" post hibernate
assert_contains "hibernate keeps its name" "$(cat "$RUN/last-sleep")" "mode	hibernate"
assert_not_contains "and has no deepest-state share" "$(cat "$RUN/last-sleep")" "s0ix_pct"
assert_contains "a charger at the end counts" "$(cat "$RUN/last-sleep")" "ac_plugged	1"
capture haseen battery sleep
assert_eq "status: nothing for a sleep on the charger" "" "$OUTPUT"
capture haseen battery status --shell
assert_not_contains "--shell: no sleep keys" "$OUTPUT" "sleep_"
printf '0\n' >"$AC/online"
capture "$SLEEP_HOOK" pre suspend
sed -i "s/^at\t.*/at\t$(($(date +%s) - 120))/" "$RUN/sleep-pre"
capture "$SLEEP_HOOK" post suspend
capture haseen battery sleep
assert_eq "status: nothing for a two-minute sleep" "" "$OUTPUT"

# A charge-based battery: µAh scaled by the design voltage.
rm "$BAT/energy_full" "$BAT/energy_now"
printf '4000000\n' >"$BAT/charge_full"
printf '2000000\n' >"$BAT/charge_now"
printf '11000000\n' >"$BAT/voltage_min_design"
printf '12600000\n' >"$BAT/voltage_now"
capture haseen battery sleep record pre suspend
assert_contains "charge-based: energy at the design voltage" "$(cat "$RUN/sleep-pre")" "energy_uwh	22000000"

# setup sleep-stats: off by default.
real_sudo
capture haseen setup sleep-stats status
assert_contains "sleep stats are off by default" "$OUTPUT" "installed: no"
# Root runs this haseen around each sleep: never from a checkout (plan 296).
capture haseen setup sleep-stats on --dry-run --yes
assert_status "from a checkout sleep stats are refused" 1 "$STATUS"
assert_contains "saying it must be an installed tree" "$OUTPUT" "must come from an installed haseen only root can change"
assert_not_contains "and planning nothing" "$OUTPUT" "DRYRUN:"
plant_tree
root_stat on
capture haseen setup sleep-stats on --dry-run --yes
assert_contains "on installs the hook" "$OUTPUT" "DRYRUN: write /usr/lib/systemd/system-sleep/haseen-sleep-stats (mode 0755):"
assert_contains "which runs this haseen by path" "$OUTPUT" "exec $ROUTER battery sleep record"
chmod g+w "$HASEEN_SYSROOT${ROUTER}-battery-sleep"
capture haseen setup sleep-stats on --dry-run --yes
assert_status "a command its group can write is refused" 1 "$STATUS"
assert_contains "and named" "$OUTPUT" "${ROUTER}-battery-sleep is writable by its group or by others"
chmod g-w "$HASEEN_SYSROOT${ROUTER}-battery-sleep"
mkdir -p "$HASEEN_SYSROOT/usr/lib/systemd/system-sleep"
cp "$SLEEP_HOOK" "$HASEEN_SYSROOT/usr/lib/systemd/system-sleep/haseen-sleep-stats"
capture haseen setup sleep-stats on --dry-run --yes
assert_contains "on twice is a no-op" "$OUTPUT" "already on"
capture haseen setup sleep-stats refresh --dry-run
assert_eq "refresh leaves a current hook alone" "" "$OUTPUT"
# A hook from before plan 296 looked haseen up on PATH.
printf '#!/bin/sh\nexec haseen battery sleep record "$1" "$2"\n' >"$HASEEN_SYSROOT/usr/lib/systemd/system-sleep/haseen-sleep-stats"
capture haseen setup sleep-stats refresh --dry-run
assert_contains "refresh rewrites an older hook" "$OUTPUT" "DRYRUN: write /usr/lib/systemd/system-sleep/haseen-sleep-stats (mode 0755):"
assert_contains "with the path" "$OUTPUT" "exec $ROUTER battery sleep record"
root_stat off
capture haseen setup sleep-stats refresh --dry-run
assert_status "from a tree root may not run, refresh still succeeds" 0 "$STATUS"
assert_contains "saying what to do" "$OUTPUT" "turn the hook off (haseen setup sleep-stats off)"
assert_not_contains "and writing nothing" "$OUTPUT" "DRYRUN:"
capture haseen setup sleep-stats off --dry-run --yes
assert_contains "off removes the hook and the records" "$OUTPUT" \
    "DRYRUN: sudo rm -f /usr/lib/systemd/system-sleep/haseen-sleep-stats /run/haseen/sleep-pre /run/haseen/last-sleep"
assert_eq "the dry runs ran no sudo" "" "$(cat "$SANDBOX/sudo.log")"

# --- haseen battery history: UPower's GetHistory through busctl ----------------
sandbox omarchy46-battery-history
LOG="$SANDBOX/busctl.log"
stub busctl "printf '%s\n' \"\$*\" >>'$LOG'
case \"\$*\" in
*EnumerateDevices*) echo 'ao 3 \"/org/freedesktop/UPower/devices/line_power_AC\" \"/org/freedesktop/UPower/devices/battery_hidpp_battery_0\" \"/org/freedesktop/UPower/devices/battery_BAT0\"' ;;
*battery_hidpp_battery_0*PowerSupply*) echo 'b false' ;;
*battery_*Type*) echo 'u 2' ;;
*battery_BAT0*PowerSupply*) echo 'b true' ;;
*battery_BAT0*GetHistory*) echo 'a(udu) 5 1700003600 79.5 2 1700000000 80 1 0 50 2 1700007200 101 2 1700001800 80 4' ;;
*) exit 1 ;;
esac"
capture haseen battery history
assert_status "history succeeds" 0 "$STATUS"
assert_eq "oldest first, unstamped and out-of-range points dropped" "1700000000	80	1
1700001800	80	4
1700003600	79.5	2" "$OUTPUT"
assert_contains "the system battery, not the mouse" "$(cat "$LOG")" "org.freedesktop.UPower /org/freedesktop/UPower/devices/battery_BAT0 org.freedesktop.UPower.Device GetHistory suu charge 86400 400"
assert_not_contains "never the line power" "$(cat "$LOG")" "line_power_AC org.freedesktop.UPower.Device"
assert_contains "always the system bus" "$(head -1 "$LOG")" "--system"
: >"$LOG"
capture haseen battery history --hours 2
assert_contains "--hours sets the span" "$(cat "$LOG")" "GetHistory suu charge 7200 400"
for bad in 0 169 x; do
    capture haseen battery history --hours "$bad"
    assert_status "--hours $bad is refused" 1 "$STATUS"
done
capture haseen battery history --bogus
assert_status "an unknown flag is a usage error" 2 "$STATUS"
stub busctl 'exit 1'
capture haseen battery history
assert_status "no UPower: success" 0 "$STATUS"
assert_eq "and nothing" "" "$OUTPUT"

# --- the panel's model under the real Qt JS engine ------------------------------
QML=/usr/lib/qt6/bin/qml
H="$SANDBOX/js"
mkdir -p "$H"
cat >"$H/Units.qml" <<EOF
import QtQuick
import "file://$PLUGIN/BatteryLogic.js" as L
import "file://$PLUGIN/Model.js" as M

Window {
    property int failures: 0

    function eq(name, expected, actual) {
        const e = JSON.stringify(expected), a = JSON.stringify(actual);
        if (e === a)
            console.warn("UNIT-PASS " + name);
        else {
            failures++;
            console.warn("UNIT-FAIL " + name + " expected " + e + " got " + a);
        }
    }

    Component.onCompleted: {
        try {
            run();
        } catch (e) {
            failures++;
            console.warn("UNIT-FAIL exception " + e);
        }
        Qt.exit(failures > 0 ? 1 : 0);
    }

    function run() {
        // Omarchy #11161: a dock or charger weaker than the machine keeps
        // UPower's OnBattery false while the battery drains. haseen reads
        // the battery's own state, never OnBattery, so it warns.
        const weak = { ready: true, isLaptopBattery: true, isPresent: true, percentage: 0.2, state: 2, onBattery: false };
        eq("#11161: a draining battery on a weak charger is discharging", "discharging", L.reading(weak).power);
        eq("#11161: and warns at warnAt", ["warn"], L.step(L.initial(), L.reading(weak), L.config({}), 0).events);
        // Omarchy #19046: the bar's glyph is the charging one for a
        // charging state whatever the rate reads.
        eq("#19046: charging glyph from the state alone", M.glyph(50, true), M.glyph(50, M.isCharging(1)));

        // the charge once pill
        eq("once off", false, M.limitOnce({}));
        eq("once on", true, M.limitOnce({ limit_once: "1" }));
        eq("limit shown: the threshold", 80, M.limitShown({ threshold: "75-80%" }));
        eq("limit shown: during once, the limit it returns to", 80, M.limitShown({ threshold: "0-100%", limit_once: "1", limit_cap: "75-80%" }));
        eq("once offered under a limit with the rule", true, M.onceOffered({ threshold: "75-80%", limit_rearm: "1" }));
        eq("not without the rule", false, M.onceOffered({ threshold: "75-80%" }));
        eq("not at 100%", false, M.onceOffered({ threshold: "0-100%", limit_rearm: "1" }));
        eq("still offered while on", true, M.onceOffered({ threshold: "0-100%", limit_once: "1", limit_cap: "80%", limit_rearm: "1" }));

        // the last sleep
        const slept = { sleep_duration: "7h 20m", sleep_drain_pct: "3%", sleep_drain_pct_hr: "0.4%/h", sleep_drain_w: "0.2W", sleep_s0ix: "62%", sleep_mode: "s2idle" };
        eq("sleep line", "3% in 7h 20m · 0.4%/h · 0.2W · deepest state 62%", M.sleepLine(slept));
        eq("sleep line, deep sleep has no share", "3% in 7h 20m · 0.4%/h · 0.2W", M.sleepLine(Object.assign({}, slept, { sleep_mode: "deep" })));
        eq("no sleep, no line", "", M.sleepLine({}));
        eq("shallow s2idle warns", [true, false, false], [slept, Object.assign({}, slept, { sleep_s0ix: "95%" }), Object.assign({}, slept, { sleep_mode: "deep" })].map(M.sleepShallow));

        // history
        eq("plugged states", [false, true, false, false, true, true, false], [0, 1, 2, 3, 4, 5, 6].map(M.pluggedState));
        eq("history points: sorted, junk dropped", [{ t: 100, p: 80, s: 1 }, { t: 200, p: 79.5, s: 2 }],
           M.historyPoints("200\t79.5\t2\n100\t80\t1\nbad\n300\t101\t2\n0\t5\t2\n"));
        const H0 = 1700000000 - 1700000000 % 3600;
        const now = H0 + 23 * 3600 + 1800;
        const pts = [
            { t: H0 - 600, p: 90, s: 2 },
            { t: H0 + 600, p: 85, s: 2 },
            { t: H0 + 3000, p: 80, s: 1 },
            { t: H0 + 3 * 3600 + 100, p: 95, s: 4 },
            { t: H0 + 5 * 3600, p: 95, s: 2 },
            { t: H0 + 5 * 3600 + 1800, p: 90, s: 2 },
            { t: H0 + 20 * 3600, p: 40, s: 1 },
            { t: H0 + 23 * 3600 + 600, p: 50, s: 1 }
        ];
        const c = M.historyChart(pts, now, 24);
        eq("24 columns", 24, c.columns.length);
        eq("first column starts 23 hours before the current hour", H0, c.columns[0].start);
        eq("level: the hour's last point", 80, c.columns[0].level);
        eq("measured where a point fell", [true, false, false, true], c.columns.slice(0, 4).map(x => x.measured));
        eq("an hour without points keeps the level", 80, c.columns[1].level);
        eq("drain from before the window is left out", 5, c.columns[0].used);
        eq("plugged: from the charging point to the next", 600, c.columns[0].plugged);
        eq("plugged: across whole hours", [3600, 3600, 3600], c.columns.slice(1, 4).map(x => x.plugged));
        eq("plugged until now in the current hour", 1800, c.columns[23].plugged);
        eq("change against the hour before", [0, 0, 15], c.columns.slice(1, 4).map(x => x.change));
        eq("day totals", { plugged: 27600, used: 60 }, { plugged: c.plugged, used: c.used });
        eq("no history: no levels", -1, M.historyChart([], now, 24).columns[23].level);
        eq("summary", "On power 7 h 40 min · 60% used", M.historySummary(c));
        eq("summary off the charger", "Not plugged in · 5% used", M.historySummary(M.historyChart([{ t: H0 + 600, p: 85, s: 2 }, { t: H0 + 1200, p: 80, s: 2 }], now, 24)));
        eq("summary of nothing", "", M.historySummary(M.historyChart([], now, 24)));
        eq("caption", "05:00 · 90% · −5%", M.historyCaption(c.columns[5], "05:00"));
        eq("caption, on power", "03:00 · 95% · on power", M.historyCaption(c.columns[3], "03:00"));
        eq("caption, unmeasured", "06:00 · 90% · no change recorded", M.historyCaption(c.columns[6], "06:00"));
        eq("caption, no reading", "06:00 · no reading", M.historyCaption({ level: -1 }, "06:00"));
    }
}
EOF
if [[ -x $QML ]]; then
    set +e
    units="$(QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 NO_AT_BRIDGE=1 timeout 60 "$QML" "$H/Units.qml" 2>&1)"
    rc=$?
    set -e
    assert_status "qml unit runner exits 0" 0 "$rc"
    while read -r line; do
        assert_eq "js: ${line#*UNIT-FAIL }" "" "fail"
    done < <(grep 'UNIT-FAIL' <<<"$units" || true)
    assert_eq "js unit count" "36" "$(grep -c 'UNIT-PASS' <<<"$units")"
else
    _fail "qml runner missing: $QML"
fi
service="$(cat "$PLUGIN/Service.qml" "$PLUGIN/BatteryLogic.js")"
assert_not_contains "#11161: the warnings never read UPower's OnBattery" "$service" "onBattery"

# --- the fake UPower and the panel in the real engine ---------------------------
QS_BIN=${QS_BIN:-/usr/bin/qs}
if [[ ! -x $QS_BIN ]] || ! command -v dbus-daemon >/dev/null || ! command -v busctl >/dev/null ||
    ! python3 -c 'import dbus, gi' 2>/dev/null; then
    echo "  skip: qs, dbus-daemon, busctl or python3-dbus missing; engine scenarios not run" >&2
    [[ ${HASEEN_REQUIRE_ENGINE:-0} != 1 ]] || _fail "engine required (HASEEN_REQUIRE_ENGINE=1) but qs, dbus-daemon, busctl or python3-dbus is missing"
else
    sandbox omarchy46-battery-engine
    rm -f "$SANDBOX/stubs/qs"
    stub qs 'exit 0'
    now=$(date +%s)
    hist="$SANDBOX/history"
    {
        echo "$((now - 30 * 3600)) 99 2"
        echo "$((now - 20 * 3600)) 90 2"
        echo "$((now - 10 * 3600)) 60 1"
        echo "$((now - 5 * 3600)) 95 4"
        echo "$((now - 1200)) 88 2"
    } >"$hist"
    bus="$(mktemp -d "${TMPDIR:-/tmp}/haseen-213.XXXXXX")"
    dbus-daemon --config-file="$REPO/tools/smoke-session.conf" --fork \
        --address="unix:path=$bus/system" --print-pid=3 3>"$bus/pid"
    FAKE_UPOWER_HISTORY="$hist" DBUS_SYSTEM_BUS_ADDRESS="unix:path=$bus/system" \
        timeout 60 python3 "$REPO/tools/fake-upower.py" Percentage=88 State=2 </dev/null >"$SANDBOX/fake.log" 2>&1 &
    fake=$!
    for _ in $(seq 50); do grep -q ready "$SANDBOX/fake.log" && break; sleep 0.1; done

    capture env DBUS_SYSTEM_BUS_ADDRESS="unix:path=$bus/system" haseen battery history
    assert_eq "fake UPower: the day's points, oldest first" "$((now - 20 * 3600))	90	2
$((now - 10 * 3600))	60	1
$((now - 5 * 3600))	95	4
$((now - 1200))	88	2" "$OUTPUT"
    capture env DBUS_SYSTEM_BUS_ADDRESS="unix:path=$bus/system" busctl --system call org.freedesktop.UPower \
        /org/freedesktop/UPower/devices/DisplayDevice org.freedesktop.UPower.Device GetHistory suu charge 3600 10
    assert_status "fake UPower: the display device has no history" 1 "$STATUS"

    # The panel: a laptop on a charge once, with the rule, after a sleep.
    laptop panel 0 100 Discharging 88 0
    restore_on
    mkdir -p "$HASEEN_SYSROOT/etc/haseen" "$HASEEN_SYSROOT/run/haseen"
    printf 'start=75\nend=80\n' >"$HASEEN_SYSROOT/etc/haseen/charge-limit"
    touch "$HASEEN_SYSROOT/etc/haseen/charge-once"
    printf 'mode\ts2idle\nduration_s\t26400\nac_plugged\t0\ndelta_pct\t3\ndrain_pct_hr\t0.4\ndrain_w\t0.2\ns0ix_pct\t62\n' \
        >"$HASEEN_SYSROOT/run/haseen/last-sleep"
    harness="$SANDBOX/shell"
    mkdir -p "$harness"
    for module in Haseen Compat Ui Commons; do
        ln -s "$HASEEN_PATH/shell/$module" "$harness/$module"
    done
    ln -s "$HASEEN_PATH/shell/plugins" "$harness/plugins"
    cat >"$harness/shell.qml" <<'QML'
import QtQuick
import Quickshell
import "plugins/haseen.battery" as Battery
ShellRoot {
    id: shell

    function find(item, name) {
        if (item.objectName === name)
            return item;
        for (const child of item.children) {
            const hit = find(child, name);
            if (hit)
                return hit;
        }
        return null;
    }

    Battery.Panel {
        id: panel

        pluginId: "haseen.battery"
    }

    Timer {
        interval: 4000
        running: true
        onTriggered: {
            const once = shell.find(panel, "chargeOnce");
            console.warn("RESULT " + JSON.stringify({
                chart: shell.find(panel, "historyChart").visible,
                columns: panel.chart.columns.length,
                measured: panel.chart.columns.filter(c => c.measured).length,
                caption: shell.find(panel, "historyCaption").text,
                once: [once.visible, once.active],
                limit: panel.limit,
                details: panel.details.map(d => d.label + "=" + d.value + (d.warn ? "!" : ""))
            }));
            Qt.quit();
        }
    }
}
QML
    capture env QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        DBUS_SYSTEM_BUS_ADDRESS="unix:path=$bus/system" \
        timeout 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness"
    kill "$fake" "$(cat "$bus/pid")" 2>/dev/null || true
    wait "$fake" 2>/dev/null || true
    rm -rf "$bus"
    if [[ $STATUS == 0 ]]; then _pass; else _fail "panel: harness completes in the real engine (exit $STATUS)" "$(tail -n 20 <<<"$OUTPUT")"; fi
    RESULT="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | head -1)"
    assert_eq "panel: the chart shows" true "$(jq '.chart' <<<"$RESULT")"
    assert_eq "panel: 24 hours" 24 "$(jq '.columns' <<<"$RESULT")"
    assert_eq "panel: four hours with a reading" 4 "$(jq '.measured' <<<"$RESULT")"
    assert_contains "panel: the day's summary under it" "$(jq -r '.caption' <<<"$RESULT")" "% used"
    assert_eq "panel: the 100% once pill is shown and on" "[true,true]" "$(jq -c '.once' <<<"$RESULT")"
    assert_eq "panel: the limit pills show the limit it returns to" 80 "$(jq '.limit' <<<"$RESULT")"
    assert_contains "panel: the last sleep row, in the warning color" "$(jq -r '.details | join("|")' <<<"$RESULT")" \
        "Last sleep=3% in 7h 20m · 0.4%/h · 0.2W · deepest state 62%!"
    assert_contains "panel: health from UPower" "$(jq -r '.details | join("|")' <<<"$RESULT")" "Health=88%"
    shell_out="$(grep -E 'TypeError|ReferenceError|Cannot anchor|Cannot open|Unable to assign' <<<"$OUTPUT" || true)"
    assert_eq "panel: no engine warnings" "" "$shell_out"
fi
