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
- **State**: PLANNED 2026-12-11 (Phase 1 of plan 275)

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
