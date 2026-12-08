# Plan 246: Agents: sign a signed-out account in again, every usage record, Enter on the account in use

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. Three changes the owner chose, in two plugins that already
  existed, each with a test. Nothing new is on by default, no setting is
  added, nothing polls, no user file is edited, and no credential moves: the
  sign-in is the CLI's own login on this machine.
- **Depends on**: 108 (agent accounts), 124 (the cpa usage record), 132 (the
  launcher's accounts), 205 (the agents panel), 235 (the questions this plan
  answers)
- **Category**: agents, launcher; the owner's answers to the re-audit
- **Planned at**: 2026-12-08 (evening), from plan 235's "Left for the owner"
  items 1-3 and the audit kept outside the repository (`audit-agents.md`,
  "Needs the owner" 1-3)
- **State**: DONE 2026-12-08 (counts under Tests)

## Decision (owner, 2026-12-08)

The owner first asked to "reaudit all of the plugins and do easy wins and QoL
changes". The re-audit left questions for the owner (plan 235, "Left for the
owner"). After that batch merged, the owner said: "lets finish it tonight so
we install cachyos towomrrow". The coordinator then asked four
multiple-choice questions, and the owner ticked every option. This plan
builds the agents half of one of them:

> Q "Bar and the other plugins: which groups should I build tonight?"
>
> - "Agents and typist" — Agents: clicking a signed-out account starts
>   re-auth, all usage records show, and Enter on the account in use reopens
>   its terminal. Typist and plugin manager: Escape on a form with unsaved
>   changes asks first.

Answer: ticked (owner, 2026-12-08). The typist and plugin-manager half is
another plan's.

The audit's three questions behind it, as plan 235 recorded them
(`plans/235-agents-ai-launcher-fixes.md`, "Left for the owner" 1-3):
a signed-out account's click or Enter switched to it and swallowed the
CLI's "sign it in again with --reauth" warning; the usage section read six
fixed records; Enter on the account in use opened a terminal that only said
"New Claude sessions already use X." (`bin/haseen-agent-account-use:53-55`),
and the panel did nothing for that row.

**Eris stays on CPA.** Nothing here copies, moves or syncs a Claude
credential or login file to another host: the sign-in again is `haseen agent
account add --reauth`, which runs the CLI's own login in the account's own
home on this machine (`bin/haseen-agent-account-add:134-154`).

## What changed

1. **A signed-out account signs in again.** In the agents panel a click on a
   signed-out account, and Enter on it, run `haseen agent account add
   <provider> --reauth <id>` in haseen's floating terminal
   (`Agents.reauthCommand`, `Agents.openCommand`, `Agents.enterCommand`;
   `Panel.clickRow`). In the launcher, Enter on a signed-out account row does
   the same (`Accounts.command`). This is Omarchy 4.6's "sign in again" from
   its panel: `signInAgain` runs `omarchy-agent-account-add --events --reauth
   <id|:primary> <provider>` (omarchy@v4.6.0-rc2:shell/plugins/agents/Panel.qml:1444-1449),
   offered where `needsSignIn` holds (:1420-1423) and reachable from the keys
   as `providerSignin` (:1364). haseen's `--reauth` takes the primary by its
   id (`main` unless renamed), so the row's account id is passed as it is
   (`bin/haseen-agent-account-add:139-142`). A signed-out account's line now
   says "signed out, click to sign in again" in place of "click to use" and
   "signed out" (`Agents.detailText`); a signed-out account in use keeps "in
   use" first. Enter in the panel follows the click, because starting an
   agent whose sign-in lapsed only fails inside its terminal.
2. **Every usage record.** The usage section lists every `NAME.json` in
   `$HASEEN_USER_STATE/agents/usage/` instead of the six fixed names
   (`Panel.qml` before this plan: `model: … ["claude", "codex", "grok",
   "kimi", "fireworks", "cpa"]`). The six keep their place and order first,
   then the rest by name (`Agents.usageRecords`). A record names itself
   (Omarchy's collectors write `id` and `name`,
   omarchy@v4.6.0-rc2:docs/agent-usage-collectors.md:53); one that does not
   is called by the known six's label, else its file name in words
   ("open-router" is "Open Router", `Agents.usageName`). A collector's
   half-written `.NAME.XXXXXX`
   (`share/haseen/omarchy/bin/omarchy-agent-usage-update:92-94`) and other
   files are skipped, and a record that says nothing still draws no line.
   The directory is listed with a FolderListModel that exists only while the
   section is on and only once a FileView probe finds the directory, since
   FolderListModel lists the working directory for a missing folder (the
   pattern of `share/haseen/shell/Haseen/Plugins.qml:556-567` and
   `share/haseen/shell/plugins/haseen.pager/IconDir.qml`). Omarchy's
   per-credential caches live elsewhere (`~/.cache/omarchy/agent-usage`,
   omarchy@v4.6.0-rc2:shell/plugins/agents/collectors.py:248-249), so they
   are not listed.
