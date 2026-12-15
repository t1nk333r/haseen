# shellcheck shell=bash
# haseen:covers bin/haseen-context bin/haseen-toggle-{dnd,idle,nightlight,screensaver}
# haseen:covers share/haseen/default/shell.json share/haseen/shell/lib/plugin.sh
# haseen:covers share/haseen/shell/plugins/haseen.indicators/**
# haseen:covers share/haseen/migrations/1797370434-game-watcher-service.sh
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# haseen context (plan 062): each context sets the switches it names, and
# leaving it puts every switch back exactly as it was, whatever the switches
# were before; a second context replaces the first against the same record;
# the game context's Hyprland options come back to their recorded live values;
# the watcher's --auto never replaces a context picked by hand. Plan 298:
# game also sets VRR, the performance power profile and scx's Gaming mode and
# restores exactly what it changed, skips a missing tool with a note, and a
# game left by hand stays left until another game starts.

FLAG_NAMES=(dnd idle-off screensaver-off nightlight)

sandbox context
FLAGS_DIR="$XDG_STATE_HOME/haseen/flags"
GAME_LUA="$XDG_STATE_HOME/haseen/toggles/hypr/context-game.lua"
SAVED="$XDG_STATE_HOME/haseen/context/saved"
HLOG="$SANDBOX/hyprctl.log"
# A Hyprland that answers getoption with the values in $SANDBOX/hypr/<option>
# (a number as int, else bool) and logs every other call.
mkdir -p "$SANDBOX/hypr"
stub hyprctl "
if [ \"\$1\" = getoption ]; then
    v=\$(cat \"$SANDBOX/hypr/\$(echo \"\$2\" | tr : _)\" 2>/dev/null || echo true)
    case \$v in
    [0-9]*) printf '{\"option\": \"%s\", \"int\": %s, \"set\": true }\n' \"\$2\" \"\$v\" ;;
    *) printf '{\"option\": \"%s\", \"bool\": %s, \"set\": true }\n' \"\$2\" \"\$v\" ;;
    esac
    exit 0
fi
echo \"\$*\" >>\"$HLOG\""
stub notify-send 'echo "notify-send $*" >>"'"$SANDBOX"'/notify.log"'
# A power-profiles-daemon and an scx_loader whose state lives in files, and
# that log every change.
PLOG="$SANDBOX/power.log"
echo balanced >"$SANDBOX/ppd"
stub powerprofilesctl "
case \"\$1\" in
get) cat \"$SANDBOX/ppd\" ;;
set) echo \"\$2\" >\"$SANDBOX/ppd\"; echo \"ppd \$2\" >>\"$PLOG\" ;;
*) exit 2 ;;
esac"
echo 'running lavd in Auto mode' >"$SANDBOX/scx"
stub scxctl "
case \"\$1\" in
get) cat \"$SANDBOX/scx\" ;;
switch) echo \"running \$3 in \$5 mode\" >\"$SANDBOX/scx\"; echo \"scx \$*\" >>\"$PLOG\" ;;
*) exit 2 ;;
esac"
hypr_live() { # animations blur shadow [vrr no_break_fs_vrr]
    echo "$1" >"$SANDBOX/hypr/animations_enabled"
    echo "$2" >"$SANDBOX/hypr/decoration_blur_enabled"
    echo "$3" >"$SANDBOX/hypr/decoration_shadow_enabled"
    echo "${4:-0}" >"$SANDBOX/hypr/misc_vrr"
    echo "${5:-0}" >"$SANDBOX/hypr/cursor_no_break_fs_vrr"
}
hypr_live true true true

