# shellcheck shell=bash
# haseen:covers bin/haseen-gestures-apply bin/haseen-hw-{apply,match} bin/haseen-plugin-validate
# haseen:covers bin/haseen-toggle-default-gestures
# haseen:covers share/haseen/VERSION share/haseen/default/shell.json share/haseen/hardware/**
# haseen:covers share/haseen/lib/{gestures,hardware,ledger}.sh share/haseen/shell/Compat/**
# haseen:covers share/haseen/shell/Haseen/**
# haseen:covers share/haseen/shell/{Common,Commons,Modules,Services,Ui,Widgets}
# haseen:covers share/haseen/shell/lib/plugin.sh share/haseen/shell/plugin.schema.json
# haseen:covers share/haseen/shell/plugins/haseen.gestures/**
# haseen:covers share/haseen/shell/plugins/*/manifest.json
# haseen:covers tests/fixtures/{hw-desktop,hw-touchpad-laptop,hw-vm-guest}/**
# haseen:covers tools/smoke-session.conf
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Touchpad gestures (haseen.gestures, ported from omagesture): the Lua the
# defaults and a changed mapping render to, what `haseen gestures apply`
# writes and reloads (once, and nothing on a dry run), the notice when
# gestures go off or come back, the `gestures` hardware quirk on a touchpad
# laptop and a desktop, and the plugin itself — manifest, panel catalogue
# against the CLI, and the panel and widget in the real engine (a right click
# opens the panel and switches nothing off). Omarchy 4.6's default gestures
# (plan 215): off by default, what `haseen toggle default-gestures` renders,
# the slots the user set and the user's own hl.gesture files left alone, and
# what each of its gestures does when Hyprland fires it (a stub `hl`).

PLUGIN="$HASEEN_PATH/shell/plugins/haseen.gestures"
QS_BIN=${QS_BIN:-/usr/bin/qs}
# A live session's Hyprland must never be reloaded from a test.
unset HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY

sandbox gestures
TOGGLE="$XDG_STATE_HOME/haseen/toggles/hypr/gestures.lua"
FLAG="$XDG_STATE_HOME/haseen/flags/gestures"
CFG="$XDG_CONFIG_HOME/haseen/shell.json"
gesture_lines() { grep -c '^hl.gesture' <<<"$1" || true; }

