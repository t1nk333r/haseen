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
AGENTS_BIN="$(cd "$HASEEN_PATH/../../bin" 2>/dev/null && pwd || true)"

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
    # The local models set up here follow the catalogue (plan 206). Whatever
    # the engine's files hold, they never cost the other lines.
    local local_rows
    local_rows="$(agents_local_rows_json "$default" 2>/dev/null)" || local_rows='[]'
    jq -e 'type == "array"' <<<"$local_rows" &>/dev/null || local_rows='[]'
    rows="$(jq -c --argjson local "$local_rows" \
        '. + ($local | to_entries | map(.value + {rank: (100 + .key)}))' <<<"$rows")"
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
# omarchy), then the local models (agents_local_offer_json). An agent only the
# AUR builds is left out.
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
    # "Use a local model", after the two blocks (plan 206); a local block that
    # fails leaves the other two.
    local local_offers
    local_offers="$(agents_local_offer_json 2>/dev/null)" || local_offers='[]'
    jq -e 'type == "array"' <<<"$local_offers" &>/dev/null || local_offers='[]'
    jq -c --argjson local "$local_offers" '. + $local' <<<"$out"
}

# --- local models (plan 206) ----------------------------------------------------
# Omarchy 4.6's local coding models (docs/local-models.md@v4.6.0-rc2): the
# engine is the separate omarchy-local-ai package, which runs open models in
# rootless Podman containers and writes what it runs, atomically, to
# status.json and list.json under ~/.local/state/omarchy/agent-local/. haseen
# reads those two files and acts only through omarchy-models (haseen's answer,
# share/haseen/omarchy/bin/omarchy-models), never reimplementing the engine.
# A line's key is local:<recipe>; the default agent is "local", and which
# model it opens is pinned in $HASEEN_USER_STATE/agents/local-model (Omarchy
# keeps it in ~/.config/omarchy/defaults/local-model, a user config haseen
# does not write).

AGENTS_LOCAL_STATE="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/agent-local"
AGENTS_LOCAL_PIN="$HASEEN_USER_STATE/agents/local-model"
AGENTS_LOCAL_ENGINE=omarchy-local-ai
# A recipe goes on a command line: Omarchy's own rule for it
# (bin/omarchy-models-launchers@v4.6.0-rc2:81).
AGENTS_LOCAL_RECIPE_RE='^[a-z0-9][a-z0-9._-]*$'
# The states the engine writes a model in (Models.qml@v4.6.0-rc2:20); a file
# with any other is half written.
AGENTS_LOCAL_UNITS='["installing","active","activating","inactive","failed","deactivating","removing"]'

# agents_local_recipe_ok RECIPE — RECIPE may go on omarchy-models' command line.
agents_local_recipe_ok() {
    [[ $1 =~ $AGENTS_LOCAL_RECIPE_RE ]]
}

