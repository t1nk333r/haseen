# shellcheck shell=bash
# haseen:covers share/haseen/shell/plugins/haseen.captures/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# haseen.captures (plan 293): the recent captures panel. Its shape and
# default, its logic (Captures.js) in Qt's engine, and the panel in the real
# Quickshell engine over fixture captures, listed by the real
# `haseen capture recent`: the buttons a picture and a video get, a key
# pressing one, and Delete asking before the trash.

PLUGIN="$HASEEN_PATH/shell/plugins/haseen.captures"
QML=/usr/lib/qt6/bin/qml
QS_BIN=${QS_BIN:-/usr/bin/qs}

sandbox captures
capture haseen plugin validate haseen.captures
assert_status "haseen.captures validates" 0 "$STATUS"
assert_eq "a panel" "panel" "$(jq -r '.kinds | join(" ")' "$PLUGIN/manifest.json")"
assert_eq "on by default (owner, 2026-12-14): not switched off in the shipped shell.json" "null" \
    "$(jq -r '.plugins["haseen.captures"].enabled' "$HASEEN_PATH/default/shell.json")"
assert_eq "it opens as the menu's overlay card" "overlay" "$(jq -r '.settings.placement.default' "$PLUGIN/manifest.json")"
assert_contains "and draws the menu's card" "$(cat "$PLUGIN/Panel.qml")" "MenuCard {"
assert_eq "the test hook is off" "false" "$(jq -r '.settings.debugIpc.default' "$PLUGIN/manifest.json")"
assert_eq "nothing repeats: the list is read when the panel opens" "" "$(grep -n 'repeat: true' "$PLUGIN/Panel.qml" || true)"
assert_contains "SUPER + ALT + PRINT opens it" "$(cat "$HASEEN_PATH/default/hypr/binds.lua")" \
    'b("SUPER + ALT + PRINT", "Recent captures", "haseen shell ipc panel toggle haseen.captures")'
assert_contains "and Capture › Recent Captures" "$(grep '"trigger.capture.recent"' "$HASEEN_PATH/default/menu.jsonc")" \
    '"action":"haseen shell ipc panel toggle haseen.captures"'

# --- Captures.js in Qt's engine -------------------------------------------------
H="$SANDBOX/js"
mkdir -p "$H"
cat >"$H/Units.qml" <<EOF
import QtQuick
import "file://$PLUGIN/Captures.js" as C

