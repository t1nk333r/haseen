# shellcheck shell=bash
# haseen:covers bin/haseen-agent-{list,order,default,add,start,make,instructions}
# haseen:covers share/haseen/lib/agents.sh share/haseen/omarchy/bin/omarchy-agent
# haseen:covers share/haseen/default/hypr/binds.lua plans/205-omarchy46-agents-panel.md
# haseen:covers share/haseen/shell/plugins/haseen.agents/** tools/smoke-session.conf
# haseen:covers bin/haseen-setup-default bin/haseen-agent-account-use share/haseen/lib/agent-accounts.sh
# haseen:covers share/haseen/omarchy/bin/omarchy-default-agent plans/208-omarchy46-agent-fixes.md
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Plan 205: the agents panel's commands. The list and its order, the star
# (the default agent), the "Add an agent" picker against a fixture of sync
# databases, the default agent's launch and its bind, "Make something cool",
# and the shared instructions, which never touch a file that exists. Plan
# 208: Omarchy 4.6's omarchy-agent flags, a saved account key ranking its
# agent's unsplit line, and the panel dropping a list a change overtook.
# Plan 246: a click on a signed-out account signs it in again, one on the
# account in use starts a new session as it, and the usage section lists
# every record in its directory.

AGENT_CMDS=" claude codex grok gemini muse cursor-agent copilot opencode agy kimi pi omp crush ori hermes openclaw "

