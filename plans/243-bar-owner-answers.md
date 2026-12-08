# Plan 243: bar hover text, media hides a stopped player, audio right-click mutes

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. Four widgets get a `barTooltip` string that BarSlot already
  shows; one widget hides in a case where it showed a useless name; one
  mouse button that did nothing now mutes. No default setting changes.
- **Depends on**: 080 (haseen.kblayout), 095 (haseen.active-window), 106
  (the network panel's connectivity reading), 119 (`barTooltip` in BarSlot),
  207 (`BarTooltip`), 220 (icon-only status widgets, Omarchy's tooltip delay),
  230 (the re-audit that left these four questions)
- **Category**: bar widgets
- **Planned at**: 2026-12-08, owner decision (below)
- **State**: DONE 2026-12-08 (branch `plugins/bar-owner-answers`)

## Decision (owner, 2026-12-08)

Earlier, the owner asked to "reaudit all of the plugins and do easy wins and
QoL changes". Plan 230 took the bar group's findings and left four questions
for the owner (`plans/230-bar-fixes.md`, "Left for the owner"). After that
batch merged, the owner said: "lets finish it tonight so we install cachyos
towomrrow". The coordinator then asked four multiple-choice questions, and the
owner ticked every option. The one this plan builds:

> Q "Bar and the other plugins: which groups should I build tonight?"
>
> - "Bar hover text and clicks" — Hover text on network, active window, media
>   and keyboard layout (plan 207 rule). Media hides a stopped player.
>   Right-click on audio mutes it.

Answer: ticked (owner, 2026-12-08).

The coordinator's brief settled the details the option leaves open: the
keyboard layout's hover text ends with " · Super + I" (Omarchy's suffix; plan
230's second question), media hides while the chosen player has no title and
no artist, and the audio right click mutes the output and the inputs as
Omarchy's does, with the middle click kept as it is.

**No visual clutter.** The hover text is a new on-screen element, approved by
the ticked option above. It is not always visible: BarSlot shows it only while
the pointer rests on the widget and that widget's panel is closed
(`share/haseen/shell/BarSlot.qml:104-109`), after Omarchy's delay
(`BarTooltip.qml`, plan 220). Three of the four show text only when the bar
hides it (a cut title, a vertical bar's lone glyph, a link the icon marks but
cannot explain); that is plan 207's line that a widget whose panel says more
needs no hover text (`plans/207-omarchy46-lock-bar-layout.md:181-182`), kept
wherever the text adds nothing. Hiding a stopped player removes an element.

## Changes

| Widget | Change | Omarchy reference (v4.6.0-rc2) | Test |
|---|---|---|---|
| haseen.network | hover text "Sign in to network" behind a captive portal, "Limited internet access" on a limited link, none otherwise | `shell/plugins/panels/network/Panel.qml:1292-1293` | `tests/test-network-panel.sh` |
| haseen.active-window | hover text: the whole title, when the bar shows less of it | `shell/plugins/bar/widgets/ActiveWindow.qml:63` | `tests/test-bar-basics.sh` |
| haseen.media | hidden while the chosen player has no title and no artist; hover text: the whole label, when the bar cut it or shows only the glyph | `shell/plugins/services/media/BarWidget.qml:14,27,107` | `tests/test-media.sh`, `tests/test-widgets-a.sh` |
| haseen.kblayout | hover text: the layout's name and " · Super + I" | `shell/plugins/bar/widgets/KeyboardLayout.qml:264`, `KeyboardLayoutModel.js:120-125` | `tests/test-keyboard.sh` |
| haseen.audio | a right click mutes the output and the input, or unmutes both when nothing is audible; the middle click still mutes the output alone | `shell/plugins/panels/audio/Panel.qml:720-724` (`toggleAllMuted` at `:527-532`) | `tests/test-audio-panel.sh` |

### haseen.network

`Model.barHint(connectivity)` (`haseen.network/Model.js`) maps the panel's
connectivity word to the hover text: `portal` to "Sign in to network",
`limited` to "Limited internet access", anything else to "". The widget reads
connectivity exactly as the panel does, through `Model.connectivityState`
with NetworkManager's check flags (`haseen.network/Panel.qml:86-92`), so with
checking off, when NetworkManager keeps a stale answer, the hover text claims
nothing. The icon's active colour still follows the raw `limited` flag, as
before (plan 220).

"Sign in to network" was already in the catalog (the panel's row). "Limited
internet access" is Omarchy's English text for `network.limitedAccess`
(`default/i18n/en/shell.json:536` at v4.6.0-rc2), new in haseen's catalog; its
Arabic, "وصول محدود إلى الإنترنت", is Omarchy's own
(`default/i18n/ar/shell.json:602`) and the same as haseen's existing
"LIMITED INTERNET ACCESS" (`share/haseen/i18n/ar/shell.json:813`). Omarchy's
"Sign in to this network" (`en/shell.json:563`) was not copied: haseen's
panel already says "Sign in to network", and one wording reads better.

### haseen.active-window

The widget names what it shows, `shown` (the title less a trailing app name,
plan 155), and sets `barTooltip` to the raw title whenever the bar shows less
than it: by the character budget, by dropping the app's name (both caught by
`text !== title`), or by the optional pixel clamp (`maxTextWidth > 0 &&
labelWidth >= maxTextWidth`, BarButton's own `labelWidth`). A title the bar
shows whole has no hover text. Omarchy shows its title on every hover; haseen's
widget already shows the whole title in that case. (Review: the first version
compared with `shown`, so a title shown without its " - App" suffix had no
hover text.)

### haseen.media

`Media.hasTrack(title, artist)` is true when either is non-blank; the widget
is `visible: hasTrack` and takes no room otherwise. Before, `Media.pickIndex`
fell back to a stopped or untitled player (`Media.js:11-18`) and
`Media.label` showed its identity (`Media.js:21-27` before this plan), so a
browser whose video ended sat in the bar as "▶ Chromium" and a click did
nothing. The pick itself is unchanged, so the panel still opens on the same
player.

With the identity no longer reachable for a titled-less player that has an
artist, `Media.label` now shows the artist alone there (when `showArtist` is
on), not the player's name. Omarchy's label shows nothing but the glyph in
that case (`BarWidget.qml:56-61`, `visible: ... root.title !== ""`); the
artist says more.

The hover text is the whole label ("Artist - Title", as the bar draws it)
when the bar cut it to `maxLength` or shows only the glyph (a vertical bar).
Omarchy's order is "Title — Artist" (`BarWidget.qml:107`); haseen's hover text
keeps the bar's own order, so the two never disagree.

### haseen.kblayout

`barTooltip` is `Keyboard.layout + " · Super + I"`: the xkb description
("English (US)", "Arabic"), as Omarchy's `inputTooltip` builds it for more
than one layout (`KeyboardLayoutModel.js:122`). The widget shows only with two
or more layouts (`haseen.kblayout/Widget.qml`, `visible: multi`), so the
suffix always applies. Super + I is the fcitx5 switch key haseen seeds
(`share/haseen/default/fcitx5/config:17`, `0=Super+i`), as in Omarchy. The
description is xkb's text and the key is a key name, so neither goes through
`I18n.tr`.

### haseen.audio

`Model.muteAll(outputMuted, inputMuted)` returns whether to mute: true while
any present device is unmuted, Omarchy's `var mute = anyAudible`
(`audio/Panel.qml:226,528`). The widget's `toggleAllMuted()` applies it to the
default sink and the default source (`Pipewire.defaultAudioSource`, now
tracked by its `PwObjectTracker` so the source's mute is live).

**Why both buttons.** The right click is Omarchy's habit, and the owner wants
Omarchy's feel; it silences everything at once, the microphone included,
which is what a hurried click on the speaker usually means. The middle click
has muted the output alone since the widget was written, and it is the only
way from the bar to silence the speakers while keeping the microphone open
(on a call). Keeping it costs nothing: Omarchy's button does nothing on a
middle click.

Omarchy also mutes an input Quickshell refuses as untyped, through `wpctl`
(`UntypedInput`, `audio/Panel.qml:194,530`). haseen's audio panel has no such
path (`haseen.audio/Panel.qml:45` reads `source.audio`), so the bar's right
click skips an input it cannot reach, as the panel does.

## Rejected options

- **Hover text on every hover, as Omarchy's active-window and media widgets
  do**: the text would repeat what the bar already shows in full. Plan 207's
  rule (`plans/207-omarchy46-lock-bar-layout.md:181-182`) is kept wherever the
  hover text would add nothing.
- **Picking a titled player over an untitled playing one in
  `Media.pickIndex`**: the option says "hides a stopped player", and the
  panel's switcher shares the pick (`Media.selectIndex`); changing it would
  move the panel's default too.
- **Coloring the network icon from the same checked connectivity**: it would
  change plan 220's behaviour with checking off; out of this item's scope.
- **The right click muting only the output**: that is the middle click's job
  already; Omarchy's mutes both, and the brief asks for Omarchy's.
- **Translating the kblayout hover text**: the layout name is xkb's own
  description and the key is a key name (above).

## Tests

Each new check failed on `main`'s code first (4e03fd01), then passed:

- `tests/test-network-panel.sh`: 5 of 100 failed before (the unit runner's
  exception, its count, two wiring checks), 99/99 after.
- `tests/test-audio-panel.sh`: 7 of 20 failed before, 19/19 after.
- `tests/test-widgets-a.sh`: 4 of 94 failed before, 92/92 after.
- `tests/test-bar-basics.sh`: 4 of 152 failed before, 152/152 after.
- `tests/test-keyboard.sh`: 2 of 53 failed before, 53/53 after.
- `tests/test-media.sh`: 3 of 46 failed before, 46/46 after (from a short
  bind mount: from the T3 worktree's path the fake bus socket's path is too
  long, the known limit).

(A failing unit runner logs one extra check per failed unit, so the before
and after totals differ by those lines.)

`tests/run.sh --affected origin/main` (17 files, through the test lane, from
a short bind mount): 1604/1604 passed.

The two hover texts were also rendered offscreen with Quickshell's software
renderer (a fake toplevel, `BarTooltip` grabbed to PNG): the active-window
title and "English (US) · Super + I" draw as plain text in the tooltip card.

## Owner steps

None beyond `haseen update` once this merges.
