import QtQuick
import Quickshell
import Quickshell.Bluetooth
import qs.Haseen
import qs.Haseen.Widgets

// Bluetooth state from BlueZ over D-Bus (Quickshell.Bluetooth): property
// change signals only, no polling. Takes no room without an adapter. Click
// opens the haseen.bluetooth panel. Off keeps the bar colour and shows
// Omarchy's crossed glyph (shell/plugins/panels/bluetooth/Panel.qml:58-63,
// v4.6.0-rc2; MIT, Copyright (c) David Heinemeier Hansson; plan 220).
BarButton {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool on: adapter !== null && adapter.enabled
    readonly property var connected: adapter ? adapter.devices.values.filter(d => d.connected) : []

    glyph: !on ? "\u{F00B2}" : connected.length > 0 ? "\u{F00B1}" : "\u{F00AF}"
    text: settings.showName === true && connected.length > 0 ? (connected[0].name || connected[0].deviceName) : ""
    // A long device name is elided rather than widening the bar.
    maxTextWidth: Theme.fontSize * 10
    implicitWidth: adapter ? contentWidth : 0

    // Left click opens the panel; right click toggles power (the owner's
    // tailscale widget convention, Omarchy's Panel.qml:638-661) through the
    // rfkill helper: BlueZ refuses Powered while rfkill blocks the radio,
    // which is how the helper and an airplane key turn it off (plan 230).
    onClicked: button => {
        if (button === Qt.RightButton) {
            if (adapter)
                Quickshell.execDetached([Paths.haseenPath + "/omarchy/bin/omarchy-bluetooth-power", root.on ? "off" : "on"]);
            return;
        }
        Quickshell.execDetached(["qs", "ipc", "--pid", String(Quickshell.processId), "call", "panel", "toggle", root.pluginId]);
    }
}
