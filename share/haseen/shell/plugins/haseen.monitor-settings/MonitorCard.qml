import QtQuick
import qs.Haseen
import qs.Haseen.Widgets
import "Model.js" as Model

// The monitor the haseen.monitor-settings panel shows: its friendly name and
// what it is ("3440×1440 · 165 Hz · 109 ppi"), an on/off pill, then for an
// enabled monitor its brightness, resolution, refresh rate, scale and
// rotation. A change is a request(argv) for `haseen hardware monitor` (or
// `haseen hardware laptop-display` for the built-in panel), a brightness one
// a brightness(id, percent); the panel runs them. Adapted from the Displays
// and Refresh rate sections of juliusmork-sys's Monitor Settings Extender
// (MIT, Copyright (c) 2026 Julius Getz Mørk); one monitor at a time, its own
// brightness and the resolution row follow Omarchy 4.6's display panel
// (shell/plugins/panels/monitor/Panel.qml@v4.6.0-rc2, MIT, Copyright (c)
// David Heinemeier Hansson). The panel's keyboard cursor (plan 245) sits on
// row `cursorRow` ("" when it is elsewhere), pill `cursorIndex`; the card
// lists its rows in cursorRows and acts for the panel's keys in activate()
// and step(), as a click and a drag would.
Column {
    id: card

    required property var monitor
    property bool busy: false
    // False for the last enabled monitor: it cannot be turned off.
    property bool canTurnOff: true
    property bool mirroring: false
    // Its backlight or DDC device ({ id, kind, percent }), or null.
    property var device: null
    property string cursorRow: ""
    property int cursorIndex: -1

    signal request(var argv)
    signal brightness(string id, int percent)
    // The pointer on row `row`, pill `index`: the cursor follows.
    signal pointed(string row, int index)

    readonly property bool settable: !monitor.disabled && !mirroring
    readonly property var resolutions: Model.resolutionOptions(monitor.modes, monitor.width, monitor.height)
    readonly property var rates: Model.refreshOptions(monitor.modes, monitor.width, monitor.height)
    readonly property var scales: Model.scalesFor(monitor.width, monitor.height)
    readonly property color subtle: Theme.subtle(Theme.surface)
    readonly property bool canPower: monitor.disabled || (canTurnOff && !mirroring)
    readonly property string currentResolution: monitor.width + "x" + monitor.height
    readonly property real currentRate: Model.nearest(rates.map(r => r.rate), monitor.refreshRate)
    readonly property real currentScale: Model.nearest(scales, monitor.scale)
    // The card's rows for the panel's cursor (Model.cursorRows), top to
    // bottom, shown as the rows below are.
    readonly property var cursorRows: [
        { id: "power", visible: true, values: ["power"], current: null },
        { id: "brightness", visible: !monitor.disabled && device !== null, values: null },
        { id: "resolution", visible: settable && resolutions.length > 1, values: resolutions, current: currentResolution },
        { id: "refresh", visible: settable && rates.length > 1, values: rates.map(r => r.rate), current: currentRate },
        { id: "scale", visible: settable && scales.length > 0, values: scales, current: currentScale },
        { id: "rotation", visible: settable, values: Model.ROTATIONS.map(r => r.value), current: monitor.transform }
    ]

    // The change a pick on row `row` asks for.
    function pick(row: string, value: var): void {
        const name = monitor.name;
        if (row === "power") {
            if (!canPower)
                return;
            if (monitor.internal)
                request(["hardware", "laptop-display", monitor.disabled ? "on" : "off"]);
            else
                request(["hardware", "monitor", "set", name, monitor.disabled ? "--on" : "--off"]);
        } else if (row === "resolution") {
            request(["hardware", "monitor", "set", name, "--mode", value]);
        } else if (row === "refresh") {
            request(["hardware", "monitor", "set", name, "--mode", Model.modeArg(monitor, value)]);
        } else if (row === "scale") {
            request(["hardware", "monitor", "set", name, "--scale", String(value)]);
        } else if (row === "rotation") {
            request(["hardware", "monitor", "set", name, "--transform", String(value)]);
        }
    }

    // Enter on pill `index` of row `row` (a cursorRows entry): what a click
    // on it does; the value in force asks for nothing.
    function activate(row: var, index: int): void {
        if (index < 0 || index >= row.count)
            return;
        if (row.id === "power" || row.values[index] !== row.current)
            pick(row.id, row.values[index]);
    }

    // Left (-1) or Right (+1) on the brightness: 5 %, as Omarchy's h/l.
    function step(delta: int): void {
        if (device)
            brightness(device.id, Math.max(0, Math.min(100, device.percent + delta * 5)));
    }

    spacing: Math.round(Theme.gap / 2)

    Item {
        width: card.width
        height: Math.round(Theme.fontSize * 2.2)

        Glyph {
            id: glyph

            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.fontSize * 2
            glyph: card.monitor.internal ? "\u{F0322}" : "\u{F0379}"
            color: card.monitor.focused ? Theme.accent : Theme.foreground
        }

        Column {
            anchors.left: glyph.right
            anchors.leftMargin: Theme.gap
            anchors.right: power.left
            anchors.rightMargin: Theme.gap
            anchors.verticalCenter: parent.verticalCenter

            Text {
                width: parent.width
                textFormat: Text.PlainText
                elide: Text.ElideRight
                text: I18n.tr(card.monitor.label)
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.body
            }

            Text {
                width: parent.width
                textFormat: Text.PlainText
                elide: Text.ElideRight
                text: card.monitor.disabled ? I18n.tr("%1 · off", card.monitor.name) : card.monitor.name + " · " + Model.specs(card.monitor)
                color: card.subtle
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.bodySmall
            }
        }

        Pill {
            id: power

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: card.monitor.disabled ? I18n.tr("Turn on") : I18n.tr("Turn off")
            busy: card.busy
            enabled: card.canPower
            hasCursor: card.cursorRow === "power"
            onHovered: isHovered => {
                if (isHovered)
                    card.pointed("power", 0);
            }
            onClicked: card.pick("power", null)
        }
    }

    Text {
        width: card.width
        visible: card.monitor.userRule
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        text: I18n.tr("Your ~/.config/hypr/monitors.lua (or hyprmod) also sets this monitor; that rule wins at the next reload.")
        color: Theme.warning
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.bodySmall
    }

    // A backlight sends while dragged, a DDC monitor once on release: its
    // writes are slow and some monitors drop overlapping ones.
    Column {
        width: card.width
        visible: !card.monitor.disabled && card.device !== null
        spacing: Math.round(Theme.gap / 2)

        Text {
            width: parent.width
            text: I18n.tr("Brightness")
            color: card.subtle
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.bodySmall
        }

        // The cursor's row chrome, as the display panel's slider rows.
        CursorSurface {
            width: parent.width
            height: slider.implicitHeight + Theme.spacing.controlGap
            hasCursor: card.cursorRow === "brightness"

            HoverHandler {
                onHoveredChanged: if (hovered)
                    card.pointed("brightness", -1)
            }

            TrackBar {
                id: slider

                anchors.fill: parent
                anchors.leftMargin: Theme.space(6)
                anchors.rightMargin: Theme.space(6)
                live: card.device !== null && card.device.kind !== "ddc"
                value: card.device ? card.device.percent / 100 : 0
                onMoved: v => {
                    if (card.device)
                        card.brightness(card.device.id, Math.round(v * 100));
                }
            }
        }
    }

    PillRow {
        width: card.width
        visible: card.settable && card.resolutions.length > 1
        title: I18n.tr("Resolution")
        options: card.resolutions.map(r => ({ value: r, label: Model.resolutionLabel(r) }))
        current: card.currentResolution
        busy: card.busy
        cursorIndex: card.cursorRow === "resolution" ? card.cursorIndex : -1
        onPointed: index => card.pointed("resolution", index)
        onPicked: value => card.pick("resolution", value)
    }

    PillRow {
        width: card.width
        visible: card.settable && card.rates.length > 1
        title: I18n.tr("Refresh rate")
        options: card.rates.map(r => ({ value: r.rate, label: r.label }))
        current: card.currentRate
        busy: card.busy
        cursorIndex: card.cursorRow === "refresh" ? card.cursorIndex : -1
        onPointed: index => card.pointed("refresh", index)
        onPicked: value => card.pick("refresh", value)
    }

    PillRow {
        width: card.width
        visible: card.settable && card.scales.length > 0
        title: I18n.tr("Scale")
        options: card.scales.map(s => ({ value: s, label: s + "×" }))
        current: card.currentScale
        busy: card.busy
        cursorIndex: card.cursorRow === "scale" ? card.cursorIndex : -1
        onPointed: index => card.pointed("scale", index)
        onPicked: value => card.pick("scale", value)
    }

    // `haseen hardware monitor` keeps the corner and moves the neighbours
    // around the turned footprint.
    PillRow {
        width: card.width
        visible: card.settable
        title: I18n.tr("Rotation")
        options: Model.ROTATIONS
        current: card.monitor.transform
        busy: card.busy
        cursorIndex: card.cursorRow === "rotation" ? card.cursorIndex : -1
        onPointed: index => card.pointed("rotation", index)
        onPicked: value => card.pick("rotation", value)
    }
}
