# Plan 217: The lock tests wait longer for PAM on a loaded runner

## Status

- **Priority**: P3
- **Effort**: S
- **Risk**: LOW. Test-only: two time limits in `tests/test-lock.sh`.
- **Depends on**: 210 (the lock-shake wiring test)
- **Category**: tests
- **Planned at**: 2026-12-02, owner decision (below)
- **State**: DONE 2026-12-02 (branch `omarchy46/lock-test-wait`)

## Decision (owner, 2026-12-02)

The owner wrote "go until you finish everything" for the Omarchy 4.6 batch.
A flaky test in that batch's own work is part of finishing it.

## Problem

CI's post-merge run on `main` at 8b66d133 (pull request #167) failed its
test job: all nine checks of plan 210's lock-shake wiring test in
`tests/test-lock.sh` failed together with `"error": "no answer from PAM"`
(GitHub Actions run 46797282444, attempt 1). The same commit passes
`tests/test-lock.sh` 60/60 on the owner's laptop, and the same job passed
on attempt 2 with no change. The test gives the whole harness a fixed
budget of 300 ticks of a 100 ms Timer (`tests/test-lock.sh`, the
`probe.tick > 300` branch), about 30 s for two PAM rounds, and
`lock_harness` kills Quickshell after 60 s. On a loaded runner one PAM
round took longer than that.

## Change

- The wiring test's ceiling is 1200 ticks (about 120 s of timer ticks,
  more of wall time when ticks run late). It still ends as soon as both PAM
  rounds answer, so a healthy run takes as long as before.
- `lock_harness` lets Quickshell run for 150 s instead of 60 s, above that
  ceiling, so the test's own error is what a stuck PAM reports.

## Rejected options

- **Retrying the harness on "no answer".** That hides a real hang behind
  a second run; a longer ceiling still fails when PAM never answers.
- **Removing the PAM round** in favour of calling the service's failure
  path directly. The test exists to show a real PAM refusal reaches the
  view (plan 210).

## Evidence

| Command | Result |
|---|---|
| `tests/run.sh tests/test-lock.sh` (hermetic wrapper) | 60/60 passed |
