# Plan 220: The bar, as Omarchy draws it

## Status

- **Priority**: P1
- **Effort**: M
- **Risk**: MEDIUM. Every bar widget looks different on the next shell
  start: no hover fill, uniform icons, icon-only status widgets, a new
  default order and clock, a 26 px bar. Nothing is removed: each label comes
  back with one setting, and a user's own `bar.*` arrays and `bar.height`
  win over the new defaults. `shell.qml` gains two read-only bindings and
  `share/haseen/shell/Haseen/` changes, so the affected selection widens.
- **Depends on**: 015 (the bar and its transparency), 112 (dragging on the
  bar), 115 and 116 (Omarchy's tokens and bar metrics), 207 (bar hover text),
  211 (the bar's contrast and mist)
- **Category**: shell, bar
- **Planned at**: 2026-12-06, owner decision (below)
- **State**: DONE 2026-12-07 (branch `polish/bar`; test counts under
  Evidence)

## Decision (owner)

On 2026-12-06 the owner asked: "/unslop rewrite and redisgne and give me a
polished shell akin to omarchy". Asked which job (a polish pass against
Omarchy, a redesign of selected surfaces, a full shell rewrite, unslopping
the text), the owner answered "all 4". Asked whether the rewrite also
replaces the host (`shell.qml`'s plugin loader, `Haseen/Plugins.qml`,
`PanelPopup.qml`, the IPC handlers and `Compat/`), the owner answered "keep
it". For the bar's defaults the owner chose "Icon-only status widgets",
"Omarchy's widget order" and "\"Sunday 14:05\" clock". Workers: "Opus builds,
Sonnet reviews (Recommended)".

This plan is the bar. The host stays: no IPC target or signature changes,
no config key goes, and `shell.qml` only passes its open panels to the bars.

## What the two bars did

Omarchy is read from its installed shell (pacman `omarchy 4.5.0-3`,
`/usr/share/omarchy/shell/`) and from the read-only clone at
`v4.6.0-rc2`. Where both have it, this plan follows 4.6, as plans 203-217
did. haseen is cited at `origin/main` before this plan.

1. **Hover.** Omarchy draws no hover fill: `Ui/WidgetButton.qml@v4.6.0-rc2`
   has no background, and its MouseArea only sets a pointing hand (`:179`).
   haseen drew a `Theme.surfaceAlt` pill in four places
   (`Haseen/Widgets/BarButton.qml:32-41`, `BarSlot.qml:98-108`,
   `plugins/haseen.tray/TrayItem.qml:26-30`,
   `plugins/haseen.sysusage/Widget.qml:64-70`).
2. **Press.** Omarchy shrinks the glyph or label to 0.9 over 160 ms on its
   `easeOut` bezier while a button is held (`WidgetButton.qml:112-119`,
   `Commons/Style.qml:383` at rc2, `:371` in 4.5). haseen had nothing.
3. **Icons.** Omarchy's `Ui/OpticalGlyph.qml` measures a glyph's ink and
   scales it until its larger side is `bar.iconSize` (12) in a 16 px canvas,
   in a fixed 27 px slot (`Ui/BarIconButton.qml:9-13,44-45`). haseen drew
   the font glyph at 13 px (`BarButton.qml:53-58`), so icons with more
   built-in room looked smaller, and cells took the glyph's advance plus 6 px
   a side.
4. **Spacing.** Omarchy puts no space between widgets (4.5's
   `plugins/bar/Bar.qml:2594-2595`, rc2's `:2812-2813`) and keeps the
   sections `Style.space(8)` from the bar's ends (4.5's `:1953,1962`, rc2's
   `:2188,2197`). haseen spaced widgets `round(Theme.gap / 2)` = 3 px
   (`BarSection.qml:64`, `BarStrip.qml:84`) and kept `Theme.gap` = 6 px from
   the ends (`BarStrip.qml:633-636`).
5. **Labels.** Omarchy's labels are `NativeRendering` and centred on the
   height of their figures rather than their line box
   (`WidgetButton.qml:126-136`); a label beside an icon sits left of it,
   `Style.space(4)` from the canvas (4.5's `Ui/BarIconButton.qml:44,67`;
   4.6 measures 6 px from the ink instead). haseen's sat right of the icon,
   centred on the line box, about a pixel high.
6. **Status widgets.** Omarchy's audio, battery and weather show an icon
   only (battery's percentage behind `showPercentage`, false:
   `plugins/panels/power/Panel.qml:26,460`); weather takes a 21 px
   `statusSlot` (`plugins/panels/weather/BarWidget.qml:67-72`). haseen
   always showed "NN%" for audio and battery and "NN°" for weather
   (`plugins/haseen.audio/Widget.qml:25`,
   `plugins/haseen.battery/Widget.qml:29`,
   `plugins/haseen.weather/Widget.qml:27`).
7. **States.** Omarchy keeps the bar foreground and changes the glyph:
   bluetooth off is U+F00B2 (`plugins/panels/bluetooth/Panel.qml:58-63`),
   muted audio U+EEE8 (`plugins/panels/audio/Panel.qml:465-476`); a limited
   network is `active` (`plugins/panels/network/Panel.qml:1286-1291`), whose
   colour is `bar.active` (`WidgetButton.qml:13`). haseen greyed muted,
   off, disconnected and paused widgets with `Theme.muted`
   (`plugins/haseen.audio/Widget.qml:26` and the bluetooth, network and media
   widgets), used `Theme.warning` for a limited link and `Theme.urgent` for a
   battery at 15% or less (`plugins/haseen.battery/Widget.qml:30`).
8. **Battery glyphs.** Omarchy has a charging glyph per tenth and a full one
   (`plugins/panels/power/Model.js:71-84`); haseen had one bolt
   (`plugins/haseen.battery/Model.js:27-35`).
9. **Order and clock.** Omarchy's default bar is menu and workspaces left;
   indicators, clock, weather in the centre; tray first and bluetooth,
   network, audio, power last on the right
   (`/usr/share/omarchy/config/omarchy/shell.json`). Its clock is
   "dddd HH:mm" with 8.75 px a side (`plugins/panels/clock/BarWidget.qml:17-19,
   171`) and does not shrink when pressed (`:176`). haseen had the clock and
   media in the centre, weather in the middle of the right and audio first of
   the last four, and "HH:mm" (`plugins/haseen.clock/Widget.qml:18-23`).
10. **Height.** Omarchy's top bar is 26 px (4.5's `Commons/Style.qml:344`,
    `size-horizontal`). haseen shipped `"height": 28`
    (`share/haseen/default/shell.json:4`), which overrides the 26 px default
    (`Haseen/Config.qml:30-32`).
