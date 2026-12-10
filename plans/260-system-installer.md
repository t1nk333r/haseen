# Plan 260: a haseen live ISO and installer (CachyOS base, no Calamares)

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: MEDIUM. The installer erases a disk. It runs only as root on the
  live medium, needs a typed confirmation (or `--config` with `wipe=` naming
  the same disk under `--yes`), refuses a disk with mounted partitions or the
  live medium itself, and is tested only in dry runs and in a VM.
- **Depends on**: 001 (install.sh, common.sh), 063 (layers), 104 (Limine's
  `/etc/default/limine`), 183 (haseen's own checkout)
- **Category**: distribution
- **Planned at**: 2026-12-09, owner decision (below)
- **State**: DONE 2026-12-09 in the lab (branch `system-installer`); real hardware is an owner step (Not yet). Images are never published: the owner builds one for their own use at each reformat (owner, 2026-12-10; plan 262)

## Decision (owner, 2026-12-09)

The owner asked: "can i do a custom installer with cachyos + haseen like the
way omarchy is doing?" Three routes were offered: a one-line bootstrap on a
normal CachyOS install, a remastered CachyOS ISO with haseen built in, and a
wholly own ISO like Omarchy's. The owner answered:

> 2 but no calamares

and then "Go ahead and start you have 3 hours" and "Test in a lab".

## What it does

Two parts, in two repositories:

1. **`haseen installer`** (`bin/haseen-installer`,
   `share/haseen/lib/system-install.sh`, `share/haseen/installer/`), MIT, in
   this repository and tested like every other command. Run as root on the
   live ISO, booted with UEFI, it:
   - asks with gum, the disk (with model and serial) and its encryption
     first; after the typed confirmation the base system installs in the
     background while it asks the computer name, user, password, time zone,
     keymap and optional layers (as Omarchy's ISO installs while it asks);
     or reads `--config FILE` (`key=value`, parsed, never sourced; unknown
     keys refuse; `serial=` pins the disk);
   - validates everything first and prints every problem at once;
   - erases the disk: GPT, a 2 GB EFI partition, LUKS2 (`--key-file=-` on a
     pipe, never on a command line) holding btrfs with `@ @home @log @pkg
     @snapshots`;
   - writes `/etc/mkinitcpio.conf.d/10-haseen-install.conf` (a systemd
     initramfs with `sd-encrypt`) and `/etc/default/limine` (the
     `rd.luks.name=` command line) *before* pacstrap, because
     limine-mkinitcpio-hook builds the first entry while the kernel installs;
   - puts CachyOS's optimised repositories for this CPU (v4, v3 or none,
     asked of the dynamic loader as CachyOS's own installer does) in front of
     `[cachyos]` and runs `pacstrap -K -P` (base, `linux-cachyos`, Limine and
     its hook, the CachyOS keyring, mirror lists, settings and hooks (the
     branding), chwd, snapper, snap-pac, limine-snapper-sync,
     NetworkManager, sudo, git);
   - configures locale, time zone, the user (wheel, root locked), GPU
     drivers (`chwd -a`), snapper's root config on `@snapshots`, Limine
     (`limine-install`, `limine-update`);
   - copies the haseen checkout to `~/.local/share/haseen/checkout`, which is
     where `haseen update` keeps haseen's own copy (lib/self-update.sh,
     plan 183);
   - arranges the **first boot**: tty1 logs the user in once
     (getty drop-in), `/etc/profile.d/haseen-firstboot.sh` starts
     `/usr/local/lib/haseen/firstboot`, which runs `install.sh --yes --layers
     …` in that real login session with a passwordless sudo rule, then
     removes the autologin, the hook, its answers and (last) the sudo rule,
     and reboots into the desktop.
2. **`haseen-iso`** (a separate repository, https://github.com/t1nk333r/haseen-iso): archiso's
   releng profile built in a CachyOS container, with CachyOS's
   `pacman.conf`, the installer's tools (`packages.extra`), a clean clone of
   haseen in `/opt/haseen`, and `~/.zlogin` starting the installer on tty1.
   A drive labelled `HASEENCFG` holding `haseen-install.conf` makes it
   unattended (the lab uses it). It lives apart because archiso and
   CachyOS-Live-ISO are GPL-3.0 and haseen is MIT (CLAUDE.md, License).

### Why install.sh runs at first boot, not in the chroot

`install.sh` refuses root (`require_not_root`, install.sh) and its layers
expect a session: `systemctl --user`, D-Bus, `makepkg` (which refuses root)
for AUR packages, Flathub for Zen. In a chroot each of these needs a
special case. At first boot, logged in on tty1, the user is in the same
position as anyone who runs install.sh on a fresh CachyOS today, which is
the path the project already tests. Omarchy's ISO also defers owner setup
to first boot on some paths (`omarchy-provision-user`, omarchy-iso README).

## Rejected

- **Calamares**: rejected by the owner.
- **archinstall with a generated config**: works on Arch, but it is a
  second installer to keep in step with CachyOS's repositories and with
  Limine's hook layout; the installer here is ~300 lines of bash under the
  dry-run contract and fixture tests.
- **CachyOS's New-Cli-Installer** (C++, GPL-3.0): its README documents no
  unattended mode and no post-install hooks, so haseen's step would need a
  patch to it.
- **A pre-built root image** (Omarchy's current ISO writes `omarchy-root.sfs`):
  offline and fast, but a much larger build and release process; later, if
  offline installs matter.
- **Installing haseen in the chroot**: see above.
- **Forking CachyOS-Live-ISO**: its `buildiso.sh` wraps archiso with
  CachyOS's own profiles and Calamares; archiso's releng plus CachyOS's
  `pacman.conf` is smaller and needs nothing removed.

## Lab

The lab is `haseen-iso/lab/`: a CachyOS container (`cachyos/cachyos`) with
archiso, QEMU and OVMF; the VM gets a throwaway 40 GB qcow2, KVM and user
networking, and the host's disks are never passed in. The answers it used
are `haseen-iso/lab/lab.conf` (encrypted, `finish=poweroff`).

Run 1, 2026-12-09, unattended (`HASEENCFG` drive), the first working draft:

- `haseen-installer exit=126`: mkarchiso copies `airootfs` with
  `--no-preserve=mode`, so `/opt/haseen/bin/*` lost their exec bits. The ISO
  now ships the tree as `/opt/haseen.tar` and unpacks it at boot.

Run 2, with the tarball fix and the first tests:

- partition, LUKS2, btrfs, `pacstrap -K -P` (22 packages, `CachyOS
  repositories: v4` on the host CPU) all passed; a stale CachyOS mirror
  answered 404 for three packages and pacman took them from the next one;
- `mkinitcpio -P` stopped at limine-mkinitcpio-hook's question
  "Would you like to run 'limine-mkinitcpio' now? [Y/n]" (answered by
  hand). `limine-update` builds the initramfs and writes `limine.conf`
  itself ("Updated: /boot/limine.conf", "Limine EFI install completed
  successfully."), so the installer now runs only `limine-install` and
  `limine-update </dev/null`;
- the installed disk booted through Limine to sd-encrypt's "Please enter
  passphrase for disk root", unlocked, logged `lab` in on tty1, and the first
  boot ran install.sh through every default layer to "haseen is installed;
  rebooting into the desktop in 5 seconds";
- its last step, `sudo systemctl reboot`, asked for a password: the
  passwordless rule had just been removed. The first boot now reboots with
  plain `systemctl reboot` (logind allows the seat's user);
- after the reboot: greetd's login, then Hyprland with haseen's bar
  (workspaces, clock, prayer countdown, usage, tray). `haseen doctor`: every
  layer `ok`, `firmware=uefi bootloader=limine luks=true`, shell
  rss 199 MiB (budget < 200 MiB), but `distro=arch` and
  "warn: btrfs root without a snapper 'root' config". CachyOS's
  `os-release` comes from `cachyos-hooks` (its `os-release.hook`), and the
  base layer leaves snapper to "the CachyOS installer"
  (`layers/base/layer.sh`, `base_snapper_check`), which this now is: the
  installer adds `cachyos-hooks`, runs `chwd -a` for the GPU driver profile,
  and sets up snapper's root config on `@snapshots` with snap-pac and
  limine-snapper-sync.

Run 3, with the background install, cachyos-hooks, chwd and snapper, at the terminal (no `HASEENCFG`; keys typed into
the VM over QMP, `haseen-iso/lab/qmp.py`):

- the disk and its encryption were asked first; after the typed `vda` the
  next question (computer name) showed under "Installing in the background:
  partitioning /dev/vda", and the status line moved on with each question
  ("encrypting /dev/vda2 (LUKS2)", "installing the base system (27
  packages)"); after the last answer the installer showed the background
  log's steps until pacstrap finished, then configured the system and
  rebooted (`finish=reboot`);
- the disk unlocked, the first boot ran install.sh and this time rebooted by
  itself (no password asked, plain `systemctl reboot`);
- `haseen doctor` as `noor`: no warning and no failure; `distro=cachyos`,
  `/etc/os-release` "CachyOS Linux", kernel `7.3.8-1-cachyos`, the snapper
  warning gone. `hostname` was missing (`omarchy-theme-set-herdr-machines`
  calls it), so the base packages gained `inetutils`.
- Fixed from what it showed: the waiting view's filter matched package
  names (`libgpg-error`), the layer prompt said "space" where gum toggles
  with `x`, and the summary listed answers not asked yet.

Run 4, with the disk checks and inetutils, unattended with `serial=` (the lab's disk has a
QEMU serial, `HASEENLAB-vm`):

- with `serial=WRONG-SERIAL`: "Error: /dev/vda has serial 'HASEENLAB-vm',
  not 'WRONG-SERIAL'; nothing was changed", exit 1, before any write;
- with the right serial: exit 0 with nothing typed by hand; chwd chose its
  `qemu` profile (its pacman question about `libglvnd` took the default from
  `</dev/null`), snapper's root config was made on `@snapshots`
  ("Delete subvolume 263 (no-commit): '/mnt/.snapshots'" is the nested one
  create-config makes), limine-snapper-sync and snapper-cleanup enabled;
- the first boot ran and rebooted on its own; afterwards `haseen doctor`
  printed no warning and no failure, `sudo -n true` said "a password is
  required" (only `10-haseen-wheel` left in `/etc/sudoers.d`), the autologin
  drop-in and `/var/lib/haseen/firstboot.conf` were gone, and snap-pac had
  taken a pre/post pair for every pacman transaction of the first boot
  (snapshots 1-26);
- Limine's entry was titled "Arch Linux": the kernel's install hook wrote it
  during pacstrap, before `cachyos-hooks` rebranded os-release in the same
  transaction, and limine-update keeps an existing entry's name. The
  installer now removes that `limine.conf` before `limine-update`.

Run 5, the same with that fix: "/boot/limine.conf is created.", and the
boot menu shows "CachyOS" with "linux-cachyos" under it.

In this lab the base system took about 2-3 minutes and the first boot about
5 (the host's network; nothing cached between runs).

On 2026-12-09 another thread relayed luna's disk roles (the install target
by model and serial, two disks never to touch, and that NVMe numbers change
when booting the USB stick). The disk list now shows model and serial, the
confirmation lists what the disk holds (`lsblk` with file systems, labels,
partition labels) before anything is erased, and `serial=` in a config
refuses any disk whose serial differs.

## Owner answers (2026-12-09)

After the lab runs the owner answered the open questions:

> publish `~/Projects/haseen-iso`
> keep limine-snapper-sync

- limine-snapper-sync stays, with its two XDG autostart notifiers
  (`limine-snapper-notify`, `limine-restore-notify`) as the package ships
  them.
- `haseen-iso` is published as its own GPL-3.0 repository,
  https://github.com/t1nk333r/haseen-iso (one squashed commit; no ISO
  images released).

## Not yet

- BIOS boots, dual boot, choosing partitions, an existing ESP.
- Offline installs (a package cache on the ISO).
- Secure Boot during install (the `secureboot` layer can run after).
- Signing and releasing ISO images, and the name: the image says "haseen
  live (CachyOS)", and CachyOS should be asked before images are shared.
