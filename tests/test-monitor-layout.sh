# shellcheck shell=bash
# haseen:covers bin/haseen-hardware-monitor share/haseen/default/hypr/monitor-settings.lua
# haseen:covers share/haseen/default/hypr/{init,monitor-workspaces}.lua
# haseen:covers share/haseen/omarchy/bin/omarchy-hyprland-monitor-{identity,layout,persist,resolution,rotate,config-upgrade}
# haseen:covers share/haseen/omarchy/commands.tsv
# haseen:covers share/haseen/shell/plugins/haseen.monitor-settings/** tests/fixtures/monitors/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Plan 212, Omarchy 4.6's display panel: monitor settings kept per physical
# monitor (make, model and serial, as per-monitor workspaces name it), not per
# port. `haseen hardware monitor` against `hyprctl monitors all -j` fixtures
# (tests/fixtures/monitors/): the identities, the record and its toggle, the
# layout command and the neighbours that follow a change of size; the toggle
# loaded by the real default/hypr/monitor-settings.lua against a fake hl,
# with the monitor on another connector; Omarchy's monitor commands; the
# panel's map and rows under the Qt JS engine and in the real Quickshell.

FIX="$FIXTURES/monitors"
PLUGIN="$HASEEN_PATH/shell/plugins/haseen.monitor-settings"
OMA="$HASEEN_PATH/omarchy/bin"
QML_BIN=${QML_BIN:-/usr/lib/qt6/bin/qml}
QS_BIN=${QS_BIN:-/usr/bin/qs}

sandbox monitor-layout
LOG="$SANDBOX/log"
MONITORS="$SANDBOX/monitors.json"
# hyprctl lists $MONITORS and logs everything else.
stub hyprctl "case \"\$1\" in monitors) cat '$MONITORS' ;; *) echo \"hyprctl \$*\" >>'$LOG' ;; esac"
STATE="$XDG_STATE_HOME/haseen"
TOGGLE="$STATE/toggles/hypr/display-layout.lua"
RECORD="$STATE/monitor-settings.json"

# use FIXTURE — the monitors hyprctl lists from now on; a fresh log.
use() {
    command cp -f "$FIX/$1.json" "$MONITORS"
    : >"$LOG"
}

forget() {
    rm -rf "$STATE"
    : >"$LOG"
}

# --- identities ------------------------------------------------------------------
use laptop-dock
capture haseen hardware monitor identity DP-1
assert_eq "identity: make, model and serial" "Samsung Electric Company LC34G55T H4ZR" "$OUTPUT"
capture haseen hardware monitor identity HDMI-A-9
assert_eq "identity: an unknown connector is itself" "HDMI-A-9" "$OUTPUT"

use identical-pair
capture haseen hardware monitor list
assert_eq "an identical pair: the second by connector order is #2" \
    '[["DP-2","Dell Inc. DELL P2422H #2"],["DP-1","Dell Inc. DELL P2422H"]]' "$(jq -c '[.monitors[] | [.name, .identity]]' <<<"$OUTPUT")"
# Per-monitor workspaces met the pair the other way round, and named them so
# (plan 105's state file): the record follows those names, as the config does.
mkdir -p "$STATE"
printf '0\tDP-2\tDell Inc. DELL P2422H\n1\tDP-1\tDell Inc. DELL P2422H #2\n' >"$STATE/monitor-workspaces"
capture haseen hardware monitor identity DP-1
assert_eq "identity: the name per-monitor workspaces gave the connector" "Dell Inc. DELL P2422H #2" "$OUTPUT"
capture "$OMA/omarchy-hyprland-monitor-identity" DP-2
assert_eq "omarchy-hyprland-monitor-identity answers the same" "Dell Inc. DELL P2422H" "$OUTPUT"
# A name the file gave a monitor that is no longer there is not reused.
printf '0\tDP-1\tLG Electronics 27GN950 X1\n' >"$STATE/monitor-workspaces"
capture haseen hardware monitor identity DP-1
assert_eq "identity: a stale name on the connector is ignored" "Dell Inc. DELL P2422H" "$OUTPUT"
forget

# --- the record, by identity ---------------------------------------------------------
use laptop-dock
capture haseen hardware monitor set DP-1 --scale 1.25 --position 1536x0
assert_status "set by identity" 0 "$STATUS"
assert_eq "the record names the physical monitor" '["Samsung Electric Company LC34G55T H4ZR"]' "$(jq -c '.monitors | keys' "$RECORD")"
assert_eq "the record is version 2" 2 "$(jq .version "$RECORD")"
assert_contains "the toggle hands it to monitor-settings.lua" "$(cat "$TOGGLE")" \
    '["Samsung Electric Company LC34G55T H4ZR"] = { mode = "3440x1440@165", position = "1536x0", scale = 1.25, transform = 0 },'
