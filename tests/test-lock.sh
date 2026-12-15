# shellcheck shell=bash
# haseen:covers bin/haseen-setup-fingerprint share/haseen/default/shell.json
# haseen:covers share/haseen/lib/terminal.sh share/haseen/shell/Compat/**
# haseen:covers share/haseen/shell/Haseen/**
# haseen:covers share/haseen/shell/{Common,Commons,Modules,Services,Ui,Widgets}
# haseen:covers share/haseen/shell/plugins/haseen.lock/** tools/smoke-session.conf
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Lock screen fingerprint unlock (haseen.lock): `haseen setup fingerprint`
# writes the haseen-lock-fingerprint PAM service, and the lock service, run
# in preview mode in the real engine with stub PAM services (pam_permit /
# pam_deny) in a scratch pamConfigDirectory and a stub fprintd-list, unlocks
# on a fingerprint success, keeps the password path working when the
# fingerprint fails, and offers fingerprint only with an enrolled finger and
# the service present. A real finger on a real reader is not tested here.

PLUGIN="$HASEEN_PATH/shell/plugins/haseen.lock"
QS_BIN=${QS_BIN:-/usr/bin/qs}
unset HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY

# --- the PAM service comes from haseen setup fingerprint ---------------------------
sandbox lock-setup
ROOT="$SANDBOX/root"
mkdir -p "$ROOT/etc/pam.d"
capture env HASEEN_SYSROOT="$ROOT" haseen setup fingerprint --dry-run
assert_status "setup fingerprint dry-run" 0 "$STATUS"
assert_dry_pure "setup fingerprint" "$OUTPUT"
assert_contains "writes the lock's own fingerprint service" "$OUTPUT" \
    $'DRYRUN: write /etc/pam.d/haseen-lock-fingerprint (mode 0644):\n    | #%PAM-1.0\n    | # haseen lock screen, fingerprint only (written by haseen setup fingerprint)\n    | auth       required                    pam_fprintd.so\n    | account    include                     system-local-login'
assert_not_contains "does not need Omarchy's service" "$OUTPUT" "omarchy-lock"
# Re-run on a machine that already has it: nothing to write.
printf '#%%PAM-1.0\n# haseen lock screen, fingerprint only (written by haseen setup fingerprint)\nauth       required                    pam_fprintd.so\naccount    include                     system-local-login\n' \
    >"$ROOT/etc/pam.d/haseen-lock-fingerprint"
capture env HASEEN_SYSROOT="$ROOT" haseen setup fingerprint --dry-run
assert_not_contains "an identical service is left alone" "$OUTPUT" "write /etc/pam.d/haseen-lock-fingerprint"
assert_eq "fingerprint is on by default" true "$(jq -r '.settings.fingerprint.default' "$PLUGIN/manifest.json")"
assert_eq "and uses haseen's service" haseen-lock-fingerprint "$(jq -r '.settings.fingerprintPamConfig.default' "$PLUGIN/manifest.json")"

# --- the service in the real engine --------------------------------------------------
# lock_harness NAME QML_BODY — a ShellRoot with the plugin tree linked in;
# runs it offscreen and sets RESULT to the last "RESULT {json}" line.
lock_harness() {
    local harness="$SANDBOX/$1"
    mkdir -p "$harness"
    for module in Haseen Compat Ui Commons plugins; do
        ln -sfn "$HASEEN_PATH/shell/$module" "$harness/$module"
    done
    printf '%s\n' "$2" >"$harness/shell.qml"
    # A loaded CI runner once took over 30 s to answer one PAM round (plan
    # 217), so the harnesses wait on a condition with a long ceiling.
    capture env XDG_RUNTIME_DIR="$SANDBOX_RUN" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout 150 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness"
    RESULT="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | tail -n 1)"
    [[ -n $RESULT ]] || RESULT='{"error":"no result"}'
}

