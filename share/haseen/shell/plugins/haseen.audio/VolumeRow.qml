// Adapted from Omarchy shell/plugins/panels/audio/Panel.qml (the output and
// input slider rows and StreamRow). MIT, Copyright (c) David Heinemeier
// Hansson.
// haseen: own file on haseen widgets and theme tokens.
import QtQuick
import qs.Haseen
import qs.Haseen.Widgets

// One volume row for a PwNodeAudio, as Omarchy draws them (plan 222): a
// TrackBar in a CursorSurface row (audio/Panel.qml:907-940). Without a label
// it is the output or input slider, whose percentage the section header
// shows; with one it is an app's row (StreamRow, :1235-1344): a 22 px glyph
// column that mutes on a click, the app's name and its percentage over the
// slider. A right-click anywhere mutes. Writes go straight to the node, and
// the bar follows the node's own volume, so a change made elsewhere shows.
CursorSurface {
    id: row

    required property var audio
    property string glyph: ""
    property string label: ""
    property string detail: ""

    readonly property bool muted: audio ? audio.muted : true
    readonly property real volume: audio ? audio.volume : 0
    readonly property bool labelled: label !== ""

    function setVolume(v: real): void {
        if (!audio)
            return;
        audio.volume = Math.max(0, Math.min(1, v));
        if (audio.muted && v > 0)
            audio.muted = false;
    }

    function toggleMute(): void {
        if (audio)
            audio.muted = !audio.muted;
    }

    // A slider row is the slider plus the control gap; an app's row is its
    // content plus spacing.xl (:937, :1250).
    implicitHeight: labelled ? body.implicitHeight + Theme.spacing.xl : slider.implicitHeight + Theme.spacing.controlGap
    hasCursor: hover.hovered

    HoverHandler {
        id: hover
    }

    // Right-click mutes (PanelSlider's rightClicked, :930). The TrackBar
    // takes the left button only, so a right press falls through to here.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onClicked: row.toggleMute()
    }

    Column {
        id: body

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Theme.space(6)
        anchors.rightMargin: Theme.space(6)
        spacing: Theme.space(2)

        Row {
            visible: row.labelled
            width: parent.width
            spacing: Theme.space(8)

            Text {
                id: muteGlyph

                width: Theme.space(22)
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: row.muted ? "\u{F075F}" : row.glyph
                color: Theme.foreground
                opacity: row.muted ? 0.5 : 1.0
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.title

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: row.toggleMute()
                }
            }

            Text {
                width: parent.width - muteGlyph.width - pct.width - parent.spacing * 2
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: row.detail !== "" ? row.label + " · " + row.detail : row.label
                elide: Text.ElideRight
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.body
            }

            Text {
                id: pct

                width: Theme.space(36)
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignRight
                textFormat: Text.PlainText
                text: Math.round(row.volume * 100) + "%"
                color: Qt.darker(Theme.foreground, 1.5)
                opacity: row.muted ? 0.5 : 1.0
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.caption
                font.bold: true
            }
        }

        TrackBar {
            id: slider

            width: parent.width
            value: Math.min(1, row.volume)
            opacity: row.muted ? 0.5 : 1.0
            enabled: row.audio !== null
            onMoved: v => row.setVolume(v)
        }
    }

    PanelToolTip {
        visible: hover.hovered && !row.labelled
        text: I18n.tr("Right-click to mute or unmute")
    }
}
