import QtQuick
import Quickshell
import qs.Haseen
import "Stage.js" as Stage

// What the stage shows (plan 163), apart from its window so the headless
// draw of tests/test-stage.sh can put it in a plain one: a soft shade from
// the edge, and the column of workspace stacks that slides in from past the
// edge and back out. The column takes the pointer, with the edge itself;
// leaving both closes the stage after a short grace, as does Escape. The
// stacks are frozen while the column slides out, so a switch does not
// reshuffle them on the way. The keyboard moves a cursor over the stacks
// (plan 245): Up/Down or k/j, Enter goes to the stack's workspace; the
// pointer on a stack takes the cursor too, so one stack is under both.
Item {
    id: view

    property string edge: "left"
    property int tilt: 50
    property int maxWindows: 3
    property real screenWidth: width
    // Stage.stacks for this monitor.
    property var stacks: []
    property bool capture: true
    // True once the pointer was on the stage: an IPC open waits for that
    // before leaving can close it.
    property bool entered: false
    property bool shown: false
    // The stack under the keyboard cursor, -1 until a key shows it.
    property int cursor: -1

    signal chosen(int workspaceId)
    signal dismissed
    signal closed

    readonly property int iconSize: Theme.space(30)
    readonly property int inset: Theme.spacing.xxl
    property var drawn: []
    readonly property var metrics: Stage.metrics(screenWidth, height - 2 * inset, drawn.length, maxWindows, iconSize)
    // The window's width: the widest stack and the room around it.
    readonly property int columnWidth: (metrics.stackWidth || 0) + 3 * inset
    readonly property bool inside: edgeHover.hovered || railHover.hovered
    readonly property alias edgeArea: edgeArea
    readonly property alias rail: rail
    readonly property int count: Math.min(drawn.length, metrics.shown || 0)

    // A pointer that left the edge before the window mapped never enters
    // it: the grace runs from the start, and finds it gone.
    function show(): void {
        shown = true;
        if (entered && !inside)
            grace.restart();
    }

    // Slide out, then `closed`. With motion off nothing slides; asked
    // before it slid in, or with nothing sliding, it closes at once.
    function hide(): void {
        if (!shown) {
            if (!slide.running)
                Qt.callLater(view.closed);
            return;
        }
        shown = false;
        if (Theme.duration(160) <= 0)
            Qt.callLater(view.closed);
    }

    // One key (StageWindow's keyboard reaches it here): true when taken.
    function key(k: int, text: string): bool {
        if (k === Qt.Key_Escape) {
            view.dismissed();
        } else if (k === Qt.Key_Down || text === "j") {
            cursor = Stage.cursorStep(cursor, 1, count);
        } else if (k === Qt.Key_Up || text === "k") {
            cursor = Stage.cursorStep(cursor, -1, count);
        } else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
            if (cursor >= 0 && cursor < count)
                view.chosen(drawn[cursor].id);
            else
                cursor = Stage.cursorStep(cursor, 0, count);
        } else {
            return false;
        }
        return true;
    }

    onStacksChanged: if (shown || drawn.length === 0)
        drawn = stacks
    onCountChanged: if (cursor >= count)
        cursor = Stage.cursorStep(cursor, 0, count)
    onInsideChanged: {
        if (inside) {
            entered = true;
            grace.stop();
        } else if (entered && shown) {
            grace.restart();
        }
    }

    focus: true
    Keys.onPressed: event => event.accepted = view.key(event.key, event.text)

    // The shade: the theme's background, fading from the edge, so the
    // stacks read over any window. Only while the stage is out.
    Rectangle {
        anchors.fill: parent
        opacity: view.shown ? 1 : 0
        gradient: Gradient {
            orientation: Gradient.Horizontal

            GradientStop {
                position: 0
                color: view.edge === "right" ? Theme.alpha(Theme.background, 0) : Theme.alpha(Theme.background, 0.55)
            }
            GradientStop {
                position: 1
                color: view.edge === "right" ? Theme.alpha(Theme.background, 0.55) : Theme.alpha(Theme.background, 0)
            }
        }

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.duration(view.shown ? 220 : 160)
            }
        }
    }

    // The edge keeps the stage open along its whole length.
    Item {
        id: edgeArea

        x: view.edge === "right" ? view.width - width : 0
        width: 2
        height: view.height

        HoverHandler {
            id: edgeHover
        }
    }

    Item {
        id: rail

        x: Stage.slideX(view.edge, view.width, view.shown)
        y: view.inset + (view.metrics.top || 0)
        width: view.width
        height: (view.metrics.shown || 0) * (view.metrics.slot || 0)
        opacity: view.shown ? 1 : 0

        Behavior on x {
            NumberAnimation {
                id: slide

                duration: Theme.duration(view.shown ? 220 : 160)
                easing.type: view.shown ? Easing.OutCubic : Easing.InCubic
                onRunningChanged: if (!running && !view.shown)
                    view.closed()
            }
        }
        Behavior on opacity {
            NumberAnimation {
                duration: Theme.duration(view.shown ? 220 : 160)
            }
        }

        HoverHandler {
            id: railHover
        }

        Repeater {
            model: ScriptModel {
                values: view.drawn.slice(0, view.metrics.shown || 0)
                objectProp: "id"
            }

            StageStack {
                y: index * (view.metrics.slot || 0)
                width: rail.width
                height: view.metrics.slot || 0
                edge: view.edge
                tilt: view.tilt
                metrics: view.metrics
                inset: view.inset
                iconSize: view.iconSize
                capture: view.capture
                hasCursor: index === view.cursor
                onPointed: if (view.cursor >= 0)
                    view.cursor = index
                onChosen: id => view.chosen(id)
            }
        }
    }

    // A short grace after the pointer leaves, so a pointer that slips off a
    // stack for a moment does not close the stage. A screenshot tool's layer
    // over the stage takes the pointer too, and is no leaving (plan 184): the
    // stage stays to be captured, and afterwards until the pointer comes back
    // and leaves again.
    // haseen:ui-timeout
    Timer {
        id: grace

        interval: 350
        repeat: false
        onTriggered: if (!view.inside && !Capture.active)
            view.dismissed()
    }
}