if [[ -x $QS_BIN && -e /usr/lib/security/pam_permit.so ]]; then
    sandbox lock-qml
    mkdir -p "$SANDBOX_RUN" "$SANDBOX/pam"
    chmod 700 "$SANDBOX_RUN"
    PAM="$SANDBOX/pam"
    # libpam reads `other` as the default for every service in the directory.
    # Without it each conversation logged "no default config other" through
    # syslog from inside Quickshell's PAM child. That child is forked from the
    # multithreaded shell and never execs, and syslog's timestamp takes
    # glibc's tzset lock: when another shell thread held it at the fork, the
    # child waited on it forever. 18 of 3000 conversations hung that way, and
    # CI's run 49118396288 failed the wiring checks below with "no answer
    # from PAM"; with this file none of 3000 did (plan 295).
    printf '%s required pam_deny.so\n' auth account password session >"$PAM/other"
    printf 'auth required pam_permit.so\naccount required pam_permit.so\n' | tee "$PAM/pw-permit" >"$PAM/fp-permit"
    printf 'auth required pam_deny.so\naccount required pam_permit.so\n' | tee "$PAM/pw-deny" >"$PAM/fp-deny"
    # A conversation that never answers: pam_exec waits on a command that
    # shows no message and does not end in time.
    printf 'auth required pam_exec.so /usr/bin/sleep 20\naccount required pam_permit.so\n' >"$PAM/fp-hang"
    # fprintd-list's real output for a user with one enrolled finger.
    stub fprintd-list "printf '%s\n' 'found 1 devices' 'Device at /net/reactivated/Fprint/Device/0' 'Using device /net/reactivated/Fprint/Device/0' \"Fingerprints for user \$1 on Synaptics Sensors (press):\" ' - #0: right-index-finger'"

    lock_harness enrolled "$(
        cat <<QML
