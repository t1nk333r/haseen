# Plan 206: Local models in the agents panel, from Omarchy 4.6

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: LOW. Nothing new runs until the user picks a local model in "Add
  an agent". The panel's local lines appear only once the `omarchy-local-ai`
  engine has set a model up; no service, timer or migration is added, and no
  package is installed at login. `haseen setup default agent` gains one value,
  `local`.
- **Depends on**: 093 (Omarchy's commands, `omarchy-agent`), 204 (4.6's
  command rows), 205 (the agents panel and its `local:<model>` keys), 208
  (`omarchy-agent`'s 4.6 flags)
- **Category**: agents, Omarchy compatibility, shell
- **Planned at**: 2026-12-02, owner decision (below)
- **State**: DONE 2026-12-02 (branch `omarchy46/local-models`;
  `tests/test-agents-local.sh` 144/144, affected 8672/8676 before the last fix, see Tests; owner steps below)

## Decision (owner)

On 2026-12-01 the owner wrote "Omarchy 4.6" and read a survey of
v4.6.0-rc2. Asked "Which parts of Omarchy 4.6 should haseen take on?", the
owner chose **"Compatibility (Recommended)"**, **"Desktop features"** and
**"Agents / local models"**. Asked "Start now from rc2, or wait for 4.6.0
final?", the owner chose **"Start now on rc2 (Recommended)"**. For agents,
the owner then sent a screenshot of 4.6's agents panel with **"Maybe the
agents plugin"**. The screenshot shows a single list of agents
(subscriptions, pay as you go and local models) with a star for the default,
per-row controls, "Make something cool" (Theme, Plugin, App, Game), and an
"Add an agent" picker in three sections: use a subscription, use pay as you
go, use a local model. Its local lines are Qwen, Nemotron and GLM entries
with tokens per second, memory and context, downloading, loading and
stopped states, and play, pause and terminal buttons.

On 2026-12-02, after the wave 1 audit, the owner wrote **"go until you
finish everything"**, which covers the rest of the 4.6 work the owner chose.
Plan 205 left local models to this plan.

## What Omarchy 4.6 has (`v4.6.0-rc2`, read-only clone)

- **The engine is a separate package.** "The work happens in the
  `omarchy-local-ai` package" (`docs/local-models.md@v4.6.0-rc2:3`), MIT,
  from omacom/omarchy-local-ai. Its PKGBUILD in omarchy-pkgs
  (`pkgbuilds/omarchy-local-ai/PKGBUILD`, 0.20.2-1) depends only on
  `python` and `systemd`, with `podman` and `crun` as optdepends, so it
  pulls neither `omarchy` nor `omarchy-settings`. Omarchy installs it on
  every machine (`install/omarchy-base.packages@v4.6.0-rc2:110`,
  `migrations/1793563475.sh`), with `podman` and `crun` (`:131`, `:20`).
- **The contract** (`docs/local-models.md@v4.6.0-rc2:17-26`): the engine
  writes `status.json` and `list.json` under
  `~/.local/state/omarchy/agent-local/`, atomically. `status.json` is
  `{models: {<recipe>: {...}}, last, ...}`, each model with a `unit`
  (`active`, `activating`, `inactive`, `failed`, `deactivating`,
  `removing`; the service also accepts `installing`,
  `shell/plugins/local-models/Models.qml@v4.6.0-rc2:20`), `fits`, `error`,
  `vendor` and `update`. `list.json` gives each recipe's `available`,
  `installed`, `best`, `memory_gib`, `context` and `decode_tok_s` (`:22`).
  The panel acts only through `omarchy-models` (`:26`).
- **`bin/omarchy-models@v4.6.0-rc2`** runs `omarchy-local-ai "$@"` (`:27`).
  `use` first installs `podman` and `crun`, plus
  `nvidia-container-toolkit` where `omarchy-hw-nvidia` finds a GPU
  (`:29-34`): with `pkexec` for `use --detach` (`:35-51`), else
  `omarchy-pkg-add` (`:53`). `share` sets up `sshd` first (`:61-67`).
  `use` and `remove` rewrite the launchers (`:72-76`).
- **The service** (`shell/plugins/local-models/Models.qml@v4.6.0-rc2`, 446
  lines): FileViews on `status.json`, `list.json`, `network.json` and
  `clients.json`, kept at the last whole copy (`parseLocalModel`, `:299`);
  the panel's setups (`setUp`, `:199`); a notification when a coding model
  is ready (`notifyModelReady`, `:374`); launchers (`syncLaunchers`,
  `:370`); memory on request (`readMemory`, `:388`); the free memory from
  `/proc/meminfo` (`parseFreeMemory`, `:425`); a `refresh` at shell start
  (`:445`).
- **The panel's local parts** (`shell/plugins/agents/Panel.qml@v4.6.0-rc2`):
  a line per coding model set up here, plus paired machines' models
  (`buildLocalModelLines`, `:519`); each line's state (`localMeter`,
  `:729-753`: removing, a failure with its error and logs, too big to start,
  installing Podman, the download with its speed, loading, stopping); the
  local offers, best first (`sortLocalOffers`, `:614`) and dimmed when the
  free memory cannot start them (`memoryShort`, `:623`); the star's pin
  (`selectLocalDefault`, `:903`; `localDefaultTarget`, `:920-925`).
  `README.md@v4.6.0-rc2:43-61` describes the lines (play or pause, the
  terminal once it runs, update, delete after asking, the error opening the
  logs) and `:69-70` the pin.
