import QtQuick
import Quickshell
import qs.Haseen

// Hover tooltip for adapted bar widgets (Omarchy's bar.showTooltip). The
// popup window exists only while a target is hovered with non-empty text.
// OmarchyHost waits Omarchy's 400 ms before it sets the target; this draws
// Omarchy's bubble (shell/plugins/bar/Bar.qml, v4.6.0-rc2, lines 2146-2166;
// MIT, Copyright (c) David Heinemeier Hansson; plan 220): Theme.tooltip
// colours and border, 10 px by 7 px of padding, 6 px from the widget.
LazyLoader {
    id: tip

    property Item target: null
    property string text: ""
    readonly property bool atBottom: Config.barPosition === "bottom"
    // A plugin's tooltip can be a paragraph; past this it wraps instead of
    // running off the screen.
    readonly property real maxLabelWidth: Theme.fontSize * 32

    active: target !== null && text !== ""

    PopupWindow {
        id: tipWindow

        readonly property var ring: Theme.tooltip.borderSpec

        visible: true
        color: "transparent"
        anchor.item: tip.target
        anchor.edges: tip.atBottom ? Edges.Top : Edges.Bottom
        anchor.gravity: tip.atBottom ? Edges.Top : Edges.Bottom
        anchor.margins.top: tip.atBottom ? 0 : Theme.space(6)
        anchor.margins.bottom: tip.atBottom ? Theme.space(6) : 0
        implicitWidth: Math.ceil(label.width) + Theme.space(10) * 2
        implicitHeight: Math.ceil(label.implicitHeight) + Theme.space(7) * 2

        Rectangle {
            anchors.fill: parent
            color: Theme.tooltip.background
            radius: Theme.cornerRadius
            border.width: tipWindow.ring.width
            border.color: tipWindow.ring.color

            Text {
                id: label
                anchors.centerIn: parent
                // implicitWidth stays the unwrapped width, so this has no loop.
                width: Math.min(implicitWidth, tip.maxLabelWidth)
                wrapMode: Text.Wrap
                text: tip.text
                textFormat: Text.PlainText
                color: Theme.tooltip.text
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.body
            }
        }
    }
}