import QtQuick
import Quickshell
ShellRoot {
    id: probe
    property int phase: 0
    property int tick: 0
    property int mark: 0
    property var result: ({})
    property var a: null
    property var b: null
    property var h: null
    property var d: null
    property var e: null
    function make(fp: string, extra: var): var {
        const c = Qt.createComponent("file://$PLUGIN/Service.qml");
        if (c.status !== Component.Ready) {
            probe.done({ error: c.errorString() });
            return null;
        }
        const s = { preview: true, pamConfigDirectory: "$PAM", pamConfig: "pw-deny", fingerprintPamConfig: fp };
        for (const k in extra)
            s[k] = extra[k];
        return c.createObject(probe, { pluginId: "haseen.lock", settings: s });
    }
    function done(r: var): void {
        console.log("RESULT " + JSON.stringify(r));
        Qt.quit();
    }
    Component.onCompleted: {
        a = make("fp-permit", {});
        b = make("fp-deny", { fingerprintStallMs: 1000 });
        h = make("fp-hang", { fingerprintStallMs: 300 });
        d = make("fp-absent", {});
        e = make("fp-permit", { fingerprint: false });
        const v = Qt.createComponent("file://$PLUGIN/LockView.qml");
        const on = v.createObject(probe, { fingerprint: true });
        const off = v.createObject(probe, { fingerprint: false });
        const find = (item) => {
            if (item.objectName === "fingerprintHint")
                return item;
            for (const c of item.children) {
                const f = find(c);
                if (f)
                    return f;
            }
            return null;
        };
        const hint = (view) => {
            const h = find(view);
            return h ? h.visible : null;
        };
        result.hintShown = hint(on);
        result.hintHidden = hint(off);
    }
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            probe.tick += 1;
            const t = probe.tick - probe.mark;
            if (probe.phase === 0 && probe.a && probe.a.fingerprintEnrolled && probe.b.fingerprintEnrolled && t >= 10) {
                probe.result.offeredWithEnrolledFinger = probe.a.fingerprintAvailable;
                probe.result.offeredWithoutService = probe.d.fingerprintAvailable;
                probe.result.offeredWhenDisabled = probe.e.fingerprintAvailable;
                probe.e.lock();
                probe.a.lock();
                probe.result.shownAfterLock = probe.a.previewShown;
                probe.phase = 1;
                probe.mark = probe.tick;
            } else if (probe.phase === 1 && !probe.a.previewShown) {
                probe.result.fingerprintUnlocked = true;
                probe.b.lock();
                probe.h.lock();
                probe.phase = 2;
                probe.mark = probe.tick;
            } else if (probe.phase === 1 && t > 50) {
                probe.done({ error: "fingerprint success did not unlock" });
            } else if (probe.phase === 2 && t >= 5) {
                probe.result.denyStillShown = probe.b.previewShown;
                probe.result.denyStillOffered = probe.b.fingerprintAvailable;
                probe.b.submit("wrong");
                probe.phase = 3;
                probe.mark = probe.tick;
            } else if (probe.phase === 3 && !probe.b.busy && probe.b.message !== "") {
                probe.result.wrongMessage = probe.b.message;
                probe.result.failedAfterWrong = probe.b.failedAttempts;
                probe.result.shownAfterWrong = probe.b.previewShown;
                probe.result.offeredAfterWrong = probe.b.fingerprintAvailable;
                probe.phase = 4;
                probe.mark = probe.tick;
            } else if (probe.phase === 4 && ((probe.b._fingerprintGaveUp && probe.h._fingerprintGaveUp) || t > 400) /* 5 retries 2 s apart: 40 s for a loaded CI runner */) {
                probe.result.gaveUpOnDeadReader = probe.b._fingerprintGaveUp;
                probe.result.unavailableAfterGiveUp = probe.b.fingerprintUnavailable;
                probe.result.offeredAfterGiveUp = probe.b.fingerprintAvailable;
                probe.result.gaveUpOnHungReader = probe.h._fingerprintGaveUp;
                probe.result.disabledStillShown = probe.e.previewShown;
                probe.e.closePreview();
                const s = Object.assign({}, probe.b.settings);
                s.pamConfig = "pw-permit";
                probe.b.settings = s;
                probe.b.submit("right");
                probe.phase = 5;
                probe.mark = probe.tick;
            } else if (probe.phase === 5 && !probe.b.previewShown) {
                probe.result.passwordUnlocked = true;
                probe.done(probe.result);
            } else if (probe.phase === 5 && t > 50) {
                probe.done({ error: "password did not unlock" });
            }
        }
    }
}
QML
    )"
    assert_eq "the service loads" "" "$(jq -r '.error // empty' <<<"$RESULT")"
    assert_eq "fingerprint is offered with an enrolled finger" true "$(jq -r .offeredWithEnrolledFinger <<<"$RESULT")"
    assert_eq "not without the PAM service" false "$(jq -r .offeredWithoutService <<<"$RESULT")"
    assert_eq "not when turned off" false "$(jq -r .offeredWhenDisabled <<<"$RESULT")"
    assert_eq "the lock comes up" true "$(jq -r .shownAfterLock <<<"$RESULT")"
    assert_eq "a fingerprint success unlocks without typing" true "$(jq -r .fingerprintUnlocked <<<"$RESULT")"
    assert_eq "a failing fingerprint keeps the lock" true "$(jq -r .denyStillShown <<<"$RESULT")"
    assert_eq "and keeps offering it" true "$(jq -r .denyStillOffered <<<"$RESULT")"
    assert_eq "a wrong password still says so, in Omarchy's words with the count" "Authentication failed (1)" "$(jq -r .wrongMessage <<<"$RESULT")"
    assert_eq "and keeps the lock" true "$(jq -r .shownAfterWrong <<<"$RESULT")"
    assert_eq "a wrong password is counted, for the field's shake" 1 "$(jq -r .failedAfterWrong <<<"$RESULT")"
    assert_eq "a reader that fails at once is given up on" true "$(jq -r .gaveUpOnDeadReader <<<"$RESULT")"
    assert_eq "and the view is told it is unavailable (plan 221)" true "$(jq -r .unavailableAfterGiveUp <<<"$RESULT")"
    assert_eq "while it is no longer offered" false "$(jq -r .offeredAfterGiveUp <<<"$RESULT")"
    if [[ -e /usr/lib/security/pam_exec.so ]]; then
        assert_contains "a conversation that stops answering is aborted" "$OUTPUT" "fingerprint conversation stopped answering"
        assert_eq "and a reader that keeps hanging is given up on" true "$(jq -r .gaveUpOnHungReader <<<"$RESULT")"
    fi
    assert_eq "fingerprint off: no unlock without a password" true "$(jq -r .disabledStillShown <<<"$RESULT")"
    assert_eq "the right password unlocks" true "$(jq -r .passwordUnlocked <<<"$RESULT")"
    assert_eq "the hint shows inside the field" true "$(jq -r .hintShown <<<"$RESULT")"
    assert_eq "and only when offered" false "$(jq -r .hintHidden <<<"$RESULT")"
    pam_starts="$(grep -c 'config "pw-deny"' <<<"$OUTPUT" || true)"
    assert_eq "one password conversation per submit" 1 "$pam_starts"

    # No enrolled finger: never offered, even with a service that would pass.
    stub fprintd-list "printf '%s\n' 'found 1 devices' 'Using device /net/reactivated/Fprint/Device/0' \"User \$1 has no fingers enrolled for Synaptics Sensors.\""
    lock_harness unenrolled "$(
        cat <<QML