# flags — the four switches as "dnd=1 idle-off=0 …".
flags() {
    local f out=()
    for f in "${FLAG_NAMES[@]}"; do
        out+=("$f=$([[ -e $FLAGS_DIR/$f ]] && echo 1 || echo 0)")
    done
    echo "${out[*]}"
}
# set_flags "dnd=1 idle-off=0 …" — the starting point, written directly.
set_flags() {
    local kv
    mkdir -p "$FLAGS_DIR"
    for kv in $1; do
        if [[ ${kv#*=} == 1 ]]; then : >"$FLAGS_DIR/${kv%%=*}"; else rm -f "$FLAGS_DIR/${kv%%=*}"; fi
    done
}

capture haseen context --help
assert_status "context --help" 0 "$STATUS"
assert_contains "context --help usage" "$OUTPUT" "Usage: haseen context"
assert_eq "no context is normal" "normal" "$(haseen context)"
assert_eq "status says normal" "normal" "$(haseen context status)"
capture haseen context party
assert_status "an unknown context is refused" 2 "$STATUS"
capture haseen context focus extra
assert_status "one context at a time" 2 "$STATUS"
capture haseen context present --auto
assert_status "--auto is for game and normal only" 2 "$STATUS"

# --- what each context sets ---------------------------------------------------
set_flags "dnd=0 idle-off=0 screensaver-off=0 nightlight=1"
haseen context focus >/dev/null
assert_eq "focus: notifications held, nothing else" "dnd=1 idle-off=0 screensaver-off=0 nightlight=1" "$(flags)"
assert_eq "focus: the status names it" "focus" "$(haseen context status)"
assert_eq "focus: the shell's flag holds the name" "focus" "$(cat "$FLAGS_DIR/context")"
haseen context normal >/dev/null
assert_eq "focus → normal: the flags are back" "dnd=0 idle-off=0 screensaver-off=0 nightlight=1" "$(flags)"
assert_eq "normal: the context flag is gone" "absent" "$([[ -e $FLAGS_DIR/context ]] && echo present || echo absent)"
assert_eq "normal: the record is gone" "absent" "$([[ -e $SAVED ]] && echo present || echo absent)"

haseen context present >/dev/null
assert_eq "present: notifications, idle and screensaver held; night light paused" \
    "dnd=1 idle-off=1 screensaver-off=1 nightlight=0" "$(flags)"
haseen context normal >/dev/null
assert_eq "present → normal: the night light is back on" "dnd=0 idle-off=0 screensaver-off=0 nightlight=1" "$(flags)"
assert_eq "present: the screensaver toggle sent no notification" "" "$(cat "$SANDBOX/notify.log" 2>/dev/null)"

: >"$HLOG"
haseen context game >/dev/null
assert_eq "game: notifications and the idle lock held" "dnd=1 idle-off=1 screensaver-off=0 nightlight=1" "$(flags)"
assert_contains "game: animations, blur and shadows off live" "$(cat "$HLOG")" \
    "eval hl.config({ animations = { enabled = false }, decoration = { blur = { enabled = false }, shadow = { enabled = false } } })"
assert_contains "game: the override survives a Hyprland reload" "$(cat "$GAME_LUA" 2>/dev/null)" "animations = { enabled = false }"
haseen context normal >/dev/null
assert_eq "game → normal: the flags are back" "dnd=0 idle-off=0 screensaver-off=0 nightlight=1" "$(flags)"
assert_eq "game → normal: the override file is gone" "absent" "$([[ -e $GAME_LUA ]] && echo present || echo absent)"
assert_contains "game → normal: the recorded live values come back" "$(tail -2 "$HLOG")" \
    "eval hl.config({ animations = { enabled = true }, decoration = { blur = { enabled = true }, shadow = { enabled = true } } })"

# --- every context restores every starting point exactly ----------------------
starts=(
    "dnd=0 idle-off=0 screensaver-off=0 nightlight=0"
    "dnd=1 idle-off=1 screensaver-off=1 nightlight=1"
    "dnd=1 idle-off=0 screensaver-off=1 nightlight=0"
    "dnd=0 idle-off=1 screensaver-off=0 nightlight=1"
)
for ctx in focus game present; do
    for start in "${starts[@]}"; do
        set_flags "$start"
        haseen context "$ctx" >/dev/null
        haseen context normal >/dev/null
        assert_eq "$ctx from [$start]: left exactly as found" "$start" "$(flags)"
    done
done

# Mixed live Hyprland values (blur set live by the user, not in any file).
hypr_live false true false
: >"$HLOG"
haseen context game >/dev/null
haseen context normal >/dev/null
assert_contains "game: mixed live values are restored as they were" "$(tail -2 "$HLOG")" \
    "eval hl.config({ animations = { enabled = false }, decoration = { blur = { enabled = true }, shadow = { enabled = false } } })"
hypr_live true true true

# --- nested contexts replace against the first record --------------------------
start="dnd=0 idle-off=0 screensaver-off=1 nightlight=1"
set_flags "$start"
haseen context present >/dev/null
capture haseen context focus
assert_status "a second context replaces the first" 0 "$STATUS"
assert_eq "present → focus: the context is focus" "focus" "$(haseen context status)"
assert_eq "present → focus: present's idle and night light changes are undone" \
    "dnd=1 idle-off=0 screensaver-off=1 nightlight=1" "$(flags)"
: >"$HLOG"
haseen context game >/dev/null
assert_eq "focus → game: game's switches over the first record" "dnd=1 idle-off=1 screensaver-off=1 nightlight=1" "$(flags)"
haseen context present >/dev/null
assert_contains "game → present: Hyprland's options are restored on the way" "$(cat "$HLOG")" \
    "eval hl.config({ animations = { enabled = true }"
assert_eq "game → present: the override file is gone" "absent" "$([[ -e $GAME_LUA ]] && echo present || echo absent)"
haseen context normal >/dev/null
assert_eq "present → focus → game → present → normal: back to the very first state" "$start" "$(flags)"

set_flags "dnd=0 idle-off=0 screensaver-off=0 nightlight=0"
haseen context focus >/dev/null
capture haseen context focus
assert_contains "the same context again changes nothing" "$OUTPUT" "Already in the focus context"
haseen context normal >/dev/null
assert_eq "focus twice → normal: exact" "dnd=0 idle-off=0 screensaver-off=0 nightlight=0" "$(flags)"
capture haseen context normal
assert_contains "normal while normal changes nothing" "$OUTPUT" "Already in the normal context"

# A change made by hand during a context is undone on leaving: the record wins.
haseen context focus >/dev/null
haseen toggle nightlight on >/dev/null
haseen context normal >/dev/null
assert_eq "a switch flipped during a context goes back to the record" "dnd=0 idle-off=0 screensaver-off=0 nightlight=0" "$(flags)"

# --- the watcher's --auto -------------------------------------------------------
haseen context focus >/dev/null
capture haseen context game --auto
assert_contains "game --auto does not replace a context picked by hand" "$OUTPUT" "Not replacing the focus context"
assert_eq "the hand-picked context stays" "focus" "$(haseen context status)"
capture haseen context normal --auto
assert_contains "normal --auto does not leave a context picked by hand" "$OUTPUT" "Not leaving the focus context"
assert_eq "still focus" "focus" "$(haseen context status)"
haseen context normal >/dev/null

haseen context game --auto >/dev/null
assert_eq "game --auto from normal enters game" "game" "$(haseen context status)"
haseen context normal --auto >/dev/null
assert_eq "normal --auto leaves the game it entered" "normal" "$(haseen context status)"
assert_eq "auto game → normal: exact" "dnd=0 idle-off=0 screensaver-off=0 nightlight=0" "$(flags)"

haseen context game --auto >/dev/null
haseen context game >/dev/null
capture haseen context normal --auto
assert_eq "a game picked by hand after the watcher's stays" "game" "$(haseen context status)"
haseen context normal >/dev/null
assert_eq "and normal by hand leaves it exactly" "dnd=0 idle-off=0 screensaver-off=0 nightlight=0" "$(flags)"

# --- dry runs change nothing ----------------------------------------------------
set_flags "dnd=0 idle-off=1 screensaver-off=0 nightlight=1"
rm -f "$HLOG"
for ctx in focus game present; do
    capture haseen context "$ctx" --dry-run
    assert_status "$ctx --dry-run" 0 "$STATUS"
    assert_dry_pure "context $ctx" "$OUTPUT"
    assert_eq "$ctx --dry-run: still normal" "normal" "$(haseen context status)"
    assert_eq "$ctx --dry-run: flags untouched" "dnd=0 idle-off=1 screensaver-off=0 nightlight=1" "$(flags)"
done
capture haseen context game --dry-run
assert_contains "game --dry-run shows the live override" "$OUTPUT" "DRYRUN: write $GAME_LUA"
assert_contains "game --dry-run shows the do-not-disturb toggle" "$OUTPUT" "DRYRUN: write $FLAGS_DIR/dnd"
assert_eq "dry runs never called Hyprland" "absent" "$([[ -e $HLOG ]] && echo present || echo absent)"
haseen context present >/dev/null
capture haseen context normal --dry-run
assert_dry_pure "context normal" "$OUTPUT"
assert_contains "normal --dry-run shows the night light coming back" "$OUTPUT" "DRYRUN: write $FLAGS_DIR/nightlight"
assert_eq "normal --dry-run: still present" "present" "$(haseen context status)"
haseen context normal >/dev/null

# --- auto-game: the setting and the service --------------------------------------
CFG="$XDG_CONFIG_HOME/haseen/shell.json"
merged_services() { HASEEN_PATH="$HASEEN_PATH" bash -c 'source "$HASEEN_PATH/shell/lib/plugin.sh"; shell_merged_json' | jq -c .services; }
assert_eq "auto-game is on by default for Steam games and gamescope" $'steam_app_\\d+\ngamescope' "$(haseen context auto-game)"
assert_eq "the watcher is a default service" "true" "$(merged_services | jq 'index("haseen.indicators") != null')"
capture haseen context auto-game off --dry-run
assert_dry_pure "auto-game off" "$OUTPUT"
assert_eq "auto-game off --dry-run writes nothing" "absent" "$([[ -e $CFG ]] && echo present || echo absent)"
haseen context auto-game off >/dev/null 2>&1
assert_eq "auto-game off" "off" "$(haseen context auto-game)"
assert_eq "off unlists the watcher service" "false" "$(merged_services | jq 'index("haseen.indicators") != null')"
assert_eq "off keeps the other default services" "true" "$(jq '.services | index("haseen.pager") != null' "$CFG")"
haseen context auto-game on >/dev/null 2>&1
assert_eq "auto-game on brings the default patterns back" $'steam_app_\\d+\ngamescope' "$(haseen context auto-game)"
assert_eq "auto-game on lists the watcher service" "true" "$(merged_services | jq 'index("haseen.indicators") != null')"
haseen context auto-game set 'steam_app_\d+' 'lutris-.*' >/dev/null 2>&1
assert_eq "auto-game set takes the user's patterns" $'steam_app_\\d+\nlutris-.*' "$(haseen context auto-game)"
haseen context game --auto --class steam_app_1 >/dev/null
haseen context auto-game toggle >/dev/null 2>&1
assert_eq "toggle turns it off" "off" "$(haseen context auto-game)"
assert_eq "off leaves the game the watcher entered" "normal" "$(haseen context status)"
haseen context auto-game toggle >/dev/null 2>&1
assert_eq "toggle turns it back on" $'steam_app_\\d+\ngamescope' "$(haseen context auto-game)"
capture haseen context auto-game set ''
assert_status "an empty pattern is refused" 1 "$STATUS"

# --- plan 298: VRR, the power profile and scx, restored exactly -----------------------
rm -f "$CFG"
set_flags "dnd=0 idle-off=0 screensaver-off=0 nightlight=0"
ppd() { cat "$SANDBOX/ppd"; }
scx() { cat "$SANDBOX/scx"; }
# The owner's luna: misc.vrr 3 from their own local.lua, the cursor option
# at Hyprland's default.
hypr_live true true false 3 1
: >"$HLOG"
: >"$PLOG"
haseen context game >/dev/null
assert_contains "game: VRR for fullscreen games and video, live" "$(cat "$HLOG")" \
    "eval hl.config({ misc = { vrr = 3 }, cursor = { no_break_fs_vrr = 2 } })"
assert_contains "game: the VRR override survives a Hyprland reload" "$(cat "$GAME_LUA")" "misc = { vrr = 3 }"
assert_not_contains "game: tearing is left as it is" "$(cat "$HLOG" "$GAME_LUA")" "tearing"
assert_eq "game: the performance power profile" "performance" "$(ppd)"
assert_eq "game: scx's Gaming mode, same scheduler" "running lavd in gaming mode" "$(scx)"
assert_contains "game: the record holds what VRR was" "$(cat "$SAVED")" "hypr.misc:vrr=3"
assert_contains "game: the record holds the profile it changed" "$(cat "$SAVED")" "power.profile=balanced"
haseen context normal >/dev/null
assert_contains "game → normal: misc.vrr goes back to the user's 3, not 0" "$(tail -1 "$HLOG")" \
    "eval hl.config({ misc = { vrr = 3 }, cursor = { no_break_fs_vrr = 1 } })"
assert_eq "game → normal: the power profile is back" "balanced" "$(ppd)"
assert_eq "game → normal: the scx mode is back" "running lavd in auto mode" "$(scx)"
assert_eq "game → normal: flags exact" "dnd=0 idle-off=0 screensaver-off=0 nightlight=0" "$(flags)"

hypr_live true true true 0 0
: >"$HLOG"
haseen context game >/dev/null
haseen context normal >/dev/null
assert_contains "VRR off before the game is off again after it" "$(tail -1 "$HLOG")" \
    "eval hl.config({ misc = { vrr = 0 }, cursor = { no_break_fs_vrr = 0 } })"

# What was already as game wants it is neither recorded nor changed back.
echo performance >"$SANDBOX/ppd"
echo 'running bpfland in Gaming mode' >"$SANDBOX/scx"
: >"$PLOG"
haseen context game >/dev/null
haseen context normal >/dev/null
assert_eq "already performance and Gaming: nothing switched either way" "" "$(cat "$PLOG")"
echo balanced >"$SANDBOX/ppd"

# No scheduler running, or one started with its own arguments: left alone.
for line in 'no scx scheduler running' 'running lavd with arguments "--performance"'; do
    echo "$line" >"$SANDBOX/scx"
    : >"$PLOG"
    capture haseen context game
    assert_contains "scx [$line]: a note says why" "$OUTPUT" "scx scheduler: "
    haseen context normal >/dev/null
    assert_eq "scx [$line]: only the power profile changed and came back" $'ppd performance\nppd balanced' "$(cat "$PLOG")"
done
echo 'running lavd in Auto mode' >"$SANDBOX/scx"

# game → present replaces game: everything game changed comes back on the way.
: >"$HLOG"
haseen context game >/dev/null
haseen context present >/dev/null
assert_eq "game → present: the power profile is back" "balanced" "$(ppd)"
assert_eq "game → present: the scx mode is back" "running lavd in auto mode" "$(scx)"
assert_contains "game → present: VRR is back" "$(cat "$HLOG")" "eval hl.config({ misc = { vrr = 0 }"
haseen context normal >/dev/null

# A game entered before plan 298 recorded no VRR and changed none: leaving it
# restores the look and does not reload Hyprland.
haseen context game >/dev/null
sed -i '/^hypr\.misc:vrr=/d; /^hypr\.cursor:no_break_fs_vrr=/d; /^power\./d; /^scx\./d' "$SAVED"
: >"$HLOG"
haseen context normal >/dev/null
assert_not_contains "an older game record: no VRR restore" "$(cat "$HLOG")" "misc = { vrr"
assert_not_contains "an older game record: no Hyprland reload" "$(cat "$HLOG")" "reload"

# Dry run: names every change and makes none.
: >"$PLOG"
capture haseen context game --dry-run
assert_dry_pure "context game (plan 298)" "$OUTPUT"
assert_contains "game --dry-run shows the VRR override" "$OUTPUT" "DRYRUN: hyprctl eval hl.config({ misc = { vrr = 3 }"
assert_contains "game --dry-run shows the power profile" "$OUTPUT" "DRYRUN: powerprofilesctl set performance"
assert_contains "game --dry-run shows the scx mode" "$OUTPUT" "DRYRUN: scxctl switch --mode gaming"
assert_eq "game --dry-run switched nothing" "" "$(cat "$PLOG")"

# --- missing tools are skipped with one line ---------------------------------------
# A PATH without powerprofilesctl and scxctl, though this machine may have both.
NOTOOLS="$SANDBOX/notools"
mkdir -p "$NOTOOLS/bin" "$NOTOOLS/stubs"
for f in /usr/bin/*; do
    case ${f##*/} in powerprofilesctl | scxctl) continue ;; esac
    ln -s "$f" "$NOTOOLS/bin/" 2>/dev/null || true
done
for f in "$SANDBOX"/stubs/*; do
    case ${f##*/} in powerprofilesctl | scxctl) continue ;; esac
    ln -s "$f" "$NOTOOLS/stubs/"
