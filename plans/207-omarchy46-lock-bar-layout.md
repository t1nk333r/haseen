# Plan 207: Small desktop features from Omarchy 4.6: the lock shake, bar tooltips, cascading floating layout

## Status

- **Priority**: P3
- **Effort**: S
- **Risk**: LOW. Three small changes, each on screen only when asked for: the
  lock's field moves for a quarter of a second after a wrong password (and not
  at all while Hyprland's animations are off); two bar icons that only show
  while their state is on (Stay Awake, the pager bell) gain hover text, which
  exists only while the pointer rests on them; and ALT + L's cycle changes
  order (dwindle, floating, scrolling) and floats windows where they tiled.
  The new shared `BarTooltip` lives in `share/haseen/shell/Haseen/Widgets/`,
  which many tests cover, so the affected selection widens.
- **Depends on**: 010 (the lock), 025 (the pager), 019 (haseen.idle), 105 (the
  floating workspace layout), 109 (interface languages), 117 (the lock field)
- **Category**: desktop, shell, Hyprland
- **Planned at**: 2026-12-01, owner decision (below)
- **State**: DONE 2026-12-01 (branch `omarchy46/lock-bar-layout`; test counts
  under Evidence)

## Decision (owner, 2026-12-01)

The owner wrote "Omarchy 4.6" and read a survey of v4.6.0-rc2. Asked "Which
parts of Omarchy 4.6 should haseen take on?", the owner chose "Compatibility
(Recommended)", "Desktop features" and "Agents / local models". Asked "Start
now from rc2, or wait for 4.6.0 final?", the owner chose "Start now on rc2
(Recommended)".

This plan is part of **"Desktop features"**: three items from the
v4.6.0-rc2 release notes (`v4.6.0-rc2.md:82-83,92` in the survey's
directory), "Add tooltips on bar indicator icons by @abdulkalam1233 in
#19205", "Shake the lock screen field on a wrong password by @jankeesvw in
#20682" and "Cycle workspace layouts as tiling, floating, scrolling and
cascade floating windows from the center by @dhh in #20769, #20795 and
#20801", plus the lock fix "Keep the lock screen dark after a media key wakes
it by @raffsmagic in #18595" (`v4.6.0-rc2.md:190`) if haseen's lock had the
same bug.

