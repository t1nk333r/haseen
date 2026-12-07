# shellcheck shell=bash
# haseen:covers share/haseen/shell/plugins/haseen.lock/LockView.qml
# haseen:covers share/haseen/shell/plugins/haseen.notifications/NotificationCard.qml
# haseen:covers share/haseen/shell/plugins/haseen.osd/OsdCard.qml
# haseen:covers share/haseen/shell/plugins/haseen.polkit/{PolkitPrompt,PolkitState}.qml
# haseen:covers share/haseen/shell/Haseen/Widgets/BorderRing.qml share/haseen/shell/Haseen/BorderGeometry.js
# haseen:covers share/haseen/shell/Haseen/Theme.qml
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Per-side border widths on the overlays (plan 224). Rectangle.border paints
# one width, so the lock field, the notification card, the OSD card and the
# polkit card ring a border whose widths differ per side through BorderRing,
# as they ring a gradient, and keep Rectangle.border for an even one. The
# lock's and polkit's border-alpha path keeps the widths. Built in the real
# engine, offscreen, on fixture themes.

QS_BIN=${QS_BIN:-/usr/bin/qs}
unset HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY

# sides_run NAME SHELLVALUES_JSON: build the four cards on a theme with those
# [section] keys; RESULT holds what each drew.
sides_run() {
    sandbox "border-sides-$1"
    local state="$HOME/.local/state/haseen/current/theme" harness="$SANDBOX/harness" module
    mkdir -p "$state" "$SANDBOX/run" "$harness"
    chmod 700 "$SANDBOX/run"
    jq -n --argjson values "$2" '{mode: "dark", background: "#101010", foreground: "#d0d0d0", accent: "#3366ff",
        urgent: "#cc3333", fontMono: "Fixture Mono", fontSize: 12, radius: 6, shellValues: $values}' >"$state/shell.json"
    for module in Haseen Compat Ui Commons plugins; do
        ln -sfn "$HASEEN_PATH/shell/$module" "$harness/$module"
    done
    cat >"$harness/shell.qml" <<'QML'
import QtQuick
import Quickshell
import qs.Haseen
ShellRoot {
    id: probe
    property var r: ({})
    component FakeNote: QtObject {
        property string appName: "app"
        property string appIcon: ""
        property string summary: "s"
        property string body: "b"
        property string image: ""
        property int urgency: 1
        property var actions: []
    }
    Component { id: fakeNote; FakeNote {} }
    QtObject {
        id: flow
        property bool isResponseRequired: true
        property bool responseVisible: false
        property string inputPrompt: "Password: "
        property string supplementaryMessage: ""
        property bool supplementaryIsError: false
        property string message: "m"
        property var identities: []
        property var selectedIdentity: null
        signal authenticationFailed()
        function submit(text) {}
        function cancelAuthenticationRequest() {}
    }
    function find(item, pred) {
        if (!item) return null;
        if (pred(item)) return item;
        const kids = item.data || item.children || [];
        for (let i = 0; i < kids.length; i++) { const hit = find(kids[i], pred); if (hit) return hit; }
        return null;
    }
    function make(path, props) {
        const c = Qt.createComponent(Quickshell.shellDir + "/plugins/" + path);
        if (c.status !== Component.Ready) { console.log("BUILD-ERROR " + path + " " + c.errorString()); return null; }
        return c.createObject(probe, props);
    }
    // What a bordered rectangle drew: its own border width and the ring's
    // widths, null without a live ring.
    function drawn(rect) {
        if (!rect) return null;
        const ring = find(rect, o => o !== rect && o._widths !== undefined && o.spec !== undefined);
        return { native: rect.border.width, ring: ring && ring.visible ? ring._widths : null };
    }
    property int ticks: 0
    // Theme reads its tokens file asynchronously: wait for the fixture's.
    Timer {
        interval: 25
        repeat: true
        running: true
        onTriggered: {
            if (Theme.tokens.background === undefined && ++probe.ticks < 200) return;
            stop();
            probe.r.tokens = Theme.tokens.background !== undefined;
            const lock = probe.make("haseen.lock/LockView.qml", { width: 800, height: 600 });
            probe.r.lock = probe.drawn(lock ? probe.find(lock, o => o.objectName === "lockField") : null);
            probe.r.lockInset = lock ? lock.fieldBorderInset : null;
            probe.r.lockFaded = lock ? lock._lockBorder("border-active", Theme.lock.borderActive).widths : null;
            const note = fakeNote.createObject(probe, {});
            const card = probe.make("haseen.notifications/NotificationCard.qml", { width: 400, notification: note });
            probe.r.notification = probe.drawn(card);
            probe.r.notificationInset = card ? card.borderInset : null;
            const osd = probe.make("haseen.osd/OsdCard.qml", { card: { glyph: "", text: "", label: "", value: 0.5, dim: false } });
            probe.r.osd = probe.drawn(osd ? probe.find(osd, o => o.borderInset !== undefined && o.ringBorder !== undefined) : null);
            const state = probe.make("haseen.polkit/PolkitState.qml", { flow: flow });
            const prompt = state ? probe.make("haseen.polkit/PolkitPrompt.qml", { service: state, width: 1280, height: 720 }) : null;
            probe.r.polkit = probe.drawn(prompt ? probe.find(prompt, o => o.objectName === "polkitCard") : null);
            probe.r.polkitInset = prompt ? prompt.borderInset : null;
            probe.r.polkitFaded = state ? state.borderSpec(true).widths : null;
            console.log("RESULT " + JSON.stringify(probe.r));
            Qt.quit();
        }
    }
}
QML
    capture env XDG_RUNTIME_DIR="$SANDBOX/run" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout 120 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness"
    RESULT="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | tail -n 1)"
    [[ -n $RESULT ]] || RESULT='{"error":"no result"}'
    assert_eq "$1: the fixture theme loads" true "$(jq -r '.tokens' <<<"$RESULT")"
    assert_eq "$1: every card builds" "" "$(grep -E 'BUILD-ERROR|TypeError|ReferenceError' <<<"$OUTPUT" || true)"
}
r() { jq -c "$1" <<<"$RESULT"; }

