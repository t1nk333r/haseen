# Plan 240: launcher rows type and paste, the keybind sheet's Escape and card, the submenu arrow

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. Four contained changes in haseen.emojisearch,
  haseen.clipboard's provider, haseen.keybinds and haseen.menu. No key chord
  or setting changes. Two visible changes the owner asked for: the keybind
  sheet loses its dim and its own card, and a submenu's header gains a "←".
- **Depends on**: 223 (the paste and type scripts, MenuCard, Escape clears
  first), 232 (the questions this answers), 123 (no dim)
- **Category**: shell, quality of life
- **Planned at**: 2026-12-08, owner decision (below)
- **State**: DONE 2026-12-08 (branch `plugins/launcher-owner-answers`)

## Decision (owner, 2026-12-08)

The owner asked "reaudit all of the plugins and do easy wins and QoL
changes". The launcher group's re-audit left four questions under "Needs the
owner", and plan 232 carried them as "Left for the owner". After that batch
merged the owner said "lets finish it tonight so we install cachyos
towomrrow". The coordinator asked:

> Launcher, keybind sheet and menu: which of these should I build tonight?

The owner ticked every option (owner, 2026-12-08):

- **"Launcher : and > rows type/paste"**: "Enter on the launcher's emoji rows
  types the emoji and on its clipboard rows pastes, as the picker and
  clipboard card do since plan 223. Today they only copy." Ticked.
- **"Keybind sheet Esc clears query"**: "In the SUPER + F1 sheet, a first
  Escape clears a typed query and a second closes, like the menu and
  launcher." Ticked.
- **"Keybind sheet on menu card"**: "The sheet drops its screen dim and own
  card for plan 223's menu card with no dim, as the menu, launcher and
  pickers do." Ticked.
- **"Submenu ← in header"**: "Omarchy's back arrow at the start of a
  submenu's header (a new element, submenus only). Keyboard back,
  right-click and the Back button already work." Ticked.

Opus builds and Sonnet reviews, the owner's standing choice for haseen
(memory: haseen-reviewer-model).

## What changed

### 1. The launcher's `:` and `>` rows type and paste

- `:` (haseen.emojisearch): Enter runs `Emoji.insertScript()`
  (`haseen.emojisearch/Emoji.js:43`): the emoji goes on the clipboard as text,
  then haseen.clipboard's `Cliphist.pasteTail()` presses the paste keys in the
  window under the launcher (Ctrl+Shift+V in a window tagged "terminal",
  Shift+Insert elsewhere), and where it cannot (no wtype, an XWayland window,
  a failed hyprctl read) the emoji stays copied and one low-urgency notice
  says how to paste it. That is the emoji picker's `insertScript`
  (`haseen.emoji/Panel.qml:64-70`) to the byte, which the test compares; it
  is built from the same `pasteTail` rather than copied a third time. The
  notice strings are the picker's ("Copied: %1", "Paste it with Ctrl+V, or
  Ctrl+Shift+V in a terminal.").
- `>` (haseen.clipboard's provider): Enter runs `History.paste(entry)`
  (`haseen.clipboard/History.qml:43`), the clipboard card's own paste, in
  place of `History.copy`.
- The row hints say so: "Emoji  ·  Enter types", "Clipboard  ·  Enter
  pastes", "Image  ·  Enter pastes" (they were "Emoji  ·  Enter copies",
  "Clipboard" and "Image"). The menu's Setup › Launcher Prefixes row now reads
  "search emoji, Enter types" (`share/haseen/default/menu.jsonc:160`), as do
  the emojisearch manifest and the end-user skill
  (`share/haseen/agents/skills/haseen/SKILL.md:214`).
- Both scripts are detached, so they outlive the launcher, which closes on
  the same Enter (`haseen.launcher/Panel.qml:173-180`: `row.run()`, then
  `close()`); the 0.15 s wait in `pasteTail` gives the window under it the
  keyboard back first, as in the picker.

### 2. The keybind sheet: Escape clears first

`Sheet.escapeAction(query)` (`haseen.keybinds/Sheet.js`) returns "clear" for
any typed text and "close" for none; the window's Escape shortcut
(`Overlay.qml`, the `Shortcut` at the end) asks it with the field's text and
clears the field or hides the sheet. The menu (`haseen.menu/Panel.qml`,
handleKey), launcher (`haseen.launcher/Panel.qml:241-245`) and emoji picker
(`haseen.emoji/Panel.qml:116-120`) already did this. A click outside still
closes at once.

### 3. The keybind sheet on the menu's card, no dim

- The full-screen `Theme.background` rectangle at 0.75 is gone; a bare
  MouseArea keeps "a click outside closes".
- The card is `MenuCard` (plan 223): the [menu] background and border (a
  theme's gradient draws as a ring), `Theme.radius`, content inside its
  insets. Its width adds those insets to the 35-characters-a-column width, so
  the columns keep plan 160's room for CAPSLOCK + BRACKETRIGHT.
- The query line is the menu's: heading-size text in the menu font, flush,
  `MenuMetrics.headerHeight` tall, its hint at 0.58; the hairline under it is
  the clipboard card's (`Theme.alpha(Theme.menu.border, 0.28)`,
  `Theme.normalBorderWidth`).
