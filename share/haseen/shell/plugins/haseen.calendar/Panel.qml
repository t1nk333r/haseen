// Hero, grid and month row adapted from Omarchy
// shell/plugins/panels/clock/Panel.qml (v4.6.0-rc2). MIT, Copyright (c)
// David Heinemeier Hansson.
// haseen: Calendar.js grid, ISO weeks, moon lines and the day-name toggle;
// haseen widgets and theme tokens; no year or life rails.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen
import qs.Haseen.Widgets
import "Calendar.js" as Cal
import "Moon.js" as Moon

// Month calendar. A click on the clock opens it (or `haseen shell ipc panel
// toggle haseen.calendar`). Arrows or the wheel change month, Page Up/Down
// too; a click on the title returns to today. Week start follows the locale
// unless settings.weekStart names a day; ISO week numbers on the left.
// Month and day names follow the interface language (I18n.locale, plan
// 109), which in English is the session's LANG as before; the week start
// stays the session's region (Qt.locale()). In a
// right-to-left interface the panel is mirrored: the week runs from the
// right, the arrows and their keys swap with it. Drawn as Omarchy's clock
// panel (plan 222): today's date large over the grid, 52 x 34 day cells,
// today outlined, the weekend and other months' days dimmed, and the month
// stepped from an upper-case row under the grid.
Column {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property var locale: I18n.locale
    readonly property bool mirrored: LayoutMirroring.enabled
    readonly property date today: clock.date
    property int year: today.getFullYear()
    property int month: today.getMonth()
    readonly property int first: Cal.weekStart(settings.weekStart, Qt.locale().firstDayOfWeek)
    readonly property bool weekNumbers: settings.weekNumbers !== false
    readonly property var cells: Cal.monthGrid(year, month, first)
    readonly property var weeks: Cal.rowWeeks(cells)
    // Two-letter weekday heads ("Mo"). A language whose short names share
    // their first two letters (every Arabic one starts with "ال") uses its
    // narrow names instead (plan 109).
    readonly property var dayHeads: {
        const order = Cal.weekdayOrder(first);
        const two = order.map(d => locale.dayName(d, Locale.ShortFormat).slice(0, 2));
        return new Set(two).size === 7 ? two : order.map(d => locale.dayName(d, Locale.NarrowFormat));
    }
    // clock/Panel.qml:91-95.
    readonly property int cellWidth: Theme.space(52)
    readonly property int cellHeight: Theme.space(34)
    readonly property int cellSpacing: Theme.space(2)
    readonly property int weekColumnWidth: Theme.space(32)
    readonly property int gutterWidth: Theme.space(14)
    readonly property bool viewingToday: year === today.getFullYear() && month === today.getMonth()
    // The region's working days, numbered as a cell's weekday (0 Sunday ..
    // 6 Saturday): the rest are the weekend, Saturday and Sunday or Friday
    // and Saturday (Cal.isWeekend).
    readonly property var workDays: Qt.locale().weekDays
    readonly property var clockSettings: Plugins.settingsFor("haseen.clock")
    readonly property string clockFormat: {
        const key = Config.barVertical ? "verticalFormat" : "format";
        const fallback = Config.barVertical ? "HH\nmm" : "dddd HH:mm";
        return typeof clockSettings[key] === "string" && clockSettings[key] !== "" ? clockSettings[key] : fallback;
    }
    readonly property bool dayNameShown: ClockDayName.isShown(clockFormat, ClockSettings.effectiveSetting(clockSettings.showDayName))

    function shift(delta: int): void {
        const m = Cal.shiftMonth(year, month, delta);
        year = m.year;
        month = m.month;
    }

    function goToday(): void {
        year = today.getFullYear();
        month = today.getMonth();
    }

    function isWeekend(weekday: int): bool {
        return Cal.isWeekend(weekday, workDays);
    }

    // Omarchy's clock card is 560 px (clock/Panel.qml:254).
    width: Theme.panelWidth(560)
    spacing: Theme.space(8)
    focus: true
    Keys.onPressed: event => {
        // Left and Right follow the arrows on screen, which swap when mirrored.
        const back = root.mirrored ? Qt.Key_Right : Qt.Key_Left;
        const forward = root.mirrored ? Qt.Key_Left : Qt.Key_Right;
        if (event.key === Qt.Key_PageUp || event.key === back)
            root.shift(-1);
        else if (event.key === Qt.Key_PageDown || event.key === forward)
            root.shift(1);
        else if (event.key === Qt.Key_Home)
            root.goToday();
        else
            return;
        event.accepted = true;
    }

    // The slot's Loader is a focus scope nobody focuses, so focus: true alone
    // never reaches this item and the keys above went nowhere.
    Component.onCompleted: forceActiveFocus()

    // The today marker moves at midnight; hourly ticks are enough. A resync
    // (ClockSync, after a resume that crossed midnight) re-reads it at once.
    property bool resyncing: false

    SystemClock {
        id: clock
        enabled: root.visible && !root.resyncing
        precision: SystemClock.Hours
    }

    Connections {
        target: ClockSync

        function onResyncRequested(): void {
            root.resyncing = true;
            root.resyncing = false;
        }
    }

    // Today, centered; a click returns to it once the view has moved
    // (clock/Panel.qml:297-356). The type scale tops out at displayLarge.
    Item {
        width: parent.width
        height: heroRow.height

        Row {
            id: heroRow

            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.space(22)

            Text {
                anchors.baseline: heroDate.baseline
                textFormat: Text.PlainText
                text: String.fromCodePoint(0xF00ED)
                color: heroMouse.containsMouse ? Theme.hoverStateColor(Theme.foreground, Theme.accent) : Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.displayLarge
            }

            Text {
                id: heroDate

                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: root.locale.standaloneMonthName(root.today.getMonth(), Locale.LongFormat) + " " + root.locale.toString(root.today.getDate())
                color: heroMouse.containsMouse ? Theme.hoverStateColor(Theme.foreground, Theme.accent) : Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.displayLarge
                font.bold: true
            }
        }

        MouseArea {
            id: heroMouse

            x: heroRow.x
            y: heroRow.y
            width: heroRow.width
            height: heroRow.height
            enabled: !root.viewingToday
            hoverEnabled: enabled
            cursorShape: Qt.PointingHandCursor
            onClicked: root.goToday()

            PanelToolTip {
                visible: heroMouse.containsMouse
                text: I18n.tr("Back to today")
            }
        }
    }

    // Tonight's moon, from the owner's old waybar clock tooltip. Follows the
    // hourly clock above, so it is current whenever the panel is open.
    Column {
        width: parent.width
        visible: root.settings.moon !== false

        readonly property var moon: Moon.lines(root.today.getTime(), I18n.tr)

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: parent.moon.title
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.body
        }

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: parent.moon.detail
            color: Theme.dim(Theme.foreground)
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.bodySmall
        }
    }

    Item {
        width: parent.width
        height: body.y + body.height

        Column {
            id: body

            // The grid reads as its own block, apart from the lines above
            // (clock/Panel.qml:571-576).
            y: Theme.space(10)
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.space(3)

            Row {
                id: headRow

                spacing: root.cellSpacing

                Item {
                    visible: root.weekNumbers
                    width: root.weekColumnWidth
                    height: Theme.space(16)
                }

                Item {
                    visible: root.weekNumbers
                    width: root.gutterWidth
                    height: Theme.space(16)
                }

                Repeater {
                    model: root.dayHeads

                    delegate: Text {
                        required property string modelData

                        width: root.cellWidth
                        height: Theme.space(16)
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        textFormat: Text.PlainText
                        text: modelData.toUpperCase()
                        color: Qt.darker(Theme.foreground, 1.5)
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.font.caption
                        font.letterSpacing: 1
                        font.bold: true
                    }
                }
            }

            Repeater {
                model: root.weeks

                delegate: Row {
                    id: week

                    required property int modelData
                    required property int index

                    spacing: root.cellSpacing

                    // ISO week number, then the gutter.
                    Text {
                        visible: root.weekNumbers
                        width: root.weekColumnWidth
                        height: root.cellHeight
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        textFormat: Text.PlainText
                        text: week.modelData
                        color: Qt.darker(Theme.foreground, 1.9)
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.font.caption
                    }

                    Item {
                        visible: root.weekNumbers
                        width: root.gutterWidth
                        height: root.cellHeight
                    }

                    Repeater {
                        model: root.cells.slice(week.index * 7, week.index * 7 + 7)

                        // Today is outlined, not filled (clock/Panel.qml:683).
                        delegate: Rectangle {
                            id: slot

                            required property var modelData
                            readonly property bool isToday: Cal.sameDay(modelData, root.today)

                            width: root.cellWidth
                            height: root.cellHeight
                            radius: Theme.radius
                            color: "transparent"
                            border.width: isToday ? Theme.spacing.hairline : 0
                            border.color: Theme.normalBorderFor(Theme.foreground, Theme.accent)

                            Text {
                                anchors.centerIn: parent
                                textFormat: Text.PlainText
                                text: slot.modelData.day
                                color: !slot.modelData.inMonth ? Qt.darker(Theme.foreground, 2.2) : root.isWeekend(slot.modelData.weekday) ? Qt.darker(Theme.foreground, 1.45) : Theme.foreground
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.font.body
                                font.bold: slot.isToday
                            }
                        }
                    }
                }
            }
        }

        // A hairline down the week gutter beside the day rows, by x so it
        // follows the rows when mirrored (clock/Panel.qml:703-716).
        Rectangle {
            readonly property real gutterOffset: root.weekColumnWidth + root.cellSpacing + Math.round((root.gutterWidth - width) / 2)

            visible: root.weekNumbers
            x: root.mirrored ? body.x + body.width - gutterOffset - width : body.x + gutterOffset
            y: body.y + headRow.height + body.spacing
            width: Theme.spacing.hairline
            height: body.height - headRow.height - body.spacing
            color: Theme.foreground
            opacity: 0.1
        }
    }

    // The month row, spanning the grid it drives: the month and year upper
    // case between the chevrons, which sit on the grid's edges
    // (clock/Panel.qml:719-776). A click on the label returns to today.
    Item {
        width: parent.width
        height: monthNav.height

        Item {
            id: monthNav

            anchors.horizontalCenter: parent.horizontalCenter
            width: body.width
            height: monthLabel.implicitHeight + Theme.space(10)

            Text {
                id: monthLabel

                anchors.centerIn: parent
                width: Theme.space(150)
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: (root.locale.standaloneMonthName(root.month, Locale.LongFormat) + " " + root.year).toUpperCase()
                color: monthMouse.containsMouse ? Theme.hoverStateColor(Theme.foreground, Theme.accent) : Theme.dim(Theme.foreground)
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.body
                font.letterSpacing: 1

                MouseArea {
                    id: monthMouse

                    anchors.fill: parent
                    enabled: !root.viewingToday
                    hoverEnabled: enabled
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.goToday()
                }
            }

            // Pulled out by the button's own padding, so the glyph lines up
            // with the grid's edge.
            PanelActionButton {
                anchors.left: parent.left
                anchors.leftMargin: -Theme.space(8)
                anchors.verticalCenter: parent.verticalCenter
                // Back points to where the panel starts: right when mirrored.
                iconText: root.mirrored ? "\u{F0142}" : "\u{F0141}"
                tooltipText: I18n.tr("Previous month")
                onClicked: root.shift(-1)
            }

            PanelActionButton {
                anchors.right: parent.right
                anchors.rightMargin: -Theme.space(8)
                anchors.verticalCenter: parent.verticalCenter
                iconText: root.mirrored ? "\u{F0141}" : "\u{F0142}"
                tooltipText: I18n.tr("Next month")
                onClicked: root.shift(1)
            }
        }
    }

    // A month a notch; fractions of one (touchpads, hi-res wheels) add up
    // (BarButton's rule, plan 091; plan 197).
    WheelHandler {
        property real wheelDelta: 0

        onWheel: event => {
            wheelDelta += event.angleDelta.y;
            const steps = Math.trunc(wheelDelta / 120);
            if (steps !== 0) {
                wheelDelta -= steps * 120;
                root.shift(-steps);
            }
        }
    }

    PanelSeparator {}

    Row {
        id: dayNameRow

        width: parent.width
        height: dayNameToggle.implicitHeight
        spacing: Theme.space(6)

        Item {
            width: Math.max(0, dayNameRow.width - dayNameToggle.implicitWidth - dayNameRow.spacing)
            height: dayNameRow.height

            Text {
                anchors.fill: parent
                textFormat: Text.PlainText
                text: I18n.tr("Day name")
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.body
                verticalAlignment: Text.AlignVCenter
            }
        }

        Pill {
            id: dayNameToggle

            objectName: "clockDayNameToggle"
            text: root.dayNameShown ? I18n.tr("On") : I18n.tr("Off")
            activeFocusOnTab: true
            active: root.dayNameShown
            onClicked: ClockSettings.setDayName(!root.dayNameShown)
            Keys.onPressed: event => {
                if (event.key !== Qt.Key_Space && event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter)
                    return;
                dayNameToggle.clicked();
                event.accepted = true;
            }
        }
    }

    // Test hook (settings.debugIpc): change and read the shown month without
    // a keyboard or pointer.
    IpcHandler {
        target: "haseen.calendar"
        enabled: root.settings.debugIpc === true

        function shift(delta: int): void {
            root.shift(delta);
        }

        function today(): void {
            root.goToday();
        }

        function shown(): string {
            const c = root.cells;
            return root.year + "-" + String(root.month + 1).padStart(2, "0") + " first=" + root.first + " cells=" + c[0].day + ".." + c[41].day + " weeks=" + root.weeks.join(",");
        }
    }
}