import QtQuick
import Quickshell
ShellRoot {
    id: probe
    property var svc: null
    property int tick: 0
    Component.onCompleted: {
        const c = Qt.createComponent("file://$PLUGIN/Service.qml");
        svc = c.createObject(probe, { pluginId: "haseen.lock", settings: { preview: true, pamConfigDirectory: "$PAM", pamConfig: "pw-deny", fingerprintPamConfig: "fp-permit" } });
    }
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            probe.tick += 1;
            if (probe.tick === 10)
                probe.svc.lock();
            if (probe.tick === 40) {
                console.log("RESULT " + JSON.stringify({ offered: probe.svc.fingerprintAvailable, shown: probe.svc.previewShown }));
                Qt.quit();
            }
        }
    }
}
QML
    )"
    assert_eq "no enrolled finger: not offered" false "$(jq -r .offered <<<"$RESULT")"
    assert_eq "and the lock stays until a password" true "$(jq -r .shown <<<"$RESULT")"

    # A password check that never answers: Escape cancels the attempt, and
    # the session stays locked.
    printf 'auth required pam_exec.so /usr/bin/sleep 20\naccount required pam_permit.so\n' >"$PAM/pw-hang"
    lock_harness cancel "$(
        cat <<QML
import QtQuick
import Quickshell
ShellRoot {
    id: probe
    property var s: null
    property int tick: 0
    Component.onCompleted: {
        const c = Qt.createComponent("file://$PLUGIN/Service.qml");
        s = c.createObject(probe, { pluginId: "haseen.lock", settings: { preview: true, fingerprint: false, pamConfigDirectory: "$PAM", pamConfig: "pw-hang" } });
        s.lock();
        s.submit("secret");
    }
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            probe.tick += 1;
            if (probe.tick === 5) {
                probe.s.cancelAttempt();
                console.log("RESULT " + JSON.stringify({ busy: probe.s.busy, message: probe.s.message, shown: probe.s.previewShown, failed: probe.s.failedAttempts }));
                Qt.quit();
            }
        }
    }
}
QML
    )"
    assert_eq "a hung password check can be canceled, and a cancel is no wrong password" '{"busy":false,"message":"Canceled","shown":true,"failed":0}' "$RESULT"

    # The held-lock marker names its Hyprland instance: a marker left by
    # another compositor (a crash and a new login, a nested session) must not
    # lock a fresh shell; one from this instance, or a bare legacy "1", does.
    held_probe() {
        printf '%s\n' "$1" >"$SANDBOX/run/haseen-lock-held"
        local harness="$SANDBOX/held-$2"
        mkdir -p "$harness"
        for module in Haseen Compat Ui Commons plugins; do
            ln -sfn "$HASEEN_PATH/shell/$module" "$harness/$module"
        done
        cat >"$harness/shell.qml" <<QML
import QtQuick
import Quickshell
ShellRoot {
    id: probe
    property var s: null
    property int tick: 0
    Component.onCompleted: {
        const c = Qt.createComponent("file://$PLUGIN/Service.qml");
        s = c.createObject(probe, { pluginId: "haseen.lock", settings: { preview: false, fingerprint: false, pamConfigDirectory: "$PAM", pamConfig: "pw-deny" } });
    }
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            probe.tick += 1;
            if (probe.tick === 10) {
                console.log("RESULT " + JSON.stringify({ requested: probe.s.lockRequested }));
                Qt.quit();
            }
        }
    }
}
QML
        capture env XDG_RUNTIME_DIR="$SANDBOX_RUN" HYPRLAND_INSTANCE_SIGNATURE=this-instance QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
            timeout 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness"
        RESULT="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | tail -n 1)"
    }
    held_probe "1 other-instance" other
    assert_eq "another instance's marker does not lock" '{"requested":false}' "$RESULT"
    assert_eq "and is cleared" 0 "$(cat "$SANDBOX/run/haseen-lock-held")"
    held_probe "1 this-instance" same
    assert_eq "this instance's marker takes the lock back" '{"requested":true}' "$RESULT"
    held_probe "1" legacy
    assert_eq "a legacy marker still takes the lock back" '{"requested":true}' "$RESULT"

    # A held key does not type a password (plan 103, Omarchy 6e15d76a6): a
    # wake from DPMS can deliver a key's release seconds late, and key repeat
    # would fill the field. Repeats are swallowed, Backspace and Delete keep
    # clearing, and a first press always reaches the field.
    lock_harness autorepeat "$(
        cat <<QML
