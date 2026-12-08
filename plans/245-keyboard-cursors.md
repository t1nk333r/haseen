# Plan 245: keyboard cursors in the stage, display and monitor-settings panels

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. Keys and a cursor highlight in three surfaces that already
  open on demand; no setting, default, package, key bind or new on-screen
  element. The pointer keeps working as before and now moves the same cursor.
- **Depends on**: 077, 098, 163, 212
- **Category**: plugins
- **Planned at**: 2026-12-08, owner decision (below)
- **State**: DONE 2026-12-08 (branch `plugins/keyboard-cursors`)

## Decision (owner, 2026-12-08)

The owner asked "reaudit all of the plugins and do easy wins and QoL changes".
The system re-audit left two "Needs the owner" questions on the keyboard
(items 1 and 2 of its "Needs the owner" section): the stage, opened with
`haseen shell ipc stage toggle`, took Escape only and a stack could be picked
only with the pointer; haseen.display took no keys at all; and
haseen.monitor-settings said its keyboard cursor was not ported (plan 212).

After the batch merged the owner said: "lets finish it tonight so we install
cachyos towomrrow". The coordinator then asked four multiple-choice questions,
and the owner ticked every option. This plan implements one of them:

> Q "Bar and the other plugins: which groups should I build tonight?"
>
> - "Keyboard cursors" — Arrow and Enter navigation in the stage, display and
>   monitor-settings panels, as the other panels have.

Answer: ticked (owner, 2026-12-08). Opus builds and Sonnet reviews, the
owner's standing choice for haseen.

## What changed

Each surface follows Omarchy 4.6's monitor panel and its key catcher (the
installed `omarchy` 4.6.0-1 package:
`/usr/share/omarchy/shell/plugins/panels/monitor/Panel.qml` and
`/usr/share/omarchy/shell/Ui/PanelKeyCatcher.qml`), and haseen's own panels
that already have a cursor (haseen.vpn's `move`/`Keys.onPressed`,
`share/haseen/shell/plugins/haseen.vpn/Panel.qml:140-143`, :203-243):

- the panel takes the keyboard when it opens, but draws no cursor until the
  first key: that key only shows it (Omarchy, `monitor/Panel.qml:669-677`
  sets `cursorActive = false` on open, and :876 returns after showing it);
- Up/Down or k/j move row to row and hold at the ends (`moveCursor`, :275);
- Left/Right or h/l step a slider 5 % and walk a row of pills (`moveCursorH`,
  :287-299, `adjustBrightness(current.name, delta * 5)` at :289); mirrored
  for a right-to-left language Left moves forward, as
  `PanelKeyCatcher.qml:100-108` does, since haseen mirrors native panels for
  Arabic (plan 109);
- Enter or Space picks the pill under the cursor (`activateCursor`, :301;
  `PanelKeyCatcher.qml:109-115`); on a slider moving is the action;