Standing decisions kept: a new optional behavior is off unless approved
(CLAUDE.md) — nothing here adds a plugin or an always-visible element; no
dock, no titlebars (plan 105 left Omarchy's out).

## Problem

1. **The lock field gives no motion cue.** A wrong password clears the field
   and turns its outline red with "Wrong password"
   (`share/haseen/shell/plugins/haseen.lock/LockView.qml`, `errorState`), but
   nothing moves. Omarchy 4.6 shakes the field: `onFailedAttemptsChanged`
   restarts a `SequentialAnimation` on a `Translate` of the field, skipped
   under `Style.reduceMotion` and before the view is built
   (`shell/plugins/lock/LockView.qml@v4.6.0-rc2:86-95,104,169-182`; commit
   98ae695d2). haseen's lock had no count of wrong passwords to drive it.
2. **The media-key wake (#18595) is not haseen's bug.** Omarchy's lock blanks
   the panel itself with a timer that only key input on the lock surface
   re-arms; a bound key such as volume lights the panel without reaching the
   surface, so the lock stayed lit. Its fix adds an ext-idle-notify monitor
   that blanks once input has been quiet
   (`shell/plugins/lock/Service.qml@v4.6.0-rc2:868-880`; 3869d6652). haseen's
   lock blanks nothing: the displays go off from haseen.idle's `dpms`
   monitor, itself an ext-idle-notify `IdleMonitor`
   (`share/haseen/shell/plugins/haseen.idle/Service.qml`, the `Instantiator`
   of monitors), which turns them off whenever it goes idle and back on when
   it sees input (`IdleLogic.js:94-97`). A bound key is input to
   ext-idle-notify — Omarchy's own fix depends on that, since its monitor
   only goes idle again after the key reset it — so after a media key the
   dpms monitor counts `dpmsAfter` again and turns the displays off. The new
   `s-lock-media-key` scenario in `tests/test-idle.sh` runs exactly that
   sequence through the service model and ends dark.
3. **Two of the default bar's indicator icons have no hover text.**
   Omarchy's #19205 (b02dd992d) fixes tooltips its indicators already had
   (`activeTooltipText`, e.g. `shell/plugins/bar/indicators/StayAwake.qml@v4.6.0-rc2:14-15`)
   but which a hover zone stacked above the icons swallowed; the fix lowers
   the zone (`shell/plugins/bar/widgets/Indicators.qml@v4.6.0-rc2:248-249`).
   haseen.indicators never had that bug: its cells' `HoverHandler`s
   (`haseen.indicators/IndicatorCell.qml:34`) feed one tooltip
   (`haseen.indicators/Widget.qml:106,215`) with Omarchy's texts
   (`Indicators.js:46`). But haseen's default bar does not show
   haseen.indicators: it shows Stay Awake, Do Not Disturb and the recording
   through haseen.idle, haseen.pager and haseen.privacy
   (`share/haseen/default/shell.json:10-12`; `Indicators.js:99-100` leaves
   those entries out when the widgets are in the bar). haseen.privacy has a
   tooltip (`haseen.privacy/Widget.qml:153`); haseen.idle and haseen.pager
   had none.
4. **The floating layout stacks everything in the middle.** Plan 105's port
   resized every floated window to the same size, centered it and stepped it
   ±48 px around the center (`workspace-modes.lua` before this plan,
   `place()`), so a cascade could start above the center, and the cycle went
   dwindle -> scrolling -> floating. Omarchy 4.6 cycles dwindle -> floating ->
   scrolling and leaves a workspace asked for the layout it has alone
   (`bin/omarchy-hyprland-workspace-layout-toggle@v4.6.0-rc2:41,49-51`;
   70858c1db), floats a window sharing the screen where it tiled, drawn in
   10 px, centering only one that had the screen or was out of view
   (`default/hypr/workspace-modes.lua@v4.6.0-rc2:111-171,197`; cd5958025),
   and cascades those down from the center only, four 36 px steps
   (`:32-35,105-107`; 02aa81bf4).

## Change

### The lock shake

- `haseen.lock/Service.qml` counts `failedAttempts` (`:125`): reset by
  `lock()` (`:135`), raised only when PAM completes with a failure (`:346`),
  never by a cancel, an error or an unsupported prompt; the preview IPC
  `state()` reports it (`:446`). Both views get it through
  `ServiceLockView.qml:20`, which the lock surface (`Service.qml:464-466`)
  and `PreviewWindow.qml:29` build (moved there by plan 210, so the binding
  can be tested; it was `Service.qml:471` and `PreviewWindow.qml:37`).
- `LockView.qml` takes `failedAttempts` (`:34`) and shakes on each new one
  (`:79`): Omarchy's five steps (-14, 12, -8, 4, 0 px over 45, 65, 55, 45,
  40 ms) on a `Translate` of the field (`:157-192`), through
  `Theme.duration()`, and not at all while `Theme.reduceMotion` (Hyprland's
  `animations:enabled` is false, `haseen toggle animations`). A view built
  with attempts already counted does not shake (`_viewReady`, `:271`), and a
  reset to 0 stops it. The reason for the motion: it is the cue a mistyped
  password gives without reading the field, and it lasts 250 ms.

### Hover text on Stay Awake and the pager bell

- New `share/haseen/shell/Haseen/Widgets/BarTooltip.qml` (registered in
  `qmldir`): a `LazyLoader` with a `PopupWindow` beside its `target`, away
  from the bar's edge, active only while `shown` and there is text. Its look
  is haseen.indicators' tooltip (surface, border, radius, mirrored for a
  right-to-left language).
- haseen.idle (`Widget.qml:27`): "Allow idle lock & screensaver", what its
  click does, Omarchy's `bar.allowIdleLock` text, already in the catalog.
