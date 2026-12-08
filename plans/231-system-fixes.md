# Plan 231: Lock, OSD, gestures, computer and monitor-settings fixes from the plugin re-audit

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. Five small fixes, each in one plugin. The only shared file
  is `share/haseen/shell/Haseen/Sidecar.qml`, which gains one read-only
  property (`starting`); because it sits under `Haseen/**`, the affected
  test selection widens to every test that covers that tree (67 files).
- **Depends on**: 077 (`haseen brightness`), 079 (haseen.osd), 098 and 212
  (haseen.monitor-settings), 162 and 165 (the computer panel), 215
  (haseen.gestures' panel switches), 221 (the lock as Omarchy 4.6 draws it)
- **Category**: shell, plugins
- **Planned at**: 2026-12-08, owner decision (below)
- **State**: DONE 2026-12-08 (branch `plugins/system-fixes`; test counts
  under Evidence)

## Decision (owner, 2026-12-08)

The owner first asked about the forked plugins: "there are movemet on
plugin i forked see which is which and tell me". After the coordinator's
report, the owner said:

> start
> and reaudit all of the plugins and do easy wins and QoL changes

This plan is the system group's part of that re-audit. The audit
(`audit-system.md` in the batch's working notes, read-only on `e36d543d`)
read haseen.calendar, computer, display, monitor-settings, nightlight,
screensaver, gestures, stage, background, session, security, osd, polkit
and lock end to end. It found five things to fix and three questions for
the owner; it found nothing to act on in calendar, session, nightlight,
screensaver, stage, background, polkit and security. Model allocation is
the owner's standing choice for haseen: Opus builds, Sonnet reviews.

The coordinator's brief for this plan: implement all five findings; for the
OSD, add the `level` IPC and call it from `haseen brightness` for keyboard
and DDC devices only, and leave the `omarchy-osd` shim as it is.

Every cited line was rechecked on `e36d543d` (origin/main when this branch
started) before the change; all five findings reproduced, none was dropped.

## Findings, fixes and tests

| # | Finding | Fix | Test (before → after) | Commit |
|---|---------|-----|-----------------------|--------|
| 1 | haseen.lock: after a VT switch the field never takes the keyboard back | `restoreFocus()` on every `Window.onActiveFocusItemChanged`, deferred with `Qt.callLater`, and at creation | `tests/test-lock.sh` 70/71 → 71/71 | lock: give the field the keyboard back after a vt switch |
| 2 | haseen.osd: keyboard backlight keys and DDC brightness show no card | `osd level(kind, percent)` IPC; `haseen brightness up\|down` calls it for the first keyboard or DDC device | `tests/test-brightness.sh` 176/180 → 180/180, `tests/test-keyboard.sh` 46/50 → 51/51 | osd: show the keyboard backlight and ddc monitor levels |
| 3 | haseen.gestures: a switch toggles only on its 36 x 18 px track | the row's MouseArea covers the whole row, with a pointing hand and the accent border under the pointer | `tests/test-gestures.sh` 212/214 → 214/214 | gestures: let the whole switch row take the click |
| 4 | haseen.computer: "haseen-sidecar is not running" while the panel starts it | `Sidecar.starting`; the panel says "Starting haseen-sidecar…" meanwhile | `tests/test-computer.sh` 81/83 → 83/83 | computer: say the sidecar is starting while the panel starts it |
| 5 | haseen.monitor-settings: a refused brightness write leaves the slider where it was dragged | a non-zero exit with nothing queued sets "%1 did not accept the change" and reads the levels again; the next write that lands clears it | `tests/test-monitor-settings.sh` 76/78 → 78/78 | monitor-settings: put a refused brightness write back and say so |

Each test was written first and failed on the old code with the counts on
the left (for finding 1, the test ran against `git show HEAD:` of the
unfixed `LockView.qml`).

### 1. The lock field after a VT switch

Focus was given only at creation (`haseen.lock/LockView.qml:397-400` on
`e36d543d`) and on a click (`:194-198`). A VT switch (the NVIDIA driver
makes one around every suspend, and so does any Ctrl+Alt+Fn round trip)
takes the keyboard from the lock surface and Qt drops the field's active
focus with it; nothing gave it back, so after a resume the password went
nowhere until the screen was clicked. The lock is up across every suspend
(`bin/haseen-lock-before-sleep`).

Omarchy fixed the same thing in its lock
(`/usr/share/omarchy/shell/plugins/lock/LockView.qml`, `omarchy 4.6.0-1`:
`restorePasswordFocus` at :80-82, `Window.onActiveFocusItemChanged:
Qt.callLater(restorePasswordFocus)` at :102, `Qt.callLater(forcePasswordFocus)`
at creation, :103-107). haseen's view now does the same: `restoreFocus()`
forces the field's focus when it does not have it, called through
`Qt.callLater` on every change of the window's active focus item and once
at creation. `readOnly: root.busy` keeps a submitted password from being
edited, and the field may still hold focus then, so no extra guard is
needed. NOTICE.md's plan 221 row for Omarchy's lock now names the focus
restore.

The test builds a LockView in an offscreen `FloatingWindow` beside a second
`TextInput`, checks the field has focus, moves focus to the other input (a
stand-in for the switch), and checks the field has it back three ticks
later.

### 2. The OSD for the keyboard backlight and DDC monitors

The OSD watched only `/sys/class/backlight/*/actual_brightness`
(`haseen.osd/Service.qml:131-182` on `e36d543d`); its IPC had only
`lockkeys` and `state` (`:281-297`). The binds run `haseen brightness
up|down [kbd]` (`default/hypr/binds.lua:192-195`). A keyboard backlight is
an LED, whose class does not notify sysfs (as `Service.qml` itself notes for
the lock keys), and a DDC monitor has no file at all, so on a laptop the
keyboard backlight keys and on a desktop the brightness keys and the
monitor-settings wheel changed the hardware with no feedback, although
`bin/haseen-brightness:16-18` and `haseen.monitor-settings/Widget.qml:9`
said the OSD showed it. Omarchy shows its OSD in both cases
(`/usr/share/omarchy/bin/omarchy-brightness-display:125-126` for DDC,
`omarchy-brightness-keyboard:80`).

- `haseen.osd/Service.qml`: `showLevel(kind, percent)` shows the keyboard
  glyph (F030C, Omarchy's `iconFor("keyboard")`, already `Osd.KEYBOARD`) for
  `keyboard` and the brightness glyph otherwise, at `percent / 100`
  (clamped by `Osd.levelCard`), only while the `brightness` kind is on. The
  `osd` IPC target gains `level(kind: string, percent: int)`, which calls it.
  The handler lives in the plugin's Service with the other `osd` functions,
  so `shell.qml` needed no change. `docs/architecture.md` §5.5's `osd` row
  lists it.
- `bin/haseen-brightness`: `apply` keeps the first keyboard or DDC record's
  new percent; `show_level`, called after the `up|down` loop only, runs
  `"$BIN_DIR/haseen-shell-ipc" osd level keyboard|brightness N` with its
  output discarded and its failure ignored (no shell, or DMS, which does not
  map the call). It is skipped on `--dry-run` and never runs for `set`, so
  the panels' slider drags flash no cards. A backlight record is left to the
  existing watch, so nothing shows twice. At the top of the range the key
  still reports the level (Omarchy shows its card on every press too).
- The comments at `bin/haseen-brightness:16-18` and
  `haseen.monitor-settings/Widget.qml:6-9` now say which case is watched and
  which is reported.

Tests: `tests/test-brightness.sh` stubs `qs` (what `haseen shell ipc` runs)
into a separate log and checks `up kbd` and `down kbd` report the keyboard
level, a key at the top still reports, a desktop without a backlight
reports the DDC level as brightness, a backlight step, `set` and a dry run
report nothing, and a failing IPC leaves the step's exit status 0.
`tests/test-keyboard.sh` loads the Service offscreen and checks
`showLevel("keyboard", 40)` shows the keyboard card at 0.4, a brightness
level of 250 shows the brightness glyph clamped to 1, a kind other than
`keyboard` or `brightness` draws nothing (added after review), no card with
`brightness: false`, and that the IPC target declares `level`.

### 3. The gestures panel's switches

`GestureSwitch.qml`'s MouseArea filled only the track (`:69-73` on
`e36d543d`), so a click on any of the panel's four rows' label or wrapped
description ("Gestures", "Omarchy's gestures", "Keep swiping without
lifting", "Natural scrolling"; `Panel.qml:89-97`, `:101-110`, `:170-178`,
`:188-196`) did nothing and nothing showed under the pointer. The display
panel's night light row takes the click on the whole row with a pointing
hand (`haseen.display/Panel.qml:334-397`). The MouseArea now fills the
switch's root Item, declared last so it lies over the labels and the
track, with `hoverEnabled` and `Qt.PointingHandCursor`; the track's border
takes `Theme.accent` under the pointer (it already does when on). No new
element; the row is the same size.

The test clicks a GestureSwitch through QtTest's `TestEvent` (as
`tests/test-wheel.sh` does) on its label, its description and its track,
and counts one `toggled` for each.

### 4. The computer panel while the sidecar starts

The panel is gated on `Sidecar.has("sysusage")`
(`haseen.computer/Panel.qml:36` on `e36d543d`) and calls `Sidecar.ensure()`
when it opens (`:151-154`), which launches a daemon that is not running
(`Haseen/Sidecar.qml:91-96`, `_starting` at :41); the daemon is not
restarted on its own (`haseen.computer/Service.qml:18-20`). For the whole
start-up the panel said "No readings: haseen-sidecar is not running. Start
it with: haseen sidecar start" (`Panel.qml:265-274`), telling the user to do
what was already being done. `Sidecar.qml` now exposes `readonly property
bool starting: _starting`, and the panel shows "Starting haseen-sidecar…"
(new key, Arabic "جارٍ تشغيل haseen-sidecar…") while it is true, and the old
sentence otherwise.

The test reruns the panel harness with a copy of `share/haseen` whose
`sidecar/haseen-sidecar` is a script that sleeps and never prints `ready`,
and checks the "Starting" line shows instead of "not running"; the existing
run without a binary (the launch fails at once) still says "not running"
and now also checks it does not say "Starting".

### 5. A refused brightness write in the monitor panel

`setBrightness` shows the new value at once and runs `haseen brightness
set` (`haseen.monitor-settings/Panel.qml:92-105` on `e36d543d`); the
`bright` Process ignored the exit code (`:144-154`). A refused write (a DDC
monitor asleep or with DDC/CI off, no ddcutil, the 5 s write lock timing
out) left the slider at a level the monitor did not have. The display
panel, which runs the same command, puts its slider back and says so
(`haseen.display/Panel.qml:109-123`, `:158-168`).

Now `bright` remembers which device it writes (and the queued write's
device). When it exits non-zero with nothing queued, the panel sets
`error` to "%1 did not accept the change" (the display panel's existing key,
already translated) with the monitor's shown name (`brightnessLabel`, by
`Model.brightnessFor`), and `readLevels()` runs the `levels` Process again,
restartable as `list` already is. The next write that lands clears that
line, and only that line: an error another action left stays. A newer value
waiting still replaces a refused one without a message, since it is written
next.

