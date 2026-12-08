import QtQuick
import Quickshell
import qs.Haseen
import qs.Haseen.Widgets

// The Todoist mark in the bar, with the task count beside it when the bar
// count is on (the panel's Settings). Dimmed and without a count while no
// token is set or the API rejected it. Left click toggles the panel, middle
// click refreshes. State comes from the haseen.todoist service (role
// `todoist`); hidden until it runs.
//
// Adapted from BarWidget.qml and TodoistIcon.qml in omarchy-todoist (MIT,
// Copyright (c) 2026 aryan-techie), as the owner's fork t1nk33r.todoist
// 1.14.0; see LICENSE and UPSTREAM.md beside this file. haseen changes: a
// BarButton on Theme tokens, the state read from the service. While a count
// shows, the cell keeps the width of a three-digit count, so it (and the
// panel placed under it) does not move as the count gains or loses a digit
// (upstream ed25e87, plan 228).
BarButton {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property var service: {
        const entry = Plugins.roles.todoist;
        return entry && entry.id === root.pluginId ? entry.instance : null;
    }
    readonly property bool connected: !!service && service.hasToken && !service.tokenInvalid

    // md-format_list_checks, as upstream's mark.
    glyph: service ? "\u{f0756}" : ""
    text: connected && service.barCountMode !== "hide" ? String(service.barCountValue) + (service.barCountTruncated ? "+" : "") : ""
    color: Theme.barForeground
    opacity: connected ? 1 : 0.6
    visible: service !== null
    implicitWidth: !visible ? 0 : inBar && !vertical && text !== "" ? Math.max(contentWidth, slotSize + Math.round(countReserve.width + labelGap)) : contentWidth

    TextMetrics {
        id: countReserve

        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.body
        text: "999"
    }

    onClicked: button => {
        if (button === Qt.MiddleButton)
            root.service.userRefresh();
        else
            Quickshell.execDetached(["qs", "ipc", "--pid", String(Quickshell.processId), "call", "panel", "toggle", root.pluginId]);
    }
}