3. **Enter on the account in use starts its agent.** In the launcher, Enter
   on the account in use runs `haseen agent start <provider>:<id>` directly,
   which opens the agent in a terminal of its own as the agents panel's
   terminal button does (`Agents.startCommand`; `bin/haseen-agent-start`).
   `haseen-agent-account-use` sees the account is already in use and
   changes nothing, then the agent starts as it. In the panel, a click on
   the account in use does the same (Enter already did, through
   `Agents.enterCommand`). Other accounts still switch, in the floating
   terminal (launcher) or in the background (panel).

## No visual clutter

No new element. The panel's account line changes its words for a
signed-out account, and the usage section, off by default
(`haseen.agents/manifest.json`: `usage.default` false), shows a line for
each record a collector wrote. The owner approved these visible changes by
ticking the option above.

## Rejected options

- **Running the started agent inside the floating terminal**, as the brief's
  wording ("in the floating terminal") reads. `haseen agent start` opens the
  agent's own terminal (`share/haseen/omarchy/bin/omarchy-agent:3`), so a
  floating terminal around it would leave an empty window behind. The brief
  also asks to reuse how the panel starts an agent, which is this.
- **Changing `haseen agent account use`** to start an agent when the account
  is already in use. The CLI's verb says what it did; starting an agent is
  `haseen agent start`'s job, and both rows call that.
- **A fixed list of more names** (copilot, opencode, openrouter…) in place of
  the directory listing: the next collector Omarchy adds would be missing
  again. Their records name themselves.
- **Watching the record files** for changes while the panel is open. The
  section read each record once before this plan; it still does (the
  listing itself follows the directory).
- **Omarchy's in-panel sign-in view** (its add view with events). haseen's
  panel hands sign-ins to the floating terminal, as "Add an agent" does
  (plan 205).

## Seen offscreen

The panel rendered offscreen (software renderer, a scratch HOME, the
fixture registry and usage records of the plan 246 harness) with the usage
section on: Claude · Main "in use · Max 20x", Claude · Work "signed out,
click to sign in again", and the usage lines Claude, Copilot and Zz Extra.

## Owner steps

None. The changes reach a machine with `haseen update`.

## Tests

- `tests/test-agents-panel.sh` 237/237: Agents.js's `reauthCommand`,
  `openCommand`, `useCommand`, `enterCommand`, `detailText`,
  `usageRecords`, `usageName` and `usage`'s name fallback in the Qt JS
  engine; `haseen agent start claude:main` on the account in use; and a real
  engine harness where a click on the signed-out account opens its sign-in,
  a click on the account in use starts it, Enter on the signed-out account
  signs it in again, nothing is switched, and the usage section lists
  `claude codex copilot zz-extra` (the hidden half-written file and
  `notes.txt` left out) and draws Claude, Copilot and "Zz Extra".
- `tests/test-launcher-providers.sh` 83/83: Enter on the account in use starts its
  agent without a floating terminal, Enter on a signed-out account signs it
  in again in one, the others still switch; the engine probe checks all
  three argvs.
- `tests/test-widgets-c.sh` 153/153: the panel's click goes through
  `openCommand`, then `useCommand`, and the collectors haseen ships keep
  their place first (`Agents.USAGE_FIRST`, where the fixed list was).
- Red first: the same three test files against main's plugin code fail 5
  checks in `test-launcher-providers.sh` and 3 in `test-widgets-c.sh`, and
  `test-agents-panel.sh` aborts at the new Agents.js block (the functions do
  not exist there).
- `tests/run.sh --affected origin/main`: 13 files, 1463/1463.
  `tools/lint.sh` "lint OK", `tools/check-docs.sh` "check-docs OK",
  `tools/i18n.py check` fresh for en and ar, gitleaks on the range: no leaks.
