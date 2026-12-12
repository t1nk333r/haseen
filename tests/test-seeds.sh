# shellcheck shell=bash
# haseen:covers bin/haseen-seed-* bin/haseen-share-picker share/haseen/default/**
# haseen:covers share/haseen/lib/{hardware,ledger,shellrc}.sh share/haseen/seeds/**
# haseen:covers tests/fixtures/{seeds-framework,seeds-plain}/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Config seeds: btop, fcitx5, the input-method environment and XCompose into
# $HOME; the udev rule and the snapper policy through the privileged helpers.
sandbox seeds

CONFIG="$HOME/.config"
export HASEEN_SYSROOT="$FIXTURES/seeds-plain"

# --- user seeds: the plan ----------------------------------------------------
capture haseen seed user --dry-run
assert_status "a user seed dry run succeeds" 0 "$STATUS"
assert_dry_pure "user seed dry run" "$OUTPUT"
assert_contains "btop.conf is planned" "$OUTPUT" "DRYRUN: seed $CONFIG/btop/btop.conf"
assert_contains "the btop theme link is planned" "$OUTPUT" \
    "DRYRUN: ln -snf $HOME/.local/state/haseen/current/theme/btop.theme $CONFIG/btop/themes/current.theme"
assert_contains "the fcitx5 hotkeys are planned" "$OUTPUT" "DRYRUN: seed $CONFIG/fcitx5/config"
assert_contains "the fcitx5 group is planned" "$OUTPUT" "DRYRUN: seed $CONFIG/fcitx5/profile"
assert_contains "the fcitx5 addon configs are planned" "$OUTPUT" "DRYRUN: seed $CONFIG/fcitx5/conf/xcb.conf"
assert_contains "the input-method environment is planned" "$OUTPUT" \
    "DRYRUN: seed $CONFIG/environment.d/10-haseen-fcitx.conf"
assert_contains "XCompose is planned with its content" "$OUTPUT" "DRYRUN: write $HOME/.XCompose"
assert_contains "fontconfig is planned with its content" "$OUTPUT" \
    "DRYRUN: write $CONFIG/fontconfig/fonts.conf"
assert_contains "the XCompose plan includes haseen's sequences" "$OUTPUT" \
    "include \"$REPO/share/haseen/default/xcompose/compose\""
assert_contains "the portal backends are planned" "$OUTPUT" \
    "DRYRUN: seed $CONFIG/xdg-desktop-portal/hyprland-portals.conf"
assert_contains "mpv's settings are planned" "$OUTPUT" "DRYRUN: seed $CONFIG/mpv/mpv.conf"
assert_eq "the dry run wrote nothing" "" "$(find "$HOME" -type f -o -type l | sort | tr '\n' ' ')"

# --- user seeds: applied -----------------------------------------------------
capture haseen seed user
assert_status "seeding succeeds" 0 "$STATUS"
assert_contains "the user is told to log in again" "$OUTPUT" "log out and back in"

assert_eq "btop.conf landed" "yes" "$([[ -f $CONFIG/btop/btop.conf ]] && echo yes)"
assert_contains "btop uses the theme pipeline's theme" "$(cat "$CONFIG/btop/btop.conf")" 'color_theme = "current"'
assert_contains "btop polls no faster than 2 s" "$(cat "$CONFIG/btop/btop.conf")" "update_ms = 2000"
assert_not_contains "the seed carries no colors of its own" "$(cat "$CONFIG/btop/btop.conf")" "theme[main_bg]"
assert_eq "the btop theme link points at the rendered theme" \
    "$HOME/.local/state/haseen/current/theme/btop.theme" \
    "$(readlink "$CONFIG/btop/themes/current.theme")"

profile="$(cat "$CONFIG/fcitx5/profile")"
assert_contains "English is in the group" "$profile" "Name=keyboard-us"
assert_contains "Arabic is in the group" "$profile" "Name=keyboard-ara"
assert_contains "the group starts in English" "$profile" "DefaultIM=keyboard-us"
config="$(cat "$CONFIG/fcitx5/config")"
assert_contains "Super+i switches script" "$config" $'[Hotkey/TriggerKeys]\n0=Super+i'
# Control+space is the herdr and tmux prefix (plan 190); tests/test-mux.sh and
# tests/test-keybinds.sh check the key against them and against Hyprland.
assert_not_contains "the switch key leaves the multiplexers' Control+space alone" "$config" "=Control+space"
assert_not_contains "the switch key does not take Hyprland's SUPER+SPACE" "$config" "Super+space"
assert_contains "fcitx5 keeps Hyprland's XKB layout" "$(cat "$CONFIG/fcitx5/conf/xcb.conf")" \
    "Allow Overriding System XKB Settings=False"
