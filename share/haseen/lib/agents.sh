# shellcheck shell=bash
# agents.sh — the agents panel's model (plan 205): which coding agents this
# user has, in the order they arranged them, which one is the default, and
# which ones haseen can install and sign in to. Sourced by bin/haseen-agent-*;
# never executed.
#
# Adapted from Omarchy shell/plugins/agents and bin/omarchy-install-ai-cli
# @v4.6.0-rc2 (MIT, Copyright (c) David Heinemeier Hansson): one reorderable
# list of subscriptions and pay-as-you-go providers with a star on the
# default, and an "Add an agent" picker that installs each agent's CLI as a
# package (Omarchy's package names). haseen keeps what it already had:
#
# - The default agent stays `haseen setup default agent` ($HASEEN_AGENT in
#   uwsm's env.d), which omarchy-agent already reads; the star writes it there,
#   so the panel, the bind and every other launcher agree on one value.
# - The order is one key per line in $HASEEN_USER_STATE/agents/order. A key is
#   an agent id (claude), an account (claude:work, when the panel splits
#   accounts) or, from plan 206, a local model (local:<model>); the list
#   ranks unknown keys by the catalogue, so a new kind of row needs no change
#   here.
# - Packages come from a binary repository only: an official or CachyOS repo,
#   Chaotic-AUR or [omarchy] (pkg_source's order). A CLI that only the AUR
#   builds is not offered, so a click in a panel never starts an AUR build.

[[ -n ${HASEEN_AGENTS_SH:-} ]] && return 0
HASEEN_AGENTS_SH=1

AGENTS_ORDER_FILE="$HASEEN_USER_STATE/agents/order"
AGENTS_BIN="$(cd "$HASEEN_PATH/../../bin" 2>/dev/null && pwd)"

# id|name|section|command|package|login
#   section  subscription or payg: the picker's two blocks ("Use a
#            subscription", "Use pay as you go"); harness: listed once
#            installed, never offered (no subscription of its own to sign in to)
#   package  Omarchy 4.6's package for the CLI (omarchy-install-ai-cli), or -
#   login    account: haseen agent account add (Claude, Codex, Grok);
#            first-run: the CLI asks for its sign-in when it first starts;
#            anything else: the CLI's own sign-in command
# The order is the picker's and the screenshot's: Claude, Codex, Grok, Gemini,
# Muse, Cursor, Copilot; OpenCode runs every pay-as-you-go provider
# (OpenCode Zen and Go, Fireworks, OpenRouter, DeepSeek, any other) with the
# key its own sign-in saves.
AGENT_CATALOG=(
    "claude|Claude|subscription|claude|claude-code|account"
    "codex|Codex|subscription|codex|openai-codex|account"
    "grok|Grok|subscription|grok|grok-cli|account"
    "gemini|Gemini|subscription|gemini|gemini-cli|first-run"
    "muse|Muse|subscription|muse|muse-code|muse login"
    "cursor-agent|Cursor|subscription|cursor-agent|cursor-cli|cursor-agent login"
    "copilot|Copilot|subscription|copilot|github-copilot-cli|first-run"
    "opencode|OpenCode|payg|opencode|opencode|opencode auth login"
    "agy|Antigravity|harness|agy|-|-"
    "kimi|Kimi|harness|kimi|-|-"
    "pi|Pi|harness|pi|-|-"
    "omp|Oh My Pi|harness|omp|-|-"
    "crush|Crush|harness|crush|-|-"
    "ori|Ori|harness|ori|-|-"
    "hermes|Hermes|harness|hermes|-|-"
    "openclaw|OpenClaw|harness|openclaw|-|-"
)

# agent_entry ID — sets A_ID A_NAME A_SECTION A_COMMAND A_PACKAGE A_LOGIN from
# the catalogue; false for an id it does not list.
agent_entry() {
    local row
    for row in "${AGENT_CATALOG[@]}"; do
        [[ ${row%%|*} == "$1" ]] || continue
        IFS='|' read -r A_ID A_NAME A_SECTION A_COMMAND A_PACKAGE A_LOGIN <<<"$row"
        return 0
    done
    return 1
}

# agent_installed ID — the agent's CLI is on PATH: a package, or an install
# of the user's own (mise, npm, the vendor's installer), as Omarchy counts it.
agent_installed() {
    agent_entry "$1" && have "$A_COMMAND"
}

# agent_key_ok KEY — KEY is an agent id, id:account or local:model.
agent_key_ok() {
    [[ $1 =~ ^[a-z0-9-]+(:[A-Za-z0-9._@-]+)?$ ]]
}

# agents_default — the default agent's id, empty when none is set.
agents_default() {
    local agent legacy="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/defaults/agent"
    agent="$("$AGENTS_BIN/haseen-setup-default" agent 2>/dev/null || true)"
    # Omarchy's older default, which omarchy-default-agent still honours, so
    # the star and the bind agree.
    if [[ -z $agent && -r $legacy ]]; then read -r agent <"$legacy" || true; fi
    [[ -z $agent ]] || printf '%s\n' "$agent"
}

