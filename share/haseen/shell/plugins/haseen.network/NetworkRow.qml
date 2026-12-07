// Adapted from Omarchy shell/plugins/panels/network/Panel.qml (NetworkRow).
// MIT, Copyright (c) David Heinemeier Hansson.
// haseen: presentational only (the panel owns actions and NetworkManager
// signals), haseen widgets and theme tokens.
import QtQuick
import qs.Haseen
import qs.Haseen.Widgets
import "Model.js" as Model

// One Wi-Fi network. A single line normally; expands into a passphrase
// prompt (plus an identity field for WPA-Enterprise) when the panel opens
// one for it. The typed text lives in the panel, because a scan rebuilds the
// rows and would otherwise drop it. Drawn as Omarchy's row (plan 222,
// network/Panel.qml:1969-2335): the hover-cursor fill under the pointer, the
// selected fill while connected, the signal glyph at title size, a lock or,
// on a saved network under the pointer, Forget in the urgent colour.
CursorSurface {
    id: row

    required property var net
    property string statusText: ""
    property bool failed: false
    // The connected network behind a captive portal (plan 106).
    property bool warning: false
    property bool busy: false
    property bool panelBusy: false
    property bool requiresCredentials: false
    property bool enterprise: false
    property bool canForget: false
    property bool passwordOpen: false
    property string identityText: ""
    property string passwordText: ""

    signal activated
    signal forgetRequested
    signal identityEdited(string text)
    signal passwordEdited(string text)
    signal submitted

    readonly property bool forgetVisible: canForget && (!requiresCredentials || rightMouse.containsMouse)
    readonly property color statusColor: failed || warning ? Theme.urgent : busy || net.connected ? Theme.foreground : Qt.darker(Theme.foreground, 1.5)
    readonly property bool canSubmit: passwordText.length > 0 && (!enterprise || identityText.length > 0) && !panelBusy

    implicitHeight: body.height + (passwordOpen ? prompt.height + Theme.spacing.md * 2 : 0)
    current: net.connected
    hasCursor: (rowMouse.containsMouse || rightMouse.containsMouse) && !passwordOpen
    clip: true

    function submit(): void {
        if (canSubmit)
            row.submitted();
    }

    MouseArea {
        id: rowMouse

        anchors.fill: body
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        enabled: !row.panelBusy
        onClicked: row.activated()
    }

    Item {
        id: body

        width: parent.width
        height: Math.max(icon.implicitHeight, info.implicitHeight, right.height) + Theme.spacing.rowPaddingX

        Text {
            id: icon

            anchors.left: parent.left
            anchors.leftMargin: Theme.space(10)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: Model.wifiIconFor(row.net.signal)
            color: row.statusColor
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.title
        }

        Column {
            id: info

            anchors.left: icon.right
            anchors.leftMargin: Theme.space(10)
            anchors.right: right.visible ? right.left : parent.right
            anchors.rightMargin: right.visible ? Theme.space(8) : Theme.space(10)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.space(1)

            Text {
                width: parent.width
                textFormat: Text.PlainText
                text: row.net.ssid
                color: Theme.foreground
                elide: Text.ElideRight
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.body
                font.bold: row.net.connected
            }

            Text {
                width: parent.width
                visible: row.statusText !== ""
                textFormat: Text.PlainText
                text: row.statusText
                color: row.statusColor
                elide: Text.ElideRight
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.caption
            }
        }

        // A lock for networks that need credentials; Forget on hover for
        // saved ones (directly for saved open networks).
        Item {
            id: right

            anchors.right: parent.right
            anchors.rightMargin: Theme.space(10)
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.space(22)
            height: width
            visible: row.requiresCredentials || row.canForget

            Rectangle {
                anchors.fill: parent
                radius: Theme.radius
                visible: rightMouse.containsMouse && row.canForget
                color: Theme.hoverFillFor(Theme.urgent, Theme.urgent)
                border.color: Theme.hoverBorderFor(Theme.urgent, Theme.urgent)
                border.width: Theme.hoverBorderWidth
            }

            Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: row.forgetVisible ? "\u{F0159}" : "\u{F033E}"
                color: row.forgetVisible ? Theme.urgent : Theme.dim(Theme.foreground)
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.subtitle
            }

            MouseArea {
                id: rightMouse

                anchors.fill: parent
                hoverEnabled: true
                enabled: row.canForget && !row.panelBusy
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: row.forgetRequested()
            }

            PanelToolTip {
                visible: rightMouse.containsMouse
                text: I18n.tr("Forget network")
            }
        }
    }

    component Field: Rectangle {
        id: field

        property alias text: input.text
        property alias input: input
        property string placeholder
        property bool secret: false

        signal accepted
        signal edited(string text)

        height: Math.round(Theme.fontSize * 2.2)
        radius: Theme.radius
        color: Theme.surfaceAlt
        border.color: input.activeFocus ? Theme.accent : Theme.border
        border.width: Theme.borderWidth

        TextInput {
            id: input

            anchors.fill: parent
            anchors.leftMargin: Theme.gap
            anchors.rightMargin: Theme.gap
            verticalAlignment: TextInput.AlignVCenter
            echoMode: field.secret ? TextInput.Password : TextInput.Normal
            color: Theme.foreground
            selectionColor: Theme.selection
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.body
            clip: true
            onTextChanged: field.edited(text)
            Keys.onReturnPressed: field.accepted()
            Keys.onEnterPressed: field.accepted()

            // Spans the field so a right-to-left panel starts it where the
            // cursor sits.
            Text {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                visible: input.text === ""
                text: field.placeholder
                color: Theme.dim(Theme.foreground)
                font: input.font
            }
        }
    }

    // The prompt: Enter or the check button connects; Escape closes the
    // panel (and with it the prompt).
    Item {
        id: prompt

        visible: row.passwordOpen
        anchors.top: body.bottom
        anchors.topMargin: Theme.spacing.md
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Theme.space(10)
        anchors.rightMargin: Theme.space(10)
        height: fields.height

        Column {
            id: fields

            anchors.left: parent.left
            anchors.right: connect.left
            anchors.rightMargin: Theme.gap
            spacing: Math.round(Theme.gap / 2)
            visible: !row.busy && !row.failed

            Field {
                id: identity

                width: parent.width
                visible: row.enterprise
                placeholder: I18n.tr("Identity (user@domain)")
                text: row.identityText
                onEdited: t => {
                    if (t !== row.identityText)
                        row.identityEdited(t);
                }
                onAccepted: passphrase.input.forceActiveFocus()
            }

            Field {
                id: passphrase

                width: parent.width
                secret: true
                placeholder: I18n.tr("Passphrase")
                text: row.passwordText
                onEdited: t => {
                    if (t !== row.passwordText)
                        row.passwordEdited(t);
                }
                onAccepted: row.submit()
            }
        }

        // Busy or failed: one line in place of the fields.
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            height: Math.round(Theme.fontSize * 2.2)
            visible: row.busy || row.failed
            radius: Theme.radius
            color: Theme.surfaceAlt
            border.color: Theme.border
            border.width: Theme.borderWidth

            Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: row.failed ? row.statusText : I18n.tr("Connecting…")
                color: row.failed ? Theme.urgent : Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.bodySmall
            }
        }

        PanelActionButton {
            id: connect

            anchors.right: parent.right
            anchors.bottom: fields.bottom
            visible: !row.busy && !row.failed
            enabled: row.canSubmit
            iconText: "\u{F012C}"
            tooltipText: I18n.tr("Connect")
            onClicked: row.submit()
        }
    }

    // Focus the first empty field when the prompt opens or comes back after
    // a failure. Deferred: the field is not visible yet in this frame.
    function focusPrompt(): void {
        if (!passwordOpen || busy || failed)
            return;
        if (enterprise && identity.text === "")
            identity.input.forceActiveFocus();
        else
            passphrase.input.forceActiveFocus();
    }

    onPasswordOpenChanged: Qt.callLater(focusPrompt)
    onFailedChanged: Qt.callLater(focusPrompt)
    onBusyChanged: Qt.callLater(focusPrompt)
    Component.onCompleted: Qt.callLater(focusPrompt)
}
