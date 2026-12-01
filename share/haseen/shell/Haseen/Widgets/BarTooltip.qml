import QtQuick
import Quickshell
import qs.Haseen

// A bar widget's hover text, after Omarchy 4.6's tooltips on its bar
// indicators (b02dd992d, pull request 19205; plan 207). Its own window beside
// `target`, away from the bar's edge, that exists only while `shown` and there
// is text: nothing stays on screen. `text` is already in the interface
// language (I18n.tr at the caller), one line per state. The look is the
// indicators' own tooltip (haseen.indicators/Widget.qml).
LazyLoader {
    id: root

    property Item target: null
    property string text: ""
    property bool shown: false

    active: shown && target !== null && text !== ""

    PopupWindow {
        // Opens away from the bar edge, whichever edge that is.
        readonly property string pos: Config.barPosition
        readonly property int away: pos === "bottom" ? Edges.Top : pos === "left" ? Edges.Right : pos === "right" ? Edges.Left : Edges.Bottom

        visible: true
        color: "transparent"
        anchor.item: root.target
        anchor.edges: away
        anchor.gravity: away
        anchor.margins.top: pos === "top" ? Theme.gap : 0
        anchor.margins.bottom: pos === "bottom" ? Theme.gap : 0
        anchor.margins.left: pos === "left" ? Theme.gap : 0
        anchor.margins.right: pos === "right" ? Theme.gap : 0
        implicitWidth: Math.ceil(label.implicitWidth) + Theme.gap * 2
        implicitHeight: Math.ceil(label.implicitHeight) + Theme.gap * 2

        Rectangle {
            anchors.fill: parent
            color: Theme.surface
            radius: Theme.radius
            border.width: Theme.borderWidth
            border.color: Theme.border
            // The tooltip's own window; the bar itself is never mirrored.
            LayoutMirroring.enabled: I18n.rightToLeft
            LayoutMirroring.childrenInherit: true

            Text {
                id: label
                anchors.centerIn: parent
                text: root.text
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignHCenter
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.body
            }
        }
    }
}
