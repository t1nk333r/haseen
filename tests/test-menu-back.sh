# shellcheck shell=bash
# haseen:covers share/haseen/VERSION share/haseen/branding/** share/haseen/default/catalog.json
# haseen:covers share/haseen/default/menu.jsonc share/haseen/default/shell.json
# haseen:covers share/haseen/shell/Compat/** share/haseen/shell/Haseen/**
# haseen:covers share/haseen/shell/{Common,Commons,Modules,Services,Ui,Widgets}
# haseen:covers share/haseen/shell/plugins/*/manifest.json share/haseen/shell/plugins/haseen.menu/**
# haseen:covers tools/smoke-session.conf
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Plan 068: back selects the submenu's row in its parent, including after a
# nested traversal; search-only drilldowns leave a valid selection on return.
# Plan 240: a submenu's header starts with Omarchy's "←"; the root has none.

QS_BIN=${QS_BIN:-/usr/bin/qs}
if [[ ! -x $QS_BIN ]] || ! command -v dbus-run-session >/dev/null; then
    echo "  skip: qs or dbus-run-session missing; menu back scenarios were not run" >&2
    return 0
fi

sandbox menu-back
FAKE="$SANDBOX/fake"
mkdir -p "$FAKE/share/haseen" "$FAKE/bin"
for entry in "$HASEEN_PATH"/*; do ln -s "$entry" "$FAKE/share/haseen/${entry##*/}"; done
cat >"$FAKE/bin/haseen" <<'SH'
#!/bin/sh
# Menu guard readers are harmless and deterministic in this panel harness.
case "$*" in
    "setup dns") printf 'dhcp\n' ;;
    *) exit 1 ;;
esac
SH
chmod +x "$FAKE/bin/haseen"

harness="$SANDBOX/shell"
mkdir -p "$harness"
for module in Haseen Compat Ui Commons plugins; do
    ln -s "$HASEEN_PATH/shell/$module" "$harness/$module"
done
cat >"$harness/shell.qml" <<'QML'
import QtQuick
import Quickshell
import "plugins/haseen.menu" as Menu

ShellRoot {
    Window {
        width: 1300
        height: 1000
        visible: true

        Menu.Panel {
            pluginId: "haseen.menu"
            settings: JSON.parse(Quickshell.env("MENU_SETTINGS"))
        }
    }
}
QML

settings='{"debugIpc":true}'
menu_config="$XDG_CONFIG_HOME/haseen/menu.jsonc"
mkdir -p "$(dirname "$menu_config")"
cat >"$menu_config" <<'JSON'
{"items": {
  "power-link": {"label": "Power Link", "target": "system"},
  "system-link": {"label": "System Link", "target": "system"}
}}
JSON
setsid env -u WAYLAND_DISPLAY QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software \
    QT_NO_XDG_DESKTOP_PORTAL=1 HASEEN_PATH="$FAKE/share/haseen" MENU_SETTINGS="$settings" \
    timeout 120 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness" \
    >"$SANDBOX/qs.log" 2>&1 &
qs_pid=$!
cleanup_menu_panel() {
    kill -- -"$qs_pid" 2>/dev/null || true
    wait "$qs_pid" 2>/dev/null || true
}
trap cleanup_menu_panel EXIT

ipc() { "$QS_BIN" -p "$harness" ipc call "$@" 2>/dev/null; }
state() { ipc haseen.menu state; }
s() { jq -c "$1" <<<"$(state)"; }
row_index() { jq -r --arg row "$1" '.rows | index($row) // -1' <<<"$(state)"; }
# until_state LABEL JQ — the panel state once JQ holds (10 s at most).
until_state() {
    local i summary
    for ((i = 0; i < 100; i++)); do
        STATE="$(state || true)"
        if [[ -n $STATE ]] && jq -e "$2" <<<"$STATE" >/dev/null 2>&1; then
            _pass
            return 0
        fi
        sleep 0.1
    done
    summary="$(jq -c . <<<"$STATE" 2>/dev/null || printf '%s' "$STATE")"
    _fail "$1" "state: $summary"$'\n'"$(cat "$SANDBOX/qs.log")"
}

until_state "the real menu panel loads the root tree" \
    '.menu == "root" and (.rows | index("System >")) != null'
system_index="$(row_index 'System >')"
assert_eq "System is not the first root row" true "$( ((system_index > 0)) && echo true || echo false )"
ipc haseen.menu select "$system_index" >/dev/null
ipc haseen.menu accept >/dev/null
until_state "accept enters System" '.menu == "system"'
assert_eq "a submenu's header shows the back arrow" true "$(s .back)"
ipc haseen.menu back >/dev/null
until_state "back from System returns to the root" '.menu == "root"'
assert_eq "the root menu's header has no back arrow" false "$(s .back)"
assert_eq "back selects System's root row" "$system_index" "$(s .current)"

