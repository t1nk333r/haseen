import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen

// Text colour for the transparent bar (plan 015). Port of Omarchy's
// refreshTransparentForeground (shell/plugins/bar/Bar.qml, MIT, Copyright (c)
// David Heinemeier Hansson): haseen-bar-text-color samples the wallpaper
// under the bar and answers whichever of the theme foreground and background
// reads better on it. The answer goes to Theme.barForeground, which every bar
// widget uses for its normal text. With bar.mist on, the script may answer
// "mist" instead (Omarchy 4.6, plan 211): `mist` turns true, the text stays
// the theme's, and shell.qml shows BarMist.qml behind the bar.
//
// Omarchy samples ~/.local/state/omarchy/current/background, the symlink its
// background switcher points at the wallpaper; haseen's is
// $HASEEN_USER_STATE/current/background, kept the same way by
// `haseen theme bg`. Nothing polls: a run follows a change of transparency,
// mist, bar position or size, theme colours, screen size, or the wallpaper
// the link resolves to. Like Omarchy, one sample serves every screen.
Scope {
    id: root

    // The screen whose size the sample assumes.
    property var screen: null
    readonly property bool requested: Config.barTransparent
    // True once a colour for the current request has landed. The bar turns
    // transparent only then, so its text never flashes unreadable.
    property bool active: false
    // True while the last answer was "mist" (only asked for with bar.mist).
    property bool mist: false

    readonly property string script: Paths.haseenPath + "/../../bin/haseen-bar-text-color"
    readonly property string _inputs: [requested, Config.barMist, Config.barPosition, Config.barThickness, hex(Theme.foreground), hex(Theme.background), screen ? screen.width : 0, screen ? screen.height : 0].join(" ")
    property bool _again: false
    property bool _answered: false
    // What current/background resolved to at the last look; null before one.
    property var _wallpaper: null

    function hex(c: color): string {
        const h = v => ("0" + Math.round(v * 255).toString(16)).slice(-2);
        return "#" + h(c.r) + h(c.g) + h(c.b);
    }

    function schedule(): void {
        if (!requested) {
            active = false;
            mist = false;
            _wallpaper = null;
            Theme.barForeground = Qt.binding(() => Theme.foreground);
            return;
        }
        Qt.callLater(run);
    }

    function run(): void {
        if (!requested)
            return;
        if (proc.running) {
            _again = true;
            return;
        }
        const args = [script, Config.barPosition, String(Config.barThickness), hex(Theme.foreground), hex(Theme.background)];
        if (screen)
            args.push("--screen", screen.width + "x" + screen.height);
        if (Config.barMist)
            args.push("--mist");
        proc.command = args;
        _answered = false;
        proc.running = true;
    }

    on_InputsChanged: schedule()
    Component.onCompleted: {
        schedule();
        lookAgain();
    }

    function lookAgain(): void {
        if (!requested)
            return;
        if (link.running)
            link.again = true;
        else
            link.running = true;
    }

    Process {
        id: proc

        stdout: SplitParser {
            onRead: line => {
                const value = String(line || "").trim();
                const useMist = value === "mist" && Config.barMist;
                if ((!useMist && !/^#[0-9A-Fa-f]{6}$/.test(value)) || !root.requested)
                    return;
                root._answered = true;
                root.mist = useMist;
                Theme.barForeground = useMist ? Theme.foreground : value;
                root.active = true;
            }
        }
        onExited: {
            // A missing or failing helper still lets the bar go transparent,
            // with the theme's own foreground (the script's fallback answer).
            if (!root._answered && root.requested) {
                root.mist = false;
                Theme.barForeground = Theme.foreground;
                root.active = true;
            }
            if (root._again) {
                root._again = false;
                root.run();
            }
        }
        // A helper that cannot start at all emits no `exited`: same fallback.
        onRunningChanged: {
            if (!running)
                Qt.callLater(() => {
                    if (!proc.running && !root._answered && root.requested && !root.active) {
                        Theme.barForeground = Theme.foreground;
                        root.active = true;
                    }
                });
        }
    }

    // Resolves current/background. A sample runs only when the answer
    // differs from the last one, so other writes the watch below reports
    // never reach ImageMagick (Omarchy bc220e702, #8307).
    Process {
        id: link

        property bool again: false

        command: ["readlink", "-f", Paths.userState + "/current/background"]
        stdout: StdioCollector {
            onStreamFinished: {
                const resolved = text.trim();
                const before = root._wallpaper;
                root._wallpaper = resolved;
                // The first look is the baseline: the start already sampled.
                if (before !== null && before !== resolved)
                    root.schedule();
            }
        }
        onExited: {
            if (again) {
                again = false;
                root.lookAgain();
            }
        }
    }

    onRequestedChanged: lookAgain()

    // A directory watch sees the symlink swaps; watching the image itself
    // would make FileView read the whole wallpaper into memory. Quickshell
    // also reports every entry made, renamed or changed in the directory
    // above (a write in $HASEEN_USER_STATE, measured for plan 211), so it
    // only asks the link where it points now.
    FileView {
        path: root.requested ? Paths.userState + "/current" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: root.lookAgain()
    }
}
