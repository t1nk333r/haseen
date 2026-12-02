# shellcheck shell=bash
# haseen:covers bin/haseen-bar-mist bin/haseen-bar-text-color share/haseen/shell/BarMist.qml
# haseen:covers share/haseen/shell/FrameTextColor.qml share/haseen/shell/shell.qml
# haseen:covers share/haseen/shell/Haseen/Config.qml share/haseen/default/shell.json
# haseen:covers share/haseen/lib/settings.sh NOTICE.md
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# The transparent bar from Omarchy 4.6 (plan 211): the text colour script's
# point-sampled contrast decision and its "mist" answer against light, dark
# and low-contrast fixture wallpapers, its resource bounds, `haseen bar mist`,
# the defaults (a solid bar and no mist, nothing sampled), and under the real
# shell: the mist only behind a transparent bar with bar.mist on, and a
# sample only when the wallpaper link moves, not on other writes beside it.

SHELL_DIR="$HASEEN_PATH/shell"
QS_BIN=${QS_BIN:-/usr/bin/qs}
REAL_MAGICK="$(command -v magick || true)"
FG='#a9b1d6' # Tokyo Night text
BG='#1a1b26' # Tokyo Night background

CFG() { printf '%s' "$XDG_CONFIG_HOME/haseen/shell.json"; }
ipc_stub() { stub qs "echo \"qs: \$*\" >>'$SANDBOX/qs.log'"; }
ipc_calls() {
    cat "$SANDBOX/qs.log" 2>/dev/null || true
    : >"$SANDBOX/qs.log"
}

# ppm FILE W H "R G B" — one colour.
ppm() {
    local file="$1" w="$2" h="$3" x y
    {
        printf 'P3\n%d %d\n255\n' "$w" "$h"
        for ((y = 0; y < h; y++)); do
            for ((x = 0; x < w; x++)); do printf '%s ' "$4"; done
            printf '\n'
        done
    } >"$file"
}
# stripes FILE W H — 1 px black and white columns (stipple-like detail).
stripes() {
    local file="$1" w="$2" h="$3" x y
    {
        printf 'P3\n%d %d\n255\n' "$w" "$h"
        for ((y = 0; y < h; y++)); do
            for ((x = 0; x < w; x++)); do
                if ((x % 2)); then printf '255 255 255 '; else printf '0 0 0 '; fi
            done
            printf '\n'
        done
    } >"$file"
}
# split FILE W H — a light top half over a dark bottom half.
split() {
    local file="$1" w="$2" h="$3" x y
    {
        printf 'P3\n%d %d\n255\n' "$w" "$h"
        for ((y = 0; y < h; y++)); do
            for ((x = 0; x < w; x++)); do
                if ((y < h / 2)); then printf '244 241 232 '; else printf '16 16 24 '; fi
            done
            printf '\n'
        done
    } >"$file"
}

# --- the default is unchanged: a solid bar, no mist -------------------------
sandbox mist-default
assert_eq "the bar is solid by default" false "$(jq '.bar.transparent' "$HASEEN_PATH/default/shell.json")"
assert_eq "the mist is off by default" false "$(jq '.bar.mist' "$HASEEN_PATH/default/shell.json")"
assert_contains "Config reads bar.mist as off unless it is true" "$(cat "$SHELL_DIR/Haseen/Config.qml")" \
    "readonly property bool barMist: bar.mist === true"
rows="$(haseen settings list --json)"
assert_eq "the settings index lists the mist, off" "off" \
    "$(jq -r '.[] | select(.key == "bar.mist") | .value' <<<"$rows")"
assert_eq "and transparency, off" "off" \
    "$(jq -r '.[] | select(.key == "bar.transparent") | .value' <<<"$rows")"

