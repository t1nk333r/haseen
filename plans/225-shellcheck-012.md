# Plan 225: Lint passes shellcheck 0.12.0

## Status

- **Priority**: P1
- **Effort**: S
- **Risk**: LOW. Same behaviour in every changed line but one latent bug fix
  (below); the grep changes remove a race.
- **Depends on**: none
- **Category**: tooling
- **Planned at**: 2026-12-07, owner decision (below)
- **State**: DONE 2026-12-07 (branch `ci/shellcheck-0.12`)

## Decision (owner, 2026-12-06)

The owner asked for "a polished shell akin to omarchy" and chose "all 4" of the
polish batch's scopes (plans 218 onward). Every pull request in that batch
fails CI's lint job until lint passes the shellcheck CI now installs, so this
is part of landing the batch.

## Problem

CI's `lint` job installs shellcheck from Arch in `archlinux:latest`
(`.github/workflows/ci.yml`, `ARCH_PACKAGES`). On 2026-12-06 that became
shellcheck 0.12.0 (job 146295330543 of run 47716940663, PR #175: "version:
0.12.0"), and `tools/lint.sh` failed on 49 warnings in 37 files that 0.11.0
accepts. None is in a line PR #175 changed. Running `tools/lint.sh` on `main`
at 02bb006e with the 0.12.0 release binary
(`shellcheck-v0.12.0.linux.x86_64.tar.xz`, sha256
28827970d4166f58329182a0593f506ea54b40e34f18414ff43392baff9dc754) reproduces
all 49: SC2337 26, SC2336 12, SC2115 10, SC2093 1.

## Change

- **SC2337.** `cmd | grep -q PATTERN` under `set -o pipefail` can report
  failure on a match: grep exits at the first match, `cmd` then takes SIGPIPE,
  and pipefail returns its status. The 26 sites now read
  `grep -q PATTERN < <(cmd)`, so only grep's status counts. A failing `cmd`
  that prints nothing still makes grep fail, as before.
  One site changed behaviour (corrected by plan 224): in
  `share/haseen/omarchy/bin/omarchy-cmd-browser-handoff`, `cat` reads the
  system flags file and the user's; with the system file missing, cat exits
  non-zero, and under pipefail the old pipe failed even when the user's file
  held a custom flag, so the handoff went ahead and that flag was ignored.
  Now only grep's status counts: a custom flag makes the handoff exit 1 and
  defer to the launcher, which is what its comment says it does. A latent
  bug fix, not a behaviour-preserving change.
- **SC2336.** `cp -r` becomes `cp -R` (identical in GNU coreutils; `-R` is the
  POSIX spelling).
- **SC2115.** `rm` paths built from a variable in tests use `${var:?}`, so an
  empty variable stops the test instead of reaching `/run` or `/*`.
- **SC2093.** `share/haseen/shell/Compat/bin/ydotool` calls `exec` inside the
  loop that finds the next ydotool on PATH; the `fail` after the loop runs only
  when none is found. One `# shellcheck disable=SC2093` with that reason.

Rejected: pinning shellcheck 0.11 in CI (the image follows Arch, as an owner's
machine does, `ci.yml` header); excluding the new codes in `tools/lint.sh`
(SC2337 names a real race).

## Evidence

- `SHELLCHECK=<0.12.0 binary> tools/lint.sh`: "lint OK"; `tools/lint.sh` with
  the local shellcheck 0.11.0: "lint OK".
- `tests/run.sh --affected origin/main` (90 files, hermetic wrapper): 11343/11343
  passed.