assert_eq "the toggle is valid Lua" 0 "$(luac -p "$TOGGLE" >/dev/null 2>&1; echo $?)"
assert_eq "the toggle names no connector" "" "$(grep -E 'output = "(DP|eDP)-' "$TOGGLE" || true)"

# Replugged on another port of the dock: the same record answers.
jq '(.[] | select(.name == "DP-1")).name = "DP-7"' "$FIX/laptop-dock.json" >"$MONITORS"
capture haseen hardware monitor list
assert_eq "list: the record follows the monitor to DP-7" '1.25' "$(jq -c '.monitors[] | select(.name == "DP-7") | .persisted.scale' <<<"$OUTPUT")"
capture haseen hardware monitor set DP-7 --transform 2 --position 1536x0
assert_eq "a change on DP-7 updates the same record" '[["Samsung Electric Company LC34G55T H4ZR",2]]' "$(jq -c '[.monitors | to_entries[] | [.key, .value.transform]]' "$RECORD")"
forget

# A record from before plan 212: keyed by desc: or the connector.
use laptop-dock
mkdir -p "$STATE"
printf '%s\n' '{"outputs":{"desc:Samsung Electric Company LC34G55T H4ZR":{"mode":"3440x1440@99.98","position":"1536x0","scale":1,"transform":0},"HDMI-A-1":{"disabled":true}}}' >"$RECORD"
capture haseen hardware monitor list
assert_eq "an old record is read by identity" '"3440x1440@99.98"' "$(jq -c '.monitors[] | select(.name == "DP-1") | .persisted.mode' <<<"$OUTPUT")"
capture haseen hardware monitor set eDP-1 --scale 1.25 --position 0x0
assert_eq "rewritten by identity" '["BOE 0x07DB","HDMI-A-1","Samsung Electric Company LC34G55T H4ZR"]' "$(jq -c '.monitors | keys' "$RECORD")"
assert_contains "a monitor it turned off stays off by its old rule" "$(cat "$TOGGLE")" 'hl.monitor({ output = "HDMI-A-1", disabled = true })'
forget

# An identical pair: each one's own.
use identical-pair
capture haseen hardware monitor set DP-2 --scale 1.25 --position 1920x0
assert_contains "the second of a pair is kept as #2" "$(cat "$TOGGLE")" '["Dell Inc. DELL P2422H #2"] = {'
assert_not_contains "and not as the first" "$(cat "$TOGGLE")" '["Dell Inc. DELL P2422H"] = {'
capture haseen hardware monitor set DP-1 --off
assert_contains "one of a pair turned off: by connector, as desc: would match both" "$(cat "$TOGGLE")" 'hl.monitor({ output = "DP-1", disabled = true })'
forget

# A hand-edited record cannot put code in the toggle.
use laptop-dock
mkdir -p "$STATE"
printf '%s\n' '{"version":2,"monitors":{"X\") os.execute(\"id\") --":{"mode":"1x1\") os.execute(\"id","position":"0x0","scale":"1); os.execute(1","transform":9}}}' >"$RECORD"
capture haseen hardware monitor set eDP-1 --scale 1 --position 0x0
assert_eq "the toggle stays valid Lua" 0 "$(luac -p "$TOGGLE" >/dev/null 2>&1; echo $?)"
assert_eq "no bad value reaches it" "" "$(grep -E 'mode = "1x1|scale = "|transform = 9' "$TOGGLE" || true)"
assert_contains "the odd identity is a quoted key" "$(cat "$TOGGLE")" '["X\") os.execute(\"id\") --"] = { position = "0x0" },'
forget

# --- layout and the neighbours of a new size --------------------------------------------
use laptop-dock
capture haseen hardware monitor layout DP-1=0x0 eDP-1=3440x0 --dry-run
assert_contains "layout --dry-run: one eval for both" "$OUTPUT" \
    'DRYRUN: hyprctl eval hl.monitor({ output = "DP-1", mode = "3440x1440@165", position = "0x0", scale = 1, transform = 0 }) hl.monitor({ output = "eDP-1", mode = "1920x1200@60", position = "3440x0", scale = 1.25, transform = 0 })'
assert_eq "layout --dry-run writes nothing" "no" "$([[ -e $TOGGLE || -e $RECORD ]] && echo yes || echo no)"
assert_eq "layout --dry-run runs no eval" "" "$(cat "$LOG")"
capture haseen hardware monitor layout DP-1=0x0 eDP-1=3440x0
assert_status "layout applies" 0 "$STATUS"
assert_eq "layout: one eval" 1 "$(grep -c 'hyprctl eval' "$LOG")"
assert_eq "layout: each position kept for its monitor" '["0x0","3440x0"]' \
    "$(jq -c '[.monitors["Samsung Electric Company LC34G55T H4ZR"].position, .monitors["BOE 0x07DB"].position]' "$RECORD")"