# --- the defaults are the owner's Omarchy mapping -----------------------------
capture haseen gestures apply --print
assert_status "print renders" 0 "$STATUS"
default_lua="$OUTPUT"
assert_contains "three fingers sideways switch workspaces" "$OUTPUT" 'hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })'
assert_contains "four fingers sideways resize" "$OUTPUT" 'hl.gesture({ fingers = 4, direction = "horizontal", action = haseen_gesture_resize("x") })'
assert_contains "four fingers up and down resize" "$OUTPUT" 'hl.gesture({ fingers = 4, direction = "vertical", action = haseen_gesture_resize("y") })'
assert_eq "nothing else is mapped (three fingers up/down stay free)" 3 "$(gesture_lines "$OUTPUT")"
assert_contains "natural scroll and two-finger right click" "$OUTPUT" "touchpad = { natural_scroll = true, clickfinger_behavior = true, drag_3fg = 0 }"
assert_contains "the swipe reaches empty workspaces" "$OUTPUT" "workspace_swipe_use_r = true, workspace_swipe_forever = false"
assert_contains "three-finger click-drag moves the window" "$OUTPUT" 'hl.bind("mouse:274", hl.dsp.window.drag(), { mouse = true'
assert_not_contains "nothing calls Omarchy" "$OUTPUT" "omarchy"
assert_eq "print writes nothing" "" "$(compgen -G "$XDG_STATE_HOME/haseen/*" || true)"

# --- a changed mapping ------------------------------------------------------
mkdir -p "$(dirname "$CFG")"
cat >"$CFG" <<'JSON'
{"bar":{"right":["haseen.clock"]},"plugins":{"haseen.gestures":{"settings":{
  "g3Up":"menu","g3Down":"special","g4Left":"close_window","g2PinchIn":"zoom","g2PinchOut":"zoom",
  "middleButton":"screenshot","naturalScroll":false,"clickMethod":"buttonareas","swipeRange":"existing"}}}}
JSON
capture haseen gestures apply --print
# shellcheck disable=SC2034 # read through ${!lua_var} in the Hyprland check
changed_lua="$OUTPUT"
assert_contains "three fingers up opens haseen's menu, once per swipe" "$OUTPUT" 'direction = "up", action = haseen_gesture_once(40, function() hl.dispatch(hl.dsp.exec_cmd("haseen menu")) end)'
assert_contains "the once helper is defined" "$OUTPUT" "local function haseen_gesture_once(threshold, run)"
assert_contains "three fingers down toggles haseen's scratchpad" "$OUTPUT" 'direction = "down", action = "special", workspace_name = "scratchpad"'
assert_contains "different halves stay separate: left closes" "$OUTPUT" 'hl.gesture({ fingers = 4, direction = "left", action = "close" })'
assert_contains "and right still resizes" "$OUTPUT" 'hl.gesture({ fingers = 4, direction = "right", action = haseen_gesture_resize("x") })'
assert_contains "matching pinch halves collapse into one axis" "$OUTPUT" 'hl.gesture({ fingers = 2, direction = "pinch", action = "cursorZoom", zoom_level = 2 })'
assert_contains "middle click takes a haseen screenshot" "$OUTPUT" 'hl.dsp.exec_cmd("haseen capture screenshot region")'
assert_contains "scroll and click follow the settings" "$OUTPUT" "natural_scroll = false, clickfinger_behavior = false"
assert_contains "the swipe walks open workspaces only" "$OUTPUT" "workspace_swipe_use_r = false"
assert_not_contains "no drag bind without move" "$OUTPUT" "hl.dsp.window.drag()"

# An Omarchy value haseen does not carry (upstream's no-op "paste") or a
# hand-edited value falls back to the default instead of reaching the Lua.
cat >"$CFG" <<'JSON'
{"plugins":{"haseen.gestures":{"settings":{"middleButton":"paste","g3Up":"workspace\" }) os.execute(\"x"}}}}
JSON
capture haseen gestures apply --print
assert_contains "an unsupported value is named" "$OUTPUT" 'ignoring unsupported setting middleButton="paste"'
assert_contains "and falls back to the default" "$OUTPUT" "hl.dsp.window.drag()"
assert_not_contains "a hostile value never reaches the Lua" "$(haseen gestures apply --print 2>/dev/null)" "os.execute"

cat >"$CFG" <<'JSON'
{"plugins":{"haseen.gestures":{"settings":{"enabled":false}}}}
JSON
capture haseen gestures apply --print
assert_eq "gestures off: no gesture at all" 0 "$(gesture_lines "$OUTPUT")"
assert_contains "gestures off: the touchpad tuning still applies" "$OUTPUT" "touchpad = { natural_scroll = true"

cat >"$CFG" <<'JSON'
{"plugins":{"haseen.gestures":{"settings":{"drag":"threefinger"}}}}
JSON
capture haseen gestures apply --print
assert_contains "three-finger drag yields to mapped three-finger swipes" "$OUTPUT" "drag_3fg = 0"
assert_contains "and says why" "$OUTPUT" "three-finger drag dropped"
cat >"$CFG" <<'JSON'
{"plugins":{"haseen.gestures":{"settings":{"drag":"threefinger","g3Left":"none","g3Right":"none"}}}}
JSON
capture haseen gestures apply --print
assert_contains "with three fingers free the drag is on" "$OUTPUT" "drag_3fg = 1"
rm -f "$CFG"

# --- Omarchy 4.6's default gestures (plan 215) --------------------------------
# Omarchy's set (default/hypr/gestures.lua@v4.6.0-rc2) in haseen's actions.
assert_not_contains "Omarchy's set is off by default" "$default_lua" "Omarchy's default gestures"
cat >"$CFG" <<'JSON'
{"plugins":{"haseen.gestures":{"settings":{"defaultGestures":true}}}}
JSON
capture haseen gestures apply --print
assert_status "the set renders" 0 "$STATUS"
# shellcheck disable=SC2034 # read through ${!lua_var} in the Hyprland check
omarchy_lua="$OUTPUT"
assert_contains "the file says the set is on" "$OUTPUT" "follows Omarchy 4.6's set"
assert_contains "three fingers sideways switch workspaces" "$OUTPUT" 'hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })'
assert_contains "three fingers up open the console" "$OUTPUT" 'hl.gesture({ fingers = 3, direction = "up", action = haseen_gesture_once(40, haseen_gesture_console) })'
assert_contains "whose closure is built once, not per swipe" "$OUTPUT" '    haseen_gesture_console_run = haseen.console.toggle()'
assert_contains "three fingers down open haseen's menu" "$OUTPUT" 'hl.gesture({ fingers = 3, direction = "down", action = haseen_gesture_once(40, function() hl.dispatch(hl.dsp.exec_cmd("haseen menu")) end) })'
assert_contains "four fingers left take the window back a workspace" "$OUTPUT" 'hl.gesture({ fingers = 4, direction = "left", action = haseen_gesture_once(40, function() hl.dispatch(hl.dsp.window.move({ workspace = "r-1" })) end) })'
assert_contains "four fingers right take it on" "$OUTPUT" 'hl.gesture({ fingers = 4, direction = "right", action = haseen_gesture_once(40, function() hl.dispatch(hl.dsp.window.move({ workspace = "r+1" })) end) })'
assert_contains "four fingers down make it fullscreen" "$OUTPUT" 'hl.gesture({ fingers = 4, direction = "down", action = "fullscreen" })'
assert_eq "nothing else is mapped (four fingers up, pinches)" 6 "$(gesture_lines "$OUTPUT")"
assert_not_contains "haseen's resize defaults give way" "$OUTPUT" "haseen_gesture_resize("
assert_not_contains "nothing calls Omarchy" "$OUTPUT" "omarchy"

cat >"$CFG" <<'JSON'
{"plugins":{"haseen.gestures":{"settings":{"defaultGestures":true,"g4Up":"resize_window","g3Up":"none","g4Left":"send_window","g4Right":"send_window"}}}}
JSON
capture haseen gestures apply --print
assert_contains "a slot the user set keeps its action" "$OUTPUT" 'hl.gesture({ fingers = 4, direction = "up", action = haseen_gesture_resize("y") })'
assert_not_contains "even when it is none" "$OUTPUT" 'direction = "up", action = haseen_gesture_once'
assert_contains "two send_window halves stay apart (the axis has no sign)" "$OUTPUT" 'fingers = 4, direction = "left", action = haseen_gesture_once'
assert_not_contains "and never collapse" "$OUTPUT" 'fingers = 4, direction = "horizontal"'
cat >"$CFG" <<'JSON'
{"plugins":{"haseen.gestures":{"settings":{"defaultGestures":true,"enabled":false}}}}
JSON
capture haseen gestures apply --print
assert_eq "gestures off maps none of the set" 0 "$(gesture_lines "$OUTPUT")"
cat >"$CFG" <<'JSON'
{"plugins":{"haseen.gestures":{"settings":{"defaultGestures":true,"drag":"fourfinger","g4Left":"none","g4Right":"none","g4Down":"none"}}}}
JSON
capture haseen gestures apply --print
assert_contains "with four fingers free the drag is on under the set" "$OUTPUT" "drag_3fg = 2"

# A gesture of the user's own leaves the set out, as Omarchy's migration does
# (migrations/1793179949.sh@v4.6.0-rc2): haseen's file loads first, and
# Hyprland would refuse the user's gesture on a direction the set took.
echo '{"plugins":{"haseen.gestures":{"settings":{"defaultGestures":true}}}}' >"$CFG"
mkdir -p "$XDG_CONFIG_HOME/hypr/conf.d"
printf -- '-- hl.gesture({ fingers = 3, direction = "up", action = "close" })\n' >"$XDG_CONFIG_HOME/hypr/hyprland.lua"
capture haseen gestures apply --print
assert_contains "a commented-out gesture is not the user's own" "$OUTPUT" "follows Omarchy 4.6's set"
# Valid Lua that registers a gesture without starting a line with
# `hl.gesture(` holds the set out too (review of pull request #171).
form_n=0
for form in 'hl.gesture{ fingers = 3, direction = "up", action = "close" }' \
    'if true then hl.gesture({ fingers = 3, direction = "up", action = "close" }) end' \
    'local x = 1; hl.gesture({ fingers = 3, direction = "up", action = "close" })' \
    'local g = hl.gesture' 'hl["gesture"]({ fingers = 3, direction = "up", action = "close" })'; do
    form_n=$((form_n + 1))
    printf '%s\n' "$form" >"$XDG_CONFIG_HOME/hypr/conf.d/form.lua"
    capture haseen gestures apply --print
    assert_contains "a gesture registered as form $form_n holds the set out" "$OUTPUT" "conf.d/form.lua registers its own gestures"
done
rm -f "$XDG_CONFIG_HOME/hypr/conf.d/form.lua"
printf 'hl.gestures_note = 1\n' >"$XDG_CONFIG_HOME/hypr/conf.d/form.lua"
capture haseen gestures apply --print
assert_contains "a name that only starts with gesture does not" "$OUTPUT" "follows Omarchy 4.6's set"
rm -f "$XDG_CONFIG_HOME/hypr/conf.d/form.lua"
printf '  hl.gesture({ fingers = 3, direction = "up", action = "close" })\n' >"$XDG_CONFIG_HOME/hypr/conf.d/input.lua"
user_sum="$(find "$XDG_CONFIG_HOME/hypr" -type f -exec sha256sum {} + | sort)"
capture haseen gestures apply --print
# shellcheck disable=SC2034 # read through ${!lua_var} in the Hyprland check
held_lua="$OUTPUT"
assert_contains "a gesture in any ~/.config/hypr file is named" "$OUTPUT" "conf.d/input.lua registers its own gestures"
assert_contains "and the file says why the set is out" "$OUTPUT" "Omarchy's default gestures (haseen toggle default-gestures) are"
assert_eq "haseen's own mapping stands in" "$(grep '^hl.gesture' <<<"$default_lua")" "$(grep '^hl.gesture' <<<"$OUTPUT")"
assert_eq "the user's files are only read" "$user_sum" "$(find "$XDG_CONFIG_HOME/hypr" -type f -exec sha256sum {} + | sort)"
rm -rf "$XDG_CONFIG_HOME/hypr" "$CFG"

# Every rendering is Lua that parses.
if command -v luac >/dev/null; then
    mkdir -p "$SANDBOX/luac"
    for name in default changed omarchy held; do
        lua_var="${name}_lua"
        grep -v '^Warning: ' <<<"${!lua_var}" >"$SANDBOX/luac/$name.lua"
        assert_eq "luac parses the $name mapping" 0 "$(luac -p "$SANDBOX/luac/$name.lua" >/dev/null 2>&1; echo $?)"
    done
else
    echo "  skip: luac not installed" >&2
fi

# What each gesture of the set does when Hyprland fires it: a stub `hl`
# records the registrations and the dispatches, and each table action gets a
# start and several updates, as a swipe sends them.
if command -v lua >/dev/null; then
    printf '%s\n' "$omarchy_lua" >"$SANDBOX/omarchy.lua"
    cat >"$SANDBOX/fire.lua" <<'LUA'
local gestures, out = {}, {}
local function log(s) out[#out + 1] = s end
hl = {
  config = function() end,
  bind = function() end,
  gesture = function(spec) gestures[#gestures + 1] = spec end,
  dispatch = function(d) log(d) end,
  dsp = {
    exec_cmd = function(c) return "exec " .. c end,
    window = {
      move = function(t) return "move " .. t.workspace end,
      drag = function() return "drag" end,
      resize = function() return "resize" end,
    },
  },
}
haseen = { console = { toggle = function() return function() log("console") end end } }
dofile(arg[1])
for _, g in ipairs(gestures) do
  local name = g.fingers .. " " .. g.direction
  if type(g.action) == "table" then
    out = {}
    g.action.start({ delta = { x = -30, y = 0 } })
    for _ = 1, 5 do g.action.update({ delta = { x = -30, y = 0 } }) end
    g.action.finish()
    print(name .. ": " .. table.concat(out, ","))
  else
    print(name .. ": " .. tostring(g.action))
  end
end
LUA
    capture lua "$SANDBOX/fire.lua" "$SANDBOX/omarchy.lua"
    assert_status "the set runs under a stub Hyprland" 0 "$STATUS"
    assert_eq "each gesture does its one thing, once per swipe" "3 horizontal: workspace
3 up: console
3 down: exec haseen menu
4 left: move r-1
4 right: move r+1
4 down: fullscreen" "$OUTPUT"
else
    echo "  skip: lua not installed; the set is not fired" >&2
fi

# The panel's copy of the set is the renderer's.
js_set="$(awk '/^var OMARCHY_46 = \{/ { on = 1; next } on && /^\};/ { exit } on' "$PLUGIN/Model.js" |
    sed -n 's/^ *\(g[234][A-Za-z]*\): "\([a-z_]*\)",\{0,1\}$/"\1":"\2"/p' | paste -sd, -)"
assert_eq "Model.js OMARCHY_46 matches lib/gestures.sh" \
    "$(jq -cS . <<<"$(source "$HASEEN_PATH/lib/gestures.sh" && printf '%s' "$GESTURES_OMARCHY46")")" \
    "$(jq -cS . <<<"{$js_set}")"

# --- the generated Lua is valid Hyprland config ------------------------------
if command -v Hyprland >/dev/null; then
    mkdir -p "$SANDBOX/verify" "$SANDBOX/run"
    chmod 700 "$SANDBOX/run"
    for name in default changed omarchy; do
        lua_var="${name}_lua"
        printf '%s\n' "${!lua_var}" >"$SANDBOX/verify/$name.lua"
        printf 'dofile("%s")\n' "$SANDBOX/verify/$name.lua" >"$SANDBOX/verify/$name-main.lua"
        capture env XDG_RUNTIME_DIR="$SANDBOX/run" timeout 30 Hyprland --verify-config -c "$SANDBOX/verify/$name-main.lua"
        assert_contains "Hyprland accepts the $name mapping" "$OUTPUT" "config ok"
    done
else
    echo "  skip: Hyprland not installed; --verify-config not run" >&2
fi

# --- apply: dry-run pure, writes once, reloads once ---------------------------
stub hyprctl "echo \"hyprctl \$*\" >>\"$SANDBOX/hyprctl.log\""
capture haseen gestures apply --dry-run
assert_dry_pure "apply" "$OUTPUT"
assert_contains "the dry run shows the file" "$OUTPUT" "DRYRUN: write $TOGGLE"
assert_eq "the dry run writes nothing" "" "$(compgen -G "$XDG_STATE_HOME/haseen/*" || true)"

capture haseen gestures apply --set '{"g3Up":"menu"}' --dry-run
assert_dry_pure "apply --set" "$OUTPUT"
assert_contains "the dry run shows the settings it would save" "$OUTPUT" '"g3Up": "menu"'
assert_contains "and renders them" "$OUTPUT" 'haseen menu'
assert_eq "--set --dry-run writes no shell.json" "" "$(compgen -G "$XDG_CONFIG_HOME/haseen/*" || true)"

export HYPRLAND_INSTANCE_SIGNATURE=test
capture haseen gestures apply
assert_status "apply" 0 "$STATUS"
assert_eq "the file holds the default mapping" "$default_lua" "$(cat "$TOGGLE")"
assert_eq "Hyprland reloads once" "hyprctl reload" "$(cat "$SANDBOX/hyprctl.log")"
capture haseen gestures apply
assert_contains "a second apply is a no-op" "$OUTPUT" "already current"
assert_eq "and does not reload again" 1 "$(grep -c reload "$SANDBOX/hyprctl.log")"

mkdir -p "$(dirname "$CFG")"
echo '{"bar":{"position":"bottom"},"plugins":{"haseen.gestures":{"settings":{"g4Up":"none"}}}}' >"$CFG"
capture haseen gestures apply --set '{"g3Up":"menu","g3Down":"menu"}'
assert_status "apply --set" 0 "$STATUS"
assert_eq "the setting is saved" "menu" "$(jq -r '.plugins["haseen.gestures"].settings.g3Up' "$CFG")"
assert_eq "earlier settings survive" "none" "$(jq -r '.plugins["haseen.gestures"].settings.g4Up' "$CFG")"
assert_eq "unrelated config survives" "bottom" "$(jq -r .bar.position "$CFG")"
assert_contains "the file follows" "$(cat "$TOGGLE")" 'fingers = 3, direction = "vertical", action = haseen_gesture_once'
assert_contains "and so does the split axis" "$(cat "$TOGGLE")" 'fingers = 4, direction = "down", action = haseen_gesture_resize("y")'
assert_eq "a change reloads" 2 "$(grep -c reload "$SANDBOX/hyprctl.log")"
capture haseen gestures apply --set '{"g3Up":"menu","g3Down":"menu"}'
assert_contains "the same --set again changes nothing" "$OUTPUT" "already current"
assert_eq "and does not reload" 2 "$(grep -c reload "$SANDBOX/hyprctl.log")"

before="$(cat "$CFG")"
for bad in '{"g3Up":"bogus"}' '{"g9Left":"workspace"}' '{"enabled":"yes"}' '["g3Up"]' '{"middleButton":"paste"}'; do
    capture haseen gestures apply --set "$bad"
    assert_status "--set refuses $bad" 1 "$STATUS"
done
assert_eq "a refused --set leaves shell.json alone" "$before" "$(cat "$CFG")"

# --- switching gestures off is never silent -----------------------------------
# On io a stray two-finger tap (a right click under clickfinger) switched
# every swipe off with nothing said. Whatever turns them off now says so and
# names the way back; turning them on again says so too.
NOTIFY_LOG="$SANDBOX/notify.log"
stub notify-send "printf '%s|' \"\$@\" >>\"$NOTIFY_LOG\"; echo >>\"$NOTIFY_LOG\""
notices() { if [[ -e $NOTIFY_LOG ]]; then wc -l <"$NOTIFY_LOG"; else echo 0; fi; }
capture haseen gestures apply --set '{"enabled":false}' --dry-run
assert_dry_pure "apply --set enabled=false" "$OUTPUT"
assert_contains "the dry run shows the notice" "$OUTPUT" "DRYRUN: notify-send -a haseen Touchpad gestures off"
assert_eq "and sends none" 0 "$(notices)"
capture haseen gestures apply --set '{"enabled":false}'
assert_status "switching gestures off" 0 "$STATUS"
assert_eq "off: the file maps no gesture" 0 "$(gesture_lines "$(cat "$TOGGLE")")"
assert_eq "off: one notification" 1 "$(notices)"
assert_contains "it says gestures are off" "$(cat "$NOTIFY_LOG")" "-a|haseen|Touchpad gestures off|"
assert_contains "and names the way back" "$(cat "$NOTIFY_LOG")" "haseen gestures apply --set '{\"enabled\":true}'"
assert_contains "the terminal is told too" "$OUTPUT" "Touchpad gestures off."
capture haseen gestures apply --set '{"naturalScroll":false}'
assert_contains "a change while off is written" "$(cat "$TOGGLE")" "natural_scroll = false"
assert_eq "but says nothing new" 1 "$(notices)"
capture haseen gestures apply --set '{"enabled":true,"naturalScroll":true}'
assert_contains "back on: the swipes are mapped again" "$(cat "$TOGGLE")" 'hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })'
assert_eq "and that is said" "Touchpad gestures on" "$(tail -n 1 "$NOTIFY_LOG" | cut -d'|' -f3)"
capture haseen gestures apply --set '{"enabled":true}'
assert_eq "an apply that changes nothing says nothing" 2 "$(notices)"
unset HYPRLAND_INSTANCE_SIGNATURE

# --- coexistence with the Omarchy original -----------------------------------
echo '{"bar":{"right":["io.github.heroesofcode.omagesture"]}}' >"$CFG"
capture haseen gestures apply --dry-run
assert_contains "the Omarchy copy in the bar is flagged" "$OUTPUT" "io.github.heroesofcode.omagesture is also in the bar"
rm -f "$CFG"
mkdir -p "$XDG_CONFIG_HOME/hypr"
printf -- '-- omagesture:begin (managed)\npcall(require, "hypr.omagesture")\n-- omagesture:end\n' >"$XDG_CONFIG_HOME/hypr/hyprland.lua"
capture haseen gestures apply --dry-run
assert_contains "an omagesture require block is flagged" "$OUTPUT" "omagesture:begin block"
rm -rf "$XDG_CONFIG_HOME/hypr"

# --- haseen toggle default-gestures (plan 215) --------------------------------
sandbox gestures-toggle
TOGGLE="$XDG_STATE_HOME/haseen/toggles/hypr/gestures.lua"
CFG="$XDG_CONFIG_HOME/haseen/shell.json"
stub hyprctl "echo \"hyprctl \$*\" >>\"$SANDBOX/hyprctl.log\""
reloads() { if [[ -e $SANDBOX/hyprctl.log ]]; then grep -c reload "$SANDBOX/hyprctl.log"; else echo 0; fi; }
capture haseen toggle default-gestures status
assert_eq "the set is off by default" off "$OUTPUT"
capture haseen toggle default-gestures --help
assert_contains "help names the set" "$OUTPUT" "three fingers up             the console"
capture haseen toggle default-gestures on --dry-run
assert_dry_pure "toggle default-gestures on" "$OUTPUT"
assert_contains "the dry run shows the setting it would save" "$OUTPUT" '"defaultGestures": true'
assert_contains "and the file it would write" "$OUTPUT" "DRYRUN: write $TOGGLE"
assert_eq "and writes nothing" "" "$(compgen -G "$XDG_STATE_HOME/haseen/*" || true)$(compgen -G "$XDG_CONFIG_HOME/haseen/*" || true)"

mkdir -p "$(dirname "$CFG")"
echo '{"bar":{"position":"bottom"},"plugins":{"haseen.gestures":{"settings":{"g4Up":"close_window"}}}}' >"$CFG"
export HYPRLAND_INSTANCE_SIGNATURE=test
capture haseen toggle default-gestures on
assert_status "toggle default-gestures on" 0 "$STATUS"
assert_contains "it says so" "$OUTPUT" "Omarchy's default gestures on"
assert_eq "the setting is saved" true "$(jq '.plugins["haseen.gestures"].settings.defaultGestures' "$CFG")"
assert_eq "unrelated config survives" "bottom" "$(jq -r .bar.position "$CFG")"
assert_contains "the file maps the console" "$(cat "$TOGGLE")" "action = haseen_gesture_once(40, haseen_gesture_console)"
assert_contains "and keeps the user's own slot" "$(cat "$TOGGLE")" 'hl.gesture({ fingers = 4, direction = "up", action = "close" })'
assert_eq "Hyprland reloads" 1 "$(reloads)"
capture haseen toggle default-gestures status
assert_eq "status reads it back" on "$OUTPUT"
mkdir -p "$XDG_CONFIG_HOME/hypr"
printf 'hl.gesture({ fingers = 3, direction = "up", action = "close" })\n' >"$XDG_CONFIG_HOME/hypr/mine.lua"
capture haseen toggle default-gestures status
assert_eq "status says when a gesture of the user's own holds the set out" "on (held out by ~/.config/hypr/mine.lua)" "$OUTPUT"
rm -f "$XDG_CONFIG_HOME/hypr/mine.lua"
capture haseen toggle default-gestures on
assert_contains "on again changes nothing" "$OUTPUT" "already current"
assert_eq "and does not reload" 1 "$(reloads)"
capture haseen toggle default-gestures
assert_contains "a bare toggle turns it off" "$OUTPUT" "Omarchy's default gestures off"
assert_eq "the setting is saved off" false "$(jq '.plugins["haseen.gestures"].settings.defaultGestures' "$CFG")"
assert_not_contains "the file drops the set" "$(cat "$TOGGLE")" "haseen.console"
assert_contains "haseen's defaults are back" "$(cat "$TOGGLE")" 'hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })'
assert_eq "and Hyprland reloads" 2 "$(reloads)"
capture haseen toggle default-gestures sideways
assert_status "an unknown word is refused" 2 "$STATUS"
unset HYPRLAND_INSTANCE_SIGNATURE

# --- the hardware quirk ------------------------------------------------------
sandbox gestures-quirk
TOGGLE="$XDG_STATE_HOME/haseen/toggles/hypr/gestures.lua"
FLAG="$XDG_STATE_HOME/haseen/flags/gestures"
export HASEEN_SYSROOT="$FIXTURES/hw-touchpad-laptop"
assert_contains "a touchpad laptop matches gestures" "$(haseen hw match --json | jq -r '.matched | join(" ")')" "gestures"
export HASEEN_SYSROOT="$FIXTURES/hw-desktop"
# The desktop has a mouse, a TrackPoint keyboard, a pen tablet and a
# touchscreen: pointers, but none of them a touchpad.
assert_not_contains "a desktop without a touchpad does not" "$(haseen hw match --json | jq -r '.matched | join(" ")')" "gestures"
capture haseen hw apply gestures --yes
assert_contains "naming it on the desktop refuses it" "$OUTPUT" "does not match this machine"
assert_eq "and writes nothing" "" "$(compgen -G "$XDG_STATE_HOME/haseen/*" || true)"
export HASEEN_SYSROOT="$FIXTURES/hw-vm-guest"
assert_not_contains "a machine with no input list does not match" "$(haseen hw match --json | jq -r '.matched | join(" ")')" "gestures"

export HASEEN_SYSROOT="$FIXTURES/hw-touchpad-laptop"
capture haseen hw apply gestures --dry-run --yes
assert_dry_pure "gestures quirk" "$OUTPUT"
assert_contains "the quirk plans the mapping" "$OUTPUT" "DRYRUN: write $TOGGLE"
assert_contains "and the widget flag" "$OUTPUT" "DRYRUN: write $FLAG"
assert_eq "the dry run writes nothing" "" "$(compgen -G "$XDG_STATE_HOME/haseen/*" || true)"

capture haseen hw apply gestures --yes
assert_status "the quirk applies" 0 "$STATUS"
assert_eq "it writes the default mapping" "$default_lua" "$(cat "$TOGGLE")"
assert_eq "it switches the widget on" yes "$([[ -e $FLAG ]] && echo yes || echo no)"
assert_eq "the user's shell.json is never written" "" "$(compgen -G "$XDG_CONFIG_HOME/haseen/*" || true)"
assert_eq "it is recorded" applied "$(cut -d' ' -f1 "$XDG_STATE_HOME/haseen/hardware/gestures")"
capture haseen hw apply gestures --yes
assert_contains "a second run is a no-op" "$OUTPUT" "0 applied, 1 already recorded"
capture haseen hw apply gestures --force --yes
assert_contains "--force finds the mapping current" "$OUTPUT" "already current"
assert_contains "and the widget already on" "$OUTPUT" "already on"
unset HASEEN_SYSROOT

# --- the plugin ---------------------------------------------------------------
capture haseen plugin validate haseen.gestures
assert_status "plugin validates" 0 "$STATUS"
assert_contains "it validates as a built-in" "$OUTPUT" "ok: haseen.gestures (builtin:"
assert_eq "bar widget and lazy panel" "bar-widget panel" "$(jq -r '.kinds | join(" ")' "$PLUGIN/manifest.json")"
assert_eq "it runs a command and writes files" "exec files:write" "$(jq -r '.permissions | sort | join(" ")' "$PLUGIN/manifest.json")"
assert_eq "settings are typed and described" "" \
    "$(jq -r '.settings | to_entries[] | select((.value.type | not) or (.value.description | not)) | .key' "$PLUGIN/manifest.json")"
for key in $(grep -ohE 'settings\.[a-zA-Z0-9]+' "$PLUGIN"/*.qml | cut -d. -f2 | sort -u); do
    assert_eq "the setting $key the QML reads is declared" true "$(jq --arg k "$key" '.settings | has($k)' "$PLUGIN/manifest.json")"
done
assert_contains "the default bar lists the widget" "$(jq -c .bar.right "$HASEEN_PATH/default/shell.json")" '"haseen.gestures"'
assert_contains "the widget waits for the flag" "$(cat "$PLUGIN/Widget.qml")" "implicitWidth: Flags.gestures ? contentWidth : 0"

# Every value the panel offers is one the CLI accepts.
for list in ACTIONS CLICK_METHODS DRAG_MODES SWIPE_RANGES MIDDLE_BUTTONS; do
    values="$(awk -v l="var $list = [" 'index($0, l) == 1 { on = 1; next } on && /^\];/ { exit } on' "$PLUGIN/Model.js" |
        sed -n 's/.*value: "\([a-z_]*\)".*/\1/p')"
    assert_eq "Model.js $list is not empty" false "$([[ -z $values ]] && echo true || echo false)"
    case "$list" in
    ACTIONS) key=g3Up ;;
    CLICK_METHODS) key=clickMethod ;;
    DRAG_MODES) key=drag ;;
    SWIPE_RANGES) key=swipeRange ;;
    MIDDLE_BUTTONS) key=middleButton ;;
    esac
    for value in $values; do
        capture haseen gestures apply --set "{\"$key\":\"$value\"}" --dry-run
        assert_status "the panel's $key=$value is accepted" 0 "$STATUS"
    done
