# shellcheck shell=bash
# haseen:covers bin/haseen-theme-bg share/haseen/layers/theme/theme-lib.sh
# haseen:covers share/haseen/migrations/1796598523-lock-blur.sh
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# The lock screen's blurred background (plan 221): `haseen theme bg blur`
# renders current/background once into $HASEEN_USER_STATE/lock/background.jpg
# with a record of its source, a dry run writes nothing, an up-to-date copy is
# left alone, a change renders again and no background removes it. set and
# next start the render in the background only in a graphical session, and
# HASEEN_LOCK_BLUR=0 turns that off. The migration renders an existing
# background once.

sandbox lock-background
if ! command -v magick >/dev/null; then
    echo "  skip: ImageMagick missing; the lock's blur is not rendered" >&2
    [[ ${HASEEN_REQUIRE_ENGINE:-0} != 1 ]] || assert_eq "lock-background: required magick prerequisite" available unavailable
    return 0 2>/dev/null || exit 0
fi

STATE="$XDG_STATE_HOME/haseen"
CUR="$STATE/current"
LOCK="$STATE/lock"
BG="$HOME/.config/haseen/backgrounds/haseen"
mkdir -p "$CUR" "$BG"
printf 'haseen\n' >"$CUR/theme.name"
# A hard-edged checkerboard: a blur turns it into an even gray.
magick -size 640x360 pattern:checkerboard -scale 400% -crop 640x360+0+0 +repage "$BG/1-check.png"
magick -size 640x360 xc:"rgb(200,40,40)" "$BG/2-red.png"
ln -sfn "$BG/1-check.png" "$CUR/background"
key() { printf '%s\t%s' "$1" "$(stat -c %Y -- "$1")"; }
tree_of() { find "$STATE" -printf '%P %s\n' 2>/dev/null | LC_ALL=C sort; }

# --- haseen theme bg blur ------------------------------------------------------
before="$(tree_of)"
capture haseen theme bg blur --dry-run --screen 320x180
assert_status "blur dry run" 0 "$STATUS"
assert_dry_pure "blur" "$OUTPUT"
assert_contains "the dry run names the source, the size and the file" "$OUTPUT" \
    "DRYRUN: blur $BG/1-check.png at 320x180 (sigma 12.0 on an eighth) -> $LOCK/background.jpg"
assert_contains "and the record it would write" "$OUTPUT" "DRYRUN: write $LOCK/background.source:"
assert_eq "the dry run writes nothing" "$before" "$(tree_of)"

capture haseen theme bg blur --screen 320x180
assert_status "blur" 0 "$STATUS"
assert_eq "the picture is written at the screen's size" "320x180" "$(magick identify -format '%wx%h' "$LOCK/background.jpg" 2>/dev/null)"
assert_eq "as a JPEG" "JPEG" "$(magick identify -format '%m' "$LOCK/background.jpg" 2>/dev/null)"
assert_eq "the record names its source" "$(key "$BG/1-check.png")" "$(cat "$LOCK/background.source")"
# The checkerboard's channels spread over the whole range (a deviation near
# half of it); blurred, they are near one gray.
spread="$(magick "$LOCK/background.jpg" -colorspace gray -format '%[fx:standard_deviation]' info: 2>/dev/null)"
assert_eq "the picture is blurred" yes "$(awk -v s="$spread" 'BEGIN { print (s < 0.05 ? "yes" : "no (" s ")") }')"
assert_eq "no temporary file is left" "" "$(find "$LOCK" -name 'background.jpg.*' 2>/dev/null)"

stamp="$(stat -c %Y.%N "$LOCK/background.jpg")"
sleep 1
capture haseen theme bg blur --screen 320x180
assert_status "blur when up to date" 0 "$STATUS"
assert_eq "an up-to-date picture is left alone" "$stamp" "$(stat -c %Y.%N "$LOCK/background.jpg")"

ln -sfn "$BG/2-red.png" "$CUR/background"
capture haseen theme bg blur --screen 160x90
assert_eq "a new background renders again" "$(key "$BG/2-red.png")" "$(cat "$LOCK/background.source")"
assert_eq "at the size asked for" "160x90" "$(magick identify -format '%wx%h' "$LOCK/background.jpg" 2>/dev/null)"
# Contrast -0.08: red 200 comes out near 200 * 0.92 + 0.04 * 255 = 194.
red="$(magick "$LOCK/background.jpg" -format '%[fx:int(255*mean.r + 0.5)]' info: 2>/dev/null)"
assert_eq "with Omarchy's contrast -0.08" yes "$(awk -v r="$red" 'BEGIN { print (r >= 190 && r <= 198 ? "yes" : "no (" r ")") }')"