assert_contains "the clipboard addon claims no key" "$(cat "$CONFIG/fcitx5/conf/clipboard.conf")" "TriggerKey="

env_file="$(cat "$CONFIG/environment.d/10-haseen-fcitx.conf")"
assert_contains "Qt apps find fcitx" "$env_file" "QT_IM_MODULE=fcitx"
assert_contains "X11 apps find fcitx" "$env_file" "XMODIFIERS=@im=fcitx"
assert_eq "GTK is left to the Wayland text-input protocol" "" \
    "$(grep -c '^GTK_IM_MODULE' "$CONFIG/environment.d/10-haseen-fcitx.conf" | tr -d '0')"

compose="$(cat "$HOME/.XCompose")"
assert_contains "XCompose keeps the locale's sequences" "$compose" 'include "%L"'
assert_contains "XCompose includes haseen's file" "$compose" \
    "include \"$REPO/share/haseen/default/xcompose/compose\""
assert_contains "haseen's sequences carry Arabic punctuation" \
    "$(cat "$REPO/share/haseen/default/xcompose/compose")" "<Multi_key> <a> <question>"

# --- fontconfig --------------------------------------------------------------
# The order of the two includes is the whole point: the theme render assigns
# the generic families (assign replaces the list), the static file then adds
# the language rules, which test lang and still fire.
fonts="$(cat "$CONFIG/fontconfig/fonts.conf")"
assert_contains "the theme render is included first" "$fonts" \
    "<include ignore_missing=\"yes\">$HOME/.local/state/haseen/current/theme/fonts.conf</include>"
assert_contains "haseen's Arabic rules are included after it" "$fonts" \
    "<include ignore_missing=\"yes\">$REPO/share/haseen/default/fontconfig/arabic.conf</include>"
assert_eq "the theme render comes before the Arabic rules" "theme arabic" \
    "$(sed -n 's/.*current\/theme\/fonts\.conf.*/theme/p; s/.*fontconfig\/arabic\.conf.*/arabic/p' \
        "$CONFIG/fontconfig/fonts.conf" | tr '\n' ' ' | sed 's/ $//')"
# What fontconfig makes of the seeded file: fc-pattern -c applies the pattern
# rules, needing no installed font. A stand-in theme render assigns the
# monospace family the way themed/fonts.conf.tpl does.
mkdir -p "$HOME/.local/state/haseen/current/theme"
cat >"$HOME/.local/state/haseen/current/theme/fonts.conf" <<'EOF'
<?xml version="1.0"?>
<fontconfig>
  <match target="pattern">
    <test name="family"><string>monospace</string></test>
    <edit name="family" mode="assign" binding="strong"><string>Theme Mono</string></edit>
  </match>
</fontconfig>
EOF
families() { FONTCONFIG_FILE="$CONFIG/fontconfig/fonts.conf" fc-pattern -c "$1" family | sed -n 's/^\tfamily: //p'; }
assert_eq "Arabic text keeps the theme face and gets a Naskh fallback" \
    '"Theme Mono"(s) "Noto Naskh Arabic"(w)' "$(families 'monospace:lang=ar')"
assert_eq "Urdu puts Nastaliq first" '"Noto Nastaliq Urdu"(s) "Theme Mono"(s)' "$(families 'monospace:lang=ur')"
assert_eq "Latin text is untouched by the Arabic rules" '"Theme Mono"(s)' "$(families 'monospace:lang=en')"
rm "$HOME/.local/state/haseen/current/theme/fonts.conf"
assert_eq "without a theme render the Arabic rules still apply" \
    '"monospace"(s) "Noto Naskh Arabic"(w)' "$(families 'monospace:lang=ar')"