11. **Workspaces.** Omarchy's cells are 20 px, 1 px apart, 1.5 px after the
    last, 0.5 opacity when empty and 1 otherwise, fading over 140 ms
    (`plugins/bar/widgets/Workspaces.qml:242-280`, `WidgetButton.qml:104-106`).
    haseen's were `round(12 * 1.6)` = 19 px with no gap
    (`plugins/haseen.workspaces/Widget.qml:68`), with a third opacity (0.75)
    for a workspace shown on another monitor, and no animation.
12. **Open panel.** Omarchy draws a 2 px accent mark on the widget's inner
    edge while its panel is open, at least 10 px or 55% of the widget,
    inset 2 px, at 0.9, fading over 120 ms (`plugins/bar/Bar.qml:3099-3110,
    3242-3270`). haseen had none.
13. **Tray.** Omarchy 4.6: 27 px cells with 12 px icons
    (`plugins/bar/widgets/Tray.qml:28,961-966`), a drawer that opens over
    200 ms and closes over 135 ms on `easeOut` (`:50-52,259-278`), and a
    chevron that never turns (`:320-326`). haseen: 24 px cells with 14 px
    icons (`plugins/haseen.tray/Widget.qml:31`, `TrayItem.qml:35-36`), 300 ms
    OutCubic (`Widget.qml:47-52`), a chevron that flipped and turned accent
    while pinned.
14. **Tooltips.** Omarchy waits 400 ms, then shows the next tooltip at once
    for 400 ms after one hides (`plugins/bar/Bar.qml:1617-1671`); its bubble
    has 10 px by 7 px of padding, the tooltip colours and a 1 px tooltip
    border, 6 px from the widget (`:2120-2166`). haseen's native widgets
    showed one at once (`BarSlot.qml`, `Haseen/Widgets/BarTooltip.qml`), with
    6/3 or 6/6 px of padding and the dimmer `Theme.border`
    (`Compat/Tooltip.qml:27-35`).
