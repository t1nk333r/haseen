import QtQuick
import Quickshell
import Quickshell.Wayland
import "ShowDesktop.js" as SD

// The hot corner of one screen (plan 304): a transparent square, `size`
// pixels a side, in the chosen corner. It draws nothing and reserves
// nothing. The pointer has to rest in it for the dwell, with no button held,
// before it asks the service to toggle; passing by does nothing. A file of
// its own, loaded by URL, so Service.qml compiles where no PanelWindow
// backend exists (the offscreen engine of the tests).
//
// Unlike haseen.stage's edge strip, the square ignores the bar's exclusive
// zone and sits on the Overlay layer: a pointer thrown into a corner stops
// on the screen's last pixel, which is the bar's when the bar is on that
// edge. It covers those few pixels of the bar's end; the bar's first and
// last widgets are wider than the default 4 px. While the corner may not
// fire (the lock, a game, a fullscreen window) its input mask is empty, so
// every click goes through to what lies under it.
PanelWindow {
    id: corner

    // Set by the service's loader.
    property var service: null
    property var cornerScreen: null

    readonly property var sides: SD.anchors(service ? service.cfg.corner : "off")
    readonly property string quiet: service ? service.quietReason(cornerScreen, 0) : "off"
    readonly property bool armed: quiet === ""

    screen: cornerScreen
    anchors {
        left: sides.left
        right: sides.right
        top: sides.top
        bottom: sides.bottom
    }
    implicitWidth: service ? service.cfg.size : 4
    implicitHeight: service ? service.cfg.size : 4
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    surfaceFormat.opaque: false
    mask: Region {
        width: corner.armed ? corner.width : 0
        height: corner.armed ? corner.height : 0
    }
    WlrLayershell.namespace: "haseen-show-desktop-corner"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    onArmedChanged: if (!armed)
        dwell.stop()

    MouseArea {
        id: area

        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        // A press in the corner is not a push: something is being dragged
        // there, or the click was meant for the bar under it.
        onPressed: dwell.stop()
        onContainsMouseChanged: {
            if (containsMouse && pressedButtons === Qt.NoButton && corner.armed)
                dwell.restart();
            else
                dwell.stop();
        }
    }

    // haseen:ui-timeout
    Timer {
        id: dwell

        interval: Math.max(1, corner.service ? corner.service.cfg.dwell : 150)
        repeat: false
        onTriggered: {
            if (corner.service && area.containsMouse && area.pressedButtons === Qt.NoButton)
                corner.service.cornerPush(corner.cornerScreen, area.pressedButtons);
        }
    }
}
