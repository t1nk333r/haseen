# shellcheck shell=bash
# haseen:covers bin/haseen-notification-{dismiss,send,wait} bin/haseen-shell-ipc
# haseen:covers share/haseen/layers/dms/ipc-translate share/haseen/shell/plugins/haseen.pager/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# The notification CLI: wait blocks only until the bus name has an owner, send
# hands notify-send one argv (never a shell string), and dismiss calls the
# haseen.pager IPC verbs that exist.
sandbox notification

# --- haseen notification wait -----------------------------------------------

stub busctl 'exit 0'
start=$SECONDS
capture haseen notification wait --timeout 30
assert_status "wait succeeds once the name has an owner" 0 "$STATUS"
assert_eq "wait returns as soon as the owner is there" fast \
    "$([[ $((SECONDS - start)) -lt 5 ]] && echo fast || echo slow)"

capture haseen notification wait --timeout=2
assert_status "--timeout=N is accepted too" 0 "$STATUS"

stub busctl 'exit 1'
capture haseen notification wait --timeout 1
assert_status "wait fails when nothing claims the name" 1 "$STATUS"
assert_contains "the failure says how long it waited" "$OUTPUT" "within 1s"

capture haseen notification wait --timeout soon
assert_status "a non-numeric timeout is refused" 1 "$STATUS"
assert_contains "the refusal names the unit" "$OUTPUT" "whole seconds"

capture haseen notification wait 5
assert_status "the timeout is an option, not a positional" 2 "$STATUS"

# A dry run plans the wait and never touches the bus.
stub busctl 'echo "STUB-CALLED: busctl $*" >&2; exit 97'
capture haseen notification wait --dry-run --timeout 5
assert_status "wait dry run succeeds" 0 "$STATUS"
assert_dry_pure "wait dry run" "$OUTPUT"
assert_eq "wait dry run prints the plan" \
    "DRYRUN: wait up to 5s for org.freedesktop.Notifications" "$OUTPUT"

# --- haseen notification send -----------------------------------------------

argv="$SANDBOX/argv"
stub notify-send "printf '%s\n' \"\$@\" >'$argv'"

capture haseen notification send -u critical -i battery -t 5000 -r 7 "Headline" "Body"
assert_status "send succeeds" 0 "$STATUS"
assert_eq "send hands notify-send one argv, app name first and text behind --" "-a
haseen
-u
critical
-i
battery
-t
5000
-r
7
--
Headline
Body" "$(cat "$argv")"

# A headline that looks like an option, and a body that starts with a dash, are
# text: `--` keeps them positional and the body slot is never parsed as a flag.
capture haseen notification send "--hint=string:x:y" "-50% off"
assert_eq "dash-leading headline and body stay text" "-a
haseen
--
--hint=string:x:y
-50% off" "$(cat "$argv")"

capture haseen notification send -p --app-name other "Head"
assert_eq "--print-id and --app-name pass through" "-a
other
-p
--
Head" "$(cat "$argv")"

capture haseen notification send -u shout "Head"
assert_status "an unknown urgency is refused" 1 "$STATUS"
assert_contains "the refusal lists the urgencies" "$OUTPUT" "low, normal or critical"

capture haseen notification send -r abc "Head"
assert_status "a non-numeric replace id is refused" 1 "$STATUS"
assert_contains "the refusal says what -r takes" "$OUTPUT" "numeric id"

capture haseen notification send -i
assert_status "an option without its value is refused" 1 "$STATUS"
assert_contains "the refusal names the option" "$OUTPUT" "missing value for -i"

capture haseen notification send
assert_status "send needs a headline" 2 "$STATUS"

# --exec is a real freedesktop action: notify-send -A waits and prints the
# clicked action's name, and the argv runs as the words it was given.
stub clicked-cmd 'printf "CLICKED:%s\n" "$@"'
stub notify-send "printf '%s\n' \"\$@\" >'$argv'; echo 7; echo exec"
capture haseen notification send "Head" --exec clicked-cmd one "two three"
assert_status "a clicked action runs its command" 0 "$STATUS"
assert_eq "the command's argv is not re-split" "CLICKED:one
CLICKED:two three" "$OUTPUT"
assert_contains "the action is offered to the daemon" "$(cat "$argv")" "-A
exec=Open"

stub notify-send "printf '%s\n' \"\$@\" >'$argv'; echo 7"
capture haseen notification send "Head" --exec clicked-cmd one
assert_status "an unanswered notification succeeds" 0 "$STATUS"
assert_eq "an unanswered notification runs nothing" "" "$OUTPUT"

capture haseen notification send "Head" --exec "clicked-cmd one"
assert_status "a quoted command string is refused" 1 "$STATUS"
assert_contains "the refusal shows the unquoted form" "$OUTPUT" "separate words"

stub notify-send "echo 7; echo exec"
capture haseen notification send -p "Head" --exec clicked-cmd x
assert_eq "--print-id with --exec prints the id first, then the command's output" "7
CLICKED:x" "$OUTPUT"

# Not shown (notify-send prints id 0 and waits, or fails): --exec fails and
# runs nothing, so a caller relying on the button can fail closed.
stub notify-send 'echo 0; i=0; while [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done'
capture haseen notification send "Head" --exec clicked-cmd x
assert_status "a notification that was not shown fails" 1 "$STATUS"
assert_not_contains "a notification that was not shown runs nothing" "$OUTPUT" "CLICKED"
stub notify-send 'exit 1'
capture haseen notification send "Head" --exec clicked-cmd x
assert_status "no notification server: --exec fails" 1 "$STATUS"

