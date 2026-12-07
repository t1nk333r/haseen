import QtQuick
import qs.Haseen

// What the polkit prompt shows, kept apart from the agent and its window so
// a test can drive it with a stub flow in the offscreen engine, where neither
// a polkit agent nor a PanelWindow exists. Service.qml holds one, fed by its
// agent's flow, and hands it to PolkitPrompt; Service.qml says what the
// prompt is and whose code it follows (Omarchy 4.6, plan 221).
Item {
    id: root

    // The agent's AuthFlow, or null between requests.
    property var flow: null

    // A response went to polkit and its answer has not come back.
    property bool submitted: false
    // A wrong password, for 1200 ms (errorTimer).
    property bool errorFlash: false
    property real shakeOffset: 0
    property bool cancelRevealed: false

    readonly property bool responseRequired: flow !== null && flow.isResponseRequired
    // pam_fprintd asks for no input and says to touch the reader. Never
    // while polkit wants an answer, so a field that takes input always shows.
    readonly property bool fingerprintMode: flow !== null && !responseRequired && !submitted && !errorFlash && !flow.supplementaryIsError && /finger/i.test(flow.supplementaryMessage)
    // PAM's question when it asks something other than the password
    // ("Verification code:", "PIN:"), else "". pam_unix's own "Password:"
    // reads as Omarchy's "Enter password" instead.
    readonly property string inputPrompt: {
        const text = flow ? String(flow.inputPrompt || "").trim() : "";
        return /^password:?$/i.test(text) ? "" : text;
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
            widths: spec.widths,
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
}
