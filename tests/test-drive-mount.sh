# shellcheck shell=bash disable=SC2016  # the crafted labels are literal on purpose
# haseen:covers bin/haseen-drive-mount bin/haseen-drive-unmount share/haseen/lib/drives.sh
# haseen:covers bin/haseen-toggle-automount share/haseen/systemd/user/haseen-automount.service
# haseen:covers tests/fixtures/drive-mount/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Removable drives (plan 256): what `haseen drive mount` offers and does for a
# USB partition, an SD card, a locked LUKS container and a phone; what
# `haseen drive unmount` does, with the lock and the power-off, which never
# happens while anything else on the disk is in use (/, swap, a bind mount);
# drives /etc/fstab names stay out of both. The automount toggle (plan 261):
# udiskie installed only when turned on, the enable link as the state, and
# the unmount picker's checks for what udiskie mounted. A label is written by
# whoever formatted the drive: the fixtures carry `$(touch pwned)` and
# friends, which must never run.

FIX="$FIXTURES/drive-mount"

# drive_sandbox NAME LSBLK_JSON — a sandbox whose lsblk answers from a
# fixture (LSBLK_AFTER, when set, once udisksctl has unmounted something),
# whose /etc/fstab is the fixture's, whose picker chooses the row containing
# $PICK and records what it was offered, and whose udisksctl, simple-mtpfs,
# fusermount and notify-send record their calls.
drive_sandbox() {
    sandbox "$1"
    export LSBLK_JSON="$FIX/$2" LOG="$SANDBOX/calls.log" PICKER_IN="$SANDBOX/picker.in"
    export HASEEN_SYSROOT="$SANDBOX/root" UNMOUNTED="$SANDBOX/unmounted"
    mkdir -p "$HASEEN_SYSROOT/proc/self" "$HASEEN_SYSROOT/etc" "$SANDBOX/cwd"
    : >"$HASEEN_SYSROOT/proc/self/mounts"
    cp "$FIX/fstab" "$HASEEN_SYSROOT/etc/fstab"
    : >"$LOG"
    stub lsblk 'case "$*" in
        *-J*) if [ -n "$LSBLK_AFTER" ] && [ -e "$UNMOUNTED" ]; then cat "$LSBLK_AFTER"; else cat "$LSBLK_JSON"; fi ;;
        "-no MOUNTPOINT "*) echo /run/media/alice/mounted ;;
        *) exit 1 ;;
    esac'
    stub haseen-menu-select 'cat >"$PICKER_IN"; [ -n "$PICK" ] || exit 1
        grep -F -- "$PICK" "$PICKER_IN" | head -n 1 | cut -f2-'
    stub udisksctl 'echo "udisksctl $*" >>"$LOG"; [ -z "$UDISKS_FAIL" ] || { echo "Error: $UDISKS_FAIL" >&2; exit 1; }
        [ "$1" != unmount ] || : >"$UNMOUNTED"; echo "done $2"'
    stub notify-send 'printf "notify-send" >>"$LOG"; for a in "$@"; do printf " [%s]" "$a" >>"$LOG"; done; echo >>"$LOG"'
    stub fusermount 'echo "fusermount $*" >>"$LOG"'
    unset PICK UDISKS_FAIL LSBLK_AFTER
}

# in_cwd CMD... — capture CMD run from the sandbox's scratch directory, where
# a crafted label's `touch pwned` would land.
in_cwd() { capture env -C "$SANDBOX/cwd" "$@"; }
assert_not_pwned() {
    assert_eq "$1: no crafted label ran" "" "$(command ls -A "$SANDBOX/cwd")"
}

