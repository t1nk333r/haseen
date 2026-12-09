# shellcheck shell=bash
# haseen:covers bin/haseen-hw-{apply,list,match} share/haseen/VERSION share/haseen/hardware/**
# haseen:covers share/haseen/lib/{gestures,hardware,ledger}.sh share/haseen/shell/lib/plugin.sh
# haseen:covers share/haseen/shell/plugins/haseen.gestures/manifest.json
# haseen:covers tests/fixtures/{hw-asus-rog,hw-vm-guest,hw-mt7927}/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Hardware quirks: what this machine is, which rows match it, and the dispatcher
# that runs a matched body once.
sandbox hardware

# --- DMI matching against a machine we do not own ----------------------------
export HASEEN_SYSROOT="$FIXTURES/hw-asus-rog"

capture haseen hw match
assert_status "a fixture machine is readable" 0 "$STATUS"
assert_contains "the vendor is printed" "$OUTPUT" "vendor:  ASUSTeK COMPUTER INC."
assert_contains "the product is printed" "$OUTPUT" "product: ROG Zephyrus G14 GA402RJ"
assert_contains "the family is printed" "$OUTPUT" "family:  ROG Zephyrus G14"

matched="$(haseen hw match --json | jq -r '.matched | join(" ")')"
assert_contains "a DMI rule matches (vendor + family)" "$matched" "asus-rog"
assert_contains "a probe rule matches (lid switch)" "$matched" "clamshell"
assert_contains "a PCI rule matches (Turing NVIDIA)" "$matched" "nvidia-gsp"
assert_contains "an always rule matches" "$matched" "fkeys"
assert_not_contains "a pre-Turing rule does not match a Turing card" "$matched" "nvidia-no-gsp"
assert_not_contains "another vendor's rule does not match" "$matched" "framework16"
assert_not_contains "a USB rule without the device does not match" "$matched" "elgato-camlink-4k"

capture haseen hw match zephyrus
assert_status "a pattern matches the product name, case-insensitively" 0 "$STATUS"
assert_eq "a pattern prints nothing" "" "$OUTPUT"
capture haseen hw match XPS
assert_status "a pattern that does not match exits 1" 1 "$STATUS"

# --- a machine that matches almost nothing -----------------------------------
export HASEEN_SYSROOT="$FIXTURES/hw-vm-guest"
capture haseen hw match
assert_contains "a virtual machine matches the vm quirk" "$OUTPUT" "vm "
assert_not_contains "it has no lid, so no clamshell" "$OUTPUT" "clamshell"
assert_not_contains "it has no wifi, so no regdom" "$OUTPUT" "wireless-regdom"
assert_eq "a firmware placeholder family reads as empty" "family:  " "$(grep '^family:' <<<"$OUTPUT")"

capture haseen hw apply --dry-run --yes
assert_dry_pure "vm quirk dry run" "$OUTPUT"
assert_contains "the vm quirk turns animations off" "$OUTPUT" "animations = { enabled = false }"

export HASEEN_SYSROOT="$FIXTURES/hw-asus-rog"
capture haseen hw apply --dry-run --yes
assert_dry_pure "asus fixture dry run" "$OUTPUT"
assert_contains "the fkeys body writes the modprobe drop-in" "$OUTPUT" "options hid_apple fnmode=2"
# Optional (`?`): the quirk matches the PCI id alone, and a required module
# that is not installed yet fails every mkinitcpio run (plan 189).
assert_contains "the nvidia body writes early-KMS modules, each optional" "$OUTPUT" "MODULES+=('nvidia?' 'nvidia_modeset?' 'nvidia_uvm?' 'nvidia_drm?')"
assert_contains "a matched quirk with no body is reported" "$OUTPUT" "matched but not implemented yet:"
assert_contains "and it is named" "$OUTPUT" "asus-rog"
assert_contains "the summary line counts it" "$OUTPUT" "unimplemented"

states="$(haseen hw list --json)"
assert_eq "a matched quirk with a body is pending" pending "$(jq -r '.[] | select(.id == "clamshell") | .state' <<<"$states")"
assert_eq "a matched quirk without a body is unimplemented" unimplemented "$(jq -r '.[] | select(.id == "asus-rog") | .state' <<<"$states")"
assert_eq "an unmatched quirk says so" not-matched "$(jq -r '.[] | select(.id == "surface") | .state' <<<"$states")"
assert_eq "every row carries its match rule" "vendor:Framework,product:Laptop 16" "$(jq -r '.[] | select(.id == "framework16") | .match' <<<"$states")"
assert_eq "--matched drops the rest" 0 "$(haseen hw list --matched | grep -c not-matched || true)"

