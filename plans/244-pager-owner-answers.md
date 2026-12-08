# Plan 244: Pager: held notifications after quiet, duplicates, Omarchy's notification keys

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. Three changes in haseen.pager and the keys that reach it:
  Held Back keeps listing what quiet held after the quiet ends, an identical
  copy of a notification takes over the card it repeats, and five of Omarchy
  4.6's six notification keys are bound to new verbs on the shell's
  `notifications` target. An ordinary notification arriving alone is shown
  exactly as before.
- **Depends on**: 025 (haseen.pager), 043 (default keybinds), 234 (the
  pager audit that left these questions)
- **Category**: shell, keybinds, tests
- **Planned at**: 2026-12-08, owner decision (below)
- **State**: DONE 2026-12-08 (branch `plugins/pager-owner-answers`; test
  counts under Evidence)

## Decision (owner, 2026-12-08)

The owner asked to "reaudit all of the plugins and do easy wins and QoL
changes". Plan 234 left four pager questions for the owner ("Left for the
owner", 1, 2 and 4 here). After that batch merged, the owner said: "lets
finish it tonight so we install cachyos towomrrow". The coordinator asked
four multiple-choice questions and the owner ticked every option. This plan
builds one of them:

- Question: "Bar and the other plugins: which groups should I build tonight?"
- Option: "Pager"
- Description as the owner saw it: "Show a held count when quiet hours end,
  collapse duplicate notifications, and bind Omarchy's six notification
  keys."
- Answer: ticked (owner, 2026-12-08).

The brief (wave 2, plan 244) adds: SUPER + SHIFT + comma keeps Recent
(dismisses what is shown); a chord haseen already uses keeps haseen's
meaning, recorded here; the binds go in CLAUDE.md's default keybinds bullet.
Model allocation follows the owner's standing choice for haseen: Opus
builds, Sonnet reviews.

Omarchy lines are v4.6.0-rc2 (c3bc97e5); haseen lines are this branch unless
marked `origin/main` (4e03fd01).

## Change

### 1. Held Back after the quiet ends

On `origin/main` the bell counts every held row (`Widget.qml:53`,
`service.heldRows`, newest 80 rows closed as `snoozed` or `silenced`), and
its comment (plan 050) promises they "stay held after the quiet ends, until
the panel clears them". The panel did not: `quietSources` returned before
listing held sources once neither Do Not Disturb nor a global snooze was on
(`origin/main` `Service.qml:895`), and `heldFor` hid rows older than the
current quiet's start (`origin/main` `Service.qml:852-869`, `quietSince`).
So after the quiet the bell said "3" over an empty Held Back.

- `quietSources` (`Service.qml:848`) lists the sources that held something
  whether or not the quiet is still on.
- `heldFor` (`Service.qml:833`) lists every held row of the source, so the
  panel shows what the bell counts, through the next quiet too, until Clear
  held back (`clearHeld`) or the `historyHours` trim takes them.
- The section is titled HELD BACK while anything is held
  (`Panel.qml:482`), not only during the quiet.
- `quietSince`, `silencedSince`, `_savedDnd`, a snooze's `since` and the
  `dnd` field of `quiet.json` existed only for that filter, and are gone.
  An old `quiet.json` with those fields still loads (they are ignored).

### 2. Duplicates collapse, as Omarchy 4.6 does

Omarchy's rule (`shell/plugins/notifications/Store.js:84-99`): the same
`app`, `source`, `summary` and `body` (plus its `--exec` click targets)
within `DUPLICATE_WINDOW` 2 s is one message. `keyForDuplicate`
(`Service.qml:604-616`) finds a card (shown, or pending) that a new
notification repeats and offers the same sender buttons, skipping one on its
way out; `handleNotification` (`:619-626`) snapshots the row first, then
takes `known || keyForDuplicate(row, notification) || nextKey()`.

- `Store.isDuplicate` and `DUPLICATE_ROLES` (`Store.js:125-128`), with the
  four text roles: haseen's rows carry no `--exec` click targets (plan 025
  dropped `execArgv`, `UPSTREAM.md`), so the sender's buttons, compared in
  `keyForDuplicate`, are the click target that counts.
- `keyForDuplicate` (`Service.qml:1400`) as Omarchy's, with haseen's
  `actionsOf` split into `senderActions(ref)` so a new notification's
  buttons compare like a card's.
- `handleNotification` (`Service.qml:1414`) snapshots with the known key,
  then sets `row.key`. The existing replacement path does the rest: the
  card is updated in place with a fresh countdown, Recent and `live.json`
  keep one entry per key, and the copy it supersedes is untracked, which
  closes it at its sender (`Service.qml` after `refs[key] = notification`).
- Count display: Omarchy shows none (no duplicate count in
  `shell/plugins/notifications/Toast.qml`; `grep -niE 'dup|count'` finds
  only line clamps and the countdown colour), so haseen shows none.

### 3. Omarchy 4.6's notification keys

Omarchy binds six keys (`default/hypr/bindings/utilities.lua:26-31`) to its
`notifications` IPC verbs (`shell/plugins/notifications/Service.qml:1475-1505`).
haseen bound two comma chords (`origin/main` `binds.lua:37-38`) and its
`notifications` target had only `clear` and `toggleDnd` (`origin/main`
`shell.qml:563-573`), so `omarchy-shell notifications dismissAll` failed
(`omarchy-shell` passes any target other than `shell` and `lock` through
to `haseen shell ipc` unchanged; it needs no translation table).

