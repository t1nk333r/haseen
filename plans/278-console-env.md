# Plan 278: haseen console, environment variables by scope

## Status

- **Priority**: P3
- **Effort**: S
- **Risk**: MEDIUM. A service's environment can give root (`LD_PRELOAD`,
  `PATH`). Those keys are refused.
- **Depends on**: 275 (the console skeleton)
- **Category**: distribution
- **Planned at**: 2026-12-10 (the owner's private notes), imported 2026-12-11
- **State**: PLANNED 2026-12-11 (Phase 3 of plan 275)

## What it does

The owner picks a scope, and the console says when the change applies:

| Scope | File | Applies after |
|---|---|---|
| Login shells | `/etc/profile.d/haseen-console.sh` | a new login shell |
| The graphical session | `/etc/environment.d/60-haseen-console.conf` | logging in again |
| One service | `/etc/systemd/system/<unit>.d/50-haseen-console.conf` with `EnvironmentFile=` | a service restart |
| `/etc/environment` | an exact line edit only | logging in again |

- Each format has its own writer, because quoting differs. A key must match
  `[A-Za-z_][A-Za-z0-9_]*`, and no value may hold a newline.
- A secret value goes to a 0600 `EnvironmentFile`. It shows masked and never
  appears in `systemctl show`.
- A service scope accepts only allow-listed units, and refuses `LD_*`, `PATH`
  and `*PRELOAD*`.
- A compose app's `.env` was in the first notes. It is left out, because
  haseen machines don't run compose stacks.

## Done when

Each scope is checked in its own shell, session or service in the lab VM.
