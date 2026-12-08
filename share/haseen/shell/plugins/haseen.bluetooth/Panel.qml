// Hero, rows and forget action adapted from Omarchy
// shell/plugins/panels/bluetooth/Panel.qml (v4.6.0-rc2). MIT, Copyright (c)
// David Heinemeier Hansson.
// haseen: own device lists on Quickshell.Bluetooth, haseen widgets and theme
// tokens; per-type device glyphs; no keyboard cursor.
import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import qs.Haseen
import qs.Haseen.Widgets

// Bluetooth panel: adapter power, paired devices (connect / disconnect,
// battery when the device reports it) and nearby devices to pair. Discovery
// runs only while this panel is open and the adapter is on.
// Pairing uses BlueZ's default agent, so devices that need a PIN typed on
// the host are not covered here. Open with
// `haseen shell ipc panel toggle haseen.bluetooth` or a bar click.
Column {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool on: adapter !== null && adapter.enabled
    readonly property var all: adapter ? adapter.devices.values : []
    readonly property var paired: all.filter(d => d.paired || d.bonded).sort((a, b) => (b.connected - a.connected) || label(a).localeCompare(label(b)))
    // Unpaired devices with a human name; BLE beacons announcing only an
    // address are noise in a pairing list.
    readonly property var nearby: all.filter(d => !d.paired && !d.bonded && hasName(d)).sort((a, b) => label(a).localeCompare(label(b))).slice(0, 12)

    function label(d: var): string {
        return String(d.name || d.deviceName || d.address || "").trim();
    }

    function hasName(d: var): bool {
        const l = String(d.name || d.deviceName || "").trim();
        return l !== "" && !/^([0-9a-f]{2}[:-]){5}[0-9a-f]{2}$/i.test(l);
    }

    function deviceGlyph(d: var): string {
        const icon = String(d.icon || "");
        if (/headset|headphone/.test(icon))
            return "\u{F02CB}";
        if (/audio|speaker/.test(icon))
            return "\u{F04C3}";
        if (/mouse/.test(icon))
            return "\u{F037D}";
        if (/keyboard/.test(icon))
            return "\u{F030C}";
        if (/gaming|joystick/.test(icon))
            return "\u{F0297}";
        if (/phone/.test(icon))
            return "\u{F011C}";
        if (/computer/.test(icon))
            return "\u{F0322}";
        return "\u{F00AF}";
    }

    // The row's second line, in the interface language.
    function status(d: var): string {
        if (d.pairing)
            return I18n.tr("Pairing…");
        switch (d.state) {
        case BluetoothDeviceState.Connecting:
            return I18n.tr("Connecting…");
        case BluetoothDeviceState.Disconnecting:
            return I18n.tr("Disconnecting…");
        case BluetoothDeviceState.Connected:
            return d.batteryAvailable ? I18n.tr("Connected · %1%", I18n.formatNumber(Math.round(d.battery * 100))) : I18n.tr("Connected");
        }
        return d.paired ? I18n.tr("Paired") : "";
    }

    readonly property int connectedCount: paired.filter(d => d.connected).length

    // Omarchy's Bluetooth card is 380 px, its sections 14 px apart
    // (bluetooth/Panel.qml:672,696).
    width: Theme.panelWidth(380)
    spacing: Theme.space(14)

    // Discovery only while open: started when the panel opens or the adapter
    // turns on, stopped when the panel closes. Explicit because a Binding
    // does not restore the old value when it is destroyed.
    onOnChanged: {
        if (on)
            adapter.discovering = true;
    }
    Component.onCompleted: {
        if (on)
            adapter.discovering = true;
    }
    Component.onDestruction: {
        if (adapter && adapter.discovering)
            adapter.discovering = false;
    }

    // Test hook (settings.debugIpc): read state without a keyboard. It has
    // no mutating functions: smoke runs must never touch real radios.
    IpcHandler {
        target: "haseen.bluetooth"
        enabled: root.settings.debugIpc === true

        function state(): string {
            return JSON.stringify({
                adapter: root.adapter ? root.adapter.name : null,
                enabled: root.on,
                discovering: root.adapter ? root.adapter.discovering : false,
                paired: root.paired.map(d => ({
                            name: root.label(d),
                            connected: d.connected,
                            battery: d.batteryAvailable ? d.battery : null
                        })),
                nearby: root.nearby.length
            });
        }
    }

    // The hero: the adapter's state as a glyph, dimmed while off, the title,
    // the state in words, and the power switch (:698-769).
    PanelHero {
        iconText: !root.on ? "\u{F00B2}" : root.connectedCount > 0 ? "\u{F00B1}" : "\u{F00AF}"
        iconOpacity: root.on ? 1.0 : 0.5
        title: I18n.tr("Bluetooth")
        meta: root.adapter === null ? "" : !root.on ? I18n.tr("Off") : root.connectedCount > 0 ? I18n.tr("Connected") : I18n.tr("On")
        trailingControl: root.adapter !== null ? powerSwitch : null
    }

    Component {
        id: powerSwitch

        PanelSwitch {
            id: sw

            // Bound to BlueZ, so it follows the adapter when it comes up; the
            // helper lifts an rfkill block first, as the bar's right click
            // does (plan 230).
            checked: root.on
            onToggled: Quickshell.execDetached([Paths.haseenPath + "/omarchy/bin/omarchy-bluetooth-power", root.on ? "off" : "on"])

            PanelToolTip {
                visible: sw.containsMouse
                text: root.on ? I18n.tr("Turn Bluetooth off") : I18n.tr("Turn Bluetooth on")
            }
        }
    }

    Text {
        width: parent.width
        visible: !root.on
        wrapMode: Text.WordWrap
        text: root.adapter === null ? I18n.tr("No Bluetooth adapter.") : root.adapter.state === BluetoothAdapterState.Blocked ? I18n.tr("Bluetooth is blocked (rfkill).") : I18n.tr("Bluetooth is off.")
        color: Qt.darker(Theme.foreground, 1.5)
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.bodySmall
    }

    // A device (DeviceRow, :894-1053): its glyph at heading size, the name over
    // its state, on the selected fill while connected. A click connects,
    // disconnects or pairs, as the tooltip says; a paired row offers Forget
    // under the pointer.
    component DeviceRow: CursorSurface {
        id: row

        required property var device
        property string action: ""
        property bool forgettable: false

        readonly property bool busy: device.pairing || device.state === BluetoothDeviceState.Connecting || device.state === BluetoothDeviceState.Disconnecting
        readonly property color stateColor: device.connected || busy ? Theme.foreground : Qt.darker(Theme.foreground, 1.5)

        signal activated

        width: root.width
        implicitHeight: content.implicitHeight + Theme.spacing.rowPaddingX
        current: device.connected
        hasCursor: mouse.containsMouse || forget.hot

        MouseArea {
            id: mouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: row.activated()
        }

        PanelToolTip {
            visible: row.action !== "" && mouse.containsMouse
            text: row.action
        }

        Item {
            id: content

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Theme.space(10)
            anchors.rightMargin: Theme.space(10)
            implicitHeight: Math.max(icon.implicitHeight, info.implicitHeight, forget.implicitHeight)

            Text {
                id: icon

                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: root.deviceGlyph(row.device)
                color: row.stateColor
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.heading
            }

            Column {
                id: info

                anchors.left: icon.right
                anchors.leftMargin: Theme.space(10)
                anchors.right: forget.visible ? forget.left : parent.right
                anchors.rightMargin: forget.visible ? Theme.space(8) : 0
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.space(1)

                Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: root.label(row.device)
                    color: Theme.foreground
                    elide: Text.ElideRight
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.font.body
                    font.bold: row.device.connected
                }

                Text {
                    width: parent.width
                    visible: text !== ""
                    textFormat: Text.PlainText
                    text: root.status(row.device)
                    color: row.stateColor
                    elide: Text.ElideRight
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.font.caption
                }
            }

            PanelActionButton {
                id: forget

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                visible: row.forgettable && (mouse.containsMouse || hot)
                iconText: "\u{F0159}"
                tooltipText: I18n.tr("Forget")
                onClicked: row.device.forget()
            }
        }
    }

    PanelSeparator {
        visible: root.on
    }

    // Paired: the caption 6 px over rows 4 px apart (:777-802).
    Column {
        width: parent.width
        visible: root.on && root.paired.length > 0
        spacing: Theme.space(4)

        PanelSectionHeader {
            text: I18n.tr("Paired devices").toUpperCase()
            bottomPadding: Theme.space(6)
        }

        // ScriptModel keeps a row per device object: discovery hands out a
        // new array on every update, and a plain array model rebuilt every
        // row, which dropped a click that landed mid-rebuild.
        Repeater {
            model: ScriptModel {
                values: root.on ? root.paired : []
            }

            delegate: DeviceRow {
                required property var modelData

                device: modelData
                forgettable: true
                action: modelData.connected ? I18n.tr("Disconnect") : I18n.tr("Connect")
                onActivated: modelData.connected ? modelData.disconnect() : modelData.connect()
            }
        }
    }

    PanelSeparator {
        visible: root.on && root.paired.length > 0
    }

    Column {
        width: parent.width
        visible: root.on
        spacing: Theme.space(4)

        PanelSectionHeader {
            text: (root.adapter && root.adapter.discovering ? I18n.tr("Nearby devices (scanning…)") : I18n.tr("Nearby devices")).toUpperCase()
            bottomPadding: Theme.space(6)
        }

        Text {
            width: parent.width
            visible: root.nearby.length === 0
            textFormat: Text.PlainText
            text: I18n.tr("Nothing found yet.")
            color: Qt.darker(Theme.foreground, 1.5)
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.bodySmall
        }

        // Capped, so a busy neighbourhood scrolls instead of growing the
        // panel (:816, 400 px).
        Flickable {
            width: parent.width
            height: Math.min(contentHeight, Theme.space(400))
            visible: root.nearby.length > 0
            contentHeight: nearbyRows.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height

            Column {
                id: nearbyRows

                width: parent.width
                spacing: Theme.space(4)

                Repeater {
                    model: ScriptModel {
                        values: root.on ? root.nearby : []
                    }

                    delegate: DeviceRow {
                        required property var modelData

                        device: modelData
                        action: modelData.pairing ? I18n.tr("Cancel") : I18n.tr("Pair")
                        onActivated: {
                            if (modelData.pairing) {
                                modelData.cancelPair();
                                return;
                            }
                            // Trusted first, so the device reconnects on its
                            // own later.
                            modelData.trusted = true;
                            modelData.pair();
                        }
                    }
                }
            }
        }
    }
}
