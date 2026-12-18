import QtQuick
import Quickshell.Hyprland
import qs.Haseen
import qs.Haseen.Widgets

// The hidden-windows mark (plan 304): while this bar's monitor shows the
// desktop, an eye with a stroke through it and the number of windows that
// wait; a click brings them back where they were. Nothing otherwise, and no
// room taken: a mark that is always there would be clutter (AGENTS.md).
// Needs the haseen.show-desktop service (it must be listed in `services`).
BarButton {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    property var service: {
        const entry = Plugins.roles["show-desktop"];
        return entry && entry.id === root.pluginId ? entry.instance : null;
    }
    readonly property var monitor: screen ? Hyprland.monitorFor(screen) : null
    readonly property int count: service ? service.hiddenCount(monitor) : 0
    readonly property bool shown: !!service && service.cfg.indicator && service.hiddenOn(monitor)

    visible: shown
    implicitWidth: shown ? contentWidth : 0
    glyph: "\u{F0209}"
    text: count > 0 ? String(count) : ""
    color: Theme.accent
    onClicked: if (service)
        service.restore(root.screen)

    HoverHandler {
        id: hover
    }

    BarTooltip {
        target: root
        shown: hover.hovered && root.visible
        text: I18n.tn("%1 hidden window · click to bring it back", "%1 hidden windows · click to bring them back", root.count)
    }
}
