import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.Haseen
import qs.Haseen.Widgets
import "Fuzzy.js" as Fuzzy

// haseen.launcher: type to fuzzy-filter DesktopEntries.applications, arrows
// (or Tab) to move, PageUp/PageDown six rows as the menu does, Enter to
// launch, Escape to clear the query and then close. Input that starts with
// an enabled launcher-provider's prefix is sent to that provider's query()
// instead, the longest prefix winning (`/ssh` over `/`, plan 301); a provider with no prefix is asked beside the apps on every
// non-empty query (plan 132), so a word the owner types finds it without a
// prefix. Providers are created when the launcher opens and destroyed with
// it, so they cost nothing while closed; their prefixes are listed at the
// end of the empty query line (plan 081). Shift + Enter runs a row's second
// action where its provider gave one (`altExec`, plan 301), else its first.
// Opened by `haseen shell ipc launcher toggle` (the `launcher` role).
//
// Look (plans 117, 223): Omarchy's menu card, shell/plugins/menu/Menu.qml,
// as a list, not Omarchy's app grid (owner, 2026-12-06). Placement
// "overlay", the default, opens it as the menu opens: centered over the
// desktop in one frame, with no fade and no dim behind it (owner,
// 2026-10-25, plan 123), on the theme's [menu] colors and border
// (MenuCard). A heading-size query line flush with the card's edge, "Search
// apps…" at 0.58 until you type (Menu.qml:1403-1424); menu rows with the
// [menu] selected fill and text over a 36 px icon column, a heading-weight
// Medium label, and a description at 0.52 only while a query is typed, in a
// 58 px row (Menu.qml:157-160,1576). The card is the menu's size (plan
// 122): its width, padding, header, row height and ten rows, so SUPER + D
// and SUPER + SPACE open the same box. Placement "center" or "bar" draws the
// same rows inside a panel card instead.
Item {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    // The whole screen to draw on (placement "overlay"). Otherwise the rows
    // alone, inside the panel host's card.
    readonly property bool overlay: settings.placement === "overlay"
    // Ten rows at rest: the default root menu's list (apps, learn,
    // appearance, trigger, setup, install, remove, update, about, system), so
    // the launcher and the menu open at the same height.
    readonly property int maxResults: typeof settings.maxResults === "number" && settings.maxResults >= 1 ? Math.round(settings.maxResults) : 10
    // Omarchy's menu geometry, from MenuMetrics so the two cards cannot drift.
    readonly property int headerHeight: MenuMetrics.headerHeight
    readonly property int iconColumn: MenuMetrics.iconColumn
    readonly property int menuWidth: typeof settings.width === "number" && settings.width >= 260 ? settings.width : 300
    readonly property int gapsOut: Theme.gapsOut
    readonly property int areaWidth: overlay ? width : (screen ? screen.width : MenuMetrics.space(menuWidth) + gapsOut * 2)
    readonly property int areaHeight: overlay ? height : (screen ? screen.height : 0)
    readonly property int cardWidth: Math.min(MenuMetrics.space(menuWidth), Math.max(1, areaWidth - gapsOut * 2))
    readonly property var selectedBorderSpec: Theme.surfaceSpec("menu", "selected-border", Theme.menu.selectedBorder, 0)
    // The selected border's width is reserved on every row, so a selected row
    // never pushes its label sideways (Menu.qml:124-125).
    readonly property int rowReservedBorder: selectedBorderSpec && selectedBorderSpec.width > 0 ? selectedBorderSpec.width : 0
    property var providers: []
    property string query: ""
    // A description shows under the label only while a query is typed, as the
    // menu's do (Menu.qml:157-160).
    readonly property bool detailed: query !== ""
    // The enabled providers' prefixes, shown at the end of the empty query
    // line: "= Calculator    > Clipboard    : Emoji search".
    readonly property string prefixHelp: providers.filter(p => typeof p.prefix === "string" && p.prefix !== "").map(p => {
        const rec = Plugins.registry[p.pluginId];
        return p.prefix + " " + (rec && rec.name ? rec.name : p.pluginId);
    }).join("    ")

    // [{ title, subtitle, icon, glyph, run, alt }]: `glyph` is drawn in the
    // icon column when `icon` is empty or does not resolve in the icon theme,
    // so no row shows a blank cell. A provider's hint or error row has no
    // `exec`, so its `run` is null and Enter on it keeps the launcher open
    // with the query (plan 232); `alt` is the row's `altExec`, for Shift +
    // Enter, or null.
    readonly property var results: {
        const text = query;
        // The longest prefix the input starts with: `/ssh` (haseen.ssh) is
        // not a `/` command query (plan 301).
        let owner = null;
        for (const p of providers) {
            if (typeof p.prefix === "string" && p.prefix !== "" && text.startsWith(p.prefix) && (!owner || p.prefix.length > owner.prefix.length))
                owner = p;
        }
        if (owner)
            return providerRows(owner, text.slice(owner.prefix.length));
        const q = text.trim().toLowerCase();
        const apps = DesktopEntries.applications.values.filter(e => !e.noDisplay);
        let ranked;
        if (q === "") {
            ranked = apps.slice().sort((a, b) => a.name.localeCompare(b.name));
        } else {
            ranked = apps.map(e => ({
                        e: e,
                        s: Fuzzy.entryScore(q, e)
                    })).filter(x => x.s >= 0).sort((a, b) => b.s - a.s || a.e.name.localeCompare(b.e.name)).map(x => x.e);
        }
        const appRows = ranked.map(e => ({
                    title: e.name,
                    subtitle: e.genericName || e.comment || "",
                    icon: e.icon,
                    glyph: "\u{f003b}",
                    run: () => Apps.launchEntry(e),
                    alt: null
                }));
        // A provider with no prefix is searched beside the apps (plan 132):
        // typing `account` finds the agent accounts, and the owner never has
        // to remember a prefix for the words they mean. Only on a query — at
        // rest the launcher stays the menu's ten app rows (plan 122, 125).
        if (q === "")
            return appRows;
        const beside = [];
        for (const p of providers) {
            if (typeof p.prefix === "string" && p.prefix === "")
                beside.push(...providerRows(p, text));
        }
        return beside.concat(appRows);
    }

    // The rows' height: up to maxResults rows, each 50 px, or 58 px with a
    // description under its label.
    readonly property int listHeight: {
        const n = Math.min(results.length, maxResults);
        let h = 0;
        for (let i = 0; i < n; i++)
            h += rowHeightFor(results[i]) + (i > 0 ? MenuMetrics.rowSpacing : 0);
        return h;
    }
    // One row tall without a match, as the menu's empty state is drawn in the
    // rows' place; tall enough for its glyph over its line.
    readonly property int emptyHeight: Math.max(MenuMetrics.baseRowHeight, Theme.font.displayLarge + Theme.font.title + MenuMetrics.space(8) * 3)
    readonly property int bodyHeight: results.length > 0 ? listHeight : emptyHeight
    // Its own height, then capped to the screen. The window's size comes
    // from the first, so it never depends on itself.
    readonly property int naturalHeight: card.contentTop + card.contentBottom + headerHeight + MenuMetrics.contentSpacing + bodyHeight
    readonly property int cardHeight: overlay && areaHeight > 0 ? Math.min(naturalHeight, areaHeight - gapsOut * 2) : naturalHeight
    // Opens centered; the first keystroke freezes the top edge, so the card
    // grows and shrinks downward as the rows change, as the menu's does.
    property int cardTop: -1
    readonly property int centeredTop: Math.max(gapsOut, Math.round((areaHeight - cardHeight) / 2))

    function rowHeightFor(row: var): int {
        return detailed && row && row.subtitle !== "" ? MenuMetrics.detailRowHeight : MenuMetrics.baseRowHeight;
    }

    function providerRows(provider: var, text: string): var {
        try {
            const rows = provider.query(text);
            if (!Array.isArray(rows))
                return [];
            return rows.map(r => ({
                        title: String(r.title || ""),
                        subtitle: String(r.subtitle || ""),
                        icon: String(r.icon || ""),
                        glyph: String(r.glyph || ""),
                        run: typeof r.exec === "function" ? r.exec : null,
                        alt: typeof r.altExec === "function" ? r.altExec : null
                    }));
        } catch (e) {
            Plugins.warnOnce("launcher-provider:" + provider.pluginId, "launcher provider " + provider.pluginId + " failed: " + e);
            return [];
        }
    }

    function iconSource(icon: string): string {
        if (icon === "")
            return "";
        return icon.startsWith("/") || icon.indexOf("://") >= 0 ? icon : Quickshell.iconPath(icon, true);
    }

    function close(): void {
        // The panel host (PanelPopup) closes on closeRequested.
        const win = QsWindow.window;
        if (win && typeof win.closeRequested === "function")
            win.closeRequested();
    }

    // True when the row ran and the launcher closed.
    function launch(index: int): bool {
        const row = results[index];
        if (!row || !row.run)
            return false;
        row.run();
        close();
        return true;
    }

    // Shift + Enter: the row's second action (a copy, plan 301). A row
    // without one runs its first, as Shift + Enter always did.
    function launchAlt(index: int): bool {
        const row = results[index];
        if (!row || !row.alt)
            return launch(index);
        row.alt();
        close();
        return true;
    }

    // Wraps at the ends, for a page of six rows as for one.
    function shift(delta: int): void {
        const n = results.length;
        if (n === 0)
            return;
        pointerMoved = false;
        select(((list.currentIndex + delta) % n + n) % n);
    }

    // The keys and the pointer pick a row through here, so a rebuild finds it.
    function select(index: int): void {
        list.currentIndex = index;
        keptRow = rowKey(results[index]);
        keptIndex = index;
    }

    // `results` is rebuilt whenever anything a provider reads changes, not
    // only the query: a window's title, the commands' guard batch, the
    // accounts list answering. A new query starts at the top row; a rebuild
    // of the same query keeps the row the user moved to, wherever it now is
    // (else the same position), as haseen.menu does (MenuModel.selectionAfter),
    // so Enter never runs a row the user did not pick (plan 197).
    property string keptRow: ""
    property int keptIndex: 0
    property string keptQuery: ""

    function rowKey(row: var): string {
        return row ? row.title + "\n" + row.subtitle : "";
    }

    function selectionAfterRebuild(): int {
        if (query !== keptQuery || keptRow === "") {
            keptQuery = query;
            keptRow = "";
            keptIndex = 0;
            return 0;
        }
        const at = results.findIndex(r => rowKey(r) === keptRow);
        return at >= 0 ? at : Math.max(0, Math.min(keptIndex, results.length - 1));
    }

    // Rows moving under a pointer that stays still (a key, a narrowing
    // query) must not take the selection: only a pointer that moved selects
    // (Omarchy's PointerMoveGate, as haseen.menu's PointerGate).
    property bool pointerMoved: false
    property point lastPointer: Qt.point(-1, -1)

    function hover(index: int, item: Item, x: real, y: real): void {
        const p = item.mapToItem(root, x, y);
        if (lastPointer.x >= 0 && (Math.abs(p.x - lastPointer.x) > 1 || Math.abs(p.y - lastPointer.y) > 1))
            pointerMoved = true;
        lastPointer = p;
        if (pointerMoved && index !== list.currentIndex)
            select(index);
    }

    function handleKey(event: var): void {
        const k = event.key;
        event.accepted = true;
        if (k === Qt.Key_Escape) {
            if (query !== "")
                input.text = "";
            else
                close();
        } else if (k === Qt.Key_Up || k === Qt.Key_Backtab) {
            shift(-1);
        } else if (k === Qt.Key_Down || k === Qt.Key_Tab) {
            shift(1);
        } else if (k === Qt.Key_PageUp) {
            shift(-6);
        } else if (k === Qt.Key_PageDown) {
            shift(6);
        } else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && (event.modifiers & Qt.ShiftModifier)) {
            launchAlt(list.currentIndex);
        } else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
            launch(list.currentIndex);
        } else if (k === Qt.Key_U && event.modifiers === Qt.ControlModifier) {
            input.text = "";
        } else {
            event.accepted = false;
        }
    }

    implicitWidth: overlay ? MenuMetrics.space(menuWidth) : card.width
    implicitHeight: naturalHeight

    onQueryChanged: {
        if (input.text !== query)
            input.text = query;
        // The rows move under the pointer: only a real move selects again
        // (Omarchy's setFilter disarms the pointer).
        pointerMoved = false;
        if (overlay && cardTop < 0 && areaHeight > 0)
            cardTop = centeredTop;
    }

    Component.onCompleted: {
        const created = [];
        for (const id in Plugins.registry) {
            const url = Plugins.componentUrl(id, "launcher-provider");
            if (url === "" || !Config.isEnabled(id))
                continue;
            const component = Qt.createComponent(url);
            if (component.status !== Component.Ready) {
                Plugins.reportError(id, component.errorString().trim());
                continue;
            }
            const obj = component.createObject(root, {
                pluginId: id,
                settings: Plugins.settingsFor(id),
                screen: root.screen
            });
            if (obj)
                created.push(obj);
        }
        providers = created;
        input.forceActiveFocus();
    }

    Component.onDestruction: {
        for (const p of providers)
            p.destroy();
    }

    // Test hook (settings.debugIpc): drives the open launcher over IPC, so a
    // smoke test never injects keys into the live session. Exists only
    // while the launcher is open: `qs ipc call haseen.launcher setQuery fire`.
    IpcHandler {
        target: "haseen.launcher"
        enabled: root.settings.debugIpc === true

        function setQuery(text: string): void {
            input.text = text;
        }

        function down(): void {
            root.shift(1);
        }

        function accept(): void {
            root.launch(list.currentIndex);
        }

        function acceptAlt(): void {
            root.launchAlt(list.currentIndex);
        }

        function state(): string {
            return JSON.stringify({
                query: root.query,
                current: list.currentIndex,
                results: root.results.slice(0, root.maxResults).map(r => r.title),
                prefixes: root.prefixHelp
            });
        }
    }

    // No dim behind the card (owner, 2026-10-25, plan 123): a click outside
    // it closes the launcher, as the menu's does.
    MouseArea {
        anchors.fill: parent
        enabled: root.overlay
        onClicked: root.close()
    }

    MenuCard {
        id: card

        x: root.overlay ? Math.round((root.width - width) / 2) : 0
        y: root.overlay ? (root.cardTop >= 0 ? root.cardTop : root.centeredTop) : 0
        // In a panel card the host's padding and border are outside it.
        width: root.overlay ? root.cardWidth : Math.max(1, root.cardWidth - (Theme.spacing.popupPadding + MenuMetrics.borderWidth) * 2)
        // A frozen top edge keeps gapsOut above the screen's bottom too.
        height: root.overlay && root.cardTop >= 0 ? Math.min(root.cardHeight, root.areaHeight - root.gapsOut - root.cardTop) : root.cardHeight
        // In a panel card the host draws the card; its padding is
        // popup-padding, so the rows take the difference as their inset and
        // sit where the menu's do.
        padding: root.overlay ? MenuMetrics.contentMargin : Math.max(0, MenuMetrics.contentMargin - Theme.spacing.popupPadding)
        color: root.overlay ? Theme.menu.background : "transparent"
        borderSpec: root.overlay ? Theme.menu.borderSpec : ({ color: "transparent", width: 0 })

        MouseArea {
            anchors.fill: parent
        }

        // The FilterInput hands it every key first.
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

            // The query line: a heading-size line of text flush with the
            // card's edge, dimmed to 0.58 while empty, not a bordered field
            // (Menu.qml:1403-1424). The enabled providers' prefixes sit at its
            // end rather than on a line of their own, so the card keeps the
            // menu's height (plan 223 kept them: Omarchy has no providers to
            // list, and without them `=` and `>`, on by default, cannot be
            // found).
            Item {
                width: parent.width
                height: root.headerHeight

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
                    id: placeholder

                    anchors.left: parent.left
                    anchors.right: hint.visible ? hint.left : parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: input.text === "" && input.preeditText === ""
                    text: I18n.tr("Search apps") + "…"
                    color: Theme.menu.text
                    opacity: 0.58
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    font.family: Theme.font.menuFamily
                    font.pixelSize: MenuMetrics.headingSize
                }

                // Hidden when it would not fit beside the placeholder: the
                // same list is in the IPC state as `prefixes`.
                Text {
                    id: hint

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: MenuMetrics.space(12)
                    visible: placeholder.visible && root.prefixHelp !== "" && implicitWidth <= parent.width * 0.6
                    text: root.prefixHelp
                    color: Theme.menu.text
                    opacity: 0.52
                    textFormat: Text.PlainText
                    font.family: Theme.font.menuFamily
                    font.pixelSize: Theme.font.bodySmall
                }
            }

            Item {
                width: parent.width
                height: Math.max(0, card.contentHeight - root.headerHeight - MenuMetrics.contentSpacing)

                ListView {
                    id: list

                    anchors.fill: parent
                    visible: root.results.length > 0
                    clip: true
                    model: root.results
                    spacing: MenuMetrics.rowSpacing
                    boundsBehavior: Flickable.StopAtBounds
                    highlightMoveDuration: 0
                    currentIndex: 0
                    // A new model resets currentIndex to 0 after every
                    // resultsChanged handler has run, so the selection is
                    // placed here.
                    onModelChanged: currentIndex = root.selectionAfterRebuild()

                    // The selection changes in one frame, with no color
                    // animation, as Omarchy's menu rows do.
                    delegate: Rectangle {
                        id: row

                        required property var modelData
                        required property int index

                        readonly property bool current: ListView.isCurrentItem
                        readonly property bool showDetail: root.detailed && modelData.subtitle !== ""
                        readonly property real side: root.rowReservedBorder + MenuMetrics.space(8)

                        width: ListView.view.width
                        height: root.rowHeightFor(modelData)
                        radius: Theme.radius
                        color: row.current ? Theme.menu.selectedBackground : "transparent"
                        border.color: row.current && root.rowReservedBorder > 0 ? root.selectedBorderSpec.color : "transparent"
                        border.width: row.current ? root.rowReservedBorder : 0

                        Item {
                            id: iconCell

                            anchors.left: parent.left
                            anchors.leftMargin: row.side
                            y: content.y + title.y + (title.height - height) / 2
                            width: root.iconColumn
                            height: root.iconColumn

                            IconImage {
                                id: icon

                                anchors.centerIn: parent
                                implicitSize: MenuMetrics.iconSize
                                source: root.iconSource(row.modelData.icon)
                                visible: source.toString() !== "" && status === Image.Ready
                            }

                            Glyph {
                                anchors.centerIn: parent
                                visible: !icon.visible
                                glyph: row.modelData.glyph
                                color: row.current ? Theme.menu.selectedText : Theme.menu.text
                                font.pixelSize: MenuMetrics.iconSize
                            }
                        }

                        Column {
                            id: content

                            anchors.left: iconCell.right
                            anchors.leftMargin: MenuMetrics.space(6)
                            anchors.right: parent.right
                            anchors.rightMargin: row.side
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: MenuMetrics.space(3)

                            Text {
                                id: title

                                width: parent.width
                                text: row.modelData.title
                                color: row.current ? Theme.menu.selectedText : Theme.menu.text
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                                font.family: Theme.font.menuFamily
                                font.pixelSize: MenuMetrics.headingSize
                                font.weight: Font.Medium
                            }

                            Text {
                                width: parent.width
                                text: row.modelData.subtitle
                                visible: row.showDetail
                                color: Theme.menu.text
                                opacity: 0.52
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                                font.family: Theme.font.menuFamily
                                font.pixelSize: Theme.font.bodySmall
                            }
                        }

                        MouseArea {
                            id: rowMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPositionChanged: mouse => root.hover(row.index, row, mouse.x, mouse.y)
                            onClicked: root.launch(row.index)
                        }
                    }
                }

                // Omarchy's empty state: a glyph over title-size text
                // (Menu.qml:1672-1697).
                MenuEmptyState {
                    anchors.centerIn: parent
                    width: parent.width
                    visible: root.results.length === 0
                    text: root.query !== "" ? I18n.tr("No matches for \"%1\"", root.query.trim()) : I18n.tr("Nothing here yet")
                }
            }
        }
    }
}
