# Plan 203: Omarchy 4.6's packages made safe on a haseen machine

## Status

- **Priority**: P1
- **Effort**: S
- **Risk**: LOW. Three files go into `/etc` on every machine the base layer
  (or the migration) reaches: a `/dev/null` link that disables one of
  Omarchy 4.6's pacman hooks, which no installed package ships yet; a
  PreTransaction pacman hook that puts that link back before any Omarchy
  transaction; and a mkinitcpio drop-in that changes HOOKS only when they
  name `omarchy-splash`, which no installed package does yet. None touches
  a user's file. On a machine with Omarchy's packages, `haseen update`
  writes them before `pacman -Syu` and does not run pacman when it cannot.
  The doctor and `haseen layer status base` fail on an Omarchy machine
  until they are in place.
- **Depends on**: 101 (the migration seal, the pacman hook, the splash
  guard), 104 (the boot drop-ins), 110 (haseen's Plymouth splash), 002 (the
  Secure Boot hook)
- **Category**: Omarchy compatibility, boot, packages
- **Planned at**: 2026-12-01, owner decision (below)
- **State**: DONE 2026-12-02 (branch `omarchy46/package-safety`, pull
  request #162, revised after review, see Review;
  `tests/test-omarchy46-guard.sh` 111/111, `tests/run.sh --affected origin/main`
  5660/5661 over 39 tests, the one failure the worktree's socket path; rechecking against 4.6's published PKGBUILD is an owner step)

## Decision (owner, 2026-12-01)

The owner wrote "Omarchy 4.6" and read a survey of v4.6.0-rc2. Asked "Which
parts of Omarchy 4.6 should haseen take on?", the owner chose
**"Compatibility (Recommended)"**, "Desktop features" and "Agents / local
models". Not chosen: **"System tuning"** (keeping things off swap, Btrfs
mount options, shader caches, ntsync, rtkit, boot not waiting on the
network). Asked "Start now from rc2, or wait for 4.6.0 final?", the owner
chose **"Start now on rc2 (Recommended)"**.

This plan is the compatibility part for Omarchy's own packages. As with 4.5
(plan 101), the packages' tuning files (sysctl, memory slices, journald and
the like) stay as Omarchy ships them, unless one breaks something haseen
owns.

## Problem

IO has Omarchy's `omarchy` and `omarchy-settings` installed (4.5.0-3). The
`[omarchy]` stable repository is on 4.5.0-3 and omarchy-pkgs master
(40bdaf84) still pins v4.5.0, so 4.6 has not reached anyone yet; haseen must
be safe before it does. Every citation of Omarchy below is
`path@v4.6.0-rc2` (c3bc97e5) unless it names another tag; omarchy-pkgs is
cited at 40bdaf84 as `pkgs:path`.

1. **The seal still holds.** `bin/omarchy-migrate:47-56` keeps 4.5's rule (a
   script is pending while no regular file of its name is in the ledger).
   New: exit 75 defers a migration and stops the queue (`:95-106`), which a
   sealed migration never reaches. 4.6 ships 394 migrations (`git ls-tree`
   on the tag; 4.5.0 had 218: 179 added, `migrations/1787666837.sh`,
   `migrations/1791265613.sh` and `migrations/1793512402.sh` removed). `bin/omarchy-update` adds `omarchy-done mark
   first-update` (`:127`) and `omarchy-restart-browser --quiet` (`:145`) and
   still runs migrations only through `omarchy-migrate` (`:119`). No new path
   runs migrations outside the ledger.

