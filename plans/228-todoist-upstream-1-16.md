# Plan 228: haseen.todoist takes upstream 1.15-1.16

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. The plugin is off by default. The one new on-screen line is
  off until Settings turns it on; quick add sends one or two more requests
  only when its text names a label.
- **Depends on**: 097, 193
- **Category**: plugin upkeep
- **Planned at**: 2026-12-08, owner decision (below)
- **State**: DONE 2026-12-08 (branch `plugins/todoist-upstream-1.16`;
  counts under Tests)

## Decision (owner, 2026-12-08)

The owner asked "there are movemet on plugin i forked see which is which and
tell me". The coordinator compared every forked plugin with its upstream and
recommended porting four things first, Todoist's tags and projects among them.
The owner answered:

> start
> and reaudit all of the plugins and do easy wins and QoL changes

Opus builds and Sonnet reviews, the owner's standing choice for haseen
(plans 218-225 used the same).

## Where haseen.todoist stood

`haseen.todoist` was ported in plan 097 from the owner's fork
`t1nk33r.todoist` 1.14.0, which is tracked as files with no commit of its own.
The closest upstream commit by file content was
`Aryan-Techie/omarchy-todoist@f391bf4` (2026-08-19). Upstream since then
(`git log f391bf4..367fd54` in the clone, plus two commits that are ancestors
of `f391bf4` but came after the fork's 1.14.0):

| Upstream commit | What it does | Here |
|---|---|---|
| `6077410` "added tags and projects" (ancestor of `f391bf4`; released in `0b090c6` v1.15.0) | a `#Project  @label` line under each task, a Settings switch, project names from `/projects` | ported; the switch defaults off |
| `44fee4e` "Fix stats grid shifting left on the All tab" (ancestor of `f391bf4`) | the stats grid's columns no longer resize with the VIEW cell's text | already equivalent: `Panel.qml:303` gives the four stats equal `stats.cell` widths, so no column depends on its text |
| `ed25e87` "Restore fixed bar-pill width when Bar Count shows a number" (ancestor of `f391bf4`) | the bar cell keeps a three-digit width while a count shows | ported |
| `2488cad` "Add a toggle for the rotating header status phrases" (v1.16.0, `52ecb0e`) | a switch for the header's rotating phrases | not ported: plan 097 dropped the phrases (`UPSTREAM.md`, "What was dropped") and haseen's header shows the view instead, so there is nothing to switch |
| `83d044d` "Match quick-add @labels like the app's autocomplete" | each `@word` matched to a label, set on the new task after it is made | ported |
| `367fd54` "Fix keyboard focus lost after closing help overlay or delete dialog" | the keys handed back when those two close | ported where haseen still lost them |

Checked: `git merge-base --is-ancestor 6077410 f391bf4` and
`git merge-base --is-ancestor ed25e87 f391bf4` both succeed, and haseen's
copy had neither (no `taskMetaLabel` in `Model.js`, `implicitWidth:
visible ? contentWidth : 0` in `Widget.qml` on main). `grep -n rotat` in the
plugin found only the comments recording the drop (`Service.qml:22`,
`Panel.qml:23`).

## Change

All of it is upstream's behaviour moved onto haseen's files; haseen's own
fixes stay (plan 097's helper that keeps the token out of the shell and out
of argv, plan 193's action queue and stale-count drop).

### The project and label line (`6077410`)

- `Model.taskMetaLabel` is upstream's (`omarchy-todoist@367fd54:Model.js:45`),
  at `Model.js:80`. `TaskRow.qml:27` takes the line as `metaLabel` and shows
  it under the due label in `Theme.muted` at the caption role
  (`TaskRow.qml:165`); `Panel.qml:553` passes it only while the switch is on.
- The switch is in Settings › General, a `PanelSwitch` row
  (`TodoistSettings.qml:197-204`), saved as `showTaskMeta` through
  `haseen-todoist.sh set`, which now accepts that key as a boolean only
  (`haseen-todoist.sh:110,115`). `Model.readSettings` reads it as
  `data.showTaskMeta === true` (`Model.js:423`).
- **Default off.** Upstream's is on (`omarchy-todoist@367fd54:Panel.qml:31`).
  Here a setting new to haseen keeps today's look, and a line under every row
  is the kind of always-visible addition CLAUDE.md asks a reason for; the
  owner turns it on once (Owner steps).
- Project names: `Service.fetchProjects` (`Service.qml:354`) asks for one
  `projects?limit=200` page, while the line is on and no names are known, from
  `refresh()` and from the switch (`Service.qml:247,287`), as upstream asks
  from its refresh and its switch (`omarchy-todoist@367fd54:Panel.qml:589,334`).
  `Model.projectNamesById` (`Model.js:457`) keeps rows that have a name.
  Upstream asks for `/projects`, whose default page is 50; 200 is the
  documented maximum the task pages already use (`Model.TASK_PAGE_LIMIT`).
- The names are forgotten when the token is saved or removed, and a
  `/projects` answer still in flight for the old token is stopped, in both
  cases (`saveToken` and `clearToken` in `Service.qml`): another token may be
  another account, and plan 193's credential work treats a token change as an
  account change. Upstream keeps them until a restart.

### Quick add's label matching (`83d044d`)

- `Model.resolveQuickAddLabels` is upstream's
  (`omarchy-todoist@367fd54:Model.js:100`), at `Model.js:135`.
- `Service.submitQuickAdd` (`Service.qml:451`) asks for one
  `labels?limit=200` page first, as upstream does
  (`omarchy-todoist@367fd54:Panel.qml:640`), only when
  `Model.quickAddMentionsLabel` (`Model.js:479`, upstream's
  `/(^|\s)@\S/`) finds an `@` that starts a word; `sendQuickAdd`
  (`Service.qml:465`) takes the matched words out of the text before
  `Model.quickAddText` adds " today", and `createExited`
  (`Service.qml:474`) sets the labels on the new task with
  `POST tasks/<id>` (`labelTaskProc`, `Service.qml:731`), merging those the
  parser already gave it (`Model.mergeLabels`, `Model.js:485`).
- A failed label fetch sends the text as typed (upstream's rule). A text made
  only of labels is sent as typed too; upstream would have sent " today" and
  made a task named "today".
- Requests still go through `haseen-todoist.sh api`, so the token stays out of
  the shell; the helper's path rule already admits `labels?limit=200` and
  `projects?limit=200`.
- Upstream's two wordings for a labelling failure
  (`omarchy-todoist@367fd54:Panel.qml:953,976`) are kept, translated, but not
  where upstream puts them. Upstream sets `errorText` and then calls
  `refresh()`, which clears `errorText` before the list loads (`6077410`'s
  `refresh()` has `root.errorText = ""`), so the warning never shows. haseen's
  first version of this port had the same defect: `refresh()` and
  `finishList()` reset `failure` (found in review of pull request #184). The
  warning now lives in its own `quickAddWarning`, shown on the same line as
  `failure` through `errorText`, and cleared only by the next quick add, a
  token removal, or a refresh the user asks for (`userRefresh`: `r`, Refresh
  now, a middle click on the bar mark, IPC `refresh`).

### The bar cell's width (`ed25e87`)

While a count shows on a horizontal bar, `Widget.qml:39` makes the cell at
least as wide as a three-digit count (a `TextMetrics` of "999" at the label's
font, `Widget.qml:42`, added the way `BarButton.barWidth` adds a label), so
the cell, and the panel the host places under it, does not move when the
count gains or loses a digit. Icon-only and vertical bars are unchanged, as
upstream left icon-only mode.

### Keys handed back (`367fd54`)

Upstream's help overlay and delete dialog each held a key catcher that kept
focus after closing. haseen has neither: its delete question and Back button
already call `keys.forceActiveFocus()` (`Panel.qml:166,421`, from plan 097).
The loss haseen still had was a focused field hidden by a view change:
quick add, or a Settings field, keeps the panel's focus when the key list or
Settings opens over it, so `j`, `k`, `?` and `p` went dead until a click.
`Panel.qml:74-75` hands the keys back whenever `helpOpen` or `settingsView`
changes, on a deferred tick as upstream does.

### A binding loop in the section header

One engine run while writing the tests printed "Binding loop detected for
property height" for `TaskRow.qml`'s section label, an elided `Text` whose
height was set from its own implicit height. Later runs did not repeat it,
with or without the change; the label now sits in an `Item` that takes the
height (`TaskRow.qml:51`), so the loop cannot happen.

### Strings

Three new keys, translated in `share/haseen/i18n/ar/shell.json`
(`tools/i18n.py extract`, then `tools/i18n.py check`: "catalogs fresh and
complete for en, ar"). `ar/provenance.json` lists only reviewed keys and
needs no change.

## Rejected

- **Upstream's default on for the line.** See above; the owner can turn it
  on in one click.
- **Paging the project and label lists.** One page of 200 is what upstream
  asks for labels. A project past the first 200 shows its labels alone, the
  same as upstream's unknown project; a label past 200 is left for Todoist's
  parser, as before matching.
- **Refetching project names on every refresh.** Upstream's own comment
  (`omarchy-todoist@6077410:Panel.qml`, in `refresh()`) chose a cache; the
  token reset above covers the account change, which is the case that would
  show wrong names.
- **Sending the labelling request through the action queue.** The queue
  orders close, edit and delete on tasks already in the list; the new task is
  not in it yet, so nothing can race it.
- **The rotating-phrases switch and its Tab-chain entries (`2488cad`).**
  haseen has neither the phrases nor the Settings Tab chain (plan 097).
- **A keybinding recorder, centring on the bar, and other Omarchy host
  plumbing.** Dropped in plan 097 and still out.

## Seeing it

Rendered offscreen from the engine scenario (`QT_QPA_PLATFORM=offscreen`, a
temporary `grabToImage` in the harness, not committed): with the line on,
"File the report" shows "1 Jan" and under it "#Home  @errands" in the muted
caption, and the other rows are unchanged; Settings › General shows "Show each
task's project and labels" with its switch on, below Refresh now, Open
Todoist and Keys.

## Tests

- `tests/haseen.test.mjs` (node): 11/11. New: `taskMetaLabel`,
  `projectNamesById`, `labelNames`, `quickAddMentionsLabel`,
  `resolveQuickAddLabels` (exact name before prefix, a name with a space
  typed out or by prefix, unmatched words kept, duplicates once) and
  `mergeLabels`; `readSettings` reads `showTaskMeta`, off unless `true`.
  `tests/model.test.mjs`: 13/13, unchanged.
- `tests/test-todoist.sh`: 85/85 (69 before), five runs in a row 85/85 each.
  New: the helper refuses a non-boolean `showTaskMeta` and keeps `false`; in
  the engine, the bar cell is as wide as a three-digit count's and wider than
  the count alone; no line while the switch is off; with it on,
  "#Home  @errands" from one `/projects` request and the setting saved;
  quick add held the keys, and they come back when the key list and when
  Settings open over it; only the quick adds with an `@word` ask for labels,
  the matched word leaves the text Todoist parses ("pay rent today"), and
  `{"labels":["errands"]}` goes to the new task; a label request refused with
  503 leaves "Added the task, but couldn't set its labels: Todoist is failing
  right now (HTTP 503). down" after the list's refresh has settled, and a
  refresh the user asks for clears it. The row reads wait until every task's
  row exists (the first version read them a tick early and saw one row in
  about one run in five). With the focus handoff and the width reserve
  removed, three checks fail (80/83 at the time); with the warning written to
  `failure` again, the warning check fails (84/85).
- `tests/run.sh --affected origin/main` (through the batch's `testlane.sh`):
  20 of 197 files, 1862/1865. The failures are two files, neither touched
  here. `tests/test-wooting.sh` cannot bind its socket from the T3
  worktree's long path (past the 108-byte limit) and aborts; from a short
  bind mount (`bwrap --bind <worktree> ~/.cache/haseen-wt/t/s228`) it passes
  298/298. `tests/test-theme-haseen.sh` fails "Hyprland accepts the theme at
  36 s a turn" and "at 10 s a turn" (78/80), and fails the same way on
  origin/main `d39098d9` with this laptop's Hyprland 0.57.2.

## Owner steps

- To see projects and labels under each task: Todoist panel › Settings ›
  General › "Show each task's project and labels".
- Nothing else: the plugin's files update with `haseen update`.
