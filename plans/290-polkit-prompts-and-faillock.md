# Plan 290: password prompts that end unanswered no longer lock the owner out unawares

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. `haseen shell restart` and the update's desktop reload
  read which polkit prompts wait (`systemctl list-units`) and leave the shell
  running while one does; `--force` restarts anyway. The polkit prompt reads
  `faillock --user` and shows one more line when failures count against the
  owner. Nothing else changes.
- **Depends on**: 010 and 221 (haseen.polkit), 142 and 183 (the update's
  shell restart)
- **Category**: desktop, security
- **Planned at**: 2026-12-13, owner request (below)
- **State**: IN PROGRESS 2026-12-13 (built and tested; the owner's next
  update shows it live)

## What happened (luna, 2026-12-13)

`haseen layer apply console` asked for the sudo password and refused it
three times, then again. `faillock --user t1nk33r` showed three failures,
all at 23:32:06, all from `polkit-1`, and the journal said why:

- At 23:32:05 a `haseen update` asked the user manager to reload, and at
  23:32:06 it stopped haseen-shell.service, which is the session's polkit
  agent (haseen.polkit).
- Six polkit prompts were waiting, each a `polkit-agent-helper@…-1000.service`
  (instances 18 to 23) blocked in PAM for a password. With the agent gone,
  each helper's conversation failed: `pam_unix(polkit-1:auth): conversation
  failed`, `auth could not identify password`, then `pam_faillock(polkit-1:auth):
  Consecutive login failures for user t1nk33r account temporarily locked`.
- pam_faillock counts a failed conversation like a wrong password. Arch's
  defaults (deny 3, unlock_time 600) locked the account for ten minutes, and
  sudo said "Sorry, try again" to every password until then (`pam_faillock(sudo:auth):
  User t1nk33r is temporarily locked out`, 23:32:39 to 23:34:23). The sudo
  run at 23:31:50 had worked.

All six were `org.freedesktop.resolve1.flush-caches` for a process already
gone (`unix-process:unknown`). Who asked: other agent sessions on luna ran
`resolvectl flush-caches` without sudo, several of them under `timeout 10`
or `timeout 30`, while debugging Drivetek Connect DNS. The commands are in the Claude
transcripts for `~/Projects/homelab` (849dcf24…), the DriveTek Connect
desktop (15e70ef9…) and an earlier haseen session (abfbba42…). Each run asked
polkit for the owner's password; `timeout` killed `resolvectl`, and resolved
never withdrew its request, so the prompt stayed open for nobody. polkit's
socket-activated helper (`/usr/lib/polkit-1/polkit-agent-helper-1
--socket-activated`, polkit 128) ends PAM with a failure whenever its agent
closes the connection: `polkit_agent_session_cancel` → `kill_helper` closes
the socket (polkit-org/polkit `src/polkitagent/polkitagentsession.c`). A
Cancel in the prompt ends the same way.

The owner's request: "fix the polkit prompt and find the DNS flusher".

## What it does

- **The shell does not restart over a waiting prompt.**
  `polkit_restart_blocked` (`share/haseen/lib/polkit.sh`) counts this user's
  active `polkit-agent-helper@*-UID.service` units.
  - `haseen shell restart` refuses while one waits, says why and what to do
    (type the password; Cancel counts too), and `--force` restarts anyway.
    `--force` survives the detached re-run used when no unit runs the shell.
  - The update's desktop reload (`self_update_reload_desktop`) leaves the
    shell running the old tree and says to run `haseen shell restart` later.
    Hyprland still reloads.
- **The prompt says how close the lockout is.** When a prompt opens, and
  after each wrong password, haseen.polkit reads `faillock --user` and
  `/etc/security/faillock.conf`. It counts the valid entries inside
  `fail_interval` against `deny`, with pam_faillock's defaults (3, 900 s,
  600 s) where the file sets nothing. Below polkit's message, in the error
  color, it then shows one of:
  - "2 more failed passwords, Cancel included, lock you out for 10 min"
  - "One more failed password, or Cancel, locks you out for 10 min"
  - "Too many failed passwords: locked for up to 10 min"

  The line is absent while nothing counts. The plugin now declares `exec`,
  and the three strings have their Arabic.

## Not done, and why

- **Stopping a dropped prompt from counting.** That is PAM's and polkit's
  behavior: the helper sees its conversation end, and pam_faillock records a
  failure. Changing `/etc/pam.d/polkit-1` or faillock's settings is the
  owner's system policy, not haseen's.
- **A polkit rule letting the owner flush resolved's cache without a
  password.** It would silence this flusher, but it widens what runs without
  asking. The owner decides; the report says so.
- **Answering for the agents' commands.** `resolvectl flush-caches` without
  sudo is the agents' habit, not haseen's code. The report says so.

## Evidence (2026-12-13)

- The journal lines quoted above (`journalctl --since 23:31:50`), `faillock
  --user t1nk33r`, and `systemctl cat polkit-agent-helper@.service`
  (`--socket-activated`).
- `tests/test-shell.sh` (306/306): the restart refuses with a helper
  waiting, says why, and `--force` restarts.
- `tests/test-update-haseen.sh` (115/115): the reload leaves the shell
  running while a prompt waits and still reloads Hyprland; with none
  waiting it restarts the shell.
- `tests/test-polkit.sh` (50/50), in the real engine: no line without
  failures; one, two and three failures; a failure older than
  `fail_interval`; `deny` and `unlock_time` from the file, comments ignored;
  an invalid (reset) entry not counted.
