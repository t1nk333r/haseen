# shellcheck shell=bash
# haseen:covers bin/haseen-plugin-validate bin/haseen-theme-generate share/haseen/VERSION
# haseen:covers share/haseen/default/shell.json
# haseen:covers share/haseen/layers/theme/{theme-lib.sh,matugen.toml,omarchy-assets.txt}
# haseen:covers share/haseen/shell/Compat/** share/haseen/shell/Haseen/**
# haseen:covers share/haseen/shell/{Common,Commons,Modules,Services,Ui,Widgets}
# haseen:covers share/haseen/shell/lib/plugin.sh share/haseen/shell/plugin.schema.json
# haseen:covers share/haseen/shell/plugins/haseen.{imagepicker,themegen}/**
# haseen:covers tests/fixtures/{matugen,wallhaven}/** tools/smoke-session.conf
# haseen:covers share/haseen/shell/plugins/*/manifest.json
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Plan 086: haseen.themegen's Quick Look and plan 083's keyboard flow,
# Wallhaven paging and panel placement. The panel runs in the real engine
# (qs, offscreen) in a window of its own, with the CLI a stub that logs argv
# and answers `wallhaven search` from generated pages, `wallhaven get` with a
# local file and `theme generate --json` with a preview recorded from the real
# CLI (on the matugen stub of tests/test-themegen.sh). Keys are real key events,
# sent by QtTest through the harness; the panel's state is read through its
# debugIpc `state`. Nothing reaches the network or the session.

PLUGIN="$HASEEN_PATH/shell/plugins/haseen.themegen"
M="$PLUGIN/manifest.json"
QML_BIN=${QML_BIN:-/usr/lib/qt6/bin/qml}
QS_BIN=${QS_BIN:-/usr/bin/qs}

sandbox themegen-keys

# Quickshell's IPC socket lives under XDG_RUNTIME_DIR. Inside the sandbox a
# deep repo path (a worktree, CI) pushes it past the 108-byte sun_path limit
# and qs cannot start its IPC server, so the harness gets a short one of its
# own, as test-shell-tokens.sh does.
RUNTIME="$(mktemp -d "${TMPDIR:-/tmp}/hst.XXXXXX")"
chmod 700 "$RUNTIME"
export XDG_RUNTIME_DIR="$RUNTIME"
trap 'rm -rf "$RUNTIME"' EXIT

