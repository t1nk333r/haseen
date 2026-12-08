# shellcheck shell=bash
# haseen:covers bin/haseen-plugin-validate share/haseen/shell/Compat/Manifest.js
# haseen:covers share/haseen/shell/lib/plugin.sh share/haseen/shell/plugin.schema.json
# haseen:covers share/haseen/shell/plugins/*/manifest.json
# haseen:covers share/haseen/shell/plugins/haseen.{notifications,pager}/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# haseen.pager (plan 025): the notification daemon ported from njpatel's
# omapager. The manifest validates and provides the notifications role,
# haseen.notifications steps aside for it, no hex colours, every Timer is
# marked, nothing Omarchy-only or Python is left, Do Not Disturb is the dnd
# flag, and the upstream pure-JS tests (Detect/Layout/Markup/Security/Store)
# pass under node and under Qt's own engine (qmltestrunner).

SHELL_DIR="$HASEEN_PATH/shell"
PLUGINS="$SHELL_DIR/plugins"
PAGER="$PLUGINS/haseen.pager"
QMLTESTRUNNER=${QMLTESTRUNNER:-/usr/lib/qt6/bin/qmltestrunner}
# Resolved before sandbox() narrows PATH to /usr/bin:/bin.
NODE_BIN=${NODE_BIN:-$(command -v node || true)}

# --- manifest ----------------------------------------------------------------
sandbox pager
capture haseen plugin validate haseen.pager haseen.notifications
assert_status "pager validate" 0 "$STATUS"
assert_contains "pager validates" "$OUTPUT" "ok: haseen.pager (builtin:"
assert_contains "notifications still validates" "$OUTPUT" "ok: haseen.notifications (builtin:"
assert_dry_pure "plugin validate" "$OUTPUT"
manifest="$PAGER/manifest.json"
assert_eq "manifest is JSON" "0" "$(jq empty "$manifest" >/dev/null 2>&1; echo $?)"
assert_eq "kinds" "service,bar-widget,panel" "$(jq -r '.kinds | join(",")' "$manifest")"
assert_eq "provides notifications" "notifications" "$(jq -r '.provides | join(",")' "$manifest")"
assert_eq "notifications is the only role besides the fallback" "haseen.notifications haseen.pager" \
    "$(jq -r 'select((.provides // []) | index("notifications")) | .id' "$PLUGINS"/*/manifest.json | sort | paste -sd' ')"
assert_eq "fetchRemoteIcons defaults off (local-first)" "false" "$(jq -r '.settings.fetchRemoteIcons.default' "$manifest")"
assert_eq "debugIpc defaults off" "false" "$(jq -r '.settings.debugIpc.default' "$manifest")"
assert_eq "historyHours defaults to 24" "24" "$(jq -r '.settings.historyHours.default' "$manifest")"
assert_eq "MIT notice kept" "1" "$(grep -c 'Copyright (c) 2026 Neil Jagdish Patel' "$PAGER/LICENSE")"
assert_contains "UPSTREAM.md records the source" "$(cat "$PAGER/UPSTREAM.md")" "https://github.com/njpatel/omapager"
while read -r entry; do
    body="$(cat "$PAGER/$entry")"
    for prop in "property string pluginId" "property var settings" "property var screen"; do
        assert_contains "$entry declares $prop" "$body" "$prop"
    done
done < <(jq -r '.entry[]' "$manifest")

# --- haseen conventions ----------------------------------------------------------
assert_eq "no hex colour literals" "" \
    "$(grep -rnE '#[0-9a-fA-F]{3,8}\b' "$PAGER" --include='*.qml' --include='*.js' || true)"
