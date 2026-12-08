import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen

// `haseen keybinds --json` for the sheet, read on each open (plan 232: a
// failed read keeps the rows read before and keeps the CLI's reason, never
// a blank sheet). Its own file so tests/test-keybinds.sh runs it without
// the sheet's layer-shell window.
Scope {
    id: root

    property string cli
    property var binds: []
    property bool reading: false
    property string error: ""

    function read(): void {
        error = "";
        reading = true;
        proc.running = true;
    }

    Process {
        id: proc

        command: [root.cli, "keybinds", "--json"]
        stdout: StdioCollector {
            id: out
        }
        stderr: StdioCollector {
            id: err
        }
        onExited: code => {
            let parsed = null;
            if (code === 0) {
                try {
                    parsed = JSON.parse(out.text);
                } catch (e) {
                    parsed = null;
                }
            }
            if (Array.isArray(parsed))
                root.binds = parsed;
            else
                root.error = err.text.trim() || I18n.tr("Could not read the key bindings");
            root.reading = false;
        }
        // A CLI that cannot start never exits: without this the sheet would
        // say "Reading key bindings…" for good (Haseen/ClockSettings.qml
        // handles its writer the same way).
        onRunningChanged: {
            if (running)
                return;
            Qt.callLater(() => {
                if (!root.reading || proc.running)
                    return;
                root.error = I18n.tr("Could not read the key bindings");
                root.reading = false;
            });
        }
    }
}
