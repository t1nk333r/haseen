import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen
import qs.Haseen.Widgets
import "EmojiSearch.js" as EmojiSearch
import "../haseen.menu" as Menu

// haseen.emoji on Omarchy's emoji card (shell/plugins/emojis/Emojis.qml,
// plan 223): centered over the desktop, 400 x 500, a borderless query line
// over a grid of 44 px cells, no dim behind it (owner, 2026-10-25, plan
// 123). Type to filter; Left and Right move one emoji and wrap at the ends,
// Up and Down a row, PageUp and PageDown a page; Enter (or a click) types
// the emoji into the window that had the keyboard, as Omarchy's
// omarchy-menu-emoji-insert does, and leaves it copied either way; where it
// cannot type, a notice says how to paste it. Escape clears the query, then
// closes. Only a pointer that moved takes the cursor, so cells passing under
// a still one do not (plan 232). Emoji data and
// search are adapted from Omarchy shell/plugins/emojis (MIT, Copyright (c)
// David Heinemeier Hansson). Opened with
// `haseen shell ipc panel toggle haseen.emoji`. The panel is lazy, so the
// 100 KiB list is read only while it is open.
Item {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    property var emojis: []
    // The list could not be read or held no emoji: say so instead of
    // "Loading…" for good (plan 232).
    property bool failed: false
    property string dataPath: Qt.resolvedUrl("emojis.json").toString().replace("file://", "")
    property string query: ""
    property string lastCopied: ""
    // Every match: the grid builds its tiles lazily, and a cap left the last
    // 870 (late symbols, the flags) reachable only by a search (plan 197).
    readonly property var results: EmojiSearch.filterEmojis(emojis, query, emojis.length)

    readonly property bool overlay: settings.placement === "overlay"
    readonly property int gapsOut: Theme.gapsOut
    readonly property int areaWidth: overlay && width > 0 ? width : (screen ? screen.width : 0)
    readonly property int areaHeight: overlay && height > 0 ? height : (screen ? screen.height : 0)
    // Omarchy's card and cells (Emojis.qml:39-44).
    readonly property int cardWidth: areaWidth > 0 ? Math.min(MenuMetrics.space(400), areaWidth - gapsOut * 2) : MenuMetrics.space(400)
    readonly property int cardHeight: areaHeight > 0 ? Math.min(MenuMetrics.space(500), areaHeight - gapsOut * 2) : MenuMetrics.space(500)
    readonly property int cell: Math.max(MenuMetrics.space(44), Theme.font.display + Theme.spacing.md)
    readonly property int columns: Math.max(1, Math.floor(grid.width / cell))
    readonly property string emptyText: failed ? I18n.tr("The emoji list could not be read") : emojis.length === 0 ? I18n.tr("Loading…") : I18n.tr("No matches for \"%1\"", query.trim())

    // The emoji goes on the clipboard; then, once the panel has gone and the
    // window under it has the keyboard again (0.15 s), the keys that paste it
    // there, as Omarchy's omarchy-menu-emoji-insert does (owner, 2026-12-07,
    // plan 223): Ctrl+Shift+V in a window tagged "terminal", Shift+Insert in
    // any other. Where it cannot (no wtype, wtype fails, an XWayland window,
    // a failed hyprctl read) no key is pressed, the emoji stays copied and
    // one low-urgency notice says how to paste it. The tail after the copy is
    // haseen.clipboard's Cliphist.pasteTail, word for word, which says why:
    // $2 the notification command, $3 and $4 the notice. Detached, so it
    // outlives the panel.
    readonly property string notifyBin: Paths.haseenPath.replace(/\/share\/haseen\/?$/, "") + "/bin/haseen-notification-send"
    readonly property string insertScript: "printf '%s' \"$1\" | wl-copy --type text/plain || exit; " +
        "n=$2 s=$3 b=$4; " +
        "note() { \"$n\" -u low -t 3000 \"$s\" \"$b\" >/dev/null 2>&1 || :; }; " +
        "command -v wtype >/dev/null 2>&1 || { note; exit 0; }; sleep 0.15; " +
        "w=$(timeout 1 hyprctl -j activewindow 2>/dev/null) || { note; exit 0; }; " +
        "k=$(printf '%s' \"$w\" | jq -r 'if .xwayland == true then \"x\" elif (.address // \"\") == \"\" then \"n\" elif ((.tags // []) | map(rtrimstr(\"*\")) | index(\"terminal\")) != null then \"t\" else \"g\" end' 2>/dev/null) || k=; " +
        "case $k in t) wtype -M ctrl -M shift -k v -m shift -m ctrl || note ;; g) wtype -M shift -k Insert -m shift || note ;; *) note ;; esac"

    function accept(index: int): void {
        const item = results[index];
        if (!item)
            return;
        lastCopied = item.e;
        Quickshell.execDetached(["sh", "-c", insertScript, "sh", item.e, notifyBin, I18n.tr("Copied: %1", item.e), I18n.tr("Paste it with Ctrl+V, or Ctrl+Shift+V in a terminal.")]);
        close();
    }

    function close(): void {
        const win = QsWindow.window;
        if (win && typeof win.closeRequested === "function")
            win.closeRequested();
    }

    // One emoji, wrapping at the ends (Emojis.qml:78-87).
    function move(delta: int): void {
        gate.reset();
        if (results.length === 0)
            return;
        grid.currentIndex = (grid.currentIndex + delta + results.length) % results.length;
    }

    // A row or a page, held at the ends (Emojis.qml:89-118).
    function moveRows(rows: int): void {
        gate.reset();
        if (results.length === 0)
            return;
        grid.currentIndex = Math.max(0, Math.min(results.length - 1, grid.currentIndex + rows * columns));
    }

    // A cell's pointer: only a pointer that moved selects (haseen.menu's
    // PointerGate).
    function hover(index: int, item: Item, x: real, y: real): void {
        if (gate.moved(item, Qt.point(x, y)))
            grid.currentIndex = index;
    }

    function handleKey(event: var): void {
        const k = event.key;
        // Left and Right move on screen: in a mirrored (right-to-left) panel
        // the grid runs from the right, so Left is the next emoji.
        const forward = grid.LayoutMirroring.enabled ? -1 : 1;
        event.accepted = true;
        if (k === Qt.Key_Escape) {
            if (query !== "")
                input.text = "";
            else
                close();
        } else if (k === Qt.Key_U && event.modifiers === Qt.ControlModifier) {
            input.text = "";
        } else if (k === Qt.Key_Left) {
            move(-forward);
        } else if (k === Qt.Key_Right) {
            move(forward);
        } else if (k === Qt.Key_Tab) {
            move(1);
        } else if (k === Qt.Key_Backtab) {
            move(-1);
        } else if (k === Qt.Key_Up) {
            moveRows(-1);
        } else if (k === Qt.Key_Down) {
            moveRows(1);
        } else if (k === Qt.Key_PageUp) {
            moveRows(-Math.max(1, Math.floor(grid.height / cell)));
        } else if (k === Qt.Key_PageDown) {
            moveRows(Math.max(1, Math.floor(grid.height / cell)));
        } else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
            accept(grid.currentIndex);
        } else {
            event.accepted = false;
        }
    }

    onResultsChanged: {
        grid.currentIndex = 0;
        gate.reset();
    }
    onQueryChanged: if (input.text !== query)
        input.text = query

    implicitWidth: overlay ? MenuMetrics.space(400) : card.width
    implicitHeight: overlay ? MenuMetrics.space(500) : card.height

    Component.onCompleted: input.forceActiveFocus()

    FileView {
        path: root.dataPath
        printErrors: false
        onLoaded: {
            root.emojis = EmojiSearch.parseEmojis(text());
            root.failed = root.emojis.length === 0;
        }
        onLoadFailed: root.failed = true
    }

    Menu.PointerGate {
        id: gate

        referenceItem: root
    }

    // Test hook (settings.debugIpc): drive the open panel without injecting
    // keys: `qs ipc call haseen.emoji setQuery heart`, `accept`, `state`.
    IpcHandler {
        target: "haseen.emoji"
        enabled: root.settings.debugIpc === true

        function setQuery(text: string): void {
            input.text = text;
        }

        function right(): void {
            root.move(1);
        }

        function accept(): void {
            root.accept(grid.currentIndex);
        }

        function state(): string {
            return JSON.stringify({
                query: root.query,
                loaded: root.emojis.length,
                count: root.results.length,
                failed: root.failed,
                current: grid.currentIndex,
                first: root.results.slice(0, 5).map(r => r.e),
                lastCopied: root.lastCopied
            });
        }
    }

    // No dim behind the card (owner, 2026-10-25, plan 123): a click outside
    // it closes the panel.
    MouseArea {
        anchors.fill: parent
        enabled: root.overlay
        onClicked: root.close()
    }

    MenuCard {
        id: card

        anchors.centerIn: root.overlay ? parent : undefined
        // In a panel card the host's padding and border are outside it.
        width: root.overlay ? root.cardWidth : Math.max(1, root.cardWidth - (Theme.spacing.popupPadding + MenuMetrics.borderWidth) * 2)
        height: root.overlay ? root.cardHeight : Math.max(1, root.cardHeight - (Theme.spacing.popupPadding + MenuMetrics.borderWidth) * 2)
        padding: root.overlay ? MenuMetrics.contentMargin : 0
        color: root.overlay ? Theme.menu.background : "transparent"
        borderSpec: root.overlay ? Theme.menu.borderSpec : ({ color: "transparent", width: 0 })

        MouseArea {
            anchors.fill: parent
        }

        Item {
            id: keyCatcher

            anchors.fill: parent
            Keys.onPressed: event => root.handleKey(event)
        }

        Column {
            anchors.fill: parent
            anchors.topMargin: card.contentTop
            anchors.rightMargin: card.contentRight
            anchors.bottomMargin: card.contentBottom
            anchors.leftMargin: card.contentLeft
            spacing: MenuMetrics.contentSpacing

            // A borderless heading-size query line, "Search emoji…" at 0.58
            // until you type (Emojis.qml:236-254).
            Item {
                width: parent.width
                height: MenuMetrics.headerHeight

                FilterInput {
                    id: input

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    keyHandler: keyCatcher
                    color: Theme.menu.text
                    font.family: Theme.font.menuFamily
                    font.pixelSize: MenuMetrics.headingSize
                    onTextChanged: root.query = text
                }

                Text {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    visible: input.text === "" && input.preeditText === ""
                    text: I18n.tr("Search emoji") + "…"
                    color: Theme.menu.text
                    opacity: 0.58
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    font.family: Theme.font.menuFamily
                    font.pixelSize: MenuMetrics.headingSize
                }
            }

            Item {
                width: parent.width
                height: Math.max(0, card.contentHeight - MenuMetrics.headerHeight - MenuMetrics.contentSpacing)

                GridView {
                    id: grid

                    anchors.fill: parent
                    visible: root.results.length > 0
                    clip: true
                    cellWidth: root.cell
                    cellHeight: root.cell
                    model: root.results
                    boundsBehavior: Flickable.StopAtBounds
                    highlightMoveDuration: 0
                    currentIndex: 0

                    // One highlight, the menu's selected fill under the
                    // cursor; the pointer moves the cursor (Emojis.qml:292-312).
                    delegate: Rectangle {
                        id: tile

                        required property var modelData
                        required property int index

                        width: root.cell
                        height: root.cell
                        radius: Theme.radius
                        color: GridView.isCurrentItem ? Theme.menu.selectedBackground : "transparent"

                        // fonts-ignore: emoji; a monospace primary family splits ZWJ sequences
                        Text {
                            anchors.centerIn: parent
                            text: tile.modelData.e
                            textFormat: Text.PlainText
                            font.pixelSize: Theme.font.display
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPositionChanged: mouse => root.hover(tile.index, tile, mouse.x, mouse.y)
                            onClicked: root.accept(tile.index)
                        }
                    }
                }

                MenuEmptyState {
                    anchors.centerIn: parent
                    width: parent.width
                    visible: root.results.length === 0
                    text: root.emptyText
                }
            }
        }
    }
}
