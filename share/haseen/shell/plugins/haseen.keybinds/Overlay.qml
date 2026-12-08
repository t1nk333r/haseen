import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Haseen
import qs.Haseen.Widgets
import "Sheet.js" as Sheet

// haseen.keybinds: the key bindings this session actually has, grouped by the
// section they were written under. Type to search; Up/Down scroll a row,
// PageUp/PageDown a page, Ctrl+Home/Ctrl+End to the ends (plain Home and End
// stay with the search field); Escape clears a typed query, then closes, as
// the menu and launcher do; a click outside closes. Open with
// `haseen shell ipc keybinds toggle` (SUPER + F1). An empty sheet says why:
// reading, the CLI's error (the rows read before stay), or no match
// (plan 232). It draws on the menu's card and [menu] colours with nothing
// dimming the screen behind it, as the menu, launcher and pickers do (owner,
// 2026-12-08, plan 240; the no-dim rule of plan 123).
//
// Sheet shape (search over every bind, grouped columns, modal overlay) adapted
// from DankMaterialShell quickshell/Modals/KeybindsModal.qml and
// KeybindsContent.qml (MIT, Copyright (c) 2025 Avenge Media LLC). The rows come
// from `haseen keybinds --json`, which reads the running compositor, so an edit
// to the Lua config is listed as soon as Hyprland has reloaded it.
Scope {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})

    readonly property string cli: Paths.haseenPath + "/../../bin/haseen"
    readonly property int columns: typeof settings.columns === "number" && settings.columns >= 1 ? Math.round(settings.columns) : 2
    property bool shown: false
    property string query: ""
    readonly property var binds: reader.binds

    // `haseen keybinds` names a bind outside any section "Other", and lists
    // what keyd does with CapsLock under "CapsLock".
    readonly property string otherSection: I18n.mark("Other")
    readonly property string capsLockSection: I18n.mark("CapsLock")

    // A description from the Lua config in the interface language. The
    // workspace binds build theirs at run time ("Workspace " .. n), and so
    // does `haseen keybinds` for keyd's CapsLock ("Tap for ESCAPE"), so they
    // are matched by pattern and translated as one template each.
    function describe(text: string): string {
        const patterns = [[/^Workspace (\S+)$/, I18n.tr("Workspace %1", "%1")], [/^Hold for (.+)$/, I18n.tr("Hold for %1", "%1")], [/^Tap for (.+)$/, I18n.tr("Tap for %1", "%1")], [/^Press for (.+)$/, I18n.tr("Press for %1", "%1")], [/^Move window silently to workspace (\S+)$/, I18n.tr("Move window silently to workspace %1", "%1")], [/^Move window to workspace (\S+)$/, I18n.tr("Move window to workspace %1", "%1")], [/^Move window to left monitor$/, I18n.tr("Move window to left monitor")], [/^Move window to right monitor$/, I18n.tr("Move window to right monitor")], [/^Move window to up monitor$/, I18n.tr("Move window to the monitor above")], [/^Move window to down monitor$/, I18n.tr("Move window to the monitor below")]];
        for (const [pattern, template] of patterns) {
            const m = pattern.exec(text);
            if (m)
                return template.replace("%1", m[1] || "");
        }
        return I18n.tr(text);
    }

    readonly property var rows: {
        const needle = query.trim().toLowerCase();
        // The English and the shown (translated) description and section both
        // match, so a search works in either language (plan 109).
        const matched = needle === "" ? binds : binds.filter(b => (b.combo + " " + b.description + " " + describe(b.description) + " " + b.action + " " + b.category + " " + I18n.tr(b.category)).toLowerCase().indexOf(needle) >= 0);
        // One flat list with group headers (columnRows lays it out), so
        // search never leaves an empty heading behind.
        const out = [];
        let group = "";
        for (const bind of matched) {
            if (bind.category !== group) {
                group = bind.category;
                out.push({
                    header: group,
                    combo: "",
                    text: "",
                    described: false
                });
            }
            // text stays English; a description is translated where it
            // shows, a bare action (a command) never is.
            out.push({
                header: "",
                combo: bind.combo,
                text: bind.description || bind.action,
                described: !!bind.description
            });
        }
        return out;
    }

    // The rows in `columns` columns, read down then across. A section is never
    // split: each one goes to the column its middle falls in, measured in row
    // heights, so the columns come out about the same length.
    readonly property var columnRows: {
        const sections = [];
        for (const row of rows) {
            if (row.header !== "" || sections.length === 0)
                sections.push({
                    rows: [],
                    height: 0
                });
            const section = sections[sections.length - 1];
            section.rows.push(row);
            section.height += row.header === "" ? 1.7 : 2.4;
        }
        const total = sections.reduce((sum, section) => sum + section.height, 0);
        const out = [[]];
        let before = 0;
        for (const section of sections) {
            if (out[out.length - 1].length > 0 && out.length < columns && before + section.height / 2 > total * out.length / columns)
                out.push([]);
            out[out.length - 1] = out[out.length - 1].concat(section.rows);
            before += section.height;
        }
        return out;
    }

    // The search field's hint: a failed read's reason while the rows read
    // before still show (with none, the empty text says it, once), else how
    // many bindings there are to search.
    readonly property string hint: reader.error !== "" && rows.length > 0 ? reader.error : I18n.tn("Search %1 binding", "Search %1 bindings", binds.length)
    // What an empty sheet says, or "" while it has rows (Sheet.emptyState).
    readonly property string emptyText: {
        const state = Sheet.emptyState(rows.length, reader.error, reader.reading, query);
        return state === "error" ? reader.error : state === "reading" ? I18n.tr("Reading key bindings…") : state === "nomatch" ? I18n.tr("No bindings match \"%1\"", query.trim()) : "";
    }
    readonly property var scrollKeys: ({
            up: Qt.Key_Up,
            down: Qt.Key_Down,
            pageUp: Qt.Key_PageUp,
            pageDown: Qt.Key_PageDown,
            home: Qt.Key_Home,
            end: Qt.Key_End
        })

    function show(): void {
        query = "";
        reader.read();
        shown = true;
    }

    function hide(): void {
        shown = false;
    }

    function toggle(): void {
        if (shown)
            hide();
        else
            show();
    }

    Reader {
        id: reader

        cli: root.cli
    }

    // `open`/`close`, not `show`/`hide`: Quickshell's IPC listing reserves
    // those two names, and a call to them never reaches the handler.
    IpcHandler {
        target: "keybinds"

        function toggle(): void {
            root.toggle();
        }

        function open(): void {
            root.show();
        }

        function close(): void {
            root.hide();
        }
    }

    // Test hook (settings.debugIpc): read the sheet without a keyboard.
    IpcHandler {
        target: "haseen.keybinds"
        enabled: root.settings.debugIpc === true

        function search(text: string): void {
            root.query = text;
        }

        function state(): string {
            return JSON.stringify({
                shown: root.shown,
                query: root.query,
                binds: root.binds.length,
                rows: root.rows.length,
                reading: reader.reading,
                error: reader.error,
                empty: root.emptyText,
                first: root.rows.length > 0 ? root.rows[0] : null
            });
        }
    }

    LazyLoader {
        active: root.shown

        PanelWindow {
            id: window

            anchors.top: true
            anchors.bottom: true
            anchors.left: true
            anchors.right: true
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.namespace: "haseen-keybinds"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            // No dim (owner, 2026-10-25, plan 123; plan 240): a click
            // outside the card closes the sheet.
            MouseArea {
                anchors.fill: parent
                onClicked: root.hide()
            }

            // plan 223's card (MenuCard), at a fixed size: the list inside
            // fills it. At 35 characters of the body font a column, the 42%
            // key column holds 23 characters: CAPSLOCK + BRACKETRIGHT, the
            // longest CapsLock key (plan 160).
            MenuCard {
                id: card

                anchors.centerIn: parent
                width: Math.min(parent.width - Theme.gap * 8, Theme.fontSize * 35 * root.columns + contentLeft + contentRight)
                height: Math.min(parent.height - Theme.gap * 8, Theme.fontSize * 40)
                // The sheet's own window, not a PanelPopup: mirror it here in
                // a right-to-left language (plan 109). Key names stay as is.
                LayoutMirroring.enabled: I18n.rightToLeft
                LayoutMirroring.childrenInherit: true

                // Takes the clicks the card's own items leave, so a click on
                // its margin does not reach the window and close the sheet.
                MouseArea {
                    anchors.fill: parent
                }

                Column {
                    anchors.fill: parent
                    anchors.topMargin: card.contentTop
                    anchors.rightMargin: card.contentRight
                    anchors.bottomMargin: card.contentBottom
                    anchors.leftMargin: card.contentLeft
                    spacing: MenuMetrics.contentSpacing

                    // The menu's query line: heading-size text flush with the
                    // card's edge, its hint at 0.58 while empty.
                    TextInput {
                        id: search

                        width: parent.width
                        height: MenuMetrics.headerHeight
                        verticalAlignment: TextInput.AlignVCenter
                        // Explicit, so a mirrored sheet starts the field and
                        // its hint at the right like the rest of the sheet.
                        horizontalAlignment: TextInput.AlignLeft
                        color: Theme.menu.text
                        font.family: Theme.font.menuFamily
                        font.pixelSize: MenuMetrics.headingSize
                        focus: true
                        text: root.query
                        onTextChanged: {
                            root.query = text;
                            list.contentY = 0;
                        }
                        Component.onCompleted: forceActiveFocus()
                        // The sheet overflows the card; the field keeps the
                        // focus, so it scrolls the list (plan 232).
                        Keys.onPressed: event => {
                            const y = Sheet.scrolledY(event.key, (event.modifiers & Qt.ControlModifier) !== 0, list.contentY, list.height, list.contentHeight, Math.round(Theme.fontSize * 1.7), root.scrollKeys);
                            if (y < 0)
                                return;
                            list.contentY = y;
                            event.accepted = true;
                        }

                        Text {
                            anchors.fill: parent
                            visible: search.text === ""
                            text: root.hint
                            verticalAlignment: Text.AlignVCenter
                            horizontalAlignment: Text.AlignLeft
                            elide: Text.ElideRight
                            color: Theme.menu.text
                            opacity: 0.58
                            font: search.font
                        }
                    }

                    Rectangle {
                        width: parent.width
                        height: Theme.normalBorderWidth
                        color: Theme.alpha(Theme.menu.border, 0.28)
                    }

                    Flickable {
                        id: list

                        width: parent.width
                        height: Math.max(0, parent.height - search.height - Theme.normalBorderWidth - MenuMetrics.contentSpacing * 2)
                        clip: true
                        contentHeight: sheet.height
                        boundsBehavior: Flickable.StopAtBounds

                        Row {
                            id: sheet

                            readonly property real columnWidth: (list.width - spacing * (root.columns - 1)) / root.columns

                            spacing: Theme.gap * 2

                            Repeater {
                                model: root.columnRows

                                delegate: Column {
                                    id: column

                                    required property var modelData

                                    width: sheet.columnWidth

                                    Repeater {
                                        model: column.modelData

                                        delegate: Item {
                                            required property var modelData

                                            width: column.width
                                            height: Math.round(Theme.fontSize * (modelData.header === "" ? 1.7 : 2.4))

                                            // Anchored, not at x 0, so a mirrored sheet
                                            // starts each row at the right.
                                            Text {
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                visible: modelData.header !== ""
                                                // A section name from the Lua config.
                                                text: I18n.tr(modelData.header)
                                                color: Theme.menu.selectedText
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.font.body
                                                font.bold: true
                                            }

                                            Text {
                                                id: combo

                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                visible: modelData.header === ""
                                                width: Math.round(parent.width * 0.42)
                                                text: modelData.combo
                                                elide: Text.ElideRight
                                                color: Theme.menu.text
                                                font.family: Theme.fontMono
                                                font.pixelSize: Theme.font.body
                                            }

                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.left: combo.right
                                                anchors.right: parent.right
                                                visible: modelData.header === ""
                                                // The description from the Lua config,
                                                // collected for the catalog (plan 109).
                                                text: modelData.described ? root.describe(modelData.text) : modelData.text
                                                elide: Text.ElideRight
                                                color: Theme.menu.text
                                                opacity: 0.52
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.font.body
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Text {
                            width: list.width
                            y: Theme.gap * 2
                            visible: root.emptyText !== ""
                            text: root.emptyText
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                            color: Theme.menu.text
                            opacity: 0.52
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.font.body
                        }
                    }
                }
            }

            // Escape clears a typed query, then closes the sheet, whatever
            // has focus (plan 240). Keys cannot attach to a window (only to
            // an Item), and a window shortcut runs before the search field
            // sees the key (PanelPopup.qml does the same).
            Shortcut {
                sequence: "Escape"
                context: Qt.WindowShortcut
                onActivated: {
                    if (Sheet.escapeAction(search.text) === "clear")
                        search.text = "";
                    else
                        root.hide();
                }
            }
        }
    }
}
