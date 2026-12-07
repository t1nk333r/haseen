# Plan 222: Haseen's panels on Omarchy's panel controls

## Status

- **Priority**: P1
- **Effort**: L
- **Risk**: MEDIUM. Eleven panels are redrawn; what each one does is
  unchanged. Every IPC target, test hook, setting, command and the plugin
  manifests stay as they were. Visible behaviour changes, each below: the
  network panel's hover text moves from the hero line into tooltips; the
  Bluetooth panel offers Forget on a paired device; the session panel's
  keyboard row follows the pointer; the calendar's month moves under the
  grid.
- **Depends on**: 219 (the controls), 115 (Omarchy's look), 141 (one type
  scale), 205 and 206 (the agents panel), 212 and 213, 180 (weather's tabs)
- **Category**: shell, design
- **Planned at**: 2026-12-06, owner decision (below)
- **State**: DONE 2026-12-07 (branch `polish/panels`; test counts under
  Evidence)

## Decision (owner, 2026-12-06)

The owner asked: "/unslop rewrite and redisgne and give me a polished shell
akin to omarchy". Asked which job (a polish pass against Omarchy, a redesign
of selected surfaces, a full shell rewrite, unslopping the text), the owner
answered "all 4". Asked whether the rewrite also replaces the host, the
owner answered "keep it", so every visible surface is rebuilt and the host,
the plugin manifest and schema, every IPC target and signature, config keys
and the compat layer stay. Workers: "Opus builds, Sonnet reviews
(Recommended)".

