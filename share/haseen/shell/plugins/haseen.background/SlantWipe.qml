// Adapted from Omarchy shell/plugins/background/Background.qml (the reveal
// mask). MIT, Copyright (c) David Heinemeier Hansson.
// haseen: the band is cut by shearing a layer, as SkewSlice cuts a slice,
// instead of Omarchy's masking effect (plan 223).
import QtQuick

// Omarchy's background reveal (Background.qml:487-512): a band slanted by
// `slant` (-0.18: its top edge sits 0.18 x the height right of its bottom
// edge) grows from the middle of the screen outward until it covers it. The
// content (the new picture, the wipe's own size) shows inside the band.
//
// Omarchy masks the picture with that band through a mask effect, which
// draws nothing on the software renderer haseen runs on, and haseen allows
// itself one shader (architecture §6). The band is a parallelogram, which is
// what SkewSlice already draws without a shader: the content goes into a
// layer with the inverse shear, and the layer, a plain rectangle of texture,
// is drawn sheared back. Both renderers draw a sheared texture.
Item {
    id: wipe

    property real progress: 0
    property real slant: -0.18
    // The picture, filling the wipe. Put no mouse area in it: on the software
    // renderer its coordinates are flipped (see `flipped`).
    default property alias content: frame.data

    readonly property real skew: Math.abs(slant) * height
    readonly property real shear: skew / Math.max(1, height)
    // How far each edge of the band travels: past the screen's corners at 1
    // (Background.qml:494-495).
    readonly property real reach: width / 2 + skew / 2 + 4
    readonly property real spread: reach * Math.max(0, Math.min(1, progress))
    // The band's bottom-left corner: its bottom edge is centered at
    // width / 2 - skew / 2, its top edge skew further right.
    readonly property real bandLeft: width / 2 - skew / 2 - spread
    // Qt 6.12's software renderer draws a layer's texture upside down and
    // loses part of a flipped layer at any scale but 1; SkewSlice explains
    // it (plan 156). There the layer stays unflipped and the content flips.
    readonly property bool flipped: GraphicsInfo.api === GraphicsInfo.Software

    Item {
        id: sheared

        x: wipe.bandLeft
        width: Math.max(1, wipe.spread * 2)
        height: wipe.height
        visible: wipe.spread > 0
        layer.enabled: visible
        layer.smooth: true
        layer.textureMirroring: wipe.flipped ? ShaderEffectSource.NoMirroring : ShaderEffectSource.MirrorVertically
        // x' = x - shear * y + skew: the layer's rectangle on the band.
        transform: Matrix4x4 {
            matrix: Qt.matrix4x4(1, -wipe.shear, 0, wipe.skew, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)
        }

        // The inverse shear, less the band's own offset, so the content
        // comes out upright and where it is on screen. On the software
        // renderer it also flips (y' = height - y), and Qt's flip of the
        // layer's texture undoes it.
        Item {
            id: frame

            width: wipe.width
            height: wipe.height
            transform: Matrix4x4 {
                matrix: Qt.matrix4x4(1, wipe.shear, 0, -wipe.skew - wipe.bandLeft, 0, wipe.flipped ? -1 : 1, 0, wipe.flipped ? wipe.height : 0, 0, 0, 1, 0, 0, 0, 0, 1)
            }
        }
    }
}