# agents_local_status — status.json as the engine last wrote it, or
# {"models":{}} when it is missing or not whole (the same test Models.qml's
# parseLocalModel applies: an object of models keyed by their recipe, each in
# a state the engine writes).
agents_local_status() {
    local file="$AGENTS_LOCAL_STATE/status.json"
    [[ -r $file ]] && jq -ce --argjson units "$AGENTS_LOCAL_UNITS" '
        if type == "object" and (.models | type == "object")
           and all(.models | to_entries[]; (.value | type == "object") and .key != ""
                   and .value.recipe == .key and ((.value.unit // "") as $u | $units | index($u)) != null)
        then . else error("not whole") end' "$file" 2>/dev/null || echo '{"models":{}}'
}

# AGENTS_LOCAL_NUM — a jq def: a number from 0 to below 1e12 (no memory,
# speed or context is near that), or null for anything else (a string, an
# object, a negative number, NaN, or 1e999, which jq reads as the largest
# double), so one badly typed field in the engine's files loses only that
# fact, never the panel's lines or offers.
AGENTS_LOCAL_NUM='def num: if type == "number" and . >= 0 and . < 1e12 then . else null end;'

# agents_local_recipes — list.json, the catalogue's recipes as this machine
# sees them (available, installed, best, memory_gib, context, decode_tok_s,
# each a number or null), or [] when it is missing or not an array.
agents_local_recipes() {
    local file="$AGENTS_LOCAL_STATE/list.json"
    [[ -r $file ]] && jq -ce "$AGENTS_LOCAL_NUM"'
        if type == "array" then
            map(select(type == "object" and (.id | type == "string"))
                | .memory_gib |= num | .context |= num | .decode_tok_s |= num)
        else error("no list") end' "$file" 2>/dev/null || echo '[]'
}

# agents_local_pin — the model a default of "local" opens, empty for the one
# started last.
agents_local_pin() {
    local pin=""
    [[ -r $AGENTS_LOCAL_PIN ]] && read -r pin <"$AGENTS_LOCAL_PIN" || true
    agents_local_recipe_ok "$pin" && printf '%s\n' "$pin"
    return 0
}

# agents_local_target — the model a default of "local" opens now: the pinned
# one while it is still set up here, else the one started last (Omarchy's
# localDefaultTarget, agents/Panel.qml@v4.6.0-rc2:918-925).
agents_local_target() {
    local status pin
    status="$(agents_local_status)"
    pin="$(agents_local_pin)"
    jq -r --arg pin "$pin" 'if $pin != "" and .models[$pin] then $pin else (.last | if type == "string" then . else "" end) end' <<<"$status"
}

# agents_local_free_gib — the memory free for a model to start in, as the
# engine judges it: MemAvailable plus the GPU memory the driver can reclaim
# (Models.qml@v4.6.0-rc2:424-433), in GiB; -1 when /proc/meminfo says nothing.
agents_local_free_gib() {
    local meminfo
    meminfo="$(sysroot_path /proc/meminfo)"
    awk '$1 == "MemAvailable:" { a = $2; seen = 1 } $1 == "GPUReclaim:" { g = $2 }
        END { if (seen) print int((a + g) / 104857.6 + 0.5) / 10; else print -1 }' "$meminfo" 2>/dev/null || echo -1
}

# agents_local_rows_json DEFAULT — a line per coding model set up here, in any
# state (agents/README.md@v4.6.0-rc2:43-48): key local:<recipe>, its name and
# maker, and its memory, speed and context as one detail. Image, video and
# music models get none. The state itself (downloading, loading, stopped,
# failed) the panel reads from status.json as it changes.
agents_local_rows_json() {
    local default="$1" target=""
    [[ $default == local ]] && target="$(agents_local_target)"
    jq -c --argjson recipes "$(agents_local_recipes)" --arg target "$target" --arg re "$AGENTS_LOCAL_RECIPE_RE" "$AGENTS_LOCAL_NUM"'
        def gib(n): (n | floor | tostring) + " GiB memory";
        def str: if type == "string" then . else null end;
        ($recipes | map({key: .id, value: .}) | from_entries) as $byId
        | [.models | to_entries[] | .value
           | select((.kind // "text") == "text" and (.recipe | test($re)))
           | . as $m | ($byId[$m.recipe] // {}) as $r
           | {key: ("local:" + $m.recipe), id: "local", kind: "local", name: (($m.name | str) // $m.recipe),
              recipe: $m.recipe, vendor: (($m.vendor | str) // ($r.vendor | str) // "local"), installed: true,
              provider: "", account: "", label: "", plan: "", active: false, signedIn: false,
              default: ($m.recipe == $target),
              detail: ([(if $r.memory_gib != null then gib($r.memory_gib) else empty end),
                        ((($m.decode_tok_s | num) // $r.decode_tok_s) | if . != null then (round | tostring) + " tok/s" else empty end),
                        ((($m.ctx | num) // $r.context) | if . != null then ((. / 1024) | round | tostring) + "K context" else empty end)]
                       | join(" · "))}]
        | sort_by(.key)' <<<"$(agents_local_status)"
}

# agents_local_engine_source — where omarchy-local-ai would come from:
# installed, repo:REPO, chaotic or omarchy (pkg_source's order), or aur when
# no binary repository here carries it: haseen builds no engine from the AUR.
agents_local_engine_source() {
    if have "$AGENTS_LOCAL_ENGINE"; then
        echo installed
    else
        pkg_source "$AGENTS_LOCAL_ENGINE"
    fi
}

# agents_local_offer_json — "Use a local model": the recommended coding model
# first, then every other one that fits this computer and is not set up here
# (agents/README.md@v4.6.0-rc2:115-123), each {id: local:<recipe>, name,
# section: local, source, best, detail, short}; short holds what it needs
# and what is free when the memory free now cannot start it. Without the
# engine, one entry sets up the best model for this computer once the engine
# is installed, or, when no binary repository carries it, one entry that says
# why (reason) and cannot be chosen. The engine writes list.json when it first
# runs, so an engine that has not run yet offers the best model too.
agents_local_offer_json() {
    local from free listed
    from="$(agents_local_engine_source)"
    if [[ $from == aur ]]; then
        jq -nc --arg engine "$AGENTS_LOCAL_ENGINE" '[{id: "local", name: "Local models", section: "local", source: "none",
            reason: ("no enabled binary repository carries " + $engine + " yet (Omarchy publishes it in [omarchy]), and haseen builds no engine from the AUR")}]'
        return 0
    fi
    free="$(agents_local_free_gib)"
    listed=false
    [[ -r $AGENTS_LOCAL_STATE/list.json ]] && listed=true
    jq -c --argjson listed "$listed" --argjson status "$(agents_local_status)" --arg source "$from" --argjson free "$free" --arg re "$AGENTS_LOCAL_RECIPE_RE" '
        def facts: [(if .memory_gib != null then (.memory_gib | floor | tostring) + " GiB memory" else empty end),
                    (if .decode_tok_s != null then (.decode_tok_s | round | tostring) + " tok/s" else empty end),
                    (if .context != null then ((.context / 1024) | round | tostring) + "K context" else empty end)] | join(" · ");
        [.[] | select((.kind // "text") == "text" and .available == true and (.id | test($re)) and ($status.models[.id] | not))
         | {id: ("local:" + .id), name: (if .name | type == "string" then .name else .id end), section: "local",
            source: $source, best: (.best == true),
            vendor: (if .vendor | type == "string" then .vendor else "local" end), detail: facts,
            short: (if .memory_gib != null and $free >= 0 and .memory_gib > $free then {needs: .memory_gib, free: $free} else null end)}]
        | (map(select(.best)) + map(select(.best | not)))
        | if length > 0 or $listed then . else
            [{id: "local:best", name: "The best model for this computer", section: "local", source: $source, best: true,
              vendor: "local", detail: "", short: null}] end' <<<"$(agents_local_recipes)"
}