# agents_sandbox NAME — a sandbox whose PATH sees no agent CLI of this
# machine's: /usr/bin's tools are linked in one by one, the agents left out,
# and $SANDBOX/fake (empty) comes first for the ones a test installs.
agents_sandbox() {
    sandbox "$1"
    local tools="$SANDBOX/tools" f
    mkdir -p "$tools" "$SANDBOX/fake"
    ln -s /usr/bin/* "$tools/"
    for f in $AGENT_CMDS; do
        rm -f "$tools/$f"
    done
    export PATH="$SANDBOX/stubs:$SANDBOX/fake:$REPO/bin:$tools"
    STATE="$HOME/.local/state/haseen"
    # haseen setup default hands the default to the running user manager too.
    stub systemctl 'exit 0'
}

# fake_agent NAME... — an "installed" agent CLI that prints how it was run.
fake_agent() {
    local n
    for n in "$@"; do
        printf '#!/bin/sh\necho "%s ran: $*"\n' "$n" >"$SANDBOX/fake/$n"
        chmod +x "$SANDBOX/fake/$n"
    done
}

keys() { jq -r '[.[].key] | join(" ")' <<<"$1"; }

# --- the list --------------------------------------------------------------------
agents_sandbox agents-list
capture haseen agent list
assert_status "an empty list is not an error" 0 "$STATUS"
assert_contains "it says how to add one" "$OUTPUT" "haseen agent add --list"
assert_eq "an empty list is an empty JSON array" "[]" "$(haseen agent list --json)"

fake_agent claude opencode pi
json="$(haseen agent list --json)"
assert_eq "installed agents, in the catalog's order" "claude opencode pi" "$(keys "$json")"
assert_eq "kinds: a subscription, pay as you go, a harness" "subscription payg harness" "$(jq -r '[.[].kind] | join(" ")' <<<"$json")"
assert_eq "no default yet: no star" "0" "$(jq '[.[] | select(.default)] | length' <<<"$json")"

# OpenCode's providers are named from its auth.json keys; no value is read out.
mkdir -p "$HOME/.local/share/opencode"
printf '{"openrouter":{"type":"api","key":"value-must-not-show"},"fireworks":{"type":"api","key":"value-must-not-show"}}\n' \
    >"$HOME/.local/share/opencode/auth.json"
json="$(haseen agent list --json)"
assert_eq "OpenCode's line names the providers it holds a key for" "fireworks · openrouter" \
    "$(jq -r '.[] | select(.key == "opencode") | .detail' <<<"$json")"
assert_not_contains "and never a key" "$json$(haseen agent list)" "value-must-not-show"

# --- the order ---------------------------------------------------------------------
capture haseen agent order --dry-run pi claude
assert_contains "a dry order prints the write" "$OUTPUT" "DRYRUN: write $STATE/agents/order"
assert_eq "and writes nothing" "no" "$([[ -e $STATE/agents/order ]] && echo yes || echo no)"
assert_dry_pure "agent order" "$OUTPUT"
capture haseen agent order pi claude pi
assert_status "an order is saved" 0 "$STATUS"
assert_eq "a repeated key counts once" "$(printf 'pi\nclaude')" "$(cat "$STATE/agents/order")"
assert_eq "haseen agent order prints it" "$(printf 'pi\nclaude')" "$(haseen agent order)"
assert_eq "the list follows it; one left out keeps its place after" "pi claude opencode" "$(keys "$(haseen agent list --json)")"
capture haseen agent order "../etc" claude
assert_status "a key that is not an agent's is refused" 1 "$STATUS"
assert_eq "and the saved order is unchanged" "$(printf 'pi\nclaude')" "$(cat "$STATE/agents/order")"
printf 'pi\nnot a key\nopencode\n' >"$STATE/agents/order"
assert_eq "a hand-edited order with a bad line still ranks the rest" "pi opencode claude" "$(keys "$(haseen agent list --json)")"

# --- the star: the default agent -----------------------------------------------------
before="$(find "$HOME" -newer "$STATE/agents/order" -type f | sort)"
capture haseen agent default --dry-run opencode
assert_contains "a dry star prints the default's write" "$OUTPUT" "DRYRUN: write $HOME/.config/uwsm/env.d/60-haseen-defaults"
assert_dry_pure "agent default" "$OUTPUT"
assert_eq "and writes nothing" "$before" "$(find "$HOME" -newer "$STATE/agents/order" -type f | sort)"
capture haseen agent default opencode
assert_status "a star sets the default" 0 "$STATUS"
assert_contains "where haseen setup default keeps it" "$(cat "$HOME/.config/uwsm/env.d/60-haseen-defaults")" "export HASEEN_AGENT=opencode"
assert_eq "haseen agent default prints it" "opencode" "$(haseen agent default)"
assert_eq "omarchy-default-agent agrees" "opencode" "$("$HASEEN_PATH/omarchy/bin/omarchy-default-agent")"
assert_eq "the list stars it, and it alone" "opencode" "$(jq -r '[.[] | select(.default) | .key] | join(" ")' <<<"$(haseen agent list --json)")"
assert_contains "the text list marks it" "$(haseen agent list)" "* opencode"
capture haseen agent default nonesuch
assert_status "an unknown agent is refused" 1 "$STATUS"
capture haseen agent default local:qwen
assert_status "a local model that is not set up here is refused (plan 206)" 1 "$STATUS"
capture haseen agent default pi:work
assert_status "an account of an agent without accounts is refused" 1 "$STATUS"
assert_eq "and the default is unchanged" "opencode" "$(haseen agent default)"

# The default stays listed when its CLI goes, so its star still shows.
capture haseen agent default codex
assert_contains "starring an agent that is not installed says so" "$OUTPUT" "not installed yet"
json="$(haseen agent list --json)"
assert_eq "a default that is not installed keeps its line" "false not installed true" \
    "$(jq -r '.[] | select(.key == "codex") | "\(.installed) \(.detail) \(.default)"' <<<"$json")"

# --- accounts: a line each with --accounts ---------------------------------------------
mkdir -p "$STATE/agents/accounts/claude/work"
jq -nc --arg home "$STATE/agents/accounts/claude/work" \
    '{active: "work", switch: "manual", threshold: 95, alert: "",
      accounts: [{id: "main", label: "Main", home: "", primary: true},
                 {id: "work", label: "Work", home: $home, primary: false}]}' >"$STATE/agents/accounts/claude.json"
assert_eq "without --accounts, Claude is one line" "1" "$(jq '[.[] | select(.id == "claude")] | length' <<<"$(haseen agent list --json)")"
haseen agent default claude >/dev/null
json="$(haseen agent list --accounts --json)"
assert_eq "with --accounts, a line per account, keyed id:account" "claude:main claude:work" \
    "$(jq -r '[.[] | select(.id == "claude") | .key] | join(" ")' <<<"$json")"
assert_eq "the star is on the account in use of the default agent" "claude:work" \
    "$(jq -r '[.[] | select(.default) | .key] | join(" ")' <<<"$json")"
assert_eq "each line carries its provider, account and label" "claude main Main false|claude work Work true" \
    "$(jq -r '[.[] | select(.id == "claude") | "\(.provider) \(.account) \(.label) \(.active)"] | join("|")' <<<"$json")"
capture haseen agent default --dry-run claude:main
assert_contains "starring an account switches to it" "$OUTPUT" "DRYRUN: write $STATE/agents/accounts/claude.json"
assert_contains "and makes its agent the default" "$OUTPUT" "60-haseen-defaults"
assert_dry_pure "agent default (account)" "$OUTPUT"
capture haseen agent default claude:main
assert_eq "the account is in use now" "main" "$(jq -r .active "$STATE/agents/accounts/claude.json")"
haseen agent order claude:work opencode >/dev/null
assert_eq "an account's saved place counts; its sibling follows its agent's" "claude:work opencode claude:main pi" \
    "$(keys "$(haseen agent list --accounts --json)")"
# Plan 208: a saved account key still places its agent's single line, when
# the accounts are not split (settings.accounts off, or signed out).
haseen agent order claude:main pi opencode >/dev/null
assert_eq "a saved account key places its agent's unsplit line" "claude pi opencode" \
    "$(keys "$(haseen agent list --json)")"

# --- the picker: what can be added here -------------------------------------------------
agents_sandbox agents-picker
root="$SANDBOX/sysroot"
mkdir -p "$root/etc" "$root/var/lib/pacman/sync" "$root/var/lib/pacman/local"
printf '[options]\n[core]\n[extra]\n[chaotic-aur]\n[omarchy]\n' >"$root/etc/pacman.conf"
printf 'bash\n' >"$root/var/lib/pacman/sync/core.pkgs"
printf 'openai-codex\nopencode\ngemini-cli\n' >"$root/var/lib/pacman/sync/extra.pkgs"
printf 'claude-code\ngithub-copilot-cli\n' >"$root/var/lib/pacman/sync/chaotic-aur.pkgs"
printf 'claude-code\ncursor-cli\n' >"$root/var/lib/pacman/sync/omarchy.pkgs"
export HASEEN_SYSROOT="$root"
fake_agent opencode
all_offers="$(haseen agent add --list --json)"
offers="$(jq -c 'map(select(.section != "local"))' <<<"$all_offers")"
assert_eq "then the local block (plan 206): no repo here carries the engine, so one line says why" "local:none" \
    "$(jq -r '[.[] | select(.section == "local") | "\(.id):\(.source)"] | join(" ")' <<<"$all_offers")"
assert_eq "the picker offers what a binary repo carries or is installed, in order" \
    "claude:chaotic codex:repo:extra gemini:repo:extra cursor-agent:omarchy copilot:chaotic opencode:installed" \
    "$(jq -r '[.[] | "\(.id):\(.source)"] | join(" ")' <<<"$offers")"
assert_eq "Grok and Muse, which only the AUR builds here, are left out" "" \
    "$(jq -r '.[] | select(.id == "grok" or .id == "muse") | .id' <<<"$offers")"
assert_eq "the two blocks" "subscription subscription subscription subscription subscription payg" \
    "$(jq -r '[.[].section] | join(" ")' <<<"$offers")"
assert_eq "how each signs in" "account account first-run command first-run command" \
    "$(jq -r '[.[].login] | join(" ")' <<<"$offers")"
assert_eq "no harness is offered" "" "$(jq -r '.[] | select(.section == "harness") | .id' <<<"$offers")"
capture haseen agent add --list
assert_contains "the text list names the source" "$OUTPUT" "cursor-agent   Cursor     subscription  omarchy"
printf '[options]\n[core]\n[extra]\n' >"$root/etc/pacman.conf"
assert_eq "without Chaotic-AUR and [omarchy], only the official repos and installed" "codex gemini opencode" \
    "$(haseen agent add --list --json | jq -r '[.[] | select(.section != "local") | .id] | join(" ")')"
printf '[options]\n[core]\n[extra]\n[chaotic-aur]\n[omarchy]\n' >"$root/etc/pacman.conf"

# Adding: the package from its source, then the sign-in; dry runs only.
capture haseen agent add --dry-run codex
assert_status "adding Codex plans fine" 0 "$STATUS"
assert_contains "an official package goes through pacman" "$OUTPUT" "DRYRUN: sudo pacman -S --needed openai-codex"
assert_contains "the first agent added becomes the default" "$OUTPUT" "DRYRUN: write $HOME/.config/uwsm/env.d/60-haseen-defaults"
assert_contains "then haseen's account add signs in" "$OUTPUT" "DRYRUN: haseen agent account add codex"
assert_dry_pure "agent add codex" "$OUTPUT"
capture haseen agent add --dry-run cursor-agent
assert_contains "an [omarchy] package comes from [omarchy]" "$OUTPUT" "DRYRUN: sudo pacman -S --needed omarchy/cursor-cli"
assert_contains "then the CLI's own sign-in" "$OUTPUT" "DRYRUN: cursor-agent login"
assert_dry_pure "agent add cursor-agent" "$OUTPUT"
capture haseen agent add --dry-run claude
assert_contains "Chaotic-AUR comes before [omarchy]" "$OUTPUT" "DRYRUN: sudo pacman -S --needed chaotic-aur/claude-code"
assert_dry_pure "agent add claude" "$OUTPUT"
fake_agent claude
capture haseen agent add --dry-run claude
assert_contains "with Claude installed, haseen's account add signs in" "$OUTPUT" "claude auth login"
assert_not_contains "and nothing is installed" "$OUTPUT" "pacman"
assert_dry_pure "agent add claude (installed)" "$OUTPUT"
rm "$SANDBOX/fake/claude"
capture haseen agent add --dry-run opencode
assert_contains "an installed CLI is not installed again" "$OUTPUT" "OpenCode is installed"
assert_not_contains "no pacman for it" "$OUTPUT" "pacman"
assert_contains "OpenCode signs in to a provider with its own login" "$OUTPUT" "DRYRUN: opencode auth login"
capture haseen agent add --dry-run gemini
assert_contains "Gemini asks for its sign-in when it starts" "$OUTPUT" "asks for its sign-in the first time it starts"
capture haseen agent add --dry-run grok
assert_status "an agent only the AUR builds is refused" 1 "$STATUS"
assert_contains "and says why" "$OUTPUT" "builds no coding agent from the AUR"
assert_dry_pure "agent add grok" "$OUTPUT"
capture haseen agent add --dry-run pi
assert_status "a harness is not added" 1 "$STATUS"
capture haseen agent add
assert_status "add needs an agent" 2 "$STATUS"
haseen setup default agent opencode >/dev/null 2>&1
capture haseen agent add --dry-run codex
assert_not_contains "with a default already, adding leaves it" "$OUTPUT" "60-haseen-defaults"
unset HASEEN_SYSROOT

# --- the default agent: haseen agent start and its bind ---------------------------------
agents_sandbox agents-start
fake_agent opencode pi claude
capture haseen agent start --dry-run --pick
assert_contains "with no default, --pick opens the agent menu" "$OUTPUT" "DRYRUN: haseen shell ipc menu toggle setup.default.agent"
haseen agent default pi >/dev/null
capture haseen agent start --dry-run
assert_status "the default starts" 0 "$STATUS"
assert_contains "the default, in a terminal of its own" "$OUTPUT" "-e pi"
capture haseen agent start --dry-run opencode
assert_contains "a named agent instead, with its own flags" "$OUTPUT" "opencode --auto"
assert_not_contains "not the default" "$OUTPUT" "-e pi"
capture "$HASEEN_PATH/omarchy/bin/omarchy-agent" --dry-run --agent opencode
assert_contains "omarchy-agent --agent is the same launch" "$OUTPUT" "opencode --auto"
capture "$HASEEN_PATH/omarchy/bin/omarchy-agent" --dry-run --agent "../x"
assert_status "omarchy-agent refuses a malformed --agent" 1 "$STATUS"
capture haseen agent start --dry-run nonesuch
assert_status "haseen agent start refuses an unknown agent" 1 "$STATUS"
mkdir -p "$STATE/agents/accounts/claude/work"
jq -nc --arg home "$STATE/agents/accounts/claude/work" \
    '{active: "main", switch: "manual", threshold: 95, alert: "",
      accounts: [{id: "main", label: "Main", home: "", primary: true},
                 {id: "work", label: "Work", home: $home, primary: false}]}' >"$STATE/agents/accounts/claude.json"
capture haseen agent start --dry-run claude:work
assert_status "starting an account plans fine" 0 "$STATUS"
assert_contains "starting an account switches to it" "$OUTPUT" "DRYRUN: write $STATE/agents/accounts/claude.json"
assert_contains "then starts its agent" "$OUTPUT" "claude --permission-mode auto"
assert_eq "the switch comes first" "write launch" \
    "$(grep -oE 'DRYRUN: write [^ ]*claude.json|claude --permission-mode auto' <<<"$OUTPUT" |
        sed -e 's/^DRYRUN: write.*/write/' -e 's/^claude --.*/launch/' | head -2 | paste -sd' ')"
assert_dry_pure "agent start" "$OUTPUT"
capture haseen agent start --dry-run claude:nobody
assert_status "an account that does not exist fails" 1 "$STATUS"
assert_not_contains "and starts nothing" "$OUTPUT" "--permission-mode"
# Plan 246: the account in use, clicked in the panel or entered in the
# launcher, starts a new session as it and changes nothing.
capture haseen agent start --dry-run claude:main
assert_status "starting the account in use plans fine" 0 "$STATUS"
assert_contains "it says the account is already in use" "$OUTPUT" "New Claude sessions already use Main."
assert_contains "and starts its agent" "$OUTPUT" "claude --permission-mode auto"
assert_not_contains "without writing the registry" "$OUTPUT" "DRYRUN: write $STATE/agents/accounts/claude.json"

# --- Agents.js for plan 246, in the Qt JS engine -------------------------------------------
QML_BIN=${QML_BIN:-/usr/lib/qt6/bin/qml}
if [[ -x $QML_BIN ]]; then
    js="$SANDBOX/js246"
    mkdir -p "$js"
    cat >"$js/Harness.qml" <<EOF
import QtQuick
import "file://$HASEEN_PATH/shell/plugins/haseen.agents/Agents.js" as A
Item {
    function out(k, v) { console.warn("RESULT " + k + " " + JSON.stringify(v)); }
    Component.onCompleted: {
        const rows = A.agents(JSON.stringify([
            {key: "claude:main", id: "claude", kind: "subscription", name: "Claude", label: "Main", plan: "Max", installed: true, provider: "claude", account: "main", active: true, signedIn: true},
            {key: "claude:work", id: "claude", kind: "subscription", name: "Claude", label: "Work", installed: true, provider: "claude", account: "work", active: false, signedIn: false},
            {key: "claude:spare", id: "claude", kind: "subscription", name: "Claude", label: "Spare", installed: true, provider: "claude", account: "spare", active: false, signedIn: true},
            {key: "claude:lapsed", id: "claude", kind: "subscription", name: "Claude", label: "Lapsed", plan: "Pro", installed: true, provider: "claude", account: "lapsed", active: true, signedIn: false},
            {key: "pi", id: "pi", kind: "harness", name: "Pi", installed: true}]));
        out("reauth", rows.map(r => A.reauthCommand("h", r)));
        out("open", rows.map(r => A.openCommand("h", r)));
        out("use", rows.map(r => A.useCommand("h", r)));
        out("enter", rows.map(r => A.enterCommand("h", r)));
        out("details", rows.map(r => A.detailText(r)));
        out("records", [A.usageRecords(["zai.json", "cpa.json", "copilot.json", "claude.json", ".claude.AbC123", "notes.txt", "claude.json.bak", "codex.json"]), A.usageRecords([]), A.usageRecords(null)]);
        out("names", ["cpa", "kimi", "openrouter", "open-router", "z_ai", ""].map(id => A.usageName(id)));
        const limits = [{label: "Month", percent: 0.25}];
        out("usageNames", [
            A.usage(JSON.stringify({id: "copilot", name: "Copilot", limits: limits}), undefined, 0, "copilot").name,
            A.usage(JSON.stringify({limits: limits}), undefined, 0, "open-router").name,
            A.usage(JSON.stringify({limits: limits}), undefined, 0, "cpa").name,
            A.usage(JSON.stringify({id: "kimi", limits: limits})).name]);
        Qt.quit();
    }
}
EOF
    qml_out="$(cd "$js" && QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 timeout 30 "$QML_BIN" Harness.qml 2>&1 | sed -n 's/^.*RESULT //p')"
    r() { sed -n "s/^$1 //p" <<<"$qml_out"; }
    assert_eq "Agents: a signed-out account signs in again in the floating terminal; the rest ask for nothing" \
        '[[],["h","config","terminal","--","h","agent","account","add","claude","--reauth","work"],[],["h","config","terminal","--","h","agent","account","add","claude","--reauth","lapsed"],[]]' "$(r reauth)"
    assert_eq "Agents: a click opens the sign-in for a signed-out account, the agent for the one in use, nothing for the rest" \
        '[["h","agent","start","claude:main"],["h","config","terminal","--","h","agent","account","add","claude","--reauth","work"],[],["h","config","terminal","--","h","agent","account","add","claude","--reauth","lapsed"],[]]' "$(r open)"
    assert_eq "Agents: which the click switches to instead" \
        '[[],["h","agent","account","use","claude","work"],["h","agent","account","use","claude","spare"],[],[]]' "$(r use)"
    assert_eq "Agents: Enter signs a signed-out account in again, and starts the rest" \
        '[["h","agent","start","claude:main"],["h","config","terminal","--","h","agent","account","add","claude","--reauth","work"],["h","agent","start","claude:spare"],["h","config","terminal","--","h","agent","account","add","claude","--reauth","lapsed"],["h","agent","start","pi"]]' "$(r enter)"
    assert_eq "Agents: a signed-out account's line says a click signs it in again" \
        '["in use · Max","signed out, click to sign in again","click to use","in use · Pro · signed out, click to sign in again","Agent"]' "$(r details)"
    assert_eq "Agents: every usage record, the known six first in their order, then the rest by name" \
        '[["claude","codex","cpa","copilot","zai"],[],[]]' "$(r records)"
    assert_eq "Agents: a record's readable name, a known one's label first" \
        '["CLIProxyAPI","Kimi","Openrouter","Open Router","Z Ai",""]' "$(r names)"
    assert_eq "Agents: a record's own name wins; one that names nothing is called by its file" \
        '["Copilot","Open Router","CLIProxyAPI","Kimi"]' "$(r usageNames)"
else
    echo "  skip: $QML_BIN not installed, Agents.js for plan 246 not exercised" >&2
fi

# --- Omarchy 4.6's omarchy-agent flags (plan 208) ------------------------------------------
# Omarchy's own tools pass these: omarchy-agent-resume@v4.6.0-rc2:199 and :363,
# omarchy-agent-make@v4.6.0-rc2:50, omarchy-models-launchers@v4.6.0-rc2:100.
OA="$HASEEN_PATH/omarchy/bin/omarchy-agent"
capture "$OA" --check --agent claude
assert_status "--check: a launch that would work" 0 "$STATUS"
assert_eq "and it starts nothing" "" "$OUTPUT"
capture "$OA" --check --agent claude --session 0f1e2d
assert_status "--check with --session (resume's check)" 0 "$STATUS"
capture "$OA" --check --agent claude --continue
assert_status "--check with --continue" 0 "$STATUS"
capture "$OA" --check --agent codex
assert_status "--check never asks whether the CLI is installed, as 4.6's" 0 "$STATUS"
capture "$OA" --check --agent grok --continue
assert_status "--check: an agent that cannot resume" 2 "$STATUS"
assert_contains "says so" "$OUTPUT" "grok does not support --session or --continue"
capture "$OA" --check --agent claude --session a --continue
assert_status "--session and --continue together" 2 "$STATUS"
capture "$OA" --check --agent nonesuch
assert_status "--check: an agent haseen cannot start" 1 "$STATUS"
capture "$OA" --check --session
assert_status "--session needs a value" 1 "$STATUS"
capture "$OA" --dry-run --inline --agent claude --session 0f1e2d
assert_contains "--session reopens Claude's session" "$OUTPUT" "claude --permission-mode auto --resume 0f1e2d"
capture "$OA" --dry-run --inline --agent claude --continue
assert_contains "--continue, Claude's" "$OUTPUT" "claude --permission-mode auto --continue"
capture "$OA" --dry-run --inline --agent opencode --session ses_1
assert_contains "OpenCode's" "$OUTPUT" "opencode --auto --session ses_1"
capture "$OA" --dry-run --inline --agent pi --continue
assert_contains "Pi's" "$OUTPUT" "pi --continue"
fake_agent codex
capture "$OA" --dry-run --inline --agent codex --continue
assert_contains "Codex's" "$OUTPUT" "codex --approve-for-me resume --last"
capture "$OA" --dry-run --inline --agent codex --session 019a
assert_contains "Codex's, by id" "$OUTPUT" "codex --approve-for-me resume 019a"
rm "$SANDBOX/fake/codex"
capture "$OA" --dry-run --inline --agent claude "--account-home=$HOME/homes/side"
assert_contains "--account-home starts Claude in that home" "$OUTPUT" \
    "env -u CLAUDE_CONFIG_DIR OMARCHY_AGENT_CLAUDE_HOME=$HOME/homes/side CLAUDE_CONFIG_DIR=$HOME/homes/side claude"
capture "$OA" --dry-run --inline --agent claude --account-home=
assert_contains "an empty one is the primary account" "$OUTPUT" "env -u CLAUDE_CONFIG_DIR OMARCHY_AGENT_CLAUDE_HOME= claude"
capture "$OA" --dry-run --agent claude --app-id=org.omarchy.claude
assert_status "--app-id plans fine" 0 "$STATUS"
assert_contains "--app-id names the window" "$OUTPUT" "--app-id=org.omarchy.claude -e"
assert_contains "of the agent's launch" "$OUTPUT" "claude --permission-mode auto"
capture env CLAUDE_CONFIG_DIR="$HOME/explicit" "$OA" --dry-run --agent claude --app-id=org.omarchy.claude
assert_contains "an explicit home travels in a window's command" "$OUTPUT" "env CLAUDE_CONFIG_DIR=$HOME/explicit claude"
# omarchy-agent-resume@v4.6.0-rc2:363, all of it at once.
capture "$OA" --dry-run --agent claude --app-id=org.omarchy.agent --session s1 "--account-home=$HOME/homes/side" --prompt "go on"
assert_status "resume's launch line is accepted" 0 "$STATUS"
assert_contains "and runs as asked" "$OUTPUT" "CLAUDE_CONFIG_DIR=$HOME/homes/side claude --permission-mode auto --resume s1 -- go on"
capture "$OA" --local-model qwen3.8-27b --app-id=org.omarchy.local
assert_status "--local-model is accepted, and fails with no local model set up (plan 206)" 1 "$STATUS"
assert_not_contains "no longer waiting for a plan" "$OUTPUT" "plan 206"
# --provider: OpenCode on the provider's model; a fixture OpenCode lists them.
cat >"$SANDBOX/fake/opencode" <<'SH'
#!/bin/sh
if [ "$1" = models ]; then
    printf '%s\n' fireworks-ai/accounts/fireworks/models/kimi-k2 \
        fireworks-ai/accounts/fireworks/models/deepseek-v4p1-flash openrouter/qwen/qwen3
    exit 0
fi
echo "opencode ran: $*"
SH
chmod +x "$SANDBOX/fake/opencode"
capture "$OA" --dry-run --inline --provider fireworks
assert_contains "--provider opens OpenCode on the provider's first model" "$OUTPUT" \
    'OPENCODE_CONFIG_CONTENT={"model":"fireworks-ai/accounts/fireworks/models/kimi-k2"} opencode --auto --standalone'
mkdir -p "$STATE/agents/usage"
printf '{"modelUsage":{"kimi-k2":{"input":5},"deepseek-v4.1-flash":{"input":900,"output":40}}}\n' >"$STATE/agents/usage/fireworks.json"
capture "$OA" --dry-run --inline --provider fireworks --agent claude
assert_contains "the model its usage record spent most on, in OpenCode even with --agent" "$OUTPUT" \
    '{"model":"fireworks-ai/accounts/fireworks/models/deepseek-v4p1-flash"} opencode --auto'
mkdir -p "$HOME/.local/state/opencode"
printf '{"recent":[{"providerID":"openrouter","modelID":"qwen/qwen3"},{"providerID":"fireworks-ai","modelID":"accounts/fireworks/models/kimi-k2"}]}\n' \
    >"$HOME/.local/state/opencode/model.json"
capture "$OA" --dry-run --inline --provider fireworks
assert_contains "the one OpenCode last used there wins" "$OUTPUT" '{"model":"fireworks-ai/accounts/fireworks/models/kimi-k2"}'
capture "$OA" --dry-run --inline --provider synthetic
assert_contains "a provider OpenCode lists no model for opens as it is" "$OUTPUT" "DRYRUN: opencode --auto"
assert_not_contains "with no model pinned" "$OUTPUT" "OPENCODE_CONFIG_CONTENT"
capture "$OA" --check --provider "../x"
assert_status "a malformed provider is refused" 1 "$STATUS"
fake_agent opencode

binds="$HASEEN_PATH/default/hypr/binds.lua"
assert_contains "SUPER + SHIFT + CTRL + A opens the default agent" "$(cat "$binds")" \
    'b("SUPER + SHIFT + CTRL + A", "Default agent", "haseen agent start --pick")'
assert_eq "nothing else is bound to it" "1" "$(grep -cE '"SUPER \+ SHIFT \+ CTRL \+ A"' "$binds")"
assert_eq "the console still opens a console (plan 105)" "1" \
    "$(grep -cF 'b("SUPER + code:49", "Console", haseen.console.toggle())' "$binds")"
assert_contains "the owner's approval is recorded" "$(cat "$REPO/CLAUDE.md")" \
    "SUPER + SHIFT + CTRL + A opens the default agent (owner, 2026-12-01, plan 205)"

# --- make something cool -----------------------------------------------------------------
capture haseen agent make --dry-run theme
assert_status "make theme" 0 "$STATUS"
assert_contains "the default agent makes a theme" "$OUTPUT" "Make me a new haseen theme"
assert_contains "with the haseen guide for it" "$OUTPUT" "agents/skills/haseen/theming.md"
assert_contains "in the default agent" "$OUTPUT" "-e pi"
capture haseen agent make --dry-run plugin
assert_contains "the default agent makes a plugin from haseen plugin new" "$OUTPUT" "haseen plugin new"
assert_contains "with the plugin guide" "$OUTPUT" "agents/skills/haseen/plugins.md"
capture haseen agent make --dry-run --agent claude theme
assert_contains "--agent names the agent that makes it" "$OUTPUT" "claude --permission-mode auto"
assert_contains "the same theme prompt" "$OUTPUT" "Make me a new haseen theme"
capture haseen agent make --dry-run --provider fireworks plugin
assert_contains "--provider makes it in OpenCode" "$OUTPUT" "opencode --auto"
capture haseen agent make --dry-run --agent
assert_status "--agent needs a value" 2 "$STATUS"
capture haseen agent make --dry-run app
assert_status "no app starter: Omarchy's needs its Studio" 2 "$STATUS"
assert_dry_pure "agent make" "$OUTPUT"

# --- the instructions: never a file that exists ---------------------------------------------
agents_sandbox agents-instructions
mkdir -p "$HOME/.agents" "$HOME/.claude" "$HOME/.codex" "$HOME/.config/opencode" "$HOME/.pi/agent" "$HOME/elsewhere"
printf 'the owner rules\n' >"$HOME/.agents/AGENTS.md"
printf 'my claude rules\n' >"$HOME/.claude/CLAUDE.md"
ln -s "$HOME/elsewhere/rules.md" "$HOME/.config/opencode/AGENTS.md"
ln -s "$HOME/elsewhere/AGENTS.md" "$HOME/.pi/agent/AGENTS.md"
snapshot() { find "$HOME" -printf '%p %y %s %l\n' | sort; md5sum "$HOME/.agents/AGENTS.md" "$HOME/.claude/CLAUDE.md"; }
before="$(snapshot)"
capture haseen agent instructions --dry-run
assert_status "a dry run plans fine" 0 "$STATUS"
assert_eq "and changes nothing" "$before" "$(snapshot)"
assert_dry_pure "agent instructions" "$OUTPUT"
capture haseen agent instructions
assert_status "instructions" 0 "$STATUS"
assert_eq "the shared file the owner has is untouched" "the owner rules" "$(cat "$HOME/.agents/AGENTS.md")"
assert_eq "an agent's own file is untouched, and not made a link" "my claude rules|file" \
    "$(cat "$HOME/.claude/CLAUDE.md")|$([[ -f $HOME/.claude/CLAUDE.md && ! -L $HOME/.claude/CLAUDE.md ]] && echo file || echo changed)"
assert_contains "and named as kept" "$OUTPUT" "kept ~/.claude/CLAUDE.md"
assert_eq "a dangling link of the user's is never relinked" "$HOME/elsewhere/rules.md" "$(readlink "$HOME/.config/opencode/AGENTS.md")"
assert_eq "nor a link to somewhere else" "$HOME/elsewhere/AGENTS.md" "$(readlink "$HOME/.pi/agent/AGENTS.md")"
assert_eq "where nothing was, it links" "$HOME/.agents/AGENTS.md" "$(readlink "$HOME/.codex/AGENTS.md")"
assert_eq "an agent never used gets nothing" "no" "$([[ -e $HOME/.grok ]] && echo yes || echo no)"
again="$(snapshot)"
capture haseen agent instructions
assert_eq "a second run changes nothing" "$again" "$(snapshot)"
# The tilde is the command's own text, not a path for the shell.
# shellcheck disable=SC2088
assert_contains "and says it is linked already" "$OUTPUT" "~/.codex/AGENTS.md: linked already"

agents_sandbox agents-instructions-fresh
mkdir -p "$HOME/.codex"
printf '#!/bin/sh\necho "editor: $*"\n' >"$SANDBOX/fake/fake-editor"
chmod +x "$SANDBOX/fake/fake-editor"
capture env EDITOR=fake-editor haseen agent instructions --edit
assert_contains "with nothing there, the shared file is created" "$(cat "$HOME/.agents/AGENTS.md")" "Your instructions for every coding agent"
assert_eq "and linked" "$HOME/.agents/AGENTS.md" "$(readlink "$HOME/.codex/AGENTS.md")"
assert_contains "--edit opens it in the editor" "$OUTPUT" "editor: $HOME/.agents/AGENTS.md"

agents_sandbox agents-instructions-dangling
mkdir -p "$HOME/.agents" "$HOME/.codex" "$HOME/.config"
ln -s "$HOME/gone/AGENTS.md" "$HOME/.agents/AGENTS.md"
capture env EDITOR=fake-editor haseen agent instructions --edit
assert_status "a shared file that links to nothing is no error" 0 "$STATUS"
assert_eq "it is kept as it is" "$HOME/gone/AGENTS.md" "$(readlink "$HOME/.agents/AGENTS.md")"
assert_contains "and named" "$OUTPUT" "a link to nothing"
assert_eq "no agent is linked to it" "no" "$([[ -e $HOME/.codex/AGENTS.md || -L $HOME/.codex/AGENTS.md ]] && echo yes || echo no)"
assert_eq "crush's place waits for crush" "no" "$([[ -L $HOME/.config/AGENTS.md ]] && echo yes || echo no)"
assert_not_contains "and no editor opens on it" "$OUTPUT" "editor:"

agents_sandbox agents-instructions-editor
mkdir -p "$HOME/.codex"
printf '#!/bin/sh\necho "editor: $*"\n' >"$SANDBOX/fake/fake-editor"
chmod +x "$SANDBOX/fake/fake-editor"
capture env EDITOR="fake-editor --wait" haseen agent instructions --edit
assert_contains "an EDITOR with arguments works" "$OUTPUT" "editor: --wait $HOME/.agents/AGENTS.md"
capture haseen agent instructions --dry-run
assert_not_contains "a dry run claims no link it did not make" "$OUTPUT" "linked ~/"

# Plan 208: a file that appears between the check and the write (a dotfiles
# sync, a second run) is kept. The race is staged in mkdir, which runs after
# the check and before the shared file is created.
agents_sandbox agents-instructions-race
mkdir -p "$HOME/.codex"
stub mkdir "/usr/bin/mkdir \"\$@\" || exit
[ -d '$HOME/.agents' ] && [ ! -e '$HOME/.agents/AGENTS.md' ] && printf 'appeared meanwhile\\n' >'$HOME/.agents/AGENTS.md'
exit 0"
capture haseen agent instructions
assert_status "a file that appears meanwhile is no error" 0 "$STATUS"
assert_eq "and it is kept, never written over" "appeared meanwhile" "$(cat "$HOME/.agents/AGENTS.md")"
assert_contains "and named as kept" "$OUTPUT" "yours already"
assert_eq "agents still link to it" "$HOME/.agents/AGENTS.md" "$(readlink "$HOME/.codex/AGENTS.md")"
rm "$SANDBOX/stubs/mkdir"

agents_sandbox agents-legacy-default
fake_agent claude pi
mkdir -p "$HOME/.config/omarchy/defaults"
printf 'pi\n' >"$HOME/.config/omarchy/defaults/agent"
assert_eq "Omarchy's older default still gets the star" "pi" \
    "$(jq -r '[.[] | select(.default) | .key] | join(" ")' <<<"$(haseen agent list --json)")"

agents_sandbox agents-one-account
fake_agent claude
# The main login, signed in: the identity haseen reads from Claude's own
# files (made-up values, no token).
mkdir -p "$HOME/.claude"
printf '{"claudeAiOauth":{"rateLimitTier":"default_claude_max_20x","subscriptionType":"max"}}\n' >"$HOME/.claude/.credentials.json"
printf '{"oauthAccount":{"accountUuid":"fixture-id","emailAddress":"main@example.com"}}\n' >"$HOME/.claude.json"
json="$(haseen agent list --accounts --json)"
assert_eq "one signed-in account still gets its own line, as the accounts section had" "claude:main true" \
    "$(jq -r '[.[] | select(.id == "claude") | "\(.key) \(.signedIn)"] | join("|")' <<<"$json")"
assert_eq "with its plan" "yes" "$(jq -r '[.[] | select(.key == "claude:main") | .plan != ""] | if .[0] then "yes" else "no" end' <<<"$json")"
rm -f "$HOME/.claude.json"
assert_eq "one account nobody is signed in to is the plain agent line" "claude" \
    "$(jq -r '[.[] | select(.id == "claude") | .key] | join(" ")' <<<"$(haseen agent list --accounts --json)")"

# --- the panel in the real engine ------------------------------------------------------------
# Panel.qml in Quickshell, offscreen, read back through its own test hook
# (settings.debugIpc), called in-process; no keystroke is injected. The panel
# runs the real haseen agent commands against this sandbox.
QS_BIN=${QS_BIN:-/usr/bin/qs}
if [[ ! -x $QS_BIN ]] || ! command -v dbus-run-session >/dev/null; then
    if [[ ${HASEEN_REQUIRE_ENGINE:-} == 1 ]]; then
        _fail "the agents panel in the real engine" "qs or dbus-run-session missing"
    else
        echo "  skip: qs or dbus-run-session missing; the agents panel was not run" >&2
    fi
else
    agents_sandbox agents-engine
    fake_agent claude opencode pi
    haseen agent default claude >/dev/null 2>&1
    haseen agent order pi >/dev/null
    mkdir -p "$STATE/agents/accounts/claude/work"
    jq -nc --arg home "$STATE/agents/accounts/claude/work" \
        '{active: "work", switch: "manual", threshold: 95, alert: "",
          accounts: [{id: "main", label: "Main", home: "", primary: true},
                     {id: "work", label: "Work", home: $home, primary: false}]}' >"$STATE/agents/accounts/claude.json"
    root="$SANDBOX/sysroot"
    mkdir -p "$root/etc" "$root/var/lib/pacman/sync" "$root/var/lib/pacman/local" "$root/proc"
    printf '[options]\n[extra]\n[omarchy]\n' >"$root/etc/pacman.conf"
    printf 'openai-codex\nopencode\n' >"$root/var/lib/pacman/sync/extra.pkgs"
    printf 'cursor-cli\n' >"$root/var/lib/pacman/sync/omarchy.pkgs"
    harness="$SANDBOX/shell"
    mkdir -p "$harness"
    for module in Haseen Compat Ui Commons; do
        ln -s "$HASEEN_PATH/shell/$module" "$harness/$module"
    done
    ln -s "$HASEEN_PATH/shell/plugins" "$harness/plugins"
    cat >"$harness/shell.qml" <<'QML'
