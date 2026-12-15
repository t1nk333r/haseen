import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Notifications
import Quickshell.Wayland
import qs.Haseen

// haseen.notifications: the org.freedesktop.Notifications server.
// New notifications pop up in the bar's corner (at most maxPopups) and stay
// in memory for the panel until dismissed; nothing is written to disk. The
// corner follows the bar (plan 157): top-right, newest on top, beside a top or
// right bar; top-left beside a left bar; bottom-right above a bottom bar,
// newest against the bar, so the stack grows upwards.
// Do-not-disturb keeps everything but critical out of the popups. Its state
// is the `dnd` flag (qs.Haseen Flags), so `haseen toggle dnd`, the panel,
// the bar indicator and `notifications toggleDnd` all agree.
// While the screen is shared or recorded, notifications are held as under
// DND (plan 300, the holdWhileSharing setting) without touching the flag.
//
// Only one process can own the D-Bus name. While another daemon (DMS,
// omarchy-shell, mako) holds it, Quickshell logs the failure and this service
// just never receives anything; the rest of the shell is unaffected.
//
// Fallback only: haseen.pager is the default daemon. While haseen.pager is
// listed in `services` (enabled and valid) this service creates no server and
// gives up the `notifications` role, so the two never claim the name at once.
Scope {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    // Omarchy's timeouts (notifications/Service.qml:158-168; plan 221): low
    // 5 s, normal 8 s (the timeout setting), critical never.
    readonly property int defaultTimeout: _int(settings.timeout, 8000, 1000)
    readonly property int lowTimeout: Math.min(5000, defaultTimeout)
    readonly property int maxTimeout: 30000
    readonly property int maxPopups: Math.min(_int(settings.maxPopups, 3, 1), 3)
    readonly property int historySize: _int(settings.historySize, 50, 1)
    // Omarchy's card is space(380) wide (notifications/Service.qml:75).
    readonly property int popupWidth: Theme.space(_int(settings.width, 380, 200))
    // When each notification arrived, by id, for the time on its card.
    property var arrivals: ({})

    readonly property bool dnd: Flags.dnd
    readonly property bool holdWhileSharing: settings.holdWhileSharing !== false

    // Portal shares (PipeWire events) and haseen's own recording hold
    // notifications; DND is left exactly as it was (plan 300).
    ScreenShareWatch {
        id: shares

        watching: root.holdWhileSharing
    }

    ShareHold {
        id: shareHold

        enabled: root.holdWhileSharing
        sharing: shares.active
        recording: Flags.recording
        dnd: root.dnd
    }

    readonly property bool sharingHold: shareHold.holding
    readonly property string sharingHoldReason: shareHold.reason
    readonly property bool silencedNow: dnd || sharingHold

    function releaseSharingHold(): void {
        shareHold.letThrough();
    }
    readonly property bool atBottom: Config.barPosition === "bottom"
    readonly property bool atLeft: Config.barPosition === "left"
    // Notification objects shown as popups, newest first.
    property var popups: []
    // Every tracked notification, oldest first (the panel reverses it).
    readonly property var history: serverHost.object ? serverHost.object.trackedNotifications.values : []
    readonly property bool superseded: Config.services.indexOf("haseen.pager") >= 0 && Config.isEnabled("haseen.pager") && Plugins.componentUrl("haseen.pager", "service") !== ""

    // ServiceHost registers the role after creating this object: drop it
    // whenever it lands here while superseded (haseen.pager reclaims it), and
    // take it back once haseen.pager leaves `services`.
    function _syncRole(): void {
        if (superseded)
            Plugins.unregisterRole("notifications", root);
        else if (!Plugins.roles.notifications && pluginId !== "" && Config.services.indexOf(pluginId) >= 0 && Config.isEnabled(pluginId))
            Plugins.registerRole("notifications", pluginId, root);
    }

    onSupersededChanged: Qt.callLater(_syncRole)
    Component.onCompleted: Qt.callLater(_syncRole)

    Connections {
        target: Plugins
        function onRolesChanged() {
            Qt.callLater(root._syncRole);
        }
    }

    function _int(v: var, fallback: int, min: int): int {
        return (typeof v === "number" && isFinite(v) && v >= min) ? Math.round(v) : fallback;
    }

    // While a share holds notifications the DND key lets them through, as
    // the bell shows quiet either way (plan 300).
    function toggleDnd(): void {
        if (sharingHold && !dnd)
            releaseSharingHold();
        else
            Flags.set("dnd", !dnd);
    }

    onSilencedNowChanged: {
        if (silencedNow)
            popups = popups.filter(n => n.urgency === NotificationUrgency.Critical);
    }

    function clear(): void {
        popups = [];
        for (const n of root.history.slice())
            n.dismiss();
    }

    function dismiss(n: var): void {
        n.dismiss();
    }

    // The popup timed out or was clicked away; the notification stays in the
    // panel unless the sender marked it transient.
    function hidePopup(n: var): void {
        popups = popups.filter(p => p !== n);
        if (n.transient)
            n.expire();
    }

    // 0 means "stay until dismissed": a critical or resident notification.
    // expireTimeout is in seconds. A sender's own timeout counts, but never
    // shorter than its urgency's and never past 30 s; none (0, or the
    // negative "server default") gets its urgency's, as in Omarchy.
    function timeoutFor(n: var): int {
        if (n.urgency === NotificationUrgency.Critical || n.resident)
            return 0;
        const base = n.urgency === NotificationUrgency.Low ? lowTimeout : defaultTimeout;
        if (n.expireTimeout > 0)
            return Math.min(maxTimeout, Math.max(base, Math.round(n.expireTimeout * 1000)));
        return base;
    }

    function invokeDefault(n: var): void {
        for (let i = 0; i < n.actions.length; i++) {
            if (n.actions[i].identifier === "default") {
                n.actions[i].invoke();
                return;
            }
        }
        hidePopup(n);
    }

    function _trimHistory(): void {
        const all = root.history;
        for (let i = 0; i < all.length - historySize; i++)
            all[i].dismiss();
    }

    function _forget(n: var): void {
        if (popups.indexOf(n) >= 0)
            popups = popups.filter(p => p !== n);
        if (arrivals[n.id] !== undefined) {
            const rest = Object.assign({}, arrivals);
            delete rest[n.id];
            arrivals = rest;
        }
    }

    function focusedScreen(): var {
        const mon = Hyprland.focusedMonitor;
        const screens = Quickshell.screens;
        for (let i = 0; i < screens.length; i++)
            if (mon && screens[i].name === mon.name)
                return screens[i];
        return screens.length > 0 ? screens[0] : null;
    }

    // The server exists only while this service is the daemon (an Instantiator,
    // not a LazyLoader: those are kept for windows here).
    Instantiator {
        id: serverHost

        model: root.superseded ? 0 : 1

        delegate: NotificationServer {
            actionsSupported: true
            bodySupported: true
            // Plain text only: StyledText would fetch <img> sources from senders.
            bodyMarkupSupported: false
            bodyHyperlinksSupported: false
            imageSupported: true
            persistenceSupported: false

            onNotification: n => {
                n.tracked = true;
                const seen = Object.assign({}, root.arrivals);
                seen[n.id] = Date.now();
                root.arrivals = seen;
                n.closed.connect(() => root._forget(n));
                Qt.callLater(root._trimHistory);
                if (root.silencedNow && n.urgency !== NotificationUrgency.Critical) {
                    if (n.transient)
                        n.expire();
                    return;
                }
                const next = [n].concat(root.popups.filter(p => p !== n));
                for (const old of next.slice(root.maxPopups))
                    if (old.transient)
                        old.expire();
                root.popups = next.slice(0, root.maxPopups);
            }
        }
    }

    // The window exists only while a popup is visible.
    LazyLoader {
        active: root.popups.length > 0

        PanelWindow {
            screen: root.focusedScreen()
            anchors {
                top: !root.atBottom
                bottom: root.atBottom
                left: root.atLeft
                right: !root.atLeft
            }
            // Omarchy's margins: Style.gapsOut from the screen edge and the
            // bar (notifications/Delivery.js:87-100).
            margins {
                top: Theme.gapsOut
                bottom: Theme.gapsOut
                left: Theme.gapsOut
                right: Theme.gapsOut
            }
            exclusiveZone: 0
            implicitWidth: root.popupWidth
            implicitHeight: Math.max(column.implicitHeight, 1)
            color: "transparent"
            WlrLayershell.namespace: "haseen-notifications"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            Column {
                id: column

                width: parent.width
                spacing: Theme.gap
                // Its own layer surface, not a PanelPopup: mirror the cards
                // here in a right-to-left language (plan 109).
                LayoutMirroring.enabled: I18n.rightToLeft
                LayoutMirroring.childrenInherit: true

                Repeater {
                    // ScriptModel diffs by identity: a new popup does not
                    // recreate (and restart the timers of) the others. The
                    // newest is the card nearest the bar.
                    model: ScriptModel {
                        values: root.atBottom ? root.popups.slice().reverse() : root.popups
                    }

                    delegate: NotificationCard {
                        required property var modelData

                        notification: modelData
                        width: column.width
                        popup: true
                        arrived: root.arrivals[modelData.id] || 0
                        timeout: root.timeoutFor(modelData)
                        onExpired: root.hidePopup(modelData)
                        onActivated: root.invokeDefault(modelData)
                        onCloseClicked: root.dismiss(modelData)
                    }
                }
            }
        }
    }
}
