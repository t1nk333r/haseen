# Plan 235: Agents panel, AI panel and launcher accounts: audit fixes

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: LOW. Twelve small fixes in three plugins and one helper, each
  with a test that failed before it. Nothing new is on by default, no
  setting is added, nothing polls, and no user file is edited. The agents
  panel gains one line, shown only after a refused change (its reason), and
  keyboard moves in "Add an agent", which before took the mouse only.
- **Depends on**: 012 (the AI panel), 108 (agent accounts), 132 (the
  launcher's accounts), 204 (Omarchy 4.6's command rows), 205 (the agents
  panel), 206 (local models)
- **Category**: agents, AI, launcher; audit fixes, quality of life
- **Planned at**: 2026-12-08, from the plugin re-audit of origin/main
  `e36d543d` (the coordinator's report, `audit-agents.md`, kept outside the
  repository)
- **State**: DONE 2026-12-08 (counts under Tests)

## Decision (owner, 2026-12-08)

The owner first asked about the forked plugins' upstreams ("there are
movemet on plugin i forked see which is which and tell me"), then wrote:

> start
> and reaudit all of the plugins and do easy wins and QoL changes

The coordinator re-audited every plugin and gave this plan the findings for
haseen.ai (two), haseen.agents (seven, one of them in the
`omarchy-agent-usage-update` helper) and haseen.accounts (three), to be done
as easy wins, not redesigns. The audit's four questions for the owner are
listed under "Left for the owner" and are not implemented. Model
allocation is the owner's standing one for haseen: Opus builds, Sonnet
reviews.

Every cited line was rechecked against current main (`e36d543d`, which is
origin/main when this branch was cut) before it was changed, and every
finding was reproduced by a test that failed on main's code (see Tests).
None was dropped. One finding was narrower than reported: see the rename
row.

## The findings and what changed

