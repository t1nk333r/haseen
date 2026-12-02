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
// David Heinemeier Hansson).
Column {
    id: card

    required property var monitor
    property bool busy: false
    // False for the last enabled monitor: it cannot be turned off.
    property bool canTurnOff: true
    property bool mirroring: false
    // Its backlight or DDC device ({ id, kind, percent }), or null.
    property var device: null

    signal request(var argv)
    signal brightness(string id, int percent)

    readonly property bool settable: !monitor.disabled && !mirroring
    readonly property var resolutions: Model.resolutionOptions(monitor.modes, monitor.width, monitor.height)
    readonly property var rates: Model.refreshOptions(monitor.modes, monitor.width, monitor.height)
    readonly property var scales: Model.scalesFor(monitor.width, monitor.height)
    readonly property color subtle: Theme.subtle(Theme.surface)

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
            enabled: card.monitor.disabled || (card.canTurnOff && !card.mirroring)
            onClicked: {
                if (card.monitor.internal)
                    card.request(["hardware", "laptop-display", card.monitor.disabled ? "on" : "off"]);
                else
                    card.request(["hardware", "monitor", "set", card.monitor.name, card.monitor.disabled ? "--on" : "--off"]);
            }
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

        TrackBar {
            width: parent.width
            live: card.device !== null && card.device.kind !== "ddc"
            value: card.device ? card.device.percent / 100 : 0
            onMoved: v => {
                if (card.device)
                    card.brightness(card.device.id, Math.round(v * 100));
            }
        }
    }

    PillRow {
        width: card.width
        visible: card.settable && card.resolutions.length > 1
        title: I18n.tr("Resolution")
        options: card.resolutions.map(r => ({ value: r, label: Model.resolutionLabel(r) }))
        current: card.monitor.width + "x" + card.monitor.height
        busy: card.busy
        onPicked: value => card.request(["hardware", "monitor", "set", card.monitor.name, "--mode", value])
    }

    PillRow {
        width: card.width
        visible: card.settable && card.rates.length > 1
        title: I18n.tr("Refresh rate")
        options: card.rates.map(r => ({ value: r.rate, label: r.label }))
        current: Model.nearest(card.rates.map(r => r.rate), card.monitor.refreshRate)
        busy: card.busy
        onPicked: value => card.request(["hardware", "monitor", "set", card.monitor.name, "--mode", Model.modeArg(card.monitor, value)])
    }

    PillRow {
        width: card.width
        visible: card.settable && card.scales.length > 0
        title: I18n.tr("Scale")
        options: card.scales.map(s => ({ value: s, label: s + "×" }))
        current: Model.nearest(card.scales, card.monitor.scale)
        busy: card.busy
        onPicked: value => card.request(["hardware", "monitor", "set", card.monitor.name, "--scale", String(value)])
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
        onPicked: value => card.request(["hardware", "monitor", "set", card.monitor.name, "--transform", String(value)])
    }
}
