# Plan 262: a machine's preset for `haseen installer` (local packages, kernel parameters, protected disks)

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: MEDIUM. It adds packages outside the repositories to a new system
  and holds them from updates, and it decides which disks the installer
  offers. A protected disk is refused by its real serial even when a device
  name or a typed answer points at it.
- **Depends on**: 260 (the installer and the ISO)
- **Category**: distribution
- **Planned at**: 2026-12-10, owner decision (below)
- **State**: DONE 2026-12-10 in the lab (Lab below); luna's install is the
  first real run

## Decision (owner, 2026-12-10)

After plan 260 the owner said the ISO is never published: "will not be
public ISO one and off and everytime i reforemat will be published", meaning
a fresh image built for their own use each time they reformat. luna could
not use that image, because luna needs its patched kernel (a local `linux`
build carrying a dcn32 display fix that is not upstream) and
`amdgpu.runpm=0`. Asked whether to install luna from the CachyOS ISO with
the runbook or from a haseen image with the patched kernel, the owner
answered, on "can we ship the patched kernal":

> do everything i will go to the gym and come back ask for passwprd for luna everywhere you need

and named the disk: "no eill instasll to 980" (the Samsung 980 PRO; the 990
EVO Plus keeps the old system and the T500 holds Windows).

## What it does

One preset file per machine, `installer.conf`, in the same `key=value`
format as `--config`, plus three new keys:

| Key | What it does |
|---|---|
| `localpkgs=DIR` | Every `DIR/*.pkg.tar.zst` is installed with `pacman -U` inside the new system after the base and before the drivers, snapshots and Limine, so the packages' own hooks build the initramfs and the entry. Each package's name is read from its `.PKGINFO` (`bsdtar`), and the names go into `IgnorePkg` in the new `pacman.conf` (`si_pacman_conf`), so `pacman -Syu` never replaces them. A package that ships `usr/lib/modules/*/vmlinuz` is a kernel and goes first in Limine's `BOOT_ORDER` (`si_limine_default`). |
| `kernel_params=…` | Appended to `KERNEL_CMDLINE[default]` (`si_cmdline`). Plain words only: no quotes, `$` or `;`. |
| `protect=SERIAL…` | Disks whose serial is listed are not offered at the terminal (the disk question says how many are hidden), and `si_check_disk` refuses them by the serial `lsblk` reports, before anything is written. |

`haseen installer --defaults FILE` loads the preset and then asks at the
terminal as before, with its answers as the defaults (the host name, the
user name, the time zone). `--config` accepts the same keys for an
unattended run; the two do not mix.

In haseen-iso, `build.sh --local DIR` copies `DIR` (an `installer.conf` and
a `pkgs/` directory) into the image as `/opt/haseen-local`, and the live
system's start script passes `--defaults /opt/haseen-local/installer.conf`
when it is there. The preset and the packages stay on the owner's machine
(`~/.cache/haseen-iso-lab/local-<machine>/`) and are never committed to
either repository.

## Rejected

- **A luna-specific step in the installer** (patching in luna's kernel by
  name): the same need, a held package and a kernel parameter, belongs to any
  machine with hardware quirks; the preset carries it as data.
- **Adding the patched kernel to a pacman repository on the ISO**: a
  repository needs a database and signing; `pacman -U` on the files is what
  luna's runbook already did by hand.
- **Holding the packages by editing `pacman.conf` after the install**:
  `si_pacman_conf` already rewrites the file that pacstrap copies, so the
  hold is in place from the first transaction, and the step stays a dry-run
  print.
- **A protect list by device name**: NVMe names move between boots (plan
  260); serials do not.
- **Hiding protected disks only**: a hidden disk could still be named in
  `--config`, so the check in `si_check_disk` refuses it too.

## Lab

ISO built with `build.sh --local` over a directory holding luna's patched
`linux` and `linux-headers` 7.3.7 packages, installed unattended in the lab
VM with `localpkgs`, `kernel_params=amdgpu.runpm=0` and a `protect` list
naming other serials, and a second VM whose config protects its own disk.
Results are recorded in the PR.

## Not yet

- Third-party repositories in the preset (Chaotic-AUR is the `chaotic`
  layer's job at first boot, so a DKMS module from it, such as luna's
  MT7927 Bluetooth driver, is still installed after the first boot).
- Packages that depend on each other across `localpkgs` and a repository
  that the live system does not have.