# --- mpv (plan 254) ----------------------------------------------------------
# The desktop layer makes mpv the video handler; the seed gives it the folder
# as a playlist through mpv's own option (0.39+, no autoload.lua), keeps the
# last frame up and resumes every file. Nothing else: no volume, no keys.
assert_eq "mpv.conf is the shipped default" "" "$(diff "$REPO/share/haseen/default/mpv/mpv.conf" "$CONFIG/mpv/mpv.conf")"
assert_eq "mpv.conf sets exactly the four options" \
    "autocreate-playlist=filter directory-filter-types=video,audio,image keep-open=yes save-position-on-quit=yes" \
    "$(grep -v '^#' "$CONFIG/mpv/mpv.conf" | grep . | tr '\n' ' ' | sed 's/ $//')"
assert_not_contains "no script path, the native option instead" "$(cat "$CONFIG/mpv/mpv.conf")" "script="
assert_contains "the desktop layer installs the player it configures" \
    "$(cat "$REPO/share/haseen/layers/desktop/packages.txt")" "mpv "

# --- the Secret portal (plan 103) --------------------------------------------
# Flatpak apps reach gnome-keyring only through the Secret portal, which
# neither of Hyprland's own backends serves. The seed repeats their order and
# names the keyring; the portal reads only the first file it finds.
portals="$(cat "$CONFIG/xdg-desktop-portal/hyprland-portals.conf")"
assert_contains "the portal file keeps Hyprland's backends in order" "$portals" $'[preferred]\ndefault=hyprland;gtk'
assert_contains "and serves the Secret portal from gnome-keyring" "$portals" \
    "org.freedesktop.impl.portal.Secret=gnome-keyring"
assert_eq "it is the shipped default" "" "$(diff "$REPO/share/haseen/default/xdg-desktop-portal/hyprland-portals.conf" "$CONFIG/xdg-desktop-portal/hyprland-portals.conf")"
assert_contains "the desktop layer installs the keyring it names" \
    "$(cat "$REPO/share/haseen/layers/desktop/packages.txt")" "gnome-keyring "
# A portals.conf of the user's would lose to a desktop-named file in the same
# directory: having one is a choice already made, so nothing is seeded.
rm "$CONFIG/xdg-desktop-portal/hyprland-portals.conf"
echo "[preferred]" >"$CONFIG/xdg-desktop-portal/portals.conf"
capture haseen seed user --dry-run
assert_not_contains "a user's portals.conf: no portal seed" "$OUTPUT" "hyprland-portals.conf"
rm "$CONFIG/xdg-desktop-portal/portals.conf"
ln -s "$HOME/dotfiles/portals.conf" "$CONFIG/xdg-desktop-portal/portals.conf"
capture haseen seed user --dry-run
assert_not_contains "a dangling portals.conf link is the user's too" "$OUTPUT" "hyprland-portals.conf"
rm "$CONFIG/xdg-desktop-portal/portals.conf"
capture haseen seed user
assert_eq "without one, the seed lands again" "yes" "$([[ -f $CONFIG/xdg-desktop-portal/hyprland-portals.conf ]] && echo yes)"

# --- Strata as the file chooser (plan 285) -----------------------------------
# Where the strata package is installed, the portal seed runs Strata's own
# installer after seeding the portal file, never before it: on an empty
# directory Strata would copy the hyprland package's file, without the
# keyring. An answer Strata already has stays. pacman is stubbed, so only the
# fixture's package database says whether Strata is installed.
capture haseen seed user --dry-run
assert_not_contains "no strata package: Strata's installer never runs" "$OUTPUT" "strata --install-portal"
strata_sys="$SANDBOX/sys-strata"
mkdir -p "$strata_sys"
cp -a "$HASEEN_SYSROOT/." "$strata_sys/"
mkdir -p "$strata_sys/var/lib/pacman/local/strata-1.3.1-1"
stub strata 'if [ -f "$XDG_CONFIG_HOME/xdg-desktop-portal/hyprland-portals.conf" ]; then s=after; else s=before; fi; echo "strata $* $s" >>"$HOME/strata.log"'
capture env HASEEN_SYSROOT="$strata_sys" haseen seed user --dry-run
assert_contains "with Strata: the dry run names its installer" "$OUTPUT" "DRYRUN: strata --install-portal"
assert_eq "and runs nothing" "no" "$([[ -e $HOME/strata.log ]] && echo yes || echo no)"
rm "$CONFIG/xdg-desktop-portal/hyprland-portals.conf"
capture env HASEEN_SYSROOT="$strata_sys" haseen seed user
assert_status "with Strata: the seeds succeed" 0 "$STATUS"
assert_eq "Strata's installer runs once, after the portal file is seeded" "strata --install-portal after" "$(cat "$HOME/strata.log")"
assert_eq "the seeded portal file is still the shipped default" "" "$(diff "$REPO/share/haseen/default/xdg-desktop-portal/hyprland-portals.conf" "$CONFIG/xdg-desktop-portal/hyprland-portals.conf")"
rm "$HOME/strata.log"
mkdir -p "$CONFIG/strata"
echo 0 >"$CONFIG/strata/portal-opt-in-v1"
capture env HASEEN_SYSROOT="$strata_sys" haseen seed user --dry-run
assert_not_contains "an answer to Strata's own offer stays" "$OUTPUT" "strata --install-portal"
rm "$CONFIG/strata/portal-opt-in-v1"
mkdir -p "$HOME/.local/share/strata/portal-install"
: >"$HOME/.local/share/strata/portal-install/state.toml"
capture env HASEEN_SYSROOT="$strata_sys" haseen seed user --dry-run
assert_not_contains "a Strata portal already set up is left alone" "$OUTPUT" "strata --install-portal"
rm -r "$HOME/.local/share/strata"
stub strata 'exit 1'
capture env HASEEN_SYSROOT="$strata_sys" haseen seed user
assert_status "a failing Strata installer does not fail the seeds" 0 "$STATUS"
assert_contains "it names the command to run" "$OUTPUT" "Strata was not made the file chooser; run: strata --install-portal"

