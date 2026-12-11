# Plan 219: Omarchy's panel controls and motion in haseen's widget library

## Status

- **Priority**: P1
- **Effort**: M
- **Risk**: LOW to MEDIUM. The new widgets have no user yet; plans 222
  (panels) and 223 (launcher, menu, pickers) move the surfaces onto them.
  What a user sees at once: every native panel fades and grows out of the
  bar over 180 ms and goes in 120 ms instead of vanishing, a panel taller
  than the screen scrolls instead of running off it, a panel opened by a
  key hangs under its own bar widget, panels show over a fullscreen window,
  sliders glide to a new value, and buttons and pills give a little under a
  press. The host contract is unchanged (below).
- **Depends on**: 115 (Omarchy's look and controls), 049 and 112 (panel
  placement, the bar's slots), 184 (the capture-aware focus grab)
- **Category**: shell, design
- **Planned at**: 2026-12-06, owner decision (below)
- **State**: DONE 2026-12-07 (branch `polish/widgets`; test counts under
  Evidence)

## Decision (owner, 2026-12-06)

The owner asked: "/unslop rewrite and redisgne and give me a polished shell
akin to omarchy". Asked which job (a polish pass against Omarchy, a redesign
of selected surfaces, a full shell rewrite, unslopping the text), the owner
answered "all 4". Asked whether the rewrite also replaces the host
(shell.qml's plugin loader, `Haseen/Plugins.qml`, `PanelPopup.qml`, the IPC
handlers and `Compat/`), the owner answered "keep it". Workers: "Opus
builds, Sonnet reviews (Recommended)".

This plan builds the shared pieces the redesign stands on: Omarchy's panel
controls and its panel motion. "Keep it" for the host means `PanelPopup`
still is the window the shell opens per panel through a LazyLoader, with the
same IPC (`panel toggle|open|close`), the one-open-panel rule, lazy
creation and destruction, the capture-aware focus grab and the keyboard
priming; this plan changes how the card inside it moves and where it hangs,
and makes the LazyLoader wait for the card's fade before it destroys the
window.

## What changed

### 1. Theme tokens

- `Theme.easeOut` = `[0.23, 1.0, 0.32, 1.0, 1.0, 1.0]`, exactly Omarchy's
  line (`/usr/share/omarchy/shell/Commons/Style.qml:371`, pacman
  `omarchy 4.5.0-3`; the same at `v4.6.0-rc2:shell/Commons/Style.qml:383`),
  at `share/haseen/shell/Haseen/Theme.qml:152`, re-exported by the compat
  Style (`share/haseen/shell/Compat/Omarchy/Commons/Style.qml:225`). The
  line is written character for character as the brief asks, because plan
  220 may add the same line in parallel; `tests/test-panel-controls.sh`
  checks it with `grep -x`.
- `Theme.dim(c)` = `Qt.darker(c, 1.4)` (`Theme.qml:122`), Omarchy's caption
  color (`Ui/PanelHero.qml:23`; `plugins/panels/audio/Panel.qml:880,917`).
- `Theme.surfaceSpec` returns `widths` per side besides `width`
  (`Theme.qml:357-370`): the width key takes one to four CSS-style values,
  then `-top`/`-right`/`-bottom`/`-left` keys override a side, as Omarchy's
  `Border.surfaceWidths` (`Commons/Border.qml:111-121`) does. `width` stays
  the top width, so every caller that draws a uniform border is unchanged.
  `BorderRing` draws a spec's `widths`, and `PanelSurface` draws an uneven
  border as a ring, inset per side.
- `Theme.barMetrics.notchHeight` (`Theme.qml:735`), Omarchy's
  `bar.notch-height` (`Style.qml:346-352`): a calibrated cutout in logical
  px, never scaled with the font; re-exported as `Style.bar.notchHeight`.

### 2. New widgets in `qs.Haseen.Widgets`

Each keeps Omarchy's MIT notice in its header and has a `NOTICE.md` row.

