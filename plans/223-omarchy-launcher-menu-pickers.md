# Plan 223: the launcher, menu, pickers and wallpaper transition, as Omarchy draws them

## Status

- **Priority**: P1
- **Effort**: L
- **Risk**: MEDIUM. Every surface here is one the owner opens many times a
  day: SUPER + SPACE, SUPER + D, ALT + V, the emoji and image pickers, and
  every background change. The host is untouched (below); what a user sees
  at once is that the launcher, clipboard and emoji picker open as centred
  cards on the menu's colours, Enter in the clipboard and the emoji picker
  pastes (where it cannot, it copies and says so), the menu's root reads
  "Appearance" third, and a new background arrives with Omarchy's slanted
  wipe.
- **Depends on**: 219 (FilterInput, Theme.easeOut, PanelCard), 152 and 156
  (the carousel and SkewSlice), 161 (the wallpaper transition), 122 and 123
  (the launcher on the menu's card, no dim), 042 (the clipboard preview)
- **Category**: shell, design
- **Planned at**: 2026-12-06, owner decision (below)
- **State**: DONE 2026-12-07 (branch `polish/launcher`; test counts under
  Evidence)

## Decision (owner, 2026-12-06)

The owner asked: "/unslop rewrite and redisgne and give me a polished shell
akin to omarchy". Asked which job (a polish pass against Omarchy, a redesign
of selected surfaces, a full shell rewrite, unslopping the text), the owner
answered "all 4". Asked whether the rewrite also replaces the host, the
owner answered "keep it". Asked which Omarchy choices that conflict with
earlier rules should change, the owner chose only "Lock on blurred
wallpaper", so the owner's waydots key chords (plan 043), the list launcher
(not Omarchy's app grid) and no dimmed backdrop behind the menu, launcher
and pickers stay. Workers: "Opus builds, Sonnet reviews (Recommended)".

This plan rebuilds the launcher, menu, clipboard, emoji and image pickers
and the wallpaper transition on Omarchy 4.5's QML (`/usr/share/omarchy/shell`,
pacman `omarchy 4.5.0-3`), in the order of the design audit
(`audit-launcher-menu-pickers.md`, 36 findings), minus the owner's
exclusions. The audit's lines were rechecked against main at 674621c.

## Decision (owner, 2026-12-07): typing keys

