# shellcheck shell=bash
# haseen:covers bin/haseen-agent-usage-cpa bin/haseen-agent-cpa-key
# haseen:covers share/haseen/omarchy/bin/omarchy-agent-usage-update bin/haseen-agent-usage-update
# haseen:covers share/haseen/shell/plugins/haseen.agents/manifest.json
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# The CLIProxyAPI row (plan 124): cpa-usage-exporter drains the proxy's usage
# queue and serves the cpa_ series for Prometheus and Grafana; the agents panel
# reads one record built from them. No real endpoint is contacted — the metric
# text is a fixture read through file://.

sandbox agent-usage-cpa
# The sandbox stubs curl (plan 094); this one hands the call to the real
# binary, which only ever reads the fixture below.
stub curl 'exec /usr/bin/curl "$@"'
OMA="$HASEEN_PATH/omarchy/bin"
CPA="$HASEEN_PATH/../../bin/haseen-agent-usage-cpa"
USAGE="$SANDBOX/usage"

cat >"$SANDBOX/metrics.txt" <<'METRICS'
# HELP cpa_requests_total Requests observed in the CLIProxyAPI usage queue.
# TYPE cpa_requests_total counter
cpa_requests_total{provider="claude",model="opus",endpoint="/v1/messages"} 1200.0
cpa_requests_total{provider="codex",model="gpt-6.1-sol",endpoint="/v1/responses"} 300.0
cpa_request_errors_total{provider="claude",model="opus",auth_index="0",status_code="429"} 7.0
cpa_tokens_total{provider="claude",model="opus",auth_index="0",kind="input"} 1500000.0
cpa_tokens_total{provider="claude",model="opus",auth_index="0",kind="output"} 200000.0
cpa_estimated_cost_total{provider="claude",model="opus",auth_index="0",currency="USD"} 4.75
cpa_quota_used_ratio{provider="claude",account="me",window="5h",tier="max"} 0.42
cpa_quota_used_ratio{provider="codex",account="me",window="7d",tier="plus"} 0.91
cpa_quota_used_ratio{provider="codex",account="me",window="5h",tier="plus"} 0.1
METRICS

# --- the record ------------------------------------------------------------
capture env HASEEN_CPA_USAGE_URL="file://$SANDBOX/metrics.txt" "$CPA"
assert_status "the collector answers" 0 "$STATUS"
assert_eq "the row's name" "CLIProxyAPI" "$(jq -r .name <<<"$OUTPUT")"
assert_eq "every request, whatever its provider" "1.5k requests · 1.7M tokens · \$4.75 · 7 errors" \
    "$(jq -r .usageStatusText <<<"$OUTPUT")"
assert_eq "the fullest quota window comes first" "Codex · 7d" "$(jq -r '.limits[0].label' <<<"$OUTPUT")"
assert_eq "as a 0-1 fraction the panel draws as a percent" "0.91" "$(jq -r '.limits[0].percent' <<<"$OUTPUT")"
assert_eq "three windows at most" "3" "$(jq '.limits | length' <<<"$OUTPUT")"

# --- an exporter that does not answer --------------------------------------
capture env HASEEN_CPA_USAGE_URL="file://$SANDBOX/missing.txt" "$CPA"
assert_status "an unreachable exporter is not a collector failure" 0 "$STATUS"
assert_eq "it says so instead" "false" "$(jq -r .ready <<<"$OUTPUT")"
assert_contains "naming the endpoint" "$OUTPUT" "Exporter unreachable at file://$SANDBOX/missing.txt"

# --- nothing configured ----------------------------------------------------
capture env -u HASEEN_CPA_USAGE_URL "$CPA"
assert_status "no endpoint is not an error" 0 "$STATUS"
assert_eq "and prints no record" "" "$OUTPUT"

mkdir -p "$HOME/.config/haseen"
jq -n --arg url "file://$SANDBOX/metrics.txt" \
    '{plugins: {"haseen.agents": {settings: {usageUrl: $url}}}}' >"$HOME/.config/haseen/shell.json"
capture env -u HASEEN_CPA_USAGE_URL "$CPA"
assert_status "the haseen.agents usageUrl setting is read" 0 "$STATUS"
assert_eq "and names the endpoint's record" "CLIProxyAPI" "$(jq -r .name <<<"$OUTPUT")"

# --- dry run ---------------------------------------------------------------
capture env HASEEN_CPA_USAGE_URL="file://$SANDBOX/metrics.txt" "$CPA" --dry-run
assert_status "the dry run succeeds" 0 "$STATUS"
assert_contains "and says what it would read" "$OUTPUT" "DRYRUN: read file://$SANDBOX/metrics.txt"
assert_dry_pure "the dry run" "$OUTPUT"

