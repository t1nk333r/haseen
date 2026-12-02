import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Haseen
import qs.Haseen.Widgets
import "Model.js" as Model

// haseen.battery panel (plan 076), titled Power and Battery like the menu
// row that opens it: charge, state, time to empty or full,
// power draw, energy, health and cycles; the power profile
// (power-profiles-daemon, `haseen powerprofile set`, remembered per power
// source) and the charge limit (`haseen battery limit`, which asks for the
// password in a floating terminal); Screen off and Screen on (`haseen screen
// off|on`, DPMS, plan 084); a link to the Setup menu. The device's
// values are UPower property bindings; `haseen battery status --shell`
// (cycles, the limit window, whether the limit holds the charge) and
// `haseen powerprofile list` run when the panel opens and again when the
// state or the profile changes. The host loads the panel only while it is
// open. Open with a click on the bar battery or
// `haseen shell ipc panel toggle haseen.battery`.
// Plan 213 (Omarchy 4.6's power panel, shell/plugins/panels/power/Panel.qml@v4.6.0-rc2,
// MIT, Copyright (c) David Heinemeier Hansson; haseen's own layout): the
// last 24 hours of charge from UPower's own history (`haseen battery
// history`, read once when the panel opens and again on a state change,
// never sampled), the last sleep's drain when `haseen setup sleep-stats on`
// records it, the health from sysfs when UPower has none, and a "100% once"
// pill where `haseen setup battery-limit on` installed the rule that ends it.
Column {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    // bin/ next to share/haseen, so a checkout runs its own commands.
    readonly property string binDir: Paths.haseenPath.replace(/\/share\/haseen\/?$/, "") + "/bin"
    readonly property string pid: String(Quickshell.processId)

    readonly property var device: UPower.displayDevice
    readonly property bool present: device !== null && device.ready && device.isLaptopBattery && device.isPresent
    readonly property int percent: present ? Math.round(device.percentage * 100) : 0
    readonly property int deviceState: present ? device.state : 0
    readonly property bool charging: present && Model.isCharging(deviceState)

    property var status: ({})
    // A state change while the status read runs: read again once it ends,
    // so the limit and holding line never keeps the older answer.
    property bool _statusAgain: false
    property var profiles: []
    property string pendingProfile: ""
    readonly property string activeProfile: Model.profileName(PowerProfiles.profile)
    readonly property int limit: Model.limitShown(status)
    readonly property bool once: Model.limitOnce(status)
    readonly property var details: [
        { label: I18n.mark("Power draw"), value: present ? Model.rate(device.changeRate) : "" },
        { label: I18n.mark("Energy"), value: present ? Model.energy(device.energy, device.energyCapacity) : "" },
        { label: I18n.mark("Health"), value: present ? (Model.health(device.healthPercentage, device.healthSupported) || status.health || "") : "" },
        { label: I18n.mark("Cycles"), value: status.cycles && status.cycles !== "0" ? status.cycles : "" },
        { label: I18n.mark("Last sleep"), value: present ? Model.sleepLine(status, I18n.tr) : "", warn: Model.sleepShallow(status) }
    ].filter(d => d.value !== "")
    // UPower's charge history and the time it was read (seconds).
    property var historyPoints: []
    property real historyNow: 0
    property bool _historyAgain: false
    readonly property var chart: Model.historyChart(historyPoints, historyNow, 24)
    readonly property bool chartShown: present && chart.columns.some(c => c.level >= 0)
    // The column under the pointer; -1 shows the day's summary instead.
    property int hoveredHour: -1

    width: Theme.fontSize * 24
    spacing: Theme.gap

    onDeviceStateChanged: {
        if (statusProc.running)
            _statusAgain = true;
        else
            statusProc.running = true;
        if (historyProc.running)
            _historyAgain = true;
        else
            historyProc.running = true;
    }
    onActiveProfileChanged: pendingProfile = ""

    function setProfile(name: string): void {
        if (!name || name === activeProfile || profileSet.running)
            return;
        pendingProfile = name;
        profileSet.command = [binDir + "/haseen-powerprofile-set", "autodetect", name];
        profileSet.running = true;
    }

    // The limit needs root: the command opens its own floating terminal for
    // the password, so the panel gets out of its way.
    function setLimit(end: int): void {
        if (end === limit && !once)
            return;
        Apps.launch([binDir + "/haseen-battery-limit"].concat(Model.limitArgs(end)));
        Quickshell.execDetached(["qs", "ipc", "--pid", pid, "call", "panel", "close"]);
    }

    // A second press on "100% once" ends it: the limit it was to return to
    // comes back now.
    function chargeOnce(): void {
        Apps.launch([binDir + "/haseen-battery-limit"].concat(once ? Model.limitArgs(limit) : ["once"]));
        Quickshell.execDetached(["qs", "ipc", "--pid", pid, "call", "panel", "close"]);
    }

    function openSetup(): void {
        Quickshell.execDetached(["sh", "-c", "qs ipc --pid \"$1\" call panel close; exec qs ipc --pid \"$1\" call menu toggle setup", "sh", pid]);
    }

    // Screen off (plan 084): the panel closes first, then `haseen screen
    // off` waits its default second before the DPMS off, so the release of
    // this click (and the pointer motion after it) cannot wake the displays
    // again. Detached, so it outlives the panel; the next input wakes them.
    function screenOff(): void {
        Quickshell.execDetached(["sh", "-c", "qs ipc --pid \"$1\" call panel close; exec \"$2\"", "sh", pid, binDir + "/haseen-screen-off"]);
    }

    function screenOn(): void {
        Quickshell.execDetached([binDir + "/haseen-screen-on"]);
    }

    Process {
        id: statusProc

        running: true
        command: [root.binDir + "/haseen-battery-status", "--shell"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.status = Model.parseStatus(text)
        }
        onExited: {
            if (root._statusAgain) {
                root._statusAgain = false;
                running = true;
            }
        }
    }

    Process {
        id: historyProc

        running: true
        command: [root.binDir + "/haseen-battery-history"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                root.historyNow = Math.floor(Date.now() / 1000);
                root.historyPoints = Model.historyPoints(text);
            }
        }
        onExited: {
            if (root._historyAgain) {
                root._historyAgain = false;
                running = true;
            }
        }
    }

    Process {
        id: profilesProc

        running: true
        command: [root.binDir + "/haseen-powerprofile-list"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.profiles = Model.profiles(text)
        }
    }

    Process {
        id: profileSet

        onExited: exitCode => {
            if (exitCode !== 0)
                root.pendingProfile = "";
        }
    }

    // Omarchy's panel section caption, Ui/PanelSectionHeader.qml (plan 117):
    // bold, caption size, the foreground darkened 1.4 times.
    component SectionLabel: PanelSectionHeader {
        width: root.width
    }

    Item {
        width: parent.width
        height: Theme.fontSize * 2.2

        Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.tr("Power and Battery")
            color: Theme.accent
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.title
        }

        Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: root.present
            text: Model.stateLabel(root.deviceState, root.status.state === "holding", root.status.threshold || "", I18n.tr)
            color: Theme.subtle(Theme.surface)
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.bodySmall
        }
    }

    Text {
        width: parent.width
        visible: !root.present
        wrapMode: Text.WordWrap
        text: I18n.tr("No battery (UPower reports none).")
        color: Theme.subtle(Theme.surface)
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.body
    }

    Row {
        // Full width, so a mirrored panel (plan 109) starts the row on the right.
        width: parent.width
        visible: root.present
        spacing: Theme.gap * 2

        Glyph {
            anchors.verticalCenter: parent.verticalCenter
            glyph: Model.glyph(root.percent, root.charging)
            color: root.charging ? Theme.success : Theme.foreground
            font.pixelSize: Theme.font.display
        }

        Column {
            anchors.verticalCenter: parent.verticalCenter

            Text {
                anchors.left: parent.left
                text: root.percent + "%"
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.display
                font.bold: true
            }

            Text {
                anchors.left: parent.left
                visible: text !== ""
                text: root.present ? Model.timeLine(root.deviceState, root.device.timeToEmpty, root.device.timeToFull, I18n.tr) : ""
                color: Theme.subtle(Theme.surface)
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.body
            }
        }
    }

    Repeater {
        model: root.details

        delegate: Item {
            required property var modelData

            width: root.width
            height: Math.round(Theme.fontSize * 1.8)

            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: I18n.tr(parent.modelData.label)
                color: Theme.subtle(Theme.surface)
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.body
            }

            Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: parent.modelData.value
                color: parent.modelData.warn ? Theme.warning : Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.body
            }
        }
    }

    SectionLabel {
        visible: root.chartShown
        text: I18n.tr("Last 24 hours")
    }

    // One bar per hour, its height the charge at the hour's end: success
    // where the hour spent time on external power, accent on battery, faint
    // where UPower recorded no change. Rectangles, not a Canvas, which the
    // software renderer draws wrong at fractional scales.
    Item {
        id: chartBox

        objectName: "historyChart"
        width: parent.width
        height: Math.round(Theme.fontSize * 3)
        visible: root.chartShown

        readonly property real step: width / Math.max(1, root.chart.columns.length)

        Repeater {
            model: root.chart.columns

            delegate: Item {
                required property var modelData
                required property int index

                x: index * chartBox.step
                width: chartBox.step
                height: chartBox.height

                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.max(1, parent.width - Math.max(1, Math.round(chartBox.step * 0.25)))
                    height: parent.modelData.level < 0 ? 0 : Math.max(1, Math.round(chartBox.height * parent.modelData.level / 100))
                    radius: Math.min(width / 2, Theme.radius / 2)
                    color: parent.modelData.plugged > 0 ? Theme.success : Theme.accent
                    opacity: root.hoveredHour === parent.index ? 1 : (parent.modelData.measured ? 0.85 : 0.4)
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    onContainsMouseChanged: {
                        if (containsMouse)
                            root.hoveredHour = parent.index;
                        else if (root.hoveredHour === parent.index)
                            root.hoveredHour = -1;
                    }
                }
            }
        }
    }

    Text {
        objectName: "historyCaption"
        width: parent.width
        visible: root.chartShown
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: {
            const col = root.hoveredHour >= 0 ? root.chart.columns[root.hoveredHour] : null;
            return col ? Model.historyCaption(col, Qt.formatTime(new Date(col.start * 1000), "HH:mm"), I18n.tr) : Model.historySummary(root.chart, I18n.tr);
        }
        color: Theme.subtle(Theme.surface)
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.bodySmall
    }

    SectionLabel {
        visible: root.profiles.length > 0
        text: I18n.tr("Power profile")
    }

    Row {
        // Full width, so a mirrored panel (plan 109) starts the row on the right.
        width: parent.width
        visible: root.profiles.length > 0
        spacing: Theme.gap

        Repeater {
            model: root.profiles

            delegate: Pill {
                required property string modelData

                text: I18n.tr(Model.profileLabel(modelData))
                active: modelData === root.activeProfile
                pending: modelData === root.pendingProfile
                onClicked: root.setProfile(modelData)
            }
        }
    }

    SectionLabel {
        visible: root.limit >= 0
        text: I18n.tr("Charge limit")
    }

    Row {
        // Full width, so a mirrored panel (plan 109) starts the row on the right.
        width: parent.width
        visible: root.limit >= 0
        spacing: Theme.gap

        Repeater {
            model: Model.limitChoices(root.limit)

            delegate: Pill {
                required property int modelData

                text: I18n.tr(Model.limitLabel(modelData))
                active: modelData === root.limit && !root.once
                onClicked: root.setLimit(modelData)
            }
        }

        Pill {
            objectName: "chargeOnce"
            visible: Model.onceOffered(root.status)
            text: I18n.tr("100% once")
            active: root.once
            onClicked: root.chargeOnce()
        }
    }

    SectionLabel {
        text: I18n.tr("Screen")
    }

    Row {
        // Full width, so a mirrored panel (plan 109) starts the row on the right.
        width: parent.width
        spacing: Theme.gap

        Pill {
            objectName: "screenOff"
            text: I18n.tr("Screen off")
            onClicked: root.screenOff()
        }

        Pill {
            objectName: "screenOn"
            text: I18n.tr("Screen on")
            onClicked: root.screenOn()
        }
    }

    Item {
        width: parent.width
        height: Math.round(Theme.fontSize * 2.4)

        CursorSurface {
            anchors.fill: parent
            hasCursor: setupMouse.containsMouse
        }

        Glyph {
            id: setupGlyph

            anchors.left: parent.left
            anchors.leftMargin: Theme.gap
            anchors.verticalCenter: parent.verticalCenter
            glyph: "\ue615"
        }

        Text {
            anchors.left: setupGlyph.right
            anchors.leftMargin: Theme.gap
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.tr("Setup")
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.body
        }

        MouseArea {
            id: setupMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openSetup()
        }
    }
}