The first review of PR #182 asked whether haseen may type into other
windows, which plan 018 had refused ("haseen never injects keys, so the
emoji is only copied"). The owner chose "Paste and type, as Omarchy
(Recommended)": "Enter pastes the clipboard entry and types the emoji with
wtype. Shift+Enter only copies. Without wtype, or when typing fails, it
copies and shows a short notice. Plan 018's rule is marked superseded."
Plan 018 carries that note. The rejected answers are under Rejected
options.

## What changed

### 1. One card for the menu, launcher, clipboard and emoji picker

- `MenuCard` (new, `share/haseen/shell/Haseen/Widgets/MenuCard.qml`): Omarchy's
  menu card (`plugins/menu/Menu.qml:1306-1316`, `Ui/BorderSurface.qml`): the
  [menu] background (`Theme.menu.background`), the [menu] border
  (`Theme.menu.borderSpec`, the Hyprland active border, drawn as a
  `BorderRing` when it is a gradient or uneven, as `PanelSurface` draws
  one), `Theme.radius`, and `contentTop/Right/Bottom/Left` insets of the
  border plus panelPadding (18 px, `Menu.qml:126`).
- `MenuEmptyState` (new): Omarchy's empty state, a glyph at display-large in
  the selected-text colour at 0.8 over one title-size line at 0.7
  (`Menu.qml:1672-1697`, `plugins/clipboard/Clipboard.qml:586-607`,
  `plugins/emojis/Emojis.qml:316-337`).
- Every query line is a `FilterInput` (plan 219), so fcitx5's composed text
  reaches it (audit 20, 27); a placeholder at 0.58 shows while it is empty
  and has no preedit text, as Omarchy's (`Menu.qml:1421`).
- The launcher, clipboard and emoji picker take the menu's `placement`
  "overlay" (the default in their manifests): a full-screen window, no fade
  (`PanelCard.qml` runs no motion for an overlay, plan 219) and no
  compositor animation (the `haseen-overlay` layer rule), the card centred,
  a click outside closing it. Omarchy's cards appear in one frame
  (`default/hypr/apps/omarchy-shell.lua:12`, `no_anim`; audit 4). "center"
  and "bar" still draw the rows in a panel card.
- No scrim anywhere (owner, 2026-10-25, plan 123; kept 2026-12-06).
  Omarchy draws one behind each card (`Menu.qml:1299`, `Clipboard.qml:329`,
  `Emojis.qml:168`).

### 2. The launcher (still a list)

- On the menu's card and tokens: the card was a `PanelSurface` with the
  accent [popups] border (audit 3); rows take `Theme.menu.selectedBackground`
  and `selectedText` and the [menu] selected border, reserved on every row
  (`Menu.qml:124-125`).
- The compat-import breach is gone: `Panel.qml` imported `qs.Commons` and
  `qs.Ui` for `BorderSurface` and `Border` (`git show
  origin/main:share/haseen/shell/plugins/haseen.launcher/Panel.qml`, lines
  5-6, 56, 321, 334); it now uses only `qs.Haseen` and `qs.Haseen.Widgets`.
- No colour animation on the selected row (it had a 120 ms ColorAnimation,
  same file, lines 335-339; audit 4), and no fade (the overlay above).
- Descriptions only while a query is typed, in Omarchy's 58 px detail row,
  at the foreground's 0.52 (`Menu.qml:157-160,1576`; audit 21). The list's
  height is the rows' own sum, so the card grows as rows gain their line;
  the first keystroke freezes the card's top edge, as the menu's does.
- "Search apps…" (Omarchy's `dock.searchApps`, `plugins/dock/AppGrid.qml:295`)
  and the menu's empty state, 'No matches for "x"' under the glyph
  (audit 22).
- Escape clears the query, then closes (`AppGrid.qml:247-249`; audit 23); in
  a "center" or "bar" panel the host's Escape still closes at once.
- A row takes the hover only once the pointer has moved, as Omarchy's
  PointerMoveGate (audit 23).
- The providers (=, >, :, /, ?, and the unprefixed accounts) are unchanged.
  The prefix hint at the end of the empty query line stays: it takes no
  height, Omarchy has no providers to list, and without it the `=`
  calculator and `>` clipboard prefixes, both on by default, cannot be
  found. It is the foreground at 0.52 now, not `Theme.subtle`.

### 3. The menu

- Colours from `Theme.menu.*` (it hard-coded `Theme.background`,
  `Theme.foreground` and `Theme.accent`, audit 16); the card is `MenuCard`,
  so a theme's gradient border draws.
- Search leaves disabled rows out (`Menu.qml:588-592`; audit 17): they stay
  in their own submenu.
- The wheel scrolls three rows a notch with no momentum
  (`Menu.qml:1444-1452`; audit 18).
- A disabled row fades to 0.4 with the arrow cursor (`Menu.qml:1499,1618`;
  `MenuStyle.js` `DISABLED`; audit 19).
- Every description is the foreground at 0.52, selected or not
  (`Menu.qml:1576`; `MenuStyle.js` `DETAIL`; audit 35). It was
  `Theme.subtle`, which raises the alpha where a theme needs it to reach 3:1;
  `Theme.subtle` stays for the panels that use it, and
  `tests/test-menu-view.sh` still holds it to 3:1.
- `Theme.radius` and `Theme.gapsOut` (`Menu.qml:125,144`; audit 34). It
  rounded at `Config.frameRadius` and sat `Theme.gap / 2` off the edges. The
  owner's rule, one radius for the menu and the windows (plan 046,
  2026-10-08), holds: since plan 114 the windows round at Hyprland's
  rounding, which is `Theme.radius`; `frame.radius` now moves only the
  screen frame.
- The query is a `FilterInput` (audit 27): printable keys and an input
  method's text reach it, and the menu's own key handler sees every key
  first (Backspace, Ctrl+Backspace, Ctrl+U, Escape, the arrows).
- The header text sits flush with the card's edge, as Omarchy's
  (`Menu.qml:1403-1424`; audit 5), and haseen's mark (plan 070) moved to the
  header's far end in the selected-text colour, so it needs no indent. In a
  right-to-left menu both mirror.
- Root order and label as Omarchy's (`default/omarchy/omarchy-menu.jsonc:24-33`;
  audit 15): Apps, Learn, Appearance, Trigger, …. The row keeps the id
  `style` (every `style.*` route, the catalog keys and `WIDE_MENUS`'
  `style.font` stay) and gains the alias `appearance`, Omarchy's route name.
  The Arabic was already "المظهر".