done

# --- the panel and widget in the real engine ---------------------------------
if [[ -x $QS_BIN ]]; then
    sandbox gestures-qml
    harness="$SANDBOX/shell"
    mkdir -p "$harness" "$SANDBOX/run"
    chmod 700 "$SANDBOX/run"
    # The widget opens its panel through `qs ipc`: record the call.
    stub qs "echo \"\$*\" >>\"$SANDBOX/qs.log\""
    stub notify-send "echo \"\$*\" >>\"$SANDBOX/notify.log\""
    for module in Haseen Compat Ui Commons plugins; do
        ln -s "$HASEEN_PATH/shell/$module" "$harness/$module"
    done
    cat >"$harness/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen
ShellRoot {
    id: probe
    property var panel: null
    property var widget: null
    property int phase: 0
    property var result: ({})
    function make(kind: string): var {
        const c = Qt.createComponent(Plugins.entryUrl("haseen.gestures", kind));
        if (c.status !== Component.Ready) {
            console.log("RESULT " + JSON.stringify({ error: c.errorString() }));
            Qt.quit();
            return null;
        }
        const o = c.createObject(null, { pluginId: "haseen.gestures", settings: Plugins.settingsFor("haseen.gestures") });
        o.settings = Qt.binding(() => Plugins.settingsFor("haseen.gestures"));
        return o;
    }
    Timer {
        interval: 50
        repeat: true
        running: true
        onTriggered: {
            if (probe.phase === 0 && Plugins.ready) {
                probe.panel = probe.make("panel");
                probe.widget = probe.make("bar-widget");
                probe.result.widgetWidthBefore = probe.widget.implicitWidth;
                Flags.set("gestures", true);
                probe.phase = 1;
            } else if (probe.phase === 1 && Flags.gestures) {
                probe.result.widgetWidthAfter = probe.widget.implicitWidth;
                probe.result.panelHeight = probe.panel.implicitHeight;
                probe.panel.save({ g3Up: "menu", g3Down: "menu" });
                probe.result.immediate = probe.panel.settings.g3Up;
                probe.result.ownBefore = probe.panel.mapping.g4Left;
                // Omarchy 4.6's set (plan 215): the slots left open follow
                // it, the ones just picked keep the pick.
                probe.panel.save({ defaultGestures: true });
                probe.result.setLeft = probe.panel.mapping.g4Left;
                probe.result.setUp = probe.panel.mapping.g3Up;
                probe.result.setPinch = probe.panel.mapping.g4PinchIn;
                probe.phase = 2;
            } else if (probe.phase === 2 && !checker.running) {
                // The CLI runs detached: wait for its file. (A FileView
                // cannot watch a file that did not exist when it started.)
                checker.running = true;
            } else if (probe.phase === 3) {
                // A right click, which a two-finger tap is under
                // clickfinger: it opens the panel and switches nothing.
                probe.widget.clicked(Qt.RightButton);
                probe.result.onAfterRightClick = probe.widget.on;
                probe.phase = 4;
            } else if (probe.phase === 4 && !opener.running) {
                opener.running = true;
            }
        }
    }
    Timer {
        interval: 20000
        running: true
        onTriggered: {
            console.log("RESULT " + JSON.stringify(probe.result));
            Qt.quit();
        }
    }
    Process {
        id: checker
        command: ["grep", "-q", "haseen menu", Paths.userState + "/toggles/hypr/gestures.lua"]
        onExited: code => {
            if (code === 0) {
                probe.result.rendered = true;
                probe.phase = 3;
            }
        }
    }
    Process {
        id: opener
        command: ["grep", "-q", "call panel toggle haseen.gestures", Quickshell.env("SANDBOX") + "/qs.log"]
        onExited: code => {
            if (code === 0) {
                probe.result.opened = true;
                console.log("RESULT " + JSON.stringify(probe.result));
                Qt.quit();
            }
        }
    }
}
QML
    capture env SANDBOX="$SANDBOX" XDG_RUNTIME_DIR="$SANDBOX/run" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout 40 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness"
    result="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | tail -n 1)"
    [[ -n $result ]] || result='{"error":"no result"}'
    assert_eq "the panel and widget load" "" "$(jq -r '.error // empty' <<<"$result")"
    assert_eq "the widget takes no room without the flag" 0 "$(jq -r .widgetWidthBefore <<<"$result")"
    assert_eq "and shows once the flag is set" true "$(jq -r '.widgetWidthAfter > 0' <<<"$result")"
    assert_eq "the panel has content" true "$(jq -r '.panelHeight > 0' <<<"$result")"
    assert_eq "a pick shows at once" menu "$(jq -r .immediate <<<"$result")"
    assert_eq "without the set the panel shows haseen's defaults" resize_window "$(jq -r .ownBefore <<<"$result")"
    assert_eq "with it an open slot shows Omarchy's gesture" send_window "$(jq -r .setLeft <<<"$result")"
    assert_eq "a slot the user picked keeps the pick" menu "$(jq -r .setUp <<<"$result")"
    assert_eq "and the rest are free" none "$(jq -r .setPinch <<<"$result")"
    assert_eq "and reaches gestures.lua through the CLI" true "$(jq -r .rendered <<<"$result")"
    assert_eq "the pick is saved in shell.json" menu "$(jq -r '.plugins["haseen.gestures"].settings.g3Up' "$XDG_CONFIG_HOME/haseen/shell.json" 2>/dev/null)"
    assert_eq "a right click on the widget opens its panel" true "$(jq -r .opened <<<"$result")"
    assert_eq "with one call, nothing else" "1" "$(wc -l <"$SANDBOX/qs.log" 2>/dev/null || echo 0)"
    assert_eq "and leaves gestures on" true "$(jq -r .onAfterRightClick <<<"$result")"
    assert_eq "nothing is saved for it" false "$(jq '.plugins["haseen.gestures"].settings | has("enabled")' "$XDG_CONFIG_HOME/haseen/shell.json" 2>/dev/null)"
    assert_eq "and nothing announced" no "$([[ -e $SANDBOX/notify.log ]] && echo yes || echo no)"

    # The whole row toggles (plan 231): a click on a switch's label or its
    # description, not only on the 36 x 18 track, as the display panel's
    # rows take theirs. A real click through QtTest's TestEvent.
    sandbox gestures-switch
    harness="$SANDBOX/shell"
    mkdir -p "$harness" "$SANDBOX/run"
    chmod 700 "$SANDBOX/run"
    for module in Haseen Compat Ui Commons plugins; do
        ln -s "$HASEEN_PATH/shell/$module" "$harness/$module"
    done
    cat >"$harness/shell.qml" <<QML
