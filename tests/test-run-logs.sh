# shellcheck shell=bash
# haseen:covers bin/haseen-logs bin/haseen-layer-apply bin/haseen-layer-remove share/haseen/lib/layers.sh
# haseen:covers tests/fixtures/cachyos-grub-plain/** tests/fixtures/cachyos-limine-luks-dualboot/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Run logs (plan 297): start_logging in lib/common.sh keeps a log of each
# update, install and layer run under $XDG_STATE_HOME/haseen/logs, and
# `haseen logs` reads them. tests/test-update-all.sh covers haseen update's
# own log; this file covers the helper, the layer commands, install.sh's dry
# run and haseen logs.

sandbox run-logs
logs="$XDG_STATE_HOME/haseen/logs"
bin="$SANDBOX/bin"
mkdir -p "$bin"

# logged — a command that logs as KIND (update unless $KIND), prints, and
# exits $RC. With $CHILD it first runs itself again as a child; with
# $STAGE=1 it execs itself as stage 2, as haseen update hands over.
cat >"$bin/logged" <<'SH'
#!/usr/bin/env bash
set -Eeuo pipefail
source "$HASEEN_PATH/lib/common.sh"
start_logging "${KIND:-update}" "$@"
echo "hello from ${STAGE:-the run} pid $$"
printf 'Update now? [Y/n] '
echo
echo 'fetch https://bob:hunter2@example.invalid/x.git'
echo 'GITHUB_TOKEN=ghp_aaaaaaaaaaaaaaaaaaaaaaaa and Authorization: Bearer abcdefghijkl'
echo 'tool --password s3cret --api-key=zzz --keep-going'
echo 'to stderr' >&2
if [[ -n ${CHILD:-} ]]; then
    CHILD="" RC="${CHILD_RC:-0}" "$0" child || echo "child exit $?"
fi
if [[ ${STAGE:-} == 1 ]]; then
    exec env STAGE=2 "$0" "$@"
fi
exit "${RC:-0}"
SH
chmod 755 "$bin/logged"
only_log() { find "$logs" -maxdepth 1 -type f -name "${1:-update}-*.log" | sort; }
reset_logs() { rm -rf "$XDG_STATE_HOME/haseen"; }

# --- a run keeps a log ---------------------------------------------------------
capture "$bin/logged" --password x
assert_status "a logged run succeeds" 0 "$STATUS"
file="$(only_log)"
assert_eq "one log, named by kind and time" 1 "$(grep -c . <<<"$file")"
assert_contains "named KIND-YYYYmmddTHHMMSS.log" "$(basename "$file")" "update-2"
if [[ $(basename "$file") =~ ^update-[0-9]{8}T[0-9]{6}\.log$ ]]; then _pass; else _fail "the name is update-<time>.log: $file"; fi
assert_eq "the log is 0600" 600 "$(stat -c %a "$file")"
assert_eq "in a 0700 folder" 700 "$(stat -c %a "$logs")"
assert_eq "latest-update.log points at it" "$(basename "$file")" "$(readlink "$logs/latest-update.log")"
assert_contains "the terminal still gets the output" "$OUTPUT" "hello from the run"
assert_contains "and the prompt" "$OUTPUT" "Update now? [Y/n] "
assert_contains "and stderr" "$OUTPUT" "to stderr"
assert_contains "it names the log" "$OUTPUT" "[*] log: $file"
assert_contains "the terminal's copy is not rewritten" "$OUTPUT" "bob:hunter2@"
body="$(cat "$file")"
assert_contains "the log has the output" "$body" "hello from the run"
assert_contains "and stderr" "$body" "to stderr"
assert_contains "a header names the kind" "$body" "# haseen update log, started "
assert_contains "and the command, its secrets masked" "$body" "# command: logged --password ***"
assert_not_contains "no URL password" "$body" "hunter2"
assert_contains "the URL stays" "$body" "https://***@example.invalid/x.git"
assert_not_contains "no token" "$body" "ghp_aaaa"
assert_contains "NAME_TOKEN= is masked" "$body" "GITHUB_TOKEN=***"
assert_contains "an Authorization header is masked" "$body" "Authorization: ***"
assert_not_contains "no password flag value" "$body" "s3cret"
assert_not_contains "no key flag value" "$body" "zzz"
assert_contains "other flags stay" "$body" "--keep-going"
assert_not_contains "the environment is not dumped" "$body" "XDG_STATE_HOME="

