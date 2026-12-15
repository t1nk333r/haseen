# Plan 302: Reboot into… in the session menu

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: MEDIUM. It writes firmware state (EFI `BootNext`) and logind's
  one-shot flags, and reboots. Each write is for the next boot only, the
  boot order is never touched, and a reboot that does not start clears
  what was set.
- **Depends on**: 029 (EFI entries, `haseen boot list`, the session panel's
  boot rows), 197 (the session panel runs `haseen system`), 068 (the menu's
  System rows)
- **Category**: desktop, system
- **Planned at**: 2026-12-16, owner request ("This week" lane), on by default
  as the owner approved
- **State**: DONE 2026-12-16 (`tests/test-boot-into.sh` 64/64,
  `tests/test-session-panel.sh` 29/29; a live reboot is an owner check)

## Problem

The session panel offered one row per other EFI entry (plan 029), so
Windows could start once. Firmware setup, and the boot loader's own entries
(another kernel, a Limine entry), needed the firmware's key at the right
moment. Plan 029's rows also left `BootNext` set when the reboot that
followed did not start: `pkexec haseen-boot-next … && haseen system reboot`
(`share/haseen/shell/plugins/haseen.session/Panel.qml` before this plan)
had no path back, so a later, ordinary reboot started Windows.

## Research: one-shot boots per loader

- **Firmware setup.** UEFI's `OsIndicationsSupported` bit 0
  (`EFI_OS_INDICATIONS_BOOT_TO_FW_UI`) says the firmware can do it;
  `systemctl reboot --firmware-setup` asks logind to set `OsIndications`,
  which polkit allows an active session
  (`/usr/share/polkit-1/actions/org.freedesktop.login1.policy`,
  `set-reboot-to-firmware-setup`, `allow_active` yes). luna reports
  `Boot into FW: supported` in `bootctl status`, and the variable reads
  `1f` in its first byte.
- **EFI entries.** `efibootmgr --bootnext XXXX`, as root. The firmware
  consumes `BootNext` on the next boot (plan 029). Nothing in logind sets it,
  so this one step needs root.
- **systemd-boot.** It implements the Boot Loader Interface's
  `LoaderEntryOneShot`; `systemctl reboot --boot-loader-entry=ID` sets it
  through logind (`set-reboot-to-boot-loader-entry`, `allow_active` yes).
  `bootctl list --json=short` lists the entries with `id`, `showTitle` and
  `isReported` (the field names checked in systemd 262's
  `libsystemd-shared`), but only where it can read the ESP, which a user
  cannot on luna (`Failed to open '/boot/loader/loader.conf': Permission
  denied`).
- **Limine.** It implements the same interface. Evidence on luna (Limine
  12.11.3):
  - `bootctl status` lists, under "Current Boot Loader", `✓ One-shot entry
    control` and `✓ Default entry control`;
  - `LoaderFeatures-4a67b082-…` reads `0f 20 …`: bit 3 of the first byte is
    systemd's `EFI_LOADER_FEATURE_ENTRY_ONESHOT`;
  - `strings -el /usr/share/limine/BOOTX64.EFI` contains
    `LoaderEntryOneShot`, `LoaderEntries`, `LoaderEntrySelected`;
  - `/usr/share/doc/limine/CONFIG.md:120-123`: "On UEFI, a Boot Loader
    Interface `LoaderEntryOneShot` request takes precedence over this option
    [`default_entry`]";
  - Limine publishes its entries in `LoaderEntries` (UTF-16LE, NUL
    separated), readable by any user: `CachyOS.linux`,
    `CachyOS.linux-cachyos`, and limine-snapper-sync's
    `CachyOS.Snapshots.42-----2026-12-11-06-09-01.linux` and so on.

  So Limine needs no config edit: logind's one-shot works as it does for
  systemd-boot. A Limine without the feature bit (older ones) gets no entries
  of its own; its whole boot manager stays reachable as an EFI entry, and
  `haseen boot into --list` says so. Recorded limitation: Limine's ids are
  its menu paths joined with dots, so the list shows them as they are
  (`CachyOS.linux-cachyos-lts`); it publishes no titles.

## Decision