# --- mount: what is offered ----------------------------------------------------
drive_sandbox drive-mount-list lsblk-unmounted.json
export PICK=/dev/sdb2
in_cwd haseen-drive-mount --dry-run
assert_status "mount dry run" 0 "$STATUS"
assert_dry_pure "mount dry run" "$OUTPUT"
offered="$(cat "$PICKER_IN")"
assert_contains "the crafted label is offered as text" "$offered" '$(touch pwned)`touch pwned2`;touch pwned3'$'\t''/dev/sdb1 · 512M · vfat'
assert_contains "a label with a tab and a newline stays one row" "$offered" 'My Photos\tand\nmore'$'\t''/dev/sdb2 · 58.1G · exfat'
assert_contains "the locked USB container is offered" "$offered" $'Backup vault\t/dev/sdc1 · 931.5G · LUKS'
assert_contains "the SD card is offered by its bus, unlabelled" "$offered" $'Drive\t/dev/mmcblk0p1 · 29.7G · ext4'
assert_eq "four rows, nothing else" 4 "$(wc -l <"$PICKER_IN")"
assert_not_contains "an internal partition is not offered" "$offered" nvme0n1p3
assert_not_contains "the unlocked system container is not offered" "$offered" nvme0n1p2
assert_not_contains "swap is not offered" "$offered" zram
assert_not_contains "no phone without simple-mtpfs" "$offered" MTP
assert_not_contains "an internal LUKS container is not offered" "$offered" nvme0n1p4
assert_not_contains "fstab by UUID (case aside), LABEL (escaped) and by-partuuid: not offered" "$offered" /dev/sde
assert_not_contains "the eMMC's fstab partition is not offered" "$offered" mmcblk1p2
assert_not_contains "the eMMC's /boot is not offered" "$offered" mmcblk1p1
assert_contains "the chosen partition is mounted by udisks" "$OUTPUT" "DRYRUN: udisksctl mount -b /dev/sdb2"
assert_contains "the success notification is planned" "$OUTPUT" "DRYRUN: notify-send -a haseen -- Drive mounted /dev/sdb2"
assert_eq "a dry run calls nothing" "" "$(cat "$LOG")"
assert_not_pwned "mount listing"

# Picking the crafted row mounts its device, by the detail haseen wrote.
export PICK=/dev/sdb1
in_cwd haseen-drive-mount --dry-run
assert_contains "the crafted row mounts /dev/sdb1" "$OUTPUT" "DRYRUN: udisksctl mount -b /dev/sdb1"
assert_not_pwned "mount of the crafted row"

# A real run: udisks mounts, the notification names the mountpoint.
in_cwd haseen-drive-mount
assert_status "mount" 0 "$STATUS"
assert_contains "udisksctl mounted the partition" "$(cat "$LOG")" "udisksctl mount -b /dev/sdb1"
assert_contains "the notification names where" "$(cat "$LOG")" "notify-send [-a] [haseen] [--] [Drive mounted] [/run/media/alice/mounted]"
assert_not_pwned "a real mount of the crafted row"

: >"$LOG"
export UDISKS_FAIL="not authorized"
in_cwd haseen-drive-mount
assert_status "a refused mount fails" 1 "$STATUS"
assert_contains "the failure is a critical notification with udisks' reason" "$(cat "$LOG")" "[-u] [critical] [--] [Could not mount the drive] [/dev/sdb1: Error: not authorized]"
unset UDISKS_FAIL

# Escape in the picker: nothing happens.
unset PICK
: >"$LOG"
in_cwd haseen-drive-mount
assert_status "no choice is not an error" 0 "$STATUS"
assert_eq "no choice, no call" "" "$(cat "$LOG")"

# --- mount: LUKS ---------------------------------------------------------------
export PICK=/dev/sdc1
in_cwd haseen-drive-mount --dry-run
assert_contains "from the menu, the passphrase is asked in a floating terminal" "$OUTPUT" \
    "DRYRUN: haseen-config-terminal -- haseen-drive-mount --unlock /dev/sdc1"
assert_not_contains "nothing is unlocked without that terminal" "$OUTPUT" "udisksctl unlock"
capture haseen-drive-mount --unlock /dev/sdc1 --dry-run
assert_status "unlock dry run" 0 "$STATUS"
assert_contains "the terminal unlocks the container" "$OUTPUT" "DRYRUN: udisksctl unlock -b /dev/sdc1"
assert_contains "and mounts its mapping" "$OUTPUT" "DRYRUN: udisksctl mount -b <the unlocked mapping of /dev/sdc1>"
capture haseen-drive-mount --unlock /dev/sdb1 --dry-run
assert_status "a plain partition is not unlocked" 1 "$STATUS"
assert_contains "the refusal says why" "$OUTPUT" "/dev/sdb1 is not a locked LUKS container on a removable drive"
capture haseen-drive-mount --unlock /dev/nvme0n1p2 --dry-run
assert_status "an open container is not unlocked twice" 1 "$STATUS"
capture haseen-drive-mount --unlock /dev/nvme0n1p4 --dry-run
assert_status "an internal container is not unlocked" 1 "$STATUS"
assert_not_contains "nothing is planned for it" "$OUTPUT" "DRYRUN"

