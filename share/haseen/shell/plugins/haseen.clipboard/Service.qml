import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen

// haseen.clipboard service: records clipboard history with cliphist, one
// `wl-paste --type <t> --watch` watcher for text and one for images (the
// setup cliphist's README recommends). Event-driven: wl-paste blocks on the
// Wayland data device and runs watch.sh per change, which runs
// `cliphist store`. With the `persist` setting on (off by default), when the
// app a copy came from closes and the clipboard goes empty, watch.sh offers
// that copy again (plan 216, after Omarchy #20762).
//
// Sensitive copies: wl-paste >= 2.2 sets CLIPBOARD_STATE=sensitive when the
// source offers x-kde-passwordManagerHint (password managers, or
// `wl-copy --sensitive`), and `cliphist store` skips those. Nothing here
// filters MIME types itself, so that handling stays cliphist's.
Scope {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    // Run by each watcher per clipboard change (plan 216).
    readonly property string watchScript: decodeURIComponent(Qt.resolvedUrl("watch.sh").toString().replace("file://", ""))
    // Applies when the service starts, like maxItems.
    readonly property bool persist: settings.persist === true
    readonly property int maxItems: typeof settings.maxItems === "number" && settings.maxItems >= 1 ? Math.round(settings.maxItems) : 750
    // False once a watcher found wl-paste or cliphist missing.
    property bool available: true

    component Watcher: Process {
        id: watcher

        required property string type

        // exit 127: a tool is missing; checked first so wl-paste never spawns
        // a missing cliphist once per copy. setpriv --pdeathsig (util-linux)
        // ends the watcher with the shell: Quickshell stops it on reload, but
        // a killed or crashed shell would otherwise leave it recording.
        command: ["sh", "-c", "command -v wl-paste >/dev/null && command -v cliphist >/dev/null || exit 127; command -v setpriv >/dev/null && set -- \"$@\" setpriv --pdeathsig TERM; t=$1 n=$2 w=$3 p=$4; shift 4; exec \"$@\" wl-paste --type \"$t\" --watch bash \"$w\" \"$n\" \"$p\"", "sh", type, String(root.maxItems), root.watchScript, root.persist ? "1" : "0"]
        running: true
        onExited: code => {
            if (code === 127) {
                root.available = false;
                Plugins.warnOnce("clipboard:missing", "haseen.clipboard: wl-paste or cliphist not installed, history is not recorded");
            } else {
                Plugins.warnOnce("clipboard:exit:" + watcher.type, "haseen.clipboard: " + watcher.type + " watcher exited (" + code + ")");
            }
        }
    }

    Watcher {
        type: "text"
    }

    Watcher {
        type: "image"
    }
}