assert_eq "bar widget text uses Theme.barForeground" "1" "$(grep -c 'Theme.barForeground' "$PAGER/Widget.qml")"
# Code lines only: comments and UPSTREAM.md may name Omarchy and credit omapager.
code_lines() { # GLOB... -> file:line:text of non-comment lines
    find "$PAGER" -type f \( "$@" \) -exec awk '!/^[[:space:]]*(\/\/|#|\*)/ { print FILENAME ":" FNR ":" $0 }' {} +
}
src=(-name '*.qml' -o -name '*.js' -o -name '*.sh' -o -name '*.json')
assert_eq "no Omarchy-only APIs or modules" "" \
    "$(code_lines "${src[@]}" | grep -E 'qs\.(Commons|Ui|Common|Services|Widgets|Modules)\b|OMARCHY|[Oo]marchy' || true)"
assert_eq "no oma* names left in code (the njpatel credit aside)" "" \
    "$(code_lines "${src[@]}" | grep -iE '(^|[^a-z])oma[a-z]' | grep -v 'njpatel' || true)"
assert_eq "no Python in the shell path" "" "$(code_lines -name '*.qml' -o -name '*.sh' | grep -E 'python|\.py\b' || true)"
assert_eq "no shader effects" "" "$(code_lines -name '*.qml' | grep -E 'MultiEffect|ShaderEffect|layer\.effect' || true)"
assert_eq "no Timer one-liners (the marker check reads one per line)" "" \
    "$(grep -rnE 'Timer[[:space:]]*\{.*\}' "$PAGER" --include='*.qml' || true)"
timers="$(find "$PAGER" -name '*.qml' -exec awk '
    function report(why) { print FILENAME ":" start ": " why }
    intimer && /\}/ {
        if (kind == "sample" && interval < 2000) report("sample interval < 2000")
        if (kind == "sample" && running != "gated") report("sample not gated")
        if (kind == "ui" && repeat) report("ui-timeout repeats")
        intimer = 0
    }
    intimer && /interval:[[:space:]]*[0-9]+/ { match($0, /[0-9]+/); interval = substr($0, RSTART, RLENGTH) + 0 }
    intimer && /running:/ { running = ($0 ~ /running:[[:space:]]*true[[:space:]]*$/) ? "always" : "gated" }
    intimer && /repeat:[[:space:]]*true/ { repeat = 1 }
    /^[[:space:]]*Timer[[:space:]]*\{/ {
        start = FNR; interval = 0; running = ""; repeat = 0; intimer = 1
        if (prev ~ /haseen:ui-timeout/) kind = "ui"
        else if (prev ~ /haseen:sample/) kind = "sample"
        else { report("unmarked Timer"); intimer = 0 }
    }
    { prev = $0 }' {} +)"
assert_eq "every Timer is marked, samplers >= 2 s and gated, timeouts single-shot" "" "$timers"
assert_eq "two samplers (snooze expiry, card clock)" "2" "$(grep -rc 'haseen:sample' "$PAGER/Service.qml")"

# --- Do Not Disturb is the shared flag ---------------------------------------------
svc="$(cat "$PAGER/Service.qml")"
assert_contains "dnd mirrors the flag" "$svc" "readonly property bool doNotDisturb: Flags.dnd"
assert_contains "dnd is written through Flags" "$svc" 'Flags.set("dnd", !!value)'
assert_contains "role toggleDnd()" "$svc" "function toggleDnd(): void"
assert_contains "role clear()" "$svc" "function clear(): void"
assert_eq "flags are read only through qs.Haseen Flags" "" "$(grep -rn 'flags/' "$PAGER" --include='*.qml' || true)"
assert_not_contains "no IpcHandler of its own for the shell-owned notifications target" "$svc" 'target: "notifications"'
assert_contains "pager IPC target" "$svc" 'target: "pager"'
assert_contains "debug hooks gated by settings.debugIpc" "$(cat "$PAGER/Panel.qml")" "enabled: root.settings.debugIpc === true"
assert_contains "state lives under HASEEN_USER_STATE/pager" "$svc" 'Paths.userState + "/pager"'
assert_contains "remote icons only when asked" "$svc" 'fetchIcons && web.length'
# Plan 074: a browser started by qs dies with every shell restart.
assert_eq "links never open as the shell's child (Qt.openUrlExternally)" "" \
    "$(grep -rnF 'openUrlExternally(' "$PAGER" --include='*.qml' --include='*.js' || true)"
for f in Service.qml Toast.qml; do
    body="$(cat "$PAGER/$f")"
    assert_contains "$f vets links with Security.openArgv" "$body" "Security.openArgv("
    assert_contains "$f opens them through Apps.launch" "$body" "Apps.launch(argv, {"
done
assert_contains "a card opens its source site only for a web row" "$svc" \
    'String(row.groupKey || "").indexOf("web:") === 0 && Markup.hostname(row.source)'
assert_contains "a muted notification stays tracked, so its updates keep one key" "$svc" "retainMuted(key);"

# --- audit fixes (plan 234) ---------------------------------------------------------
panel="$(cat "$PAGER/Panel.qml")"
assert_contains "the panel is sized like its siblings, from the card width" "$panel" "Theme.panelWidth(root.service ? root.service.widthSetting"
assert_not_contains "and is no longer a raw 300 px floor" "$panel" "Math.max(300,"
assert_eq "the held list's times follow timeFormat: HH:mm only inside clockTime" 1 "$(grep -c '"HH:mm"' "$PAGER/Panel.qml")"
tips="$(cat "$PAGER/Panel.qml" "$PAGER/SectionHeader.qml")"
assert_eq "the panel's eight glyph buttons have hover text" 8 "$(grep -c 'PanelToolTip {' <<<"$tips")"
assert_eq "and every tooltip text is translated" "" \
    "$(awk '/PanelToolTip \{/ { t = 1 } t && /text:/ { if ($0 !~ /I18n\.tr\(|Tip$/) print FNR ": " $0; t = 0 }' "$PAGER/Panel.qml" "$PAGER/SectionHeader.qml")"
assert_not_contains "the dead sharingDetectionStatus is gone" "$svc" "sharingDetectionStatus"
assert_contains "a transient notification is shown but never written to live.json" "$svc" "        if (row.transient)
            storeForget(key);
        else
            storePut(row);
        lookForReply(row);"
assert_contains "nor stored or held while quiet" "$svc" "            if (row.transient) {
                storeForget(key);
                release(key);
                if (rowIndexFor(key) < 0)
                    releaseLive(key);
                else
                    liveKeys[key].row = null;
                return;
            }
            storePut(row);
            storeClose(key, muted);"
