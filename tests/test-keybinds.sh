# shellcheck shell=bash
# haseen:covers bin/haseen-* share/haseen/default/hypr/** share/haseen/lib/keybinds-scan.lua
# haseen:covers share/haseen/default/fcitx5/config share/haseen/default/keyd/**
# haseen:covers share/haseen/shell/plugins/*/manifest.json share/haseen/lib/* share/haseen/shell/shell.qml
# haseen:covers share/haseen/shell/plugins/haseen.keybinds/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# The keybind sheet reads the running compositor, and takes only its categories
# from the Lua sources. The shipped binds.lua puts the three menus on
# Omarchy's keys and binds no key twice.
# The sheet itself (plan 232) says why it is empty: a failed read keeps the
# last rows and shows the CLI's reason, a first read says it is reading, and a
# search with no match says so; and the keyboard scrolls it. Its reader and
# key model run in the engine; Overlay.qml's layer-shell window cannot load
# offscreen. Plan 240: Escape clears a typed query before it closes the
# sheet, and the sheet draws on the menu's card with no dim behind it.
sandbox keybinds

tree="$SANDBOX/tree"
mkdir -p "$tree/default/hypr"
cp -R "$REPO/share/haseen/lib" "$tree/lib"
export HASEEN_PATH="$tree"

cat >"$tree/default/hypr/binds.lua" <<'LUA'
-- Shell ----------------------------------------------------------------
b("SUPER + SPACE", "Launcher", ipc("launcher", "toggle"))
b("SUPER + SLASH", "Keybindings", ipc("keybinds", "toggle"))

-- Capture --------------------------------------------------------------
b("PRINT", "Screenshot region", "haseen capture screenshot")
LUA

binds='[
 {"locked":false,"repeat":true,"has_description":true,"modmask":64,"submap":"","key":"SPACE","keycode":0,"description":"Launcher","dispatcher":"__lua","arg":"3"},
 {"locked":false,"repeat":false,"has_description":true,"modmask":0,"submap":"","key":"PRINT","keycode":0,"description":"Screenshot region","dispatcher":"__lua","arg":"4"},
 {"locked":true,"repeat":true,"has_description":true,"modmask":65,"submap":"","key":"F12","keycode":0,"description":"Added at runtime","dispatcher":"__lua","arg":"9"},
 {"locked":false,"repeat":false,"has_description":false,"modmask":68,"submap":"resize","key":"L","keycode":0,"description":"","dispatcher":"resizeactive","arg":"10 0"}
]'
printf '%s\n' "$binds" >"$SANDBOX/binds.json"
stub hyprctl 'case "$*" in
    "binds -j") cat "$HASEEN_BINDS_FIXTURE" ;;
    "reload") echo reload >>"$HASEEN_RELOAD_LOG"; echo "ok" ;;
esac'
export HASEEN_BINDS_FIXTURE="$SANDBOX/binds.json" HASEEN_RELOAD_LOG="$SANDBOX/reloads"

capture haseen keybinds --json
assert_status "the live binds are read" 0 "$STATUS"
sheet="$OUTPUT"
assert_eq "every live bind is listed" 4 "$(jq length <<<"$sheet")"

launcher="$(jq -c '.[] | select(.description == "Launcher")' <<<"$sheet")"
assert_eq "the modifier mask becomes names" '["SUPER"]' "$(jq -c .mods <<<"$launcher")"
assert_eq "the combo reads like the config" "SUPER + SPACE" "$(jq -r .combo <<<"$launcher")"
assert_eq "the category is the section it was written under" "Shell" "$(jq -r .category <<<"$launcher")"

assert_eq "a second section is its own category" "Capture" "$(jq -r '.[] | select(.description == "Screenshot region") | .category' <<<"$sheet")"
assert_eq "modifiers read the way binds.lua writes them" '["SUPER","SHIFT"]' "$(jq -c '.[] | select(.description == "Added at runtime") | .mods' <<<"$sheet")"

# A bind that exists only in the compositor still shows; it just has no section.
assert_eq "a bind the config never declared is listed" "Other" "$(jq -r '.[] | select(.description == "Added at runtime") | .category' <<<"$sheet")"

submap="$(jq -c '.[] | select(.submap == "resize")' <<<"$sheet")"
assert_eq "a submap bind is grouped by its submap" "Submap: resize" "$(jq -r .category <<<"$submap")"
assert_eq "a bind without a description falls back to its dispatcher" "resizeactive 10 0" "$(jq -r .action <<<"$submap")"
assert_eq "a Lua bind no config declares has no readable action" "" "$(jq -r '.[] | select(.description == "Launcher") | .action' <<<"$sheet")"

# --reload is a compositor state change: --dry-run prints it (plan 200).
capture haseen keybinds --reload --dry-run --json
assert_status "a dry reload is not a usage error" 0 "$STATUS"
assert_contains "it prints the reload" "$OUTPUT" "DRYRUN: hyprctl reload"
assert_eq "and does not reload" "absent" "$([[ -e $HASEEN_RELOAD_LOG ]] && echo present || echo absent)"
capture haseen keybinds --reload --json
assert_eq "without --dry-run it reloads" "reload" "$(cat "$HASEEN_RELOAD_LOG" 2>/dev/null)"

capture haseen keybinds
assert_contains "the terminal sheet groups by category" "$OUTPUT" "Shell"
assert_contains "the terminal sheet shows combo and description" "$OUTPUT" "SUPER + SPACE"
assert_contains "a bind without a description shows its action" "$OUTPUT" "resizeactive 10 0"

# The user's own Lua file wins the category for a description it rebound.
mkdir -p "$XDG_CONFIG_HOME/hypr"
cat >"$XDG_CONFIG_HOME/hypr/bindings.lua" <<'LUA'
-- Mine ----------------------------------------------------------------
b("SUPER + SPACE", "Launcher", "something else")
LUA
capture haseen keybinds --json
assert_eq "a user section overrides the default one" "Mine" "$(jq -r '.[] | select(.description == "Launcher") | .category' <<<"$OUTPUT")"

stub hyprctl 'exit 1'
capture haseen keybinds
assert_status "a compositor that does not answer is an error" 1 "$STATUS"
assert_contains "the error names what failed" "$OUTPUT" "Hyprland is not answering"

# --- the shipped layout -------------------------------------------------------
# share/haseen/default/hypr/binds.lua is the owner's layout (waydots
# ~/.config/hypr/bindings.lua). Loading it under a stub `hl` makes every bind,
# its description and its action readable without a compositor.
sandbox keybinds-layout
export HASEEN_PATH="$REPO/share/haseen"

if command -v lua >/dev/null; then
    stub_lua="$SANDBOX/hl-stub.lua"
    cat >"$stub_lua" <<'LUA'
-- Records what the config does instead of configuring a compositor.
BINDS = {}
DISPATCHED = {}
local function proxy(name)
  return setmetatable({}, {
    __index = function(_, k) return proxy(name .. "." .. k) end,
    __call = function(_, ...) return { dsp = name, args = { ... } } end,
  })
