# Plan 256: Removable drives: mount and unmount pickers

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. Two new commands that run only when chosen (menu rows, no
  key). udisks mounts through polkit; no `sudo` is added. Power-off, the
  one step that could hurt, runs only for a USB disk with nothing left in
  use on it.
- **Depends on**: 068 (the menu tree), 109 (notification language)
- **Category**: waydots fold, new commands
- **Planned at**: 2026-12-09, owner decision (below)
- **State**: DONE 2026-12-09 (branch `drive-mount`)

## Decision (owner, 2026-12-09)

The owner retires the private dotfiles repo (waydots):

> evaluate and take the best of the waydots and bake it inside haseen and
> tell me which is private not to be exposed and then we drop waydots for
> haseen

In the second wave the coordinator asked, through the ask dialog, "Which new
commands should I build?" The owner picked "Drive mount pickers; Flathub
search picker; Archiver (not Blackout)". This plan is the first. An
automount toggle (udiskie) was in the first draft; review dropped it, since
the owner picked the pickers only (see Not done).

## What waydots had

`.config/hypr/scripts/mounter` and `unmounter` on the waydots `haseen`
branch (commit 12d804a of that repo, read with `git --git-dir=… show`):

- mounter lists every unmounted partition with a filesystem (line 36, any
  disk, internal ones too), every LUKS container with no unlocked child
  (lines 32-34) and, when `simple-mtpfs` is installed, phones from
  `simple-mtpfs -l` (lines 44-45). It parses `lsblk -J` with jq and `@tsv`
  so a label cannot inject a row (lines 26-28, 40). A plain partition goes
  to `udisksctl mount -b` (line 56); a LUKS container is unlocked with
  `udisksctl unlock -b` in Omarchy's floating terminal, then its `crypt`
  child is mounted (lines 19-21, 66-67); a phone is mounted with
  `simple-mtpfs --device N ~/phone` (line 72).
- unmounter lists `part`/`crypt` devices mounted under `/run/media`,
  `/media` or `/mnt` (line 9) and simple-mtpfs mounts from `/etc/mtab`
  (line 10); it runs `udisksctl unmount -b` (line 20), locks the parent of a
  `/dev/mapper` device (lines 23-25), and `fusermount -u` for a phone
  (line 18).

**Licence.** Neither file carries a licence or authorship line. Their
names, the `unopenedluks`/`normalparts`/`alldrives`/`phones` variables and
the `simple-mtpfs -l | sed 's/^/📱 /'` phone row follow Luke Smith's voidrice
`mounter`/`unmounter`, which are GPL-3.0. haseen is MIT, so nothing was
copied: both commands are written anew from the behaviour above, and their
headers say so. No `NOTICE.md` row, since no code was adapted.

## What changes

- **`bin/haseen-drive-mount`** (`haseen drive mount [device]`). Lists the
  unmounted *removable* drives: a device counts when it or a parent is
  removable, hot-pluggable or on a USB, MMC or FireWire (`sbp`, `ieee1394`)
  bus (`share/haseen/lib/drives.sh` `drive_rows`), has no mountpoint at all
  (`MOUNTPOINTS`, so a second or bind mount counts), and is not named by
  `/etc/fstab` (`drive_in_fstab`, read through `sysroot_path`: the device
  path, `UUID=` case-insensitively, `PARTUUID=`, `LABEL=` with fstab's
  `\040` escapes undone, and the `/dev/disk/by-uuid|by-partuuid|by-label`
  links). lsblk reports `TRAN=mmc` for every `mmcblk*`, internal eMMC
  included, so the fstab check is what keeps an eMMC's own partitions out.
  Internal partitions are no longer offered (waydots line 36 offered them).
  Swap, RAID/LVM members and BitLocker are not offered. The picker is
  `haseen menu select` with "glyph<TAB>label<TAB>detail" rows; the detail
  is `DEV · SIZE · FSTYPE`, written by haseen and unique, and the answer is
  matched by it, never by the label a drive brings. The prompt is "Drive to
  mount".
  - Plain filesystems: `udisksctl mount -b DEV` (mounts under
    `/run/media/$USER` through polkit, no root).
  - LUKS: from the menu (no TTY) it runs
    `haseen config terminal -- haseen-drive-mount --unlock DEV`; in that
    floating terminal `udisksctl unlock -b DEV` asks for the passphrase,
    and the unlocked mapping (the `crypt` row whose parent is DEV) is
    mounted. From a terminal it unlocks in place. `--unlock` accepts only a
    container the picker would list (locked, removable, not in fstab).
  - Phones: listed only when `simple-mtpfs` is on PATH (it is in
    Chaotic-AUR, `pacman -Si simple-mtpfs`: chaotic-aur 0.4.0-1.2; haseen
    does not install it). A phone's name comes from the phone, so control
    characters become spaces before it reaches the menu. Mounted at
    `~/phone`, or `~/phone-N` when that is taken, after a notification to
    allow file access on the phone.
  - A device argument skips the picker and must be on the list.
