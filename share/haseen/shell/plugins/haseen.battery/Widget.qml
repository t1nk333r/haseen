import QtQuick
import Quickshell
import Quickshell.Services.UPower
import qs.Haseen
import qs.Haseen.Widgets
import "Model.js" as Model

// UPower display device (D-Bus signals). implicitWidth 0 without a laptop
// battery, so the bar slot disappears entirely. A left click opens the
// haseen.battery panel (plan 076). Icon-only, as Omarchy's power button
// (shell/plugins/panels/power/Panel.qml:26,455-460 and Model.js:71-84,
// v4.6.0-rc2; MIT, Copyright (c) David Heinemeier Hansson): one glyph per
// tenth, a charging one per tenth while charging, the bar colour at every
// level (the low-battery warning is the battery service's notification);
// settings.showPercentage puts the charge left of the icon (plan 220).
BarButton {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property var device: UPower.displayDevice
    readonly property bool present: device !== null && device.ready && device.isLaptopBattery && device.isPresent
    readonly property int percent: present ? Math.round(device.percentage * 100) : 0
    readonly property bool charging: present && Model.isCharging(device.state)
    readonly property bool full: present && Model.stateKey(device.state) === "full"

    visible: present
    implicitWidth: present ? contentWidth : 0

    glyph: Model.glyph(percent, charging, full)
    text: settings.showPercentage === true ? percent + "%" : ""

    onClicked: button => {
        if (button === Qt.LeftButton)
            Quickshell.execDetached(["qs", "ipc", "--pid", String(Quickshell.processId), "call", "panel", "toggle", root.pluginId]);
    }
}
