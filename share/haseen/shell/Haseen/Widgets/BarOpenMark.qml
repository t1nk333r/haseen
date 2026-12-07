// Adapted from Omarchy shell/plugins/bar/Bar.qml (v4.6.0-rc2, the slot's
// openPanelIndicator, lines 3242-3270). MIT, Copyright (c) David Heinemeier
// Hansson.
// haseen: its own component on Theme tokens, laid over a bar slot or a bar
// button (plan 220).
import QtQuick
import qs.Haseen

// The open-panel mark: a 2 px accent bar on the inner edge of a bar widget
// while the panel it opens is open. It sits on the edge that faces the
// desktop, so it underlines a top bar, overlines a bottom one and points in
// from a side bar: at the panel, which opens on that side. At least 10 px
// long, else 55% of the widget along the bar. Fills its parent.
Item {
    id: root

    property bool shown: false
    readonly property string position: Config.barPosition
    readonly property bool vertical: position === "left" || position === "right"
    readonly property int inset: Theme.space(2)
    readonly property real extent: Math.max(Theme.space(10), Math.round((vertical ? height : width) * 0.55))

    anchors.fill: parent
    z: 50

    Rectangle {
        visible: opacity > 0
        opacity: root.shown ? 0.9 : 0
        color: Theme.accent
        width: root.vertical ? Theme.space(2) : root.extent
        height: root.vertical ? root.extent : Theme.space(2)
        radius: Math.min(width, height) / 2
        x: root.vertical ? (root.position === "left" ? root.width - width - root.inset : root.inset) : Math.floor((root.width - width) / 2)
        y: root.vertical ? Math.floor((root.height - height) / 2) : (root.position === "top" ? root.height - height - root.inset : root.inset)

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.duration(120)
                easing.type: Easing.OutCubic
            }
        }
    }
}