This plan is the panels' part of "a polished shell akin to omarchy": the
drop-down panels move onto the controls plan 219 ported (`PanelHero`,
`PanelActionButton`, `PanelToolTip`, `Theme.dim()`, `TrackBar` as
Omarchy's PanelSlider) and onto the sizes, rhythm and colours of Omarchy's
own panels. The reference is Omarchy 4.6 (`v4.6.0-rc2`, the clone at
`~/.cache/haseen-wt/omarchy-4.6/src`), since haseen already ported 4.6's
panels (plans 203 to 217); every Omarchy line below is in that tag, under
`shell/plugins/panels/<name>/Panel.qml` unless named otherwise.

## What changed

### Shared

- **Card widths as Omarchy's.** `Theme.panelWidth(card)`
  (`share/haseen/shell/Haseen/Theme.qml:130-135`) gives the content width of
  a panel whose card is `card` px: Omarchy's `contentWidth` is the whole
  card and the content is that less the popup padding and the border on
  each side (`shell/Ui/KeyboardPanel.qml:571`). The panels use 380 (audio
  :743, Bluetooth :672, network :1319, power :476, monitor :854, agents
  `shell/plugins/agents/Panel.qml:2161`), 480 (weather :544), 560 (clock
  :254), 680 for the computer panel (its old 648 px content, plan 162) and
  280 for the session panel (Omarchy's default, `KeyboardPanel.qml:46`).
  At base 12 that is 348, 448, 528, 648 and 248 px of content, where the
  panels had `Theme.fontSize` multiples (312, 288, 336, 384, 192).
- **Vertical rhythm.** Each section is its own column: a `PanelSeparator`,
  then the caption and rows 6 or 10 px apart; sections are 14 px apart
  (audio :791, Bluetooth :696, power :497, monitor :906, weather :569), 12
  in network (:1433) and 16 in agents (`agents/Panel.qml:2264`). The panels
  had `Theme.gap` (6) for both.
- **Current rows** are `CursorSurface.current` (the selected fill) with a
  bold label: the default audio device, a connected Bluetooth device or
  Wi-Fi network. Glyphs and borders no longer turn accent for it.
- **Secondary text** is `Theme.dim(fg)` (Omarchy's `Qt.darker(fg, 1.4)`) or
  `Qt.darker(fg, 1.5)` for notes, and labels are the foreground at 0.6
  (network `InfoLabel` :2361-2367, power `InfoPair` :1024-1050), in place of
  `Theme.muted`.
- **Section captions** are upper case, as Omarchy's strings are
  ("OUTPUT", "POWER PROFILE"): the English keys stay as they were and
  `.toUpperCase()` is applied where they are drawn, so no catalog key
  changed for it.
- **Controls inside panels.** No panel uses the bar's `BarButton` or a
  private icon button any more: `PanelActionButton` for icon actions,
  `PanelButton` for rows and labelled buttons, `PanelSwitch` for switches,
  `PanelToolTip` for hints. The network panel's private `ToggleSwitch.qml`
  is deleted (its two uses are `PanelSwitch`).
- **`PanelHero` rounds its height up to a whole pixel**
  (`Haseen/Widgets/PanelHero.qml:48-50`), so rows under a hero stay on the
  pixel grid; the software renderer blurs a row that starts between two.
  This is plan 219's widget; the edit is one line.

### Per panel

- **Audio** (`haseen.audio/`): `PanelHero` with the output's level glyph
  (`Model.outputGlyph`, the bar widget's set; Omarchy's `outputIcon`
  :465-476), "Audio", the level's name, and a `PanelSwitch` that mutes the
  output with a Mute/Unmute tooltip (:793-868). Output and Input sections:
  the caption with the level (or "Muted") on its line (:879-905), then
  `VolumeRow` as a `TrackBar` in a `CursorSurface` row, the slider plus the
  control gap high (:907-940); a right-click on a slider row mutes, as
  Omarchy's `onRightClicked` (:930), and its tooltip says so. Device rows
  have a 22 px glyph column at title size and the default bold on the
  selected fill (SinkRow, :1110-1168). App rows are Omarchy's StreamRow
  (:1235-1344): the glyph column mutes, the name, the percentage, the
  slider. The device lists still show only with more than one device.
- **Bluetooth** (`haseen.bluetooth/Panel.qml`): `PanelHero` with the
  adapter's glyph (dimmed while off), the state and the power switch
  (:698-769); one separator per section, where two showed back to back when
  paired devices existed; device rows as Omarchy's (DeviceRow, :894-1053):
  the device's glyph at heading size in its state colour, its name bold
  while connected, the connected row on the selected fill, the action in a
  tooltip instead of accent text, and a Forget `PanelActionButton` under
  the pointer on a paired row (`BluetoothDevice.forget()`); the nearby list
  scrolls past 400 px (:816).
- **Network** (`haseen.network/`): `PanelHero` with the link glyph in the
  foreground, urgent behind a portal (:1435-1572), the QR and speed-test
  `PanelActionButton`s at `iconLarge` and the Wi-Fi `PanelSwitch`; the
  details as Omarchy's four-column grid, 20 px between columns (:1604-1647);
  the band header with its Automatic switch sized off the caption
  (:1665-1725); network rows as Omarchy's (NetworkRow, :1969-2335): the
  hover-cursor fill, the connected one on the selected fill and bold, the
  signal glyph at title size, the lock, Forget in the urgent colour; the
  list capped at 252 px with rows 4 px apart (:1843). Every hover hint the
  panel wrote into its hero line is now a `PanelToolTip`, and the `hint`
  property, the row's `hint` signal and the hint-time pause of the phrase
  rotation are gone.
- **Battery** (`haseen.battery/Panel.qml`, the panel only): `PanelHero` with
  the bar's glyph (plan 220's charging and full glyphs: the panel passes
  UPower's full state to `Model.glyph` as the bar does), "Power and Battery", the time to go (or the state) and
  the charge in `displayLarge` bold at the end (:499-565); the 8 px charge
  bar on the foreground at 0.12 with a mark at the charge limit (:567-617);
  the details as two columns of label and value pairs (:619-709); a
  separator and caption before each section; equal power-profile pills with
  Omarchy's profile glyphs (:967-1019; `power/Model.js:41-46`); the Screen
  pills equal too, and Setup a `PanelButton`. Plan 213's chart, its caption,
  the charge limit and "100% once" keep their behaviour and object names.
- **Calendar** (`haseen.calendar/Panel.qml`): Omarchy's clock panel shape.
  Today's date centred at the top, a click returning to today, with a
  tooltip (:297-356); 52 x 34 px day cells, 2 px apart, a 32 px week column
  and a 14 px gutter (:91-95); today outlined with a hairline, not filled
  (:683); the weekend dimmed 1.45 and other months' days 2.2, the week
  numbers 1.9 (:661, :691-692), a hairline down the gutter (:703-716);
  the month and year upper case under the grid between
  `PanelActionButton` chevrons (:719-776). The weekend is every day outside
  the region's working days (`Qt.locale().weekDays`, numbered as JavaScript
  numbers a cell's weekday, Sunday 0; `Calendar.js` `isWeekend`), so it is
  Friday and Saturday where those are the days off, and Sunday is a working
  day there. Kept: the moon lines (plan 172) and the day-name toggle (plan
  216), the keys, the wheel and the clock-format lines plan 220 edits.
- **Weather** (`haseen.weather/Panel.qml`): the icon and temperature on the
  left with the condition and today's range under them, the location over
  feels/wind/humidity on the right as stacked label and value columns 36 px
  apart (:571-802), the foreground for all of it; hairline dividers at 0.12
  (:867-873); the two tabs (plan 180) as two equal pills; the clear button
  takes a tooltip and suggestions are `CursorSurface` rows. The panel no
  longer imports `qs.Ui`: its `PanelToolTip` was the compat module's, which
  `docs/architecture.md` forbids in native code; it is `qs.Haseen.Widgets`'
  now.
- **Display** (`haseen.display/Panel.qml`): `PanelHero` (a display glyph,
  "Display", "Looking for monitors…" or "Night light on"); per device a
  separator, its name upper case with the level on the right, and the
  `TrackBar` in a `CursorSurface` row (monitor :1015-1084); the night light
  a row with a `PanelSwitch` (the row takes the click, as before).
- **Agents** (`haseen.agents/Panel.qml`): `PanelHero` with the robot glyph
  in the foreground and Omarchy 4.6's hero buttons (`shell/Ui/HeroButton.qml`,
  34 px, grey at 0.12, an accent outline and glyph under the pointer, a
  tooltip); spacing 16 with a separator before Make something cool, Running
  and Usage, each block in its own column; the default agent's glyph is the
  foreground (the star still marks it). "Let's make something cool" is kept
  as plan 218 kept it.
- **Media** (`haseen.media/Panel.qml`): `PanelHero` (dimmed while nothing
  plays); transport buttons as `PanelActionButton`s with tooltips; the
  volume as an app row (22 px glyph, `TrackBar`, the level) in a
  `CursorSurface`.
- **Session** (`haseen.session/Panel.qml`): rows are `PanelButton`s; the
  keyboard's row has the hover-cursor fill, and hovering a row moves it
  there (and drops a pending confirmation, as the arrows do), so one row
  is lit at a time.
- **Computer** (`haseen.computer/Panel.qml`): `PanelHero` with the uptime as
  its caption; the cards are unchanged.

## Rejected options

- **Omarchy's oversized weather and clock heroes (64/56 px, 48/52 px).** The
  brief asked for the weather's 64 px icon, 56 px temperature and 24 px
  unit. Omarchy writes them as literal sizes outside its own scale
  (weather :593 and :611 say so in comments; clock :334). Plan 141 put every
  hero on a type role and left "a larger hero role" to the owner, and
  `tools/fonts.py` rule 3 enforces it. The heroes take `displayLarge`
  (Omarchy's 28 px role), the unit `title`. The owner can still ask for a
  larger role.
- **Accent-tinted hero buttons.** The audit described Omarchy 4.5's agents
  buttons (accent at 0.12). 4.6's `Ui/HeroButton.qml`, which haseen's 4.6
  agents port follows, is grey at rest and accent only under the pointer;
  this plan takes 4.6's.
- **The battery bar's pulse while charging** (power :595-601): a looping
  animation repaints the software-rendered panel for as long as it is open.
- **Showing the audio device lists with one device**, as Omarchy does: a
  one-row list repeats the hero; the existing rule and its test stay.
- **A new shared `HeroButton` widget**: only the agents panel uses it, so it
  is an inline component there.
- **Uppercasing `PanelSectionHeader` itself**: other plugins (kblayout,
  Omarchy ports) pass their own text; the panels upper-case theirs.
- **Omarchy's clock rails (year and life progress)** and its week-start
  toggle on the week heading: haseen's calendar has neither feature; adding
  them is not this plan's.
- **A mute button on the input slider**: Omarchy mutes the input by a
  right-click and `m`; the right-click and its tooltip do it here.

## Owner steps

None to install. After `haseen update`, open each panel from the bar (audio,
Bluetooth, network, battery, the clock's calendar, weather) and from
Setup > Display, SUPER + SHIFT + D (Your computer), SUPER + SHIFT + CTRL + A
(the agents panel's key opens the agent; the panel is on the bar) and the
session panel, and compare them with Omarchy's.

## Evidence

- Omarchy's values were read from `git -C ~/.cache/haseen-wt/omarchy-4.6/src
  show v4.6.0-rc2:shell/...` for each panel cited above, and
  `shell/Ui/HeroButton.qml`; every line number above was checked against
  that tag.
- Offscreen renders (a scratch harness, not committed: each panel in a
  `PanelSurface` under Quickshell with `QT_QPA_PLATFORM=offscreen`, the
  tokyo-night palette, the system bus blocked and the panels' commands
  stubbed): audio, Bluetooth, network, battery and weather with fake
  devices, links, batteries and forecasts substituted into scratch copies,
  before (origin/main) and after; calendar, display, agents, media, session
  and computer as they render without hardware. Compared against the
  Omarchy values above: card widths 380/480/560, the hero rows, the
  sections' spacing, the selected fills, the four-column network details,
  the 8 px charge bar, the 52 x 34 calendar grid. No render is attached:
  the agents, session and network renders show the machine they ran on.
- Panel tests while building: `test-audio-panel`, `test-wheel`,
  `test-network-panel`, `test-widgets-b`, `test-battery`,
  `test-omarchy46-battery` and `test-weather` 524/524; `test-brightness`,
  `test-computer`, `test-media`, `test-session-panel`, `test-clock-dayname`,
  `test-clock-resync`, `test-widgets-a`, `test-agents-panel`,
  `test-agents-local`, `test-panel-controls` and `test-i18n` 958/960, the
  two failures `test-media` (a Unix socket path past 108 bytes from the long
  worktree path) and `test-computer`'s "scale 1.25: the picture is the
  whole panel". That one is the panel: it is now 382 px high, 477.5 px at
  1.25, which Qt draws as 478 while the assertion floored it to 477; with
  hero heights whole pixels the assertion rounds instead
  (`tests/test-computer.sh`), and the file passes 79/79. Its header
  assertion reads the caption upper case, as `PanelHero` draws it.
- `tests/test-audio-panel.sh` checks `Model.outputGlyph` (three new units,
  28 in all): 14/14.
- `tests/run.sh --affected origin/main` (66 files; `Theme.qml` and
  `PanelHero.qml` are shared, which widens the selection): 5428/5432. One
  failure was this plan's: `test-widgets-c`'s "colours come from Theme
  only" read the agents hero button's fill as a colour of its own; it is
  now written from Theme tokens, and `test-widgets-c` with
  `test-agents-panel` pass 346/346. The other three were socket paths past
  108 bytes (`test-media`, `test-menu-back`, `test-wooting`), 374/374 from a
  short bind mount.
- `tools/lint.sh` "lint OK", `tools/check-docs.sh` "check-docs OK",
  `tools/fonts.py check` (294 files, one family, one scale: network's
  `ToggleSwitch.qml` is gone), `tools/i18n.py check` (14 new keys, each with
  an Arabic value), gitleaks over the branch's range "no leaks found", and
  the privacy pattern printed nothing.
- Review round (2026-12-07). The calendar dimmed Sunday as a weekend where
  Sunday is a working day: QML's `Locale.weekDays` numbers the days as
  JavaScript does (Sunday 0), which was the cell's numbering all along, so
  the test is `workDays.indexOf(weekday) < 0` in `Calendar.js` `isWeekend`.
  Qt gave `[1,2,3,4,5]` for en_US and de_DE and `[1,2,3,4,0]` for ar_SA and
  he_IL; `tests/test-widgets-a.sh` checks the weekend each yields (Saturday
  and Sunday, Friday and Saturday) and an empty list (64 units). The network
  hero's trailing row hides when none of its buttons shows
  (`tests/test-network-panel.sh`), and `tests/test-wheel.sh` right-clicks the
  input slider row: mute, unmute, and a left click leaves it alone. Those
  three files: 195/195.
- Merged with main after plans 220 and 221. Conflicts: `handoff.md` (main's
  overlay rows kept; the Omarchy look row names plans 115 219 222) and
  `plans/README.md` (rows 220, 221, 222 in order). The i18n catalogs were
  regenerated with `tools/i18n.py extract`: every Arabic value main had is
  kept, and three strings plan 221 stopped using left with it. Plan 220 gave
  `Model.glyph` a third argument (fully charged), so the battery hero now
  passes UPower's full state as the bar does. After the merge:
  `tests/run.sh --affected origin/main` (67 files) 5485/5488, the three
  failures the socket paths of `test-media`, `test-menu-back` and
  `test-wooting`, 374/374 from a short bind mount; `tools/lint.sh` "lint
  OK", `tools/check-docs.sh` "check-docs OK", `tools/fonts.py check` 300
  files, `tools/i18n.py check` fresh and complete for en and ar.
