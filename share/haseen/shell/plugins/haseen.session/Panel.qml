import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen
import qs.Haseen.Widgets

// haseen.session: Lock, Log out, Suspend, Reboot, Shut down. Arrows move,
// Enter or a click runs; with settings.confirm the destructive ones need a
// second press. Open with `haseen shell ipc panel toggle haseen.session`.
//
// Lock goes to the `lock` role (haseen.lock), falling back to
// `loginctl lock-session` for a lock daemon listening to logind. Log out,
// Suspend, Reboot and Shut down run `haseen system`, as the menu's System
// rows and SUPER + SHIFT + ESCAPE do: it asks every window to close first so
// a browser saves its session (plan 104), and brings a pending boot splash up
// to date before a reboot or shutdown (plan 177). The panel called systemctl
// and Hyprland's exit dispatcher itself until plan 197, and skipped both.
//
// Reboot into… (plan 302) opens a second list in the panel: firmware setup,
// the firmware's other EFI entries, and the boot loader's own entries where
// it takes a one-shot entry, as `haseen boot into --json` reads them. An entry
// always asks again before it reboots, whatever settings.confirm says. The
// row is missing where that list is empty (no UEFI, nothing to start).
//
// Another installed OS (Windows) can also be a row of its own
// (settings.bootEntries, plan 029). Every one of them runs `haseen boot
// into`: it sets the next boot only (BootNext through pkexec, or logind's
// one-shot flags), reboots through `haseen system`, and clears what it set
// when the reboot does not start, so nothing waits for a later boot.
Column {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property bool confirm: settings.confirm !== false
    readonly property string cli: Paths.haseenPath + "/../../bin/haseen"
    // settings.bootEntries as the panel reads it: null for "auto", [] for
    // none, else the lowercased ids and labels to show. The manifest types it
    // a string, so the Settings panel saves `false` and `0000, Windows` as
    // text; a hand-edited shell.json may hold the boolean or a JSON list
    // (plan 197). A list in settings can arrive as a Qt sequence, for which
    // Array.isArray is false, so any object with a length counts.
    readonly property var bootWanted: {
        const v = settings.bootEntries;
        if (v !== null && typeof v === "object" && typeof v.length === "number") {
            const out = [];
            for (let i = 0; i < v.length; i++) {
                const w = String(v[i]).trim().toLowerCase();
                if (w !== "")
                    out.push(w);
            }
            return out;
        }
        if (v === false)
            return [];
        const text = typeof v === "string" ? v.trim().toLowerCase() : "auto";
        if (text === "auto" || text === "")
            return null;
        if (text === "false" || text === "none" || text === "off")
            return [];
        return text.split(",").map(w => w.trim()).filter(w => w !== "");
    }
    property var bootActions: []
    // The Reboot into… page's entries, and which list the panel shows.
    property var intoEntries: []
    property string page: "main"
    readonly property var intoRow: intoEntries.length > 0 ? [
        {
            id: "into",
            label: I18n.mark("Reboot into…"),
            glyph: "\uf2f9",
            destructive: false
        }
    ] : []
    readonly property var backRow: ({
            id: "back",
            label: I18n.mark("Back"),
            glyph: "\uf060",
            destructive: false
        })
    readonly property var actions: page === "into" ? [backRow].concat(intoEntries) : baseActions.slice(0, 4).concat(intoRow, baseActions.slice(4), bootActions)
    // label and confirm (the armed row's line) are English, translated where
    // the row shows them; %1 is a boot entry's own label (plan 109).
    readonly property var baseActions: [
        {
            id: "lock",
            label: I18n.mark("Lock"),
            glyph: "\uf023",
            destructive: false
        },
        {
            id: "logout",
            label: I18n.mark("Log out"),
            confirm: I18n.mark("Log out? Press again"),
            glyph: "\uf2f5",
            destructive: true
        },
        {
            id: "suspend",
            label: I18n.mark("Suspend"),
            glyph: "\uf186",
            destructive: false
        },
        {
            id: "reboot",
            label: I18n.mark("Reboot"),
            confirm: I18n.mark("Reboot? Press again"),
            glyph: "\uf2f9",
            destructive: true
        },
        {
            id: "poweroff",
            label: I18n.mark("Shut down"),
            confirm: I18n.mark("Shut down? Press again"),
            glyph: "\uf011",
            destructive: true
        }
    ]

    // What the next boot can start, read once while the panel is open.
    Process {
        id: bootList
        running: true
        command: [root.cli + "-boot-into", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                let listing = {};
                try {
                    listing = JSON.parse(text);
                } catch (e) {
                    return;
                }
                if (listing.status !== "ready")
                    return;
                const entries = listing.entries || [];
                const glyphs = {
                    firmware: "\uf2db",
                    efi: "\uf0a0",
                    loader: "\uf2f9"
                };
                // Snapshots (limine-snapper-sync) and firmware slots stay off
                // the page; `haseen boot into --list --all` reaches them.
                root.intoEntries = entries.filter(entry => !entry.noise && !entry.snapshot).map(entry => ({
                    id: "into:" + entry.id,
                    entry: entry.id,
                    confirm: I18n.mark("Reboot into %1? Press again"),
                    bootLabel: entry.label,
                    firmware: entry.kind === "firmware",
                    plain: true,
                    glyph: glyphs[entry.kind] || "\uf2f9",
                    destructive: true,
                    alwaysConfirm: true
                }));
                const wanted = root.bootWanted;
                if (wanted !== null && wanted.length === 0)
                    return;
                // EFI ids are "efi:XXXX"; settings.bootEntries names XXXX.
                root.bootActions = entries.filter(entry => {
                    if (entry.kind !== "efi")
                        return false;
                    const efiId = entry.id.slice(4).toLowerCase();
                    if (wanted)
                        return wanted.indexOf(efiId) >= 0 || wanted.indexOf(entry.label.toLowerCase()) >= 0;
                    return !entry.noise;
                }).map(entry => ({
                    id: "boot:" + entry.id.slice(4),
                    entry: entry.id,
                    label: I18n.mark("Reboot into %1"),
                    confirm: I18n.mark("Reboot into %1? Press again"),
                    bootLabel: entry.label,
                    glyph: "\uf2f9",
                    destructive: true
                }));
            }
        }
    }

    property int current: 0
    // Id of the action waiting for its confirming press.
    property string armed: ""

    function close(): void {
        const win = QsWindow.window;
        if (win && typeof win.closeRequested === "function")
            win.closeRequested();
    }

    // A row's line. A boot entry on the Reboot into… page shows its own name,
    // untranslated; firmware setup is the one name of haseen's, translated.
    function rowText(row: var, isArmed: bool): string {
        const name = row.firmware ? I18n.tr("Firmware setup") : (row.bootLabel || "");
        if (isArmed)
            return I18n.tr(row.confirm, name);
        return row.plain ? name : I18n.tr(row.label, name);
    }

    function setPage(name: string): void {
        page = name;
        current = 0;
        armed = "";
    }

    function run(id: string): void {
        if (id === "into" || id === "back") {
            setPage(id === "into" ? "into" : "main");
            return;
        }
        const action = actions.find(a => a.id === id);
        if ((confirm || action.alwaysConfirm) && armed !== id && action.destructive) {
            armed = id;
            return;
        }
        armed = "";
        close();
        if (action.entry) {
            // `haseen boot into` sets the next boot only, through pkexec or
            // logind, then reboots through `haseen system reboot`, and clears
            // what it set when the reboot does not start. --label refuses an
            // entry the firmware renumbered since the panel read it. Detached
            // in its own scope, as the menu runs `haseen system`: close()
            // frees this panel, and a Process it owned would die with it
            // before the reboot.
            Apps.launch([root.cli, "boot", "into", action.entry, "--label", action.bootLabel, "--yes"]);
            return;
        }
        if (id === "lock") {
            if (!Plugins.callRole("lock", "lock", []))
                Quickshell.execDetached(["loginctl", "lock-session"]);
            return;
        }
        const verb = ({
                logout: "logout",
                suspend: "suspend",
                reboot: "reboot",
                poweroff: "shutdown"
            })[id];
        if (verb)
            Apps.launch([root.cli, "system", verb]);
    }

    function shift(delta: int): void {
        current = (current + delta + actions.length) % actions.length;
        armed = "";
    }

    // Omarchy's default panel card, 280 px (Ui/KeyboardPanel.qml:46).
    width: Theme.panelWidth(280)
    spacing: Theme.space(2)
    focus: true

    Keys.onUpPressed: shift(-1)
    Keys.onDownPressed: shift(1)
    Keys.onTabPressed: shift(1)
    Keys.onBacktabPressed: shift(-1)
    Keys.onReturnPressed: run(actions[current].id)
    Keys.onEnterPressed: run(actions[current].id)
    // Escape on the Reboot into… page goes back; on the first page it closes
    // the panel, as before.
    Keys.onEscapePressed: event => {
        if (page !== "into") {
            event.accepted = false;
            return;
        }
        setPage("main");
        event.accepted = true;
    }

    Component.onCompleted: forceActiveFocus()

    // Test hook (settings.debugIpc): select and press rows over IPC while the
    // panel is open, so a smoke test never injects keys into the session.
    IpcHandler {
        target: "haseen.session"
        enabled: root.settings.debugIpc === true

        function select(index: int): void {
            root.current = Math.max(0, Math.min(index, root.actions.length - 1));
            root.armed = "";
        }

        function press(): void {
            root.run(root.actions[root.current].id);
        }

        function state(): string {
            return JSON.stringify({
                current: root.actions[root.current].id,
                armed: root.armed,
                page: root.page
            });
        }
    }

    Repeater {
        model: root.actions

        // Panel buttons (plan 222): the keyboard's row has the hover-cursor
        // fill, the pointer moves it, an armed row asks again in the urgent
        // color.
        delegate: PanelButton {
            required property var modelData
            required property int index

            readonly property bool isArmed: root.armed === modelData.id

            width: root.width
            leftAlign: true
            verticalPadding: Theme.spacing.controlPaddingY + Theme.space(2)
            iconText: modelData.glyph
            text: root.rowText(modelData, isArmed)
            foreground: isArmed ? Theme.urgent : Theme.foreground
            hasCursor: root.current === index
            onHovered: on => {
                if (on && root.current !== index) {
                    root.current = index;
                    root.armed = "";
                }
            }
            onClicked: {
                root.current = index;
                root.run(modelData.id);
            }
        }
    }
}
