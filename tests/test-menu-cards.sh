# shellcheck shell=bash
# haseen:covers share/haseen/shell/Haseen/Widgets/{MenuCard,MenuEmptyState,FilterInput}.qml
# haseen:covers share/haseen/shell/Haseen/MenuMetrics.qml share/haseen/default/menu.jsonc
# haseen:covers share/haseen/shell/plugins/haseen.{launcher,menu,clipboard,emoji}/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# The launcher, menu, clipboard and emoji cards drawn as Omarchy draws them
# (plan 223): the static rules (the menu's [menu] tokens and card, no compat
# import, no fade, the owner's no-dim rule, Appearance third), then each card
# in the real Quickshell engine on a fixture theme whose [menu] border is a
# gradient: the card draws that gradient as a ring, Escape clears a query
# before it closes, the launcher shows a description only under a query in a
# 58 px row, the emoji grid wraps Left and Right, the clipboard asks before
# Shift+Delete clears it and pastes on Enter through wtype (Shift+Enter only
# copies), and the menu's search leaves disabled rows out. Then the paste
# and emoji scripts on their own, on a PATH of stubs: a terminal gets
# Ctrl+Shift+V and any other window Shift+Insert; where wtype is missing or
# fails, the window is XWayland or the hyprctl read fails, hangs or is not
# JSON, no key is pressed, the text is copied and one notice says how to
# paste it; and a hostile entry is data, never code. Settings an
# older shell.json still sets (columns, rows, maxRows, previewHeight) load
# without a warning. Plan 232's fixes: Delete keeps the clipboard's cursor
# where it was, a still pointer never takes the selection in the launcher,
# clipboard or emoji grid, the launcher pages six rows, an unreadable emoji
# list says so, a submenu with nothing to pick shows no cursor and no empty
# state while its provider reads, and About draws on the [menu] colours.
# Plan 240: a click on a submenu header's "←" goes back; the root has none.

PLUGINS="$HASEEN_PATH/shell/plugins"
W="$HASEEN_PATH/shell/Haseen/Widgets"
QS_BIN=${QS_BIN:-/usr/bin/qs}

# --- static ---------------------------------------------------------------------
launcher="$(cat "$PLUGINS/haseen.launcher/Panel.qml")"
assert_eq "the launcher imports no compat module" "" "$(grep -nE '^import qs\.(Commons|Ui)\b' "$PLUGINS/haseen.launcher/Panel.qml" || true)"
assert_eq "the launcher's rows change in one frame, with no colour animation" "" "$(grep -n 'ColorAnimation\|Behavior on' "$PLUGINS/haseen.launcher/Panel.qml" || true)"
assert_contains "the launcher's query is a FilterInput" "$launcher" "FilterInput {"
assert_contains "the launcher's placeholder is Omarchy's" "$launcher" 'I18n.tr("Search apps") + "…"'
for id in haseen.launcher haseen.clipboard haseen.emoji; do
    assert_eq "$id opens as an overlay card, as the menu does" "overlay" "$(jq -r '.settings.placement.default' "$PLUGINS/$id/manifest.json")"
    assert_contains "$id draws the menu's card" "$(cat "$PLUGINS/$id/Panel.qml")" "MenuCard {"
done
# No dim behind the menu, launcher and pickers (owner, 2026-10-25, plan 123;
# kept on 2026-12-06).
# The menu's "scroll scrims" are fades at the list's ends, not a dim; they
# are named only in comments.
assert_eq "no scrim in the four cards" "" \
    "$(grep -nE 'scrim' "$PLUGINS"/haseen.{launcher,menu,clipboard,emoji}/*.qml "$W"/{MenuCard,MenuEmptyState}.qml | grep -vE '^[^:]+:[0-9]+:\s*//' || true)"