### 4. The clipboard

Omarchy's card (`Clipboard.qml:38-40,329-564`; audit 6-8): centred,
875 x 600 at the base size, a borderless heading-size query line, the list
on the left in 50 px rows of title-size text (images as a square thumbnail
and their line at 0.72), the selected entry in full on the right behind a
hairline (`Theme.alpha(Theme.menu.border, 0.28)`, `Theme.normalBorderWidth`),
the clipboard glyph (U+F014C) over the empty-state line. Plan 042's preview
pane stays, on by default; with it off the list takes the whole card, and
Ctrl+P and PageUp/PageDown work as before. The item count, the eye button
and the per-row trash button are gone (Omarchy has none).

Keys (`Clipboard.qml:360-400`): Enter pastes, Shift+Enter copies only,
Delete removes the entry whatever the query, Shift+Delete asks ("Clear the
whole history? Enter clears it, any other key keeps it." in the header) and
then runs `cliphist wipe`, Home and End jump, Escape clears the query
first. A click pastes.

The paste follows Omarchy's (`bin/omarchy-clipboard-paste-text`,
`--shift-insert`; `bin/omarchy-clipboard-paste-file`), as the owner decided
on 2026-12-07 (above): copy back, wait 0.15 s for the panel to go and the
window under it to take the keyboard, then press the keys that paste the
clipboard there (`Cliphist.pasteScript`). Shift+Insert is not that key
everywhere. Apps read it as paste, but foot 1.28.0, haseen's default
terminal, binds it to `primary-paste` (`/etc/xdg/foot/foot.ini:209`), and so
do kitty, Ghostty and Alacritty (plan 103's table). Omarchy gets away with
it because every terminal config it ships rebinds it to the clipboard
(Omarchy 4.5 `config/foot/foot.ini:20`, `config/alacritty/alacritty.toml:22`,
`config/ghostty/config:26`). haseen's seeded `share/haseen/default/foot/foot.ini`
does not. So one `hyprctl -j activewindow` read, held to a second, picks:
- `wtype -M ctrl -M shift -k v -m shift -m ctrl` (what binds.lua's SUPER + V
  sends a terminal) in a window with the "terminal" tag. That is the tag
  `share/haseen/default/hypr/windowrules.lua` gives the terminal classes and
  binds.lua reads, so the class list stays in one place;
- `wtype -M shift -k Insert -m shift` in any other window.

The entry never reaches wtype, which presses keys only. It fails closed,
pressing no key, when:
- wtype is not installed;
- wtype exits non-zero, as it does without the virtual-keyboard protocol;
- the window is XWayland;
- hyprctl is missing, fails, takes over a second, or prints something jq
  cannot read.

The entry then stays copied, and `haseen-notification-send` shows one
low-urgency notice: "Copied" / "Paste it with Ctrl+V, or Ctrl+Shift+V in a
terminal." (en and ar).

### 5. The emoji picker

Omarchy's card (`Emojis.qml:39-44,166-337`; audit 9-10): 400 x 500, a
borderless query line, cells of `max(44, display + md)` px, one highlight
(the menu's 8% fill; before, `CursorSurface` drew the keyboard cursor at 18%
and the hovered cell at 8% at once), Left and Right wrapping, Up and Down a
row, PageUp and PageDown a page, the glyph empty state. Enter types the
emoji as `omarchy-menu-emoji-insert` does (wl-copy, 0.15 s, then the
clipboard's keys through wtype: Ctrl+Shift+V in a terminal, Shift+Insert
elsewhere), with the clipboard's fallback: the same script after the
copy (`Cliphist.pasteTail`, which the emoji panel carries word for word and
a test compares), so the emoji stays copied and the notice reads "Copied:
😀". `share/haseen/omarchy/bin/omarchy-menu-emoji-insert` does the same
(wl-copy, 0.15 s, the same keys from the same hyprctl read, failing closed,
the notice through `i18n`), with the emoji one argument after `--`. The grid still lists every emoji
(plan 197), not Omarchy's first 1000. The `columns` and `rows` settings
went: the card's width sets the columns.

### 6. The theme, background and image pickers

- `SkewCarousel` waits for its pictures: each slice component reports
  `ready` (decoded, failed or nothing to decode), and the carousel stays at
  opacity 0 until every slice on screen is ready or 400 ms pass, then shows
  in one frame and stays shown (`plugins/image-picker/ImagePicker.qml:652-664`;
  audit 12). The background, theme and image pickers report it.
- The stale comment is fixed: Omarchy's picker draws nothing over the screen
  (`ImagePicker.qml:890`); it shades unselected slices (`:822-825`).
- `haseen.imagepicker` is the carousel now, with labels and the filter
  (audit 13): the grid, its "Images" title, its hint line and its bordered
  search box are gone; `ImageCard.qml` stays, as haseen.themegen's
  image grids draw it. Its slices decode at the
  selected item's size, as the other pickers'.

### 7. The wallpaper transition

Omarchy's reveal (`plugins/background/Background.qml:323-331,487-512`;
audit 31): a band slanted by -0.18 grows from the middle of the screen
outward, 840 ms on OutCubic. Omarchy masks the new picture with that band
through a MultiEffect, which the software renderer cannot draw.
`SlantWipe.qml` (new) cuts the band the way `SkewSlice` cuts a slice (plan
156): the new picture goes into a layer with the inverse shear, and the
layer, a plain rectangle of texture, is drawn sheared back; on the software
renderer the layer stays unflipped and the content flips. No shader:
`tests/test-bg-transition.sh` still finds one `ShaderEffect`. The wipe's
own `Image` asks for the slot's file at the slot's size, so Qt's image
cache hands it the decode the slot made.

