# Plan 289: the Pangolin door from the console's Overview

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
  real newt download checked; the independent review below; a live open on
  luna is the owner's)

## Decision (owner, 2026-12-13)

The owner opened `https://console-luna.edge.aloqaili.xyz/` and got
Pangolin's 404, because the door had never been opened: that took a
terminal, `sudo`, a Pangolin site's ID and secret, then `sudo haseen
console claim` for a passkey code. The Overview said only "Network doors
stay closed until the owner opens one on this machine: haseen console
door." The owner's request: "make the workflow work from the dashbaord it
self".

## What it does

- **The Overview's "The Pangolin door" card.** While the door is closed it
  explains the three steps and has a form: the address, the Pangolin server,
  the site's ID and secret (a password field), and the owner's Pangolin email
  and user ID. **Open the door** needs the usual write check: a session, its
  CSRF token and a passkey check from the last five minutes. While the door
  is open the card shows its address, newt's version, site and state, **Add
  a passkey there** and **Close the door**. A viewer who may not write sees
  nothing of it.
- **The answer to opening carries the passkey code.** The web half restarts
  onto its new socket and signs everyone out (sessions live in memory,
  `session.rs`), so the helper mints an "add" code for the Pangolin door in
  the same verb and the page shows it with the address. **Add a passkey
  there** asks for a fresh code later (`claim.door`), for an open door only.
  A reset stays root's, on the machine (`claim.begin`, unchanged).
- **The helper does the work** (`core/console/src/pangolin.rs`):
  - `door.status` reads the door's drop-in and the connector's files, never
    the secret, and whether the layer made the two folders it needs.
  - `door.pangolin.open` checks every value (`pangolin::check`: a full host
    name, a user id without quotes, commas, backslashes or `%`, an `https://`
    server, an alphanumeric site id and secret, an email), then fetches newt
    if it is not already the pinned one. It writes the web half's drop-in
    (the same bytes the command wrote), `newt.env` (0600 from the first byte,
    `write_atomic_mode`) and the blueprint. Then it reloads systemd, enables
    the door's socket and newt, restarts newt, and arms a transient timer that
    restarts the web half two seconds later, after it has answered.
  - `door.pangolin.close` stops and disables newt and removes its files first,
    then the socket and the drop-in. Without haseen's connector it refuses
    unless the owner says the resource is removed (`resource_removed`): the
    freed port could be taken by another local user (plan 280's review,
    finding 11).
- **newt from its release, checked.** The helper cannot build an AUR package
  and has no network. A transient unit with a dynamic user runs curl
  (`--proto =https --proto-redir =https --tlsv1.2`, 200 MB and 280 s at most).
  systemd writes curl's output, as root, into
  `/var/lib/haseen-console-connector/newt.download`
  (`StandardOutput=truncate:`). The helper keeps the file only if its
  SHA-256 is the one `core/console/newt-release.txt` pins for the
  architecture, built into the helper with `include_str!`. That file pins
  the hashes GitHub publishes for newt 1.22.2, the same ones the AUR's
  `newt-bin` pins. The kept hash is written beside newt (`newt.sha256`), so a
  page load does not hash 90 MB.
- **The units are the layer's.** `haseen-console-pangolin.socket` and
  `haseen-console-newt.service` are installed with the console's other units
  and enabled only while the door is open. newt's unit runs
  `/var/lib/haseen-console-connector/newt`, with
  `ConditionPathIsExecutable=`. The helper writes no unit file. Its sandbox
  gains exactly `ReadWritePaths=-/etc/systemd/system/haseen-console.service.d
  -/var/lib/haseen-console-connector`, and the layer makes both folders. PID 1
  makes the links that enable the units.
- **The command asks the helper too.** `haseen console door pangolin` checks
  its flags as before, then sends the request on standard input
  (`haseen-console call --wait 360 door.pangolin.open -`). jq takes the secret
  from its own input, never an argument. A dry run prints the request with
  the secret withheld, and opening prints the passkey code. `--off` sends
  `door.pangolin.close`, after the same prompt as before when the connector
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
  `the_pangolin_door_opens_and_closes_from_the_helper`: nothing opens before
  the layer's folders exist; a bad secret is refused before any fetch; a
  download with the wrong hash is thrown away and the door stays closed. The
  open writes the drop-in, a 0600 `newt.env` and the blueprint, and a 0755
  newt. The calls enable the socket and newt, restart newt and arm the
  web half's restart (`--on-active=2`), and a second open fetches nothing.
  Neither the answer, the status nor the audit log holds the secret.
  `claim.door` needs an owner and a network door. Close removes it all, and
  without haseen's connector close is refused until the resource is said to
  be removed.
- `ui::tests::the_pangolin_door_opens_and_closes_from_the_overview`,
  `pangolin::tests` (the pin, the checks, the secret never printed, the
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

## Independent review

Pending.
