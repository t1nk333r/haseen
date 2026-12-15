# shellcheck shell=bash
# haseen:covers bin/haseen-capture-*
# haseen:covers bin/haseen-hardware-{hybrid-gpu,laptop-display,mirror-display,touchpad,touchscreen}
# haseen:covers bin/haseen-reminder-* bin/haseen-share-* bin/haseen-shell-ipc bin/haseen-test-*
# haseen:covers bin/haseen-toggle-{animations,bar,gaps,one-window-ratio,workspace-layout}
# haseen:covers bin/haseen-transcode bin/haseen-upload share/haseen/VERSION
# haseen:covers share/haseen/lib/terminal.sh
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Trigger commands (plan 018): capture, screen recording flag lifecycle,
# reminders, Hyprland toggles, hardware switches, share, tests, transcode.
# Dry runs print a plan and touch nothing; real runs only hit scripted fakes.

# trig_sandbox NAME [MODE] — sandbox with fakes. MODE=live makes hyprctl
# answer every call (logged to $CALLS); default hyprctl answers reads only and
# fails like any stub on a mutation.
trig_sandbox() {
    sandbox "$1"
    export XDG_RUNTIME_DIR="$SANDBOX_RUN" HASEEN_INLINE=1
    mkdir -p "$XDG_RUNTIME_DIR"
    CALLS="$SANDBOX/calls"
    : >"$CALLS"
    FLAG="$HOME/.local/state/haseen/flags/recording"
    export CALLS
    stub notify-send 'echo "notify-send $*" >>"$CALLS"'
    stub wl-copy 'printf "wl-copy %s: " "$*" >>"$CALLS"; cat >>"$CALLS"; echo >>"$CALLS"'
    stub xdg-user-dir 'echo "$HOME/$1"'
    stub systemd-run 'echo "systemd-run $*" >>"$CALLS"'
    stub localsend 'echo "localsend $*" >>"$CALLS"'
    # Present (so dry-run plans do not depend on the host having it) but
    # fatal if run; the lifecycle test replaces it with a fake recorder.
    stub gpu-screen-recorder 'echo "STUB-CALLED: gpu-screen-recorder $*" >&2; exit 97'
    local mut='echo "STUB-CALLED: hyprctl $*" >&2; exit 97'
    [[ ${2:-} == live ]] && mut='echo "hyprctl $*" >>"$CALLS"; echo ok'
    stub hyprctl "case \"\$1\" in
activeworkspace) echo '{\"id\":3,\"tiledLayout\":\"dwindle\"}' ;;
devices) echo '{\"mice\":[{\"name\":\"elan0001:00 04f3:3140 touchpad\"}],\"touch\":[{\"name\":\"wacom hid 52b5 finger\"}]}' ;;
monitors) echo '[{\"name\":\"eDP-1\",\"disabled\":false,\"focused\":true},{\"name\":\"DP-2\",\"disabled\":false,\"focused\":false}]' ;;
activewindow) echo '{\"at\":[10,20],\"size\":[300,200]}' ;;
*) $mut ;;
esac"
}

tree() { (cd "$HOME" && find . -mindepth 1 | LC_ALL=C sort); }

# wait_for COND_CMD... — poll up to 5 s.
wait_for() {
    local i
    for ((i = 0; i < 50; i++)); do
        "$@" && return 0
        sleep 0.1
    done
    return 1
}
no_flag() { [[ ! -e $FLAG ]]; }
has_flag() { [[ -e $FLAG ]]; }

# --- dry-run plans and purity ------------------------------------------------
trig_sandbox trigger-dry
before="$(tree)"
check_dry() { # LABEL NEEDLE CMD...
    local label=$1 needle=$2
    shift 2
    capture "$@" --dry-run
    assert_status "$label exits 0" 0 "$STATUS"
    assert_contains "$label plan" "$OUTPUT" "$needle"
    assert_dry_pure "$label" "$OUTPUT"
}
check_dry "screenshot region" "DRYRUN: grim -g 1,2 30x40 $HOME/PICTURES/screenshot-" haseen capture screenshot --geometry "1,2 30x40"
check_dry "screenshot output" "grim -o <focused monitor>" haseen capture screenshot output
check_dry "screenshot clipboard only" "DRYRUN: rm " haseen capture screenshot screen --no-save
check_dry "screenrecord" "-w 640x480+10+20 -c mp4" haseen capture screenrecord --geometry "10,20 640x480" --desktop-audio --microphone
assert_contains "screenrecord merges audio" "$OUTPUT" "-a default_output|default_input -ac aac"
assert_contains "screenrecord writes the flag with its start" "$OUTPUT" "date +%s >$FLAG"
assert_contains "screenrecord into Videos" "$OUTPUT" "-o $HOME/VIDEOS/screenrecording-"
# date(1) tokens in the folders are expanded at capture time (plan 253); a
# value without % is taken as it is, and $(...) in one is never run.
HASEEN_SCREENRECORD_DIR="$SANDBOX/rec/%Y-%m" check_dry "screenrecord into a dated folder" \
    "-o $SANDBOX/rec/$(date +%Y-%m)/screenrecording-" haseen capture screenrecord --fullscreen
HASEEN_SCREENSHOT_DIR="$SANDBOX/shots/%Y-%m" check_dry "screenshot into a dated folder" \
    "DRYRUN: grim -g 1,2 30x40 $SANDBOX/shots/$(date +%Y-%m)/screenshot-" haseen capture screenshot --geometry "1,2 30x40"
# shellcheck disable=SC2016 # the literal $(...) is the point
HASEEN_SCREENSHOT_DIR='/tmp/$(touch pwned)%%' check_dry "a folder is never evaluated" \
    'DRYRUN: grim -g 1,2 30x40 /tmp/$(touch pwned)%/screenshot-' haseen capture screenshot --geometry "1,2 30x40"
HASEEN_SCREENRECORD_DIR="$SANDBOX/plain" check_dry "a folder without tokens is unchanged" \
    "-o $SANDBOX/plain/screenrecording-" haseen capture screenrecord --fullscreen