- `PanelHero`: Omarchy's `Ui/PanelHero.qml:5-112`. A display-size (24 px)
  glyph (`iconText`, or any item through `iconComponent`), a bold title at
  `font.title`, an uppercase caption at `font.caption`, bold, letterSpacing
  1.2, in `Theme.dim()`, an optional `detail` tag and a `trailingControl`
  whose room the hero reserves. Omarchy 4.6 sets the title past a fixed slot
  for the glyph, `round(display × 7 / 6)`, so it lands at the same place in
  every panel (`v4.6.0-rc2:shell/Commons/Style.qml:269-275`,
  `Ui/PanelHero.qml:40`); haseen takes 4.6's.
- `PanelActionButton`: Omarchy's `Ui/PanelActionButton.qml:28-105`. A
  borderless square icon button, whole and odd in size (23 px at base 12),
  the hover-cursor fill under the pointer or a keyboard cursor, `urgent`
  hovering in the urgent color, a dimmed glyph when disabled, an optional
  tooltip; 4.6's `outlined` (an accent outline and glyph instead of a fill)
  and `iconSource` (`v4.6.0-rc2:shell/Ui/PanelActionButton.qml:32-33,46-48`).
- `PanelToolTip`: Omarchy's `Ui/PanelToolTip.qml:19-52` (identical in 4.6).
  A QtQuick.Controls ToolTip with Omarchy's 400 ms delay, no outer padding,
  the [tooltip] surface on a `PanelSurface` card (so a gradient border
  draws), body-small text, control padding inside each side's border.
- `FilterInput`: Omarchy's `Ui/FilterInput.qml:6-26` (identical in 4.6). A
  TextInput, so fcitx5 composition reaches it; the caret is an empty
  delegate pinned to the end, nothing is ever selected, every key goes to a
  `keyHandler` first, and Alt and Super chords are never typed. The theme's
  font, size and color by default (tools/fonts.py rule 1).

### 3. Existing widgets

- `TrackBar` as Omarchy's `PanelSlider` (`Ui/PanelSlider.qml:47-110`): the
  track inset by knobSize / 2 at each end, so the knob never leaves the bar
  (before: the track spanned the full width and the knob was clamped,
  `git show origin/main:share/haseen/shell/Haseen/Widgets/TrackBar.qml`
  line 61); the fill and the knob glide to a new value over 140 ms OutCubic
  except while dragged; notches at each step when `steps > 1` (`steps + 1`
  of them: a 3-level backlight shows 0 to 3); the knob ring and the notches
  in the bar's background, as Omarchy's (before: the popups' background,
  line 86). 4.6's PanelSlider changes (`onCanceled` resetting the drag, a
  zero wheel delta ignored) were already true of TrackBar: `shown` is
  `dragging ? dragValue : value` with `dragging` bound to the MouseArea's
  `pressed`, and its wheel moves only on a whole notch.