- Colours are [menu] tokens: section names `Theme.menu.selectedText`, keys
  `Theme.menu.text`, descriptions and the empty text `Theme.menu.text` at
  0.52 (Omarchy's detail alpha). The rows' sizes and fonts are unchanged.

Seen offscreen: a harness copy of `Overlay.qml` with `PanelWindow` swapped
for a `FloatingWindow` (the swap `tests/test-keybinds.sh` makes), on a dark
fixture theme, grabbed with `grabToImage`: an 880 x 480 card with no backdrop,
the query hint at the top, the hairline, two columns of sections.

### 4. The submenu's back arrow

Omarchy 4.6-rc2 puts a `PanelActionButton` at the start of the header,
visible when `activeMenu !== "root"`, "←" ("→" right to left) at heading size,
the foreground at 0.55, the selected text on hover, a click calling `goBack()`
(`omarchy@v4.6.0-rc2:shell/plugins/menu/Menu.qml:1606-1624`,
`shell/Ui/PanelActionButton.qml`). haseen's header (`haseen.menu/Panel.qml`)
now has the same: a `backArrow` rectangle, `max(22 px, heading +
spacing.sm * 2)` square rounded to an odd number as Omarchy's, the glyph at
`Style.BACK` (0.55, `MenuStyle.js`), `selectedText` on the menu's selected
fill under the pointer, and a click that emits `activated()`, which calls
`goBack()`. It shows in every submenu and in About, never on the root and not
while picking, where `goBack` refuses. The query moves past it by
`Theme.spacing.sm`, as Omarchy's. A right-click on it still reaches the
card's back (it takes only the left button). The IPC `state` reports `back`.

## No visual clutter

Two visible changes, both the owner's (2026-12-08, the ticked options
above): the keybind sheet now looks like the menu, launcher and pickers and
no longer dims the screen; the "←" is a new element, shown only inside a
submenu, where it is the way back for a pointer user (the owner's option
says "a new element, submenus only"). The launcher's rows change text only.

## Rejected options

- **Shift+Enter to copy only in the launcher**, as the clipboard card has:
  the launcher's key handler passes no modifiers to a provider's row, and
  changing that touches haseen.launcher, outside this plan. The option asked
  for Enter only.
- **A third copy of the emoji script in haseen.emojisearch**: built from
  `Cliphist.pasteTail()` instead, and checked equal to the picker's.
- **Haseen's `PanelActionButton` port or a shared widget for the arrow**:
  haseen has no such widget in `qs.Haseen.Widgets`; one rectangle in the
  header is smaller than a new component for one use.
- **FilterInput for the sheet's field** (input method text): not asked for;
  the field keeps its own scroll keys.
- **The sheet's rows on the menu font**: changing the row font would change
  plan 160's column measure; only the colours moved to [menu].

## Owner steps

None beyond `haseen update` after the merge.

## Tests

Each new check fails on `main`'s sources and passes here (the tests run
against `git checkout origin/main --` of the five changed source paths):

- `tests/test-launcher-providers.sh`: the `:` script is the copy plus
  `pasteTail`; the engine run types the emoji (`wl-copy --type text/plain`,
  then `wtype -M shift -k Insert -m shift` for a Wayland window) with the
  picker's own script, the `>` row decodes the entry and presses the keys,
  one key press each, and both rows' hints say so. Red: the unit check
  throws (`insertScript` is not a function) and the engine run fails with
  it; green 87/87.
- `tests/test-keybinds.sh`: `escapeAction` ("clear" for "zz" and " ",
  "close" for ""); the window copy in the engine draws a MenuCard on the
  [menu] background at `Theme.radius` with nothing behind it, a typed query
  filters, the first Escape clears and keeps it open, the second closes; the
  static checks find MenuCard and no `Theme.background|surface|...`. Red:
  the new checks fail, and the existing engine run with them (main's
  `Sheet.js` has no `escapeAction`); green 196/196.
- `tests/test-menu-cards.sh`: in a submenu the arrow shows, `activated()`
  returns to the root, where it is hidden; the click handler and the glyph
  pair are in the source. Red 147/150; green 150/150.
- `tests/test-menu-back.sh`: the state's `back` is true in System and false
  at the root. Red 34/36; green 36/36, both from a short bind mount (the long worktree path
  breaks its IPC socket, as plan 232 records).
- `tests/run.sh --affected origin/main` (79 files, through the test lane):
  8042/8054. Eleven of the twelve failures are the long worktree path's
  socket and line limits (`test-menu-back`, `test-menu`, `test-omarr`,
  `test-wooting`, `test-media`); those five files pass from a short bind
  mount, with `test-handlers` 914/915 together. The one left is
  `test-handlers.sh`'s "vendor list: covers every type Omarchy's does", which
  reads this laptop's installed `/usr/share/omarchy/default/applications/mimeapps.list`
  (pacman `omarchy 4.6.0-1`, newer than the list tracks); this plan does not touch the
  handlers list, and CI has no Omarchy installed, so it skips there.
- `tools/lint.sh`: lint OK. `tools/check-docs.sh`: OK. gitleaks over the
  branch's range: no leaks; the privacy pattern prints nothing.