for bad in "DP-1=0,0" 'DP;1=0x0' "nosuch=0x0" ""; do
    # shellcheck disable=SC2086 # the words are the arguments under test
    capture haseen hardware monitor layout $bad
    assert_status "layout refuses: '$bad'" "$([[ -z $bad ]] && echo 2 || echo 1)" "$STATUS"
done
forget

# Omarchy's --resized: the laptop panel shrinks from 1536 to 1200 logical
# pixels wide; the monitor right of it closes in after it, never onto it.
use laptop-dock
capture haseen hardware monitor set eDP-1 --scale 1.6
assert_eq "a smaller panel: it first, then its neighbour closes in" \
    'hyprctl eval hl.monitor({ output = "eDP-1", mode = "1920x1200@60", position = "0x0", scale = 1.6, transform = 0 }) hl.monitor({ output = "DP-1", mode = "3440x1440@165", position = "1200x0", scale = 1, transform = 0 })' "$(cat "$LOG")"
forget
# Growing to 1920 wide: the neighbour moves away first.
use laptop-dock
capture haseen hardware monitor set eDP-1 --scale 1
assert_eq "a larger panel: its neighbour moves away first" \
    'hyprctl eval hl.monitor({ output = "DP-1", mode = "3440x1440@165", position = "1920x0", scale = 1, transform = 0 }) hl.monitor({ output = "eDP-1", mode = "1920x1200@60", position = "0x0", scale = 1, transform = 0 })' "$(cat "$LOG")"
forget
# A quarter turn stands the monitor on its side: 3440 wide becomes 1440.
use identical-pair
jq '(.[] | select(.name == "DP-1")) |= (.width = 3440 | .height = 1440 | .availableModes = ["3440x1440@60.00Hz"]) | (.[] | select(.name == "DP-2")).x = 3440' "$FIX/identical-pair.json" >"$MONITORS"
capture haseen hardware monitor set DP-1 --transform 1
assert_contains "a quarter turn: the turned monitor in place" "$(cat "$LOG")" 'output = "DP-1", mode = "3440x1440@60", position = "0x0", scale = 1, transform = 1 })'
assert_contains "and its neighbour against the new edge" "$(cat "$LOG")" 'output = "DP-2", mode = "1920x1080@60", position = "1440x0"'
forget
# The same footprint (a half turn): one monitor, one rule.
use laptop-dock
capture haseen hardware monitor set DP-1 --transform 2
assert_eq "a half turn moves nobody" 'hyprctl eval hl.monitor({ output = "DP-1", mode = "3440x1440@165", position = "1536x0", scale = 1, transform = 2 })' "$(cat "$LOG")"
forget

# --- modes ---------------------------------------------------------------------------------
use laptop-dock
capture haseen hardware monitor set DP-1 --mode 3440x1440 --position 1536x0
assert_contains "--mode without a rate takes the fastest listed" "$(cat "$LOG")" 'mode = "3440x1440@165"'
capture haseen hardware monitor set DP-1 --mode 3440x1440@99.98 --position 1536x0
assert_contains "--mode at a listed rate" "$(tail -1 "$LOG")" 'mode = "3440x1440@99.98"'
capture haseen hardware monitor set DP-1 --mode 3440x1440@120
assert_status "a rate the monitor does not list is refused" 1 "$STATUS"
assert_contains "and says so" "$OUTPUT" "DP-1 does not list 3440x1440@120"
capture haseen hardware monitor set eDP-1 --scale 1.3 --position 0x0
assert_contains "a scale Hyprland would refuse is rounded up" "$(tail -1 "$LOG")" "scale = 1.33333"
forget

# --- save: kept, not applied -----------------------------------------------------------------
use laptop-dock
capture haseen hardware monitor save DP-1 --scale 1.25
assert_status "save" 0 "$STATUS"
assert_eq "save runs no eval" "" "$(cat "$LOG")"
assert_eq "save fills in what it was not given from what runs" \
    '{"mode":"3440x1440@165","position":"1536x0","scale":1.25,"transform":0}' "$(jq -c '.monitors["Samsung Electric Company LC34G55T H4ZR"]' "$RECORD")"
capture haseen hardware monitor save DP-1 --scale 1 --position 0x1440
assert_eq "a second save keeps what it was not given" '["3440x1440@165","0x1440",1]' \
    "$(jq -c '.monitors["Samsung Electric Company LC34G55T H4ZR"] | [.mode, .position, .scale]' "$RECORD")"
