// Adapted from Omarchy shell/Ui/PanelHero.qml and Commons/Style.qml's
// heroTitleInset (v4.6.0-rc2). MIT, Copyright (c) David Heinemeier Hansson.
// haseen: theme tokens from qs.Haseen; `iconText` draws the usual glyph
// without a Component; the detail pill is a flat bordered Rectangle.
import QtQuick
import qs.Haseen

// The head of a panel (plan 219): a display-size status glyph, then a bold
// title over an uppercase caption in the dimmed foreground, and an optional
// control pinned to the trailing edge, a switch or a big number
// (PanelHero.qml:5-112). The hero centres the control against the labels and
// reserves its room, so a panel never does the geometry. The title starts
// past a fixed slot for the glyph, not past the glyph itself, so it lands at
// the same place in every panel however wide the glyph (Bluetooth's is half
// of Sound's; Omarchy 4.6's Style.qml:269-275).
//
//   PanelHero {
//       iconText: "󰕾"
//       title: I18n.tr("Sound")
//       meta: sinkName
//       trailingControl: Component { PanelSwitch { checked: !muted } }
//   }
//
// `iconComponent` replaces the glyph with any item; `detail` is a small
// bordered tag after the title.
Item {
    id: root

    property string iconText: ""
    property Component iconComponent: null
    property string title: ""
    property string meta: ""
    property string detail: ""
    property color foreground: Theme.foreground
    property string fontFamily: Theme.font.family
    property real iconSize: Theme.font.display
    property real iconOpacity: 1.0
    property alias metaOpacity: metaText.opacity
    property Component trailingControl: null

    readonly property color dim: Theme.dim(foreground)
    readonly property int iconSlot: Math.round(Theme.font.display * 7 / 6)
    readonly property Item trailingItem: trailingLoader.item
    readonly property real trailingInset: trailingLoader.item && trailingLoader.item.visible ? trailingLoader.width + Theme.space(12) : 0

    width: parent ? parent.width : implicitWidth
    implicitWidth: Math.max(iconLoader.implicitWidth, iconSlot) + Theme.space(14) + Math.max(titleText.implicitWidth + (detailPill.visible ? detailPill.implicitWidth + Theme.space(8) : 0), metaText.implicitWidth) + trailingInset
    // Whole pixels, so everything under the hero stays on the pixel grid
    // (the software renderer blurs a row that starts between two).
    implicitHeight: Math.ceil(Math.max(iconLoader.implicitHeight, heroLabels.implicitHeight, trailingLoader.implicitHeight))

    Component {
        id: glyph

        Text {
            textFormat: Text.PlainText
            text: root.iconText
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: root.iconSize
        }
    }

    Loader {
        id: iconLoader

        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        sourceComponent: root.iconComponent ? root.iconComponent : (root.iconText !== "" ? glyph : null)
        opacity: root.iconOpacity
    }

    Column {
        id: heroLabels

        anchors.left: iconLoader.right
        anchors.leftMargin: iconLoader.item ? Theme.space(14) + Math.max(0, root.iconSlot - iconLoader.width) : 0
        anchors.right: parent.right
        anchors.rightMargin: root.trailingInset
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.space(2)

        Row {
            visible: root.title !== "" || detailPill.visible
            width: parent.width

            Text {
                id: titleText

                visible: root.title !== ""
                width: Math.min(implicitWidth, Math.max(0, parent.width - (detailPill.visible ? detailPill.implicitWidth + Theme.space(8) : 0)))
                textFormat: Text.PlainText
                text: root.title
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Theme.font.title
                font.bold: true
                elide: Text.ElideRight
            }

            Item {
                width: Math.max(0, parent.width - titleText.width - detailPill.implicitWidth)
                height: 1
            }

            Rectangle {
                id: detailPill

                visible: root.detail !== ""
                implicitWidth: detailText.implicitWidth + Theme.space(10)
                implicitHeight: detailText.implicitHeight + Theme.space(4)
                width: implicitWidth
                height: implicitHeight
                anchors.verticalCenter: parent.verticalCenter
                color: "transparent"
                radius: Theme.radius
                border.color: Theme.normalBorderFor(root.foreground, Theme.accent)
                border.width: Theme.normalBorderWidth

                Text {
                    id: detailText

                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: root.detail
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Theme.font.body
                    font.bold: true
                }
            }
        }

        Text {
            id: metaText

            width: parent.width
            visible: text !== ""
            textFormat: Text.PlainText
            text: root.meta.toUpperCase()
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Theme.font.caption
            font.bold: true
            font.letterSpacing: 1.2
            elide: Text.ElideRight
        }
    }

    Loader {
        id: trailingLoader

        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        sourceComponent: root.trailingControl
    }
}