import QtQuick
import Quickshell
import qs.Haseen
import "plugins/haseen.agents" as Agents
ShellRoot {
    id: shell

    property int step: 0

    function hook(): var {
        for (const o of panel.data)
            if (o && o.target === "haseen.agents")
                return o;
        return null;
    }

    FloatingWindow {
        implicitWidth: 480
        implicitHeight: 800
        visible: true

        Agents.Panel {
            id: panel

            pluginId: "haseen.agents"
            settings: ({debugIpc: true, accounts: true})
        }
    }

    // Step 0 reads the list, step 1 opens "Add an agent", step 2 reads it.
    Timer {
        interval: 1500
        repeat: true
        running: true
        onTriggered: {
            const h = shell.hook();
            console.warn("STATE " + shell.step + " " + h.state());
            if (shell.step === 0)
                h.picker();
            if (shell.step >= 1) {
                Qt.quit();
                return;
            }
            shell.step++;
        }
    }
}
QML
    run="$(mktemp -d "$SANDBOX_RUN/r.XXXXXX")"
    chmod 700 "$run"
    setsid env XDG_RUNTIME_DIR="$run" HASEEN_SYSROOT="$root" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' \
        QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout -k 5 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness" \
        >"$SANDBOX/qs.out" 2>&1 &
    group=$!
    STATUS=0
    wait "$group" || STATUS=$?
    kill -- -"$group" 2>/dev/null || true
    OUTPUT="$(cat "$SANDBOX/qs.out")"
    assert_status "the panel runs in the real engine" 0 "$STATUS"
    state() { sed -n "s/^.*STATE $1 //p" <<<"$OUTPUT" | head -1 | jq -r "$2"; }
    assert_eq "the panel lists and scans when it opens" "true true false" "$(state 0 '"\(.listed) \(.scanned) \(.picking)"')"
    assert_eq "the list in the saved order, a line per Claude account, the star on the one in use" \
        "pi claude:main claude:work:default opencode" "$(state 0 '.agents | join(" ")')"
    assert_eq "nothing runs in the fixture's /proc" "0" "$(state 0 '.count')"
    assert_eq "+ opens Add an agent" "true" "$(state 1 '.picking')"
    assert_eq "the picker offers what the fixture's repos carry, and what is installed" \
        "claude codex cursor-agent opencode" "$(state 1 '.offers | join(" ")')"
    assert_eq "no QML error or warning from the panel" "" \
        "$(grep -E 'haseen\.agents/|TypeError|ReferenceError|Cannot anchor|Unable to assign|is not a type' <<<"$OUTPUT" || true)"

    # Plan 208: a list that a reorder overtakes is dropped, not drawn. The
    # list's last jq (the sort, after it has read the saved order) is held for
    # 3 s from the second list on, so a refresh at 3 s is still running when
    # the arrow at 4.5 s saves the new order; it would land at about 6.5 s with
    # the old order, and nothing would list again.
    agents_sandbox agents-engine-race
    fake_agent claude opencode pi
    haseen agent default claude >/dev/null 2>&1
    haseen agent order pi >/dev/null
    stub jq "case \"\$*\" in *'def pos(k)'*)
    n=\$(cat '$SANDBOX/sorts' 2>/dev/null || echo 0); n=\$((n + 1)); echo \$n >'$SANDBOX/sorts'
    [ \$n -ge 2 ] && sleep 3 ;;
