// Adapted from Omarchy shell/Ui/KeyboardPanel.qml and PopupCard.qml (the
// card) and Ui/BorderSurface.qml. MIT, Copyright (c) David Heinemeier Hansson.
// haseen: sized to its content, theme tokens from qs.Haseen.
import QtQuick
import qs.Haseen
import "../BorderGeometry.js" as Geometry

// The card a panel lives in, as Omarchy draws its panels' card: the
// [popups] background, the Hyprland active border (its gradient where the
// theme has one) max(1, space(2)) = 2 px wide, Hyprland's corner rounding and
// popup-padding (14 px) inside the border (KeyboardPanel.qml:45,48,391-399;
// PopupCard.qml:14,17-18,151-157). Sized to its content. A theme that gives
// the sides different widths (`border-width: 2 0`, or a `border-width-top`
// key) gets them, inset per side, as BorderSurface draws them.
Rectangle {
    id: root

    default property alias content: box.data
    property int padding: Theme.spacing.popupPadding
    property var borderSpec: Theme.popups.borderSpec
    // Off for a panel that draws its own card (PanelPopup's overlay).
    property bool bordered: true

    readonly property int borderInset: bordered && borderSpec && borderSpec.width > 0 ? borderSpec.width : 0
    // Each side's width; zero everywhere while unbordered.
    readonly property var borderWidths: {
        if (!bordered || !borderSpec)
            return { top: 0, right: 0, bottom: 0, left: 0 };
        const w = borderSpec.width > 0 ? borderSpec.width : 0;
        return borderSpec.widths || { top: w, right: w, bottom: w, left: w };
    }
    readonly property bool gradientBorder: !!(borderSpec && borderSpec.gradient && borderSpec.gradient.enabled)
    // Rectangle.border paints one flat width; anything else is a ring.
    readonly property bool ringBorder: Geometry.maxWidth(borderWidths) > 0 && (gradientBorder || !Geometry.isUniform(borderWidths))

    implicitWidth: box.childrenRect.width + padding * 2 + borderWidths.left + borderWidths.right
    implicitHeight: box.childrenRect.height + padding * 2 + borderWidths.top + borderWidths.bottom
    color: Theme.popups.background
    radius: Theme.radius
    border.color: ringBorder ? "transparent" : (borderSpec ? borderSpec.color : "transparent")
    border.width: ringBorder ? 0 : borderWidths.top

    Loader {
        anchors.fill: parent
        active: root.ringBorder
        z: 1

        sourceComponent: BorderRing {
            spec: ({
                    color: root.borderSpec.color,
                    width: root.borderWidths.top,
                    widths: root.borderWidths,
                    gradient: root.borderSpec.gradient
                })
            radius: root.radius
        }
    }

    Item {
        id: box
        x: root.padding + root.borderWidths.left
        y: root.padding + root.borderWidths.top
        width: childrenRect.width
        height: childrenRect.height
    }
}
