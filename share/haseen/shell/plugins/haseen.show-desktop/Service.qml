import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Haseen
import "ShowDesktop.js" as SD

// haseen.show-desktop (plan 304): push the pointer into a screen corner and
// that monitor shows the desktop; push again and the windows come back.
//
// Showing the desktop moves the monitor to an empty workspace of its own
// (ShowDesktop.js desktopName) and remembers the one it left. No window is
// moved, so on the way back every window is where it was, at its size, in
// its group: the tiling layout never inserts them again. A window opened
// while the desktop showed goes back with them (restore()).
//
// At rest only the corners exist, one small transparent square per screen
// (CornerWindow.qml), and nothing polls: the counts are bindings over
// Quickshell's Hyprland objects. The bar's mark (Widget.qml) shows while a
// monitor's windows are hidden and brings them back on a click.
Scope {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property var cfg: SD.config(settings)
    readonly property bool locked: {
        const entry = Plugins.roles.lock;
        return !!(entry && entry.instance && entry.instance.locked === true);
    }
    // Bound here, not only read in quietReason(), so the flag file is
    // watched from the start (Flags loads on first use).
    readonly property string context: Flags.context

    // Monitor name -> the workspace it left for the desktop ({ id, name }).
    property var saved: ({})
    // Why the last push did nothing, for `show-desktop status`.
    property string refused: ""

    function monitorOf(s: var): var {
        return s ? Hyprland.monitorFor(s) : null;
    }

    function focusedScreen(): var {
        const mon = Hyprland.focusedMonitor;
        if (!mon)
            return null;
        for (const s of Quickshell.screens)
            if (s.name === mon.name)
                return s;
        return null;
    }

    function windowsOn(ws: var): var {
        if (!ws)
            return [];
        return Hyprland.toplevels.values.filter(t => t.workspace === ws);
    }

    // Why the corner of screen `s` must stay quiet now, or "".
    function quietReason(s: var, buttons: int): string {
        const m = monitorOf(s);
        return SD.suppressed({
            locked: root.locked,
            context: root.context,
            fullscreen: !!(m && m.activeWorkspace && m.activeWorkspace.hasFullscreen),
            buttons: buttons
        });
    }

    // True while monitor `m` shows the desktop with windows to bring back.
    function hiddenOn(m: var): bool {
        return !!(m && m.activeWorkspace && SD.isDesktop(m.activeWorkspace.name, m.name) && root.saved[m.name]);
    }

    // How many windows wait on the workspace monitor `m` left; read in a
    // binding, it follows windows opening and closing there.
    function hiddenCount(m: var): int {
        if (!hiddenOn(m))
            return 0;
        const to = root.saved[m.name];
        return Hyprland.toplevels.values.filter(t => t.workspace && (to.id > 0 ? t.workspace.id === to.id : t.workspace.name === to.name)).length;
    }

    function dispatch(cmd: string): void {
        if (cmd !== "")
            Hyprland.dispatch(cmd);
    }

    // Show the desktop on screen `s`, or bring its windows back.
    function toggle(s: var): string {
        const m = monitorOf(s);
        const ws = m ? m.activeWorkspace : null;
        const step = SD.decide({
            monitor: m ? m.name : "",
            active: ws ? {
                id: ws.id,
                name: ws.name
            } : {},
            windows: windowsOn(ws).length,
            saved: m ? (root.saved[m.name] || null) : null
        });
        if (step.action === "hide") {
            const next = Object.assign({}, root.saved);
            next[m.name] = step.from;
            root.saved = next;
            root.refused = "";
            dispatch(SD.focusCommand({
                name: SD.desktopName(m.name)
            }, Hyprland.usingLua));
        } else if (step.action === "show") {
            restore(s);
        } else {
            root.refused = step.reason;
        }
        return step.action;
    }

    function restore(s: var): void {
        const m = monitorOf(s);
        if (!hiddenOn(m))
            return;
        const to = root.saved[m.name];
        // Windows opened on the desktop go back with the rest.
        for (const t of windowsOn(m.activeWorkspace))
            dispatch(SD.moveCommand((t.lastIpcObject || {}).address || t.address, to, Hyprland.usingLua));
        dispatch(SD.focusCommand(to, Hyprland.usingLua));
        const next = Object.assign({}, root.saved);
        delete next[m.name];
        root.saved = next;
        root.refused = "";
    }

    function cornerPush(s: var, buttons: int): void {
        const why = quietReason(s, buttons);
        if (why === "")
            toggle(s);
        else
            root.refused = why;
    }

    // One corner per screen, loaded by URL so this file compiles where no
    // PanelWindow backend exists (the offscreen engine of the tests).
    Variants {
        model: Quickshell.screens

        Scope {
            id: perScreen

            required property var modelData

            LazyLoader {
                active: root.cfg.corner !== "off"
                source: Qt.resolvedUrl("CornerWindow.qml")
                onItemChanged: if (item) {
                    item.cornerScreen = perScreen.modelData;
                    item.service = root;
                }
            }
        }
    }

    // Architecture 5.5: for a user's own bind and for tests. No key is bound.
    IpcHandler {
        target: "show-desktop"

        function toggle(): string {
            const s = root.focusedScreen();
            return s ? root.toggle(s) : "none";
        }

        function status(): string {
            const s = root.focusedScreen();
            const m = root.monitorOf(s);
            return JSON.stringify({
                corner: root.cfg.corner,
                hidden: root.hiddenOn(m),
                count: root.hiddenCount(m),
                quiet: root.quietReason(s, 0),
                refused: root.refused
            });
        }
    }
}
