import QtQuick
import Quickshell
import qs.Haseen
import qs.Haseen.Widgets

// SystemClock ticks on the minute boundary (or the second, only when the
// format shows seconds), and only while the bar is visible. ClockSync's
// resync re-reads the time at once after a resume or a timezone change. A left click
// toggles the calendar panel (settings.calendar, default haseen.calendar).
BarButton {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property string format: {
        const key = vertical ? "verticalFormat" : "format";
        const fallback = vertical ? "HH\nmm" : "HH:mm";
        const source = typeof settings[key] === "string" && settings[key] !== "" ? settings[key] : fallback;
        return ClockDayName.effectiveFormat(source, ClockSettings.effectiveSetting(settings.showDayName), vertical);
    }
    readonly property string calendar: typeof settings.calendar === "string" ? settings.calendar : "haseen.calendar"

    // Day and month names in the interface language (plan 109); the format
    // setting is the owner's and stays as written.
    text: I18n.formatDate(clock.date, format)

    onClicked: button => {
        if (button === Qt.LeftButton && calendar !== "")
            Quickshell.execDetached(["qs", "-p", Quickshell.shellDir, "ipc", "call", "panel", "toggle", calendar]);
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