# --- mt7927: the MediaTek Wi-Fi 7 card's DKMS driver (plan 259) ----------------
# The fixture is a CachyOS desktop with the card (PCI 14c3:7927) and five
# modules directories: linux-cachyos twice (an old version still on disk),
# linux-cachyos-lts with its headers already installed, a removed
# linux-cachyos-rc that left its directory behind, and a self-built `linux`
# held back with IgnorePkg.
export HASEEN_SYSROOT="$FIXTURES/hw-mt7927"
stub paru 'echo "STUB-CALLED: paru $*" >&2; exit 97'
matched="$(haseen hw match --json | jq -r '.matched | join(" ")')"
assert_contains "the MT7927 card matches its quirk" "$matched" "mt7927"
assert_not_contains "a Wi-Fi card is not a GPU" "$matched" "nvidia"

capture haseen hw apply mt7927 --dry-run --yes
assert_status "the mt7927 dry run succeeds" 0 "$STATUS"
assert_dry_pure "mt7927 dry run" "$OUTPUT"
assert_contains "the missing headers come from the repo, once per kernel package" "$OUTPUT" \
    "DRYRUN: sudo pacman -S --needed --noconfirm linux-cachyos-headers"$'\n'
assert_eq "linux-cachyos's headers are planned once although two versions are on disk" 1 \
    "$(grep -c 'linux-cachyos-headers' <<<"$OUTPUT")"
assert_not_contains "headers already installed are not planned again" "$OUTPUT" "linux-cachyos-lts-headers"
assert_not_contains "a kernel that left only its modules directory gets none" "$OUTPUT" "linux-cachyos-rc-headers"
assert_not_contains "a held kernel's headers are not taken from the repo" "$OUTPUT" "pacman -S --needed --noconfirm linux-headers"
assert_contains "and the held kernel is named instead" "$OUTPUT" "linux is held back (IgnorePkg); install linux-headers from the same build"
assert_contains "the driver is built from the AUR as the last resort" "$OUTPUT" "building from the AUR (last resort): mediatek-mt7927-dkms"
assert_contains "through the AUR helper, cold" "$OUTPUT" "DRYRUN: paru -S --needed --noconfirm mediatek-mt7927-dkms"

# pacman reads IgnorePkg entries as globs: `linux-cachyos*` holds both
# CachyOS kernels and their headers, so neither header package is planned.
glob_root="$SANDBOX/mt7927-glob"
cp -R "$FIXTURES/hw-mt7927" "$glob_root"
sed -i 's/^IgnorePkg.*/IgnorePkg = linux-cachyos* linux # held/' "$glob_root/etc/pacman.conf"
capture env HASEEN_SYSROOT="$glob_root" haseen hw apply mt7927 --dry-run --yes
assert_status "a glob hold: dry run" 0 "$STATUS"
assert_not_contains "a glob hold: no repo headers for a held kernel" "$OUTPUT" "pacman -S --needed --noconfirm linux-cachyos-headers"
assert_contains "a glob hold: the kernel is named as held" "$OUTPUT" "linux-cachyos is held back (IgnorePkg)"
assert_contains "a glob hold: the closing line says which kernels" "$OUTPUT" "after a reboot into a kernel that has its headers"

# Where an enabled repository carries the driver, it comes from there.
repo_root="$SANDBOX/mt7927-repo"
cp -R "$FIXTURES/hw-mt7927" "$repo_root"
printf 'mediatek-mt7927-dkms\n' >>"$repo_root/var/lib/pacman/sync/chaotic-aur.pkgs"
capture env HASEEN_SYSROOT="$repo_root" haseen hw apply mt7927 --dry-run --yes
assert_contains "a binary repo is preferred over the AUR" "$OUTPUT" "DRYRUN: sudo pacman -S --needed --noconfirm chaotic-aur/mediatek-mt7927-dkms"
assert_not_contains "and nothing is built" "$OUTPUT" "paru -S"