import QtQuick
import Quickshell
ShellRoot {
    id: probe
    Component.onCompleted: {
        const v = Qt.createComponent("file://$PLUGIN/LockView.qml").createObject(probe, {});
        const press = (key, repeat) => {
            const e = { key: key, isAutoRepeat: repeat, accepted: false };
            return [v.dropsAutoRepeat(e), e.accepted];
        };
        const r = {};
        r.letter = press(Qt.Key_A, true);
        r.digit = press(Qt.Key_0, true);
        r.space = press(Qt.Key_Space, true);
        r.enter = press(Qt.Key_Return, true);
        r.keypadEnter = press(Qt.Key_Enter, true);
        r.backspace = press(Qt.Key_Backspace, true);
        r.del = press(Qt.Key_Delete, true);
        r.firstPress = press(Qt.Key_A, false);
        console.log("RESULT " + JSON.stringify(r));
        Qt.quit();
    }
}
QML
    )"
    assert_eq "a repeated letter is swallowed" "[true,true]" "$(jq -c .letter <<<"$RESULT")"
    assert_eq "a repeated digit is swallowed" "[true,true]" "$(jq -c .digit <<<"$RESULT")"
    assert_eq "a repeated space is swallowed" "[true,true]" "$(jq -c .space <<<"$RESULT")"
    assert_eq "a repeated Return does not submit again" "[true,true]" "$(jq -c .enter <<<"$RESULT")"
    assert_eq "nor the keypad's Enter" "[true,true]" "$(jq -c .keypadEnter <<<"$RESULT")"
    assert_eq "a held Backspace still clears" "[false,false]" "$(jq -c .backspace <<<"$RESULT")"
    assert_eq "and a held Delete" "[false,false]" "$(jq -c .del <<<"$RESULT")"
    assert_eq "a first press reaches the field" "[false,false]" "$(jq -c .firstPress <<<"$RESULT")"
    assert_contains "the field hands every key press to the filter" "$(cat "$PLUGIN/LockView.qml")" \
        "Keys.onPressed: event => root.dropsAutoRepeat(event)"

    # A wrong password shakes the field (Omarchy 4.6, 98ae695d2, plan 207):
    # each new count does, a view built with attempts already counted does
    # not, a reset to 0 stops it, and nothing moves while Hyprland's
    # animations are off.
    lock_harness shake "$(
        cat <<QML