# --- the manifest ------------------------------------------------------------------------
# The plugin requires matugen; a stub that answers with the recorded scheme.
stub matugen "kind=\$1 mode=dark
while [ \$# -gt 0 ]; do [ \"\$1\" = -m ] && mode=\$2; shift; done
cat '$FIXTURES/matugen'/\$kind-\$mode.json"
capture haseen plugin validate haseen.themegen
assert_status "haseen.themegen validates with placement" 0 "$STATUS"
assert_eq "the panel opens in the middle of the screen" "center" "$(jq -r .settings.placement.default "$M")"
assert_eq "placement is a string, as haseen.menu declares it" "string" "$(jq -r .settings.placement.type "$M")"
assert_eq "four thumbnails to a row" "4" "$(jq -r .settings.columns.default "$M")"
assert_eq "no timers in the panel" "" "$(grep -n 'Timer' "$PLUGIN"/*.qml || true)"
assert_eq "no hex literals in the panel" "" "$(grep -nE '#[0-9A-Fa-f]{3,8}\b' "$PLUGIN"/*.qml || true)"

# --- the grid model under the Qt JS engine ----------------------------------------------
if [[ -x $QML_BIN ]]; then
    units="$SANDBOX/units"
    mkdir -p "$units"
    cat >"$units/Units.qml" <<EOF
import QtQuick
import "file://$PLUGIN/Wallhaven.js" as W
Item {
    function out(k, v) { console.warn("RESULT " + k + " " + JSON.stringify(v)); }
    Component.onCompleted: {
        const s = (i, n, dx, dy) => W.gridStep(i, n, 4, dx, dy);
        out("down", [s(0, 24, 0, 1), s(5, 24, 0, 1), s(20, 24, 0, 1), s(23, 24, 0, 1)]);
        out("up", [s(4, 24, 0, -1), s(2, 24, 0, -1), s(0, 24, 0, -1)]);
        out("side", [s(0, 24, -1, 0), s(3, 24, 1, 0), s(23, 24, 1, 0)]);
        out("shortRow", [s(1, 6, 0, 1), s(2, 6, 0, 1), s(3, 6, 0, 1), s(5, 6, 0, 1), s(4, 6, 0, -1)]);
        out("empty", [s(0, 0, 1, 0), s(-1, 6, 1, 0), W.gridStep(2, 6, 0, 0, 1)]);
        const seen = {};
        const a = W.fresh(seen, [{ id: "a" }, { id: "b" }, { id: "a" }]);
        const b = W.fresh(seen, [{ id: "b" }, { id: "c" }]);
        out("fresh", [a.map(i => i.id).join(""), b.map(i => i.id).join(""), Object.keys(seen).sort().join("")]);
        Qt.quit();
    }
}
EOF
    qml_out="$(cd "$units" && QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 timeout 30 "$QML_BIN" Units.qml 2>&1 | sed -n 's/^.*RESULT //p')"
    r() { sed -n "s/^$1 //p" <<<"$qml_out"; }
    assert_eq "grid: down moves by a row of 4, the last row stays" '[4,9,20,23]' "$(r down)"
    assert_eq "grid: up moves by a row, the first row stays" '[0,2,0]' "$(r up)"
    assert_eq "grid: left and right by one, clamped at both ends" '[0,4,23]' "$(r side)"
    assert_eq "grid: down into a shorter last row lands on the last cell" '[5,5,5,5,0]' "$(r shortRow)"
    assert_eq "grid: no cells, no cell yet, no columns" '[-1,0,3]' "$(r empty)"
    assert_eq "pages: only unseen ids are appended" '["ab","c","abc"]' "$(r fresh)"
else
    echo "  skip: $QML_BIN not installed, Wallhaven.js not exercised" >&2
fi

# --- the panel in the real engine ----------------------------------------------------------
if [[ ! -x $QS_BIN ]] || ! command -v dbus-run-session >/dev/null || [[ ! -d /usr/lib/qt6/qml/QtTest ]]; then
    echo "  skip: qs, dbus-run-session or QtTest missing; the engine scenarios were not run" >&2
    return 0
fi

LOG="$SANDBOX/cli.log"
FIX="$SANDBOX/fix"
PICS="$SANDBOX/pics"
DL="$SANDBOX/dl"
mkdir -p "$FIX" "$PICS" "$DL"
thumb="$FIXTURES/wallhaven/thumb.jpg"
for n in a b c d e f; do cp "$FIXTURES/wallhaven/full-3q797y.jpg" "$PICS/$n.jpg"; done
# An AVIF, which `haseen theme generate` refuses: the panel must not list it
# (plan 233), so the panel's first state below still counts six pictures.
cp "$FIXTURES/wallhaven/full-3q797y.jpg" "$PICS/0.avif"

# The preview the panel parses: the real CLI's --json on the matugen stub.
haseen theme generate "$PICS/a.jpg" --json >"$FIX/preview.json"
assert_eq "the recorded preview is a whole one" "new" "$(jq -r .target "$FIX/preview.json")"

# Search pages: 24 results a page, 3 pages; the query "few" has 6, one page.
page_json() { # PAGE COUNT LAST
    jq -n --arg thumb "$thumb" --argjson page "$1" --argjson n "$2" --argjson last "$3" \
        '{page: $page, last_page: $last, total: ($n * $last), seed: "",
          results: [range($n) | {id: ("p\($page)i\(.)"), thumb: $thumb, resolution: "1920x1080", url: "",
                                  thumb_large_url: ("https://th.wallhaven.cc/lg/p\($page)/p\($page)i\(.).jpg")}]}'
}
for p in 1 2 3; do page_json "$p" 24 3 >"$FIX/page-$p.json"; done
page_json 1 6 1 >"$FIX/few.json"

