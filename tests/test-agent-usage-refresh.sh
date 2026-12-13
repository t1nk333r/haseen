# shellcheck shell=bash
# haseen:covers bin/haseen-agent-usage
# haseen:covers share/haseen/systemd/user/haseen-agent-usage-refresh.service
# haseen:covers share/haseen/systemd/user/haseen-agent-usage-refresh.timer
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# `haseen agent usage` (plan 266): a user timer, off by default, that runs
# haseen's omarchy-agent-usage-update for an Omarchy agents panel that cannot
# reach $OMARCHY_PATH/bin on a machine without Omarchy. Nothing here reaches a
# provider: every run is a dry run or goes to a stub user manager.

sandbox agent-usage-refresh
OMA="$HASEEN_PATH/omarchy/bin"
WANTS="$XDG_CONFIG_HOME/systemd/user/timers.target.wants"
LOG="$SANDBOX/systemctl.log"
: >"$LOG"
stub systemctl "echo \"systemctl \$*\" >>\"$LOG\"
case \" \$* \" in
*' enable --now '*) mkdir -p \"$WANTS\" && ln -sf /dev/null \"$WANTS/haseen-agent-usage-refresh.timer\" ;;
*' disable --now '*) rm -f \"$WANTS/haseen-agent-usage-refresh.timer\" ;;
esac"

capture haseen agent usage status
assert_eq "it is off by default" off "$OUTPUT"
capture haseen agent usage
assert_eq "no argument prints the state" off "$OUTPUT"

capture haseen agent usage on --dry-run
assert_status "on, dry run" 0 "$STATUS"
assert_dry_pure "on" "$OUTPUT"
assert_eq "on enables the timer" "DRYRUN: systemctl --user enable --now haseen-agent-usage-refresh.timer" "$OUTPUT"
assert_eq "and a dry run calls nothing" "" "$(cat "$LOG")"

capture haseen agent usage on
assert_status "on" 0 "$STATUS"
assert_eq "on enables and starts the timer" "systemctl --user enable --now haseen-agent-usage-refresh.timer" "$(cat "$LOG")"
capture haseen agent usage status
assert_eq "and then it is on" on "$OUTPUT"

: >"$LOG"
capture haseen agent usage off
assert_status "off" 0 "$STATUS"
assert_eq "off disables and stops it" "systemctl --user disable --now haseen-agent-usage-refresh.timer" "$(cat "$LOG")"
capture haseen agent usage status
assert_eq "and then it is off" off "$OUTPUT"

stub systemctl 'echo "Unit not found." >&2; exit 1'
capture haseen agent usage on
assert_status "a refused change fails" 1 "$STATUS"
assert_contains "and says which" "$OUTPUT" "systemctl --user enable --now haseen-agent-usage-refresh.timer failed"

capture haseen agent usage sideways
assert_status "an unknown action is refused" 2 "$STATUS"
capture haseen agent usage on off
assert_status "so are two" 2 "$STATUS"

# A refresh is the updater with fresh limits and recent scans, writing where
# an Omarchy agents panel on haseen reads ($XDG_STATE_HOME/haseen/agents/usage).
BIN="$(cd "$HASEEN_PATH/../../bin" && pwd)"
capture haseen agent usage refresh --dry-run
assert_status "refresh, dry run" 0 "$STATUS"
assert_eq "refresh runs the updater for limits" "DRYRUN: $BIN/haseen-agent-usage-update --limits-only" "$OUTPUT"
capture haseen agent usage refresh codex kimi --dry-run
assert_eq "refresh takes the agents to collect (plan 287)" \
    "DRYRUN: $BIN/haseen-agent-usage-update --limits-only codex kimi" "$OUTPUT"
capture "$OMA/omarchy-agent-usage-update" --limits-only --dry-run
assert_contains "whose records land in haseen's usage directory" "$OUTPUT" \
    "haseen-agent-usage-claude --limits-only > $XDG_STATE_HOME/haseen/agents/usage/claude.json"
assert_contains "the CLIProxyAPI collector is one of them" "$OUTPUT" \
    "haseen-agent-usage-cpa --limits-only > $XDG_STATE_HOME/haseen/agents/usage/cpa.json"
assert_not_contains "and runs once, not again under an Omarchy name" "$OUTPUT" "omarchy-agent-usage-claude"

# Each agent's collector is a command of its own (plan 287): the router takes
# the longest match, so `haseen agent usage codex` never reaches this one.
for agent in claude codex cpa fireworks grok kimi; do
    capture haseen agent usage "$agent" --dry-run
    assert_status "haseen agent usage $agent, dry run" 0 "$STATUS"
done
capture haseen agent usage codex --dry-run
assert_eq "it prints the record, not the timer's state" "DRYRUN: collect the codex usage record" "$OUTPUT"
capture haseen agent usage --help
assert_contains "the help names the per-agent commands" "$OUTPUT" "haseen agent usage AGENT"

unit_dir="$HASEEN_PATH/systemd/user"
assert_contains "the service runs a refresh" "$(cat "$unit_dir/haseen-agent-usage-refresh.service")" \
    "ExecStart=/usr/bin/env haseen agent usage refresh"
timer="$(cat "$unit_dir/haseen-agent-usage-refresh.timer")"
assert_contains "the timer starts that service" "$timer" "Unit=haseen-agent-usage-refresh.service"
assert_contains "every five minutes" "$timer" "OnUnitActiveSec=5min"