trigger_index="$(row_index 'Trigger >')"
ipc haseen.menu select "$trigger_index" >/dev/null
ipc haseen.menu accept >/dev/null
until_state "the nested scenario enters Trigger" '.menu == "trigger"'
capture_index="$(row_index 'Capture >')"
ipc haseen.menu select "$capture_index" >/dev/null
ipc haseen.menu accept >/dev/null
until_state "the nested scenario enters Capture" '.menu == "trigger.capture"'
ipc haseen.menu back >/dev/null
until_state "first back returns to Trigger" '.menu == "trigger"'
assert_eq "first back selects Capture's row" "$capture_index" "$(s .current)"
ipc haseen.menu back >/dev/null
until_state "second back returns to the root" '.menu == "root"'
assert_eq "second back selects Trigger's root row" "$trigger_index" "$(s .current)"

# Two user links share one submenu. Back must restore the specific link row
# used to enter it, not select the submenu's own row.
for link in 'Power Link' 'System Link'; do
    link_index="$(row_index "$link >")"
    assert_eq "root includes $link" true "$([[ $link_index -ge 0 ]] && echo true || echo false)"
    ipc haseen.menu select "$link_index" >/dev/null
    ipc haseen.menu accept >/dev/null
    until_state "$link enters the linked System submenu" '.menu == "system"'
    ipc haseen.menu back >/dev/null
    until_state "back from $link returns to root" '.menu == "root"'
    assert_eq "back selects the $link row" "$link_index" "$(s .current)"
done

ipc haseen.menu search reminder >/dev/null
until_state "search finds the deep Reminder submenu" \
    '.menu == "root" and .query == "reminder" and (.rows | index("Reminder >")) != null'
reminder_index="$(row_index 'Reminder >')"
search_rows="$(jq -c '.rows' <<<"$STATE")"
ipc haseen.menu select "$reminder_index" >/dev/null
ipc haseen.menu accept >/dev/null
until_state "search opens the deep Reminder submenu" '.menu == "trigger.reminder"'
ipc haseen.menu back >/dev/null
# Owner, 2026-10-27: "i search for agent accounts and i access it when i come
# back from it by left arrow i get sent to the first page and not the search
# items i was on". Back keeps the query and the row (plan 138); plan 068
# dropped the query and parked the cursor on the unfiltered first row.
until_state "back from a searched submenu keeps the query" \
    '.menu == "root" and .query == "reminder" and (.rows | index("Reminder >")) != null'
search_back_state="$(state)"
assert_eq "back selects the row that was searched" "$reminder_index" "$(s .current)"
assert_eq "and it is still the Reminder row" "Reminder >" \
    "$(jq -r '.rows[.current]' <<<"$search_back_state")"
assert_eq "the same results come back, in the same order" "$search_rows" \
    "$(jq -c '.rows' <<<"$search_back_state")"

# A row that is not the first result: the index itself has to come back, which
# is what the owner saw lost ("i lose the preivoues index i was on").
ipc haseen.menu search link >/dev/null
until_state "search lists both links" \
    '.menu == "root" and ([.rows[] | select(endswith("Link >"))] | length) == 2'
link_back_index="$(row_index 'System Link >')"
assert_eq "System Link is not the first result" true \
    "$( [[ $link_back_index -gt 0 ]] && echo true || echo false )"
ipc haseen.menu select "$link_back_index" >/dev/null
ipc haseen.menu accept >/dev/null
until_state "the second link enters System" '.menu == "system"'
ipc haseen.menu back >/dev/null
until_state "back from the second link keeps the query" '.menu == "root" and .query == "link"'
assert_eq "and the cursor is on the second result" "$link_back_index" "$(s .current)"

# About is a view in the same stack, so it owes the same return: the row that
# opened it, under the query that found it.
ipc haseen.menu search about >/dev/null
until_state "search finds the About row" \
    '.menu == "root" and .query == "about" and (.rows | index("About")) != null'
about_index="$(row_index 'About')"
ipc haseen.menu select "$about_index" >/dev/null
ipc haseen.menu accept >/dev/null
until_state "accept opens the About view" '.menu == ":about"'
ipc haseen.menu back >/dev/null
until_state "back from About keeps the query" '.menu == "root" and .query == "about"'
assert_eq "back from About selects its row" "$about_index" "$(s .current)"

cleanup_menu_panel
trap - EXIT
