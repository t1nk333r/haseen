// Adapted from Omarchy shell/Ui/OpticalGlyph.qml (v4.6.0-rc2). MIT,
// Copyright (c) David Heinemeier Hansson.
// haseen: Theme tokens, the shell's icon font, no debug outlines (plan 220).
import QtQuick
import qs.Haseen

// An icon glyph whose ink, not its line box, is `paintedSize` across: Nerd
// Font icons come with very different amounts of empty room around them, so
// drawn at one font size some look a size bigger than their neighbors. The
// glyph is measured, scaled until its larger ink side is paintedSize and
// centered on its ink in this item. With paintedSize 0 it is drawn as text at
// fontSize, centered on its line box.
Item {
    id: root

    property string text: ""
    property string fontFamily: Theme.fontMono
    property real fontSize: Theme.barMetrics.iconFont
    property real paintedSize: 0
    property color color: Theme.barForeground

    // fonts-ignore: fontSize (a bar token by default) in whole pixels
    readonly property int renderedFontSize: Math.max(1, Math.round(fontSize))
    // Tight bounds come back in whole pixels, which at bar sizes adds a pixel
    // of ink that is not there and moves the glyph off center. Measured a
    // hundred times larger they stay on the outline.
    readonly property int metricsScale: 100
    readonly property rect ink: Qt.rect(glyphMetrics.tightBoundingRect.x / metricsScale, glyphMetrics.tightBoundingRect.y / metricsScale, glyphMetrics.tightBoundingRect.width / metricsScale, glyphMetrics.tightBoundingRect.height / metricsScale)
    readonly property real tightWidth: Math.max(1, ink.width)
    readonly property real tightHeight: Math.max(1, ink.height)
    readonly property real paintedScale: paintedSize > 0 ? Math.min(paintedSize, width, height) / Math.max(tightWidth, tightHeight) : 1
    readonly property real paintedWidth: tightWidth * paintedScale
    readonly property real paintedHeight: tightHeight * paintedScale
    readonly property real paintedCenterX: glyph.x + (ink.x + tightWidth / 2) * paintedScale
    readonly property real paintedCenterY: glyph.y + (glyph.baselineOffset + ink.y + tightHeight / 2) * paintedScale

    implicitWidth: Theme.barMetrics.iconCanvas
    implicitHeight: Theme.barMetrics.iconCanvas

    TextMetrics {
        id: glyphMetrics

        font.family: root.fontFamily
        // fonts-ignore: measured a hundred times larger, never drawn
        font.pixelSize: root.renderedFontSize * root.metricsScale
        text: root.text
    }

    Text {
        id: glyph

        textFormat: Text.PlainText
        x: root.width / 2 - (root.ink.x + root.tightWidth / 2) * root.paintedScale
        y: root.paintedSize > 0 ? root.height / 2 - (baselineOffset + root.ink.y + root.tightHeight / 2) * root.paintedScale : Math.round((root.height - height) / 2)
        text: root.text
        color: root.color
        font.family: root.fontFamily
        font.pixelSize: root.renderedFontSize
        transformOrigin: Item.TopLeft
        scale: root.paintedScale
        // Qt's own rendering for a scaled glyph, native rendering for
        // text, as Omarchy draws them (OpticalGlyph.qml:57-60).
        renderType: root.paintedSize > 0 ? Text.QtRendering : Text.NativeRendering
    }
}