# magick reads "%d" as a frame number and "[...]" as a selection: a picture
# named with them is read by its literal name.
odd="$BG/3-shot %d [1].png"
magick -size 640x360 xc:"rgb(40,40,200)" "$BG/3-blue.png"
mv "$BG/3-blue.png" "$odd"
ln -sfn "$odd" "$CUR/background"
capture haseen theme bg blur --screen 160x90
assert_status "a name with %d and brackets" 0 "$STATUS"
assert_eq "renders" "$(key "$odd")" "$(cat "$LOCK/background.source" 2>/dev/null)"
blue="$(magick "$LOCK/background.jpg" -format '%[fx:int(255*mean.b + 0.5)]' info: 2>/dev/null)"
assert_eq "from that picture" yes "$(awk -v b="$blue" 'BEGIN { print (b >= 186 && b <= 198 ? "yes" : "no (" b ")") }')"
assert_eq "and leaves no link behind" "" "$(find "$LOCK" -name '.source.*' 2>/dev/null)"

capture haseen theme bg blur --screen 0x90
assert_status "a bad --screen is refused" 1 "$STATUS"
assert_contains "the refusal says what it takes" "$OUTPUT" "WIDTHxHEIGHT"
capture haseen theme bg blur --sharp
assert_status "an unknown blur option is a usage error" 2 "$STATUS"

rm "$CUR/background"
capture haseen theme bg blur --dry-run
assert_contains "no background: the dry run plans the removal" "$OUTPUT" "DRYRUN: rm -f -- $LOCK/background.jpg $LOCK/background.source"
assert_eq "and removes nothing" yes "$([[ -e $LOCK/background.jpg ]] && echo yes || echo no)"
capture haseen theme bg blur
assert_status "blur without a background" 0 "$STATUS"
assert_eq "no background removes the picture, so the lock is flat" "" "$(find "$LOCK" -name 'background.*' 2>/dev/null)"

# --- set and next start it in the background ------------------------------------
ln -sfn "$BG/1-check.png" "$CUR/background"
capture haseen theme bg next --dry-run
assert_not_contains "outside a graphical session, next starts no blur" "$OUTPUT" "haseen-theme-bg blur"
capture env WAYLAND_DISPLAY=wayland-test haseen theme bg next --dry-run
assert_dry_pure "bg next in a session" "$OUTPUT"
assert_contains "in a session, next plans the blur" "$OUTPUT" "DRYRUN: haseen-theme-bg blur (detached, nice 19): the lock screen's picture"
capture env WAYLAND_DISPLAY=wayland-test HASEEN_LOCK_BLUR=0 haseen theme bg next --dry-run
assert_not_contains "HASEEN_LOCK_BLUR=0 turns it off" "$OUTPUT" "haseen-theme-bg blur"

haseen theme bg next >/dev/null 2>&1
assert_eq "next outside a session renders nothing" "" "$(find "$LOCK" -name 'background.*' 2>/dev/null)"

capture env WAYLAND_DISPLAY=wayland-test haseen theme bg next
assert_status "next in a session" 0 "$STATUS"
for _ in $(seq 1 100); do
    [[ -r $LOCK/background.source && "$(cat "$LOCK/background.source")" == "$(key "$(readlink -f "$CUR/background")")" ]] && break
    sleep 0.1
done
assert_eq "next renders the new background in the background" "$(key "$(readlink -f "$CUR/background")")" "$(cat "$LOCK/background.source" 2>/dev/null)"
assert_eq "at Hyprland's fallback size when it does not answer" "1920x1080" "$(magick identify -format '%wx%h' "$LOCK/background.jpg" 2>/dev/null)"

# --- the migration ----------------------------------------------------------------
rm -f "$LOCK/background.jpg" "$LOCK/background.source"
capture env HASEEN_MIGRATION=1796598523-lock-blur bash -Eeuo pipefail -c \
    'source "$HASEEN_PATH/lib/common.sh"; source "$HASEEN_PATH/migrations/1796598523-lock-blur.sh"'
assert_status "the migration runs" 0 "$STATUS"
assert_eq "and renders the current background" "$(key "$(readlink -f "$CUR/background")")" "$(cat "$LOCK/background.source" 2>/dev/null)"
rm "$CUR/background"
capture env HASEEN_MIGRATION=1796598523-lock-blur bash -Eeuo pipefail -c \
    'source "$HASEEN_PATH/lib/common.sh"; source "$HASEEN_PATH/migrations/1796598523-lock-blur.sh"'
assert_status "with no background it does nothing" 0 "$STATUS"