done
notools() { capture env PATH="$NOTOOLS/stubs:$REPO/bin:$NOTOOLS/bin" "$@"; }
: >"$HLOG"
notools haseen context game
assert_status "game without the power tools still enters" 0 "$STATUS"
assert_contains "a note for the missing power profile tool" "$OUTPUT" "power profile: powerprofilesctl is not installed, skipped"
assert_contains "a note for the missing scx tool" "$OUTPUT" "scx scheduler: scxctl is not installed, skipped"
assert_contains "VRR still applies without them" "$(cat "$HLOG")" "misc = { vrr = 3 }"
notools haseen context normal
assert_status "and leaves cleanly" 0 "$STATUS"
assert_eq "no power warning on leaving: nothing was changed" "Back to normal" "$OUTPUT"

# --- game on|off ------------------------------------------------------------------------
haseen context game on >/dev/null
assert_eq "game on enters game" "game" "$(haseen context status)"
haseen context game off >/dev/null
assert_eq "game off leaves it" "normal" "$(haseen context status)"
haseen context focus >/dev/null
capture haseen context game off
assert_contains "game off does not leave another context" "$OUTPUT" "Not in the game context"
assert_eq "focus stays" "focus" "$(haseen context status)"
haseen context normal >/dev/null
capture haseen context game sideways
assert_status "game takes only on or off" 2 "$STATUS"
capture haseen context focus --class x
assert_status "--class is for game --auto only" 2 "$STATUS"