- `PanelButton` and `Pill` scale to 0.97 while pressed over 160 ms on
  `easeOut` (Omarchy's `Ui/Button.qml:141-149`) and take `tooltipText`
  (`:151-172`); `Pill` takes an `iconText` glyph before its label (the power
  panel's profile pills, `plugins/panels/power/Panel.qml:466-517`).

### 4. The panel card's motion (`PanelCard.qml`)

The card and its motion moved out of `PanelPopup.qml` into
`share/haseen/shell/PanelCard.qml`, an Item that `PanelPopup` puts in its
layer-shell window. The reason is testing: a PanelWindow has no backend
offscreen ("No PanelWindow backend loaded", probed 2026-12-07 with
`qs -p` under `QT_QPA_PLATFORM=offscreen`), so the motion can only run in a
test from a plain window. `tests/test-panel-controls.sh` hosts the very same
PanelCard under a LazyLoader in a FloatingWindow, as shell.qml hosts the
popup.

As Omarchy's KeyboardPanel (`Ui/KeyboardPanel.qml`):

- opening: `shown` goes 0 to 1 over 180 ms on `easeOut`, driving the card's
  opacity and a Scale from 0.97 (`:523-541`);
- the Scale's origin is the point on the card's bar-facing edge nearest the
  widget it hangs under (`growOrigin`, `:267-276`;
  `PanelPlacement.growOrigin`), the middle of that edge without one, the
  center for a "center" placement;
- closing: 120 ms, then `closed` (`PanelCard.qml:81-88`). shell.qml keeps a
  `livePanels` list beside `openPanels`: an id joins it whenever it joins
  `openPanels` (whoever changed that list, `Compat/Runtime.qml:286` included)
  and leaves only when its card reports `closed` (`shell.qml:123-140`). The
  LazyLoader is active while the id is live (`shell.qml:344`), so the
  window is destroyed only after the fade. A panel reopened during the fade
  animates back on the same window and never reports `closed`;
- while it goes the window takes nothing: `keyboardFocus` None, an empty
  input `mask` (the click-through `Region {}` FrameCorners and BarMist
  already use), the focus grab off, Escape off, the card disabled
  (`PanelPopup.qml:67,85`);
- each panel keeps its own opener and screen (`shell.panelPlaces`), so the
  card fading out stays put while the next one opens. Every opening in
  `togglePanel` records its place first, the capture toolbar's too: it
  opens over the open panel with that panel's opener and screen, as before
  this plan (plan 184);
- the window asks for the keyboard exclusively until it is active, then on
  demand; the card keeps that flag (`PanelCard.qml:54,125,140`,
  `PanelPopup.qml:84`) and clears it on every opening, so a panel reopened
  during its close fade, on the same window, takes the keyboard again;
- height changes animate over 200 ms on `easeOut` once the card is up
  (`:48-62`), never on its first frames. The window resizes twice, not once a
  frame: to the taller of the old and new card when the change starts, to
  the new one when it ends (`PanelCard.qml:104-117`); inside, the card sits
  against the bar (or centered along a left or right bar);
- the card is capped to the screen less a top or bottom bar and gapsOut off
  each end (`availableCardHeight`, `:196-198`; `PanelPlacement.maxHeight`),
  and the panel scrolls in a Flickable inside it; the Flickable is
  interactive only while capped, so the wheel and drags elsewhere still
  reach the panel, and TrackBar keeps its own drag (`preventStealing`);
- every duration goes through `Theme.duration()`, so with Hyprland's
  animations off nothing moves and a closing panel goes at once;
- a safety Timer (`// haseen:ui-timeout`, 400 ms, `PanelCard.qml:169`) ends
  a close whose animation never ran, so no window is ever kept.

The layer rule `haseen_popped_layers`
(`share/haseen/default/hypr/windowrules.lua`) keeps `no_anim` on
`haseen-panel`: the card animates itself, opening and closing, and the
compositor must not animate it a second time. Only its comment changed.

### 5. The overlay layer

Native panels now sit on `WlrLayer.Overlay` (`PanelPopup.qml:73`), as
Omarchy's panels do (`Ui/KeyboardPanel.qml:130`). On the top layer a
fullscreen window covered the panel, and a panel opened by a key over a
fullscreen game or video (SUPER + SHIFT + D, ALT + V) took the keyboard
while hidden behind it, under Exclusive priming. Hyprland still lays the
panel out against the bar's exclusive zone, so it sits where it did. The
key binds' panel check (`share/haseen/default/hypr/binds.lua:100-131`)
matches haseen panels by namespace whatever the layer, so it is unchanged.

### 6. Placement from a key, the CLI or IPC

Before, a panel opened without a recent bar press was centered on the bar
edge (`PanelPlacement.js:14-16` before this plan). Now it hangs under its
own bar widget when that widget is on the bar, as Omarchy's panels always
hang under their icon (`Ui/KeyboardPanel.qml:240-265`):

- `PanelPlacement.home(panelId, learned, shown)` names the widget: the one
  whose press last opened that panel this session (the clock for the
  calendar, power for the battery panel; shell.qml learns it from the
  press, which now carries the widget's `id`), else the widget with the
  panel's own id, when it is on the bar; else none;
- each Bar registers with the shell (`shell.noteBar`), and
  `BarStrip.openerFor(id)` measures that widget now, as a press on it would
  be measured (`BarStrip.qml:312-339`), or returns null when it is hidden,
  in the overflow drawer or not on the bar;
- with neither, the panel is centered on the bar edge as before.

The brief's words were "the widget's last known centre"; measuring the
widget's slot at toggle time gives the center it has now, which a moved or
resized widget would otherwise have made stale.

## Rejected options

- Animating the window's height every frame, as the content changes: a
  layer-shell reconfigure per frame. Omarchy avoids it with a full-screen
  window; haseen's window stays card-sized (the host is kept), so it grows
  to the larger height once and settles once.
- A full-screen panel window like Omarchy's KeyboardPanel, with its own
  dismissal area and per-output twins: it replaces the host's window, its
  focus grab and its click-outside handling, which the owner kept.
- Morphing one card into the next when switching panels
  (`KeyboardPanel.qml:332-373`): needs one window for both panels; the
  closing card fades while the new one opens instead.
- Keeping the LazyLoader's `active` on `openPanels` and delaying the
  removal in `closePanel`: `Compat/Runtime.qml:286` assigns `openPanels`
  directly, which would have skipped the fade; a list kept from
  `onOpenPanelsChanged` sees every path.
- A blur rule for `haseen-panel` (the panels audit, finding 22): no live
  blur (`docs/architecture.md` §6); the owner adopted only the lock's
  pre-blurred wallpaper.
- Recording each widget's center on every layout change ("last known"):
  measuring on demand costs nothing until a key opens a panel.
- Restyling panels onto the new widgets here: plans 222 and 223 own that.

## Owner steps

None to install. After the update, open a panel from its bar widget and
from its key (SUPER + SHIFT + D, the computer panel) to see the motion and
the placement; open one over a fullscreen window to see it on top. With
`haseen toggle animations` off, panels appear and go at once.

## Evidence

- Review of pull request #176 (first round, Claude Sonnet 5.5): the
  capture toolbar's branch of `togglePanel` returned before recording its
  place, so it opened on the screen of an earlier opening rather than over
  the open panel; and `focusPrimed` was never cleared, so a panel reopened
  during its close fade got the keyboard on demand only. Both fixed. The
  reopen case is checked in the harness (it failed with the reset removed);
  the capture branch only by source, because shell.qml builds layer-shell
  bars no offscreen run can create. A reported second `import qs.Haseen` in
  PanelActionButton.qml was not there (one import, line 6).
- `tests/test-panel-controls.sh` (new): 86/86 after the review round (81/81 before it). The tokens, PanelSurface's
  uneven border, each new widget's states, TrackBar's inset, glide, drag and
  notches, the press give of PanelButton and Pill seen frame by frame, the
  bar's `openerFor`, and PanelCard opening, growing, shrinking, capped and
  scrolling, closing before its window is destroyed, reopened mid-fade, and
  with animations off, at font base 12 and 24, all under the real Quickshell
  engine offscreen with QtTest's TestEvent.
- `tests/test-panel-placement.sh`: 2/2 (44 units, 16 new: `home`,
  `maxHeight`, `growOrigin`).
- Offscreen render checked (a scratch harness, not committed): the hero,
  the action buttons (the urgent one tinted red under the cursor), a
  bordered PanelButton with an icon, an iconed Pill, a plain and a 3-step
  TrackBar with its notches, and a FilterInput without a caret, on the
  tokyo-night palette, compared with Omarchy's QML values above.
- `tests/run.sh --affected origin/main`: 73 files, 7699/7704 on the first
  run. Two failures were this plan's: `tests/test-surfaces.sh` wants a
  ui-timeout Timer to say `repeat: false` (added), and
  `tests/test-i18n.sh`'s mirrored-track probe read the knob by child index
  and the old full-width track (it now finds the knob by name and measures
  the inset track: "140 47 0"). The rest were Unix socket paths past 108
  bytes from the long worktree path (`test-media.sh` "AF_UNIX path too
  long", `test-menu-back.sh`, `test-wooting.sh`). Rerun: `test-i18n`,
  `test-surfaces` and `test-panel-controls` 310/310; `test-media`,
  `test-menu-back` and `test-wooting` 374/374 from a short bind mount.
  After the review round: 7706/7709, the three failures the same socket
  paths; those three and `test-panel-controls` 460/460 from the bind.
- `tools/lint.sh` "lint OK", `tools/check-docs.sh` "check-docs OK",
  `tools/fonts.py check` (295 files, one family, one scale), gitleaks over
  the branch's range "no leaks found", and the privacy pattern printed
  nothing.
