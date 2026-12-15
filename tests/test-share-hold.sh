# shellcheck shell=bash
# haseen:covers share/haseen/shell/Haseen/{ShareHold.qml,ScreenShareWatch.qml,Flags.qml,qmldir}
# haseen:covers share/haseen/shell/plugins/haseen.{notifications,pager}/** tools/smoke-session.conf
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Notifications held while the screen is shared or recorded (plan 300):
# ShareHold under Qt's own engine (share start holds, share stop leaves DND as
# it was, DND toggled mid-share wins, the setting off holds nothing, a
# recording counts as a share), then both notification daemons in the real
# Quickshell engine on a private bus, with notifications sent over D-Bus and
# the `recording` and `dnd` flags as files: held ones stay off screen and in
# history, a critical one shows as under DND.

SHELL_DIR="$HASEEN_PATH/shell"
PLUGINS="$SHELL_DIR/plugins"
QML=${QML_BIN:-/usr/lib/qt6/bin/qml}
QS_BIN=${QS_BIN:-/usr/bin/qs}

engine_skip() {
    echo "  skip: $1" >&2
    [[ ${HASEEN_REQUIRE_ENGINE:-0} == 1 ]] && assert_eq "$1: required engine prerequisite" available unavailable
    return 0
}

# --- wiring -----------------------------------------------------------------------
for id in haseen.pager haseen.notifications; do
    manifest="$PLUGINS/$id/manifest.json"
    assert_eq "$id: holdWhileSharing is a boolean setting, on by default" "boolean true" \
        "$(jq -r '.settings.holdWhileSharing | "\(.type) \(.default)"' "$manifest")"
    svc="$(cat "$PLUGINS/$id/Service.qml")"
    assert_contains "$id: the hold reads haseen's recording flag" "$svc" "recording: Flags.recording"
done
pager="$(cat "$PLUGINS/haseen.pager/Service.qml")"
fallback="$(cat "$PLUGINS/haseen.notifications/Service.qml")"
assert_contains "pager: the hold silences as DND does" "$pager" 'let muted = silencedNow ? "silenced"'
assert_contains "pager: the hold follows its setting" "$pager" "enabled: service.holdWhileSharing"
assert_contains "pager: no snooze offer on top of a hold" "$pager" "!sharingOfferHandled && !silencedNow"
assert_contains "fallback: the hold silences as DND does" "$fallback" "if (root.silencedNow && n.urgency !== NotificationUrgency.Critical)"
assert_contains "fallback: the hold follows its setting" "$fallback" "enabled: root.holdWhileSharing"
assert_eq "shares are counted in one place" "Haseen/ScreenShareWatch.qml" \
    "$(grep -rl 'xdph-streaming-' "$SHELL_DIR" --include='*.qml' | sed "s|^$SHELL_DIR/||" | grep -v '^plugins/haseen.privacy/' | sort | paste -sd' ')"
hold="$(cat "$SHELL_DIR/Haseen/ShareHold.qml")"
assert_not_contains "the hold never writes a flag" "$hold" "Flags.set"
assert_not_contains "and never polls" "$hold" "Timer"
assert_not_contains "nor does the share count" "$(cat "$SHELL_DIR/Haseen/ScreenShareWatch.qml")" "Timer"
for f in haseen.pager/Widget.qml haseen.notifications/Widget.qml; do
    assert_contains "$f: the bell names the reason on hover" "$(cat "$PLUGINS/$f")" "Notifications held while sharing the screen"
done
assert_contains "the fallback bell shows while held" "$(cat "$PLUGINS/haseen.notifications/Widget.qml")" "visible: Flags.dnd || held"
assert_contains "the pager bell is quiet while held" "$(cat "$PLUGINS/haseen.pager/Widget.qml")" "readonly property bool quiet: silenced || globalSnoozed || held"

# --- ShareHold under Qt's own engine -----------------------------------------------
if [[ -x $QML ]]; then
    sandbox share-hold
    # A copy beside the harness: loaded from Haseen/, the module's qmldir
    # would pull in singletons that need Quickshell.
    cp "$SHELL_DIR/Haseen/ShareHold.qml" "$SANDBOX/ShareHold.qml"
    cat >"$SANDBOX/Units.qml" <<EOF