# --- the manual override: off until the next game starts ---------------------------------
SUPPRESSED="$XDG_STATE_HOME/haseen/context/suppressed"
haseen context game --auto --class steam_app_10 >/dev/null
assert_eq "a game window enters game" "game" "$(haseen context status)"
haseen context game --auto --class gamescope >/dev/null
haseen context game off >/dev/null
assert_eq "game off by hand while games run" "normal" "$(haseen context status)"
assert_eq "the running games are remembered" '["gamescope","steam_app_10"]' "$(jq -c . "$SUPPRESSED")"
capture haseen context game --auto --class steam_app_10
assert_contains "another window of a running game does not enter again" "$OUTPUT" "Staying in normal"
assert_eq "still normal" "normal" "$(haseen context status)"
capture haseen context game --auto --class steam_app_10 --class gamescope
assert_eq "a shell restart's scan of the same games stays normal" "normal" "$(haseen context status)"
haseen context game --auto --class steam_app_20 >/dev/null
assert_eq "the next game enters again" "game" "$(haseen context status)"
assert_eq "the override is over" "absent" "$([[ -e $SUPPRESSED ]] && echo present || echo absent)"
haseen context normal >/dev/null
assert_eq "left by hand again: every game still running is remembered" '["gamescope","steam_app_10","steam_app_20"]' "$(jq -c . "$SUPPRESSED")"
haseen context normal --auto >/dev/null
assert_eq "the last game closing ends the override" "absent" "$([[ -e $SUPPRESSED ]] && echo present || echo absent)"
haseen context game --auto --class steam_app_10 >/dev/null
assert_eq "so the same game, started again, enters" "game" "$(haseen context status)"
haseen context normal --auto >/dev/null
assert_eq "and the last game closing leaves" "normal" "$(haseen context status)"
assert_eq "an automatic leave leaves no override" "absent" "$([[ -e $SUPPRESSED ]] && echo present || echo absent)"

