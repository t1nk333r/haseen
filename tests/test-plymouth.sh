# shellcheck shell=bash
# haseen:covers bin/haseen-plymouth-set bin/haseen-plymouth-status share/haseen/branding/**
# haseen:covers share/haseen/default/plymouth/** share/haseen/default/shell.json
# haseen:covers share/haseen/lib/boot.sh share/haseen/lib/branding.sh share/haseen/lib/plymouth.sh
# haseen:covers share/haseen/lib/preflight.sh share/haseen/themes/kanagawa/colors.toml
# haseen:covers tests/fixtures/plymouth-harness.js
# haseen:covers tests/fixtures/mkinitcpio-omarchy-*/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# The boot splash: the colors come from the current theme, the hook and the
# kernel command line are what decide whether it is ever seen, and status says
# which of those is missing.
# node runs the script against a fake Plymouth API; looked up before sandbox()
# narrows PATH.
NODE="$(command -v node || true)"
sandbox plymouth

sysroot="$SANDBOX/sysroot"
mkdir -p "$sysroot/etc/mkinitcpio.conf.d" "$sysroot/etc/plymouth" "$sysroot/proc" \
    "$SANDBOX/state/haseen/current/theme" "$sysroot/boot/EFI"
export HASEEN_SYSROOT="$sysroot" XDG_STATE_HOME="$SANDBOX/state"

cat >"$SANDBOX/state/haseen/current/theme/colors.toml" <<'EOF'
mode = "dark"
accent = "#dcd7ba"
background = "#1f1f28"
foreground = "#dcd7ba"
EOF
printf 'HOOKS=(base udev autodetect modconf block encrypt filesystems fsck)\n' \
    >"$sysroot/etc/mkinitcpio.conf"
printf 'BOOT_IMAGE=/vmlinuz-linux root=/dev/mapper/root rw\n' >"$sysroot/proc/cmdline"
# plymouth_installed looks in the sysroot, so this is what "installed" means.
mkdir -p "$sysroot/usr/bin"
printf '#!/bin/sh\nexit 0\n' >"$sysroot/usr/bin/plymouth-set-default-theme"
chmod +x "$sysroot/usr/bin/plymouth-set-default-theme"
stub plymouth-set-default-theme 'exit 0'
stub mkinitcpio 'exit 0'
stub bootctl 'echo "System: ..."; exit 0'

# --- status before anything is set up -----------------------------------------
capture haseen plymouth status
assert_contains "no theme is set yet" "$OUTPUT" "theme:"
assert_contains "the hook is missing" "$OUTPUT" "missing from HOOKS"
assert_contains "and so is splash" "$OUTPUT" "no 'splash'"
assert_contains "so it is not ready" "$OUTPUT" "ready:     no"

# --- what `plymouth set` plans ------------------------------------------------
capture haseen plymouth set --dry-run
assert_dry_pure "plymouth set dry run" "$OUTPUT"
assert_contains "it reads the theme's colors" "$OUTPUT" "background #1f1f28"
assert_contains "it installs the theme descriptor" "$OUTPUT" "/usr/share/plymouth/themes/haseen/haseen.plymouth"
assert_contains "and the script" "$OUTPUT" "/usr/share/plymouth/themes/haseen/haseen.script"
assert_contains "it adds the initramfs hook" "$OUTPUT" "haseen-plymouth.conf"
assert_contains "sets the default theme" "$OUTPUT" "plymouth-set-default-theme haseen"
assert_contains "puts splash on the command line" "$OUTPUT" "quiet splash"
assert_contains "and rebuilds the initramfs" "$OUTPUT" "mkinitcpio -P"
assert_contains "it renders the selected mark in the accent (plan 059)" "$OUTPUT" "render $HASEEN_PATH/branding/kufic/mark.svg in #dcd7ba -> logo.png (mark: kufic)"
assert_contains "and installs it beside the script" "$OUTPUT" "/usr/share/plymouth/themes/haseen/logo.png"
assert_contains "it renders the block the script stretches, in the accent (plan 174)" "$OUTPUT" "render an 8 px square in #dcd7ba -> block.png"
assert_contains "and installs it too" "$OUTPUT" "/usr/share/plymouth/themes/haseen/block.png"
mkdir -p "$XDG_CONFIG_HOME/haseen"
echo '{"branding": {"mark": "gate"}}' >"$XDG_CONFIG_HOME/haseen/shell.json"
capture haseen plymouth set --dry-run
assert_contains "a mark change reaches the splash" "$OUTPUT" "branding/gate/mark.svg"
rm -f "$XDG_CONFIG_HOME/haseen/shell.json"

