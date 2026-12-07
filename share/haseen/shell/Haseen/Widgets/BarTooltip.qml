import QtQuick
import Quickshell
import qs.Haseen

// A bar widget's hover text, after Omarchy 4.6's bar tooltip (shell/plugins/
// bar/Bar.qml, v4.6.0-rc2, lines 1617-1677 and 2092-2166; MIT, Copyright (c)
// David Heinemeier Hansson; plans 207 and 220). Its own window beside
// `target`, away from the bar's edge, that exists only while it shows:
// nothing stays on screen.
// - It waits 400 ms after `shown` turns true, so a pointer passing over the
//   bar flashes nothing; while another bar tooltip shows, or hid less than
//   400 ms ago, it shows at once (BarTooltipWarmth.qml).
// - Omarchy's bubble: Theme.tooltip colours and border, 10 px by 7 px of
//   padding, 6 px from the widget.
// `text` is already in the interface language (I18n.tr at the caller), one
// line per state; past maxWidth it wraps.
Scope {
    id: root

    property Item target: null
    property string text: ""
    property bool shown: false
    property real maxWidth: Theme.fontSize * 32
    // A line in another script than the interface (the prayer names) takes
    // that script's font and direction.
    property string fontFamily: Theme.fontFamily
    property bool mirrored: I18n.rightToLeft
    readonly property bool wanted: shown && target !== null && text !== ""
    property bool revealed: false
    // The window's loader, as before (plan 207): whether it is up, and it.
    readonly property bool active: loader.active
    readonly property var item: loader.item

    function update(): void {
        if (!wanted) {
            delay.stop();
            if (revealed) {
                revealed = false;
                BarTooltipWarmth.hidden();
            }
            return;
        }
        if (revealed)
            return;
        if (BarTooltipWarmth.warm()) {
            revealed = true;
            BarTooltipWarmth.shown();
        } else {
            delay.restart();
        }
    }

    onWantedChanged: update()
    Component.onCompleted: update()
    Component.onDestruction: {
        if (revealed)
            BarTooltipWarmth.hidden();
    }

    // haseen:ui-timeout
    Timer {
        id: delay

        interval: BarTooltipWarmth.delay
        repeat: false
        onTriggered: {
            if (root.wanted && !root.revealed) {
                root.revealed = true;
                BarTooltipWarmth.shown();
            }
        }
    }

    LazyLoader {
        id: loader

        active: root.revealed && root.wanted

        PopupWindow {
            id: tipWindow

            // Opens away from the bar edge, whichever edge that is.
            readonly property string pos: Config.barPosition
            readonly property int away: pos === "bottom" ? Edges.Top : pos === "left" ? Edges.Right : pos === "right" ? Edges.Left : Edges.Bottom
            readonly property var ring: Theme.tooltip.borderSpec

            visible: true
            color: "transparent"
            anchor.item: root.target
            anchor.edges: away
            anchor.gravity: away
            anchor.margins.top: pos === "top" ? Theme.space(6) : 0
            anchor.margins.bottom: pos === "bottom" ? Theme.space(6) : 0
            anchor.margins.left: pos === "left" ? Theme.space(6) : 0
            anchor.margins.right: pos === "right" ? Theme.space(6) : 0
            implicitWidth: Math.ceil(label.width) + Theme.space(10) * 2
            implicitHeight: Math.ceil(label.implicitHeight) + Theme.space(7) * 2

            Rectangle {
                anchors.fill: parent
                color: Theme.tooltip.background
                radius: Theme.cornerRadius
                border.width: tipWindow.ring.width
                border.color: tipWindow.ring.color
                // The tooltip's own window; the bar itself is never mirrored.
                LayoutMirroring.enabled: root.mirrored
                LayoutMirroring.childrenInherit: true

                Text {
                    id: label
                    anchors.centerIn: parent
                    // implicitWidth stays the unwrapped width, so this has no loop.
                    width: Math.min(implicitWidth, root.maxWidth)
                    wrapMode: Text.Wrap
                    text: root.text
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.tooltip.text
                    font.family: root.fontFamily
                    font.pixelSize: Theme.font.body
                }
            }
        }
    }
}
