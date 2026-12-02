# shellcheck shell=bash
# haseen:covers share/haseen/shell/Haseen/ClockSync.qml share/haseen/shell/Haseen/qmldir
# haseen:covers share/haseen/shell/plugins/haseen.clock/** share/haseen/shell/plugins/haseen.calendar/Panel.qml
# haseen:covers share/haseen/shell/plugins/*/manifest.json tools/smoke-session.conf
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# `haseen shell ipc clock resync` (plan 216, after Omarchy #20255): a
# SystemClock counts down on the monotonic clock, which stands still through a
# suspend, so the bar clock showed the time from before a sleep until its next
# minute. ClockSync's IPC target makes the clock widget and the calendar
# re-read the time at once. Both are built in Quickshell and called through
# `qs ipc call`, as haseen-lock-before-sleep and `haseen time` call it; each
# SystemClock's dateChanged is counted, which fires on every re-read.

QS_BIN=${QS_BIN:-/usr/bin/qs}
PLUGINS="$HASEEN_PATH/shell/plugins"

if [[ ! -x $QS_BIN ]]; then
    echo "  skip: Quickshell not installed; the clock resync not exercised" >&2
else
    sandbox clock-resync
    XDG_RUNTIME_DIR="$(mktemp -d "${TMPDIR:-/tmp}/haseen-clock.XXXXXX")"
    export XDG_RUNTIME_DIR
    chmod 700 "$XDG_RUNTIME_DIR"
    unset DISPLAY WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE DBUS_SESSION_BUS_ADDRESS
    launcher="" probe_pid=""
    cleanup_clock() {
        [[ -z $probe_pid ]] || kill "$probe_pid" 2>/dev/null || true
        [[ -z $launcher ]] || { kill "$launcher" 2>/dev/null || true; wait "$launcher" 2>/dev/null || true; }
        rm -rf "$XDG_RUNTIME_DIR"
    }
    trap cleanup_clock EXIT
    h="$SANDBOX/shell"
    mkdir -p "$h"
    for module in Haseen Compat Ui Commons; do
        ln -s "$HASEEN_PATH/shell/$module" "$h/$module"
    done
    ln -s "$HASEEN_PATH/shell/plugins" "$h/plugins"
    cat >"$h/shell.qml" <<QML
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen

ShellRoot {
    id: probe

    property var clockWidget: null
    property var calendar: null
    property int clockReads: 0
    property int calendarReads: 0
    property string errors: ""

    // The SystemClock among an item's children, its re-reads counted.
    function watch(item, count): bool {
        for (let i = 0; i < item.data.length; i++) {
            const o = item.data[i];
            if (o && o.precision !== undefined && o.date !== undefined) {
                o.dateChanged.connect(() => probe[count]++);
                return true;
            }
        }
        return false;
    }

    function build(url, props): var {
        const c = Qt.createComponent(url);
        const o = c.createObject(probe, props);
        if (!o)
            errors += c.errorString();
        return o;
    }

    Component.onCompleted: {
        clockWidget = build("file://$PLUGINS/haseen.clock/Widget.qml", { pluginId: "haseen.clock" });
        calendar = build("file://$PLUGINS/haseen.calendar/Panel.qml", { pluginId: "haseen.calendar" });
        if (clockWidget && !watch(clockWidget, "clockReads"))
            errors += "no SystemClock in the clock widget;";
        if (calendar && !watch(calendar, "calendarReads"))
            errors += "no SystemClock in the calendar;";
        Qt.callLater(() => pidFile.setText(String(Quickshell.processId)));
    }

    IpcHandler {
        target: "probe"

        function state(): string {
            return JSON.stringify({ errors: probe.errors, clock: probe.clockReads, calendar: probe.calendarReads });
        }
        function quit(): void { Qt.quit(); }
    }

    FileView { id: pidFile; path: Quickshell.env("CLOCK_PID_FILE"); blockWrites: true; printErrors: false }
}
QML
    env QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software CLOCK_PID_FILE="$SANDBOX/pid" \
        dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$h" >"$SANDBOX/qs.log" 2>&1 &
    launcher=$!
    for ((i = 0; i < 200; i++)); do
        [[ -s $SANDBOX/pid ]] && break
        sleep 0.05
    done
    if [[ -s $SANDBOX/pid ]]; then
        probe_pid="$(cat "$SANDBOX/pid")"
        call() { capture "$QS_BIN" ipc --pid "$probe_pid" call "$@"; }

        call probe state
        before="$OUTPUT"
        assert_eq "the clock widget and the calendar are built" '""' "$(jq -c .errors <<<"$before")"
        call clock resync
        assert_status "the shell answers clock resync" 0 "$STATUS"
        call probe state
        assert_eq "the bar clock re-reads the time at once" "$(($(jq .clock <<<"$before") + 1))" "$(jq .clock <<<"$OUTPUT")"
        assert_eq "and so does the calendar's today" "$(($(jq .calendar <<<"$before") + 1))" "$(jq .calendar <<<"$OUTPUT")"
        call clock resync
        call probe state
        assert_eq "every time it is asked" "$(($(jq .clock <<<"$before") + 2))" "$(jq .clock <<<"$OUTPUT")"
        assert_eq "no script errors from either" "" "$(grep -E 'TypeError|ReferenceError|is not defined|Unable to assign' "$SANDBOX/qs.log" || true)"

        call probe quit
        wait "$launcher" || true
        launcher="" probe_pid=""
    else
        _fail "the clock harness did not start" "$(cat "$SANDBOX/qs.log")"
    fi
fi