# agents_order — the saved order, one key per line (nothing when unsaved).
agents_order() {
    [[ -r $AGENTS_ORDER_FILE ]] || return 0
    grep -E '^[a-z0-9-]+(:[A-Za-z0-9._@-]+)?$' "$AGENTS_ORDER_FILE" || true
}

# agents_payg_providers — the providers OpenCode holds a key for, by name
# only: the keys of its auth.json. No credential is read into a variable.
agents_payg_providers() {
    local auth="${XDG_DATA_HOME:-$HOME/.local/share}/opencode/auth.json"
    [[ -r $auth ]] || return 0
    jq -r 'if type == "object" then keys[] else empty end' "$auth" 2>/dev/null | sort || true
}

# agents_list_json SPLIT_ACCOUNTS — the panel's rows as a JSON array, in the
# saved order. One row per installed agent, plus the default agent when it is
# not installed (so its star still shows), each with:
#   key id kind name detail default installed
# and, for Claude, Codex and Grok when SPLIT_ACCOUNTS is true and someone is
# signed in to the provider or it has two or more accounts, one row per
# account instead (provider account label plan active signedIn), keyed
# id:account: the rule the panel's accounts section kept before (Agents.js
# accounts() on main), so a lone account still shows its plan, its signed-out
# state and its pencil.
agents_list_json() {
    local split="$1" default row accounts='[]' providers='[]' rows='[]' rank=0
    default="$(agents_default)"
    if $split; then
        accounts="$("$AGENTS_BIN/haseen-agent-account-list" --json 2>/dev/null)" || accounts='[]'
        jq -e 'type == "array"' <<<"$accounts" &>/dev/null || accounts='[]'
    fi
    providers="$(agents_payg_providers | jq -Rsc 'split("\n") | map(select(. != ""))')"
    for row in "${AGENT_CATALOG[@]}"; do
        IFS='|' read -r A_ID A_NAME A_SECTION A_COMMAND A_PACKAGE A_LOGIN <<<"$row"
        rank=$((rank + 1))
        local installed=false
        have "$A_COMMAND" && installed=true
        $installed || [[ $A_ID == "$default" ]] || continue
        rows="$(jq -c --arg id "$A_ID" --arg name "$A_NAME" --arg kind "$A_SECTION" \
            --argjson installed "$installed" --arg default "$default" --argjson rank "$rank" \
            --argjson accounts "$accounts" --argjson providers "$providers" '
            def base: {id: $id, kind: $kind, name: $name, installed: $installed, rank: $rank,
                       provider: "", account: "", label: "", plan: "", active: false, signedIn: false};
            ([$accounts[]? | select(.provider == $id) | .accounts[]?]) as $acc
            | . + (if ($acc | length) >= 2 or any($acc[]; .signedIn == true) then
                [$acc[] | base + {key: ($id + ":" + .id), provider: $id, account: .id,
                    label: (.label // .id), plan: (.plan // ""), active: (.active == true),
                    signedIn: (.signedIn == true), default: ($id == $default and .active == true),
                    detail: ([(.plan // ""), (if .signedIn == true then "" else "signed out" end)]
                        | map(select(. != "")) | join(" · "))}]
              else
                [base + {key: $id, default: ($id == $default),
                    detail: (if $installed | not then "not installed"
                        elif $kind == "payg" and ($providers | length) > 0 then ($providers | join(" · "))
                        else "" end)}]
              end)' <<<"$rows")"
    done
    # A row ranks by its own key, then its agent's (an account row whose
    # agent was saved unsplit), then its first saved account (an unsplit row
    # whose accounts were saved: signed out, or settings.accounts off), then
    # the catalogue.
    jq -c --argjson order "$(agents_order | jq -Rsc 'split("\n") | map(select(. != ""))')" '
        def pos(k): ($order | index(k));
        def account_pos(id): first($order | to_entries[] | select(.value | startswith(id + ":")) | .key);
        to_entries
        | sort_by(.value as $r | [(pos($r.key) // pos($r.id) // (if $r.key == $r.id then account_pos($r.id) else null end) // (1000 + $r.rank)), .key])
        | map(.value | del(.rank))' <<<"$rows"
}

# agents_offer_json — the picker's entries as a JSON array: every subscription
# and pay-as-you-go agent whose CLI is installed or comes from a binary
# repository, with where it would come from (installed, repo:REPO, chaotic,
# omarchy). An agent only the AUR builds is left out.
agents_offer_json() {
    local row from out='[]'
    for row in "${AGENT_CATALOG[@]}"; do
        IFS='|' read -r A_ID A_NAME A_SECTION A_COMMAND A_PACKAGE A_LOGIN <<<"$row"
        [[ $A_SECTION == subscription || $A_SECTION == payg ]] || continue
        if have "$A_COMMAND"; then
            from=installed
        else
            from="$(pkg_source "$A_PACKAGE")"
            [[ $from != aur ]] || continue
        fi
        out="$(jq -c --arg id "$A_ID" --arg name "$A_NAME" --arg section "$A_SECTION" \
            --arg package "$A_PACKAGE" --arg source "$from" --arg login "$A_LOGIN" \
            '. + [{id: $id, name: $name, section: $section, package: $package, source: $source,
                   login: (if $login == "account" or $login == "first-run" then $login else "command" end)}]' <<<"$out")"
    done
    printf '%s\n' "$out"
}
