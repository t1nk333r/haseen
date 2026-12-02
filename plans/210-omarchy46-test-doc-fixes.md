# Plan 210: The lock-shake wiring test and the remaining audit doc fixes

## Status

- **Priority**: P3
- **Effort**: S
- **Risk**: LOW. Nothing changes on screen. The lock's two views (the
  session-lock surface and the preview window) get their bindings to the
  service from one new component instead of two copies of the same lines.
  Everything else is tests and one plan citation.
- **Depends on**: 207 (the lock shake), 146 (agent accounts' mise message)
- **Category**: tests, docs
- **Planned at**: 2026-12-02, owner decision (below)
- **State**: DONE 2026-12-02 (branch `omarchy46/test-doc-fixes`; test counts
  under Evidence)

## Decision (owner, 2026-12-01 and 2026-12-02)

The owner wrote "Omarchy 4.6" and read a survey of v4.6.0-rc2. Asked "Which
parts of Omarchy 4.6 should haseen take on?", the owner chose "Compatibility
(Recommended)", "Desktop features" and "Agents / local models". Asked "Start
now from rc2, or wait for 4.6.0 final?", the owner chose "Start now on rc2
(Recommended)".

On 2026-12-02 the wave 1 audit came back with 15 confirmed findings and 1
uncertain one, and the owner wrote "go until you finish everything". That
covers fixing every audit finding. This plan fixes two of them, both low:
the untested lock-shake wiring (a "Desktop features" item, plan 207) and
plan 207's wrong line citation. It also fixes a test that reads the host's
`/etc`. The audit did not list that one, but it fails the affected run of
every worker on the owner's laptop (plan 204's Evidence row in
`plans/README.md` records it as "the laptop's mise file in
test-agent-accounts (the same on `main`)").

Standing decisions kept: nothing new on screen, no new plugin, no setting.

## Problem

1. **Nothing tested the lock wiring that makes a wrong password shake the
   field.** Plan 207 put the count in the service (`Service.qml:125`, raised
   at `:346`) and the shake in `LockView.qml` (`:79-88`). Each end was
   tested on its own: the service counts a wrong password (`failedAfterWrong`
   in `tests/test-lock.sh`), and a standalone LockView whose count the test
   sets by hand shakes. The two bindings between them, `Service.qml:471` on
   `main` (43ffde43) and `PreviewWindow.qml:37`, were tested by nothing. The
   audit (`audit-2026-12-02.json`, confirmed, "No test covers the lock's
   wiring") deleted both and test-lock.sh still passed 47/47. The test could
   not simply read the views, because neither one exists in the test's
   offscreen engine. The session-lock surface needs a Wayland compositor
   ("Failed to create wl_display" in the harness output). Loading
   `PreviewWindow.qml` offscreen logs "No PanelWindow backend loaded."
   (`PreviewWindow.qml:10`). And `Scope` does not list its children to QML,
   so the service's `WlSessionLock` surface component cannot be reached from
   a test either: a probe reading `children` got "List doesn't define a
   Count function".
2. **Plan 207 cited the wrong line** for `haseen.workspace_mode`'s in-place
   arrange call: `:354,373`. In `share/haseen/default/hypr/workspace-modes.lua`,
   `:354` is `watch()` and the call `arrange(hl.get_workspace_windows(workspace), nil, true)`
   is at `:357`. The `M.apply` call at `:373` was right. The audit's finding
   gives the plan line as 129. The verifier found the bullet at line 142,
   which is where it is.
3. **test-agent-accounts.sh read the host's `/etc`.** "and says where a plain
   CLI follows it" expects the message for a machine without Omarchy 4.5's
   mise wrapper. `bin/haseen-agent-account-use:69` already checks
   `$(sysroot_path /etc/mise/conf.d/omarchy-agent-accounts.toml)`, but the
   test ran that `use` with `HASEEN_SYSROOT` unset. `sysroot_path` then
   returns `/etc/...` (`share/haseen/lib/common.sh:59`), the host's real file.
   The owner's laptop has that file, so the test failed there (357/358 on
   `main`'s copy, below). It passed in CI, which does not have the file.

## Change

- `share/haseen/shell/plugins/haseen.lock/ServiceLockView.qml` (new): a
  `LockView` with a `service` property. It holds every binding the two views
  shared: `busy`, `message`, `messageText`, `fingerprint`,
  `fingerprintError`, `failedAttempts` (`:20`), and `onSubmitted`. It guards
  each binding on a null service, because the preview's loader sets
  `service` only after it creates the window (`Service.qml` LazyLoader).
- `Service.qml:464-467`: the lock surface builds a `ServiceLockView` with
  `service: root` and keeps its own `onAttemptCancelled` (Escape during a
  check).
- `PreviewWindow.qml:29-34`: the preview builds a `ServiceLockView` with
  `service: win.service`, `preview: true` and keeps its own `onCancelled`
  (Escape closes the preview). Each view's behaviour is unchanged. Before,
  the surface's bindings had no null guard, because `root` was always there.
  Now they share the preview's guarded form, which gives the same values
  whenever the service is set.
- `tests/test-lock.sh`, a new `wiring` harness. It builds a real Service
  (preview mode, PAM stack `pw-deny`, fingerprint off) and a
  `ServiceLockView` on it, locks, and submits a wrong password. Then it
  checks that the service's count is 1, that the view's count follows it,
  and that the view shook. A `shakingChanged` handler records the shake,
  because it lasts only 250 ms and a slow timer tick could miss it. A second
  view built after the first try has the count but does not shake, as a
  second screen should not. With `Theme.reduceMotion` set, a second wrong
  password raises both counts to 2 and nothing shakes. Static checks: both
  `Service.qml` and `PreviewWindow.qml` build a `ServiceLockView` and no bare
  `LockView`, so a refactor back to plain views fails too.
- `plans/207-omarchy46-lock-bar-layout.md`: `:354,373` becomes `:357,373`.
  The lock bullet's "Both views get it (`:471`, `PreviewWindow.qml`)" now
  names `ServiceLockView.qml:20` and the two places that build it, and says
  where the bindings were.
- `tests/test-agent-accounts.sh`: the switching section's first `use` runs
  with `HASEEN_SYSROOT` set to an empty fixture sysroot (`$SANDBOX/no-mise`).
  The case with the wrapper installed already uses its own fixture sysroot
  (the "a launch uses the account chosen now" section). The command needed no
  change: it already reads through `sysroot_path`. The brief asked for that
  read, and it was already there.

## Rejected options

- **Reaching the service's own views in the test** (`Scope`'s children, or
  the `WlSessionLock`'s `surface` component): `Scope` does not list them to
  QML (Problem 1). A debug hook on the service that hands out its view would
  add test-only code to the lock for no user. One shared component is less
  code than the two copies it replaces.
- **A source grep for `failedAttempts: root.failedAttempts`** alone: it
  catches a deleted line but not a binding that reads the wrong value. The
  brief asked for an engine test.
- **A nested Wayland compositor in the test**, so the real surface exists:
  heavy for one binding, and CI has none.
- **Making the whole of test-agent-accounts.sh run in a fixture sysroot**:
  several sections need the real `/proc` (live session pins, lock owners;
  `share/haseen/lib/agent-accounts.sh:356,553,588`). Only this one assertion
  depended on the host's `/etc`. The rest of `/etc` that the covered commands
  read is `/etc/haseen/agents/login-refused` (`agent-accounts.sh:384`), and
  every section that tests it sets its own sysroot.

## Owner steps

- None. After this merges, `haseen update` on IO and luna picks up the lock's
  new file with the rest. The lock looks and behaves as before.

## Evidence

Mutations of the lock wiring, each run with `tests/run.sh tests/test-lock.sh`
under the hermetic wrapper and then reverted:

| Mutation | Result |
|---|---|
| none | 60/60 (47 before this plan) |
| delete `failedAttempts:` from `ServiceLockView.qml` (the view stops following the count) | 56/60: "the service's view follows the count", "and shakes its field", "a view built after it has the count", "with the animations off the count still follows" |
| `Service.qml` builds a bare `LockView` with no `failedAttempts` binding (the audit's mutation) | 58/60: "Service.qml builds its view from ServiceLockView", "and no bare LockView" |
| drop `!Theme.reduceMotion` from `LockView.qml:82` and the `Theme.duration()` around the five swings | 58/60: "nothing shakes with the animations off", "but nothing shakes" |
| drop only `!Theme.reduceMotion` | 60/60: an equivalent mutant. `Theme.duration()` already gives every swing 0 ms while animations are off (`share/haseen/shell/Haseen/Theme.qml:137-138`), so nothing moves either way |
| drop only the `Theme.duration()` calls | 60/60: the `!Theme.reduceMotion` guard still stops the shake |

test-agent-accounts.sh in both states of the host file. The file exists on
this laptop. Hiding it used `bwrap --dev-bind / / --tmpfs /etc/mise/conf.d`.

| Test file | `/etc/mise/conf.d/omarchy-agent-accounts.toml` | Result |
|---|---|---|
| this branch | present (the laptop) | 358/358 |
| this branch | absent (bwrap) | 358/358 |
| `main`'s copy (43ffde43) | present | 357/358: "and says where a plain CLI follows it" |
| `main`'s copy | absent (bwrap) | 358/358 |

Gates:

| Command | Result |
|---|---|
| `tests/run.sh --affected origin/main` (test-agent-accounts, test-core, test-i18n, test-lock, test-notice, test-shell, test-surfaces) | 1112/1112 |
| `tools/lint.sh` | lint OK |
| `tools/check-docs.sh` | check-docs OK |
| gitleaks over the branch range, and the privacy grep | no leaks, nothing printed |
