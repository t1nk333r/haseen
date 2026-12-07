import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Polkit
import Quickshell.Wayland
import qs.Haseen
import qs.Haseen.Widgets

// haseen.polkit: the session's polkit authentication agent. When an app asks
// for a privileged action, a prompt asks for the password over a dimmed
// screen; the window exists only during a request.
//
// polkit accepts one agent per session. If another agent registered first
// (hyprpolkitagent, DMS, omarchy-shell), registration fails, one line is
// logged, and that agent keeps answering; nothing else changes.
//
// The prompt is Omarchy 4.6's (shell/plugins/polkit/PolkitAgent.qml at
// v4.6.0-rc2, MIT, Copyright (c) David Heinemeier Hansson; plan 221): the
// [polkit] tokens (:14-25), a full-screen scrim in polkit.scrim (:438-441),
// a 312 x 78 card holding one row, a padlock in polkit.accent beside the
// password field with its dots, its "Enter password" placeholder and a 2 px
// cursor (:87-90, :494-590), the polkit message in a pill above the card
// (:594-653), a square with the fingerprint glyph while PAM waits on a
// finger (:481-492), and a Cancel pill below once the pointer moves
// (:655-700). A wrong password flashes: the border-error border, the words in
// text-error, "Wrong" for 1200 ms and a -8 / 8 / 0 px shake (:290-311).
// Omarchy dims the screen behind this prompt, and so does haseen: the owner
// declined a dimmed backdrop for the menu, the launcher and the pickers only
// (2026-12-06, plan 221).
//
// What it does is unchanged: the same flow calls (submit, cancel, the
// identity choice), Escape cancels, and the field takes no input until
// polkit asks for it. Fingerprint mode reads PAM's own message: pam_fprintd
// asks for no input and says to touch the reader, where Omarchy parses
// /etc/pam.d/polkit-1.
Scope {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property var flow: agent.flow

    // A response went to polkit and its answer has not come back.
    property bool submitted: false
    // A wrong password, for 1200 ms (errorTimer).
    property bool errorFlash: false
    property real shakeOffset: 0
    property bool cancelRevealed: false

    readonly property bool responseRequired: flow !== null && flow.isResponseRequired
    readonly property bool fingerprintMode: flow !== null && !responseRequired && !submitted && !errorFlash && !flow.supplementaryIsError && /finger/i.test(flow.supplementaryMessage)

    function focusedScreen(): var {
        const mon = Hyprland.focusedMonitor;
        const screens = Quickshell.screens;
        for (let i = 0; i < screens.length; i++)
            if (mon && screens[i].name === mon.name)
                return screens[i];
        return screens.length > 0 ? screens[0] : null;
    }

    // Identity exposes displayName, string (user/group name), id and isGroup.
    function identityName(identity: var): string {
        if (!identity)
            return "";
        return identity.displayName || identity.string || "";
    }

    // `[polkit]`'s border spec with every colour at the section's
    // border-alpha, which Omarchy reads for both keys (PolkitAgent.qml:21);
    // Theme.surfaceSpec reads <key>-alpha.
    function borderSpec(error: bool): var {
        const key = error ? "border-error" : "border";
        const spec = Theme.surfaceSpec("polkit", key, error ? Theme.polkit.borderError : Theme.polkit.border, Math.max(1, Theme.space(2)));
        const a = key !== "border" && Theme.shellValues["polkit." + key] ? Theme.pickAlpha("polkit.border-alpha", 1.0) : 1.0;
        if (a >= 1)
            return spec;
        const fade = c => {
            const q = typeof c === "string" ? Qt.color(c) : c;
            return Theme.alpha(q, q.a * a);
        };
        return {
            color: fade(spec.color),
            width: spec.width,
            gradient: {
                colors: spec.gradient.colors.map(fade),
                angle: spec.gradient.angle,
                enabled: spec.gradient.enabled
            }
        };
    }

    function failed(): void {
        submitted = false;
        errorFlash = true;
        errorTimer.restart();
        if (!Theme.reduceMotion)
            shakeAnimation.restart();
    }

    function reset(): void {
        submitted = false;
        errorFlash = false;
        errorTimer.stop();
        shakeAnimation.stop();
        shakeOffset = 0;
        cancelRevealed = false;
    }

    // Registration is asynchronous. When another agent owns the session,
    // Quickshell logs "An authentication agent already exists for the given
    // subject" and isRegistered stays false.
    PolkitAgent {
        id: agent

        path: "/org/haseen/PolkitAgent"
        onIsRegisteredChanged: console.info(root.pluginId + ": " + (isRegistered ? "registered as the polkit agent" : "polkit agent unregistered"))
        onIsActiveChanged: root.reset()
    }

    Connections {
        target: root.flow

        function onIsResponseRequiredChanged() {
            if (root.flow && root.flow.isResponseRequired)
                root.submitted = false;
        }
        function onAuthenticationFailed() {
            root.failed();
        }
    }

    // Single shot, armed by a wrong password: the flash lasts 1200 ms
    // (PolkitAgent.qml:299-304).
    // haseen:ui-timeout
    Timer {
        id: errorTimer

        interval: 1200
        repeat: false
        onTriggered: root.errorFlash = false
    }

    SequentialAnimation {
        id: shakeAnimation

        NumberAnimation {
            target: root
            property: "shakeOffset"
            to: -8
            duration: Theme.duration(35)
            easing.type: Easing.OutQuad
        }
        NumberAnimation {
            target: root
            property: "shakeOffset"
            to: 8
            duration: Theme.duration(50)
            easing.type: Easing.InOutQuad
        }
        NumberAnimation {
            target: root
            property: "shakeOffset"
            to: 0
            duration: Theme.duration(55)
            easing.type: Easing.OutQuad
        }
    }

    LazyLoader {
        active: agent.isActive && root.flow !== null

        PanelWindow {
            id: dialog

            screen: root.focusedScreen()
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.namespace: "haseen-polkit"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            PolkitPrompt {
                anchors.fill: parent
                service: root
            }
        }
    }
}
