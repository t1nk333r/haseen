# Plan 205: The agents panel from Omarchy 4.6

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: LOW to MEDIUM. The agents panel (on by default since plan 108)
  changes shape: it now opens on a list of the agents you have, and the
  running-agents scan moves below it. Seven new `haseen agent` commands, one
  new bind (SUPER + SHIFT + CTRL + A, approved below), and `--agent` on
  `omarchy-agent`. Installing a CLI, signing in and writing
  `~/.agents/AGENTS.md` happen only when the user picks them, in the floating
  terminal; nothing runs at login, in a migration or on a timer.
- **Depends on**: 093 (Omarchy's commands, `omarchy-agent`), 105 (the
  console), 108, 129, 132 and 146 (agent accounts and the panel's accounts
  and usage sections), 124 (the CPA usage row)
- **Category**: agents, Omarchy compatibility, shell
- **Planned at**: 2026-12-01, owner decision (below)
- **State**: DONE 2026-12-01 (branch `omarchy46/agents-panel`;
  `tests/test-agents-panel.sh` 144/144 (132/132 at the first head), `tests/test-widgets-c.sh` 147/147;
  `tests/run.sh --affected origin/main` 9935/9939 over 83 of 182 files, see
  Tests; owner steps below)

## Decision (owner, 2026-12-01)

The owner wrote "Omarchy 4.6" and read a survey of v4.6.0-rc2. Asked "Which
parts of Omarchy 4.6 should haseen take on?", the owner chose
**"Compatibility (Recommended)"**, **"Desktop features"** and **"Agents /
local models"**. Asked "Start now from rc2, or wait for 4.6.0 final?", the
owner chose **"Start now on rc2 (Recommended)"**. For agents, the owner then
sent a screenshot of 4.6's agents panel with **"Maybe the agents plugin"**.

The screenshot shows a single list of agents (subscriptions, pay as you go
and local models) with a star for the default, per-row controls, "Make
something cool" (Theme, Plugin, App, Game), and an "Add an agent" picker in
three sections: use a subscription, use pay as you go, use a local model.

The option the owner chose named the default-agent bind, so SUPER + SHIFT +
CTRL + A is approved (owner, 2026-12-01, plan 205) and recorded in
`CLAUDE.md`'s default-keybind list. Local models are plan 206's.

## What Omarchy 4.6 has (`v4.6.0-rc2`, read-only clone)

- One panel for every agent: `shell/plugins/agents/Panel.qml` (4,075 lines),
  `Main.qml` (1,005), `Agent.qml` (58), `collectors.py` (3,901), counted with
  `wc -l` on `git show v4.6.0-rc2:<path>`. Its README says the page is "one
  list of lines in the order you drag them into: a line per subscription
  account, per pay-as-you-go provider, and per local coding model added"
  (`shell/plugins/agents/README.md@v4.6.0-rc2:12-14`).