import QtQuick

Window {
    property int failures: 0
    property var comp: Qt.createComponent("file://$SANDBOX/ShareHold.qml")

    function eq(name, expected, actual) {
        const e = JSON.stringify(expected), a = JSON.stringify(actual);
        if (e === a)
            console.warn("UNIT-PASS " + name);
        else {
            failures++;
            console.warn("UNIT-FAIL " + name + " expected " + e + " got " + a);
        }
    }

    // [holding, dnd, reason]: what the daemon reads.
    function state(h) {
        return [h.holding, h.dnd, h.reason];
    }

    Component.onCompleted: {
        try {
            run();
        } catch (e) {
            failures++;
            console.warn("UNIT-FAIL exception " + e);
        }
        Qt.exit(failures > 0 ? 1 : 0);
    }

    function run() {
        if (comp.status !== Component.Ready)
            throw comp.errorString();
        let h = comp.createObject(null);
        eq("at rest nothing is held", [false, false, ""], state(h));

        // Share start, then held; share stop, then DND as it was (off).
        h.sharing = true;
        eq("share start holds", [true, false, "sharing"], state(h));
        h.sharing = false;
        eq("share stop: nothing held, DND still off", [false, false, ""], state(h));

        // DND on before the share stays on through it and after it.
        h.dnd = true;
        h.sharing = true;
        eq("DND on before: held, DND on", [true, true, "sharing"], state(h));
        h.sharing = false;
        eq("share stop: DND back to on", [false, true, ""], state(h));

        // DND turned on mid-share is the user's: it stays on after.
        h.dnd = false;
        h.sharing = true;
        h.dnd = true;
        eq("DND turned on mid-share", [true, true, "sharing"], state(h));
        h.sharing = false;
        eq("and kept after the share", [false, true, ""], state(h));

        // DND turned off mid-share lets notifications through for the rest
        // of it; the next share holds again.
        h.sharing = true;
        h.dnd = false;
        eq("DND turned off mid-share lets them through", [false, false, ""], state(h));
        h.sharing = false;
        h.sharing = true;
        eq("the next share holds again", [true, false, "sharing"], state(h));

        // "Let everything through" (bell, panel, DND key) during a share.
        h.letThrough();
        eq("let through ends the hold", [false, false, ""], state(h));
        h.recording = true;
        eq("a recording joining the share does not undo it", [false, false, ""], state(h));
        h.sharing = false;
        eq("nor does the share ending under the recording", [false, false, ""], state(h));
        h.recording = false;
        h.letThrough();
        eq("let through with nothing held does nothing", [false, false, ""], state(h));

        // A recording counts as sharing, and names itself.
        h.recording = true;
        eq("a recording holds", [true, false, "recording"], state(h));
        h.sharing = true;
        eq("recording wins the reason over a share", "recording", h.reason);
        h.recording = false;
        eq("the share alone still holds", [true, false, "sharing"], state(h));
        h.sharing = false;

        // The setting off holds nothing; turned on mid-share it holds.
        h.enabled = false;
        h.sharing = true;
        h.recording = true;
        eq("setting off: nothing held", [false, false, ""], state(h));
        h.enabled = true;
        eq("setting on mid-share: held", [true, false, "recording"], state(h));
        h.enabled = false;
        eq("setting off mid-share: released", [false, false, ""], state(h));
        h.destroy();
    }
}
EOF
    out="$(cd "$SANDBOX" && QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 timeout 30 "$QML" Units.qml 2>&1)" && rc=0 || rc=$?
    assert_status "ShareHold units under qml" 0 "$rc"
    assert_eq "no ShareHold unit failed" "" "$(grep 'UNIT-FAIL' <<<"$out" || true)"
    assert_eq "every ShareHold unit ran" 19 "$(grep -c 'UNIT-PASS' <<<"$out")"
else
    engine_skip "qml runner missing: $QML"
fi

# --- both daemons in the real engine -------------------------------------------------
have_engine() { [[ -x $QS_BIN ]] && command -v dbus-run-session >/dev/null && command -v gdbus >/dev/null; }
if ! have_engine; then
    engine_skip "quickshell engine or gdbus missing: the daemons were not exercised"
    return 0
fi

