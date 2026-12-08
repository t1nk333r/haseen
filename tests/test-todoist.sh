# shellcheck shell=bash
# haseen:covers bin/haseen-plugin-validate share/haseen/VERSION share/haseen/default/shell.json
# haseen:covers share/haseen/shell/Compat/** share/haseen/shell/Haseen/**
# haseen:covers share/haseen/shell/{Common,Commons,Modules,Services,Ui,Widgets}
# haseen:covers share/haseen/shell/lib/plugin.sh share/haseen/shell/plugin.schema.json
# haseen:covers share/haseen/shell/plugins/haseen.todoist/** tools/smoke-session.conf NOTICE.md
# haseen:covers share/haseen/shell/plugins/*/manifest.json
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# tests/test-todoist.sh — haseen.todoist (plan 097): the manifest (off by
# default, nothing in the default shell.json), naming and theme rules, the
# upstream and haseen node suites over Model.js, haseen-todoist.sh (the token
# only in a piped curl config, only to api.todoist.com, the legacy state
# directory used in place, 0700/0600, --dry-run), and the service, bar widget
# and panel in the real Quickshell engine against a scripted curl, with
# upstream 1.15-1.16's project and label line, quick add's @label matching,
# the bar cell's three-digit width and the keys handed back (plan 228). The
# token is a fixture string, never a real one.

P="$HASEEN_PATH/shell/plugins/haseen.todoist"
M="$P/manifest.json"
H="$P/haseen-todoist.sh"
QS_BIN=${QS_BIN:-/usr/bin/qs}
TOKEN="fixture-token-0123456789"
export TOKEN

sandbox todoist

# --- manifest ---------------------------------------------------------------------
capture "$REPO/bin/haseen" plugin validate "$P"
assert_status "todoist manifest validates" 0 "$STATUS"
assert_eq "todoist id" "haseen.todoist" "$(jq -r .id "$M")"
assert_eq "todoist kinds" "service,bar-widget,panel" "$(jq -r '.kinds | join(",")' "$M")"
assert_eq "todoist provides" "todoist" "$(jq -r '.provides | join(",")' "$M")"
assert_eq "todoist debugIpc defaults off" "false" "$(jq -r .settings.debugIpc.default "$M")"
assert_eq "todoist is off by default: not in the default shell.json" "" \
    "$(jq -r '[.bar.left, .bar.center, .bar.right, .services, (.plugins | keys)] | add | map(select(. == "haseen.todoist")) | .[]' "$HASEEN_PATH/default/shell.json")"
assert_eq "todoist keeps the upstream licence" "yes" "$([[ -f $P/LICENSE && -f $P/UPSTREAM.md ]] && echo yes)"
assert_contains "todoist LICENSE is upstream MIT" "$(cat "$P/LICENSE")" "Copyright (c) 2026 aryan-techie"
assert_contains "NOTICE.md lists todoist" "$(cat "$REPO/NOTICE.md")" "share/haseen/shell/plugins/haseen.todoist/"

# --- naming and theme rules ---------------------------------------------------------
# Relative paths: the checkout's own path may contain the owner's user name.
code() { (cd "$P" && grep -rnI --include='*.qml' --include='*.js' --include='*.sh' --include='*.json' --exclude-dir=tests -v -E '^\s*(//|#)' .); }
assert_eq "todoist code has no Omarchy identifiers or imports" "" \
    "$(code | grep -E 'qs\.(Commons|Ui)\b|OMARCHY_PATH|omarchy-|"t1nk33r\.todoist"' || true)"
