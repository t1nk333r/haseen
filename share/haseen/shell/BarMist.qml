import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Haseen

// A soft mist behind the transparent bar when the wallpaper strip under it
// cannot hold readable contrast on its own (plan 211). Adapted from Omarchy
// shell/plugins/bar/Bar.qml BarMistPanel, v4.6.0-rc2 (MIT, Copyright (c)
// David Heinemeier Hansson): the same depth, gradient and fades, tinted with
// the bar's background token. Changes: haseen's Config and Theme, and it
// exists only while shell.qml's LazyLoader wants it (bar.transparent and
// bar.mist both on), not for every bar.
//
// A plain gradient, no blur. It lives on the bottom layer, under every
// window, so it softens only the wallpaper; it takes no input and reserves
// no space. While the wallpaper is readable it stays mapped and empty, so a
// fade-in does not lose its first frames to a layer surface remap. Its
// buffer is the strip and half again (about 1920 x 42 px at a 28 px bar).
PanelWindow {
    id: mist

    // FrameTextColor's answer: the wallpaper needs the mist.
    property bool shown: false
    readonly property string position: Config.barPosition
    readonly property bool vertical: Config.barVertical
    readonly property bool near: position === "top" || position === "left"
    readonly property int depth: Math.round(Config.barThickness * 1.5)
    readonly property color tint: Theme.bar.background
    property real level: shown ? 1 : 0

    // Omarchy's timings: 180 ms in, 156 ms out.
    Behavior on level {
        NumberAnimation {
            duration: mist.shown ? 180 : 156
            easing.type: Easing.OutCubic
        }
    }

    // The tint at Omarchy's alpha for a stop, read from the screen edge.
    function at(edgeAlpha: real, innerAlpha: real): color {
        return Qt.rgba(tint.r, tint.g, tint.b, near ? edgeAlpha : innerAlpha);
    }

    color: "transparent"
    surfaceFormat.opaque: false
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "haseen-bar-mist"
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region {}

    anchors {
        top: mist.position === "top" || mist.vertical
        bottom: mist.position === "bottom" || mist.vertical
        left: mist.position === "left" || !mist.vertical
        right: mist.position === "right" || !mist.vertical
    }
    implicitWidth: vertical ? depth : 0
    implicitHeight: vertical ? 0 : depth

    Rectangle {
        visible: mist.level > 0
        anchors.fill: parent
        opacity: mist.level
        gradient: Gradient {
            orientation: mist.vertical ? Gradient.Horizontal : Gradient.Vertical

            GradientStop { position: 0.00; color: mist.at(0.62, 0.00) }
            GradientStop { position: 0.14; color: mist.at(0.61, 0.02) }
            GradientStop { position: 0.28; color: mist.at(0.54, 0.10) }
            GradientStop { position: 0.42; color: mist.at(0.40, 0.24) }
            GradientStop { position: 0.58; color: mist.at(0.24, 0.40) }
            GradientStop { position: 0.72; color: mist.at(0.10, 0.54) }
            GradientStop { position: 0.86; color: mist.at(0.02, 0.61) }
            GradientStop { position: 1.00; color: mist.at(0.00, 0.62) }
        }
    }
}