haseen context game --auto --class steam_app_10 >/dev/null
haseen context game off --dry-run >/dev/null
assert_eq "game off --dry-run writes no override" "absent" "$([[ -e $SUPPRESSED ]] && echo present || echo absent)"
haseen context game >/dev/null
haseen context normal --auto >/dev/null
assert_eq "a game made the user's by hand stays when the last game closes" "game" "$(haseen context status)"
haseen context normal >/dev/null
assert_eq "left by hand with no game running: no override" "absent" "$([[ -e $SUPPRESSED ]] && echo present || echo absent)"
assert_eq "manual override round trip: flags exact" "dnd=0 idle-off=0 screensaver-off=0 nightlight=0" "$(flags)"

# --- migration: the watcher joins a user's own services ------------------------------------
MIGRATION=1797370434-game-watcher-service.sh
run_migration() {
    capture env HASEEN_PATH="$HASEEN_PATH" HASEEN_MIGRATION="$MIGRATION" \
        bash -Eeuo pipefail "$HASEEN_PATH/migrations/$MIGRATION"
}
printf '{"services":["haseen.pager","me.svc"],"plugins":{"me.svc":{"enabled":true}}}\n' >"$CFG"
run_migration
assert_status "migration exits 0" 0 "$STATUS"
assert_eq "migration: appended to a user's own services" '["haseen.pager","me.svc","haseen.indicators"]' "$(jq -c .services "$CFG")"
assert_eq "migration: the rest of shell.json survives" "true" "$(jq '.plugins["me.svc"].enabled' "$CFG")"
after="$(cat "$CFG")"
run_migration
assert_eq "migration: a re-run is a no-op" "$after" "$(cat "$CFG")"
for own in '{"services":["haseen.pager"],"plugins":{"haseen.indicators":{"settings":{"gameClasses":[]}}}}' \
    '{"services":["haseen.pager"],"plugins":{"haseen.indicators":{"enabled":false}}}' '{"bar":{"left":[]}}'; do
    printf '%s\n' "$own" >"$CFG"
    run_migration
    assert_eq "migration: left as it is: $own" "$own" "$(jq -c . "$CFG")"
done
rm -f "$CFG"
run_migration
assert_eq "migration: no shell.json, none written" no "$([[ -e $CFG ]] && echo yes || echo no)"
