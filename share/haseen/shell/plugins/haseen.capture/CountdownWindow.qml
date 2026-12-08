import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Haseen
import qs.Haseen.Widgets
import "Model.js" as Model

// The delay's countdown (plan 241): while a screenshot or video waits out its
// 3, 5 or 10 s delay, a small pill in the recording pill's spot, beside the
// bar on the screen the capture takes, with the delay's mark and the seconds
// left. It exists only while the countdown runs (the service's LazyLoader),
// leaves the screen 300 ms before the capture so it is never in it, and
// takes no keyboard or pointer. A file of its own, loaded by URL, as
// PillWindow.qml.
PanelWindow {
    id: win

    // The haseen.capture Service, set by its loader.
    property var service: null
    readonly property bool top: Config.barPosition !== "bottom"

    // Placed once, by the service when the capture is asked for.
    screen: service ? service.countdownScreen : null
    anchors.top: win.top
    anchors.bottom: !win.top
    exclusionMode: ExclusionMode.Normal
    margins.top: win.top ? Theme.gapsOut : 0
    margins.bottom: win.top ? 0 : Theme.gapsOut
    implicitWidth: card.implicitWidth
    implicitHeight: card.implicitHeight
    color: "transparent"
    mask: Region {}
    WlrLayershell.namespace: "haseen-capture-countdown"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    Rectangle {
        id: card

        readonly property bool round: !win.service || win.service.settings.shape !== "theme"
        readonly property int padding: Theme.space(6)
        implicitWidth: row.implicitWidth + padding * 2
        implicitHeight: row.implicitHeight + padding * 2
        color: Theme.popups.background
        radius: round ? height / 2 : Theme.radius
        border.color: Theme.popups.border
        border.width: Math.max(1, Theme.borderWidth)
        // Its own layer surface: mirrored for a right-to-left language.
        LayoutMirroring.enabled: I18n.rightToLeft
        LayoutMirroring.childrenInherit: true

        Row {
            id: row

            anchors.centerIn: parent
            spacing: Theme.space(10)
            leftPadding: Theme.space(10)
            rightPadding: Theme.space(10)

            Glyph {
                anchors.verticalCenter: parent.verticalCenter
                glyph: Model.GLYPHS.delay
                color: Qt.alpha(Theme.popups.text, 0.7)
            }

            Text {
                objectName: "captureCountdownSeconds"
                anchors.verticalCenter: parent.verticalCenter
                text: win.service ? String(win.service.countdown) : ""
                color: Theme.popups.text
                font.family: Theme.fontMono
                font.pixelSize: Theme.font.title
            }
        }
    }
}
