# shellcheck shell=bash
# haseen:covers bin/haseen-{gestures-apply,import-omarchy} share/haseen/VERSION
# haseen:covers share/haseen/default/nvim/** share/haseen/default/shell.json
# haseen:covers share/haseen/layers/theme/{omarchy-assets.txt,theme-lib.sh}
# haseen:covers share/haseen/lib/{gestures,omarchy-import}.sh share/haseen/shell/lib/plugin.sh
# haseen:covers share/haseen/shell/plugins/*/manifest.json
# haseen:covers share/haseen/shell/plugins/haseen.gestures/** tests/fixtures/omarchy-import/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# haseen import omarchy: an Omarchy 4 user's shell.json (the real shape, with
# public city-level coordinates), branding, hooks, themes and Hyprland files
# become haseen's files; what has no equivalent is reported; Omarchy's own
# files are never touched; a re-run changes nothing.
IMPORT_FIXTURE="$FIXTURES/omarchy-import"

# import_sandbox NAME — a home holding an Omarchy setup where the command
# looks by default: ~/.config/omarchy, a ~/.config/hypr.omarchy-* backup and
# ~/.local/state/omarchy.
import_sandbox() {
    sandbox "$1"
    mkdir -p "$XDG_CONFIG_HOME" "$XDG_STATE_HOME"
    cp -R "$IMPORT_FIXTURE/omarchy" "$XDG_CONFIG_HOME/omarchy"
    cp -R "$IMPORT_FIXTURE/hypr.omarchy-20261006" "$XDG_CONFIG_HOME/"
    cp -R "$IMPORT_FIXTURE/state/omarchy" "$XDG_STATE_HOME/omarchy"
    export HASEEN_SYSROOT="$IMPORT_FIXTURE/sysroot"
    HC="$XDG_CONFIG_HOME/haseen"
    HY="$XDG_CONFIG_HOME/hypr"
}

# tree_sum DIR... — contents and modes of every file, for "nothing changed".
# The shell.json lock every writer shares is not content.
tree_sum() {
    local d
    for d in "$@"; do
        [[ -e $d ]] || continue
        find "$d" -type f ! -name .shell.json.lock -printf '%p %m\n' -exec sha256sum {} \;
    done | LC_ALL=C sort | sha256sum
}
omarchy_sum() { tree_sum "$XDG_CONFIG_HOME/omarchy" "$XDG_CONFIG_HOME/hypr.omarchy-20261006" "$XDG_STATE_HOME/omarchy"; }
haseen_sum() { tree_sum "$HC" "$HY"; }
cfg() { jq -c "$1" "$HC/shell.json"; }

# --- dry run: prints the plan, writes nothing --------------------------------
import_sandbox omarchy-import-dry
before="$(omarchy_sum)"
capture "$REPO/bin/haseen-import-omarchy" --dry-run
assert_status "dry run succeeds" 0 "$STATUS"
assert_dry_pure "import" "$OUTPUT"
assert_contains "dry run shows the shell.json it would write" "$OUTPUT" '"haseen.workspaces"'
assert_contains "dry run shows the bindings it would write" "$OUTPUT" 'haseen.rebind("SUPER + H"'
assert_eq "dry run creates no haseen config" "absent" "$([[ -e $HC || -e $HY ]] && echo present || echo absent)"
assert_eq "dry run leaves Omarchy's files alone" "$before" "$(omarchy_sum)"
assert_contains "dry run shows it would apply the gestures it carried over" "$OUTPUT" "DRYRUN: $REPO/bin/haseen-gestures-apply"
assert_eq "and renders no gestures" "absent" \
    "$([[ -e $XDG_STATE_HOME/haseen/toggles/hypr/gestures.lua ]] && echo present || echo absent)"

# --- first import into an empty haseen config ---------------------------------
import_sandbox omarchy-import
before="$(omarchy_sum)"
capture "$REPO/bin/haseen-import-omarchy"
assert_status "import succeeds" 0 "$STATUS"
assert_eq "Omarchy's files are untouched" "$before" "$(omarchy_sum)"

assert_eq "bar position and transparency carry over" '["top",false]' "$(cfg '[.bar.position, .bar.transparent]')"
# Omarchy's menu button is haseen.logo, the mark that opens haseen's menu,
# and its keyboard-layout widget haseen.kblayout (plan 200).
assert_eq "left section: built-ins mapped (the menu button to the logo), add-ons kept, order kept" \
    '["haseen.logo","haseen.workspaces","agx.screen-time","t1nk33r.active-window"]' "$(cfg .bar.left)"
assert_eq "center section: indicators and the keyboard layout keep their slot, dropped built-ins leave no gap" \
    '["haseen.indicators","haseen.clock","t1nk33r.omaprayers","haseen.kblayout","haseen.weather","t1nk33r.privacy"]' "$(cfg .bar.center)"