check_dry "screenrecord fullscreen" "-w <focused monitor>" haseen capture screenrecord --fullscreen
check_dry "screenrecord window" "-w 300x200+10+20 -c mp4" haseen capture screenrecord --window
check_dry "text" "tesseract stdin stdout --oem 1 --psm 6 -l ara+eng -c preserve_interword_spaces=1 | wl-copy" haseen capture text --geometry "0,0 10x10"
check_dry "qr" "zbarimg -q --raw -Sdisable -Sqrcode.enable - | wl-copy --sensitive" haseen capture qr
check_dry "color" "hyprpicker -z -f hex" haseen capture color
check_dry "reminder set" "--on-active=5m --unit=haseen-reminder-5m-" haseen reminder set 5 tea is ready
assert_contains "reminder message file planned" "$OUTPUT" "tea is ready"
check_dry "reminder clear" "systemctl --user stop 'haseen-reminder-*.timer'" haseen reminder clear
check_dry "toggle gaps" "hyprctl eval <no-gaps.lua>" haseen toggle gaps
check_dry "toggle animations" "no-animations.lua" haseen toggle animations off
check_dry "toggle one-window-ratio" "single_window_aspect_ratio" haseen toggle one-window-ratio on
check_dry "toggle workspace-layout" 'haseen.workspace_mode({ workspace = "3", mode = "floating" })' haseen toggle workspace-layout
check_dry "toggle bar" "DRYRUN: haseen-shell-ipc bar toggle" haseen toggle bar
check_dry "touchpad" 'hl.device({ name = "elan0001:00 04f3:3140 touchpad", enabled = false })' haseen hardware touchpad
check_dry "touchscreen" 'name = "wacom hid 52b5 finger"' haseen hardware touchscreen off
check_dry "laptop display" 'hl.monitor({ output = "eDP-1", disabled = true })' haseen hardware laptop-display off
check_dry "mirror display" 'output = "DP-2", mode = "preferred", position = "auto", scale = 1, mirror = "eDP-1"' haseen hardware mirror-display on
check_dry "share file" "DRYRUN: systemd-run --user --quiet --collect localsend --headless send $HASEEN_PATH/VERSION" haseen share file "$HASEEN_PATH/VERSION"
check_dry "share folder" "--headless send $HASEEN_PATH" haseen share folder "$HASEEN_PATH"
check_dry "share clipboard" "DRYRUN: wl-paste > $XDG_RUNTIME_DIR/haseen-share/clipboard-" haseen share clipboard
check_dry "share receive" "DRYRUN: systemd-run --user --quiet --collect localsend" haseen share receive
check_dry "disk test" "write+read 64MB in $SANDBOX/x/disktest-" haseen test disk "$SANDBOX/x" --size 64
# 1x1 PNG as transcode input (outside HOME, so the tree check still holds).
base64 -d >"$SANDBOX/in.png" <<<"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg=="
check_dry "transcode" "-resize 2160x> -quality 85 -strip $SANDBOX/in-medium.jpg" haseen transcode "$SANDBOX/in.png"
assert_eq "dry runs leave HOME untouched" "$before" "$(tree)"
assert_eq "dry runs call nothing" "" "$(<"$CALLS")"

capture haseen capture screenshot --geometry "nonsense"
assert_status "bad geometry is a usage error" 2 "$STATUS"
capture haseen reminder set 0
assert_status "reminder needs minutes >= 1" 2 "$STATUS"
for c in capture-screenshot capture-screenrecord capture-text capture-qr capture-color reminder-set reminder-show \
    reminder-clear toggle-bar toggle-gaps toggle-animations toggle-workspace-layout toggle-one-window-ratio \
    hardware-laptop-display hardware-mirror-display hardware-touchpad hardware-touchscreen hardware-hybrid-gpu \
    share-clipboard share-file share-folder share-receive test-network test-disk transcode capture-gif capture-recent capture-replay toggle-replay; do
    capture "$REPO/bin/haseen-$c" --help
    assert_status "$c --help" 0 "$STATUS"
    assert_contains "$c has a summary" "$(<"$REPO/bin/haseen-$c")" "# haseen:summary "
done

assert_eq "transcode wrote nothing" no "$([[ -e $SANDBOX/in-medium.jpg ]] && echo yes || echo no)"

# --- PRINT: the capture toolbar, else the screenshot (plan 154) --------------
trig_sandbox trigger-toolbar
export QS_ANSWER="$SANDBOX/qs.answer" QS_STATUS="$SANDBOX/qs.status"
# The shell answers `shell plugins` from QS_ANSWER with QS_STATUS (qs exits 0
# even for a missing target); every other IPC call is logged.
stub qs 'case "$*" in
*" ipc call shell plugins") cat "$QS_ANSWER"; exit "$(cat "$QS_STATUS")" ;;
*) echo "qs $*" >>"$CALLS" ;;
esac'
# Both present, so the fallback plans laqta's pick (it comes before Omasnap,
# plan 202) whether or not the host has either, and fatal if run.
stub omasnap 'echo "STUB-CALLED: omasnap $*" >&2; exit 97'
stub laqta 'echo "STUB-CALLED: laqta $*" >&2; exit 97'
shell_answers() { # TEXT [STATUS]
    printf '%s\n' "$1" >"$QS_ANSWER"
    echo "${2:-0}" >"$QS_STATUS"
}
plugins_json() { # VALID ENABLED [ROLES] — haseen.capture's entry among others
    local roles='{"capture":"haseen.capture"}'
    [[ $# -lt 3 ]] || roles=$3
    printf '{"ready":true,"plugins":[{"id":"haseen.clock","valid":true,"enabled":true},{"id":"haseen.capture","valid":%s,"enabled":%s}],"roles":%s}' \
        "$1" "$2" "$roles"
}
before="$(tree)"
shell_answers "$(plugins_json true true)"
capture haseen capture toolbar --dry-run
assert_status "toolbar on: dry run exits 0" 0 "$STATUS"
assert_eq "toolbar on: PRINT toggles the toolbar" "DRYRUN: haseen-shell-ipc panel toggle haseen.capture" "$OUTPUT"
assert_eq "toolbar on: the dry run calls nothing" "" "$(<"$CALLS")"
capture haseen capture toolbar
assert_status "toolbar on: exits 0" 0 "$STATUS"
assert_contains "toolbar on: the shell toggles haseen.capture" "$(<"$CALLS")" " ipc call panel toggle haseen.capture"
fallback_case() { # LABEL ANSWER [STATUS]
    shell_answers "$2" "${3:-0}"
    : >"$CALLS"
    capture haseen capture toolbar --dry-run
    assert_status "$1: dry run exits 0" 0 "$STATUS"
    assert_not_contains "$1: no toolbar" "$OUTPUT" "panel toggle"
    assert_contains "$1: PRINT takes the screenshot, laqta's pick" "$OUTPUT" " laqta smart"
    assert_dry_pure "$1" "$OUTPUT"
    assert_eq "$1: nothing else reaches the shell" "" "$(<"$CALLS")"
}
fallback_case "toolbar off" "$(plugins_json true false)"
fallback_case "toolbar failed to load" "$(plugins_json false true)"
# Plan 233: a valid, enabled panel whose service never took the capture role
# (it failed to load, or shell.json lists no haseen.capture service) opens a
# toolbar that cannot capture.
fallback_case "toolbar's service not running" "$(plugins_json true true '{}')"
fallback_case "another plugin holds the capture role" "$(plugins_json true true '{"capture":"other.capture"}')"
fallback_case "toolbar not installed" '{"ready":true,"plugins":[{"id":"haseen.clock","valid":true,"enabled":true}]}'
fallback_case "no haseen shell running" 'No running instances for "shell.qml"' 255
fallback_case "a shell without the plugin list" 'Target not found.'
assert_eq "toolbar: HOME untouched" "$before" "$(tree)"
mkdir -p "$HOME/.local/state/haseen"
echo dms >"$HOME/.local/state/haseen/active-shell"
fallback_case "DMS active" "$(plugins_json true true)"
capture haseen capture toolbar region
assert_status "toolbar takes no mode" 2 "$STATUS"
capture "$REPO/bin/haseen-capture-toolbar" --help
assert_status "capture-toolbar --help" 0 "$STATUS"

# --- recording flag lifecycle (stub recorder) --------------------------------
trig_sandbox trigger-record
# A notification server that shows every notice and has the button of one
# with an action clicked (plan 241), and an xdg-open that records the file.
# The button clicked is $HOME/answer's (plan 292), a0 (the first) without it.
stub notify-send 'echo "notify-send $*" >>"$CALLS"
case " $* " in *" -A exec="*) echo 7; echo exec ;; *" -A "*) echo 7; cat "$HOME/answer" 2>/dev/null || echo a0 ;; esac'
stub xdg-open 'echo "xdg-open $*" >>"$CALLS"'
stub omacut 'echo "omacut $*" >>"$CALLS"'
# Fake gpu-screen-recorder: creates its -o file, finalizes on SIGINT, and
# says when SIGUSR2 pauses or resumes it (plan 291).
stub gpu-screen-recorder 'echo "gsr $*" >>"$CALLS"
out=""; prev=""
for a in "$@"; do [ "$prev" = "-o" ] && out=$a; prev=$a; done
trap "echo finalized >>\"\$out\"; exit 0" INT
trap "echo \"gsr usr2\" >>\"\$CALLS\"" USR2
echo started >"$out"
while :; do sleep 0.1; done'
# Fake ffprobe and ffmpeg for the finalize step (plan 291): ffprobe finds a
# sound track while $HOME/audio exists; ffmpeg copies its input to its last
# argument and marks it, fails while $HOME/ffmpeg-fails exists and takes 2 s
# while $HOME/ffmpeg-slow does.
stub ffprobe 'echo "ffprobe $*" >>"$CALLS"; [ -e "$HOME/audio" ] && echo audio; exit 0'
stub ffmpeg 'echo "ffmpeg $*" >>"$CALLS"
[ -e "$HOME/ffmpeg-fails" ] && exit 1
[ -e "$HOME/ffmpeg-slow" ] && sleep 2
in=""; prev=""; out=""
for a in "$@"; do [ "$prev" = "-i" ] && in=$a; prev=$a; out=$a; done
{ cat "$in"; echo faststart; } >"$out"'
capture haseen capture screenrecord --geometry "0,0 100x100"
assert_status "record start" 0 "$STATUS"
assert_contains "record start reports the file" "$OUTPUT" "Recording to $HOME/VIDEOS/screenrecording-"
assert_eq "flag exists while recording" yes "$([[ -e $FLAG ]] && echo yes)"
assert_eq "the flag holds the start in epoch seconds" yes "$([[ $(head -n1 "$FLAG") =~ ^[0-9]+$ ]] && echo yes)"
sup="$(head -n1 "$XDG_RUNTIME_DIR/haseen-screenrecord/pid" 2>/dev/null)"
assert_eq "supervisor alive" yes "$(kill -0 "$sup" 2>/dev/null && echo yes)"
assert_contains "recorder got the region" "$(<"$CALLS")" "gsr -w 100x100+0+0"
capture haseen capture screenrecord
assert_status "second call stops" 0 "$STATUS"
assert_contains "stop reported" "$OUTPUT" "Recording stopped"
wait_for no_flag || true
assert_eq "flag removed on stop" no "$([[ -e $FLAG ]] && echo yes || echo no)"
assert_contains "recorder finalized on SIGINT" "$(cat "$HOME"/VIDEOS/screenrecording-*.mp4)" "finalized"
# Plan 241: the start notice says how to stop in the toolbar's words; the
# saved notice has an Open button, and clicking it opens the video.
assert_contains "the start notice says how to stop" "$(<"$CALLS")" \
    "notify-send -a haseen Screen recording started Stop it as you started it: PRINT then Space, ALT + PRINT, or the controller's Guide button"