# --- a failure names the log ---------------------------------------------------
reset_logs
capture env RC=3 "$bin/logged"
assert_status "the exit status is kept" 3 "$STATUS"
file="$(only_log)"
assert_contains "a failure names the log" "$OUTPUT" "Error: haseen update failed (exit 3). Its log: $file"
assert_contains "and how to read it" "$OUTPUT" "Read it with: haseen logs show update"
assert_eq "as the last thing it prints" "       Read it with: haseen logs show update" "$(tail -n1 <<<"$OUTPUT")"
assert_contains "the log records it too" "$(cat "$file")" "failed (exit 3)"
capture env RC=130 "$bin/logged"
assert_status "Ctrl-C" 130 "$STATUS"
assert_not_contains "is the user's choice, not a failure" "$OUTPUT" "failed (exit"

# --- a command under a logged one writes into its log -------------------------
reset_logs
capture env CHILD=1 CHILD_RC=5 "$bin/logged"
assert_status "the parent succeeds" 0 "$STATUS"
assert_eq "one log for the whole run" 1 "$(only_log | grep -c .)"
assert_contains "the child's output is in it" "$(cat "$(only_log)")" "hello from the run pid"
assert_eq "both processes wrote to it" 2 "$(grep -c 'hello from the run pid' "$(only_log)")"
assert_contains "the parent saw the child fail" "$OUTPUT" "child exit 5"
assert_not_contains "the child does not end the log" "$OUTPUT" "failed (exit 5)"

# --- an exec (haseen update's second stage) keeps the log and its end ---------
reset_logs
capture env STAGE=1 RC=4 "$bin/logged"
assert_status "the second stage's status" 4 "$STATUS"
assert_eq "one log for both stages" 1 "$(only_log | grep -c .)"
assert_contains "the second stage writes to it" "$(cat "$(only_log)")" "hello from 2"
assert_contains "and its failure names it" "$OUTPUT" "Its log: $(only_log)"
assert_eq "once" 1 "$(grep -c 'Its log:' <<<"$OUTPUT")"

# --- the newest 20 of a kind are kept ------------------------------------------
reset_logs
mkdir -p "$logs"
for d in $(seq -w 1 25); do
    : >"$logs/update-202501${d}T120000.log"
done
: >"$logs/layer-20250101T120000.log"
: >"$logs/notes.txt"
capture "$bin/logged"
new="$(readlink "$logs/latest-update.log")"
assert_eq "20 update logs are kept" 20 "$(only_log | grep -c .)"
assert_eq "the oldest go first" "" "$(find "$logs" -name 'update-2025010[1-6]T*')"
assert_eq "the next oldest stays" 1 "$(find "$logs" -name 'update-20250107T120000.log' | grep -c .)"
assert_eq "the new one stays" 1 "$(find "$logs" -name "$new" | grep -c .)"
assert_eq "another kind's are its own" 1 "$(only_log layer | grep -c .)"
assert_eq "and files that are not logs stay" 1 "$(find "$logs" -name notes.txt | grep -c .)"

# Two runs in one second: the second gets -2, and counts as the newer.
reset_logs
printf '#!/bin/sh\ncase "$1" in +%%Y%%m%%dT%%H%%M%%S) echo 20261216T101500 ;; *) exec /usr/bin/date "$@" ;; esac\n' >"$SANDBOX/stubs/date"
chmod 755 "$SANDBOX/stubs/date"
capture "$bin/logged"
capture "$bin/logged"
assert_eq "the same second gets a suffix" \
    "$logs/update-20261216T101500-2.log"$'\n'"$logs/update-20261216T101500.log" "$(only_log)"
assert_eq "latest is the second" update-20261216T101500-2.log "$(readlink "$logs/latest-update.log")"
# 18 newer ones and a third run in that second make 21: the oldest goes.
for d in $(seq -w 1 18); do
    : >"$logs/update-20261216T1100${d}.log"
done
capture "$bin/logged"
assert_eq "pruning orders the suffix after its second" "" "$(find "$logs" -name 'update-20261216T101500.log')"
assert_eq "and keeps the newer of the two" 1 "$(find "$logs" -name 'update-20261216T101500-2.log' | grep -c .)"
# A run whose clock is behind the logs kept is still the one it keeps.
assert_eq "the run's own log is never pruned" 1 "$(find "$logs" -name 'update-20261216T101500-3.log' | grep -c .)"
assert_eq "so latest points at a file" update-20261216T101500-3.log "$(readlink "$logs/latest-update.log")"
assert_eq "still 20" 20 "$(only_log | grep -c .)"
rm -f "$SANDBOX/stubs/date"

# --- a log that cannot be kept stops nothing -----------------------------------
reset_logs
mkdir -p "$XDG_STATE_HOME/haseen" "$SANDBOX/elsewhere"
ln -s "$SANDBOX/elsewhere" "$logs"
capture "$bin/logged"
assert_status "the run goes on" 0 "$STATUS"
assert_contains "with a warning" "$OUTPUT" "this run keeps no log"
assert_eq "and nothing written through the link" "" "$(ls -A "$SANDBOX/elsewhere")"
rm "$logs"