esac
exec /usr/bin/jq \"\$@\""
    mkdir -p "$SANDBOX/sysroot/proc"
    harness="$SANDBOX/shell"
    mkdir -p "$harness"
    for module in Haseen Compat Ui Commons; do
        ln -s "$HASEEN_PATH/shell/$module" "$harness/$module"
    done
    ln -s "$HASEEN_PATH/shell/plugins" "$harness/plugins"
    cat >"$harness/shell.qml" <<'QML'
import QtQuick
import Quickshell
import qs.Haseen
import "plugins/haseen.agents" as Agents
ShellRoot {
    id: shell

    property int step: 0

    function hook(): var {
        for (const o of panel.data)
            if (o && o.target === "haseen.agents")
                return o;
        return null;
    }

    FloatingWindow {
        implicitWidth: 480
        implicitHeight: 800
        visible: true

        Agents.Panel {
            id: panel

            pluginId: "haseen.agents"
            settings: ({debugIpc: true})
        }
    }

    // Step 1 lists again (held), step 2 moves the first line down while that
    // list runs; every step logs the drawn list, and step 8 quits.
    Timer {
        interval: 1500
        repeat: true
        running: true
        onTriggered: {
            const h = shell.hook();
            console.warn("STATE " + shell.step + " " + h.state());
            if (shell.step === 1)
                h.refresh();
            if (shell.step === 2)
                h.move(0, 1);
            if (shell.step >= 8) {
                Qt.quit();
                return;
            }
            shell.step++;
        }
    }
}
QML
    run="$(mktemp -d "$SANDBOX_RUN/r.XXXXXX")"
    chmod 700 "$run"
    setsid env XDG_RUNTIME_DIR="$run" HASEEN_SYSROOT="$SANDBOX/sysroot" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' \
        QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout -k 5 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness" \
        >"$SANDBOX/qs.out" 2>&1 &
    group=$!
    STATUS=0
    wait "$group" || STATUS=$?
    kill -- -"$group" 2>/dev/null || true
    OUTPUT="$(cat "$SANDBOX/qs.out")"
    assert_status "the race harness runs in the real engine" 0 "$STATUS"
    assert_eq "before the arrow: the saved order" "pi claude:default opencode" "$(state 2 '.agents | join(" ")')"
    assert_eq "the arrow draws the new order at once" "claude:default pi opencode" "$(state 3 '.agents | join(" ")')"
    assert_eq "the list that started before it is dropped, not drawn" "claude:default pi opencode" "$(state 4 '.agents | join(" ")')"
    assert_eq "and the list runs again, on the saved order" "claude:default pi opencode" "$(state 8 '.agents | join(" ")')"
    assert_eq "the panel listed three times: on opening, the held one, and again" "3" "$(cat "$SANDBOX/sorts")"
    assert_eq "the order the panel shows is the one saved" "$(printf 'claude\npi\nopencode')" "$(cat "$STATE/agents/order")"
    assert_eq "no QML error or warning from the panel in the race" "" \
        "$(grep -E 'haseen\.agents/|TypeError|ReferenceError|Cannot anchor|Unable to assign|is not a type' <<<"$OUTPUT" || true)"

    # Plan 235: a refused change says why, lines drawn anew mid-rename keep
    # the field and its keys, Enter on the default agent that is not
    # installed adds it, and "Add an agent" takes the arrows, Enter and r.
    # systemd-run is a stub that logs what the panel launches.
    agents_sandbox agents-engine-fixes
    fake_agent claude opencode pi
    haseen agent default codex >/dev/null 2>&1
    stub systemd-run "printf '%s\n' \"\$*\" >>'$SANDBOX/launched'"
    mkdir -p "$STATE/agents/accounts/claude/work"
    jq -nc --arg home "$STATE/agents/accounts/claude/work" \
        '{active: "work", switch: "manual", threshold: 95, alert: "",
          accounts: [{id: "main", label: "Main", home: "", primary: true},
                     {id: "work", label: "Work", home: $home, primary: false}]}' >"$STATE/agents/accounts/claude.json"
    root="$SANDBOX/sysroot"
    mkdir -p "$root/etc" "$root/var/lib/pacman/sync" "$root/var/lib/pacman/local" "$root/proc"
    printf '[options]\n[extra]\n[omarchy]\n' >"$root/etc/pacman.conf"
    printf 'openai-codex\nopencode\n' >"$root/var/lib/pacman/sync/extra.pkgs"
    printf 'cursor-cli\n' >"$root/var/lib/pacman/sync/omarchy.pkgs"
    harness="$SANDBOX/shell"
    mkdir -p "$harness"
    for module in Haseen Compat Ui Commons; do
        ln -s "$HASEEN_PATH/shell/$module" "$harness/$module"
    done
    ln -s "$HASEEN_PATH/shell/plugins" "$harness/plugins"
    cat >"$harness/shell.qml" <<'QML'