It is the `omarchy` effect, and `auto` now picks it (the owner approved
`transition: auto` in plan 161 and asked for Omarchy's look on
2026-12-06). contagion and outline stay one setting away; they no longer
take turns under auto. `transitionDuration` is 0 by default, the effect's
own length: 840 ms for `omarchy`, 1800 ms for the others.

## Rejected options

- **Keep copy-only** (plan 018 stands) and **typing behind a setting, off by
  default**: the owner's other two answers on 2026-12-07 (above).
- **Rebinding Shift+Insert to the clipboard in haseen's `foot.ini`**, as
  Omarchy does in its terminal configs. haseen never edits a user's file
  after seeding it (CLAUDE.md), so everyone with a seeded foot.ini would
  still get the primary selection. The same holds for kitty, Ghostty,
  Alacritty and WezTerm configs, which haseen does not ship. The terminal
  tag that binds.lua's SUPER + V already relies on covers them all.
- **Pressing Shift+Insert when the window cannot be read**: a terminal would
  paste the primary selection, so a failed read presses nothing.
- **ydotool** for typing: it writes to `/dev/uinput`, which plan 093
  refuses; wtype uses the compositor's virtual-keyboard protocol and needs
  no device access.

- **Shading unselected slices at 0.42, as Omarchy does** (brief item 5,
  audit 11). The owner asked on 2026-11-01 for the pickers "like omarchy but
  without the diming" (plan 152), and Omarchy's picker has no other dim than
  that shade (`ImagePicker.qml:822-825,890`). The 2026-12-06 answers changed
  only the lock, so the shade stays out.