- haseen.pager (`Widget.qml:55,98`): one line per thing keeping the bell on
  screen: "Snooze notifications?" (a screen-share offer), "Do Not Disturb on"
  or "Notifications snoozed", "%1 sources snoozed", "%1 notifications held
  back". Two strings are new; `tools/i18n.py extract` added them to
  `en/shell.json` and their Arabic is in `ar/shell.json`.
- Reason for the on-screen change: hover text adds nothing to the bar; it
  answers what an icon that appeared means, which these two could not say.
  Both widgets already show only while their state is on.

### The layout cycle

- `bin/haseen-toggle-workspace-layout`: `toggle` steps dwindle -> floating ->
  scrolling (`:81`), `back` the other way, and a workspace asked for the
  layout it has is left alone with "(unchanged)" (`:91`), so floating it again
  does not throw away where its windows were moved. Plan 105's rules stay:
  apply before saving (`:97`), refuse a named or special workspace (`:76`).
- `share/haseen/default/hypr/workspace-modes.lua`: when a whole workspace
  floats (`haseen.workspace_mode`, `M.apply`: `arrange(..., true)`, `:357,373`),
  `float_for_mode()` reads each window's tiled spot before floating any
  (`:223`); `place()` (`:161`) floats a window wholly in view (1 px of slack
  for a scaled monitor's floored size, `EDGE_SLACK`, `:50,167`) and not
  taking over 80 % of both sides where it tiled, drawn in 10 px, and centers
  the rest at the old comfortable size, cascading 0, 36, 72, 108 px down and
  right from the center before starting over (`:44,107`). A window that
  opens on a floating workspace, is carried in, or leaves fullscreen there
  (`:298,304,312`) gets no spot and is centered and cascaded: Omarchy floats
  those with an open rule at the center before they tile
  (`default/hypr/workspace-modes.lua@v4.6.0-rc2:297-322`), which haseen does
  not port, and their passing tiled spot is the same for each one (see
  Review). Omarchy also lowers an in-place window by its titlebar; haseen has
  no titlebars, so nothing is lowered. A window without a position or with
  no size (a stub, or one not mapped yet: `tiled_spot()`, `:136-148`) is
  centered.
- Omarchy's `omarchy-hyprland-workspace-layout-toggle` shim
  (`share/haseen/omarchy/bin/`) describes 4.6's order, cites the 4.6 bind
  (`default/hypr/bindings/tiling.lua@v4.6.0-rc2:16`) and passes a layout
  named on (`dwindle`, `floating`, `scrolling`), as 4.6's command takes them
  (`bin/omarchy-hyprland-workspace-layout-toggle@v4.6.0-rc2:4,18`); its row
  in `share/haseen/omarchy/commands.tsv` says the same.

### Docs

`docs/architecture.md` (Workspaces) states the order and the cascade;
`handoff.md`'s workspaces row cites this plan; `NOTICE.md` has a row for the
code adapted from 4.6.

## Rejected options

- **The display key cycling the layout** (Omarchy #17262, 5a4f13664, `v4.6.0-rc2.md:140`): a new
  laptop key bind, out of this plan's scope by the brief; not adopted.
- **An idle monitor in the lock, as Omarchy's #18595**: haseen's lock does
  not blank the panel, haseen.idle does, and its monitor already re-blanks
  after a media key (Problem 2). A second blanking path in the lock would
  fight haseen.idle's `dpmsOff` bookkeeping.
- **Tooltips on every bar widget** (audio, network, battery, clock…): the
  brief's item is the indicator icons; the others open panels that say more.
- **Tooltips through `BarButton` itself**: it is the base of every bar cell,
  haseen.indicators' cells among them, which already feed their widget's one
  tooltip; a popup in the base type would give them a second one. A separate
  component touches only the widgets that use it.
- **Moving haseen.indicators and haseen.privacy onto `BarTooltip`**: both
  work and keep their text after the pointer leaves for a reason of their own
  (the indicators' comment on the compositor fading a shrunk window); a
  rewrite is not this plan's job.
- **Omarchy's "keep focus following the mouse on floating workspaces"**
  (#20770, 1144cc7a3): not one of the three pull requests the release-note
  line names; plan 105's focus on click stays.
- **Titlebars, the dock and the transparent bar**: rejected by the owner's
  standing decisions or other plans.
- **Keeping plan 105's order** (dwindle, scrolling, floating): the release
  note names the order as part of the change (#20769), and Omarchy's
  `back` (SUPER + ALT + L) answer follows haseen's own `back`, so both keep
  matching Omarchy.

## Review

Claude Sonnet 5.5 reviewed pull request #161 and asked for changes.

- **New windows stacked on a floating workspace.** The first head's
  `window.open` handler arranged the new window through the same path as a
  whole workspace floating, so it floated in its own tiled spot. A window
  alone on a workspace fills it under plain dwindle (and was centered), but
  under `haseen toggle one-window-ratio on` or scrolling's half-width column
  its lone spot shares the screen, and every new window floated in place at
  the same coordinates (the reviewer's stub: three opens of a 940x1030 spot
  all at 20,50, 920x1010). Fixed as asked: only `haseen.workspace_mode` and
  `M.apply` pass the tiled spot; opening, arriving and leaving fullscreen
  center and cascade. The reviewer named the open and fullscreen handlers;
  the move handler gets the same, since a window carried in also tiles alone
  first. The new scenario "windows opening, carried in or back from
  fullscreen cascade from the center" in `tests/test-omarchy45-workspaces.sh`
  failed on the first head and passes now.
- **An unmapped window** (0,0, size 0) on a monitor with nothing reserved
  would have been resized to -20x-20; `tiled_spot()` now needs a positive
  size.
- **Stale 4.5 wording** in the Omarchy shim's comment, its `--help` and its
  `commands.tsv` row; re-pinned to v4.6.0-rc2.
- **Nit: the shim refused 4.6's named layouts**; it passes them on now
  (`tests/test-omarchy45-workspaces.sh`, `tests/test-omarchy-45.sh`).
- **Nit: a scaled monitor's floored width** could make a right column flush
  with the edge read as out of view; 1 px of slack, with a 2560 px at 1.5x
  scenario.
- **Nit: no live check.** The geometry Hyprland reports for a window at
  `window.open` time was not checked on a live compositor; only the stubbed
  Lua was. The new-window path no longer depends on it (no spot is read
  there), but the whole-workspace path does, so a live check is now an owner
  step.

## Owner steps

- On IO and luna, after this merges: `haseen update`, then reload the shell
  (`haseen shell restart`) for the lock and the bar. The layout order and the
  cascade take effect at the next `hyprctl reload` (or login), since
  `workspace-modes.lua` is part of the Hyprland config.
- ALT + L from a tiled workspace now goes to floating first; the owner's
  muscle memory for dwindle -> scrolling changes.
- Live check on IO after the reload (no compositor was available to this
  plan): on a workspace with two tiled windows side by side, ALT + L to
  floating should leave each where it was, drawn in; then open three
  terminals there with `haseen toggle one-window-ratio on` and with
  scrolling underneath: they should open centered, each 36 px down and right
  of the last, not on top of each other.

## Evidence

- Omarchy at `v4.6.0-rc2` (c3bc97e5), read with `git show`: the files and
  lines cited above; `git log v4.5.0..v4.6.0-rc2 -- default/hypr/workspace-modes.lua`
  lists 70858c1db's neighbors cd5958025 and 02aa81bf4 and the titlebar
  commits left out.
- Tests: see the table below.

| Command | Result |
|---|---|
| `tests/run.sh tests/test-lock.sh` | 47/47 |
| `tests/run.sh tests/test-bar-tooltips.sh` | 15/15 |
| `tests/run.sh tests/test-omarchy45-workspaces.sh tests/test-trigger.sh` | 354/354 (first head); 358/358 after the review (the two new scenarios fail 122/124 on the first head's Lua) |
| `tests/run.sh tests/test-idle.sh` | 128/128 |
| `tests/run.sh --affected origin/main` (73 test files, widened by `Haseen/Widgets/`) | 8169/8172 from the worktree's real path; the three were `test-media.sh`, `test-menu-back.sh` and `test-wooting.sh` aborting on "AF_UNIX path too long" from the long worktree path |
| the same three under a short `bwrap` bind | 374/374 |