import QtQuick
import Quickshell
import qs.Haseen
import "plugins/haseen.agents" as Agents
ShellRoot {
    id: shell

    property int step: 0

    function hook(): var {
        for (const o of panel.data)
            if (o && o.target === "haseen.agents")
                return o;
        return null;
    }

    function find(item, pred): var {
        if (pred(item))
            return item;
        for (const child of item.children) {
            const hit = find(child, pred);
            if (hit)
                return hit;
        }
        return null;
    }

    FloatingWindow {
        implicitWidth: 480
        implicitHeight: 800
        visible: true

        Agents.Panel {
            id: panel

            pluginId: "haseen.agents"
            settings: ({debugIpc: true, accounts: true})
        }
    }

    Timer {
        interval: 1500
        repeat: true
        running: true
        onTriggered: {
            const h = shell.hook();
            const state = h.state();
            console.warn("STATE " + shell.step + " " + state);
            if (shell.step === 0) {
                // A line a later change removed: the CLI refuses the star.
                h.star("local:gone");
            } else if (shell.step === 1) {
                h.rename("claude:main");
            } else if (shell.step === 2) {
                // A reorder draws the lines anew, the rename field with them.
                h.move(3, 1);
            } else if (shell.step === 3) {
                // A rename whose line is gone (renamed in a terminal) ends
                // when the next list lands, and the list gets the keys back.
                h.rename("claude:gone");
                h.press(Qt.Key_R);
            } else if (shell.step === 4) {
                const codex = JSON.parse(state).agents.findIndex(k => k.startsWith("codex"));
                for (let i = 0; i < 10; i++)
                    h.press(Qt.Key_Up);
                for (let i = 0; i < codex; i++)
                    h.press(Qt.Key_Down);
                h.press(Qt.Key_Return);
                h.picker();
            } else if (shell.step === 5) {
                // The pointer passing over Cursor's tile is not the keys.
                const area = shell.find(panel, o => String(o).startsWith("QQuickMouseArea") && o.parent && o.parent.entry !== undefined && o.parent.modelData && o.parent.modelData.id === "cursor-agent");
                area.entered();
                area.exited();
                console.warn("HOVER " + (area ? "found " : "missing ") + JSON.parse(h.state()).pickCursor);
                h.press(Qt.Key_Down);
                h.press(Qt.Key_Down);
            } else if (shell.step === 6) {
                h.press(Qt.Key_R);
            } else if (shell.step === 7) {
                h.press(Qt.Key_Up);
                h.press(Qt.Key_Return);
            } else {
                Qt.quit();
                return;
            }
            shell.step++;
        }
    }
}
QML
    run="$(mktemp -d "$SANDBOX_RUN/r.XXXXXX")"
    chmod 700 "$run"
    setsid env XDG_RUNTIME_DIR="$run" HASEEN_SYSROOT="$root" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' \
        QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout -k 5 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness" \
        >"$SANDBOX/qs.out" 2>&1 &
    group=$!
    STATUS=0
    wait "$group" || STATUS=$?
    kill -- -"$group" 2>/dev/null || true
    OUTPUT="$(cat "$SANDBOX/qs.out")"
    assert_status "the plan 235 harness runs in the real engine" 0 "$STATUS"
    assert_eq "the list lists, the default agent that is not installed among it" "true false" \
        "$(state 0 '"\(.listed) \(.listFailed)"')"
    assert_contains "the star's refusal shows the CLI's reason" "$(state 1 .failure)" "gone"
    assert_eq "the rename field has the keys" "claude:main true" "$(state 2 '"\(.renaming) \(.renameFocused)"')"
    assert_eq "and keeps them when the lines are drawn anew mid-rename" "claude:main true" "$(state 3 '"\(.renaming) \(.renameFocused)"')"
    assert_eq "the reorder was drawn" "opencode" "$(state 3 '.agents[4]')"
    assert_eq "the next change clears the refusal" "" "$(state 3 .failure)"
    assert_eq "a rename whose line is gone ends with the next list, which gets the keys back" " true" \
        "$(state 4 '"\(.renaming) \(.rootFocused)"')"
    assert_eq "Add an agent opens on no entry, having asked once" "true  1" "$(state 5 '"\(.picking) \(.pickCursor) \(.offerRuns)"')"
    assert_eq "hovering a tile leaves the keyboard's entry where it was" "found " "$(sed -n 's/^.*HOVER //p' <<<"$OUTPUT" | head -1)"
    assert_eq "the arrows step through its entries" "codex" "$(state 6 .pickCursor)"
    assert_eq "r there asks for the offers again" "2 codex" "$(state 7 '"\(.offerRuns) \(.pickCursor)"')"
    launched="$(cat "$SANDBOX/launched" 2>/dev/null || true)"
    assert_contains "Enter on the default agent that is not installed adds it in the floating terminal" "$launched" \
        "config terminal -- $HASEEN_PATH/../../bin/haseen agent add codex"
    assert_contains "Enter in Add an agent adds the entry the cursor is on" "$launched" "agent add claude"
    assert_eq "and nothing else was launched" "2" "$(grep -c 'agent add' <<<"$launched")"
    assert_eq "no QML error or warning from the panel in the plan 235 harness" "" \
        "$(grep -E 'haseen\.agents/|TypeError|ReferenceError|Cannot anchor|Unable to assign|is not a type' <<<"$OUTPUT" || true)"

    # Plan 246: a click on a signed-out account signs it in again, a click
    # on the account in use starts a new session as it, Enter on the
    # signed-out one signs it in again too, and the usage section lists
    # every record in its directory. systemd-run logs what the panel opens.
    agents_sandbox agents-engine-246
    fake_agent claude pi
    stub systemd-run "printf '%s\n' \"\$*\" >>'$SANDBOX/launched'"
    # The main login, signed in (made-up values, no token); Work signed out.
    mkdir -p "$HOME/.claude" "$STATE/agents/accounts/claude/work"
    printf '{"claudeAiOauth":{"rateLimitTier":"default_claude_max_20x","subscriptionType":"max"}}\n' >"$HOME/.claude/.credentials.json"
    printf '{"oauthAccount":{"accountUuid":"fixture-id","emailAddress":"main@example.com"}}\n' >"$HOME/.claude.json"
    jq -nc --arg home "$STATE/agents/accounts/claude/work" \
        '{active: "main", switch: "manual", threshold: 95, alert: "",
          accounts: [{id: "main", label: "Main", home: "", primary: true},
                     {id: "work", label: "Work", home: $home, primary: false}]}' >"$STATE/agents/accounts/claude.json"
    usage="$STATE/agents/usage"
    mkdir -p "$usage"
    printf '{"id":"claude","name":"Claude","limits":[{"label":"Session","percent":0.42}]}\n' >"$usage/claude.json"
    printf '{"id":"copilot","name":"Copilot","limits":[{"label":"Month","percent":0.25}]}\n' >"$usage/copilot.json"
    printf '{"id":"zz-extra","limits":[{"label":"Day","percent":0.5}]}\n' >"$usage/zz-extra.json"
    printf '{"id":"codex","name":"Codex","limits":[]}\n' >"$usage/codex.json"
    printf '{"id":"claude","name":"Half","limits":[{"label":"x","percent":1}]}\n' >"$usage/.claude.AbC123"
    printf 'not a record\n' >"$usage/notes.txt"
    root="$SANDBOX/sysroot"
    mkdir -p "$root/etc" "$root/var/lib/pacman/sync" "$root/var/lib/pacman/local" "$root/proc"
    printf '[options]\n[extra]\n' >"$root/etc/pacman.conf"
    harness="$SANDBOX/shell"
    mkdir -p "$harness"
    for module in Haseen Compat Ui Commons; do
        ln -s "$HASEEN_PATH/shell/$module" "$harness/$module"
    done
    ln -s "$HASEEN_PATH/shell/plugins" "$harness/plugins"
    cat >"$harness/shell.qml" <<'QML'