# --- screen sharing: xdph.conf and the picker wrapper (plan 255) -------------
# xdph.conf names haseen-share-picker, never the preview picker itself: the
# seeded file is the user's for good, and must not name a binary that a
# machine without [omarchy] lacks.
xdph="$(cat "$CONFIG/hypr/xdph.conf")"
assert_contains "xdph.conf allows the restore token by default" "$xdph" "allow_token_by_default = true"
assert_contains "xdph.conf picks through haseen's wrapper" "$xdph" "custom_picker_binary = haseen-share-picker"
assert_contains "both keys sit in screencopy's section" "$(grep -c '^screencopy {' <<<"$xdph")" "1"
assert_eq "it is the shipped default" "" "$(diff "$REPO/share/haseen/default/hypr/xdph.conf" "$CONFIG/hypr/xdph.conf")"
assert_contains "the desktop layer installs the preview picker from [omarchy]" \
    "$(cat "$REPO/share/haseen/layers/desktop/packages.txt")" "omarchy:hyprland-preview-share-picker "
assert_contains "and xdph, whose own picker is the fallback" \
    "$(cat "$REPO/share/haseen/layers/desktop/packages.txt")" "xdg-desktop-portal-hyprland "
printf 'screencopy {\n    max_fps = 30\n}\n' >"$CONFIG/hypr/xdph.conf"
capture haseen seed user
assert_eq "a user's xdph.conf is never overwritten" $'screencopy {\n    max_fps = 30\n}' "$(cat "$CONFIG/hypr/xdph.conf")"
rm "$CONFIG/hypr/xdph.conf"
ln -s "$HOME/dotfiles/xdph.conf" "$CONFIG/hypr/xdph.conf"
capture haseen seed user --dry-run
assert_not_contains "a dangling xdph.conf link is the user's too" "$OUTPUT" "hypr/xdph.conf"
rm "$CONFIG/hypr/xdph.conf"
capture haseen seed user --dry-run
assert_contains "without one, the seed is planned again" "$OUTPUT" "DRYRUN: seed $CONFIG/hypr/xdph.conf"

