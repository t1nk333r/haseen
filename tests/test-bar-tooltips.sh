# shellcheck shell=bash
# haseen:covers share/haseen/shell/Haseen/Widgets/{BarTooltip,BarTooltipWarmth}.qml
# haseen:covers share/haseen/shell/Haseen/Widgets/qmldir
# haseen:covers share/haseen/shell/plugins/haseen.{idle,pager}/Widget.qml
# haseen:covers share/haseen/i18n/{ar,en}/shell.json tools/smoke-session.conf
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Hover text on the bar's indicator icons (plan 207, after Omarchy 4.6's
# b02dd992d, pull request 19205). Since plan 220 the first one waits 400 ms
# and the next, moments after, shows at once (Omarchy's warm window). haseen.indicators already had its tooltips;
# the default bar shows Stay Awake and Do Not Disturb through haseen.idle and
# haseen.pager instead, which had none. Each now opens a BarTooltip while the
# pointer is on it and only then. Qt's offscreen platform has a pointer resting
# near the window's corner: a widget moved under it is hovered, moved away it
# is not (real hover events, as in tests/test-indicators.sh).

PLUGINS="$HASEEN_PATH/shell/plugins"
QS_BIN=${QS_BIN:-/usr/bin/qs}

# The strings are the catalog's, so the Arabic interface has them too.
AR="$HASEEN_PATH/i18n/ar/shell.json"
assert_eq "Stay Awake's hover text is translated" true "$(jq 'has("Allow idle lock & screensaver")' "$AR")"
assert_eq "and the pager's" true "$(jq 'has("Do Not Disturb on") and has("Notifications snoozed") and has("%1 notifications held back")' "$AR")"

if [[ ! -x $QS_BIN ]]; then
    echo "  skip: quickshell not installed; the widgets are not loaded" >&2
    return 0 2>/dev/null || exit 0
fi

sandbox bar-tooltips
shell="$SANDBOX/shell"
flags="$XDG_STATE_HOME/haseen/flags"
mkdir -p "$shell" "$SANDBOX/run" "$flags"
chmod 700 "$SANDBOX/run"
for module in Haseen Compat Ui Commons plugins; do
    ln -sfn "$HASEEN_PATH/shell/$module" "$shell/$module"
done
: >"$flags/idle-off"
: >"$flags/dnd"
cat >"$shell/shell.qml" <<QML
import QtQuick
import Quickshell
import qs.Haseen
ShellRoot {
    id: probe
    property int tick: 0
    property int stage: 0
    property int since: 0
    property var out: ({})
    property var idle: null
    property var pager: null
    function make(id, props) {
        const c = Qt.createComponent("file://$PLUGINS/" + id + "/Widget.qml");
        if (c.status !== Component.Ready) {
            out.error = c.errorString();
            finish();
            return null;
        }
        return c.createObject(holder, Object.assign({ pluginId: id, settings: {}, height: 28 }, props));
    }
    // The widget's BarTooltip, among its children.
    function tip(w) {
        for (const c of w.data)
            if (c.target !== undefined && c.shown !== undefined && c.text !== undefined)
                return c;
        return null;
    }
    function arrive(w) {
        const p = pointer.point.scenePosition;
        w.x = p.x - 2;
        w.y = p.y - 2;
    }
    function finish() {
        console.log("RESULT " + JSON.stringify(out));
        Qt.quit();
    }
    function next() {
        stage += 1;
        since = tick;
    }
    function waited(n) {
        return tick - since >= n;
    }
    function step() {
        switch (stage) {
        case 0:
            if (!Flags.idleOff || !Flags.dnd || !waited(5))
                return;
            out.idleText = tip(idle).text;
            out.idleAway = tip(idle).active;
            out.pagerText = tip(pager).text;
            out.pagerAway = tip(pager).active;
            arrive(idle);
            next();
            return;
        case 1:
            // Omarchy's 400 ms before the first tooltip shows (plan 220).
            if (waited(2) && out.idleEarly === undefined)
                out.idleEarly = tip(idle).item !== null;
            if (!waited(6))
                return;
            out.idleHovered = tip(idle).shown;
            out.idleWindow = tip(idle).item !== null;
            idle.x = 300;
            idle.y = 150;
            arrive(pager);
            next();
            return;
        case 2:
            if (!waited(3))
                return;
            out.idleLeft = tip(idle).active;
            out.pagerWindow = tip(pager).item !== null;
            pager.x = 200;
            pager.y = 150;
            Quickshell.execDetached(["rm", "-f", "--", Flags.path("dnd")]);
            next();
            return;
        case 3:
            if (Flags.dnd || !waited(3))
                return;
            out.pagerQuietText = tip(pager).text;
            arrive(pager);
            next();
            return;
        case 4:
            if (!waited(3))
                return;
            out.pagerQuietWindow = tip(pager).item !== null;
            finish();
        }
    }
    FloatingWindow {
        visible: true
        implicitWidth: 400
        implicitHeight: 200
        Item {
            id: holder
            anchors.fill: parent
            HoverHandler {
                id: pointer
            }
        }
    }
    Component.onCompleted: {
        idle = make("haseen.idle", { x: 100, y: 100 });
        pager = make("haseen.pager", { x: 200, y: 100 });
    }
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            probe.tick += 1;
            if (probe.tick > 150) {
                probe.out.error = "stuck at stage " + probe.stage;
                probe.finish();
            } else if (probe.out.error === undefined) {
                probe.step();
            }
        }
    }
}
QML
capture env XDG_RUNTIME_DIR="$SANDBOX/run" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
    timeout 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$shell"
result="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | tail -n 1)"
[[ -n $result ]] || result="$(jq -cn --arg o "$OUTPUT" '{error: ("no result: " + $o)}')"
w() { jq -r "$1" <<<"$result"; }
assert_eq "the widgets load" "" "$(w '.error // empty')"
assert_eq "Stay Awake says what its click does, in Omarchy's words" "Allow idle lock & screensaver" "$(w .idleText)"
assert_eq "no tooltip until the pointer is on it" false "$(w .idleAway)"
assert_eq "the pointer on it shows the tooltip" true "$(w .idleHovered)"
assert_eq "in a window of its own" true "$(w .idleWindow)"
assert_eq "which goes when the pointer leaves" false "$(w .idleLeft)"
assert_eq "the bell under Do Not Disturb names it" "Do Not Disturb on" "$(w .pagerText)"
assert_eq "no bell tooltip until hovered" false "$(w .pagerAway)"
# The bell was hovered 300 ms before its window was checked, under 400 ms:
# moments after the Stay Awake tooltip hid, it showed at once.
assert_eq "hovered, it shows" true "$(w .pagerWindow)"
assert_eq "not before Omarchy's 400 ms delay" false "$(w .idleEarly)"
assert_eq "with nothing held back the bell has nothing to say" "" "$(w .pagerQuietText)"
assert_eq "and opens no window" false "$(w .pagerQuietWindow)"
assert_not_contains "the widgets log no QML warning" "$OUTPUT" "Widgets/BarTooltip.qml"
assert_not_contains "nor do the idle and pager widgets" "$OUTPUT" "Widget.qml:"
rm -f "${flags:?}"/*