saved_shown() { grep -q "Screen recording saved" "$CALLS"; }
wait_for saved_shown || true
# Plan 292: Open, Trim (Omacut is installed) and GIF, and the size.
assert_contains "the saved notice has Open, Trim and GIF buttons" "$(<"$CALLS")" \
    "notify-send -a haseen -p -A a0=Open -A a1=Trim -A a2=GIF -- Screen recording saved ~/VIDEOS/screenrecording-"
assert_contains "and says the recording's size" "$(grep 'Screen recording saved' "$CALLS")" ".mp4 · 1 KB"
opened() { grep -q "^xdg-open" "$CALLS"; }
wait_for opened || true
assert_eq "clicking it opens the video" "xdg-open $(echo "$HOME"/VIDEOS/screenrecording-*.mp4)" "$(grep "^xdg-open" "$CALLS")"
# Plan 291: the saved file was finalized, its index moved to the front; no
# sound track, so no sound filter.
assert_contains "the saved file is finalized" "$(cat "$HOME"/VIDEOS/screenrecording-*.mp4)" "finalized
faststart"
assert_contains "the finalizing copy is a hidden file beside it" "$(grep '^ffmpeg' "$CALLS")" "$HOME/VIDEOS/.screenrecording-"
assert_contains "finalize moves the index to the front" "$(grep '^ffmpeg' "$CALLS")" "-map 0 -c copy -movflags +faststart"
assert_not_contains "no sound track: no sound filter" "$(grep '^ffmpeg' "$CALLS")" "-af"
assert_eq "no finalizing copy is left behind" "" "$(compgen -G "$HOME/VIDEOS/.*finalizing*" || true)"
capture haseen capture screenrecord --stop
assert_status "--stop with nothing running" 1 "$STATUS"
capture haseen capture screenrecord --pause
assert_status "--pause with nothing running" 1 "$STATUS"
assert_contains "--pause with nothing running says so" "$OUTPUT" "Not recording"

