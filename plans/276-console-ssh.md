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
  lab VM's rollback check is left, `sudo` cannot run where it was built;
  an independent review's findings and its re-check's fixed)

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
  SSH, the local console, or the console itself. Drivetek Connect SSH resources point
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
- **`ssh.status`** reads the effective settings from `sshd -T` (its keys in
  any case: OpenSSH 10 prints `Port`, older ones `port`), the unit's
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
  each open console door and Tailscale SSH stay; Drivetek Connect SSH resources go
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

## Independent review (2026-12-12)

A fresh reviewer, given the code, ran the helper against the real
OpenSSH 10.6 `sshd -T` and reasoned through the sandbox directive by
directive (systemctl and systemd-run reach PID 1 over a path socket; `sshd
-t`, `sshd -T` and `ssh-keygen -l` ran under the same filter as user units
with no SIGSYS). Each finding is fixed here unless said otherwise:

| # | Finding | Fix | Evidence |
|---|---|---|---|
| 1 | HIGH: `sshd -T` was read in lowercase; OpenSSH 10.6 prints `Port`, `PasswordAuthentication`, so the page showed defaults and on/off rewrote the drop-in (shown by running it) | keys compared without case; every `Port` line read | `ssh::tests::reads_sshd_t_in_any_case`; the stand-in now prints OpenSSH 10's case; `ssh.status` against the real sshd -T reads port 222, passwords on, root by key |
| 2 | HIGH: with no capabilities root could not read 0700 homes, so the keys card always said "none" | `CapabilityBoundingSet=CAP_DAC_READ_SEARCH`; the helper reads each file (O_NOFOLLOW, 1 MiB) and hands it to `ssh-keygen -l -f -`; a file it cannot read says so | the binary test's two keys through stdin; `tests/test-console.sh` |
| 3 | MEDIUM: a restart in the two minutes lost the rollback, Keep failed on the gone timer, and the page reloaded forever | `haseen-console-recover.service` runs `--recover` at boot before sshd; Keep is refused once expired and treats a gone timer as fine; a page that opens at zero does not reload | `change::tests::recover_undoes_what_a_reboot_left`; the binary test's restart |
| 4 | MEDIUM: Keep and the timer could race | each claims the record by an atomic rename; the loser finds it gone; Keep stops the timer and its run | `change::tests::keep_and_undo_never_both_have_a_record` |
| 5 | MEDIUM: Undo stopped `haseen-console-undo-*.timer` for any id | ids are checked before any unit is named | the binary test's `"*"` |
| 6 | MEDIUM-LOW: the web half waited 5 s for a change of up to ten commands | 120 s for `ssh.set` and the change verbs | — |
| 7 | LOW-MEDIUM: some failures after the write left the new drop-in | every error after the write puts the old one back | — |
| 8 | LOW-MEDIUM: a drop-in that sorts first, or a `Port` elsewhere, made the page lie; a port of 1024 or more is any user's while sshd is down; the firewall profile stays on 22 | `sshd -T` after the write must equal what was asked, or nothing changes; ports below 1024 only; the page warns about the firewall when the port is not 22 | the binary test's `00-other.conf` and port 2222 |
| 9 | LOW: an unreadable record looked like none | it is a change waiting; Undo removes it | `change::tests::an_unreadable_record_still_waits_and_undo_removes_it` |
| 10 | LOW: restores set 0644; fired timers stayed loaded | the earlier mode is restored; `RemainAfterElapse=no` | `change::tests::files_go_back_as_they_were` |

Kept as designed, and said here: the helper trusts the web half's user, so
whoever ran code as that user could turn on password logins and keep the
change. The web half reaches the helper only after a passkey check and the
CSRF token; plan 275's design puts the fence there.

### The re-check (2026-12-12)

The same reviewer re-checked the fixes: 1, 5, 7, 9 and 10 held, the rest
in part, and eight new problems were shown by running them. Each is fixed
here:

