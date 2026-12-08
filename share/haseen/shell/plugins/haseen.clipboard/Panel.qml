import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen
import qs.Haseen.Widgets
import "Cliphist.js" as Cliphist
import "../haseen.menu" as Menu

// Clipboard history (cliphist), newest first, on Omarchy's clipboard card
// (shell/plugins/clipboard/Clipboard.qml, plan 223): centred over the
// desktop, 875 x 600, the list on the left and the selected entry in full on
// the right behind a hairline. No dim behind it (owner, 2026-10-25, plan
// 123). Type to search; Up/Down (Tab) move, Home and End jump; Enter pastes
// the entry into the window that had the keyboard (where it cannot, the
// entry is copied and a notice says how to paste it); Shift+Enter only
// copies; Delete removes the
// entry, Shift+Delete clears the whole history after a confirm; Escape
// clears the query, then closes. A click pastes; only a pointer that moved
// takes the selection, so rows passing under a still one do not. Image entries show a
// thumbnail decoded on demand into $XDG_RUNTIME_DIR/haseen-clipboard/, a
// private (0700) cache removed when the panel closes; without
// XDG_RUNTIME_DIR no image is decoded (Cliphist.imageCommand). ALT + V opens
// it (share/haseen/default/hypr/binds.lua), as does
// `haseen shell ipc panel toggle haseen.clipboard`.
//
// Ctrl+P toggles the preview pane (on by default, owner, 2026-10-08, plan
// 042): `cliphist list` collapses whitespace and truncates a text preview to
// 100 characters, so the list alone cannot tell two long entries apart. The
// toggle is persisted to shell.json as
// `plugins."haseen.clipboard".settings.preview`; with it off the list takes
// the whole card. PageUp/PageDown scroll the pane. The pane lives in a
// Loader bound to that setting, so a preview that is off decodes nothing;
// Preview.qml documents the size bounds.
Item {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property var service: {
        const entry = Plugins.roles.clipboard;
        return entry && entry.id === root.pluginId ? entry.instance : null;
    }
    readonly property bool recording: service !== null && service.available
    readonly property string thumbDir: Cliphist.cacheDir(Quickshell.env("XDG_RUNTIME_DIR"))
    property string query: ""
    readonly property var results: Cliphist.filter(history.entries, query)
    // Shift+Delete asks first; Enter clears, anything else keeps.
    property bool confirmingClear: false
    // The row the keys, the pointer or a Delete left the cursor on: a new
    // list (a delete, cliphist's refresh after it) puts it back there, or on
    // the new last row, as Omarchy's removeDisplayIndex does (plan 232). A
    // query change starts at the top.
    property int keptIndex: 0

    // The whole screen to draw on (placement "overlay"); otherwise the card's
    // rows inside the panel host's card.
    readonly property bool overlay: settings.placement === "overlay"
    readonly property int gapsOut: Theme.gapsOut
    readonly property int areaWidth: overlay && width > 0 ? width : (screen ? screen.width : 0)
    readonly property int areaHeight: overlay && height > 0 ? height : (screen ? screen.height : 0)
    // Omarchy's card and rows (Clipboard.qml:38-40).
    readonly property int designWidth: typeof settings.width === "number" && settings.width >= 280 ? settings.width : 875
    readonly property int designHeight: typeof settings.height === "number" && settings.height >= 200 ? settings.height : 600
    readonly property int cardWidth: areaWidth > 0 ? Math.min(MenuMetrics.space(designWidth), areaWidth - gapsOut * 2) : MenuMetrics.space(designWidth)
    readonly property int cardHeight: areaHeight > 0 ? Math.min(MenuMetrics.space(designHeight), areaHeight - gapsOut * 2) : MenuMetrics.space(designHeight)
    readonly property int rowHeight: Math.max(MenuMetrics.space(50), Theme.font.body + Theme.font.caption + Theme.spacing.rowPaddingX * 2)

    // Preview pane, on by default (owner, 2026-10-08): the list alone shows
    // only cliphist's truncated one-line previews.
    readonly property bool previewOn: settings.preview !== false
    readonly property int maxBytes: Cliphist.limit(settings.previewMaxBytes, 8388608)
    readonly property int maxPixels: Cliphist.limit(settings.previewMaxPixels, 12000000)
    readonly property string settingsCli: Paths.haseenPath + "/../../bin/haseen-plugin-settings"

    function close(): void {
        const win = QsWindow.window;
        if (win && typeof win.closeRequested === "function")
            win.closeRequested();
    }

    function paste(index: int): void {
        const entry = results[index];
        if (!entry)
            return;
        history.paste(entry);
        close();
    }

    function copy(index: int): void {
        const entry = results[index];
        if (!entry)
            return;
        history.copy(entry);
        close();
    }

    function remove(index: int): void {
        const entry = results[index];
        if (!entry)
            return;
        gate.reset();
        keptIndex = index;
        history.remove(entry);
    }

    function clearAll(): void {
        confirmingClear = false;
        history.clear();
    }

    function select(index: int): void {
        list.currentIndex = index;
        keptIndex = index;
    }

    function shift(delta: int): void {
        gate.reset();
        if (results.length > 0)
            select((list.currentIndex + delta + results.length) % results.length);
    }

    function jump(index: int): void {
        gate.reset();
        if (results.length > 0)
            select(Math.max(0, Math.min(index, results.length - 1)));
    }

    // A row's pointer: only a pointer that moved selects (Omarchy's
    // Clipboard.qml selectFromPointer, haseen.menu's PointerGate).
    function hover(index: int, item: Item, x: real, y: real): void {
        if (gate.moved(item, Qt.point(x, y)) && index !== list.currentIndex)
            select(index);
    }

    // The runtime layer repaints the panel on the key itself; `haseen plugin
    // settings` then writes the same value to ~/.config/haseen/shell.json.
    // Detached, so closing the panel on the same key cannot lose the write.
    function setPreview(on: bool): void {
        if (on === root.previewOn)
            return;
        Config.setRuntime(["plugins", root.pluginId, "settings", "preview"], on);
        Quickshell.execDetached(["sh", "-c", "printf '%s' \"$2\" | \"$1\" \"$3\" --yes >/dev/null", "sh", root.settingsCli, JSON.stringify({
                    settings: {
                        preview: on
                    }
                }), root.pluginId]);
    }

    function togglePreview(): void {
        setPreview(!root.previewOn);
    }

    function scrollPreview(direction: int): void {
        if (previewPane.item)
            previewPane.item.scroll(direction);
    }

    // Omarchy's keys (Clipboard.qml:360-400), with haseen's Ctrl+P and the
    // pane's PageUp/PageDown. The FilterInput hands every key here first.
    function handleKey(event: var): void {
        const k = event.key;
        const shiftHeld = (event.modifiers & Qt.ShiftModifier) !== 0;
        event.accepted = true;
        if (confirmingClear) {
            if (k === Qt.Key_Return || k === Qt.Key_Enter)
                clearAll();
            else
                confirmingClear = false;
        } else if (k === Qt.Key_Escape) {
            if (query !== "")
                input.text = "";
            else
                close();
        } else if (k === Qt.Key_P && (event.modifiers & Qt.ControlModifier)) {
            togglePreview();
        } else if (k === Qt.Key_U && event.modifiers === Qt.ControlModifier) {
            input.text = "";
        } else if (k === Qt.Key_Delete) {
            if (shiftHeld)
                confirmingClear = history.entries.length > 0;
            else
                remove(list.currentIndex);
        } else if (k === Qt.Key_Up || k === Qt.Key_Backtab) {
            shift(-1);
        } else if (k === Qt.Key_Down || k === Qt.Key_Tab) {
            shift(1);
        } else if (k === Qt.Key_Home) {
            jump(0);
        } else if (k === Qt.Key_End) {
            jump(results.length - 1);
        } else if (k === Qt.Key_PageDown) {
            scrollPreview(1);
        } else if (k === Qt.Key_PageUp) {
            scrollPreview(-1);
        } else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
            if (shiftHeld)
                copy(list.currentIndex);
            else
                paste(list.currentIndex);
        } else {
            event.accepted = false;
        }
    }

    onQueryChanged: {
        if (input.text !== query)
            input.text = query;
        gate.reset();
    }

    implicitWidth: overlay ? MenuMetrics.space(designWidth) : card.width
    implicitHeight: overlay ? MenuMetrics.space(designHeight) : card.height

    Component.onCompleted: input.forceActiveFocus()
    Component.onDestruction: {
        if (root.thumbDir !== "")
            Quickshell.execDetached(Cliphist.cleanupCommand(root.thumbDir));
    }

    History {
        id: history
    }

    Menu.PointerGate {
        id: gate

        referenceItem: root
    }

    // Test hook (settings.debugIpc): drive the open panel without a keyboard.
    IpcHandler {
        target: "haseen.clipboard"
        enabled: root.settings.debugIpc === true

        function search(text: string): void {
            input.text = text;
        }

        function select(index: int): void {
            root.jump(index);
        }

        function copy(): void {
            root.copy(list.currentIndex);
        }

        function paste(): void {
            root.paste(list.currentIndex);
        }

        function remove(): void {
            root.remove(list.currentIndex);
        }

        function refresh(): void {
            history.refresh();
        }

        // "on", "off" or anything else to toggle.
        function preview(mode: string): void {
            if (mode === "on")
                root.setPreview(true);
            else if (mode === "off")
                root.setPreview(false);
            else
                root.togglePreview();
        }

        function scroll(direction: int): void {
            root.scrollPreview(direction);
        }

        function state(): string {
            const pane = previewPane.item;
            return JSON.stringify({
                recording: root.recording,
                available: history.available,
                loaded: history.loaded,
                total: history.entries.length,
                query: root.query,
                current: list.currentIndex,
                preview: {
                    on: root.previewOn,
                    loaded: pane !== null,
                    entry: pane ? pane.entryId : "",
                    meta: pane ? pane.meta : "",
                    image: pane ? pane.isImage : false,
                    imageReady: pane ? pane.imageReady : false,
                    bytes: pane ? pane.bytes : -1,
                    lines: pane ? pane.lines : 0,
                    truncated: pane ? pane.truncated : false,
                    notice: pane ? pane.notice : "",
                    head: pane ? pane.body.slice(0, 160) : ""
                },
                limits: {
                    bytes: root.maxBytes,
                    pixels: root.maxPixels
                },
                results: root.results.slice(0, 20).map(e => ({
                            id: e.id,
                            preview: e.preview,
                            image: e.image,
                            type: e.type,
                            size: e.size
                        }))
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

            // A borderless heading-size query line, "Search clipboard…" at
            // 0.58 until you type (Clipboard.qml:430-446). The clear-all
            // confirm takes its place in the urgent colour.
            Item {
                width: parent.width
                height: MenuMetrics.headerHeight

                FilterInput {
                    id: input

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !root.confirmingClear
                    readOnly: root.confirmingClear
                    keyHandler: keyCatcher
                    color: Theme.menu.text
                    font.family: Theme.font.menuFamily
                    font.pixelSize: MenuMetrics.headingSize
                    // The top row for a new query, set before the list
                    // rebuilds for it.
                    onTextChanged: {
                        root.keptIndex = 0;
                        root.query = text;
                    }
                }

                Text {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    visible: !root.confirmingClear && input.text === "" && input.preeditText === ""
                    text: I18n.tr("Search clipboard history") + "…"
                    color: Theme.menu.text
                    opacity: 0.58
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    font.family: Theme.font.menuFamily
                    font.pixelSize: MenuMetrics.headingSize
                }

                Text {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    visible: root.confirmingClear
                    text: I18n.tr("Clear the whole history? Enter clears it, any other key keeps it.")
                    color: Theme.urgent
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    font.family: Theme.font.menuFamily
                    font.pixelSize: Theme.font.title
                }
            }

            Item {
                id: body

                width: parent.width
                height: Math.max(0, card.contentHeight - MenuMetrics.headerHeight - MenuMetrics.contentSpacing)

                readonly property bool split: previewPane.active

                Item {
                    width: body.split ? Math.round(body.width / 2) : body.width
                    height: body.height
                    clip: true

                    ListView {
                        id: list

                        anchors.fill: parent
                        anchors.rightMargin: body.split ? MenuMetrics.contentMargin : 0
                        visible: root.results.length > 0
                        clip: true
                        spacing: MenuMetrics.space(4)
                        boundsBehavior: Flickable.StopAtBounds
                        model: root.results
                        currentIndex: 0
                        highlightMoveDuration: 0
                        // A new model resets currentIndex to 0 after every
                        // resultsChanged handler has run (the launcher's
                        // note), so the kept row is placed here.
                        onModelChanged: currentIndex = Math.max(0, Math.min(root.keptIndex, root.results.length - 1))

                        delegate: Rectangle {
                            id: row

                            required property var modelData
                            required property int index
                            readonly property bool current: ListView.isCurrentItem
                            // An image past the preview bounds stays a text
                            // line: decoding it for a thumbnail would cost the
                            // same pixmap as the pane. So does every image when
                            // there is no private cache to decode it into.
                            readonly property bool showImage: modelData.image && root.thumbDir !== "" && Cliphist.tooLarge(modelData, root.maxBytes, root.maxPixels) === ""
                            readonly property string thumb: showImage ? root.thumbDir + "/" + modelData.id + "." + modelData.ext : ""
                            property bool thumbReady: false

                            width: ListView.view.width
                            height: root.rowHeight
                            radius: Theme.radius
                            color: row.current ? Theme.menu.selectedBackground : "transparent"

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPositionChanged: mouse => root.hover(row.index, row, mouse.x, mouse.y)
                                onClicked: root.paste(row.index)
                            }

                            // Decoded once per id while the panel is open;
                            // ListView only creates delegates for visible rows,
                            // so only those decode. The pane shares this path
                            // and this decode (Cliphist.imageCommand).
                            Process {
                                running: row.showImage
                                command: Cliphist.imageCommand(row.modelData.id, row.thumb)
                                onExited: code => row.thumbReady = code === 0
                            }

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: MenuMetrics.space(12)
                                anchors.rightMargin: MenuMetrics.space(12)
                                anchors.topMargin: MenuMetrics.space(8)
                                anchors.bottomMargin: MenuMetrics.space(8)
                                spacing: MenuMetrics.space(10)

                                Image {
                                    width: visible ? height : 0
                                    height: parent.height
                                    visible: row.showImage
                                    source: row.thumbReady ? Paths.fileUrl(row.thumb) : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: false
                                    sourceSize.width: Math.max(1, Math.round(height))
                                    sourceSize.height: Math.max(1, Math.round(height))
                                }

                                Text {
                                    width: parent.width - (row.showImage ? parent.height + parent.spacing : 0)
                                    height: parent.height
                                    verticalAlignment: Text.AlignVCenter
                                    text: row.modelData.preview.replace(/\s+/g, " ").trim()
                                    color: row.current ? Theme.menu.selectedText : Theme.menu.text
                                    opacity: row.modelData.image || row.modelData.binary ? 0.72 : 1
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                    textFormat: Text.PlainText
                                    font.family: Theme.font.menuFamily
                                    font.pixelSize: Theme.font.title
                                }
                            }
                        }
                    }
                }

                Item {
                    x: Math.round(body.width / 2)
                    width: body.width - x
                    height: body.height
                    visible: body.split
                    clip: true

                    // The hairline between the panes (Clipboard.qml:548-555).
                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: Theme.normalBorderWidth
                        color: Theme.alpha(Theme.menu.border, 0.28)
                    }

                    // Nothing is instantiated, and nothing decodes, until the
                    // preview is on.
                    Loader {
                        id: previewPane

                        anchors.fill: parent
                        anchors.leftMargin: MenuMetrics.contentMargin
                        active: root.previewOn && root.results.length > 0
                        sourceComponent: previewComponent
                    }
                }

                // Omarchy's empty state, the clipboard glyph over a line
                // (Clipboard.qml:586-607).
                MenuEmptyState {
                    anchors.centerIn: parent
                    width: parent.width - MenuMetrics.contentMargin * 2
                    visible: root.results.length === 0 && (!root.recording || history.loaded)
                    glyph: "\u{f014c}"
                    text: !history.available ? I18n.tr("cliphist is not installed.") : !root.recording ? I18n.tr("History is not being recorded: add haseen.clipboard to shell.json services.") : root.query === "" ? I18n.tr("Nothing copied yet.") : I18n.tr("No matches for \"%1\"", root.query.trim())
                }
            }
        }
    }

    Component {
        id: previewComponent

        Preview {
            entry: root.results[list.currentIndex] || null
            thumbDir: root.thumbDir
            maxBytes: root.maxBytes
            maxPixels: root.maxPixels
        }
    }
}
