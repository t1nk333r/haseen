import QtQuick
import qs.Haseen

// A labelled on/off row in the gestures panel, with an optional one-line
// explanation under the label. The whole row takes the click (plan 231), as
// the display panel's rows do, not only the track. Theme tokens only.
Item {
    id: root

    property string label: ""
    property string description: ""
    property bool checked: false
    // A mirrored panel (plan 109) puts the knob's on side on the left.
    readonly property bool mirrored: LayoutMirroring.enabled

    signal toggled

    implicitHeight: Math.max(labels.implicitHeight, track.height)

    Column {
        id: labels

        anchors.left: parent.left
        anchors.right: track.left
        anchors.rightMargin: Theme.gap
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2

        Text {
            width: parent.width
            text: root.label
            color: Theme.foreground
            elide: Text.ElideRight
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.body
        }

        Text {
            width: parent.width
            visible: root.description !== ""
            text: root.description
            color: Theme.muted
            wrapMode: Text.WordWrap
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.caption
        }
    }

    Rectangle {
        id: track

        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        height: Math.round(Theme.fontSize * 1.5)
        width: height * 2
        radius: height / 2
        color: root.checked ? Theme.accent : Theme.surfaceAlt
        border.width: Theme.borderWidth
        border.color: root.checked || rowMouse.containsMouse ? Theme.accent : Theme.border

        Rectangle {
            width: track.height - 6
            height: width
            radius: width / 2
            y: 3
            x: root.checked !== root.mirrored ? track.width - width - 3 : 3
            color: root.checked ? Theme.accentFg : Theme.foreground
        }
    }

    // Last, so it lies over the labels and the track.
    MouseArea {
        id: rowMouse

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggled()
    }
}