# The CLI: argv to the log; SLOW_GET / SLOW_PAGE / SLOW_PREVIEW / SLOW_THUMB
# (files) hold a reply back. `thumb` caches Quick Look's large thumbnail
# (plan 242) as lg-<id>.jpg.
FAKE="$SANDBOX/fake"
mkdir -p "$FAKE/share/haseen" "$FAKE/bin"
for entry in "$HASEEN_PATH"/*; do ln -s "$entry" "$FAKE/share/haseen/${entry##*/}"; done
cat >"$FAKE/bin/haseen" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>'$LOG'
case "\$1 \$2" in
"wallhaven search")
    page=1 query=""
    while [ \$# -gt 0 ]; do
        case "\$1" in --page) page=\$2 ;; --query) query=\$2 ;; esac
        shift
    done
    [ "\$page" -gt 1 ] && [ -e '$SANDBOX/SLOW_PAGE' ] && sleep 2
    if [ "\$query" = few ]; then cat '$FIX/few.json'; else cat '$FIX/page-'"\$page"'.json'; fi ;;
"wallhaven get")
    [ -e '$SANDBOX/SLOW_GET' ] && sleep 3
    [ -e '$SANDBOX/FAIL_GET' ] && { echo "Error: network is unreachable" >&2; exit 1; }
    cp '$thumb' '$DL'/"\$3".jpg
    echo "progress 100" >&2
    echo '$DL'/"\$3".jpg ;;
"wallhaven thumb")
    [ -e '$SANDBOX/SLOW_THUMB' ] && sleep 2
    cp '$FIXTURES/wallhaven/full-3q797y.jpg' '$DL'/lg-"\$3".jpg
    echo '$DL'/lg-"\$3".jpg ;;
"theme generate")
    case "\$*" in *--json*) [ -e '$SANDBOX/SLOW_PREVIEW' ] && sleep 2; cat '$FIX/preview.json' ;; esac ;;
esac
EOF
chmod +x "$FAKE/bin/haseen"

harness="$SANDBOX/shell"
mkdir -p "$harness"
for module in Haseen Compat Ui Commons plugins; do
    ln -s "$HASEEN_PATH/shell/$module" "$harness/$module"
done
cat >"$harness/shell.qml" <<'QML'
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import "plugins/haseen.themegen" as Themegen

// The panel alone in a window; keys come from TestEvent, a QtTest object
// that sends real key events into this window, never into a session.
ShellRoot {
    Window {
        id: win

        width: 1300
        height: 1000
        visible: true
        property int closeRequests: 0
        Component.onCompleted: requestActivate()

        Themegen.Panel {
            id: panel

            pluginId: "haseen.themegen"
            settings: JSON.parse(Quickshell.env("THEMEGEN_SETTINGS"))
        }
        Shortcut {
            sequence: "Escape"
            context: Qt.WindowShortcut
            onActivated: win.closeRequests++
        }

        Item {
            TestEvent {
                id: events
            }
        }
    }

    IpcHandler {
        target: "keys"

        // A key by its Qt name ("Down", "Return", "Backspace", "Tab").
        function press(name: string): bool {
            return events.keyClick(Qt["Key_" + name], 0, -1);
        }

        // Characters as typed, one key each.
        function type(text: string): bool {
            let ok = true;
            for (const ch of text)
                ok = events.keyClickChar(ch, 0, -1) && ok;
            return ok;
        }
        function closeRequests(): int {
            return win.closeRequests;
        }

        // A real mouse click on the Nth picture card on show, in reading order.
        function clickCard(n: int): bool {
            const cards = [];
            const walk = item => {
                if (!item.visible)
                    return;
                if (item.hasOwnProperty("path") && item.hasOwnProperty("selected") && item.hasOwnProperty("pixelRatio"))
                    cards.push(item);
                for (let i = 0; i < item.children.length; i++)
                    walk(item.children[i]);
            };
            walk(panel);
            const at = cards.map(c => ({ c: c, p: c.mapToItem(win.contentItem, c.width / 2, c.height / 2) }));
            at.sort((a, b) => a.p.y - b.p.y || a.p.x - b.p.x);
            if (n >= at.length)
                return false;
            events.mouseClick(win.contentItem, at[n].p.x, at[n].p.y, Qt.LeftButton, Qt.NoModifier, -1);
            return true;
        }
    }
}
QML

settings="$(jq -nc --arg pics "$PICS" '{debugIpc: true, directories: [$pics], depth: 1}')"
# Its own process group (setsid), so the end of the test stops all of it.
setsid env -u WAYLAND_DISPLAY QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software \
    QT_NO_XDG_DESKTOP_PORTAL=1 HASEEN_PATH="$FAKE/share/haseen" THEMEGEN_SETTINGS="$settings" \
    timeout 120 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness" \
    >"$SANDBOX/qs.log" 2>&1 &