# run_daemon ID: the plugin's Service.qml as the only service, driven step by
# step. Each step waits 400 ms, far beyond the flag watch and the bus.
run_daemon() {
    local id=$1 kind=$2
    sandbox "share-hold-$kind"
    local dir="$SANDBOX/shell"
    mkdir -p "$dir" "$XDG_CONFIG_HOME/haseen"
    for module in Haseen Compat Ui Commons; do ln -s "$SHELL_DIR/$module" "$dir/$module"; done
    # The offscreen platform has no layer-shell backend, so a copy of the
    # daemon drops its one top-level popup window block (Variants or
    # LazyLoader); delivery, history and the hold are the shipped code.
    mkdir -p "$dir/plugins"
    cp -R "$PLUGINS/$id" "$dir/plugins/$id"
    awk '/^    (Variants|LazyLoader) \{$/ { skip = 1 } !skip { print } skip && /^    }$/ { skip = 0 }' \
        "$PLUGINS/$id/Service.qml" >"$dir/plugins/$id/Service.qml"
    printf '{"services": ["%s"]}\n' "$id" >"$XDG_CONFIG_HOME/haseen/shell.json"
    # shown(): what is on screen; kept(): what history or Held Back has.
    local shown kept
    if [[ $kind == pager ]]; then
        shown='svc.recentRows.map(r => r.summary)'
        kept='svc.heldRows.map(r => r.summary)'
    else
        shown='svc.popups.map(n => n.summary)'
        kept='svc.history.map(n => n.summary)'
    fi
    cat >"$dir/shell.qml" <<QML
import QtQuick
import Quickshell
import qs.Haseen
import "plugins/$id" as Daemon

ShellRoot {
    id: root

    Daemon.Service {
        id: svc
        pluginId: "$id"
        settings: ({})
    }

    function note(name, value): void {
        console.warn("RESULT " + name + " " + JSON.stringify(value));
    }
    function look(name): void {
        note(name, { held: svc.sharingHold, reason: svc.sharingHoldReason, dnd: Flags.dnd, shown: $shown, kept: $kept });
    }
    function send(summary, critical): void {
        Quickshell.execDetached(["gdbus", "call", "--session", "--dest", "org.freedesktop.Notifications",
            "--object-path", "/org/freedesktop/Notifications", "--method", "org.freedesktop.Notifications.Notify", "--",
            "test", "0", "", summary, "", "@as []", critical ? "{'urgency': <byte 2>}" : "@a{sv} {}", "-1"]);
    }

    property int step: 0
    Timer {
        interval: 400
        repeat: true
        running: true
        onTriggered: {
            switch (root.step++) {
            case 2:
                root.send("before", false);
                break;
            case 3:
                root.look("rest");
                // A recording counts as a share.
                Flags.set("recording", true);
                break;
            case 4:
                root.send("during", false);
                root.send("urgent", true);
                break;
            case 5:
                root.look("recording");
                Flags.set("recording", false);
                break;
            case 6:
                root.send("after", false);
                break;
            case 7:
                root.look("stopped");
                Flags.set("dnd", true);
                break;
            case 8:
                Flags.set("recording", true);
                break;
            case 9:
                root.look("dnd before the share");
                // The user turns DND off mid-share: notifications come through.
                Flags.set("dnd", false);
                break;
            case 10:
                root.send("let through", false);
                break;
            case 11:
                root.look("dnd off mid-share");
                Flags.set("recording", false);
                break;
            case 12:
                Flags.set("recording", true);
                break;
            case 13:
                // The user turns DND on mid-share: it stays on after.
                Flags.set("dnd", true);
                break;
            case 14:
                Flags.set("recording", false);
                break;
            case 15:
                root.look("dnd on mid-share");
                Flags.set("dnd", false);
                svc.settings = { holdWhileSharing: false };
                break;
            case 16:
                Flags.set("recording", true);
                break;
            case 17:
                root.send("setting off", false);
                break;
            case 18:
                root.look("setting off");
                Flags.set("recording", false);
                Qt.quit();
                break;
            }
        }
    }
}
QML
    local run
    run="$(mktemp -d "${TMPDIR:-/tmp}/sharehold.XXXXXX")"
    chmod 700 "$run"
    set +e
    setsid env XDG_RUNTIME_DIR="$run" HASEEN_USER_STATE="$SANDBOX/state" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' \
        QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout -k 5 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$dir" \
        >"$SANDBOX/engine.out" 2>&1
    STATUS=$?
    set -e
    rm -rf "$run"
    OUTPUT="$(cat "$SANDBOX/engine.out")"
}
result() { sed -n "s/^.*RESULT $1 //p" <<<"$OUTPUT" | head -n1 | jq -c "$2"; }