# --- the update command ----------------------------------------------------
rm -f "$HOME/.config/haseen/shell.json"
capture env HASEEN_CPA_USAGE_URL="file://$SANDBOX/metrics.txt" HASEEN_AGENT_USAGE_DIR="$USAGE" \
    "$OMA/omarchy-agent-usage-update" cpa
assert_status "the update succeeds" 0 "$STATUS"
assert_eq "the panel gets its row" "CLIProxyAPI" "$(jq -r .name "$USAGE/cpa.json")"

# The update passes its own flags to every collector, so cpa must accept them.
for flag in --force --limits-only; do
    capture env HASEEN_CPA_USAGE_URL="file://$SANDBOX/metrics.txt" HASEEN_AGENT_USAGE_DIR="$USAGE" \
        "$OMA/omarchy-agent-usage-update" "$flag" cpa
    assert_status "$flag reaches the collector without failing" 0 "$STATUS"
    assert_eq "and the row is still written" "CLIProxyAPI" "$(jq -r .name "$USAGE/cpa.json")"
done

capture env -u HASEEN_CPA_USAGE_URL HASEEN_AGENT_USAGE_DIR="$USAGE" "$OMA/omarchy-agent-usage-update" cpa
assert_status "an unconfigured backbone is a clean run" 0 "$STATUS"
assert_eq "and the stale row goes away" "gone" "$([[ -e $USAGE/cpa.json ]] && echo here || echo gone)"

# --- the interface language (plan 109) -------------------------------------
# The row is drawn on the panel, so it follows `haseen language`; numbers,
# provider names and the endpoint stay as data.
printf 'ar\n' >"$HOME/.config/haseen/language"
capture env HASEEN_CPA_USAGE_URL="file://$SANDBOX/metrics.txt" "$CPA"
assert_status "the Arabic row is written" 0 "$STATUS"
assert_eq "its status line is translated" \
    "طلبات: 1.5k · توكن: 1.7M · تكلفة: \$4.75 · 7 أخطاء" \
    "$(jq -r .usageStatusText <<<"$OUTPUT")"
capture env HASEEN_CPA_USAGE_URL="file://$SANDBOX/missing.txt" "$CPA"
assert_contains "and so is the unreachable message" "$OUTPUT" \
    "تعذّر الوصول إلى المصدّر على file://$SANDBOX/missing.txt"
rm -f "$HOME/.config/haseen/language"