assert_eq "the keyboard-layout widget, off by default, is turned on" "true" "$(cfg '.plugins["haseen.kblayout"].enabled')"
assert_eq "Omarchy's indicators settings would carry; none set, none written" "null" "$(cfg '.plugins["haseen.indicators"]')"
# Omarchy's bar always carried notification state; the pager bell takes that
# place right after the tray (haseen.tray leads bar.right; nothing goes before
# it) and shows even with nothing held back.
assert_eq "right section starts with the tray, then the pager bell, and ends with the power add-on" \
    '["haseen.tray","haseen.pager","t1nk33r.power",15]' "$(cfg '[.bar.right[0], .bar.right[1], .bar.right[-1], (.bar.right | length)]')"
assert_eq "the imported bell always shows" "true" "$(cfg '.plugins["haseen.pager"].settings.alwaysShow')"
assert_eq "right section maps bluetooth, network and audio in place" \
    '["haseen.bluetooth","haseen.network","haseen.audio"]' "$(cfg '.bar.right[10:13]')"
# haseen.gestures is the native port of omagesture; the original's panel would
# rewrite ~/.config/hypr/hyprland.lua and fight the port over the gestures.
assert_eq "omagesture is replaced in place by haseen.gestures, settings kept" \
    '["haseen.gestures",{"g3Up":"none","g3Down":"none"},null,null]' \
    "$(cfg '[.bar.right[6], .plugins["haseen.gestures"].settings, (.bar | [.left, .center, .right] | add | index("io.github.heroesofcode.omagesture")), .plugins["io.github.heroesofcode.omagesture"]]')"
assert_eq "the carried-over gestures are rendered into Hyprland (haseen gestures apply)" "present" \
    "$([[ -s $XDG_STATE_HOME/haseen/toggles/hypr/gestures.lua ]] && echo present || echo absent)"
assert_eq "clock formats carry over (Qt formats in both)" \
    '{"format":"dddd HH:mm","verticalFormat":"HH\n—\nmm"}' "$(cfg '.plugins["haseen.clock"].settings')"
assert_eq "add-on settings pass through under the same id, enabled" \
    '[true,"Riyadh",4,"Asia/Riyadh"]' \
    "$(cfg '.plugins["t1nk33r.omaprayers"] | [.enabled, .settings.locationLabel, .settings.calculationMethod, .settings.timezone]')"
assert_eq "OmaStats gives way to haseen.sysusage in the same slot" '["haseen.pager","haseen.sysusage"]' "$(cfg '.bar.right[1:3]')"
assert_eq "and is neither listed nor enabled under its own id" "null" "$(cfg '.plugins["crmne.omastats"]')"
assert_eq "per-widget settings never leak the id key" "null" "$(cfg '.plugins["t1nk33r.power"].settings.id')"
assert_eq "weather is turned on with Omarchy's stored location" \
    '[true,"24.7136,46.6753"]' "$(cfg '.plugins["haseen.weather"] | [.enabled, .settings.location]')"
assert_eq "idle screensaver and lock seconds go to haseen.idle" \
    '{"screensaverAfter":150,"lockAfter":300}' "$(cfg '.plugins["haseen.idle"].settings')"
assert_eq "Omarchy's service plugins are enabled after haseen's own services" \
    '[true,true,true,"io.github.sumanthmukkala.hot-corners","expose.window-overview"]' \
    "$(cfg '[(.services | index("haseen.lock") != null), .plugins["io.github.sumanthmukkala.hot-corners"].enabled, .plugins["expose.window-overview"].enabled, .services[-2], .services[-1]]')"
merged="$(jq -c --slurpfile u "$HC/shell.json" '. * $u[0] | .bar.left' "$HASEEN_PATH/default/shell.json")"
assert_eq "the running shell's merged config shows the imported bar" \
    '["haseen.logo","haseen.workspaces","agx.screen-time","t1nk33r.active-window"]' "$merged"
assert_contains "the menu button is listed as mapped" "$OUTPUT" "bar: omarchy.menu -> haseen.logo"
assert_contains "and the keyboard layout" "$OUTPUT" "bar: omarchy.keyboard-layout -> haseen.kblayout"
assert_not_contains "neither is called one without an equivalent" "$OUTPUT" "omarchy.menu: Omarchy built-in"
assert_not_contains "the keyboard layout neither" "$OUTPUT" "omarchy.keyboard-layout: Omarchy built-in"

for item in "omarchy.system-update: Omarchy built-in" \
    "omarchy.clock: setting formatAlt has no haseen equivalent" "bar.centerAnchor (omarchy.clock)" \
    "crmne.omastats"; do
    assert_contains "reported: ${item%%:*}" "$OUTPUT" "$item"
done
assert_not_contains "a plugin Omarchy provides is not called missing" "$OUTPUT" "t1nk33r.active-window: plugin not installed"

