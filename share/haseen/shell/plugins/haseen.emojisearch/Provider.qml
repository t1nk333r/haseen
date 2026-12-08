import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen
import "Emoji.js" as Emoji
import "../haseen.emoji/EmojiSearch.js" as EmojiSearch

// Launcher provider (plan 081): `:text` searches emoji with haseen.emoji's
// list (whether or not that panel is enabled); Enter copies the emoji with
// wl-copy, as the row's subtitle says. The emoji picker types its emoji
// (plan 223, which superseded plan 018's copy-only rule); whether this row
// should type too is the owner's to decide (plan 232). The
// 100 KiB list is read on the first `:` query of a launcher open, not on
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

    function copy(emoji: string): void {
        Quickshell.execDetached(Emoji.copyArgv(emoji));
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
                    subtitle: I18n.tr("Emoji  ·  Enter copies"),
                    glyph: item.e,
                    exec: () => root.copy(item.e)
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