import QtQuick
import Quickshell
import qs.Haseen
ShellRoot {
    id: probe
    property var v: null
    property var r: ({})
    property int tick: 0
    Component.onCompleted: {
        v = Qt.createComponent("file://$PLUGIN/LockView.qml").createObject(probe, { failedAttempts: 2 });
        r.built = v.shaking;
        v.failedAttempts = 3;
        r.wrong = v.shaking;
    }
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            probe.tick += 1;
            if (probe.tick === 5) {
                probe.r.settled = !probe.v.shaking;
                probe.v.failedAttempts = 4;
                probe.v.failedAttempts = 0;
                probe.r.reset = probe.v.shaking;
                Theme.reduceMotion = true;
                probe.v.failedAttempts = 1;
                probe.r.reduced = probe.v.shaking;
                console.log("RESULT " + JSON.stringify(probe.r));
                Qt.quit();
            }
        }
    }
}
QML
    )"
    assert_eq "a view built with attempts counted does not shake" false "$(jq -r .built <<<"$RESULT")"
    assert_eq "a wrong password shakes the field" true "$(jq -r .wrong <<<"$RESULT")"
    assert_eq "for a quarter of a second" true "$(jq -r .settled <<<"$RESULT")"
    assert_eq "a reset to 0 stops the shake" false "$(jq -r .reset <<<"$RESULT")"
    assert_eq "nothing shakes with the animations off" false "$(jq -r .reduced <<<"$RESULT")"

    # The field takes the keyboard back (plan 231, as Omarchy's lock does): a
    # VT switch around a suspend moves the window's focus away, and before,
    # only a click on the screen gave the field its keys again. Another item
    # taking focus stands in for the switch.
    lock_harness refocus "$(
        cat <<QML
import QtQuick
import Quickshell
ShellRoot {
    id: probe
    property var v: null
    property var input: null
    property int tick: 0
    property var r: ({})
    function find(it) {
        if (it.echoMode === TextInput.Password)
            return it;
        for (const c of it.children) {
            const f = find(c);
            if (f)
                return f;
        }
        return null;
    }
    FloatingWindow {
        id: win
        implicitWidth: 800
        implicitHeight: 600
        visible: true
        TextInput {
            id: other
            width: 10
            height: 10
        }
        Component.onCompleted: {
            probe.v = Qt.createComponent("file://$PLUGIN/LockView.qml").createObject(win.contentItem, { width: 800, height: 600 });
            probe.input = probe.find(probe.v);
        }
    }
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            probe.tick += 1;
            if (probe.tick === 5) {
                probe.r.first = probe.input.activeFocus;
                other.forceActiveFocus();
                probe.r.taken = other.activeFocus;
            } else if (probe.tick === 8) {
                probe.r.back = probe.input.activeFocus;
                console.log("RESULT " + JSON.stringify(probe.r));
                Qt.quit();
            }
        }
    }
}
QML
    )"
    assert_eq "the field has the keyboard when the lock shows" true "$(jq -r .first <<<"$RESULT")"
    assert_eq "the stand-in switch takes it away" true "$(jq -r .taken <<<"$RESULT")"
    assert_eq "and the field takes it back without a click" true "$(jq -r .back <<<"$RESULT")"

    # The wiring between the two (plan 210): a wrong password that PAM
    # refuses reaches the view the service builds, and shakes it. Neither the
    # lock surface nor the preview window exists offscreen, so the test
    # builds the view they both use, ServiceLockView, on a real Service.
    lock_harness wiring "$(
        cat <<QML
