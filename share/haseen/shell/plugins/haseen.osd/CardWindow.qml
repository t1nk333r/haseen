import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Haseen

// The OSD card (OsdCard.qml) in an overlay that takes no input. A file of
// its own, loaded by URL, so Service.qml compiles where no PanelWindow
// backend exists (the offscreen engine of tests/test-keyboard.sh) and only
// the window is missing there.
PanelWindow {
    id: win

    // The haseen.osd Service, set by its loader.
    property var service: null

    screen: service ? service.focusedScreen() : null
    anchors.bottom: true
    // Omarchy's OSD: 67 px above the screen edge (Style.space(67)).
    margins.bottom: Theme.space(67)
    exclusionMode: ExclusionMode.Ignore
    implicitWidth: osdCard.implicitWidth
    implicitHeight: osdCard.implicitHeight
    color: "transparent"
    mask: Region {}
    WlrLayershell.namespace: "haseen-osd"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    OsdCard {
        id: osdCard

        card: win.service ? win.service.card : ({ glyph: "", text: "", label: "", value: 0, dim: false })
    }
}