# --- haseen bar mist ----------------------------------------------------------
sandbox mist-cli
capture haseen bar mist --help
assert_status "mist --help exits 0" 0 "$STATUS"
assert_contains "help says it needs a transparent bar" "$OUTPUT" "does nothing while the bar is solid"
assert_contains "the bar group lists it" "$(haseen bar --help 2>&1 || true)" "haseen bar mist"
capture haseen bar mist --dry-run
assert_status "mist --dry-run exits 0" 0 "$STATUS"
assert_dry_pure "mist --dry-run" "$OUTPUT"
assert_contains "dry run shows the new value" "$OUTPUT" '"mist": true'
assert_contains "dry run shows the IPC apply" "$OUTPUT" "DRYRUN: haseen shell ipc bar mist on"
assert_eq "dry run wrote nothing" no "$([[ -e $(CFG) ]] && echo yes || echo no)"
ipc_stub
capture haseen bar mist
assert_status "mist (toggle) exits 0" 0 "$STATUS"
assert_eq "toggle from the default turns it on" true "$(jq '.bar.mist' "$(CFG)")"
assert_eq "and leaves the bar solid" null "$(jq '.bar.transparent' "$(CFG)")"
assert_eq "applies live over IPC" "qs: -p $HASEEN_PATH/shell ipc call bar mist on" "$(ipc_calls)"
capture haseen bar mist off
assert_eq "off" false "$(jq '.bar.mist' "$(CFG)")"
assert_contains "off applies live" "$(ipc_calls)" "ipc call bar mist off"
capture haseen bar mist on --no-apply
assert_eq "--no-apply saves" true "$(jq '.bar.mist' "$(CFG)")"
assert_eq "--no-apply calls nothing" "" "$(ipc_calls)"
capture haseen bar mist sideways
assert_status "an unknown mode is a usage error" 2 "$STATUS"
for v in off on off; do
    capture haseen settings set bar.mist "$v"
    assert_status "settings set bar.mist $v succeeds" 0 "$STATUS"
    assert_eq "settings set bar.mist $v, then list says $v" "$v" \
        "$(haseen settings list --json | jq -r '.[] | select(.key == "bar.mist") | .value')"
done
shell_qml="$(cat "$SHELL_DIR/shell.qml")"
assert_contains "the bar IPC target answers mist()" "$shell_qml" "function mist(mode: string): string {"
assert_contains "and saves through the CLI without an echo" "$shell_qml" \
    'applySetting(["bar", "mist"], want, ["bar", "mist", want ? "on" : "off"]);'

# --- the text colour script: decisions -----------------------------------------
sandbox mist-script
W="$SANDBOX/wall"
mkdir -p "$W"
ppm "$W/dark.ppm" 16 9 "16 16 24"
ppm "$W/light.ppm" 16 9 "244 241 232"
ppm "$W/grey.ppm" 16 9 "97 97 97" # low contrast for both Tokyo Night colours
stripes "$W/stripes.ppm" 320 18
split "$W/split.ppm" 16 18
tc() { capture haseen bar text-color "$@"; }
if [[ -n $REAL_MAGICK ]]; then
    tc top 28 "$FG" "$BG" --background "$W/dark.ppm" --screen 320x180 --mist
    assert_eq "dark wallpaper: the light theme text, no mist" "$FG" "$OUTPUT"
    tc top 28 "$FG" "$BG" --background "$W/light.ppm" --screen 320x180 --mist
    assert_eq "light wallpaper: the dark contrast colour, no mist" "$BG" "$OUTPUT"
    tc top 28 "$FG" "$BG" --background "$W/grey.ppm" --screen 320x180 --mist
    assert_eq "low-contrast wallpaper: mist" mist "$OUTPUT"
    tc top 28 "$FG" "$BG" --background "$W/grey.ppm" --screen 320x180
    assert_eq "without --mist it never answers mist" "$FG" "$OUTPUT"
    tc top 28 "$FG" "$BG" --background "$W/stripes.ppm" --screen 320x180 --mist
    assert_eq "1 px stripes are not averaged into a readable grey" mist "$OUTPUT"
    tc top 28 "$FG" "$BG" --background "$W/stripes.ppm" --screen 320x180
    assert_eq "and without --mist pick a theme colour" true \
        "$([[ $OUTPUT == "$FG" || $OUTPUT == "$BG" ]] && echo true || echo false)"
    # The light top half is under a top bar, the dark bottom under a bottom one.
    tc top 28 "$FG" "$BG" --background "$W/split.ppm" --screen 320x180 --mist
    assert_eq "a top bar reads its own strip (light)" "$BG" "$OUTPUT"
    tc bottom 28 "$FG" "$BG" --background "$W/split.ppm" --screen 320x180 --mist
    assert_eq "a bottom bar reads its own strip (dark)" "$FG" "$OUTPUT"
    # A 4K screen samples on a 1920 px canvas.
    tc top 42 "$FG" "$BG" --background "$W/light.ppm" --screen 3840x2160 --mist
    assert_eq "a 4K screen still decides" "$BG" "$OUTPUT"
    # The screen from hyprctl is logical: 3840x2160 at scale 2 is 1920x1080.
    stub hyprctl 'echo "[{\"width\":2160,\"height\":3840,\"scale\":2,\"transform\":1}]"'
    stub magick "printf '%s\n' \"\$*\" >>'$SANDBOX/magick.log'; exec '$REAL_MAGICK' \"\$@\""
    tc top 28 "$FG" "$BG" --background "$W/light.ppm" --mist
    assert_eq "a rotated, scaled monitor decides" "$BG" "$OUTPUT"
    assert_contains "on its logical size" "$(cat "$SANDBOX/magick.log")" "-crop 1920x28+0+0"
    # 28 is a multiple of 7, so the strip takes 11 rows.
    assert_contains "on a prime grid coprime to the strip" "$(cat "$SANDBOX/magick.log")" "-sample 239x11!"
    # Bounded like Omarchy's: memory, no map or disk spill, 5 s, 2 threads.
    stub magick "env | grep '^MAGICK_' | sort >'$SANDBOX/magick.env'; exec '$REAL_MAGICK' \"\$@\""
    tc top 28 "$FG" "$BG" --background "$W/light.ppm" --screen 320x180
    assert_eq "ImageMagick runs under Omarchy's resource limits" \
        "MAGICK_DISK_LIMIT=0 MAGICK_MAP_LIMIT=0 MAGICK_MEMORY_LIMIT=512MiB MAGICK_THREAD_LIMIT=2 MAGICK_TIME_LIMIT=5" \
        "$(tr '\n' ' ' <"$SANDBOX/magick.env" | sed 's/ $//')"
    rm -f "$SANDBOX/stubs/magick" "$SANDBOX/stubs/hyprctl"