- **`bin/omarchy-agent@v4.6.0-rc2`**: `--local-model` (`:37-40`); a default
  of `local` opens Pi on the pinned model or the last one (`:103-120`); a
  stopped model is started first with `omarchy-models-warmup` (`:343-358`);
  Pi gets the model through `omarchy-models overlay pi` (`:361-370`).
  `docs/local-models.md@v4.6.0-rc2:12` names `--local` too, which rc2's
  parser lacks.
- **`bin/omarchy-default-agent@v4.6.0-rc2:24-31`** pins a model in
  `~/.config/omarchy/defaults/local-model`.

Is the engine in Omarchy's stable repo yet? On this laptop, whose
`[omarchy]` is `https://pkgs.omarchy.org/stable/$arch` (265 packages,
`pacman -Sl omarchy | wc -l`), `pacman -Si omarchy-local-ai` prints
`error: package 'omarchy-local-ai' was not found`, while `pacman -Si herdr`
finds `omarchy` 0.9.5-1. omarchy-pkgs publishes to `edge` first and reaches
`stable` by promotion (`README.md:6, 135-136`); its
`pkgbuilds/omarchy-local-ai/.omarchy/package.json` sets no fast ring. So
haseen must handle an `[omarchy]` without it.

## What changed

- **`share/haseen/lib/agents.sh`** (`:192` on) reads the engine's two files
  and nothing else:
  - `agents_local_status` keeps `status.json` only when it is whole, by
    Models.qml's test (an object of models keyed by their recipe, each in an
    engine state); otherwise it is no model.
  - `agents_local_rows_json` gives a line per coding model set up here, in
    any state, keyed `local:<recipe>`, with "42 GiB memory · 24 tok/s · 256K
    context" as its detail. Image, video and music models get none, and a
    recipe outside Omarchy's `^[a-z0-9][a-z0-9._-]*$`
    (`bin/omarchy-models-launchers@v4.6.0-rc2:161`) gets none either.
    `agents_list_json` appends them after the catalogue's agents, so the
    saved order places them like any line (plan 205's ranking is unchanged).
  - `agents_local_offer_json` is "Use a local model": the recommended model
    first, then every coding model that is available here and not set up,
    each `short` when it needs more memory than is free (MemAvailable plus
    GPUReclaim, read through `sysroot_path`). Without the engine it offers
    one line, "the best model for this computer", when a binary repo
    carries the engine, and one line that says why, which cannot be chosen,
    when none does.
  - `agents_local_target` is the model a default of `local` opens: the pin
    while it is still set up, else the engine's `last`.
- **`haseen agent add local[:recipe]`** installs `omarchy-local-ai` when it
  is missing, through `pkg_source` and `pkg_install`/`pkg_install_aur` in
  haseen's package order, and refuses when only the AUR has it. The guard
  checks its closure for `omarchy` and `omarchy-settings`. It then runs
  `omarchy-models use --detach <recipe>`, so closing the floating terminal
  does not stop the download, and the panel shows the download.
  `local` alone resolves the engine's `best` from `list.json` (a fresh
  engine writes it on `refresh`). With no default yet, local models become
  it.
- **`haseen agent default local:<recipe>`** makes `local` the default and
  pins that model in `$HASEEN_USER_STATE/agents/local-model`; `local` alone
  drops the pin. A model not set up here is refused. `bin/haseen-setup-default`
  accepts `local` as an agent value, without the "not installed yet"
  warning.
- **`haseen agent start local:<recipe>`** runs `omarchy-agent
  --local-model <recipe>`, and `local` alone `--local`.
- **`haseen agent local`** (new) lists the models and their state (`--json`:
  the whole status). Its `start`, `stop`, `update`, `remove` and `logs` are
  the panel's buttons, each through `omarchy-models`, as Omarchy's panel
  does (`update --detach`; `remove` asks first, `--yes` does not; `logs`
  then `dismiss`, so the error leaves the line). A model not set up here is
  refused.