# The other buttons (plan 292): Trim hands the file to Omacut, GIF makes one.
for button in a1 a2; do
    rm -f "$HOME"/VIDEOS/*
    : >"$CALLS"
    echo "$button" >"$HOME/answer"
    haseen capture screenrecord --geometry "0,0 100x100" >/dev/null 2>&1
    haseen capture screenrecord >/dev/null 2>&1
    case $button in
    a1)
        trimmed() { grep -q '^omacut' "$CALLS"; }
        wait_for trimmed || true
        assert_eq "Trim hands the video to Omacut" "omacut $(echo "$HOME"/VIDEOS/screenrecording-*.mp4)" "$(grep '^omacut' "$CALLS")"
        ;;
    a2)
        gif_made() { compgen -G "$HOME/VIDEOS/screenrecording-*.gif" >/dev/null; }
        wait_for gif_made || true
        assert_eq "GIF makes one next to the video" "$(echo "$HOME"/VIDEOS/screenrecording-*.mp4 | sed 's/\.mp4$/.gif/')" \
            "$(compgen -G "$HOME/VIDEOS/screenrecording-*.gif" || true)"
        gif_saved() { grep -q 'GIF saved' "$CALLS"; }
        wait_for gif_saved || true
        assert_contains "and says so with its size" "$(grep 'GIF saved' "$CALLS")" ".gif · 1 KB"
        ;;
    esac
done
rm -f "$HOME/answer"

# --- pause and resume (plan 291) ----------------------------------------------
rm -f "$HOME"/VIDEOS/*.mp4
: >"$CALLS"
touch "$HOME/audio"
haseen capture screenrecord --geometry "0,0 100x100" >/dev/null 2>&1
start="$(head -n1 "$FLAG")"
capture haseen capture screenrecord --pause --dry-run
assert_contains "a dry-run pause plans the signal" "$OUTPUT" "DRYRUN: kill -USR2"
assert_eq "a dry-run pause sends nothing" "" "$(grep 'gsr usr2' "$CALLS" || true)"
capture haseen capture screenrecord --pause
assert_status "pause" 0 "$STATUS"
assert_contains "pause reported" "$OUTPUT" "Recording paused"
usr2() { [[ $(grep -c 'gsr usr2' "$CALLS") -ge $1 ]]; }
wait_for usr2 1 || true
assert_eq "pause sends the recorder SIGUSR2" 1 "$(grep -c 'gsr usr2' "$CALLS")"
assert_eq "the flag keeps the start and says since when it is paused" yes \
    "$([[ $(sed -n 1p "$FLAG") == "$start" && $(sed -n 2p "$FLAG") =~ ^paused\ [0-9]+$ ]] && echo yes)"
assert_contains "the pause notice says how to resume" "$(<"$CALLS")" \
    "notify-send -a haseen -t 2000 Screen recording paused ALT + SHIFT + PRINT resumes it"
# A pause of 100 s from a start 1000 s before it: resuming moves the start
# forward by the pause, so the clock reads 900 s.
now="$(date +%s)"
printf '%s\npaused %s\n' "$((now - 1000))" "$((now - 100))" >"$FLAG"
capture haseen capture screenrecord --pause
assert_contains "resume reported" "$OUTPUT" "Recording resumed"
wait_for usr2 2 || true
assert_eq "resume sends SIGUSR2 again" 2 "$(grep -c 'gsr usr2' "$CALLS")"
assert_eq "resuming leaves one line" 1 "$(wc -l <"$FLAG")"
moved="$(head -n1 "$FLAG")"
assert_eq "resuming moves the start forward by the pause" yes \
    "$([[ $((moved - (now - 900))) -ge 0 && $((moved - (now - 900))) -le 2 ]] && echo yes)"
# Stopping does not wait for the finalize step: the flag is gone at once,
# and the saved notice comes after it.
touch "$HOME/ffmpeg-slow"
t0="$(date +%s%N)"
capture haseen capture screenrecord
t1="$(date +%s%N)"
assert_contains "stop while finalizing reported" "$OUTPUT" "Recording stopped"
assert_eq "stop returns before the finalize step ends" yes "$([[ $(((t1 - t0) / 1000000)) -lt 1800 ]] && echo yes)"
wait_for no_flag || true
assert_eq "the flag goes before the finalize step ends" no "$([[ -e $FLAG ]] && echo yes || echo no)"
assert_not_contains "and before the saved notice" "$(<"$CALLS")" "Screen recording saved"
wait_for saved_shown || true
assert_contains "the saved notice follows the finalize step" "$(<"$CALLS")" "Screen recording saved"
assert_contains "a sound track: the first 400 ms are muted" "$(grep '^ffmpeg' "$CALLS")" \
    "-c:a aac -b:a 160k -af volume=enable='lt(t,0.4)':volume=0,afade=t=in:st=0.4:d=0.05"
rm -f "$HOME/ffmpeg-slow" "$HOME/audio"
# A failing ffmpeg keeps the recording as the recorder wrote it.
rm -f "$HOME"/VIDEOS/*.mp4
: >"$CALLS"
touch "$HOME/ffmpeg-fails"
haseen capture screenrecord --geometry "0,0 100x100" >/dev/null 2>&1
haseen capture screenrecord >/dev/null 2>&1
wait_for saved_shown || true
assert_eq "a failed finalize keeps the recorder's file" "started
finalized" "$(cat "$HOME"/VIDEOS/screenrecording-*.mp4)"
assert_eq "and leaves no finalizing copy" "" "$(compgen -G "$HOME/VIDEOS/.*finalizing*" || true)"
rm -f "$HOME/ffmpeg-fails"

# Recorder crash: the supervisor's trap still removes the flag.
haseen capture screenrecord --geometry "0,0 100x100" >/dev/null 2>&1
gsr="$(head -n1 "$XDG_RUNTIME_DIR/haseen-screenrecord/gsr.pid" 2>/dev/null)"
kill -9 "$gsr" 2>/dev/null
wait_for no_flag || true
assert_eq "flag removed when the recorder crashes" no "$([[ -e $FLAG ]] && echo yes || echo no)"
assert_contains "crash notified" "$(<"$CALLS")" "Screen recording saved"

# Supervisor SIGKILLed: flag is stale; the next run clears it.
haseen capture screenrecord --geometry "0,0 100x100" >/dev/null 2>&1
sup="$(head -n1 "$XDG_RUNTIME_DIR/haseen-screenrecord/pid" 2>/dev/null)"
gsr="$(head -n1 "$XDG_RUNTIME_DIR/haseen-screenrecord/gsr.pid" 2>/dev/null)"
kill -9 "$sup" 2>/dev/null
kill -9 "$gsr" 2>/dev/null
sleep 0.2
assert_eq "flag left behind by a killed supervisor" yes "$([[ -e $FLAG ]] && echo yes)"
capture haseen capture screenrecord --stop --dry-run
assert_contains "dry run plans the stale cleanup" "$OUTPUT" "DRYRUN: rm -f $FLAG"
assert_eq "dry run keeps the stale flag" yes "$([[ -e $FLAG ]] && echo yes)"
capture haseen capture screenrecord --stop
assert_contains "stale flag cleared" "$OUTPUT" "Cleared a stale recording flag"
assert_status "stale --stop then reports not recording" 1 "$STATUS"
assert_eq "stale flag gone" no "$([[ -e $FLAG ]] && echo yes || echo no)"

# The killed supervisor's PID went to another process of this user since:
# the toggle must start afresh, not SIGTERM that process (plan 199). Both the
# file this version writes (PID, start time) and an older one-line file.
sleep 30 &
other=$!
for pidfile in "$(printf '%s\n%s' "$other" 1)" "$other"; do
    mkdir -p "$XDG_RUNTIME_DIR/haseen-screenrecord"
    printf '%s\n' "$pidfile" >"$XDG_RUNTIME_DIR/haseen-screenrecord/pid"
    printf '%s\n' "$other" >"$XDG_RUNTIME_DIR/haseen-screenrecord/gsr.pid"
    date +%s >"$FLAG"
    capture haseen capture screenrecord --stop
    assert_eq "a reused supervisor PID is stale ($(wc -l <<<"$pidfile")-line file)" "1|Cleared a stale recording flag" "$STATUS|$(head -n1 <<<"$OUTPUT")"
    assert_eq "and the process holding it now is left alone" yes "$(kill -0 "$other" 2>/dev/null && echo yes)"
done
kill "$other" 2>/dev/null || true
wait "$other" 2>/dev/null || true

# An empty workspace: Hyprland answers {} for the active window. The toolbar
# starts the recorder detached, so the refusal must reach a notice, not only
# stderr (plan 233); nothing records and no flag is left.
stub hyprctl 'case "$1" in activewindow) echo "{}" ;; *) echo "STUB-CALLED: hyprctl $*" >&2; exit 97 ;; esac'
: >"$CALLS"
capture haseen capture screenrecord --window
assert_status "no focused window: the window recording fails" 1 "$STATUS"
assert_contains "no focused window: says why on stderr" "$OUTPUT" "no focused window"
assert_contains "no focused window: and in a notice" "$(<"$CALLS")" "notify-send -a haseen -u critical No window to capture Focus a window first"
assert_not_contains "no focused window: nothing recorded" "$(<"$CALLS")" "gsr "
assert_eq "no focused window: no flag" no "$([[ -e $FLAG ]] && echo yes || echo no)"

# --- GIF (plan 292) -------------------------------------------------------------
trig_sandbox trigger-gif
stub ffmpeg 'echo "STUB-CALLED: ffmpeg $*" >&2; exit 97'
mkdir -p "$HOME/v"
printf 'video\n' >"$HOME/v/clip.mp4"
capture haseen capture gif "$HOME/v/clip.mp4" --dry-run
assert_status "gif dry run" 0 "$STATUS"
assert_dry_pure "gif dry run" "$OUTPUT"
assert_contains "one pass: a palette from what moves, Bayer dithering, changed rectangles only" "$OUTPUT" \
    "-i $HOME/v/clip.mp4 -filter_complex [0:v]fps=15,scale='min(960,iw)':-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=5:diff_mode=rectangle -an -loop 0 -f gif $HOME/v/.clip.gif.making"
assert_contains "renamed into place at the end" "$OUTPUT" "DRYRUN: mv $HOME/v/.clip.gif.making $HOME/v/clip.gif"
capture haseen capture gif "$HOME/v/clip.mp4" --dry-run --width 480 --fps 10 --start 1.5 --end 0:04
assert_contains "width, frame rate and range, the range before the input" "$OUTPUT" \
    "-ss 1.5 -to 0:04 -i $HOME/v/clip.mp4 -filter_complex [0:v]fps=10,scale='min(480,iw)':-1"
touch "$HOME/v/clip.gif"
capture haseen capture gif "$HOME/v/clip.mp4" --dry-run
assert_contains "an existing GIF is kept: the next name" "$OUTPUT" "DRYRUN: mv $HOME/v/.clip-1.gif.making $HOME/v/clip-1.gif"
for bad in "--width 0" "--fps 200" "--start soon" "--end 1:2:3:4" "--output x.png"; do
    # shellcheck disable=SC2086 # the option and its value, two words
    capture haseen capture gif "$HOME/v/clip.mp4" $bad --dry-run
    assert_status "gif refuses $bad" 1 "$STATUS"
done
capture haseen capture gif "$HOME/v/none.mp4" --dry-run
assert_status "gif refuses a missing video" 1 "$STATUS"
capture haseen capture gif
assert_status "gif needs a video" 2 "$STATUS"
# A failing ffmpeg: a notice says so and nothing is left behind.
stub notify-send 'echo "notify-send $*" >>"$CALLS"; case " $* " in *" -p "*) echo 9 ;; esac'
stub ffmpeg 'for a; do out=$a; done; echo partial >"$out"; exit 1'
capture haseen capture gif "$HOME/v/clip.mp4"
assert_status "a failed GIF fails" 1 "$STATUS"
assert_contains "a notice shows while it is made" "$(<"$CALLS")" "notify-send -a haseen -p -- Making a GIF ~/v/clip-1.gif"
assert_contains "and becomes the failure" "$(<"$CALLS")" "notify-send -a haseen -u critical -r 9 -- GIF failed ffmpeg could not make ~/v/clip-1.gif"
assert_eq "no GIF and no partial file" "" "$(compgen -G "$HOME/v/*clip-1*" || true)"
# --no-notify prints the path only.
stub ffmpeg 'for a; do out=$a; done; echo gif >"$out"'
: >"$CALLS"
capture haseen capture gif "$HOME/v/clip.mp4" --no-notify --output "$HOME/v/out.gif"
assert_eq "--no-notify: the path, and no notice" "0|$HOME/v/out.gif|" "$STATUS|$OUTPUT|$(<"$CALLS")"

# --- recent captures (plan 293) -----------------------------------------------
trig_sandbox trigger-recent
stub xdg-user-dir 'case $1 in PICTURES) echo "$HOME/Pics" ;; VIDEOS) echo "$HOME/Vids" ;; MUSIC) echo "$HOME" ;; esac'
mkdir -p "$HOME/Pics" "$HOME/Vids" "$HOME/Music"
# touch_at FILE MINUTES-AGO — a capture with that age.
touch_at() { printf 'x%.0s' $(seq 1 "${3:-10}") >"$1"; touch -d "@$(($(date +%s) - $2 * 60))" "$1"; }
touch_at "$HOME/Pics/screenshot-a.png" 50
touch_at "$HOME/Pics/holiday.jpg" 1
touch_at "$HOME/Pics/.screenshot-hidden.png" 1
touch_at "$HOME/Vids/screenrecording-b.mp4" 40 2500
touch_at "$HOME/Vids/screenrecording-b.gif" 30
touch_at "$HOME/Music/audiorecording-c.opus" 20
touch_at "$HOME/Pics/screenshot-d.jpg" 10
capture haseen capture recent
assert_status "recent lists" 0 "$STATUS"
assert_eq "captures only, newest first, from the XDG folders (Music where XDG names \$HOME)" \
    "$HOME/Pics/screenshot-d.jpg
$HOME/Music/audiorecording-c.opus
$HOME/Vids/screenrecording-b.gif
$HOME/Vids/screenrecording-b.mp4
$HOME/Pics/screenshot-a.png" "$OUTPUT"
capture haseen capture recent --limit 2
assert_eq "--limit keeps the newest" 2 "$(wc -l <<<"$OUTPUT")"
capture haseen capture recent --limit 0
assert_status "--limit refuses 0" 1 "$STATUS"
# --json: kinds, sizes, a still for the video (ffmpeg writes its last argument).
stub ffmpeg 'echo "ffmpeg $*" >>"$CALLS"; for a; do out=$a; done; echo still >"$out"'
capture haseen capture recent --json --thumbs
assert_eq "json: kinds newest first" "image audio gif video image" "$(jq -r '[.items[].kind] | join(" ")' <<<"$OUTPUT")"
assert_eq "json: name, size and a whole-second time" "screenrecording-b.mp4|2500|true" \
    "$(jq -r '.items[3] | "\(.name)|\(.size)|\(.mtime == (.mtime | floor))"' <<<"$OUTPUT")"
assert_eq "json: a picture and a GIF are their own thumbnail, a sound has none" \
    "$HOME/Pics/screenshot-d.jpg||$HOME/Vids/screenrecording-b.gif" "$(jq -r '[.items[0].thumb, .items[1].thumb, .items[2].thumb] | join("|")' <<<"$OUTPUT")"
vthumb="$(jq -r '.items[3].thumb' <<<"$OUTPUT")"
assert_contains "json: a video's still is cached" "$vthumb" "$HOME/.cache/haseen/capture-thumbs/"
assert_eq "json: and is there" "still" "$(cat "$vthumb" 2>/dev/null)"
assert_contains "json: the still is half a second in, at most 320 px wide" "$(<"$CALLS")" "-ss 0.5 -i $HOME/Vids/screenrecording-b.mp4 -frames:v 1 -vf scale='min(320,iw)':-2"
: >"$CALLS"
capture haseen capture recent --json --thumbs
assert_eq "json: a cached still is not made again" "" "$(<"$CALLS")"
assert_eq "json: Omacut where it is installed" "false" "$(jq -r .omacut <<<"$OUTPUT")"
stub omacut 'exit 0'
capture haseen capture recent --json
assert_eq "json: Omacut found" "true" "$(jq -r .omacut <<<"$OUTPUT")"
assert_eq "json: no --thumbs, no still" "" "$(jq -r '.items[3].thumb' <<<"$OUTPUT")"
# A folder with date tokens: this month and the last.
this="$HOME/Shots/$(date +%Y-%m)" last="$HOME/Shots/$(date -d "$(date +%Y-%m-01) -1 day" +%Y-%m)"
mkdir -p "$this" "$last" "$HOME/Shots/2001-01"
touch_at "$this/screenshot-now.png" 5
touch_at "$last/screenshot-then.png" 60
touch_at "$HOME/Shots/2001-01/screenshot-old.png" 70
capture env HASEEN_SCREENSHOT_DIR="$HOME/Shots/%Y-%m" haseen capture recent
assert_contains "a dated folder: this month" "$OUTPUT" "$this/screenshot-now.png"
assert_contains "and the last" "$OUTPUT" "$last/screenshot-then.png"
assert_not_contains "and no other" "$OUTPUT" "screenshot-old.png"
assert_not_contains "the variable replaces the XDG folder" "$OUTPUT" "$HOME/Pics/"
# remember: the shell has no HASEEN_SCREENSHOT_DIR; a capture records it.
record="$HOME/.local/state/haseen/capture/folders"
capture env HASEEN_SCREENSHOT_DIR="$HOME/Shots/%Y-%m" haseen capture recent remember screenshot --dry-run
assert_eq "remember: a dry run records nothing" "DRYRUN: record screenshot=$HOME/Shots/%Y-%m in $record|no" \
    "$OUTPUT|$([[ -e $record ]] && echo yes || echo no)"
env HASEEN_SCREENSHOT_DIR="$HOME/Shots/%Y-%m" haseen capture recent remember screenshot
capture haseen capture recent
assert_contains "remember: the list reads the recorded folder" "$OUTPUT" "$this/screenshot-now.png"
assert_not_contains "remember: in place of the XDG one" "$OUTPUT" "$HOME/Pics/"
# A capture the toolbar starts runs without it and records the XDG folder;
# both are read.
haseen capture recent remember screenshot
capture haseen capture recent
assert_contains "remember: an empty setting adds the XDG folder" "$OUTPUT" "$HOME/Pics/screenshot-d.jpg"
assert_contains "remember: and keeps the dated one" "$OUTPUT" "$this/screenshot-now.png"
for d in x y z; do env HASEEN_SCREENSHOT_DIR="$HOME/$d" haseen capture recent remember screenshot; done
assert_eq "remember: the last three of a kind, newest first" "screenshot=$HOME/z
screenshot=$HOME/y
screenshot=$HOME/x" "$(<"$record")"
capture haseen capture recent remember sideways
assert_status "remember refuses an unknown kind" 1 "$STATUS"
rm -f "$record"
# The capture commands record their setting, and a dry run does not.
capture env HASEEN_SCREENRECORD_DIR="$HOME/Vids2" haseen capture screenrecord --stop
assert_eq "screenrecord records its folder setting" "screenrecord=$HOME/Vids2" "$(cat "$record" 2>/dev/null)"
rm -f "$record"
capture env HASEEN_SCREENRECORD_DIR="$HOME/Vids2" haseen capture screenrecord --fullscreen --dry-run
assert_eq "a dry run records nothing" no "$([[ -e $record ]] && echo yes || echo no)"
assert_contains "screenshot records it too" "$(cat "$REPO/bin/haseen-capture-screenshot")" 'haseen-capture-recent" remember screenshot'
assert_contains "and the sound recorder" "$(cat "$REPO/bin/haseen-capture-audiorecord")" 'haseen-capture-recent" remember audiorecord'
# copy: a picture as itself, anything else as the file.
mkdir -p "$HOME/My Pics"
touch_at "$HOME/My Pics/screenrecording-e.mp4" 1
capture haseen capture recent copy "$HOME/Pics/screenshot-d.jpg" --dry-run
assert_eq "copy: a JPEG as image/jpeg" "DRYRUN: wl-copy --type image/jpeg < $HOME/Pics/screenshot-d.jpg" "$OUTPUT"
capture haseen capture recent copy "$HOME/My Pics/screenrecording-e.mp4" --dry-run
assert_eq "copy: a video as a percent-encoded file URI" \
    "DRYRUN: wl-copy --type text/uri-list <<< file://${HOME// /%20}/My%20Pics/screenrecording-e.mp4" "$OUTPUT"
capture haseen capture recent copy "$HOME/Pics/screenshot-a.png"
assert_contains "copy: a PNG reaches wl-copy with its type" "$(<"$CALLS")" "wl-copy --type image/png: xxxxxxxxxx"
capture haseen capture recent folder "$HOME/Pics/screenshot-a.png" --dry-run
assert_eq "folder: opens the folder" "DRYRUN: setsid -f xdg-open $HOME/Pics" "$OUTPUT"
# trash: gio's, and only a capture.
stub gio 'echo "gio $*" >>"$CALLS"'
capture haseen capture recent trash "$HOME/Pics/screenshot-a.png" --dry-run
assert_dry_pure "trash dry run" "$OUTPUT"
assert_contains "trash: a dry run plans gio trash" "$OUTPUT" "DRYRUN: gio trash -- $HOME/Pics/screenshot-a.png"
: >"$CALLS"
capture haseen capture recent trash "$HOME/Pics/screenshot-a.png"
assert_eq "trash: gio trash moves it" "0|gio trash -- $HOME/Pics/screenshot-a.png" "$STATUS|$(<"$CALLS")"
for bad in "$HOME/Pics/holiday.jpg" "$HOME/Pics/none.png" "$HOME/.bashrc"; do
    : >"$CALLS"
    capture haseen capture recent trash "$bad"
    assert_eq "trash refuses $(basename "$bad")" "1|" "$STATUS|$(<"$CALLS")"
done
capture haseen capture recent copy "$HOME/Pics/holiday.jpg"
assert_status "copy refuses a file that is not a capture" 1 "$STATUS"

# --- instant replay (plan 294) ------------------------------------------------
trig_sandbox trigger-replay
WANTS_DIR="$XDG_CONFIG_HOME/systemd/user/graphical-session.target.wants"
RFLAG="$HOME/.local/state/haseen/flags/replay"
RDIR="$XDG_RUNTIME_DIR/haseen-replay"
stub systemctl 'echo "systemctl $*" >>"$CALLS"'
capture haseen toggle replay status
assert_eq "replay is off by default" "0|off" "$STATUS|$OUTPUT"
capture haseen toggle replay on --dry-run
assert_eq "on enables the unit" "DRYRUN: systemctl --user enable --now haseen-replay.service" "$OUTPUT"
capture haseen toggle replay off --dry-run
assert_eq "off disables it" "DRYRUN: systemctl --user disable --now haseen-replay.service" "$OUTPUT"
stub gsr-cli 'exit 0'
capture haseen toggle replay on
assert_contains "on: the unit and a notice that names the key" "$(<"$CALLS")" "systemctl --user enable --now haseen-replay.service
notify-send -a haseen -u low -- Instant replay on CTRL + ALT + PRINT saves the last minute"
assert_contains "the unit runs the buffer" "$(cat "$HASEEN_PATH/systemd/user/haseen-replay.service")" "ExecStart=haseen capture replay run"
# Off: save says so and offers to turn it on.
stub notify-send 'echo "notify-send $*" >>"$CALLS"; case " $* " in *" -A "*) echo 7 ;; esac'
stub gsr-cli 'echo "gsr-cli $*" >>"$CALLS"; case $3 in status) [ -e "$HOME/gsr-up" ] ;; save-replay) cp "$HOME/clip.mp4" "$HOME/Replay_x.mp4"; echo "$HOME/Replay_x.mp4" ;; esac'
: >"$CALLS"
capture haseen capture replay save
assert_eq "save while off fails" "1" "$STATUS"
notice_sent() { grep -q "Instant replay is off" "$CALLS"; }
wait_for notice_sent || true
assert_contains "and offers to turn it on" "$(<"$CALLS")" "notify-send -a haseen -p -A a0=Turn on -- Instant replay is off"
capture haseen capture replay status
assert_eq "status: off" "off" "$OUTPUT"
mkdir -p "$WANTS_DIR"
ln -sf /dev/null "$WANTS_DIR/haseen-replay.service"
capture haseen capture replay status
assert_eq "status: on but not running is paused" "paused" "$OUTPUT"
: >"$CALLS"
capture haseen capture replay save
assert_eq "save while paused fails, saying why" "1|notify-send -a haseen -u low Instant replay is paused It runs while the computer is plugged in and nothing else records the screen" \
    "$STATUS|$(grep '^notify-send' "$CALLS")"
# Running: a socket the recorder answers on.
mkdir -p "$RDIR"
python3 -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$RDIR/gsr.sock"
touch "$HOME/gsr-up"
capture haseen capture replay status
assert_eq "status: on" "on" "$OUTPUT"
capture haseen capture replay save 30 --dry-run
assert_dry_pure "replay save dry run" "$OUTPUT"
assert_contains "save asks the recorder for those seconds" "$OUTPUT" "DRYRUN: gsr-cli -ipc $RDIR/gsr.sock save-replay 30"
capture haseen capture replay save soon
assert_status "save refuses a time that is not whole seconds" 1 "$STATUS"
printf 'clip\n' >"$HOME/clip.mp4"
: >"$CALLS"
capture env HASEEN_SCREENRECORD_DIR="$HOME/Vids/%Y-%m" haseen capture replay save
assert_status "save" 0 "$STATUS"
saved="$HOME/Vids/$(date +%Y-%m)/$(basename "$OUTPUT")"
assert_eq "the clip lands in the recordings folder as a replay" "$saved" "$OUTPUT"
assert_contains "named as one" "$OUTPUT" "-replay.mp4"
assert_eq "and is the recorder's clip" "clip" "$(cat "$saved" 2>/dev/null)"
assert_eq "nothing is left beside it" "no" "$([[ -e $HOME/Replay_x.mp4 ]] || compgen -G "$HOME/Vids/*/.*" >/dev/null && echo yes || echo no)"
replay_saved() { grep -q "Replay saved" "$CALLS"; }
wait_for replay_saved || true
assert_contains "the saved notice, with its buttons" "$(<"$CALLS")" "-A a0=Open -A a1=GIF -- Replay saved ~/Vids/$(date +%Y-%m)/screenrecording-"
assert_eq "the folder is recorded for the recent captures panel" "screenrecord=$HOME/Vids/%Y-%m" \
    "$(grep '^screenrecord=' "$HOME/.local/state/haseen/capture/folders")"