- Omarchy's app grid for the launcher, scrims, SUPER + K, Delete to
  uninstall, the dock, key chords: the owner's choices (out of scope).
- A new shader, or a `Shape` with the picture as its fill, for the wipe:
  architecture §6 allows one shader, and the software renderer's Shape has
  no texture fill.
- A rotated, clipped item for the wipe's edges: the software renderer clips
  to axis-aligned rectangles; the sheared layer is the cut SkewSlice already
  proved at scales 1, 1.25 and 2.
- Keeping contagion and outline in turn under `auto`: on the software
  renderer haseen runs on they were a crossfade; Omarchy's wipe draws there.
- Moving the launcher onto `Theme.launcher` ([launcher]): the brief asks for
  the menu's tokens, and the menu and the launcher open the same box
  (plan 122).
- Dropping the launcher's prefix hint (above).
- Omarchy's select mode extras, `mode: "input"` and multi-select with ✓/○
  and an "Apply" row (`Menu.qml:31,645`; audit 25): deferred. Their callers
  are `omarchy-menu-input` (a floating-terminal prompt today) and
  `omarchy-menu-select --multiple` (refused with exit 2), which live in
  `share/haseen/omarchy/bin/` and `bin/haseen-menu-select`, outside this
  plan's paths. The IPC `menu select(request)` reads a JSON file, so a later
  plan can add both without changing its signature.
- Two new widgets in `Haseen/Widgets` touch a path plan 219 owns; the four
  cards would otherwise each carry the same card and empty state.

## Owner steps

None to install. wtype is in Omarchy's own package set; where it is
missing, or cannot type into the window, Enter in the clipboard and the
emoji picker copies and a notice says to paste with Ctrl+V. An older
shell.json that still sets the removed `columns` and `rows` (haseen.emoji,
haseen.imagepicker) or `maxRows` and `previewHeight` (haseen.clipboard)
needs no edit: `Plugins.settingsFor` passes them through, no panel reads
them, and nothing validates a user's plugin settings against the manifest
(`haseen plugin validate` checks the plugin directory and reports the three
plugins `ok`). `tests/test-menu-cards.sh` loads the emoji and clipboard
cards with those keys set and finds no warning. After
`haseen update`: SUPER + SPACE and SUPER + D open the same card, ALT + V the
clipboard card, and the next background change shows the wipe. To keep the
earlier transitions: `"plugins": {"haseen.background": {"settings":
{"transition": "contagion"}}}` (or `outline`).

## Evidence

- Offscreen renders checked (a scratch harness: Quickshell, a
  FloatingWindow, `grabToImage`, a fixture tokyo-night palette and a stub
  `cliphist`; nothing from a live machine): the menu at rest (Appearance
  third, the mark at the header's end) and searching ("the": the Theme rows
  with their path at 0.52); the launcher at rest (ten 50 px rows, the size of
  the menu's card) and under a query (58 px rows with descriptions, the top
  edge kept); the launcher in a "center" panel; the clipboard card (875 x
  600, the hairline, the preview pane); the emoji card (44 px cells, one
  highlight) and its empty state; the image picker's carousel; the wipe at
  0.6 at scale 1.25 (the band slanted, the picture upright). Compared with
  the Omarchy QML values cited above.
