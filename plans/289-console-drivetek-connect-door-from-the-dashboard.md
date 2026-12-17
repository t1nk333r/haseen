# Plan 289: the Drivetek Connect door from the console's Overview

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: MEDIUM. The root helper gains three verbs that write a drop-in
  for the web half, the connector's credentials and newt's binary, and
  enable two units. Each value is checked twice, the secret stays in a
  0600 file, and newt is kept only when its SHA-256 matches the pin.
- **Depends on**: 275 (the console and its doors), 280 (the connector)
- **Category**: distribution, security
- **Planned at**: 2026-12-13, owner request (below)
- **State**: IN PROGRESS 2026-12-13 (built and tested against fixtures, the
  real newt download checked; an independent review's ten findings fixed or
  answered below; a live open on luna is the owner's)

## Decision (owner, 2026-12-13)

The owner opened `https://console-luna.edge.aloqaili.xyz/` and got
the server's 404, because the door had never been opened: that took a
terminal, `sudo`, a Drivetek Connect site's ID and secret, then `sudo haseen
console claim` for a passkey code. The Overview said only "Network doors
stay closed until the owner opens one on this machine: haseen console
door." The owner's request: "make the workflow work from the dashbaord it
self".

## What it does

- **The Overview's "The Drivetek Connect door" card.** While the door is closed it
  explains the three steps and has a form: the address, the Drivetek Connect server,
  the site's ID and secret (a password field), and the owner's Drivetek Connect email
  and user ID. **Open the door** first starts newt's download and waits for
  it, then opens. The open and **Add a passkey there** need a session, its
  CSRF token and a passkey check from the last minute, not the usual five
  (review finding 7). While the door
  is open the card shows its address, newt's version, site and state, **Add
  a passkey there** and **Close the door**. A viewer who may not write sees
  nothing of it.
- **The answer to opening carries the passkey code.** The web half restarts
  onto its new socket and signs everyone out (sessions live in memory,
  `session.rs`), so the helper mints an "add" code for the Drivetek Connect door in
  the same verb and the page shows it with the address. **Add a passkey
  there** asks for a fresh code later (`claim.door`), for an open door only.
  A reset stays root's, on the machine (`claim.begin`, unchanged).
- **The helper does the work** (`core/console/src/drivetek_connect.rs`):
  - `door.status` reads the door's drop-in and the connector's files, never
    the secret, and whether the layer made the two folders it needs.
  - `door.drivetek-connect.open` checks every value (`drivetek_connect::check`: a full host
    name, a user id without quotes, commas, backslashes or `%`, an `https://`
    server, an alphanumeric site id and secret, an email), then keeps newt's
    finished download if it is not already the pinned one; a download still
    running or not started is refused with what to do. It writes the web half's drop-in
    (the same bytes the command wrote), `newt.env` (0600 from the first byte,
    `write_atomic_mode`) and the blueprint. Then it reloads systemd, enables
    the door's socket and newt, restarts newt, and arms a transient timer that
    restarts the web half two seconds later, after it has answered. A step
    that fails puts the three files and both units back as they were.
  - `door.newt.fetch` starts the download in its own transient unit and
    returns at once; `door.status` says when it is done. `door.newt.update`
    keeps a newer pinned newt for a door that is open and restarts it.
  - `door.drivetek-connect.close` stops and disables newt and removes its files first,
    then the socket and the drop-in. Without haseen's connector it refuses
    unless the owner says the resource is removed (`resource_removed`): the
    freed port could be taken by another local user (plan 280's review,
    finding 11).
- **newt from its release, checked.** The helper cannot build an AUR package
  and has no network, and a 90 MB download outlives a page's request (the
  web half closes a connection after 30 s) and must not hold the helper,
  which runs one verb at a time. A transient unit with a dynamic user runs curl
  (`--proto =https --proto-redir =https --tlsv1.2`, 200 MB and 280 s at most).
  systemd writes curl's output, as root, into
  `/var/lib/haseen-console-connector/newt.download`
  (`StandardOutput=truncate:`). The helper keeps the file only if its
  SHA-256 is the one `core/console/newt-release.txt` pins for the
  architecture, built into the helper with `include_str!`. That file pins
  the hashes GitHub publishes for newt 1.22.2, the same ones the AUR's
  `newt-bin` pins. The kept hash is written beside newt (`newt.sha256`), so a
  page load does not hash 90 MB.
- **The units are the layer's.** `haseen-console-drivetek-connect.socket` and
  `haseen-console-newt.service` are installed with the console's other units
  and enabled only while the door is open. newt's unit runs
  `/var/lib/haseen-console-connector/newt`, with
  `ConditionPathIsExecutable=`. The helper writes no unit file. Its sandbox
  gains exactly `ReadWritePaths=-/etc/systemd/system/haseen-console.service.d
  -/var/lib/haseen-console-connector`, and the layer makes both folders. PID 1
  makes the links that enable the units.
- **The command asks the helper too.** `haseen console door drivetek-connect` checks
  its flags as before, starts newt's download and waits for `door.status` to
  say it is done, then sends the request on standard input
  (`haseen-console call --wait 360 door.drivetek-connect.open -`). jq takes the secret
  from its own input, never an argument. A dry run prints the request with
  the secret withheld, and opening prints the passkey code. `--off` sends
  `door.drivetek-connect.close`, after the same prompt as before when the connector
  is someone else's.

