# shellcheck shell=bash
# haseen:covers bin/haseen-screensaver bin/haseen-screensaver-style
# haseen:covers share/haseen/shell/plugins/haseen.{idle,screensaver}/**
# haseen:covers tests/fixtures/omarchy46-screensaver/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Omarchy 4.6's screensaver and idle changes (plan 214):
#   - org.freedesktop.ScreenSaver, owned by a helper of haseen.idle
#     (Omarchy 5cf57afc6), its inhibits folded into the idle timeouts;
#   - Omarchy's native screensaver binary as the `omarchy` style
#     (Omarchy ce0ef48a8, pull request 16800);
#   - the re-arm (c5f98c652) and launch-grace (a87ab405c) fixes, which
#     haseen's per-key monitors and input-only cycle counts do not need.
# The JS runs in Qt's own engine (qml), the one Quickshell uses; the D-Bus
# helper runs on a private bus (dbus-run-session).

PLUGINS="$HASEEN_PATH/shell/plugins"
QML_BIN=${QML_BIN:-/usr/lib/qt6/bin/qml}
HELPER="$PLUGINS/haseen.idle/inhibit.py"
SS_FIXTURE="$FIXTURES/omarchy46-screensaver"

# --- IdleLogic: inhibits taken over D-Bus ---------------------------------------
if [[ -x $QML_BIN ]]; then
    sandbox o46-idle-logic
    harness="$SANDBOX/harness"
    mkdir -p "$harness"
    cat >"$harness/Harness.qml" <<EOF
import QtQuick
import "file://$PLUGINS/haseen.idle/IdleLogic.js" as Idle
Item {
    function out(name, v) { console.warn("RESULT " + name + " " + JSON.stringify(v)); }
    Component.onCompleted: {
        const t = (s, f) => { const r = Idle.timeouts(s, f, true); return [r.screensaver, r.lock, r.dpms, r.suspend].join(","); };
        out("inhibited", t({ suspendAfter: 600 }, { inhibited: true }));
        out("inhibited-no-respect", t({ suspendAfter: 600, respectInhibitors: false }, { inhibited: true }));
        out("inhibited-battery", t({ suspendAfter: 600, onBattery: { lockAfter: 60 } }, { inhibited: true, onBattery: true }));
        out("not-inhibited", t({ suspendAfter: 600 }, { inhibited: false }));
        out("m-inhibited", Idle.monitors(Idle.timeouts({}, { inhibited: true }, true), true, null));
        // An inhibit that arrives during a screensaver cycle: no screensaver
        // monitor, so the service ends the cycle (onTimeoutsChanged) and the
        // keys go back to none.
        const c0 = Idle.timeouts({}, {}, true);
        out("m-inhibited-cycle", Idle.monitors(Idle.timeouts({}, { inhibited: true }, true), true, c0));
        // c5f98c652: a new timeout is a new key, so a new IdleMonitor; an
        // unchanged one keeps its key and its count.
        const before = Idle.monitors(Idle.timeouts({}, {}, true), true, null);
        const after = Idle.monitors(Idle.timeouts({ lockAfter: 600 }, {}, true), true, null);
        out("rekey", [before, after]);
        // ... and during a cycle a settings change keeps the cycle's lock and
        // dpms keys, so the screensaver stays and the deadlines hold.
        out("rekey-cycle", Idle.monitors(Idle.timeouts({ lockAfter: 600, screensaverAfter: 30 }, {}, true), true, c0));
        // a87ab405c: the cycle's lock counts on input only, from the time
        // left (here 2 s); input restarts it, so it never locks someone
        // who is pressing keys.
        const near = Idle.timeouts({ screensaverAfter: 150, lockAfter: 152 }, {}, true);
        out("grace", Idle.monitors(near, true, true));
        Qt.quit();
    }
}
EOF
    js_out="$(cd "$harness" && QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 timeout 30 "$QML_BIN" Harness.qml 2>&1 | sed -n 's/^.*RESULT //p')"
    r() { sed -n "s/^$1 //p" <<<"$js_out"; }
    assert_eq "a D-Bus inhibit holds every monitor off while respectInhibitors is on" '"0,0,0,0"' "$(r inhibited)"
    assert_eq "with respectInhibitors off it holds only suspend, as a Wayland inhibitor does" '"150,300,330,0"' "$(r inhibited-no-respect)"
    assert_eq "on battery as on AC" '"0,0,0,0"' "$(r inhibited-battery)"
    assert_eq "no inhibit, the configured timeouts" '"150,300,330,600"' "$(r not-inhibited)"
    assert_eq "an inhibit runs no monitor" '[]' "$(r m-inhibited)"
    assert_eq "an inhibit during a cycle removes the cycle's monitors too" '[]' "$(r m-inhibited-cycle)"
    assert_eq "re-arm (c5f98c652): a changed timeout gets a new key, the others keep theirs" \
        '[["screensaver:150:1","lock:300:1","dpms:330:1"],["screensaver:150:1","lock:600:1","dpms:330:1"]]' "$(r rekey)"
    assert_eq "re-arm (c5f98c652): mid-cycle, only the screensaver key changes" \
        '["screensaver:30:1","lock:150:0","dpms:180:0","presence:1:0"]' "$(r rekey-cycle)"
    assert_eq "launch grace (a87ab405c): the cycle's lock is input-only, so input restarts it" \
        '["screensaver:150:1","lock:2:0","dpms:180:0","presence:1:0"]' "$(r grace)"