capture haseen plymouth set --theme kanagawa --dry-run
assert_contains "a named theme is used instead" "$OUTPUT" "background #1f1f28"
capture haseen plymouth set --theme nosuchtheme --dry-run
assert_status "an unknown theme is refused" 1 "$STATUS"

capture haseen plymouth set --dry-run --no-rebuild
assert_not_contains "--no-rebuild skips mkinitcpio" "$OUTPUT" "mkinitcpio -P"
assert_contains "and says what is left to do" "$OUTPUT" "regenerate it yourself"

# --- the script that actually gets installed ----------------------------------
script="$(HASEEN_SYSROOT="$sysroot" bash -c '
    source "'"$REPO"'/share/haseen/lib/plymouth.sh"
    read -r bg fg accent <<<"$(plymouth_theme_colors "'"$SANDBOX"'/state/haseen/current/theme/colors.toml")"
    plymouth_script "$bg" "$fg" "$accent"')"
assert_not_contains "no placeholder survives" "$script" "@@"
# #1f1f28 -> 31/255 = 0.122, 40/255 = 0.157
assert_contains "the background is the theme's, as plymouth floats" "$script" "bg_r = 0.122"
assert_contains "and its blue channel too" "$script" "bg_b = 0.157"
assert_contains "the password prompt is drawn by the theme" "$script" "SetDisplayPasswordFunction"
assert_not_contains "boot messages are not drawn: the splash shows no text" "$script" "SetMessageFunction"
# plymouthd in the initramfs runs in the C locale, where its freetype label
# plugin cannot decode a multibyte character and draws a missing-glyph box
# (plan 174, the owner's photo of IO's prompt, 2026-11-17).
assert_eq "the script is ASCII only" "0" "$(grep -cP '[^\x00-\x7f]' <<<"$script" || true)"

# --- the LUKS prompt under a fake Plymouth (plan 036, 2026-10-08) -------------
# tests/fixtures/plymouth-harness.js runs the rendered script with a recording
# Window/Image/Sprite/Plymouth and drives it as plymouthd does: 50 refreshes a
# second, the password prompt with 0, 3 and 120 asterisks, normal, quit.
if [[ -z $NODE ]]; then
    echo "  SKIP prompt checks: node not found" >&2
