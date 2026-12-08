import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen
import "Emoji.js" as Emoji
import "../haseen.emoji/EmojiSearch.js" as EmojiSearch

// Launcher provider (plan 081): `:text` searches emoji with haseen.emoji's
// list (whether or not that panel is enabled); Enter types the emoji into
// the window under the launcher, as the emoji picker does since plan 223
// (owner, 2026-12-08, plan 240), and leaves it copied; where it cannot type,
// one notice says how to paste it. The 100 KiB list is read on the first `:` query of a launcher open, not on
// every open, and freed with the launcher. The emoji itself fills the
// row's icon column.
Scope {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property string prefix: ":"
    property var emojis: []
    property bool wanted: false
    // The list could not be read or held no emoji: say so instead of loading
    // forever.
    property bool failed: false
    // haseen.emoji's directory: a user copy when one overrides it.
    readonly property string dataDir: {
        const rec = Plugins.registry["haseen.emoji"];
        return rec && rec.dir ? rec.dir : Paths.builtinPlugins + "/haseen.emoji";
    }

    // The paste's fallback notice goes through haseen's notification
    // command, as the emoji picker's does.
    readonly property string notifyBin: Paths.haseenPath.replace(/\/share\/haseen\/?$/, "") + "/bin/haseen-notification-send"

    // Detached, so it outlives the launcher that closes on the same Enter.
    function insert(emoji: string): void {
        Quickshell.execDetached(["sh", "-c", Emoji.insertScript(), "sh", emoji, notifyBin, I18n.tr("Copied: %1", emoji), I18n.tr("Paste it with Ctrl+V, or Ctrl+Shift+V in a terminal.")]);
    }

    function query(text: string): var {
        if (!wanted)
            Qt.callLater(() => root.wanted = true);
        if (emojis.length === 0 && failed)
            return [
                {
                    title: I18n.tr("The emoji list could not be read"),
                    subtitle: root.dataDir + "/emojis.json",
                    icon: "dialog-warning",
                    glyph: "\uf071"
                }
            ];
        if (emojis.length === 0)
            return [
                {
                    title: I18n.tr("Loading emoji…"),
                    subtitle: "",
                    icon: "face-smile",
                    glyph: "\uf118"
                }
            ];
        const rows = Emoji.rank(emojis, text, 50).map(item => ({
                    title: item.k,
                    subtitle: I18n.tr("Emoji  ·  Enter types"),
                    glyph: item.e,
                    exec: () => root.insert(item.e)
                }));
        if (rows.length === 0)
            return [
                {
                    title: I18n.tr("No matching emoji"),
                    subtitle: I18n.tr("Emoji: type a word like heart, smile, cat"),
                    icon: "face-smile",
                    glyph: "\uf118"
                }
            ];
        return rows;
    }

    FileView {
        path: root.wanted ? root.dataDir + "/emojis.json" : ""
        onLoaded: {
            root.emojis = EmojiSearch.parseEmojis(text());
            root.failed = root.emojis.length === 0;
        }
        onLoadFailed: root.failed = true
    }
}