Window {
    property int failures: 0

    function eq(name, expected, actual) {
        const e = JSON.stringify(expected), a = JSON.stringify(actual);
        if (e === a)
            console.warn("UNIT-PASS " + name);
        else {
            failures++;
            console.warn("UNIT-FAIL " + name + " expected " + e + " got " + a);
        }
    }

    Component.onCompleted: {
        try {
            run();
        } catch (e) {
            failures++;
            console.warn("UNIT-FAIL exception " + e);
        }
        Qt.exit(failures > 0 ? 1 : 0);
    }

    function run() {
        const shot = { path: "/p/screenshot-a.png", kind: "image" };
        const rec = { path: "/v/screenrecording-b.mp4", kind: "video" };
        const gif = { path: "/v/screenrecording-b.gif", kind: "gif" };
        const ids = (item, omacut) => C.actionsFor(item, omacut).map(a => a.id);
        eq("a picture: open, copy, folder, trash", ["open", "copy", "folder", "trash"], ids(shot, true));
        eq("a video with Omacut: trim and GIF too", ["open", "copy", "folder", "trim", "gif", "trash"], ids(rec, true));
        eq("a video without Omacut: no trim", ["open", "copy", "folder", "gif", "trash"], ids(rec, false));
        eq("a GIF: no GIF of it", ["open", "copy", "folder", "trash"], ids(gif, true));
        eq("nothing under the cursor: no buttons", [], ids(null, true));
        const keys = { enter: 1, ret: 2, del: 3, c: 4 };
        eq("keys", ["open", "open", "trash", "copy", "copy", "folder", "trim", "gif", "", ""],
            [C.keyAction(1, "", false, keys), C.keyAction(2, "", false, keys), C.keyAction(3, "", false, keys), C.keyAction(4, "", true, keys),
             C.keyAction(9, "C", false, keys), C.keyAction(9, "f", false, keys), C.keyAction(9, "t", false, keys), C.keyAction(9, "g", false, keys),
             C.keyAction(9, "x", false, keys), C.keyAction(9, "f", true, keys)]);
        eq("commands", [["xdg-open", "/v/screenrecording-b.mp4"], ["/b/haseen-capture-recent", "copy", "/v/screenrecording-b.mp4"],
            ["/b/haseen-capture-recent", "folder", "/v/screenrecording-b.mp4"], ["/b/haseen-capture-recent", "trash", "/v/screenrecording-b.mp4"],
            ["omacut", "/v/screenrecording-b.mp4"], ["/b/haseen-capture-gif", "/v/screenrecording-b.mp4"]],
            ["open", "copy", "folder", "trash", "trim", "gif"].map(a => C.command(a, rec, "/b")));
        eq("no trim or GIF of a picture, nothing for nothing", [[], [], [], []],
            [C.command("trim", shot, "/b"), C.command("gif", shot, "/b"), C.command("open", null, "/b"), C.command("fly", rec, "/b")]);
        eq("parse", [2, true, false], (() => { const r = C.parse(JSON.stringify({ omacut: true, items: [shot, rec, { path: "relative" }] })); return [r.items.length, r.omacut, r.failed]; })());
        eq("parse refuses what is not the list", [true, true, 0], [C.parse("").failed, C.parse("{}").failed, C.parse("[").items.length]);
        const noon = new Date(2026, 11, 14, 12, 0, 0).getTime() / 1000;
        eq("day", ["today", "today", "yesterday", ""], [C.day(noon, noon), C.day(noon - 11 * 3600, noon), C.day(noon - 13 * 3600, noon), C.day(noon - 40 * 3600, noon)]);
        eq("size", ["1 KB", "840 KB", "4.2 MB", "1.5 GB", "0 KB"], [C.sizeText(1), C.sizeText(840000), C.sizeText(4200000), C.sizeText(1.5e9), C.sizeText(-3)]);
        eq("without", ["/p/screenshot-a.png"], C.without([shot, rec], rec.path).map(i => i.path));
    }
}
EOF
if [[ -x $QML ]]; then
    set +e
    units="$(QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 NO_AT_BRIDGE=1 timeout 60 "$QML" "$H/Units.qml" 2>&1)"
    rc=$?
    set -e
    assert_status "qml unit runner exits 0" 0 "$rc"
    while read -r line; do
        assert_eq "js: ${line#*UNIT-FAIL }" "" "fail"
    done < <(grep 'UNIT-FAIL' <<<"$units" || true)
    assert_eq "js unit count" "13" "$(grep -c 'UNIT-PASS' <<<"$units")"
else
    _fail "qml runner missing: $QML"
fi

# --- the panel in the real engine --------------------------------------------------
if [[ ! -x $QS_BIN ]] || ! command -v dbus-run-session >/dev/null; then
    skip "Quickshell or dbus-run-session not installed"
    return 0
