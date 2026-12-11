import QtQuick
import qs.Haseen

// One thing a notification can do: a segment of the card's button bar, its
// name centered, filled on hover. It draws its own hairlines, above and on its
// leading side, so the bar lets the card's color through.
// Adapted from omapager (https://github.com/njpatel/omapager, MIT,
// Copyright (c) 2026 Neil Jagdish Patel), drawn as Omarchy 4.6's segment
// (shell/plugins/notifications/DeedButton.qml at v4.6.0-rc2, MIT, Copyright
// (c) David Heinemeier Hansson; plan 221).
Item {
    id: button

    property var deed: ({})
    // Not "card": the toast's id is `card`, so a property of that name would
    // bind to itself.
    property var toast: null
    property real rule: 1
    property color ruleColor: "transparent"
    property bool leftRule: false

    // Matched on the value as well as the kind: a card carrying two codes has
    // two Copy buttons, and pressing one must not tick both.
    readonly property bool taken: toast !== null && toast.takenKind === String(deed.kind) + ":" + String(deed.value)

    // Under the pointer? The deck's hover region sits above every card, so
    // this is worked out from where the deck says the pointer is.
    readonly property bool hot: toast ? toast.hoverOn(button) : false

    // A tick, not a word: the mark means "that happened" whatever the verb,
    // and the width does not change.
    readonly property string labelText: taken ? "\u{f012c}" : String(deed.label || "")
    readonly property color textColor: toast ? toast.textColor : Theme.notifications.text

    implicitHeight: rule + Theme.spacing.controlHeight + Theme.space(6)

    Rectangle {
        anchors.fill: parent
        anchors.topMargin: button.rule
        anchors.leftMargin: button.leftRule ? button.rule : 0
        color: button.hot ? Theme.hoverFillFor(button.textColor, Theme.accent, Theme.urgent) : "transparent"

        Behavior on color {
            ColorAnimation {
                duration: Theme.duration(120)
            }
        }
    }

    Rectangle {
        width: parent.width
        height: button.rule
        color: button.ruleColor
    }

    // Anchored rather than placed, so it moves to the right edge when mirrored.
    Rectangle {
        visible: button.leftRule
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: button.rule
        color: button.ruleColor
    }

    Text {
        id: label

        // Cut short only when it cannot fit: measured apart from the label,
        // as an elided label's own width can come out a hair short.
        readonly property real room: button.width - Theme.space(8)
        readonly property bool tooLong: labelMetrics.advanceWidth > room

        anchors.centerIn: parent
        anchors.verticalCenterOffset: button.rule / 2
        // Never its own implicit width, which would bind the width to itself.
        width: tooLong ? room : Math.ceil(labelMetrics.advanceWidth)
        text: button.labelText
        textFormat: Text.PlainText
        elide: tooLong ? Text.ElideRight : Text.ElideNone
        horizontalAlignment: Text.AlignHCenter
        color: button.hot ? button.textColor : Qt.darker(button.textColor, 1.15)
        font.family: Theme.fontFamily
        font.pixelSize: button.toast ? button.toast.bodySize : Theme.font.body
    }

    TextMetrics {
        id: labelMetrics

        font: label.font
        text: button.labelText
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: button.toast.doDeed(button.deed)
    }
}
