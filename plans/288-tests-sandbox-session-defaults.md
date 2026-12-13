# Plan 288: the test sandbox clears the session's default apps

## Status

- **Priority**: P3
- **Effort**: XS
- **Risk**: LOW. Only `tests/lib.sh`'s `sandbox` changes: four more
  variables are unset. No command changes; CI never had them set.
- **Depends on**: 100 (the affected-test selection), 205 (the agents panel)
- **Category**: tests
- **Planned at**: 2026-12-13, owner request (below)
- **State**: DONE 2026-12-13 (counts under Evidence)

## Decision (owner, 2026-12-13)

While testing plan 287 on luna, twelve checks in `tests/test-agents-panel.sh`
and `tests/test-agents-local.sh` failed, the same way on a clean
`origin/main` (`d728392d`), and passed under `env -u HASEEN_AGENT`. The
owner's request: "fix the HASEEN_AGENT leak in the test sandbox".

## Problem

`haseen setup default` keeps the default browser, terminal, editor and
agent as `BROWSER`, `TERMINAL`, `EDITOR` and `HASEEN_AGENT`
(`bin/haseen-setup-default:31`), exported to the session through uwsm's
env.d. A test run from a shell the session started inherits them.
`haseen-setup-default` reads a default from its env.d file and falls back to
the environment (`bin/haseen-setup-default:243` for the agent), so with
`HASEEN_AGENT=claude` inherited, "no default yet: no star" saw Claude as the
default and `haseen agent list --json` was not `[]`. CI has none of these
set, so it never failed there.

`sandbox` in `tests/lib.sh` already unsets what would let a test reach the
live session (the bus, compositor sockets, the agents' config homes and API
keys); the session defaults were missing.

## Change

`sandbox` unsets `BROWSER TERMINAL EDITOR HASEEN_AGENT`
(`tests/lib.sh:71`). Tests that need one set it themselves, as
`tests/test-crashwatch.sh` and `tests/test-agent-accounts.sh` already do
with `HASEEN_AGENT=claude`.

## Rejected options

- **Unsetting only `HASEEN_AGENT`.** `TERMINAL` and `EDITOR` take the same
  fallback in the same function (`bin/haseen-setup-default:241-242`), and
  `BROWSER` picks the browser of `haseen webapp install`
  (`bin/haseen-webapp-install:139`), so they leak the same way.
- **Unsetting every inherited `HASEEN_*`.** `tests/run.sh` and some tests pass
  `HASEEN_*` settings of their own into the sandbox (`HASEEN_PATH`, the
  `HASEEN_TESTS_*` switches); clearing by prefix would remove them.
- **`env -u HASEEN_AGENT` in the two failing files.** Every other test that
  reaches setup-default would stay exposed.

## Evidence

- With `HASEEN_AGENT` set in the calling shell: `tests/run.sh
  tests/test-agents-panel.sh tests/test-agents-local.sh` 404/404 (392/404
  before, the twelve failures above).
- `tests/lib.sh` is global, so `tests/run.sh --affected` ran every test on
  luna: 25307/25312. The five failures are luna's, not this change's:
  `test-sidecar.sh`, `test-wootingd.sh`, `test-wooting.sh` and
  `test-media.sh` bind sockets under `tests/.out`, and this worktree's path
  (`~/Projects/master-cachyos-quickshellarchy/tests-sandbox-agent-env`) put
  them past the AF_UNIX limit ("AF_UNIX path too long");
  `test-menu-back.sh` met a Quickshell built against Qt 6.12.0 on a 6.12.1
  system. Through a short symlinked path the four socket files and
  `test-menu-back.sh` pass (484/485; the one left compares a path the
  symlink resolves on one side only). CI runs the full suite again.
