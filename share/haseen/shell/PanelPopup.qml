import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Haseen
import qs.Haseen.Widgets
import "PanelPlacement.js" as Placement

// The popup window for one open panel plugin: a PanelCard (Omarchy's panel
// card, plan 115, and its motion, plan 219) on the bar edge, centered under
// (or beside) the bar widget whose click opened it, or under that panel's own
// widget when a key or the CLI opened it, or centered on the bar edge when
// that widget is not on the bar, or centered on the screen when the panel's
// `placement` setting is "center" (PanelPlacement.js). Escape or a click
// outside closes it.
//
// The shell keeps the window until the card has gone (`open` false, then
// `closed`), so its LazyLoader destroys it only after the fade. While it goes
// it takes no keyboard, no pointer and no focus grab, so the next panel or
// the window under it gets them at once.
//
// Placement "overlay" (haseen.menu, after Omarchy's menu) gives the panel the
// whole screen instead: an overlay layer that ignores exclusive zones, no
// PanelSurface chrome, no fade of its own nor the compositor's (the
// `haseen-overlay` layer rule in default/hypr/windowrules.lua). The panel
// draws its own scrim and card, closes on a click on the scrim, and handles
// Escape itself. The window never changes size while open, so the card never
// jumps when its rows change.
PanelWindow {
    id: popup

    required property string pluginId
    // The bar press that opened the panel (PanelPlacement.opener), the
    // panel's own widget measured when a key opened it, or null.
    property var opener: null
    // False once the shell has closed the panel: the card goes, then
    // `closed` tells the shell it may destroy the window.
    property bool open: true
    readonly property bool overlay: Plugins.settingsFor(pluginId).placement === "overlay"
    readonly property string placementSetting: Plugins.settingsFor(pluginId).placement || ""
    // Omarchy's panels sit gapsOut off the bar and off the screen's edges
    // (KeyboardPanel.qml:44,51): half of Hyprland's gaps_out (Theme.gapsOut).
    readonly property var placement: Placement.place(Config.barPosition, opener, implicitWidth, implicitHeight, Theme.gapsOut, Plugins.settingsFor(pluginId).placement)

    signal closeRequested
    // The card has gone: the shell may now destroy the window.
    signal closed

    anchors {
        top: popup.placement.top
        bottom: popup.placement.bottom
        left: popup.placement.left
        right: popup.placement.right
    }
    margins {
        top: popup.placement.marginTop
        bottom: popup.placement.marginBottom
        left: popup.placement.marginLeft
        right: popup.placement.marginRight
    }
    // Normal with no zone of its own (exclusiveZone stays 0); not set here, as
    // setting exclusiveZone switches the mode back to Normal.
    exclusionMode: popup.overlay ? ExclusionMode.Ignore : ExclusionMode.Normal
    implicitWidth: Math.max(card.implicitWidth, 1)
    implicitHeight: Math.max(popup.overlay ? card.surface.implicitHeight : card.windowHeight, 1)
    color: "transparent"
    // Going, it lets every click through to what is under it.
    mask: popup.open ? null : passThrough
    WlrLayershell.namespace: popup.overlay ? "haseen-overlay" : "haseen-panel"
    // Over a fullscreen window too, as Omarchy's panels are
    // (KeyboardPanel.qml:129-130): on the top layer a panel a key opened
    // over a fullscreen game or video took the keyboard while hidden behind
    // it (plan 219).
    WlrLayershell.layer: WlrLayer.Overlay
    // The keyboard is taken when the panel appears and then held on demand,
    // as Omarchy's KeyboardPanel does. Exclusive first, so Escape and Enter
    // reach the panel however it was opened: plain OnDemand only gave it the
    // keyboard after a click inside it. OnDemand once the window is active, so
    // the compositor goes back to normal pointer handling and a click outside
    // clears the focus grab below and closes the panel. Under Exclusive that
    // click never cleared the grab. The panel keeps the keyboard because it
    // already has it. PanelCard keeps the flag: set once its window is
    // active, cleared whenever the panel opens, so one reopened during its
    // close fade (the same window) takes the keyboard again too.
    property alias focusPrimed: card.focusPrimed
    WlrLayershell.keyboardFocus: !popup.open ? WlrKeyboardFocus.None : focusPrimed ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive

    Region {
        id: passThrough
    }

    // A screenshot holds the grab instead of closing the panel (plan 184),
    // then the panel takes the keyboard again, as when it appeared.
    CaptureFocusGrab {
        windows: [popup]
        active: popup.visible && popup.open
        ignoresCapture: Plugins.roles.capture !== undefined && Plugins.roles.capture.id === popup.pluginId
        onCleared: popup.closeRequested()
        onResumed: popup.focusPrimed = false
    }

    // Escape closes the panel whatever item inside it has focus. A key handler
    // on the surface only saw the key when nothing below it took the press:
    // in the theme and background pickers the focused grid cell's press never
    // reached it (releases did), so Escape did nothing. A window shortcut runs
    // before item delivery. An overlay panel gives Escape a first meaning of
    // its own (the menu clears its search), so it handles the key itself.
    Shortcut {
        sequence: "Escape"
        context: Qt.WindowShortcut
        enabled: !popup.overlay && popup.open
        onActivated: popup.closeRequested()
    }

    PanelCard {
        id: card

        anchors.fill: parent
        pluginId: popup.pluginId
        screen: popup.screen
        open: popup.open
        overlay: popup.overlay
        placementSetting: popup.placementSetting
        opener: popup.opener
        placement: popup.placement
        onClosed: popup.closed()
        // Arabic and any right-to-left language mirror a native panel's
        // layout (plan 109): rows run from the right, chevrons and sliders
        // follow. A panel keeps unmirrored what must not flip (media
        // transport, a seek bar) by setting LayoutMirroring.enabled false on
        // that item. Omarchy and DMS panels keep the layout they were written
        // for; one that reads Commons.I18n.rightToLeft can mirror itself.
        LayoutMirroring.enabled: I18n.rightToLeft && (Plugins.registry[popup.pluginId] || {}).compat === ""
        LayoutMirroring.childrenInherit: true
    }
}