# The fallback: popups on screen, every tracked notification in history.
run_daemon haseen.notifications fallback
assert_status "fallback: the engine run exits 0" 0 "$STATUS"
assert_eq "fallback: at rest a notification pops up" '{"held":false,"shown":["before"]}' "$(result rest '{held, shown}')"
assert_eq "fallback: a recording holds, and names itself" '["recording",false]' "$(result recording '[.reason, .dnd]')"
assert_eq "fallback: the hold clears what was on screen and keeps new ones off it; a critical one shows, as under DND" '["urgent"]' "$(result recording .shown)"
# "during" and "urgent" are sent together, so they may arrive in either order.
assert_eq "fallback: and both land in history" '["before","during","urgent"]' "$(result recording '.kept | sort')"
assert_eq "fallback: the share's end releases the hold, DND still off" '{"held":false,"dnd":false}' "$(result stopped '{held, dnd}')"
assert_eq "fallback: and notifications pop up again" true "$(result stopped '.shown | index("after") != null')"
assert_eq "fallback: DND on before the share" '{"held":true,"dnd":true}' "$(result "dnd before the share" '{held, dnd}')"
assert_eq "fallback: DND turned off mid-share lets them through" '{"held":false,"dnd":false,"shown":true}' \
    "$(result "dnd off mid-share" '{held, dnd, shown: (.shown | index("let through") != null)}')"
assert_eq "fallback: DND turned on mid-share stays on after" '{"held":false,"dnd":true}' "$(result "dnd on mid-share" '{held, dnd}')"
assert_eq "fallback: with the setting off a recording holds nothing" '{"held":false,"shown":true}' \
    "$(result "setting off" '{held, shown: (.shown | index("setting off") != null)}')"
assert_eq "fallback: no QML error in the daemon or the hold" "" \
    "$(grep -E '(haseen\.notifications/[A-Za-z]+|Haseen/(ShareHold|ScreenShareWatch))\.qml:[0-9]+' <<<"$OUTPUT" || true)"

# The pager (the default daemon): Recent lists what came through, Held Back
# what quiet kept.
run_daemon haseen.pager pager
assert_status "pager: the engine run exits 0" 0 "$STATUS"
assert_eq "pager: at rest a notification comes through" '{"held":false,"shown":["before"],"kept":[]}' "$(result rest '{held, shown, kept}')"
assert_eq "pager: a recording holds, and names itself" '["recording",false]' "$(result recording '[.reason, .dnd]')"
assert_eq "pager: a held one goes to Held Back, a critical one is shown as under DND" '{"shown":["before"],"kept":["during"]}' \
    "$(result recording '{shown, kept}')"
assert_eq "pager: the share's end releases the hold, DND still off" '{"held":false,"dnd":false,"after":true}' \
    "$(result stopped '{held, dnd, after: (.shown | index("after") != null)}')"
assert_eq "pager: DND on before the share" '{"held":true,"dnd":true}' "$(result "dnd before the share" '{held, dnd}')"
assert_eq "pager: DND turned off mid-share lets them through" '{"held":false,"dnd":false,"shown":true}' \
    "$(result "dnd off mid-share" '{held, dnd, shown: (.shown | index("let through") != null)}')"
assert_eq "pager: DND turned on mid-share stays on after" '{"held":false,"dnd":true}' "$(result "dnd on mid-share" '{held, dnd}')"
assert_eq "pager: with the setting off a recording holds nothing" '{"held":false,"kept":false}' \
    "$(result "setting off" '{held, kept: (.kept | index("setting off") != null)}')"
assert_eq "pager: no QML error in the daemon or the hold" "" \
    "$(grep -E '(haseen\.pager/[A-Za-z]+|Haseen/(ShareHold|ScreenShareWatch))\.qml:[0-9]+' <<<"$OUTPUT" || true)"
