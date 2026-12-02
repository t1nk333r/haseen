import QtQuick
import qs.Haseen
import "Model.js" as Model

// The layout map of the haseen.monitor-settings panel: the monitors that show
// their own picture, to scale (logical size; a quarter turn stands one on its
// side), framed around their bounding box. Click one to show it in the panel
// (picked). Drag one: on release it lands against a side of another, at the
// spot nearest the drop that overlaps nothing, taking that monitor's start,
// centre or end when within 12 px on screen (Model.dropDisplay), and
// arranged(layout) asks for the whole layout in one step. The box stays where
// it landed until the next list replaces it. Adapted from the
// ArrangementDiagram of juliusmork-sys's Monitor Settings Extender (MIT,
// Copyright (c) 2026 Julius Getz Mørk) and the layout map of Omarchy 4.6's
// display panel (shell/plugins/panels/monitor/Panel.qml@v4.6.0-rc2, MIT,
// Copyright (c) David Heinemeier Hansson); the drop rule is in Model.js.
Item {
    id: diagram

    // The monitors where they stand, left to right: a map of the desk, not
    // reading order, and the drag math works in Hyprland's coordinates. A
    // right-to-left panel does not mirror it.
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true

    property var monitors: []
    property string selected: ""
    property bool busy: false
    // A layout asked for, shown until the next list comes in.
    property var pending: null

    signal arranged(var layout)
    signal picked(string name)

    readonly property var live: Model.rects(monitors)
    readonly property var boxes: pending || live
    readonly property var frame: Model.bounds(boxes)
    // A little headroom so a box at the frame's edge is not drawn flush on it.
    readonly property real unit: Math.min(width / frame.w, height / frame.h) * 0.96

    height: Math.round(Theme.fontSize * 13)
    onMonitorsChanged: pending = null

    Item {
        id: canvas

        width: diagram.frame.w * diagram.unit
        height: diagram.frame.h * diagram.unit
        anchors.centerIn: parent

        Repeater {
            model: diagram.boxes

            delegate: Rectangle {
                id: box

                required property var modelData
                readonly property var info: modelData
                readonly property var monitor: diagram.monitors.find(m => m.name === info.name) || null
                readonly property bool shown: info.name === diagram.selected
                property real dragX: 0
                property real dragY: 0

                x: (info.x - diagram.frame.x) * diagram.unit + dragX
                y: (info.y - diagram.frame.y) * diagram.unit + dragY
                width: Math.max(2, info.w * diagram.unit - 2)
                height: Math.max(2, info.h * diagram.unit - 2)
                radius: Theme.radius
                color: box.shown ? Theme.selection : Theme.surfaceAlt
                border.width: drag.pressed || box.shown ? 2 : Theme.borderWidth
                border.color: drag.pressed || box.shown ? Theme.accent : Theme.border
                z: drag.pressed ? 10 : 1

                Text {
                    anchors.centerIn: parent
                    width: parent.width - Theme.gap
                    horizontalAlignment: Text.AlignHCenter
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    text: box.monitor ? I18n.tr(box.monitor.label) : box.info.name
                    color: Theme.foreground
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.font.bodySmall
                }

                MouseArea {
                    id: drag

                    property point start
                    property bool moved: false

                    anchors.fill: parent
                    enabled: !diagram.busy
                    cursorShape: diagram.boxes.length > 1 ? Qt.SizeAllCursor : Qt.PointingHandCursor
                    onPressed: mouse => {
                        start = mapToItem(canvas, mouse.x, mouse.y);
                        moved = false;
                    }
                    onPositionChanged: mouse => {
                        if (diagram.boxes.length < 2)
                            return;
                        const p = mapToItem(canvas, mouse.x, mouse.y);
                        if (Math.abs(p.x - start.x) + Math.abs(p.y - start.y) > 3)
                            moved = true;
                        box.dragX = p.x - start.x;
                        box.dragY = p.y - start.y;
                    }
                    onReleased: {
                        const dx = box.dragX, dy = box.dragY;
                        box.dragX = 0;
                        box.dragY = 0;
                        if (!moved) {
                            diagram.picked(box.info.name);
                            return;
                        }
                        const x = box.info.x + dx / diagram.unit;
                        const y = box.info.y + dy / diagram.unit;
                        const layout = Model.dropDisplay(diagram.boxes, box.info.name, x, y, 12 / diagram.unit);
                        if (layout && !Model.sameLayout(layout, Model.normalizeLayout(Model.copyRects(diagram.boxes)))) {
                            diagram.pending = layout;
                            diagram.arranged(layout);
                        }
                        diagram.picked(box.info.name);
                    }
                }
            }
        }
    }
}
