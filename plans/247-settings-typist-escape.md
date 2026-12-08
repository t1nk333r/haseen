# Plan 247: Escape on a form with unsaved changes asks first (plugin manager, typist)

## Status

- **Priority**: P3
- **Effort**: S
- **Risk**: LOW. One panel (`haseen.settings`), off by default; a clean form
  keeps today's Escape and Back.
- **Depends on**: 096 (adoption), 236 (the audit fixes this follows)
- **Category**: quality of life
- **Planned at**: 2026-12-08, owner decision (below)
- **State**: DONE 2026-12-08 (branch `plugins/settings-typist-escape`)

## Decision (owner, 2026-12-08)

The owner wrote, earlier in the plugin upkeep batch:

> reaudit all of the plugins and do easy wins and QoL changes

After that batch merged, the owner said:

> lets finish it tonight so we install cachyos towomrrow

The coordinator then asked four multiple-choice questions, and the owner
ticked every option. This plan implements the typist and plugin-manager half
of one of them:

- Question: "Bar and the other plugins: which groups should I build tonight?"
- Option: "Agents and typist"
- Its description, as the owner saw it: "Agents: clicking a signed-out
  account starts re-auth, all usage records show, and Enter on the account in
  use reopens its terminal. Typist and plugin manager: Escape on a form with
  unsaved changes asks first."
- Answer: ticked (owner, 2026-12-08).

The agents half is plan 246. This answers question 1 of plan 236's "Left for
the owner" (`plans/236-typist-settings-fixes.md:108-110`): Escape on an open
form with unsaved edits closed the whole panel and dropped them, and Back
dropped them with no word.

## What changed

### haseen.settings (the plugin manager)

Before (origin/main 4e03fd0): Back called `closeForm()` directly
(`haseen.settings/Panel.qml:381` there), and nothing in the form claimed
Escape, so PanelPopup's window Shortcut (`share/haseen/shell/PanelPopup.qml:107-112`)
closed the panel and the panel's edits went with it.

Now:

- `leaveAsked` (`Panel.qml:57`) records an open question: `"close"` when
  Escape asked, `"back"` when Back did.
- `unsaved()` (`Panel.qml:113`) counts staged edits and resets (`formDirty`)
  and text typed in a field but not yet staged, through the new
  `SettingField.typed()` (`SettingField.qml:36`); `commit()` now uses it.
- `leave(action)` (`Panel.qml:126`): a clean form goes at once, as before
  (Escape closes the panel, Back shows the list). A form with changes takes
  the keys back from the field (leaving the field stages what it held) and
  asks. Asked again, it discards.
- `discard()` (`Panel.qml:144`) drops edits, resets and errors, then does what
  was asked: closes the panel (`QsWindow.window.closeRequested()`, as
  haseen.typist and haseen.themegen close) or shows the list.
  `keepEditing()` clears the question.
- The form claims Escape only while it has changes or a question is up
  (`Keys.onShortcutOverride`, `Panel.qml:249`), the repo's pattern from
  `haseen.omaconnect/Field.qml:23`; Enter keeps (`Panel.qml:252-253`). A key a
  field ignores reaches the form, so this works with the focus in a field.
- Back's button calls `leave("back")` (`Panel.qml:443-453`).
- The question is inline, under the header (`objectName: "discardRow"`,
  `Panel.qml:471`): "Discard unsaved changes?" with Keep and Discard buttons,
  and a muted hint line "esc discard · ⏎ keep" (`Panel.qml:513`), the style of
  the typist's and VPN panel's key hints. No new window.
- The IPC state reports `leaveAsked`.

### haseen.typist: no change

The typist has no form with unsaved edits. Its panel is a picker
(`haseen.typist/Panel.qml:14-27`): the filter is not an edit (Escape already
clears it first, plan 236), pins and deletes write `typist.json` at once
(`Panel.qml:173-181`), and snippets are edited in `$EDITOR` through
`haseen typist snippets edit` (`Widget.qml:46-47`, `bin/haseen-typist:39`),
outside the shell. Its settings are edited in the plugin manager's form, which
this plan covers. So, as the brief says, the plan says so and changes nothing
there.

## No visual clutter

The question row and its hint line are new on-screen elements. They show only
while a question is up, inside the open form of a panel that is off by
default, and go on Keep, Discard, Enter or Escape. The owner approved this
visible change by ticking "Agents and typist" (above), whose description
names it.

## Rejected options

- **Escape on a form goes back to the list first** (the audit's other
  option, `plans/236-typist-settings-fixes.md:109-110`). The owner's option
  says "asks first"; a clean form keeping today's Escape is the brief's rule.
- **A separate confirm window or popup.** The brief asks for an inline
  confirm, and a second window would fight the panel's keyboard grab.
- **Clearing the question when the user edits again.** Leaving the field when
  the question opens stages its text, so a stage-clears-the-question rule
  would close the question the moment it opened; Keep is one key.
- **Saving on Escape.** It would write `shell.json` without the user's word;
  the question keeps both choices explicit.

## Tests

`tests/test-adopted-tools.sh`, new scenario `adopted-engine-settings-escape`
(skipped with a required-engine failure when QtTest is missing): the panel in
a FloatingWindow whose Escape Shortcut stands in for PanelPopup's, real key
events from QtTest's `TestEvent`. Eight checks:

- Escape on a clean form reaches the window Shortcut (the panel closes), no
  question;
- Escape with a staged edit asks inline, and the Shortcut does not fire;
- Enter keeps the form and the edit;
- Escape twice drops the edit and asks the window to close;
- text typed into a field and not staged counts, with the focus in the field;
- Back with a change asks; Discard then drops it and shows the list;
- Back on a clean form shows the list at once;
- the harness completes in the real engine.

Written first; on main's code seven of the eight failed (the Escape went to
the window Shortcut each time; `keepEditing` did not exist).

Runs:

- `./tests/run.sh tests/test-adopted-tools.sh`: 288/288.
- `./tests/run.sh --affected origin/main` (ten files, through the test lane): 1111/1111.
- `tools/lint.sh`: lint OK; `tools/check-docs.sh`: check-docs OK; `tools/i18n.py check`: fresh and complete for en, ar.
- Rendered offscreen (`grabToImage`, software renderer): the open question
  sits under the header with Keep and Discard on its right and the hint below,
  in Theme colours and Omarchy type roles (`body`, `bodySmall`).

## Owner steps

None beyond `haseen update` once merged. The plugin manager stays off by
default.
