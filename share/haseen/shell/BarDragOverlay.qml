import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Haseen

// What a drag on the bar shows (plan 112), after Omarchy's DragGhostPanel and
// BarMoveGhostPanel (shell/plugins/bar/Bar.qml, v4.5.0-rc1, MIT, Copyright
// (c) David Heinemeier Hansson): a dragged widget's ghost under the pointer,
// picked up where it was pressed, or the edge the bar would move to. A window
// over the whole screen that takes no input (an empty mask), so the pointer
// stays with the bar's own grab; Bar.qml creates it as a drag starts and
// frees it as the drag ends.
PanelWindow {
    id: overlay

    // The bar's strip (BarStrip.qml): the drag's state. Not named `strip`:
    // inside Bar.qml's `BarDragOverlay { stripItem: strip }` a property of
    // that name would shadow the strip's id and bind to itself, leaving the
    // overlay with no state (measured on io: every read threw
    // "Cannot read property 'dragId' of undefined").
    required property var stripItem
    readonly property bool ghostShown: stripItem.dragId !== "" && stripItem.dragSlot !== null

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    surfaceFormat.opaque: false
    mask: Region {}
    WlrLayershell.namespace: "haseen-bar-drag"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    // The widget as it was in the bar; its outline until its picture is
    // taken, and if it never is. Omarchy's ghost (Bar.qml, v4.6.0-rc2,
    // lines 2280-2300; plan 220): the RoomOutline the rooms in the bar have,
    // in the bar's colours, nearly opaque.
    Item {
        visible: overlay.ghostShown
        x: Math.round(overlay.stripItem.dragScreenAt.x - overlay.stripItem.dragGrip.x)
        y: Math.round(overlay.stripItem.dragScreenAt.y - overlay.stripItem.dragGrip.y)
        width: overlay.stripItem.dragSlot ? overlay.stripItem.dragSlot.width : 0
        height: overlay.stripItem.dragSlot ? overlay.stripItem.dragSlot.height : 0

        Rectangle {
            anchors.fill: parent
            anchors.margins: Theme.space(1)
            radius: Math.min(Theme.cornerRadius, Math.min(width, height) / 2)
            color: overlay.stripItem.transparent ? "transparent" : Theme.bar.background
            border.color: Theme.barForeground
            border.width: 1
            opacity: overlay.stripItem.transparent ? 0.45 : 0.94
        }

        Image {
            anchors.fill: parent
            source: overlay.stripItem.ghostUrl
            fillMode: Image.Stretch
        }
    }

    // The four edges, the one the bar would go to drawn as a bar.
    Repeater {
        model: ["top", "bottom", "left", "right"]

        delegate: Rectangle {
            required property string modelData
            readonly property bool side: modelData === "left" || modelData === "right"
            // As thick as the bar would be there (Config.barThickness).
            readonly property int thickness: side ? Math.max(Config.barHeight, Theme.fontSize * 3) : Config.barHeight

            visible: overlay.stripItem.barMoving && overlay.stripItem.barEdge === modelData
            x: modelData === "right" ? overlay.width - width : 0
            y: modelData === "bottom" ? overlay.height - height : 0
            width: side ? thickness : overlay.width
            height: side ? overlay.height : thickness
            color: Qt.rgba(Theme.background.r, Theme.background.g, Theme.background.b, 0.7)
            border.color: Theme.accent
            border.width: Theme.borderWidth
        }
    }
}