else
    echo "  (magick missing: wallpaper decisions not exercised, fallbacks only)" >&2
fi
stub magick 'printf "P3\n1 1\n255\n"'
tc top 28 "$FG" "$BG" --background "$W/light.ppm" --screen 320x180 --mist
assert_eq "a short sample falls back to the theme text" "$FG" "$OUTPUT"
stub magick 'exit 1'
tc top 28 "$FG" "$BG" --background "$W/light.ppm" --screen 320x180 --mist
assert_eq "a failing ImageMagick falls back, never mist" "$FG" "$OUTPUT"
rm -f "$SANDBOX/stubs/magick"
tc top 28 "$FG" "$BG" --background "$W/missing.png" --screen 320x180 --mist
assert_eq "a missing wallpaper falls back" "$FG" "$OUTPUT"
script="$(cat "$REPO/bin/haseen-bar-text-color")"
assert_contains "the script keeps the Omarchy notice" "$script" "Adapted from Omarchy bin/omarchy-bar-text-color"
assert_not_contains "and needs no gawk" "$script" "asort("
assert_contains "and a sample cannot run past 5 s" "$script" "timeout --kill-after=1s 5s magick"

# --- the mist surface ------------------------------------------------------------
mist_qml="$(cat "$SHELL_DIR/BarMist.qml")"
assert_contains "the mist keeps the Omarchy notice" "$mist_qml" "Adapted from Omarchy"
assert_contains "NOTICE lists the mist" "$(cat "$REPO/NOTICE.md")" '`share/haseen/shell/BarMist.qml`'
assert_contains "it sits under every window" "$mist_qml" "WlrLayershell.layer: WlrLayer.Bottom"
assert_contains "it takes no input" "$mist_qml" "mask: Region {}"
assert_contains "it reserves no space" "$mist_qml" "exclusionMode: ExclusionMode.Ignore"
assert_contains "it is tinted from the bar's theme token" "$mist_qml" "Theme.bar.background"
assert_eq "it draws no blur, shader or effect" "" \
    "$(grep -nE 'blur|MultiEffect|ShaderEffect|layer\.effect|FastBlur' "$SHELL_DIR/BarMist.qml" | grep -v '^[0-9]*: *//' || true)"
assert_contains "it loads only with bar.transparent and bar.mist on" "$shell_qml" \
    "active: Config.barTransparent && Config.barMist && !shell.barHidden"
