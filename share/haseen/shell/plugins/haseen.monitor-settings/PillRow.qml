import QtQuick
import qs.Haseen
import qs.Haseen.Widgets

// A titled row of choices on the shared Pill: `options` are {value, label},
// `current` the value in force. Picking one emits picked(value); the panel
// runs it, and `busy` dims every pill while a change is in flight. The
// panel's keyboard cursor sits on pill `cursorIndex` (-1: none here, plan
// 245); the pointer on a pill emits pointed(index) for the cursor to follow.
Column {
    id: row

    property string title
    property var options: []
    property var current
    property bool busy: false
    property int cursorIndex: -1

    signal picked(var value)
    signal pointed(int index)

    spacing: Math.round(Theme.gap / 2)

    Text {
        width: row.width
        text: row.title
        color: Theme.subtle(Theme.surface)
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.bodySmall
    }

    Flow {
        width: row.width
        spacing: Math.round(Theme.gap / 2)

        Repeater {
            model: row.options

            delegate: Pill {
                required property var modelData
                required property int index

                text: modelData.label
                active: modelData.value === row.current
                busy: row.busy
                hasCursor: index === row.cursorIndex
                onHovered: isHovered => {
                    if (isHovered)
                        row.pointed(index);
                }
                onClicked: {
                    if (modelData.value !== row.current)
                        row.picked(modelData.value);
                }
            }
        }
    }
}
