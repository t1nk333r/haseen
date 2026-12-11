# Plan 264: root helpers skip sudo for a caller that is root already

## Status

- **Priority**: P1
- **Effort**: XS
- **Risk**: LOW. Only a root caller changes: it runs the command itself
  instead of through sudo. Every other caller still goes through sudo, and
  `--dry-run` prints the same lines as before.
- **Depends on**: 260 (the installer), 262 (luna's preset)
- **Category**: distribution
- **Planned at**: 2026-12-11, luna's first install (below)
- **State**: DONE 2026-12-11 (`tests/test-core.sh` 173/173, `tests/test-installer.sh` 106/106; lab in the PR)

## What happened (luna, 2026-12-11)

luna booted its stick (plan 262; haseen-iso's `build.sh --local` with
`--no-nvidia --live-params nomodeset`, from main as of plan 263). The owner confirmed the 980 PRO's wipe and the
installer started the base system in the background, as plan 260 designs.
The "Computer name" prompt in front stopped answering Enter, and the owner
sent a photo of the frozen prompt ("Stuck here"). Two magenta cursor blocks
were showing, one on the line under the prompt. The background install itself
finished: the 980's EFI partition held `vmlinuz-linux-cachyos` and Limine's
entry with `amdgpu.runpm=0`, written at 03:07.

## Cause (lab, same image)

The lab VM ran the stick's own image interactively, with a watcher on tty2
logging tty1's `stty -a` and the newest processes at every change of
`icanon`:

- Enter at the prompt submitted while the background was still partitioning.
- With the prompt left open until pacstrap ended, Enter did nothing: the
  owner's symptom. At an earlier run's password prompt the typed password
  showed in clear text.
- tty1 changed mode at each `sudo` the background ran. The watcher caught
  `sudo cryptsetup luksFormat …` (00:24:59, `icanon` back on, under
  `gum input --value luna --header Computer name`), the `sudo btrfs subvolume
  create` calls (00:25:07–08, five flips), and last `genfstab -U /mnt |
  sudo tee -a /mnt/etc/fstab` (00:26:14, left `icanon echo icrnl`). Every
  sudo there ran its command on a new pty (`pts/0`), with the sudo itself on
  `tty1`.

sudo runs its command on a pty and puts the user's terminal in raw mode while
it does. When it exits it restores the modes it saved on entry. The
installer's background job shares tty1 and its process group with the gum
prompt in front. So each sudo saved whatever mode tty1 was in at that moment
and later restored it, over gum's raw mode. The last restore left the
terminal cooked: Enter arrived as `^J` (`icrnl`) on a line-buffered terminal,
and gum never saw a carriage return.

On the live system the installer runs as root, so the sudo did nothing for
it.

## What it does

`share/haseen/lib/common.sh` gains `_as_root CMD…`. When `EUID` is 0 it runs
CMD directly; otherwise it runs `sudo CMD…`. `run_root`, `write_root_file`,
`append_root_file` and `install_root_file` call it where they called sudo. The
dry-run lines are unchanged. sudo still appears only in `common.sh`.
`run_cold` and `sudo_keep_warm` are untouched: they exist to manage sudo's
own authorization, which a root caller never uses.

A root caller keeps its own environment and umask, where sudo would have reset
them (`env_reset`, `secure_path`, a 022 umask floor). The commands that call
the helpers as root (the installer, `haseen-battery-limit`,
`haseen-battery-sleep`, `haseen-plymouth-apply`, `haseen omarchy guard`) run
external tools only, and `write_root_file` and `append_root_file` set their
own modes. `common.sh` still pins `HASEEN_PATH` to its own tree for root.

`haseen-battery-limit`, `haseen-battery-sleep` and `plymouth.sh` (for
`haseen-plymouth-apply`) define `sudo() { "$@"; }` for root, so that the
helpers' sudo is a plain call. `_as_root` does that now and those shims are redundant, but
harmless. They stay for a later cleanup, to keep this change to `common.sh`.

## Evidence

- Lab, before: the image on luna's stick (luna's preset, `--no-nvidia
  --live-params nomodeset`, haseen from main as of plan 263), booted in the
  lab VM with no answers drive. The watcher log is quoted above.
- Lab, after: the same build options with haseen from this branch. With the
  watcher running, "Computer name" waited until the base system was done
  (the VM disk stopped growing at 3.19 GB). tty1 kept gum's raw mode the
  whole time: the watcher logged no change between the prompt opening and
  the Enter, and no sudo process was running (`pgrep -c sudo`: 0). Enter
  submitted, the remaining prompts answered, and the install ran to its end
  and rebooted (`finish=reboot`, which the installer reaches only after
  every step). The local `linux` 7.3.7 installed from the preset in that run.
- `tests/test-core.sh` 173/173, with six new checks. As root under
  `unshare --map-root-user`, `run_root`, `write_root_file`,
  `append_root_file` and `install_root_file` work without calling the stub
  sudo (skipped where user namespaces are missing, as in CI's container). As
  a user, `run_root` goes through sudo. `tests/test-installer.sh` 106/106.
  `common.sh` is a global path, so CI's affected selection is the whole
  suite.

## Rejected

- **Run the background install in its own session (`setsid`).** That would
  keep every background program off tty1. But `base_install` is a shell
  function holding the answers, passphrase included; running it under
  `setsid` means re-executing the script and handing it that state through a
  file. Skipping sudo for root removes the only program that was seen
  touching the terminal.
- **Ask everything first, then install.** It hides the bug and drops plan
  260's design (installing while asking, as Omarchy's ISO does).
- **`Defaults !use_pty` on the live image.** It fixes the ISO only, leaves a
  root `haseen` command elsewhere with the same sudo, and changes sudo's
  security default.
- **Restore raw mode from tty2 (`stty -F /dev/tty1 raw -echo`).** It works
  around the bug once by hand; it is not a fix.