show_row="$(awk '/function showRow\(row\)/ { on = 1 } on { print } on && /^    }$/ { exit }' "$PAGER/Service.qml")"
assert_contains "an update to a card fading out brings it back" "$show_row" "service.unmarkLeaving(key);
                Store.applyTo(toasts, index, next);"
assert_contains "a failed reply's error clears when the next is sent, past the guards" "$(awk '/function sendReply\(key, text\)/ { on = 1 } on { print } on && /^    }$/ { exit }' "$PAGER/Service.qml")" '            return;
        // Only once it is really sent: a refused send keeps the last error.
        replyError = "";'
assert_contains "and when IPC opens the field" "$(awk '/function reply\(text: string\)/ { on = 1 } on { print } on && /^        }$/ { exit }' "$PAGER/Service.qml")" 'service.replyError = "";'
toast="$(cat "$PAGER/Toast.qml")"
assert_contains "the reply text clears only once the field closes" "$toast" 'onReplyingChanged: {'
assert_contains "a failed reply shows on the field's border" "$toast" "border.color: card.replyError ? Theme.urgent"

# --- the owner's answers (plan 244) -------------------------------------------------
fn_body() { awk -v head="$1" 'index($0, head) == 1 { on = 1 } on { print } on && /^    }$/ { exit }' "$PAGER/Service.qml"; }
arrival="$(fn_body '    function handleNotification(notification) {')"
assert_contains "an identical copy takes over the card it repeats (Omarchy's Store.isDuplicate)" "$arrival" \
    "        const known = keyForOriginal(notification.id);
        const row = Store.snapshot(notification, known, NotificationUrgency);
        const key = known || keyForDuplicate(row, notification) || nextKey();
        row.key = key;"