The test gives the panel a backlight fixture and a `brightnessctl` stub that
refuses while a flag file exists: a drag to 30 shows 30 at once, the refusal
puts it back to 50 and says "Built-in display did not accept the change",
and after the flag goes a drag to 40 lands and clears the line.

## Left for the owner

The audit's "Needs the owner" list; nothing here implements them.

1. **The stage from the keyboard.** Opened with `haseen shell ipc stage
   toggle` (the documented way to bind it, `haseen.stage/Service.qml:24-25`,
   `:220-221`), the stage can be dismissed from the keyboard
   (`StageView.qml:74-75`, Escape only), but a stack can be picked only with
   the pointer. Should an IPC-opened stage get a keyboard cursor (Up/Down
   between stacks, Enter to go there, or the workspace number keys), or stay
   pointer-only?
2. **The display and monitor panels from the keyboard.** Neither takes keys
   (`haseen.display/Panel.qml` has no Keys handler;
   `haseen.monitor-settings/Panel.qml:26-27` says the keyboard cursor was not
   ported, plan 212). Omarchy's monitor panel moves a cursor over its rows
   and steps brightness with Left/Right
   (`/usr/share/omarchy/shell/plugins/panels/monitor/Panel.qml`). Port it, or
   keep them pointer-only as plan 212 decided?