else
    printf '%s\n' "$script" >"$SANDBOX/haseen.script"
    capture "$NODE" "$REPO/tests/fixtures/plymouth-harness.js" "$SANDBOX/haseen.script"
    assert_status "the script runs under the fake Plymouth" 0 "$STATUS"
    report="$OUTPUT"
    q() { jq -c "$1" <<<"$report"; }
    # Sprites by what they show: the caret is block.png stretched to a cell
    # and drawn on top (z 11), the brackets are blocks stretched to arms
    # (z 10), the scanner is blocks under them, the asterisks are text of '*'.
    CARET='map(select(.z == 11))[0]'
    ARMS='map(select(.z == 10 and .src == "block.png"))'
    STARS='map(select(.kind == "text" and (.text // "" | test("^\\*+$"))))[0]'
    SCAN='map(select(.src == "block.png" and .z < 10))'
    assert_eq "it registers the four callbacks it uses" \
        '["SetDisplayNormalFunction","SetDisplayPasswordFunction","SetQuitFunction","SetRefreshFunction"]' "$(q .registered)"

    # Before the first key: a lit caret inside four corner brackets, no text.
    assert_eq "before a key: the caret shows" "1" "$(q ".empty | $CARET | .opacity")"
    assert_eq "the caret is block.png, one asterisk's cell" '["block.png",11,22]' "$(q ".empty | $CARET | [.src, .w, .h]")"
    assert_eq "before a key: eight bracket arms show" "8" "$(q "[.empty | $ARMS | .[] | select(.opacity > 0)] | length")"
    assert_eq "the brackets are thin (2 px) arms of 12 px" '[[2,12],[12,2]]' "$(q "[.empty | $ARMS | .[] | [.w, .h]] | unique")"
    assert_eq "the brackets are dimmer than the caret" "0.6" "$(q "[.empty | $ARMS | .[] | .opacity] | unique | .[0]")"
    assert_eq "before a key: no asterisk shows" "true" "$(q "[.empty[] | select(.kind == \"text\" and .opacity > 0)] | length == 0")"
    assert_eq "the scanner hides while the prompt is up" "0" "$(q "[.empty | $SCAN | .[] | .opacity] | max")"
    assert_eq "the scanner is drawn from the same block" "6" "$(q "[.empty | $SCAN | .[]] | length")"
    # The field takes the scanner's place: the track's width (a quarter of the
    # 1920 px screen), centered, and the caret sits inside it.
    box() { q "(.$1 | $ARMS) as \$a | [([\$a[] | .x] | min), ([\$a[] | .y] | min), ([\$a[] | .x + .w] | max), ([\$a[] | .y + .h] | max)]"; }
    assert_eq "the field is the track's width, centered on the screen's center" '[720,517,1200,563]' "$(box empty)"
    inside() { q "(.$1 | $ARMS) as \$a | (.$1 | $CARET) as \$c | \$c.x > ([\$a[] | .x] | min) and \$c.x + \$c.w < ([\$a[] | .x + .w] | max) and \$c.y > ([\$a[] | .y] | min) and \$c.y + \$c.h < ([\$a[] | .y + .h] | max)"; }
    assert_eq "the caret sits inside the brackets" "true" "$(inside empty)"

    # About 1 Hz at 50 frames a second: lit 25 frames, then the scanner's
    # ghost falloff for 25, twice in 100 frames.
    assert_eq "the caret is lit 25 of every 50 frames" "25 25" \
        "$(q '[.blink[0:50], .blink[50:100]] | map(map(select(. == 1)) | length) | map(tostring) | join(" ")' | tr -d '"')"
    assert_eq "it goes dark twice in 100 frames (1 Hz)" "2" \
        "$(q '[range(0; 99) as $i | select(.blink[$i] == 1 and .blink[$i + 1] < 1)] | length')"
    assert_eq "the dark half fades out like a scanner ghost" "true" \
        "$(q '.blink[24:49] as $f | ($f | . == (sort | reverse)) and $f[0] < 1 and $f[-1] < 0.15 and $f[-1] > 0')"

    # Typing: the asterisks run from the left padding, the caret follows them.
    assert_eq "three keys: three asterisks" '"***"' "$(q ".typed | $STARS | .text")"
    assert_eq "the asterisks show" "1" "$(q ".typed | $STARS | .opacity")"
    assert_eq "the caret follows the last asterisk" "true" \
        "$(q "(.typed | $STARS) as \$s | (.typed | $CARET) as \$c | \$c.x == \$s.x + \$s.w + 2 and \$c.y == \$s.y")"
    assert_eq "a key press restarts the blink lit" "1" "$(q ".typedNextFrame | $CARET | .opacity")"
    assert_eq "the field keeps its size for a short password" "$(box empty)" "$(box typed)"
    # The asterisks and the caret are one line centered on the screen's center
    # (owner, 2026-11-17, "center the password prompt"), to the pixel: the
    # gaps either side differ by at most the one odd pixel.
    centered() { q "(.$1 | $CARET) as \$c | ((.$1 | $STARS | select(.opacity > 0) | .x) // \$c.x) as \$l | [(\$l + \$c.x + \$c.w - 1920), (2 * \$c.y + \$c.h - 1080)] | map(if . < 0 then -. else . end) | max <= 1"; }
    assert_eq "before a key: the caret is on the screen's center" "true" "$(centered empty)"
    assert_eq "three keys: the asterisks and caret are centered" "true" "$(centered typed)"
    assert_eq "120 keys: still centered" "true" "$(centered long)"
    assert_eq "the scanner's track is centered on it too" '[960,540]' \
        "$(q '[.normal[] | select(.src == "block.png" and .z == 1)][0] | [.x + .w / 2, .y + .h / 2]')"
    assert_eq "120 keys: the field widens to hold them" "true" "$(q "(.long | $ARMS) as \$a | ([\$a[] | .x + .w] | max) - ([\$a[] | .x] | min) > 120 * 11")"
    assert_eq "and the caret stays inside" "true" "$(inside long)"
    assert_eq "the caret's cell and the asterisks share one monospace font" '["Monospace 14"]' \
        "$(q '[.textCalls[] | select(.text | test("^\\*+$")) | .font] | unique')"
    assert_eq "every string it draws is ASCII" "true" "$(q '[.textCalls[] | .text | test("^[ -~]*$")] | all')"

    # Back to normal and quit: the prompt goes, the scanner comes back.
    assert_eq "normal: the caret hides" "0" "$(q ".normal | $CARET | .opacity")"
    assert_eq "normal: the brackets hide" "0" "$(q "[.normal | $ARMS | .[] | .opacity] | max")"
    assert_eq "normal: the asterisks hide" "0" "$(q ".normal | $STARS | .opacity")"
    assert_eq "normal: the scanner returns" "1" "$(q "[.normal | $SCAN | .[] | .opacity] | max")"
    assert_eq "quit: nothing of the prompt or the scanner stays" "0" \
        "$(q "[(.quit | $ARMS | .[]), (.quit | $SCAN | .[]), (.quit | $CARET), (.quit | $STARS)] | map(.opacity) | max")"

    # Without block.png (no magick when the theme was installed): underscores
    # stand in, still ASCII, and the prompt still works.
    capture env HARNESS_NO_BLOCK=1 "$NODE" "$REPO/tests/fixtures/plymouth-harness.js" "$SANDBOX/haseen.script"
    assert_status "without block.png the script still runs" 0 "$STATUS"
    report="$OUTPUT"
    assert_eq "without block.png: the caret is a stretched underscore" '"_"' "$(q ".empty | $CARET | .src")"
    assert_eq "without block.png: it shows before a key" "1" "$(q ".empty | $CARET | .opacity")"
    assert_eq "without block.png: every string is still ASCII" "true" "$(q '[.textCalls[] | .text | test("^[ -~]*$")] | all')"
fi

# --- the hook is evaluated the way mkinitcpio does it -------------------------
printf 'HOOKS=(base systemd plymouth autodetect)\n' >"$sysroot/etc/mkinitcpio.conf.d/zz.conf"
capture haseen plymouth status
assert_contains "a drop-in that adds the hook counts" "$OUTPUT" "plymouth is in HOOKS"
capture haseen plymouth set --dry-run
assert_not_contains "and the hook is not added twice" "$OUTPUT" "haseen-plymouth.conf"
rm -f "$sysroot/etc/mkinitcpio.conf.d/zz.conf"

# --- a machine that already boots with splash ---------------------------------
printf 'BOOT_IMAGE=/vmlinuz-linux root=/dev/mapper/root rw quiet splash\n' >"$sysroot/proc/cmdline"
printf 'Theme=haseen\n' >"$sysroot/etc/plymouth/plymouthd.conf"
mkdir -p "$sysroot/usr/share/plymouth/themes/haseen"
touch "$sysroot/usr/share/plymouth/themes/haseen/haseen.script"
printf 'HOOKS=(base udev plymouth autodetect)\n' >"$sysroot/etc/mkinitcpio.conf"
capture haseen plymouth status
assert_contains "the theme is reported" "$OUTPUT" "theme:     haseen"
assert_contains "the splash will show" "$OUTPUT" "ready:     yes"
capture haseen plymouth set --dry-run
assert_not_contains "and the command line is left alone" "$OUTPUT" "quiet splash"

# --- without plymouth installed -----------------------------------------------
rm -f "$sysroot/usr/bin/plymouth-set-default-theme"
capture haseen plymouth status
assert_contains "status says plymouth is absent" "$OUTPUT" "not installed"
capture haseen plymouth set --dry-run
assert_status "and set refuses" 1 "$STATUS"

# --- HOOKS as mkinitcpio evaluates them (plan 101) -------------------------------
# hooks_in ROOT — boot_hooks against ROOT, one line.
hooks_in() {
    HASEEN_SYSROOT="$1" bash -c 'source "$HASEEN_PATH/lib/boot.sh"; boot_hooks' | paste -sd' '
}
omarchy_hooks='base udev plymouth keyboard autodetect microcode modconf kms keymap consolefont block encrypt filesystems fsck btrfs-overlayfs'
# Omarchy's 4.5 baseline asks this detector; on an x86 machine it says x86.
stub omarchy-hw-platform 'echo x86'

# Omarchy 4.0.6: omarchy_hooks.conf replaces the stock systemd list.
v406="$SANDBOX/omarchy-4.0.6"
cp -a "$FIXTURES/mkinitcpio-omarchy-4.0.6" "$v406"
assert_eq "4.0.6 layout: Omarchy's column-0 HOOKS= wins" "$omarchy_hooks" "$(hooks_in "$v406")"

# Omarchy 4.5: the same list, set inside an indented case chosen by the
# detector (00-omarchy-hooks.conf), which a line reader never saw.
v45="$SANDBOX/omarchy-4.5"
cp -a "$FIXTURES/mkinitcpio-omarchy-4.5" "$v45"
assert_eq "4.5 layout: the baseline from the case is read" "$omarchy_hooks" "$(hooks_in "$v45")"
mkdir -p "$v45/usr/bin" "$v45/proc" "$v45/etc/plymouth"
printf '#!/bin/sh\nexit 0\n' >"$v45/usr/bin/plymouth-set-default-theme"
chmod +x "$v45/usr/bin/plymouth-set-default-theme"
printf 'BOOT_IMAGE=/vmlinuz-linux root=/dev/mapper/root rw quiet splash\n' >"$v45/proc/cmdline"
capture env HASEEN_SYSROOT="$v45" haseen plymouth status
assert_contains "4.5 layout: status sees the hook" "$OUTPUT" "plymouth is in HOOKS"
capture env HASEEN_SYSROOT="$v45" haseen plymouth set --dry-run
assert_status "4.5 layout: set plans" 0 "$STATUS"
assert_not_contains "4.5 layout: no duplicate plymouth drop-in" "$OUTPUT" "haseen-plymouth.conf"

# The detector picks the systemd baseline on Apple Silicon, and a detector
# that cannot place the machine stops mkinitcpio, so it stops haseen too.
stub omarchy-hw-platform 'echo aarch64-apple'
assert_eq "4.5 layout: an Apple machine gets the systemd baseline" \
    "base systemd plymouth autodetect microcode modconf kms keyboard sd-vconsole block filesystems fsck" "$(hooks_in "$v45")"
stub omarchy-hw-platform 'exit 1'
capture env HASEEN_SYSROOT="$v45" bash -c 'source "$HASEEN_PATH/lib/boot.sh"; boot_hooks'
assert_status "a configuration that does not source is a failure" 1 "$STATUS"
assert_contains "and says why" "$OUTPUT" "does not evaluate; mkinitcpio would not build with it either"
capture env HASEEN_SYSROOT="$v45" haseen plymouth set --dry-run
assert_status "plymouth set refuses to guess" 1 "$STATUS"
assert_not_contains "and plans no hook drop-in" "$OUTPUT" "haseen-plymouth.conf"
stub omarchy-hw-platform 'echo x86'

# haseen's own drop-in edits the list with sed; evaluated, it puts plymouth
# after `base udev`.
plain="$SANDBOX/plain"
mkdir -p "$plain/etc/mkinitcpio.conf.d"
printf 'HOOKS=(base udev autodetect block encrypt filesystems fsck)\n' >"$plain/etc/mkinitcpio.conf"
printf '%s\n' "# Added by haseen plymouth set: the splash needs its hook in the initramfs." \
    'HOOKS=($(echo "${HOOKS[@]}" | sed -E "s/\b(base udev|systemd)\b/& plymouth/"))' \
    >"$plain/etc/mkinitcpio.conf.d/haseen-plymouth.conf"
assert_eq "haseen's sed drop-in is evaluated, not read as words" \
    "base udev plymouth autodetect block encrypt filesystems fsck" "$(hooks_in "$plain")"
# mkinitcpio orders drop-ins with sort -V: 9- before 10-.
rm "$plain/etc/mkinitcpio.conf.d/haseen-plymouth.conf"
printf 'HOOKS=(nine)\n' >"$plain/etc/mkinitcpio.conf.d/9-a.conf"
printf 'HOOKS=(ten)\n' >"$plain/etc/mkinitcpio.conf.d/10-b.conf"
assert_eq "drop-ins are version-sorted, as mkinitcpio sorts them" "ten" "$(hooks_in "$plain")"
rm "$plain/etc/mkinitcpio.conf.d/9-a.conf" "$plain/etc/mkinitcpio.conf.d/10-b.conf"
# The old string form is split into words; a link to a regular file counts;
# a directory named *.conf does not.
printf 'HOOKS="base udev autodetect"\n' >"$plain/etc/mkinitcpio.conf"
printf 'HOOKS="$HOOKS linked"\n' >"$SANDBOX/linked.conf"
ln -s "$SANDBOX/linked.conf" "$plain/etc/mkinitcpio.conf.d/50-linked.conf"
mkdir "$plain/etc/mkinitcpio.conf.d/60-dir.conf"
assert_eq "a HOOKS string, extended by a linked drop-in, is split into words" \
    "base udev autodetect linked" "$(hooks_in "$plain")"
# Nothing a drop-in sets reaches the caller.
assert_eq "HOOKS does not leak into the calling shell" "unset" \
    "$(HASEEN_SYSROOT="$plain" bash -c 'source "$HASEEN_PATH/lib/boot.sh"; boot_hooks >/dev/null; echo "${HOOKS-unset}"')"
# Without a readable mkinitcpio.conf mkinitcpio does not build, whatever its
# drop-ins say: boot_hooks fails, status says unknown, set refuses.
mv "$plain/etc/mkinitcpio.conf" "$plain/etc/mkinitcpio.conf.away"
capture env HASEEN_SYSROOT="$plain" bash -c 'source "$HASEEN_PATH/lib/boot.sh"; boot_hooks'
assert_status "no mkinitcpio.conf: boot_hooks fails" 1 "$STATUS"
assert_contains "and says why" "$OUTPUT" "/etc/mkinitcpio.conf is missing or unreadable; mkinitcpio would not build without it"
assert_not_contains "the drop-ins alone are not reported as the hooks" "$OUTPUT" "linked"
mkdir -p "$plain/usr/bin" "$plain/proc"
printf '#!/bin/sh
exit 0
' >"$plain/usr/bin/plymouth-set-default-theme"
chmod +x "$plain/usr/bin/plymouth-set-default-theme"
capture env HASEEN_SYSROOT="$plain" haseen plymouth status
assert_contains "plymouth status: the hook is unknown, not missing" "$OUTPUT" \
    "hook:      unknown (mkinitcpio's configuration does not evaluate)"
assert_contains "and not ready" "$OUTPUT" "ready:     no"
capture env HASEEN_SYSROOT="$plain" haseen plymouth set --dry-run
assert_status "plymouth set refuses without it" 1 "$STATUS"
assert_not_contains "and plans no drop-in" "$OUTPUT" "haseen-plymouth.conf"
mv "$plain/etc/mkinitcpio.conf.away" "$plain/etc/mkinitcpio.conf"