assert_eq "custom screensaver text is copied" "$(cat "$XDG_CONFIG_HOME/omarchy/branding/screensaver.txt")" \
    "$(cat "$HC/branding/screensaver.txt" 2>/dev/null)"
assert_eq "Omarchy's stock about art is not" "absent" "$([[ -e $HC/branding/about.txt ]] && echo present || echo absent)"
assert_contains "and that is reported" "$OUTPUT" "branding/about.txt: Omarchy's stock art"

assert_eq "a plain post-update hook lands in haseen's hook dir, executable" "yes" \
    "$([[ -x $HC/hooks/post-update.d/notify-done ]] && echo yes || echo no)"
assert_eq "a plain theme-set hook file too" "yes" "$([[ -x $HC/hooks/theme-set ]] && echo yes || echo no)"
assert_eq "a hook that runs Omarchy commands does not" "absent" \
    "$([[ -e $HC/hooks/post-update.d/setup-agent.hook ]] && echo present || echo absent)"
assert_contains "it is reported" "$OUTPUT" "hooks/post-update.d/setup-agent.hook: runs Omarchy commands"
assert_contains "an event haseen does not fire is reported" "$OUTPUT" "hooks/battery-low.d/beep: haseen has no battery-low event"
assert_eq "samples stay behind silently" "absent" "$([[ -e $HC/hooks/post-boot.d ]] && echo present || echo absent)"
assert_not_contains "samples are not reported" "$OUTPUT" "weather.sample"

assert_eq "a user theme with colors.toml is copied whole" "yes" \
    "$([[ -f $HC/themes/dune/colors.toml && -f $HC/themes/dune/backgrounds/1-dune.txt ]] && echo yes || echo no)"
assert_contains "a theme without colors.toml is reported" "$OUTPUT" "themes/no-colors: no colors.toml"
assert_eq "and not copied" "absent" "$([[ -e $HC/themes/no-colors ]] && echo present || echo absent)"

binds="$(cat "$HY/bindings.lua" 2>/dev/null)"
assert_contains "o.bind becomes haseen.rebind, so it replaces a haseen default on the same key" "$binds" 'haseen.rebind("SUPER + H", "Move focus left", hl.dsp.focus({ direction = "left" }))'
assert_contains "binds inside loops are translated" "$binds" '	haseen.rebind("SUPER + SHIFT + " .. key'
assert_contains "o.launch becomes haseen.launch" "$binds" 'haseen.rebind("SUPER + SHIFT + Z", "Browser", haseen.launch("zen-browser"))'
assert_contains "{ launch = … } becomes haseen.launch" "$binds" "haseen.rebind(\"SUPER + SHIFT + F\", \"File manager\", haseen.launch('flea --gui'))"
assert_contains "plain hl.* statements are kept whole" "$binds" 'end, { description = "Cycle windows (raise)" })'
assert_contains "unbinds are kept" "$binds" 'hl.unbind("SUPER + J") -- toggle split -> focus down'
assert_not_contains "no Omarchy helper is left to call" "$(grep -v '^[[:space:]]*--' "$HY/bindings.lua")" "o."
assert_not_contains "no Omarchy command is left to run" "$(grep -v '^[[:space:]]*--' "$HY/bindings.lua")" "omarchy"
assert_not_contains "Omarchy's commented-out examples are not carried" "$binds" "your-server"
for bind in 'SUPER + D", "Apps menu", "omarchy-menu' 'SUPER + ALT + SHIFT + F' 'SUPER + SHIFT + B", "Docs"' 'o.window("com.example.picker"'; do
    assert_contains "skipped and reported: $bind" "$OUTPUT" "$bind"
done
assert_contains "the skipped bind is marked where it was" "$binds" '-- haseen import omarchy skipped (runs an Omarchy command): o.bind("SUPER + D"'

localf="$(cat "$HY/local.lua" 2>/dev/null)"
assert_contains "input settings go to local.lua" "$localf" 'accel_profile = "flat",'
assert_contains "with the comment above them" "$localf" "-- Flat acceleration, natural scrolling."
assert_contains "with g3Up none, the hl.* 3-finger-up gesture carries over" "$localf" 'hl.dispatch(hl.dsp.event("expose.window-overview:toggle"))'
assert_contains "o.launch_on_start becomes a start handler" "$localf" \
    'hl.on("hyprland.start", function() hl.exec_cmd(haseen.launch("syncthing --no-browser")) end)'