if [[ ! -x $QS_BIN ]]; then
    skip "Quickshell not installed"
else
    # Widths that differ per side, and a faded lock and polkit error border.
    sides_run per-side '{"lock.border-width": "2 6", "lock.border-active": "#33ccff", "lock.border-alpha": "0.5",
        "notifications.border-width": "1 4", "popups.border-width": "2 0",
        "polkit.border-width": "3", "polkit.border-width-left": "7", "polkit.border-error": "#ff3333", "polkit.border-alpha": "0.5"}'
    assert_eq "per-side: the lock field rings its widths" '{"native":0,"ring":{"top":2,"right":6,"bottom":2,"left":6}}' "$(r .lock)"
    assert_eq "per-side: the lock text clears the widest side" 6 "$(r .lockInset)"
    assert_eq "per-side: a faded lock border keeps its widths" '{"top":2,"right":6,"bottom":2,"left":6}' "$(r .lockFaded)"
    assert_eq "per-side: the notification card rings its widths" '{"native":0,"ring":{"top":1,"right":4,"bottom":1,"left":4}}' "$(r .notification)"
    assert_eq "per-side: its content clears the widest side" 4 "$(r .notificationInset)"
    assert_eq "per-side: the OSD card rings the popups widths" '{"native":0,"ring":{"top":2,"right":0,"bottom":2,"left":0}}' "$(r .osd)"
    assert_eq "per-side: the polkit card rings its widths" '{"native":0,"ring":{"top":3,"right":3,"bottom":3,"left":7}}' "$(r .polkit)"
    assert_eq "per-side: its content clears the widest side" 7 "$(r .polkitInset)"
    assert_eq "per-side: a faded polkit error border keeps its widths" '{"top":3,"right":3,"bottom":3,"left":7}' "$(r .polkitFaded)"

    # One width on every side: Rectangle.border, no ring.
    sides_run uniform '{"lock.border-width": "4", "notifications.border-width": "2", "popups.border-width": "3", "polkit.border-width": "5"}'
    assert_eq "uniform: the lock field draws its own border" '{"native":4,"ring":null}' "$(r .lock)"
    assert_eq "uniform: so does the notification card" '{"native":2,"ring":null}' "$(r .notification)"
    assert_eq "uniform: and the OSD card" '{"native":3,"ring":null}' "$(r .osd)"
    assert_eq "uniform: and the polkit card" '{"native":5,"ring":null}' "$(r .polkit)"

    # No width keys: the defaults Omarchy draws, unchanged.
    sides_run default '{}'
    assert_eq "default: the lock field's 3 px outline" '{"native":3,"ring":null}' "$(r .lock)"
    assert_eq "default: the polkit card's max(1, space(2))" "false" "$(r '.polkit.ring != null')"
fi
