# Plan 261: `haseen toggle automount`: removable drives mount themselves (udiskie, off by default)

## Status

- **Priority**: P3
- **Effort**: S
- **Risk**: LOW. Off by default; nothing changes until the user turns it on.
  udiskie is installed only then, through `pkg_install`. It mounts through
  udisks (polkit, no `sudo`) and never powers a disk off, so removal stays
  with plan 256's checks.
- **Depends on**: 256 (the mount and unmount pickers), 019 (the toggle shape)
- **Category**: waydots fold, follow-up
- **Planned at**: 2026-12-09, owner decision (below)
- **State**: DONE 2026-12-09 (branch `toggle-automount`)

## Decision (owner, 2026-12-09)

The owner retires the private dotfiles repo (waydots):

> evaluate and take the best of the waydots and bake it inside haseen and
> tell me which is private not to be exposed and then we drop waydots for
> haseen

Plan 256 offered automount as a follow-up (plans/256-drive-mount-pickers.md,
"Not done"). After PR #216 merged, the coordinator asked through the ask
dialog:

- Question: "Do you want a follow-up PR adding `haseen toggle automount`? It
  would be off by default; turning it on installs udiskie and automounts USB
  drives."
- Answer: **"Yes, as a follow-up"**

## What changes

- `bin/haseen-toggle-automount` (`on|off|toggle|status`, `--dry-run`,
  `--yes`). Rebuilt from PR #216's first head (`git show
  ab43f631:bin/haseen-toggle-automount`), with the review's fixes:
  - **State** is the unit's enable link,
    `~/.config/systemd/user/graphical-session.target.wants/haseen-automount.service`
    (`bin/haseen-toggle-automount:24`, `is_on` at `:56`), the convention of
    the shell layer's units (`share/haseen/layers/shell/layer.sh:28-36`, read
    with `-L` at `:84`). Nothing else stores it.
  - **Package**: `on` installs udiskie only when `pkg_installed udiskie` says
    it is missing, through `pkg_install` (`:80`), so `--yes` becomes
    `--noconfirm` and `--dry-run` prints the pacman line; `off` and `status`
    never install anything. udiskie is in `extra` (`pacman -Si udiskie`:
    `Repository : extra`, `Version : 2.8.2-1`), the first source in the
    AGENTS.md order. From the menu there is no terminal for pacman's password,
    so the command re-runs itself in a floating terminal first
    (`in_floating_terminal`, `share/haseen/lib/terminal.sh:60-68`), the way
    PR #216's draft did.
  - **Notifications** go through one `notify` helper (`:41-47`) that returns
    early when `HASEEN_NO_NOTIFY=1`, as `haseen toggle screensaver` does
    (`bin/haseen-toggle-screensaver:65`), and every call passes `--` before
    the headline. The one body that comes from tool output, systemctl's error
    when enabling or disabling fails, follows that `--` (`:87-89`), so text
    starting with `-` is never read as an option. A failed systemctl now
    fails the command (exit 1) with a critical notification; the draft
    ignored it.
- `share/haseen/systemd/user/haseen-automount.service`: `ExecStart=udiskie
  --automount --no-notify --no-tray` (`:15`), `PartOf=` and `WantedBy=`
  `graphical-session.target`, `Restart=on-failure`, and
  **`Slice=app-graphical.slice`** (`:18`), as `haseen-sleep-lock.service`
  has it. The flags exist in the packaged udiskie (`udiskie --help`: `-a,
  --automount`, `-N, --no-notify`, `-T, --no-tray`). No tray icon keeps the
  bar clear (AGENTS.md "No visual clutter"); udiskie's own notifications are
  off because the pickers already speak for drives. `install.sh:273-275`
  copies every file in that directory to `PREFIX/lib/systemd/user` and
  enables none, so the unit ships inert.
- Menu row `trigger.toggle.automount`, "Automount Drives", in Trigger ›
  Toggle (`share/haseen/default/menu.jsonc:93`), checked from `haseen toggle
  automount status`; its en/ar strings in `share/haseen/i18n/*/menu.json`,
  and "Automount on", "Automount off", "Automount not changed" in
  `share/haseen/i18n/*/notify.json`. No key is bound.
- AGENTS.md: one line in the default-set list, stating that the toggle is off
  until turned on and installs udiskie only then.
- SKILL.md: "Mount drives by themselves" after the drive pickers' line.

### Hand-off with the pickers (plan 256)

- udiskie mounts through udisks, which puts a drive under
  `/run/media/$USER`. `drive_rows` marks a mountpoint there as udisks's
  (`share/haseen/lib/drives.sh:21-22`, `:36`), so `haseen drive unmount` lists it,
  and unmounting goes through the same lock and power-off path. The power-off
  decision reads lsblk afresh after the unmount (`drive_disk_busy`,
  `share/haseen/lib/drives.sh:100-113`), so a disk that still holds a mount,
  swap or mapping stays on whoever mounted the rest. udiskie runs with
  `--automount` only; it powers nothing off itself.
- udiskie does not mount a drive again right after the picker unmounted it:
  `AutoMounter.device_changed` remounts only when the old state was neither
  addable nor removable (`/usr/lib/python3.14/site-packages/udiskie/automount.py:41-48`),
  and a device that was mounted was removable.
- udiskie's default rules skip non-external top-level devices
  (`udiskie/mount.py:87-88`, `is_external: False, is_toplevel: True,
  ignore: True`), so internal disks are not mounted, matching plan 256's
  choice to keep internal partitions out of the mount picker. Their
  partitions inherit the rule: `match_config` walks from a partition to its
  parent (`udiskie/config.py:189-198`); on the review host `udiskie-info -a`
  listed none of the internal NVMe partitions (independent review, Sonnet).
- udiskie does not read `/etc/fstab`: a removable drive named there is still
  mounted by udiskie through udisks, where plan 256's picker leaves it out.
  Accepted for a toggle the owner turns on; a drive that must stay under its
  fstab mount point needs udiskie's own ignore rule.

## Rejected

- **Leaving automount out** (plan 256, "Not done"): review of PR #216 round
  1 dropped the toggle because the owner had picked "Drive mount pickers"
  only. It is approved now by the decision above, and stays off by default.
- **On by default**: AGENTS.md lets the owner approve each default, and the
  question offered it off by default.
- **Installing udiskie with the desktop layer**: a package the user may never
  use; it is installed only when the toggle is turned on.
- **A tray icon or udiskie's notifications**: visual clutter, and the pickers
  already notify about drives.
- **Removing udiskie on `off`**: the package may be the user's own; `off`
  only disables the unit, like the draft.
- **A flag file as the state**: the unit's enable link already says whether
  it runs at login, and a second record could disagree with it.

## Tests

`tests/test-drive-mount.sh` (its `# haseen:covers` now lists the toggle and
the unit):

- off by default; `on --dry-run` installs udiskie (`sudo pacman -S --needed
  udiskie`) and enables the unit; `on --dry-run --yes` adds `--noconfirm`;
  `off --dry-run` installs nothing and disables the unit; dry runs touch no
  stub;
- a real `on --yes` through stubs runs pacman, then systemctl, then one
  notification with `--`;
- `HASEEN_NO_NOTIFY=1 off` touches only the unit; a failed systemctl exits 1
  with a critical notification whose systemctl body (beginning `--help`)
  follows `--`, and sends nothing with `HASEEN_NO_NOTIFY=1`;
- an installed udiskie is not installed again; the enable link is the
  status; toggling from on disables; an unknown action exits 2;
- the unit's `ExecStart`, `Slice=app-graphical.slice` and `WantedBy`;
- hand-off: a stick under `/run/media` is unmounted by the picker and
  powered off, a disk with swap in use is not;
- the menu row, its `checked` command and its en/ar label.

Results: `tests/test-drive-mount.sh` 140/140; see the PR body for
`tests/run.sh --affected`.