- **`share/haseen/omarchy/bin/omarchy-models`** is now haseen's own answer
  (a `port` row): it runs `omarchy-local-ai` with the same arguments.
  `use` installs `podman`, `crun` and, with an NVIDIA GPU (`hw_probe_nvidia`),
  `nvidia-container-toolkit` through `pkg_install` when they are missing.
  Read-only commands run under `--dry-run`, and the rest print the engine
  call.
- **`omarchy-models-warmup`** is ported (`port` row): it starts a stopped
  model, waits for one already loading by checking the engine's status
  every 2 s, and says why one failed.
- **`omarchy-agent`** takes `--local-model <recipe>` and `--local`, and a
  default of `local` (`share/haseen/omarchy/bin/omarchy-agent:153-163`). A
  stopped model is warmed up in the agent's own terminal, and a launch from
  outside one runs itself again inside one (`:302-314`). Pi gets
  `--extension`, `--provider` and `--model` from `omarchy-models overlay pi`
  (`:315-323`).
- **`omarchy-agent-make --local-model`** and `haseen agent make
  --local-model` map across (plan 208 refused it until this plan).
- **`omarchy-models-launchers`** still runs Omarchy's own copy where Omarchy
  is installed. Its refusal now says haseen writes no launcher per model.
- **`commands.tsv`**: `omarchy-models` and `omarchy-models-warmup` become
  `port` rows. 4.6 now has 48 pass-through rows, not 50.
- **The panel** (`haseen.agents` 1.4.0):
  - It follows `status.json` with a FileView (`watchChanges`) while it is
    open, and keeps the last whole copy (`Agents.localStatus`). The file is
    watched, never polled. A change in which coding models are set up lists
    again. A state change only redraws.
  - Each local line shows its download (percent, speed and a 2 px bar), or
    "Loading", "Stopping", "Updating", "Removing", "Installing Podman", or
    the error in the urgent colour. Clicking the error opens the logs.
  - A stopped model's name is muted.
  - Play or pause shows at all times, as in the screenshot. While the
    cursor is on the line, it also shows update (when the catalogue has a
    newer one), remove, the star and, once the model runs, the terminal
    (Pi on it).
  - Play, pause and update run `haseen agent local` through `Apps.launch`,
    so they carry on if the panel closes. The line says "Loading" from the
    press until the engine answers. Remove and logs open the floating
    terminal.
  - "Add an agent" gains "Use a local model": the recommended model is
    marked when there are others, a model too big for the free memory is
    dimmed and says what it needs, and the unavailable line gives its
    reason. Its subtitle is "Subscription, pay as you go, or local".
  - The panel still has four Processes, and Agents.js holds the logic.
- i18n: 11 new strings, with Arabic, in `share/haseen/i18n/{en,ar}/shell.json`.

## Rejected options

