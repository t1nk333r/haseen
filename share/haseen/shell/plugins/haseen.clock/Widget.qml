import QtQuick
import Quickshell
import qs.Haseen
import qs.Haseen.Widgets

// SystemClock ticks on the minute boundary (or the second, only when the
// format shows seconds), and only while the bar is visible. ClockSync's
// resync re-reads the time at once after a resume or a timezone change. A left click
// toggles the calendar panel (settings.calendar, default haseen.calendar),
// which the open-panel mark then underlines (barPanel, BarSlot.qml).
//
// Omarchy's clock (shell/plugins/panels/clock/BarWidget.qml, v4.6.0-rc2,
// lines 17-19 and 163-176; MIT, Copyright (c) David Heinemeier Hansson; plan
// 220): "dddd HH:mm" by default (the owner chose "Sunday 14:05",
// 2026-12-06), 8.75 px either side, the figures centered (BarButton), and a
// label that is read, not pressed, so it does not shrink under a click.
// showDayName still hides or adds the day name (ClockDayName).
BarButton {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property string format: {
        const key = vertical ? "verticalFormat" : "format";
        const fallback = vertical ? "HH\nmm" : "dddd HH:mm";
        const source = typeof settings[key] === "string" && settings[key] !== "" ? settings[key] : fallback;
        return ClockDayName.effectiveFormat(source, ClockSettings.effectiveSetting(settings.showDayName), vertical);
    }
    readonly property string calendar: typeof settings.calendar === "string" ? settings.calendar : "haseen.calendar"
    readonly property string barPanel: calendar

    horizontalMargin: 8.75
    pressable: false

    // Day and month names in the interface language (plan 109); the format
    // setting is the owner's and stays as written.
    text: I18n.formatDate(clock.date, format)

    // By pid, as every other bar widget: `qs -p` reaches the newest shell
    // running this tree, which a second one (a test, an overlapping reload)
    // can be (plan 230).
    onClicked: button => {
        if (button === Qt.LeftButton && calendar !== "")
            Quickshell.execDetached(["qs", "ipc", "--pid", String(Quickshell.processId), "call", "panel", "toggle", calendar]);
    }

    // Briefly true on a resync: turning the clock off and on is the only way
    // SystemClock offers to re-read the time and re-arm its tick (plan 216).
    property bool resyncing: false

    SystemClock {
        id: clock
        enabled: root.visible && !root.resyncing
        precision: /s/.test(root.format.replace(/'[^']*'/g, "")) ? SystemClock.Seconds : SystemClock.Minutes
    }

    Connections {
        target: ClockSync

        function onResyncRequested(): void {
            root.resyncing = true;
            root.resyncing = false;
        }
    }
}
