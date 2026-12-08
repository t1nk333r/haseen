import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen
import "Cliphist.js" as Cliphist

// cliphist access shared by the panel and the launcher provider: list on
// demand, copy an entry back (`cliphist decode | wl-copy`), paste one, delete
// one, clear them all. Lives only as long as its owner (an open panel or
// launcher).
Scope {
    id: root

    // Cliphist.parse rows, newest first.
    property var entries: []
    property bool loaded: false
    // False when `cliphist list` could not run (not installed).
    property bool available: true
    // Lists on creation (the panel). The launcher's provider turns it off
    // and lists on its first `>` query.
    property bool autoRefresh: true
    // The paste's fallback notice goes through haseen's notification
    // command, as the battery warnings do.
    readonly property string notifyBin: Paths.haseenPath.replace(/\/share\/haseen\/?$/, "") + "/bin/haseen-notification-send"

    function refresh(): void {
        lister.running = false;
        lister.running = true;
    }

    // The line goes in on stdin: cliphist decode/delete take a list line.
    function copy(entry: var): void {
        if (entry)
            Quickshell.execDetached(["sh", "-c", "printf '%s\\n' \"$1\" | cliphist decode | wl-copy", "sh", entry.line]);
    }

    // Copies it, then presses the keys that paste in the window that has the
    // keyboard once the panel has gone (Ctrl+Shift+V in a terminal,
    // Shift+Insert elsewhere), as Omarchy's omarchy-clipboard-paste-text
    // does (Cliphist.pasteScript); where it cannot, the entry stays copied
    // and one low-urgency notice says how to paste it. Detached, so it
    // outlives the panel that closes on the same key.
    function paste(entry: var): void {
        if (entry)
            Quickshell.execDetached(["sh", "-c", Cliphist.pasteScript(), "sh", entry.line, notifyBin, I18n.tr("Copied"), I18n.tr("Paste it with Ctrl+V, or Ctrl+Shift+V in a terminal.")]);
    }

    // `cliphist wipe`: every entry, after the panel's confirm.
    function clear(): void {
        entries = [];
        Quickshell.execDetached(["sh", "-c", "exec cliphist wipe"]);
    }

    function remove(entry: var): void {
        if (!entry)
            return;
        entries = entries.filter(e => e.id !== entry.id);
        const cmd = ["sh", "-c", "printf '%s\\n' \"$1\" | cliphist delete", "sh", entry.line];
        // A second delete while one runs goes detached; the local list is
        // already filtered, only the trailing refresh is skipped.
        if (deleter.running) {
            Quickshell.execDetached(cmd);
            return;
        }
        deleter.command = cmd;
        deleter.running = true;
    }

    Component.onCompleted: if (autoRefresh)
        refresh()

    Process {
        id: lister

        // Through sh so a missing cliphist is exit 127, not a start failure.
        command: ["sh", "-c", "exec cliphist list"]
        stdout: StdioCollector {
            id: listing
        }
        onExited: code => {
            root.available = code === 0;
            root.entries = code === 0 ? Cliphist.parse(listing.text) : [];
            root.loaded = true;
        }
    }

    Process {
        id: deleter

        onExited: root.refresh()
    }
}