end
local function show(value)
  if type(value) ~= "table" then return tostring(value) end
  local keys = {}
  for k in pairs(value) do keys[#keys + 1] = k end
  table.sort(keys)
  local out = {}
  for _, k in ipairs(keys) do out[#out + 1] = k .. "=" .. tostring(value[k]) end
  return "{" .. table.concat(out, ",") .. "}"
end
-- render DISPATCHER -> "<kind>\t<what>": cmd (a shell command), dsp (a
-- Hyprland dispatcher) or lua (a Lua action the bind runs itself).
local function render(d)
  if type(d) == "function" then return "lua\tfunction" end
  if d.dsp == "dsp.exec_cmd" then return "cmd\t" .. tostring(d.args[1]) end
  local out = {}
  for _, a in ipairs(d.args or {}) do out[#out + 1] = show(a) end
  return "dsp\t" .. d.dsp .. "(" .. table.concat(out, " ") .. ")"
end
local function flat(prefix, t)
  for k, v in pairs(t) do
    local key = prefix == "" and k or (prefix .. "." .. k)
    if type(v) == "table" and not v.colors then flat(key, v) else print("CONFIG\t" .. key .. "=" .. tostring(v)) end
  end
end
hl = setmetatable({
  dsp = proxy("dsp"),
  config = function(t) flat("", t) end,
  bind = function(keys, d, opts)
    local desc = (opts or {}).description or ""
    BINDS[#BINDS + 1] = { keys = keys, desc = desc, d = d }
    print("BIND\t" .. keys .. "\t" .. desc .. "\t" .. render(d))
  end,
  unbind = function(keys) print("UNBIND\t" .. keys) end,
  on = function() end,
  dispatch = function(d) DISPATCHED[#DISPATCHED + 1] = render(d) end,
}, { __index = function() return function() end end })
LUA

    probe="$SANDBOX/probe.lua"
    cat >"$probe" <<'LUA'
dofile(os.getenv("STUB_LUA"))
dofile(os.getenv("HASEEN_INIT"))
print("COUNT\t" .. #BINDS)

-- Press a bind with a fake active window on a 1920x1080 monitor at scale 1.25
-- (so 1536x864 of layout pixels) whose top 24 are reserved by a bar.
local monitor = { x = 0, y = 0, width = 1920, height = 1080, scale = 1.25,
  reserved = { left = 0.0, top = 24.0, right = 0.0, bottom = 0.0 } }
local window = { address = "0xDEAD", floating = false, monitor = monitor,
  at = { x = 12, y = 36 }, size = { x = 1512, y = 816 } }
hl.get_active_window = function() return window end
hl.get_active_monitor = function() return monitor end
local function press(label, keys)
  DISPATCHED = {}
  for _, r in ipairs(BINDS) do
    if r.keys == keys then
      r.d()
      for _, d in ipairs(DISPATCHED) do print("PRESS\t" .. label .. "\t" .. d) end
      return
    end
  end
  print("PRESS\t" .. label .. "\tno bind on " .. keys)
end
local HYPER = "SUPER + SHIFT + ALT + CTRL + "
press("snap-left", HYPER .. "H")
press("snap-left-again", HYPER .. "H")
press("snap-right", HYPER .. "L")
press("snap-big", HYPER .. "G")
press("alt-tab", "ALT + TAB")

-- A 2560x1440 panel turned on its side (transform 1). Hyprland still reports
-- the unrotated width and height, so the screen is 1440x2560, 2536 usable.
monitor = { x = 0, y = 0, width = 2560, height = 1440, scale = 1, transform = 1,
  reserved = { left = 0.0, top = 24.0, right = 0.0, bottom = 0.0 } }
window = { address = "0xBEEF", floating = false, monitor = monitor,
  at = { x = 0, y = 24 }, size = { x = 1440, y = 2536 } }
press("portrait-left", HYPER .. "H")
press("portrait-right", HYPER .. "L")
press("portrait-max", HYPER .. "F")
LUA

    # hyprmod's file and a persisted toggle both set the same key, so the load
    # order is visible in the output.
    mkdir -p "$XDG_CONFIG_HOME/hypr" "$XDG_STATE_HOME/haseen/toggles/hypr"
    printf '%s\n' 'hl.config({ general = { gaps_in = 0 } })' >"$XDG_STATE_HOME/haseen/toggles/hypr/gaps.lua"
    printf '%s\n' 'hl.config({ general = { gaps_in = 7 } })' >"$XDG_CONFIG_HOME/hypr/hyprland-gui.lua"

    capture env STUB_LUA="$stub_lua" HASEEN_INIT="$HASEEN_PATH/default/hypr/init.lua" lua "$probe"
    assert_status "the Hyprland defaults load" 0 "$STATUS"
    layout="$OUTPUT"

    bind_field() { awk -F'\t' -v k="$2" -v f="$3" '$1 == "BIND" && $2 == k { print $f }' <<<"$1"; }
    desc_of() { bind_field "$layout" "$1" 3; }
    action_of() { bind_field "$layout" "$1" 5; }

    assert_eq "every bind carries a description for the sheet" "" \
        "$(awk -F'\t' '$1 == "BIND" && $3 == "" { print $2 }' <<<"$layout")"
    assert_eq "no key is bound twice" "" \
        "$(awk -F'\t' '$1 == "BIND" { print $2 }' <<<"$layout" | sort | uniq -d)"
    assert_eq "every bind is a command, a dispatcher or a Lua action" "" \
        "$(awk -F'\t' '$1 == "BIND" && $4 != "cmd" && $4 != "dsp" && $4 != "lua" { print $2 " " $4 }' <<<"$layout")"

    # Every command a bind runs has to exist. `haseen a b c` resolves the way
    # bin/haseen does, longest prefix first; the rest are the few external
    # tools the desktop layer installs, and `test`, the shell builtin a guarded
    # bind (`test -e … && haseen …`) starts with. Each side of `&&` is checked.
    external=" test uwsm uwsm-app wpctl brightnessctl playerctl "
    missing=""
    while IFS= read -r command; do
        [[ -n $command ]] || continue
        read -r -a words <<<"$command"
        if [[ ${words[0]} != haseen ]]; then
            # haseen's own omarchy answers count as present: the desktop layer
            # puts share/haseen/omarchy/bin on PATH.
            [[ $external == *" ${words[0]} "* || -x $REPO/share/haseen/omarchy/bin/${words[0]} ]] || missing+="$command"$'\n'
            continue
        fi
        route=()
        for word in "${words[@]:1}"; do
            [[ $word =~ ^[a-z0-9][a-z0-9-]*$ ]] || break
            route+=("$word")
        done
        found=false
        for ((n = ${#route[@]}; n >= 0; n--)); do
            if ((n == 0)); then name=haseen; else name="haseen$(printf -- '-%s' "${route[@]:0:n}")"; fi
            [[ -x $REPO/bin/$name ]] && {
                found=true
                break
            }
        done
        $found || missing+="$command"$'\n'
    done < <(awk -F'\t' '$1 == "BIND" && $4 == "cmd" { n = split($5, part, / *&& */); for (i = 1; i <= n; i++) print part[i] }' <<<"$layout" | sort -u)
    assert_eq "every bound command exists in bin/ or is a required tool" "" "${missing%$'\n'}"

    # The owner's layout (waydots ~/.config/hypr/bindings.lua).
    assert_eq "SUPER + Q closes the window" "dsp.window.close()" "$(action_of 'SUPER + Q')"
    assert_eq "Omarchy's SUPER + W still closes too" "dsp.window.close()" "$(action_of 'SUPER + W')"
    assert_eq "Omarchy's pop-out is on SUPER + O" "omarchy-hyprland-window-pop" "$(action_of 'SUPER + O')"
    assert_eq "SUPER + T stays the plain floating toggle" "dsp.window.float({action=toggle})" "$(action_of 'SUPER + T')"
    assert_eq "the split toggle moved to ALT + J" "dsp.layout(togglesplit)" "$(action_of 'ALT + J')"
    assert_eq "the workspace layout toggle is on ALT + L" "haseen toggle workspace-layout" "$(action_of 'ALT + L')"
    assert_eq "the clipboard moved to ALT + V" "haseen shell ipc panel toggle 'haseen.clipboard'" "$(action_of 'ALT + V')"
    assert_eq "the keybind sheet is on SUPER + F1" "haseen shell ipc keybinds toggle" "$(action_of 'SUPER + F1')"
    assert_eq "SUPER + SLASH is free again" "" "$(action_of 'SUPER + SLASH')"
    assert_eq "SUPER + CTRL + V is free again" "" "$(action_of 'SUPER + CTRL + V')"
    assert_eq "OCR is on SUPER + CTRL + PRINT" "haseen search screen text" "$(action_of 'SUPER + CTRL + PRINT')"
    assert_eq "circle-to-search is on SUPER + SHIFT + PRINT" "haseen search screen image" \
        "$(action_of 'SUPER + SHIFT + PRINT')"

    # Omarchy 4.6's notification keys (plan 244; its default/hypr/bindings/
    # utilities.lua:26-31). SUPER + CTRL + comma stays haseen's Do Not Disturb.
    assert_eq "SUPER + comma clicks the newest notification" "haseen shell ipc notifications act" "$(action_of 'SUPER + comma')"
    assert_eq "SUPER + SHIFT + comma dismisses what is shown, Recent kept" "haseen shell ipc notifications dismissAll" \
        "$(action_of 'SUPER + SHIFT + comma')"
    # The fallback notifications plugin has no dismissShown: the shell's
    # dismissAll clears its cards instead, so the key still works there.
    dismiss_all="$(sed -n '/function dismissAll(): string {/,/^        }/p' "$REPO/share/haseen/shell/shell.qml")"
    assert_contains "dismissAll tries the pager's dismissShown first" "$dismiss_all" 'Plugins.callRole("notifications", "dismissShown", [])'
    assert_contains "dismissAll falls back to clear without the pager" "$dismiss_all" 'shell.routeRole("notifications", "clear")'
    assert_eq "SUPER + CTRL + comma stays Do Not Disturb" "haseen toggle dnd" "$(action_of 'SUPER + CTRL + comma')"
    assert_eq "SUPER + ALT + comma dismisses the newest" "haseen shell ipc notifications dismissOne" "$(action_of 'SUPER + ALT + comma')"
    assert_eq "SUPER + SHIFT + ALT + comma replays history" "haseen shell ipc notifications showHistory" \
        "$(action_of 'SUPER + SHIFT + ALT + comma')"
    assert_eq "Omarchy's SUPER + CTRL + ALT + comma toggles Do Not Disturb too" "haseen toggle dnd" \
        "$(action_of 'SUPER + CTRL + ALT + comma')"

    # Every verb a bind calls on one of shell.qml's own IPC targets exists
    # there; a missing one fails quietly at the key press.
    shell_verbs="$(awk '/^    IpcHandler \{/ { t = "" } /^        target: "/ { split($0, q, "\""); t = q[2] }
        t != "" && /^        function [A-Za-z]+\(/ { sub(/^        function /, ""); sub(/\(.*/, ""); print t " " $0 }' \
        "$REPO/share/haseen/shell/shell.qml")"
    unknown=""
    while read -r target verb; do
        grep -q "^$target " <<<"$shell_verbs" || continue
        grep -qx "$target $verb" <<<"$shell_verbs" || unknown+="$target $verb"$'\n'
    done < <(awk -F'\t' '$1 == "BIND" && $4 == "cmd" && $5 ~ /^haseen shell ipc / { split($5, w, " "); print w[4] " " w[5] }' <<<"$layout" | sort -u)
    assert_eq "every bound verb on a shell.qml IPC target exists" "" "${unknown%$'\n'}"

    for pair in "H l left" "J d down" "K u up" "L r right"; do
        read -r key dir name <<<"$pair"
        assert_eq "SUPER + $key moves focus $name" "dsp.focus({direction=$dir})" "$(action_of "SUPER + $key")"
        assert_eq "SUPER + SHIFT + $key moves the window $name" "dsp.window.move({direction=$dir})" \
            "$(action_of "SUPER + SHIFT + $key")"
    done
    assert_eq "the arrows still focus" "dsp.focus({direction=l})" "$(action_of 'SUPER + LEFT')"
    assert_eq "the arrows still swap" "dsp.window.swap({direction=l})" "$(action_of 'SUPER + SHIFT + LEFT')"

    assert_eq "SUPER + SHIFT + <n> moves silently" "Move window silently to workspace 1" \
        "$(desc_of 'SUPER + SHIFT + code:10')"
    assert_eq "it uses the keycode, so the Arabic number row works" "dsp.window.move({follow=false,workspace=1})" \
        "$(action_of 'SUPER + SHIFT + code:10')"
    assert_eq "adding ALT follows the window over" "dsp.window.move({workspace=10})" \
        "$(action_of 'SUPER + SHIFT + ALT + code:19')"

    # ALT + TAB cycles and raises, in one bind rather than two on the same key.
    assert_eq "ALT + TAB runs a Lua action" "function" "$(action_of 'ALT + TAB')"
    assert_eq "ALT + TAB cycles then raises" \
        "dsp.window.cycle_next()|dsp.window.bring_to_top()" \
        "$(awk -F'\t' '$1 == "PRESS" && $2 == "alt-tab" { printf "%s%s", sep, $4; sep = "|" }' <<<"$layout")"

    # The HYPER (CapsLock via keyd) snap layer: pure dispatchers, no helper.
    assert_eq "the snap layer has its eleven keys" 11 \
        "$(awk -F'\t' '$1 == "BIND" && $2 ~ /^SUPER \+ SHIFT \+ ALT \+ CTRL \+ / { n++ } END { print n + 0 }' <<<"$layout")"
    assert_eq "HYPER + H is snap left" "Snap left" "$(desc_of 'SUPER + SHIFT + ALT + CTRL + H')"
    snap_presses() { awk -F'\t' -v l="$1" '$1 == "PRESS" && $2 == l { printf "%s%s", sep, $4; sep = "|" }' <<<"$layout"; }
    # 1920x1080 at scale 1.25 is 1536x864; the bar reserves the top 24.
    assert_eq "snap left floats, halves and parks at the usable edge" \
        "dsp.window.float({action=on})|dsp.window.resize({exact=true,x=768,y=840})|dsp.window.move({exact=true,x=0,y=24})" \
        "$(snap_presses snap-left)"
    assert_eq "the same snap again puts a tiled window back" \
        "dsp.window.float({action=off})" "$(snap_presses snap-left-again)"
    assert_eq "snap right starts at the middle of the usable area" \
        "dsp.window.float({action=on})|dsp.window.resize({exact=true,x=768,y=840})|dsp.window.move({exact=true,x=768,y=24})" \
        "$(snap_presses snap-right)"
    assert_eq "snap 80% is centered in the usable area" \
        "dsp.window.float({action=on})|dsp.window.resize({exact=true,x=1228,y=672})|dsp.window.move({exact=true,x=154,y=108})" \
        "$(snap_presses snap-big)"
    # A portrait monitor reports its panel's unrotated 2560x1440 (plan 190).
    assert_eq "snap left on a portrait monitor halves its 1440 width" \
        "dsp.window.float({action=on})|dsp.window.resize({exact=true,x=720,y=2536})|dsp.window.move({exact=true,x=0,y=24})" \
        "$(snap_presses portrait-left)"
    assert_eq "snap right on a portrait monitor stays on screen" \
        "dsp.window.float({action=on})|dsp.window.resize({exact=true,x=720,y=2536})|dsp.window.move({exact=true,x=720,y=24})" \
        "$(snap_presses portrait-right)"
    assert_eq "maximize on a portrait monitor fills it" \
        "dsp.window.float({action=on})|dsp.window.resize({exact=true,x=1440,y=2536})|dsp.window.move({exact=true,x=0,y=24})" \
        "$(snap_presses portrait-max)"

    # hyprmod loads last of haseen's includes, so its GUI wins over the
    # toggles `haseen toggle …` and `haseen hw …` persisted.
    # `|| true`: a missing line has to fail the assertion below, not abort.
    toggle_line="$(grep -n 'general.gaps_in=0$' <<<"$layout" | cut -d: -f1 || true)"
    hyprmod_line="$(grep -n 'general.gaps_in=7$' <<<"$layout" | cut -d: -f1 || true)"
    assert_eq "hyprland-gui.lua loads after the haseen toggles" "true" \
        "$([[ -n $toggle_line && -n $hyprmod_line && $hyprmod_line -gt $toggle_line ]] && echo true || echo false)"

    # A session without hyprmod installed has no such file and must not care.
    rm -f "$XDG_CONFIG_HOME/hypr/hyprland-gui.lua"
    capture env STUB_LUA="$stub_lua" HASEEN_INIT="$HASEEN_PATH/default/hypr/init.lua" lua "$probe"
    assert_status "no hyprmod installed: the config still loads" 0 "$STATUS"
    assert_not_contains "no hyprmod installed: the toggle stands" "$OUTPUT" "general.gaps_in=7"
    assert_eq "the bind count does not depend on hyprmod" \
        "$(grep -c '^BIND' <<<"$layout" || true)" "$(grep -c '^BIND' <<<"$OUTPUT" || true)"
else
    echo "  SKIP lua is not installed: binds.lua was not loaded" >&2
fi

# The sheet's categories come from the `-- Section ---` comments in the real
# binds.lua, so a description there reaches `haseen keybinds` grouped.
live='[
 {"locked":false,"repeat":false,"has_description":true,"modmask":64,"submap":"","key":"Q","keycode":0,"description":"Close window","dispatcher":"__lua","arg":"1"},
 {"locked":false,"repeat":false,"has_description":true,"modmask":77,"submap":"","key":"H","keycode":0,"description":"Snap left","dispatcher":"__lua","arg":"2"},
 {"locked":false,"repeat":false,"has_description":true,"modmask":64,"submap":"","key":"F1","keycode":0,"description":"Keybindings","dispatcher":"__lua","arg":"3"}
]'
printf '%s\n' "$live" >"$SANDBOX/live.json"
export HASEEN_BINDS_FIXTURE="$SANDBOX/live.json"
stub hyprctl 'case "$*" in
    "binds -j") cat "$HASEEN_BINDS_FIXTURE" ;;
esac'
capture haseen keybinds --json
assert_status "the sheet reads the shipped sections" 0 "$STATUS"
assert_eq "a window bind is grouped under Windows" "Windows" \
    "$(jq -r '.[] | select(.description == "Close window") | .category' <<<"$OUTPUT")"
assert_eq "a snap bind is grouped under Snap layer" "Snap layer" \
    "$(jq -r '.[] | select(.description == "Snap left") | .category' <<<"$OUTPUT")"
assert_eq "the keybind sheet's own bind is grouped under Shell" "Shell" \
    "$(jq -r '.[] | select(.description == "Keybindings") | .category' <<<"$OUTPUT")"

# --- readable keys and replayable Lua binds (plan 071) -------------------------
# Hyprland 0.56 reports every Lua bind as `__lua` with a function id, a
# code:N bind with an empty key, and mouse buttons by number. The keys come
# back from the keymap (xkbcli) and the Lua config, run under a stub hl.
sandbox keybinds-resolve
tree="$SANDBOX/tree"
mkdir -p "$tree/default/hypr" "$XDG_CONFIG_HOME/hypr"
cp -R "$REPO/share/haseen/lib" "$tree/lib"
export HASEEN_PATH="$tree"
cat >"$XDG_CONFIG_HOME/hypr/hyprland.lua" <<'LUA'
local function b(keys, description, dispatcher, options)
  local opts = options or {}
  opts.description = description
  if type(dispatcher) == "string" then dispatcher = hl.dsp.exec_cmd(dispatcher) end
  return hl.bind(keys, dispatcher, opts)
end
b("SUPER + SLASH", "Keybindings", "haseen shell ipc keybinds toggle")
-- Workspaces -------------------------------------------------------------
for ws = 1, 1 do
  b("SUPER + code:" .. tostring(ws + 9), "Workspace " .. ws, hl.dsp.focus({ workspace = tostring(ws) }))
end
-- Other things -----------------------------------------------------------
b("SUPER + SHIFT + code:20", "Zoom out", "uwsm-app -- zoom out")
b("SUPER + code:38", "Keymap key", "a-key")
b("SUPER + mouse:272", "Move window", hl.dsp.window.drag(), { mouse = true })
b("SUPER + comma", "Notifications", "haseen notification history")
b("SUPER + U", "Copy", function() end)
b("CTRL + Q", "Quit", "quit-all")
hl.unbind("CTRL + Q")
LUA
cat >"$SANDBOX/binds.json" <<'JSON'
[
 {"has_description":true,"modmask":64,"submap":"","key":"SLASH","keycode":0,"description":"Keybindings","dispatcher":"__lua","arg":"1","repeat":false,"locked":false},
 {"has_description":true,"modmask":64,"submap":"","key":"","keycode":0,"description":"Workspace 1","dispatcher":"__lua","arg":"2","repeat":false,"locked":false},
 {"has_description":true,"modmask":65,"submap":"","key":"SUPER + SHIFT + code:20","keycode":0,"description":"Zoom out","dispatcher":"__lua","arg":"3","repeat":false,"locked":false},
 {"has_description":true,"modmask":64,"submap":"","key":"","keycode":38,"description":"Keymap key","dispatcher":"__lua","arg":"4","repeat":false,"locked":false},
 {"has_description":true,"modmask":64,"submap":"","key":"mouse:272","keycode":0,"description":"Move window","dispatcher":"__lua","arg":"5","repeat":false,"locked":false},
 {"has_description":true,"modmask":64,"submap":"","key":"comma","keycode":0,"description":"Notifications","dispatcher":"__lua","arg":"6","repeat":false,"locked":false},
 {"has_description":true,"modmask":64,"submap":"","key":"U","keycode":0,"description":"Copy","dispatcher":"__lua","arg":"7","repeat":false,"locked":false},
 {"has_description":false,"modmask":64,"submap":"","key":"2","keycode":0,"description":"","dispatcher":"workspace","arg":"2","repeat":false,"locked":false},
 {"has_description":false,"modmask":0,"submap":"","key":"F9","keycode":0,"description":"","dispatcher":"__lua","arg":"8","repeat":false,"locked":false}
]
JSON
stub hyprctl 'case "$1" in
    binds) cat "'"$SANDBOX"'/binds.json" ;;
    dispatch) echo "$*" >>"'"$SANDBOX"'/dispatch.log"; echo ok ;;
esac'
# A keymap where code 38 is "a" (as on a US layout); code 20 is left to the
# number-row fallback.
stub xkbcli 'cat <<EOF
xkb_keymap {
xkb_keycodes "evdev" {
    minimum = 8;
    <AE01> = 10;
    <AC01> = 38;
};
xkb_symbols "pc+us" {
    key <AE01> { [ 1, exclam ] };
    key <AC01> { [ a, A ] };
};
};
EOF'
capture haseen keybinds --json
assert_status "binds resolve" 0 "$STATUS"
sheet="$OUTPUT"
bind() { jq -r --arg d "$1" '.[] | select(.description == $d) | "\(.combo)|\(.dispatcher)|\(.arg)"' <<<"$sheet"; }
assert_eq "a code:N key Hyprland leaves empty comes from the Lua config" 'SUPER + 1|lua|hl.dsp.focus({ workspace = "1" })' "$(bind "Workspace 1")"
assert_eq "a reported 'MODS + code:N' key loses its modifiers and is named" 'SUPER + SHIFT + MINUS|exec|uwsm-app -- zoom out' "$(bind "Zoom out")"
assert_eq "a keycode is named from the keymap" 'SUPER + A|exec|a-key' "$(bind "Keymap key")"
assert_eq "mouse buttons are named" 'SUPER + LEFT MOUSE BUTTON|lua|hl.dsp.window.drag()' "$(bind "Move window")"
assert_eq "lower-case key names read in capitals" 'SUPER + COMMA|exec|haseen notification history' "$(bind "Notifications")"
assert_eq "a bind made in a loop gets the section above the loop" "Workspaces" \
    "$(jq -r '.[] | select(.description == "Workspace 1") | .category' <<<"$sheet")"
assert_eq "a bind gets the section it was written under" "Other things" \
    "$(jq -r '.[] | select(.description == "Copy") | .category' <<<"$sheet")"
assert_eq "a Lua function bind is listed without a dispatcher" 'SUPER + U||' "$(bind "Copy")"
assert_eq "a native bind keeps its dispatcher" 'SUPER + 2|workspace|2' "$(jq -r '.[] | select(.dispatcher == "workspace") | "\(.combo)|\(.dispatcher)|\(.arg)"' <<<"$sheet")"
assert_eq "an undescribed Lua bind is left out" "" "$(jq -r '.[] | select(.key == "F9") | .combo' <<<"$sheet")"
assert_eq "the action reads without the uwsm wrapper" "zoom out" "$(jq -r '.[] | select(.description == "Zoom out") | .action' <<<"$sheet")"
capture haseen keybinds
assert_contains "the sheet shows resolved keys" "$OUTPUT" "SUPER + LEFT MOUSE BUTTON"
assert_not_contains "the sheet shows no raw keycode" "$OUTPUT" "code:"
assert_eq "the sheet never ends a combo on a bare modifier" "" "$(grep -E '\+ {2,}' <<<"$OUTPUT" || true)"

# --- haseen keybinds list: Omarchy's searchable list -------------------------
capture haseen keybinds list --print
assert_status "--print lists" 0 "$STATUS"
assert_eq "--print: the Keybindings bind leads, then the rest" \
    "SUPER + SLASH                       → Keybindings" "$(head -1 <<<"$OUTPUT")"
assert_contains "--print: KEYS → description, padded to 35" "$OUTPUT" "SUPER + 1                           → Workspace 1"
assert_contains "--print: a bind without description shows its action" "$OUTPUT" "SUPER + 2                           → workspace 2"
assert_eq "--print: plain text, one row per bind" 8 "$(wc -l <<<"$OUTPUT")"
assert_not_contains "--print: no dispatch metadata" "$OUTPUT" "hl.dsp"

# The picker: what it is given, and what Enter on a row does. (Called as
# haseen-keybinds-list: `haseen` puts bin/ ahead of the stubbed picker.)
pick() { stub haseen-menu-select 'printf "%s\n" "$*" >"'"$SANDBOX"'/picker.args"; tee "'"$SANDBOX"'/picker.in" | '"$1"; }
pick 'grep -m1 "Workspace 1"'
rm -f "$SANDBOX/dispatch.log"
capture haseen-keybinds-list
assert_status "Enter on a Lua bind" 0 "$STATUS"
assert_eq "the list is Omarchy's size" "Keybindings --width 800 --height 500" "$(cat "$SANDBOX/picker.args")"
assert_eq "the list gets every row" 8 "$(wc -l <"$SANDBOX/picker.in")"
assert_eq "a Lua bind replays its dispatcher expression" 'dispatch hl.dsp.focus({ workspace = "1" })' "$(cat "$SANDBOX/dispatch.log")"

pick 'grep -m1 "Zoom out"'
rm -f "$SANDBOX/dispatch.log"
capture haseen-keybinds-list
assert_eq "an exec bind runs its command through hl.dsp.exec_cmd" 'dispatch hl.dsp.exec_cmd("uwsm-app -- zoom out")' "$(cat "$SANDBOX/dispatch.log")"

pick 'grep -m1 "workspace 2"'
rm -f "$SANDBOX/dispatch.log"
capture haseen-keybinds-list
assert_eq "a native bind runs its dispatcher" 'dispatch workspace 2' "$(cat "$SANDBOX/dispatch.log")"

pick 'grep -m1 "Copy"'
rm -f "$SANDBOX/dispatch.log"
capture haseen-keybinds-list
assert_status "a Lua function bind cannot be replayed" 1 "$STATUS"
assert_contains "and says why" "$OUTPUT" "cannot be replayed"
assert_eq "nothing is dispatched for it" "" "$(cat "$SANDBOX/dispatch.log" 2>/dev/null)"

pick 'grep -m1 "Workspace 1"'
capture haseen-keybinds-list --dry-run
assert_eq "--dry-run prints the dispatch" 'DRYRUN: hyprctl dispatch hl.dsp.focus({ workspace = "1" })' "$OUTPUT"
assert_eq "--dry-run dispatches nothing" "" "$(cat "$SANDBOX/dispatch.log" 2>/dev/null)"

pick 'exit 1'
capture haseen-keybinds-list
assert_status "closing the list is not an error" 0 "$STATUS"
assert_eq "closing the list dispatches nothing" "" "$(cat "$SANDBOX/dispatch.log" 2>/dev/null)"

# --- the shipped bindings ----------------------------------------------------
# init.lua runs under a stub hl that prints every bind as
# "MODS+KEY<TAB>description<TAB>command", modifiers sorted and upper-cased the
# way Hyprland matches them, so a reordered or re-cased combo still collides
# and keys built in loops (workspaces, directions) are counted too.
sandbox keybinds-shipped
stub_lua="$SANDBOX/hl-stub.lua"
cat >"$stub_lua" <<'EOF'
local function proxy(name)
  return setmetatable({}, {
    __index = function(_, k) return proxy(name .. "." .. k) end,
    __call = function(_, ...) return { dsp = name, args = { ... } } end,
  })
end
local function norm(keys)
  local parts = {}
  for p in keys:gmatch("[^+]+") do parts[#parts + 1] = p:match("^%s*(.-)%s*$"):upper() end
  local key = table.remove(parts)
  table.sort(parts)
  parts[#parts + 1] = key
  return table.concat(parts, "+")
end
hl = setmetatable({
  dsp = proxy("dsp"),
  bind = function(keys, d, opts)
    -- A Lua function is a valid dispatcher (Hyprland runs it on the key).
    local what = type(d) == "function" and "lua:function" or (d.dsp == "dsp.exec_cmd" and d.args[1] or d.dsp)
    print(norm(keys) .. "\t" .. tostring(opts and opts.description) .. "\t" .. what)
  end,
}, { __index = function() return function() end end })
EOF
capture lua -e "dofile('$stub_lua')" "$REPO/share/haseen/default/hypr/init.lua"
assert_status "the shipped config loads" 0 "$STATUS"
shipped="$OUTPUT"
# bound KEYS — "description<TAB>command" of the normalized combo KEYS.
bound() { awk -F'\t' -v k="$1" '$1 == k { print $2 "\t" $3 }' <<<"$shipped"; }

assert_eq "SUPER + SPACE opens the menu" $'Menu\thaseen menu' "$(bound SUPER+SPACE)"
assert_eq "SUPER + SHIFT + SPACE opens the app launcher" $'Launcher\thaseen shell ipc launcher toggle' "$(bound SHIFT+SUPER+SPACE)"
assert_eq "SUPER + ESCAPE opens the system menu" $'System menu\thaseen menu system' "$(bound SUPER+ESCAPE)"
assert_eq "the bar toggle moved to SUPER + ALT + SPACE" $'Toggle bar\thaseen bar toggle' "$(bound ALT+SUPER+SPACE)"
assert_eq "closing a panel moved to SUPER + CTRL + ESCAPE" $'Close panel\thaseen shell ipc panel close' "$(bound CTRL+SUPER+ESCAPE)"
# The style pickers sit on Omarchy's keys (default/hypr/bindings/utilities.lua):
# SUPER + CTRL + SPACE opened only "next background" before, so the background
# picker panel had no key at all.
assert_eq "SUPER + CTRL + SHIFT + SPACE opens the theme picker" \
    $'Theme picker\thaseen shell ipc panel toggle \'haseen.themepicker\'' "$(bound CTRL+SHIFT+SUPER+SPACE)"
assert_eq "SUPER + CTRL + SPACE opens the background picker" \
    $'Background picker\thaseen shell ipc panel toggle \'haseen.background\'' "$(bound CTRL+SUPER+SPACE)"
assert_eq "the next background moved to SUPER + CTRL + ALT + SPACE" \
    $'Next background\thaseen theme bg next' "$(bound ALT+CTRL+SUPER+SPACE)"
assert_eq "SUPER + CTRL + M opens the context menu (plan 062)" \
    $'Context menu\thaseen menu trigger.context' "$(bound CTRL+SUPER+M)"
# SUPER + SHIFT + F is Omarchy's file manager key; omarchy-launch-files opens
# Strata or the folder handler (plan 285, tests/test-omarchy-launch.sh).
assert_eq "SUPER + SHIFT + F opens the file manager" $'File manager\tomarchy-launch-files' "$(bound SHIFT+SUPER+F)"
# Every panel a key toggles is a shipped panel plugin.
for id in $(grep -o "panel toggle '[^']*'" <<<"$shipped" | cut -d"'" -f2 | sort -u); do
    assert_eq "bound panel $id is a shipped panel plugin" "panel" \
        "$(jq -r '.kinds[] | select(. == "panel")' "$REPO/share/haseen/shell/plugins/$id/manifest.json" 2>/dev/null)"
done
assert_eq "the system menu has one key" "SUPER+ESCAPE" "$(awk -F'\t' '$3 == "haseen menu system" { print $1 }' <<<"$shipped")"
assert_eq "the shipped config binds keys" true "$( (($(wc -l <<<"$shipped") > 60)) && echo true || echo false)"
assert_eq "no key is bound twice" "" "$(cut -f1 <<<"$shipped" | sort | uniq -d)"
# fcitx5's English <-> Arabic switch is a key Hyprland must leave alone, or the
# compositor takes it before fcitx5 sees it (plan 190).
# hypr_combo FCITX_KEY — Super+i as the stub prints it: SUPER+I, modifiers sorted.
hypr_combo() {
    local IFS=+ parts key
    read -ra parts <<<"$1"
    key="${parts[-1]}"
    unset 'parts[-1]'
    local mods
    mods="$(printf '%s\n' "${parts[@]}" | sed 's/^Control$/CTRL/' | tr '[:lower:]' '[:upper:]' | LC_ALL=C sort | tr '\n' '+')"
    printf '%s%s\n' "$mods" "${key^^}"
}
fcitx_keys="$(sed -n '/^\[Hotkey\/TriggerKeys\]/,/^\[/{s/^[0-9][0-9]*=//p;}' "$REPO/share/haseen/default/fcitx5/config")"
assert_eq "fcitx5's switch key is read as Hyprland writes it" "SUPER+I" "$(hypr_combo "$fcitx_keys")"
while IFS= read -r k; do
    assert_eq "fcitx5's switch $k is not a Hyprland bind" "" "$(bound "$(hypr_combo "$k")")"
done <<<"$fcitx_keys"
# Omarchy's universal clipboard chords: the owner's muscle memory for paste.
for k in C V X; do
    assert_eq "SUPER + $k is a universal clipboard key" "lua:function" "$(bound SUPER+$k | cut -f2)"
done
# What those chords send (plan 103). A terminal gets CTRL + SHIFT + C / V, the
# clipboard chord every tagged terminal binds by default; SHIFT + Insert would
# paste the primary selection and CTRL + Insert copies nothing in foot. The
# window rule's dynamic tag carries a trailing "*". Timers fire at once here,
# so each chord is one down and one up. The keys are key codes (C 54, V 55,
# X 53), which Hyprland finds under every layout, and a shell panel that has
# the keyboard gets CTRL even over a terminal (plan 143).
cat >"$SANDBOX/hl-chord.lua" <<'EOF'
local fns, active, layers = {}, nil, {}
local function proxy(name)
  return setmetatable({}, {
    __index = function(_, k) return proxy(name .. "." .. k) end,
    __call = function(_, ...) return { dsp = name, args = { ... } } end,
  })
end
hl = setmetatable({
  dsp = setmetatable({
    send_key_state = function(a) return { chord = a.state .. " " .. a.mods .. " " .. a.key } end,
  }, { __index = function(_, k) return proxy("dsp." .. k) end }),
  bind = function(keys, d) if type(d) == "function" then fns[keys] = d end end,
  dispatch = function(d) if d.chord then print(d.chord) end end,
  timer = function(f) f() end,
  get_active_window = function() return active end,
  get_layers = function() return layers end,
}, { __index = function() return function() end end })
function PRESS(keys, window, over)
  -- over == false: hl.get_layers() returns nil.
  active, layers = window, over ~= false and (over or {}) or nil
  local names = {}
  -- namespace(interactivity,layer): the same namespace pressed two ways reads
  -- differently.
  for _, l in ipairs(layers or {}) do
    names[#names + 1] = string.format("%s(%s,%s%s)", l.namespace, l.interactivity,
      l.layer, l.mapped and "" or ",unmapped")
  end
  print("-- " .. keys .. " in " .. (window and window.class or "nothing")
    .. (#names > 0 and ", layers " .. table.concat(names, " ") or "")
    .. (layers == nil and ", no layer list" or ""))
  fns[keys]()
end
EOF
capture lua -e "dofile('$SANDBOX/hl-chord.lua')" -e "dofile('$REPO/share/haseen/default/hypr/init.lua')
local foot = { class = 'foot', tags = { 'terminal*' } }
local browser = { class = 'helium', tags = {} }
PRESS('SUPER + C', foot); PRESS('SUPER + V', foot); PRESS('SUPER + X', foot)
PRESS('SUPER + C', browser); PRESS('SUPER + V', browser)
PRESS('SUPER + V', nil)"
assert_status "the clipboard chords run under the stub" 0 "$STATUS"
assert_eq "terminals copy and paste the clipboard with CTRL + SHIFT, other windows with CTRL" \
    "-- SUPER + C in foot|down CTRL SHIFT code:54|up CTRL SHIFT code:54|-- SUPER + V in foot|down CTRL SHIFT code:55|up CTRL SHIFT code:55|-- SUPER + X in foot|down CTRL code:53|up CTRL code:53|-- SUPER + C in helium|down CTRL code:54|up CTRL code:54|-- SUPER + V in helium|down CTRL code:55|up CTRL code:55|-- SUPER + V in nothing|down CTRL code:55|up CTRL code:55" \
    "$(paste -sd'|' <<<"$OUTPUT")"
assert_not_contains "no chord reaches for Insert" "$OUTPUT" "Insert"
# A focused layer is not the active window: a launcher over foot leaves foot
# active, and its Qt field ignores CTRL + SHIFT + V. Layers that hold the
# keyboard get CTRL: haseen's panels (a focus grab) and exclusive top or
# overlay layers. An on-demand layer without haseen's grab (a compat
# KeyboardPanel, a desktop widget, any other) can stay mapped while foot has
# the keyboard, so foot keeps its chord: CTRL + C there would interrupt.
# interactivity: 1 exclusive, 2 on demand; layer: 1 bottom, 2 top, 3 overlay.
capture lua -e "dofile('$SANDBOX/hl-chord.lua')" -e "dofile('$REPO/share/haseen/default/hypr/init.lua')
local foot = { class = 'foot', tags = { 'terminal*' } }
local function layer(ns, interactivity, level, mapped)
  return { namespace = ns, interactivity = interactivity, layer = level, mapped = mapped ~= false }
end
PRESS('SUPER + V', foot, { layer('haseen-bar', 0, 2), layer('haseen-panel', 2, 2) })
PRESS('SUPER + C', foot, { layer('haseen-overlay', 1, 3) })
PRESS('SUPER + V', foot, { layer('haseen-overlay', 2, 3) })
PRESS('SUPER + V', foot, { layer('haseen-polkit', 1, 3) })
PRESS('SUPER + C', foot, { layer('omarchy-keyboard-panel', 2, 2) })
PRESS('SUPER + C', foot, { layer('some-plugin-panel', 2, 2) })
PRESS('SUPER + V', foot, { layer('haseen-bar', 0, 2), layer('haseen-desktop-widget', 2, 1) })
PRESS('SUPER + V', foot, { layer('haseen-panel', 2, 2, false) })
PRESS('SUPER + V', foot, { layer('wallpaper', 1, 0) })
PRESS('SUPER + C', foot, false)"
assert_status "the panel chords run under the stub" 0 "$STATUS"
assert_eq "a haseen panel or exclusive layer with the keyboard gets CTRL, a terminal under anything else CTRL + SHIFT" \
    "-- SUPER + V in foot, layers haseen-bar(0,2) haseen-panel(2,2)|down CTRL code:55|up CTRL code:55|-- SUPER + C in foot, layers haseen-overlay(1,3)|down CTRL code:54|up CTRL code:54|-- SUPER + V in foot, layers haseen-overlay(2,3)|down CTRL code:55|up CTRL code:55|-- SUPER + V in foot, layers haseen-polkit(1,3)|down CTRL code:55|up CTRL code:55|-- SUPER + C in foot, layers omarchy-keyboard-panel(2,2)|down CTRL SHIFT code:54|up CTRL SHIFT code:54|-- SUPER + C in foot, layers some-plugin-panel(2,2)|down CTRL SHIFT code:54|up CTRL SHIFT code:54|-- SUPER + V in foot, layers haseen-bar(0,2) haseen-desktop-widget(2,1)|down CTRL SHIFT code:55|up CTRL SHIFT code:55|-- SUPER + V in foot, layers haseen-panel(2,2,unmapped)|down CTRL SHIFT code:55|up CTRL SHIFT code:55|-- SUPER + V in foot, layers wallpaper(1,0)|down CTRL SHIFT code:55|up CTRL SHIFT code:55|-- SUPER + C in foot, no layer list|down CTRL SHIFT code:54|up CTRL SHIFT code:54" \
    "$(paste -sd'|' <<<"$OUTPUT")"
assert_eq "every bind has a description" "" "$(awk -F'\t' '$2 == "nil" || $2 == ""' <<<"$shipped")"

# --- a user bind on a key haseen binds replaces it ---------------------------
# Hyprland stacks binds: a user's (or an Omarchy import's) SUPER + Q on top of
# haseen's would close two windows. haseen.rebind unbinds first.
cat >"$SANDBOX/hl-stack.lua" <<'LUA'
local binds = {}
local function norm(keys)
  local parts = {}
  for p in keys:gmatch("[^+]+") do parts[#parts + 1] = p:match("^%s*(.-)%s*$"):upper() end
  local key = table.remove(parts); table.sort(parts); parts[#parts + 1] = key
  return table.concat(parts, "+")
end
local function proxy(name)
  return setmetatable({}, { __index = function(_, k) return proxy(name .. "." .. k) end,
    __call = function(_, ...) return { dsp = name } end })
end
hl = setmetatable({
  dsp = proxy("dsp"),
  bind = function(keys) local k = norm(keys); binds[k] = (binds[k] or 0) + 1 end,
  unbind = function(keys) binds[norm(keys)] = nil end,
}, { __index = function() return function() end end })
function REPORT() for k, n in pairs(binds) do if n > 1 then print(k) end end end
LUA
capture lua -e "dofile('$SANDBOX/hl-stack.lua')" -e "dofile('$REPO/share/haseen/default/hypr/init.lua')
haseen.rebind('SUPER + Q', 'Close window', hl.dsp.window.close())
haseen.rebind('SUPER + A', 'Exposé', hl.dsp.event('x'))
REPORT()"
assert_status "rebind runs on top of the shipped config" 0 "$STATUS"
assert_eq "a rebound key fires one action, not two" "" "$OUTPUT"

# --- CapsLock through keyd (plan 160) -----------------------------------------
# While keyd runs, the sheet lists what keyd does with CapsLock, and a bind on
# the modifiers holding CapsLock sends reads CAPSLOCK + key: before, the sheet
# cut SUPER + SHIFT + CTRL + ALT + H off before its key. A sysroot has no
# running units, so its enabled keyd.service stands in for a running one.
sandbox keybinds-keyd
export HASEEN_PATH="$REPO/share/haseen"
root="$SANDBOX/root"
wants="$root/etc/systemd/system/multi-user.target.wants"
mkdir -p "$root/etc/keyd" "$wants"
cp "$HASEEN_PATH/default/keyd/default.conf" "$root/etc/keyd/default.conf"
touch "$wants/keyd.service"
export HASEEN_SYSROOT="$root"
cat >"$SANDBOX/binds.json" <<'JSON'
[
 {"has_description":true,"modmask":77,"submap":"","key":"H","keycode":0,"description":"Snap left","dispatcher":"__lua","arg":"1","repeat":false,"locked":false},
 {"has_description":true,"modmask":77,"submap":"","key":"BRACKETRIGHT","keycode":0,"description":"Snap top-right","dispatcher":"__lua","arg":"2","repeat":false,"locked":false},
 {"has_description":true,"modmask":73,"submap":"","key":"H","keycode":0,"description":"Three modifiers","dispatcher":"__lua","arg":"3","repeat":false,"locked":false},
 {"has_description":true,"modmask":13,"submap":"","key":"K","keycode":0,"description":"Meh key","dispatcher":"__lua","arg":"4","repeat":false,"locked":false}
]
JSON
export HASEEN_BINDS_FIXTURE="$SANDBOX/binds.json"
stub hyprctl 'case "$1" in
    binds) cat "$HASEEN_BINDS_FIXTURE" ;;
    dispatch) shift; printf "%s\n" "dispatch $*" >>"'"$SANDBOX"'/dispatch.log" ;;
esac'
combo_of() { jq -r --arg d "$1" '.[] | select(.description == $d) | .combo' <<<"$OUTPUT"; }

capture haseen keybinds --json
assert_status "keyd's CapsLock: the sheet reads" 0 "$STATUS"
assert_eq "a hyper bind reads CAPSLOCK + its key" "CAPSLOCK + H" "$(combo_of "Snap left")"
assert_eq "the longest CapsLock key" "CAPSLOCK + BRACKETRIGHT" "$(combo_of "Snap top-right")"
assert_eq "its mods stay the modifiers Hyprland matches" '["SUPER","SHIFT","CTRL","ALT"]' \
    "$(jq -c '.[] | select(.description == "Snap left") | .mods' <<<"$OUTPUT")"
assert_eq "three of the four modifiers are not CapsLock" "SUPER + SHIFT + ALT + H" "$(combo_of "Three modifiers")"
assert_eq "CapsLock's own rows: hold, under RightAlt, tap" \
    '[["CAPSLOCK","Hold for SUPER+SHIFT+CTRL+ALT"],["RIGHT ALT + CAPSLOCK","Press for CAPSLOCK"],["CAPSLOCK","Tap for ESCAPE"]]' \
    "$(jq -c '[.[] | select(.category == "CapsLock") | [.combo, .description]]' <<<"$OUTPUT")"
assert_eq "a CapsLock row is keyd's, with its keyd line as the action" '{"dispatcher":"keyd","action":"overload(hyper, esc)"}' \
    "$(jq -c '[.[] | select(.description == "Tap for ESCAPE")][0] | {dispatcher, action}' <<<"$OUTPUT")"
assert_eq "RightAlt's layer row names its key and the key held with it" '{"key":"CAPSLOCK","mods":["RIGHT ALT"]}' \
    "$(jq -c '.[] | select(.description == "Press for CAPSLOCK") | {key, mods}' <<<"$OUTPUT")"

capture haseen keybinds
assert_contains "the terminal sheet has a CapsLock section" "$OUTPUT" $'\nCapsLock\n'
assert_contains "the terminal sheet shows CAPSLOCK + key" "$OUTPUT" "CAPSLOCK + H"

# The menu's list shows the rows too, and a keyd row is never dispatched.
capture haseen keybinds list --print
assert_contains "the list shows a CapsLock bind" "$OUTPUT" "CAPSLOCK + H"
assert_contains "the list shows keyd's tap" "$OUTPUT" "Tap for ESCAPE"
stub haseen-menu-select 'grep -m1 "Tap for ESCAPE"'
rm -f "$SANDBOX/dispatch.log"
capture haseen-keybinds-list
assert_status "Enter on a keyd row" 1 "$STATUS"
assert_contains "and says it is keyd's" "$OUTPUT" "keyd remaps this key"
assert_eq "nothing is dispatched for it" "" "$(cat "$SANDBOX/dispatch.log" 2>/dev/null)"
capture haseen-keybinds-list --dry-run
assert_eq "--dry-run says the same" "DRYRUN: nothing (a key keyd remaps)" "$OUTPUT"

# keyd off (`haseen setup keyd off` keeps the config): the plain modifiers.
command rm -f "$wants/keyd.service"
capture haseen keybinds --json
assert_eq "keyd off: the bind reads its four modifiers" "SUPER + SHIFT + CTRL + ALT + H" "$(combo_of "Snap left")"
assert_eq "keyd off: no CapsLock rows" 0 "$(jq '[.[] | select(.category == "CapsLock")] | length' <<<"$OUTPUT")"
touch "$wants/keyd.service"

# CapsLock held as one modifier: SUPER + CTRL is pressed with those keys.
printf '[main]\ncapslock = overload(control, esc)\n' >"$root/etc/keyd/default.conf"
capture haseen keybinds --json
assert_eq "a one-modifier hold renames nothing" "SUPER + SHIFT + CTRL + ALT + H" "$(combo_of "Snap left")"
assert_eq "a one-modifier hold is listed" '["Hold for CTRL","Tap for ESCAPE"]' \
    "$(jq -c '[.[] | select(.category == "CapsLock") | .description]' <<<"$OUTPUT")"

# Three modifiers (a "meh" layer) are a CapsLock chord too.
printf '[main]\ncapslock = layer(meh)\n\n[meh:C-A-S]\n' >"$root/etc/keyd/default.conf"
capture haseen keybinds --json
assert_eq "a three-modifier hold names its binds CAPSLOCK" "CAPSLOCK + K" "$(combo_of "Meh key")"
assert_eq "and leaves the hyper binds alone" "SUPER + SHIFT + CTRL + ALT + H" "$(combo_of "Snap left")"

# Anything else keyd does is listed by its keyd line.
printf '[main]\ncapslock = overload(nav, macro(a b))\n' >"$root/etc/keyd/default.conf"
capture haseen keybinds --json
assert_eq "an action the sheet cannot name shows as keyd wrote it" '[["CAPSLOCK","","overload(nav, macro(a b))"]]' \
    "$(jq -c '[.[] | select(.category == "CapsLock") | [.combo, .description, .action]]' <<<"$OUTPUT")"

# A layer keyd gives no modifiers holds none: it is listed by its keyd line.
printf '[main]\ncapslock = overload(nav, esc)\n\n[nav:layout]\n' >"$root/etc/keyd/default.conf"
capture haseen keybinds --json
assert_eq "a layer without modifiers is not a hold for nothing" '[["CAPSLOCK","Tap for ESCAPE","overload(nav, esc)"]]' \
    "$(jq -c '[.[] | select(.category == "CapsLock") | [.combo, .description, .action]]' <<<"$OUTPUT")"

# Keys bound twice: keyd keeps the last binding and a layer's first modifiers.
printf '[main]\ncapslock = esc\ncapslock = overload(hyper, esc)\n\n[hyper:C-M-A-S]\n[hyper:C]\n' >"$root/etc/keyd/default.conf"
capture haseen keybinds --json
assert_eq "the last binding of CapsLock counts" '["Hold for SUPER+SHIFT+CTRL+ALT","Tap for ESCAPE"]' \
    "$(jq -c '[.[] | select(.category == "CapsLock") | .description]' <<<"$OUTPUT")"
assert_eq "and the layer's first modifiers" "CAPSLOCK + H" "$(combo_of "Snap left")"
printf '[main]\ncapslock+rightalt = a\nrightalt+capslock = b\ncapslock = layer(nav)\n\n[nav]\n[nav:C]\n' >"$root/etc/keyd/default.conf"
capture haseen keybinds --json
assert_eq "a chord is its keys in any order, and a header without modifiers is a layer's first" \
    '[["CAPSLOCK","","layer(nav)"],["RIGHT ALT + CAPSLOCK","Press together for B","b"]]' \
    "$(jq -c '[.[] | select(.category == "CapsLock") | [.combo, .description, .action]]' <<<"$OUTPUT")"
# A + line in [main] is a chord, both keys within keyd's chord_timeout, so the
# sheet says so; held under another modifier it is that modifier's layer
# (plan 190: the shipped RightAlt + CapsLock was a chord and read as a hold).
printf '[main]\nrightalt+capslock = capslock\n\n[control]\ncapslock = esc\n\n[shift]\nx = y\n' >"$root/etc/keyd/default.conf"
capture haseen keybinds --json
assert_eq "a chord is pressed together, a layer's key while its modifier is held" \
    '[["CTRL + CAPSLOCK","Press for ESCAPE"],["RIGHT ALT + CAPSLOCK","Press together for CAPSLOCK"]]' \
    "$(jq -c '[.[] | select(.category == "CapsLock") | [.combo, .description]]' <<<"$OUTPUT")"
# keyd names a layer by its header up to the first colon, and compares names
# case-sensitively (config_get_layer_index's strcmp in keyd 2.6.0's config.c):
# [altgr:G] is RightAlt's layer, [AltGr] a new layer no key holds.
printf '[main]\n\n[altgr:G]\ncapslock = capslock\n\n[Control]\ncapslock = esc\n' >"$root/etc/keyd/default.conf"
capture haseen keybinds --json
assert_eq "a modifier layer's header may carry its modifiers, and its name is case-sensitive" \
    '[["RIGHT ALT + CAPSLOCK","Press for CAPSLOCK"]]' \
    "$(jq -c '[.[] | select(.category == "CapsLock") | [.combo, .description]]' <<<"$OUTPUT")"
printf '[main]\ncapslock = overload(hyper, esc)\ncapslock+shift = overload(control, esc)\n\n[hyper:CMAS]\n[control:A]\n' >"$root/etc/keyd/default.conf"
capture haseen keybinds --json
assert_eq "a modifier set keyd cannot read holds none" "SUPER + SHIFT + CTRL + ALT + H" "$(combo_of "Snap left")"
assert_eq "and a built-in layer keeps its own modifier" '["Hold for CTRL","Tap for ESCAPE","Tap for ESCAPE"]' \
    "$(jq -c '[.[] | select(.category == "CapsLock") | .description]' <<<"$OUTPUT")"
printf '[main]\ncapslock = overload(hyper, esc)\ncapslock+shift = layer(nav)\n\n[hyper::C-M-A-S-]\n[nav:C:x]\n' >"$root/etc/keyd/default.conf"
capture haseen keybinds --json
assert_eq "a modifier set may follow an empty field and end in a dash" "CAPSLOCK + H" "$(combo_of "Snap left")"
assert_eq "and ends at a second colon" '["Hold for CTRL","Hold for SUPER+SHIFT+CTRL+ALT","Tap for ESCAPE"]' \
    "$(jq -c '[.[] | select(.category == "CapsLock") | .description]' <<<"$OUTPUT")"

# A unit linked under requires/ is enabled too, as `haseen setup keyd status` reads it.
cp "$HASEEN_PATH/default/keyd/default.conf" "$root/etc/keyd/default.conf"
command rm -f "$wants/keyd.service"
mkdir -p "$root/etc/systemd/system/graphical.target.requires"
touch "$root/etc/systemd/system/graphical.target.requires/keyd.service"
capture haseen keybinds --json
assert_eq "a required keyd.service counts as enabled" "CAPSLOCK + H" "$(combo_of "Snap left")"

# The live machine: keyd counts only while systemd says it runs.
unset HASEEN_SYSROOT
stub systemctl 'printf "%s\n" "$*" >>"'"$SANDBOX"'/systemctl.log"; exit 3'
capture haseen keybinds --json
assert_contains "the live machine asks systemd whether keyd runs" "$(cat "$SANDBOX/systemctl.log")" "is-active --quiet keyd.service"
assert_eq "keyd not running: no CapsLock rows" 0 "$(jq '[.[] | select(.category == "CapsLock")] | length' <<<"$OUTPUT")"

# --- the sheet: empty states and keyboard scrolling (plan 232) ----------------
QS_BIN=${QS_BIN:-/usr/bin/qs}
if [[ ! -x $QS_BIN ]]; then
    echo "  skip: qs missing; the sheet's engine scenario not run" >&2
    return 0
fi
sandbox keybinds-sheet
mkdir -p "$SANDBOX/run" "$XDG_CONFIG_HOME/haseen"
chmod 700 "$SANDBOX/run"
printf '#!/bin/sh\necho "Hyprland is not answering (hyprctl binds)" >&2\nexit 1\n' >"$SANDBOX/fake-haseen"
chmod +x "$SANDBOX/fake-haseen"
harness="$SANDBOX/shell"
mkdir -p "$harness"
for entry in "$REPO"/share/haseen/shell/*; do
    [[ $(basename "$entry") == shell.qml ]] || ln -s "$entry" "$harness/$(basename "$entry")"
done
cat >"$harness/shell.qml" <<'QML'
import QtQuick
import Quickshell
import qs.Haseen
import "plugins/haseen.keybinds" as Keybinds
import "plugins/haseen.keybinds/Sheet.js" as Sheet
ShellRoot {
    id: probe

    property var out: ({})
    property int step: 0
    property var reader: null
    property var missing: null
    readonly property var keys: ({ up: Qt.Key_Up, down: Qt.Key_Down, pageUp: Qt.Key_PageUp, pageDown: Qt.Key_PageDown, home: Qt.Key_Home, end: Qt.Key_End })

    function put(key: string, value: var): void {
        const next = Object.assign({}, probe.out);
        next[key] = value;
        probe.out = next;
    }

    Component {
        id: readerComponent
        Keybinds.Reader {}
    }

    Timer {
        interval: 200
        repeat: true
        running: true
        onTriggered: {
            if (probe.step === 0) {
                probe.reader = readerComponent.createObject(null, { cli: Quickshell.env("FAKE_HASEEN") });
                // Rows an earlier read left.
                probe.reader.binds = [{ combo: "SUPER + A", description: "Alpha", action: "", category: "Shell" }];
                probe.reader.read();
                probe.put("reading", [probe.reader.reading, Sheet.emptyState(0, probe.reader.error, probe.reader.reading, "")]);
                probe.put("escape", [Sheet.escapeAction("zz"), Sheet.escapeAction(" "), Sheet.escapeAction("")]);
                // A CLI that cannot start at all.
                probe.missing = readerComponent.createObject(null, { cli: "/nonexistent/haseen" });
                probe.missing.read();
                probe.step = 1;
            } else if (probe.step >= 1 && probe.step < 20 && (probe.reader.reading || probe.missing.reading)) {
                probe.step++;
            } else if (probe.step >= 1 && probe.step < 21) {
                probe.put("missing", [probe.missing.reading, probe.missing.error]);
                const r = probe.reader;
                probe.put("failed", [r.error, r.binds.length, Sheet.emptyState(0, r.error, r.reading, ""), Sheet.emptyState(1, r.error, r.reading, "")]);
                probe.put("states", [Sheet.emptyState(0, "", false, " zzzz "), Sheet.emptyState(0, "", false, ""), Sheet.emptyState(3, "", false, "zzzz")]);
                const y = (key, ctrl, at, content) => Sheet.scrolledY(key, ctrl, at, 100, content, 20, probe.keys);
                // A 100 px view of a 500 px sheet, 20 px rows.
                probe.put("scroll", [y(Qt.Key_PageDown, false, 0, 500), y(Qt.Key_End, true, 0, 500), y(Qt.Key_Down, false, 390, 500),
                    y(Qt.Key_Up, false, 10, 500), y(Qt.Key_Home, true, 250, 500), y(Qt.Key_Home, false, 250, 500), y(Qt.Key_PageDown, false, 0, 50)]);
                probe.step = 21;
                quit.start();
            }
        }
    }

    Timer {
        id: quit
        interval: 500
        onTriggered: {
            console.warn("RESULT " + JSON.stringify(probe.out));
            Qt.quit();
        }
    }
}
QML
setsid env HOME="$HOME" HASEEN_PATH="$REPO/share/haseen" FAKE_HASEEN="$SANDBOX/fake-haseen" XDG_RUNTIME_DIR="$SANDBOX/run" \
    QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
    timeout -k 5 60 "$QS_BIN" -p "$harness" >"$SANDBOX/sheet.out" 2>&1 &
group=$!
STATUS=0
wait "$group" || STATUS=$?
kill -- -"$group" 2>/dev/null || true
OUTPUT="$(cat "$SANDBOX/sheet.out")"
assert_status "the sheet runs in the real engine" 0 "$STATUS"
RESULT="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | head -1)"
r() { jq -c "$1" <<<"${RESULT:-null}"; }
assert_eq "sheet: a read in progress says so" '[true,"reading"]' "$(r .reading)"
assert_eq "sheet: a failed read keeps the rows it had and the CLI's reason, the sheet's text when no row shows" \
    '["Hyprland is not answering (hyprctl binds)",1,"error",""]' "$(r .failed)"
assert_eq "sheet: a search with no match says so; an empty query or rows say nothing" '["nomatch","",""]' "$(r .states)"
assert_eq "sheet: PageDown a page, Ctrl+End the bottom, Down and Up a row held at the ends, Ctrl+Home the top; plain Home stays with the field" \
    "[100,400,400,0,0,-1,0]" "$(r .scroll)"
overlay="$(cat "$REPO/share/haseen/shell/plugins/haseen.keybinds/Overlay.qml")"
assert_eq "sheet: a CLI that cannot start ends the read with an error" '[false,"Could not read the key bindings"]' "$(r .missing)"
assert_contains "sheet: a failed read's reason is the field's hint only while rows show" "$overlay" 'hint: reader.error !== "" && rows.length > 0 ? reader.error :'
for text in 'I18n.tr("Reading key bindings…")' 'I18n.tr("No bindings match \"%1\"", query.trim())' 'Sheet.scrolledY(event.key'; do
    assert_contains "sheet: Overlay.qml uses $text" "$overlay" "$text"
done
assert_eq "sheet: Escape clears a typed query (spaces too), then closes" '["clear","clear","close"]' "$(r .escape)"
assert_contains "sheet: Escape asks the sheet's rule, given the field's text" "$overlay" "Sheet.escapeAction(search.text)"
assert_contains "sheet: it draws on the menu's card" "$overlay" "MenuCard {"
assert_eq "sheet: no dim, no card of its own, no color outside the [menu] tokens" "" \
    "$(grep -nE 'Theme\.(background|surface|foreground|muted|accent|border)\b|opacity: 0\.75|scrim' "$REPO/share/haseen/shell/plugins/haseen.keybinds/Overlay.qml" | grep -vE '^[0-9]+:\s*//' || true)"
assert_eq "the sheet loads without a warning" "" "$(grep -E 'qml.*(TypeError|ReferenceError|Cannot|Binding loop|Unable to assign)' <<<"$OUTPUT" || true)"

# --- the sheet's window (plan 240) -------------------------------------------
# Offscreen there is no layer shell, so a copy of Overlay.qml runs in a plain
# window: PanelWindow becomes a FloatingWindow, the layer-shell lines go, the
# CLI is the fixture and two hooks hand the window and the Escape shortcut to
# the probe. Everything else is the shipped file.
sandbox keybinds-card
mkdir -p "$SANDBOX/run" "$SANDBOX/shell/sheet"
chmod 700 "$SANDBOX/run"
harness="$SANDBOX/shell"
for entry in "$REPO"/share/haseen/shell/*; do
    [[ $(basename "$entry") == shell.qml ]] || ln -s "$entry" "$harness/$(basename "$entry")"
done
sheet="$REPO/share/haseen/shell/plugins/haseen.keybinds"
cp "$sheet/Reader.qml" "$sheet/Sheet.js" "$harness/sheet/"
sed -e 's/^        PanelWindow {$/        FloatingWindow {\n            implicitWidth: 1280\n            implicitHeight: 800/' \
    -e '/WlrLayershell\./d' -e '/exclusionMode:/d' -e '/^            anchors\.\(top\|bottom\|left\|right\): true$/d' \
    -e 's|^    readonly property string cli: .*|    property string cli: Quickshell.env("FAKE_HASEEN")\n    property var probeWindow: null\n    property var probeEscape: null|' \
    -e 's/^            id: window$/            id: window\n            Component.onCompleted: root.probeWindow = window/' \
    -e 's/^                sequence: "Escape"$/                sequence: "Escape"\n                Component.onCompleted: root.probeEscape = this/' \
    "$sheet/Overlay.qml" >"$harness/sheet/Overlay.qml"
assert_eq "card harness: the copy differs only in the window and the hooks" 4 "$(grep -c 'probe' "$harness/sheet/Overlay.qml")"
cat >"$SANDBOX/fake-haseen" <<'SH'
#!/bin/sh
printf '%s\n' '[{"combo":"SUPER + SPACE","description":"Launcher","action":"","category":"Shell"},{"combo":"PRINT","description":"Screenshot region","action":"","category":"Capture"}]'
SH
chmod +x "$SANDBOX/fake-haseen"
cat >"$harness/shell.qml" <<'QML'
import QtQuick
import Quickshell
import qs.Haseen
import "sheet" as Sheet
ShellRoot {
    id: probe

    property var out: ({})
    property var sheet: null
    property int step: 0

    function put(key: string, value: var): void {
        const next = Object.assign({}, probe.out);
        next[key] = value;
        probe.out = next;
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

    Component {
        id: sheetComponent
        Sheet.Overlay {
            pluginId: "haseen.keybinds"
        }
    }

    Timer {
        interval: 200
        repeat: true
        running: true
        onTriggered: {
            if (probe.step === 0 && Plugins.ready) {
                probe.sheet = sheetComponent.createObject(null, { settings: {} });
                probe.sheet.show();
                probe.step = 1;
            } else if (probe.step >= 1 && probe.step < 40 && (probe.sheet.binds.length === 0 || !probe.sheet.probeWindow)) {
                probe.step++;
            } else if (probe.step >= 1 && probe.step < 41) {
                const content = probe.sheet.probeWindow.contentItem;
                const card = probe.find(content, c => c.contentTop !== undefined && c.ringBorder !== undefined);
                probe.put("card", card ? [String(card.color) === String(Theme.menu.background), card.radius === Theme.radius] : null);
                // Nothing fills the window behind the card: its other child
                // is the click-outside area, which draws nothing.
                probe.put("noDim", content.children.filter(c => c !== card).every(c => c.color === undefined));
                const field = probe.find(content, c => c.cursorPosition !== undefined);
                field.text = "laun";
                probe.put("typed", [probe.sheet.query, probe.sheet.rows.length]);
                probe.sheet.probeEscape.activated();
                probe.put("firstEscape", [field.text, probe.sheet.query, probe.sheet.shown]);
                probe.sheet.probeEscape.activated();
                probe.put("secondEscape", probe.sheet.shown);
                probe.step = 41;
                quit.start();
            }
        }
    }

    Timer {
        id: quit
        interval: 300
        onTriggered: {
            console.warn("RESULT " + JSON.stringify(probe.out));
            Qt.quit();
        }
    }
}
QML
setsid env HOME="$HOME" HASEEN_PATH="$REPO/share/haseen" FAKE_HASEEN="$SANDBOX/fake-haseen" XDG_RUNTIME_DIR="$SANDBOX/run" \
    QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
    timeout -k 5 60 "$QS_BIN" -p "$harness" >"$SANDBOX/card.out" 2>&1 &
group=$!
STATUS=0
wait "$group" || STATUS=$?
kill -- -"$group" 2>/dev/null || true
OUTPUT="$(cat "$SANDBOX/card.out")"
assert_status "the sheet's window runs in the real engine" 0 "$STATUS"
RESULT="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | head -1)"
assert_eq "sheet: it draws on the menu's card, [menu] background and Hyprland's rounding" '[true,true]' "$(r .card)"
assert_eq "sheet: nothing dims the screen behind it" true "$(r .noDim)"
assert_eq "sheet: a typed query filters it" '["laun",2]' "$(r .typed)"
assert_eq "sheet: the first Escape clears the query and keeps it open" '["","",true]' "$(r .firstEscape)"
assert_eq "sheet: the second Escape closes it" false "$(r .secondEscape)"
assert_eq "the sheet's window loads without a warning" "" "$(grep -E 'qml.*(TypeError|ReferenceError|Cannot|Binding loop|Unable to assign)' <<<"$OUTPUT" || true)"
