import QtQuick
import Quickshell
import qs.Haseen
import qs.Haseen.Widgets

// The bar indicator. Adapted from omapager (https://github.com/njpatel/omapager,
// MIT, Copyright (c) 2026 Neil Jagdish Patel).
//
// It takes a slot only while something is being kept from you - Do Not
// Disturb, everything snoozed, one source snoozed, notifications held back
// unread (their count sits beside the bell), notifications held while the
// screen is shared or recorded (plan 300; the bell-off, with the reason on
// hover) - or while a detected screen share is waiting for a snooze decision
// (`alwaysShow` keeps it). A bell that
// is always there, always showing nothing, is clutter.
//
// Left click opens the panel; right click silences, or lets everything back
// through when something is quiet (the owner's luna patch, kept).
//
// Hovering names what keeps the bell showing, one line each, in the panel's
// words where it has them (plan 207, after Omarchy 4.6's indicator tooltips).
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
    readonly property bool silenced: Flags.dnd
    // A share or a recording holds notifications (plan 300): shown as DND is,
    // with the reason in the tooltip; DND itself is untouched.
    readonly property bool held: service ? service.sharingHold : false
    readonly property string heldReason: service ? service.sharingHoldReason : ""
    readonly property int snoozeRevision: service ? service.snoozeRevision : 0
    readonly property bool globalSnoozed: {
        snoozeRevision;
        return service ? service.globalSnoozeUntil > 0 : false;
    }
    readonly property int snoozedSources: {
        snoozeRevision;
        return service ? service.snoozeCount : 0;
    }
    readonly property bool quiet: silenced || globalSnoozed || held
    readonly property bool hasState: quiet || snoozedSources > 0
    readonly property bool sharingOfferPending: service ? service.sharingOfferPending : false
    readonly property int recentCount: {
        if (!service)
            return 0;
        service.recentRevision;
        return service.recentForPanel(service.recentCount).length;
    }
    // Held Back: notifications quiet kept off screen and not yet seen. They
    // stay held after the quiet ends, listed in the panel, until it clears
    // them (plan 244).
    readonly property int heldCount: service ? service.heldRows.length : 0
    readonly property bool revealed: hasState || heldCount > 0 || sharingOfferPending || settings.alwaysShow === true
    readonly property string tooltip: {
        const lines = [];
        if (sharingOfferPending)
            lines.push(I18n.tr("Snooze notifications?"));
        if (held)
            lines.push(heldReason === "recording" ? I18n.tr("Notifications held while recording the screen") : I18n.tr("Notifications held while sharing the screen"));
        if (silenced)
            lines.push(I18n.tr("Do Not Disturb on"));
        else if (globalSnoozed)
            lines.push(I18n.tr("Notifications snoozed"));
        if (snoozedSources > 0)
            lines.push(I18n.tn("%1 source snoozed", "%1 sources snoozed", snoozedSources));
        if (heldCount > 0)
            lines.push(I18n.tn("%1 notification held back", "%1 notifications held back", heldCount));
        return lines.join("\n");
    }

    visible: revealed
    implicitWidth: visible ? contentWidth : 0
    // nf-md-monitor-share for a sharing offer, bell-off for silenced,
    // bell-sleep for snoozed, a plain bell otherwise. The glyph alone tells
    // silenced and snoozed apart, in the bar's color; a sharing offer waits
    // on an answer and takes the bar's active color, as Omarchy colors a
    // state that wants attention (plan 220).
    glyph: sharingOfferPending ? "\u{f1483}" : (silenced || held) ? "\u{f009b}" : (globalSnoozed || snoozedSources > 0) ? "\u{f00a0}" : "\u{f009a}"
    color: sharingOfferPending ? Theme.bar.active : Theme.barForeground
    text: heldCount > 0 ? String(heldCount) : ""
    // The resting bell is dim only while Recent and Held Back are empty.
    opacity: hasState || heldCount > 0 || sharingOfferPending || recentCount > 0 ? 1 : 0.6

    onClicked: button => {
        if (button === Qt.RightButton && !sharingOfferPending) {
            if (quiet) {
                Flags.set("dnd", false);
                if (service) {
                    service.unsnooze(service.globalKey);
                    service.releaseSharingHold();
                }
            } else {
                Flags.set("dnd", true);
            }
            return;
        }
        Quickshell.execDetached(["qs", "ipc", "--pid", String(Quickshell.processId), "call", "panel", "toggle", root.pluginId]);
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