import QtQuick
import Quickshell
import qs.Haseen
ShellRoot {
    id: probe
    property var s: null
    property var v: null
    property int phase: 0
    property int tick: 0
    property int mark: 0
    property bool shook: false
    property var r: ({})
    Component.onCompleted: {
        s = Qt.createComponent("file://$PLUGIN/Service.qml").createObject(probe, { pluginId: "haseen.lock", settings: { preview: true, fingerprint: false, pamConfigDirectory: "$PAM", pamConfig: "pw-deny" } });
        const c = Qt.createComponent("file://$PLUGIN/ServiceLockView.qml");
        if (c.status !== Component.Ready) {
            console.log("RESULT " + JSON.stringify({ error: c.errorString() }));
            Qt.quit();
            return;
        }
        v = c.createObject(probe, { service: s });
        // shaking is true for 250 ms: record that it started, so a slow
        // tick cannot miss it.
        v.shakingChanged.connect(() => {
            if (probe.v.shaking)
                probe.shook = true;
        });
        s.lock();
        r.before = v.failedAttempts;
        s.submit("wrong");
    }
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            probe.tick += 1;
            const t = probe.tick - probe.mark;
            if (probe.phase === 0 && !probe.s.busy && probe.s.message !== "") {
                probe.r.counted = probe.s.failedAttempts;
                probe.r.followed = probe.v.failedAttempts;
                probe.r.shook = probe.shook;
                probe.phase = 1;
                probe.mark = probe.tick;
            } else if (probe.phase === 1 && t >= 5) {
                // Another screen locked after the first try: it does not shake.
                probe.shook = false;
                const second = Qt.createComponent("file://$PLUGIN/ServiceLockView.qml").createObject(probe, { service: probe.s });
                probe.r.secondFollowed = second.failedAttempts;
                probe.r.secondShook = second.shaking;
                Theme.reduceMotion = true;
                probe.s.submit("wrong again");
                probe.phase = 2;
                probe.mark = probe.tick;
            } else if (probe.phase === 2 && !probe.s.busy && probe.s.failedAttempts === 2) {
                probe.r.reducedFollowed = probe.v.failedAttempts;
                probe.r.reducedShook = probe.shook || probe.v.shaking;
                console.log("RESULT " + JSON.stringify(probe.r));
                Qt.quit();
            } else if (probe.tick > 1200) {
                console.log("RESULT " + JSON.stringify({ error: "no answer from PAM", r: probe.r }));
                Qt.quit();
            }
        }
    }
}
QML
    )"
    assert_eq "the service's view loads" "" "$(jq -r '.error // empty' <<<"$RESULT")"
    assert_eq "the view starts with no wrong password" 0 "$(jq -r .before <<<"$RESULT")"
    assert_eq "PAM's no raises the service's count" 1 "$(jq -r .counted <<<"$RESULT")"
    assert_eq "the service's view follows the count" 1 "$(jq -r .followed <<<"$RESULT")"
    assert_eq "and shakes its field" true "$(jq -r .shook <<<"$RESULT")"
    assert_eq "a view built after it has the count" 1 "$(jq -r .secondFollowed <<<"$RESULT")"
    assert_eq "but does not shake" false "$(jq -r .secondShook <<<"$RESULT")"
    assert_eq "with the animations off the count still follows" 2 "$(jq -r .reducedFollowed <<<"$RESULT")"
    assert_eq "but nothing shakes" false "$(jq -r .reducedShook <<<"$RESULT")"
    for f in Service.qml PreviewWindow.qml; do
        assert_contains "$f builds its view from ServiceLockView" "$(cat "$PLUGIN/$f")" "ServiceLockView {"
        assert_not_contains "and no bare LockView" "$(cat "$PLUGIN/$f")" "    LockView {"
    done

    # The blurred background (plan 221): the view shows the picture only while
    # its record names the image current/background resolves to now, in the
    # line theme-lib.sh writes ("path<TAB>mtime"), and falls back to the flat
    # background for a stale record or none.
    state="$XDG_STATE_HOME/haseen"
    mkdir -p "$state/current" "$state/lock"
    magick -size 64x36 xc:gray50 "$SANDBOX/wall.png" 2>/dev/null || printf 'x' >"$SANDBOX/wall.png"
    magick -size 64x36 xc:gray30 "$state/lock/background.jpg" 2>/dev/null || printf 'x' >"$state/lock/background.jpg"
    ln -sfn "$SANDBOX/wall.png" "$state/current/background"
    printf '%s\t%s' "$SANDBOX/wall.png" "$(stat -c %Y -- "$SANDBOX/wall.png")" >"$state/lock/background.source"
    lock_harness background "$(
        cat <<QML