assert_contains "an Omarchy start command is reported" "$OUTPUT" 'autostart.lua: runs an Omarchy command: o.exec_on_start("omarchy-cmd-first-run")'
assert_not_contains "a looknfeel.lua of only comments adds nothing" "$localf" "looknfeel.lua"
assert_contains "monitors carry over" "$(cat "$HY/monitors.lua" 2>/dev/null)" 'hl.monitor({ output = "", mode = "preferred"'
assert_contains "Omarchy's entry file is reported, not copied" "$OUTPUT" "hypr/hyprland.lua: only blocks that load generated state files"
# The workspace-layout plugin writes layouts.lua into the state dir and relies
# on a loader block in hyprland.lua; that block comes along to local.lua.
assert_contains "a generated-file loader from hyprland.lua goes to local.lua" "$localf" \
    '.. "/omarchy/t1nk33r.workspace-layout/layouts.lua"'
assert_contains "with its comment" "$localf" "-- t1nk33r.workspace-layout: load generated layouts, if present."
assert_not_contains "Omarchy's bootstrap stays behind" "$localf" "OMARCHY_PATH"
assert_not_contains "and its requires" "$localf" "require"
assert_not_contains "and the free-standing examples" "$localf" 'o.window("qemu"'
assert_not_contains "nothing of hyprland.lua is marked as skipped" "$localf" "skipped (loads Omarchy modules)"
mkdir -p "$XDG_STATE_HOME/omarchy/t1nk33r.workspace-layout"
printf 'loaded_layouts = 42\n' >"$XDG_STATE_HOME/omarchy/t1nk33r.workspace-layout/layouts.lua"
{ sed -n '/>>> haseen import omarchy: hyprland.lua/,/<<< haseen import omarchy: hyprland.lua/p' "$HY/local.lua"
    echo 'print(loaded_layouts)'; } >"$SANDBOX/loader.lua"
capture env XDG_STATE_HOME="$XDG_STATE_HOME" lua "$SANDBOX/loader.lua"
assert_eq "the carried loader runs the generated file" "42" "$OUTPUT"
for f in bindings local monitors; do
    capture luac -p "$HY/$f.lua"
    assert_status "$f.lua is valid Lua" 0 "$STATUS"
done

# --- a re-run changes nothing -------------------------------------------------
before="$(haseen_sum)"
capture "$REPO/bin/haseen-import-omarchy"
assert_status "re-run succeeds without --merge" 0 "$STATUS"
assert_contains "re-run says shell.json already holds the import" "$OUTPUT" "already holds the import"
assert_eq "re-run changes no haseen file" "$before" "$(haseen_sum)"
assert_eq "re-run leaves no backups" "0" "$(find "$HC" "$HY" -name '*.bak-*' | wc -l)"
capture "$REPO/bin/haseen-import-omarchy" --merge
assert_eq "re-run with --merge changes nothing either" "$before" "$(haseen_sum)"

# --- an existing shell.json: refused without --merge, merged with it ----------
import_sandbox omarchy-import-merge
mkdir -p "$HC" "$HY"
# A user bar arranged after an earlier import (OmaStats already swapped for
# sysusage, a widget of the user's own added), from before haseen mapped the
# indicators and the bell.
user_json='{"bar":{"position":"bottom","center":["haseen.clock","t1nk33r.omaprayers","haseen.weather","t1nk33r.privacy"],"right":["mine.first","haseen.tray","haseen.sysusage","mine.extra","t1nk33r.adb-devices"]},"plugins":{"haseen.clock":{"settings":{"format":"HH:mm:ss"}}},"services":["haseen.lock"]}'
printf '%s\n' "$user_json" >"$HC/shell.json"
# What an earlier hand carry-over left: the same input block and monitors.lua.
cp "$XDG_CONFIG_HOME/hypr.omarchy-20261006/monitors.lua" "$HY/monitors.lua"
printf -- '-- carried by hand\nhl.config({\n  input = {\n    accel_profile = "flat",\n    touchpad = {\n      natural_scroll = true,\n    },\n  },\n})\n' >"$HY/local.lua"
local_before="$(cat "$HY/local.lua")"
before="$(haseen_sum)"
capture "$REPO/bin/haseen-import-omarchy"
assert_status "a shell.json with settings is refused without --merge" 1 "$STATUS"
assert_contains "the refusal names --merge" "$OUTPUT" "--merge"
assert_eq "a refusal writes nothing at all" "$before" "$(haseen_sum)"

before_omarchy="$(omarchy_sum)"
capture "$REPO/bin/haseen-import-omarchy" --merge --dry-run
assert_dry_pure "merge" "$OUTPUT"
assert_eq "a merge dry run writes nothing" "$before" "$(haseen_sum)"

capture "$REPO/bin/haseen-import-omarchy" --merge
assert_status "--merge succeeds" 0 "$STATUS"
assert_eq "values the user set win" '["bottom","HH:mm:ss"]' "$(cfg '[.bar.position, .plugins["haseen.clock"].settings.format]')"
assert_eq "keys the user had not set are imported" '["HH\n—\nmm","haseen.logo",150]' \
    "$(cfg '[.plugins["haseen.clock"].settings.verticalFormat, .bar.left[0], .plugins["haseen.idle"].settings.screensaverAfter]')"
