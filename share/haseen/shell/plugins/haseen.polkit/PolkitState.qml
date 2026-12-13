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

    // pam_faillock (plan 290): the failed passwords in its window and its
    // limits, read when a prompt opens and after each wrong password. A
    // prompt that ends unanswered (Cancel, or the shell stopping) counts as
    // a failed password too: on luna three dropped prompts locked the owner
    // out for ten minutes (2026-12-13). The prompt says so before it happens.
    property int recentFailures: 0
    property int denyAfter: 3
    property int unlockSeconds: 600
    readonly property string faillockWarning: {
        if (denyAfter <= 0 || recentFailures <= 0)
            return "";
        const left = denyAfter - recentFailures;
        const minutes = Math.max(1, Math.round(unlockSeconds / 60));
        if (left <= 0)
            return I18n.tr("Too many failed passwords: locked for up to %1 min", minutes);
        if (left === 1)
            return I18n.tr("One more failed password, or Cancel, locks you out for %1 min", minutes);
        return I18n.tr("%1 more failed passwords, Cancel included, lock you out for %2 min", left, minutes);
    }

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

    // `[polkit]`'s border spec with every color at the section's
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

    // `faillock --user`'s table, a "---conf---" line, then faillock.conf.
    // Valid entries (V) inside fail_interval count; deny, fail_interval and
    // unlock_time come from the file, else pam_faillock's defaults.
    function readFaillock(text: string, nowMs: real): void {
        const parts = String(text).split("---conf---");
        let deny = 3, interval = 900, unlock = 600;
        for (const raw of (parts[1] || "").split("\n")) {
            const m = raw.replace(/#.*/, "").match(/^\s*(deny|fail_interval|unlock_time)\s*=\s*(\d+)\s*$/);
            if (!m)
                continue;
            if (m[1] === "deny")
                deny = Number(m[2]);
            else if (m[1] === "fail_interval")
                interval = Number(m[2]);
            else
                unlock = Number(m[2]);
        }
        let count = 0;
        for (const line of parts[0].split("\n")) {
            const m = line.match(/^(\d{4}-\d\d-\d\d) (\d\d:\d\d:\d\d)\s.*\sV\s*$/);
            if (!m)
                continue;
            const at = new Date(m[1] + "T" + m[2]).getTime();
            if (!isNaN(at) && nowMs - at <= interval * 1000)
                count += 1;
        }
        denyAfter = deny;
        unlockSeconds = unlock;
        recentFailures = count;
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