# --- a dry run keeps none -----------------------------------------------------
reset_logs
capture env DRY_RUN=true CHILD=1 "$bin/logged"
assert_status "a dry run" 0 "$STATUS"
assert_contains "notes that it keeps no log" "$OUTPUT" "[*] dry run: no log is kept (a real run logs to $logs/update-<time>.log)"
assert_eq "once for the run" 1 "$(grep -c 'no log is kept' <<<"$OUTPUT")"
assert_eq "and makes no file" "" "$(ls -A "$XDG_STATE_HOME/haseen" 2>/dev/null)"

# --- the layer commands ---------------------------------------------------------
reset_logs
L="$SANDBOX/layers"
mkdir -p "$L/ok" "$L/broken"
cat >"$L/broken/layer.sh" <<'EOF'
LAYER_SUMMARY="a layer that fails"
LAYER_REQUIRES=()
LAYER_CONFLICTS=()
LAYER_DISTROS=(cachyos arch)
layer_status() { return 1; }
layer_apply() { echo "broken: applying"; return 4; }
EOF
sed 's/a layer that fails/a layer/; s/return 4/return 0/; s/broken: applying/ok: applying/' "$L/broken/layer.sh" >"$L/ok/layer.sh"
fx="$FIXTURES/cachyos-limine-luks-dualboot"
capture env HASEEN_LAYERS_DIR="$L" HASEEN_SYSROOT="$fx" haseen layer apply ok --dry-run
assert_status "a dry-run apply" 0 "$STATUS"
assert_dry_pure "layer apply" "$OUTPUT"
assert_contains "notes that it keeps no log" "$OUTPUT" "[*] dry run: no log is kept"
assert_eq "and keeps none" "" "$(ls -A "$XDG_STATE_HOME/haseen" 2>/dev/null)"
capture env HASEEN_LAYERS_DIR="$L" HASEEN_SYSROOT="$fx" haseen layer apply broken
assert_status "a failed apply" 4 "$STATUS"
file="$(only_log layer)"
assert_eq "keeps a layer log" 1 "$(grep -c . <<<"$file")"
assert_eq "latest-layer.log" "$(basename "$file")" "$(readlink "$logs/latest-layer.log")"
assert_eq "mode 0600" 600 "$(stat -c %a "$file")"
assert_contains "with the layer's output" "$(cat "$file")" "broken: applying"
assert_contains "and its command line" "$(cat "$file")" "# command: haseen-layer-apply broken"
assert_contains "the failure names it" "$OUTPUT" "Error: haseen layer failed (exit 4). Its log: $file"
# A refusal is no run: it keeps no log and leaves the folder as it was
# (tests/test-vapt.sh: a refused VAPT apply changes nothing on disk).
mkdir -p "$L/picky"
sed 's/a layer that fails/a picky layer/; s/^layer_apply.*/layer_precheck() { (($# == 0)) || die "picky takes no arguments"; }\nlayer_apply() { echo "picky: applying"; return 6; }/' \
    "$L/broken/layer.sh" >"$L/picky/layer.sh"
before="$(find "$XDG_STATE_HOME" -printf '%P %T@\n' | sort)"
capture env HASEEN_LAYERS_DIR="$L" HASEEN_SYSROOT="$fx" haseen layer apply picky -- --nope
assert_status "a refused apply" 1 "$STATUS"
assert_contains "says why" "$OUTPUT" "picky takes no arguments"
assert_eq "and changes nothing under the state folder" "$before" "$(find "$XDG_STATE_HOME" -printf '%P %T@\n' | sort)"
capture env HASEEN_LAYERS_DIR="$L" HASEEN_SYSROOT="$fx" haseen layer apply picky -- --nope --dry-run
assert_not_contains "a refused dry run notes nothing either" "$OUTPUT" "no log is kept"
capture env HASEEN_LAYERS_DIR="$L" HASEEN_SYSROOT="$fx" haseen layer apply picky
# (Its apply fails after printing: the stub PATH has no sudo for the marker.)
assert_status "past its precheck it applies" 6 "$STATUS"
assert_contains "once" "$OUTPUT" "picky: applying"
assert_eq "and keeps a log" 2 "$(only_log layer | grep -c .)"
assert_eq "the precheck's output is not doubled" 1 "$(grep -c 'layer picky: a picky layer' <<<"$OUTPUT")"
capture env HASEEN_LAYERS_DIR="$L" HASEEN_SYSROOT="$fx" haseen layer remove nosuch
assert_status "a remove of an unknown layer" 1 "$STATUS"
assert_eq "keeps no log" 2 "$(only_log layer | grep -c .)"
capture env HASEEN_LAYERS_DIR="$L" HASEEN_SYSROOT="$fx" haseen layer remove picky --dry-run
assert_contains "a dry-run remove notes it" "$OUTPUT" "[*] dry run: no log is kept"
capture env HASEEN_LAYERS_DIR="$L" HASEEN_SYSROOT="$fx" haseen layer remove picky --yes
assert_status "a remove the layer cannot do" 1 "$STATUS"
assert_eq "keeps a log" 3 "$(only_log layer | grep -c .)"
assert_contains "and names it" "$OUTPUT" "Its log: $logs/$(readlink "$logs/latest-layer.log")"
assert_contains "which says why" "$(cat "$logs/latest-layer.log")" "layer picky has no remove step"
# Under a command that logs, the layers write into its log.
reset_logs
mkdir -p "$logs"
parent="$logs/install-20261216T090000.log"
: >"$parent"
capture env HASEEN_LOG_FILE="$parent" HASEEN_LOG_KIND=install HASEEN_LOG_OWNER=1 \
    HASEEN_LAYERS_DIR="$L" HASEEN_SYSROOT="$fx" haseen layer apply broken