1. **`haseen boot into`** (`bin/haseen-boot-into`), in the existing `boot`
   group beside `boot list` and `boot next`:
   - `--list` (the default), `--list --all`, `--json`, `--available`, or an
     entry: `firmware`, `efi:XXXX`, `loader:ID`, a bare `XXXX`, or a label;
     `--label TEXT` refuses an entry whose label changed.
   - The list: firmware setup where `OsIndicationsSupported` has bit 0; the
     active EFI entries but the running one (from `haseen boot list`);
     the loader's entries where `LoaderFeatures` has bit 3, from `bootctl
     list` where it reads the ESP and from `LoaderEntries` otherwise, never
     the selected one nor systemd-boot's own items (`auto-reboot*`,
     `auto-poweroff`, `auto-efi-*`).
   - Firmware slots ("USB", "Setup", "UEFI: USB …"; plan 029's rule, now
     case-blind and past a "UEFI: " prefix) and limine-snapper-sync's
     snapshots are marked, and left out unless `--all`.
   - Reboot: `pkexec efibootmgr --bootnext XXXX` (`run_polkit`) for an EFI
     entry, then `haseen system reboot`, which now passes
     `--firmware-setup` or `--boot-loader-entry=ID` on to `systemctl reboot`
     (`bin/haseen-system`), so the apps still close first and the boot
     splash is brought up to date.
   - When the reboot does not start (a canceled polkit prompt, an
     inhibitor, a failure, a signal while it starts), what was set is
     cleared: `pkexec efibootmgr --delete-bootnext`, or logind's
     `SetRebootToBootLoaderEntry ""` / `SetRebootToFirmwareSetup false`. A
     system already `stopping` keeps it. logind's `CanReboot` answering `no`
     or `na` refuses before anything is set. Failures are notified, since the
     panel and the menu have no terminal.
   - `--dry-run` prints each command, the undo included.
2. **Session panel.** A "Reboot into…" row after Reboot, shown only where
   the list has an entry, opens a second page: Back, then each entry. An
   entry always asks again ("Reboot into kali? Press again"), whatever
   `settings.confirm` says; Escape or Back returns. Plan 029's pinned rows
   stay as `settings.bootEntries` sets them and run `haseen boot into` too,
   so they also clear a stale `BootNext`.
3. **Menu.** System › Reboot Into… (`system.reboot-into`), guarded by
   `haseen boot into --available`, filled by the `reboot-into` provider: one
   submenu per entry, titled "Reboot into X?", whose one row "Reboot into X
   now" runs `haseen boot into ID --label LABEL --yes`. Entering the submenu
   is the confirmation; Escape backs out.
4. On by default (owner, 2026-12-16), recorded in `AGENTS.md`.

## Rejected

- **A Limine config one-shot** (writing `default_entry` to `limine.conf`
  and restoring it after boot): a root write to the ESP, it breaks the
  config hash `haseen secureboot` enrolls (plan 002), and a failed boot
  leaves it in place. The EFI variable does the same with none of that.
- **Running all of `haseen boot into` under pkexec**, as plan 029 ran
  `haseen-boot-next`: logind's one-shots must be set by the session, and
  `haseen system reboot` closes the user's apps. Only the `efibootmgr`
  write is root's.
- **`sudo`** for the EFI write: the panel and the menu have no terminal;
  `run_polkit` is `common.sh`'s helper for that.
- **Moving the pinned rows into the page** (`bootEntries: auto` meaning
  none): it would change plan 029's default, which the owner uses for
  Windows; the rows are one press shorter. They stay, and run the new
  command.
- **Snapshots in the panel and the menu**: luna has over forty; they stay
  behind `--list --all` and a typed id.
- **A `haseen session reboot-into` group**: the `boot` group already holds
  `list` and `next`.

## Verification

- `tests/test-boot-into.sh` (64): Limine's variables with and without the
  one-shot bit, systemd-boot through a `bootctl list` fixture, the
  efibootmgr fixture's running, inactive and removable entries, each kind's
  dry-run commands, label and renumbering refusals, the canceled reboot
  clearing `BootNext` and both logind one-shots, a stopping system keeping
  it, `CanReboot: no` writing nothing, a started reboot keeping it, a
  non-UEFI system and one with nothing but noise hidden, and the menu
  provider's rows in the real engine.
- `tests/test-session-panel.sh` (29): the row's place, its page, the armed
  entry with confirm off, Back, and the argv the panel launches.