else
    echo "  skip: $QML_BIN not installed, IdleLogic not exercised" >&2
fi

# --- the service: the helper is opt-in and its inhibits reach the timeouts --------
svc_qml="$PLUGINS/haseen.idle/Service.qml"
manifest="$PLUGINS/haseen.idle/manifest.json"
assert_eq "dbusInhibit is a boolean setting" "boolean" "$(jq -r '.settings.dbusInhibit.type // empty' "$manifest")"
assert_eq "dbusInhibit ships off (plan 214, owner's step)" "false" "$(jq -r '.settings.dbusInhibit.default' "$manifest")"
assert_contains "the service runs the helper with the system python" "$(cat "$svc_qml")" '"/usr/bin/python3"'
assert_contains "the helper's stdin stays open, so it ends with the shell" "$(cat "$svc_qml")" "stdinEnabled: true"
assert_contains "the inhibits reach the timeouts" "$(cat "$svc_qml")" "inhibited: root.inhibited"
assert_contains "the restart is a ui-timeout, not a poll" "$(grep -B1 -A2 'id: helperRestart' "$svc_qml" | tr '\n' ' ')" "interval: 5000"

# --- the D-Bus helper on a private bus ------------------------------------------
if ! python3 -c 'import gi; gi.require_version("Gio", "2.0"); gi.require_version("GLibUnix", "2.0")' 2>/dev/null; then
    echo "  skip: python-gobject not installed, the ScreenSaver helper not exercised" >&2
elif [[ ! -f $HELPER ]]; then
    assert_eq "the ScreenSaver helper exists" "present" "missing"
else
    sandbox o46-inhibit
    XDG_RUNTIME_DIR="$SANDBOX/run"
    export XDG_RUNTIME_DIR
    driver="$SANDBOX/driver.py"
    cat >"$driver" <<'PY'
import json
import os
import select
import subprocess
import sys
import time

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

NAME = "org.freedesktop.ScreenSaver"
helper, scenario = sys.argv[1], sys.argv[2]
result = {}


def bus():
    return Gio.DBusConnection.new_for_address_sync(
        os.environ["DBUS_SESSION_BUS_ADDRESS"],
        Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION,
        None, None)


def call(conn, dest, path, iface, method, args, sig):
    v = conn.call_sync(dest, path, iface, method, GLib.Variant(sig, args) if sig else None,
                       None, Gio.DBusCallFlags.NONE, 5000, None)
    return v.unpack() if v is not None else None


def ss(conn, path, method, args, sig):
    return call(conn, NAME, path, NAME, method, args, sig)


def dbus(conn, method, args, sig):
    return call(conn, "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", method, args, sig)