- **`bin/haseen-drive-unmount`** (`haseen drive unmount [device |
  phone-mountpoint]`). Lists only udisks's own mounts, a device with a
  mountpoint under `/run/media` or `/media`, and the `fuse.simple-mtpfs`
  mounts from `/proc/self/mounts` (read through `sysroot_path`, octal
  escapes undone). `/`, `/boot`, `/boot/efi`, swap and fstab mounts are
  never offered, on a USB disk or an eMMC either (waydots line 9 also
  listed `/mnt`). The prompt is "Drive to unmount". Then:
  - `udisksctl unmount -b DEV`; a phone `fusermount -u` (`fusermount3`
    where only that exists).
  - An unlocked mapping's container is locked again: `udisksctl lock -b
    PARENT`.
  - **Power-off, justified and guarded.** A file manager's "safely remove"
    powers the disk off, so the kernel flushes and spins it down and the
    notification can honestly say "Safe to remove". It runs only for a USB
    disk, and only when `drive_disk_busy` finds nothing on it in use in
    lsblk read *after* the unmount and lock: no mountpoint of any kind (`/`,
    `[SWAP]`, a bind or second mount, counted from `MOUNTPOINTS`), and no
    holder other than a disk, partition or rom (an unlocked mapping, LVM,
    RAID). A dry run changed nothing, so it discounts one mount of the
    device it would unmount, and the mapping it would lock. `--keep-power`
    skips it; it never follows a failed unmount. When it does not happen
    the command says why ("still in use").
- **Every action goes through `run`** (directly or through
  `drive_attempt`, which keeps the output for a failure notification), so
  `--dry-run` prints the whole plan, notifications included.
- **Notifications**: `notify-send -a haseen -- HEADLINE BODY`, the
  convention in every capture command, with `--` so a body taken from a
  tool's output or a drive is never read as an option; critical urgency
  and udisks' own reason on a failure; texts go through `i18n` and have
  Arabic translations (`share/haseen/i18n/ar/notify.json`).
- **Menu**: Trigger › Hardware gains Mount Drive and Unmount Drive
  (`share/haseen/default/menu.jsonc`, beside the other hardware rows). No
  keybind.
- The end-user skill names the commands.

## Tests

`tests/test-drive-mount.sh` (new): stub `lsblk` answering from
`tests/fixtures/drive-mount/lsblk-{unmounted,mounted}.json` (and
`lsblk-after.json` once the udisksctl stub has unmounted something, for
the fresh read before power-off), the fixture `/etc/fstab`, stub
`udisksctl`, `simple-mtpfs`, `fusermount`, `notify-send` and the menu
picker. `lsblk-unmounted.json` uses lsblk's older single `mountpoint`
field, `lsblk-mounted.json` the `mountpoints` array, so both shapes are
read. The fixtures carry labels `$(touch pwned)`, backticks, `;touch`, a
tab and a newline, and phones named `$(touch pwned)` and with an escape
sequence; every scenario runs in a scratch directory and asserts it stays
empty. Covered: what is offered (USB partitions, a locked USB container, an
SD card on an `mmc` bus with util-linux's old `"0"` flags; not internal
partitions or containers, swap, the open system container, a USB disk's or
an eMMC's fstab partitions by UUID, LABEL, by-partuuid and PARTUUID, an
eMMC's `/boot`; no phone without simple-mtpfs), the dry-run plan for a USB
partition, LUKS from the menu and `--unlock` (refused for a plain, open or
internal container), a phone (and a second one), a real mount and a
refused one, Escape; what unmount offers (udisks mounts only: not `/`,
`/boot`, `/boot/efi` or swap on a USB disk or an eMMC), power-off for an
emptied stick, none beside a mounted sister partition, `/` on the same USB
disk, swap on it or a bind mount, `--keep-power`, an internal disk (never
powered off), the vault in a real run (unmount, lock, power-off in that
order, decided from the fresh read), a real run beside swap (no power-off),
a phone, a failed unmount (no power-off); the menu rows.

The tests call `haseen-drive-mount` directly, not through the `haseen`
router: the router puts its own `bin/` first on PATH (`bin/haseen:22`),
which would hide the stub picker.

Results: see the PR body for the exact counts.

## Not done

- **Automount through udiskie** (`udiskie --automount --no-tray` as a user
  unit behind a `haseen toggle automount`, off by default). The owner
  picked "Drive mount pickers" only; automount is offered to the owner as
  a follow-up and is not built here (review of PR #216, round 1).

## Rejected

- **Keeping internal partitions in the mount list** (waydots line 36). A
  picker that offers the other OS's partitions next to a USB stick invites
  mistakes; `haseen drive mount /dev/nvme0n1p3` is refused for the same
  reason, and udisksctl remains for anything else.
- **Listing every mounted removable device for unmount**, or `/mnt` mounts
  (waydots line 9): a USB disk's `/` or `/boot/efi` and fstab mounts are
  the system's, not udisks's.
- **Powering off when only the chosen device's own row is clear**, or from
  the lsblk snapshot taken before the unmount: `/` or swap on a sibling
  partition, a bind mount and a lock that failed would all be missed.
- **`udisksctl mount --no-user-interaction` first, then again with**
  (waydots line 56): one call lets polkit ask when it must; the double call
  only doubles a failure's latency.
- **Installing simple-mtpfs** (Chaotic-AUR) or another MTP tool: phones
  stay opt-in, as in waydots.
- **Porting the voidrice-shaped script text** with its emoji row prefixes
  and prompts: GPL-3.0 shape, and haseen's picker has glyph and detail
  columns.
- **Changing `omarchy-drive-unlock`'s refusal** to name the new command:
  out of this task's scope; it still names `udisksctl unlock`.
