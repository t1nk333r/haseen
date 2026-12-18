# shellcheck shell=bash
# haseen:covers share/haseen/shell/plugins/haseen.show-desktop/**
# haseen:covers share/haseen/default/shell.json
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# haseen.show-desktop, the show-desktop corner (plan 304): the manifest and
# its place in the defaults (off: a new built-in), the corner's contract with
# the bar, the pure logic in ShowDesktop.js under Qt's own JS engine (the
# settings, the corner's sides, the desktop's name, what a push does, the
# commands it sends), and the service and the bar mark in the real
# Quickshell engine with no compositor (nothing to hide, no QML error).

PLUGIN="$HASEEN_PATH/shell/plugins/haseen.show-desktop"
DEFAULT="$HASEEN_PATH/default/shell.json"
QML=${QML_BIN:-/usr/lib/qt6/bin/qml}
QS_BIN=${QS_BIN:-/usr/bin/qs}

engine_skip() {
    echo "  skip: $1" >&2
    [[ ${HASEEN_REQUIRE_ENGINE:-0} == 1 ]] && assert_eq "$1: required engine prerequisite" available unavailable
    return 0
}

# --- manifest and defaults ---------------------------------------------------
sandbox show-desktop
capture haseen plugin validate haseen.show-desktop
assert_status "show-desktop validates" 0 "$STATUS"
assert_contains "show-desktop ok" "$OUTPUT" "ok: haseen.show-desktop (builtin:"
assert_eq "a service and a bar mark" "service bar-widget" "$(jq -r '.kinds | join(" ")' "$PLUGIN/manifest.json")"
assert_eq "the widget finds its service by role" '["show-desktop"]' "$(jq -c .provides "$PLUGIN/manifest.json")"
assert_eq "defaults: bottom left, 150 ms, 4 px, the mark on" "bottom-left 150 4 true" \
    "$(jq -r '[.settings.corner.default, .settings.dwell.default, .settings.size.default, .settings.indicator.default] | map(tostring) | join(" ")' "$PLUGIN/manifest.json")"
assert_eq "no permissions: nothing runs, nothing is read" "[]" "$(jq -c .permissions "$PLUGIN/manifest.json")"
# A new built-in is off until the owner adds it to AGENTS.md's list.
assert_eq "default shell.json does not start it" "false" "$(jq '.services | index("haseen.show-desktop") != null' "$DEFAULT")"
assert_eq "default bar does not show it" "" "$(jq -r '.bar | [.left, .center, .right] | flatten | map(select(. == "haseen.show-desktop")) | join("")' "$DEFAULT")"
assert_eq "no key is bound" "" "$(grep -rn 'show-desktop' "$HASEEN_PATH/default/hypr/" || true)"

# --- what exists at rest, and the corner's contract --------------------------------
service="$(cat "$PLUGIN/Service.qml")"
corner="$(cat "$PLUGIN/CornerWindow.qml")"
widget="$(cat "$PLUGIN/Widget.qml")"
assert_not_contains "the service declares no window of its own" "$service" "PanelWindow {"
assert_contains "the corners load by URL" "$service" 'source: Qt.resolvedUrl("CornerWindow.qml")'
assert_contains "no corner window at all when off" "$service" 'active: root.cfg.corner !== "off"'
# The pointer stops on the screen's last pixel, which is the bar's when the
# bar is on that edge: the corner ignores the bar's zone and sits above it.
assert_contains "the corner reaches the screen's own corner" "$corner" "exclusionMode: ExclusionMode.Ignore"
assert_contains "the corner sits above the bar" "$corner" "WlrLayer.Overlay"
assert_not_contains "the corner reserves no zone" "$corner" "exclusiveZone"
assert_contains "the corner never takes the keyboard" "$corner" "WlrKeyboardFocus.None"
assert_contains "a quiet corner lets every click through" "$corner" "width: corner.armed ? corner.width : 0"
assert_contains "a press in the corner stops the dwell" "$corner" "onPressed: dwell.stop()"
assert_contains "the corner draws nothing" "$corner" 'color: "transparent"'
assert_contains "the mark takes no room while nothing is hidden" "$widget" "implicitWidth: shown ? contentWidth : 0"
assert_contains "a click on the mark brings the windows back" "$widget" "service.restore(root.screen)"
# The whole point: no window is moved to hide it.
# The one move is restore()'s, for a window opened on the desktop.
assert_eq "hiding moves no window" "1" "$(grep -c 'SD.moveCommand' "$PLUGIN/Service.qml")"
assert_eq "the move is restore()'s" "1" "$(sed -n '/function restore/,/^    }/p' "$PLUGIN/Service.qml" | grep -c 'SD.moveCommand')"
assert_eq "no polling timer (architecture 6)" "1" "$(grep -c 'Timer {' "$PLUGIN/CornerWindow.qml")"
assert_eq "no timer in the service" "0" "$(grep -c 'Timer {' "$PLUGIN/Service.qml" || true)"