duplicate="$(fn_body '    function keyForDuplicate(row, notification) {')"
assert_contains "a card on its way out is left to go" "$duplicate" "if (leaving[key])"
assert_contains "the copy must offer the same buttons" "$duplicate" \
    "Store.isDuplicate(row, shown) && JSON.stringify(actionsOf(key)) === buttons"
assert_contains "the rule is Omarchy's four text roles, haseen having no --exec hint" "$(cat "$PAGER/Store.js")" \
    'var DUPLICATE_ROLES = ["app", "source", "summary", "body"]'
sources="$(fn_body '    function quietSources(limit) {')"
assert_not_contains "Held Back keeps listing what was held after the quiet ends" "$sources" "if (!doNotDisturb && !globalSnoozeUntil)"
assert_not_contains "every held row stays until the panel clears it, as the bell counts it" "$(fn_body '    function heldFor(groupKey, limit) {')" "since"
assert_contains "the section is Held Back while anything is held" "$panel" \
    'title: root.quiet || root.heldCount > 0 ? I18n.tr("HELD BACK") : I18n.tr("SNOOZED SOURCES")'
assert_contains "role invokeLast()" "$svc" "function invokeLast(): bool {"
assert_contains "role showHistory()" "$svc" "function showHistory(): void {"
assert_contains "pager invokeLast goes through the role function" "$(awk '/function invokeLast\(\): string/ { on = 1 } on { print } on && /^        }$/ { exit }' "$PAGER/Service.qml")" \
    "service.invokeLast()"

# --- the deck's corner follows the bar (plan 157) ---------------------------------------
assert_contains "the pager's corner follows bar.position" "$svc" "Layout.edgeFor(Config.barPosition)"
assert_contains "beside a left bar the pager window sits on the left" "$svc" "left: service.edge.left"
assert_contains "against a bottom bar the deck hangs from the bottom" "$svc" "anchors.bottom: service.atBottom ? parent.bottom : undefined"
assert_contains "hover hit-tests in the same turned-over coordinates" "$svc" "Layout.fromEdge(y, 0, height, service.atBottom)"

# --- haseen.notifications is the fallback ---------------------------------------------
fallback="$(cat "$PLUGINS/haseen.notifications/Service.qml")"
assert_contains "fallback popups follow a bottom bar" "$fallback" 'readonly property bool atBottom: Config.barPosition === "bottom"'
assert_contains "and a left bar" "$fallback" 'readonly property bool atLeft: Config.barPosition === "left"'
assert_contains "the newest fallback popup is the one nearest the bar" "$fallback" "root.atBottom ? root.popups.slice().reverse() : root.popups"
assert_contains "fallback knows it is superseded" "$fallback" 'Config.services.indexOf("haseen.pager") >= 0'
assert_contains "fallback server only while not superseded" "$fallback" "model: root.superseded ? 0 : 1"
assert_contains "fallback gives up the role" "$fallback" 'Plugins.unregisterRole("notifications", root)'
assert_eq "fallback creates exactly one NotificationServer, inside the loader" "1" "$(grep -c 'NotificationServer {' "$PLUGINS/haseen.notifications/Service.qml")"
assert_eq "pager is the only other server" "1" "$(grep -c 'NotificationServer {' "$PAGER/Service.qml")"

# --- kdeconnect.sh -------------------------------------------------------------------
assert_eq "kdeconnect.sh parses" "0" "$(bash -n "$PAGER/kdeconnect.sh" >/dev/null 2>&1; echo $?)"
capture "$PAGER/kdeconnect.sh"
assert_status "kdeconnect.sh usage" 2 "$STATUS"
capture "$PAGER/kdeconnect.sh" reply /not/a/kdeconnect/path "hi" app body
assert_status "kdeconnect.sh refuses a foreign object path" 1 "$STATUS"

