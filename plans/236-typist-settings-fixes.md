# Plan 236: typist and settings panel fixes from the 2026-12-08 plugin audit

## Status

- **Priority**: P2 (finding 1 is high severity: a pin or delete could erase
  every snippet)
- **Effort**: M (fifteen small fixes)
- **Risk**: LOW. Each fix is local to `haseen.typist`, `haseen.settings` or
  `bin/haseen-typist`; no default changes, both plugins stay off by default.
- **Depends on**: 096 (adoption), 198 (snippet indices kept)
- **Category**: bug fixes, quality of life
- **Planned at**: 2026-12-08, owner decision (below)
- **State**: DONE 2026-12-08 (branch `plugins/typist-settings-fixes`)

## Decision (owner, 2026-12-08)

The owner wrote:

> start
> and reaudit all of the plugins and do easy wins and QoL changes

The coordinator's re-audit of the agents group (notifications, ai, pager,
agents, accounts, typist, settings) was read-only, on origin/main e36d543d.
This plan implements its fifteen numbered typist and settings findings. Opus
builds and Sonnet reviews, the owner's standing choice for haseen. The
report's "Needs the owner" items are listed below, not implemented.

Every cited line was rechecked against origin/main e36d543d, which is also
this branch's base; all fifteen findings reproduced, none was dropped.

## Findings

Line numbers are those of e36d543d. The test column names checks in
`tests/test-adopted-tools.sh`. The fixes are in the plan's first commit; the
review follow-ups (below) in its second.

| # | Finding | Fix | Test |
|---|---|---|---|
| 1 | A pin or delete overwrites a `typist.json` that does not parse, losing every snippet (`haseen.typist/Picker.js:150-160`, `Panel.qml:162-168`) | `parseSnippets` marks a file with text that does not parse, or whose `snippets` is not an array, `unreadable`; `writeSnippets` (and `pin`, before it decodes) refuses with "typist.json is not valid JSON: fix it first (right click the bar button)."; a missing or blank file stays writable; `onSaveFailed` says "Could not save typist.json." instead of claiming success | "Picker: a file that does not parse is unreadable…"; engine harness `adopted-engine-typist-bad`: the pin and a direct write are refused, the file is byte for byte untouched |
| 2 | `type recent` exits silently with 141 on a long clipboard history (`bin/haseen-typist:148`) | awk reads to the end: `'$1 == id && !f { print; f = 1 }'`, so cliphist never takes SIGPIPE | a `cliphist` stub printing the id and then about 330 KB: "a long clipboard history does not end the pick" |
| 3 | A typed filter and Enter type the clipboard, not the first match (`Panel.qml:60-73,130-134`) | `onFilterTextChanged`: a non-empty filter puts the cursor on row 1 and shows it; the first-Enter guard stays for a stray hotkey Enter | "typist: a typed filter and Enter type the first match" |
| 4 | Escape never clears the typist filter; PanelPopup's window Shortcut takes it first (`Panel.qml:329-333,430-433`) | `Keys.onShortcutOverride` claiming Escape while a filter is set, on the list Item and the filter field (the pattern of `haseen.omaconnect/Field.qml:23`); the header comment now matches | content check: both overrides present |
| 5 | Notices are cut off at the start in a half-width slot (`Panel.qml:207,379-390`) | the notice is its own full-width wrapped line under the header, as `haseen.settings` shows its notice; the header keeps "Typing…" / "Pick a text to type", elided on the right after the title | "typist: a notice is shown whole, on its own line" (`truncated` false) |
| 6 | The worker's keymap ignores the layout variant (`typist-worker.py:50-69,153`) | `detect_layout` returns `(layout, variant)`, the first field of each, from `hyprctl devices -j` or `setxkbmap -query`; `--variant` beside `--layout`; the variant is the fourth `_RuleNames` field | `--layout us --variant dvorak` types `s` as key 39; a `hyprctl` stub with `us,ara` / `dvorak,` gives the same without `--layout` |
| 7 | Carriage returns and tabs are reported as "needs AltGr" skips (`typist-worker.py:222-240,344-345`) | a `\r` is passed over silently (the `\n` carries the break); other control characters are counted apart and reported as "N tab or control character(s)"; the AltGr wording stays for real layout misses | CRLF types three keys and reports nothing; a tab is reported without "AltGr" |
| 8 | Comments point to test files that do not exist (`Picker.js:10`, `Model.js:8`) | both name `tests/test-adopted-tools.sh` | none needed |
| 9 | The On/Off switch never shows On for panel-only and launcher-only plugins, and cannot turn them off (`PluginRow.qml:109-117`, `Model.js:72-90`) | `Model.isOn(row)`: valid, enabled, and listed only when one of its kinds (bar-widget, service, overlay, the kinds `haseen plugin enable` places) is ever listed; used by the switch, the "On" filter and the debug toggle; `stateLabel` uses the same kind set, so an unlisted overlay is "available" | "Settings: On is enabled, and listed only for…", "an unlisted overlay is available…"; engine: the enabled panel-only fixture is under the "On" filter |
| 10 | Save ignores the value still being typed in a field (`SettingField.qml:104-106`, `Panel.qml:104-106`) | `SettingField.commit()` stages typed text; `save()` commits every field first, so it no longer depends on focus | engine: text set on the `count` field without Enter or a focus change is in the saved shell.json |
| 11 | A refused save hides the reason, leaves the unsaved values live, and puts the payload in argv (`Panel.qml:104-112,163-177`) | the CLI runs directly with the request on stdin (as `Haseen/ClockSettings.qml` does); its last stderr line shows as "Could not save: …"; `Config.setRuntime` runs only after exit 0, and a refused form keeps its edits marked unsaved | content check on the command; engine: a fixture whose entry file is missing (the shell lists it, `plugin_check` refuses it) shows "Could not save: refusing settings for invalid plugin me.broken" and nothing reaches `Config` |
| 12 | Escape in the search box never clears it (`Panel.qml:327-332`) | `Keys.onShortcutOverride` while the query is not empty; the dead `close()` branch is gone (the window Shortcut closes) | content check |
| 13 | No empty state when a filter or search matches nothing (`Panel.qml:365-389`) | a muted line: "No plugin matches "%1".", "Nothing installed under ~/.config/haseen/plugins." or "No plugins here." | engine: a "zzzz" search shows the line |
| 14 | The form title runs under the Back button (`Panel.qml:273-291`) | the title is anchored to Back's left with `Theme.gap` and elides on the right | engine: a 60-character plugin name gives `truncated` true |
| 15 | The plugin list has no keyboard navigation (`Panel.qml:145,315-342,365-389`) | a `cursor` over the shown rows: Up and Down in the search box move it, Enter opens the row's settings, Shift+Enter or Ctrl+Space turns it on or off; it resets when the query or filter changes and is clamped when rows go; rows draw it with `CursorSurface` (hover is that widget's hover state); opening a form moves focus off the hidden search box, Back gives it back | engine: two Downs on the Installed filter and Enter open `me.demo`'s form; debug IPC `move` and `activate` |

