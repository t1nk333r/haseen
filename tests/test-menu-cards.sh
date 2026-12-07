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
# Shift+Delete clears it and pastes on Enter through wtype, and the menu's
# search leaves disabled rows out.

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
printf '{"bar":{"left":[],"center":[],"right":[]},"services":[]}\n' >"$XDG_CONFIG_HOME/haseen/shell.json"
cat >"$XDG_CONFIG_HOME/haseen/menu.jsonc" <<'JSONC'
{
  // A disabled row and an enabled one that both match "fixture".
  "fixture-on": {"label":"Fixture On","action":"true"},
  "fixture-off": {"label":"Fixture Off","action":"true","disabled":"true"}
}
JSONC
LOG="$SANDBOX/argv.log"
stub cliphist "case \$1 in list) printf '2\tsecond entry\n1\tfirst entry\n' ;; *) printf '%s\n' \"cliphist|\$*\" >>'$LOG' ;; esac"
stub wl-copy "cat >/dev/null; printf 'wl-copy\n' >>'$LOG'"
stub wtype "l=wtype; for a; do l=\"\$l|\$a\"; done; printf '%s\n' \"\$l\" >>'$LOG'"
harness="$SANDBOX/shell"
mkdir -p "$harness"
for entry in "$HASEEN_PATH"/shell/*; do
    [[ $(basename "$entry") == shell.qml ]] || ln -s "$entry" "$harness/$(basename "$entry")"
done
cat >"$harness/shell.qml" <<'QML'
import QtQuick
import Quickshell
import qs.Haseen
ShellRoot {
    id: probe

    property var out: ({})
    property int step: 0
    property var launcher: null
    property var emoji: null
    property var clip: null
    property var menu: null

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
                probe.launcher.destroy();

                probe.emoji = probe.make("haseen.emoji");
                probe.step = 1;
            } else if (probe.step === 1 && probe.emoji.results.length > 0) {
                const grid = probe.find(probe.emoji, c => c.cellWidth !== undefined);
                probe.key(probe.emoji, Qt.Key_Left);
                probe.put("wrapLeft", [grid.currentIndex, probe.emoji.results.length - 1]);
                probe.key(probe.emoji, Qt.Key_Right);
                probe.put("wrapRight", grid.currentIndex);
                probe.put("cell", probe.emoji.cell);
                probe.emoji.accept(0);
                probe.emoji.destroy();

                probe.clip = probe.make("haseen.clipboard");
                probe.step = 2;
            } else if (probe.step === 2 && probe.clip.results.length === 2) {
                probe.key(probe.clip, Qt.Key_Delete, Qt.ShiftModifier);
                probe.put("askFirst", probe.clip.confirmingClear);
                probe.key(probe.clip, Qt.Key_Escape);
                probe.put("keptOnEscape", [probe.clip.confirmingClear, probe.clip.results.length]);
                probe.key(probe.clip, Qt.Key_End);
                probe.put("end", probe.find(probe.clip, c => c.highlightMoveDuration !== undefined).currentIndex);
                probe.key(probe.clip, Qt.Key_Return);
                probe.step = 3;
            } else if (probe.step >= 3 && probe.step < 10) {
                probe.step++;
            } else if (probe.step === 10) {
                probe.clip.destroy();
                probe.menu = probe.make("haseen.menu");
                probe.menu.anchors.fill = host;
                probe.step = 11;
            } else if (probe.step >= 11 && probe.step < 20) {
                probe.step++;
            } else if (probe.step === 20) {
                probe.menu.setFilter("fixture");
                const rows = [];
                const list = probe.find(probe.menu, c => c.section !== undefined && c.model !== undefined);
                for (let i = 0; i < list.count; i++)
                    rows.push(list.model.get(i).label);
                probe.put("search", rows);
                probe.put("radius", [probe.menu.cornerRadius, Theme.radius]);
                probe.step = 21;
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
setsid env HOME="$HOME" XDG_RUNTIME_DIR="$SANDBOX/run" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software \
    QT_NO_XDG_DESKTOP_PORTAL=1 timeout -k 5 60 "$QS_BIN" -p "$harness" >"$SANDBOX/cards.out" 2>&1 &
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
assert_eq "clipboard: Shift+Delete asks first" "true" "$(r .askFirst)"
assert_eq "clipboard: any other key keeps the history" "[false,2]" "$(r .keptOnEscape)"
assert_eq "clipboard: End jumps to the last entry" "1" "$(r .end)"
ARGV="$(cat "$LOG" 2>/dev/null || true)"
assert_contains "emoji: Enter types the emoji with Shift+Insert" "$ARGV" "wtype|-M|shift|-k|Insert|-m|shift"
assert_contains "clipboard: Enter decodes the entry back" "$ARGV" "cliphist|decode"
assert_eq "clipboard and emoji: each copies, then pastes once" "2 2" "$(grep -c '^wl-copy' <<<"$ARGV") $(grep -c '^wtype' <<<"$ARGV")"
assert_not_contains "clipboard: nothing was wiped" "$ARGV" "cliphist|wipe"
assert_eq "menu: search leaves the disabled row out" '["Fixture On"]' "$(r .search)"
assert_eq "menu: rounds at Theme.radius" "true" "$(r '.radius[0] == .radius[1]')"
assert_eq "the cards load without a warning" "" \
    "$(grep -E 'qml.*(TypeError|ReferenceError|Cannot|Binding loop|Unable to assign)' <<<"$OUTPUT" | grep -vE 'haseen.(launcher|menu)/Panel.qml.*Binding loop detected for property "(results|implicitWidth|implicitHeight)"' || true)"