qs_pid=$!

ipc() { "$QS_BIN" -p "$harness" ipc call "$@" 2>/dev/null; }
key() { for k in "$@"; do ipc keys press "$k" >/dev/null; done; }
typed() { ipc keys type "$1" >/dev/null; }
close_requests() { ipc keys closeRequests; }
state() { ipc haseen.themegen state; }
# until_state LABEL JQ — the panel's state once JQ holds (10 s at most).
until_state() {
    local i
    for ((i = 0; i < 100; i++)); do
        STATE="$(state || true)"
        if [[ -n $STATE ]] && jq -e "$2" <<<"$STATE" >/dev/null 2>&1; then
            _pass
            return 0
        fi
        sleep 0.1
    done
    _fail "$1" "state: $(jq -c 'del(.preview)' <<<"$STATE" 2>/dev/null || echo "$STATE")"$'\n'"$(tail -n 20 "$SANDBOX/qs.log")"
}
s() { jq -c "$1" <<<"$(state)"; }
applies() { grep -v -e '--json' -e '^wallhaven' "$LOG" || true; }

until_state "the panel starts on the local images, in the search field" \
    '.count == 6 and .stage == "search" and .preview.ok'
assert_eq "Quick Look has no image source while closed" '""' "$(s .quickLookSource)"

# h j k l, n and Space in the search field are text, not moves.
typed "h jkln"
assert_eq "search: h j k l, n and Space land in the field" '["h jkln","search",0]' "$(s '[.query, .stage, .strip]')"
key Backspace Backspace Backspace Backspace Backspace Backspace
assert_eq "search: Backspace edits the field" '["","search",6]' "$(s '[.query, .stage, .shown]')"

# The pictures: Down enters them; h/l step by one, j/k by a row (two rows of
# four here, six images), as in the Wallhaven grid.
key Down
assert_eq "images: Down from the field" '"images"' "$(s .stage)"
# Plan 242: n names the theme only in the palette stage.
typed "n"
assert_eq "images: n does nothing here" '["images",false,0]' "$(s '[.stage, .nameFocus, .strip]')"
assert_contains "images: the key hint offers Quick Look" "$(s .hint)" "Space quick look"
typed "ll"
key Right
typed "h"
assert_eq "images: l l Right h" '2' "$(s .strip)"
typed "j"
assert_eq "images: j from the first row to the short second row's last" '5' "$(s .strip)"
key Up
assert_eq "images: Up a row" '1' "$(s .strip)"
key Up
assert_eq "images: Up on the first row stays" '1' "$(s .strip)"

# Quick Look previews the selected local file, moves in either key style and
# closes without taking down the panel. Enter still follows the normal pick.
key Space
until_state "local Quick Look opens on the highlighted picture" '.quickLook and .stage == "images" and .quickLookSource != ""'
assert_eq "local Quick Look uses the wallpaper file" "\"$PICS/b.jpg\"" "$(s .quickLookPath)"
assert_contains "local Quick Look loads the selected image source" "$(s .quickLookSource)" "$PICS/b.jpg"
key Right
assert_eq "local Quick Look: Right moves to the next picture" '2' "$(s .strip)"
typed "h"
assert_eq "local Quick Look: h moves to the previous picture" '1' "$(s .strip)"
typed "j"
assert_eq "local Quick Look: j moves to the next picture" '2' "$(s .strip)"
typed "k"
assert_eq "local Quick Look: k moves to the previous picture" '1' "$(s .strip)"
typed "l"
assert_eq "local Quick Look: l moves to the next picture" '2' "$(s .strip)"
key Space
assert_eq "local Quick Look: Space closes only the preview" '[false,"images",2]' "$(s '[.quickLook,.stage,.strip]')"
assert_eq "Quick Look clears the image source while closed" '""' "$(s .quickLookSource)"
key Space Escape
assert_eq "local Quick Look: Escape closes only the preview" '[false,"images",2]' "$(s '[.quickLook,.stage,.strip]')"
assert_eq "first Escape does not request panel close" "0" "$(close_requests)"
key Escape
assert_eq "second Escape requests panel close" "1" "$(close_requests)"
key Space Left Enter
until_state "local Quick Look: Enter picks and closes the preview" \
    ".stage == \"palette\" and .image == \"$PICS/b.jpg\" and .ready and (.quickLook | not)"
