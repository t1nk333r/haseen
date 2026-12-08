// Hero and slider sections drawn as Omarchy's monitor panel
// (shell/plugins/panels/monitor/Panel.qml, v4.6.0-rc2). MIT, Copyright (c)
// David Heinemeier Hansson.
// haseen: own devices and writes (haseen brightness), haseen widgets and
// theme tokens.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen
import qs.Haseen.Widgets
import "Model.js" as Model

// haseen.display panel (plan 077): a brightness slider per laptop backlight,
// keyboard backlight and DDC/CI monitor, and the night light when
// haseen.nightlight runs. `haseen brightness list` runs once when the panel
// opens, sysfs devices and DDC monitors apart, so the slow DDC probe never
// holds back the backlight. After that, backlight and keyboard values follow
// an inotify watch (FileView) on the file the list names, so keys and other
// tools move the sliders too; DDC values are read on open only. Every change
// goes through `haseen brightness set ID N%`, one at a time, the latest
// waiting one replacing older ones. A write the device refuses puts its
// slider back where it was and says so under the row. Rows are keyed by
// device id, so the DDC list landing late keeps the backlight row (and a
// drag on it). The panel takes the keyboard when it opens (plan 245), as
// Omarchy's does: the first key shows a cursor on the first row, Up/Down or
// k/j move it over the sliders and the night light, Left/Right or h/l step
// a slider 5 % (a keyboard backlight one level), and Enter or Space flips
// the night light. The pointer on a row takes the cursor too, so one row is
// lit at a time. Off by default; open it with
// `haseen shell ipc panel toggle haseen.display` or Setup › Display.
Column {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    // bin/ next to share/haseen, so a checkout runs its own commands.
    readonly property string binDir: Paths.haseenPath.replace(/\/share\/haseen\/?$/, "") + "/bin"

    property var sysfsDevices: []
    property var ddcDevices: []
    property bool sysfsDone: false
    property bool ddcDone: false
    readonly property var devices: Model.merge(sysfsDevices, ddcDevices)
    // Raw values seen since the panel opened, by id: watches and DDC writes.
    property var live: ({})
    // Writes waiting for the running one, one per device (Model.enqueue).
    property var pending: []
    // True from a write's start until the queue is empty; the process alone
    // is not running for a moment between two writes.
    property bool busy: false
    // Values each device last took, by id, for a refused write to go back
    // to; the list's value until a write lands.
    property var confirmed: ({})
    // A refused write's message, by id, until the next write lands. English,
    // as the debugIpc hook reads it; the row shows its translation (plan 109).
    property var errors: ({})
    // The writes run, for the debugIpc test hook only.
    property var sent: []
    // The keyboard cursor (plan 245): its row, the night light after the
    // sliders, and whether a key or the pointer has shown it yet.
    property int cursor: -1
    property bool cursorActive: false
    readonly property int rows: devices.length + (nightlightShown ? 1 : 0)
    // The percent a key last asked for, by id, until its writes have landed:
    // keys come faster than a write and its watch, and each steps from the
    // one before.
    property var stepping: ({})
    readonly property color subtle: Qt.darker(Theme.foreground, 1.5)

    readonly property bool nightlightShown: Plugins.componentUrl("haseen.nightlight", "service") !== "" && Config.isListed("haseen.nightlight") && Config.isEnabled("haseen.nightlight")

    // Omarchy's monitor card is 380 px, its sections 14 px apart
    // (monitor/Panel.qml:854,906).
    width: Theme.panelWidth(380)
    spacing: Theme.space(14)
    focus: true

    Component.onCompleted: forceActiveFocus()
    onRowsChanged: if (cursor >= rows)
        cursor = Model.cursorStep(cursor, 0, rows)
    Keys.onPressed: event => event.accepted = key(event.key, event.text)

    // The pointer on row `i`: the cursor goes there.
    function pointAt(i: int): void {
        cursorActive = true;
        cursor = i;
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
        if (!cursorActive || cursor < 0) {
            pointAt(Model.cursorStep(-1, 0, rows));
            return true;
        }
        if (down || up) {
            cursor = Model.cursorStep(cursor, down ? 1 : -1, rows);
        } else if (cursor < devices.length) {
            if (right || left)
                step(devices[cursor], right ? 1 : -1);
        } else if (enter) {
            Flags.set("nightlight", !Flags.nightlight);
        }
        return true;
    }

    function step(device: var, delta: int): void {
        const from = stepping[device.id] !== undefined ? Model.valueFor(device, stepping[device.id]) : valueOf(device);
        const pct = Model.stepPercent(from, device.max, delta);
        stepping = setEntry(stepping, device.id, pct);
        send(device, pct);
    }

    function noteValue(id: string, value: int): void {
        if (value < 0 || live[id] === value)
            return;
        const next = Object.assign({}, live);
        next[id] = value;
        live = next;
    }

    function valueOf(device: var): int {
        return live[device.id] !== undefined ? live[device.id] : device.value;
    }

    function send(device: var, pct: int): void {
        const command = [binDir + "/haseen-brightness"].concat(Model.setArgs(device.id, pct));
        // No watch tells a DDC monitor's value: show what was asked for.
        if (!device.watch)
            noteValue(device.id, Model.valueFor(device, pct));
        if (busy) {
            pending = Model.enqueue(pending, device.id, command);
            return;
        }
        run(command);
    }

    function run(command: var): void {
        busy = true;
        if (settings.debugIpc === true)
            sent = sent.concat([command.slice(1).join(" ")]);
        setProc.deviceId = command[2];
        setProc.percent = parseInt(command[3], 10);
        setProc.command = command;
        setProc.running = true;
    }

    function setEntry(map: var, id: string, value: var): var {
        const next = Object.assign({}, map);
        if (value === undefined)
            delete next[id];
        else
            next[id] = value;
        return next;
    }

    // The write for `id` ended. Refused: back to the value it last took
    // (a newer write waiting for it shows its own value instead), and say so.
    function landed(id: string, pct: int, ok: bool): void {
        const device = find(id);
        if (!device)
            return;
        if (!pending.some(p => p.id === id))
            stepping = setEntry(stepping, id, undefined);
        if (ok) {
            confirmed = setEntry(confirmed, id, Model.valueFor(device, pct));
            errors = setEntry(errors, id, undefined);
            return;
        }
        errors = setEntry(errors, id, device.label + " did not accept the change");
        if (!device.watch && !pending.some(p => p.id === id))
            noteValue(id, confirmed[id] !== undefined ? confirmed[id] : device.value);
    }

    function find(id: string): var {
        for (const d of devices)
            if (d.id === id)
                return d;
        return null;
    }

    Process {
        running: true
        command: [root.binDir + "/haseen-brightness", "list", "--kind", "backlight,keyboard"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.sysfsDevices = Model.parseList(text)
        }
        onExited: root.sysfsDone = true
    }

    Process {
        running: true
        command: [root.binDir + "/haseen-brightness", "list", "--kind", "ddc"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.ddcDevices = Model.parseList(text)
        }
        onExited: root.ddcDone = true
    }

    Process {
        id: setProc

        property string deviceId: ""
        property int percent: 0

        onExited: code => {
            root.landed(setProc.deviceId, setProc.percent, code === 0);
            if (root.pending.length === 0) {
                root.busy = false;
                return;
            }
            const next = root.pending[0].command;
            root.pending = root.pending.slice(1);
            Qt.callLater(() => root.run(next));
        }
    }

    // Test hook (settings.debugIpc): read the panel's view and move a slider
    // as a release would (`qs ipc call haseen.display slide ID PERCENT`).
    IpcHandler {
        target: "haseen.display"
        enabled: root.settings.debugIpc === true

        function state(): string {
            return JSON.stringify({
                devices: root.devices.map(d => ({ id: d.id, kind: d.kind, label: d.label, value: root.valueOf(d), max: d.max })),
                ddcDone: root.ddcDone,
                nightlight: root.nightlightShown,
                sent: root.sent,
                errors: root.errors
            });
        }

        function slide(id: string, percent: int): string {
            const d = root.find(id);
            if (!d)
                return "no device " + id;
            root.send(d, percent);
            return "ok";
        }
    }

    // The hero: a display glyph, the title, and what the panel is doing
    // (monitor/Panel.qml:914-1013).
    PanelHero {
        iconText: "\u{F0379}"
        title: I18n.tr("Display")
        meta: !root.ddcDone ? I18n.tr("Looking for monitors…") : root.nightlightShown && Flags.nightlight ? I18n.tr("Night light on") : ""
    }

    Repeater {
        // Keyed by id: a row is rebuilt only for a device that is new.
        model: ScriptModel {
            values: root.devices
            objectProp: "id"
        }

        // A device's section: a separator, its name upper case with the level
        // on the right, then the slider in a cursor row (:1015-1084).
        delegate: Column {
            id: row

            required property var modelData
            required property int index
            readonly property var device: modelData
            readonly property int value: root.valueOf(device)
            readonly property int shownPercent: slider.dragging ? Math.round(slider.dragValue * 100) : Model.percent(value, device.max)
            readonly property string error: root.errors[device.id] || ""

            width: root.width
            spacing: Theme.space(14)

            FileView {
                path: row.device.watch
                watchChanges: row.device.watch !== ""
                printErrors: false
                onFileChanged: reload()
                onLoaded: root.noteValue(row.device.id, Model.toInt(text()))
            }

            PanelSeparator {}

            Column {
                width: parent.width
                spacing: Theme.space(6)

                Item {
                    width: parent.width
                    implicitHeight: Math.max(header.implicitHeight, percentText.implicitHeight)

                    Text {
                        id: glyph

                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: Model.glyph(row.device.kind)
                        color: Theme.dim(Theme.foreground)
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.font.caption
                    }

                    PanelSectionHeader {
                        id: header

                        anchors.left: glyph.right
                        anchors.leftMargin: Theme.space(6)
                        anchors.right: percentText.left
                        anchors.rightMargin: Theme.space(6)
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        text: row.device.label.toUpperCase()
                    }

                    Text {
                        id: percentText

                        anchors.right: parent.right
                        anchors.rightMargin: Theme.space(6)
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: row.shownPercent + "%"
                        color: Theme.dim(Theme.foreground)
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.font.caption
                        font.bold: true
                    }
                }

                CursorSurface {
                    width: parent.width
                    height: slider.implicitHeight + Theme.spacing.controlGap
                    hasCursor: root.cursorActive && root.cursor === row.index

                    HoverHandler {
                        onHoveredChanged: if (hovered)
                            root.pointAt(row.index)
                    }

                    // Backlights send while dragged (each new level once), a
                    // DDC monitor once on release; a 3-level keyboard snaps to
                    // its levels.
                    TrackBar {
                        id: slider

                        anchors.fill: parent
                        anchors.leftMargin: Theme.space(6)
                        anchors.rightMargin: Theme.space(6)
                        live: Model.live(row.device.kind)
                        steps: row.device.max < 100 ? row.device.max : 0
                        value: Model.percent(row.value, row.device.max) / 100
                        onMoved: v => root.send(row.device, Model.fromFraction(v, row.device.max))
                    }
                }

                Text {
                    width: parent.width
                    visible: row.error !== ""
                    wrapMode: Text.WordWrap
                    textFormat: Text.PlainText
                    text: row.error !== "" ? I18n.tr("%1 did not accept the change", row.device.label) : ""
                    color: Theme.urgent
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.font.bodySmall
                }
            }
        }
    }

    Text {
        width: parent.width
        visible: text !== ""
        wrapMode: Text.WordWrap
        text: I18n.tr(Model.emptyText(root.devices.length, root.sysfsDone && root.ddcDone))
        color: root.subtle
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.bodySmall
    }

    PanelSeparator {
        visible: root.nightlightShown
    }

    // The night light: a cursor row with its switch at the end; the row
    // takes the click.
    CursorSurface {
        width: parent.width
        height: nightRow.implicitHeight + Theme.spacing.md
        visible: root.nightlightShown
        hasCursor: root.cursorActive && root.cursor === root.devices.length

        Item {
            id: nightRow

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Theme.space(6)
            anchors.rightMargin: Theme.space(6)
            implicitHeight: nightSwitch.implicitHeight

            Text {
                id: nightGlyph

                width: Theme.space(22)
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: "\u{F186}"
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.title
            }

            Text {
                anchors.left: nightGlyph.right
                anchors.leftMargin: Theme.space(8)
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: I18n.tr("Night light")
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.body
                font.bold: Flags.nightlight
            }

            // The state only: the row's MouseArea above it takes the click.
            PanelSwitch {
                id: nightSwitch

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                interactive: false
                hasCursor: root.cursorActive && root.cursor === root.devices.length
                checked: Flags.nightlight
            }
        }

        MouseArea {
            id: nightMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onContainsMouseChanged: if (containsMouse)
                root.pointAt(root.devices.length)
            onClicked: Flags.set("nightlight", !Flags.nightlight)
        }
    }
}