# --- the management API (plan 269) -------------------------------------------
# A stub curl answers auth-files from a fixture with fake accounts, as the
# proxy would for the key "good-key" and refuses any other; it records its
# arguments and the header it was given on stdin. Every other URL still goes
# to the real curl, which only reads files here.
MGMT="https://cpa.example.invalid/v0/management"
cat >"$SANDBOX/auth-files.json" <<'JSON'
{"files":[
 {"label":"one@example.com","name":"claude-one.json","disabled":false,"success":4981,"failed":23,
  "quota":{"signals":{"Anthropic-Ratelimit-Unified-7d-Utilization":"0.07","Anthropic-Ratelimit-Unified-7d-Reset":"1797332400",
   "Anthropic-Ratelimit-Unified-5h-Utilization":"0.5","Anthropic-Ratelimit-Unified-5h-Reset":"1797300000",
   "Anthropic-Ratelimit-Unified-Status":"allowed"}}},
 {"label":"off@example.com","name":"claude-off.json","disabled":true,"success":0,"failed":0,"quota":{"signals":{}}},
 {"label":"two@example.com","name":"claude-two.json","disabled":false,"success":29666,"failed":63,
  "quota":{"signals":{"anthropic-ratelimit-unified-7d-utilization":"0.17","anthropic-ratelimit-unified-7d-reset":"1797202800"}}}
]}
JSON
stub curl "case \"\$*\" in
*/v0/management/*)
    printf '%s\\n' \"\$*\" >>'$SANDBOX/curl-args'
    hdr=\$(cat)
    out=; prev=; for a in \"\$@\"; do [ \"\$prev\" = -o ] && out=\$a; prev=\$a; done
    case \"\$*\" in *down.invalid*) printf 000; exit 7 ;; esac
    if [ \"\$hdr\" = 'Authorization: Bearer good-key' ]; then cp '$SANDBOX/auth-files.json' \"\$out\"; printf 200
    else : >\"\$out\"; printf 401; fi ;;
*) exec /usr/bin/curl \"\$@\" ;;
esac"
rm -f "$HOME/.config/haseen/shell.json"

capture env -u HASEEN_CPA_USAGE_URL HASEEN_CPA_MANAGEMENT_URL="$MGMT" HASEEN_CPA_MANAGEMENT_KEY=good-key "$CPA"
assert_status "the management API answers" 0 "$STATUS"
assert_eq "the row is ready" "true CLIProxyAPI" "$(jq -r '"\(.ready) \(.name)"' <<<"$OUTPUT")"
assert_eq "enabled accounts and their requests" "Accounts active: 2/3 · requests: 34.6k · failed: 86" \
    "$(jq -r .usageStatusText <<<"$OUTPUT")"
assert_eq "every window of every enabled account, fullest first" \
    "one@example.com · 5h 0.5|two@example.com · 7d 0.17|one@example.com · 7d 0.07" \
    "$(jq -r '[.limits[] | "\(.label) \(.percent)"] | join("|")' <<<"$OUTPUT")"
assert_eq "with the provider's reset time" "2026-12-13T23:00:00Z" "$(jq -r '.limits[1].resetsAt' <<<"$OUTPUT")"
assert_not_contains "a disabled account is left out" "$OUTPUT" "off@example.com"
assert_eq "only auth-files is asked for, never the usage queue" "" "$(grep -v '/v0/management/auth-files' "$SANDBOX/curl-args" || true)"
assert_not_contains "and the key is not on curl's command line" "$(cat "$SANDBOX/curl-args")" "good-key"

stub secret-tool '[ "$*" = "lookup haseen-cpa management" ] && printf good-key'
capture env -u HASEEN_CPA_USAGE_URL HASEEN_CPA_MANAGEMENT_URL="$MGMT/" "$CPA"
assert_eq "the key comes from the Secret Service" "true" "$(jq -r .ready <<<"$OUTPUT")"

stub secret-tool 'exit 1'
capture env -u HASEEN_CPA_USAGE_URL HASEEN_CPA_MANAGEMENT_URL="$MGMT" "$CPA"
assert_status "no key is no failure" 0 "$STATUS"
assert_eq "it says how to add one" "false|No management key: run haseen agent cpa key set" \
    "$(jq -r '"\(.ready)|\(.usageStatusText)"' <<<"$OUTPUT")"
capture env -u HASEEN_CPA_USAGE_URL HASEEN_CPA_MANAGEMENT_URL="$MGMT" HASEEN_CPA_MANAGEMENT_KEY=wrong "$CPA"
assert_eq "a refused key is named" "Management key refused at $MGMT" "$(jq -r .usageStatusText <<<"$OUTPUT")"
capture env -u HASEEN_CPA_USAGE_URL HASEEN_CPA_MANAGEMENT_URL="https://down.invalid/v0/management" HASEEN_CPA_MANAGEMENT_KEY=good-key "$CPA"
assert_eq "an unreachable API is named" "Management API unreachable at https://down.invalid/v0/management" \
    "$(jq -r .usageStatusText <<<"$OUTPUT")"

capture env HASEEN_CPA_USAGE_URL="file://$SANDBOX/metrics.txt" HASEEN_CPA_MANAGEMENT_URL="$MGMT" HASEEN_CPA_MANAGEMENT_KEY=good-key "$CPA"
assert_eq "with the exporter too, its totals are the status" "1.5k requests · 1.7M tokens · \$4.75 · 7 errors" \
    "$(jq -r .usageStatusText <<<"$OUTPUT")"
assert_eq "and the accounts' windows the limits" "one@example.com · 5h" "$(jq -r '.limits[0].label' <<<"$OUTPUT")"

mkdir -p "$HOME/.config/haseen"
jq -n --arg url "$MGMT" '{plugins: {"haseen.agents": {settings: {managementUrl: $url}}}}' >"$HOME/.config/haseen/shell.json"
capture env -u HASEEN_CPA_USAGE_URL HASEEN_CPA_MANAGEMENT_KEY=good-key "$CPA"
assert_eq "the haseen.agents managementUrl setting is read" "true" "$(jq -r .ready <<<"$OUTPUT")"
capture env -u HASEEN_CPA_USAGE_URL "$CPA" --dry-run
assert_eq "a dry run says what it would read" "DRYRUN: read $MGMT/auth-files and write the agents usage record" "$OUTPUT"
rm -f "$HOME/.config/haseen/shell.json"

# --- haseen agent cpa key ----------------------------------------------------
capture haseen agent cpa key status
assert_eq "no key stored" "none" "$OUTPUT"
stub secret-tool '[ "$1" = lookup ] && printf good-key'
capture haseen agent cpa key status
assert_eq "a stored key, never printed" "stored" "$OUTPUT"
capture haseen agent cpa key set --dry-run </dev/null
assert_contains "set stores it under haseen-cpa=management" "$OUTPUT" \
    "DRYRUN: secret-tool store --label=haseen: CLIProxyAPI management key haseen-cpa management"
capture haseen agent cpa key clear --dry-run
assert_contains "clear removes it" "$OUTPUT" "DRYRUN: secret-tool clear haseen-cpa management"
capture haseen agent cpa key sideways
assert_status "an unknown action is refused" 2 "$STATUS"
