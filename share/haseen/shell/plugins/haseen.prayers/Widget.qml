import QtQuick
import Quickshell
import qs.Haseen
import qs.Haseen.Widgets
import "Model.js" as Model

// Next prayer in the bar from the haseen.prayers service (role `prayers`):
// a to-scale day strip with the countdown, or a text label (barDisplay).
// Accent tint inside highlightBeforeMinutes of the next adhan or iqama.
// Left click toggles the panel, middle click cycles the bar label, right
// click re-reads the timezone window. Hover shows the full next-prayer line.
//
// Adapted from BarWidget.qml in OmaPrayers (MIT, Copyright (c) 2026 Salem
// Sayed); see LICENSE and UPSTREAM.md beside this file. Drawn as the rest of
// the bar since plan 220: a bar button (the icon-only label as an icon), no
// hover fill, a pointing hand on the strip, and the bar's tooltip.
Item {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null
    // Set by BarSection in a left/right bar.
    property bool vertical: false

    readonly property var host: {
        const entry = Plugins.roles.prayers;
        return entry && entry.id === root.pluginId ? entry.instance : null;
    }
    readonly property bool ready: host !== null
    readonly property string displayText: ready ? Model.barText(host.nextEvent, host.nowTick, host.language, host.barDisplay, host.timeFormat) : ""
    readonly property bool iconOnly: displayText === "\ueed3"
    readonly property bool stripMode: ready && host.barDisplay === "Strip + countdown" && !vertical
    readonly property color tone: ready && host.prayerSoon ? Theme.accent : Theme.barForeground
    readonly property real dim: ready && host.unavailable ? 0.5 : 1

    implicitWidth: !ready ? 0 : stripMode ? stripRow.implicitWidth + Theme.gap * 2 : button.implicitWidth
    implicitHeight: stripMode ? Config.barThickness : button.implicitHeight

    function onClick(buttonCode: int): void {
        if (buttonCode === Qt.RightButton)
            host.refresh();
        else if (buttonCode === Qt.MiddleButton)
            host.cycleBarDisplay();
        else
            Quickshell.execDetached(["qs", "ipc", "--pid", String(Quickshell.processId), "call", "panel", "toggle", root.pluginId]);
    }

    BarButton {
        id: button

        anchors.fill: parent
        visible: root.ready
        vertical: root.vertical
        inBar: true
        glyph: !root.stripMode && root.iconOnly ? root.displayText : ""
        text: root.stripMode || root.iconOnly ? "" : root.displayText
        color: root.tone
        opacity: root.dim
        onClicked: b => root.onClick(b)
    }

    Row {
        id: stripRow

        visible: root.stripMode
        anchors.centerIn: parent
        spacing: Math.round(Theme.gap / 2)
        opacity: root.dim
        LayoutMirroring.enabled: root.ready && root.host.isArabic
        LayoutMirroring.childrenInherit: true

        Item {
            id: miniStrip

            readonly property var segments: root.ready ? root.host.daySegments : []

            anchors.verticalCenter: parent.verticalCenter
            width: Math.round(Theme.fontSize * 2.8)
            height: Math.round(Theme.fontSize * 0.66)

            // Fraction-based x positions do not inherit LayoutMirroring.
            function place(fraction: real, itemWidth: real): real {
                return root.host && root.host.isArabic ? width - fraction * width - itemWidth : fraction * width;
            }

            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: Qt.rgba(root.tone.r, root.tone.g, root.tone.b, 0.13)
            }

            Repeater {
                model: miniStrip.segments

                Rectangle {
                    required property var modelData

                    x: miniStrip.place((modelData.start - miniStrip.segments[0].start) / 1440, width)
                    width: 1
                    height: miniStrip.height
                    color: Qt.rgba(root.tone.r, root.tone.g, root.tone.b, 0.42)
                }
            }

            Rectangle {
                visible: miniStrip.segments.length > 0
                x: miniStrip.place(root.ready ? root.host.dayFraction : 0, width)
                width: 2
                height: parent.height
                color: Theme.accent
            }
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.ready ? Model.remaining(root.host.nextEvent, root.host.nowTick, root.host.language) : ""
            color: root.tone
            font.family: root.ready && root.host.isArabic ? root.host.arabicFont : Theme.fontFamily
            font.pixelSize: Theme.font.body
        }
    }

    // Passive: the tooltip's hover, over the button and the strip alike.
    HoverHandler {
        id: hover
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.stripMode
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: event => root.onClick(event.button)
    }

    // Hover line (next prayer, time, method); the window exists only while
    // it shows. In the names' language, so it mirrors with them, as the strip
    // does (plan 109).
    BarTooltip {
        target: root
        shown: hover.hovered && root.ready
        text: root.host ? root.host.tooltipText : ""
        fontFamily: root.host && root.host.isArabic ? root.host.arabicFont : Theme.fontFamily
        mirrored: root.ready && root.host.isArabic
    }
}
