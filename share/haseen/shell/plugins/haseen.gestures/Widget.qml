import QtQuick
import Quickshell
import qs.Haseen
import qs.Haseen.Widgets

// Touchpad gestures in the bar. Listed in the default bar.right, but takes no
// room until the `gestures` flag exists: the hardware quirk sets it on a
// machine with a touchpad, so a desktop never shows it and the user's
// shell.json is never rewritten to switch it on. While gestures are off the
// glyph dims to Omarchy's 0.45 for a widget that is off (WidgetButton.qml's
// `dimmed`, v4.6.0-rc2; plan 220), in the bar colour.
//
// Every click opens the panel, whose first row switches gestures off and on.
// omagesture's bar button (github.com/heroesofcode/omagesture, MIT, Copyright
// (c) 2026 Pedro Henrique) turned every gesture off on a right click; here
// that was one stray tap from losing them: under clickfinger a two-finger tap
// is a right click, and on io one in the overflow panel switched every swipe
// off with nothing said (2026-10-07).
BarButton {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property bool on: settings.enabled !== false

    visible: Flags.gestures
    implicitWidth: Flags.gestures ? contentWidth : 0
    glyph: "\u{F0821}"
    opacity: on ? 1 : 0.45

    onClicked: Quickshell.execDetached(["qs", "ipc", "--pid", String(Quickshell.processId), "call", "panel", "toggle", root.pluginId])
}