# Omarchy's #20230 cut a full-screen bar surface; haseen's bar, frame strips
# and corners are already strip-sized, and the full-screen drag overlay
# exists only while a drag lasts.
bar_qml="$(cat "$SHELL_DIR/Bar.qml")"
assert_contains "the bar's surface is its strip" "$bar_qml" $'implicitWidth: thickness\n    implicitHeight: thickness'
assert_contains "the full-screen drag overlay loads only during a drag" "$bar_qml" "active: strip.dragging && !bar.hidden"

# --- under the real shell ------------------------------------------------------
if [[ ! -x $QS_BIN || -z $REAL_MAGICK ]]; then
    echo "  skip: quickshell or ImageMagick not installed; the shell is not loaded" >&2
    return 0 2>/dev/null || exit 0
fi

# mist_harness NAME — a shell with FrameTextColor and the mist's loader, its
# magick counted through a PATH wrapper, the screen from a hyprctl stub.
# Qt's offscreen platform has no layer shell ("No PanelWindow backend
# loaded"), so the loader holds a stand-in with BarMist's `shown`; the real
# window's contract is checked above.
mist_harness() {
    sandbox "$1"
    H="$SANDBOX/shell"
    STATE="$XDG_STATE_HOME/haseen"
    W="$SANDBOX/wall"
    mkdir -p "$H" "$W" "$STATE/current/theme" "$XDG_CONFIG_HOME/haseen"
    local m
    for m in Haseen Compat Ui Commons plugins; do ln -s "$SHELL_DIR/$m" "$H/$m"; done
    ln -s "$SHELL_DIR/FrameTextColor.qml" "$H/FrameTextColor.qml"
    printf 'import QtQuick\nItem {\n    property bool shown: false\n}\n' >"$H/BarMist.qml"
    printf '{"foreground": "%s", "background": "%s"}\n' "$FG" "$BG" >"$STATE/current/theme/shell.json"
    ppm "$W/grey.ppm" 16 9 "97 97 97"
    ppm "$W/light.ppm" 16 9 "244 241 232"
    stub hyprctl 'echo "[{\"width\":640,\"height\":360,\"scale\":2,\"transform\":0}]"'
    stub magick "echo run >>'$SANDBOX/magick.log'; exec '$REAL_MAGICK' \"\$@\""
    : >"$SANDBOX/magick.log"
}

# mist_run <<STEPS — run the harness, STEPS being the body of its 100 ms
# tick; RESULT lands in R.
mist_run() {
    local steps
    steps="$(cat)"
    cat >"$H/shell.qml" <<QML
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen
ShellRoot {
    id: probe
    property int step: 0
    property int ticks: 0
    property var out: ({})
    function hex(c) { return tc.hex(c); }
    function snap() {
        return { active: tc.active, mist: tc.mist, fg: hex(Theme.barForeground), theme: hex(Theme.foreground),
                 loaded: mistLoader.item !== null, shown: mistLoader.item ? mistLoader.item.shown : false,
                 transparent: Config.barTransparent, barMist: Config.barMist };
    }
    function sh(cmd) { writer.command = ["sh", "-c", cmd]; writer.running = true; }
    function finish() { console.log("RESULT " + JSON.stringify(out)); Qt.quit(); }
    FrameTextColor { id: tc; screen: null }
    LazyLoader {
        id: mistLoader
        active: Config.barTransparent && Config.barMist
        BarMist { shown: tc.mist }
    }
    Process { id: writer }
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            probe.ticks++;
            ${steps}
        }
    }
    Timer {
        interval: 45000
        running: true
        onTriggered: { probe.out.timeout = probe.step; probe.finish(); }
    }
}
QML
    capture env XDG_RUNTIME_DIR="$SANDBOX/run" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software \
        QT_NO_XDG_DESKTOP_PORTAL=1 timeout -k 5 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$H"
    R="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | tail -n 1)"
    [[ -n $R ]] || R="$(jq -cn --arg o "$OUTPUT" '{error: ("no result: " + $o)}')"
}
r() { jq -r "$1" <<<"$R"; }
runs() { grep -c run "$SANDBOX/magick.log" || true; }