| # | Finding (audit) | Fix | Test | Commit |
|---|---|---|---|---|
| AI-1 | Enter after `haseen ai config` failed, or named an endpoint ai.json lacks, ran `haseen ai chat --endpoint ""` (or `nope`), and the user's turn got the CLI's usage error. `send()` had no guard (`haseen.ai/Panel.qml:84-87` at `e36d543d`). | A `ready` flag, set only once the config named an endpoint ai.json defines (`haseen.ai/Panel.qml:39`, `:250`); `send()` returns while it is false (`:92`), keeping the draft under the notice, and the send button stays muted. Better than the audit's `endpoint === ""` guard: an unknown endpoint leaves `endpoint` set to its name (`:243-246`), so only a flag catches both. The model button's guard uses the same flag. | `tests/test-aipanel.sh`, a new engine harness (two panels offscreen, `curl` a stub): on main "Enter then sends nothing" read `2 false` (the user turn and an error reply) and `ready` did not exist. | `ai:` |
| AI-2 | The first click on the model picker before models arrived started the list but left the picker closed (`haseen.ai/Panel.qml:336-340` at `e36d543d`). | `wantPicker`, set by a click while the list is on its way (`:354`); the list's exit opens the picker if it is still wanted and models came, never closing one already open (`:276-278`). A send drops the wish (`:97`), so the picker never pops over the reply, and a second click while the list is coming takes the first back. | Same harness: the click lands during a 3 s `curl` stub; on main "the picker opened by itself" read `false`. Two more panels: a click then a send, and two clicks, both while the list is coming, leave the picker closed (before the review fix both read `true`). | `ai:` |
| AG-1 | A refused star, reorder, switch or rename showed nothing (`changeProc` ignored its exit, `haseen.agents/Panel.qml:355-362` at `e36d543d`), and a failed list or offer list read as "nothing here". | `failure` holds the CLI's last stderr line (`Panel.qml:439`), shown in one `Theme.urgent` caption line under the head, cleared by the next change or `r`; `listFailed`/`offerFailed` (`:411`, `:460`) swap the empty-state text for "Could not list … r tries again." `state()` reports them. | `tests/test-agents-panel.sh`, a third engine harness: starring `local:gone` (a line a later change removed) shows "Error: gone is not set up here: haseen agent add local:gone". | `agents:` |
| AG-2 | "Add an agent" had no keyboard navigation: every key but r returned unaccepted while picking (`Panel.qml:236-239` at `e36d543d`). | The key handler is now `press(key, modifiers)` (`Panel.qml:257`), so the test hook presses keys without injecting them. While picking, every arrow and h/j/k/l steps through `Agents.pickEntries()` (`Agents.js:348`) in the page's order, skipping local models that cannot be chosen (`Agents.pickStep`, `:359`); Enter adds the entry under the cursor. The pointer's highlight follows the pointer and the keys' entry moves only with the keys (`Panel.qml:919`, `:987`), as the tiles' hover did before. | Harness: two Downs land on `codex`, Up then Enter launches `agent add claude` (systemd-run a stub that logs); the pointer passing over Cursor's tile leaves the entry where it was (with the first head's hover-moves-the-cursor it read `cursor-agent`). JS units in `tests/test-widgets-c.sh` for `pickEntries`/`pickStep`. | `agents:` |
| AG-3 | r in "Add an agent" refreshed the hidden agents list, not the offers on screen (`Panel.qml:236-237` at `e36d543d`). | r while picking clears the refusal and asks for the offers again (`listOffers()`, `Panel.qml:185`); elsewhere it refreshes as before. | Harness: `offerRuns` goes from 1 to 2 and the cursor stays on `codex`. | `agents:` |
| AG-4 | "Running" missed muse, copilot, pi, omp, hermes and openclaw, which plan 205's catalogue lists (`share/haseen/lib/agents.sh:43-60`), so the Pi the panel's own terminal button opens never showed. | Added to the scanner's default list (`agents-list.sh:26`), the header comment and the manifest's `commands` description. | `tests/test-widgets-c.sh`: a sandbox `/proc` with `node /usr/bin/pi`, `omp`, `copilot`, `node …/muse`, `hermes`, `openclaw` lists all six; on main it listed none. | `agents:` |
| AG-5 | The rename field lost the keys when the lines were drawn anew while it was open (`Panel.qml:706-712` at `e36d543d`: focus only in `onVisibleChanged`). | The field takes the keys in `Component.onCompleted` when its row is the one being renamed (`Panel.qml:809`); after a list, a rename whose line is gone ends and the list takes the keys back (`:417-420`). Narrower than reported: a list identical to the drawn one does not recreate the delegates (the instrumented run showed no new field), so only a redraw that changes the lines (a reorder, a switch, a renamed account) loses focus. A guard against the old field's focus-loss clearing the rename was tried and dropped: the test passes without it. | Harness: a reorder mid-rename keeps `claude:main true` (main's field gave `claude:main false`); renaming `claude:gone` then r ends the rename and the root has the keys. | `agents:` |
| AG-6 | Enter on the default agent whose CLI is gone ("not installed") did nothing (`Agents.js:277-281`: `startCommand` gives `[]`). | `Agents.enterCommand()` (`Agents.js:371`) gives `haseen agent add <id>` in the floating terminal for such a row, which says why when haseen cannot add it; Enter uses it (`Panel.qml:298`). | Harness: Enter on the codex row launches `config terminal -- … agent add codex`; JS unit in `tests/test-widgets-c.sh`. | `agents:` |
| AG-7 | A bare `omarchy-agent-usage-update` ran plan 204's 18 passthrough collectors, which refuse without Omarchy, so it printed 18 failures and exited 1 on every haseen-only machine; its usage text listed six collectors. | A run that names no agent skips a collector that calls `omarchy_passthrough_row` when `omarchy_installed_copy` finds no Omarchy copy (`omarchy-agent-usage-update:114-117`); named, one still runs and says why. The usage text says so. | `tests/test-agent-accounts.sh`: a dry run under an empty sysroot lists six collectors and no passthrough one (main listed 24); with Omarchy's copilot copy in the sysroot, copilot is included and muse is not. | `agents:` |
| AC-1 | Under a translation, "account", "add" or "agent accounts" found no launcher row: the filter matched only the translated text (`haseen.accounts/Accounts.js:127` at `e36d543d`). | `rows()` builds each row in the interface language and in English (`Accounts.js:99`) and matches every word against both (`:140`); the display stays translated. | `tests/test-launcher-providers.sh` JS units: a translator that drops the English words still finds the four rows by "account" (main: none), and its own word still works. | `accounts:` |
| AC-2 | `query()` wrote `asked` inside the launcher's `results` binding (`Provider.qml:56-63` at `e36d543d`). | The write moves into the deferred call (`Provider.qml:60-67`), as haseen.emojisearch defers `wanted`. | The launcher engine probe: main printed `Binding loop detected for property "results"`; now absent. | `accounts:` |
| AC-3 | The list row's subtitle, "list them: which account new sessions use; running ones stay", was a clipped fragment. | "every account, and the one new sessions use", with its Arabic. | The engine probe's row text in `tests/test-launcher-providers.sh`. | `accounts:` |

New strings ("That did not work.", the two "Could not list …" lines and the
new subtitle) have Arabic values in `share/haseen/i18n/ar/shell.json`;
`tools/i18n.py check` passes. `ar/provenance.json` lists only reviewed keys,
so machine translations add nothing there.

## Seen offscreen

