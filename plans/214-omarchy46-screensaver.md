# Plan 214: The screensaver and idle fixes from Omarchy 4.6

## Status

- **Priority**: P3
- **Effort**: S
- **Risk**: LOW. Both additions ship off. `settings.dbusInhibit` on
  haseen.idle runs a small PyGObject helper that owns
  `org.freedesktop.ScreenSaver`. The `omarchy` screensaver style runs
  Omarchy's native screensaver binary from the `[omarchy]` repository. With
  neither turned on, haseen.idle and haseen.screensaver behave as before.
  The only change everyone gets is new code that does nothing until an
  inhibit flag is set. Two of the three idle fixes were checked and are not
  needed. Tests pin why.
- **Depends on**: 019 (haseen.idle, haseen.screensaver), 082 (suspend and
  battery timeouts), 093 (Omarchy's commands), 128 (Omarchy's toggle), 140
  (the screensaver cycle), 196 (the screensaver's focus watch)
- **Category**: desktop, shell, idle
- **Planned at**: 2026-12-02, owner decision (below)
- **State**: DONE 2026-12-02 (branch `omarchy46/screensaver`; test counts
  under Evidence)

## Decision (owner, 2026-12-01 and 2026-12-02)

The owner wrote "Omarchy 4.6" and read a survey of v4.6.0-rc2. Asked "Which
parts of Omarchy 4.6 should haseen take on?", the owner chose "Compatibility
(Recommended)", "Desktop features" and "Agents / local models". Not chosen:
"System tuning". Asked "Start now from rc2, or wait for 4.6.0 final?", the
owner chose "Start now on rc2 (Recommended)". After the wave 1 audit on
2026-12-02, the owner wrote "go until you finish everything".

This plan is part of **"Desktop features"**. It covers four Omarchy changes:

- the release note "**A native screensaver:** The screensaver is now a
  native Wayland surface from tobi that draws across every display at once
  and disappears as soon as you move the mouse, click, scroll, or press a
  key" (`v4.6.0-rc2.md:61` in the survey's directory; merge ce0ef48a8, pull
  request 16800);
- "Own org.freedesktop.ScreenSaver in the idle service" (5cf57afc6, pull
  request 20606);
- "Re-arm idle timers after changing them" (`v4.6.0-rc2.md:193`; c5f98c652,
  pull request 9570);
- "Do not lock a user who came back during the launch grace" (a87ab405c).

All four commits are ancestors of `v4.6.0-rc2` (`git merge-base
--is-ancestor`).

Standing decisions kept:

- haseen's screensaver service is approved on by default (CLAUDE.md), and so
  is its default style, `ttfx`.