# The wrapper runs under a PATH of its own: this host may have either picker.
PICKBIN="$SANDBOX/picker-bin"
mkdir -p "$PICKBIN"
ln -sf "$(command -v bash)" "$PICKBIN/bash"
pick() { capture env PATH="$PICKBIN" "$(command -v bash)" "$REPO/bin/haseen-share-picker" "$@"; }
printf '#!/bin/sh\necho "xdph-picker $*"\n' >"$PICKBIN/hyprland-share-picker"
printf '#!/bin/sh\necho "preview-picker $*"\n' >"$PICKBIN/hyprland-preview-share-picker"
chmod +x "$PICKBIN"/hyprland-*
pick --allow-token
assert_status "picker: both installed, exit 0" 0 "$STATUS"
assert_eq "picker: the preview picker wins, with xdph's arguments" "preview-picker --allow-token" "$OUTPUT"
pick --dry-run --allow-token
assert_eq "picker: the dry run names it and runs nothing" "DRYRUN: hyprland-preview-share-picker --allow-token" "$OUTPUT"
rm "$PICKBIN/hyprland-preview-share-picker"
pick --allow-token
assert_status "picker: preview picker missing, exit 0" 0 "$STATUS"
assert_eq "picker: xdph's own picker answers instead" "xdph-picker --allow-token" "$OUTPUT"
pick
assert_eq "picker: no token flag, no stray argument" "xdph-picker " "$OUTPUT"
rm "$PICKBIN/hyprland-share-picker"
pick --allow-token
assert_status "picker: neither installed, a failure" 1 "$STATUS"
assert_contains "picker: and it says what to install" "$OUTPUT" "no share picker found"
capture haseen share picker --help
assert_status "picker: --help exits 0" 0 "$STATUS"
assert_contains "picker: --help names the seeded file" "$OUTPUT" ".config/hypr/xdph.conf with this as custom_picker_binary"

# --- a seeded file belongs to the user --------------------------------------
echo "# mine" >"$CONFIG/btop/btop.conf"
echo "# mine too" >"$HOME/.XCompose"
echo "volume=50" >"$CONFIG/mpv/mpv.conf"
capture haseen seed user
assert_status "a second run succeeds" 0 "$STATUS"
assert_eq "an edited btop.conf is never overwritten" "# mine" "$(cat "$CONFIG/btop/btop.conf")"
assert_eq "an edited XCompose is never overwritten" "# mine too" "$(cat "$HOME/.XCompose")"
assert_eq "an edited mpv.conf is never overwritten" "volume=50" "$(cat "$CONFIG/mpv/mpv.conf")"
capture haseen seed user --dry-run
assert_eq "a re-run plans nothing" "" "$(grep -c DRYRUN <<<"$OUTPUT" | tr -d '0')"

capture haseen seed user bogus
assert_status "an unexpected argument is rejected" 2 "$STATUS"
capture haseen seed user --help
assert_status "--help exits 0" 0 "$STATUS"
assert_contains "--help names the files" "$OUTPUT" ".XCompose"

# --- a broken user file stops only its own seed -----------------------------
# A dangling link (a dotfiles checkout not cloned yet) is the user's file: it
# is never followed to create its target. A read-only rc fails the shell seed
# only; the seeds after it still run, and the run reports the failure.
DOTS="$SANDBOX/dotfiles-not-cloned"
mkdir -p "$DOTS"
rm -f "$CONFIG/fontconfig/fonts.conf" "$CONFIG/xdg-terminals.list" "$CONFIG/btop/btop.conf" \
    "$CONFIG/tmux/tmux.conf" "$CONFIG/yazi/yazi.toml" "$HOME/.bashrc"
ln -s "$DOTS/fonts.conf" "$CONFIG/fontconfig/fonts.conf"
ln -s "$DOTS/xdg-terminals.list" "$CONFIG/xdg-terminals.list"
ln -s "$DOTS/btop.conf" "$CONFIG/btop/btop.conf"
# The include was added once above; forget that, so the seed tries again.
rm -f "$HOME/.local/state/haseen/rc-include"
printf '# read-only rc\n' >"$HOME/.bashrc"
chmod 444 "$HOME/.bashrc"
capture haseen seed user
chmod 644 "$HOME/.bashrc"
assert_status "a failing seed fails the run" 1 "$STATUS"
assert_contains "the failing seed is named" "$OUTPUT" "60-shell.sh"
assert_eq "the seeds after it still ran (tmux)" "yes" "$([[ -f $CONFIG/tmux/tmux.conf ]] && echo yes)"
assert_eq "the seeds after it still ran (yazi)" "yes" "$([[ -f $CONFIG/yazi/yazi.toml ]] && echo yes)"
assert_eq "no dangling link was written through" "" "$(ls -A "$DOTS" 2>/dev/null)"
assert_eq "the dangling links are left as they were" "3" \
    "$(find "$CONFIG/fontconfig/fonts.conf" "$CONFIG/xdg-terminals.list" "$CONFIG/btop/btop.conf" -type l | wc -l)"
rm -f "$CONFIG/fontconfig/fonts.conf" "$CONFIG/xdg-terminals.list" "$CONFIG/btop/btop.conf"

