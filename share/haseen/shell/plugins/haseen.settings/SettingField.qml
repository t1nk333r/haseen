import QtQuick
import qs.Haseen
import qs.Haseen.Widgets
import "Model.js" as Model

// Written for haseen's port (plan 096); no upstream code.
// One declared setting: its key, type and description, the effective value
// (marked when shell.json sets it), and an editor for its type. A boolean
// flips on click; anything else is typed and staged on Enter, when the
// field loses focus or when the form is saved, and parsed for its type
// (arrays and objects as JSON).
// Reset drops the key from shell.json, back to the manifest default.
Item {
    id: root

    property var field: ({})
    property var pending: undefined
    property bool hasPending: false
    property bool resetting: false
    property string error: ""

    signal edited(string text)
    signal reset

    readonly property var shownValue: hasPending ? pending : resetting ? field.defaultValue : field.value

    // Stages what is typed but not yet staged. Save calls it on every field
    // first: a click on Save takes no focus, so the field being typed in
    // would otherwise keep its value to itself (plan 236).
    function commit(): void {
        if (typed())
            edited(input.text);
    }

    // Typed and not yet staged: an unsaved change too (plan 247).
    function typed(): bool {
        return field.type !== "boolean" && input.text !== Model.formatValue(field.type, shownValue);
    }

    // The discard question takes the keys from the field and Keep gives
    // them back (plan 247).
    function hasKeys(): bool {
        return input.activeFocus;
    }

    function takeKeys(): void {
        input.forceActiveFocus();
    }

    height: column.implicitHeight + Theme.gap

    Column {
        id: column

        width: parent.width
        spacing: 2

        Item {
            width: parent.width
            height: Theme.fontSize * 1.8

            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - resetButton.width
                text: root.field.key + "  (" + root.field.type + ")  · " + (root.field.set && !root.resetting ? I18n.tr("set") : I18n.tr("default")) + (root.hasPending || root.resetting ? "  · " + I18n.tr("unsaved") : "")
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.body
            }

            BarButton {
                id: resetButton

                anchors.right: parent.right
                height: parent.height
                visible: root.field.set && !root.resetting
                text: I18n.tr("Reset")
                color: Theme.muted
                onClicked: root.reset()
            }
        }

        Text {
            width: parent.width
            visible: text !== ""
            wrapMode: Text.WordWrap
            text: root.field.description || ""
            textFormat: Text.PlainText
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.bodySmall
        }

        BarButton {
            visible: root.field.type === "boolean"
            height: Theme.fontSize * 2
            text: root.shownValue === true ? I18n.tr("On") : I18n.tr("Off")
            highlighted: root.shownValue === true
            color: root.shownValue === true ? Theme.accent : Theme.muted
            onClicked: root.edited(root.shownValue === true ? "false" : "true")
        }

        Rectangle {
            width: parent.width
            height: Theme.fontSize * 2.2
            visible: root.field.type !== "boolean"
            radius: Theme.radius
            color: Theme.surfaceAlt
            border.color: root.error !== "" ? Theme.urgent : input.activeFocus ? Theme.accent : Theme.border
            border.width: Theme.borderWidth

            TextInput {
                id: input

                objectName: "setting-" + root.field.key
                anchors.fill: parent
                anchors.leftMargin: Theme.gap
                anchors.rightMargin: Theme.gap
                verticalAlignment: TextInput.AlignVCenter
                text: Model.formatValue(root.field.type, root.shownValue)
                color: Theme.foreground
                selectionColor: Theme.selection
                font.family: Theme.fontMono
                font.pixelSize: Theme.font.body
                clip: true
                onAccepted: root.edited(text)
                onActiveFocusChanged: if (!activeFocus)
                    root.commit()
            }
        }

        Text {
            width: parent.width
            visible: root.error !== ""
            text: I18n.tr(root.error)
            color: Theme.urgent
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.bodySmall
        }
    }
}
