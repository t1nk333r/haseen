import QtQuick
import Quickshell
import Quickshell.Hyprland
import "Indicators.js" as Logic

// The game context's watcher (plans 062 and 298), on by default: it runs
// while settings.gameClasses lists a pattern (Steam games and gamescope
// unless the user changed them; `haseen context auto-game off` empties it).
// When a window whose class matches opens, it enters the game context; when
// the last one closes, it leaves. Both go through `haseen context … --auto`,
// which never replaces a context picked by hand, leaves only a game it
// entered itself, and stays off after a game left by hand until another game
// starts. Hyprland's socket2 events (openwindow, closewindow) drive it;
// nothing is polled.
Scope {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property var patterns: Logic.gamePatterns(settings.gameClasses)
    readonly property bool watching: patterns.length > 0
    // address → class of the game windows open now.
    property var games: ({})
    // Events wait until the first scan has placed the windows already open.
    property bool _scanned: false

    function run(command: var): void {
        if (command)
            Quickshell.execDetached(["haseen", "context"].concat(command));
    }

    // The windows open now, once at start (a game may already run, or one
    // this watcher entered may have closed while the shell was down).
    function scan(): void {
        if (!watching) {
            games = {};
            _scanned = false;
            return;
        }
        const list = Hyprland.toplevels ? Hyprland.toplevels.values : [];
        const windows = [];
        for (const w of list) {
            const ipc = w.lastIpcObject || {};
            let appClass = String(ipc["class"] || "");
            if (appClass === "" && w.wayland)
                appClass = String(w.wayland.appId || "");
            windows.push({
                address: String(ipc.address || w.address || ""),
                "class": appClass
            });
        }
        const r = Logic.scanGames(patterns, windows);
        games = r.games;
        _scanned = true;
        run(r.command);
    }

    onWatchingChanged: refresh.restart()
    onPatternsChanged: refresh.restart()
    Component.onCompleted: {
        if (watching)
            refresh.restart();
    }

    Connections {
        target: Hyprland
        enabled: root.watching

        function onRawEvent(event: var): void {
            if (!root._scanned || (event.name !== "openwindow" && event.name !== "closewindow"))
                return;
            const r = Logic.gameEvent(root.patterns, root.games, event.name, event.data);
            root.games = r.games;
            root.run(r.command);
        }
    }

    // Refresh the windows once, then scan when the IPC answer has landed (as
    // haseen.pager does).
    // haseen:ui-timeout
    Timer {
        id: refresh

        interval: 100
        repeat: false
        onTriggered: {
            if (!root.watching) {
                root.scan();
                return;
            }
            Hyprland.refreshToplevels();
            settle.restart();
        }
    }

    // haseen:ui-timeout
    Timer {
        id: settle

        interval: 250
        repeat: false
        onTriggered: root.scan()
    }
}
