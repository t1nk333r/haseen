import QtQuick
import qs.Haseen

// Bar cell: optional glyph plus optional label, click and wheel.
//
// On the bar (`inBar`, which BarSlot sets on a bar widget and a button
// inside one sets by hand) it is Omarchy's bar button (shell/Ui/
// WidgetButton.qml and BarIconButton.qml, v4.6.0-rc2; MIT, Copyright (c)
// David Heinemeier Hansson; plan 220):
// - an icon is drawn by OpticalGlyph, its ink Theme.barMetrics.iconSize
//   across in an iconCanvas square, in a fixed iconSlot-wide cell, so every
//   icon looks one size and the cells space themselves (the sections add no
//   gap);
// - a label beside an icon sits left of it, Theme.space(4) from the canvas
//   (Omarchy 4.5's BarIconButton.qml:44,67), and widens the cell by what it
//   adds; a label alone takes horizontalMargin a side (WidgetButton's 8.5);
// - labels are NativeRendering and centred on their figures, not their line
//   box (WidgetButton.qml:126-131), so digits line up with icons;
// - no hover fill: a pointing hand shows what can be clicked, and the glyph
//   and label shrink to 0.9 while pressed (160 ms, Theme.easeOut;
//   WidgetButton.qml:108-119); colour fades over 160 ms, opacity over 140;
// - `highlighted` is the open-panel mark (BarOpenMark.qml).
// In a vertical (left/right) bar the glyph stacks over the label, the label
// shrinks to the bar's width, and the height comes from the content.
//
// Off the bar (panels use it for small buttons) it keeps its old look: the
// content and its padding, a hover tint, the selection colour when
// highlighted.
Item {
    id: root

    property string glyph: ""
    property string text: ""
    property color color: Theme.barForeground
    property bool highlighted: false
    property bool inBar: false
    // Off the bar: the space around the content.
    property int padding: Theme.gap
    // On the bar: the cell an icon gets (Omarchy's BarIconButton slotSize;
    // status widgets such as the weather take statusSlot), and either side of
    // a label that has no icon.
    property real slotSize: Theme.barMetrics.iconSlot
    property real horizontalMargin: 8.5
    // A label read rather than pressed (the clock) does not shrink.
    property bool pressable: true
    property bool vertical: false
    // A horizontal label wider than this is elided; 0 means never.
    property real maxTextWidth: 0
    // Wheel delta not yet worth a step: touchpads and hi-res wheels send
    // fractions of a notch (QWheelEvent::angleDelta), which add up.
    property real _wheelDelta: 0

    signal clicked(int button)
    signal scrolled(int steps)

    readonly property bool hasGlyph: glyph !== ""
    readonly property bool hasText: text !== ""
    readonly property real labelWidth: !hasText ? 0 : maxTextWidth > 0 ? Math.min(label.implicitWidth, maxTextWidth) : label.implicitWidth
    readonly property int labelGap: Theme.space(4)
    readonly property real barWidth: hasGlyph ? slotSize + (hasText ? Math.round(labelWidth + labelGap) : 0) : Math.ceil(labelWidth + 2 * Theme.spaceReal(horizontalMargin))
    readonly property real barHeight: hasGlyph ? slotSize + (hasText ? Math.ceil(label.implicitHeight) : 0) : Math.ceil(label.implicitHeight + 2 * Theme.spaceReal(6))
    // Natural width; widgets that hide themselves set implicitWidth to 0.
    readonly property real contentWidth: inBar ? (vertical ? Config.barThickness : barWidth) : content.implicitWidth + padding * 2
    property real pressScale: inBar && pressable && mouse.pressed ? 0.9 : 1

    implicitWidth: contentWidth
    implicitHeight: inBar ? (vertical ? barHeight : (parent ? parent.height : Config.barThickness)) : vertical ? content.implicitHeight + padding : (parent ? parent.height : Theme.fontSize * 2)

    Behavior on pressScale {
        NumberAnimation {
            duration: Theme.duration(160)
            easing.type: Easing.Bezier
            easing.bezierCurve: Theme.easeOut
        }
    }
    Behavior on color {
        ColorAnimation {
            duration: Theme.duration(160)
        }
    }
    Behavior on opacity {
        NumberAnimation {
            duration: Theme.duration(140)
            easing.type: Easing.OutCubic
        }
    }

    // ---------------------------------------------------------------- bar
    Item {
        id: barContent

        visible: root.inBar
        width: root.vertical ? root.width : (root.hasText ? root.labelWidth + (root.hasGlyph ? root.labelGap : 0) : 0) + (root.hasGlyph ? Theme.barMetrics.iconCanvas : 0)
        height: root.vertical ? root.height : Theme.barMetrics.iconCanvas
        // Exact coordinates keep an odd-width cell's centre.
        x: (root.width - width) / 2
        y: (root.height - height) / 2
        scale: root.pressScale

        Text {
            id: label

            readonly property real figureOffset: (figures.descent - figures.ascent + figures.tightBoundingRect("0").height) / 2

            visible: root.hasText
            width: root.vertical ? Math.max(1, root.width - 4) : root.labelWidth
            x: root.vertical ? 2 : 0
            y: root.vertical ? (root.hasGlyph ? root.slotSize : Theme.spaceReal(6)) : (parent.height - height) / 2 + (text.indexOf("\n") >= 0 ? 0 : figureOffset)
            text: root.text
            // Labels carry outside strings (SSIDs, model ids, titles); a tag
            // in one must not render, let alone load a remote image.
            textFormat: Text.PlainText
            elide: !root.vertical && root.maxTextWidth > 0 ? Text.ElideRight : Text.ElideNone
            color: root.color
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.body
            fontSizeMode: root.vertical ? Text.HorizontalFit : Text.FixedSize
            minimumPixelSize: Math.max(6, Theme.fontSize - 5)
            horizontalAlignment: Text.AlignHCenter
            renderType: Text.NativeRendering
        }

        FontMetrics {
            id: figures

            font: label.font
        }

        OpticalGlyph {
            visible: root.hasGlyph
            width: Theme.barMetrics.iconCanvas
            height: Theme.barMetrics.iconCanvas
            x: root.vertical ? (parent.width - width) / 2 : parent.width - width
            y: root.vertical ? (root.slotSize - height) / 2 : 0
            text: root.glyph
            paintedSize: Theme.barMetrics.iconSize
            color: root.color
        }
    }

    BarOpenMark {
        visible: root.inBar
        shown: root.highlighted
    }

    // ---------------------------------------------------------- off the bar
    Rectangle {
        visible: !root.inBar && (root.highlighted || mouse.containsMouse)
        anchors.fill: parent
        anchors.topMargin: root.vertical ? 0 : 3
        anchors.bottomMargin: root.vertical ? 0 : 3
        anchors.leftMargin: root.vertical ? 3 : 0
        anchors.rightMargin: root.vertical ? 3 : 0
        radius: Theme.radius
        color: root.highlighted ? Theme.selection : Theme.surfaceAlt
    }

    Grid {
        id: content

        visible: !root.inBar
        anchors.centerIn: parent
        columns: root.vertical ? 1 : 2
        spacing: Math.round(Theme.gap / 2)
        horizontalItemAlignment: Grid.AlignHCenter
        verticalItemAlignment: Grid.AlignVCenter

        // Omarchy's bar icon size (Style.bar.iconFont), as plugin icons take.
        Glyph {
            glyph: root.glyph
            color: root.color
            visible: root.hasGlyph
            font.pixelSize: Theme.barMetrics.iconFont
        }

        Text {
            width: root.vertical ? Math.max(1, root.width - 4) : root.labelWidth
            text: root.text
            textFormat: Text.PlainText
            elide: !root.vertical && root.maxTextWidth > 0 ? Text.ElideRight : Text.ElideNone
            color: root.color
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.body
            fontSizeMode: root.vertical ? Text.HorizontalFit : Text.FixedSize
            minimumPixelSize: Math.max(6, Theme.fontSize - 5)
            horizontalAlignment: Text.AlignHCenter
            visible: root.hasText
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        cursorShape: Qt.PointingHandCursor
        onClicked: event => root.clicked(event.button)
        onWheel: event => {
            root._wheelDelta += event.angleDelta.y;
            const steps = Math.trunc(root._wheelDelta / 120);
            if (steps !== 0) {
                root._wheelDelta -= steps * 120;
                root.scrolled(steps);
            }
        }
    }
}