key Backspace

typed "/"
assert_eq "images: / goes back to the field" '"search"' "$(s .stage)"
key Return
assert_eq "search: Enter (the filter applied) goes to the pictures" '"images"' "$(s .stage)"
key Backspace
assert_eq "images: Backspace goes back to the field" '"search"' "$(s .stage)"
key Down Return
until_state "images: Enter picks the picture and moves to the palette" \
    ".stage == \"palette\" and .image == \"$PICS/b.jpg\" and .ready"

# The palette: h/l and j/k change the scheme, Tab the mode.
typed "l"
assert_eq "palette: l is the next scheme" '"content"' "$(s .scheme)"
typed "h"
key Down Down
typed "k"
assert_eq "palette: h, Down Down, k" '"content"' "$(s .scheme)"
key Tab
assert_eq "palette: Tab flips dark/light" '"light"' "$(s .mode)"
key Backspace
assert_eq "palette: Backspace goes back to the pictures" '"images"' "$(s .stage)"
key Return
until_state "images: Enter again" '.stage == "palette" and .ready'
: >"$LOG"
key Return
for ((i = 0; i < 50; i++)); do [[ -n $(applies) ]] && break; sleep 0.1; done
assert_eq "palette: Enter applies, the scheme and mode chosen by key" \
    "theme generate $PICS/b.jpg --scheme content --mode light --name b" "$(applies)"

# --- plan 233: the 2026-12-08 audit's themegen fixes -------------------------------
# A filter with no match: the old palette goes with the picture, the grid says
# so, and nothing is ready.
ipc haseen.themegen setQuery zzz >/dev/null
assert_eq "no match: no picture, no palette, nothing ready" '[0,"",false,false]' "$(s '[.shown, .image, .preview.ok, .ready]')"
assert_eq "no match: the grid says so" '"No matches for \"zzz\""' "$(s .empty)"
ipc haseen.themegen setQuery "" >/dev/null
until_state "no match: clearing the filter previews a picture again" '.shown == 6 and .preview.ok and .empty == ""'

# Switching to Wallhaven and back clears the local filter with the field.
# The filter matches labels and paths, so a query no checkout path holds.
ipc haseen.themegen setQuery e.jpg >/dev/null
until_state "a local filter" '.shown == 1'
ipc haseen.themegen setSource wallhaven >/dev/null
ipc haseen.themegen setSource local >/dev/null
assert_eq "back on My wallpapers, the filter went with the field" '["","",6]' "$(s '[.query, .filter, .shown]')"
until_state "and its first picture is previewed" ".image == \"$PICS/a.jpg\" and .ready"

# A click on a card is the pictures stage: the next key moves the selection.
typed "/"
assert_eq "click: from the search field" '"search"' "$(s .stage)"
ipc keys clickCard 1 >/dev/null
assert_eq "click: the card is picked and the pictures take the keys" '["images",1]' "$(s '[.stage, .strip]')"
typed "l"
assert_eq "click: l then moves the selection, not the filter" '["images","",2]' "$(s '[.stage, .query, .strip]')"
key Return
until_state "click: Enter picks it" ".stage == \"palette\" and .image == \"$PICS/c.jpg\" and .ready"

# A name typed in the field is previewed as it is typed: Save and Apply wait
# for the note about that name, Enter says why it waits, and once saved the
# keys go back to the palette.
touch "$SANDBOX/SLOW_PREVIEW"
ipc haseen.themegen focusName >/dev/null
typed "x"
assert_eq "name: typed, nothing is ready until its preview lands" '["cx",false,true]' "$(s '[.name, .ready, .nameFocus]')"
key Return
assert_contains "name: Enter says the preview is still to land" "$(s .notice)" "previewing cx"
assert_eq "name: and keeps the field" 'true' "$(s .nameFocus)"
until_state "name: then ready, for the name typed" '.ready and .previewName == "cx"'
rm "$SANDBOX/SLOW_PREVIEW"
: >"$LOG"
key Return
until_state "name: Enter saves and the palette takes the keys" '.stage == "palette" and (.nameFocus | not)'
for ((i = 0; i < 50; i++)); do [[ -n $(applies) ]] && break; sleep 0.1; done
assert_eq "name: saved under the name typed" \
    "theme generate $PICS/c.jpg --scheme content --mode light --name cx --no-apply" "$(applies)"