: >"$STATE/toggles/hypr/mirror-display.lua"
capture haseen hardware monitor layout DP-1=0x0 eDP-1=3440x0
assert_status "layout refuses while mirroring" 1 "$STATUS"
capture haseen hardware monitor save DP-1 --scale 1
assert_status "save refuses while mirroring" 1 "$STATUS"
forget

# --- Omarchy's monitor commands ----------------------------------------------------------------
use laptop-dock
capture "$OMA/omarchy-hyprland-monitor-persist" DP-1 1.25 "" 0x1440
assert_status "persist: kept" 0 "$STATUS"
assert_eq "persist: by identity, the empty mode kept" '["3440x1440@165","0x1440",1.25]' \
    "$(jq -c '.monitors["Samsung Electric Company LC34G55T H4ZR"] | [.mode, .position, .scale]' "$RECORD")"
assert_eq "persist: nothing applied" "" "$(cat "$LOG")"
capture "$OMA/omarchy-hyprland-monitor-persist" DP-1
assert_status "persist: no scale is a usage error" 1 "$STATUS"
capture "$OMA/omarchy-hyprland-monitor-persist" 'DP;1' 1
assert_status "persist: an unsafe name is refused" 1 "$STATUS"
forget

use laptop-dock
capture "$OMA/omarchy-hyprland-monitor-resolution"
assert_eq "resolution: the focused monitor's" "1920x1200" "$OUTPUT"
capture "$OMA/omarchy-hyprland-monitor-resolution" --monitor DP-1
assert_eq "resolution --monitor" "3440x1440" "$OUTPUT"
capture "$OMA/omarchy-hyprland-monitor-resolution" --monitor DP-1 2560x1440
assert_status "resolution: set" 0 "$STATUS"
assert_contains "resolution: the listed mode, through haseen" "$(cat "$LOG")" 'output = "DP-1", mode = "2560x1440@59.95"'
capture "$OMA/omarchy-hyprland-monitor-resolution" --monitor nosuch
assert_status "resolution: no such monitor" 1 "$STATUS"
capture "$OMA/omarchy-hyprland-monitor-resolution" 2560x1440 --dry-run
assert_contains "resolution --dry-run: refused for a mode the panel lacks" "$OUTPUT" "eDP-1 does not list 2560x1440"
forget

use laptop-dock
capture "$OMA/omarchy-hyprland-monitor-rotate"
assert_eq "rotate: the focused monitor's angle" "0" "$OUTPUT"
capture "$OMA/omarchy-hyprland-monitor-rotate" --monitor DP-1 180
assert_contains "rotate 180: transform 2" "$(cat "$LOG")" 'output = "DP-1", mode = "3440x1440@165", position = "1536x0", scale = 1, transform = 2 })'
capture "$OMA/omarchy-hyprland-monitor-rotate" 45
assert_status "rotate: only quarter turns" 1 "$STATUS"
jq '(.[] | select(.focused)).transform = 5' "$FIX/laptop-dock.json" >"$MONITORS"
capture "$OMA/omarchy-hyprland-monitor-rotate"
assert_eq "rotate: a flipped transform" "flipped" "$OUTPUT"
forget

use laptop-dock
capture "$OMA/omarchy-hyprland-monitor-layout" eDP-1=0x0 DP-1=1920x0
assert_status "layout: through haseen" 0 "$STATUS"
assert_eq "layout: kept per monitor" '"1920x0"' "$(jq -c '.monitors["Samsung Electric Company LC34G55T H4ZR"].position' "$RECORD")"
: >"$LOG"
capture "$OMA/omarchy-hyprland-monitor-layout" --resized eDP-1 1920x1200 1.25 1920x1200 1.6
assert_contains "layout --resized: the neighbour closes in" "$(cat "$LOG")" 'output = "DP-1", mode = "3440x1440@165", position = "1200x0"'
capture "$OMA/omarchy-hyprland-monitor-layout" --resized eDP-1 bogus 1 1920x1200 1
assert_status "layout --resized: a bad size" 2 "$STATUS"
forget

user_lua="$XDG_CONFIG_HOME/hypr/monitors.lua"
mkdir -p "${user_lua%/*}"
printf -- '-- List current monitors and resolutions possible: hyprctl monitors all\nhl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })\n' >"$user_lua"
before="$(cat "$user_lua")"
capture "$OMA/omarchy-hyprland-monitor-config-upgrade"
assert_status "config-upgrade: still refused" 1 "$STATUS"
assert_eq "config-upgrade: the user's monitors.lua untouched" "$before" "$(cat "$user_lua")"
assert_eq "the five rows: shim, shim, translate x3" "shim shim translate translate translate" \
    "$(awk -F'\t' '$1 ~ /^omarchy-hyprland-monitor-(identity|layout|persist|resolution|rotate)$/ { print $2 }' "$HASEEN_PATH/omarchy/commands.tsv" | paste -sd' ')"