3. **`omarchy-osd` levels.** Now that haseen.osd has `level`, should
   `omarchy-osd -i keyboard -p N` (and the other levels Omarchy's scripts
   send) draw the OSD card as Omarchy does, instead of the low-urgency
   notification plan 093 chose (`share/haseen/omarchy/bin/omarchy-osd:9-14`,
   `:69-90`)? The brief left the shim as it is.

## Rejected options

- **Watching `/sys/class/leds/*::kbd_backlight` in the OSD.** The LED class
  does not notify its `brightness` file, so a watch would see nothing; a
  poll would break §6 (no polling under 2 s) for a key press that the
  command already knows about.
- **Reporting `set` too.** The display and monitor panels' sliders call
  `set` on every drag step; a card for each would flash under the pointer
  while the slider already shows the value.
- **Reporting backlights through `level` as well.** The `actual_brightness`
  watch already catches every change, including firmware hotkeys that never
  run `haseen brightness`; reporting them again would show the card twice.
- **Calling `qs ipc` directly from `haseen brightness`.** `haseen-shell-ipc`
  routes to DMS when it is the active shell, which keeps the call from
  reaching the wrong shell; DMS has no mapping for it, so the call fails
  quietly there, as the other bar commands' IPC calls do.
- **A `starting` state from the socket connect to the hello frame.**
  `_starting` ends at the daemon's `ready` line; the hello frame follows in
  the same moment over the socket. A second flag for that gap would add
  state for a window no one sees.