Strings: six new English keys (`tools/i18n.py extract`), each with an Arabic
value in `share/haseen/i18n/ar/shell.json`. `ar/provenance.json` records no
per-key entries for machine translations, so it is unchanged.

## Review follow-ups

Sonnet approved the first head and noted two nits, fixed in a second commit:

- **A selected row lost its tint under the pointer or the keyboard cursor**
  (`PluginRow.qml`): `CursorSurface` paints its hover and current fills over
  its `background`. The tint is now its own `Theme.selection` rectangle over
  that fill and inside its border, at 0.6 opacity while hovered or current.
  Test: in the settings harness, the selected `me.demo` under the cursor shows
  one tint, at 0.6.
- **A save whose command cannot start showed nothing** (`Panel.qml`): a
  Process that never starts never exits. The saver now carries a `pending`
  flag set at start and cleared on exit, and checks it after `running` turns
  false, the guard `Haseen/ClockSettings.qml` uses; the notice is "Could not
  start haseen plugin settings.", and the edit stays unsaved. Test: a harness
  whose `HASEEN_PATH` points at a tree with no `bin/haseen-plugin-settings`.

With the first head's two QML files the two new checks fail (275/277); with
these, 277/277.

## Seen offscreen

A scratch harness put both panels side by side (Quickshell, offscreen,
software renderer, scratch HOME) and grabbed three frames: a typist notice on
its own line ("Only Snippets rows can be deleted." and the unreadable-file
refusal, wrapped to two lines); the settings list on the Installed filter with
the cursor row drawn and a panel-only plugin showing On; the "No plugin
matches "zzzz"." line; and a form whose 60-character plugin name is elided
before Back.

## Rejected

- **Writing an unreadable `typist.json` aside (a backup) and starting a new
  one.** It hides the mistake and leaves two files; refusing until the user
  fixes the file matches the CLI, which already refuses it
  (`bin/haseen-typist:131-132`).
- **`|| true` after the cliphist pipeline (finding 2).** It would hide a real
  failure of cliphist too.
- **Keeping the first-Enter guard after a typed filter (finding 3).** The
  guard is for a stray hotkey Enter; a filter is typed on purpose.
- **Focusing the Save button before saving (finding 10).** It depends on the
  window being active, which an offscreen test cannot rely on; `commit()` on
  every field does not.
- **Typing tabs as KEY_TAB (finding 7).** Left for the owner below.

## Left for the owner

The report's "Needs the owner" list, unchanged:

1. **settings:** Escape on an open form with unsaved edits closes the whole
   panel and drops them; Back drops them too, with no word. Should Escape on a
   form go back to the list first, or should a dirty form ask first?
2. **typist bar button:** it learns about a run only after its own click
   (`Widget.qml:11-16,29-36,63-80`). A run started from the picker or a
   hotkey never highlights it, and a left click during that run reopens the
   picker instead of stopping it. Poll every 2 s while its panel is open and
   briefly after, a plugin-wide singleton the panel signals, or leave it?
3. **typist hover text:** the middle click (type the clipboard) and right
   click (edit snippets) are hidden. Plan 207 rejected tooltips on every
   widget; allow one here because of the hidden actions?
4. **typist with several layouts** (for example `us,ara`): the worker builds
   layout group 0 and takes the first layout (`typist-worker.py:57,171-174`).
   Should it refuse with a notice when Hyprland's `active_keymap` is not the
   first layout?
5. **typist tabs:** tabs are skipped by design (`typist-worker.py:178-182`;
   now reported as control characters). Should they be typed as KEY_TAB? That
   indents in editors but moves focus in forms.

## Tests

- `tests/test-adopted-tools.sh`: 277/277 on this branch (249 before, 28 new
  checks; 274 at the first head). The same file against origin/main e36d543d's code: 243/274, the 31
  failures being every new check plus the settings harness's existing checks,
  which cascade when the harness calls a function the old panel lacks.
- `tests/run.sh --affected origin/main`: 14 test files, 1873/1873 (1870 at
  the first head).
- `tools/lint.sh` (shellcheck 0.12.0, as CI): lint OK. `tools/check-docs.sh`:
  OK. `tools/i18n.py check`: catalogs fresh and complete for en, ar.
- gitleaks 8.30.1 over the branch's range: no leaks; the privacy patterns
  (100.64/10, home paths) over `git log -p` of the range: nothing.

## Owner steps

None. Both plugins are off by default; where the owner has them on, the next
`haseen update` brings the fixes.