assert_eq "service plugins are added to the user's own services list" \
    '["haseen.lock","io.github.sumanthmukkala.hot-corners","expose.window-overview"]' "$(cfg .services)"
assert_eq "imported widgets the user bar lacks are added beside their Omarchy neighbors" \
    '["haseen.indicators","haseen.clock","t1nk33r.omaprayers","haseen.kblayout","haseen.weather","t1nk33r.privacy"]' "$(cfg .bar.center)"
assert_eq "haseen.tray leads bar.right; the bell is not put before it" \
    '["haseen.tray","mine.first","haseen.pager","haseen.sysusage","mine.extra","t1nk33r.adb-devices","t1nk33r.workspace-layout"]' "$(cfg '.bar.right[0:7]')"
assert_eq "every other user widget is still there in the same relative order" \
    '["mine.first","haseen.sysusage","mine.extra","t1nk33r.adb-devices"]' \
    "$(cfg '[.bar.right[] | select(IN("mine.first","haseen.sysusage","mine.extra","t1nk33r.adb-devices"))]')"
assert_eq "OmaStats is not brought back next to sysusage" "null" "$(cfg '.bar.right | index("crmne.omastats")')"
assert_contains "the additions are listed" "$OUTPUT" "bar.center: added haseen.indicators to your bar"
assert_contains "the bell addition is listed" "$OUTPUT" "bar.right: added haseen.pager to your bar"
backups=("$HC"/shell.json.bak-*)
assert_eq "the old shell.json is kept as a timestamped backup" "$(jq -c . <<<"$user_json")" "$(jq -c . "${backups[0]}" 2>/dev/null)"
assert_eq "monitors.lua already carried over is left alone" \
    "$(cat "$XDG_CONFIG_HOME/hypr.omarchy-20261006/monitors.lua")" "$(cat "$HY/monitors.lua")"
assert_eq "and gets no backup" "0" "$(find "$HY" -name 'monitors.lua.bak-*' | wc -l)"
assert_eq "local.lua keeps the user's text first" "$local_before" "$(head -n "$(wc -l <<<"$local_before")" "$HY/local.lua")"
assert_eq "an input block already present is not added twice" "1" "$(grep -c 'accel_profile' "$HY/local.lua")"
assert_contains "only what is new is appended" "$(cat "$HY/local.lua")" "hl.gesture({"
lbackups=("$HY"/local.lua.bak-*)
assert_eq "local.lua is backed up before the append" "$local_before" "$(cat "${lbackups[0]}" 2>/dev/null)"
assert_eq "a merge leaves Omarchy's files alone" "$before_omarchy" "$(omarchy_sum)"

before="$(haseen_sum)"
capture "$REPO/bin/haseen-import-omarchy" --merge
assert_eq "a second --merge changes nothing" "$before" "$(haseen_sum)"

# --- a hand-edited closing marker (plan 200) -----------------------------------
# An earlier import's input block whose closing line gained a trailing space
# and a CR, then lines of the user's own: the block is replaced, and every
# line after it stays.
import_sandbox omarchy-import-marker
mkdir -p "$HY"
printf -- '-- mine\n-- >>> haseen import omarchy: input.lua\nold = 1\n-- <<< haseen import omarchy: input.lua \r\nhl.bind("SUPER + Q", "Mine", "foot")\nuser = 2\n' >"$HY/local.lua"
capture "$REPO/bin/haseen-import-omarchy"
assert_status "an import over an edited closing marker succeeds" 0 "$STATUS"
localf="$(cat "$HY/local.lua")"
assert_contains "the user's lines after the block stay" "$localf" 'hl.bind("SUPER + Q", "Mine", "foot")'
assert_contains "all of them" "$localf" "user = 2"
assert_not_contains "the old block is replaced" "$localf" "old = 1"
assert_eq "by one new block" 1 "$(grep -c '>>> haseen import omarchy: input.lua' "$HY/local.lua")"
# The closing line deleted: nothing tells where the block ends, so the file
# keeps that block as it is and the import says why.
import_sandbox omarchy-import-unclosed
mkdir -p "$HY"
printf -- '-- >>> haseen import omarchy: input.lua\nold = 1\nuser = 2\n' >"$HY/local.lua"
capture "$REPO/bin/haseen-import-omarchy"
assert_status "an import over an unclosed block succeeds" 0 "$STATUS"
assert_contains "and reports the file it left" "$OUTPUT" "hypr/input.lua: $HY/local.lua has the line '-- >>> haseen import omarchy: input.lua' without its closing"
localf="$(cat "$HY/local.lua")"
assert_contains "the lines after the opening marker stay" "$localf" $'old = 1\nuser = 2'
assert_contains "the other files' blocks still land" "$localf" "-- >>> haseen import omarchy: autostart.lua"

