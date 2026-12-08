import QtQuick
import Quickshell
import qs.Haseen
import "Cliphist.js" as Cliphist

// Launcher provider: `>text` in the launcher searches clipboard history;
// Enter pastes the entry into the window under the launcher, as the
// clipboard card does since plan 223 (History.paste; owner, 2026-12-08,
// plan 240), and leaves it copied. Created when the launcher opens and destroyed
// with it; `cliphist list` runs on the first `>` query of an open, not on
// every open, as haseen.emojisearch reads its list (plan 232). A row with no
// action says what is happening while it loads, when cliphist is missing and
// when nothing matches.
Scope {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property string prefix: ">"
    property bool wanted: false

    function note(title: string): var {
        return [
            {
                title: title,
                subtitle: I18n.tr("Clipboard"),
                icon: "edit-paste",
                glyph: "\uf0ea"
            }
        ];
    }

    function query(text: string): var {
        // Later, not here: the launcher's results binding is what calls this.
        if (!wanted)
            Qt.callLater(() => {
                if (root.wanted)
                    return;
                root.wanted = true;
                history.refresh();
            });
        if (!history.loaded)
            return note(I18n.tr("Loading clipboard history…"));
        if (!history.available)
            return note(I18n.tr("cliphist is not installed."));
        if (history.entries.length === 0)
            return note(I18n.tr("Nothing copied yet."));
        const rows = Cliphist.filter(history.entries, text).slice(0, 50);
        if (rows.length === 0)
            return note(I18n.tr("No matching entry"));
        return rows.map(e => ({
                    title: e.preview.replace(/\s+/g, " ").trim(),
                    subtitle: e.image ? I18n.tr("Image  ·  Enter pastes") : I18n.tr("Clipboard  ·  Enter pastes"),
                    icon: e.image ? "image-x-generic" : "edit-paste",
                    glyph: e.image ? "\uf03e" : "\uf0ea",
                    exec: () => history.paste(e)
                }));
    }

    History {
        id: history

        autoRefresh: false
    }
}