import QtQuick
import QtTest
import Quickshell
ShellRoot {
    id: probe
    property var sw: null
    property var r: ({ label: 0, description: 0, track: 0 })
    property string at: ""
    property int tick: 0
    FloatingWindow {
        id: win
        implicitWidth: 400
        implicitHeight: 120
        visible: true
        Component.onCompleted: {
            probe.sw = Qt.createComponent("file://$PLUGIN/GestureSwitch.qml").createObject(win.contentItem, { width: 400, label: "Natural scrolling", description: "Content follows the fingers, as on a phone. Applies to every touchpad." });
            probe.sw.toggled.connect(() => probe.r[probe.at] += 1);
        }
    }
    TestEvent {
        id: ev
    }
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            probe.tick += 1;
            if (probe.tick === 5) {
                probe.at = "label";
                ev.mouseClick(probe.sw, 10, 6, Qt.LeftButton, Qt.NoModifier, -1);
                probe.at = "description";
                ev.mouseClick(probe.sw, 10, probe.sw.height - 4, Qt.LeftButton, Qt.NoModifier, -1);
                probe.at = "track";
                ev.mouseClick(probe.sw, probe.sw.width - 5, probe.sw.height / 2, Qt.LeftButton, Qt.NoModifier, -1);
                console.log("RESULT " + JSON.stringify(probe.r));
                Qt.quit();
            }
        }
    }
}
QML
    capture env XDG_RUNTIME_DIR="$SANDBOX/run" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout 40 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness"
    result="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | tail -n 1)"
    [[ -n $result ]] || result='{"error":"no result"}'
    assert_eq "a click on a switch's label toggles it once" 1 "$(jq -r .label <<<"$result")"
    assert_eq "so does one on its description" 1 "$(jq -r .description <<<"$result")"
    assert_eq "and the track still does" 1 "$(jq -r .track <<<"$result")"
else
    echo "  skip: quickshell not installed; the panel is not loaded" >&2
fi
