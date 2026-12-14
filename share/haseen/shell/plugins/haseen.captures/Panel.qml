import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen
import qs.Haseen.Widgets
import "Captures.js" as Captures
import "../haseen.menu" as Menu

// haseen.captures (plan 293): your recent screenshots and recordings in a
// grid on the menu's card, newest first, opened on demand with SUPER + ALT +
// PRINT or Capture › Recent Captures, nothing on screen otherwise. The list
// is `haseen capture recent --json --thumbs`, read once each time the panel
// opens (never polled), with a still for each video. The bar under the grid
// names the capture under the cursor and its buttons: Open (Enter or a
// click), Copy (C, Ctrl+C), Folder (F), Trim in Omacut (T, a video where
// Omacut is installed), GIF (G, a video) and Trash (Delete, which asks
// first: Delete again moves it to the trash, Escape keeps it). The arrows,
// Home, End and the page keys move; Escape closes. The card, keys and
// pointer rule are haseen.emoji's (plan 223, plan 232).
Item {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    property var items: []
    property bool omacut: false
    property bool loading: true
    property bool failed: false
    // The capture Delete was pressed on, waiting for a second Delete.
    property string confirmingTrash: ""
    // The last action, for the test hook.
    property var lastCommand: []
    property real now: Date.now() / 1000

    // The buttons' words (Captures.ACTIONS), marked here for the catalog.
    readonly property var labels: ({
            open: I18n.mark("Open"),
            copy: I18n.mark("Copy"),
            folder: I18n.mark("Folder"),
            trim: I18n.mark("Trim"),
            gif: I18n.mark("GIF"),
            trash: I18n.mark("Trash")
        })
    readonly property string binDir: Paths.haseenPath.replace(/\/share\/haseen\/?$/, "") + "/bin"
    readonly property int limit: Math.max(1, Number(settings.limit) || 48)
    readonly property var current: grid.currentIndex >= 0 && grid.currentIndex < items.length ? items[grid.currentIndex] : null
    readonly property var actions: Captures.actionsFor(current, omacut)

    readonly property bool overlay: settings.placement === "overlay"
    readonly property int gapsOut: Theme.gapsOut
    readonly property int areaWidth: overlay && width > 0 ? width : (screen ? screen.width : 0)
    readonly property int areaHeight: overlay && height > 0 ? height : (screen ? screen.height : 0)
    readonly property int cardWidth: areaWidth > 0 ? Math.min(MenuMetrics.space(760), areaWidth - gapsOut * 2) : MenuMetrics.space(760)
    readonly property int cardHeight: areaHeight > 0 ? Math.min(MenuMetrics.space(560), areaHeight - gapsOut * 2) : MenuMetrics.space(560)
    readonly property int cellWidth: MenuMetrics.space(176)
    readonly property int thumbHeight: MenuMetrics.space(108)
    readonly property int cellHeight: thumbHeight + Theme.font.body * 2 + Theme.spacing.md
    readonly property int columns: Math.max(1, Math.floor(grid.width / cellWidth))
    readonly property string emptyText: failed ? I18n.tr("Your captures could not be listed") : loading ? I18n.tr("Loading…") : I18n.tr("No screenshots or recordings yet")

    function close(): void {
        const win = QsWindow.window;
        if (win && typeof win.closeRequested === "function")
            win.closeRequested();
    }

    function refresh(): void {
        loading = true;
        now = Date.now() / 1000;
        lister.running = false;
        lister.running = true;
    }

    // The button `id` on the capture under the cursor.
    function act(id: string): void {
        const item = current;
        if (!item || !actions.some(a => a.id === id))
            return;
        if (id === "trash" && confirmingTrash !== item.path) {
            confirmingTrash = item.path;
            return;
        }
        confirmingTrash = "";
        const argv = Captures.command(id, item, binDir);
        if (argv.length === 0)
            return;
        lastCommand = argv;
        if (id === "open") {
            Apps.launch(argv, {
                desktopId: "xdg-open"
            });
        } else {
            Quickshell.execDetached(argv);
        }
        if (id === "trash") {
            const at = grid.currentIndex;
            items = Captures.without(items, item.path);
            grid.currentIndex = Math.min(at, items.length - 1);
        } else {
            close();
        }
    }

    function move(delta: int): void {
        gate.reset();
        confirmingTrash = "";
        if (items.length === 0)
            return;
        grid.currentIndex = Math.max(0, Math.min(items.length - 1, grid.currentIndex + delta));
    }

    function hover(index: int, item: Item, x: real, y: real): void {
        if (gate.moved(item, Qt.point(x, y))) {
            if (grid.currentIndex !== index)
                confirmingTrash = "";
            grid.currentIndex = index;
        }
    }

    function handleKey(event: var): void {
        const k = event.key;
        const forward = grid.LayoutMirroring.enabled ? -1 : 1;
        const page = Math.max(1, Math.floor(grid.height / cellHeight)) * columns;
        event.accepted = true;
        if (k === Qt.Key_Escape) {
            if (confirmingTrash !== "")
                confirmingTrash = "";
            else
                close();
        } else if (k === Qt.Key_Left) {
            move(-forward);
        } else if (k === Qt.Key_Right) {
            move(forward);
        } else if (k === Qt.Key_Up) {
            move(-columns);
        } else if (k === Qt.Key_Down) {
            move(columns);
        } else if (k === Qt.Key_Home) {
            move(-items.length);
        } else if (k === Qt.Key_End) {
            move(items.length);
        } else if (k === Qt.Key_PageUp) {
            move(-page);
        } else if (k === Qt.Key_PageDown) {
            move(page);
        } else if (k === Qt.Key_R && event.modifiers === Qt.NoModifier) {
            refresh();
        } else {
            const action = Captures.keyAction(k, event.text, (event.modifiers & Qt.ControlModifier) !== 0, {
                enter: Qt.Key_Enter,
                ret: Qt.Key_Return,
                del: Qt.Key_Delete,
                c: Qt.Key_C
            });
            if (action !== "")
                act(action);
            else
                event.accepted = false;
        }
    }

    function dayText(mtime: real): string {
        const d = new Date(mtime * 1000);
        const time = Qt.formatTime(d, "HH:mm");
        switch (Captures.day(mtime, now)) {
        case "today":
            return I18n.tr("Today %1", time);
        case "yesterday":
            return I18n.tr("Yesterday %1", time);
        }
        return Qt.formatDate(d, "d MMM") + " " + time;
    }

    implicitWidth: overlay ? MenuMetrics.space(760) : card.width
    implicitHeight: overlay ? MenuMetrics.space(560) : card.height

    Component.onCompleted: {
        keyCatcher.forceActiveFocus();
        refresh();
    }

    Process {
        id: lister

        command: [root.binDir + "/haseen-capture-recent", "--json", "--thumbs", "--limit", String(root.limit)]
        stdout: StdioCollector {
            id: listed
        }
        onExited: code => {
            const r = code === 0 ? Captures.parse(listed.text) : { items: [], omacut: false, failed: true };
            root.items = r.items;
            root.omacut = r.omacut;
            root.failed = r.failed;
            root.loading = false;
            grid.currentIndex = r.items.length > 0 ? 0 : -1;
        }
    }

    Menu.PointerGate {
        id: gate

        referenceItem: root
    }

    // Test hook (settings.debugIpc): `qs ipc call haseen.captures state`,
    // `key g`, `act trash`.
    IpcHandler {
        target: "haseen.captures"
        enabled: root.settings.debugIpc === true

        function act(id: string): void {
            root.act(id);
        }

        function state(): string {
            return JSON.stringify({
                loading: root.loading,
                failed: root.failed,
                count: root.items.length,
                current: grid.currentIndex,
                actions: root.actions.map(a => a.id),
                confirmingTrash: root.confirmingTrash,
                lastCommand: root.lastCommand
            });
        }
    }

    // A click outside the card closes it, as the other cards do.
    MouseArea {
        anchors.fill: parent
        enabled: root.overlay
        onClicked: root.close()
    }

    MenuCard {
        id: card

        anchors.centerIn: root.overlay ? parent : undefined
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
            focus: true
            Keys.onPressed: event => root.handleKey(event)
        }

        Column {
            id: body

            anchors.fill: parent
            anchors.topMargin: card.contentTop
            anchors.rightMargin: card.contentRight
            anchors.bottomMargin: card.contentBottom
            anchors.leftMargin: card.contentLeft
            spacing: MenuMetrics.contentSpacing

            Text {
                width: parent.width
                height: MenuMetrics.headerHeight
                verticalAlignment: Text.AlignVCenter
                text: I18n.tr("Recent captures")
                color: Theme.menu.text
                elide: Text.ElideRight
                textFormat: Text.PlainText
                font.family: Theme.font.menuFamily
                font.pixelSize: MenuMetrics.headingSize
            }

            Item {
                width: parent.width
                height: Math.max(0, card.contentHeight - MenuMetrics.headerHeight - footer.height - MenuMetrics.contentSpacing * 2)

                GridView {
                    id: grid

                    // Whole columns, centered in the card.
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.max(1, Math.floor(parent.width / root.cellWidth)) * root.cellWidth
                    visible: root.items.length > 0
                    clip: true
                    cellWidth: root.cellWidth
                    cellHeight: root.cellHeight
                    model: root.items
                    boundsBehavior: Flickable.StopAtBounds
                    highlightMoveDuration: 0
                    currentIndex: -1
                    LayoutMirroring.enabled: I18n.rightToLeft
                    LayoutMirroring.childrenInherit: true

                    delegate: Rectangle {
                        id: tile

                        required property var modelData
                        required property int index

                        width: root.cellWidth
                        height: root.cellHeight
                        radius: Theme.radius
                        color: GridView.isCurrentItem ? Theme.menu.selectedBackground : "transparent"

                        Rectangle {
                            id: frame

                            x: Theme.spacing.sm
                            y: Theme.spacing.sm
                            width: tile.width - Theme.spacing.sm * 2
                            height: root.thumbHeight
                            radius: Theme.radius
                            color: Qt.alpha(Theme.menu.text, 0.06)
                            clip: true

                            // Decoded small and off the UI thread: a 4K
                            // screenshot never loads whole for a tile.
                            Image {
                                anchors.fill: parent
                                visible: tile.modelData.thumb !== ""
                                source: tile.modelData.thumb ? "file://" + tile.modelData.thumb : ""
                                sourceSize.width: 320
                                sourceSize.height: 200
                                asynchronous: true
                                cache: false
                                fillMode: Image.PreserveAspectCrop
                            }

                            Glyph {
                                anchors.centerIn: parent
                                visible: tile.modelData.kind === "audio" || (tile.modelData.kind === "video" && !tile.modelData.thumb)
                                glyph: tile.modelData.kind === "audio" ? "\u{F075A}" : "\u{F0567}"
                                color: Qt.alpha(Theme.menu.text, 0.6)
                            }

                            // What it is, where a picture does not say.
                            Rectangle {
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                anchors.margins: Theme.spacing.xs
                                visible: tile.modelData.kind === "video" || tile.modelData.kind === "gif"
                                width: badge.implicitWidth + Theme.spacing.sm * 2
                                height: badge.implicitHeight + Theme.spacing.xs
                                radius: height / 2
                                color: Qt.alpha(Theme.menu.background, 0.85)

                                Text {
                                    id: badge

                                    anchors.centerIn: parent
                                    text: tile.modelData.kind === "gif" ? "GIF" : "\u{F040A}"
                                    color: Theme.menu.text
                                    textFormat: Text.PlainText
                                    font.family: tile.modelData.kind === "gif" ? Theme.font.menuFamily : Theme.fontMono
                                    font.pixelSize: Theme.font.caption
                                }
                            }
                        }

                        Text {
                            anchors.top: frame.bottom
                            anchors.topMargin: Theme.spacing.xs
                            anchors.left: frame.left
                            anchors.right: frame.right
                            text: root.dayText(tile.modelData.mtime)
                            color: Theme.menu.text
                            opacity: 0.7
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            font.family: Theme.font.menuFamily
                            font.pixelSize: Theme.font.bodySmall
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPositionChanged: mouse => root.hover(tile.index, tile, mouse.x, mouse.y)
                            onClicked: {
                                grid.currentIndex = tile.index;
                                root.act("open");
                            }
                        }
                    }
                }

                MenuEmptyState {
                    anchors.centerIn: parent
                    width: parent.width
                    visible: root.items.length === 0
                    text: root.emptyText
                }
            }

            // The capture under the cursor and its buttons.
            Item {
                id: footer

                width: parent.width
                height: Math.max(MenuMetrics.headerHeight, buttons.implicitHeight)
                visible: root.current !== null

                Text {
                    anchors.left: parent.left
                    anchors.right: buttons.left
                    anchors.rightMargin: Theme.spacing.md
                    anchors.verticalCenter: parent.verticalCenter
                    text: !root.current ? "" : root.confirmingTrash !== "" ? I18n.tr("Press Delete again to move it to the trash") : root.current.name + " · " + Captures.sizeText(root.current.size)
                    color: root.confirmingTrash !== "" ? Theme.urgent : Theme.menu.text
                    opacity: root.confirmingTrash !== "" ? 1 : 0.7
                    elide: Text.ElideMiddle
                    textFormat: Text.PlainText
                    font.family: Theme.font.menuFamily
                    font.pixelSize: Theme.font.bodySmall
                }

                Row {
                    id: buttons

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.spacing.xs

                    Repeater {
                        model: root.actions

                        PanelButton {
                            required property var modelData

                            objectName: "captures-" + modelData.id
                            text: I18n.tr(root.labels[modelData.id]) + "  " + modelData.key
                            fontFamily: Theme.font.menuFamily
                            fontSize: Theme.font.bodySmall
                            foreground: modelData.id === "trash" && root.confirmingTrash !== "" ? Theme.urgent : Theme.menu.text
                            onClicked: root.act(modelData.id)
                        }
                    }
                }
            }
        }
    }
}
