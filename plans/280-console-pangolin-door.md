# Plan 280: haseen console, the Pangolin door blueprint and migration

## Status

- **Priority**: P3
- **Effort**: S
- **Risk**: MEDIUM. The door must stay a private resource. A public one would
  put a login page on the internet.
- **Depends on**: 275 (the console skeleton), 028 (migration ledger)
- **Category**: distribution, security
- **Planned at**: 2026-12-10 (the owner's private notes), imported 2026-12-11
- **State**: PLANNED 2026-12-11 (Phase 5 of plan 275)

## What it does

- `haseen console door pangolin` installs newt as a system unit on this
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
on install, and the door opens only through a Pangolin client.