## Evidence (2026-12-13)

- A real download, the helper's way: curl with the helper's options in a
  sandboxed transient unit, its output written by systemd to a file the
  unit itself cannot write (`ProtectHome=read-only`):
  `334b44de…b83b18`, the pin for `newt_linux_amd64`. The file runs and says
  `Newt version 1.22.2`.
- systemd opens a `StandardOutput=truncate:` file before the unit's
  namespace: in a user unit with `ProtectHome=read-only` the redirected
  output landed in `~/.cache` while `touch` there said "Read-only file
  system".
- `core/console/tests/binaries.rs`
  `the_drivetek_connect_door_opens_and_closes_from_the_helper`: nothing opens before
  the layer's folders exist; a bad secret is refused before any fetch; a
  download with the wrong hash is thrown away and the door stays closed. The
  open writes the drop-in, a 0600 `newt.env` and the blueprint, and a 0755
  newt. The calls enable the socket and newt, restart newt and arm the
  web half's restart (`--on-active=2`), and a second open fetches nothing.
  Neither the answer, the status nor the audit log holds the secret.
  `claim.door` needs an owner and a network door. Close removes it all, and
  without haseen's connector close is refused until the resource is said to
  be removed.
- `ui::tests::the_drivetek_connect_door_opens_and_closes_from_the_overview`,
  `drivetek_connect::tests` (the pin, the checks, the secret never printed, the
  files' bytes), `tests/test-console.sh` (the command's request, the
  layer's folders, units and sandbox).
- Headless Helium on the rendered Overview, with the door closed and then
  open: the form and the controls (screenshots, not committed).

## Rejected

- **The helper writing unit files** (rendering newt's unit with its path, as
  the command did). The layer installs both units instead, so the helper's
  new write access is one drop-in folder and newt's folder.
- **Building `newt-bin` from the AUR from the helper.** It needs a user
  build and network; the same release file, checked against the same hash,
  needs neither in the helper.
- **Keeping the door's settings in an `EnvironmentFile=` under
  `/etc/haseen/console`.** That avoids a drop-in, but `haseen doctor` runs
  as the user and could no longer read the door's address from the 0700
  folder.
- **Hashing newt on every status.** 90 MB for each Overview load; the hash
  the helper kept, in a folder only root can write, says the same.
- **A code minted by the web half alone.** Codes stay the helper's, in
  `/etc/haseen/console`, as `claim.begin`'s.

## Independent review (2026-12-13)

An independent reviewer read the commit, ran the crate's tests and
`tests/test-console.sh`, and found no privilege escalation and no secret
leak. They checked injection into the drop-in, `newt.env` and the YAML;
`Debug`, errors, the audit log and argv; symlinks and TOCTOU in both
folders; the close order; and the sandbox. Their findings, and what was
done:

| | Finding | Fix | Evidence |
|---|---|---|---|
| 1 | MEDIUM: the web half closes a connection after 30 s (`CONNECTION_LIMIT`), so a long download lost the open's answer and its code while the helper went on | newt downloads in its own unit (`door.newt.fetch`, no `--wait`); the page and the command wait on `door.status`, then open, which only checks the file | `the_drivetek_connect_door_opens_and_closes_from_the_helper`: the open refuses "not downloaded yet" and "still downloading"; no `--wait` in the fetch |
| 2 | LOW-MEDIUM: `door.status` waited 120 s and the helper's lock was held for the whole download | status keeps the 5 s wait; nothing in the helper waits for curl | as 1 |
| 3 | LOW: a door's code replaced a reset code made with `sudo haseen console claim --reset` | an unexpired reset code is kept: the open mints none, `claim.door` refuses | `owner::tests` `reset_waiting` |
| 4 | LOW: a failed step left the drop-in and credentials, a door that looked open | the files and both units are put back as they were | the binary test's `enable-fails` |
| 5 | LOW: a newer pin never reached a running connector | the card says newt is not the pinned version and offers **Update newt** (`door.newt.update`) | `ui::tests` `newt-update` |
| 6 | LOW: a connector from plan 280's command (`newt-bin`, `/usr/bin/newt`) goes dark after the layer re-applies its unit | the layer warns and says to open the door again from the Overview; `haseen doctor` already names the missing newt. No machine had the connector (luna's door was never opened) | `tests/test-console.sh` "an old connector is told" |
| 7 | LOW, and a design point: `claim.door` did not check the door was open; a session taken over within the five-minute window could point the door at another Drivetek Connect and take a code | `claim.door` refuses a closed door; the open and the code need a passkey check from the last minute | the binary test's "not open"; `fresh_writer` |
| 8 | LOW: an upper-case server passed the page and failed the helper; `--off --dry-run` still asked; the command and the helper judge "ours" differently after a partial open | the page lowercases it; a dry run says what it would ask; the third is left (a different prompt, no harm), and 4 makes a partial open rare | `tests/test-console.sh` |
| 9 | LOW (plausible): two restarts in one second share a unit name | four random bytes in the name | — |
| 10 | LOW (plausible): a fetch unit left loaded blocks the next | a running fetch is reported, not started again; `--collect` unloads a failed one | as 1 |

The reviewer also noted that downloading a pinned release is outside
CLAUDE.md's package order (repositories, Chaotic-AUR, `[omarchy]`, then
the AUR). The Rejected section above gives the reason. It is the owner's
call whether to confirm this exception.