# A device argument skips the picker, and must be on the list.
unset PICK
capture haseen-drive-mount /dev/mmcblk0p1 --dry-run
assert_contains "a named SD card is mounted" "$OUTPUT" "DRYRUN: udisksctl mount -b /dev/mmcblk0p1"
capture haseen-drive-mount /dev/nvme0n1p3 --dry-run
assert_status "an internal partition is refused" 1 "$STATUS"
assert_contains "the refusal says why" "$OUTPUT" "is not an unmounted removable drive"
capture haseen-drive-mount /dev/sde2 --dry-run
assert_status "a USB partition fstab mounts is refused" 1 "$STATUS"

# --- mount: phones ---------------------------------------------------------------
stub simple-mtpfs 'case "$1" in
    -l) echo "1: Google Pixel 7 (MTP)"; echo "2: \$(touch pwned)"; printf "3: Evil\033]0;x\007Phone\n" ;;
    *) echo "simple-mtpfs $*" >>"$LOG" ;;
esac'
export PICK="MTP device 1"
in_cwd haseen-drive-mount --dry-run
offered="$(cat "$PICKER_IN")"
assert_contains "with simple-mtpfs, the phone is offered" "$offered" $'Google Pixel 7 (MTP)\tMTP device 1'
assert_contains "a phone's crafted name is text too" "$offered" $'$(touch pwned)\tMTP device 2'
assert_contains "control characters in a phone's name become spaces" "$offered" $'Evil ]0;x Phone\tMTP device 3'
assert_not_contains "no escape sequence reaches the menu" "$offered" $'\033'
assert_contains "the user is told to allow access" "$OUTPUT" "DRYRUN: notify-send -a haseen -- Allow file access on the phone"
assert_contains "the mountpoint is made" "$OUTPUT" "DRYRUN: mkdir -p -- $HOME/phone"
assert_contains "simple-mtpfs mounts the phone there" "$OUTPUT" "DRYRUN: simple-mtpfs --device 1 $HOME/phone"
assert_dry_pure "phone dry run" "$OUTPUT"
assert_not_pwned "phone listing"
printf 'simple-mtpfs %s fuse.simple-mtpfs rw 0 0\n' "${HOME// /\\040}/phone" >"$HASEEN_SYSROOT/proc/self/mounts"
in_cwd haseen-drive-mount --dry-run
assert_contains "a second phone gets its own mountpoint" "$OUTPUT" "DRYRUN: simple-mtpfs --device 1 $HOME/phone-1"

