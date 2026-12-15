# shellcheck shell=bash
# haseen:covers share/haseen/shell/plugins/haseen.polkit/**
# haseen:covers share/haseen/shell/Haseen/** share/haseen/i18n/*/shell.json
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# The polkit prompt (haseen.polkit, plan 221), built in the real engine on a
# real PolkitState with a stub AuthFlow: no polkit agent or PanelWindow
# exists offscreen. Enter sends the text and empties the field, and nothing
# is sent while polkit asks for nothing; a wrong password holds the field
# read-only for the whole 1200 ms flash and leaves it empty; fingerprint mode
# never hides a field polkit wants an answer in; Escape cancels; PAM's own
# question replaces "Enter password" unless it is the plain password prompt,
# and comes before a stale PAM error, which is red; and the identity line
# shows one identity, with the switch only when there are several.

PLUGIN="$HASEEN_PATH/shell/plugins/haseen.polkit"
QS_BIN=${QS_BIN:-/usr/bin/qs}
unset HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY

if [[ -x $QS_BIN ]]; then
    sandbox polkit-qml
    mkdir -p "$SANDBOX_RUN" "$SANDBOX/harness"
    chmod 700 "$SANDBOX_RUN"
    harness="$SANDBOX/harness"
    for module in Haseen Compat Ui Commons plugins; do
        ln -sfn "$HASEEN_PATH/shell/$module" "$harness/$module"
    done
    cat >"$harness/shell.qml" <<QML