# --- upstream pure-JS tests ------------------------------------------------------------
if [[ -n $NODE_BIN && -x $NODE_BIN ]]; then
    out="$("$NODE_BIN" "$PAGER/tests/baseline.cjs" 2>&1)" && rc=0 || rc=$?
    assert_status "node baseline.cjs" 0 "$rc"
    assert_contains "baseline passed" "$out" "baseline: passed"
    out="$("$NODE_BIN" "$PAGER/tests/security.cjs" 2>&1)" && rc=0 || rc=$?
    assert_status "node security.cjs" 0 "$rc"
    assert_contains "security passed" "$out" "security: passed"
else
    echo "  (node not found: baseline.cjs/security.cjs skipped)"
fi
if [[ -x $QMLTESTRUNNER && -d /usr/lib/qt6/qml/QtTest ]]; then
    out="$(cd "$PAGER/tests" && QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' timeout 60 "$QMLTESTRUNNER" -input tst_security.qml 2>&1)" && rc=0 || rc=$?
    assert_status "qmltestrunner tst_security.qml" 0 "$rc"
    assert_contains "QtTest totals" "$out" "0 failed"
else
    echo "  (qmltestrunner/QtTest not found: tst_security.qml skipped)"
fi

# --- a replaced notification, in the real engine (plan 103) ---------------------
# An update (replaces_id) rewrites the card's row in place with a new arrival
# time. It gets a fresh countdown even when its duration is the old one
# (upstream 2952b1c00), and its picture is read again from the same path, which
# a sender's own file is never cached against (773a1fd6c).
QS_BIN=${QS_BIN:-/usr/bin/qs}
if [[ -x $QS_BIN ]]; then
    sandbox pager-toast
    harness="$SANDBOX/toast"
    mkdir -p "$harness" "$SANDBOX/run"
    chmod 700 "$SANDBOX/run"
    for module in Haseen Compat Ui Commons plugins; do
        ln -sfn "$HASEEN_PATH/shell/$module" "$harness/$module"
    done
    cat >"$harness/shell.qml" <<QML