import QtQuick
import Quickshell
import qs.Haseen
import "plugins/haseen.agents" as Agents
ShellRoot {
    id: shell

    property int step: 0

    function hook(): var {
        for (const o of panel.data)
            if (o && o.target === "haseen.agents")
                return o;
        return null;
    }

    function findAll(item, pred, out): var {
        if (pred(item))
            out.push(item);
        for (const child of item.children)
            findAll(child, pred, out);
        return out;
    }

    FloatingWindow {
        implicitWidth: 480
        implicitHeight: 800
        visible: true

        Agents.Panel {
            id: panel

            pluginId: "haseen.agents"
            settings: ({debugIpc: true, accounts: true, usage: true})
        }
    }

    Timer {
        interval: 1500
        repeat: true
        running: true
        onTriggered: {
            const h = shell.hook();
            const state = h.state();
            console.warn("STATE " + shell.step + " " + state);
            if (shell.step === 0) {
                const lines = shell.findAll(panel, o => o.line !== undefined && typeof o.modelData === "string", []);
                console.warn("USAGE " + JSON.stringify(lines.filter(o => o.line !== null).map(o => o.modelData + "=" + o.line.name)));
                h.click("claude:work");
                h.click("claude:main");
                h.click("pi");
            } else if (shell.step === 1) {
                const work = JSON.parse(state).agents.findIndex(k => k.startsWith("claude:work"));
                for (let i = 0; i < 10; i++)
                    h.press(Qt.Key_Up);
                for (let i = 0; i < work; i++)
                    h.press(Qt.Key_Down);
                h.press(Qt.Key_Return);
            } else {
                Qt.quit();
                return;
            }
            shell.step++;
        }
    }
}
QML
    run="$(mktemp -d "$SANDBOX_RUN/r.XXXXXX")"
    chmod 700 "$run"
    setsid env XDG_RUNTIME_DIR="$run" HASEEN_SYSROOT="$root" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' \
        QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout -k 5 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness" \
        >"$SANDBOX/qs.out" 2>&1 &
    group=$!
    STATUS=0
    wait "$group" || STATUS=$?
    kill -- -"$group" 2>/dev/null || true
    OUTPUT="$(cat "$SANDBOX/qs.out")"
    assert_status "the plan 246 harness runs in the real engine" 0 "$STATUS"
    assert_eq "a line per Claude account" "claude:main claude:work" \
        "$(state 0 '[.agents[] | select(startswith("claude"))] | join(" ")')"
    assert_eq "the usage section lists every record, the known ones first, hidden and other files left out" \
        "claude codex copilot zz-extra" "$(state 0 '.usage | join(" ")')"
    assert_eq "a record that says nothing draws no line; one that names nothing is called by its file" \
        '["claude=Claude","copilot=Copilot","zz-extra=Zz Extra"]' "$(sed -n 's/^.*USAGE //p' <<<"$OUTPUT" | head -1)"
    launched="$(cat "$SANDBOX/launched" 2>/dev/null || true)"
    cli="$HASEEN_PATH/../../bin/haseen"
    assert_contains "a click on a signed-out account signs it in again in the floating terminal" "$launched" \
        "config terminal -- $cli agent account add claude --reauth work"
    assert_contains "a click on the account in use starts a new session as it" "$launched" "$cli agent start claude:main"
    assert_eq "Enter on the signed-out account signs it in again too" "2" "$(grep -c -- '--reauth work' <<<"$launched")"
    assert_eq "and nothing else was opened: the plain agent's click does nothing" "3" "$(grep -c "$cli" <<<"$launched")"
    assert_eq "no account was switched" "main" "$(jq -r .active "$STATE/agents/accounts/claude.json")"
    assert_eq "no QML error or warning from the panel in the plan 246 harness" "" \
        "$(grep -E 'haseen\.agents/|TypeError|ReferenceError|Cannot anchor|Unable to assign|is not a type' <<<"$OUTPUT" || true)"
fi

# --- every command explains itself ------------------------------------------------------------
for verb in list order default add start make instructions; do
    capture haseen agent "$verb" --help
    assert_status "haseen agent $verb --help" 0 "$STATUS"
    assert_contains "haseen agent $verb says what it does" "$(cat "$REPO/bin/haseen-agent-$verb")" "# haseen:summary "
done
assert_contains "the panel's commands keep Omarchy's MIT notice" "$(cat "$HASEEN_PATH/lib/agents.sh")" "MIT, Copyright (c) David Heinemeier Hansson"