# --- unmount -----------------------------------------------------------------------
drive_sandbox drive-unmount lsblk-mounted.json
printf 'simple-mtpfs %s fuse.simple-mtpfs rw 0 0\n' '/run/media/alice/my\040phone' >"$HASEEN_SYSROOT/proc/self/mounts"
export PICK=/dev/sdd1
in_cwd haseen-drive-unmount --dry-run
assert_status "unmount dry run" 0 "$STATUS"
assert_dry_pure "unmount dry run" "$OUTPUT"
offered="$(cat "$PICKER_IN")"
assert_contains "a mounted USB stick is offered" "$offered" $'STICK\t/dev/sdd1 · 14.9G · vfat'
assert_contains "the crafted label is offered as text" "$offered" $'$(touch pwned)\t/dev/sdb1'
assert_contains "the unlocked vault's mapping is offered" "$offered" $'vault\t/dev/mapper/luks-0b1c'
assert_contains "an internal disk udisks mounted is offered" "$offered" $'spare\t/dev/nvme0n1p3'
assert_contains "the phone is offered by its mountpoint, unescaped" "$offered" $'Phone\t/run/media/alice/my phone'
assert_not_contains "the root filesystem is not offered" "$offered" nvme0n1p2
assert_not_contains "/boot is not offered" "$offered" nvme0n1p1
assert_not_contains "the eMMC's /boot and / are not offered" "$offered" mmcblk0
assert_not_contains "a USB disk's / is not offered" "$offered" /dev/sdf2
assert_not_contains "a USB disk's /boot/efi is not offered" "$offered" /dev/sdf1
assert_not_contains "swap is not offered" "$offered" /dev/sdg2
assert_contains "a bind-mounted stick shows its udisks mountpoint" "$offered" $'BIND\t/dev/sdh1'
assert_eq "nine rows: eight drives and a phone" 9 "$(wc -l <"$PICKER_IN")"
assert_contains "the stick is unmounted" "$OUTPUT" "DRYRUN: udisksctl unmount -b /dev/sdd1"
assert_contains "its disk, empty now, is powered off" "$OUTPUT" "DRYRUN: udisksctl power-off -b /dev/sdd"
assert_contains "the notification says it can go" "$OUTPUT" "DRYRUN: notify-send -a haseen -- Safe to remove /dev/sdd1"
assert_not_pwned "unmount listing"

capture haseen-drive-unmount /dev/sdd1 --keep-power --dry-run
assert_not_contains "--keep-power keeps it on" "$OUTPUT" "power-off"
assert_contains "and says unmounted" "$OUTPUT" "Drive unmounted /dev/sdd1"

export PICK=/dev/sdb1
in_cwd haseen-drive-unmount --dry-run
assert_contains "the crafted row unmounts /dev/sdb1" "$OUTPUT" "DRYRUN: udisksctl unmount -b /dev/sdb1"
assert_not_contains "its sister partition is still mounted: no power-off" "$OUTPUT" "power-off"
assert_contains "and the reason is said" "$OUTPUT" "/dev/sdb is still in use"
assert_not_pwned "unmount of the crafted row"

# Power-off never pulls a disk that still holds /, swap or a second mount.
for case in "/dev/sdf3:/ on the same USB disk" "/dev/sdg1:swap on the same USB disk" "/dev/sdh1:a bind mount of the same partition"; do
    capture haseen-drive-unmount "${case%%:*}" --dry-run
    assert_contains "${case#*:}: unmounted" "$OUTPUT" "DRYRUN: udisksctl unmount -b ${case%%:*}"
    assert_not_contains "${case#*:}: never powered off" "$OUTPUT" "power-off"
    assert_contains "${case#*:}: because the disk is in use" "$OUTPUT" "${case:0:8} is still in use"
done

export PICK=/dev/mapper/luks-0b1c
capture haseen-drive-unmount --dry-run
assert_contains "the vault is unmounted" "$OUTPUT" "DRYRUN: udisksctl unmount -b /dev/mapper/luks-0b1c"
assert_contains "and locked again" "$OUTPUT" "DRYRUN: udisksctl lock -b /dev/sdc1"
assert_contains "then its USB disk is powered off" "$OUTPUT" "DRYRUN: udisksctl power-off -b /dev/sdc"
lock_line="$(grep -n 'udisksctl lock' <<<"$OUTPUT" | cut -d: -f1)"
off_line="$(grep -n 'power-off' <<<"$OUTPUT" | cut -d: -f1)"
assert_eq "lock before power-off" true "$( ((lock_line < off_line)) && echo true || echo false)"

capture haseen-drive-unmount /dev/nvme0n1p3 --dry-run
assert_contains "an internal disk is unmounted" "$OUTPUT" "DRYRUN: udisksctl unmount -b /dev/nvme0n1p3"
assert_not_contains "but never powered off" "$OUTPUT" "power-off"

capture haseen-drive-unmount "/run/media/alice/my phone" --dry-run
assert_contains "the phone is unmounted with fusermount" "$OUTPUT" "DRYRUN: fusermount -u /run/media/alice/my phone"