| Chord | Omarchy | haseen now (`binds.lua:42-47`) |
|---|---|---|
| SUPER + comma | `act` | `notifications act`: click the newest card |
| SUPER + SHIFT + comma | `dismissAll` | `notifications dismissAll`: every card shown, Recent and history kept (was `clear`, which also emptied Recent) |
| SUPER + CTRL + comma | `keyboard` | taken: stays haseen's Do Not Disturb (`haseen toggle dnd`, plan 043) |
| SUPER + ALT + comma | `dismissOne` | `notifications dismissOne` |
| SUPER + SHIFT + ALT + comma | `showHistory` | `notifications showHistory`: the last six back as cards |
| SUPER + CTRL + ALT + comma | `toggleDnd` | `haseen toggle dnd`, as SUPER + CTRL + comma |

No other haseen bind uses a comma chord (`grep -rniE '\+ *comma\b' share
bin` on `origin/main` finds only the two above).

- `shell.qml:577-596`: `act`, `invokeLast`, `dismissAll`, `dismissOne`,
  `showHistory`, each through `routeRole`, answering `ok`, or `unavailable`
  when the provider has no such role function (the `lock` verb's pattern,
  plan 196).
- The pager's role functions: `dismissShown()` and `dismissOne()` already
  existed (`Service.qml:1670`, `:1691`); `invokeLast(): bool` (`:1703`)
  clicks the newest card that is not leaving (`newestShown`, `:1682`), and
  `showHistory()` (`:159`) is `replayHistory()`. The `pager invokeLast` IPC
  verb now goes through the same function, so it no longer clicks a card on
  its way out.
- `act` is the click: Omarchy's `actOnNewest` dismisses a card with nothing
  to do, presses its one button, focuses its window, or hands the keyboard
  over when there are several. The pager's `activate` already runs the
  default action, else focuses the sender's window or site, and dismisses
  the card either way; it has no keyboard mode to hand over.
- DMS: `layers/dms/ipc-translate` maps `notifications dismissAll` to DMS's
  `clearAll`, as `clear` was, so SUPER + SHIFT + comma still clears under
  DMS. The other new verbs have no DMS equivalent and answer exit 3 with one
  line, as every unmapped call does.
- `CLAUDE.md`'s default keybinds bullet records the keys (owner,
  2026-12-08, plan 244); `docs/architecture.md` §5.5's `notifications` row
  lists the verbs.

### No visual clutter

Nothing new is drawn. The panel's existing Held Back rows stay after the
quiet ends, and a duplicate draws one card where there were several. The
owner's tick on the "Pager" option is the approval for both.

## Rejected options

- **Stop counting held rows on the bell after the quiet** (the audit's other
  option): the owner's option says "Show a held count when quiet hours end",
  and the bell's comment already promised it.
- **Keep listing only what the current quiet held, during a quiet**: the
  bell would count rows the panel hides, the mismatch the audit found.
- **Taking SUPER + CTRL + comma for Omarchy's keyboard mode**: the brief keeps
  haseen's meaning for a taken chord, and the pager has no keyboard mode;
  building one is a feature of its own, not tonight's.
- **A duplicate count on the card** ("×3"): Omarchy has none, and it would
  be a new on-screen element.
- **Naming the verbs after the pager's** (`dismissShown`): Omarchy's names
  let its keys, its plugins and `omarchy-shell notifications <verb>` work
  unchanged.
- **Teaching haseen.notifications (the fallback) the new role functions**:
  outside this plan's paths; with the pager off, the new verbs answer
  `unavailable` and `clear`, `toggleDnd` work as before, except `dismissAll`,
  which clears the fallback's cards (they keep no Recent), so SUPER + SHIFT +
  comma still works there (review).

## Known limits

- A duplicate that arrives while quiet is not collapsed: a muted
  notification keeps no row to compare against (`retainMuted` sets it to
  null), so each copy is held. Omarchy matches the same way.
- The audit's third question in plan 234 (forwarding `--transient` from
  `omarchy-notification-send`) was not part of the owner's option and stays
  open.

## Owner steps

None. `haseen update` picks the change up; Hyprland reloads the binds and a
shell reload loads the pager change.

## Evidence

- Red first: `tests/test-pager.sh` 96/108 (ten new static checks and
  `baseline.cjs`'s duplicate checks failing), `tests/test-keybinds.sh`
  186/191 (five key checks), `tests/test-desktop.sh` 236/237 (the
  SUPER + SHIFT + comma bind).
- After: `tests/test-pager.sh` 108/108, `tests/test-keybinds.sh` 191/191
  (with a new check that every verb a bind calls on one of `shell.qml`'s own
  IPC targets exists there), `tests/test-desktop.sh` 237/237,
  `tests/test-dms.sh` 104/104.
- Offscreen render (Quickshell, `QT_QPA_PLATFORM=offscreen`, software
  renderer, scratch HOME, a stand-in service with one source that held two
  notifications and no quiet): the panel loads, the header says
  "Notifications enabled", and HELD BACK lists the source with "2 held".
- `tests/run.sh --affected origin/main` (62 files, through the testlane):
  8715/8717. The two failures are not this change's:
  - `tests/test-wooting.sh` aborted on the T3 worktree's long socket path,
    and passes 300/300 from a short bind mount.
  - `tests/test-handlers.sh`'s "covers every type Omarchy's does" reads the
    host's `/usr/share/omarchy/default/applications/mimeapps.list`. It fails
    the same way on `origin/main` (88/89); CI has no Omarchy and skips it.
- `tools/lint.sh`: lint OK. `tools/check-docs.sh`: OK. `tools/i18n.py check`:
  fresh and complete for en, ar (four new bind descriptions with Arabic; the
  old "Clear notifications" is gone).
