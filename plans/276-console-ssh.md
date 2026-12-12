# Plan 276: haseen console, SSH on and off

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: HIGH. Turning SSH off can lock the owner out. The lockout guard
  and the 2-minute rollback below exist for that.
- **Depends on**: 275 (the console skeleton), 185 and 251 (`haseen setup sshd`,
  firewall profiles)
- **Category**: distribution, security
- **Planned at**: 2026-12-10 (the owner's private notes), imported 2026-12-11
- **State**: IN PROGRESS 2026-12-12 (Phase 1 of plan 275: built and tested
  against a fixture tree with stand-in tools and in headless Helium; the
  lab VM's rollback check is left, `sudo` cannot run where it was built)

## What it does

- haseen machines run only `sshd.service`. The Debian and Ubuntu socket
  activation the first notes handled is out of scope.
- **On** is what `haseen setup sshd` does: key-only logins, the drop-in
  `/etc/ssh/sshd_config.d/01-haseen.conf`, and the firewall's `ssh` profile.
  A new `share/haseen/lib/sshd.sh` holds the drop-in's bytes, so the bash
  command and the helper write the same file. The script refuses root
  (`require_not_root`), so the helper never calls it.
- **Off** is `systemctl disable --now sshd.service`. An optional "hard off"
  masks the unit.
- Each change to the drop-in is checked with `sshd -t`, then sshd reloads.
  The extra settings are the port, password logins and root login, plus a
  read-only view of `authorized_keys`.
- **Lockout guard.** "Off" is refused unless another way in exists: Tailscale
  SSH, the local console, or the console itself. Pangolin SSH resources point
  at port 22 and go down with sshd, so they don't count, and the page says so.
- Every change arms a `systemd-run --on-active=120` rollback that the owner
  cancels with **Confirm**.

## Done when

The rollback fires when a change isn't confirmed, in the lab VM (plan 014),
and `tests/` checks the helper's drop-in against the bash one byte for byte.

## What is built (2026-12-12)

- **One pipeline for every change** (`core/console/src/change.rs`), SSH its
  first user: back up each file a change touches, write it whole, check it,
  apply it, and arm a rollback. The rollback is a transient timer,
  `systemd-run --unit=haseen-console-undo-ID --on-active=120`, that runs the
  helper again with `--undo ID`, as root and apart from the helper, so it
  fires even if the console is gone; what it restores is in
  `/var/lib/haseen-console/pending/ID.json`. **Keep it** stops the timer;
  **Undo now** restores at once; one change waits at a time, and every page
  shows it with a countdown.
- **`ssh.status`** reads the effective settings from `sshd -T`, the unit's
  state from systemctl, each user's `authorized_keys` as fingerprints
  (`ssh-keygen -l`, never the keys) and Tailscale SSH from `tailscale debug
  prefs`. **`ssh.set`** takes running, at boot, port, passwords and root
  (never by password). The drop-in is written only when it would say
  something new: turning SSH on or off touches no file.
- **The same bytes.** `share/haseen/lib/sshd.sh` holds the drop-in `haseen
  setup sshd` writes; the helper renders the same bytes for the default
  settings and adds a `Port` line or opens logins only when asked
  (`tests/test-console.sh` compares the built helper's `--sshd-dropin` with
  `sshd_dropin_text`). `sshd -t` checks every new drop-in; a refusal puts the
  old one back before anything else happens.
- **The sandbox** widens by exactly this: `ReadWritePaths=-/etc/ssh/
  sshd_config.d` and `ProtectHome=read-only` (fingerprints). The helper still
  installs nothing: without openssh the page says `haseen setup sshd`.
- **The lockout guard** is the page's "If SSH goes off" card: this machine,
  each open console door and Tailscale SSH stay; Pangolin SSH resources go
  down with sshd. Turning SSH off asks first, and the rollback is the guard
  that does not depend on reading the page.

## Decisions and rejected options (2026-12-12)

- **The firewall stays `haseen setup firewall`'s.** Its profiles are bash
  (`lib/firewall.sh`); the root helper does not run haseen's bash. The page
  names the command.
- **"Hard off" (mask) is left out**: disable and stop are reversible by the
  rollback; a masked unit is not a state the page needs.
- **No separate lockout refusal.** Every haseen machine has a local session,
  and the console's doors do not go through sshd, so "another way in" always
  exists when the owner reaches the console; the two-minute rollback covers
  the settings that could still cut a remote session.
