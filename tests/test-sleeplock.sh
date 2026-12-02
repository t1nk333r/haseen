# shellcheck shell=bash
# haseen:covers bin/haseen-lock-before-sleep share/haseen/systemd/user/haseen-sleep-lock.service
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Lock before sleep: the screen is locked while logind is still waiting on our
# delay inhibitor, the inhibitor is released so the sleep can happen, and a
# new one is taken after resume.
sandbox sleeplock

log="$SANDBOX/calls"
: >"$log"
# logind's two announcements around one suspend, the way dbus-monitor prints
# them (the boolean is on its own line). The stub then ends, which ends the
# monitor; the pause lets the post-resume inhibitor start before that. The
# first pause lets the first inhibitor, started in the background, log before
# the lock call does (the order check below failed about one run in six).
stub dbus-monitor "sleep 0.3; printf '%s\n' \"signal time=1 sender=:1.3 -> destination=(null) path=/org/freedesktop/login1; interface=org.freedesktop.login1.Manager; member=PrepareForSleep\" '   boolean true' \"signal time=2 sender=:1.3 -> destination=(null) path=/org/freedesktop/login1; interface=org.freedesktop.login1.Manager; member=PrepareForSleep\" '   boolean false'; sleep 0.5"
# The inhibitor records when it is taken and when it is let go.
stub systemd-inhibit "echo \"inhibit \$*\" >>'$log'; trap 'echo release >>\"$log\"; exit 0' TERM; while :; do sleep 0.05; done"
stub haseen "echo \"haseen \$*\" >>'$log'"

HASEEN_LOCK_GRACE=0.1 capture timeout 10 "$REPO/bin/haseen-lock-before-sleep"
# The monitor ending is a failure, so Restart=on-failure brings the watch
# back; exiting 0 left every later sleep unlocked (plan 196).
assert_status "dbus-monitor ending fails the service" 1 "$STATUS"
assert_contains "saying the screen is no longer locked before sleep" "$OUTPUT" "dbus-monitor ended"
assert_contains "the unit restarts it on failure" "$(cat "$HASEEN_PATH/systemd/user/haseen-sleep-lock.service")" "Restart=on-failure"
calls="$(cat "$log")"
assert_contains "a delay inhibitor is held while waiting" "$calls" "inhibit --what=sleep --mode=delay"
assert_contains "the screen is locked when sleep is announced" "$calls" "haseen shell ipc lock lock"
# The clock's resync after resume runs beside the new inhibitor, in no
# fixed order with it, so the order checks leave it out.
assert_contains "after resume the bar clock catches up" "$calls" "haseen shell ipc clock resync"

order="$(grep -v 'clock resync' "$log" | grep -o '^inhibit\|^haseen\|^release' | tr '\n' ' ')"
assert_eq "inhibit, lock, release, then inhibit again after resume" \
    "inhibit haseen release inhibit release " "$order"

# A lock that does not answer must not cancel the sleep: the inhibitor still goes.
: >"$log"
stub haseen "echo \"haseen \$*\" >>'$log'; exit 1"
HASEEN_LOCK_GRACE=0.1 capture timeout 10 "$REPO/bin/haseen-lock-before-sleep"
assert_contains "a failed lock is reported" "$OUTPUT" "sleeping anyway"
order="$(grep -v 'clock resync' "$log" | grep -o '^inhibit\|^haseen\|^release' | tr '\n' ' ')"
assert_eq "and the inhibitor is still released" "inhibit haseen release inhibit release " "$order"

# A shell with no lock plugin answers "unavailable": the sleep goes ahead,
# and the log says it is unlocked (plan 196).
: >"$log"
stub haseen "echo \"haseen \$*\" >>'$log'; echo unavailable"
HASEEN_LOCK_GRACE=0.1 capture timeout 10 "$REPO/bin/haseen-lock-before-sleep"
assert_contains "no lock plugin is reported" "$OUTPUT" "no plugin provides the lock"
order="$(grep -v 'clock resync' "$log" | grep -o '^inhibit\|^haseen\|^release' | tr '\n' ' ')"
assert_eq "and the inhibitor is released all the same" "inhibit haseen release inhibit release " "$order"


# A shell that hangs on the resume-time clock resync must not hold up the
# next sleep's lock: the call gets 3 s (plan 216 review). Two suspends in a
# row; without the timeout the second lock waits out the run's 10 s.
: >"$log"
stub dbus-monitor "sleep 0.3; for b in true false true; do printf '%s\n' \"signal time=1 sender=:1.3 -> destination=(null) path=/org/freedesktop/login1; interface=org.freedesktop.login1.Manager; member=PrepareForSleep\" \"   boolean \$b\"; done; sleep 0.5"
stub haseen "echo \"haseen \$*\" >>'$log'; case \"\$*\" in *'clock resync'*) exec sleep 30 ;; esac"
HASEEN_LOCK_GRACE=0.1 capture timeout 10 "$REPO/bin/haseen-lock-before-sleep"
assert_eq "a hung resync does not stop the next sleep's lock" "2" "$(grep -c 'ipc lock lock' "$log")"