The new harnesses were run once more with `grabToImage` added (not
committed): the agents panel after the refused star shows the CLI's reason
in one caption line between the head and the list; "Add an agent" with the
cursor on Codex shows the selected fill on that tile; the AI panel with an
unknown endpoint keeps "hello" in the field under the notice, the send
button muted. The picker page's grey head is the same on main.

## Rejected options

- **The audit's `endpoint === ""` guard for AI-1.** It misses an endpoint
  name ai.json lacks, which leaves `endpoint` set; the `ready` flag covers
  both.
- **A Left/Right that moves by row and Up/Down by column in the 4-column
  tiles.** Every arrow steps one entry in the page's order instead, which
  also crosses into the local models without a special case; the grid
  geometry would need the column count in the key handler.
- **Moving the picker cursor with the pointer (AG-2).** The first head did,
  as the agent rows do, but the highlight then stayed on a tile after the
  pointer left (review). The tiles keep their hover-only highlight and the
  keys their own entry, so two tiles can be lit at once (one under the
  pointer, one under the keys); that is the picker's look before this plan
  plus the keys' entry, and Enter acts on the keys' one.
- **Keeping the last list when a relist fails (AG-1).** The panel empties as
  before and says the list failed; keeping a stale list beside a failure
  would show agents the CLI could not confirm.
- **A `redrawing` guard around the list's assignment (AG-5).** Not needed:
  the delegate goes without its focus loss clearing the rename (the test
  passes without the guard), so it was removed rather than shipped untested.
- **Counting offer runs with a jq stub (AG-3).** The panel keeps a plain
  `offerRuns` counter for its test hook instead; the stub would depend on
  the CLI's internal jq filters.

## Left for the owner

These are the audit's "Needs the owner" items for these plugins; none is
implemented.

1. **Signed-out accounts.** A click (panel) or Enter (launcher) on a
   signed-out account switches to it, and the CLI's "sign it in again with
   --reauth" warning is not shown in the panel. Should it run `haseen agent
   account add <provider> --reauth <id>` in the floating terminal instead?
   That is the CLI's own login on this machine; nothing is copied to another
   host.
2. **Which usage records the panel shows.** The usage section reads six
   fixed records. Where Omarchy is installed, the passthrough collectors
   write copilot, opencode, openrouter and others into the same directory.
   List every record there, or keep the six?
3. **Enter on the account already in use.** The launcher opens a terminal
   that prints "New Claude sessions already use X."; the panel does nothing.
   Keep it, run nothing, or open the list?
4. **How far the keyboard cursor reaches.** The picker cursor (AG-2) covers
   the "Add an agent" entries only. Should it also reach "Make something
   cool" and each local model's pause, update, logs and remove, as
   Omarchy's does?

The audit found nothing for the owner in haseen.ai.

## Owner steps

None. The changes reach a machine with `haseen update`.

## Tests

Single files, each failing on main's code first (main's plugin files put
back with `git show origin/main:<path>`, then restored):

- `tests/test-aipanel.sh`: 88/88 (main's panel: 83/86 before the review
  checks; the first head failed the two review checks, 86/88).
- `tests/test-agents-panel.sh`: 215/215 (main's panel: the plan 235
  harness failed throughout, its hooks absent; without the AG-5 field fix
  213/214; without the list's rename check 213/214; the first head failed
  the hover check and the three that follow it, 211/215).
- `tests/test-widgets-c.sh`: 151/151 (main's plugin: aborted, the new
  helpers absent; the scanner checks failed).
- `tests/test-agent-accounts.sh`: 366/366 (main's helper: 362/366).
- `tests/test-launcher-providers.sh`: 73/73 (main's plugin: 70/74).

After the review fixes, the five files together passed 893/893, and
`tests/run.sh --affected origin/main` (through the shared test lane)
selected 72 files: 7061/7064 passed from the worktree's path, the same three
long-path socket failures as below, and those three passed 374/374 from a
short bwrap bind. `tools/lint.sh`: lint OK; `tools/i18n.py check`: fresh
and complete.

Before the review fixes, `tests/run.sh --affected origin/main` (through the
shared test lane) selected 72 of 197 files, most of them because the agents manifest changed:
7056/7059 passed from the worktree's path. The three failures were the known
long-path socket limit (`AF_UNIX path too long` in `test-media.sh`, the
quickshell IPC socket in `test-menu-back.sh`, the daemon socket in
`test-wooting.sh`); those three files passed 374/374 from a short bwrap bind
of the worktree. `tools/lint.sh`: lint OK. `tools/check-docs.sh`:
check-docs OK. `tools/affected-tests.sh --check`: every file covered.

## Review

Sonnet approved the first head with two nits, both fixed in one later
commit: the AI panel's wish to open the picker survived a send, and a tile
the pointer passed kept the picker's highlight after it left (AG-2 above,
and the rejected option).
