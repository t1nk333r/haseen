# Plan 232: launcher, clipboard, emoji, menu and keybinds fixes from the 2026-12-08 audit

## Status

- **Priority**: P2
- **Effort**: M (fifteen small fixes)
- **Risk**: LOW. Each fix is local to one plugin; no default, setting or key
  chord changes, and nothing new is always on screen.
- **Depends on**: 042 071 081 122 223
- **Category**: shell, quality of life
- **Planned at**: 2026-12-08, owner decision (below)
- **State**: DONE 2026-12-08 (branch `plugins/launcher-fixes`)

## Decision (owner, 2026-12-08)

The owner first asked "there are movemet on plugin i forked see which is which
and tell me", then "start\nand reaudit all of the plugins and do easy wins and
QoL changes". The re-audit of the launcher group (a read-only report on
origin/main e36d543d, 26 findings) is the source of this plan. Its capture and
themegen findings belong to plan 233; this plan takes every finding under
haseen.launcher, haseen.clipboard, haseen.emojisearch, haseen.emoji,
haseen.menu and haseen.keybinds (15). Opus builds and Sonnet reviews, the
owner's standing choice for haseen (memory: haseen-reviewer-model).

Every cited line was rechecked on e36d543d before it changed; all fifteen
reproduced, none was dropped.

## Findings