ipc haseen.themegen setName "" >/dev/null
until_state "name: back to the picture's name" '.name == "c" and .ready'
# A preview queued while the name was valid is dropped when the name turns
# invalid before it runs: `x` starts a run, `y` queues one, `!` makes the name
# one the CLI refuses. The panel never passes an invalid --name, so before the
# fix the queued run previewed the picture's own name instead.
touch "$SANDBOX/SLOW_PREVIEW"
: >"$LOG"
ipc haseen.themegen focusName >/dev/null
typed "xy!"
until_state "name: the run for the valid name ends" '.name == "cxy!" and (.busy | not)'
assert_eq "name: only the valid name was previewed" "theme generate $PICS/c.jpg --scheme content --mode light --name cx --json" "$(grep -e '--json' "$LOG" || true)"
assert_eq "name: and no error for it" '[false,""]' "$(s '[.ready, .notice]')"
rm "$SANDBOX/SLOW_PREVIEW"
# An emptied field still previews when the scheme changes, without --name.
key Backspace Backspace Backspace Backspace
until_state "name: the field emptied" '.name == ""'
: >"$LOG"
ipc haseen.themegen setScheme tonal-spot >/dev/null
for ((i = 0; i < 50; i++)); do grep -q -e '--json' "$LOG" && break; sleep 0.1; done
assert_eq "name: an empty field previews under the picture's name" \
    "theme generate $PICS/c.jpg --scheme tonal-spot --mode light --json" "$(grep -e '--json' "$LOG" || true)"
ipc haseen.themegen setScheme content >/dev/null
ipc haseen.themegen setName "" >/dev/null
until_state "name: back to the picture's name again" '.name == "c" and .ready'
key Return
until_state "name: saved, the palette takes the keys again" '.stage == "palette" and (.nameFocus | not)'

# Plan 242: n in the palette puts the keys in the name field with the
# suggested name selected, and the n itself is not typed. A name typed then
# replaces it (an n in it stays text), and Enter saves it and gives the keys
# back to the palette.
assert_contains "palette: the key hint names n" "$(s .hint)" "n names"
typed "n"
assert_eq "palette: n focuses the name field, its name selected, n not typed" '[true,"c","c","palette"]' \
    "$(s '[.nameFocus, .nameSelected, .name, .stage]')"
typed "dawn"
until_state "name: after n, a typed name replaces the suggested one" '.name == "dawn" and .nameFocus and .ready and .previewName == "dawn"'
: >"$LOG"
key Return
until_state "name: Enter saves the name typed after n, the palette takes the keys" '.stage == "palette" and (.nameFocus | not)'
for ((i = 0; i < 50; i++)); do [[ -n $(applies) ]] && break; sleep 0.1; done
assert_eq "name: saved under the name typed after n" \
    "theme generate $PICS/c.jpg --scheme content --mode light --name dawn --no-apply" "$(applies)"
ipc haseen.themegen setName "" >/dev/null
until_state "name: back to the picture's name after n" '.name == "c" and .ready and (.nameFocus | not)'
typed "l"
assert_eq "palette: the keys are the palette's again" '"expressive"' "$(s .scheme)"
typed "h"

# Wallhaven: the grid, paging and the download before Apply.
ipc haseen.themegen setSource wallhaven >/dev/null
until_state "wallhaven: the first page" '.source == "wallhaven" and .wallhaven.count == 24 and .wallhaven.current == 0'
typed "/"
typed "hjkl"
assert_eq "wallhaven: h j k l in the search field are text" '["hjkl","search",0]' "$(s '[.query, .stage, .wallhaven.current]')"
key Backspace Backspace Backspace Backspace
typed "sky"
key Return
until_state "wallhaven: Enter searches and moves to the pictures" \
    '.stage == "images" and .wallhaven.page == 1 and .wallhaven.count == 24'
