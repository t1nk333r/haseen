import QtQuick
import qs.Haseen
import qs.Haseen.Widgets
import "Model.js" as Model

// Written for haseen's port (plan 096); no upstream code.
// One plugin: name, id · origin · state (and why it does not load), the
// on/off switch, the settings button when its manifest declares any, and for
// a plugin installed under ~/.config/haseen/plugins a select box and delete.
Item {
    id: root

    property var row: ({})
    property string stateText: ""
    property bool busy: false
    property bool selected: false
    // The panel's keyboard cursor is on this row (plan 236).
    property bool current: false

    signal toggled(bool on)
    signal openSettings
    signal select
    signal remove

    // A panel-only plugin is never listed, so enabled alone is On (plan 236).
    readonly property bool on: Model.isOn(row)
    readonly property string problem: !row.valid ? (row.errors || []).map(e => e.message || e).join("; ") : (row.unmet || []).join("; ")

    height: Math.round(Theme.fontSize * (problem !== "" ? 4.2 : 3))

    CursorSurface {
        id: surface

        anchors.fill: parent
        current: root.current
        hasCursor: hover.containsMouse
    }

    // A row picked for deletion keeps its tint under the pointer and the
    // keyboard cursor: drawn over their fill, inside their border, and
    // lighter there so both still read (plan 236).
    Rectangle {
        objectName: "selectionTint"
        anchors.fill: parent
        anchors.margins: surface.border.width
        radius: Theme.radius
        visible: root.selected
        color: Theme.selection
        opacity: root.current || hover.containsMouse ? 0.6 : 1
    }

    MouseArea {
        id: hover

        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
    }

    BarButton {
        id: box

        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        height: Theme.fontSize * 2
        visible: root.row.deleteName !== ""
        glyph: root.selected ? "\u{f0132}" : "\u{f0131}"
        color: Theme.foreground
        onClicked: root.select()
    }

    Column {
        anchors.left: box.visible ? box.right : parent.left
        anchors.leftMargin: Theme.gap
        anchors.right: actions.left
        anchors.rightMargin: Theme.gap
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1

        Text {
            width: parent.width
            text: root.row.name
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: root.row.valid && root.row.unmet.length === 0 ? Theme.foreground : Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.body
        }

        Text {
            width: parent.width
            text: root.row.id + " · " + root.row.origin + " · " + root.stateText
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.bodySmall
        }

        Text {
            width: parent.width
            visible: root.problem !== ""
            text: root.problem
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Theme.warning
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.bodySmall
        }
    }

    Row {
        id: actions

        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        height: Theme.fontSize * 2
        spacing: 2

        BarButton {
            height: parent.height
            visible: root.row.settingKeys.length > 0
            glyph: "\u{f0493}"
            color: Theme.foreground
            onClicked: root.openSettings()
        }

        BarButton {
            height: parent.height
            visible: root.row.valid
            text: root.busy ? "…" : root.on ? I18n.tr("On") : I18n.tr("Off")
            highlighted: root.on
            color: root.on ? Theme.accent : Theme.muted
            onClicked: if (!root.busy)
                root.toggled(!root.on)
        }

        BarButton {
            height: parent.height
            visible: root.row.deleteName !== ""
            glyph: ""
            color: Theme.muted
            onClicked: root.remove()
        }
    }
}
