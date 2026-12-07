import QtQuick
import qs.Haseen
import qs.Haseen.Widgets
import "../../Haseen/BorderGeometry.js" as Geometry
import "Osd.js" as Osd

// The OSD card (Osd.js levelCard / layoutCard / lockCard), which CardWindow
// shows in its overlay. A file of its own so a test can build and draw it in
// the offscreen engine, where no PanelWindow exists.
//
// The card is Omarchy 4.6's (shell/plugins/osd/Osd.qml at v4.6.0-rc2, MIT,
// Copyright (c) David Heinemeier Hansson; plan 221), built from measured
// columns: 16 px padding and gap, two thirds of the gap between a glyph and
// a message (:27-33); the glyph at display-large in a column as wide as its
// ink, pinned on a level card to the widest volume glyph (:37-45, :154-167);
// a square-ended level bar space(142) x 6 on a track of the text colour at
// 0.45, its fill easing over 140 ms (:168-186); the percent and the message
// at title size, bold (:88-100, :187-200); and the [popups] border spec,
// gradient included (:136-145).
Item {
    id: root

    // The card to draw: { glyph, text, label, value, dim }.
    property var card: ({ glyph: "", text: "", label: "", value: 0, dim: false })
    readonly property bool level: card.label === ""
    // A lock card's line is interface text (Osd.js N_); a layout card's is
    // the layout's own name, shown as Hyprland gives it.
    readonly property bool lockLine: !level && card.text === "" && card.glyph !== Osd.KEYBOARD
    readonly property string message: level ? I18n.formatNumber(Math.round(card.value * 100), 0) + "%" : lockLine ? I18n.tr(card.label) : card.label

    readonly property int pad: Theme.space(16)
    readonly property int gap: Theme.space(16)
    // A glyph beside words reads airier than it measures, so the words take
    // two thirds of the gap; the bar's hard edge keeps all of it.
    readonly property int messageGap: Math.round(gap * 2 / 3)
    readonly property int barWidth: Theme.space(142)
    readonly property int maxMessageWidth: Theme.space(190)
    // Nerd Font glyphs draw outside their cell: the column is the ink's.
    readonly property int iconInkWidth: Math.ceil(iconMetrics.tightBoundingRect.width)
    readonly property int iconWidth: card.text !== "" ? Math.ceil(codeMetrics.advanceWidth) : level ? Math.max(iconInkWidth, Math.ceil(widestMetrics.tightBoundingRect.width)) : iconInkWidth
    // As wide as the longest percentage, so the digits do not jitter.
    readonly property int valueWidth: Math.ceil(Math.max(valueMetrics.advanceWidth, messageMetrics.advanceWidth))
    readonly property int messageWidth: Math.min(Math.ceil(messageMetrics.advanceWidth), maxMessageWidth)
    readonly property int contentWidth: level ? iconWidth + gap + barWidth + gap + valueWidth : iconWidth + messageGap + messageWidth
    readonly property color textColor: card.dim ? Theme.subtle(Theme.popups.background) : Theme.popups.text

    implicitWidth: cardBox.implicitWidth
    implicitHeight: cardBox.implicitHeight

    TextMetrics {
        id: messageMetrics

        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.title
        font.bold: true
        text: root.message
    }

    TextMetrics {
        id: valueMetrics

        font: messageMetrics.font
        text: I18n.formatNumber(100, 0) + "%"
    }

    TextMetrics {
        id: iconMetrics

        font.family: Theme.fontMono
        font.pixelSize: Theme.font.displayLarge
        text: root.card.glyph
    }

    TextMetrics {
        id: widestMetrics

        font: iconMetrics.font
        text: Osd.widestIcon
    }

    TextMetrics {
        id: codeMetrics

        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.heading
        font.bold: true
        text: root.card.text
    }

    Rectangle {
        id: cardBox

        readonly property var borderSpec: Theme.popups.borderSpec
        // The widest side, so the content clears a thicker one (plan 224).
        readonly property int borderInset: borderSpec ? Math.max(0, borderSpec.widths ? Geometry.maxWidth(borderSpec.widths) : borderSpec.width || 0) : 0
        // A gradient, or widths that differ per side: a BorderRing, since
        // Rectangle.border paints one even colour (plan 224).
        readonly property bool ringBorder: Geometry.needsOverlay(borderSpec)

        // Whole pixels, so the window is exactly the card and no edge of the
        // border is cut (Osd.js extent, plan 139).
        implicitWidth: Osd.extent(root.contentWidth, 0, root.pad + borderInset)
        implicitHeight: Osd.extent(Theme.font.displayLarge, 0, root.pad + borderInset)
        color: Theme.alpha(Theme.background, 0.97)
        radius: Theme.radius
        border.color: ringBorder ? "transparent" : borderSpec.color
        border.width: ringBorder ? 0 : borderInset
        // Its own layer surface: in a right-to-left language the row runs
        // from the right and the level fills from the right (plan 109).
        LayoutMirroring.enabled: I18n.rightToLeft
        LayoutMirroring.childrenInherit: true

        Loader {
            anchors.fill: parent
            active: cardBox.ringBorder
            z: 1

            sourceComponent: BorderRing {
                spec: cardBox.borderSpec
                radius: cardBox.radius
            }
        }

        Row {
            id: row

            anchors.fill: parent
            anchors.margins: root.pad + cardBox.borderInset
            spacing: root.level ? root.gap : root.messageGap

            Item {
                width: root.iconWidth
                height: parent.height

                // The glyph's ink flush in its column, centred when the
                // column is pinned wider than this glyph.
                Text {
                    x: Math.round((root.iconWidth - root.iconInkWidth) / 2 - iconMetrics.tightBoundingRect.x)
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.card.text === ""
                    text: root.card.glyph
                    textFormat: Text.PlainText
                    font: iconMetrics.font
                    // Off or muted: the glyph steps back, still readable (3:1).
                    color: root.textColor
                }

                // The layout code where the glyph would be.
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.card.text !== ""
                    text: root.card.text
                    textFormat: Text.PlainText
                    color: Theme.accent
                    font: codeMetrics.font
                }
            }

            Rectangle {
                width: root.barWidth
                height: Math.max(Theme.space(6), Theme.spacing.sm)
                anchors.verticalCenter: parent.verticalCenter
                visible: root.level
                color: Theme.alpha(Theme.popups.text, 0.45)

                Rectangle {
                    // Anchored, not at x 0, so a mirrored card fills from the right.
                    anchors.left: parent.left
                    width: parent.width * root.card.value
                    height: parent.height
                    color: root.card.dim ? Theme.muted : Theme.accent

                    Behavior on width {
                        NumberAnimation {
                            duration: Theme.duration(140)
                            easing.type: Easing.OutCubic
                        }
                    }
                }
            }

            // The percent hugs the card's edge; the slack lands in the gap
            // after the bar. A lock or layout card's message reads from the
            // start, elided past 190 px.
            Text {
                width: root.level ? root.valueWidth : root.messageWidth
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: root.level ? Text.AlignRight : Text.AlignLeft
                text: root.message
                textFormat: Text.PlainText
                font: messageMetrics.font
                // "Caps Lock off" is the message: it stays in the text colour.
                color: root.level ? root.textColor : Theme.popups.text
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }
    }
}