# --- pure logic under the real Qt JS engine ---------------------------------------
sandbox show-desktop-js
H="$SANDBOX/js"
mkdir -p "$H"
cat >"$H/Units.qml" <<EOF
import QtQuick
import "file://$PLUGIN/ShowDesktop.js" as S

QtObject {
    property int failures: 0

    function eq(name, expected, actual) {
        const e = JSON.stringify(expected), a = JSON.stringify(actual);
        if (e === a)
            console.warn("UNIT-PASS " + name);
        else {
            failures++;
            console.warn("UNIT-FAIL " + name + " expected " + e + " got " + a);
        }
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
        // settings
        eq("config defaults", { corner: "bottom-left", dwell: 150, size: 4, indicator: true }, S.config({}));
        eq("config: no settings at all", S.config({}), S.config(null));
        eq("config: another corner, clamped numbers", { corner: "top-right", dwell: 1000, size: 32, indicator: false },
           S.config({ corner: "top-right", dwell: 5000, size: 99, indicator: false }));
        eq("config: off is a corner setting", "off", S.config({ corner: "off" }).corner);
        eq("config: an unknown corner falls back", "bottom-left", S.config({ corner: "middle" }).corner);
        eq("config: junk numbers fall back", [150, 4], [S.config({ dwell: "x" }).dwell, S.config({ size: true }).size]);
        eq("config: low clamps", [0, 1], [S.config({ dwell: -5 }).dwell, S.config({ size: 0 }).size]);

        // the corner's sides
        eq("bottom left", { left: true, right: false, top: false, bottom: true }, S.anchors("bottom-left"));
        eq("top right", { left: false, right: true, top: true, bottom: false }, S.anchors("top-right"));
        eq("off anchors nothing", { left: false, right: false, top: false, bottom: false }, S.anchors("off"));

        // the desktop's workspace
        eq("one per monitor", "haseen-desktop-DP-1", S.desktopName("DP-1"));
        eq("odd characters are made safe", "haseen-desktop-HDMI-A-1_x", S.desktopName("HDMI-A-1 x"));
        eq("is the desktop", true, S.isDesktop("haseen-desktop-DP-1", "DP-1"));
        eq("another monitor's desktop is not this one's", false, S.isDesktop("haseen-desktop-DP-2", "DP-1"));
        eq("a numbered workspace is not the desktop", false, S.isDesktop("1", "DP-1"));

        // the quiet rules, in order
        eq("nothing in the way", "", S.suppressed({ locked: false, context: "", fullscreen: false, buttons: 0 }));
        eq("locked first", "locked", S.suppressed({ locked: true, context: "game", fullscreen: true, buttons: 1 }));
        eq("then a game", "game", S.suppressed({ context: "game", fullscreen: true }));
        eq("then fullscreen", "fullscreen", S.suppressed({ fullscreen: true, buttons: 1 }));
        eq("then a held button", "dragging", S.suppressed({ buttons: 1 }));

        // what a push does
        eq("windows on screen: hide them", { action: "hide", from: { id: 3, name: "3" } },
           S.decide({ monitor: "DP-1", active: { id: 3, name: "3" }, windows: 2, saved: null }));
        eq("an empty workspace: nothing to hide", { action: "none", reason: "already empty" },
           S.decide({ monitor: "DP-1", active: { id: 3, name: "3" }, windows: 0 }));
        eq("on the desktop: bring them back", { action: "show", to: { id: 3, name: "3" } },
           S.decide({ monitor: "DP-1", active: { id: -99, name: "haseen-desktop-DP-1" }, windows: 0, saved: { id: 3, name: "3" } }));
        eq("on the desktop with a window opened there: still back", "show",
           S.decide({ monitor: "DP-1", active: { id: -99, name: "haseen-desktop-DP-1" }, windows: 1, saved: { id: 3, name: "3" } }).action);
        eq("on the desktop with nothing saved (a shell restart)", { action: "none", reason: "nothing to bring back" },
           S.decide({ monitor: "DP-1", active: { name: "haseen-desktop-DP-1" }, windows: 0, saved: null }));
        eq("a named workspace hides and comes back by name", { action: "hide", from: { id: -5, name: "mail" } },
           S.decide({ monitor: "DP-1", active: { id: -5, name: "mail" }, windows: 1 }));
        eq("no monitor, nothing", "none", S.decide({ active: { id: 1, name: "1" }, windows: 1 }).action);

        // the commands
        eq("a numbered workspace by number (Lua)", "hl.dsp.focus({ workspace = \"3\" })", S.focusCommand({ id: 3, name: "3" }, true));
        eq("a numbered workspace by number (hyprlang)", "workspace 3", S.focusCommand({ id: 3, name: "3" }, false));
        eq("the desktop by name", "hl.dsp.focus({ workspace = \"name:haseen-desktop-DP-1\" })",
           S.focusCommand({ name: S.desktopName("DP-1") }, true));
        eq("a name that would break the Lua string is refused", "", S.focusCommand({ name: "a\"b" }, true));
        eq("no workspace, no command", "", S.focusCommand({}, true));
        eq("addresses: with or without 0x", ["0xabc", "0xabc", ""], [S.address("0xABC"), S.address("abc"), S.address("0xzz")]);
        eq("move a window back (Lua)", "hl.dsp.window.move({ workspace = \"3\", follow = false, window = \"address:0xabc\" })",
           S.moveCommand("abc", { id: 3 }, true));
        eq("move a window back (hyprlang)", "movetoworkspacesilent 3,address:0xabc", S.moveCommand("0xabc", { id: 3 }, false));
        eq("no address, no move", "", S.moveCommand("", { id: 3 }, true));
    }
}
EOF
if [[ -x $QML ]]; then
    set +e
    units="$(QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 NO_AT_BRIDGE=1 timeout 60 "$QML" "$H/Units.qml" 2>&1)"
    rc=$?
    set -e
    assert_status "qml unit runner exits 0" 0 "$rc"
    while read -r line; do
        assert_eq "js: ${line#*UNIT-FAIL }" "" "fail"
    done < <(grep 'UNIT-FAIL' <<<"$units" || true)
    assert_eq "js unit count" "36" "$(grep -c 'UNIT-PASS' <<<"$units")"
