// Adapted from Omarchy shell/Ui/PanelActionButton.qml (v4.6.0-rc2, with
// `outlined` and `iconSource`). MIT, Copyright (c) David Heinemeier Hansson.
// haseen: theme tokens from qs.Haseen; flat borders; `urgent` names
// Omarchy's destructive hover colour.
import QtQuick
import qs.Haseen

// A small square icon button for an inline action at the edge of a panel row
// or a hero: forget a network, unpair a device, refresh (plan 219). It is
// borderless at rest and takes the hover-cursor fill under the pointer
// (PanelActionButton.qml:28-72). `urgent` hovers in the urgent colour, for a
// destructive action. The size is whole and odd, so a glyph (usually an odd
// number of pixels wide) has the same room on both sides (:36-39).
//
// `outlined` lights it with an accent outline and glyph instead of a fill,
// as Omarchy 4.6's agents panel does; `iconSource` shows an app's own icon in
// place of the glyph.
//
// `focusable` makes it a Tab stop with the focus fill and ring, for a form;
// leave it off on a row whose CursorSurface owns the keyboard cursor.
// `hasCursor` paints the hover state for a panel's own keyboard cursor, and
// `hovered(bool)` lets that cursor follow the mouse. `enabled: false` dims
// the glyph and drops clicks.
Rectangle {
    id: root

    property string iconText: ""
    property string iconSource: ""
    property string tooltipText: ""
    property color foreground: Theme.foreground
    property bool urgent: false
    property color hoverColor: urgent ? Theme.urgent : foreground
    property string fontFamily: Theme.font.family
    property real fontSize: Theme.font.icon
    property int size: Math.round(Math.max(Theme.space(22), fontSize + Theme.spacing.sm * 2)) | 1

    property bool focusable: false
    property bool hasCursor: false
    property bool bordered: false
    property bool outlined: false

    readonly property bool hot: (mouse.containsMouse || hasCursor) && enabled
    readonly property bool _focusRing: focusable && activeFocus

    signal clicked
    signal hovered(bool isHovered)

    activeFocusOnTab: focusable
    Keys.onReturnPressed: if (focusable) root.clicked()
    Keys.onEnterPressed: if (focusable) root.clicked()
    Keys.onSpacePressed: if (focusable) root.clicked()

    implicitWidth: size
    implicitHeight: size
    radius: Theme.radius
    color: _focusRing ? Theme.focusFillFor(hoverColor, hoverColor) : (hot && !outlined) ? Theme.hoverFillFor(hoverColor, hoverColor) : "transparent"
    border.color: _focusRing ? Theme.focusBorderFor(hoverColor, hoverColor) : (hot && outlined) ? Theme.hoverBorderFor(Theme.accent, Theme.accent) : (hot && bordered) ? Theme.hoverBorderFor(hoverColor, hoverColor) : bordered ? Theme.normalBorderFor(foreground, Theme.accent) : "transparent"
    border.width: _focusRing ? Theme.focusBorderWidth : (hot && (outlined || bordered)) ? Theme.hoverBorderWidth : bordered ? Theme.normalBorderWidth : 0

    Behavior on color {
        ColorAnimation {
            duration: Theme.duration(60)
        }
    }

    Image {
        visible: root.iconSource !== ""
        anchors.centerIn: parent
        width: Math.round(root.fontSize * 1.15)
        height: width
        sourceSize: Qt.size(width * 2, height * 2)
        source: root.iconSource
        fillMode: Image.PreserveAspectFit
        smooth: true
        opacity: root.enabled ? 1 : 0.5
    }

    Text {
        visible: root.iconSource === ""
        // Whole pixels, so the glyph does not round away from the fill's centre.
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        textFormat: Text.PlainText
        text: root.iconText
        color: root.enabled ? (root.hot ? (root.outlined ? Theme.accent : root.hoverColor) : root.foreground) : Qt.darker(root.foreground, 2.0)
        font.family: root.fontFamily
        font.pixelSize: root.fontSize
    }

    MouseArea {
        id: mouse

        anchors.fill: parent
        hoverEnabled: true
        enabled: root.enabled
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onContainsMouseChanged: root.hovered(containsMouse)
        onClicked: {
            if (root.focusable)
                root.forceActiveFocus();
            root.clicked();
        }
    }

    PanelToolTip {
        visible: root.tooltipText !== "" && mouse.containsMouse
        text: root.tooltipText
        fontFamily: root.fontFamily
    }
}