# hold and resume, for the screen recorder.
: >"$CALLS"
capture haseen capture replay hold
assert_eq "hold stops the running buffer" "systemctl --user stop haseen-replay.service" "$(grep '^systemctl' "$CALLS")"
assert_eq "and remembers it did" yes "$([[ -e $RDIR/held ]] && echo yes)"
: >"$CALLS"
capture haseen capture replay resume
assert_eq "resume starts it again" "systemctl --user start haseen-replay.service|no" "$(grep '^systemctl' "$CALLS")|$([[ -e $RDIR/held ]] && echo yes || echo no)"
: >"$CALLS"
capture haseen capture replay resume
assert_eq "a second resume does nothing" "" "$(grep '^systemctl' "$CALLS" || true)"
touch "$RDIR/held"
rm -f "$WANTS_DIR/haseen-replay.service"
capture haseen capture replay resume
assert_eq "resume after the toggle went off starts nothing" "|no" "$(grep '^systemctl' "$CALLS" || true)|$([[ -e $RDIR/held ]] && echo yes || echo no)"
assert_contains "the screen recorder holds it" "$(cat "$REPO/bin/haseen-capture-screenrecord")" 'haseen-capture-replay" hold'
assert_contains "and resumes it as it releases" "$(sed -n '/release() {/,/^    }/p' "$REPO/bin/haseen-capture-screenrecord")" 'haseen-capture-replay" resume'
rm -f "$RDIR/gsr.sock" "$HOME/gsr-up"