capture haseen-drive-unmount /dev/nvme0n1p2 --dry-run
assert_status "the root filesystem is refused" 1 "$STATUS"

# A real run, in order: unmount, lock, power off, one notification; the
# power-off is decided from lsblk read after the lock.
unset PICK
export LSBLK_AFTER="$FIX/lsblk-after.json"
capture haseen-drive-unmount /dev/mapper/luks-0b1c
assert_status "unmount" 0 "$STATUS"
assert_eq "udisks calls in order" \
    "udisksctl unmount -b /dev/mapper/luks-0b1c|udisksctl lock -b /dev/sdc1|udisksctl power-off -b /dev/sdc" \
    "$(grep '^udisksctl' "$LOG" | paste -sd'|')"
assert_contains "one notification: safe to remove, locked" "$(cat "$LOG")" "[--] [Safe to remove] [/dev/sdc1, locked again]"

# After the unmount lsblk still shows the swap on sdg: it stays on.
rm -f "$UNMOUNTED"
: >"$LOG"
capture haseen-drive-unmount /dev/sdg1
assert_status "unmount beside swap" 0 "$STATUS"
assert_not_contains "a real run reads the swap afresh and keeps power" "$(cat "$LOG")" "power-off"
assert_contains "and says unmounted, not safe to remove" "$(cat "$LOG")" "[--] [Drive unmounted] [/dev/sdg1]"
rm -f "$UNMOUNTED"

: >"$LOG"
export UDISKS_FAIL="target is busy"
capture haseen-drive-unmount /dev/sdd1
assert_status "a busy drive fails" 1 "$STATUS"
assert_not_contains "nothing is powered off after a failed unmount" "$(cat "$LOG")" "power-off"
assert_contains "the failure is a critical notification" "$(cat "$LOG")" "[--] [Could not unmount the drive] [/dev/sdd1: Error: target is busy]"
unset UDISKS_FAIL

drive_sandbox drive-unmount-none lsblk-unmounted.json
capture haseen-drive-unmount --dry-run
assert_status "nothing mounted is not an error" 0 "$STATUS"
assert_contains "and says so" "$OUTPUT" "Nothing to unmount."

# --- menu --------------------------------------------------------------------------
menu="$HASEEN_PATH/default/menu.jsonc"
assert_contains "the menu mounts" "$(grep -F '"trigger.hardware.mount"' "$menu")" '"action":"haseen drive mount"'
assert_contains "the menu unmounts" "$(grep -F '"trigger.hardware.unmount"' "$menu")" '"action":"haseen drive unmount"'
row="$(grep -F '"trigger.toggle.automount"' "$menu")"
assert_contains "the menu toggles automount" "$row" '"action":"haseen toggle automount"'
assert_contains "the row is checked from the status" "$row" '"checked":"[[ \"$(haseen toggle automount status)\" == on ]]"'
assert_eq "the row's label is translated" "Automount Drives|تركيب الأقراص تلقائيًا" \
    "$(jq -r '."trigger.toggle.automount".label' "$HASEEN_PATH/i18n/en/menu.json" "$HASEEN_PATH/i18n/ar/menu.json" | paste -sd'|')"

# --- automount toggle (plan 261) ----------------------------------------------------
drive_sandbox drive-automount lsblk-mounted.json
wants="$XDG_CONFIG_HOME/systemd/user/graphical-session.target.wants"
stub systemctl 'echo "systemctl $*" >>"$LOG"; [ -z "$SYSTEMCTL_FAIL" ] || { echo "$SYSTEMCTL_FAIL" >&2; exit 1; }'
stub sudo 'echo "sudo $*" >>"$LOG"'
unset SYSTEMCTL_FAIL
capture haseen-toggle-automount status
assert_eq "automount is off by default" off "$OUTPUT"
capture haseen-toggle-automount on --dry-run
assert_status "automount on, dry run" 0 "$STATUS"
assert_dry_pure "automount on" "$OUTPUT"
assert_contains "udiskie is installed when missing" "$OUTPUT" "DRYRUN: sudo pacman -S --needed udiskie"
assert_contains "the unit is enabled" "$OUTPUT" "DRYRUN: systemctl --user enable --now haseen-automount.service"
capture haseen-toggle-automount on --dry-run --yes
assert_contains "--yes installs without asking" "$OUTPUT" "DRYRUN: sudo pacman -S --needed --noconfirm udiskie"
capture haseen-toggle-automount off --dry-run
assert_not_contains "off installs nothing" "$OUTPUT" pacman
assert_contains "off disables the unit" "$OUTPUT" "DRYRUN: systemctl --user disable --now haseen-automount.service"
assert_eq "a dry run changes nothing" "" "$(cat "$LOG")"

