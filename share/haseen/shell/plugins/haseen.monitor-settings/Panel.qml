import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Haseen
import qs.Haseen.Widgets
import "Model.js" as Model

// haseen.monitor-settings panel (plan 098), ported from juliusmork-sys's
// Omarchy Monitor Settings Extender (MIT, Copyright (c) 2026 Julius Getz
// Mørk), rebuilt in plan 212 after Omarchy 4.6's display panel
// (shell/plugins/panels/monitor/Panel.qml@v4.6.0-rc2, MIT, Copyright (c)
// David Heinemeier Hansson): one monitor at a time, picked from a row or on
// the map, with its own brightness, resolution, refresh rate, scale and
// rotation; a map of the layout to drag the monitors around on, which snaps
// them against each other; mirror/extend for a laptop with an external
// monitor; and the cursor size. haseen changes:
//   - Reads `haseen hardware monitor list` once on open, again after each
//     change and on Hyprland's monitor and reload events, and the brightness
//     once on open; Omarchy's 5 s rescan is not ported.
//   - Every change is one `haseen hardware monitor …` (built-in panel:
//     `haseen hardware laptop-display`, mirroring: `haseen hardware
//     mirror-display`), kept for the physical monitor across reloads and
//     replugs. One runs at a time; the pills dim meanwhile. Brightness is
//     `haseen brightness set`, beside them.
//   - The text size row and the rotate menu are not ported (haseen font
//     owns the text size; rotation is a row here).
//   - The keyboard cursor (plan 245): the panel takes the keyboard when it
//     opens; the first key shows the cursor on the shown monitor's
//     brightness (else its scale, else the first row), Up/Down or k/j go
//     row to row, Left/Right or h/l step the brightness 5 %, show the next
//     monitor on the monitor row and walk a row's pills, and Enter or Space
//     picks the pill under the cursor. The pointer on a row takes the cursor
//     too. The map takes no keys (Omarchy's ctrl+h/j/k/l placing is not
//     ported); the Brightness button in the header is the pointer's.
Column {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    // bin/ next to share/haseen, so a checkout runs its own commands.
    readonly property string binDir: Paths.haseenPath.replace(/\/share\/haseen\/?$/, "") + "/bin"

    property var info: Model.parseList("")
    property bool loaded: false
    property string error: ""
    // The connector the panel shows; empty shows the focused monitor, so each
    // open starts there.
    property string selectedName: ""
    property var devices: []
    // The newest brightness asked for while one is being written.
    property var brightnessQueued: null
    property string brightnessQueuedId: ""
    // The line a refused brightness write left, so the next write that lands
    // clears it and nothing else's.
    property string brightnessRefused: ""
    // The commands run, for the debugIpc test hook only.
    property var sent: []
    // The keyboard cursor (plan 245): the row it is on (a cursorRows id),
    // the pill on it (-1 on the brightness), and whether a key or the
    // pointer has shown it yet.
    property bool cursorActive: false
    property string cursorRow: ""
    property int cursorIndex: -1

    readonly property var monitors: info.monitors
    readonly property var active: monitors.filter(m => !m.disabled)
    readonly property var internal: monitors.find(m => m.internal) || null
    readonly property var focused: monitors.find(m => m.focused) || active[0] || null
    readonly property var shown: monitors.find(m => m.name === selectedName) || focused || monitors[0] || null
    readonly property bool canMirror: internal !== null && monitors.some(m => !m.internal)
    readonly property bool busy: act.running
    readonly property var pickerOptions: monitors.map(m => ({ value: m.name, label: monitors.filter(o => o.label === m.label).length > 1 ? I18n.tr(m.label) + " · " + m.name : I18n.tr(m.label) }))
    readonly property var cursorOptions: Model.CURSOR_SIZES.map(s => ({ value: s, label: s + " px" }))
    readonly property int cursorCurrent: Model.cursorPhysical(info.cursorSize, focused ? focused.scale : 1, Model.CURSOR_SIZES)
    readonly property color subtle: Theme.subtle(Theme.surface)
    readonly property var card: cardLoader.item
    // Every row the cursor stops on, top to bottom, as the panel shows them.
    readonly property var cursorRows: Model.cursorRows([
        { id: "monitor", visible: monitors.length > 1, values: monitors.map(m => m.name), current: shown ? shown.name : "" },
        { id: "mirror", visible: canMirror, values: ["extend", "mirror"], current: info.mirror ? "mirror" : "extend" }
    ].concat(card ? card.cursorRows : [], [
        { id: "cursor", visible: loaded, values: Model.CURSOR_SIZES, current: cursorCurrent }
    ]))

    width: Theme.fontSize * 30
    spacing: Theme.gap
    focus: true

    Component.onCompleted: forceActiveFocus()
    onCursorRowsChanged: {
        if (!cursorActive)
            return;
        const at = Model.cursorClamp(cursorRows, cursorRow, cursorIndex);
        moveTo(at);
    }
    Keys.onPressed: event => event.accepted = key(event.key, event.text)

    function moveTo(at: var): void {
        cursorRow = at ? at.id : "";
        cursorIndex = at ? at.index : -1;
    }

    // The pointer on row `row`, pill `index`: the cursor goes there.
    function pointAt(row: string, index: int): void {
        cursorActive = true;
        moveTo({ id: row, index: index });
    }

    function rowCursorIndex(row: string): int {
        return cursorActive && cursorRow === row ? cursorIndex : -1;
    }

    // One key; true when taken. Escape is the panel window's (PanelPopup).
    function key(k: int, text: string): bool {
        const down = k === Qt.Key_Down || text === "j";
        const up = k === Qt.Key_Up || text === "k";
        // Mirrored for a right-to-left language (plan 109), Left moves
        // forward along a row and a slider, as in Omarchy's PanelKeyCatcher.
        const forward = LayoutMirroring.enabled ? Qt.Key_Left : Qt.Key_Right;
        const right = k === forward || text === (LayoutMirroring.enabled ? "h" : "l");
        const left = k === (LayoutMirroring.enabled ? Qt.Key_Right : Qt.Key_Left) || text === (LayoutMirroring.enabled ? "l" : "h");
        const enter = k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space;
        if (!down && !up && !right && !left && !enter)
            return false;
        const row = cursorRows.find(r => r.id === cursorRow);
        if (!cursorActive || !row) {
            cursorActive = true;
            moveTo(Model.cursorLanding(cursorRows));
            return true;
        }
        if (down || up) {
            moveTo(Model.cursorMove(cursorRows, cursorRow, down ? 1 : -1));
        } else if (right || left) {
            const delta = right ? 1 : -1;
            if (row.count === 0) {
                if (row.id === "brightness" && card)
                    card.step(delta);
            } else {
                cursorIndex = Math.max(0, Math.min(row.count - 1, cursorIndex + delta));
                // Omarchy's picker shows the next display at once.
                if (row.id === "monitor")
                    selectedName = row.values[cursorIndex];
            }
        } else {
            activate(row, cursorIndex);
        }
        return true;
    }

    // Enter on pill `index` of `row`: what a click on it does.
    function activate(row: var, index: int): void {
        if (index < 0 || index >= row.count)
            return;
        const value = row.values[index];
        if (row.id === "monitor")
            selectedName = value;
        else if (value === row.current)
            return;
        else if (row.id === "mirror")
            run(["hardware", "mirror-display", value === "mirror" ? "on" : "off"]);
        else if (row.id === "cursor")
            run(["hardware", "monitor", "cursor", String(Model.cursorLogical(value, focused ? focused.scale : 1))]);
        else if (card)
            card.activate(row, index);
    }

    function refresh(): void {
        if (list.running)
            list.again = true;
        else
            list.running = true;
    }

    // run(argv): one haseen command after `haseen`, e.g. ["hardware",
    // "monitor", "set", "DP-1", "--scale", "1.25"]. Refused while one runs.
    function run(argv: var): bool {
        if (act.running)
            return false;
        root.error = "";
        const command = [root.binDir + "/haseen-" + argv[0] + "-" + argv[1]].concat(argv.slice(2));
        if (settings.debugIpc === true)
            root.sent = root.sent.concat([argv.join(" ")]);
        act.command = command;
        act.running = true;
        return true;
    }

    // arrange(layout): the map's rects as one `haseen hardware monitor layout`.
    function arrange(layout: var): bool {
        return root.run(["hardware", "monitor", "layout"].concat(Model.layoutArgs(layout)));
    }

    // setBrightness(id, percent): shown at once; written now, or after the
    // write in flight, newest value only.
    function setBrightness(id: string, percent: int): void {
        root.devices = root.devices.map(d => d.id === id ? { id: d.id, kind: d.kind, percent: percent } : d);
        const command = [root.binDir + "/haseen-brightness", "set", id, percent + "%"];
        if (settings.debugIpc === true)
            root.sent = root.sent.concat(["brightness set " + id + " " + percent + "%"]);
        if (bright.running) {
            root.brightnessQueued = command;
            root.brightnessQueuedId = id;
            return;
        }
        bright.deviceId = id;
        bright.command = command;
        bright.running = true;
    }

    // brightnessLabel(id): the monitor a brightness device belongs to, by
    // the name the panel shows it under.
    function brightnessLabel(id: string): string {
        const m = root.monitors.find(v => {
            const d = Model.brightnessFor(v, root.devices);
            return d !== null && d.id === id;
        });
        return m ? I18n.tr(m.label) : id;
    }

    // readLevels — the devices' levels again (the `list` pattern: a read
    // asked for during one runs once more after it).
    function readLevels(): void {
        if (levels.running)
            levels.again = true;
        else
            levels.running = true;
    }

    Process {
        id: list

        property bool again: false

        running: true
        command: [root.binDir + "/haseen-hardware-monitor", "list"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                root.info = Model.parseList(text);
                root.loaded = true;
            }
        }
        onExited: code => {
            if (code !== 0 && !root.loaded)
                root.error = I18n.tr("Hyprland did not list the monitors.");
            if (again) {
                again = false;
                running = true;
            }
        }
    }

    // Once per open: a DDC read takes a moment per monitor, so the panel
    // shows the rest first and the slider when the levels come in.
    // And again after a refused write, so the slider shows the level the
    // device kept.
    Process {
        id: levels

        property bool again: false

        running: true
        command: [root.binDir + "/haseen-brightness", "list"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.devices = Model.parseBrightness(text)
        }
        onExited: {
            if (again) {
                again = false;
                running = true;
            }
        }
    }

    // A refused write (a DDC monitor asleep or with DDC/CI off, no ddcutil,
    // the write lock timing out) puts the slider back and says so, as the
    // display panel does (plan 231). A newer value waiting replaces it.
    Process {
        id: bright

        property string deviceId: ""

        onExited: code => {
            if (root.brightnessQueued) {
                command = root.brightnessQueued;
                deviceId = root.brightnessQueuedId;
                root.brightnessQueued = null;
                running = true;
                return;
            }
            if (code !== 0) {
                root.brightnessRefused = I18n.tr("%1 did not accept the change", root.brightnessLabel(deviceId));
                root.error = root.brightnessRefused;
                root.readLevels();
            } else if (root.brightnessRefused !== "") {
                if (root.error === root.brightnessRefused)
                    root.error = "";
                root.brightnessRefused = "";
            }
        }
    }

    Process {
        id: act

        stderr: StdioCollector {
            id: actErr

            waitForEnd: true
        }
        onExited: code => {
            if (code !== 0) {
                const lines = actErr.text.trim().split("\n");
                root.error = (lines[lines.length - 1] || I18n.tr("The change did not apply.")).replace(/^Error: /, "");
            }
            // hyprctl answers before the monitor has settled; read it a
            // moment later, as the original did.
            settle.restart();
        }
    }

    // haseen:ui-timeout
    Timer {
        id: settle

        repeat: false
        interval: 200
        onTriggered: root.refresh()
    }

    Connections {
        target: Hyprland

        function onRawEvent(event: var): void {
            if (["monitoradded", "monitoraddedv2", "monitorremoved", "monitorremovedv2", "configreloaded"].indexOf(event.name) >= 0)
                root.refresh();
        }
    }

    // Test hook (settings.debugIpc): read the panel's view and act as a
    // click or a drop would.
    IpcHandler {
        target: "haseen.monitor-settings"
        enabled: root.settings.debugIpc === true

        function state(): string {
            const m = root.shown;
            return JSON.stringify({
                loaded: root.loaded,
                shown: m ? m.name : "",
                monitors: root.monitors.map(v => ({ name: v.name, identity: v.identity, label: v.label, disabled: v.disabled })),
                resolutions: m ? Model.resolutionOptions(m.modes, m.width, m.height).map(Model.resolutionLabel) : [],
                rates: m ? Model.refreshOptions(m.modes, m.width, m.height).map(r => r.rate) : [],
                scales: m ? Model.scalesFor(m.width, m.height) : [],
                brightness: Model.brightnessFor(m, root.devices),
                mirror: root.info.mirror,
                canMirror: root.canMirror,
                cursor: root.cursorCurrent,
                sent: root.sent,
                busy: root.busy,
                error: root.error
            });
        }

        function act(argv: string): string {
            return root.run(JSON.parse(argv)) ? "ok" : "busy";
        }

        function select(name: string): string {
            root.selectedName = name;
            return root.shown ? root.shown.name : "";
        }

        function drop(name: string, x: int, y: int): string {
            const layout = Model.dropDisplay(Model.rects(root.monitors), name, x, y, 0);
            if (!layout)
                return "no place for " + name;
            root.arrange(layout);
            return Model.layoutArgs(layout).join(" ");
        }
    }

    Item {
        width: parent.width
        height: Theme.fontSize * 2.2

        Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.tr("Monitors")
            color: Theme.accent
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.title
        }

        Pill {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.tr("Brightness")
            onClicked: Quickshell.execDetached(["qs", "ipc", "--pid", String(Quickshell.processId), "call", "panel", "toggle", "haseen.display"])
        }
    }

    Text {
        width: parent.width
        visible: !root.loaded && root.error === ""
        text: I18n.tr("Reading the monitors…")
        color: root.subtle
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.body
    }

    PillRow {
        width: parent.width
        visible: root.monitors.length > 1
        title: I18n.tr("Monitor")
        options: root.pickerOptions
        current: root.shown ? root.shown.name : ""
        cursorIndex: root.rowCursorIndex("monitor")
        onPointed: index => root.pointAt("monitor", index)
        onPicked: value => root.selectedName = value
    }

    Arrangement {
        width: parent.width
        visible: root.active.length > 1 && !root.info.mirror
        monitors: root.monitors
        selected: root.shown ? root.shown.name : ""
        busy: root.busy
        onPicked: name => root.selectedName = name
        onArranged: layout => root.arrange(layout)
    }

    PillRow {
        width: parent.width
        visible: root.canMirror
        title: I18n.tr("Laptop display")
        options: [
            { value: "extend", label: I18n.tr("Extend") },
            { value: "mirror", label: I18n.tr("Mirror") }
        ]
        current: root.info.mirror ? "mirror" : "extend"
        busy: root.busy
        cursorIndex: root.rowCursorIndex("mirror")
        onPointed: index => root.pointAt("mirror", index)
        onPicked: value => root.run(["hardware", "mirror-display", value === "mirror" ? "on" : "off"])
    }

    Loader {
        id: cardLoader

        width: parent.width
        active: root.shown !== null

        sourceComponent: MonitorCard {
            width: root.width
            monitor: root.shown
            busy: root.busy
            mirroring: root.info.mirror
            canTurnOff: root.active.length > 1
            device: Model.brightnessFor(root.shown, root.devices)
            cursorRow: root.cursorActive ? root.cursorRow : ""
            cursorIndex: root.cursorIndex
            onRequest: argv => root.run(argv)
            onBrightness: (id, percent) => root.setBrightness(id, percent)
            onPointed: (row, index) => root.pointAt(row, index)
        }
    }

    PillRow {
        width: parent.width
        visible: root.loaded
        title: I18n.tr("Cursor size")
        options: root.cursorOptions
        current: root.cursorCurrent
        busy: root.busy
        cursorIndex: root.rowCursorIndex("cursor")
        onPointed: index => root.pointAt("cursor", index)
        onPicked: value => root.run(["hardware", "monitor", "cursor", String(Model.cursorLogical(value, root.focused ? root.focused.scale : 1))])
    }

    Text {
        width: parent.width
        visible: root.error !== ""
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        text: root.error
        color: Theme.urgent
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.bodySmall
    }
}