# The service's loop: the buffer while plugged in, nothing on battery. A
# fixture power supply, a fake recorder and udev events written to a file.
SYSR="$SANDBOX/sysroot"
mkdir -p "$SYSR/sys/class/power_supply/AC" "$SYSR/sys/class/power_supply/hidpp_battery_0"
echo Mains >"$SYSR/sys/class/power_supply/AC/type"
echo 1 >"$SYSR/sys/class/power_supply/AC/online"
echo Battery >"$SYSR/sys/class/power_supply/hidpp_battery_0/type"
: >"$HOME/udev"
stub udevadm 'exec tail -n0 -f "$HOME/udev"'
stub gpu-screen-recorder 'echo "gsr $*" >>"$CALLS"; trap "echo gsr-int >>\"\$CALLS\"; exit 0" INT; while :; do sleep 0.1; done'
: >"$CALLS"
# Default dispositions, as systemd starts it: a background job here would
# start with SIGINT ignored, which a script cannot undo for the recorder.
env --default-signal=INT env --default-signal=INT HASEEN_SYSROOT="$SYSR" haseen capture replay run >"$SANDBOX/replay.log" 2>&1 &
loop=$!
has_rflag() { [[ -e $RFLAG ]]; }
no_rflag() { [[ ! -e $RFLAG ]]; }
wait_for has_rflag || true
assert_eq "plugged in: the buffer runs and the flag holds its length" "60" "$(cat "$RFLAG" 2>/dev/null)"
assert_contains "the focused monitor, 60 s in memory at a constant 15 Mb/s, the desktop's sound" "$(grep '^gsr' "$CALLS")" \
    "gsr -w eDP-1 -c mp4 -k auto -f 60 -fm cfr -fallback-cpu-encoding yes -r 60 -replay-storage ram -bm cbr -q 15000 -a default_output -ac aac -o $RDIR/out -ipc $RDIR/gsr.sock"