- The star (`README.md@v4.6.0-rc2:63-70`): filled on the default agent and,
  for an agent with several accounts, on the account in use; it makes a line
  the default "without opening it, through `omarchy default agent
  --select`", and starring an account also switches to it
  (`bin/omarchy-default-agent@v4.6.0-rc2:19-20`).
- Make something cool (`README.md@v4.6.0-rc2:100-101`): starter prompts
  through `omarchy agent make` (`bin/omarchy-agent-make@v4.6.0-rc2:20-39`).
  Theme and Plugin name the `omarchy-make-theme` and `omarchy-make-plugin`
  skills; App names `omarchy-make-app`, which builds a C++/Qt Quick app
  packaged in omarchy-pkgs (`default/agents/skills/omarchy-make-app/SKILL.md`);
  Game launches Game Vibes Studio (`omarchy-games-vibes-launch`, `:39`).
- Adding (`README.md@v4.6.0-rc2:102-144`): "Use a subscription" (Claude,
  Codex, Grok, Gemini, Muse, Cursor, Copilot, More), "Use pay as you go"
  (Fireworks, OpenCode Zen and Go, OpenRouter, More), a network and a local
  model section. Fireworks and OpenRouter ask for an API key in the panel,
  "checked against the provider, then saved in OpenCode".
- Packages instead of mise (release notes `v4.6.0-rc2.md:118`, #19917):
  `bin/omarchy-install-ai-cli@v4.6.0-rc2:8` "Every coding agent ships as a
  package in Omarchy's repository"; the table is `:22-40` (claude-code,
  openai-codex, grok-cli, opencode, github-copilot-cli, cursor-cli,
  antigravity-cli, muse-code, ...), installed with `omarchy-pkg-add-curated`
  (`:80`).
- The default agent's bind (`v4.6.0-rc2.md:128`, #19923):
  `default/hypr/bindings/utilities.lua@v4.6.0-rc2:118`,
  `o.bind("SUPER + SHIFT + CTRL + A", "Agent", "omarchy-agent --pick")`.
  The panel's own bind is `:126` (SUPER + CTRL + X).
- The console opens the default agent the first time it opens
  (`default/hypr/qconsole.lua@v4.6.0-rc2:17-28`, `omarchy-agent --pick`).
- Shared instructions (`v4.6.0-rc2.md:50`):
  `bin/omarchy-agent-instructions@v4.6.0-rc2` links each harness's global
  file to `~/.agents/AGENTS.md`, and to get there it moves the first file it
  finds into `~/.agents/AGENTS.md` (`:73`), renames any other to `.bak`
  (`:76-78`) and forces the link with `ln -sfn` (`:87`).

## What changed

- **`share/haseen/lib/agents.sh`** — the catalogue (id, name, section, CLI,
  Omarchy's package name, sign-in), the list model and the picker's offers.
  `agents_list_json` gives one row per installed agent, plus the default
  agent when it is not installed, so its star still shows; with `--accounts`
  Claude, Codex and Grok get a row per account once someone is signed in to
  the provider or it has two (the rule the accounts section kept before, `Agents.js`
  `accounts()` on main; a review found the first head dropped lone signed-in accounts)
  (`haseen agent account list --json`, plan 108). Rows are keyed `id`,
  `id:account`, and from plan 206 `local:<model>`, ranked by the saved order,
  then by the catalogue, so a new kind of row needs no change to the list.
  OpenCode's row names the providers its `auth.json` holds a key for, by key
  name only. `agents_offer_json` lists the subscription and pay-as-you-go
  agents whose CLI is installed or whose package a binary repository carries
  (`pkg_source`: official or CachyOS repos, Chaotic-AUR, `[omarchy]`).
- **`haseen agent list [--json] [--accounts]`**, read-only.
- **`haseen agent order [KEY...]`** — prints or saves the order,
  `$HASEEN_USER_STATE/agents/order`, one key per line, through
  `write_user_file` (dry run prints the write).
- **`haseen agent default [KEY]`** — the star: prints the default, or makes
  KEY the default without starting it through `haseen setup default agent`
  (`bin/haseen-setup-default:25`); an account key also runs `haseen agent
  account use`.
- **`haseen agent add [--list [--json]] [AGENT]`** — the picker: installs a
  missing CLI with `pkg_install` (an official or CachyOS repo) or
  `pkg_install_aur` (Chaotic-AUR, then `[omarchy]`), refusing a package only
  the AUR builds; makes the agent the default when none is set (Omarchy's
  first sign-in does the same, `README.md@v4.6.0-rc2:148-150`); then signs
  in: Claude, Codex and Grok through `haseen agent account add`, Muse and
  Cursor through their own login, OpenCode through `opencode auth login`
  (every pay-as-you-go provider), Gemini and Copilot on their first start.
- **`haseen agent start [--pick] [KEY]`** — the default agent, or the one
  named (an account is switched to first, as Omarchy's terminal button does,
  `README.md@v4.6.0-rc2:77-79`), through `omarchy-agent`.
- **`omarchy-agent --agent ID`** — Omarchy 4.6's flag
  (`bin/omarchy-agent@v4.6.0-rc2:3`): that agent instead of the default
  (`share/haseen/omarchy/bin/omarchy-agent:70-73`).
- **`haseen agent make theme|plugin`** — the default agent on a new theme or
  plugin, pointed at haseen's skill guides
  (`share/haseen/agents/skills/haseen/theming.md`, `plugins.md`, which
  already cover `haseen theme set` and `haseen plugin new/validate/enable`).
- **`haseen agent instructions [--edit]`** — creates `~/.agents/AGENTS.md`
  only when nothing is there, and links an agent's own file only when there
  is no file or link at all and the agent's directory exists. Anything
  already there is named as kept and never replaced, moved, relinked or
  rewritten. `--edit` opens the shared file in `$EDITOR`. Only the panel's
  button or the command runs it.
- **`share/haseen/shell/plugins/haseen.agents/`** (1.3.0): the header with
  the instructions and + buttons; the list with a star (on the default, or
  on any row the cursor is on), up and down arrows and Ctrl + Up/Down to
  reorder, a pencil on account rows, and a terminal button; "Make something
  cool" with Theme and Plugin; "Add an agent" in two blocks; then the running
  agents (unchanged) and the usage section (unchanged, CPA row included).
  Four Processes: the scan, the list, one change at a time (star, order,
  switch, rename) and the picker's list. Starting, making, the instructions
  and adding run through `Apps.launch` and close the panel. No Timer, no
  polling: one list and one scan per open, `r` or change.
- **`share/haseen/default/hypr/binds.lua:36`** — `SUPER + SHIFT + CTRL + A`,
  "Default agent", `haseen agent start --pick` (the agent menu when no
  default is set, as Omarchy's `--pick`). No conflict: in `binds.lua`
  SUPER + SHIFT + CTRL takes only the four arrows (window to monitor,
  `binds.lua:312`), and HYPER is the four-modifier chord
  (`grep -c '"SUPER + SHIFT + CTRL + A"' binds.lua` is 1). The keybind sheet
  reads the description from `binds.lua`, and `tools/i18n.py extract`
  collected "Default agent".
- i18n: 18 new strings with Arabic translations in
  `share/haseen/i18n/ar/shell.json`; three stale ones removed.

## Rejected options

- **The console opening the default agent** (4.6, `qconsole.lua:17-28`).
  SUPER + GRAVE stays a console, as the owner chose for plan 105.
- **Provider logos** (`shell/plugins/agents/assets/*.svg`). They are the
  vendors' trademarks (Anthropic, OpenAI, xAI, Google, Meta, GitHub, ...),
  drawn in fixed brand colours that ignore the Theme, and none records a
  source or licence (`git log --diff-filter=A` shows them added in #6603,
  #13992, #14040 and #19245 with no note). Omarchy's MIT licence covers its
  own code, not third parties' marks. The panel draws Nerd Font glyphs by
  kind instead; no asset is ported (`NOTICE.md` says so).
- **Installing from the AUR on a click.** A CLI that only the AUR builds
  (Grok's and Muse's on a machine without `[omarchy]` carrying them) is left
  out of the picker, not shown dead; `haseen agent add` refuses it and names
  the alternatives.
- **Fireworks and OpenRouter tiles with an API key field.** Checking a key
  means asking the provider, and the panel has no network permission
  (`manifest.json` permissions `exec`, `files:read`). One OpenCode tile runs
  `opencode auth login`, which takes a key for any of them.
- **The "More" tiles** (MiniMax, Synthetic, Z.ai, DeepSeek). haseen has no
  sign-in path for them; they stay out until it does.
- **App and Game in Make something cool.** App builds an Omarchy app
  packaged in omarchy-pkgs, and Game needs Game Vibes; haseen ships neither.
- **New `haseen-make-theme`/`haseen-make-plugin` skills adapted from
  Omarchy's.** haseen's skill already has the theming and plugin guides the
  prompts point at; a second copy would drift.
- **Omarchy's instructions behaviour** (adopt, `.bak`, `ln -sfn`). It moves
  and relinks files that exist, which the owner's `~/.agents/AGENTS.md` and
  `~/.claude/CLAUDE.md` must never be.
- **A second copy of the default agent in the state dir.** The brief asked
  for the default to persist in haseen's state dir. haseen already keeps it
  in one place, `haseen setup default agent` (uwsm's env.d), which
  `omarchy-agent` reads (`share/haseen/omarchy/bin/omarchy-default-agent:35`);
  a second copy could disagree with it. The order is in the state dir.
- **Drag to reorder.** Arrows on the row and Ctrl + Up/Down do the same with
  the mouse and the keys and need no drag state.
- **SUPER + CTRL + X for the panel** (4.6, `utilities.lua:126`). Not asked
  for and not approved; the panel opens with `haseen shell ipc panel toggle
  haseen.agents`.
- **Local models, network models, Delete to hide an agent, per-row make
  icons, desktop-app buttons, spend and balance meters, the hero's token
  line.** Local and network models are plan 206's; the rest is outside this
  brief, and the usage section keeps showing what haseen's collectors write.

## Commands table

`share/haseen/omarchy/commands.tsv` is unchanged here. Plan 204 adds 4.6's
rows; its `omarchy-agent-make` and `omarchy-agent-instructions` rows can be
shims to `haseen-agent-make` and `haseen-agent-instructions`, which keep the
safe behaviour above.

## Tests

- `tests/test-agents-panel.sh` (new, 132 checks): the list and its order
  (dry run, repeats, a bad key, a hand-edited file), the star (dry run, the
  env file, `omarchy-default-agent` agreeing, refusals, a default that is
  not installed), account rows with `--accounts`, the picker against fixture
  sync databases (with and without Chaotic-AUR and `[omarchy]`), `add`'s
  plans per source and sign-in, `start` and `omarchy-agent --agent`, the
  bind, `make`, the instructions against existing files, dangling links and
  links elsewhere (nothing changes), and the panel itself in Quickshell,
  offscreen, read through its IPC hook: the list in the saved order with a
  line per Claude account and the star on the one in use, and the picker's
  entries, with no QML warning.
- `tests/test-widgets-c.sh` (147 checks): the panel's argvs, and every
  Agents.js helper under the Qt JS engine.
- `tests/run.sh --affected origin/main`: 83 of 182 files, 9935/9939. Three
  files aborted on the Unix socket path limit of the long worktree path
  (`test-media.sh`, `test-menu-back.sh`, `test-wooting.sh`) and pass under a
  short bind mount, 374/374. The fourth, `test-agent-accounts.sh` "and says
  where a plain CLI follows it", reads the laptop's live
  `/etc/mise/conf.d/omarchy-agent-accounts.toml`; it fails the same way on
  `origin/main` (357/358), as plan 202 recorded.

## Owner steps

- After the merge, `haseen update` on IO and luna, then reload the shell.
  The panel opens on the agent list; the running agents are below it.
- `~/.agents/AGENTS.md` and `~/.claude/CLAUDE.md` are never touched. The
  instructions button would link only agent files that do not exist (on a
  machine with `~/.codex/` but no `~/.codex/AGENTS.md`, it links that one);
  leave it unpressed to keep things as they are.

## Review

Claude Sonnet 5.5 reviewed the first head of pull request #163 and asked for
one change, now made:

- **A lone signed-in account kept its line.** With `settings.accounts`, the
  first head split a provider into account lines only from two accounts, so
  one signed-in Claude account lost its plan, its signed-out state and its
  pencil. `agents_list_json` now splits once someone is signed in or there are
  two, as `Agents.accounts()` did (`tests/test-agents-panel.sh`, "one
  signed-in account still gets its own line"). The old section's "Add a
  Claude account…" rows and its "none signed in" line stay replaced by the
  picker, which runs the same `haseen agent account add`.

Nits fixed: `haseen agent order` writes through `replace_user_file`
(atomic). `haseen agent instructions` keeps a `~/.agents/AGENTS.md` that links
to nothing and links no agent to it, runs an `EDITOR` with arguments
(`code --wait`), says nothing was linked under `--dry-run`, and links crush's
`~/.config/AGENTS.md` only when `~/.config/crush` exists; the star honours
Omarchy's older `~/.config/omarchy/defaults/agent`, as `omarchy-default-agent`
does. Not changed: the Arabic "Plugin" stays إضافة, the word the whole
catalog already uses for plugins (`share/haseen/i18n/ar/shell.json`, the
plugin-delete strings); `haseen setup default agent`'s read-and-rewrite of
`60-haseen-defaults` predates this plan (150 runs lost nothing in review);
Enter starting an agent with `omarchy-agent`'s own flags is Omarchy's
behaviour.
