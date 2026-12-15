import QtQuick
import qs.Haseen
import qs.Haseen.Widgets

// Do-not-disturb indicator: a crossed-out bell while the `dnd` flag is set
// (`haseen toggle dnd`, the panel button, `notifications toggleDnd`) or while
// a screen share or recording holds notifications (plan 300; the reason on
// hover), nothing otherwise. A click lets notifications through again.
BarButton {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property var service: {
        const entry = Plugins.roles.notifications;
        return entry && entry.id === root.pluginId ? entry.instance : null;
    }
    readonly property bool held: service !== null && service.sharingHold
    readonly property string tooltip: {
        const lines = [];
        if (Flags.dnd)
            lines.push(I18n.tr("Do Not Disturb on"));
        if (held)
            lines.push(service.sharingHoldReason === "recording" ? I18n.tr("Notifications held while recording the screen") : I18n.tr("Notifications held while sharing the screen"));
        return lines.join("\n");
    }

    visible: Flags.dnd || held
    implicitWidth: visible ? contentWidth : 0
    glyph: "\u{F009B}"
    onClicked: {
        Flags.set("dnd", false);
        if (service)
            service.releaseSharingHold();
    }

    HoverHandler {
        id: hover
    }

    BarTooltip {
        target: root
        shown: hover.hovered && root.visible
        text: root.tooltip
    }
}