import QtQuick
import Quickshell
ShellRoot {
    id: probe
    property var s: null
    property var v: null
    property int phase: 0
    property int tick: 0
    property var r: ({})
    function wallpaper() {
        for (const c of probe.v.children)
            if (c.objectName === "lockWallpaper")
                return c;
        return null;
    }
    Component.onCompleted: {
        s = Qt.createComponent("file://$PLUGIN/Service.qml").createObject(probe, { pluginId: "haseen.lock", settings: { preview: true, fingerprint: false, pamConfigDirectory: "$PAM", pamConfig: "pw-deny" } });
        v = Qt.createComponent("file://$PLUGIN/ServiceLockView.qml").createObject(probe, { service: s, width: 320, height: 180 });
        r.atStart = s.backgroundSource;
    }
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            probe.tick += 1;
            const w = probe.wallpaper();
            if (probe.phase === 0 && probe.s.backgroundFresh && w && w.status === Image.Ready) {
                probe.r.fresh = probe.s.backgroundSource;
                probe.r.shown = w.visible;
                probe.phase = 1;
                Quickshell.execDetached(["sh", "-c", "printf 'elsewhere\\\\t1' >\"\$1\"", "sh", "$state/lock/background.source"]);
            } else if (probe.phase === 1 && probe.tick % 5 === 0) {
                probe.s.lock();
                if (!probe.s.backgroundFresh) {
                    probe.r.stale = probe.s.backgroundSource;
                    probe.r.staleShown = probe.wallpaper().visible;
                    console.log("RESULT " + JSON.stringify(probe.r));
                    Qt.quit();
                }
                probe.s.closePreview();
            } else if (probe.tick > 300) {
                console.log("RESULT " + JSON.stringify({ error: "no answer", r: probe.r }));
                Qt.quit();
            }
        }
    }
}
QML
    )"
    assert_eq "the background harness answers" "" "$(jq -r '.error // empty' <<<"$RESULT")"
    assert_eq "nothing is shown before the check answers" "" "$(jq -r .atStart <<<"$RESULT")"
    assert_eq "a record naming the current background shows the blurred picture" \
        "file://$(jq -rn --arg p "$state/lock/background.jpg" '$p | split("/") | map(@uri) | join("/")')" "$(jq -r .fresh <<<"$RESULT")"
    assert_eq "drawn behind the field" true "$(jq -r .shown <<<"$RESULT")"
    assert_eq "a stale record falls back to the flat background" "" "$(jq -r .stale <<<"$RESULT")"
    assert_eq "and draws no picture" false "$(jq -r .staleShown <<<"$RESULT")"
else
    echo "  skip: quickshell or pam_permit not installed; the lock service is not loaded" >&2
fi
