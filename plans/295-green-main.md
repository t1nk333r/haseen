# Plan 295: make main green: the lock's PAM hang, the session's Qt backend, short socket paths

## Status

- **Priority**: P1
- **Effort**: S
- **Risk**: LOW. Tests only, no product code. The change is in `tests/lib.sh`
  and `tests/run.sh`, which every test sources, so the affected selection
  widens to every test file. The runtime dir moves out of `tests/.out` to a
  short directory under `/tmp`, and `$SANDBOX/run` stays as a link to it.
- **Depends on**: 100 (the affected selection), 176 (CI runs it on main),
  210 (the lock's wiring harness), 217 (the lock's PAM ceilings), 288 (the
  sandbox's session defaults)
- **Category**: tests, CI
- **Planned at**: 2026-12-16, "This week" lane
- **State**: DONE 2026-12-16 (tests below)

## The request

CI runs only the tests a change affects (plan 176), so failures on `main`
stay hidden. Find the root cause of three failures and fix it:

1. `tests/test-lock.sh` failed 9 checks in the last full run on `main`
   (run 49118396288, 2026-12-13, commit 6711dba0, 25,641 of 25,650).
2. Three VAPT suites fail the same 19 checks on `main` (plan 294's test
   record, plan 291's before it).
3. Unix socket paths go over the 108-byte limit when the tests run from a
   worktree (`test-menu-back.sh`, plans 162–218).

## 1. The lock: PAM never answers (a CI flake, test side)

**What failed.** The wiring harness (plan 210, `tests/test-lock.sh`, the
checks from "the service's view loads" to "but nothing shakes") printed
`{"error":"no answer from PAM"}` after its 1200-tick ceiling. The other
assertions read fields the error result does not have, so all 9 failed
(`gh run view 49118396288 --log-failed`: `actual: no answer from PAM`, then
eight `actual: null`).

**Not a commit.** 6711dba0 (plan 288) only unsets `BROWSER TERMINAL EDITOR
HASEEN_AGENT` in the sandbox. The full run just before it, 49109276079 on
cb13f9e9, passed 25,650 of 25,650, including `test-lock.sh` in 2 min 53 s.
In the failing run the file took 4 min 51 s. The extra two minutes are the
harness's 120 s ceiling, so PAM never answered one conversation. The same
"no answer" shape failed this file in run 44080129050 (2026-11-17, `actual:
fingerprint success did not unlock`). Plan 217 raised the ceilings for "a
loaded CI runner" (a7373172), but a longer ceiling cannot help a
conversation that never ends. Locally the file passes, 71/71, and still
passes in 184 s under 80 busy processes.

**Root cause, reproduced.** Quickshell 0.3.2 runs each PAM conversation in a
`fork()`ed child of the multithreaded shell. The child never calls `exec`
and calls libpam directly (`src/services/pam/subprocess.cpp:40-59`,
`PamSubprocess::exec`). A stress harness ran 3000 `pw-deny` conversations
in one `qs` (the harness's PamContext settings, offscreen, no load), and 18
never answered (`STRESS rounds=3000 hangs=18`). A core of a hung child
(SIGABRT, `coredumpctl info`) shows a single thread at:

```
__lll_lock_wait_private (libc.so.6)
n/a (libc.so.6 + 0xf3aa4)      # in tzset's code (nearest symbol tzset+0x254)
n/a (libc.so.6 + 0x14a3ef)     # vsyslog
__syslog_chk (libc.so.6)
pam_vsyslog / pam_syslog (libpam.so.0)
… quickshell PamContext.start
```

`syslog` stamps its message with `localtime`, which takes glibc's tzset
lock. glibc does not reset that lock in a fork child. So when another
thread of the shell is formatting a time at the moment of the fork, the
child waits on the lock forever. The child logged anything at all only
because of the test: its scratch PAM directory had no `other` file. Every
conversation's `pam_start_confdir` logged `PAM _pam_init_handlers: no
default config other` (`journalctl`, one line per round). With
`$PAM/other` present, the same 3000 rounds ran with 0 hangs, a worst
answer of 2 ms, and no syslog line.

**Fix.** `tests/test-lock.sh` writes `$PAM/other`, with every management
group set to `pam_deny`, next to its scratch services. The comment there
records the cause.

**The product.** The deadlock is in Quickshell, and a real lock is exposed
to it whenever a PAM module in the system's stack logs from the child, for
example `pam_unix` logging a failed password. On luna the stack has an
`other` file, so `pam_start` does not log. The exposure is a wrong
password that stays at "Checking…" until Escape. `cancelAttempt()`
(`share/haseen/shell/plugins/haseen.lock/Service.qml`, Escape, covered by
the `pw-hang` check in `tests/test-lock.sh`) already recovers the field,
and the session stays locked. Haseen does not fork for PAM and cannot fix
Quickshell's child, so no product code changes here. An automatic password
timeout would be new behavior: slow modules (`pam_faildelay`, network
auth) legitimately go quiet, and a retry could count twice against
faillock (plan 290). That decision is left to the owner.

## 2. The VAPT suites: the session's QT_QUICK_BACKEND (local only)

**What failed.** `test-vapt-panel-conformance.sh` (12),
`test-vapt-security-ui.sh` (5) and `test-vapt-ui-adversarial.sh` (2), which
make the 19. Each one runs a bare `qml` or `qmltestrunner` window
offscreen, and each run aborted with exit 134:

```
QRhiGles2: Failed to create temporary context
Failed to create QRhi on the render thread; scenegraph is not functional
```

**Root cause.** The owner's session exports `QT_QUICK_BACKEND=rhi` (and
`QT_QPA_PLATFORM=wayland;xcb`), and `sandbox` passed both through. The
adversarial harness, run by hand in the sandbox's environment, exits 134
with `QT_QUICK_BACKEND=rhi` and 0 without it, and nothing else changes the
result. Clean `env -i` runs with each session variable added one at a time
showed only `QT_QUICK_BACKEND` breaking it. Unset, Qt picks a scene graph
the offscreen platform can serve. CI's runner never has the variable and
sets `QT_QPA_PLATFORM=offscreen` itself (`.github/workflows/ci.yml`, the
`runuser … env QT_QPA_PLATFORM=offscreen` line), which is why CI passed
these suites. The suites have never set a backend, since plan 088
(59e5e6d9). The 67 test files that pin `QT_QUICK_BACKEND=software` never
saw the problem.

The same leak aborted `tests/test-idle.sh` (exit 134) on a clean
`origin/main` checkout, which another worker in the batch reported. It
passes 138/138 there under `env -u QT_QUICK_BACKEND`, and 138/138 with
this fix.

**Fix.** `sandbox` exports `QT_QPA_PLATFORM=offscreen` and unsets
`QT_QUICK_BACKEND QSG_RHI_BACKEND QSG_RENDER_LOOP`, so a test sees CI's Qt
environment. A harness that wants a backend still sets it on its own
command line.

## 3. Socket paths over 108 bytes (local, deep checkouts)

**What failed.** `test-menu-back.sh`, 0/1 here: `Failed to start IPC server
on path "…/tests/.out/menu-back/run/quickshell/by-id/q72v1oyv3qt/ipc.sock"`.
That path is 143 bytes from this worktree, and `sun_path` holds 107 plus
the NUL. The 23 test files that already made their own short runtime dir
(for example `tests/test-themegen-keys.sh:30-37`) did it one at a time.
Every other file that starts `qs`, and every fake daemon bound under
`$SANDBOX`, depended on how deep the checkout was. The sidecar's
`$SANDBOX/play.sock` was 107 bytes from this worktree.

**Fix, in one place.** `tests/run.sh` gives each test file a directory
from `mktemp -d /tmp/h.XXXXXX` (`HASEEN_TEST_SHORT`) and removes it when
the file ends, and again on exit. `/tmp` is used, not `TMPDIR`, which may
be a long disk-backed path. `sandbox NAME` makes
`SANDBOX_RUN=$HASEEN_TEST_SHORT/NAME` (0700), exports it as
`XDG_RUNTIME_DIR`, and links `$SANDBOX/run` to it, so files a test reads
under `$SANDBOX/run` (`haseen-lock-held`, the boot-partition lock, the
capture token) are still found there. Without `HASEEN_TEST_SHORT`,
`sandbox` keeps the old `$SANDBOX/run`. qs's IPC socket from the same
worktree is now about 61 bytes.

The test files that named the runtime dir for a socket now name
`$SANDBOX_RUN`:

- every `XDG_RUNTIME_DIR="$SANDBOX/run"`, `mkdir`/`chmod "$SANDBOX/run"`
  and `mktemp -d "$SANDBOX/run.XXXXXX"` (now `"$SANDBOX_RUN/r.XXXXXX"`),
  in 33 files;
- `tests/test-sidecar.sh`: `play.sock`, `late.sock` and the no-socat
  runtime dir. Its golden `--help` mask also replaces `$SANDBOX_RUN` with
  `SANDBOX/run`, so `core/sidecar/tests/golden/flags.out` is unchanged;
- `tests/test-wootingd.sh`: the daemon's `d.sock`, and `tests/test-wooting.sh`:
  its stale `dead.sock` (106 bytes plus the NUL from this worktree: `AF_UNIX
  path too long` in the first full run of this change);
- `tests/test-media.sh`: the fakebus socket and its escaped spelling
  (`$SANDBOX_RUN/../<name>/bus`, the same escape as before).

The 23 files with their own short dir keep it. They still work, and
changing them would be churn without a cause.

## Rejected

- **Per-test short dirs only, as the brief suggests.** This would mean about
  40 copies of the same `mktemp` and `trap` lines, with traps that clash with
  the tests' own `EXIT` traps (24 files set one). A new test would also hit
  the limit again. Doing it once in `sandbox` and `run.sh` covers them all.
- **Moving the whole sandbox to /tmp.** This loses the post-mortem
  `tests/.out` that a failure leaves, and puts large VAPT trees on a tmpfs
  that may be small (CLAUDE.md's VAPT note).
- **Pinning `QT_QUICK_BACKEND=software` in the three VAPT suites.** This
  fixes the symptom and leaves every other bare-Qt harness exposed to
  whatever the session exports. It also stops matching CI, which runs them
  on Qt's default.
- **Raising the lock harness's ceilings again (plan 217's approach).** A
  conversation whose child is deadlocked never answers.
- **Fixing Quickshell's fork, or an automatic retry in the lock.** The
  first is upstream code (the owner's rule: no upstream work). The second
  is a product decision with a faillock cost (above).

## Tests

All runs are from this worktree, where the paths are 143 bytes deep.

- Before: `test-lock.sh` 71/71 (the flake does not show locally),
  `test-vapt-panel-conformance.sh` 2/14, `test-vapt-security-ui.sh` 9/14,
  `test-vapt-ui-adversarial.sh` 0/2, `test-menu-back.sh` 0/1.
- After, each file on its own: `test-vapt-panel-conformance.sh` 14/14,
  `test-vapt-security-ui.sh` 133/133, `test-vapt-ui-adversarial.sh`
  85/85, `test-menu-back.sh` 36/36, `test-media.sh` 46/46,
  `test-sidecar.sh` 78/78, `test-wootingd.sh` 25/25, `test-trigger.sh`
  399/399, `test-lock.sh` 71/71, `test-idle.sh` 138/138 (aborted with
  exit 134 on `main` under the session's backend). No `/tmp/h.*` directory is left behind.
- The PAM stress harness, before and after the `other` file: 18 hangs and
  then 0 in 3000 conversations.
- `tests/run.sh --affected`: `tests/lib.sh` and `tests/run.sh` are global,
  so the selection is every file: 25728/25729. The one failure was
  `test-wooting.sh`'s `dead.sock` (above). After that fix,
  `tests/test-wooting.sh` on its own: 300/300. The other `$SANDBOX/*.sock`
  names in the tests are plain files or absent paths and are never bound.