# 1. The default: nothing is sampled, the text is the theme's, no mist.
mist_harness mist-shell-default
ln -s "$W/grey.ppm" "$STATE/current/background"
mist_run <<'STEPS'
if (probe.ticks === 30) {
    probe.out.idle = probe.snap();
    probe.finish();
}
STEPS
assert_eq "the harness ran" "" "$(r '.error // .timeout // empty')"
assert_eq "by default the bar stays solid" "false false" "$(r '"\(.idle.transparent) \(.idle.active)"')"
assert_eq "with the theme's own text" "$(r .idle.theme)" "$(r .idle.fg)"
assert_eq "and no mist window" "false false" "$(r '"\(.idle.barMist) \(.idle.loaded)"')"
assert_eq "and the wallpaper is never sampled" 0 "$(runs)"

# 2. Transparent with the mist: a low-contrast wallpaper gets the mist, a
# light one a colour; writes beside current/ sample nothing; turning the mist
# off asks for a colour again, and a solid bar goes back to the theme text.
mist_harness mist-shell-on
ln -s "$W/grey.ppm" "$STATE/current/background"
printf '{"bar": {"transparent": true, "mist": true}}\n' >"$(CFG)"
cfg="$(CFG)"
mist_run <<STEPS
if (probe.step === 0 && tc.active && probe.ticks >= 25) {
    probe.out.grey = probe.snap();
    probe.sh("echo mark >>'$SANDBOX/magick.log'; echo x >'$STATE/.tmp' && mv -f '$STATE/.tmp' '$STATE/monitor-settings.json'; echo y >>'$STATE/theme-fetch.log'; mkdir -p '$STATE/flags'; : >'$STATE/flags/dnd'");
    probe.step = 1;
    probe.ticks = 0;
} else if (probe.step === 1 && probe.ticks === 25) {
    probe.sh("echo mark >>'$SANDBOX/magick.log'; ln -sfn '$W/light.ppm' '$STATE/current/background'");
    probe.step = 2;
} else if (probe.step === 2 && tc.active && !tc.mist && probe.hex(Theme.barForeground) === "$BG") {
    probe.out.light = probe.snap();
    probe.sh("echo mark >>'$SANDBOX/magick.log'; ln -sfn '$W/grey.ppm' '$STATE/current/background'; printf '{\"bar\": {\"transparent\": true, \"mist\": false}}\\\\n' >'$cfg.tmp' && mv -f '$cfg.tmp' '$cfg'");
    probe.step = 3;
    probe.ticks = 0;
} else if (probe.step === 3 && !Config.barMist && probe.ticks > 15 && probe.hex(Theme.barForeground) === "$FG") {
    probe.out.noMist = probe.snap();
    probe.sh("printf '{\"bar\": {\"transparent\": false, \"mist\": true}}\\\\n' >'$cfg.tmp' && mv -f '$cfg.tmp' '$cfg'");
    probe.step = 4;
} else if (probe.step === 4 && !tc.active) {
    probe.out.solid = probe.snap();
    probe.finish();
}
STEPS
assert_eq "the harness ran" "" "$(r '.error // .timeout // empty')"
assert_eq "a low-contrast wallpaper under a transparent bar gets the mist" "true true true true" \
    "$(r '"\(.grey.active) \(.grey.mist) \(.grey.loaded) \(.grey.shown)"')"
assert_eq "over it the text is the theme's" "$FG" "$(r .grey.fg)"
assert_eq "a light wallpaper takes the dark colour and no mist" "$BG false true false" \
    "$(r '"\(.light.fg) \(.light.mist) \(.light.loaded) \(.light.shown)"')"
assert_eq "with bar.mist off, a low-contrast strip gets a colour and no mist window" "false false" \
    "$(r '"\(.noMist.mist) \(.noMist.loaded)"')"
assert_eq "a solid bar has its theme text and no mist" "false $FG false" \
    "$(r '"\(.solid.active) \(.solid.fg) \(.solid.loaded)"')"
# Marks split the log: start | writes beside current/ | the light link | rest.
phase() { awk -v n="$1" 'BEGIN { RS = "mark" } NR == n' "$SANDBOX/magick.log" | xargs; }
assert_eq "the log has every phase" 3 "$(grep -c mark "$SANDBOX/magick.log")"
assert_contains "the start sampled" "$(phase 1)" "run"
assert_eq "writes in the state directory sample nothing" "" "$(phase 2)"
assert_eq "moving the wallpaper link samples once" "run" "$(phase 3)"
assert_not_contains "the mist logs no QML warning" "$OUTPUT" "BarMist.qml:"
assert_not_contains "nor the text colour" "$OUTPUT" "FrameTextColor.qml:"