- **A service (Omarchy's `local-models` plugin).** It exists so that setups
  started from the panel continue while it is closed, and for the "ready to
  code" notification and the launchers. Here setups run in the engine's
  background unit (`use --detach`), started from the floating terminal. The
  panel needs the state only while it is open. A new always-on service
  would also need the owner's approval (CLAUDE.md).
- **`pkexec` for a setup with no terminal** (`bin/omarchy-models@v4.6.0-rc2:35-51`).
  The panel sets models up in the floating terminal, where `pkg_install`'s
  sudo asks. `omarchy-models use` with no terminal and packages missing is
  refused with how to do it.
- **Installing the engine on every machine**, as Omarchy's base packages do.
  It is installed only when a local model is picked, so the local section
  stays off until asked.
- **A launcher per model** (`omarchy-models-launchers`). It writes desktop
  entries and icons into `~/.local/share` after every setup. That clutters
  the launcher, and a model already opens from its line or with
  `omarchy-agent --local-model`.
- **A timed progress bar for loading and stopping.** Omarchy animates it
  against the last load's duration, which needs a clock ticking while the
  panel is open. The line says "Loading" instead, and only the download,
  whose bytes the engine writes, has a bar.
- **Tailnet sharing and pairing in the panel** (`share`, `network`, `pair`,
  the network block). They need the SSH server and Tailscale with MagicDNS
  and HTTPS certificates, and they open the machine's models to the
  tailnet: not something the owner asked for. `omarchy-models share` still
  reaches the engine and refuses while `sshd` is not running, naming `haseen
  setup sshd`. No tailnet address is in the repo.
- **The DGX Spark link offer.** It needs a second Spark cabled to this one.
  `omarchy-models link` still reaches the engine.
- **Writing Omarchy's `~/.config/omarchy/defaults/local-model`.** It is a
  user config. haseen keeps its own pin in its state, as `haseen agent
  order` does.
- **Vendors' logos.** As in plan 205, the panel draws one Nerd Font glyph
  for local models (`Agents.GLYPHS.local`).
- **Refreshing the listing when the panel opens** (Omarchy's
  `refreshLocal`). The listing is the engine's to write. haseen asks for it
  only once, when `haseen agent add local` finds none.

## Tests

The hermetic wrapper from the batch brief, with `TMPDIR` and
`XDG_RUNTIME_DIR` under `~/.cache/haseen-wt/t/`.

| Run | Result |
|---|---|
| `tests/test-agents-local.sh` (new) | 144/144 |
| `tests/test-agents-panel.sh` | 199/199 |
| `tests/test-omarchy-46.sh` | 175/175 |
| `tests/test-widgets-c.sh` | 147/147 |
| `tests/test-omarchy-commands.sh` | 195/195 |
| `tests/run.sh --affected origin/main` (81 of 188 files) | 8672/8676. `test-media`, `test-menu-back` and `test-wooting` aborted on the worktree's long socket path and pass from a short bind mount (374/374). `test-omarchy-commands` found `omarchy-models` and `omarchy-models-warmup` still listed as `translate` in plan 204's inventory; those two rows now say `port`, and the file passes (195/195) |

`tests/test-agents-local.sh` checks:

- **Parsing.** `status.json` and `list.json` fixtures with the screenshot's
  states (active, activating, failed with its error, downloading, inactive)
  and an image model. Eight half-written or malformed files read as no
  model, and a recipe that may not go on a command line gets no line.
- **The list.** Lines, their details and the saved order.
- **The star.** Its dry run writes nothing. The pin, dropping it, a pin
  removed since, and refusals.
- **The picker's local block.** It is checked with no repo carrying the
  engine (the reason), `[omarchy]` carrying it (the best model), a fresh
  engine, and a full listing: best first, the shortfall, set-up,
  unavailable and non-coding recipes left out.
- **The setup's dry runs.** The engine from `[omarchy]`, never from the AUR.
  Podman and crun come from the official repos, and the NVIDIA toolkit with
  an NVIDIA PCI fixture. An engine whose closure brings `omarchy` in is
  refused under `--yes`. Then the real setup with a stub engine, `best`
  resolved, a fresh engine's refresh, and an existing default kept.
- **`omarchy-models`.** Without the engine, dry reads and changes. A setup
  with no terminal while Podman is missing, `share` without `sshd`, and no
  launcher.
- **`haseen agent local`.** Each button, remove asking, logs then dismiss,
  and refusals.
- **The warmup.** Running, stopped, dry, not set up, and waiting on one
  already loading.
- **`omarchy-agent`.** Pi required, the overlay, warmup first, the
  re-launch in a terminal, `--local`, the default with its pin, `--check`,
  a bad recipe, and an engine with no overlay. Also `haseen agent start
  local:` and `omarchy-agent-make --local-model`.
- **Agents.js under `qml`.** `localStatus`, `localKey`, every `localMeter`
  state, `localButtons`, `offers`' local block, `shortText`, the argv
  builders and `rate`.
- **The panel in Quickshell, offscreen.** The lines and their states, a
  rewrite of `status.json` followed (the download done, loading), a model
  set up meanwhile listed again, and the picker's local block. No QML
  warning.

Existing tests changed: `test-agents-panel.sh` (a local key not set up is
refused; `--local-model` is accepted; the picker's local block follows the
other two), `test-omarchy-46.sh` (48 pass-through rows; the own-link check
uses `omarchy-models-launchers`; `omarchy-agent-make --local-model` maps),
`test-widgets-c.sh` (`offers` has a `local` block). Plan 204's inventory
gives `omarchy-models` and `omarchy-models-warmup` their new kind, which
`test-omarchy-commands.sh` checks.

## Owner steps

Nothing changes until a local model is picked, so `haseen update` alone
shows only the picker's new block.

- Turning it on: open the agents panel, press +, and pick a model under
  "Use a local model"; or run `haseen agent add local` for the best model
  for the machine. The floating terminal asks for the password to install
  `omarchy-local-ai` (from `[omarchy]`), Podman and crun, and on an NVIDIA
  machine `nvidia-container-toolkit`, then hands the download to the
  engine.
- Until Omarchy promotes `omarchy-local-ai` to its stable repo, the block
  says it is unavailable and why (checked on this laptop on 2026-12-02).
  To try it sooner, install the package yourself (for example from
  Omarchy's `edge` repo), and the block lists the models that fit.
- Making a model the default: its star (`haseen agent default
  local:<recipe>`). SUPER + SHIFT + CTRL + A then opens Pi on it, which
  needs `pi` installed.
- Outside this plan's paths, and changed here: `bin/haseen-setup-default`
  (the `local` value), `share/haseen/i18n/`, two rows of plan 204's
  inventory, and the three older tests named above.
- Not done: `omarchy-default-agent local <model>` (Omarchy's way to pin)
  still prints its usage. haseen's pin is `haseen agent default
  local:<recipe>`; that command is outside this plan's paths.
