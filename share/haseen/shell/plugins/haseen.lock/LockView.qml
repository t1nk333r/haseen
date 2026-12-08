import QtQuick
import Quickshell
import qs.Haseen
import qs.Haseen.Widgets
import "../../Haseen/BorderGeometry.js" as Geometry

// The lock screen itself: the blurred background, clock, date, password
// field and a preview banner. Shared by the session-lock surfaces and the
// preview window. When the fingerprint reader is armed, a fingerprint glyph
// sits inside the field's right edge, as in Omarchy's lock
// (shell/plugins/lock/LockView.qml, MIT, Copyright (c) David Heinemeier
// Hansson) and hyprlock.
//
// The field is Omarchy's (LockView.qml:23-30,120-218, plan 117; v4.6.0-rc2
// LockView.qml:26-45,159-275, plan 221): 381 x 67 px, centred on the screen,
// a 3 px outline that is `[lock]`'s border-active, or border-error after a
// failure, with its gradient where the theme has one; the `[lock]` fill, a
// heading*1.125 label, password dots at heading*1.33 with heading*0.19 letter
// spacing, shrunk to fit rather than clipped, and a 2 px cursor once
// something is typed. haseen keeps its clock and date above the field (owner,
// 2026-12-06, plan 221).
//
// The background: Omarchy draws the wallpaper through a live MultiEffect
// blur (v4.6.0-rc2 LockView.qml:119-150). The software renderer has none, so
// `haseen theme bg blur` renders the blurred picture once per background
// change and this shows the file (owner, 2026-12-06, plan 221). Until the
// service says the file is the current background's, the flat background
// shows; locking never waits for it.
//
// A wrong password shakes the field, as Omarchy 4.6's lock does
// (shell/plugins/lock/LockView.qml at v4.6.0-rc2, 98ae695d2, pull request
// 20682; plan 207): four swings that die down in 250 ms, none while
// Hyprland's animations are off (Theme.reduceMotion).
Rectangle {
    id: root

    property bool busy: false
    // message: the failure in English (a change clears the field);
    // messageText: the same, translated, as the field shows it.
    property string message: ""
    property string messageText: message
    property bool preview: false
    // Fingerprint unlock is armed: show the hint. fingerprintError: the last
    // scan did not match, so the hint turns to the error colour until the
    // next one. fingerprintUnavailable: the reader kept failing, so the hint
    // is crossed out and a line under the field says why.
    property bool fingerprint: false
    property bool fingerprintError: false
    property bool fingerprintUnavailable: false
    // Wrong passwords since the lock came up: each new one shakes the field.
    property int failedAttempts: 0
    // The blurred background's file URL, or "" for the flat background.
    property string backgroundSource: ""
    // Set once built, so a view created with attempts already counted (a
    // second screen, the preview) does not shake on its first frame.
    property bool _viewReady: false
    readonly property bool shaking: shakeAnimation.running

    readonly property int fieldWidth: 381
    readonly property int fieldHeight: 67
    readonly property int outlineThickness: 3
    // fonts-ignore: the lock is a full-screen surface, sized like Omarchy's hyprlock field
    readonly property int fieldFontSize: Math.round(Theme.font.heading * 1.125)
    // fonts-ignore: the password dots are sized like hyprlock's
    readonly property int passwordDotFontSize: Math.round(Theme.font.heading * 1.33)
    readonly property int passwordDotLetterSpacing: Math.round(Theme.font.heading * 0.19)
    // Room inside the outline between it and the field's text.
    readonly property int fieldInset: 18
    readonly property bool errorState: !root.busy && root.message !== ""
    // Omarchy's field is always outlined in border-active, border-error after
    // a failure (v4.6.0-rc2 LockView.qml:43-45), whether or not it has focus.
    readonly property color fieldBorder: root.errorState ? Theme.lock.borderError : Theme.lock.borderActive
    readonly property var fieldBorderSpec: root.errorState ? _lockBorder("border-error", Theme.lock.borderError) : _lockBorder("border-active", Theme.lock.borderActive)
    // A gradient, or widths that differ per side, which Rectangle.border
    // cannot paint: a BorderRing then (plan 224).
    readonly property bool ringBorder: Geometry.needsOverlay(fieldBorderSpec)
    // The outline's widest side, outlineThickness unless the theme sets
    // [lock] widths, which Omarchy's field draws too (LockView.qml:43-45,
    // 187-192); the text clears it.
    readonly property int fieldBorderInset: Math.max(0, fieldBorderSpec.widths ? Geometry.maxWidth(fieldBorderSpec.widths) : fieldBorderSpec.width || 0)
    readonly property string fieldText: root.busy ? I18n.tr("Checking…") : root.errorState ? root.messageText : I18n.tr("Enter Password")
    // Shrink the dots to fit once the password outgrows the field, so every
    // keystroke stays visible — otherwise long passwords clip with no
    // feedback (LockView.qml:29-31,153-154).
    readonly property real passwordDotScale: dotMetrics.advanceWidth > 0 ? Math.min(1, (input.width - 4) / dotMetrics.advanceWidth) : 1

    // Room kept clear on both sides for the hint, so the centred dots stay
    // centred and never run under it.
    readonly property bool fingerprintShown: fingerprint || fingerprintUnavailable
    readonly property real fingerprintReserve: fingerprintShown ? Math.ceil(fingerprintHint.implicitWidth + Theme.space(12)) : 0

    signal submitted(string password)
    signal cancelled
    signal attemptCancelled
    // Typing after a failure: the field goes back to its resting state.
    signal failureCleared

    color: Theme.background
    // The top item of a lock surface or the preview window, never a
    // PanelPopup: mirror here in a right-to-left language (plan 109).
    LayoutMirroring.enabled: I18n.rightToLeft
    LayoutMirroring.childrenInherit: true

    // A failed attempt clears the field for the next one.
    onMessageChanged: {
        if (message !== "")
            input.text = "";
    }

    // Shake on a wrong password, not when built or when the count resets.
    onFailedAttemptsChanged: {
        if (!_viewReady)
            return;
        if (failedAttempts > 0 && !Theme.reduceMotion) {
            shakeAnimation.restart();
        } else {
            shakeAnimation.stop();
            shakeTransform.x = 0;
        }
    }

    // `[lock]`'s border spec with every colour at the section's border-alpha,
    // which Omarchy reads for all three border keys (v4.6.0-rc2
    // LockView.qml:43-45); Theme.surfaceSpec reads <key>-alpha.
    function _lockBorder(key: string, fallback: color): var {
        const spec = Theme.surfaceSpec("lock", key, fallback, root.outlineThickness);
        const a = Theme.shellValues["lock." + key] ? Theme.pickAlpha("lock.border-alpha", 1.0) : 1.0;
        if (a >= 1)
            return spec;
        const fade = c => {
            const q = typeof c === "string" ? Qt.color(c) : c;
            return Theme.alpha(q, q.a * a);
        };
        return {
            color: fade(spec.color),
            width: spec.width,
            widths: spec.widths,
            gradient: {
                colors: spec.gradient.colors.map(fade),
                angle: spec.gradient.angle,
                enabled: spec.gradient.enabled
            }
        };
    }

    // Waking a display from DPMS can stall the compositor for seconds while
    // the monitor modesets, so the wake key's release arrives late and key
    // repeat floods the field with that character. A held key has no business
    // typing a password; only holding Backspace or Delete to clear stays
    // useful. Takes a key event, or anything with its key, isAutoRepeat and
    // accepted; true when it swallowed the event. Adapted from Omarchy
    // shell/plugins/lock/LockView.qml (6e15d76a6, pull request 7806), plan 103.
    function dropsAutoRepeat(event: var): bool {
        if (!event.isAutoRepeat || event.key === Qt.Key_Backspace || event.key === Qt.Key_Delete)
            return false;
        event.accepted = true;
        return true;
    }

    SystemClock {
        id: clock

        precision: SystemClock.Minutes
        enabled: root.visible
    }

    // Measures the masked password at full size; passwordDotScale compares
    // this against the field width to decide how far the dots must shrink.
    TextMetrics {
        id: dotMetrics

        font.family: Theme.fontFamily
        font.pixelSize: root.passwordDotFontSize
        font.letterSpacing: root.passwordDotLetterSpacing
        text: "●".repeat(input.text.length)
    }

    // The blurred background, cropped to fill the screen like a wallpaper.
    // Decoded off the GUI thread and never cached: the file is rewritten in
    // place at every background change.
    Image {
        id: wallpaper

        objectName: "lockWallpaper"
        anchors.fill: parent
        source: root.backgroundSource
        visible: status === Image.Ready
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        smooth: true
    }

    // The field takes the keyboard back whenever the window's focus moves:
    // a VT switch (the NVIDIA driver makes one around every suspend, and
    // so does any Ctrl+Alt+Fn round trip) takes the keyboard from the lock
    // surface, and Qt drops the field's active focus with it, so after a
    // resume the password went nowhere until a click (plan 231; Omarchy's
    // shell/plugins/lock/LockView.qml at v4.6.0-rc2, MIT, Copyright (c)
    // David Heinemeier Hansson, does the same).
    function restoreFocus(): void {
        if (!input.activeFocus)
            input.forceActiveFocus();
    }

    Window.onActiveFocusItemChanged: Qt.callLater(root.restoreFocus)

    // A click anywhere gives the field its keyboard back.
    MouseArea {
        anchors.fill: parent
        onClicked: input.forceActiveFocus()
    }

    Text {
        id: clockText

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: dateText.top
        anchors.bottomMargin: Theme.gap * 2
        text: Qt.formatTime(clock.date, "HH:mm")
        color: Theme.lock.text
        font.family: Theme.fontFamily
        // fonts-ignore: the full-screen clock
        font.pixelSize: Theme.fontSize * 6
    }

    Text {
        id: dateText

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: field.top
        anchors.bottomMargin: Theme.gap * 2
        // The format is a catalog string, so a language can use its own
        // comma; the names come from the interface language (plan 109).
        text: I18n.formatDate(clock.date, I18n.tr("dddd, d MMMM"))
        color: Theme.lock.placeholder
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.title
    }

    Rectangle {
        id: field

        objectName: "lockField"
        anchors.centerIn: parent
        width: root.fieldWidth
        height: root.fieldHeight
        radius: Theme.radius
        color: Theme.lock.background
        // A flat, even outline on the rectangle; a gradient or per-side one
        // as a ring above it (BorderRing), as PanelSurface draws its card.
        border.color: root.ringBorder ? "transparent" : root.fieldBorderSpec.color
        border.width: root.ringBorder ? 0 : root.fieldBorderInset
        clip: true

        transform: Translate {
            id: shakeTransform

            // A head shaking no: Omarchy's swings and timings.
            SequentialAnimation on x {
                id: shakeAnimation

                running: false

                NumberAnimation {
                    to: -14
                    duration: Theme.duration(45)
                    easing.type: Easing.OutQuad
                }
                NumberAnimation {
                    to: 12
                    duration: Theme.duration(65)
                    easing.type: Easing.InOutSine
                }
                NumberAnimation {
                    to: -8
                    duration: Theme.duration(55)
                    easing.type: Easing.InOutSine
                }
                NumberAnimation {
                    to: 4
                    duration: Theme.duration(45)
                    easing.type: Easing.InOutSine
                }
                NumberAnimation {
                    to: 0
                    duration: Theme.duration(40)
                    easing.type: Easing.OutQuad
                }
            }
        }

        Loader {
            anchors.fill: parent
            active: root.ringBorder
            z: 1

            sourceComponent: BorderRing {
                spec: root.fieldBorderSpec
                radius: field.radius
            }
        }

        TextInput {
            id: input

            anchors.fill: parent
            anchors.leftMargin: root.fieldBorderInset + root.fieldInset + root.fingerprintReserve
            anchors.rightMargin: root.fieldBorderInset + root.fieldInset + root.fingerprintReserve
            verticalAlignment: TextInput.AlignVCenter
            horizontalAlignment: TextInput.AlignHCenter
            echoMode: TextInput.Password
            passwordCharacter: "\u25CF"
            passwordMaskDelay: 0
            readOnly: root.busy
            focus: true
            clip: true
            color: Theme.lock.text
            selectionColor: Theme.lock.selection
            selectedTextColor: Theme.lock.text
            font.family: Theme.fontFamily
            // fonts-ignore: the field's sizes above
            font.pixelSize: text.length > 0 ? Math.max(1, Math.floor(root.passwordDotFontSize * root.passwordDotScale)) : root.fieldFontSize
            font.letterSpacing: text.length > 0 ? root.passwordDotLetterSpacing * root.passwordDotScale : 0
            // Omarchy's cursor: 2 px in the text colour, only once something
            // is typed (v4.6.0-rc2 LockView.qml:208-213).
            cursorVisible: activeFocus && !root.busy && !root.errorState && text.length > 0
            cursorDelegate: Rectangle {
                width: 2
                color: Theme.lock.text
                visible: input.cursorVisible
            }
            onTextChanged: {
                if (text.length > 0 && root.errorState)
                    root.failureCleared();
            }
            onAccepted: root.submitted(text)
            // Keys handles a key before the field does: a repeat dropped
            // here never types, submits or clears anything.
            Keys.priority: Keys.BeforeItem
            Keys.onPressed: event => root.dropsAutoRepeat(event)
            Keys.onEscapePressed: {
                if (root.preview)
                    root.cancelled();
                else if (root.busy)
                    root.attemptCancelled();
                else
                    text = "";
            }
        }

        Text {
            anchors.fill: input
            visible: input.text === ""
            text: root.fieldText
            color: root.busy ? Theme.lock.text : root.errorState ? Theme.lock.textError : Theme.lock.placeholder
            font.family: Theme.fontFamily
            font.pixelSize: root.fieldFontSize
            font.italic: root.errorState
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }

        Text {
            id: fingerprintHint

            objectName: "fingerprintHint"
            anchors.right: parent.right
            anchors.rightMargin: root.fieldBorderInset + root.fieldInset
            anchors.verticalCenter: parent.verticalCenter
            visible: root.fingerprintShown
            // nf-md-fingerprint, or nf-md-fingerprint_off for a reader that
            // cannot be reached (v4.6.0-rc2 LockView.qml:261-275).
            text: root.fingerprintUnavailable ? "\u{F0EB1}" : "\u{F0237}"
            color: root.fingerprintUnavailable || root.fingerprintError ? Theme.lock.textError : Theme.lock.placeholder
            font.family: Theme.fontMono
            // fonts-ignore: the fingerprint glyph sits in the field, at its size
            font.pixelSize: Math.round(root.fieldFontSize * 1.1)
        }
    }

    // The crossed-out glyph means little on its own: the words say it
    // (v4.6.0-rc2 LockView.qml:278-294).
    Text {
        id: fingerprintNotice

        objectName: "fingerprintUnavailableNotice"
        anchors.top: field.bottom
        anchors.topMargin: 18
        anchors.horizontalCenter: field.horizontalCenter
        visible: root.fingerprintUnavailable
        text: I18n.tr("Fingerprint reader unavailable")
        color: Theme.lock.textError
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.heading
        font.italic: true
    }

    Text {
        anchors.top: fingerprintNotice.visible ? fingerprintNotice.bottom : field.bottom
        anchors.topMargin: Theme.gap * 2
        anchors.horizontalCenter: parent.horizontalCenter
        visible: root.preview
        text: I18n.tr("Preview: the session is not locked. Escape closes it.")
        color: Theme.warning
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.body
    }

    Component.onCompleted: {
        _viewReady = true;
        Qt.callLater(root.restoreFocus);
    }
}