import QtQuick
import Quickshell
ShellRoot {
    id: probe
    property var card: null
    property var out: ({})
    property int tick: 0
    ListModel { id: rows }
    function find(item, name) {
        if (item.objectName === name)
            return item;
        for (const c of item.children) {
            const f = find(c, name);
            if (f)
                return f;
        }
        return null;
    }
    Component.onCompleted: {
        rows.append({ key: "k", ts: 1, duration: 5000, image: "image://icon//tmp/cover.png", app: "Player", source: "Player",
                      summary: "Song", body: "", bodyRich: "", bodyLine: "", urgency: 1, groupKey: "app:player" });
        const c = Qt.createComponent("file://$PAGER/Toast.qml");
        if (c.status !== Component.Ready) {
            console.log("RESULT " + JSON.stringify({ error: c.errorString() }));
            Qt.quit();
            return;
        }
        card = c.createObject(probe, { row: rows.get(0) });
        // Plan 157: the scene's y counts from the edge the deck stacks
        // against. Against a bottom bar a card is turned over: 10 px from the
        // bar means its bottom edge sits 10 px above the deck's bottom.
        const at = (k, w) => ({ y: 10, scale: 1, opacity: 1, height: 58 })[w];
        const below = c.createObject(probe, { row: rows.get(0), drawnHeight: 58,
                                              scene: { at: at, deckHeight: 200, atBottom: true } });
        const above = c.createObject(probe, { row: rows.get(0), drawnHeight: 58,
                                              scene: { at: at, deckHeight: 200, atBottom: false } });
        probe.out.bottomGap = 200 - below.y - below.height;
        probe.out.bottomOrigin = below.transformOrigin === Item.Bottom;
        probe.out.topY = above.y;
        probe.out.topOrigin = above.transformOrigin === Item.Top;
        // Plan 234: a card revived from its expiry fade-out (an update lands
        // while it leaves) expires again on its own time.
        rows.append({ key: "e", ts: 1, duration: 400, image: "", app: "Build", source: "Build",
                      summary: "Done", body: "", bodyRich: "", bodyLine: "", urgency: 1, groupKey: "app:build" });
        const ec = c.createObject(probe, { row: rows.get(1) });
        probe.out.expiries = [];
        ec.expired.connect(() => probe.out.expiries.push(probe.tick));
        // Plan 234: a reply that fails keeps what was typed; the text goes
        // only once the field closes (sent, or cancelled).
        const rc = c.createObject(probe, { row: rows.get(0), replying: true });
        const input = probe.find(rc, "replyInput");
        let sent = "";
        rc.replySent.connect(t => sent = t);
        if (input) {
            input.text = "on my way";
            input.accepted();
            probe.out.replySent = sent;
            probe.out.replyKept = input.text;
            rc.replying = false;
            probe.out.replyCleared = input.text;
        }
    }
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            probe.tick += 1;
            if (probe.tick === 4) {
                probe.out.cached = probe.find(probe.card, "picture").cache;
                // Bank the time already shown, then replace the notification.
                probe.card.paused = true;
                probe.out.banked = probe.card.remaining;
                probe.card.paused = false;
                rows.setProperty(0, "ts", 2);
                probe.out.fresh = probe.card.remaining;
                probe.out.reloading = probe.card.reloading;
            } else if (probe.tick === 6) {
                probe.out.reloaded = !probe.card.reloading;
                probe.out.source = String(probe.find(probe.card, "picture").source);
                probe.out.expiredOnce = probe.out.expiries.length;
                rows.setProperty(1, "ts", 2);
            } else if (probe.tick === 12) {
                console.log("RESULT " + JSON.stringify(probe.out));
                Qt.quit();
            }
        }
    }
}
QML
    capture env XDG_RUNTIME_DIR="$SANDBOX/run" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness"
    result="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | tail -n 1)"
    [[ -n $result ]] || result='{"error":"no result"}'
    assert_eq "the card loads" "" "$(jq -r '.error // empty' <<<"$result")"
    assert_eq "the countdown ran before the update" true "$(jq -r '.banked < 5000 and .banked > 0' <<<"$result")"
    assert_eq "a replaced notification gets its full duration again" 5000 "$(jq -r .fresh <<<"$result")"
    assert_eq "and its picture is dropped for a turn" true "$(jq -r .reloading <<<"$result")"
    assert_eq "then read again" true "$(jq -r .reloaded <<<"$result")"
    assert_eq "from the same path" "image://icon//tmp/cover.png" "$(jq -r .source <<<"$result")"
    assert_eq "a sender's own file is never served from the cache" false "$(jq -r .cached <<<"$result")"
    assert_eq "against a bottom bar a card counts up from the deck's bottom (plan 157)" 10 "$(jq -r .bottomGap <<<"$result")"
    assert_eq "and shrinks towards the bar" true "$(jq -r .bottomOrigin <<<"$result")"
    assert_eq "against a top bar it counts down from the top" 10 "$(jq -r .topY <<<"$result")"
    assert_eq "and shrinks towards the top" true "$(jq -r .topOrigin <<<"$result")"
    assert_eq "a card expires on its own time (plan 234)" 1 "$(jq -r .expiredOnce <<<"$result")"
    assert_eq "and, revived by an update as it leaves, expires again" 2 "$(jq -r '.expiries | length' <<<"$result")"
    assert_eq "Enter sends the reply (plan 234)" "on my way" "$(jq -r .replySent <<<"$result")"
    assert_eq "and keeps the text until the reply is done" "on my way" "$(jq -r .replyKept <<<"$result")"
    assert_eq "which clears it" "" "$(jq -r .replyCleared <<<"$result")"
else
    echo "  (qs not found: the replaced-card check is skipped)"
fi
