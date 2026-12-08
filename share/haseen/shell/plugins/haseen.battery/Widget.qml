import QtQuick
import Quickshell
import Quickshell.Io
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
// settings.showPercentage puts the charge left of the icon (plan 220). A
// right click shows or hides it and saves it (`haseen plugin settings`), as
// Omarchy's power button (Panel.qml:307-310,461-466) and haseen.power do;
// the toggle and its writer are haseen.power's (plan 230).
BarButton {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property string binDir: Paths.haseenPath.replace(/\/share\/haseen\/?$/, "") + "/bin"
    readonly property var device: UPower.displayDevice
    readonly property bool present: device !== null && device.ready && device.isLaptopBattery && device.isPresent
    readonly property int percent: present ? Math.round(device.percentage * 100) : 0
    readonly property bool charging: present && Model.isCharging(device.state)
    readonly property bool full: present && Model.stateKey(device.state) === "full"
    // The value a right click asked for, while its write runs.
    property var saving: null

    visible: present
    implicitWidth: present ? contentWidth : 0

    glyph: Model.glyph(percent, charging, full)
    text: settings.showPercentage === true ? percent + "%" : ""

    // Icon-only is the default here, so anything but true reads as hidden.
    function togglePercentage(): void {
        const want = settings.showPercentage !== true;
        Config.setRuntime(["plugins", pluginId, "settings", "showPercentage"], want);
        saving = want;
        if (!writer.running)
            writer.running = true;
    }

    onClicked: button => {
        if (button === Qt.LeftButton)
            Quickshell.execDetached(["qs", "ipc", "--pid", String(Quickshell.processId), "call", "panel", "toggle", root.pluginId]);
        else if (button === Qt.RightButton)
            root.togglePercentage();
    }

    // One write at a time, of the latest value: a second click while one
    // runs is written when it ends.
    Process {
        id: writer

        property var written: null

        command: [root.binDir + "/haseen-plugin-settings", root.pluginId, "--yes"]
        stdinEnabled: true
        stdout: StdioCollector {}
        stderr: StdioCollector {
            id: writeErrors
        }
        onStarted: {
            written = root.saving;
            write(JSON.stringify({
                settings: {
                    showPercentage: written
                }
            }) + "\n");
            stdinEnabled = false;
        }
        onExited: exitCode => {
            stdinEnabled = true;
            if (exitCode !== 0)
                console.warn("haseen.battery: cannot save showPercentage:", writeErrors.text);
            if (root.saving !== written)
                running = true;
            else
                root.saving = null;
        }
    }
}