fi
sandbox captures-engine
export XDG_RUNTIME_DIR="$SANDBOX/run"
mkdir -p "$XDG_RUNTIME_DIR" "$XDG_CONFIG_HOME/haseen" "$HOME/Shots"
chmod 700 "$XDG_RUNTIME_DIR"
CALLS="$SANDBOX/calls"
: >"$CALLS"
export CALLS
# Three captures, the video in the middle; the shell's environment has the
# folder only through the record a capture left.
# Real pictures: the grid decodes them. A 2x2 PNG, and a 16x16 JPEG for the
# video's still.
PNG_B64=iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAACXBIWXMAAAABAAAAAQBPJcTWAAAAEklEQVR4nGOsq6tjYGBgYQADABHwAYD8EnVLAAAAAElFTkSuQmCC
JPG_B64=/9j/4AAQSkZJRgABAgAAAQABAAD//gAQTGF2YzYzLjI0LjEwMAD/2wBDAAgEBAQEBAUFBQUFBQYGBgYGBgYGBgYGBgYHBwcICAgHBwcGBgcHCAgICAkJCQgICAgJCQoKCgwMCwsODg4RERT/xABKAAEAAAAAAAAAAAAAAAAAAAAAAQEAAAAAAAAAAAAAAAAAAAAAEAEAAAAAAAAAAAAAAAAAAAAAEQEAAAAAAAAAAAAAAAAAAAAA/8AAEQgAEAAQAwEiAAIRAAMRAP/aAAwDAQACEQMRAD8AAA//2Q==
base64 -d <<<"$PNG_B64" >"$HOME/Shots/screenshot-old.png"
touch -d '-30 min' "$HOME/Shots/screenshot-old.png"
printf 'x' >"$HOME/Shots/screenrecording-mid.mp4"
touch -d '-20 min' "$HOME/Shots/screenrecording-mid.mp4"
base64 -d <<<"$PNG_B64" >"$HOME/Shots/screenshot-new.png"
touch -d '-10 min' "$HOME/Shots/screenshot-new.png"
env HASEEN_SCREENSHOT_DIR="$HOME/Shots" HASEEN_SCREENRECORD_DIR="$HOME/Shots" sh -c \
    'haseen capture recent remember screenshot && haseen capture recent remember screenrecord'
export JPG_B64
stub ffmpeg 'for a; do out=$a; done; printf %s "$JPG_B64" | base64 -d >"$out"' 
stub omacut 'echo "omacut $*" >>"$CALLS"'
stub gio 'echo "gio $*" >>"$CALLS"; [ "$1" = trash ] && rm -f -- "$3"'
stub xdg-user-dir 'echo "$HOME/none"'
jq -n '{bar: {left: [], center: [], right: []}, services: [], plugins: {"haseen.captures": {settings: {debugIpc: true}}}}' >"$XDG_CONFIG_HOME/haseen/shell.json"
harness="$SANDBOX/shell"
mkdir -p "$harness"
for module in Haseen Compat Ui Commons; do
    ln -s "$HASEEN_PATH/shell/$module" "$harness/$module"
done
ln -s "$HASEEN_PATH/shell/plugins" "$harness/plugins"
cat >"$harness/shell.qml" <<EOF
import QtQuick
import Quickshell
import qs.Haseen