rm -f "$user_lua"

# --- monitor-settings.lua: the toggle in the config ----------------------------------------------
if ! command -v lua >/dev/null; then
    _fail "lua is not installed: the Hyprland config cannot be loaded"
else
    FAKE="$SANDBOX/fake.lua"
    cat >"$FAKE" <<'LUA'
-- The hl calls monitor-workspaces.lua and monitor-settings.lua make, with
-- `monitors` as Hyprland lists them; hl.monitor() is recorded.
calls, handlers, subscriptions = {}, {}, 0
monitors = {}
haseen = {
  paths = { state_home = os.getenv("XDG_STATE_HOME"), config_home = os.getenv("XDG_CONFIG_HOME") },
  bind_expressions = {},
  shell_quote = function(value) return "'" .. value .. "'" end,
  rebind = function() end,
}
hl = {
  get_monitors = function() return monitors end,
  monitor = function(rule) calls[#calls + 1] = rule end,
  on = function(name, handler) handlers[name] = handler; subscriptions = subscriptions + 1 end,
}
function load_config(toggle)
  calls, handlers, subscriptions = {}, {}, 0
  dofile(os.getenv("HASEEN_PATH") .. "/default/hypr/monitor-workspaces.lua")
  dofile(os.getenv("HASEEN_PATH") .. "/default/hypr/monitor-settings.lua")
  local file = io.open(toggle, "r")
  if file then file:close(); dofile(toggle) end
end
function monitor(name, description, extra)
  local m = { name = name, description = description, id = #monitors, x = 0, y = 0, width = 1920, height = 1080,
    refresh_rate = 60, scale = 1, transform = 0, is_mirror = false }
  for k, v in pairs(extra or {}) do m[k] = v end
  monitors[#monitors + 1] = m
  return m
end
function rule_for(name)
  for _, r in ipairs(calls) do if r.output == name then return r end end
end
function check(condition, message)
  if not condition then error(message, 2) end
end
LUA
    # lua_case LABEL LUA — LUA after the fake, against this sandbox's state.
    lua_case() {
        capture env TOGGLE="$TOGGLE" lua -e "dofile('$FAKE')" -e "$2"
        assert_status "config: $1" 0 "$STATUS"
        [[ $STATUS == 0 ]] || printf '    %s\n' "$OUTPUT" >&2
    }

    lua_case "nothing saved, nothing runs" '
monitor("DP-1", "Dell Inc. DELL P2422H")
load_config(os.getenv("TOGGLE"))
check(#calls == 0 and subscriptions == 0, "applied or subscribed with nothing saved")
check(haseen.monitor_settings ~= nil, "the module is reachable as haseen.monitor_settings")
'

    use laptop-dock
    haseen hardware monitor set DP-1 --scale 1.25 --position 1536x0 >/dev/null
    lua_case "the saved settings follow the monitor to another connector" '
monitor("eDP-1", "BOE 0x07DB", { width = 1920, height = 1200, scale = 1.25 })
monitor("DP-7", "Samsung Electric Company LC34G55T H4ZR", { width = 3440, height = 1440 })
load_config(os.getenv("TOGGLE"))
local r = rule_for("DP-7")
check(r and r.scale == 1.25 and r.position == "1536x0" and r.mode == "3440x1440@165" and r.transform == 0, "DP-7 did not get the saved settings")
check(rule_for("DP-1") == nil, "a rule for the old connector")
check(rule_for("eDP-1") == nil, "a rule for a monitor nothing was saved for")
check(handlers["monitor.added"] and handlers["hyprland.start"], "the events are not subscribed")
'
    lua_case "a monitor plugged in later gets its own, once" '
monitor("eDP-1", "BOE 0x07DB", { width = 1920, height = 1200, scale = 1.25 })
load_config(os.getenv("TOGGLE"))
check(#calls == 0, "applied to a monitor nothing was saved for")
local m = monitor("DP-3", "Samsung Electric Company LC34G55T H4ZR", { width = 3440, height = 1440 })
handlers["monitor.added"]({ name = "DP-3" })
check(rule_for("DP-3") and rule_for("DP-3").scale == 1.25, "the arriving monitor was not set")
calls = {}
m.scale, m.x, m.y, m.refresh_rate = 1.25, 1536, 0, 164.999
handlers["monitor.added"]({ name = "DP-3" })
check(#calls == 0, "a monitor already running as saved was set again")
'
    mkdir -p "$XDG_CONFIG_HOME/hypr"
    printf 'hl.monitor({ output = "desc:Samsung Electric Company LC34G55T H4ZR", scale = 2 })\n' >"$XDG_CONFIG_HOME/hypr/monitors.lua"
    lua_case "a monitor the user's monitors.lua names is left to it when it arrives" '
load_config(os.getenv("TOGGLE"))
monitor("DP-3", "Samsung Electric Company LC34G55T H4ZR", { width = 3440, height = 1440 })
handlers["monitor.added"]({ name = "DP-3" })
check(#calls == 0, "set over the user rule")
'
    printf "hl.monitor({ output = 'DP-3', scale = 2 })\n" >"$XDG_CONFIG_HOME/hypr/monitors.lua"
    lua_case "a connector the user's monitors.lua names in single quotes is left to it too" '
load_config(os.getenv("TOGGLE"))
monitor("DP-3", "Samsung Electric Company LC34G55T H4ZR", { width = 3440, height = 1440 })
handlers["monitor.added"]({ name = "DP-3" })
check(#calls == 0, "set over a single-quoted user rule")
'
    rm -f "$XDG_CONFIG_HOME/hypr/monitors.lua"
    forget

    use identical-pair
    haseen hardware monitor set DP-2 --scale 1.25 --position 1920x0 >/dev/null
    lua_case "of an identical pair only the second is set" '
monitor("DP-1", "Dell Inc. DELL P2422H")
monitor("DP-2", "Dell Inc. DELL P2422H", { x = 1920 })
load_config(os.getenv("TOGGLE"))
check(rule_for("DP-2") and rule_for("DP-2").scale == 1.25, "DP-2 not set")
check(rule_for("DP-1") == nil, "DP-1 got its twin s settings")
'
    lua_case "a mirrored monitor is left alone" '
monitor("DP-1", "Dell Inc. DELL P2422H")
monitor("DP-2", "Dell Inc. DELL P2422H", { is_mirror = true })
load_config(os.getenv("TOGGLE"))
check(#calls == 0, "set a mirror")
'
    forget
    lua_case "init.lua loads the module after monitor-workspaces" '
local text = io.open(os.getenv("HASEEN_PATH") .. "/default/hypr/init.lua"):read("a")
local a = text:find("\"monitor-workspaces\", \"monitor-settings\"", 1, true)
check(a, "init.lua does not load monitor-settings right after monitor-workspaces")
'
fi

# --- Model.js under the Qt JS engine ----------------------------------------------------------------
if [[ -x $QML_BIN ]]; then
    harness="$SANDBOX/harness"
    mkdir -p "$harness"
    cat >"$harness/Harness.qml" <<EOF
import QtQuick
import "file://$PLUGIN/Model.js" as M
Item {
    function out(k, v) { console.warn("RESULT " + k + " " + JSON.stringify(v)); }
    Component.onCompleted: {
        const A = {name: "A", x: 0, y: 0, w: 1920, h: 1080}, B = {name: "B", x: 1920, y: 0, w: 1280, h: 720};
        out("dropSide", M.dropDisplay([A, B], "B", 1930, 400, 40));
        out("dropCentre", M.dropDisplay([A, B], "B", 1920, 170, 40));
        out("dropBelow", M.dropDisplay([A, B], "B", 300, 1100, 40));
        out("dropLeft", M.dropDisplay([A, B], "B", -1300, 0, 40));
        out("dropNone", [M.dropDisplay([A], "A", 0, 0, 8), M.dropDisplay([A, B], "nosuch", 0, 0, 8)]);
        out("place", [M.placeDisplay([A, B], "B", "above"), M.placeDisplay([A, B], "B", "left")]);
        out("same", [M.sameLayout([A, B], [B, A]), M.sameLayout([A, B], [A, {name: "B", x: 0, y: 1080}])]);
        out("args", M.layoutArgs([{name: "DP-1", x: 0, y: 0}, {name: "eDP-1", x: 3440.4, y: 120}]));
        out("rect", [M.logicalRect({name: "D", x: 5, y: 6, width: 3840, height: 2160, scale: 1.5, transform: 1}), M.rects([{name: "M", width: 10, height: 10, scale: 1, mirrorOf: "eDP-1"}, {name: "O", width: 10, height: 10, scale: 1, disabled: true}])]);
        out("labels", ["7680x4320", "6016x3384", "5120x2880", "5120x2160", "3840x2160", "3440x1440", "1920x1080", "junk"].map(M.resolutionLabel));
        out("resolutions", [M.resolutionOptions(["3840x2160@60.00Hz", "2560x1440@144.00Hz", "1920x1080@60.00Hz", "1280x720@60.00Hz", "1920x1200@60.00Hz"], 3840, 2160), M.resolutionOptions(["3440x1440@165.00Hz", "2560x1440@59.95Hz"], 2560, 1440)]);
        out("refresh", [M.refreshOptions(["2560x1440@59.95Hz", "2560x1440@60.00Hz", "2560x1440@143.97Hz", "2560x1440@120.00Hz", "1920x1080@240.00Hz"], 2560, 1440), M.refreshOptions(["1920x1080@60.00Hz", "1920x1080@50.00Hz"], 1920, 1080)]);
        out("specs", [M.specs({width: 1920, height: 1200, refreshRate: 60.001, physicalWidth: 300, physicalHeight: 190}), M.specs({width: 1920, height: 1080, refreshRate: 60, physicalWidth: 160, physicalHeight: 90})]);
        const devices = M.parseBrightness("intel_backlight\tbacklight\t50\t24000\t48000\tIntel\t/x\nkbd\tkeyboard\t50\t1\t2\tKbd\t/y\nddc:DP-1\tddc\t40\t40\t100\tLG\t-\nbad\tddc\tx");
        out("brightness", [devices.length, M.brightnessFor({name: "eDP-1", internal: true}, devices), M.brightnessFor({name: "DP-1", internal: false}, devices), M.brightnessFor({name: "DP-2", internal: false}, devices)]);
        Qt.quit();
    }
}
EOF
    qml_out="$(cd "$harness" && QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 timeout 30 "$QML_BIN" Harness.qml 2>&1 | sed -n 's/^.*RESULT //p')"
    r() { sed -n "s/^$1 //p" <<<"$qml_out"; }
    assert_eq "map: a drop beside lands against the side, nearest the drop" '[{"name":"A","x":0,"y":0,"w":1920,"h":1080},{"name":"B","x":1920,"y":360,"w":1280,"h":720}]' "$(r dropSide)"
    assert_eq "map: within the snap it takes the neighbour's centre" '[{"name":"A","x":0,"y":0,"w":1920,"h":1080},{"name":"B","x":1920,"y":180,"w":1280,"h":720}]' "$(r dropCentre)"
    assert_eq "map: a drop under lands below, snapped to the start" '[{"name":"A","x":0,"y":0,"w":1920,"h":1080},{"name":"B","x":320,"y":1080,"w":1280,"h":720}]' "$(r dropBelow)"
    assert_eq "map: a drop on the left normalizes the layout to 0x0" '[{"name":"A","x":1280,"y":0,"w":1920,"h":1080},{"name":"B","x":0,"y":0,"w":1280,"h":720}]' "$(r dropLeft)"
    assert_eq "map: nothing to place against, or no such monitor" '[null,null]' "$(r dropNone)"
    assert_eq "map: placed above or left of the rest, centred" '[[{"name":"A","x":0,"y":720,"w":1920,"h":1080},{"name":"B","x":320,"y":0,"w":1280,"h":720}],[{"name":"A","x":1280,"y":0,"w":1920,"h":1080},{"name":"B","x":0,"y":180,"w":1280,"h":720}]]' "$(r place)"
    assert_eq "map: the same layout in any order" '[true,false]' "$(r same)"
    assert_eq "map: the layout command's arguments" '["DP-1=0x0","eDP-1=3440x120"]' "$(r args)"
    assert_eq "map: a scaled, turned footprint; mirrors and disabled stay off the map" '[{"name":"D","x":5,"y":6,"w":1440,"h":2560},[]]' "$(r rect)"
    assert_eq "rows: resolution labels, 5K2K included (#20026)" '["8K","6K","5K","5K2K","4K","1440p","1080p","junk"]' "$(r labels)"
    assert_eq "rows: same-shape resolutions down to 1080p, the current one always" '[["1920x1080","2560x1440","3840x2160"],["2560x1440","3440x1440"]]' "$(r resolutions)"
    assert_eq "rows: whole refresh rates from 60 up, only when one is faster" '[[{"label":"60 Hz","rate":60},{"label":"120 Hz","rate":120},{"label":"144 Hz","rate":143.97}],[]]' "$(r refresh)"
    assert_eq "rows: the specs line, density only when the EDID size fits" '["1920×1200 · 60 Hz · 161 ppi","1920×1080 · 60 Hz · 305 ppi"]' "$(r specs)"
    assert_eq "brightness: the panel's backlight, a monitor's DDC, none" '[2,{"id":"intel_backlight","kind":"backlight","percent":50},{"id":"ddc:DP-1","kind":"ddc","percent":40},null]' "$(r brightness)"
else
    echo "  skip: $QML_BIN not installed, Model.js not exercised" >&2
fi

# --- the panel in the real engine ------------------------------------------------------------------------
if [[ ! -x $QS_BIN ]] || ! command -v dbus-run-session >/dev/null; then
    echo "  skip: qs or dbus-run-session missing; panel scenario not run" >&2
else
    use laptop-dock
    root="$SANDBOX/root"
    mkdir -p "$root/sys/class/backlight/intel_backlight"
    printf '48000\n' >"$root/sys/class/backlight/intel_backlight/max_brightness"
    printf '24000\n' >"$root/sys/class/backlight/intel_backlight/brightness"
    printf '24000\n' >"$root/sys/class/backlight/intel_backlight/actual_brightness"
    export HASEEN_SYSROOT="$root"
    stub brightnessctl "echo \"brightnessctl \$*\" >>'$LOG'"
    harness="$SANDBOX/shell"
    mkdir -p "$harness"
    for module in Haseen Compat Ui Commons plugins; do
        ln -s "$HASEEN_PATH/shell/$module" "$harness/$module"
    done
    cat >"$harness/shell.qml" <<'QML'
import QtQuick
import Quickshell
import "plugins/haseen.monitor-settings" as P
import "plugins/haseen.monitor-settings/Model.js" as M
ShellRoot {
    id: shell

    property var first: null

    P.Panel {
        id: panel

        pluginId: "haseen.monitor-settings"
        settings: ({ debugIpc: true })
    }

    Timer {
        interval: 2500
        running: true
        onTriggered: {
            const before = panel.shown ? panel.shown.name : "";
            const device = M.brightnessFor(panel.shown, panel.devices);
            panel.selectedName = "DP-1";
            shell.first = {
                before: before,
                device: device,
                shown: panel.shown.name,
                identity: panel.shown.identity,
                resolutions: M.resolutionOptions(panel.shown.modes, panel.shown.width, panel.shown.height).map(M.resolutionLabel),
                rates: M.refreshOptions(panel.shown.modes, panel.shown.width, panel.shown.height).map(r => r.rate)
            };
            panel.setBrightness("intel_backlight", 30);
            panel.arrange(M.dropDisplay(M.rects(panel.monitors), "DP-1", -3440, 0, 0));
            later.running = true;
        }
    }

    Timer {
        id: later

        interval: 2500
        onTriggered: {
            console.warn("RESULT " + JSON.stringify({ first: shell.first, sent: panel.sent, error: panel.error }));
            Qt.quit();
        }
    }
}
QML
    capture env QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness"
    if [[ $STATUS == 0 ]]; then _pass; else _fail "panel: harness completes in the real engine (exit $STATUS)" "$(tail -n 20 <<<"$OUTPUT")"; fi
    assert_not_contains "panel: no QML warnings from the plugin" "$OUTPUT" "haseen.monitor-settings/"
    RESULT="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | head -1)"
    assert_eq "panel: each open starts on the focused monitor" '"eDP-1"' "$(jq -c .first.before <<<"$RESULT")"
    assert_eq "panel: the built-in panel's brightness is its backlight" '{"id":"intel_backlight","kind":"backlight","percent":50}' "$(jq -c .first.device <<<"$RESULT")"
    assert_eq "panel: one monitor at a time, the one picked" '"DP-1"' "$(jq -c .first.shown <<<"$RESULT")"
    assert_eq "panel: it knows the monitor by identity" '"Samsung Electric Company LC34G55T H4ZR"' "$(jq -c .first.identity <<<"$RESULT")"
    assert_eq "panel: its resolutions and refresh rates" '[["1440p"],[99.98,165]]' "$(jq -c '[.first.resolutions, .first.rates]' <<<"$RESULT")"
    assert_eq "panel: brightness and the map's drop go through haseen" '["brightness set intel_backlight 30%","hardware monitor layout eDP-1=3440x0 DP-1=0x0"]' "$(jq -c .sent <<<"$RESULT")"
    assert_contains "panel: the backlight was written" "$(cat "$LOG")" "brightnessctl"
    assert_contains "panel: the layout applied in one eval" "$(cat "$LOG")" 'hyprctl eval hl.monitor({ output = "eDP-1", mode = "1920x1200@60", position = "3440x0", scale = 1.25, transform = 0 }) hl.monitor({ output = "DP-1", mode = "3440x1440@165", position = "0x0", scale = 1, transform = 0 })'
    assert_eq "panel: no error" '""' "$(jq -c .error <<<"$RESULT")"
    unset HASEEN_SYSROOT
fi
