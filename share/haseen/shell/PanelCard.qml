// Adapted from Omarchy shell/Ui/KeyboardPanel.qml (the card's height, its
// cap, and its motion). MIT, Copyright (c) David Heinemeier Hansson.
// haseen: an Item inside PanelPopup's layer-shell window, which is sized to
// the card rather than to the screen.
import QtQuick
import qs.Haseen
import qs.Haseen.Widgets
import "PanelPlacement.js" as Placement

// One open panel's card (plan 219): a PanelSurface holding the panel plugin,
// and how it comes and goes. PanelPopup puts it in a window; a test puts it
// in a plain one.
//
// Motion is Omarchy's KeyboardPanel's (KeyboardPanel.qml:48-62,196-198,
// 267-276,523-541): the card fades in over 180 ms while it grows from 0.97 of
// its size out of the bar, from the point on its bar-facing edge nearest the
// widget, and goes the same way in 120 ms, both on Omarchy's ease-out, and
// not at all while Hyprland's animations are off. Once `open` turns false
// and the card has gone, `closed` tells the shell it may destroy the window.
// Content that arrives after the card is up (a scan, a device turning up)
// grows the card over 200 ms. The card is never taller than the screen less
// a top or bottom bar and gapsOut off each end; a panel taller than that
// scrolls inside it.
//
// Placement "overlay" (the menu) fills the window instead: no chrome, no
// motion, no cap; the panel draws its own card.
Item {
    id: card

    required property string pluginId
    property var screen: null
    property bool open: true
    property bool overlay: false
    // The panel's `placement` setting: "", "bar", "center" or "overlay".
    property string placementSetting: ""
    property string position: Config.barPosition
    // The window's opener and PanelPlacement.place() answer, for the point
    // the card grows from.
    property var opener: null
    property var placement: null

    readonly property alias surface: surface
    readonly property alias slot: slot

    // 0 gone, 1 shown: the card's opacity and, from 0.97, its scale.
    property real shown: 0
    property bool _closedSent: false
    // Height changes animate only once the card is up: its first frames
    // measure freshly built content, which must not grow in.
    property bool heightLive: false
    // The window asks for the keyboard exclusively until it is active, then
    // on demand (PanelPopup.qml). Cleared on every opening: a panel reopened
    // during its close fade keeps its window, which had stopped asking.
    property bool focusPrimed: false

    // The cap, the viewport inside the card (the panel, scrolled when it is
    // taller than the cap) and the card that holds it.
    readonly property int verticalInset: surface.padding * 2 + surface.borderWidths.top + surface.borderWidths.bottom
    readonly property int maxCardHeight: Placement.maxHeight(position, screen ? screen.height : 0, Config.barThickness, Theme.gapsOut)
    readonly property real viewportTarget: maxCardHeight > 0 ? Math.min(slot.height, Math.max(0, maxCardHeight - verticalInset)) : slot.height
    property real viewportHeight: 0
    readonly property real cardTargetHeight: viewportTarget + verticalInset
    // The height the window should be: the taller of the old and the new
    // card while the card grows or shrinks inside it, then the new one. Two
    // window resizes, not one a frame.
    property real windowHeight: 0

    readonly property bool _alongSide: position === "left" || position === "right"
    // How far down the card sits in a window taller than it: against a top
    // or bottom bar, centered along a left or right one and on the screen.
    readonly property real cardOffset: {
        const spare = Math.max(0, height - surface.height);
        if (placementSetting === "center" || _alongSide)
            return Math.round(spare / 2);
        return position === "bottom" ? spare : 0;
    }
    readonly property var growFrom: Placement.growOrigin(position, opener, placement, surface.width, surface.height, placementSetting, _alongSide ? cardOffset : 0)

    signal closed

    function settle(): void {
        if (open && shown >= 1) {
            heightLive = true;
        } else if (!open && shown <= 0 && !_closedSent) {
            _closedSent = true;
            closed();
        }
    }

    function animateTo(target: real): void {
        fade.stop();
        const ms = overlay ? 0 : Theme.duration(target > 0 ? 180 : 120);
        if (ms <= 0 || shown === target) {
            shown = target;
            settle();
            return;
        }
        fade.from = shown;
        fade.to = target;
        fade.duration = ms;
        fade.start();
    }

    function resizeTo(target: real): void {
        grow.stop();
        const ms = Theme.duration(200);
        if (!heightLive || ms <= 0 || viewportHeight === target) {
            viewportHeight = target;
            windowHeight = cardTargetHeight;
            return;
        }
        windowHeight = Math.max(windowHeight, cardTargetHeight);
        grow.from = viewportHeight;
        grow.to = target;
        grow.duration = ms;
        grow.start();
    }

    focus: true
    implicitWidth: surface.implicitWidth
    onOpenChanged: {
        heightLive = false;
        if (open) {
            _closedSent = false;
            focusPrimed = false;
        }
        animateTo(open ? 1 : 0);
    }
    onCardTargetHeightChanged: resizeTo(viewportTarget)
    Component.onCompleted: {
        resizeTo(viewportTarget);
        animateTo(open ? 1 : 0);
    }

    Connections {
        target: surface.Window

        function onActiveChanged(): void {
            if (card.surface.Window.active && card.open)
                card.focusPrimed = true;
        }
    }

    NumberAnimation {
        id: fade

        target: card
        property: "shown"
        easing.type: Easing.Bezier
        easing.bezierCurve: Theme.easeOut
        onFinished: card.settle()
    }

    NumberAnimation {
        id: grow

        target: card
        property: "viewportHeight"
        easing.type: Easing.Bezier
        easing.bezierCurve: Theme.easeOut
        onFinished: card.windowHeight = card.cardTargetHeight
    }

    // The fade ends the close. This only makes sure a window whose
    // animation never ran (a surface the compositor stopped drawing) is not
    // kept: the 120 ms fade with room to spare.
    // haseen:ui-timeout
    Timer {
        interval: 400
        repeat: false
        running: !card.open && !card._closedSent
        onTriggered: {
            card.shown = 0;
            card.settle();
        }
    }

    PanelSurface {
        id: surface

        y: card.overlay ? 0 : card.cardOffset
        focus: true
        // Going, it takes no clicks or keys.
        enabled: card.open
        opacity: card.overlay ? 1 : card.shown
        transform: Scale {
            origin.x: card.growFrom.x
            origin.y: card.growFrom.y
            xScale: card.overlay ? 1 : 0.97 + 0.03 * card.shown
            yScale: xScale
        }

        // The panel at its own size, cropped while the card grows and
        // scrolled once it is taller than the card may be. Only then does
        // it take a drag or the wheel; a slider inside keeps its own drag.
        Flickable {
            id: viewport

            width: slot.width
            height: card.overlay ? card.height : card.viewportHeight
            contentWidth: slot.width
            contentHeight: slot.height
            clip: height < contentHeight - 0.5
            interactive: !card.overlay && contentHeight > card.viewportTarget + 0.5
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick

            PluginSlot {
                id: slot

                pluginId: card.pluginId
                kind: "panel"
                screen: card.screen
            }
        }
    }

    // Overlay: the panel fills the card and the surface draws nothing.
    Binding {
        target: slot
        property: "width"
        value: card.width
        when: card.overlay
    }
    Binding {
        target: slot
        property: "height"
        value: card.height
        when: card.overlay
    }
    Binding {
        target: surface
        property: "padding"
        value: 0
        when: card.overlay
    }
    Binding {
        target: surface
        property: "color"
        value: "transparent"
        when: card.overlay
    }
    Binding {
        target: surface
        property: "bordered"
        value: false
        when: card.overlay
    }
}