menu="$(cat "$PLUGINS/haseen.menu/Panel.qml")"
assert_contains "the menu binds the [menu] background" "$menu" "readonly property color background: Theme.menu.background"
assert_contains "the menu draws the menu's card" "$menu" "MenuCard {"
assert_contains "the menu rounds like the windows" "$menu" "readonly property int cornerRadius: Theme.radius"
assert_contains "the menu keeps gapsOut off the screen's edges" "$menu" "readonly property int gapsOut: Theme.gapsOut"
assert_contains "the menu scrolls three rows a notch" "$menu" "root.baseRowHeight * 3"
assert_contains "the menu's query takes an input method's text" "$menu" "FilterInput {"
row="$(cat "$PLUGINS/haseen.menu/MenuRow.qml")"
assert_contains "a disabled row fades to Omarchy's 0.4" "$(cat "$PLUGINS/haseen.menu/MenuStyle.js")" "var DISABLED = 0.4;"
assert_contains "and shows the arrow cursor" "$row" "cursorShape: row.disabled ? Qt.ArrowCursor : Qt.PointingHandCursor"
assert_contains "descriptions are the foreground at 0.52 on every row" "$row" "opacity: Style.DETAIL"
assert_contains "MenuCard draws a gradient border as a ring" "$(cat "$W/MenuCard.qml")" "sourceComponent: BorderRing {"
root_order="$(sed -n '/^  \/\/ Root Menu/,/^$/p' "$HASEEN_PATH/default/menu.jsonc" | sed -n 's/^  "\([a-z]*\)".*/\1/p' | paste -sd' ')"
about="$(cat "$PLUGINS/haseen.menu/About.qml")"
assert_eq "About draws on the [menu] colours, not the bar's" "" "$(grep -nE 'Theme\.(accent|foreground)\b' <<<"$about" || true)"
assert_contains "About reads about.txt only when entered" "$(sed -n '/id: textFile/,/}/p' <<<"$about")" "preload: false"
assert_contains "a right-click or the mouse Back button goes back" "$menu" "Qt.LeftButton | Qt.RightButton | Qt.BackButton"
assert_contains "a click on the header's back arrow goes back" "$menu" "onClicked: backArrow.activated()"
assert_contains "the arrow points the way back in either direction" "$menu" 'text: I18n.rightToLeft ? "→" : "←"'
assert_contains "the empty state waits while rows load" "$menu" "visible: displayModel.count === 0 && !root.loadingRows"
assert_eq "Omarchy's root order: Appearance third" "apps learn style trigger setup install remove update about system" "$root_order"
assert_eq "its label is Omarchy's, and Omarchy's route name finds it" "Appearance appearance" \
    "$(grep '^  "style": ' "$HASEEN_PATH/default/menu.jsonc" | sed -E 's/.*"label":"([^"]*)","aliases":\["([^"]*)"\].*/\1 \2/')"

# --- engine -----------------------------------------------------------------------
if [[ ! -x $QS_BIN ]]; then
    skip "Quickshell not installed"
    return 0
fi
sandbox menu-cards
state="$HOME/.local/state/haseen/current/theme"
mkdir -p "$state" "$XDG_CONFIG_HOME/haseen" "$SANDBOX/run"
chmod 700 "$SANDBOX/run"
jq -n '{mode: "dark", background: "#101010", foreground: "#d0d0d0", accent: "#3366ff", urgent: "#cc3333", fontSize: 12, radius: 6,
    shellValues: {"menu.border": "#ff0000 #00ff00 45deg"}}' >"$state/shell.json"
# Settings plan 223 removed, as an older shell.json may still set them.
jq -n '{bar: {left: [], center: [], right: []}, services: [], plugins: {
    "haseen.emoji": {settings: {columns: 9, rows: 6}},
    "haseen.clipboard": {settings: {maxRows: 8, previewHeight: 200}}}}' >"$XDG_CONFIG_HOME/haseen/shell.json"
