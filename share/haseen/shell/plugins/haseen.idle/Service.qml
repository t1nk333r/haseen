import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Wayland
import qs.Haseen
import "IdleLogic.js" as Logic

// haseen.idle: up to four ext-idle-notify monitors, so the compositor does
// the counting and the shell holds no timer.
//   screensaverAfter: start the `screensaver` role (haseen.screensaver)
//                     and a screensaver cycle; input dismisses it again.
//   lockAfter:        call the `lock` role (haseen.lock or any provider).
//   dpmsAfter:        turn the displays off, back on at the next input.
//   suspendAfter:     `haseen system suspend`, the menu's System > Suspend
//                     (0 = never, the default; plan 082).
// With respectInhibitors, an idle inhibitor (mpv, a browser playing video)
// keeps the monitors from firing; the suspend monitor honours inhibitors
// even when respectInhibitors is false. The `idle-off` flag (`haseen toggle
// idle`, Stay Awake, the game and present contexts) removes every monitor;
// `screensaver-off` removes only the screensaver one. settings.onBattery
// ({ screensaverAfter, lockAfter, dpmsAfter, suspendAfter }) replaces those
// values while UPower reports onBattery, an event-driven D-Bus property:
// plugging in or out recreates only the monitors whose timeout changed.
// The decisions live in IdleLogic.js (unit-tested).
//
// settings.dbusInhibit (off by default; plan 214, after Omarchy 5cf57afc6)
// runs inhibit.py, which owns org.freedesktop.ScreenSaver: browsers, Steam
// and players inhibit idle there, not through the Wayland protocol, so
// without an owner their requests fail and the screensaver comes up over a
// playing video. Its inhibits act as an idle inhibitor would
// (IdleLogic.timeouts). The helper queues behind another owner of the name
// and yields to one that asks for it; it ends with the shell (its stdin
// closes), and is restarted 5 s after an unexpected exit.
//
// The screensaver cycle (plan 140) runs from the screensaver monitor going
// idle until input. Hyprland 0.56 restarts every inhibitor-aware count when
// a window maps, takes focus or goes fullscreen, and the screensaver's
// terminal does all three: the monitors report "active" with nobody there.
// During the cycle those reports do nothing, the lock and dpms monitors
// count the rest of their time on input only, from the timeouts in force
// when it started, and a 1 s input-only presence monitor ends the cycle
// (IdleLogic.monitors, actions, cycleEnd).
//
// Each monitor is its own object, created with its final timeout and
// destroyed when that changes, never reconfigured in place. Quickshell
// 0.3.1's IdleMonitor deletes and recreates its notification on every
// parameter change; the allocator hands the new one the same address, the
// isIdle binding sees an unchanged pointer, and the monitor never reports
// idle again (observed in plan 019's smoke).
Scope {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property bool respectInhibitors: settings.respectInhibitors !== false
    readonly property bool haveScreensaver: Plugins.roles.screensaver !== undefined
    // A screensaver cycle is running (IdleLogic.monitors).
    property bool _cycle: false
    // The timeouts when the cycle started: the lock and dpms keys of a cycle
    // come from these, so a settings change or a plug event during it does
    // not restart their counts.
    property var _cycleTimeouts: null
    readonly property bool dbusInhibit: settings.dbusInhibit === true
    // What inhibit.py reports: the outstanding org.freedesktop.ScreenSaver
    // inhibits ([{ app, reason }]) and whether it owns the name.
    property var appInhibitors: []
    property bool busOwned: false
    // The helper exited for good (no session bus, no PyGObject).
    property bool _helperGaveUp: false
    readonly property bool inhibited: dbusInhibit && appInhibitors.length > 0
    readonly property string helperPath: decodeURIComponent(Qt.resolvedUrl("inhibit.py").toString().replace(/^file:\/\//, ""))
    readonly property var timeouts: Logic.timeouts(settings, {
        idleOff: Flags.idleOff,
        screensaverOff: Flags.screensaverOff,
        onBattery: UPower.onBattery,
        inhibited: root.inhibited
    }, haveScreensaver)
    // DPMS bookkeeping: true only from the moment the dpms monitor turned the
    // displays off until it turned them back on. Input after idle sends
    // dpms.on only when this is set, so displays someone else turned off
    // are left alone; a monitor removed while idle (Stay Awake, idle-off)
    // turns them on through its destruction hook. One replaced by a new
    // timeout (a plug event, a settings change) leaves them off: nobody
    // came back, and Hyprland wakes the displays on input itself.
    property bool _dpmsOff: false
    readonly property string binDir: Paths.haseenPath.replace(/\/share\/haseen\/?$/, "") + "/bin"
    // Suspends requested this session, for the debug hook.
    property int _suspends: 0
    // name -> isIdle of the live monitors, for the debug hook.
    property var _idle: ({})
    // Omarchy's flag (Compat/Runtime.qml legacyIdle): the idle path started
    // the screensaver and the lock has not come yet. Not the screensaver
    // monitor's own state: Hyprland sets that back to active as soon as the
    // screensaver's window maps (plan 140).
    readonly property bool screensaverStartedThisCycle: _cycle && _idle.lock !== true
    readonly property var monitorKeys: Logic.monitors(timeouts, respectInhibitors, _cycle ? _cycleTimeouts : null)

    // Without a screensaver monitor (idle-off, screensaver-off, the role
    // gone) there is no cycle; its monitors' removal undoes their idle state.
    // Nobody came back: the displays stay as they are.
    onTimeoutsChanged: {
        if (_cycle && timeouts.screensaver === 0)
            _endCycle(false);
    }

    // Turning the setting off and on again retries a helper that gave up
    // (python-gobject installed since, say), without a shell reload.
    onDbusInhibitChanged: {
        if (!dbusInhibit)
            _helperGaveUp = false;
        _helperRun();
    }
    Component.onCompleted: _helperRun()

    function _helperRun(): void {
        if (dbusInhibit && !_helperGaveUp) {
            inhibitHelper.running = true;
        } else {
            inhibitHelper.running = false;
            appInhibitors = [];
            busOwned = false;
        }
    }

    // One line of inhibit.py: { owned, inhibitors: [{ app, reason }] }.
    function _applyInhibitors(line: string): void {
        let state;
        try {
            state = JSON.parse(line);
        } catch (e) {
            return;
        }
        if (!state || !Array.isArray(state.inhibitors))
            return;
        busOwned = state.owned === true;
        appInhibitors = state.inhibitors.map(i => ({
                    app: String(i.app),
                    reason: String(i.reason)
                }));
    }

    function _helperExited(code: int): void {
        appInhibitors = [];
        busOwned = false;
        // 78: no session bus; 69: no PyGObject. Neither gets better by itself.
        if (code === 78 || code === 69) {
            _helperGaveUp = true;
            Plugins.warnOnce(pluginId + ":inhibit", "haseen.idle: the org.freedesktop.ScreenSaver helper cannot run (" + (code === 69 ? "install python-gobject" : "no session bus") + "); D-Bus idle inhibits are not honoured");
        } else if (dbusInhibit) {
            helperRestart.restart();
        }
    }

    function _dpms(on: bool): void {
        // Hyprland 0.56 in Lua mode takes Lua dispatcher expressions.
        const action = on ? "enable" : "disable";
        Hyprland.dispatch(Hyprland.usingLua ? "hl.dsp.dpms({ action = \"" + action + "\" })" : "dpms " + (on ? "on" : "off"));
    }

    function _run(monitor: string, isIdle: bool, removed: bool): void {
        const idle = Object.assign({}, _idle);
        idle[monitor] = isIdle;
        _idle = idle;
        for (const action of Logic.actions(monitor, isIdle, {
                dpmsOff: _dpmsOff,
                idleOff: Flags.idleOff,
                cycle: _cycle,
                removed: removed
            }))
            _do(action);
    }

    // A monitor destroyed while idle and replaced by a new key: the new one
    // starts active.
    function _forget(monitor: string): void {
        const idle = Object.assign({}, _idle);
        idle[monitor] = false;
        _idle = idle;
    }

    // input: the presence monitor saw someone come back.
    function _endCycle(input: bool): void {
        if (!_cycle)
            return;
        _cycle = false;
        _cycleTimeouts = null;
        for (const action of Logic.cycleEnd({
                dpmsOff: _dpmsOff,
                input: input
            }))
            _do(action);
    }

    function _do(action: string): void {
        switch (action) {
        case "cycle.start":
            if (!_cycle) {
                _cycleTimeouts = Object.assign({}, timeouts);
                _cycle = true;
            }
            break;
        case "cycle.end":
            // Ending the cycle destroys the presence monitor whose
            // signal is being handled: end it after the handler returns.
            Qt.callLater(root._endCycle, true);
            break;
        case "screensaver.start":
            Plugins.callRole("screensaver", "start", []);
            break;
        case "screensaver.dismiss":
            Plugins.callRole("screensaver", "dismiss", []);
            break;
        case "lock":
            if (!Plugins.callRole("lock", "lock", []))
                Plugins.warnOnce(pluginId + ":nolock", "haseen.idle: no plugin provides 'lock'; idle lock skipped");
            break;
        case "dpms.off":
            _dpmsOff = true;
            _dpms(false);
            break;
        case "dpms.on":
            _dpmsOff = false;
            _dpms(true);
            break;
        case "suspend":
            // The menu's System > Suspend, by absolute path like the
            // battery plugin's critical action.
            _suspends++;
            Quickshell.execDetached([binDir + "/haseen-system", "suspend"]);
            break;
        }
    }

    // Keys like "lock:300:1" (Logic.monitors); ScriptModel diffs strings by
    // value, so an unchanged monitor keeps its countdown.
    Instantiator {
        model: ScriptModel {
            values: root.monitorKeys
        }

        delegate: IdleMonitor {
            required property string modelData
            readonly property var spec: Logic.parseMonitor(modelData)

            timeout: spec.timeout
            respectInhibitors: spec.respectInhibitors
            onIsIdleChanged: root._run(spec.name, isIdle, false)
            // Removed while idle (Stay Awake turned on during the
            // screensaver): undo what its idle state did. Replaced by the
            // same monitor with a new timeout: keep it (Logic.replaced).
            Component.onDestruction: {
                if (!isIdle)
                    return;
                if (Logic.replaced(modelData, root.monitorKeys))
                    root._forget(spec.name);
                else
                    root._run(spec.name, false, true);
            }
        }
    }

    Process {
        id: inhibitHelper

        // The system python: a user's venv or version manager on PATH may
        // lack PyGObject.
        command: ["/usr/bin/python3", root.helperPath]
        // The helper exits when this pipe closes, so it cannot outlive the shell.
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => root._applyInhibitors(line)
        }
        onExited: code => root._helperExited(code)
    }

    // A crashed helper comes back after 5 s, not in a tight loop.
    // haseen:ui-timeout
    Timer {
        id: helperRestart

        interval: 5000
        repeat: false
        onTriggered: root._helperRun()
    }

    // Test hook (settings.debugIpc): read the monitors over IPC
    // (`qs ipc call haseen.idle state`) instead of waiting blind.
    IpcHandler {
        target: "haseen.idle"
        enabled: root.settings.debugIpc === true

        function state(): string {
            return JSON.stringify({
                timeouts: root.timeouts,
                haveScreensaver: root.haveScreensaver,
                monitors: root.monitorKeys,
                cycle: root._cycle,
                cycleTimeouts: root._cycleTimeouts,
                idle: root._idle,
                dpmsOff: root._dpmsOff,
                onBattery: UPower.onBattery,
                suspends: root._suspends,
                dbusInhibit: root.dbusInhibit,
                busOwned: root.busOwned,
                appInhibitors: root.appInhibitors
            });
        }
    }
}
