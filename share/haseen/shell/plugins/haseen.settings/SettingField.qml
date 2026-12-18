import QtQuick
import qs.Haseen
import qs.Haseen.Widgets
import "Model.js" as Model

// Written for haseen's port (plan 096); no upstream code.
// One declared setting: its key, type and description, the effective value
// (marked when shell.json sets it), and an editor for its type. A boolean
// flips on click; anything else is typed and staged on Enter, when the
// field loses focus or when the form is saved, and parsed for its type
// (arrays and objects as JSON). A setting that declares choices shows a
// button that opens the list under it to pick from, instead of a text field
// (plan 305); the list opens in place because a second popup window would
// break the panel's focus grab, as haseen.prayers' dropdown does.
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
    readonly property var choices: field.choices || []
    readonly property bool isChoice: choices.length > 0
    readonly property var shownChoice: Model.choiceFor(choices, shownValue)
    property bool listOpen: false
    property int highlighted: 0

    function openList(): void {
        const at = choices.indexOf(shownChoice);
        highlighted = at >= 0 ? at : 0;
        listOpen = true;
        chooser.forceActiveFocus();
    }

    function pick(index: int): void {
        const c = choices[index];
        listOpen = false;
        if (c && c.value !== shownValue)
            edited(String(c.value));
    }

    function chooserKey(event: var): void {
        if (!listOpen) {
            if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Down) {
                openList();
                event.accepted = true;
            }
            return;
        }
        if (event.key === Qt.Key_Down) {
            highlighted = Math.min(choices.length - 1, highlighted + 1);
        } else if (event.key === Qt.Key_Up) {
            highlighted = Math.max(0, highlighted - 1);
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            pick(highlighted);
        } else if (event.key === Qt.Key_Escape) {
            listOpen = false;
        } else {
            return;
        }
        event.accepted = true;
    }

    // Stages what is typed but not yet staged. Save calls it on every field
    // first: a click on Save takes no focus, so the field being typed in
    // would otherwise keep its value to itself (plan 236).
    function commit(): void {
        if (typed())
            edited(input.text);
    }

    // Typed and not yet staged: an unsaved change too (plan 247).
    function typed(): bool {
        return field.type !== "boolean" && !isChoice && input.text !== Model.formatValue(field.type, shownValue);
    }

    // The discard question takes the keys from the field and Keep gives
    // them back (plan 247).
    function hasKeys(): bool {
        return input.activeFocus || chooser.activeFocus;
    }

    function takeKeys(): void {
        if (isChoice)
            chooser.forceActiveFocus();
        else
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
            visible: root.field.type !== "boolean" && !root.isChoice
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

        // The choice button: the value's label and a chevron; a click, Space,
        // Enter or Down opens the list, and Escape closes it again before the
        // panel's own Escape (the window Shortcut) sees the key.
        Rectangle {
            id: chooser

            objectName: "choice-" + root.field.key
            width: parent.width
            height: Theme.fontSize * 2.2
            visible: root.isChoice
            activeFocusOnTab: root.isChoice
            radius: Theme.radius
            color: chooserMouse.containsMouse ? Qt.rgba(Theme.foreground.r, Theme.foreground.g, Theme.foreground.b, 0.08) : Theme.surfaceAlt
            border.color: root.error !== "" ? Theme.urgent : root.listOpen || activeFocus ? Theme.accent : Theme.border
            border.width: Theme.borderWidth
            Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape && root.listOpen
            Keys.onPressed: event => root.chooserKey(event)
            onActiveFocusChanged: if (!activeFocus && !choiceList.activeFocus)
                root.listOpen = false

            Text {
                anchors.left: parent.left
                anchors.right: chevron.left
                anchors.leftMargin: Theme.gap
                anchors.verticalCenter: parent.verticalCenter
                text: root.shownChoice ? root.shownChoice.label : Model.formatValue(root.field.type, root.shownValue)
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.body
            }

            Text {
                id: chevron

                anchors.right: parent.right
                anchors.rightMargin: Theme.gap
                anchors.verticalCenter: parent.verticalCenter
                text: root.listOpen ? "\u25b4" : "\u25be"
                color: Theme.muted
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.body
            }

            MouseArea {
                id: chooserMouse

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.listOpen ? root.listOpen = false : root.openList()
            }
        }

        ListView {
            id: choiceList

            objectName: "choices-" + root.field.key
            visible: root.isChoice && root.listOpen
            width: parent.width
            height: visible ? Math.min(contentHeight, Theme.fontSize * 16) : 0
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: visible ? root.choices : []
            currentIndex: root.highlighted

            delegate: Rectangle {
                id: choiceRow

                required property var modelData
                required property int index

                width: choiceList.width
                height: Theme.fontSize * 2
                radius: Theme.radius
                color: index === root.highlighted || rowMouse.containsMouse ? Qt.rgba(Theme.foreground.r, Theme.foreground.g, Theme.foreground.b, 0.10) : "transparent"

                Text {
                    anchors.left: parent.left
                    anchors.right: defaultMark.left
                    anchors.leftMargin: Theme.gap
                    anchors.verticalCenter: parent.verticalCenter
                    text: choiceRow.modelData.label
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: choiceRow.modelData.value === root.shownValue ? Theme.accent : Theme.foreground
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.font.body
                }

                Text {
                    id: defaultMark

                    anchors.right: parent.right
                    anchors.rightMargin: Theme.gap
                    anchors.verticalCenter: parent.verticalCenter
                    visible: choiceRow.modelData.value === root.field.defaultValue
                    width: visible ? implicitWidth : 0
                    text: I18n.tr("default")
                    color: Theme.muted
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.font.bodySmall
                }

                MouseArea {
                    id: rowMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.pick(choiceRow.index)
                }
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
