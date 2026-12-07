// Adapted from Omarchy shell/Ui/BorderSurface.qml and the menu card in
// shell/plugins/menu/Menu.qml. MIT, Copyright (c) David Heinemeier Hansson.
// haseen: theme tokens from qs.Haseen; children place themselves inside the
// insets rather than in a padded box.
import QtQuick
import qs.Haseen
import "../BorderGeometry.js" as Geometry

// The card Omarchy draws its menu, clipboard and emoji pickers on
// (Menu.qml:1306-1316, Clipboard.qml:337-346, Emojis.qml:175-184): the
// [menu] background, the [menu] border, which is the Hyprland active border
// and its gradient where the theme has one (Theme.menu.borderSpec), and
// Hyprland's rounding. haseen.menu, the launcher, the clipboard and the
// emoji picker share it (plan 223). It has a fixed size: anchor children to
// the `content*` insets, the border plus `padding` on each side.
Rectangle {
    id: root

    property var borderSpec: Theme.menu.borderSpec
    // Omarchy's panelPadding, 18 px at the base size (Menu.qml:126).
    property int padding: MenuMetrics.contentMargin

    readonly property var borderWidths: {
        const w = borderSpec && borderSpec.width > 0 ? borderSpec.width : 0;
        return borderSpec && borderSpec.widths ? borderSpec.widths : { top: w, right: w, bottom: w, left: w };
    }
    readonly property bool ringBorder: Geometry.maxWidth(borderWidths) > 0 && (!!(borderSpec && borderSpec.gradient && borderSpec.gradient.enabled) || !Geometry.isUniform(borderWidths))
    readonly property int contentTop: padding + borderWidths.top
    readonly property int contentRight: padding + borderWidths.right
    readonly property int contentBottom: padding + borderWidths.bottom
    readonly property int contentLeft: padding + borderWidths.left
    readonly property real contentWidth: Math.max(0, width - contentLeft - contentRight)
    readonly property real contentHeight: Math.max(0, height - contentTop - contentBottom)

    color: Theme.menu.background
    radius: Theme.radius
    // A flat, even border is Rectangle.border; a gradient or uneven one is a
    // ring (BorderRing), as PanelSurface draws them.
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
}