assert_eq "todoist QML has no hex colours" "" "$(grep -nE '"#[0-9a-fA-F]{3,8}"' "$P"/*.qml || true)"
assert_eq "every todoist Text is plain text" "" \
    "$(for f in "$P"/*.qml; do awk -v f="${f##*/}" '/^[[:space:]]*Text[[:space:]]*\{/ { open = FNR; plain = 0 } open && /textFormat: Text.PlainText/ { plain = 1 } open && /^[[:space:]]*\}/ { if (!plain) print f ":" open; open = 0 }' "$f"; done)"
assert_eq "no token or header in any argv the shell builds" "" \
    "$(grep -nE '"(Bearer|Authorization)|apiToken.*(command|push)' "$P"/*.qml || true)"

# --- node suites ----------------------------------------------------------------------
NODE=$(command -v node || true)
if [[ -n $NODE ]]; then
    for t in model haseen; do
        capture "$NODE" --test "$P/tests/$t.test.mjs"
        assert_status "todoist $t.test.mjs" 0 "$STATUS"
        ((STATUS == 0)) || printf '%s\n' "$OUTPUT" | tail -20 >&2
    done
else
    echo "  skip: node not installed (todoist model suites)" >&2
fi

# --- haseen-todoist.sh ----------------------------------------------------------------
LOG="$SANDBOX/curl.log"
CONF="$SANDBOX/curl.conf"
FIX="$SANDBOX/fixtures"
mkdir -p "$FIX"
today=$(date +%Y-%m-%d)
jq -n --arg today "$today" '{results: [
    {id: "101", content: "File the report", priority: 4, due: {date: "2001-01-01", string: "1 Jan"}, project_id: "p1", labels: ["errands"]},
    {id: "102", content: "Water <b>plants</b>", priority: 1, due: {date: $today, string: "today"}},
    {id: "103", content: "Call Sam", priority: 3, due: {date: $today, string: "today 9am"}}
], next_cursor: null}' >"$FIX/today.json"
jq -cn '{results: [range(0; 200) | {id: ("a" + tostring), content: "task"}], next_cursor: "more"}' >"$FIX/all-page.json"
export CURL_LOG="$LOG" CURL_CONF="$CONF" CURL_FIX="$FIX"
stub curl 'method=GET url=""
for a in "$@"; do
    case "$a" in
    /dev/fd/*) cat "$a" >>"$CURL_CONF" ;;
    esac
done
prev=""
for a in "$@"; do
    [ "$prev" = "-X" ] && method="$a"
    prev="$a"
    url="$a"
done
printf "%s %s ARGV:%s\n" "$method" "$url" "$*" >>"$CURL_LOG"
case "$method $url" in
"GET https://api.todoist.com/api/v1/tasks/filter?query=%23Inbox"*) printf "{\"results\":[{\"id\":\"201\",\"content\":\"In the inbox\"}],\"next_cursor\":null}\n200" ;;
"GET https://api.todoist.com/api/v1/tasks/filter"*) cat "$CURL_FIX/today.json"; printf "\n200" ;;
"GET https://api.todoist.com/api/v1/tasks?"*) cat "$CURL_FIX/all-page.json"; printf "\n200" ;;
"GET https://api.todoist.com/api/v1/projects?limit=200") printf "{\"results\":[{\"id\":\"p1\",\"name\":\"Home\"}],\"next_cursor\":null}\n200" ;;
"GET https://api.todoist.com/api/v1/labels?limit=200") printf "{\"results\":[{\"id\":\"l1\",\"name\":\"errands\"},{\"id\":\"l2\",\"name\":\"Work Stuff\"}],\"next_cursor\":null}\n200" ;;
"POST https://api.todoist.com/api/v1/tasks/quick")
    case "$*" in
    *broken*) printf "{\"id\":\"105\"}\n200" ;;
    *) printf "{\"id\":\"104\"}\n200" ;;
    esac ;;
"POST https://api.todoist.com/api/v1/tasks/105") printf "{\"error\":\"down\"}\n503" ;;
"POST https://api.todoist.com/api/v1/tasks/"*"/close") printf "\n204" ;;
"POST https://api.todoist.com/api/v1/tasks/"*) printf "{}\n200" ;;
"DELETE https://api.todoist.com/api/v1/tasks/"*) printf "\n204" ;;
*) printf "{\"error\":\"nope\"}\n404" ;;
esac'

state="$XDG_STATE_HOME/haseen/todoist"
legacy="$HOME/.local/state/omarchy/t1nk33r.todoist"
capture "$H" dir
assert_eq "helper: haseen's state directory by default" "$state" "$OUTPUT"

capture bash -c 'printf "{\"apiToken\":\"%s\"}" "$TOKEN" | "$1" set --dry-run' _ "$H"
assert_status "helper set --dry-run" 0 "$STATUS"
assert_dry_pure "helper set" "$OUTPUT"
assert_not_contains "helper --dry-run never prints the token" "$OUTPUT" "$TOKEN"
assert_eq "helper --dry-run writes nothing" "no" "$([[ -e $state ]] && echo yes || echo no)"

capture bash -c 'printf "{\"apiToken\":\"%s\",\"barCountMode\":\"all\"}" "$TOKEN" | "$1" set' _ "$H"
assert_status "helper set" 0 "$STATUS"
assert_eq "helper: directory 0700, settings 0600" "700 600" "$(stat -c %a "$state") $(stat -c %a "$state/settings.json")"
capture bash -c 'printf "{\"filter\":\"#Work\"}" | "$1" set' _ "$H"
assert_eq "helper set merges keys" "all|#Work|true" "$(jq -r '[.barCountMode, .filter, (.apiToken == env.TOKEN)] | map(tostring) | join("|")' "$state/settings.json")"
capture bash -c 'printf "{\"apiToken\":\"x\",\"rm\":1}" | "$1" set' _ "$H"
assert_status "helper set refuses unknown keys" 1 "$STATUS"
capture bash -c 'printf "{\"showTaskMeta\":\"yes\"}" | "$1" set' _ "$H"
assert_status "helper set refuses a showTaskMeta that is not a boolean" 1 "$STATUS"
capture bash -c 'printf "{\"showTaskMeta\":false}" | "$1" set' _ "$H"
assert_eq "helper set keeps showTaskMeta false (plan 228)" "0|false" "$STATUS|$(jq -r .showTaskMeta "$state/settings.json")"

: >"$LOG"
: >"$CONF"
capture "$H" api GET "tasks?limit=200"
assert_status "helper api" 0 "$STATUS"
assert_contains "helper api prints the body" "$OUTPUT" 'next_cursor":"more"}'
assert_eq "helper api ends with the HTTP status" "200" "$(tail -n1 <<<"$OUTPUT")"
assert_eq "helper api: the token is in the piped config only" "header = \"Authorization: Bearer $TOKEN\"" "$(cat "$CONF")"
assert_not_contains "helper api: no token in curl's argv" "$(cat "$LOG")" "$TOKEN"
assert_contains "helper api: https only, 10 s, status written out, no -f" "$(cat "$LOG")" "-sS --max-time 10 --proto =https -X GET -w"
for bad in "https://example.org/x" "tasks/../../x" "tasks?q=a b" "//evil/tasks"; do
    capture "$H" api GET "$bad"
    assert_status "helper api refuses '$bad'" 1 "$STATUS"
done
capture "$H" api PATCH tasks
assert_status "helper api refuses an unknown method" 1 "$STATUS"
assert_not_contains "nothing refused reached curl" "$(cat "$LOG")" "example.org"

mkdir -p "$legacy" && chmod 700 "$legacy"
printf 'header = "Authorization: Bearer old"\n' >"$legacy/curl-headers.conf"
printf '{"apiToken":"old","panelWidth":400}\n' >"$legacy/settings.json"
mv "$state" "$SANDBOX/haseen-todoist-moved"
capture "$H" dir
assert_eq "helper: the legacy directory is used in place when haseen has none" "$legacy" "$OUTPUT"
capture "$H" clear-token --dry-run
assert_dry_pure "helper clear-token" "$OUTPUT"
assert_eq "helper clear-token --dry-run keeps the token" "old" "$(jq -r .apiToken "$legacy/settings.json")"
capture "$H" clear-token
assert_status "helper clear-token" 0 "$STATUS"
assert_eq "helper clear-token: token gone, the rest kept" "null|400" "$(jq -r '[.apiToken, .panelWidth] | map(tostring) | join("|")' "$legacy/settings.json")"
assert_eq "helper clear-token empties upstream's header copy" "0" "$(stat -c %s "$legacy/curl-headers.conf")"
capture "$H" api GET tasks
assert_status "helper api without a token exits 3" 3 "$STATUS"
rm -rf "$legacy"
mv "$SANDBOX/haseen-todoist-moved" "$state"
capture "$H" dir
assert_eq "helper: haseen's directory again" "$state" "$OUTPUT"

# --- the plugin in the real Quickshell engine ----------------------------------------
if [[ ! -x $QS_BIN ]] || ! command -v dbus-run-session >/dev/null; then
    echo "  skip: Quickshell not installed; todoist engine scenarios not run" >&2
    [[ ${HASEEN_REQUIRE_ENGINE:-0} != 1 ]] || assert_eq "todoist: required engine prerequisite" available unavailable
else
    harness="$SANDBOX/shell"
    mkdir -p "$harness"
    for module in Haseen Compat Ui Commons; do
        ln -s "$HASEEN_PATH/shell/$module" "$harness/$module"
    done
    ln -s "$HASEEN_PATH/shell/plugins" "$harness/plugins"
    mkdir -p "$XDG_CONFIG_HOME/haseen"
    printf '{"plugins":{"haseen.todoist":{"settings":{"debugIpc":true}}}}\n' >"$XDG_CONFIG_HOME/haseen/shell.json"
    printf '{"apiToken":"%s","barCountMode":"today"}\n' "$TOKEN" >"$state/settings.json"
    : >"$LOG"
    : >"$CONF"
    cat >"$harness/shell.qml" <<EOF
import QtQuick
import Quickshell
import qs.Haseen
import qs.Haseen.Widgets

ShellRoot {
    id: probe

    property var svc: null
    property var widget: null
    property var panel: null
    property int step: 0
    property int ticks: 0
    property real stamp: 0
    property var seen: ({})

    function make(file: string, props: var): var {
        const c = Qt.createComponent("file://$P/" + file);
        const o = c.createObject(win.contentItem, props);
        if (!o)
            console.log("RESULT " + JSON.stringify({ error: file + ": " + c.errorString() }));
        return o;
    }

    // Every item under one, depth first, that answers pred.
    function find(item: var, pred: var): var {
        const out = [];
        const walk = it => {
            if (!it)
                return;
            if (pred(it))
                out.push(it);
            for (let i = 0; i < it.children.length; i++)
                walk(it.children[i]);
        };
        walk(item);
        return out;
    }

    function metaRows(): var {
        const out = {};
        for (const row of probe.find(probe.panel, it => it.metaLabel !== undefined && it.task !== undefined))
            if (row.task)
                out[row.task.id] = row.metaLabel;
        return out;
    }

    // Which of the panel's keys and quick add holds focus in the panel's
    // scope. An offscreen window is never active, so no item has active
    // focus; the focus a hidden field kept is what took the keys away.
    function focusName(): string {
        const keys = probe.find(probe.panel, it => it.objectName === "todoistKeys")[0];
        return keys && keys.focus ? "todoistKeys" : probe.quickAdd() && probe.quickAdd().focus ? "quick add" : "neither";
    }

    function quickAdd(): var {
        return probe.find(probe.panel, it => it.placeholderText !== undefined && String(it.placeholderText).indexOf("Add a task") === 0)[0];
    }

    FloatingWindow {
        id: win

        visible: true
        implicitWidth: 420
        implicitHeight: 560

        // The bar cell a three-digit count takes (plan 228).
        BarButton {
            id: ref

            inBar: true
            glyph: "x"
            text: "999"
        }
    }

    // haseen:ui-timeout
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            if (++probe.ticks > 300) {
                console.log("RESULT " + JSON.stringify({ error: "timeout at step " + probe.step, seen: probe.seen }));
                Qt.quit();
                return;
            }
            if (!probe.svc) {
                if (!Plugins.registry["haseen.todoist"])
                    return;
                probe.svc = probe.make("Service.qml", { pluginId: "haseen.todoist", settings: Qt.binding(() => Plugins.settingsFor("haseen.todoist")) });
                Plugins.registerRole("todoist", "haseen.todoist", probe.svc);
                return;
            }
            const s = probe.svc;
            if (probe.step === 0 && s.lastSyncedAt > 0 && !s.loading) {
                probe.widget = probe.make("Widget.qml", { pluginId: "haseen.todoist", inBar: true });
                probe.panel = probe.make("Panel.qml", { pluginId: "haseen.todoist", width: 420, height: 520 });
                probe.seen.loaded = { stateDir: s.stateDir, tasks: s.tasks.map(t => t.id), overdue: s.overdueCount,
                    bar: probe.widget.text, glyph: probe.widget.glyph !== "", tooltip: s.tooltipText, panelOpen: s.panelOpen,
                    settingsView: probe.panel.settingsView, width: probe.widget.implicitWidth, natural: probe.widget.contentWidth,
                    reserve: ref.implicitWidth };
                probe.step = 9;
            } else if (probe.step === 9 && Object.keys(probe.metaRows()).length === s.tasks.length) {
                // The rows are laid out a tick after the panel is made.
                probe.seen.metaOff = probe.metaRows();
                s.setShowTaskMeta(true);
                // Quick add has the keys; opening the key list hides it.
                probe.quickAdd().forceActiveFocus();
                probe.seen.focus = { field: probe.focusName() };
                probe.panel.helpOpen = true;
                probe.step = 10;
            } else if (probe.step === 10) {
                probe.seen.focus.help = probe.focusName();
                probe.panel.helpOpen = false;
                probe.quickAdd().forceActiveFocus();
                probe.panel.settingsView = true;
                probe.step = 11;
            } else if (probe.step === 11) {
                probe.seen.focus.settings = probe.focusName();
                probe.panel.settingsView = false;
                probe.step = 12;
            } else if (probe.step === 12 && Object.keys(s.projectsById).length > 0 && !s.loading
                    && Object.keys(probe.metaRows()).length === s.tasks.length) {
                probe.seen.meta = { on: s.showTaskMeta, rows: probe.metaRows() };
                s.requestComplete("103");
                probe.step = 1;
            } else if (probe.step === 1 && s.completingTaskIds.length === 0 && !s.loading) {
                probe.seen.completed = { tasks: s.tasks.map(t => t.id) };
                s.submitQuickAdd("buy milk");
                probe.step = 2;
            } else if (probe.step === 2 && s.quickAddDone > 0 && !s.quickAddSubmitting && !s.loading) {
                // An "@word" is matched to a label and set on the new task.
                s.submitQuickAdd("pay rent @err");
                probe.step = 21;
            } else if (probe.step === 21 && s.quickAddDone > 1 && !s.quickAddSubmitting && !s.loading) {
                probe.seen.labelled = { error: s.errorText };
                // The task is made but its labels are refused (503): the
                // warning must outlive the refresh that follows.
                probe.stamp = s.lastSyncedAt;
                s.submitQuickAdd("broken thing @err");
                probe.step = 22;
            } else if (probe.step === 22 && s.quickAddDone > 2 && !s.quickAddSubmitting && !s.loading && s.lastSyncedAt > probe.stamp) {
                probe.seen.warned = { error: s.errorText, failure: s.failure === null };
                s.userRefresh();
                probe.step = 23;
            } else if (probe.step === 23 && !s.loading && s.listFetch === null) {
                probe.seen.warnCleared = { error: s.errorText };
                // The bar count's mode changed while a count runs: the
                // Inbox count in flight must not show as the total.
                s.setBarCountMode("inbox");
                s.setBarCountMode("all");
                probe.seen.countAsked = { pending: s.barCountPending };
                probe.step = 20;
            } else if (probe.step === 20 && s.barCountFetch === null && !s.barCountPending) {
                probe.seen.count = { value: s.barCountValue, truncated: s.barCountTruncated, tooltip: s.tooltipText };
                s.selectQuickView("all");
                probe.step = 3;
            } else if (probe.step === 3 && s.quickView === "all" && !s.loading && s.tasks.length > 3) {
                probe.seen.all = { tasks: s.tasks.length, truncated: s.listTruncated, stat: s.taskCount };
                probe.panel.destroy();
                probe.step = 4;
            } else if (probe.step === 4 && !s.panelOpen && s.writing === null && s.writes.length === 0 && !s.loading) {
                probe.seen.closed = { panelOpen: s.panelOpen, error: s.errorText };
                // Three edits and three deletes back to back, as x, y, x, y,
                // x, y does: each reaches the server, in order. One Process
                // per verb ran the first and only the last of each three.
                probe.stamp = s.lastSyncedAt;
                s.editTask("a1", "first edit");
                s.editTask("a2", "second edit");
                s.editTask("a3", "third edit");
                s.deleteTask("a4");
                s.deleteTask("a5");
                s.deleteTask("a6");
                probe.seen.queued = { gone: !s.tasks.some(t => ["a4", "a5", "a6"].indexOf(t.id) !== -1), edited: s.tasks.filter(t => t.content.indexOf(" edit") !== -1).length };
                probe.step = 5;
            } else if (probe.step === 5 && s.actionQueue.length === 0 && s.lastSyncedAt > probe.stamp && !s.loading) {
                probe.seen.actions = { error: s.errorText };
                console.log("RESULT " + JSON.stringify(probe.seen));
                Qt.quit();
            }
        }
    }
}
EOF
    capture env QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness"
    result="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | tail -n1)"
    [[ -n $result ]] || _fail "todoist engine produced no result" "$OUTPUT"
    r() { jq -r "$1" <<<"${result:-"{}"}"; }
    assert_eq "engine: no error" "null" "$(r .error)"
    assert_eq "engine: state directory" "$state" "$(r .loaded.stateDir)"
    assert_eq "engine: Today list, overdue first, then by priority" "101,103,102" "$(r '.loaded.tasks | join(",")')"
    assert_eq "engine: one overdue" "1" "$(r .loaded.overdue)"
    assert_eq "engine: bar count is today's (the list's own count)" "3" "$(r .loaded.bar)"
    assert_eq "engine: the bar mark shows" "true" "$(r .loaded.glyph)"
    assert_eq "engine: tooltip" "Todoist: 3 today" "$(r .loaded.tooltip)"
    assert_eq "engine: an open panel tells the service" "true" "$(r .loaded.panelOpen)"
    assert_eq "engine: a token opens the task list, not Settings" "false" "$(r .loaded.settingsView)"
    assert_eq "engine: a bar count keeps a three-digit cell, wider than the count alone" "true|true" \
        "$(r '[(.loaded.width == .loaded.reserve), (.loaded.width > .loaded.natural)] | map(tostring) | join("|")')"
    assert_eq "engine: no project or label line while Settings leaves it off" '{"101":"","102":"","103":""}' "$(jq -c .metaOff <<<"${result:-"{}"}")"
    assert_eq "engine: the line on: #Project then @labels, from the project names" "true|#Home  @errands|" \
        "$(r '[.meta.on, .meta.rows["101"], .meta.rows["102"]] | map(tostring) | join("|")')"
    assert_eq "engine: the project names were asked for once" "1" "$(grep -c 'GET https://api.todoist.com/api/v1/projects?limit=200 ' "$LOG")"
    assert_eq "engine: the line's setting was saved" "true" "$(jq -r .showTaskMeta "$state/settings.json")"
    assert_eq "engine: quick add had the keys" "quick add" "$(r .focus.field)"
    assert_eq "engine: the keys come back when the key list opens over quick add" "todoistKeys" "$(r .focus.help)"
    assert_eq "engine: the keys come back when Settings opens over quick add" "todoistKeys" "$(r .focus.settings)"
    assert_contains "engine: completing closes the task on the server" "$(cat "$LOG")" "POST https://api.todoist.com/api/v1/tasks/103/close"
    assert_contains "engine: quick add goes through Todoist's parser, due today" "$(cat "$LOG")" 'POST https://api.todoist.com/api/v1/tasks/quick ARGV:-sS --max-time 10 --proto =https -X POST -w \n%{http_code} -H Content-Type: application/json --data-binary {"text":"buy milk today"}'
    assert_eq "engine: only the two quick adds with an @word ask for the labels" "2" "$(grep -c 'GET https://api.todoist.com/api/v1/labels?limit=200 ' "$LOG")"
    assert_contains "engine: the matched @word leaves the text Todoist parses" "$(cat "$LOG")" '--data-binary {"text":"pay rent today"}'
    assert_contains "engine: the matched label is set on the new task" "$(grep 'POST https://api.todoist.com/api/v1/tasks/104 ' "$LOG")" '{"labels":["errands"]}'
    assert_eq "engine: and no error after the labelled quick add" "" "$(r .labelled.error)"
    assert_eq "engine: refused labels leave a warning that outlives the list's refresh" \
        "Added the task, but couldn't set its labels: Todoist is failing right now (HTTP 503). down|true" \
        "$(r '[.warned.error, .warned.failure] | map(tostring) | join("|")')"
    assert_eq "engine: a refresh the user asks for clears the warning" "" "$(r .warnCleared.error)"
    assert_eq "engine: a count asked for while one runs waits for it" "true" "$(r .countAsked.pending)"
    assert_eq "engine: the count in flight for the old mode is dropped, the new mode's shown" "2000|true|Todoist: 2000+ total" \
        "$(r '[.count.value, .count.truncated, .count.tooltip] | map(tostring) | join("|")')"
    assert_eq "engine: the Inbox count was asked once" "1" "$(grep -c 'GET https://api.todoist.com/api/v1/tasks/filter?query=%23Inbox' "$LOG")"
    assert_eq "engine: All pages to the cap and says so" "2000|true|2000" "$(r '[.all.tasks, .all.truncated, .all.stat] | map(tostring) | join("|")')"
    assert_eq "engine: the All view was saved" "all" "$(jq -r .quickView "$state/settings.json")"
    assert_eq "engine: saving the view kept the token" "true" "$(jq -r '.apiToken == env.TOKEN' "$state/settings.json")"
    assert_eq "engine: a closed panel tells the service" "false|" "$(r '[.closed.panelOpen, .closed.error] | map(tostring) | join("|")')"
    assert_eq "engine: edits and deletes show at once" "true|3" "$(r '[.queued.gone, .queued.edited] | map(tostring) | join("|")')"
    assert_eq "engine: back-to-back edits and deletes all reach the server, in order" \
        "POST tasks/a1|POST tasks/a2|POST tasks/a3|DELETE tasks/a4|DELETE tasks/a5|DELETE tasks/a6" \
        "$(grep -E '^(POST|DELETE) https://api.todoist.com/api/v1/tasks/a[0-9]+ ' "$LOG" | sed -E 's|^([A-Z]+) https://api.todoist.com/api/v1/(tasks/a[0-9]+) .*|\1 \2|' | paste -sd'|')"
    assert_contains "engine: each edit sends its own text" "$(grep 'tasks/a2 ' "$LOG")" '{"content":"second edit"}'
    assert_eq "engine: the list is fetched again once, after the last of them" "0|1" \
        "$(sed -n '/tasks\/a1 /,/tasks\/a6 /p' "$LOG" | grep -c 'GET https://api.todoist.com/api/v1/tasks?limit=200 ')|$(sed -n '/tasks\/a6 /,$p' "$LOG" | grep -c 'GET https://api.todoist.com/api/v1/tasks?limit=200 ')"
    assert_eq "engine: and no error" "" "$(r .actions.error)"
    assert_not_contains "engine: the token never reached an argv" "$(cat "$LOG")" "$TOKEN"
    assert_eq "engine: no QML warnings" "" "$(grep -E 'ReferenceError|TypeError|is not defined|Cannot read property|Unable to assign|Binding loop|haseen.todoist/.*(error|warning)' <<<"$OUTPUT" || true)"
fi
