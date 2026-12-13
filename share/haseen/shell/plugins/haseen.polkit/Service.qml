import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Polkit
import Quickshell.Wayland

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

    function focusedScreen(): var {
        const mon = Hyprland.focusedMonitor;
        const screens = Quickshell.screens;
        for (let i = 0; i < screens.length; i++)
            if (mon && screens[i].name === mon.name)
                return screens[i];
        return screens.length > 0 ? screens[0] : null;
    }

    // What the prompt shows: the submitted state, the failure flash and
    // shake, the Cancel pill and fingerprint mode (PolkitState.qml).
    PolkitState {
        id: prompt

        flow: root.flow
    }

    // Registration is asynchronous. When another agent owns the session,
    // Quickshell logs "An authentication agent already exists for the given
    // subject" and isRegistered stays false.
    PolkitAgent {
        id: agent

        path: "/org/haseen/PolkitAgent"
        onIsRegisteredChanged: console.info(root.pluginId + ": " + (isRegistered ? "registered as the polkit agent" : "polkit agent unregistered"))
        onIsActiveChanged: {
            prompt.reset();
            if (isActive)
                faillock.running = true;
        }
    }

    // How close the owner is to pam_faillock's lockout (PolkitState says
    // why); read again after each wrong password.
    Process {
        id: faillock

        command: ["sh", "-c", "faillock --user \"$(id -un)\" 2>/dev/null; echo ---conf---; cat /etc/security/faillock.conf 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: prompt.readFaillock(text, Date.now())
        }
    }

    Connections {
        target: root.flow

        function onAuthenticationFailed() {
            faillock.running = true;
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
                service: prompt
            }
        }
    }
}