assert_contains "wallhaven: the query reached the CLI" "$(cat "$LOG")" "wallhaven search --query sky --sort toplist --page 1 --json"
typed "j"
assert_eq "grid: j moves down a row" '4' "$(s .wallhaven.current)"
typed "l"
assert_eq "grid: l moves right by one" '5' "$(s .wallhaven.current)"
key Up Up
assert_eq "grid: Up moves a row up, the first row stays" '1' "$(s .wallhaven.current)"
typed "hh"
assert_eq "grid: h stops at the first cell" '0' "$(s .wallhaven.current)"
assert_eq "grid: moving downloaded nothing" "" "$(grep 'wallhaven get' "$LOG" || true)"

# Down to the last row: the grid scrolls, reaches its end and loads page 2,
# which is held back so the position can be read before it lands.
touch "$SANDBOX/SLOW_PAGE"
typed "jjjjj"
until_state "grid: the last row of page 1, scrolled" '.wallhaven.current == 20 and .wallhaven.scrollY > 0'
before="$(s .wallhaven.scrollY)"
until_state "grid: page 2 appended" '.wallhaven.page == 2 and .wallhaven.count == 48'
rm "$SANDBOX/SLOW_PAGE"
assert_eq "grid: page 2 kept the scroll position and the cell" "[$before,20]" "$(s '[.wallhaven.scrollY, .wallhaven.current]')"
typed "j"
assert_eq "grid: and moving on goes into page 2" '24' "$(s .wallhaven.current)"

# A new search starts at the top.
typed "/"
key Backspace Backspace Backspace
typed "few"
key Return
until_state "grid: a new search starts at the top" \
    '.wallhaven.count == 6 and .wallhaven.page == 1 and .wallhaven.current == 0 and .wallhaven.scrollY == 0'

# Wallhaven Quick Look (plan 242) shows the CLI's cached thumbs.small at once,
# then the large thumbnail `haseen wallhaven thumb` caches, the small one
# beneath until it is drawn. Opening and browsing never download the full
# wallpaper, and the grid keeps the small thumbnails.
touch "$SANDBOX/SLOW_THUMB"
: >"$LOG"
key Space
until_state "wallhaven Quick Look shows the cached small thumbnail first" \
    ".quickLook and .quickLookPath == \"$thumb\" and .wallhaven.current == 0 and .quickLookSource != \"\""
assert_contains "Wallhaven Quick Look loads the small thumbnail meanwhile" "$(s .quickLookSource)" "$thumb"
assert_eq "and asks the CLI for the large thumbnail" "wallhaven thumb p1i0 https://th.wallhaven.cc/lg/p1/p1i0.jpg" \
    "$(grep 'wallhaven thumb' "$LOG")"
until_state "then shows the large thumbnail, the small one beneath it" \
    ".quickLookPath == \"$DL/lg-p1i0.jpg\" and (.quickLookSource | contains(\"$DL/lg-p1i0.jpg\")) and (.quickLookPlaceholder | contains(\"$thumb\"))"
rm "$SANDBOX/SLOW_THUMB"
key Right
until_state "Wallhaven Quick Look: Right moves on, to that picture's large thumbnail" \
    ".wallhaven.current == 1 and .quickLookPath == \"$DL/lg-p1i1.jpg\""
typed "h"
assert_eq "Wallhaven Quick Look: h moves back, to the large thumbnail cached already" \
    "[0,\"$DL/lg-p1i0.jpg\",1]" "[$(s .wallhaven.current),$(s .quickLookPath),$(grep -c 'wallhaven thumb p1i0' "$LOG")]"
assert_eq "Wallhaven Quick Look downloads no full image" "" "$(grep 'wallhaven get' "$LOG" || true)"
key Escape
assert_eq "Wallhaven Quick Look: Escape closes only the preview" '[false,"images",0]' "$(s '[.quickLook,.stage,.wallhaven.current]')"
assert_eq "Wallhaven Quick Look clears its image sources when closed" '["",""]' "$(s '[.quickLookSource, .quickLookPlaceholder]')"
typed "ll"
typed "hh"
assert_eq "closed, moving fetches no large thumbnail" "2" "$(grep -c 'wallhaven thumb' "$LOG")"
assert_eq "Wallhaven Quick Look Escape does not close the panel" "1" "$(close_requests)"

typed "lljj"
assert_eq "grid: down into a shorter last row lands on the last cell" '5' "$(s .wallhaven.current)"
typed "khll"
assert_eq "grid: k h l l" '2' "$(s .wallhaven.current)"