- the pointer on a row takes the cursor (Omarchy's `pointAt`, :201-206), so
  one row is lit, not one for the keys and another for the pointer;
- Escape stays where it was: PanelPopup's window shortcut for the panels
  (`share/haseen/shell/PanelPopup.qml:101-113`), the stage's own key handler.

### haseen.stage

- `Stage.cursorStep` (`haseen.stage/Stage.js:208`): the cursor's stack after
  a key, -1 before the first.
- `StageView.key` (`haseen.stage/StageView.qml:69`): Escape dismisses (as
  before), Down/j and Up/k move, Enter goes to the cursor's workspace through
  the same `chosen` signal a click sends; `Keys.onPressed` (:101) calls it. The
  cursor comes back inside when stacks go away (:89).
- `StageStack.hot` (`haseen.stage/StageStack.qml:44`) is the pointer or the
  cursor: the stack under the cursor spreads and turns part way back, and its
  number turns accent, exactly as under the pointer. The pointer coming onto
  a stack moves a shown cursor there (`pointed`, :40).
- No number keys: the brief asked for Up/Down and Enter; the stage shows a
  monitor's other workspaces only, so number keys would mean "workspace N"
  and clash with SUPER + N's meaning.
- The stage's window already took the keyboard exclusively when it appeared
  (`StageWindow.qml:49`); its comment now says why.

### haseen.display

- `Model.stepPercent` (`haseen.display/Model.js:87`): 5 % a key, or one level
  of a device with fewer than 100 (a 3-level keyboard backlight moves a
  level, as its slider snaps to levels). `Model.cursorStep` (:97) as the
  stage's.
- `Panel.key` (`haseen.display/Panel.qml:93`), `focus: true` and
  `forceActiveFocus()` on completion (:81): rows are the sliders, then the
  night light. Enter/Space on the night light flips it, as a click does.
- `stepping` (Panel.qml:70): keys come faster than a write and its
  inotify watch, so each step goes from the percent the previous key asked
  for until that device's writes have landed (:173); the existing queue
  still sends one write at a time and only the newest waiting value.
- The slider and night light rows' `hasCursor` (:344, :401, :446) is the
  cursor; hover moves it (Omarchy's model), where it used to be hover alone.

### haseen.monitor-settings

- `Model.cursorRows`, `cursorLanding`, `cursorMove`, `cursorClamp`
  (`haseen.monitor-settings/Model.js:482-530`): the rows the cursor stops on,
  each landing on its value in force; the first key lands on the brightness,
  else the scale, else the first row (Omarchy's `landingSection`, :267); a row
  that goes away puts the cursor back at the top (`clampCursor`, :316).
- `Panel.cursorRows` (`haseen.monitor-settings/Panel.qml:82`): Monitor,
  Laptop display (Extend/Mirror), then the card's rows (on/off, brightness,
  resolution, refresh rate, scale, rotation), then the cursor size, as drawn.
  Left/Right on the Monitor row shows the next monitor at once, as Omarchy's
  picker does (`moveCursorH`, :292-295). `Panel.key` (:118), `activate`
  (:152).
- `MonitorCard.cursorRows`, `pick`, `activate`, `step`
  (`haseen.monitor-settings/MonitorCard.qml:49-92`): the card's rows and the
  same `pick` its pills' clicks now call, so a key and a click run one code
  path. Its brightness slider sits in a `CursorSurface` (:182-205), as the
  display panel's sliders do, so the cursor shows on it.
- `PillRow.cursorIndex` and `pointed` (`PillRow.qml:20`, :46).
- The "cursor not ported" line in the panel's header comment is replaced by
  what the cursor does.

### Shared: Pill

`Pill.hasCursor` (`share/haseen/shell/Haseen/Widgets/Pill.qml:34-36`), one
property outside the owned paths: a pill already lit for hover or keyboard
focus now also lights for a panel's cursor. Moving real focus onto pills was
tried on paper and rejected (below).

## No visual clutter

Nothing new is drawn. The cursor is the existing hover chrome
(`CursorSurface`, Pill's hover fill and border, the stage's hover spread),
shown on the row the keys reach, inside surfaces that only exist while
opened. The owner's ticked answer above approves the change.

## Rejected options

- Real focus on each pill (Pill already lights on `activeFocus`): every
  change re-reads the monitor list and the Repeaters rebuild their pills, so
  the focused pill is destroyed and the panel stops taking keys. The cursor
  is state on the panel instead, which keeps the focus throughout.
- Importing the Compat `PanelKeyCatcher`: native plugins must not import
  compat modules (`tests/test-native-imports.sh`). Each panel has a short
  `key()` instead, also callable by the tests.
- Omarchy's ctrl+h/j/k/l to place the shown monitor on the map, its `r`
  rotate menu and the text size row: haseen's map is drag-only, rotation is a
  row of pills here and haseen font owns the text size (plan 212). Not ported.
- The header's Brightness button in the cursor: it opens another panel; the
  cursor stays on the settings themselves, as in Omarchy.
- Workspace number keys on the stage (see above).

## Tests

Each new check below failed before the change (the stage's: `cursorStep is
not a function`, the engine harness timed out on the missing `key`), and
passes now. Single files run inside the hermetic wrapper.

- `tests/test-stage.sh` 84/84: five `cursorStep` units (unit count 61 → 66)
  and a keys harness in the real engine: the stage takes the keyboard, no
  cursor at rest, Enter first only shows it, Down/j/k move and hold, the
  stack under the cursor spreads (`hot`), Enter sends its workspace, other
  keys pass, Escape still dismisses.
- `tests/test-brightness.sh` 190/190: five units (`stepPercent`, `cursorStep`;
  19 → 24) and a keys harness: the panel takes the keyboard, the first key
  only shows the cursor, the exact writes for Right/l on the backlight, Left
  on the keyboard backlight, h on the DDC monitor and, mirrored, Left on the
  backlight, the cursor holding on the night light row, Space turning the
  night light on.
- `tests/test-monitor-settings.sh` 94/94: the four Model functions and a
  keys harness: the panel takes the keyboard, its rows, the landing on the
  brightness, Down onto the scale's value in force, Up holding at the Monitor
  row, Right there showing the next monitor, Right walking and holding on the
  Mirror pill, and the exact commands sent (two brightness steps, then
  `hardware mirror-display on`).
- `tests/run.sh --affected origin/main` (54 files: `Pill.qml` sits under
  `share/haseen/shell/Haseen/**`, which many tests cover): 4369/4372. The
  three failures were whole-file aborts of `test-media.sh`, `test-menu-back.sh`
  and `test-wooting.sh` on Unix socket paths too long under this worktree's
  path ("AF_UNIX path too long", "no daemon socket"); from a short `bwrap`
  bind the three pass, 376/376.
- `tools/lint.sh`: lint OK. `tools/check-docs.sh`: OK.
  `tools/affected-tests.sh --check`: every file covered.
- Rendered offscreen (Quickshell, software renderer, fixture monitors and
  backlight): the monitor-settings cursor lit on the 1.5× scale pill and the
  display panel's cursor on its first slider row; the stage's cursor uses the
  hover spread the stage test already draws.

## Owner steps

None. After `haseen update`, open the display or monitor panel and press an
arrow key; bind `haseen shell ipc stage toggle` to try the stage's keys.