# Stopped while waiting (review: the battery countdown orphaned notify-send
# and its Cancel): TERM closes the notification through notify-send's SIGINT.
closed="$SANDBOX/closed"
stub notify-send "echo 7; trap 'echo closed >\"$closed\"; exit 0' INT; i=0; while [ \$i -lt 100 ]; do sleep 0.1; i=\$((i+1)); done"
# A background job starts with SIGINT ignored; Quickshell starts it with the default.
env --default-signal=INT haseen notification send "Head" --exec clicked-cmd x >/dev/null 2>&1 &
sender=$!
sleep 0.5
kill -TERM "$sender"
wait "$sender" 2>/dev/null || true
sleep 0.5
assert_eq "TERM closes the notification" "closed" "$(cat "$closed" 2>/dev/null)"

rm -f "$argv"
capture haseen notification send --dry-run -u low "Head" "Body" --exec clicked-cmd a
assert_status "send dry run succeeds" 0 "$STATUS"
assert_dry_pure "send dry run" "$OUTPUT"
assert_contains "send dry run prints the whole call" "$OUTPUT" \
    "DRYRUN: notify-send -a haseen -u low -p -A exec=Open -- Head Body"
assert_contains "send dry run names the click command" "$OUTPUT" "DRYRUN: on click: clicked-cmd a"
assert_eq "send dry run sends nothing" no "$([[ -e $argv ]] && echo yes || echo no)"

# Plan 292: Omarchy 4.6's buttons. Each --action is an -A the daemon shows;
# the clicked one runs its own words with the --with arguments after them.
stub notify-send "printf '%s\n' \"\$@\" >'$argv'; echo 7; echo a1"
capture haseen notification send "Head" "Body" --action Open clicked-cmd open --action Trim clicked-cmd trim --with "/tmp/my file.mp4"
assert_status "a clicked button runs its command" 0 "$STATUS"
assert_eq "the second button runs its words, then --with's, unsplit" "CLICKED:trim
CLICKED:/tmp/my file.mp4" "$OUTPUT"
assert_contains "each button is offered to the daemon" "$(cat "$argv")" "-A
a0=Open
-A
a1=Trim
--
Head
Body"
stub notify-send "echo 7; echo a0"
capture haseen notification send "Head" --action Open clicked-cmd open
assert_eq "a button without --with runs its words alone" "CLICKED:open" "$OUTPUT"
stub notify-send "echo 7; echo a2"
capture haseen notification send "Head" --action Open clicked-cmd open
assert_eq "an answer for a button that is not there runs nothing" "0|" "$STATUS|$OUTPUT"
stub notify-send "echo 7"
capture haseen notification send "Head" --action Open clicked-cmd open --with x
assert_eq "an unanswered notice runs nothing" "0|" "$STATUS|$OUTPUT"
capture haseen notification send "Head" --action Open "clicked-cmd open"
assert_status "a button's quoted command string is refused" 1 "$STATUS"
assert_contains "and the refusal shows the unquoted form" "$OUTPUT" "separate words"
capture haseen notification send "Head" --action Open clicked-cmd --exec clicked-cmd
assert_status "--exec and --action together are refused" 1 "$STATUS"
capture haseen notification send "Head" --with x
assert_status "--with without a button is refused" 1 "$STATUS"
capture haseen notification send "Head" --action A a --action B b --action C c --action D d
assert_status "four buttons are refused" 1 "$STATUS"
capture haseen notification send "Head" --action Open
assert_status "a button without a command is refused" 1 "$STATUS"
rm -f "$argv"
capture haseen notification send --dry-run "Head" --action Open clicked-cmd open --action GIF clicked-cmd gif --with f.mp4
assert_dry_pure "button dry run" "$OUTPUT"
assert_contains "the button dry run names each button's command" "$OUTPUT" "DRYRUN: on Open: clicked-cmd open f.mp4
DRYRUN: on GIF: clicked-cmd gif f.mp4"
assert_eq "the button dry run sends nothing" no "$([[ -e $argv ]] && echo yes || echo no)"

# --- haseen notification dismiss --------------------------------------------

stub qs 'echo "qs: $*"'
capture haseen notification dismiss "Pending haseen migrations"
assert_status "dismiss succeeds" 0 "$STATUS"
assert_eq "dismiss calls the pager with the summary" \
    "qs: -p $HASEEN_PATH/shell ipc call pager dismiss Pending haseen migrations" "$OUTPUT"

# Every card shown, across decks, not only the open one (plan 234).
capture haseen notification dismiss --all
assert_eq "--all dismisses every card shown" "qs: -p $HASEEN_PATH/shell ipc call pager dismissShown" "$OUTPUT"

capture haseen notification dismiss
assert_status "dismiss needs a summary" 2 "$STATUS"
capture haseen notification dismiss a b
assert_status "dismiss takes one argument" 2 "$STATUS"
capture haseen notification dismiss --everything
assert_status "an unknown flag is a usage error" 2 "$STATUS"

capture haseen notification dismiss --dry-run Reminder
assert_status "dismiss dry run succeeds" 0 "$STATUS"
assert_dry_pure "dismiss dry run" "$OUTPUT"
assert_eq "dismiss dry run prints the IPC call" \
    "DRYRUN: haseen-shell-ipc pager dismiss Reminder" "$OUTPUT"

# The verbs the CLI sends exist in the daemon.
pager_qml="$REPO/share/haseen/shell/plugins/haseen.pager/Service.qml"
assert_eq "pager.dismiss(summary) exists" 1 "$(grep -c 'function dismiss(summary: string): string' "$pager_qml")"
assert_eq "pager.dismissShown() exists" 1 "$(grep -c 'function dismissShown(): string' "$pager_qml")"