2. **A rebuild hook behind haseen's back.** The `omarchy` package installs
   `default/libalpm/hooks/91-omarchy-initcpio-rebuild.hook` into
   `/usr/share/libalpm/hooks/` wherever the source has it
   (`pkgs:pkgbuilds/omarchy/PKGBUILD:184-186`). It fires PostTransaction on
   every install or upgrade of `omarchy-settings` (`:1-12` of the hook) and
   runs `/usr/bin/omarchy-boot-sync-initcpio --pacman-hook`. That script
   (`bin/omarchy-boot-sync-initcpio:31-74,114-132`) hashes Omarchy's initcpio
   hooks, its splash files and *every* `/etc/mkinitcpio.conf.d/*.conf`,
   haseen's own drop-ins included, and calls `omarchy-boot-rebuild` when the
   hash differs from `/var/lib/omarchy/initcpio.sha256`, the first run
   included, when no state exists. It stops only when
   `omarchy-boot-backend --managed` names no loader or no kernel is
   installed (`:76-92,115`). On a Limine machine
   `bin/omarchy-boot-backend:36-47` prints `limine` (it finds
   `limine-entry-tool`), and `bin/omarchy-boot-rebuild:159-161` runs
   `limine-mkinitcpio`, which rebuilds every initramfs and rewrites
   `/boot/limine.conf`'s entries.

   haseen's Secure Boot hook re-enrolls Limine's config only when its
   triggers match (`share/haseen/layers/secureboot/files/zz-haseen-secureboot.hook:18-22,29-35`:
   the packages limine, limine-mkinitcpio-hook, linux*, systemd, mkinitcpio,
   or files under `boot/`, `efi/`, `usr/lib/initcpio/`, …). An
   omarchy-settings-only transaction matches none. In 4.6, omarchy-settings
   even moves its initcpio hooks to `/etc/initcpio/` precisely so that
   `usr/lib/initcpio/*` triggers stop firing
   (`pkgs:pkgbuilds/omarchy-settings/PKGBUILD:224-240`). So the first 4.6
   omarchy-settings transaction on a Secure Boot machine would leave a
   `limine.conf` whose enrolled hash no longer matches, the class of problem
   plan 101 fixed for 4.5's migrations. The test runs Omarchy's own script
   against the fixture root with stand-ins for its backend and rebuild
   commands (its `OMARCHY_INITCPIO_*` variables): it rebuilds on the first
   run, not on the second, and again once haseen adds a drop-in.

   Which `omarchy-boot-*` a hook reaches: alpm-hooks(5) documents no
   environment for `Exec`, and a hook runs with pacman's. Omarchy's updater
   starts pacman as `sudo env OMARCHY_UPDATE_PACMAN=1 systemd-run --scope …
   pacman` (`bin/omarchy-update-pacman:14-25`), so PATH is whatever sudo's
   policy gives (`secure_path`, or the caller's). haseen answers neither
   `omarchy-boot-backend` nor `omarchy-boot-rebuild`
   (`share/haseen/omarchy/commands.tsv` has no row for them on
   `eaa2718e`); they are new in 4.6 (`v4.5.0.files` has only
   `bin/omarchy-boot-direct`). Even a haseen answer would shadow them only
   when pacman inherited the session's PATH, so shadowing cannot be the
   guard.

3. **omarchy-splash in plymouth's place.** 4.6's HOOKS baseline,
   `etc/mkinitcpio.conf.d/00-omarchy-hooks.conf:28-46`, names
   `omarchy-splash` where 4.5 named `plymouth` whenever `sway`,
   `seatd-launch` and `quickshell` are all on PATH, and adds
   `omarchy-snapshot-overlay omarchy-restore` in place of
   `btrfs-overlayfs`. The 4.6 `omarchy` package depends on greetd, sway,
   seatd, wlroots0.20, inotify-tools and python wherever the source has
   `default/splash` (`pkgs:pkgbuilds/omarchy/PKGBUILD:128-138`), and
   haseen's shell is Quickshell, so on IO the next initramfs would draw
   Omarchy's splash and disk prompt instead of haseen's Plymouth theme (plan
   110). The file is in `backup=` (`pkgs:pkgbuilds/omarchy-settings/PKGBUILD:336-338`),
   so an unedited copy is replaced on upgrade. haseen's own
   `haseen-plymouth.conf` is written only when plymouth is missing
   (`bin/haseen-plymouth-set:89-94`), so it is not on IO, and if it were it
   would add a second plymouth beside omarchy-splash.

   `default/libalpm/hooks/90-omarchy-boot-splash.hook:9-21` fires on every
   upgrade of `usr/bin/quickshell` (and sway, seatd, wlroots), which haseen
   machines take routinely, and runs `bin/omarchy-update-boot-splash`. That
   exits unless HOOKS names `omarchy-splash` (`:13-14`); otherwise it runs
   `omarchy-boot-rebuild` (`:16-20`), the same unenrolled rebuild as above.
   The test runs Omarchy's script against the fixture: without haseen's
   drop-in it asks the backend and rebuilds; with it, it exits 0 and calls
   neither.

4. **New `/etc` files.** omarchy-settings copies its whole `etc/` tree into
   the package (`pkgs:pkgbuilds/omarchy-settings/PKGBUILD:331`), except the
   five etc-overrides it moves aside (`:117-126,437-449`). The `etc/` lines
   of `v4.5.0.files` and `v4.6.0-rc2.files` differ by 47 additions and 4
   removals (the agent-accounts mise drop-in, `mpv.conf`, both
   `sddm.conf.d` files). Each addition is classified in Evidence, table 1.
   Only the HOOKS baseline (problem 3) conflicts with something haseen
   owns. The rest are inert on haseen, compatible with it, or tuning the
   owner did not choose.

5. **The import and the splash reset.** 4.6's `config/omarchy/shell.json`
   now starts at `"background": "none"`, and its right section adds
   `omarchy.camera` and `omarchy.mv7plus`. `bin/omarchy-bar` reads a missing
   `background` with no `transparent: false` as `none` (it was `opaque`).
   haseen's import maps `background` and an explicit `transparent` as before
   (`share/haseen/lib/omarchy-import.sh:175-185`) and reports both new ids as
   built-ins with no equivalent. omarchy-settings 4.6 still ships
   `etc/plymouth/plymouthd.conf` with `Theme=omarchy`. 4.5's scriptlet
   copies it over `/etc/plymouth/plymouthd.conf` on every upgrade
   (`pkgs:pkgbuilds/omarchy-settings/omarchy-settings.install:118`), which
   plan 101's guard already reverts (`share/haseen/lib/plymouth.sh:59`).

## Change

- `share/haseen/lib/omarchy-guard.sh`: the hook's, the PreTransaction
  hook's and the drop-in's paths, `omarchy_initcpio_override_state`
  (disabled/missing/other), `omarchy_splash_dropin_state` and
  `omarchy_pre_hook_state` (ok/stale/missing), `omarchy_guard_boot_apply`
  (a `/dev/null` link of the same name in `/etc/pacman.d/hooks`,
  alpm-hooks(5) "OVERRIDING HOOKS", the drop-in and the PreTransaction
  hook, through `run`/`run_root` in `omarchy_guard_root`, so `--dry-run`
  holds), `omarchy_guard_boot_ready`, `omarchy_guard_before_upgrade` for
  `haseen update`, and `omarchy_guard_boot_report` for the doctor. An override that is
  not haseen's link is never replaced, only reported. The drop-in template
  is also named in the plan-101 pacman hook's trust check
  (`omarchy_guard_exec_trusted`, `share/haseen/lib/omarchy-guard.sh:160-164`), which gates only that hook's
  copy. The base layer, the migration and `haseen update` copy the drop-in
  and the PreTransaction hook with a one-time `sudo install` the user
  starts, as plan 104's drop-ins are copied: the copies are root-owned and
  static, and nothing reads the tree from them later.
- `share/haseen/default/omarchy-guard/50-haseen-omarchy-pre.hook`: a
  PreTransaction hook on any install or upgrade of `omarchy` or
  `omarchy-settings`. Its `Exec` is one `/usr/bin/sh -c` line that makes
  the `/dev/null` link when nothing holds the name, and leaves a file or
  link someone else put there. It runs no haseen file, so it needs no
  trusted tree and is written like the drop-in, by a sudo run that copies
  it. It has no `AbortOnFail`. Because pacman reads its hook directories
  afresh for each phase (Review), the link it makes already disables
  Omarchy's hook after the same transaction, including the one that
  installs it, and when pacman is run directly.
- `bin/haseen-update` (`update_pacman`): before `pacman -Syu`, where
  `omarchy` or `omarchy-settings` is installed, `omarchy_guard_before_upgrade`
  writes whichever guard is missing. If one of haseen's is still missing
  afterwards, the update stops before pacman with what to run. Someone
  else's override does not stop it: the doctor reports it. This path is
  outside the plan's own files; the review asked for it.
- `share/haseen/default/omarchy-guard/zz-haseen-splash.conf`: when HOOKS is
  an array naming `omarchy-splash`, plymouth takes its place, or it is
  dropped where plymouth is already listed. A HOOKS string or any other list
  is left exactly as it is. It sorts last in `mkinitcpio.conf.d`, after
  `haseen-plymouth.conf` and every Omarchy drop-in, and is safe under
  `set -u`.
- `share/haseen/layers/base/layer.sh`: the base layer writes all three on
  every machine, so an Omarchy package that arrives later (flea,
  plan 037) meets them in its first transaction. pacman reads its hooks when
  a transaction's hooks start, so the override must already exist. A tree
  root does not own still writes them: they are copied into `/etc` by this
  sudo run, never run from the tree. `layer status` reports each one, a
  missing one being a fault only where Omarchy's packages are installed.
- `bin/haseen-omarchy-guard` (the plan 101 pacman hook's command): once
  4.6's files are on disk (`/usr/share/libalpm/hooks/91-…`,
  `/etc/initcpio/install/omarchy-splash`), it writes whichever of the link
  and the drop-in is missing. The drop-in reaches an initramfs built later
  in the same transaction, because the guard (50) sorts before the
  initramfs hooks. The override reaches only the next transaction. It does
  not copy the PreTransaction hook: that would be root copying from the
  tree later. Its own `guard_root` is gone; it uses the library's
  `omarchy_guard_root`, which was the same function.
- `share/haseen/migrations/1796155431-omarchy46-boot-guard.sh`: the same on
  a machine that already has plan 101's hook or Omarchy's packages
  (`# haseen:seal run`), the PreTransaction hook included. Someone else's
  override does not fail it at every run, but a failed write does.
- `tests/test-omarchy-guard.sh`: the doctor's passing case now needs all
  three guards. `tests/test-update-all.sh` (plan 183's) asked the host's
  pacman whether Omarchy's packages are installed and ran its seal against
  the host's `/etc`; on a laptop with Omarchy and haseen installed, the new
  step before pacman then fired. Its `pacman` stand-in now answers no for
  both packages, and its seal runs against an empty root. `tests/test-migrate.sh` and `tests/test-theme-haseen.sh` list the
  shipped `# haseen:seal run` migrations, which now include this one.

`install.sh --uninstall-tree` leaves all three files, like haseen's other
`/etc` drop-ins (`haseen-plymouth.conf`, plan 104's boot drop-ins): unlike
plan 101's hook, none runs a haseen file. Handing the boot back to Omarchy
means removing all three; removing only the link does not last, because the
PreTransaction hook puts it back.

## Rejected options

- **A PreTransaction hook that runs `haseen omarchy guard`.** The review
  suggested running an unconditional `omarchy_guard_boot_apply`. As root
  from the tree, it would need plan 101's trust check and `--uninstall-tree`
  handling, and it would do nothing where the tree fails the check. The
  link is the only thing that must exist before the transaction. The
  drop-in reaches the initramfs from the PostTransaction guard, which sorts
  before mkinitcpio, and the base layer and `haseen update` write it up
  front. So the hook makes only the link, with coreutils.
- **`AbortOnFail` on the PreTransaction hook, or a hook that exits non-zero
  when the link is missing afterwards.** Every Omarchy upgrade would then
  stop on a broken `/etc/pacman.d/hooks`. The link fails to appear only
  when that directory is unwritable to root. The doctor reports the missing
  link.
- **`haseen update` going on without the guards, with a warning.** pacman
  would then run unguarded, which is the case the review found. Stopping
  before pacman changes nothing on the machine, and the message says what
  to run.
- **`pacman -Syu --ignore omarchy-settings` until the guards are there.**
  A partial upgrade, which Arch does not support.

- **Shadowing `omarchy-boot-backend` / `omarchy-boot-rebuild` with haseen
  answers.** A hook's PATH depends on how pacman was started (problem 2),
  and `commands.tsv` is plan 204's.
- **Writing Omarchy's state file** (`/var/lib/omarchy/initcpio.sha256`)
  with the current hash, so the hook sees nothing changed. This needs
  Omarchy's hash reimplemented exactly. It still rebuilds on the next
  change, and it is Omarchy's state.
- **A same-named hook that runs a haseen rebuild and re-enrolls.** That is
  more root code for a rebuild nothing needs. The old image keeps booting,
  and the next kernel or mkinitcpio upgrade rebuilds it with haseen's
  Secure Boot hook following.
- **`NoExtract` in `pacman.conf`.** The base layer never edits
  `pacman.conf` (`share/haseen/layers/base/layer.sh:5-6`).
- **Disabling `90-omarchy-boot-splash.hook` too.** With the drop-in it
  exits at its own HOOKS check (tested), and disabling it would hide the
  case where omarchy-splash got back into HOOKS some other way, which the
  doctor reports.
- **Removing omarchy-splash in a drop-in sorting first, or editing
  `00-omarchy-hooks.conf`.** The baseline sets HOOKS outright, so only a
  later drop-in sees its result. The file is Omarchy's, under `backup=`.
- **Installing the guards only where Omarchy is installed.** The rebuild
  hook fires in the very transaction that installs it, so the override has
  to be there first.
- **Mapping a 4.6 shell.json without `background` to a transparent bar.**
  Omarchy changed its implicit default. The import carries what a user set,
  and haseen's bar default belongs to plan 208.
- **Mapping `omarchy.camera` to `haseen.privacy`.** It is a camera tuning
  panel (brightness, warmth, tint; `v4.6.0-rc2.md`, "Add a camera panel"),
  not an in-use indicator.

## Owner steps

1. When omarchy-pkgs publishes the 4.6 PKGBUILD and `.install`, recheck
   against them: that `omarchy` still installs both pacman hooks under these
   names; that `00-omarchy-hooks.conf` is still in `backup=` and still the
   only file that sets HOOKS; that the scriptlet still copies
   `plymouthd.conf` (plan 101's guard); and that nothing new installs units
   enabled in `/etc/systemd/system/*.wants` (the table below assumes none
   are enabled, because migrations are sealed). Also check the btrfs
   dependency: 4.6's HOOKS baseline adds `omarchy-snapshot-overlay` and
   `omarchy-restore` (`etc/mkinitcpio.conf.d/00-omarchy-hooks.conf:45`),
   and both install hooks call `add_binary btrfs`
   (`default/initcpio/install/omarchy-snapshot-overlay:6`,
   `default/initcpio/install/omarchy-restore:5`). On a machine without
   btrfs-progs, mkinitcpio then prints `binary not found: 'btrfs'`
   (`/usr/lib/initcpio/functions:1021` at mkinitcpio 42.2-1) and ends with
   "errors were encountered during the build. The image may not be
   complete." (`/usr/bin/mkinitcpio:408-409`), so a non-btrfs machine
   warns at every build unless the PKGBUILD depends on btrfs-progs or the
   baseline adds the hooks only on btrfs. Run `haseen doctor` after the
   upgrade.
2. On IO, after `haseen update` (the migration runs; it asks for sudo):
   `ls -l /etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook` shows
   `-> /dev/null`, `/etc/pacman.d/hooks/50-haseen-omarchy-pre.hook`
   exists, and `haseen doctor` shows `omarchy initcpio hook=disabled`,
   `omarchy boot splash=kept out` and `omarchy pre-transaction
   hook=installed`. On IO the guards are written by `haseen update` itself,
   before its pacman step.
3. After the first 4.6 upgrade on IO: `haseen doctor` shows no `initramfs
   HOOKS=omarchy-splash` line. Reboot once and check that the splash and
   disk prompt are haseen's and that the shutdown splash still shows
   (4.6's `plymouth-{halt,kexec,poweroff,reboot}.service` overrides start
   it earlier, with haseen's theme).

## Evidence

Table 1: the `etc/` files 4.6 adds (`comm` of the two file lists), as
omarchy-settings would install them (problem 4). "Inert" means nothing on a
haseen machine reads or starts it. "Tuning" means the owner did not choose
it, so it stays as Omarchy ships it.

| Files | What they do | On haseen |
|---|---|---|
| `mkinitcpio.conf.d/00-omarchy-hooks.conf` (changed) | omarchy-splash for plymouth, the snapshot hooks for btrfs-overlayfs | **conflict**: the drop-in keeps plymouth; the snapshot hooks boot a snapshot writable like btrfs-overlayfs (`default/initcpio/hooks/omarchy-snapshot-overlay`) or act only with `omarchy.restore=` on the command line, so they are compatible |
| `mkinitcpio.conf.d/omarchy_hooks.conf` (changed) | on NVIDIA, kms becomes omarchy-kms | compatible (tested beside the drop-in) |
| `mkinitcpio.conf.d/omarchy_compression.conf` | zstd unless COMPRESSION is set | inert: zstd is mkinitcpio's x86 default |
| `mkinitcpio.conf.d/omarchy_mount_events.conf` | bundles `system.conf.d/20-mount-events.conf` into a systemd initramfs | compatible with plan 104: where omarchy-settings is installed its `20-mount-events.conf` is the one present (`share/haseen/lib/boot.sh:388-399`); haseen's udev initramfs is untouched |
| `initcpio/hooks/omarchy-splash`, `initcpio/install/omarchy-{kms,splash}` | initcpio hooks | used only through HOOKS (above) |
| `systemd/system/plymouth-{halt,kexec,poweroff,reboot}.service` | full units: start plymouthd earlier (`--tty=/dev/tty63`), `ExecStartPre=-…/shutdown-handoff`, `TimeoutStartSec=5s` | compatible: plymouthd draws the theme `plymouthd.conf` names, haseen's; the handoff only switches VT and drops DRM master; a missing script is ignored (`-`); owner step 3 |
| `systemd/system/omarchy-shutdown-splash.service`, `user@.service.d/30-…`, `session-.scope.d/10-…`, `greetd.service.d/20-…` | hold sessions open on shutdown until Plymouth answers, at most 5 s | compatible: applies to haseen's greetd too; adds at most 5 s to a shutdown |
| `systemd/system/greetd.service.d/10-omarchy-wait-drm.conf` | `ExecStartPre=-/usr/bin/omarchy-system-wait-drm` | compatible: bounded `udevadm` waits for the real DRM driver before haseen's greeter starts (`bin/omarchy-system-wait-drm:15-38`) |
| `pam.d/greetd-greeter` | greetd's stack plus an optional `rm -f` of two `/run/omarchy-splash-*` files | compatible: greetd uses this service for the greeter when it exists, so haseen's greeter runs under it; it includes `greetd` unchanged (`:5-8`) |
| `pam.d/omarchy-login` | used only when greetd's config names it | inert: haseen writes its own `/etc/greetd/config.toml` |
| `systemd/system/systemd-{suspend,hibernate,hybrid-sleep,suspend-then-hibernate}.service.d/10-omarchy-login-recover.conf` | after sleep, restart the display manager when no seat session exists | compatible: acts on haseen's greetd only in that case |
| `systemd/system/systemd-user-sessions.service` | full unit without `After=network.target` (systemd 262.1's has it) | tuning ("boot not waiting on the network"); freezes the unit against future systemd changes |
| `systemd/system/ufw.service` | full unit ordered before `network-pre.target` instead of `sysinit.target` | tuning; rules still load before any interface (haseen's base layer enables ufw); freezes ufw 0.36.2-7's unit |
| `sudoers.d/omarchy-theme-splash` | `%wheel` NOPASSWD for `/usr/bin/omarchy-theme-set-splash-colors` with exactly four 6-hex-digit arguments (`:8`) | live from the moment omarchy-settings 4.6 installs: any wheel member can run that one command as root without a password. It is a hardened grant: a group rule, not plan 102's UID-named kind; sudoers matches the four arguments exactly, so it cannot be stretched; and the command writes fixed paths only (`/var/lib/omarchy/login/`, the ESP's `loader/credentials/omarchy-splash.cred`, which Limine does not read). haseen answers `omarchy-theme-set-splash`, `-colors` and `-icon` with a refusal pointing at `haseen plymouth set` (plan 204, pull request #164), so nothing of haseen's calls it. Left as Omarchy ships it |
| `sudoers.d/omarchy-sudo-no-lecture` | `Defaults lecture=never` | inert (no grant) |
| `sudoers.d/omarchy-{dns,locale-generate}` (changed) | one more DNS preset, six more English locales | inert: the same argument-pinned grants |
| `systemd/system/{omarchy-shutdown-ramfs.timer,omarchy-splash-hold.service}` | units no 4.6 file enables | inert while migrations are sealed (owner step 1) |
| `sysctl.d/99-omarchy-{desktop,nmi-watchdog}.conf`, `journald.conf.d/10-omarchy.conf`, `user.conf.d/10-faster-shutdown.conf`, `user.slice.d`, `user-.slice.d`, `user@.service.d/20-omarchy-memory.conf`, `systemd/user/{app-models.slice,session.slice.d,omarchy-agent-local-model-.service.d}`, `ldconfig.service.d`, `thermald.service.d`, `logind.conf.d/30-lid-external-power.conf`, `tmpfiles.d/*`, `udev/rules.d/60-omarchy-nvme-tuning.rules`, `pipewire/*/50-omarchy-rtkit.conf`, `intel_lpmd/omarchy-mtl.xml` | memory, swap, journal, power, lid and scheduler tuning | tuning, left alone |

Commands and results on this branch, after the review:

- `tests/run.sh tests/test-omarchy46-guard.sh`: 111/111.
- `tests/run.sh tests/test-update-all.sh tests/test-omarchy-guard.sh
  tests/test-omarchy46-guard.sh`: 343/343.
- `tests/run.sh --affected origin/main` (39 tests: the base layer, the
  guard library, `bin/haseen-update`, the migrations and NOTICE.md select
  them): 5660/5661. The failure is `tests/test-wooting.sh`: the T3
  worktree's long path passes the 108-byte socket limit (`no daemon socket
  at …/tests/.out/wt-ipc/run/ipc.sock`). From a short `bwrap --bind
  <worktree> /tmp/s203w` mount it is 298/298.
- With the guard call removed from `update_pacman`,
  `tests/test-omarchy46-guard.sh` fails 4 of 111.
- `tools/lint.sh`: lint OK. `tools/check-docs.sh`: check-docs OK.
  `tools/affected-tests.sh --check`: every file is covered.
- The fixtures are v4.6.0-rc2's files, each unchanged below a notice header
  (the omarchy-splash install hook trimmed to its first line, since only
  its presence is read), `migrations.txt` is the tag's 394 names, and
  `config/shell.json` is unchanged (NOTICE.md).

## Review

Claude Sonnet 5.5 reviewed pull request #162 and asked for one safety
change: the override could arrive after the first 4.6 install. `haseen
update` runs `pacman -Syu` before `haseen migrate` (`bin/haseen-update`,
`update_rest`). The override was written only by the base layer and by
migration `1796155431-omarchy46-boot-guard.sh`. So on a machine that had applied neither, if 4.6
were already in `[omarchy]` stable at the owner's first `haseen update`
with this change, pacman would install 4.6 first, and
`91-omarchy-initcpio-rebuild.hook` would fire. The PostTransaction guard
could not help: it runs inside the phase whose hook list pacman has
already read.

What was checked:

- **When pacman reads hooks.** In libalpm (pacman 7.1.0.r9.g54d9411, the
  installed version), `_alpm_hook_run` opens and parses every hook
  directory on each call (`lib/libalpm/hook.c:532-618`), and the
  transaction calls it once before (`lib/libalpm/trans.c:202`) and once
  after (`:238`). A hook file that appears in between is seen after the
  transaction. A file with no triggers, which is what `/dev/null` reads
  as, masks a lower-priority hook of the same name (`hook.c:119-122`).
- **In practice.** pacman ran in a user-namespace root (bwrap, real `/usr`
  read-only, the system hook directory and `/etc` scratch), with
  hand-built packages: an `omarchy` whose stand-in
  `91-omarchy-initcpio-rebuild.hook` touches a file after any
  `omarchy-settings` transaction, and two `omarchy-settings` versions.
  Without haseen's hook, the stand-in fired on the first install of both
  packages together and on the upgrade. With
  `50-haseen-omarchy-pre.hook` it fired on neither: the hook made the link
  before the first transaction, and made it again before the upgrade after
  the link was removed. With someone else's file at that name, the file
  stayed as it was.
- **Which code runs the pacman step.** Since plan 183, `haseen update`'s
  first half installs the new tree (`haseen update haseen --tree-only`,
  which runs no pacman) and then `exec`s the installed router for the
  second half (`update_all`), so the pacman step runs this change's code
  even on the first update that brings it. IO and luna both run plan
  183's updater (pull request #141). One gap remains: a machine still on a
  tree from before plan 183 updates the old way. The PreTransaction hook
  does not reach it either until the base layer or migration has run, so
  run `haseen update` once more there before 4.6 reaches stable.

The fix does both suggestions. `haseen update` writes the guards before
`pacman -Syu` and does not run pacman without them. A PreTransaction hook
keeps the link in place before every Omarchy transaction, `pacman` run
directly included. Both are tested in `tests/test-omarchy46-guard.sh`:
the order of the dry run's steps; a real run against a fixture root with
a sudo stand-in that writes into it; a failed write stopping the update
before pacman; someone else's override left alone; and the hook's command
run against a fixture root. Removing the call from `update_pacman` fails
four of those checks.

The review's notes are taken too: the table now says the 4.6 splash-colours
sudoers rule is live once omarchy-settings 4.6 installs, hardened, and
never called by haseen (plan 204's refusal); the guard command's duplicate
of `omarchy_guard_root` is gone; and owner step 1 adds the btrfs recheck.
- **Second review (pull request #162).** Claude Sonnet 5.5 approved the
  fix, after re-running the libalpm check in a scratch pacman root with
  Omarchy's real `91-omarchy-initcpio-rebuild.hook`: the PreTransaction
  hook made the link and the package's own PostTransaction hook, installed
  in the same transaction, did not run. Its two notes are recorded here:
  the trust-check wording above was corrected; and if stage one's tree
  install fails, the exec'd router is still the old tree, so pacman then
  runs unguarded as it did before this plan (the two-stage design's limit,
  as is `haseen update system` on a tree not yet updated). The
  PreTransaction hook covers both once it is installed.