echo 0 >"$SYSR/sys/class/power_supply/AC/online"
echo "UDEV change power_supply" >>"$HOME/udev"
wait_for no_rflag || true
assert_eq "unplugged: the flag goes" no "$([[ -e $RFLAG ]] && echo yes || echo no)"
stopped() { grep -q gsr-int "$CALLS"; }
wait_for stopped || true
assert_contains "and the recorder is stopped" "$(<"$CALLS")" "gsr-int"
told() { grep -q "Instant replay paused" "$CALLS"; }
wait_for told || true
assert_contains "one notice says so" "$(<"$CALLS")" "notify-send -a haseen -u low Instant replay paused It runs again when the computer is plugged in"
echo "UDEV change power_supply" >>"$HOME/udev"
sleep 0.5
assert_eq "another event on battery: still one notice" 1 "$(grep -c 'Instant replay paused' "$CALLS")"
echo 1 >"$SYSR/sys/class/power_supply/AC/online"
echo "UDEV change power_supply" >>"$HOME/udev"
wait_for has_rflag || true
assert_eq "plugged in again: the buffer runs" yes "$([[ -e $RFLAG ]] && echo yes)"
assert_contains "and a notice says so" "$(<"$CALLS")" "notify-send -a haseen -u low Instant replay is on again CTRL + ALT + PRINT saves the last minute"
assert_eq "a second recorder, not a third" 2 "$(grep -c '^gsr -w' "$CALLS")"
kill -TERM "$loop"
wait "$loop" 2>/dev/null || true
assert_eq "stopping the service removes the flag" no "$([[ -e $RFLAG ]] && echo yes || echo no)"
sleep 0.3
assert_eq "and leaves no recorder or udev listener" "" \
    "$(ps -eo args= | grep -E "^(/bin/sh $SANDBOX/stubs/gpu-screen-recorder|tail -n0 -f $HOME/udev)" || true)"