15. **Indicators.** Omarchy's indicator is a fixed 21 px status slot dimmed
    to 0.45, fading over 140 ms (`Ui/BarIndicator.qml:45-54`). haseen's was
    the glyph plus 5 px a side, its 0.45 not animated
    (`plugins/haseen.indicators/IndicatorCell.qml:25-27`).
16. **Drag.** Omarchy outlines a dragged widget's room, inset 1 px, 1 px in
    the bar foreground at 0.32 (0.22 on a clear bar), and the ghost the same
    at 0.94 (`plugins/bar/Bar.qml:2280-2300,2636-2645`). haseen filled the
    room with `Theme.selection` at 0.35 and an accent border
    (`BarSection.qml:110-121`).
17. **Motion and colour.** Omarchy fades the bar's colours over 250 ms
    OutCubic (`plugins/bar/Bar.qml:129-137`), a label's colour over 160 ms
    (`WidgetButton.qml:142-145`), and reads `Commons.Color.bar.background`.
    haseen faded the bar over 420 ms InOutCubic (`Bar.qml:116-121`) and drew
    `Theme.background`, though `Theme.bar.background` and `Theme.tooltip.*`
    were defined (`Haseen/Theme.qml:357-375`) and unused.

## Changes

All adapted code keeps Omarchy's MIT notice in its header and names the
file and tag it follows; a new `NOTICE.md` row lists it.

1. **`Haseen/Widgets/OpticalGlyph.qml`** (new): Omarchy 4.6's OpticalGlyph
   on Theme tokens, without its debug outlines (they carried hex colours).
2. **`Haseen/Widgets/BarButton.qml`**: a bar look behind `inBar`, which
   `BarSlot.qml` sets on any widget that declares it (as it sets `vertical`)
   and a button inside a widget sets by hand. On the bar: an OpticalGlyph in
   a `slotSize` cell (`Theme.barMetrics.iconSlot`, a status widget's
   `statusSlot`), a label left of the icon `Theme.space(4)` from its canvas,
   a label alone `horizontalMargin` (8.5) a side, NativeRendering and
   figure-centred; no hover fill, a pointing hand, a 0.9 press over 160 ms
   on `Theme.easeOut` (`pressable: false` for a label to read), colour over
   160 ms, opacity over 140 ms OutCubic; `highlighted` draws the open-panel
   mark. Off the bar (panels use it for small buttons) its old look stays.
3. **`Haseen/Widgets/BarOpenMark.qml`** (new): the open-panel mark.
   `BarSlot.qml` shows it while `shell.qml`'s `openPanels` holds the
   widget's id, or the panel it names in `barPanel` (the clock names the
   calendar), on the bar of the panel's screen, and not while the widget is
   dragged or sits in the overflow panel. `shell.qml` only binds
   `openPanels` and the panel's screen name into each `Bar`.
4. **`Haseen/Widgets/BarTooltip.qml`**: Omarchy's delay (400 ms, then at
   once for 400 ms after a tooltip hides, kept by the new singleton
   `Haseen/Widgets/BarTooltipWarmth.qml`), its padding, colours and border.
   It is a `Scope` now, holding its timer, and keeps `active` and `item` for
   callers. Every haseen bar tooltip goes through it: `BarSlot.qml`'s
   `barTooltip`, idle, pager, privacy, indicators, prayers, the tray icons.
   `Compat/Tooltip.qml` gets the padding, colours and border;
   `Compat/OmarchyHost.qml` already waits Omarchy's 400 ms before it sets a
   target.
5. **`Haseen/Theme.qml`**: `easeOut`, Omarchy's bezier, in exactly the line
   plan 219 adds.
6. **`BarStrip.qml`, `BarSection.qml`**: no spacing between widgets, the
   sections `Theme.space(8)` from the ends; the room a drag opens is
   Omarchy's outline. **`BarDragOverlay.qml`**: the ghost is too.
7. **`Bar.qml`**: `Theme.bar.background`, faded over 250 ms OutCubic; with
   the screen frame on, over the frame's 420 ms InOutCubic
   (`FrameEdge.qml`), so the bar still fades with the rest of the frame.