else
    engine_skip "qml runner missing: $QML"
fi

# --- the real engine: the service and the mark, no compositor ---------------------
have_engine() { [[ -x $QS_BIN ]] && command -v dbus-run-session >/dev/null; }

harness() {
    mkdir -p "$1"
    local module
    for module in Haseen Compat Ui Commons; do ln -s "$HASEEN_PATH/shell/$module" "$1/$module"; done
    ln -s "$HASEEN_PATH/shell/plugins" "$1/plugins"
}

engine() {
    local dir=$1 run group
    run="$(mktemp -d "${TMPDIR:-/tmp}/showdesk.XXXXXX")"
    chmod 700 "$run"
    setsid env XDG_RUNTIME_DIR="$run" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software \
        QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout -k 5 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$dir" \
        >"$SANDBOX/engine.out" 2>&1 &
    group=$!
    STATUS=0
    wait "$group" || STATUS=$?
    kill -- -"$group" 2>/dev/null || true
    OUTPUT="$(cat "$SANDBOX/engine.out")"
    rm -rf "$run"
}
result() { sed -n "s/^.*RESULT $1 //p" <<<"$OUTPUT" | head -n1; }

if ! have_engine; then
    engine_skip "quickshell engine missing: the service was not exercised"
    return 0
fi

sandbox show-desktop-service
svc="$SANDBOX/shell"
harness "$svc"
cat >"$svc/shell.qml" <<'QML'
import QtQuick
import Quickshell
import qs.Haseen
import "plugins/haseen.show-desktop" as SDp

ShellRoot {
    SDp.Service {
        id: svc
        pluginId: "haseen.show-desktop"
        settings: ({ corner: "top-left", dwell: 50 })
    }
    SDp.Widget {
        id: mark
        pluginId: "haseen.show-desktop"
        screen: Quickshell.screens[0] || null
    }
    Timer {
        interval: 1200
        running: true
        onTriggered: {
            const s = Quickshell.screens[0];
            console.warn("RESULT cfg " + JSON.stringify(svc.cfg));
            console.warn("RESULT quiet " + JSON.stringify([svc.quietReason(s, 0), svc.quietReason(s, 1)]));
            console.warn("RESULT toggle " + svc.toggle(s));
            console.warn("RESULT refused " + svc.refused);
            console.warn("RESULT hidden " + JSON.stringify([svc.hiddenOn(null), svc.hiddenCount(null)]));
            console.warn("RESULT mark " + JSON.stringify([mark.visible, mark.implicitWidth]));
            Qt.quit();
        }
    }
}
QML
engine "$svc"
assert_status "the service runs in the real engine" 0 "$STATUS"
assert_eq "its settings are checked" '{"corner":"top-left","dwell":50,"size":4,"indicator":true}' "$(result cfg)"
assert_eq "the corner may fire; a held button keeps it quiet" '["","dragging"]' "$(result quiet)"
assert_eq "no compositor, no monitor: a push does nothing" "none" "$(result toggle)"
assert_eq "and says why" "no monitor" "$(result refused)"
assert_eq "nothing is hidden" '[false,0]' "$(result hidden)"
assert_eq "the mark is not shown and takes no room" '[false,0]' "$(result mark)"
assert_not_contains "the service has no QML error" "$OUTPUT" "plugins/haseen.show-desktop/Service.qml:"
assert_not_contains "the mark has no QML error" "$OUTPUT" "plugins/haseen.show-desktop/Widget.qml:"
mkdir -p "$XDG_STATE_HOME/haseen/flags"
echo game >"$XDG_STATE_HOME/haseen/flags/context"
engine "$svc"
assert_eq "the game context keeps the corner quiet" '["game","game"]' "$(result quiet)"