ShellRoot {
    id: probe

    property var panel: null
    property int step: 0
    property int ticks: 0
    property var seen: ({})

    function key(k: int, text: string): bool {
        const e = { key: k, modifiers: Qt.NoModifier, text: text || "", accepted: false };
        probe.panel.handleKey(e);
        return e.accepted;
    }

    function snap(): var {
        return ({
            count: probe.panel.items.length,
            current: probe.panel.current ? probe.panel.current.name : null,
            actions: probe.panel.actions.map(a => a.id),
            confirming: probe.panel.confirmingTrash !== "",
            last: probe.panel.lastCommand,
            omacut: probe.panel.omacut,
            thumb: probe.panel.items.length > 1 ? probe.panel.items[1].thumb !== "" : null
        });
    }

    FloatingWindow {
        id: win

        visible: true
        implicitWidth: 1000
        implicitHeight: 700
    }

    // haseen:ui-timeout
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            if (++probe.ticks > 250) {
                console.log("RESULT " + JSON.stringify(Object.assign({ error: "timeout at step " + probe.step }, probe.seen)));
                Qt.quit();
                return;
            }
            if (probe.step === 0 && Plugins.ready) {
                const c = Qt.createComponent("file://$PLUGIN/Panel.qml");
                probe.panel = c.createObject(win.contentItem, { pluginId: "haseen.captures", settings: Plugins.settingsFor("haseen.captures") });
                if (!probe.panel) {
                    console.log("RESULT " + JSON.stringify({ error: c.errorString() }));
                    Qt.quit();
                    return;
                }
                probe.step = 1;
            } else if (probe.step === 1 && !probe.panel.loading) {
                probe.seen.listed = probe.snap();
                probe.seen.right = probe.key(Qt.Key_Right, "");
                probe.seen.onVideo = probe.snap();
                probe.key(Qt.Key_G, "g");
                probe.seen.gif = probe.snap();
                probe.key(Qt.Key_Left, "");
                probe.key(Qt.Key_T, "t");
                probe.seen.trimOnPicture = probe.snap();
                probe.key(Qt.Key_Delete, "");
                probe.seen.asks = probe.snap();
                probe.key(Qt.Key_Escape, "");
                probe.seen.kept = probe.snap();
                probe.key(Qt.Key_Delete, "");
                probe.key(Qt.Key_Delete, "");
                probe.seen.trashed = probe.snap();
                probe.seen.unknown = probe.key(Qt.Key_X, "x");
                probe.step = 2;
            } else if (probe.step >= 2 && ++probe.step > 7) {
                // Half a second for the tiles' pictures to decode, so a
                // decoding warning has had its chance to show.
                console.log("RESULT " + JSON.stringify(probe.seen));
                Qt.quit();
            }
        }
    }
}
EOF
capture env QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
    timeout 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness"
result="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | tail -n1)"
[[ -n $result ]] || _fail "captures engine produced no result" "$OUTPUT"
r() { jq -r "$1" <<<"${result:-"{}"}"; }
assert_eq "engine: no error" "null" "$(r .error)"
assert_eq "engine: the recorded folder's three captures, newest first under the cursor" "3|screenshot-new.png|true" \
    "$(r '[.listed.count, .listed.current, .listed.omacut] | map(tostring) | join("|")')"
assert_eq "engine: a picture's buttons" '["open","copy","folder","trash"]' "$(r '.listed.actions | tojson')"
assert_eq "engine: the video has a still" "true" "$(r .listed.thumb)"
assert_eq "engine: Right moves to the video, which can be trimmed and made a GIF" 'true|screenrecording-mid.mp4|["open","copy","folder","trim","gif","trash"]' \
    "$(r '[.right, .onVideo.current, (.onVideo.actions | tojson)] | map(tostring) | join("|")')"
assert_eq "engine: G makes its GIF" "[\"$REPO/bin/haseen-capture-gif\",\"$HOME/Shots/screenrecording-mid.mp4\"]" "$(r '.gif.last | tojson')"
assert_eq "engine: T on a picture does nothing" "[\"$REPO/bin/haseen-capture-gif\",\"$HOME/Shots/screenrecording-mid.mp4\"]" "$(r '.trimOnPicture.last | tojson')"
assert_eq "engine: Delete asks first, and Escape keeps it" "true|false|3" "$(r '[.asks.confirming, .kept.confirming, .kept.count] | map(tostring) | join("|")')"
assert_eq "engine: Delete twice moves it to the trash and off the grid" "[\"$REPO/bin/haseen-capture-recent\",\"trash\",\"$HOME/Shots/screenshot-new.png\"]|2|false" \
    "$(r '[(.trashed.last | tojson), .trashed.count, .trashed.confirming] | map(tostring) | join("|")')"
assert_eq "engine: another key is left alone" "false" "$(r .unknown)"
trashed() { grep -q "gio trash -- $HOME/Shots/screenshot-new.png" "$CALLS"; }
for _ in 1 2 3 4 5 6 7 8 9 10; do trashed && break; sleep 0.2; done
assert_contains "engine: and the command did it" "$(<"$CALLS")" "gio trash -- $HOME/Shots/screenshot-new.png"
assert_eq "engine: no QML warnings from the panel" "" "$(grep 'haseen.captures/' <<<"$OUTPUT" || true)"