# Without the card nothing of this runs.
for root in hw-asus-rog hw-vm-guest hw-desktop; do
    export HASEEN_SYSROOT="$FIXTURES/$root"
    assert_not_contains "$root has no MT7927, so no quirk" "$(haseen hw match --json | jq -r '.matched | join(" ")')" "mt7927"
    capture haseen hw apply --dry-run --yes
    assert_not_contains "$root: no driver is planned" "$OUTPUT" "mediatek-mt7927-dkms"
    assert_not_contains "$root: no headers are planned" "$OUTPUT" "-headers"
done
export HASEEN_SYSROOT="$FIXTURES/hw-asus-rog"

# --- the dispatcher runs a body once -----------------------------------------
# A table of our own: the shipped bodies need root, and what is under test here
# is the dispatcher, not any one quirk.
table="$SANDBOX/hardware"
mkdir -p "$table"
export HASEEN_HARDWARE_DIR="$table"
printf '%s\t%s\t%s\n' \
    "probe-row" "probe:laptop" "Runs on a laptop" \
    "never-row" "vendor:NothingLikeThis" "Never runs here" \
    "bodyless-row" "*" "Has no body yet" >"$table/quirks.tsv"
cat >"$table/probe-row.sh" <<'QUIRK'
printf 'ran\n' >>"$QUIRK_LOG"
QUIRK
export QUIRK_LOG="$SANDBOX/ran.log"

capture haseen hw apply --yes
assert_status "the dispatcher runs" 0 "$STATUS"
assert_eq "the matched body ran once" 1 "$(grep -c ran "$QUIRK_LOG")"
capture haseen hw apply --yes
assert_eq "a second run runs nothing again" 1 "$(grep -c ran "$QUIRK_LOG")"
assert_contains "the second run says it is recorded" "$OUTPUT" "1 already recorded"
assert_contains "the bodyless row is still reported" "$OUTPUT" "matched but not implemented yet: bodyless-row"

capture haseen hw apply --force --yes
assert_eq "--force runs it again" 2 "$(grep -c ran "$QUIRK_LOG")"

assert_eq "the ledger records how it ran" "applied" "$(cut -d' ' -f1 "$XDG_STATE_HOME/haseen/hardware/probe-row")"

capture haseen hw apply never-row --yes
assert_contains "naming an unmatched quirk refuses it" "$OUTPUT" "does not match this machine"
assert_eq "and it is not recorded" "" "$(compgen -G "$XDG_STATE_HOME/haseen/hardware/never-row" || true)"

capture haseen hw apply no-such-quirk --yes
assert_status "an unknown id is an error" 1 "$STATUS"
assert_contains "the error points at the list" "$OUTPUT" "unknown quirk: no-such-quirk"

# A body that fails keeps no marker, so the next run retries it.
cat >"$table/probe-row.sh" <<'QUIRK'
printf 'ran\n' >>"$QUIRK_LOG"
false
QUIRK
rm -f "$XDG_STATE_HOME/haseen/hardware/probe-row"
capture haseen hw apply probe-row --yes
assert_status "a failing quirk fails the run" 1 "$STATUS"
assert_contains "the failure names the quirk" "$OUTPUT" "hardware quirk probe-row failed"
assert_eq "a failed quirk keeps no marker" "" "$(compgen -G "$XDG_STATE_HOME/haseen/hardware/probe-row" || true)"

# A failure in the middle of a body stops it there, even when the body's last
# line would succeed: the failed write is not followed by its "wrote" message,
# and the quirk is not recorded (plan 189).
cat >"$table/probe-row.sh" <<'QUIRK'
fail_write() { false; }
printf 'ran\n' >>"$QUIRK_LOG"
echo data | fail_write
printf 'continued\n' >>"$QUIRK_LOG"
QUIRK
: >"$QUIRK_LOG"
capture haseen hw apply probe-row --yes
assert_status "a body that fails halfway fails the run" 1 "$STATUS"
assert_contains "and the failure names the quirk" "$OUTPUT" "hardware quirk probe-row failed"
assert_eq "the body stops at the failed command" "ran" "$(cat "$QUIRK_LOG")"
assert_eq "a body that failed halfway keeps no marker" "" "$(compgen -G "$XDG_STATE_HOME/haseen/hardware/probe-row" || true)"

# A malformed table is refused rather than half-read.
printf 'Bad Id\t*\tnope\n' >"$table/quirks.tsv"
capture haseen hw list
assert_status "a malformed id aborts" 1 "$STATUS"
assert_contains "the abort names the id" "$OUTPUT" "malformed quirk id"