8. **Widgets.**
   - audio and battery: icon-only; a new `showPercentage` setting (off) puts
     the figure back, left of the icon. Battery: Omarchy's charging glyphs
     (`Model.glyph(percent, charging, full)`), no low recolour; its unused
     `low` setting is gone from the manifest (the warnings use `warnAt`).
   - weather: icon-only in a status slot; `temperature` now defaults to
     false (it was true since plan 180).
   - network: disconnected keeps the bar colour; limited takes
     `Theme.bar.active`. Bluetooth off and media paused keep the bar colour.
     Gestures switched off dims to Omarchy's 0.45 (`dimmed`), not
     `Theme.muted`. The pager's sharing offer and a failed update check take
     `Theme.bar.active`; silenced and snoozed keep the bar colour, their
     glyphs tell them apart.
   - clock: "dddd HH:mm" by default (manifest, widget fallback, and the
     calendar panel's fallback, so its day-name toggle reads the same
     format), 8.75 px a side, not pressable, `barPanel` the calendar.
     `showDayName` works as before: off strips "dddd", on adds it to a
     time-only format (`Haseen/ClockDayName.js`); the vertical format stays
     "HH\nmm".
   - workspaces: 20 px cells, 1 px apart (2 px in a side bar), 1.5 px after
     the last, 0.5 or 1 fading over 140 ms, the active glyph through
     OpticalGlyph, a press and a pointing hand; the urgent tint becomes
     `Theme.bar.active` (by default the same colour as `Theme.urgent`), the
     scratchpad stars stay.
   - tray: iconSlot cells, iconSize icons, 4.6's 200/135 ms drawer, a fixed
     chevron in the bar colour; pinning still keeps every icon out.
   - indicators: statusSlot cells; their dimming fades (BarButton).
   - logo: the mark at the icon size in an iconSlot cell.
   - sysusage: OpticalGlyph icons, no hover fill, a pointing hand.
   - prayers: a bar button (the icon-only label drawn as an icon), no hover
     fill on the strip, the bar's tooltip in the names' font and direction.
   - kblayout, active-window, nook, idle, updates: the bar look through
     BarButton with no change of their own (updates' failure colour above).
9. **`share/haseen/default/shell.json`**: no `bar.height`; centre
   `haseen.indicators`, `haseen.clock`, `haseen.weather`, `haseen.media`;
   right `haseen.tray`, privacy, idle, pager, prayers, sysusage, gestures,
   then bluetooth, network, audio, battery. haseen.indicators is already on
   by default (CLAUDE.md's approved list) and listed in `services`; in the
   bar it leaves out Stay Awake, Do Not Disturb and screen recording while
   idle, pager and privacy show them (`Indicators.js` `entries`), so it adds
   night light, the screensaver hold and the context.

Media stays in the centre after the weather (the brief keeps it there;
Omarchy has no media widget).

## Rejected

- **Omarchy's workspace layout glyphs.** haseen keeps a workspace's layout
  in `toggles/hypr/workspace-layout-<id>.lua`, a file only a non-default
  layout creates (`bin/haseen-toggle-workspace-layout`). A FileView cannot
  watch a file that does not exist yet, and the toggle sends the shell
  nothing, so the first change away from dwindle would show a stale glyph.
  Omarchy has the toggle call `omarchy.workspaces refresh`; adding that to
  haseen's toggle is outside this plan's paths. The active workspace keeps
  Omarchy's tiling glyph, now optically sized.
- **Clicking the active workspace to cycle its layout** (Omarchy
  `Workspaces.qml:280`): the same missing signal; a click focuses, as before.
- **Removing the indicators' floating strip.** Omarchy widens the widget to
  reveal inactive indicators (`plugins/bar/widgets/Indicators.qml`); haseen's
  strip opens over the bar so the clock beside it does not move on every
  hover (plan 120's reason, `plugins/haseen.indicators/Widget.qml` header).
  With indicators now beside the clock, that reason holds more than before.
- **The tray's 600 ms drawer** the audit measured in 4.5: 4.6 changed it to
  200 ms open and 135 ms closed, and haseen already took 4.6's tray fixes
  (plan 216), so this plan follows 4.6.
- **4.6's 6 px gap measured from a label to the icon's ink**: the brief
  asked for Omarchy's 4 px; 4.5 measures it from the canvas, and that is
  what BarButton does.
- **Omarchy's per-item tray pins.** haseen pins the whole drawer
  (`haseen bar tray pin`); pinned, every icon stays visible, which is what
  Omarchy's pins give.
- **Recolouring symbolic tray icons** (Omarchy `Tray.qml:897-930`): it needs
  a shader, which the software renderer forbids (architecture §6).
- **`Theme.bar.text` as the bar foreground**: `FrameTextColor.qml` (plan
  211) sets `Theme.barForeground` and resets it to `Theme.foreground`; the
  bar keeps following it.
- **Hover fill in the overflow panel**: a widget moved there keeps its bar
  look; the panel's own buttons (arrange, the edges) keep BarButton's panel
  look.
- **Omarchy's drag "poof", its clock format cycling and timezone click**:
  new behaviour, not look; out of this plan.

## Evidence

Offscreen renders (Quickshell, software renderer, scratch HOME, fallback
theme, at scales 1, 2 and 3, top and left bars), compared with renders of
`origin/main` from the same harness: the icons share one ink size; muted
audio is drawn in the bar colour; labels sit left of their icons on the
figures' centre line; the clock reads "dddd HH:mm" with its accent mark
under it while the calendar is listed open; workspaces are 20 px apart by
1; a left bar marks the inner (right) edge. No screenshot of a real
machine was taken.

Tests (`tests/run.sh`, hermetic wrapper of the batch brief):

- `tests/test-bar-tooltips.sh`: also checks no window 200 ms into the first
  hover and that the next tooltip, hovered 300 ms earlier, shows at once.
- `tests/test-battery.sh`: the glyph table follows Omarchy's charging glyphs
  (82 units, one more).
- `tests/test-weather.sh`: the default is icon-only and in the centre;
  `temperature: true` still shows "19°".
- `tests/test-bar-basics.sh`: the native tooltip is a BarTooltip.
- `tests/run.sh --affected origin/main` (112 files, the selection widened
  by `shell.qml`, `Haseen/**` and the manifests): 12337/12344 from a short
  bind mount of the worktree (the T3 path's sockets pass 108 bytes:
  test-compat-ipc hung from the real path, 13/13 from the short one). The
  seven failures were old defaults in six assertions (test-logo-helium added
  the weather, now already in the default centre; test-omarchy-system's
  anchors followed the old order; test-shell read the "HH:mm" default;
  test-widgets-a wants media to name `Theme.barForeground`), fixed, those
  four files then 615/615; and test-vapt-workflow, which fails only under
  the bind, 185/185 from the real path.
- `tools/lint.sh` "lint OK", `tools/check-docs.sh` OK.
- After merging main with plans 218, 219 and 225 (pull requests #175,
  #176, #178): `tests/run.sh --affected origin/main` 12429/12430 from the
  short bind, the one failure test-vapt-workflow's, 185/185 from the real
  path; `tools/i18n.py check`, `tools/check-docs.sh` and `tools/lint.sh`
  pass.

## Owner steps

Nothing to run: `haseen update` brings the new bar, and the shell picks it
up at its next start. What to expect, and how to keep the old one:

- **Your own bar arrays win.** `shell.json` replaces each list whole
  (`Haseen/Config.qml`), so a machine whose `~/.config/haseen/shell.json` has
  its own `bar.left`, `bar.center` or `bar.right` (any `haseen bar move`,
  `add` or drag writes one) keeps that section as it is. To take Omarchy's
  order, delete that key from the file, or drag the widgets into it.
- **The weather can move to the centre.** A `shell.json` whose own
  `bar.right` lists `haseen.weather` but which has no `bar.center` takes the
  new default centre, which lists the weather too. The bar keeps each id
  once, first in left, centre, right order (`Overflow.sections` in
  `share/haseen/shell/Overflow.js`), so the weather shows in the centre and
  leaves the right section. To keep it on the right, run
  `haseen bar move haseen.weather right` (or drag it there): that writes all
  three sections, the centre without the weather (plan 224).
- **Height.** A `bar.height` you set yourself stays. Without one the bar is
  now 26 px instead of 28.
- **Figures beside the icons**, for the volume, the charge or the
  temperature:

  ```sh
  echo '{"settings":{"showPercentage":true}}' | haseen plugin settings haseen.audio --yes
  echo '{"settings":{"showPercentage":true}}' | haseen plugin settings haseen.battery --yes
  echo '{"settings":{"temperature":true}}' | haseen plugin settings haseen.weather --yes
  ```

- **The clock** now reads "Sunday 14:05". A `format` of your own stays;
  the calendar's day-name switch still hides or adds the day.
- **Indicators** now sit left of the clock. Night light, the screensaver
  hold and a context other than normal show while on; resting the pointer
  there shows the others, dimmed, to switch on.