# A desktop: no mains supply at all counts as plugged in.
rm -rf "$SYSR/sys/class/power_supply/AC"
: >"$CALLS"
HASEEN_SYSROOT="$SYSR" haseen capture replay run >"$SANDBOX/replay.log" 2>&1 &
loop=$!
wait_for has_rflag || true
assert_eq "a desktop with only a mouse's battery runs it" yes "$([[ -e $RFLAG ]] && echo yes)"
kill -TERM "$loop"
wait "$loop" 2>/dev/null || true

# --- reminders ---------------------------------------------------------------
trig_sandbox trigger-reminder
capture haseen reminder set 10 call mom
assert_status "reminder set" 0 "$STATUS"
assert_contains "systemd-run timer" "$(<"$CALLS")" "systemd-run --user --quiet --collect --on-active=10m --unit=haseen-reminder-10m-"
unit="$(grep -o 'haseen-reminder-10m-[0-9-]*' "$CALLS" | head -n1)"
assert_eq "message saved" "call mom" "$(cat "$XDG_RUNTIME_DIR/haseen-reminders/$unit.message" 2>/dev/null)"
next=$((($(date +%s) + 600) * 1000000))
stub systemctl "case \"\$*\" in
*list-timers*) echo '[{\"unit\":\"$unit.timer\",\"next\":$next},{\"unit\":\"haseen-reminder-1m-1.timer\",\"next\":1}]' ;;
*stop*) echo \"systemctl \$*\" >>\"\$CALLS\" ;;
esac"
capture haseen reminder show --json
assert_eq "show lists the pending reminder only" "call mom|1" "$(jq -r '"\(.[0].message)|\(length)"' <<<"$OUTPUT")"
assert_eq "its JSON keeps the documented fields" '["at","atTime","message","remainingSeconds","unit"]' "$(jq -c '.[0] | keys' <<<"$OUTPUT")"
capture haseen reminder clear
assert_contains "clear stops timers" "$(<"$CALLS")" "systemctl --user stop haseen-reminder-*.timer"
assert_eq "clear removes messages" "" "$(ls "$XDG_RUNTIME_DIR/haseen-reminders")"

# Two reminders of the same length set within one second get their own units
# and keep their own messages (plan 200).
trig_sandbox trigger-reminder-twice
stub date 'if [ "$*" = "+%s" ]; then echo 1700000000; else exec /usr/bin/date "$@"; fi'
haseen reminder set 5 stand up >/dev/null
haseen reminder set 5 drink water >/dev/null
units="$(grep -o 'haseen-reminder-5m-[0-9-]*' "$CALLS" | sort -u)"
assert_eq "two reminders in one second are two units" 2 "$(grep -c . <<<"$units")"
assert_eq "and keep their own messages" "drink water|stand up" \
    "$(for u in $units; do cat "$XDG_RUNTIME_DIR/haseen-reminders/$u.message"; echo; done | sort | paste -sd'|')"

# The default message is the interface language's on the toast, English in
# the terminal and in what show --json reads back (plan 200).
trig_sandbox trigger-reminder-ar
mkdir -p "$XDG_CONFIG_HOME/haseen"
echo ar >"$XDG_CONFIG_HOME/haseen/language"
capture haseen reminder set 3
assert_contains "the terminal line stays English" "$OUTPUT" "Your 3 minutes are up"
assert_contains "the timer's toast is Arabic" "$(<"$CALLS")" "انقضت دقائقك الـ3"
next=$((($(date +%s) + 180) * 1000000))
stub systemctl "case \"\$*\" in
*list-timers*) echo '[{\"unit\":\"haseen-reminder-3m-1700000000-42.timer\",\"next\":$next}]' ;;
esac"
capture haseen reminder show --json
assert_eq "show --json keeps the English default" "Your 3 minutes are up" "$(jq -r '.[0].message' <<<"$OUTPUT")"
: >"$CALLS"
capture haseen reminder show --notify
assert_contains "show --notify lists it in Arabic" "$(<"$CALLS")" "التذكيرات القادمة"
assert_contains "its time left too" "$(<"$CALLS")" " دقيقة  انقضت دقائقك الـ3"
assert_not_contains "with no English left in it" "$(<"$CALLS")" "minutes are up"
rm "$XDG_CONFIG_HOME/haseen/language"

# --- toggles and hardware (real runs against the fake hyprctl) ----------------
trig_sandbox trigger-toggle live
T="$HOME/.local/state/haseen/toggles/hypr"
haseen toggle gaps >/dev/null
assert_contains "gaps on writes the toggle" "$(cat "$T/no-gaps.lua" 2>/dev/null)" "gaps_in = 0"
assert_contains "gaps on applies live" "$(<"$CALLS")" "hyprctl eval -- haseen toggle: no window gaps"
haseen toggle gaps >/dev/null
assert_eq "gaps off removes the toggle" no "$([[ -e $T/no-gaps.lua ]] && echo yes || echo no)"
assert_contains "gaps off reloads" "$(<"$CALLS")" "hyprctl reload"
haseen toggle animations off >/dev/null
assert_eq "animations off persists" yes "$([[ -e $T/no-animations.lua ]] && echo yes)"
haseen toggle animations on >/dev/null
assert_eq "animations on clears" no "$([[ -e $T/no-animations.lua ]] && echo yes || echo no)"
haseen toggle workspace-layout >/dev/null
assert_eq "workspace layout persisted" 'haseen.workspace_mode({ workspace = "3", mode = "floating" })' "$(cat "$T/workspace-layout-3.lua" 2>/dev/null)"
haseen hardware touchpad off >/dev/null
assert_contains "touchpad off persisted" "$(cat "$T/touchpad-disabled.lua" 2>/dev/null)" "enabled = false"
haseen hardware touchpad >/dev/null
assert_contains "touchpad toggles back on" "$(<"$CALLS")" "enabled = true"
haseen hardware laptop-display off >/dev/null
capture haseen hardware mirror-display on
assert_eq "mirror replaces laptop-off" "no yes" "$([[ -e $T/laptop-display-off.lua ]] && echo yes || echo no) $([[ -e $T/mirror-display.lua ]] && echo yes)"
capture haseen hardware laptop-display off
assert_status "laptop off refused while mirroring" 1 "$STATUS"
stub hyprctl 'case "$1" in monitors) echo "[{\"name\":\"eDP-1\",\"disabled\":false}]" ;; *) echo "hyprctl $*" >>"$CALLS" ;; esac'
rm -f "$T/mirror-display.lua"
capture haseen hardware laptop-display off
assert_status "never disables the only display" 1 "$STATUS"
assert_contains "only-display message" "$OUTPUT" "only active display"

# --- QR decode, clipboard, disk test (real tools, sandboxed files) -----------
trig_sandbox trigger-real
if command -v qrencode >/dev/null && command -v zbarimg >/dev/null; then
    qrencode -o "$SANDBOX/qr.png" "otpauth://totp/haseen?secret=ABC"
    capture haseen capture qr --image "$SANDBOX/qr.png"
    assert_status "qr decode" 0 "$STATUS"
    assert_not_contains "qr secret not printed" "$OUTPUT" "secret=ABC"
    assert_contains "qr copied as sensitive" "$(<"$CALLS")" "wl-copy --sensitive: otpauth://totp/haseen?secret=ABC"
    assert_not_contains "qr secret not notified" "$(grep notify-send "$CALLS")" "secret"
fi
HASEEN_DISKTEST_NO_FIO=1 capture haseen test disk "$SANDBOX/disk" --size 16
assert_status "disk test (dd)" 0 "$STATUS"
assert_contains "disk test write rate" "$OUTPUT" "write"
assert_eq "disk test cleans up" "" "$(ls -A "$SANDBOX/disk")"
