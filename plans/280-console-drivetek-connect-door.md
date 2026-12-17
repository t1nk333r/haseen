# Plan 280: haseen console, the Drivetek Connect door blueprint and migration

## Status

- **Priority**: P3
- **Effort**: S
- **Risk**: MEDIUM. The door must stay a private resource. A public one would
  put a login page on the internet.
- **Depends on**: 275 (the console skeleton), 028 (migration ledger)
- **Category**: distribution, security
- **Planned at**: 2026-12-10 (the owner's private notes), imported 2026-12-11
- **State**: IN PROGRESS 2026-12-12 (Phase 5 of plan 275: the connector
  built and tested in dry runs, its unit checked with `systemd-analyze`;
  the migration landed with plan 275 part 5; a live run against a Drivetek Connect
  server is left, which this machine has no site for)

## What it does

- `haseen console door drivetek-connect` installs newt as a system unit on this
  machine (owner, 2026-12-11, decision 6: one connector per machine). It
  writes the site and the private resource blueprint for
  `console-<host>.<edge domain>`, with the upstream at `127.0.0.1:8743`, granted to
  the claimed owner's user only. The domain, organization and overlay range
  come from config. None of them are in the repository.
- Reusing the LAN's shared sites is rejected. It needs a LAN listener and an
  IP allow-list, which can be spoofed from the LAN, and it ties the desktop to
  those containers being up.
- A migration step gives existing machines the console on `haseen migrate`,
  only where `install.toml` picked the layer.

## Done when

An existing haseen machine gets the console on `haseen migrate` and a new one
on install, and the door opens only through a Drivetek Connect client.

## What is built (2026-12-12)

- **`haseen console door drivetek-connect ... --connector --endpoint URL --site-id
  ID --grant EMAIL`** opens the door as before and installs newt as this
  machine's own system service, `haseen-console-newt.service`:
  - (Replaced by plan 289: the helper downloads newt's release and checks
    it against a pinned SHA-256, and the layer installs newt's unit.)
    newt came from the AUR (`newt-bin`, fosrl/newt's release), the last
    resort, through `pkg_install_aur`: no repository, Chaotic-AUR or
    `[omarchy]` package carries it (checked 2026-12-12). Its path must be
    root's at every level, as the console's binaries must.
  - The site's id, secret and server go to `/etc/haseen/console/newt.env`,
    made 0600 before anything is written to it (`write_root_file` writes,
    then sets the mode); the secret is read on standard input or asked
    for, never an argument, and a dry run prints it withheld.
  - The private resource is a blueprint, `/etc/haseen/console/drivetek-connect-
    blueprint.yaml`, handed to newt as a systemd credential
    (`LoadCredential=`, `BLUEPRINT_FILE=%d/blueprint.yaml`): `mode: http`,
    `full-domain` the console's name, target `127.0.0.1:8744` (the door's
    listener, not 8743 as first planned: part 4 gave the door its own
    port), `users` the owner's email. No `sites:` key: a blueprint applied
    by a site goes to that site (the upstream blueprint docs).
  - The unit runs newt as a `DynamicUser` in its userspace network stack
    with no capability, `ProtectSystem=strict`, its state in
    `StateDirectory=` (`CONFIG_FILE`), and the helper's system call filter;
    `systemd-analyze verify` is clean and `systemd-analyze security` scores
    it 1.3. A Go binary runs under that filter (`gh --version` in a user
    unit).
- **`--off`** removes the connector with the door: the unit, its
  credentials and the blueprint; Drivetek Connect's site is the owner's to delete.
- **`haseen console door`** lists the connector beside the doors.
- **The migration** for existing machines is plan 275 part 5's
  (`share/haseen/migrations/*-console.sh`).

## Decisions and rejected options (2026-12-12)

- **newt, not the upstream CLI.** The upstream docs now show `pangolin up site
  --blueprint-file`, and newt's README says it is being phased out for it.
  newt still ships (1.22.2), reads the same `BLUEPRINT_FILE`, `NEWT_ID`,
  `NEWT_SECRET` and `PANGOLIN_ENDPOINT` from its environment
  (`newtconfig/newtconfig.go`), and is the connector whose header handling
  part 4 checked in its source (`netstack2/client_identity.go`). Moving to
  the CLI waits for that check to be repeated on its code.
- **The secret on standard input**, so it is in no process list, shell
  history or log; a pipe from a password manager works.
- **Users by email**: every blueprint example in the upstream docs grants by
  email; the reference does not say. UNVERIFIED until the live run.
- **What removing the blueprint does in Drivetek Connect is not documented**, so
  `--off` still asks the owner to remove the resource first, as part 4's
  review asked.

## Independent review (2026-12-12)

Reviewed with plan 275's part 5 and plan 279; the connector's findings,
each fixed here:

| # | Finding | Fix | Evidence |
|---|---|---|---|
| 1 | MEDIUM: `haseen layer remove console` left newt tunneling to a port about to be free, which any local user could then take; `--off` then found no door and could not remove newt | removing the layer removes the connector first; `--off` removes haseen's connector whether the door is open or not | `tests/test-console.sh` "removing the layer removes the connector too", "the connector goes with --off" |
| 11 | LOW: `--off` asked for the resource to be removed while newt, which re-applies its blueprint, still ran | with haseen's connector, newt stops first and nothing is asked: no tunnel reaches the freed port | "no prompt about the resource" |

The reviewer could not check the blueprint's schema or newt's
`BLUEPRINT_FILE` offline; both are cited from the upstream docs and newt's
source above, and the live run checks them.
