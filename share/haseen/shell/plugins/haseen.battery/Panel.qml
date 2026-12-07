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
// Plan 222 draws it as Omarchy's power panel (power/Panel.qml@v4.6.0-rc2,
// MIT, Copyright (c) David Heinemeier Hansson): the hero with the big
// percentage, the 8 px charge bar, two columns of label and value, and a
// separator and caption before each section.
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
    // UPower's fully charged state, so the hero shows the bar's full glyph
    // (plan 220).
    readonly property bool full: present && Model.stateKey(device.state) === "full"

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

    // The details in two columns, filled left first (power/Panel.qml:619-709).
    readonly property var detailsLeft: details.filter((d, i) => i % 2 === 0)
    readonly property var detailsRight: details.filter((d, i) => i % 2 === 1)

    // Omarchy's power card is 380 px, its sections 14 px apart (:476,497).
    width: Theme.panelWidth(380)
    spacing: Theme.space(14)

    // A power profile's glyph (Omarchy's Model.profileIcon, power/Model.js:41-46).
    function profileIcon(name: string): string {
        return name === "power-saver" ? "\u{F032A}" : name === "balanced" ? "\u{F029A}" : name === "performance" ? "\u{F04C5}" : "\u{F0084}";
    }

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

    // A section's caption, upper case as Omarchy's.
    component SectionLabel: PanelSectionHeader {
        width: root.width
    }

    // A label and its value on one line: the label body-small at 0.6, the
    // value at its end (InfoPair, :1024-1050).
    component InfoPair: Item {
        id: pair

        property string label
        property string value
        property bool warn: false

        width: parent.width
        implicitHeight: Math.max(pairLabel.implicitHeight, pairValue.implicitHeight)

        Text {
            id: pairLabel

            anchors.left: parent.left
            width: Math.min(implicitWidth, parent.width - pairValue.implicitWidth - Theme.space(8))
            textFormat: Text.PlainText
            text: pair.label
            elide: Text.ElideRight
            color: Theme.foreground
            opacity: 0.6
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.bodySmall
        }

        Text {
            id: pairValue

            anchors.right: parent.right
            width: Math.min(implicitWidth, parent.width)
            horizontalAlignment: Text.AlignRight
            textFormat: Text.PlainText
            text: pair.value
            elide: Text.ElideRight
            color: pair.warn ? Theme.warning : Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.bodySmall
        }
    }

    // The hero: the level glyph, the title, how long to go (or the state),
    // and the charge in large type at the end (:499-565).
    PanelHero {
        iconText: Model.glyph(root.percent, root.charging, root.full)
        title: I18n.tr("Power and Battery")
        meta: root.present ? (Model.timeLine(root.deviceState, root.device.timeToEmpty, root.device.timeToFull, I18n.tr) || Model.stateLabel(root.deviceState, root.status.state === "holding", root.status.threshold || "", I18n.tr)) : ""
        trailingControl: root.present ? bigPercent : null
    }

    Component {
        id: bigPercent

        Text {
            textFormat: Text.PlainText
            text: root.percent + "%"
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.displayLarge
            font.bold: true
        }
    }

    Text {
        width: parent.width
        visible: !root.present
        wrapMode: Text.WordWrap
        text: I18n.tr("No battery (UPower reports none).")
        color: Qt.darker(Theme.foreground, 1.5)
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.bodySmall
    }

    // The charge as an 8 px bar on the foreground at 0.12, and a mark where a
    // charge limit stops it (:567-617). No pulse while charging: a looping
    // animation would repaint the software-rendered panel the whole time.
    Item {
        width: parent.width
        height: Theme.space(12)
        visible: root.present

        Rectangle {
            id: chargeTrack

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: Theme.space(8)
            radius: height / 2
            color: Qt.rgba(Theme.foreground.r, Theme.foreground.g, Theme.foreground.b, 0.12)
        }

        Rectangle {
            objectName: "chargeFill"
            x: LayoutMirroring.enabled ? chargeTrack.width - width : 0
            anchors.verticalCenter: chargeTrack.verticalCenter
            width: Math.max(chargeTrack.height, chargeTrack.width * root.percent / 100)
            height: chargeTrack.height
            radius: chargeTrack.radius
            color: Theme.foreground

            Behavior on width {
                NumberAnimation {
                    duration: Theme.duration(320)
                    easing.type: Easing.OutCubic
                }
            }
        }

        Rectangle {
            visible: root.limit > 0 && root.limit < 100 && !root.once
            width: Math.max(2, Theme.space(2))
            height: chargeTrack.height + Theme.space(4)
            radius: 1
            x: Math.round(chargeTrack.width * (LayoutMirroring.enabled ? 1 - root.limit / 100 : root.limit / 100)) - width / 2
            anchors.verticalCenter: chargeTrack.verticalCenter
            color: Theme.foreground
            opacity: 0.65
        }
    }

    Row {
        width: parent.width
        visible: root.details.length > 0
        spacing: Theme.space(20)

        Column {
            width: (parent.width - parent.spacing) / 2
            spacing: Theme.spacing.labelGap

            Repeater {
                model: root.detailsLeft

                delegate: InfoPair {
                    required property var modelData

                    label: I18n.tr(modelData.label)
                    value: modelData.value
                    warn: !!modelData.warn
                }
            }
        }

        Column {
            width: (parent.width - parent.spacing) / 2
            spacing: Theme.spacing.labelGap

            Repeater {
                model: root.detailsRight

                delegate: InfoPair {
                    required property var modelData

                    label: I18n.tr(modelData.label)
                    value: modelData.value
                    warn: !!modelData.warn
                }
            }
        }
    }

    PanelSeparator {
        visible: root.chartShown
    }

    Column {
        width: parent.width
        visible: root.chartShown
        spacing: Theme.space(10)

        SectionLabel {
            text: I18n.tr("Last 24 hours").toUpperCase()
        }

        // One bar per hour, its height the charge at the hour's end: success
        // where the hour spent time on external power, accent on battery,
        // faint where UPower recorded no change. Rectangles, not a Canvas,
        // which the software renderer draws wrong at fractional scales.
        Item {
            id: chartBox

            objectName: "historyChart"
            width: parent.width
            height: Theme.space(36)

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
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: {
                const col = root.hoveredHour >= 0 ? root.chart.columns[root.hoveredHour] : null;
                return col ? Model.historyCaption(col, Qt.formatTime(new Date(col.start * 1000), "HH:mm"), I18n.tr) : Model.historySummary(root.chart, I18n.tr);
            }
            color: Qt.darker(Theme.foreground, 1.5)
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.bodySmall
        }
    }

    PanelSeparator {
        visible: root.profiles.length > 0
    }

    // Equal cells with the profile's glyph, 6 px apart (:967-1019).
    Column {
        width: parent.width
        visible: root.profiles.length > 0
        spacing: Theme.space(10)

        SectionLabel {
            text: I18n.tr("Power profile").toUpperCase()
        }

        Row {
            id: profileRow

            readonly property real cellWidth: root.profiles.length > 0 ? (width - spacing * (root.profiles.length - 1)) / root.profiles.length : 0

            width: parent.width
            spacing: Theme.space(6)

            Repeater {
                model: root.profiles

                delegate: Pill {
                    required property string modelData

                    width: profileRow.cellWidth
                    iconText: root.profileIcon(modelData)
                    text: I18n.tr(Model.profileLabel(modelData))
                    active: modelData === root.activeProfile
                    pending: modelData === root.pendingProfile
                    onClicked: root.setProfile(modelData)
                }
            }
        }
    }

    PanelSeparator {
        visible: root.limit >= 0
    }

    Column {
        width: parent.width
        visible: root.limit >= 0
        spacing: Theme.space(10)

        SectionLabel {
            text: I18n.tr("Charge limit").toUpperCase()
        }

        Row {
            // Full width, so a mirrored panel (plan 109) starts the row on the right.
            width: parent.width
            spacing: Theme.space(6)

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
    }

    PanelSeparator {}

    Column {
        width: parent.width
        spacing: Theme.space(10)

        SectionLabel {
            text: I18n.tr("Screen").toUpperCase()
        }

        Row {
            id: screenRow

            width: parent.width
            spacing: Theme.space(6)

            Pill {
                objectName: "screenOff"
                width: (screenRow.width - screenRow.spacing) / 2
                text: I18n.tr("Screen off")
                onClicked: root.screenOff()
            }

            Pill {
                objectName: "screenOn"
                width: (screenRow.width - screenRow.spacing) / 2
                text: I18n.tr("Screen on")
                onClicked: root.screenOn()
            }
        }

        PanelButton {
            width: parent.width
            leftAlign: true
            iconText: "\u{E615}"
            text: I18n.tr("Setup")
            onClicked: root.openSetup()
        }
    }
}
