import QtQuick
import qs.Haseen
import qs.Haseen.Widgets
import "../../Haseen/BorderGeometry.js" as Geometry

// The polkit prompt that haseen.polkit's window shows: the scrim, the card,
// the message pill above it and the Cancel pill below. A file of its own so
// a test can build and draw it in the offscreen engine, where no PanelWindow
// exists (tests/test-polkit.sh). `service` is the PolkitState the Service
// holds; everything the prompt does goes through it and its flow
// (Service.qml says what and why).
Item {
    id: prompt

    // The haseen.polkit PolkitState.
    property var service: null
    readonly property var flow: service ? service.flow : null

    readonly property int contentMargin: Theme.spacing.panelPadding
    readonly property int fieldHeight: Math.max(Theme.space(42), Theme.spacing.controlHeight)
    readonly property int cardHeight: fieldHeight + contentMargin * 2
    // A wide field for a password; a square framing the fingerprint
    // glyph while PAM waits on a finger.
    readonly property int cardWidth: prompt.service.fingerprintMode ? cardHeight : Math.min(Theme.space(312), Math.max(Theme.space(260), width - Theme.gapsOut * 2))
    readonly property var cardBorder: prompt.service.borderSpec(prompt.service.errorFlash)
    // The widest side, so the content clears a thicker one, also while a
    // ring draws the border and the rectangle's own is 0 (plan 224).
    readonly property int borderInset: Math.max(0, cardBorder.widths ? Geometry.maxWidth(cardBorder.widths) : cardBorder.width || 0)
    // A gradient, or widths that differ per side: a BorderRing, since
    // Rectangle.border paints one even color (plan 224).
    readonly property bool ringBorder: Geometry.needsOverlay(cardBorder)
    readonly property string fontFamily: Theme.font.menuFamily
    property point firstPoint: Qt.point(-1, -1)

    function submit(): void {
        if (!prompt.flow || !prompt.flow.isResponseRequired)
            return;
        prompt.service.submitted = true;
        prompt.service.errorFlash = false;
        prompt.flow.submit(input.text);
        input.text = "";
    }

    function cancel(): void {
        if (prompt.flow)
            prompt.flow.cancelAuthenticationRequest();
    }

    // Escape cancels whatever has focus. A key handler on the field
    // only ran while polkit wanted a response: the field is disabled
    // otherwise, and this window holds the keyboard exclusively.
    Shortcut {
        id: escapeKey

        objectName: "polkitEscape"
        sequence: "Escape"
        context: Qt.WindowShortcut
        onActivated: prompt.cancel()
    }

    // The pointer moving shows the Cancel pill (Omarchy's
    // PointerMoveGate, 8 px).
    HoverHandler {
        onPointChanged: {
            if (!hovered || prompt.service.cancelRevealed)
                return;
            const p = point.position;
            if (prompt.firstPoint.x < 0)
                prompt.firstPoint = p;
            else if (Math.hypot(p.x - prompt.firstPoint.x, p.y - prompt.firstPoint.y) >= 8)
                prompt.service.cancelRevealed = true;
        }
    }

    Item {
        anchors.fill: parent
        // Its own window, not a PanelPopup: mirror the prompt here in
        // a right-to-left language (plan 109).
        LayoutMirroring.enabled: I18n.rightToLeft
        LayoutMirroring.childrenInherit: true

        Rectangle {
            anchors.fill: parent
            color: Theme.polkit.scrim
        }

        MouseArea {
            anchors.fill: parent
            onClicked: {
                prompt.service.cancelRevealed = true;
                input.forceActiveFocus();
            }
        }

        Rectangle {
            id: card

            objectName: "polkitCard"
            width: prompt.cardWidth
            height: prompt.cardHeight
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: prompt.service.shakeOffset
            radius: Theme.radius
            color: Theme.polkit.background
            border.color: prompt.ringBorder ? "transparent" : prompt.cardBorder.color
            border.width: prompt.ringBorder ? 0 : prompt.cardBorder.width

            Loader {
                anchors.fill: parent
                active: prompt.ringBorder
                z: 1

                sourceComponent: BorderRing {
                    spec: prompt.cardBorder
                    radius: card.radius
                }
            }

            MouseArea {
                anchors.fill: parent
                onClicked: input.forceActiveFocus()
            }

            // Fingerprint mode: the sensor glyph, alone.
            Text {
                anchors.centerIn: parent
                visible: prompt.service.fingerprintMode
                text: "\u{F0237}"
                textFormat: Text.PlainText
                color: prompt.service.errorFlash ? Theme.polkit.textError : Theme.polkit.accent
                font.family: prompt.fontFamily
                // fonts-ignore: Omarchy's sensor glyph, 0.7 of the field (PolkitAgent.qml:485-490)
                font.pixelSize: Math.round(prompt.fieldHeight * 0.7)
            }

            Row {
                visible: !prompt.service.fingerprintMode
                anchors.fill: parent
                anchors.margins: prompt.borderInset + prompt.contentMargin
                spacing: Theme.space(14)

                Text {
                    width: Theme.space(26)
                    height: prompt.fieldHeight
                    text: "\u{F023}"
                    textFormat: Text.PlainText
                    color: prompt.service.errorFlash ? Theme.polkit.textError : Theme.polkit.accent
                    font.family: prompt.fontFamily
                    font.pixelSize: Theme.font.iconLarge
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }

                Item {
                    width: parent.width - Theme.space(40)
                    height: prompt.fieldHeight

                    TextInput {
                        id: input

                        objectName: "polkitField"
                        anchors.fill: parent
                        verticalAlignment: TextInput.AlignVCenter
                        echoMode: prompt.flow && prompt.flow.responseVisible ? TextInput.Normal : TextInput.Password
                        passwordCharacter: "\u{2022}"
                        enabled: prompt.flow !== null && prompt.flow.isResponseRequired
                        readOnly: prompt.service.submitted || prompt.service.errorFlash
                        focus: true
                        clip: true
                        color: prompt.service.errorFlash ? Theme.polkit.textError : Theme.polkit.text
                        selectionColor: Theme.alpha(Theme.polkit.accent, 0.45)
                        selectedTextColor: Theme.polkit.text
                        cursorVisible: activeFocus && !prompt.service.submitted && !prompt.service.errorFlash
                        font.family: prompt.fontFamily
                        font.pixelSize: Theme.font.iconLarge
                        onAccepted: prompt.submit()
                        onTextEdited: prompt.service.cancelRevealed = false
                        Component.onCompleted: forceActiveFocus()
                        // The field starts disabled until polkit asks for the
                        // response; a disabled item cannot hold focus, so the
                        // completion-time forceActiveFocus() is lost and typing
                        // and Enter would go nowhere. Take focus when it opens.
                        onEnabledChanged: if (enabled)
                            forceActiveFocus()
                    }

                    // "Wrong" while the failure flashes and "Checking…"
                    // while polkit answers. Otherwise PAM's question when it
                    // asks for something other than the password
                    // ("Verification code:", "PIN:"), then its error, then
                    // its message, then Omarchy's "Enter password". The
                    // question comes before the error: the flow keeps PAM's
                    // last message until another replaces it, so after
                    // pam_fprintd's "Failed to match fingerprint" a code
                    // prompt would otherwise read as that failure, in red.
                    Text {
                        id: placeholder

                        readonly property var hint: {
                            if (prompt.service.errorFlash)
                                return {
                                    text: I18n.tr("Wrong"),
                                    error: true
                                };
                            if (prompt.service.submitted)
                                return {
                                    text: I18n.tr("Checking…"),
                                    error: false
                                };
                            if (prompt.service.inputPrompt !== "")
                                return {
                                    text: prompt.service.inputPrompt,
                                    error: false
                                };
                            const note = prompt.flow ? prompt.flow.supplementaryMessage : "";
                            if (note !== "")
                                return {
                                    text: note,
                                    error: prompt.flow.supplementaryIsError
                                };
                            return {
                                text: I18n.tr("Enter password"),
                                error: false
                            };
                        }

                        objectName: "polkitPlaceholder"
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        visible: input.text.length === 0
                        text: hint.text
                        textFormat: Text.PlainText
                        color: hint.error ? Theme.polkit.textError : Theme.polkit.text
                        opacity: prompt.service.errorFlash ? 1 : 0.36
                        font.family: prompt.fontFamily
                        font.pixelSize: Theme.font.iconLarge
                        elide: Text.ElideRight
                    }

                    // Omarchy's cursor over the empty field.
                    Rectangle {
                        width: Math.max(1, Theme.space(2))
                        height: Theme.space(24)
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.polkit.text
                        visible: input.activeFocus && input.text.length === 0 && !prompt.service.submitted && !prompt.service.errorFlash
                    }
                }
            }
        }

        // What is being asked for: polkit's message above the card, and
        // which identity answers; with more than one, a click away from
        // the next.
        Rectangle {
            readonly property real naturalWidth: Math.ceil(Math.max(messageMetrics.advanceWidth, identity.visible ? identityMetrics.advanceWidth : 0, lockout.visible ? lockoutMetrics.advanceWidth : 0)) + Theme.space(24)

            width: Math.min(naturalWidth, Math.max(0, prompt.width - Theme.gapsOut * 2))
            height: Math.max(Theme.space(28), lines.implicitHeight + Theme.space(identity.visible || lockout.visible ? 16 : 10))
            anchors.horizontalCenter: card.horizontalCenter
            anchors.bottom: card.top
            anchors.bottomMargin: Theme.space(10)
            radius: Theme.radius
            color: Theme.polkit.background
            clip: true

            TextMetrics {
                id: messageMetrics

                font: message.font
                text: message.text
            }

            TextMetrics {
                id: identityMetrics

                font: identity.font
                text: identity.text
            }

            TextMetrics {
                id: lockoutMetrics

                font: lockout.font
                text: lockout.text
            }

            Column {
                id: lines

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Theme.space(12)
                anchors.rightMargin: Theme.space(12)
                spacing: Theme.space(3)

                Text {
                    id: message

                    width: parent.width
                    text: prompt.flow && prompt.flow.message !== "" ? prompt.flow.message : I18n.tr("Authentication required")
                    textFormat: Text.PlainText
                    maximumLineCount: 1
                    color: Theme.polkit.text
                    font.family: prompt.fontFamily
                    font.pixelSize: Theme.font.bodySmall
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideMiddle
                }

                Text {
                    id: identity

                    objectName: "polkitIdentity"
                    width: parent.width
                    readonly property bool several: prompt.flow !== null && prompt.flow.identities.length > 1

                    visible: prompt.flow !== null && prompt.flow.identities.length > 0
                    text: {
                        if (!visible)
                            return "";
                        const name = prompt.service.identityName(prompt.flow.selectedIdentity);
                        return several ? I18n.tr("As %1  (click to switch)", name) : I18n.tr("As %1", name);
                    }
                    textFormat: Text.PlainText
                    maximumLineCount: 1
                    color: Theme.polkit.text
                    opacity: 0.6
                    font.family: prompt.fontFamily
                    font.pixelSize: Theme.font.bodySmall
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideMiddle

                    MouseArea {
                        id: identitySwitch

                        objectName: "polkitIdentitySwitch"
                        anchors.fill: parent
                        enabled: identity.several
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            const ids = Array.from(prompt.flow.identities);
                            const i = ids.indexOf(prompt.flow.selectedIdentity);
                            prompt.flow.selectedIdentity = ids[(i + 1) % ids.length];
                        }
                    }
                }

                // pam_faillock's count: how many more failed passwords, a
                // Cancel included, lock the account (plan 290).
                Text {
                    id: lockout

                    objectName: "polkitLockout"
                    width: parent.width
                    visible: text !== ""
                    text: prompt.service.faillockWarning
                    textFormat: Text.PlainText
                    maximumLineCount: 2
                    wrapMode: Text.WordWrap
                    color: Theme.polkit.textError
                    font.family: prompt.fontFamily
                    font.pixelSize: Theme.font.bodySmall
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }

        Rectangle {
            id: cancelPill

            objectName: "polkitCancel"
            property real shown: prompt.service.cancelRevealed ? 1 : 0

            visible: shown > 0
            opacity: shown
            width: Math.ceil(cancelText.implicitWidth) + Theme.space(24)
            height: Math.max(Theme.space(28), Math.ceil(cancelText.implicitHeight) + Theme.space(10))
            anchors.horizontalCenter: card.horizontalCenter
            anchors.top: card.bottom
            anchors.topMargin: Theme.space(10)
            radius: Theme.radius
            color: cancelArea.containsMouse ? Theme.over(Theme.polkit.text, Theme.hoverFillAlpha, Theme.polkit.background) : Theme.polkit.background

            transform: Translate {
                y: -Theme.space(4) * (1 - cancelPill.shown)
            }

            Behavior on shown {
                id: cancelShowing

                NumberAnimation {
                    duration: Theme.duration(cancelShowing.targetValue > 0 ? 180 : 120)
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Theme.easeOut
                }
            }

            Text {
                id: cancelText

                anchors.centerIn: parent
                text: I18n.tr("Cancel")
                textFormat: Text.PlainText
                color: Theme.polkit.text
                opacity: cancelArea.containsMouse ? 1 : 0.72
                font.family: prompt.fontFamily
                font.pixelSize: Theme.font.bodySmall
            }

            MouseArea {
                id: cancelArea

                anchors.fill: parent
                enabled: prompt.service.cancelRevealed
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: prompt.cancel()
            }
        }
    }
}