- New behaviour from 4.6 ships off unless CLAUDE.md lists it as approved
  (the batch's wave 2 rule). So both new behaviours are opt-in, and the Owner
  steps below say how to turn them on.
- Packages come from a repo, Chaotic-AUR or `[omarchy]`, never vendored and
  never the AUR. No blur. No polling under 2 s.

## Problem

1. **Nobody owns `org.freedesktop.ScreenSaver` on a haseen session.**
   `grep -rnI 'freedesktop.ScreenSaver\|/ScreenSaver' bin share tests docs`
   on `main` printed nothing. haseen installs no hypridle either: grep of
   the layer package lists found none. haseen.idle honours only the Wayland
   idle-inhibit protocol, through `IdleMonitor.respectInhibitors`.
   Omarchy's commit message lists the clients that use the D-Bus name
   instead:
   - Chromium, Chrome, Brave, Electron, Steam and xdg-desktop-portal-gtk use
     `/org/freedesktop/ScreenSaver`;
   - Firefox, Zen and VLC use `/ScreenSaver`.

   With no owner, those requests fail with ServiceUnknown, "so the
   screensaver and lock fire over playing video". Omarchy's fix is a Python
   helper, `shell/plugins/services/idle/screensaver.py@v4.6.0-rc2`, run as a
   child Process of the idle service (`Service.qml@v4.6.0-rc2:335-356`).
   Its inhibits stop idle (`:29,54-57`) and stop an idle-launched
   screensaver (`:260-268`).
2. **Omarchy's screensaver became a separate binary.**
   `bin/omarchy-launch-screensaver@v4.6.0-rc2:6` is one line:
   `exec /usr/lib/omarchy-screensaver/omarchy-screensaver "$@"`. The
   terminal and ttfx launcher is gone (the merge deletes 86 lines of it and
   `bin/omarchy-screensaver`). The package comes from omarchy-pkgs
   (`pkgbuilds/omarchy-screensaver/PKGBUILD`, master 40bdaf84):
   - version 1.3.1, `license=('MIT')`, built from
     `github.com/omacom/omarchy-screensaver` tag `v1.3.1` (`:1-13`);
   - `depends=('gcc-libs' 'glibc' 'libxkbcommon' 'fontconfig')` (`:8`), so
     neither `omarchy` nor `omarchy-settings` comes with it;
   - the binary installs to `/usr/lib/omarchy-screensaver/` (`:32`);
   - `release/owners.json:341` publishes it for x86_64 and aarch64.

   Omarchy installs it with `install/omarchy-base.packages@v4.6.0-rc2:114`
   and migration 1793108054 (`omarchy-pkg-add omarchy-screensaver`). haseen
   keeps that migration sealed (plan 203). Upstream's README at v1.3.1
   (fetched read-only) says:
   - it draws the branding text with ttfx effects in one wlr-layer-shell
     overlay per display;
   - it exits on any input or on SIGTERM, SIGINT, SIGHUP or SIGQUIT;
   - `force` skips its checks of Omarchy's `screensaver-off` toggle and the
     lock;
   - `--input PATH` draws another file.

   Its LEARNINGS.md says the frames are drawn on the CPU (fontdue) into
   SHM buffers at up to 120 Hz, redrawing only the cells that changed, with
   an opaque region so the compositor skips blending what is underneath.
   haseen's screensaver already has two styles
   (`share/haseen/shell/plugins/haseen.screensaver/Service.qml`):
   - `native`, QML: one `PanelWindow` per screen through `Variants`, so every
     display at once; keys and clicks end it, and so does any input after a
     1 s ext-idle-notify arm (`:250-253`). That already matches 4.6's
     description.
   - `ttfx`, the default: haseen's port of Omarchy's old launcher. It opens
     one fullscreen terminal per monitor, one after another, and needs ttfx
     from the AUR or `[omarchy]` and a supported terminal
     (`bin/haseen-screensaver`). Each terminal runs ttfx at
     `--frame-rate 120` (`:194`).
3. **Re-arm (c5f98c652).** Omarchy's single `IdleMonitor` changed its
   `timeout` in place. Quickshell's replacement notification could land at
   the old address, and `isIdle` never fired again. The fix pulses the
   monitor off and retimes only while the user is active
   (`Service.qml@v4.6.0-rc2:31-44,273-287`). haseen never changes a
   monitor in place. Each monitor is its own object, keyed by name,
   timeout and inhibitor flag, and a new key makes a new object
   (`share/haseen/shell/plugins/haseen.idle/Service.qml:46-52`, plan 019).
   During a screensaver cycle, the lock and dpms keys come from the
   timeouts the cycle started with (plan 140), so a settings change does
   not touch their counts. `tests/test-idle.sh` already covers this
   (`s-set-screensaver`, `s-set-lock`, and the service step "a settings
   change during the cycle keeps the same lock and dpms monitors"). **Not
   haseen's bug.**
4. **The launch grace (a87ab405c).** Omarchy ignores activity for 3 s after
   it launches the screensaver. Its lock deadline is a plain timer, so it
   could fire inside the grace on a user who had just pressed a media key.
   The fix treats the user as back (`Service.qml@v4.6.0-rc2:295-304`).
   haseen has no grace timer and no lock deadline timer. During the cycle,
   the lock is an input-only ext-idle-notify monitor that counts the time
   left, `lock:<lockAfter - screensaverAfter, at least 1>:0`
   (`IdleLogic.js:149-163`). Any input, a bound media key included,
   restarts its count, so it never locks someone who is pressing keys.
   **Not haseen's bug as Omarchy had it.** A related limitation is
   already documented in plan 140 (`plans/140-idle-screensaver-cycle.md:210`,
   "A return within the first second"). Input in the first second of a
   cycle is not seen as a return, so the lock still comes once the user has
   been quiet for the time left.

## Change

### haseen.idle: `org.freedesktop.ScreenSaver` (opt-in)

- `share/haseen/shell/plugins/haseen.idle/inhibit.py` is new, adapted from
  Omarchy's `screensaver.py` (MIT notice in its header, NOTICE.md row). It
  keeps upstream's behaviour:
  - both object paths are answered;
  - cookies are random, nonzero and never repeated;
  - only the caller that took an inhibit can release it;
  - a caller's inhibits go away when its unique bus name leaves the bus;
  - at most 256 inhibits are outstanding;
  - `org.freedesktop.PowerManagement` stays unowned, so background audio
    cannot pin idle off;
  - the helper exits when the shell's stdin pipe closes, and exits 78 with
    no session bus.

  haseen's changes:
  - The name is requested with `ALLOW_REPLACEMENT` and queued. The helper
    waits behind an owner that already holds it (a desktop's own idle
    daemon) and gives it up to one that asks. Upstream used no flags, so it
    queued but refused replacement.
  - Each JSON line carries `owned`, and losing the name drops the inhibits,
    since calls no longer reach the helper.
  - It exits 69 without PyGObject, so the service warns once and does not
    restart it.
- `IdleLogic.timeouts` takes `flags.inhibited`. With `respectInhibitors`
  (the default), every timeout is 0. Without it, only suspend is 0: the
  same as a Wayland idle inhibitor, which haseen's suspend monitor always
  honours (`IdleLogic.js:41-54`). The monitors are removed rather than
  paused, so the existing removal path does the rest:
  - an inhibit that arrives during a screensaver cycle ends the cycle and
    dismisses the screensaver, as Omarchy's `onAppInhibitedChanged` does;
  - displays the service had turned off come back on, as with Stay Awake
    (plans 019 and 140).
- `share/haseen/shell/plugins/haseen.idle/Service.qml`:
  - `settings.dbusInhibit` (manifest default `false`) starts the helper,
    and turning it off stops it;
  - the helper is `/usr/bin/python3` with an open stdin;
  - `_applyInhibitors` parses its lines;
  - an unexpected exit clears the inhibits and restarts the helper 5 s
    later, through a `haseen:ui-timeout` Timer that is not a poll;
  - exits 69 and 78 give up with one warning;
  - the debug state lists `dbusInhibit`, `busOwned` and `appInhibitors`.
- PyGObject (`python-gobject`, an official repo package) is not added to a
  layer, because the setting ships off. The Owner steps install it before
  turning the setting on.

### haseen.screensaver: the `omarchy` style (opt-in)

- `haseen screensaver style omarchy` saves the style. It warns, without
  refusing, when `/usr/lib/omarchy-screensaver/omarchy-screensaver` is
  missing (read through `sysroot_path`).
- `haseen screensaver --style omarchy` and the `screensaver` IPC target's
  `start("omarchy")` show it once.
- The service starts `haseen screensaver --omarchy-run` as a child Process.
  That command execs the binary as `force --input <haseen's branding
  text>`. The service has already checked haseen's off switch and the
  lock, so `force` skips the binary's own checks, which read Omarchy's
  toggle. The branding text is the same file the ttfx style draws.
- The binary exits 0 on input, and that ends the screensaver. `dismiss()`
  (haseen.idle's lock, the 1 s arm monitor) sends SIGTERM by setting
  `running = false`. The binary handles SIGTERM and shows the cursor
  again.
- A missing package, or a binary that fails, falls back to `native`, as a
  failed ttfx launch does. It runs `--stop` once so a cursor the binary
  hid comes back.
- **GPU and CPU cost.** While shown, the binary animates at up to 120 frames
  a second on every display. Each changed frame is drawn on the CPU into SHM,
  and the compositor uploads the damaged cells and draws one opaque surface
  per output, with no blending underneath (upstream LEARNINGS.md).
  - That is expected to be less work than the default `ttfx` style, which runs a terminal
    per monitor parsing and rendering the same 120 fps output.
  - It is far more than `native`, which repaints one card every 2 s.
  - Nothing runs while the screensaver is hidden. No blur, no shader, and no
    Timer is added.
- The `ttfx` default and its terminal launcher are unchanged.

### Docs

- `docs/architecture.md`: the `screensaver` IPC row lists `omarchy`.
- `handoff.md`: the screensaver row lists the new style, `inhibit.py` and
  this plan.

### Not changed

- `share/haseen/omarchy/commands.tsv`: `omarchy-launch-screensaver`
  (`translate`, "starts haseen's screensaver; force overrides the off
  switch") is still accurate, and 4.6's new options (`--effect` and
  others) are ignored, as before. So are `omarchy-toggle-screensaver` and
  `omarchy-branding-screensaver`.

## Rejected options

- **Make `omarchy` the default style, or prefer the binary inside `ttfx`
  whenever it is installed.** Either one changes what the approved default
  shows without the owner choosing it. The wave 2 rule keeps new 4.6
  behaviour off.
- **Install `omarchy-screensaver` with the desktop or omarchy-repo layer.**
  The owner approves default packages one by one (CLAUDE.md), and this one
  is not on the list.
- **Vendor or build omarchy-screensaver.** Both are forbidden: packages come
  from a repo through `pkg_install`. `[omarchy]` ships it prebuilt, and its
  dependencies stay clear of `PKG_DENY`.
- **Port the binary's drawing to QML.** It would be a second full-screen
  120 fps animation to maintain, in QML. `native` already gives 4.6's
  behaviour (every display at once, any input ends it) at a fraction of the
  cost.
- **Ship `dbusInhibit` on.** It changes what every video player and browser
  can do to the lock. The owner decides, per the wave 2 rule.
- **Own the name with `REPLACE_EXISTING` or `DO_NOT_QUEUE`.** The first
  takes the name from another owner, which the brief forbids. The second
  gives up for the whole session if the name is busy at login.
- **Count D-Bus inhibits only for the screensaver, as Omarchy's idle
  service effectively does** (it has no dpms or suspend monitors).
  haseen's `respectInhibitors` already means "do nothing while an app holds
  an idle inhibitor". A D-Bus inhibit that left the lock or the displays
  counting would contradict it.
- **Port the re-arm pulse.** No haseen monitor is ever retimed in place, so
  there is nothing to pulse (Problem 3).
- **A launch-grace check, or ending the cycle when the presence monitor's
  first idle comes late** (late would mean there was input in its first
  second). haseen's lock already never fires on input (Problem 4). The
  late-idle check would also dismiss the ttfx style if Hyprland counts the
  launcher's monitor-focus cursor warps as activity, which this plan
  could not check without a compositor. Plan 140's documented limitation
  stays.
- **A menu row for the new style.** The menu (`share/haseen/default/
  menu.jsonc:133-134`) belongs to another plan, and a style that needs a
  package first is better chosen from the command line.

## Owner steps

- After this merges, on IO and luna: run `haseen update`, then reload the
  shell (`haseen shell restart`). Nothing changes until one of the two steps
  below.
- **Browsers and players holding off the screensaver and lock** (off by
  default):
  1. `haseen install package python-gobject` (official repo).
  2. `echo '{"settings":{"dbusInhibit":true}}' | haseen plugin settings haseen.idle`.
  3. Check: play a video in Helium, then run `busctl --user status
     org.freedesktop.ScreenSaver`. It should name the shell's python
     helper. With `debugIpc` on, `qs -p "$HASEEN_PATH/shell" ipc call
     haseen.idle state` lists the inhibit, and the screensaver should not
     start while the video plays.

  If another program already owns the name (`busctl --user status
  org.freedesktop.ScreenSaver` shows it), the helper waits behind it.
- **Omarchy's native screensaver** (off by default; needs the
  `omarchy-repo` layer):
  1. `haseen install package omarchy-screensaver`.
  2. `haseen screensaver style omarchy`.
  3. Try it with `haseen screensaver --force`. It should cover every display
     at once and end on the first mouse movement or key.

  To go back: `haseen screensaver style ttfx`.
- Live checks that this plan could not run, since no compositor was
  available: the binary's SIGTERM path showing the cursor again, and
  Helium's inhibit reaching the helper.

## Evidence

- Omarchy at `v4.6.0-rc2` (c3bc97e5), read with `git show` and `git diff
  ce0ef48a8^1 ce0ef48a8`: the files and lines cited above. The omarchy-pkgs
  clone at 40bdaf84: `pkgbuilds/omarchy-screensaver/PKGBUILD`,
  `.omarchy/package.json` (source `local`, watching
  `github: omacom/omarchy-screensaver`) and `release/owners.json:341`.
  omarchy-screensaver's README.md, LICENSE (MIT, "Copyright (c) 2026
  Tobias Lütke"), Cargo.toml and LEARNINGS.md at tag v1.3.1, fetched
  read-only from raw.githubusercontent.com. Nothing was built or run.
- Failing first: `tests/test-omarchy46-idle.sh` against `main`'s code gave
  9/35. The 26 failures were every D-Bus, `dbusInhibit` and `omarchy`-style
  check. The 9 that passed include the three parity checks, re-arm (two) and
  launch grace (one), which pin Problems 3 and 4 as not haseen's bugs.
- Tests after the change:

| Command | Result |
|---|---|
| `tests/run.sh tests/test-omarchy46-idle.sh` | 35/35 (the D-Bus helper on a private `dbus-run-session` bus) |
| `tests/run.sh tests/test-idle.sh` | 137/137 (9 new service checks for the inhibit path) |
| `tests/run.sh tests/test-ambient.sh` | 272/272 |
| `tests/run.sh --affected origin/main` (71 of 186 test files) | 7002/7007 from the worktree's real path. The 5 failures: `test-media.sh`, `test-menu-back.sh` and `test-wooting.sh` aborting on "AF_UNIX path too long" / "Failed to start IPC server" from the long worktree path, and two `test-keyboard.sh` OSD checks that read the lock-key events one step late (a timing slip; that test reaches neither plugin) |
| those four files rerun under a short `bwrap` bind | 420/420 |
| `tools/lint.sh`, `tools/check-docs.sh`, `tools/affected-tests.sh --check` | lint OK, check-docs OK, every file covered |

## Review

Claude Sonnet 5.5 approved the first head of pull request #170 with no
blocker or should-fix. Two of its nits are taken: a helper that gave up
(exit 69 or 78) is retried when `dbusInhibit` is turned off and on again,
so installing `python-gobject` no longer needs a shell reload
(`tests/test-idle.sh`, "turning the setting off and on again retries a
helper that gave up"); and the helper's path is URL-decoded, for an install
path with spaces. The cost comparison with `ttfx` is now worded as
expected, not measured. Left as recorded: a late exit of a dismissed
`omarchy` run racing a fast re-show (harmless: it falls back to `native`),
and the package's own behaviour (`force`, SIGTERM, the cursor), which is an
owner step on a live session.