# --- legacy ids, other built-ins, explicit sources ----------------------------
sandbox omarchy-import-ids
src="$SANDBOX/elsewhere"
mkdir -p "$src"
printf '%s\n' '{"bar":{"layout":{"right":[{"id":"omaconnect"},{"id":"omarchy.power"},{"id":"omarchy.spacer","size":12},{"id":"omarchy.power"},{"id":"io.github.heroesofcode.omagesture","middleButton":"paste","g4Up":"none","pinchSpeed":2},{"id":"njpatel.omapager","showCountdown":true,"fullscreenOverlay":"all"}]}}}' >"$src/shell.json"
capture "$REPO/bin/haseen-import-omarchy" --from "$src" --state "$SANDBOX/none"
assert_status "--from reads another directory" 0 "$STATUS"
assert_eq "single-segment ids get haseen's omarchy. namespace; power maps to battery; omapager to the pager" \
    '["omarchy.omaconnect","haseen.battery","haseen.gestures","haseen.pager"]' "$(jq -c .bar.right "$XDG_CONFIG_HOME/haseen/shell.json")"
assert_eq "omapager settings the pager declares carry over, no forced bell" '{"showCountdown":true}' \
    "$(jq -c '.plugins["haseen.pager"].settings' "$XDG_CONFIG_HOME/haseen/shell.json")"
assert_contains "an omapager setting the pager lacks is reported" "$OUTPUT" "setting fullscreenOverlay is not a haseen.pager setting"
assert_eq "an omagesture setting the port lacks is dropped, the rest kept" '{"g4Up":"none"}' \
    "$(jq -c '.plugins["haseen.gestures"].settings' "$XDG_CONFIG_HOME/haseen/shell.json")"
assert_contains "and reported" "$OUTPUT" 'setting middleButton = "paste" is not supported by haseen.gestures'
assert_contains "a key haseen.gestures does not declare is reported" "$OUTPUT" "setting pinchSpeed is not a haseen.gestures setting"
assert_contains "a dropped built-in with settings is reported" "$OUTPUT" "omarchy.spacer: Omarchy built-in with no haseen equivalent"
assert_contains "a duplicate is reported" "$OUTPUT" "haseen.battery is already in the bar"
assert_contains "a missing Hyprland backup is reported" "$OUTPUT" "no $XDG_CONFIG_HOME/hypr.omarchy-* backup found"
assert_eq "no weather entry without the weather widget" "null" "$(jq -c '.plugins["haseen.weather"]' "$XDG_CONFIG_HOME/haseen/shell.json")"
capture "$REPO/bin/haseen-import-omarchy" --from "$SANDBOX/missing"
assert_status "a missing Omarchy dir fails" 1 "$STATUS"
capture "$REPO/bin/haseen-import-omarchy" --bogus
assert_status "an unknown argument is a usage error" 2 "$STATUS"
capture "$REPO/bin/haseen-import-omarchy" --help
assert_contains "--help says o.bind becomes haseen.rebind (plan 200)" "$OUTPUT" "turned into haseen.rebind (an imported bind replaces"
assert_not_contains "not haseen.bind" "$OUTPUT" "turned into haseen.bind"