assert_eq "no layer log of its own" "" "$(only_log layer)"
assert_not_contains "and the opener ends the log, not the layer" "$OUTPUT" "Its log:"

# --- install.sh's dry run -------------------------------------------------------
reset_logs
capture env HASEEN_SYSROOT="$FIXTURES/cachyos-grub-plain" "$REPO/install.sh" --dry-run --tree-only
assert_status "install tree dry-run" 0 "$STATUS"
assert_contains "notes that it keeps no log" "$OUTPUT" "[*] dry run: no log is kept (a real run logs to $logs/install-<time>.log)"
assert_eq "and keeps none" "" "$(ls -A "$XDG_STATE_HOME/haseen" 2>/dev/null)"

# --- haseen logs -----------------------------------------------------------------
reset_logs
capture haseen logs
assert_status "no logs is no error" 0 "$STATUS"
assert_contains "it says where they would be" "$OUTPUT" "no logs yet (they are kept in $logs)"
capture haseen logs show
assert_status "nothing to show" 1 "$STATUS"
capture haseen logs --help
assert_contains "help" "$OUTPUT" "Usage: haseen logs [list] [KIND]"
mkdir -p "$logs"
printf 'old update\n' >"$logs/update-20261214T080000.log"
printf 'new update\n' >"$logs/update-20261215T080000.log"
printf 'second in that second\n' >"$logs/update-20261215T080000-2.log"
printf 'a layer\n' >"$logs/layer-20261216T070000.log"
ln -s update-20261215T080000-2.log "$logs/latest-update.log"
printf 'not a log\n' >"$logs/notes.txt"
capture haseen logs
assert_status "list" 0 "$STATUS"
assert_eq "newest first, each kind" \
    "2026-12-16 07:00:00 layer 2026-12-15 08:00:00 update 2026-12-15 08:00:00 update 2026-12-14 08:00:00 update" \
    "$(awk '{ printf "%s%s %s %s", (NR > 1 ? " " : ""), $1, $2, $3 }' <<<"$OUTPUT")"
assert_eq "the suffix first within its second" "$logs/update-20261215T080000-2.log" "$(sed -n 2p <<<"$OUTPUT" | awk '{ print $NF }')"
assert_not_contains "the latest links are not listed twice" "$OUTPUT" "latest-"
assert_not_contains "other files are not logs" "$OUTPUT" "notes.txt"
capture haseen logs list update
assert_eq "list one kind" 3 "$(grep -c . <<<"$OUTPUT")"
capture haseen logs path
assert_eq "path: the newest of all" "$logs/layer-20261216T070000.log" "$OUTPUT"
capture haseen logs path update
assert_eq "path: the newest of a kind" "$logs/update-20261215T080000-2.log" "$OUTPUT"
capture haseen logs show update
assert_eq "show prints it when not at a terminal" "second in that second" "$OUTPUT"
capture haseen logs show update-20261214T080000.log
assert_eq "show one by name" "old update" "$OUTPUT"
capture haseen logs show "$logs/update-20261214T080000.log"
assert_eq "or by its path" "old update" "$OUTPUT"
capture haseen logs show "$logs/notes.txt"
assert_status "never another file" 1 "$STATUS"
capture haseen logs show /etc/passwd
assert_status "never outside the folder" 1 "$STATUS"
assert_contains "it says so" "$OUTPUT" "not a haseen log: /etc/passwd"
capture haseen logs show install
assert_status "a kind without logs" 1 "$STATUS"
assert_contains "says so" "$OUTPUT" "no install logs yet"
capture haseen logs show update extra
assert_status "too many words" 2 "$STATUS"
