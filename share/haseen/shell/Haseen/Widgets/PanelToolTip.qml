// Adapted from Omarchy shell/Ui/PanelToolTip.qml. MIT, Copyright (c) David
// Heinemeier Hansson.
// haseen: theme tokens from qs.Haseen; the card is a PanelSurface, so a
// gradient [tooltip] border draws as the panel card's does.
import QtQuick
import QtQuick.Controls
import qs.Haseen

// The hint over a control inside a panel (plan 219): declare it inside the
// hovered item and bind `visible` to the hover, e.g.
//
//   PanelToolTip {
//       visible: mouse.containsMouse
//       text: I18n.tr("Forget network")
//   }
//
// Omarchy's look: the [tooltip] surface, its border, Hyprland's rounding,
// body-small text, control padding inside the border, and a 400 ms delay so
// a pointer passing over a row of buttons shows nothing
// (PanelToolTip.qml:22-51). The bar's own tooltip is BarTooltip.
ToolTip {
    id: root

    property color panelForeground: Theme.tooltip.text
    property color panelBackground: Theme.tooltip.background
    property var panelBorderSpec: Theme.tooltip.borderSpec
    property string fontFamily: Theme.font.family
    property real fontSize: Theme.font.bodySmall

    readonly property var _widths: {
        const s = panelBorderSpec;
        const w = s && s.width > 0 ? s.width : 0;
        return s && s.widths ? s.widths : { top: w, right: w, bottom: w, left: w };
    }

    delay: 400
    padding: 0

    background: PanelSurface {
        padding: 0
        color: root.panelBackground
        borderSpec: root.panelBorderSpec
    }

    contentItem: Text {
        textFormat: Text.PlainText
        text: root.text
        color: root.panelForeground
        font.family: root.fontFamily
        font.pixelSize: root.fontSize
        // Wraps only once an instance caps the tooltip's width.
        wrapMode: Text.WordWrap
        leftPadding: root._widths.left + Theme.spacing.controlPaddingX
        rightPadding: root._widths.right + Theme.spacing.controlPaddingX
        topPadding: root._widths.top + Theme.spacing.controlPaddingY
        bottomPadding: root._widths.bottom + Theme.spacing.controlPaddingY
    }
}