# --- Omarchy commands called by path (plan 200) ---------------------------------
# /usr/bin/omarchy-x and $OMARCHY_PATH/bin/omarchy-x run Omarchy's own copy
# past haseen's answers: such a hook or bind is not carried; a path into
# ~/.config/omarchy still is.
sandbox omarchy-import-paths
src="$SANDBOX/om"
hy="$SANDBOX/hy"
mkdir -p "$src/hooks/theme-set.d" "$hy"
printf '%s\n' '#!/bin/bash' '/usr/bin/omarchy-restart-waybar' >"$src/hooks/theme-set.d/waybar"
printf '%s\n' '#!/bin/bash' '"$OMARCHY_PATH"/bin/omarchy-restart-btop' >"$src/hooks/post-update"
printf '%s\n' '#!/bin/bash' 'cp ~/.config/omarchy/notes.txt ~/notes.txt' >"$src/hooks/post-boot"
printf '%s\n' 'o.bind("SUPER + M", "Menu", "/usr/bin/omarchy-menu")' 'o.bind("SUPER + T", "Terminal", "foot")' >"$hy/bindings.lua"
# A Lua name `omarchy` at the end of one line is not the `omarchy foo` router
# with the next line's first word: the ERE's gap is [[:blank:]], not
# [[:space:]], which spans the newlines inside a multi-line chunk (plan 200).
printf '%s\n' 'hl.bind("SUPER + O", function()' '    local omarchy' '    hl.exec_cmd("foot")' 'end)' >>"$hy/bindings.lua"
capture "$REPO/bin/haseen-import-omarchy" --from "$src" --hypr "$hy" --state "$SANDBOX/none"
assert_status "an import with path calls succeeds" 0 "$STATUS"
hd="$XDG_CONFIG_HOME/haseen/hooks"
assert_contains "a hook calling /usr/bin/omarchy-* is not imported" "$OUTPUT" "hooks/theme-set.d/waybar: runs Omarchy commands"
assert_eq "and not copied" "absent" "$([[ -e $hd/theme-set.d/waybar ]] && echo present || echo absent)"
assert_contains "nor one calling \$OMARCHY_PATH/bin/omarchy-*" "$OUTPUT" "hooks/post-update: runs Omarchy commands"
assert_eq "a hook that only reads ~/.config/omarchy is copied" "yes" "$([[ -x $hd/post-boot ]] && echo yes || echo no)"
# A hook that works on Omarchy's install tree patches files haseen's desktop
# never reads, and fails where Omarchy is gone (plan 286).
mkdir -p "$src/hooks/post-update.d" "$src/hooks/theme-set.d"
printf '%s\n' '#!/bin/bash' 'STYLE=/usr/share/omarchy/shell/Commons/Style.qml' 'grep -q icon-font "$STYLE"' >"$src/hooks/post-update.d/style.hook"
printf '%s\n' '#!/bin/bash' 'cp ~/.local/share/omarchy/themes/x.toml ~/x.toml' >"$src/hooks/post-update.d/v3.hook"
printf '%s\n' '#!/bin/bash' 'ls "${OMARCHY_PATH}"/default' >"$src/hooks/theme-set.d/tree"
printf '%s\n' '#!/bin/bash' 'echo /usr/share/omarchy-notes $OMARCHY_PATHS' >"$src/hooks/post-update.d/lookalike"
capture "$REPO/bin/haseen-import-omarchy" --from "$src" --hypr "$hy" --state "$SANDBOX/none"
assert_status "an import with install-tree hooks succeeds" 0 "$STATUS"
assert_contains "a hook patching /usr/share/omarchy is reported" "$OUTPUT" "hooks/post-update.d/style.hook: uses Omarchy's install tree, not imported"
assert_eq "and not copied" "absent" "$([[ -e $hd/post-update.d/style.hook ]] && echo present || echo absent)"
assert_contains "nor one using Omarchy 3's ~/.local/share/omarchy" "$OUTPUT" "hooks/post-update.d/v3.hook: uses Omarchy's install tree"
assert_contains "nor one using \${OMARCHY_PATH}" "$OUTPUT" "hooks/theme-set.d/tree: uses Omarchy's install tree"
assert_eq "a look-alike path or variable is copied" "yes" "$([[ -x $hd/post-update.d/lookalike ]] && echo yes || echo no)"
binds="$(cat "$XDG_CONFIG_HOME/hypr/bindings.lua" 2>/dev/null)"
assert_contains "a bind running /usr/bin/omarchy-* is skipped and reported" "$OUTPUT" 'bindings.lua: runs an Omarchy command: o.bind("SUPER + M"'
assert_not_contains "and not carried" "$(grep -v '^[[:space:]]*--' <<<"$binds")" "omarchy-menu"
assert_contains "a plain bind beside it is" "$binds" 'haseen.rebind("SUPER + T", "Terminal", "foot")'
assert_contains "a chunk with a name omarchy ending a line is carried" "$binds" '    local omarchy'
assert_not_contains "and not reported as an Omarchy command" "$OUTPUT" 'runs an Omarchy command: hl.bind("SUPER + O"'

# --- an omagesture g3Up gesture: the hl.* 3-finger-up gesture would duplicate it
import_sandbox omarchy-import-g3up
jq '(.bar.layout.right[] | select(.id == "io.github.heroesofcode.omagesture")).g3Up = "menu"' \
    "$IMPORT_FIXTURE/omarchy/shell.json" >"$XDG_CONFIG_HOME/omarchy/shell.json"
capture "$REPO/bin/haseen-import-omarchy"
assert_status "import with an omagesture g3Up succeeds" 0 "$STATUS"
assert_eq "g3Up carries over to haseen.gestures" '"menu"' "$(cfg '.plugins["haseen.gestures"].settings.g3Up')"
localf="$(cat "$HY/local.lua" 2>/dev/null)"
assert_not_contains "the duplicate 3-finger-up hl.gesture is not carried" "$(grep -v '^[[:space:]]*--' "$HY/local.lua")" "hl.gesture"
assert_contains "its place is marked" "$localf" "haseen import omarchy skipped (haseen.gestures already binds 3-finger up (g3Up = menu))"
assert_contains "and it is reported" "$OUTPUT" "input.lua: haseen.gestures already binds 3-finger up (g3Up = menu): hl.gesture({"
assert_contains "the input settings still carry over" "$localf" 'accel_profile = "flat",'