import QtQuick
import Quickshell
import qs.Haseen
ShellRoot {
    id: probe
    property var state: null
    property var prompt: null
    property int tick: 0
    property real failedAt: 0
    property bool heldEveryTick: true
    property bool emptyEveryTick: true
    property var r: ({})

    // The AuthFlow the prompt reads: its properties, its failure signal and
    // a record of what it was asked.
    QtObject {
        id: flow
        property bool isResponseRequired: true
        property bool responseVisible: false
        property string inputPrompt: "Password: "
        property string supplementaryMessage: ""
        property bool supplementaryIsError: false
        property string message: "Authentication is needed to run a test"
        property var identities: []
        property var selectedIdentity: null
        property var submitted: []
        property int canceled: 0
        signal authenticationFailed()
        function submit(text) { submitted = submitted.concat([text]); }
        function cancelAuthenticationRequest() { canceled += 1; }
    }

    function find(node, name) {
        if (!node)
            return null;
        if (node.objectName === name)
            return node;
        const kids = node.data || [];
        for (let i = 0; i < kids.length; i++) {
            const hit = find(kids[i], name);
            if (hit)
                return hit;
        }
        return null;
    }

    Component.onCompleted: {
        const sc = Qt.createComponent("file://$PLUGIN/PolkitState.qml");
        const pc = Qt.createComponent("file://$PLUGIN/PolkitPrompt.qml");
        if (sc.status !== Component.Ready || pc.status !== Component.Ready) {
            console.log("RESULT " + JSON.stringify({ error: sc.errorString() + pc.errorString() }));
            Qt.quit();
            return;
        }
        state = sc.createObject(probe, { flow: flow });
        prompt = pc.createObject(probe, { service: state, width: 1280, height: 720 });
        const field = find(prompt, "polkitField");
        const placeholder = find(prompt, "polkitPlaceholder");
        const identity = find(prompt, "polkitIdentity");
        const identitySwitch = find(prompt, "polkitIdentitySwitch");
        const escape = find(prompt, "polkitEscape");
        r.found = [field, placeholder, identity, identitySwitch, escape].every(x => x !== null);

        // The plain password prompt reads as Omarchy's words; another
        // question is PAM's own.
        r.passwordPrompt = placeholder.text;
        flow.inputPrompt = "Verification code:";
        r.otherPrompt = placeholder.text;
        flow.inputPrompt = "password";
        r.barePrompt = placeholder.text;
        flow.inputPrompt = "";
        r.noPrompt = placeholder.text;

        // Which of PAM's words the empty field shows, and in which color.
        // The flow keeps its last message until another replaces it, so a
        // question other than the password's comes before an error.
        const hint = () => ({
                text: placeholder.text,
                red: Qt.colorEqual(placeholder.color, Theme.polkit.textError)
            });
        r.colorsDiffer = !Qt.colorEqual(Theme.polkit.text, Theme.polkit.textError);
        flow.inputPrompt = "Password: ";
        r.plainDefault = hint();
        flow.supplementaryMessage = "Please wait";
        r.plainMessage = hint();
        flow.supplementaryMessage = "Failed to match fingerprint";
        flow.supplementaryIsError = true;
        r.plainError = hint();
        flow.inputPrompt = "Verification code:";
        r.staleErrorQuestion = hint();
        flow.supplementaryMessage = "Please wait";
        flow.supplementaryIsError = false;
        r.messageQuestion = hint();
        flow.supplementaryMessage = "";
        flow.inputPrompt = "";

        // pam_fprintd's message while polkit still wants an answer keeps the
        // field; with no answer wanted, the fingerprint square shows.
        flow.supplementaryMessage = "Place your finger on the fingerprint reader";
        r.fingerWhileRequired = state.fingerprintMode;
        flow.isResponseRequired = false;
        r.fingerWithoutAnswer = state.fingerprintMode;
        flow.isResponseRequired = true;
        r.fingerAgain = state.fingerprintMode;
        flow.supplementaryMessage = "";

        // One identity: named, no switch. Several: the hint, and a click
        // moves to the next and wraps.
        r.noIdentity = identity.visible;
        const root = { displayName: "root" };
        flow.identities = [root];
        flow.selectedIdentity = root;
        r.oneIdentity = identity.visible ? identity.text : "";
        r.oneSwitch = identitySwitch.enabled;
        const alice = { displayName: "Alice" };
        const wheel = { string: "wheel", isGroup: true };
        flow.identities = [alice, wheel];
        flow.selectedIdentity = alice;
        r.severalIdentities = identity.text;
        r.severalSwitch = identitySwitch.enabled;
        identitySwitch.clicked(null);
        r.switched = state.identityName(flow.selectedIdentity);
        identitySwitch.clicked(null);
        r.wrapped = state.identityName(flow.selectedIdentity);

        // Nothing is sent while polkit asks for nothing.
        flow.isResponseRequired = false;
        field.text = "early";
        prompt.submit();
        r.sentUnasked = flow.submitted.length;
        r.checkingUnasked = state.submitted;
        flow.isResponseRequired = true;

        // Enter submits: it sends the text and empties the field.
        field.text = "hunter2";
        field.accepted();
        r.sent = flow.submitted;
        r.cleared = field.text;
        r.checking = placeholder.text;
        r.readOnlyWhileChecking = field.readOnly;
        r.fingerWhileChecking = state.fingerprintMode;

        // A wrong password: the flash, read-only and empty throughout.
        flow.authenticationFailed();
        failedAt = Date.now();
        r.flashing = state.errorFlash;
        r.wrong = placeholder.text;
        r.wrongRed = Qt.colorEqual(placeholder.color, Theme.polkit.textError);
        r.readOnlyOnFailure = field.readOnly;
        r.textOnFailure = field.text;
        state.errorFlashChanged.connect(() => {
            if (!probe.state.errorFlash)
                probe.r.flashLasted = Date.now() - probe.failedAt;
        });

        // Escape cancels.
        escape.activated();
        r.canceled = flow.canceled;

        // pam_faillock's count (plan 290): faillock's table, then its
        // configuration. Only valid entries inside fail_interval count.
        const lockout = find(prompt, "polkitLockout");
        const now = new Date("2026-12-13T23:33:00").getTime();
        const table = rows => "t1nk33r:\nWhen                Type  Source   Valid\n" + rows.map(t => t + " SVC   polkit-1 V").join("\n") + "\n";
        r.lockoutHidden = lockout.visible;
        state.readFaillock(table(["2026-12-13 23:32:06"]) + "---conf---\n", now);
        r.oneFailure = state.faillockWarning;
        r.lockoutShown = lockout.visible;
        state.readFaillock(table(["2026-12-13 23:31:00", "2026-12-13 23:32:06"]) + "---conf---\n", now);
        r.twoFailures = state.faillockWarning;
        state.readFaillock(table(["2026-12-13 23:30:00", "2026-12-13 23:31:00", "2026-12-13 23:32:06"]) + "---conf---\n", now);
        r.locked = state.faillockWarning;
        state.readFaillock(table(["2026-12-13 22:00:00"]) + "---conf---\n", now);
        r.oldFailure = state.faillockWarning;
        state.readFaillock(table(["2026-12-13 23:32:06"]) + "---conf---\n# deny = 9\ndeny = 5\nunlock_time = 1200\n", now);
        r.configured = state.faillockWarning;
        state.readFaillock("t1nk33r:\nWhen Type Source Valid\n2026-12-13 23:32:06 SVC polkit-1 I\n---conf---\n", now);
        r.invalidEntry = state.faillockWarning;
        r.lockoutHiddenAgain = lockout.visible;
    }

    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            probe.tick += 1;
            if (!probe.prompt) {
                Qt.quit();
                return;
            }
            const field = probe.find(probe.prompt, "polkitField");
            if (probe.state.errorFlash) {
                probe.heldEveryTick = probe.heldEveryTick && field.readOnly;
                probe.emptyEveryTick = probe.emptyEveryTick && field.text === "";
                return;
            }
            if (probe.r.flashLasted !== undefined || probe.tick > 100) {
                probe.r.heldEveryTick = probe.heldEveryTick;
                probe.r.emptyEveryTick = probe.emptyEveryTick;
                probe.r.readOnlyAfter = field.readOnly;
                probe.r.textAfter = field.text;
                probe.r.placeholderAfter = probe.find(probe.prompt, "polkitPlaceholder").text;
                console.log("RESULT " + JSON.stringify(probe.r));
                Qt.quit();
            }
        }
    }
}
QML
    capture env XDG_RUNTIME_DIR="$SANDBOX_RUN" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout 120 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness"
    RESULT="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | tail -n 1)"
    [[ -n $RESULT ]] || RESULT='{"error":"no result"}'
    r() { jq -c "$1" <<<"$RESULT"; }

    assert_eq "the prompt builds" "" "$(jq -r '.error // empty' <<<"$RESULT")"
    assert_eq "every part the test reads is found" true "$(r .found)"
    assert_eq "pam_unix's Password: reads as Enter password" '"Enter password"' "$(r .passwordPrompt)"
    assert_eq "a second factor shows PAM's question" '"Verification code:"' "$(r .otherPrompt)"
    assert_eq "a bare password prompt also reads as Enter password" '"Enter password"' "$(r .barePrompt)"
    assert_eq "no prompt reads as Enter password" '"Enter password"' "$(r .noPrompt)"
    assert_eq "the theme tells text from text-error" true "$(r .colorsDiffer)"
    assert_eq "the plain password prompt, no message: Enter password" '{"text":"Enter password","red":false}' "$(r .plainDefault)"
    assert_eq "the plain password prompt shows PAM's message" '{"text":"Please wait","red":false}' "$(r .plainMessage)"
    assert_eq "and its error, in red" '{"text":"Failed to match fingerprint","red":true}' "$(r .plainError)"
    assert_eq "a new question wins over a stale error, not in red" '{"text":"Verification code:","red":false}' "$(r .staleErrorQuestion)"
    assert_eq "and over a message" '{"text":"Verification code:","red":false}' "$(r .messageQuestion)"
    assert_eq "no fingerprint square while polkit wants an answer" false "$(r .fingerWhileRequired)"
    assert_eq "the fingerprint square once it wants none" true "$(r .fingerWithoutAnswer)"
    assert_eq "and the field again when it asks" false "$(r .fingerAgain)"
    assert_eq "no identity line without identities" false "$(r .noIdentity)"
    assert_eq "a single identity is named" '"As root"' "$(r .oneIdentity)"
    assert_eq "with nothing to switch to" false "$(r .oneSwitch)"
    assert_eq "several identities offer the switch" '"As Alice  (click to switch)"' "$(r .severalIdentities)"
    assert_eq "which is enabled" true "$(r .severalSwitch)"
    assert_eq "a click answers as the next identity" '"wheel"' "$(r .switched)"
    assert_eq "and wraps to the first" '"Alice"' "$(r .wrapped)"
    assert_eq "nothing is sent while polkit asks for nothing" 0 "$(r .sentUnasked)"
    assert_eq "and it does not wait for an answer" false "$(r .checkingUnasked)"
    assert_eq "Enter sends the text once" '["hunter2"]' "$(r .sent)"
    assert_eq "and empties the field" '""' "$(r .cleared)"
    assert_eq "while polkit checks" '"Checking…"' "$(r .checking)"
    assert_eq "the field is read-only while it checks" true "$(r .readOnlyWhileChecking)"
    assert_eq "no fingerprint square while it checks" false "$(r .fingerWhileChecking)"
    assert_eq "a failure flashes" true "$(r .flashing)"
    assert_eq "with Wrong" '"Wrong"' "$(r .wrong)"
    assert_eq "in red" true "$(r .wrongRed)"
    assert_eq "the field is read-only on failure" true "$(r .readOnlyOnFailure)"
    assert_eq "and empty" '""' "$(r .textOnFailure)"
    assert_eq "no lockout line without failures" false "$(r .lockoutHidden)"
    assert_eq "one failure: two more lock the account" '"2 more failed passwords, Cancel included, lock you out for 10 min"' "$(r .oneFailure)"
    assert_eq "the line shows" true "$(r .lockoutShown)"
    assert_eq "two failures: one more, or Cancel, locks it" '"One more failed password, or Cancel, locks you out for 10 min"' "$(r .twoFailures)"
    assert_eq "three: locked" '"Too many failed passwords: locked for up to 10 min"' "$(r .locked)"
    assert_eq "a failure older than fail_interval does not count" '""' "$(r .oldFailure)"
    assert_eq "faillock.conf's deny and unlock_time count, comments not" '"4 more failed passwords, Cancel included, lock you out for 20 min"' "$(r .configured)"
    assert_eq "an invalid (reset) entry does not count" '""' "$(r .invalidEntry)"
    assert_eq "and the line hides again" false "$(r .lockoutHiddenAgain)"
    assert_eq "read-only on every tick of the flash" true "$(r .heldEveryTick)"
    assert_eq "and empty on every tick" true "$(r .emptyEveryTick)"
    assert_eq "the flash lasts its 1200 ms" true "$(jq '.flashLasted >= 1150' <<<"$RESULT")"
    assert_eq "then the field takes input again" false "$(r .readOnlyAfter)"
    assert_eq "still empty" '""' "$(r .textAfter)"
    assert_eq "asking for the password again" '"Enter password"' "$(r .placeholderAfter)"
    assert_eq "Escape cancels the request" 1 "$(r .canceled)"
else
    echo "  skip: quickshell not installed; the polkit prompt is not loaded" >&2
fi