- `tests/test-menu-cards.sh` (new): 43/43. Static rules, then the four
  cards in the real engine on a gradient [menu] border: the ring, Escape
  clearing a query, 50 and 58 px rows, the emoji wrap and 44 px cells, the
  clipboard's confirm, End and paste, the emoji's Shift+Insert, the menu's
  search without its disabled row, `Theme.radius`.
- `tests/test-bg-transition.sh`: 153/153, with the wipe drawn on the
  software renderer at scales 1 and 1.25 (20 new checks each: no shader, no warning, the eleven frame checks, and inside
  and either side of the band, its slant at the top and bottom) and the new
  settings, durations and `auto`.
- `tests/run.sh --affected origin/main` (91 files) ran in parts. From the
  long worktree path the first 23 files ran with one failure, the carousel's
  comment check on `SlantWipe.qml` (reworded), and then the run stopped in
  `tests/test-compat-ipc.sh`, which waits until its timeout on the IPC
  socket. The other 68 ran in four short-path worktrees: 1901/1902,
  1739/1743, 2101/2102 and the fourth stopped again in
  `test-compat-ipc.sh`. The failures were this plan's: `ImageCard.qml`,
  deleted at first, is haseen.themegen's grid card too (restored),
  `tests/test-surfaces.sh` and `tests/test-menu.sh` asserted the launcher's
  old tokens, row height and placement and the old root order (updated).
  Rerun: the fourth part without `test-compat-ipc.sh` 1146/1146;
  `test-surfaces`, `test-menu`, `test-themegen-keys`, `test-widgets-c` and
  `test-themegen` 811/812, the one failure a quote this plan's edit left
  open in `test-surfaces.sh`, then 121/121.
- After merging origin/main (1d738d5d: plans 222 and 224) and emptying
  `tests/test-native-imports.sh`'s allow-list (the launcher no longer
  imports qs.Commons or qs.Ui; that test 2/2), the affected selection is 93
  files. The 92 other than `test-compat-ipc.sh` ran in four short-path
  worktrees at the merged head: 2416/2416, 2770/2770, 1936/1936 and
  2258/2258, 9380/9380 in all.
- `tests/test-compat-ipc.sh` fails the same twelve checks and times out the
  same way in a worktree of origin/main (674621c), so it is not this plan's.
- `tools/lint.sh` "lint OK", `tools/check-docs.sh` "check-docs OK",
  `tools/fonts.py check` (303 files after the merge, one family, one scale),
  `tools/i18n.py check` clean (two new strings with Arabic, five stale ones
  removed), gitleaks over the branch's range "no leaks found", and the
  privacy pattern printed nothing.

### Review round 2 (PR #182)

The independent review of PR #182 asked for the typing decision to be
recorded (above), and for these changes, all made in PR #182:
- a copy and a notice where the paste or the emoji insert cannot type;
- `omarchy-menu-emoji-insert` typing as the picker does;
- the GPU path drawing the wipe;
- `MenuCard` and `MenuEmptyState` in the architecture;
- "Appearance" in `bin/haseen-theme-generate`, haseen.themegen's header and
  haseen.menu's manifest;
- the Arabic confirm reading "ويُبقيه";
- the removed settings checked against an older shell.json (owner steps);
- `docs/reference-shell-gaps.md` no longer citing plan 018's rejection.

- `tests/test-menu-cards.sh`: 68/68. Added the Shift+Enter copy without a key
  press, `cliphist wipe` once after Shift+Delete and Enter, the stale emoji
  and clipboard settings loading without a warning, and the emoji script's
  tail being the clipboard's. It also runs the paste and the emoji insert
  scripts on a PATH of stubs only:
  - no wtype, a failing wtype and an XWayland window each copy and show the
    one notice;
  - a hostile entry reaches cliphist and wl-copy byte for byte, wtype gets
    only the keys, and nothing in it runs.
- `tests/test-omarchy-menu.sh`: 183/183. It covers the same four cases for
  `omarchy-menu-emoji-insert` with a hostile emoji, on a PATH without the
  real wtype and hyprctl, and the dry run printing the wtype call.