# --- Omarchy 4.5: six bar sections and bar.background (plan 101) -----------------
# shell/Commons/Util.qml@v4.5.0-rc1:179 has left, centerBegin, center,
# centerEnd, right and tray (the tray's drawer); background replaced
# transparent (opaque, glassy or none).
sandbox omarchy-import-45
src="$SANDBOX/omarchy45"
mkdir -p "$src"
cat >"$src/shell.json" <<'JSON'
{"version": 1,
 "bar": {"position": "top", "background": "none",
   "layout": {
     "left": [{"id": "omarchy.workspaces"}],
     "centerBegin": [{"id": "omarchy.indicators"}],
     "center": [{"id": "omarchy.clock", "format": "HH:mm"}],
     "centerEnd": [{"id": "omarchy.weather"}, {"id": "t1nk33r.omaprayers", "timezone": "Asia/Riyadh"}],
     "right": [{"id": "omarchy.tray"}, {"id": "omarchy.audio"}],
     "tray": [{"id": "t1nk33r.power"}, {"id": "omarchy.bluetooth"}, {"id": "omarchy.keyboard-layout"}]}},
 "dock": {"position": "bottom"}}
JSON
capture "$REPO/bin/haseen-import-omarchy" --from "$src" --state "$SANDBOX/none"
assert_status "a 4.5 shell.json imports" 0 "$STATUS"
hc="$XDG_CONFIG_HOME/haseen/shell.json"
assert_eq "centerBegin and centerEnd join the center section around its widgets" \
    '["haseen.indicators","haseen.clock","haseen.weather","t1nk33r.omaprayers"]' "$(jq -c .bar.center "$hc")"
assert_eq "tray widgets go to the end of the right section" \
    '["haseen.tray","haseen.pager","haseen.audio","t1nk33r.power","haseen.bluetooth","haseen.kblayout"]' "$(jq -c .bar.right "$hc")"
assert_eq "and into the overflow panel" '["t1nk33r.power","haseen.bluetooth","haseen.kblayout"]' "$(jq -c .bar.overflow "$hc")"
assert_eq "settings of a widget in a new section carry over" '"Asia/Riyadh"' \
    "$(jq -c '.plugins["t1nk33r.omaprayers"].settings.timezone' "$hc")"
assert_eq "background none is a transparent bar" "true" "$(jq -c .bar.transparent "$hc")"
for item in "bar.centerBegin: haseen has one center section" "bar.centerEnd: haseen has one center section" \
    "bar.tray: haseen has no tray drawer; its widgets go to the overflow panel" \
    "bar: omarchy.keyboard-layout -> haseen.kblayout" \
    "bar.overflow: haseen.bluetooth (in the overflow panel)" "dock: not a setting haseen imports"; do
    assert_contains "reported: $item" "$OUTPUT" "$item"
done
assert_not_contains "background is not called unknown" "$OUTPUT" "bar.background: no haseen equivalent"

# Every widget in any of the six sections is placed or reported; none is
# dropped without a line.
placed="$(jq -r '.bar | [.left, .center, .right] | add | .[]' "$hc")"
for oid in $(jq -r '.bar.layout[][] | .id' "$src/shell.json"); do
    hid="$(sed -n "s/^.*$oid -> \(.*\)$/\1/p" <<<"$OUTPUT" | head -n1)"
    if grep -qxF "${hid:-$oid}" <<<"$placed" || [[ $OUTPUT == *"$oid: "* ]]; then
        assert_eq "$oid is placed or reported" ok ok
    else
        assert_eq "$oid is placed or reported" ok missing
    fi
done

# A merge into a bar the user set: a drawer widget the user's bar lacks joins
# the user's overflow list; one the user keeps in the bar stays there.
printf '%s\n' '{"bar":{"right":["haseen.tray","haseen.bluetooth"],"overflow":["mine.x"]}}' >"$hc"
capture "$REPO/bin/haseen-import-omarchy" --from "$src" --state "$SANDBOX/none" --merge
assert_status "a 4.5 merge succeeds" 0 "$STATUS"
assert_eq "the user's overflow keeps its entries, and the missing drawer widgets are added" \
    '["mine.x","t1nk33r.power","haseen.kblayout"]' "$(jq -c .bar.overflow "$hc")"
assert_contains "the addition is listed" "$OUTPUT" "bar.overflow: added t1nk33r.power to your overflow panel"

# glassy: haseen draws no blur, so the bar stays opaque, and says so.
jq '.bar.background = "glassy"' "$src/shell.json" >"$src/glassy.json" && mv "$src/glassy.json" "$src/shell.json"
rm -f "$hc"
capture "$REPO/bin/haseen-import-omarchy" --from "$src" --state "$SANDBOX/none"
assert_eq "glassy is an opaque bar" "false" "$(jq -c .bar.transparent "$hc")"
assert_contains "and that is reported" "$OUTPUT" 'bar.background "glassy": haseen draws no blur'