class Helper:
    def __init__(self):
        self.p = subprocess.Popen(["/usr/bin/python3", helper], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self.buf = b""
        self.lines = []

    def line(self, timeout=5):
        end = time.monotonic() + timeout
        while b"\n" not in self.buf:
            left = end - time.monotonic()
            if left <= 0 or not select.select([self.p.stdout], [], [], left)[0]:
                return None
            chunk = os.read(self.p.stdout.fileno(), 4096)
            if not chunk:
                return None
            self.buf += chunk
        raw, self.buf = self.buf.split(b"\n", 1)
        state = json.loads(raw)
        self.lines.append(state)
        return state

    def until(self, pred, timeout=5):
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            s = self.line(end - time.monotonic())
            if s is None:
                return None
            if pred(s):
                return s
        return None

    def apps(self, s):
        return sorted(i["app"] for i in s["inhibitors"]) if s else None

    def close(self):
        self.p.stdin.close()
        try:
            return self.p.wait(5)
        except subprocess.TimeoutExpired:
            self.p.kill()
            return "hung"


if scenario == "main":
    h = Helper()
    result["owned"] = bool(h.until(lambda s: s["owned"]))
    a, b = bus(), bus()
    ca = ss(a, "/ScreenSaver", "Inhibit", ("Firefox", "video"), "(ss)")[0]
    result["cookie_nonzero"] = ca != 0
    result["after_a"] = h.apps(h.line())
    cb = ss(b, "/org/freedesktop/ScreenSaver", "Inhibit", ("Chromium", "Video Wake Lock"), "(ss)")[0]
    result["after_b"] = h.apps(h.line())
    result["distinct"] = ca != cb
    # b cannot release a's inhibit; releasing its own shows a's still held.
    ss(b, "/org/freedesktop/ScreenSaver", "UnInhibit", (ca,), "(u)")
    ss(b, "/org/freedesktop/ScreenSaver", "UnInhibit", (cb,), "(u)")
    result["after_b_release"] = h.apps(h.line())
    # a leaves the bus without UnInhibit: its inhibit goes with it.
    a.close_sync(None)
    result["after_a_gone"] = h.apps(h.line())
    # Unknown methods and PowerManagement stay unanswered.
    try:
        call(b, "org.freedesktop.PowerManagement", "/org/freedesktop/PowerManagement/Inhibit",
             "org.freedesktop.PowerManagement.Inhibit", "Inhibit", ("x", "y"), "(ss)")
        result["power"] = "answered"
    except GLib.Error as e:
        result["power"] = "unowned" if "ServiceUnknown" in e.message or "not provided" in e.message else e.message
    result["exit_on_stdin_close"] = h.close()
elif scenario == "taken":
    other = bus()
    result["other_request"] = dbus(other, "RequestName", (NAME, 0), "(su)")[0]
    h = Helper()
    first = h.line()
    result["first_owned"] = first["owned"] if first else None
    time.sleep(0.5)
    result["owner_is_other"] = dbus(other, "GetNameOwner", (NAME,), "(s)")[0] == other.get_unique_name()
    dbus(other, "ReleaseName", (NAME,), "(s)")
    result["owned_after_release"] = bool(h.until(lambda s: s["owned"]))
    # Another owner that asks to replace it gets the name; the helper's
    # inhibits are dropped, since calls no longer reach it.
    c = bus()
    ss(c, "/org/freedesktop/ScreenSaver", "Inhibit", ("mpv", "playing"), "(ss)")
    h.line()
    result["replace_request"] = dbus(other, "RequestName", (NAME, 2), "(su)")[0]
    yielded = h.until(lambda s: not s["owned"])
    result["yielded"] = {"owned": yielded["owned"], "inhibitors": yielded["inhibitors"]} if yielded else None
    result["exit"] = h.close()
print("RESULT " + json.dumps(result, sort_keys=True))
PY
    run_bus() {
        capture env DBUS_SYSTEM_BUS_ADDRESS="unix:path=$SANDBOX/no-system-bus" \
            timeout 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- /usr/bin/python3 "$driver" "$HELPER" "$1"
    }
    run_bus main
    res="$(sed -n 's/^RESULT //p' <<<"$OUTPUT")"
    [[ -n $res ]] || assert_eq "the main scenario ran" "a RESULT line" "$OUTPUT"
    jr() { jq -c "$1" <<<"${res:-null}"; }
    assert_eq "the helper owns org.freedesktop.ScreenSaver" "true" "$(jr .owned)"
    assert_eq "Inhibit on /ScreenSaver answers a nonzero cookie" "true" "$(jr .cookie_nonzero)"
    assert_eq "... and the service hears of it" '["Firefox"]' "$(jr .after_a)"
    assert_eq "Inhibit on /org/freedesktop/ScreenSaver too, with its own cookie" '["Chromium","Firefox"]' "$(jr .after_b)"
    assert_eq "cookies are distinct" "true" "$(jr .distinct)"
    assert_eq "another caller cannot release an inhibit; its own release leaves the first" '["Firefox"]' "$(jr .after_b_release)"
    assert_eq "a caller leaving the bus releases its inhibits" '[]' "$(jr .after_a_gone)"
    assert_eq "org.freedesktop.PowerManagement stays unowned" '"unowned"' "$(jr .power)"
    assert_eq "the helper exits 0 when the shell closes its stdin" "0" "$(jr .exit_on_stdin_close)"

    run_bus taken
    res="$(sed -n 's/^RESULT //p' <<<"$OUTPUT")"
    [[ -n $res ]] || assert_eq "the taken scenario ran" "a RESULT line" "$OUTPUT"
    assert_eq "another owner got the name first" "1" "$(jr .other_request)"
    assert_eq "the helper does not take it from them" "false" "$(jr .first_owned)"
    assert_eq "... the name stays theirs" "true" "$(jr .owner_is_other)"
    assert_eq "the helper takes it once they let go" "true" "$(jr .owned_after_release)"
    assert_eq "an owner asking to replace it gets it (reply 1, primary owner)" "1" "$(jr .replace_request)"
    assert_eq "the helper yields and drops the inhibits it can no longer hear about" '{"inhibitors":[],"owned":false}' "$(jr .yielded)"
    assert_eq "it exits cleanly afterwards" "0" "$(jr .exit)"

    capture env DBUS_SESSION_BUS_ADDRESS="unix:path=$SANDBOX/no-session-bus" timeout 10 /usr/bin/python3 "$HELPER" </dev/null
    assert_status "no session bus: exit 78, which the service does not restart" 78 "$STATUS"
fi

# --- the omarchy style: Omarchy's native screensaver binary -----------------------
ss_manifest="$PLUGINS/haseen.screensaver/manifest.json"
assert_eq "the default style stays ttfx (the omarchy style is the owner's choice)" "ttfx" "$(jq -r .settings.style.default "$ss_manifest")"
assert_contains "the manifest describes the omarchy style" "$(jq -r .settings.style.description "$ss_manifest")" "omarchy"

sandbox o46-style
CFG="$XDG_CONFIG_HOME/haseen/shell.json"
capture env HASEEN_SYSROOT="$SS_FIXTURE/absent" haseen screensaver style omarchy --dry-run
assert_status "style omarchy --dry-run" 0 "$STATUS"
assert_dry_pure "style omarchy --dry-run" "$OUTPUT"
assert_eq "style --dry-run writes nothing" "no" "$([[ -e $CFG ]] && echo yes || echo no)"
capture env HASEEN_SYSROOT="$SS_FIXTURE/absent" haseen screensaver style omarchy
assert_status "style omarchy saves without the package" 0 "$STATUS"
assert_eq "the style is saved" "omarchy" "$(jq -r '.plugins["haseen.screensaver"].settings.style' "$CFG")"
assert_contains "... and says what shows until it is installed" "$OUTPUT" "omarchy-screensaver is not installed"
capture haseen screensaver style
assert_eq "style prints omarchy" "omarchy" "$OUTPUT"
capture env HASEEN_SYSROOT="$SS_FIXTURE/present" haseen screensaver style omarchy
assert_not_contains "no warning once the package is installed" "$OUTPUT" "not installed"
capture haseen screensaver style ttfx
assert_eq "back to ttfx" "ttfx" "$(jq -r '.plugins["haseen.screensaver"].settings.style' "$CFG")"

capture haseen screensaver --style omarchy --dry-run
assert_status "haseen screensaver --style omarchy --dry-run" 0 "$STATUS"
assert_contains "it asks the shell for the omarchy style" "$OUTPUT" "DRYRUN: haseen shell ipc screensaver start omarchy"

mkdir -p "$XDG_CONFIG_HOME/haseen/branding"
printf 'HELLO\n' >"$XDG_CONFIG_HOME/haseen/branding/screensaver.txt"
capture env HASEEN_SYSROOT="$SS_FIXTURE/present" haseen screensaver --omarchy-run --dry-run
assert_status "--omarchy-run --dry-run" 0 "$STATUS"
assert_contains "it runs the binary forced (haseen checked the off switch and the lock) on haseen's branding text" "$OUTPUT" \
    "DRYRUN: $SS_FIXTURE/present/usr/lib/omarchy-screensaver/omarchy-screensaver force --input $XDG_CONFIG_HOME/haseen/branding/screensaver.txt"
capture env HASEEN_SYSROOT="$SS_FIXTURE/absent" haseen screensaver --omarchy-run --dry-run
assert_status "--omarchy-run without the package fails, so the service falls back" 1 "$STATUS"
assert_contains "... and says how to get it" "$OUTPUT" "haseen install package omarchy-screensaver"

ss_qml="$(cat "$PLUGINS/haseen.screensaver/Service.qml")"
assert_contains "the service starts the binary through --omarchy-run" "$ss_qml" '"--omarchy-run"'
assert_contains "the service accepts the omarchy style from the setting" "$ss_qml" '"omarchy"'