cat >"$XDG_CONFIG_HOME/haseen/menu.jsonc" <<'JSONC'
{
  // A disabled row and an enabled one that both match "fixture".
  "fixture-on": {"label":"Fixture On","action":"true"},
  "fixture-off": {"label":"Fixture Off","action":"true","disabled":"true"},
  // A submenu with nothing to pick, and one whose provider reads slowly.
  "lockedsub": {"label":"Locked Sub"},
  "lockedsub.row": {"label":"Locked Row","action":"true","disabled":"true"},
  "slowsub": {"label":"Slow Sub","provider":"fonts"}
}
JSONC
LOG="$SANDBOX/argv.log"
# Four entries, newest first; a delete removes its line, as cliphist does.
DB="$SANDBOX/clip.db"
printf '4\tfourth entry\n3\tthird entry\n2\tsecond entry\n1\tfirst entry\n' >"$DB"
stub cliphist "case \$1 in
list) cat '$DB' ;;
delete) l=\$(cat); grep -vxF -- \"\$l\" '$DB' >'$DB.new'; mv '$DB.new' '$DB'; printf 'cliphist|delete|%s\n' \"\$l\" >>'$LOG' ;;
*) printf '%s\n' \"cliphist|\$*\" >>'$LOG' ;;
esac"
# The fonts provider's read, slow and empty.
stub fc-list "sleep 2"
printf '{' >"$SANDBOX/bad-emojis.json"
stub wl-copy "cat >/dev/null; printf 'wl-copy\n' >>'$LOG'"
stub wtype "l=wtype; for a; do l=\"\$l|\$a\"; done; printf '%s\n' \"\$l\" >>'$LOG'"
# Never the live compositor's answer: a Wayland window.
stub hyprctl "printf '{\"address\": \"0x1\", \"class\": \"firefox\", \"xwayland\": false}\n'"
harness="$SANDBOX/shell"
mkdir -p "$harness"
for entry in "$HASEEN_PATH"/shell/*; do
    [[ $(basename "$entry") == shell.qml ]] || ln -s "$entry" "$harness/$(basename "$entry")"
done
cat >"$harness/shell.qml" <<'QML'
import QtQuick
import Quickshell
import qs.Haseen
import "plugins/haseen.clipboard/Cliphist.js" as Cliphist
ShellRoot {
    id: probe

    property var out: ({})
    property int step: 0
    property var launcher: null
    property var emoji: null
    property var clip: null
    property var menu: null
    property var badEmoji: null

    function put(key: string, value: var): void {
        const next = Object.assign({}, probe.out);
        next[key] = value;
        probe.out = next;
    }
    function make(id: string): var {
        const c = Qt.createComponent(Plugins.entryUrl(id, "panel"));
        if (c.status !== Component.Ready) {
            probe.put("error-" + id, c.errorString());
            return null;
        }
        return c.createObject(host, { pluginId: id, settings: Plugins.settingsFor(id) });
    }
    function key(panel: var, k: int, mods: int): bool {
        const e = { key: k, modifiers: mods || Qt.NoModifier, text: "", accepted: false };
        panel.handleKey(e);
        return e.accepted;
    }
    function find(item: var, test: var): var {
        for (const child of item.children) {
            if (test(child))
                return child;
            const hit = find(child, test);
            if (hit)
                return hit;
        }
        return null;
    }

    FloatingWindow {
        implicitWidth: 1280
        implicitHeight: 800
        Item {
            id: host
            anchors.fill: parent
        }
    }

    Timer {
        interval: 200
        repeat: true
        running: true
        onTriggered: {
            if (probe.step === 0 && Plugins.ready) {
                probe.launcher = probe.make("haseen.launcher");
                probe.launcher.anchors.fill = host;
                const card = probe.find(probe.launcher, c => c.contentTop !== undefined && c.ringBorder !== undefined);
                probe.put("ring", card ? card.ringBorder : null);
                probe.put("cardColour", card ? String(card.color) : "");
                probe.put("restRow", probe.launcher.rowHeightFor({ subtitle: "x" }));
                probe.launcher.query = "fixture";
                probe.put("queryRow", probe.launcher.rowHeightFor({ subtitle: "x" }));
                probe.put("escFirst", [probe.key(probe.launcher, Qt.Key_Escape), probe.launcher.query]);
                // Four clipboard rows through the `>` provider.
                probe.launcher.query = ">";
                probe.step = 1;
            } else if (probe.step === 1 && probe.launcher.results.length === 4) {
                const L = probe.launcher;
                const llist = probe.find(L, c => c.highlightMoveDuration !== undefined);
                L.hover(3, L, 10, 10);
                L.hover(3, L, 20, 20);
                probe.put("launcherArmed", llist.currentIndex);
                // A narrowing query moves rows under the still pointer.
                L.query = ">e";
                L.hover(3, L, 20, 20);
                probe.put("launcherStill", llist.currentIndex);
                probe.put("pageDown", [probe.key(L, Qt.Key_PageDown), llist.currentIndex]);
                probe.put("pageUp", [probe.key(L, Qt.Key_PageUp), llist.currentIndex]);
                probe.launcher.destroy();

                probe.emoji = probe.make("haseen.emoji");
                const bad = Qt.createComponent(Plugins.entryUrl("haseen.emoji", "panel"));
                probe.badEmoji = bad.createObject(host, { pluginId: "haseen.emoji", settings: Plugins.settingsFor("haseen.emoji"), dataPath: Quickshell.env("BAD_EMOJIS") });
                probe.step = 2;
            } else if (probe.step === 2 && probe.emoji.results.length > 0) {
                const grid = probe.find(probe.emoji, c => c.cellWidth !== undefined);
                probe.key(probe.emoji, Qt.Key_Left);
                probe.put("wrapLeft", [grid.currentIndex, probe.emoji.results.length - 1]);
                probe.key(probe.emoji, Qt.Key_Right);
                probe.put("wrapRight", grid.currentIndex);
                probe.put("cell", probe.emoji.cell);
                probe.put("insertScript", probe.emoji.insertScript);
                probe.put("pasteScript", Cliphist.pasteScript());
                probe.put("pasteTail", Cliphist.pasteTail());
                probe.put("staleEmoji", [probe.emoji.settings.columns, probe.emoji.columns > 0]);
                grid.currentIndex = 0;
                probe.emoji.hover(5, probe.emoji, 10, 10);
                probe.emoji.hover(5, probe.emoji, 20, 20);
                probe.put("emojiArmed", grid.currentIndex);
                probe.key(probe.emoji, Qt.Key_Right);
                probe.emoji.hover(5, probe.emoji, 20, 20);
                probe.put("emojiStill", grid.currentIndex);
                probe.emoji.accept(0);
                probe.emoji.destroy();
                probe.put("badEmoji", [probe.badEmoji.failed, probe.badEmoji.emptyText]);
                probe.badEmoji.destroy();

                probe.clip = probe.make("haseen.clipboard");
                probe.step = 3;
            } else if (probe.step === 3 && probe.clip.results.length === 4) {
                const clist = probe.find(probe.clip, c => c.highlightMoveDuration !== undefined);
                probe.clip.hover(1, probe.clip, 10, 10);
                probe.clip.hover(1, probe.clip, 20, 20);
                probe.put("clipArmed", clist.currentIndex);
                probe.key(probe.clip, Qt.Key_Down);
                probe.clip.hover(1, probe.clip, 20, 20);
                probe.put("clipStill", clist.currentIndex);
                probe.clip.hover(1, probe.clip, 30, 30);
                probe.put("clipMoved", clist.currentIndex);
                // Delete the third entry; the cursor stays on the third row.
                probe.key(probe.clip, Qt.Key_Down);
                probe.key(probe.clip, Qt.Key_Delete);
                probe.step = 4;
            } else if (probe.step >= 4 && probe.step < 8) {
                probe.step++;
            } else if (probe.step === 8) {
                const clist = probe.find(probe.clip, c => c.highlightMoveDuration !== undefined);
                probe.put("afterDelete", [clist.currentIndex, probe.clip.results.length]);
                probe.key(probe.clip, Qt.Key_Delete, Qt.ShiftModifier);
                probe.put("askFirst", probe.clip.confirmingClear);
                probe.key(probe.clip, Qt.Key_Escape);
                probe.put("keptOnEscape", [probe.clip.confirmingClear, probe.clip.results.length]);
                probe.key(probe.clip, Qt.Key_End);
                probe.put("end", probe.find(probe.clip, c => c.highlightMoveDuration !== undefined).currentIndex);
                probe.key(probe.clip, Qt.Key_Return);
                probe.key(probe.clip, Qt.Key_Return, Qt.ShiftModifier);
                probe.key(probe.clip, Qt.Key_Delete, Qt.ShiftModifier);
                probe.put("confirmed", probe.key(probe.clip, Qt.Key_Return));
                probe.put("wiped", probe.clip.results.length);
                probe.step = 9;
            } else if (probe.step >= 9 && probe.step < 15) {
                probe.step++;
            } else if (probe.step === 15) {
                probe.clip.destroy();
                probe.menu = probe.make("haseen.menu");
                probe.menu.anchors.fill = host;
                probe.step = 16;
            } else if (probe.step >= 16 && probe.step < 25) {
                probe.step++;
            } else if (probe.step === 25) {
                // First, before any search queues every provider: a submenu
                // whose provider reads slowly.
                probe.menu.open("slowsub");
                const reading = probe.find(probe.menu, c => c.glyph !== undefined && c.text === I18n.tr("Nothing here yet"));
                probe.put("slowReading", [probe.menu.activeMenu, probe.menu.loadingRows, reading ? reading.visible : null]);
                probe.step = 26;
            } else if (probe.step >= 26 && probe.step < 100 && probe.menu.loadingRows) {
                probe.step++;
            } else if (probe.step >= 26 && probe.step < 101) {
                const es = probe.find(probe.menu, c => c.glyph !== undefined && c.text === I18n.tr("Nothing here yet"));
                probe.put("slowDone", [probe.menu.loadingRows, es ? es.visible : null]);
                probe.menu.goBack();
                probe.menu.setFilter("fixture");
                const rows = [];
                const list = probe.find(probe.menu, c => c.section !== undefined && c.model !== undefined);
                for (let i = 0; i < list.count; i++)
                    rows.push(list.model.get(i).label);
                probe.put("search", rows);
                probe.put("radius", [probe.menu.cornerRadius, Theme.radius]);
                probe.menu.setFilter("");
                probe.menu.open("lockedsub");
                probe.put("locked", [probe.menu.activeMenu, probe.menu.cursorActive]);
                probe.key(probe.menu, Qt.Key_Return);
                probe.put("lockedEnter", probe.menu.activeMenu);
                // The header's back arrow (plan 240): shown in a submenu, a
                // click goes back to the root, where it is gone.
                const arrow = probe.find(probe.menu, c => c.objectName === "backArrow");
                const arrowIn = arrow ? arrow.visible : null;
                if (arrow)
                    arrow.activated();
                probe.put("backArrow", [arrowIn, probe.menu.activeMenu, arrow ? arrow.visible : null]);
                // A route under a provider that will not run (haseen.security
                // is off): no loading state left behind.
                probe.menu.open("setup.security.vapt.tools.nothing");
                probe.put("refusedRoute", [probe.menu.activeMenu, probe.menu.loadingRows]);
                probe.step = 101;
                quit.start();
            }
        }
    }

    Timer {
        id: quit
        interval: 1500
        onTriggered: {
            console.warn("RESULT " + JSON.stringify(probe.out));
            Qt.quit();
        }
    }
}
QML
setsid env HOME="$HOME" BAD_EMOJIS="$SANDBOX/bad-emojis.json" XDG_RUNTIME_DIR="$SANDBOX/run" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software \
    QT_NO_XDG_DESKTOP_PORTAL=1 timeout -k 5 90 "$QS_BIN" -p "$harness" >"$SANDBOX/cards.out" 2>&1 &
group=$!
STATUS=0
wait "$group" || STATUS=$?
kill -- -"$group" 2>/dev/null || true
OUTPUT="$(cat "$SANDBOX/cards.out")"
assert_status "the four cards run in the real engine" 0 "$STATUS"
RESULT="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | head -1)"
r() { jq -c "$1" <<<"${RESULT:-null}"; }
assert_eq "every card loads" "[]" "$(r '[to_entries[] | select(.key | startswith("error-")) | .value]')"
assert_eq "a gradient [menu] border is drawn as a ring" "true" "$(r .ring)"
assert_eq "the card is the [menu] background" '"#101010"' "$(r .cardColour)"
assert_eq "launcher: a row at rest is 50 px, no description" "50" "$(r .restRow)"
assert_eq "launcher: under a query a row with a description is 58 px" "58" "$(r .queryRow)"
assert_eq "launcher: Escape clears the query first" '[true,""]' "$(r .escFirst)"
assert_eq "emoji: Left from the first wraps to the last" "true" "$(r '.wrapLeft[0] == .wrapLeft[1]')"
assert_eq "emoji: Right from the last wraps to the first" "0" "$(r .wrapRight)"
assert_eq "emoji: Omarchy's 44 px cells" "44" "$(r .cell)"
assert_eq "launcher: a pointer that moved takes the selection" "3" "$(r .launcherArmed)"
assert_eq "launcher: a narrowing query under the still pointer keeps the top row" "0" "$(r .launcherStill)"
assert_eq "launcher: PageDown moves six rows, wrapping" "[true,2]" "$(r .pageDown)"
assert_eq "launcher: PageUp moves six rows back, wrapping" "[true,0]" "$(r .pageUp)"
assert_eq "emoji: a pointer that moved takes the cursor" "5" "$(r .emojiArmed)"
assert_eq "emoji: a key move under the still pointer keeps the key's cell" "6" "$(r .emojiStill)"
assert_eq "emoji: an unreadable list says so instead of loading forever" '[true,"The emoji list could not be read"]' "$(r .badEmoji)"
assert_eq "clipboard: a pointer that moved takes the cursor" "1" "$(r .clipArmed)"
assert_eq "clipboard: a key move under the still pointer keeps the key's row" "2" "$(r .clipStill)"
assert_eq "clipboard: a pointer move then takes it" "1" "$(r .clipMoved)"
assert_eq "clipboard: Delete keeps the cursor on the same row, one entry fewer" "[2,3]" "$(r .afterDelete)"
assert_eq "clipboard: and deletes only the entry it was on" "cliphist|delete|2	second entry" "$(grep '^cliphist|delete' "$LOG" || true)"
assert_eq "clipboard: Shift+Delete asks first" "true" "$(r .askFirst)"
assert_eq "clipboard: any other key keeps the history" "[false,3]" "$(r .keptOnEscape)"
assert_eq "clipboard: End jumps to the last entry" "2" "$(r .end)"
ARGV="$(cat "$LOG" 2>/dev/null || true)"
assert_contains "emoji: Enter types the emoji with Shift+Insert" "$ARGV" "wtype|-M|shift|-k|Insert|-m|shift"
assert_contains "clipboard: Enter decodes the entry back" "$ARGV" "cliphist|decode"
assert_eq "emoji Enter, clipboard Enter and Shift+Enter copy; only the two Enters press keys" "3 2" \
    "$(grep -c '^wl-copy' <<<"$ARGV") $(grep -c '^wtype' <<<"$ARGV")"
assert_eq "clipboard: Shift+Delete, then Enter, clears the history" "[true,0]" "$(r '[.confirmed, .wiped]')"
assert_eq "clipboard: and runs cliphist wipe, once" "1" "$(grep -c '^cliphist|wipe' <<<"$ARGV")"
assert_eq "an older shell.json's emoji columns load and are not used" "[9,true]" "$(r .staleEmoji)"
assert_eq "the emoji insert's tail is the clipboard paste's, word for word" "true" \
    "$(r '.pasteTail as $t | .insertScript | endswith($t)')"
assert_eq "menu: search leaves the disabled row out" '["Fixture On"]' "$(r .search)"
assert_eq "menu: rounds at Theme.radius" "true" "$(r '.radius[0] == .radius[1]')"
assert_eq "menu: a submenu with nothing to pick shows no cursor" '["lockedsub",false]' "$(r .locked)"
assert_eq "menu: and Enter there does nothing" '"lockedsub"' "$(r .lockedEnter)"
assert_eq "menu: a submenu's header shows the back arrow, a click on it goes back to the root, which has none" \
    '[true,"root",false]' "$(r .backArrow)"
assert_eq "menu: while its provider reads, the empty state waits" '["slowsub",true,false]' "$(r .slowReading)"
assert_eq "menu: once it answers with nothing, the empty state shows" '[false,true]' "$(r .slowDone)"
assert_eq "menu: a route under a refused provider leaves no loading state" "false" "$(r '.refusedRoute[1]')"
assert_eq "the cards load without a warning" "" \
    "$(grep -E 'qml.*(TypeError|ReferenceError|Cannot|Binding loop|Unable to assign)' <<<"$OUTPUT" | grep -vE 'haseen.(launcher|menu)/Panel.qml.*Binding loop detected for property "(results|implicitWidth|implicitHeight)"' || true)"

# --- the paste and the emoji insert, on their own ---------------------------------
# Each run gets a PATH of its own: the few tools the scripts call and stubs,
# nothing else from /usr/bin, so no real wtype or hyprctl reaches the live
# desktop, and "wtype is not installed" can be staged. The stubs record their
# argv and stdin NUL-separated, so a newline in the text stays visible.
paste_script="$(jq -r '.pasteScript // empty' <<<"${RESULT:-null}")"
insert_script="$(jq -r '.insertScript // empty' <<<"${RESULT:-null}")"
assert_eq "the engine handed over the paste script and the emoji insert" "yes yes" \
    "$([[ -n $paste_script ]] && echo yes || echo no) $([[ -n $insert_script ]] && echo yes || echo no)"
hint="Paste it with Ctrl+V, or Ctrl+Shift+V in a terminal."
# The focused windows hyprctl -j activewindow describes: the class, and the
# tags Hyprland's window rules gave it ("terminal" from windowrules.lua).
declare -A WIN=(
    [foot]='{"address":"0x1","class":"foot","xwayland":false,"tags":["terminal*"]}'
    [kitty]='{"address":"0x1","class":"kitty","xwayland":false,"tags":["terminal*"]}'
    [ghostty]='{"address":"0x1","class":"com.mitchellh.ghostty","xwayland":false,"tags":["terminal*"]}'
    [alacritty]='{"address":"0x1","class":"Alacritty","xwayland":false,"tags":["terminal*"]}'
    [firefox]='{"address":"0x1","class":"firefox","xwayland":false,"tags":[]}'
    [nautilus]='{"address":"0x1","class":"org.gnome.Nautilus","xwayland":false,"tags":["files*"]}'
    [xwayland]='{"address":"0x1","class":"steam","xwayland":true,"tags":[]}'
    [footclient]='{"address":"0x1","class":"footclient","xwayland":false,"tags":["terminal*"]}'
    [wezterm]='{"address":"0x1","class":"org.wezfurlong.wezterm","xwayland":false,"tags":["terminal*"]}'
    [floating]='{"address":"0x1","class":"haseen.floating","xwayland":false,"tags":["terminal*"]}'
    [empty]='{}'
    [classless]='{"address":"0x1","class":"","xwayland":false,"tags":[]}'
)
# The tag those windows carry is the window rule's: every terminal class
# above matches it, the others do not.
tag_re="$(sed -n '/name = "haseen_terminal_tag"/,/tag = "+terminal"/s/^.*class = "\(.*\)" }.*$/\1/p' "$HASEEN_PATH/default/hypr/windowrules.lua" | sed 's/\\\\/\\/g')"
for w in foot footclient kitty ghostty alacritty wezterm floating firefox nautilus; do
    class="$(jq -r .class <<<"${WIN[$w]}")"
    tagged="$(jq -r '.tags | index("terminal*") != null' <<<"${WIN[$w]}")"
    assert_eq "windowrules.lua tags $class as a terminal: $tagged" "$tagged" \
        "$([[ -n $tag_re ]] && grep -Eq "$tag_re" <<<"$class" && echo true || echo false)"
done
# paste_run NAME WTYPE HYPRCTL SCRIPT TEXT — WTYPE is ok, fail or none;
# HYPRCTL is a window above, none, fail (exits 1), hang (past the second)
# or bad (not JSON). Leaves the run's files in $run.
paste_run() {
    run="$SANDBOX/paste-$1"
    mkdir -p "$run/bin"
    local t
    for t in cat sleep timeout jq; do ln -s "$(PATH=/usr/bin command -v "$t")" "$run/bin/$t"; done
    printf '#!/bin/sh\ncat >"%s/decode.in"\nprintf decoded\n' "$run" >"$run/bin/cliphist"
    printf '#!/bin/sh\nprintf "%%s\\0" "$@" >"%s/wl-copy.argv"\ncat >"%s/copied"\n' "$run" "$run" >"$run/bin/wl-copy"
    printf '#!/bin/sh\nprintf "%%s\\0" "$@" >"%s/notice"\n' "$run" >"$run/notify"
    case $2 in
    ok) printf '#!/bin/sh\nprintf "%%s\\0" "$@" >"%s/wtype.argv"\n' "$run" >"$run/bin/wtype" ;;
    fail) printf '#!/bin/sh\nprintf "%%s\\0" "$@" >"%s/wtype.argv"\nexit 1\n' "$run" >"$run/bin/wtype" ;;
    esac
    case $3 in
    none) ;;
    fail) printf '#!/bin/sh\necho "HYPRLAND_INSTANCE_SIGNATURE not set" >&2\nexit 1\n' >"$run/bin/hyprctl" ;;
    hang) printf '#!/bin/sh\nsleep 5\n' >"$run/bin/hyprctl" ;;
    bad) printf '#!/bin/sh\necho "ok, no JSON here"\n' >"$run/bin/hyprctl" ;;
    *)
        printf '%s\n' "${WIN[$3]}" >"$run/window.json"
        printf '#!/bin/sh\ncat "%s/window.json"\n' "$run" >"$run/bin/hyprctl"
        ;;
    esac
    for t in "$run"/bin/* "$run/notify"; do [[ -L $t ]] || chmod +x "$t"; done
    (cd "$run" && env -i PATH="$run/bin" /bin/sh -c "$4" sh "$5" "$run/notify" "Copied" "$hint") >"$run/out" 2>&1
    echo $? >"$run/status"
}
nul() { printf '%s\0' "$@"; }
same() { # same FILE ARGS... — FILE holds exactly ARGS, NUL-separated
    if [[ -f $1 ]] && cmp -s "$1" <(nul "${@:2}"); then echo same; else echo differs; fi
}
absent() { [[ -e $1 ]] && echo present || echo absent; }
apps=(-M shift -k Insert -m shift)
terms=(-M ctrl -M shift -k v -m shift -m ctrl)
line=$'7\tsecond entry'
# Both scripts, the same cases: they share the tail after the copy.
for kind in clip emoji; do
    if [[ $kind == clip ]]; then script=$paste_script copied=decoded; else script=$insert_script copied=$line; fi
    # Pasted: Ctrl+Shift+V in a terminal (foot reads Shift+Insert as the
    # primary selection), Shift+Insert anywhere else; no notice.
    # A window without a class (a Wayland client with no app id) cannot carry
    # the terminal tag, so it gets Shift+Insert too.
    for w in foot kitty ghostty alacritty firefox nautilus classless; do
        paste_run "$kind-ok-$w" ok "$w" "$script" "$line"
        if [[ $w == firefox || $w == nautilus || $w == classless ]]; then want=("${apps[@]}") keyname=Shift+Insert; else want=("${terms[@]}") keyname=Ctrl+Shift+V; fi
        assert_eq "$kind, a $w window: copied, $keyname, no notice" "$copied same absent" \
            "$(cat "$run/copied" 2>/dev/null) $(same "$run/wtype.argv" "${want[@]}") $(absent "$run/notice")"
    done
    # Not pasted: the text stays copied, no key is pressed (wtype fails only
    # where it was tried), and one low-urgency notice says how to paste it.
    for c in "none foot" "fail foot" "fail firefox" "ok xwayland" "ok empty" "ok none" "ok fail" "ok hang" "ok bad"; do
        read -r wt hy <<<"$c"
        paste_run "$kind-$wt-$hy" "$wt" "$hy" "$script" "$line"
        at="$kind, wtype $wt, hyprctl $hy"
        assert_eq "$at: exits 0 with the text copied" "0 $copied" "$(cat "$run/status") $(cat "$run/copied" 2>/dev/null)"
        assert_eq "$at: one low-urgency notice" same "$(same "$run/notice" -u low -t 3000 Copied "$hint")"
        if [[ $wt == ok ]]; then
            assert_eq "$at: no key is pressed" absent "$(absent "$run/wtype.argv")"
        fi
    done
done
assert_eq "clip, wtype fails in a terminal: Ctrl+Shift+V was tried" same "$(same "$SANDBOX/paste-clip-fail-foot/wtype.argv" "${terms[@]}")"
assert_eq "clip, wtype fails elsewhere: Shift+Insert was tried" same "$(same "$SANDBOX/paste-clip-fail-firefox/wtype.argv" "${apps[@]}")"

# A hostile entry: quotes, a command substitution, backticks, a leading dash
# (and, for the emoji, a newline). It reaches cliphist and wl-copy as data;
# wtype only ever presses the keys, so the text never reaches it; and nothing
# in it runs.
hostile=$'9\t-x \'"; $(touch pwned) `touch pwned2` $HOME'
paste_run clip-hostile ok foot "$paste_script" "$hostile"
assert_eq "hostile entry: cliphist reads exactly the line" same "$(cmp -s "$run/decode.in" <(printf '%s\n' "$hostile") && echo same || echo differs)"
assert_eq "hostile entry: wtype gets the keys and nothing else" same "$(same "$run/wtype.argv" "${terms[@]}")"
assert_eq "hostile entry: nothing in it ran" "0" "$(find "$run" -name 'pwned*' | wc -l)"
emoji_hostile=$'-n \'"$(touch pwned)`touch pwned2`\nline 2'
paste_run emoji-hostile none firefox "$insert_script" "$emoji_hostile"
assert_eq "emoji insert, no wtype: the text is copied byte for byte" same \
    "$(cmp -s "$run/copied" <(printf '%s' "$emoji_hostile") && echo same || echo differs)"
assert_eq "emoji insert: wl-copy is told only the type" same "$(same "$run/wl-copy.argv" --type text/plain)"
assert_eq "emoji insert: nothing in the text ran" "0" "$(find "$run" -name 'pwned*' | wc -l)"
