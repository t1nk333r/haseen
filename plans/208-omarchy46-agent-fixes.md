# Plan 208: Agent commands made safe with Omarchy 4.6 installed

## Status

- **Priority**: P1
- **Effort**: M
- **Risk**: LOW. Two Omarchy names that ran Omarchy's own copy now run
  haseen's commands; `omarchy-agent` accepts the flags 4.6's tools pass it;
  `omarchy-agent-account-exec` looks past 4.6's dispatchers. Everything else
  is a ranking fallback, a panel race, a no-clobber write and tests. Nothing
  new is on by default, nothing runs at login, and no user file is edited.
- **Depends on**: 093 (Omarchy's commands, `omarchy-agent`), 102
  (`omarchy-agent-account-exec`), 108 and 146 (agent accounts), 204 (4.6's
  command rows), 205 (the agents panel and its commands)
- **Category**: agents, Omarchy compatibility, audit fixes
- **Planned at**: 2026-12-02, from the wave 1 audit
  (`audit-2026-12-02.json`, the coordinator's), owner decision below
- **State**: DONE 2026-12-02 (branch `omarchy46/agent-fixes`;
  `tests/test-agents-panel.sh` 198/198, `tests/test-omarchy-46.sh` 171/171;
  `tests/run.sh --affected origin/main` 7651/7655 over 74 of 185 files, see
  Tests)

## Decision (owner)

On 2026-12-01 the owner wrote "Omarchy 4.6" and read a survey of
v4.6.0-rc2. Asked "Which parts of Omarchy 4.6 should haseen take on?", the
owner chose **"Compatibility (Recommended)"**, **"Desktop features"** and
**"Agents / local models"**. Asked "Start now from rc2, or wait for 4.6.0
final?", the owner chose **"Start now on rc2 (Recommended)"**. For agents,
the owner then sent a screenshot of 4.6's agents panel with **"Maybe the
agents plugin"**.

On 2026-12-02, after the wave 1 audit (15 confirmed findings, 1 uncertain),
the owner wrote **"go until you finish everything"**. That covers fixing
every audit finding; this plan fixes the eight that concern the agent
commands and the agents panel.

## The findings and what changed

Each finding was reproduced in a test before it was fixed: the new checks
were run against origin/main's code (43ffde43) and failed there, 71 of 369
across the two files (see Tests).

### 1. `omarchy-agent-instructions` and `omarchy-agent-make` ran Omarchy's copy (medium)

Plan 205 merged first (#163) and said these two names "can be shims to
haseen-agent-make and haseen-agent-instructions"
(`plans/205-omarchy46-agents-panel.md:200-201`). Plan 204 (#164) merged after
it and made both `omarchy_passthrough_row`, so with Omarchy installed they
exec'd Omarchy's copy (`share/haseen/omarchy/lib.sh:128-133`). Omarchy's
linker treats a missing or blank `~/.agents/AGENTS.md` as no rules, then
runs `mv ~/.claude/CLAUDE.md ~/.agents/AGENTS.md`, renames every other
differing file to `.bak` and force-links with `ln -sfn`
(`bin/omarchy-agent-instructions@v4.6.0-rc2:56-92`). Plan 205 rejected
exactly that. Without Omarchy, both refused with "haseen has no answer of
its own for this yet", although `haseen agent instructions` and `haseen
agent make` exist.

Now both are translate scripts of their own that exec haseen's command and
never look for Omarchy's copy:

- `omarchy-agent-instructions [--edit] [--dry-run]` runs `haseen agent
  instructions` with the same flags. A harness name is refused (exit 2) with
  the haseen way. Omarchy's own `omarchy-default-agent` and
  `omarchy-install-ai-cli` name one to link that agent unasked, creating its
  directory (`bin/omarchy-default-agent@v4.6.0-rc2:135`,
  `bin/omarchy-install-ai-cli@v4.6.0-rc2:89`, both `|| true`). haseen links
  only when asked, and only for agents already used here (plan 205).
- `omarchy-agent-make [--agent ID | --provider ID] <theme|plugin>` runs
  `haseen agent make` with the same agent or provider. `haseen agent make`
  gains `--agent` and `--provider` for this; it passes them to
  `omarchy-agent`, as 4.6's does (`bin/omarchy-agent-make@v4.6.0-rc2:11-17,50`).
  `--local-model` is refused until plan 206. `app` and `game` are refused,
  since they need Omarchy's Studio and Game Vibes, as plan 205 decided.

`commands.tsv` names `haseen-agent-instructions` and `haseen-agent-make` as
their targets, so 4.6 now has 50 pass-through rows, not 52.

### 2. `omarchy-agent-account-exec` looped forever behind 4.6's dispatchers (medium)

4.6's `omarchy-agent-account-dispatch` (a pass-through row since plan 204)
writes `~/.local/share/omarchy/agent-accounts/bin/{claude,codex,grok}`, each
`exec omarchy-agent-account-exec <agent>`, and 4.6 puts that directory first
on PATH. haseen's `omarchy-agent-account-exec` answers that name first on
PATH, and its `type -P "$provider"` found the dispatcher again, so `claude`
looped and never started. The audit measured 654 hops in 3 s.

The lookup is now 4.6's (`bin/omarchy-agent-account-exec@v4.6.0-rc2:32-50`):
the dispatcher directory comes off PATH before `type -P` and before the mise
fallback (`share/haseen/omarchy/bin/omarchy-agent-account-exec:51-61`), and
goes back on first for the agent's children when it was on PATH (`:81`). A
dispatcher whose CLI is gone is removed through common.sh's `run` (`:71`), as
upstream does. haseen makes two deliberate changes:

- It removes only a regular file that execs `omarchy-agent-account-exec`, so a
  file of the user's in that directory is kept.
- The run still fails with status 1 and how to install the CLI, the contract
  since plan 102 (`tests/test-omarchy-45.sh` checks it), not with upstream's
  `command not found` and status 127.

### 3. `omarchy-agent` rejected 4.6's flags (medium)

The parser accepted only `--inline`, `--pick`, `--dry-run`, `--prompt` and
`--agent`. 4.6's own tools pass more:

- `omarchy-agent-resume@v4.6.0-rc2:194-199` runs `--check --agent X
  [--session ID | --continue]`, and `:349-363` runs `--agent X --app-id=…
  [--session | --continue] [--account-home=…] [--prompt …]`.
- `omarchy-agent-make@v4.6.0-rc2:50` passes `--provider` and `--local-model`.
- `omarchy-models-launchers@v4.6.0-rc2:100` writes `Exec=omarchy-agent
  --local-model $recipe --app-id=$app_id`.
- `default/applications/omarchy-agent-*.desktop@v4.6.0-rc2` and
  `omarchy-agent-account-add@v4.6.0-rc2:141,145` pass `--app-id=`.

Each one now has upstream's meaning, from `bin/omarchy-agent@v4.6.0-rc2`:

| Flag | 4.6 (`bin/omarchy-agent@v4.6.0-rc2`) | haseen (`share/haseen/omarchy/bin/omarchy-agent`) |
|---|---|---|
| `--check` | validate, skip the installed check, exit 0; 1 for an unknown agent, 2 for a resume it cannot do (`:33-36, 142, 334-341`) | the same (`:265`); with `--pick` and no default it fails instead of opening the menu |
| `--session ID`, `--continue` | each agent's own resume flag, for opencode, agy, claude, codex, pi and kilo; both at once exits 2 (`:81-84, 161-332`) | the same for the agents haseen starts (kilo is not one) (`:146` on) |
| `--account-home=DIR` | start Claude, Codex or Grok in DIR (`:433-438`) | the same (`:319`) |
| `--app-id=ID` | the window's app id through `omarchy-launch-tui` (`:65-67, 468`) | through haseen's `omarchy-launch-tui` when given (`:351`); without it, `haseen terminal run` as before |
| `--provider ID` | OpenCode, on the model it last used there, else the one the usage record spent most on, else the first it lists (`:98-101, 380-413`) | the same (`:274` on), reading the usage record from haseen's state (`$HASEEN_USER_STATE/agents/usage`, where `omarchy-agent-usage-update` writes it) |
| `--local-model M` | Pi on a model `omarchy-models` runs (`:103-120, 343-370`) | refused, exit 1, naming plan 206 (`:99`) |

The explicit-home carry for a window started through uwsm
(`bin/omarchy-agent@v4.6.0-rc2:449-451`) came along too: `--app-id` launches
through `uwsm-app`, which does not inherit the caller's environment.

### 4. A saved account key did not place its agent's unsplit line (low)

`agents.sh` ranked a row by its key, then its agent id, then the catalogue
(origin/main's `share/haseen/lib/agents.sh:153-155`). After `haseen agent
order claude:main pi codex`, Claude's line keyed plain `claude` (accounts
off, or signed out) matched neither and dropped to the bottom. An unsplit row
now also ranks by the first saved key of one of its accounts
(`share/haseen/lib/agents.sh:158-160`). Account rows keep their old rule, so
"its sibling follows its agent's" still holds.

### 5. A list that started before a change could draw the old order (low)

`refresh()` started a list only when none was running, and the list's
`onExited` assigned its result unconditionally (origin/main's
`haseen.agents/Panel.qml:86-87, 240`). A reorder made while a slow list
(`--accounts`) ran was then overwritten by that list, and nothing listed
again.

Every change now bumps `generation` (`Panel.qml:112`), and a list records the
generation it started at (`:99-103`). A refresh asked for while a list runs
sets `relist` (`:94`). A list whose generation is stale, or that a refresh
overtook, is dropped and runs again (`:262`). If a change is still saving,
its own exit lists instead.

### 6. `haseen agent instructions` checked, then wrote (uncertain; hardening)

The shared file is now created with `set -o noclobber`, which opens with
`O_EXCL`, in place of `write_user_file`'s truncating `cat >`
(`bin/haseen-agent-instructions:66-81`). A file or link that appears after
the check is kept and named. Agents are linked with `ln -sT` and no `-f`
(`:99`), so a path that appears after the check, a directory included, makes
`ln` fail and is reported as kept. Dry runs still go through
`write_user_file` and `run`. common.sh is untouched.

### 7. Tests (low)

`tests/test-agents-panel.sh`'s `# haseen:covers` now include the panel's
plugin directory, `tools/smoke-session.conf`, `haseen-setup-default`,
`haseen-agent-account-use`, `agent-accounts.sh` and `omarchy-default-agent`,
all of which it runs. Before, a change to `Panel.qml` alone never selected
it. The check "starting an account switches to it first" now has a registry
holding the account. It asserts status 0, the registry write, the launch, and
that the write comes first, and an account that does not exist must fail.

### 8. Docs (low)

The `accounts` setting's description in `haseen.agents/manifest.json` now
gives the rule `agents.sh` applies: "once someone is signed in or there are
two". The `plans/README.md` rows for plans 204 and 205 now record the counts
those files ran at merge: `tests/test-omarchy-46.sh` 135/135 (it said
133/133) and `tests/test-agents-panel.sh` 144/144 (it said 132/132, the first
head's count).

## Rejected options

- **Refusing the resume and model-launcher pass-through rows instead of
  accepting the flags** (the audit's stopgap). This would break
  `omarchy-agent-resume` for users who have Omarchy, while the flags are
  cheap to accept with 4.6's meaning.
- **Linking a named harness in `omarchy-agent-instructions`.** Omarchy's
  tools name one so that it gets linked unasked, before the agent's first
  launch, and the link creates the agent's directory. Plan 205 decided
  haseen links only when asked, only for agents already used here.
- **Dropping `--app-id` silently.** Omarchy's launchers and window rules
  single out these windows by their class. haseen already has
  `omarchy-launch-tui` with app-id support, so honouring the flag costs one
  line.
- **Porting `--local-model`.** It needs `omarchy-models` and its Pi overlay,
  which are plan 206's.
- **Exit 127 for a missing CLI behind a dispatcher** (upstream). The plan 102
  contract (status 1, how to install) is checked by `test-omarchy-45.sh` and
  read by haseen's callers.
- **A noclobber helper in common.sh.** Editing common.sh widens CI to the
  whole suite. The exclusive create is four lines in the one command that
  needs it.
- **Removing any file in the dispatcher directory, as upstream does.** It
  would delete a file of the user's that happens to sit there. Only
  Omarchy's own dispatcher is removed.

## Tests

The hermetic wrapper from the batch brief, with `TMPDIR` and
`XDG_RUNTIME_DIR` under `~/.cache/haseen-wt/t/`.

| Run | Result |
|---|---|
| `tests/test-agents-panel.sh` | 198/198 |
| `tests/test-omarchy-46.sh` | 171/171 |
| both, new tests on origin/main's code (43ffde43) | 298/369: the 71 new checks fail |
| `tests/test-agents-panel.sh` on origin/main with only the IPC `move` hook added | the race checks fail: the drawn list stays `pi claude:default opencode`, and it lists twice, not three times |
| `tests/run.sh --affected origin/main` (74 of 185 files) | 7651/7655. `test-media`, `test-menu-back` and `test-wooting` aborted on the worktree's long socket path and pass from a short bind mount (`bwrap --bind <worktree> /tmp/s208`). `test-agent-accounts`'s "and says where a plain CLI follows it" fails the same way on origin/main (357/358), because it reads the laptop's mise setup |

New checks:

- **`test-agents-panel.sh`**
  - every 4.6 flag: `--check` with its three outcomes, `--session` and
    `--continue` for Claude, Codex, OpenCode and Pi, `--account-home` with a
    home and empty, `--app-id`, the explicit-home carry, resume's full launch
    line, `--provider`'s three model choices and a provider with no models,
    and `--local-model`'s refusal;
  - `haseen agent make --agent` and `--provider`;
  - the ranking fallback;
  - the start check, rebuilt;
  - a file that appears between the check and the write (staged in a `mkdir`
    stub) is kept;
  - a second Quickshell run in which a jq stub holds every list's sort after
    the first one for 3 s, and a reorder made during a held list must survive
    it.
- **`test-omarchy-46.sh`**
  - Omarchy's copies of `omarchy-agent-instructions` and `omarchy-agent-make`
    sit in `/usr/bin`, in `/usr/share/omarchy/bin` and first on PATH, and
    would move `CLAUDE.md`. They never run, and no file or link that existed
    changes, under `--edit`, `--dry-run` or a harness name;
  - make's mapping and refusals;
  - a dispatcher first on PATH finishes at the real CLI, with the dispatchers
    back first for its children;
  - a stale dispatcher is removed, and a file that is not a dispatcher is
    kept.

## Owner steps

None for the code. It ships with the next `haseen update` and changes no
setting.

- Nothing new is on by default. The flags answer only when Omarchy's tools,
  or someone, pass them.
- On a machine with Omarchy 4.6 (IO, once it updates), `omarchy agent
  instructions --edit` now opens haseen's shared `~/.agents/AGENTS.md`.
  Before this plan it ran Omarchy's linker.
- Not done here, and outside this plan's paths: plan 204's own file still
  says its `omarchy:args` diff "gives 45 changes", where the audit measured 34
  (`plans/204-omarchy46-commands.md:88`). `docs/architecture.md:550` still
  says the agent commands "go to the agents panel (plan 205)", which is now
  true of these two.

## Review

Claude Sonnet 5.5 approved the first head of pull request #168 with no
blocker or should-fix, after re-running the audit's dispatcher scenario,
71 failing checks against the old code, and adversarial runs of the
instructions answer with Omarchy's copy first on PATH and under
`$OMARCHY_PATH/bin`. One nit was a real hang, now fixed: the dispatcher
directory was matched as a plain string, so `…/agent-accounts/bin/` (a
trailing slash) or a link to it stayed on PATH and `claude` looped as
before. `omarchy-agent-account-exec` now compares each entry resolved
(`readlink -m`), and `tests/test-omarchy-46.sh` covers the trailing slash
and a link (both fail against the first head). Left as recorded: `--check
--pick` with no default exits 1 where upstream opens the panel (no caller
passes `--pick`), and a directory or fifo at `~/.agents/AGENTS.md` is kept
and linked to, overwriting nothing.

The delta review of that fix approved it and noted one more spelling, now
covered: an empty PATH entry means the working directory, so `claude` run
from the dispatcher directory with `/usr/bin::/bin` still found
`./claude`. Empty entries now resolve as `.` (test: "an empty PATH entry
while in the dispatchers' directory finishes too", which fails against the
previous head).