| | Problem | Fix | Evidence |
|---|---|---|---|
| A | MEDIUM-HIGH: the key file was written into ssh-keygen before its output was read; a 196 KB file deadlocked both pipes and froze the one-at-a-time helper for good | input from a thread of its own, both outputs drained by threads, all under the deadline; key files read up to 256 KiB | the binary test's 3000-key file answers at once |
| B | MEDIUM: Undo stopped the timer's run half way; the half-undone record was invisible, new changes started, and the next boot replayed it over later ones | Undo never stops a run, only the timer, after its own undo; a record being undone counts as waiting, blocks new changes, and is finished by Undo once no run is active | `change.rs` `undo`, `revert`; the binary test's `.ID.undoing` |
| C | MEDIUM: at boot the recovery waited 30 s on `systemctl start sshd` (ordered after it), and a start the boot had queued outlived a disable | at boot enable/disable, then `start --no-block` or `stop --no-block` whatever the state; no reload | the binary test's `start --no-block` |
| D | MEDIUM: a change could start in the middle of the timer's undo | as B | as B |
| E | MEDIUM: without host keys (sshd never started; Arch installs sshd with the client) `sshd -t`/`-T` fail: the page guessed defaults and turning SSH on was refused | a throwaway host key in private tmp for `-t` and `-T`; when sshd still cannot say, the page shows "unknown" and offers no change | real sshd with no host keys: port, passwords and root read |
| F | LOW-MEDIUM: the after-write check missed keyboard-interactive, ports in ListenAddress and Match blocks | `kbdinteractiveauthentication` compared (and shown as passwords), ListenAddress ports win over Port, Match blocks get a warning | `ssh::tests::reads_sshd_t_in_any_case`; real sshd with `ListenAddress 0.0.0.0:2222` reads 2222 |
| G | LOW-MEDIUM: an owner on port 2222 could not turn SSH on or off | the port sshd is on now is always accepted; a new one must be below 1024 | `ssh::tests::settings_are_checked` |
| H | LOW: a `.ssh` linked to another account's showed its keys | home, `.ssh` and the file opened without following a link, and the home's owner must own them | the binary test's `mallory` |

## The first live run (2026-12-12)

On luna, after a real install and claim, the SSH page said "sshd cannot
say its settings". The journal showed sshd dumping core in `setgroups`
each time the page loaded (`systemd-coredump`: `#0 setgroups (libc.so.6)`,
`#1 sshd`). sshd drops its supplementary groups before anything else, even
for `-T` and `-t` (openssh-portable `sshd.c:1339`, `if (geteuid() == 0 &&
setgroups(0, NULL) == -1) debug(...)`), and the helper's
`SystemCallFilter=~@privileged` kills a process that calls it. The fixture
tests and headless Helium used a stand-in sshd, so they could not see it.

Fix: the helper's unit allows `setgroups` back, and only it. The helper has
no `CAP_SETGID`, so the call still fails, with EPERM, which sshd only logs;
every other call in `@privileged` still kills. Checked in a user unit with
the helper's filter: `os.setgroups([])` was killed before (exit 1, no
output) and gets errno 1 after, `setresuid` is still killed, and a real
`sshd -T` and `sshd -t` under the helper's filter, sandbox and private
network print the settings. `tests/test-console.sh` pins the three filter
lines and the absent `CAP_SETGID`. Rejected: `SystemCallErrorNumber=EPERM`
for the whole unit (every refused call would fail quietly instead of
stopping the helper), and running sshd through `systemd-run` as Samba's
tools do (sshd needs nothing from outside the sandbox but this one call).

The page's warning now also points at `journalctl -u haseen-console-helper`,
since `sudo sshd -T` succeeds when the sandbox is what stopped it.

The "If SSH goes off" card's last line, "Drivetek Connect SSH resources reach port
22 through sshd, so they go down with it", read as a riddle to the owner
(2026-12-12, "??"). It now says "Not on this list: SSH through Drivetek Connect.
Drivetek Connect only passes connections on to sshd, so it stops when SSH is off."
(owner, 2026-12-12, "yes, reword it").