- `tests/test-bg-transition.sh`: 153/153 in the sandbox, and 256/256 with
  `HASEEN_GL_DISPLAY=:0`, where the wipe is drawn on the rhi path at scales
  1 and 1.25.
- The affected selection against origin/main (1d738d5d) is 95 files. The
  94 other than `test-compat-ipc.sh` ran in four short-path worktrees:
  2399/2399, 2942/2942, 2363/2363 and 2044/2044, 9748/9748 in all.
- `tools/lint.sh` with shellcheck 0.12.0, `tools/check-docs.sh`,
  `tools/i18n.py check` (two new strings in shell.json and notify.json, with
  Arabic) and `tools/fonts.py check` (303 files) are clean.

### Review round 3 (PR #182)

The delta review of PR #182 confirmed every round 2 item and asked for one
change, made in PR #182. Shift+Insert pasted foot's primary selection, not
the entry, because haseen does not rebind it as Omarchy's terminal configs
do (§4 above).
- `Cliphist.pasteTail`, the emoji panel's copy of it and
  `omarchy-menu-emoji-insert` read the "terminal" tag from one
  `timeout 1 hyprctl -j activewindow`. A terminal gets Ctrl+Shift+V and any
  other window Shift+Insert.
- A missing, failing, slow or unreadable hyprctl now presses no key. The
  round 2 test "clipboard paste without hyprctl: Shift+Insert, no notice"
  is now "no key is pressed".
- `tests/test-menu-cards.sh`: 115/115. Both scripts, on a PATH of stubs
  only:
  - foot, kitty, Ghostty and Alacritty windows get Ctrl+Shift+V;
  - Firefox and Nautilus windows get Shift+Insert;
  - each of these presses no key and shows the notice: no wtype, wtype
    failing in a terminal and elsewhere, an XWayland window, and hyprctl
    missing, failing, hanging past the second or printing no JSON;
  - each window class is checked against windowrules.lua's terminal tag
    pattern;
  - the hostile entry still reaches only cliphist and wl-copy.
- `tests/test-omarchy-menu.sh`: 205/205, the same cases for
  `omarchy-menu-emoji-insert`.
- The affected selection against origin/main (1d738d5d) is 95 files. The
  94 other than `test-compat-ipc.sh` ran in four short-path worktrees:
  2399/2399, 2942/2942, 2383/2385 and 2091/2091.
  - The two failures were `tests/test-core.sh`'s `run_cold` checks that fall
    back to `/tmp`, run while the host's `/tmp` quota was full.
  - With `/tmp` writable again, `test-core.sh` alone passes 167/167, so all
    9817 checks pass.
  - `test-core.sh` is selected through shared paths; this plan does not
    touch `run_cold`.
- `tools/lint.sh` with shellcheck 0.12.0, `tools/check-docs.sh` and
  `tools/i18n.py check` are clean.

## Follow-up after the merge

The third review (pull request #182) approved with four small notes, fixed
in a follow-up pull request:

- `omarchy-menu-emoji-insert --help` still said it typed with Shift+Insert;
  it now names both keys (Ctrl+Shift+V in a terminal, Shift+Insert
  anywhere else).
- A comment in `haseen.clipboard/History.qml` left over-long by a rewrap.
- An empty `hyprctl -j activewindow` reply (`{}`, no window has focus)
  pressed Shift+Insert into nothing. It now fails closed like the other
  unreadable replies: no key, the text stays copied, and the notice shows.
  The test is for the window's address, not its class: Hyprland 0.56.2
  reports a Wayland client without an app id as `"class": ""` with a real
  address, and such a window, which can never carry the terminal tag, still
  gets Shift+Insert. `tests/test-menu-cards.sh` and
  `tests/test-omarchy-menu.sh` test both.
- `tests/test-menu-cards.sh` checks footclient, WezTerm and haseen's
  floating terminal class against the terminal tag pattern too.