| # | Finding | Fix | Test | Commit |
|---|---------|-----|------|--------|
| 1 | launcher: Enter or a click on a hint or error row ("=12*(", "Loading emoji…", "No open windows") ran a no-op and closed the launcher, throwing the query away | One launcher rule: a row without `exec` gets `run: null` (`haseen.launcher/Panel.qml:151`) and `launch()` returns false without closing (`:175`). The nine `exec: () => {}` lines in the calculator, commands, emojisearch, websearch and windows providers are gone; haseen.accounts (plan 235's) is untouched, its rows all run | `test-launcher-providers.sh`: Enter on "No open windows" and on "=12*(" returns false, the query stays; no provider has `exec: () => {}` | the one commit |
| 2 | launcher: after one pointer move, a query rebuild let the row under the still pointer take the selection | `onQueryChanged` disarms the inline pointer gate (`pointerMoved = false`, `:270`), as Omarchy's setFilter does (Menu.qml:873-881) | `test-menu-cards.sh`: armed at row 3, a narrowing query and the same point leave row 0 | the one commit |
| 3 | launcher: no PageUp/PageDown | Six rows, wrapping, as the menu (`:252`); `shift()` now wraps any step with a true modulo, so a page from row 0 no longer gives a negative index | `test-menu-cards.sh`: four rows, PageDown 0 → 2, PageUp 2 → 0 | the one commit |
| 4 | clipboard: Delete put the cursor on the newest entry, so Delete, Delete removed the wrong entry (high) | `keptIndex` (`haseen.clipboard/Panel.qml:105`) holds the row the keys, pointer or Delete left the cursor on; the list's `onModelChanged` puts it back, or on the new last row (`:432`), as Omarchy's removeDisplayIndex (Clipboard.qml:251-268). A new query resets it before the list rebuilds | `test-menu-cards.sh`: four entries, Delete on the third keeps index 2 with three left, and the stub's delete log holds only that entry's line | the one commit |
| 5 | clipboard: a row under a still pointer took the selection as the list scrolled or narrowed | haseen.menu's `PointerGate` (`:227`), reset by every key move, Delete and query; rows select through `hover()` (`:133`) | `test-menu-cards.sh`: a key move under the still pointer keeps the key's row, a real move takes it | the one commit |
| 6 | clipboard: the `>` provider ran `cliphist list` on every launcher open, and said 'No matches for ">"' while loading or without cliphist | `History.autoRefresh` (`History.qml:21`) off in the provider, which lists on its first `>` query (deferred out of the results binding); rows without an action for loading, cliphist missing, an empty history and no match (`Provider.qml:44`) | `test-launcher-providers.sh`: nothing read before `>`; "Loading clipboard history…", then the entry, then "No matching entry"; two opens, one `cliphist list` | the one commit |
| 7 | emojisearch: comments cited plan 018's copy-only rule, superseded by plan 223 | Reworded (`haseen.emojisearch/Provider.qml:10-12`, `Emoji.js`); behavior unchanged | none (comment); lint | the one commit |
| 8 | emoji: the same hover problem in the grid | The same gate (`haseen.emoji/Panel.qml:105`), reset in `move()`, `moveRows()` and on new results | `test-menu-cards.sh`: a Right under the still pointer keeps the key's cell | the one commit |
| 9 | emoji: "Loading…" for good when emojis.json cannot be read | `failed` (`:34`) set by `onLoadFailed` (`:165`) or an empty parse; the empty state says "The emoji list could not be read" (an existing string). The list's path is a `dataPath` property so the test points it at a broken file | `test-menu-cards.sh`: a `{` file gives `failed` and that text | the one commit |
| 10 | menu: the cursor tinted a disabled row when nothing in the submenu could be picked | `settle()` returns -1 when no row can be picked (`haseen.menu/Panel.qml:430`); `rebuildDisplay` sets `cursorActive` from it (`:399`), as Omarchy's settleCursor (Menu.qml:656-678); `select()`, Enter and the IPC select do nothing on -1 | `test-menu-cards.sh`: a submenu whose only row is disabled has no cursor, and Enter there does nothing | the one commit |
| 11 | menu: "Nothing here yet" flashed while the menu file or a provider was loading | `loadingRows` (`:161`): the file unread, a route waiting for its provider, or this submenu's provider running or queued (any provider while a search runs); the empty state waits on it, as Omarchy's (Menu.qml:1930). `providerBusy` (`:160`) marks a run from start to exit, because `Process.running` turns true only once the process has started, a frame later (the first test run caught that gap). No new string | `test-menu-cards.sh`: a fonts-provider submenu with a slow `fc-list` stub hides the empty state while it reads and shows it once it answers with nothing | the one commit |
| 12 | menu: right-click and the mouse Back button did not go back | The card's MouseArea takes both and calls `goBack()` (`:1149`), as Omarchy's (Menu.qml:1507-1514) | `test-menu-cards.sh` static: the buttons are accepted | the one commit |
| 13 | menu: About used the bar's colors and read about.txt on every open | `Theme.menu.selectedText` and `Theme.menu.text` (`About.qml:123`); `preload: false` on about.txt (`:55`), as the image check | `test-menu-cards.sh` static: no `Theme.accent` or `Theme.foreground` in About.qml; about.txt not preloaded | the one commit |
| 14 | keybinds: no loading, error or no-match state; a failed read left a blank sheet | The read moves to `haseen.keybinds/Reader.qml`, which keeps the rows read before on failure and the CLI's stderr (`:34`); `Sheet.js` names the empty state (error, reading, no match); Overlay shows it centered in the list, and a failed read's reason replaces the field's hint while old rows show (`Overlay.qml:113`). New strings in Arabic | `test-keybinds.sh` engine block: a fake CLI that exits 1 keeps the one row, sets the error, and the states read reading, error, no match | the one commit |
| 15 | keybinds: the sheet could not be scrolled from the keyboard | `Keys.onPressed` on the search field (`Overlay.qml:268`): Up/Down a row, PageUp/PageDown a page, Ctrl+Home/Ctrl+End the ends, held at the ends; plain Home/End stay with the field; a new query scrolls to the top | `test-keybinds.sh`: `Sheet.scrolledY` for each key | the one commit |

"The one commit" is the pull request's commit, `launcher: fix the launcher
group's re-audit findings (plan 232)`: the fixes share two test files and the
catalog, so they were not split by plugin.

The keybind tests drive `Reader.qml` and `Sheet.js`, not `Overlay.qml`: its
layer-shell `PanelWindow` cannot load offscreen ("No PanelWindow backend
loaded"), which is why the read and the key model left it.

## Review follow-up

Sonnet approved the first head and named three nits, folded into one more
commit:

- **Keybind read that cannot start.** Quickshell emits no `exited` when the
  CLI fails to start, so `reading` stayed true and the sheet said "Reading key
  bindings…" for good (the reviewer reproduced it with `/nonexistent/haseen`).
  `Reader.qml` now ends such a read with "Could not read the key bindings",
  using the `onRunningChanged`-without-exit check that
  `Haseen/ClockSettings.qml` uses for its writer.
- **A route that waits for a refused provider.** `waitingProvider` was cleared
  only by `applyRows`, so a route under a provider `providerAllowed` refuses
  (a Security route while haseen.security is off) kept `loadingRows` true and
  hid the empty state for the rest of the session. `loadProvider` and
  `startProvider` now drop the wait when they refuse or do not know a
  provider (`dropWaiting`), and `loadingRows` counts the wait only while its
  submenu is the one shown.
- **The reason shown twice.** With a failed read and no rows, the field's
  hint and the centered text both said the CLI's reason; the hint now shows it
  only while rows show.

The menu's `providerBusy` keeps the same no-exit gap in theory, but its
command is `bash`, which always starts; a start check there would race the
next queued provider's own start, so it was left as is.

## Rejected options

- Finding 1 by detecting a no-op function in the launcher (its source text):
  fragile; dropping the nine lines is smaller and explicit.
- An inline pointer gate in the clipboard and emoji cards, as the launcher
  has: a third copy of PointerGate. The cards import haseen.menu's, as
  haseen.emojisearch already imports haseen.emoji's search.
- Showing a failed keybind read over old rows in the list: the rows would sit
  under the text; the field's hint carries it instead.
- Home/End in the launcher (optional in the audit): they belong to the query
  field there; left out.

## Left for the owner

From the audit's "Needs the owner" list, not implemented:

1. Should the launcher's `:` emoji rows and `>` clipboard rows type or paste
   as the picker and clipboard card now do (plan 223), or keep copying?
2. Should Escape in the keybind sheet clear a typed query first, as the menu,
   launcher and clipboard do since plan 223?
3. Keep the keybind sheet's dim and own card, or move it to plan 223's card
   with no dim (the no-dim rule of plan 123)?
4. Add Omarchy's "←" at the start of a submenu's header, or keep keyboard
   back plus the right-click and Back button added here?

Questions 5-11 concern capture and themegen (plan 233).

## Tests

- Red, before the fixes: `test-menu-cards.sh`, `test-launcher-providers.sh`
  and `test-keybinds.sh` together 261/405.
- Green: the same three files 409/409, then `test-menu-cards.sh` 146/146
  after the slow-provider step moved before the search (behind the search's
  queued providers it outwaited its cap once under a loaded test lane) and
  `providerBusy` closed the start gap.
- `tests/run.sh --affected origin/main` (24 files): 2175/2176; the one
  failure is `test-menu-back.sh`'s IPC socket path past 108 bytes from the
  long worktree path, and that file passes 34/34 from a short bind mount.
- Review follow-up: the three new checks fail on the approved head's
  sources (`test-menu-cards.sh` with `test-keybinds.sh`: 328/331) and pass
  after; the three files 411/411; `tests/run.sh --affected origin/main`
  (24 files) 2177/2178, the same `test-menu-back.sh` socket path, 34/34
  from a short bind mount.
- `tools/lint.sh`: lint OK. `tools/check-docs.sh`: OK. `tools/i18n.py check`:
  fresh and complete for en, ar. gitleaks 8.30.1 on the branch's range: no
  leaks; the privacy patterns: nothing.

Seen offscreen (Quickshell, software renderer, a fixture theme): the
launcher's `>zzz` shows the "No matching entry" row, the emoji card with an
unreadable list shows its glyph and "The emoji list could not be read", and
About draws its keys in the menu's selected text and its values in the menu
text.

## Owner steps

None: `haseen update` delivers it.