- **Tinting the whole gestures row on hover.** The gestures panel draws its
  rows without a surface; the display panel's `CursorSurface` would change
  the panel's look. The accent border on the track is the hover feedback
  that keeps it.

## Evidence

All runs used the hermetic wrapper from the batch brief
(`XDG_RUNTIME_DIR`/`TMPDIR` under `~/.cache/haseen-wt/t/`,
`QT_QPA_PLATFORM=offscreen`, `HASEEN_REQUIRE_ENGINE=1`).

- `tests/test-brightness.sh`: 176/180 before the fix (the four reporting
  checks), 180/180 after.
- `tests/test-keyboard.sh`: 46/50 before, 50/50 after; 51/51 with the
  unknown-kind check added after review (it fails, 50/51, on the first fix).
- `tests/test-lock.sh`: 70/71 against the unfixed `LockView.qml`, 71/71
  after.
- `tests/test-gestures.sh`: 212/214 before, 214/214 after.
- `tests/test-computer.sh`: 81/83 before, 83/83 after.
- `tests/test-monitor-settings.sh`: 76/78 before, 78/78 after.
- `tools/i18n.py check`: "catalogs fresh and complete for en, ar".
- The affected selection, lint, docs and secrets results are in the pull
  request.

What was seen: every changed surface ran offscreen in the real Quickshell
engine through the tests above (the lock view's focus, the gestures switch
under a real click, the computer panel's text, the monitor panel's slider
and error line, the OSD card's glyph and value). No picture was taken: no
change alters a size or colour other than the gestures track's border under
the pointer.

## Owner steps

None. The fixes reach a machine with the next `haseen update`; the OSD card
for the keyboard backlight shows on the next key press once the shell has
reloaded.