# 80-capture: the uploader's credentials file follows the same rule.
rm -f "$CONFIG/haseen/upload.toml"
ln -s "$DOTS/upload.toml" "$CONFIG/haseen/upload.toml"
capture haseen seed user
assert_eq "a dangling upload.toml link is not written through" "" "$(ls -A "$DOTS" 2>/dev/null)"
assert_eq "and is left a link" "$DOTS/upload.toml" "$(readlink "$CONFIG/haseen/upload.toml")"
rm -f "$CONFIG/haseen/upload.toml"

# An rc that already includes the fragment from another tree on this machine
# (the checkout, then /usr/local) is not given a second include: init.sh would
# run twice.
rm -f "$HOME/.local/state/haseen/rc-include"
OTHER="$SANDBOX/usr-local/share/haseen/default/shell/init.sh"
mkdir -p "${OTHER%/*}"
: >"$OTHER"
printf '[ -r "%s" ] && . "%s"\n' "$OTHER" "$OTHER" >"$HOME/.bashrc"
capture haseen seed user
assert_status "seeding over another tree's include succeeds" 0 "$STATUS"
assert_eq "one include, whichever tree wrote it" "1" "$(grep -c 'default/shell/init.sh' "$HOME/.bashrc")"
# A dangling rc link is skipped with a warning, not written through.
rm -f "$HOME/.bashrc"
ln -s "$DOTS/bashrc" "$HOME/.bashrc"
capture haseen seed user
assert_status "a dangling rc link is not an error" 0 "$STATUS"
assert_contains "and is reported" "$OUTPUT" "$HOME/.bashrc is a dangling link"
assert_eq "and is not followed" "" "$(ls -A "$DOTS" 2>/dev/null)"
rm -f "$HOME/.bashrc"

# --- system seeds: a Framework laptop on btrfs -------------------------------
export HASEEN_SYSROOT="$FIXTURES/seeds-framework"
capture haseen seed system --dry-run
assert_status "a system seed dry run succeeds" 0 "$STATUS"
assert_dry_pure "system seed dry run" "$OUTPUT"
assert_contains "the udev rule is installed as root" "$OUTPUT" \
    "DRYRUN: sudo install -Dm0644 $REPO/share/haseen/default/udev/framework-qmk-hid.rules /etc/udev/rules.d/50-haseen-framework-qmk-hid.rules"
assert_contains "udev is reloaded as root" "$OUTPUT" "DRYRUN: sudo udevadm control --reload"
assert_contains "the snapper config is created as root" "$OUTPUT" \
    "DRYRUN: sudo snapper --no-dbus -c root create-config /"
assert_contains "the retention policy is installed as root" "$OUTPUT" \
    "DRYRUN: sudo install -Dm0644 $REPO/share/haseen/default/snapper/root /etc/snapper/configs/root"
assert_contains "the snapper default config list is written as root" "$OUTPUT" \
    'DRYRUN: write /etc/conf.d/snapper (mode 0644)'
assert_contains "the plan shows what lands in /etc/conf.d/snapper" "$OUTPUT" '| SNAPPER_CONFIGS="root"'
assert_contains "the timeline timer is turned off" "$OUTPUT" \
    "DRYRUN: sudo systemctl disable --now snapper-timeline.timer"
assert_contains "the cleanup timer is turned on" "$OUTPUT" \
    "DRYRUN: sudo systemctl enable --now snapper-cleanup.timer"
assert_contains "the limine sync unit is enabled where it exists" "$OUTPUT" \
    "DRYRUN: sudo systemctl enable --now limine-snapper-sync.service"
assert_contains "no timeline in the policy itself" \
    "$(cat "$REPO/share/haseen/default/snapper/root")" 'TIMELINE_CREATE="no"'

# --- system seeds: other hardware, no btrfs ----------------------------------
export HASEEN_SYSROOT="$FIXTURES/seeds-plain"
capture haseen seed system --dry-run
assert_status "a plain machine succeeds" 0 "$STATUS"
assert_dry_pure "plain machine dry run" "$OUTPUT"
assert_contains "the Framework rule is skipped elsewhere" "$OUTPUT" "not a Framework machine"
assert_not_contains "nothing lands in /etc/udev on other hardware" "$OUTPUT" "udev/rules.d"
assert_contains "an ext4 root gets no snapshot policy" "$OUTPUT" "/ is not btrfs"
assert_not_contains "and no snapper call either" "$OUTPUT" "snapper"