# Plan 233: a download that lands after the switch to My wallpapers leaves
# the local pick alone, and the local pick is ready while it runs.
touch "$SANDBOX/SLOW_GET"
key Return
until_state "wallhaven: a download starts" '.wallhaven.downloading == "p1i2"'
ipc haseen.themegen setSource local >/dev/null
# The strip kept the picture clicked above.
until_state "wallhaven: the local pick is ready during the download" ".source == \"local\" and .image == \"$PICS/c.jpg\" and .ready and .wallhaven.downloading != \"\""
until_state "wallhaven: the download lands" '.wallhaven.downloading == ""'
assert_eq "wallhaven: the local pick stays" "[\"local\",\"$PICS/c.jpg\",true]" "$(s '[.source, .image, .ready]')"
rm "$SANDBOX/SLOW_GET"
ipc haseen.themegen setSource wallhaven >/dev/null
key Backspace
assert_eq "wallhaven: back on the grid" '["images",2]' "$(s '[.stage, .wallhaven.current]')"

# Enter downloads; Enter on the palette waits for the picture's preview.
touch "$SANDBOX/SLOW_GET"
: >"$LOG"
key Return
until_state "wallhaven: Enter starts the download and moves to the palette" \
    '.stage == "palette" and .wallhaven.downloading == "p1i2" and (.ready | not)'
key Return
assert_eq "wallhaven: Enter during the download applies nothing" "" "$(applies)"
assert_contains "wallhaven: and says why" "$(s .notice)" "still downloading"
until_state "wallhaven: the download previewed" \
    ".wallhaven.downloading == \"\" and .image == \"$DL/p1i2.jpg\" and .ready"
rm "$SANDBOX/SLOW_GET"
key Return
for ((i = 0; i < 50; i++)); do [[ -n $(applies) ]] && break; sleep 0.1; done
assert_eq "wallhaven: then Enter applies the downloaded picture" \
    "theme generate $DL/p1i2.jpg --scheme content --mode light --name wallhaven-p1i2" "$(applies)"

# A pick whose download fails: the picture on show before (p1i2) is dropped
# at the pick, so neither Enter nor Apply uses it, and the panel goes back to
# the pictures with the error.
touch "$SANDBOX/SLOW_GET" "$SANDBOX/FAIL_GET"
: >"$LOG"
key Backspace
typed "l"
key Return
until_state "wallhaven: a new pick drops the picture on show" \
    '.stage == "palette" and .wallhaven.downloading == "p1i3" and .image == "" and (.ready | not) and (.preview.ok | not)'
key Return
until_state "wallhaven: a failed download goes back to the pictures, nothing ready" \
    '.stage == "images" and .wallhaven.downloading == "" and .image == "" and (.ready | not)'
assert_contains "wallhaven: and shows the download's error" "$(s .notice)" "network is unreachable"
rm "$SANDBOX/SLOW_GET"
ipc haseen.themegen apply >/dev/null
key Backspace Down Return
for ((i = 0; i < 30; i++)); do [[ $(grep -c 'wallhaven get' "$LOG") -ge 2 ]] && break; sleep 0.1; done
until_state "wallhaven: the second failed pick also ends on the pictures" '.stage == "images" and .wallhaven.downloading == "" and (.ready | not)'
assert_eq "wallhaven: nothing applied after a failed download (Enter, Apply)" "" "$(applies)"
rm "$SANDBOX/FAIL_GET"

# Plan 233: a click on a Wallhaven card downloads it and moves to the
# palette, so Enter then applies instead of searching again.
typed "/"
assert_eq "wallhaven click: from the search field" '"search"' "$(s .stage)"
ipc keys clickCard 0 >/dev/null
until_state "wallhaven click: downloaded, the palette takes the keys" \
    ".stage == \"palette\" and .image == \"$DL/p1i0.jpg\" and .ready"
assert_eq "no QML warnings from the panel" "" "$(grep -E 'haseen\.(themegen|imagepicker)/[A-Za-z]+\.qml:[0-9]' "$SANDBOX/qs.log" || true)"

kill -- -"$qs_pid" 2>/dev/null || true
wait "$qs_pid" 2>/dev/null || true
