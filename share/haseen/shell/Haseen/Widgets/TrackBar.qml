// Adapted from Omarchy shell/Ui/PanelSlider.qml (track, fill and knob).
// MIT, Copyright (c) David Heinemeier Hansson.
import QtQuick
import qs.Haseen

// Thin draggable bar for a 0..1 value, drawn as Omarchy's PanelSlider (plan
// 115): the media panel's seek and volume, the display panel's brightness.
// It shows `value` and emits `moved`; the owner writes the value and the bar
// follows it back. While pressed the knob follows the pointer. With `live`
// false (seeking, a DDC monitor) a drag only moves the knob and `moved` fires
// once, on release, so a drag is one write, not one per pixel. `steps` > 0
// snaps the knob to that many even steps (a 3-level keyboard backlight) and,
// above one, notches the track at each (plan 219).
// Read-only without `enabled`. Under LayoutMirroring (a right-to-left
// interface, plan 109) the bar fills from the right; a seek bar that must
// run with time sets LayoutMirroring.enabled false on itself.
Item {
    id: bar

    property real value: 0
    property bool live: true
    property int steps: 0
    property real wheelStep: 0.05
    property real dragValue: 0
    readonly property bool dragging: mouse.pressed

    readonly property real shown: clamp(dragging ? dragValue : value)
    readonly property bool mirrored: LayoutMirroring.enabled

    signal moved(real value)

    function clamp(v: real): real {
        return Math.max(0, Math.min(1, v));
    }

    function snap(v: real): real {
        return steps > 0 ? Math.round(v * steps) / steps : v;
    }

    // The track sits knobSize / 2 in from each end, so the knob's center
    // reaches both ends without the knob leaving the bar (PanelSlider.qml:
    // 47-60); x is measured from the bar's own left edge.
    function drag(x: real): void {
        const fraction = (x - track.x) / Math.max(1, track.width);
        const next = snap(clamp(mirrored ? 1 - fraction : fraction));
        const changed = next !== dragValue;
        dragValue = next;
        if (live && (changed || !mouse.moving))
            bar.moved(dragValue);
    }

    // Where `fraction` of the way along the track is, in the bar's x.
    function trackX(fraction: real): real {
        return track.x + track.width * (mirrored ? 1 - fraction : fraction);
    }

    // PanelSlider.qml:18-19,39: a 4 px track, a 14 px knob, 22 px tall.
    readonly property int trackHeight: Math.max(4, Math.round(Theme.spacing.controlHeight * 0.11))
    readonly property int knobSize: Math.max(14, Math.round(Theme.spacing.controlHeight * 0.38))
    readonly property bool hot: mouse.containsMouse || dragging
    // Notches at each step when there are several (a 3-level backlight shows
    // 0, 1, 2 and 3), cut into the track in the bar's background, so only
    // the part crossing the track shows (PanelSlider.qml:22-27,78-89).
    readonly property int tickCount: steps > 1 ? steps + 1 : 0
    readonly property color ringColor: Theme.bar.background

    implicitHeight: Math.max(Theme.space(22), knobSize + Theme.spacing.md)

    // The track is the selected fill and the filled part the foreground
    // (PanelSlider.qml:14-15,51-76); a read-only bar fills in muted. The fill
    // and the knob glide to a new value over 140 ms, except under the
    // pointer, where they follow it at once (:72-75,102-105).
    Rectangle {
        id: track

        objectName: "trackBarTrack"
        anchors.verticalCenter: parent.verticalCenter
        x: bar.knobSize / 2
        width: Math.max(0, parent.width - bar.knobSize)
        height: bar.trackHeight
        radius: height / 2
        color: Theme.selectedFill

        Rectangle {
            id: fill

            objectName: "trackBarFill"
            x: bar.mirrored ? parent.width - width : 0
            width: parent.width * bar.shown
            height: parent.height
            radius: parent.radius
            color: bar.enabled ? Theme.foreground : Theme.muted

            Behavior on width {
                enabled: !bar.dragging
                NumberAnimation {
                    duration: Theme.duration(140)
                    easing.type: Easing.OutCubic
                }
            }
        }
    }

    Repeater {
        model: bar.tickCount

        Rectangle {
            required property int index

            objectName: "trackBarTick"
            anchors.verticalCenter: track.verticalCenter
            x: bar.trackX(index / (bar.tickCount - 1)) - width / 2
            width: Math.max(1, Theme.space(2))
            height: bar.trackHeight + Theme.space(4)
            radius: 1
            color: bar.ringColor
        }
    }

    // A foreground knob ringed in the bar's background, 15 % larger while
    // hovered or dragged (PanelSlider.qml:91-110).
    Rectangle {
        id: knob

        objectName: "trackBarKnob"
        visible: bar.enabled
        anchors.verticalCenter: track.verticalCenter
        x: bar.trackX(bar.shown) - width / 2
        width: bar.knobSize
        height: width
        radius: width / 2
        color: Theme.foreground
        border.width: Math.max(1, Theme.space(2))
        border.color: bar.ringColor
        scale: bar.hot ? 1.15 : 1.0

        Behavior on x {
            enabled: !bar.dragging
            NumberAnimation {
                duration: Theme.duration(140)
                easing.type: Easing.OutCubic
            }
        }

        Behavior on scale {
            NumberAnimation {
                duration: Theme.duration(110)
                easing.type: Easing.OutCubic
            }
        }
    }

    MouseArea {
        id: mouse

        // False for the press itself, true for the moves after it: a press
        // always sends, a move only when the snapped value changes.
        property bool moving: false
        // Wheel delta not yet worth a step.
        property real wheelDelta: 0

        anchors.fill: parent
        enabled: bar.enabled
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        preventStealing: true
        onPressed: event => {
            moving = false;
            bar.drag(event.x);
            moving = true;
        }
        onPositionChanged: event => {
            if (pressed)
                bar.drag(event.x);
        }
        onReleased: {
            if (!bar.live)
                bar.moved(bar.dragValue);
        }
        // One step a notch (120 of angleDelta). Touchpads and hi-res wheels
        // send fractions of one, which add up; a sideways or zero delta
        // moves nothing (BarButton's rule, plan 091; plan 197). With steps,
        // one notch is at least one step, or snapping would undo it.
        onWheel: event => {
            wheelDelta += event.angleDelta.y;
            const notches = Math.trunc(wheelDelta / 120);
            if (notches === 0)
                return;
            wheelDelta -= notches * 120;
            const step = bar.steps > 0 ? Math.max(bar.wheelStep, 1 / bar.steps) : bar.wheelStep;
            bar.moved(bar.snap(bar.clamp(bar.value + notches * step)));
        }
    }
}