# A real run, through the stubs: pacman via sudo, then the unit, then one
# notification. HASEEN_INLINE keeps it in this "terminal".
HASEEN_INLINE=1 capture haseen-toggle-automount on --yes
assert_status "automount on" 0 "$STATUS"
assert_eq "udiskie, then the unit, then the notice" \
    "sudo pacman -S --needed --noconfirm udiskie|systemctl --user enable --now haseen-automount.service|notify-send [-a] [haseen] [-u] [low] [--] [Automount on]" \
    "$(paste -sd'|' "$LOG")"
assert_contains "and says so" "$OUTPUT" "Automount on"

: >"$LOG"
HASEEN_NO_NOTIFY=1 capture haseen-toggle-automount off
assert_status "automount off, no notice" 0 "$STATUS"
assert_eq "HASEEN_NO_NOTIFY=1: only the unit is touched" \
    "systemctl --user disable --now haseen-automount.service" "$(cat "$LOG")"

: >"$LOG"
export SYSTEMCTL_FAIL="--help: Unit haseen-automount.service not found."
capture haseen-toggle-automount off
assert_status "a failed systemctl fails" 1 "$STATUS"
assert_contains "systemctl's words follow --, never read as options" "$(cat "$LOG")" \
    "[-u] [critical] [--] [Automount not changed] [--help: Unit haseen-automount.service not found.]"
: >"$LOG"
HASEEN_NO_NOTIFY=1 capture haseen-toggle-automount off
assert_status "it fails with HASEEN_NO_NOTIFY=1 too" 1 "$STATUS"
assert_not_contains "but sends nothing" "$(cat "$LOG")" notify-send
unset SYSTEMCTL_FAIL

mkdir -p "$HASEEN_SYSROOT/var/lib/pacman/local/udiskie-2.8.2-1"
capture haseen-toggle-automount --dry-run
assert_not_contains "an installed udiskie is not installed again" "$OUTPUT" pacman
assert_contains "toggling from off enables" "$OUTPUT" "DRYRUN: systemctl --user enable --now haseen-automount.service"
mkdir -p "$wants" && ln -s /dev/null "$wants/haseen-automount.service"
capture haseen-toggle-automount status
assert_eq "the enable link is the state" on "$OUTPUT"
capture haseen-toggle-automount --dry-run
assert_contains "toggling from on disables the unit" "$OUTPUT" "DRYRUN: systemctl --user disable --now haseen-automount.service"
capture haseen-toggle-automount sideways
assert_status "an unknown action is a usage error" 2 "$STATUS"

unit="$(cat "$HASEEN_PATH/systemd/user/haseen-automount.service")"
assert_contains "udiskie runs with no tray icon and no notifications" "$unit" "ExecStart=udiskie --automount --no-notify --no-tray"
assert_contains "it runs in the graphical apps' slice" "$unit" "Slice=app-graphical.slice"
assert_contains "it lives with the graphical session" "$unit" "WantedBy=graphical-session.target"

# Hand-off: what udiskie mounted under /run/media is the unmount picker's,
# with the same power-off check.
capture haseen-drive-unmount /dev/sdd1 --dry-run
assert_contains "a stick udiskie mounted is unmounted by the picker" "$OUTPUT" "DRYRUN: udisksctl unmount -b /dev/sdd1"
assert_contains "and powered off once nothing on it is in use" "$OUTPUT" "DRYRUN: udisksctl power-off -b /dev/sdd"
capture haseen-drive-unmount /dev/sdg1 --dry-run
assert_not_contains "never while swap on the disk is in use" "$OUTPUT" "power-off"