# --- system seeds: already applied -------------------------------------------
SYS="$SANDBOX/sysroot"
mkdir -p "$SYS/etc/udev/rules.d" "$SYS/etc/snapper/configs" "$SYS/sys/class/dmi/id"
cp "$FIXTURES/seeds-framework/etc/fstab" "$SYS/etc/fstab"
cp "$FIXTURES/seeds-framework/sys/class/dmi/id/sys_vendor" "$SYS/sys/class/dmi/id/sys_vendor"
cp "$REPO/share/haseen/default/udev/framework-qmk-hid.rules" \
    "$SYS/etc/udev/rules.d/50-haseen-framework-qmk-hid.rules"
cp "$REPO/share/haseen/default/snapper/root" "$SYS/etc/snapper/configs/root"
export HASEEN_SYSROOT="$SYS"
capture haseen seed system --dry-run
assert_status "an applied machine succeeds" 0 "$STATUS"
assert_dry_pure "applied machine dry run" "$OUTPUT"
assert_contains "an installed udev rule is left alone" "$OUTPUT" "is already installed"
assert_not_contains "and is not re-installed" "$OUTPUT" "install -Dm0644 $REPO/share/haseen/default/udev"
assert_contains "an applied policy is left alone" "$OUTPUT" "already carries haseen's policy"
assert_not_contains "and snapper is not asked to create a config" "$OUTPUT" "create-config"
assert_not_contains "no limine unit on a machine without it" "$OUTPUT" "limine-snapper-sync"

# --- system seeds: other snapper configs stay (plan 191) ---------------------
# `snapper -c home create-config /home` appends home to the list. Writing
# "root" alone dropped it from snapper's cleanup and omarchy-snapshot, and the
# global timeline timer was turned off under home's hourly snapshots.
mkdir -p "$SYS/etc/conf.d"
printf '# snapper configs\nSNAPPER_CONFIGS="root home"\n' >"$SYS/etc/conf.d/snapper"
capture haseen seed system --dry-run
assert_status "a machine with a home config succeeds" 0 "$STATUS"
assert_dry_pure "home config dry run" "$OUTPUT"
assert_contains "a list that has root is left alone" "$OUTPUT" "/etc/conf.d/snapper already lists root"
assert_not_contains "and is not rewritten" "$OUTPUT" "write /etc/conf.d/snapper"
assert_not_contains "home's timeline timer is not turned off" "$OUTPUT" "disable --now snapper-timeline.timer"
assert_contains "and the plan says why" "$OUTPUT" "snapper-timeline.timer is left as it is: home may use it"
assert_contains "the cleanup timer still runs for every config" "$OUTPUT" \
    "DRYRUN: sudo systemctl enable --now snapper-cleanup.timer"
printf '# snapper configs\nSNAPPER_CONFIGS="home"\n' >"$SYS/etc/conf.d/snapper"
capture haseen seed system --dry-run
assert_contains "root joins a list without it" "$OUTPUT" '| SNAPPER_CONFIGS="root home"'
assert_contains "the file's other lines stay" "$OUTPUT" '| # snapper configs'
assert_not_contains "home's timer stays on there too" "$OUTPUT" "disable --now snapper-timeline.timer"
printf 'SNAPPER_CONFIGS=""\n' >"$SYS/etc/conf.d/snapper"
capture haseen seed system --dry-run
assert_contains "an empty list gets root alone" "$OUTPUT" '| SNAPPER_CONFIGS="root"'
assert_contains "and then the timeline timer is turned off" "$OUTPUT" \
    "DRYRUN: sudo systemctl disable --now snapper-timeline.timer"
command rm -f "$SYS/etc/conf.d/snapper"

capture haseen seed system bogus
assert_status "an unexpected argument is rejected" 2 "$STATUS"
capture haseen seed system --help
assert_status "--help exits 0" 0 "$STATUS"
assert_contains "--help names the snapper policy" "$OUTPUT" "/etc/snapper/configs/root"

# --- the router knows both ---------------------------------------------------
capture haseen commands seed
assert_contains "seed user is listed" "$OUTPUT" "haseen seed user"
assert_contains "seed system is listed" "$OUTPUT" "haseen seed system"
