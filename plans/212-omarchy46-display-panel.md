# Plan 212: The display panel's monitor map, from Omarchy 4.6

## Status

- **Priority**: P3
- **Effort**: M
- **Risk**: LOW-MEDIUM. Everything new on screen is in haseen.monitor-settings,
  which stays off by default (plan 098). The config side runs only for a
  monitor someone saved settings for with that panel or `haseen hardware
  monitor`; with no record nothing subscribes and nothing is applied. The
  record's format changes (keys by physical monitor, version 2); an older
  record is read in place and rewritten at the next change. `init.lua` and
  `monitor-workspaces.lua` change, so the affected selection widens to the
  Hyprland config's tests.
- **Depends on**: 098 (haseen.monitor-settings and `haseen hardware monitor`),
  105 (per-monitor workspaces and their monitor names), 204 (the rows for
  Omarchy 4.6's commands)
- **Category**: desktop, Hyprland, shell, Omarchy compatibility
- **Planned at**: 2026-12-02, owner decision (below)
- **State**: DONE 2026-12-02 (branch `omarchy46/display-panel`; test counts
  under Evidence)

## Decision (owner, 2026-12-01 and 2026-12-02)

The owner wrote "Omarchy 4.6" and read a survey of v4.6.0-rc2. Asked "Which
parts of Omarchy 4.6 should haseen take on?", the owner chose "Compatibility
(Recommended)", "Desktop features" and "Agents / local models". Asked "Start
now from rc2, or wait for 4.6.0 final?", the owner chose "Start now on rc2
(Recommended)". After the wave 1 audit, on 2026-12-02, the owner wrote "go
until you finish everything".

This plan is part of **"Desktop features"**: the release notes' "A rebuilt
display panel: The panel now shows one monitor at a time with its own
brightness, scale, resolution, and refresh rate, plus a map you can drag and
snap; settings are saved per physical monitor, not per port, and
`~/.config/hypr/monitors.lua` migrates automatically" (`v4.6.0-rc2.md:59` in
the survey's directory), with "Label 5120x2160 ultrawide modes 5K2K by
@JeppeBylov in #20026" (`:117`) and "Fix workspaces left stranded when their
monitor goes away by @omarchybot in #20185" (`:180`). Of its commands, the
rows plan 204 refused are mapped to haseen's answers.

Standing decisions kept: a new optional behaviour is off unless the owner has
approved it on (CLAUDE.md), and haseen never edits the user's files after
seeding them, so `~/.config/hypr/monitors.lua` is not migrated.

## What Omarchy 4.6 does (v4.6.0-rc2, c3bc97e5)

- **Per physical monitor.** `bin/omarchy-hyprland-monitor-persist@v4.6.0-rc2`
  keeps one line per monitor in `~/.local/state/omarchy/monitors/settings`
  (`:37`): mode, position, scale, transform, then the identity. The identity
  (`bin/omarchy-hyprland-monitor-identity@v4.6.0-rc2:21-23`) is the name
  per-monitor workspaces gave the connector, else the description (make,
  model and serial), else the connector. `default/hypr/monitor-settings.lua`
  applies the lines through `o.workspaces.identities()` while the config
  loads, "after hypr/monitors.lua, so a choice made in the panel wins over a
  rule written there" (`:11`), and again on `hyprland.start` and
  `monitor.added` (`:150-157`), skipping a monitor already running as saved.
  It also sets GDK_SCALE from the lowest scale (`:97-117`).
- **Neighbours follow a change of size.** `bin/omarchy-hyprland-monitor-layout
  --resized` (`:40-104`) keeps the changed monitor's corner, shifts every
  monitor right of it or below it by its growth, undoes shifts that pile two
  together, and orders the moves so no step overlaps; all positions go in one
  `hyprctl eval` (`:124`) and each is persisted (`:134`). Resolution, rotate
  and scaling call it (`bin/omarchy-hyprland-monitor-scaling@v4.6.0-rc2:100`).
- **The panel.** `shell/plugins/panels/monitor/Panel.qml@v4.6.0-rc2` shows one
  display (`selectedName`, `:38`), polls `omarchy-monitor-state` every 5 s
  while open (`:689-697`), and its map's drop
  (`shell/plugins/panels/monitor/Model.js@v4.6.0-rc2:215-269`) lands a monitor
  against a side of another, taking that one's start, centre or end within a
  snap distance, at the free spot nearest the drop, then normalizes the layout
  to 0x0. Resolutions (`:90`), labels with 5K2K (`:121-131`, 6169f05c8),
  refresh rates from 60 Hz (`:140`) and a specs line with pixel density
  (`:320`).
- **The stranded workspace.** 2dfb187fa changes `reclaim()` in
  `default/hypr/monitor-workspaces.lua` so a workspace with no monitor is
  moved to the focused one, and the monitor it left is settled only when there
  was one (`:368`).
- **The migration.** `bin/omarchy-hyprland-monitor-config-upgrade@v4.6.0-rc2`
  rewrites `~/.config/hypr/monitors.lua` (`:19`, `:139`) onto Omarchy's new
  template.

## What haseen had

- `bin/haseen-hardware-monitor` (plan 098) kept a monitor's settings keyed by
  `desc:<description>` when the description was unique, else by the connector
  (`git show 43ffde43:bin/haseen-hardware-monitor`, `:72-77`), and rendered
  `hl.monitor({ output = "desc:…" })` rules. An identical pair (no serial, or
  the same one) fell back to connectors, so a dock that renamed them swapped
  their settings.
- `haseen.monitor-settings` showed every monitor at once, snapped a dropped
  box's edges within 8 px and pushed it out of overlaps.
- `reclaim()` returned early for a workspace with no monitor (`git show
  43ffde43:share/haseen/default/hypr/monitor-workspaces.lua`, `:368`), the
  same bug 2dfb187fa fixed (proved below).
- Plan 204's identity port said haseen's per-monitor workspaces "keep no such
  names" (`git show 43ffde43:share/haseen/omarchy/bin/omarchy-hyprland-monitor-identity`,
  `:8`); they do, in `$XDG_STATE_HOME/haseen/monitor-workspaces`
  (`share/haseen/default/hypr/monitor-workspaces.lua:110-145`). Its rows for
  layout, persist, resolution and rotate refused, saying they write
  "Omarchy's monitors.lua" (`git show 43ffde43:share/haseen/omarchy/commands.tsv`,
  `:252-256`); in 4.6 they write a state file, not `monitors.lua`.

## What changed

- **Identities.** `bin/haseen-hardware-monitor:88-115` (`JQ_IDENTITIES`) names
  each monitor as `identities_of()` in
  `share/haseen/default/hypr/monitor-workspaces.lua:191` does: the name the
  state file gave the connector while it still describes that monitor, else
  the description, else the connector, with " #2" for the second of a pair
  in connector order. That " #2" stays with the same monitor across replugs
  only while per-monitor workspaces' state file records the pair; without it,
  an identical pair replugged on swapped connectors swaps settings, as in
  Omarchy. `M.identities()` (`:235`) exposes it to the config
  without assigning blocks or writing the state file, as 4.6's does
  (`default/hypr/monitor-workspaces.lua@v4.6.0-rc2:221`). `haseen hardware
  monitor identity OUTPUT` prints it.
- **The record.** `monitor-settings.json` is `{version: 2, monitors: {<identity>:
  {mode, position, scale, transform}}}`; `state_json()` (`:200`) reads a plan
  098 record by turning `desc:X` into `X` and keeping a connector key (the
  identity of a monitor with no description). A monitor turned off keeps a
  plain `hl.monitor({ output = …, disabled = true })` by its unique
  description or its connector (`off_rule`, `:214`), since Hyprland lists no
  disabled monitor to apply it to. `JQ_RENDER` (`:156`) writes
  `haseen.monitor_settings.load({ [identity] = {…} })` and checks every value
  again, since the record is a file a hand may edit and the toggle is Lua.
- **The config.** `share/haseen/default/hypr/monitor-settings.lua` is new,
  loaded after `monitor-workspaces` (`init.lua:264`). `M.load()` (`:109`)
  applies the saved settings to whatever connector each monitor is on and
  subscribes `hyprland.start` and `monitor.added` (`:117-123`), only when
  something is saved. Precedence stays haseen's: the toggle loads before
  hyprmod's file and the user's `monitors.lua`, so their rules still win at
  every load, and on arrival a monitor either file names is left to them
  (`user_names`, `:35`).
- **Neighbours.** `set` with a new mode, scale or rotation and no position
  runs Omarchy's `--resized` jq (`JQ_RESIZED`, `:117`) when the footprint
  changes beside other monitors, then `apply_layout` (`:373`) sends every
  position in one eval and records them. Every rule carries mode, position,
  scale and transform, since plan 098's comment says `hl.monitor()` replaces
  a rule and 4.6's says it updates one (`default/hypr/monitor-settings.lua@v4.6.0-rc2:85-86`);
  a whole rule means the same either way. `layout NAME=XxY…` and
  `layout --resized …` (`:417`) are the map's and Omarchy's entries. `--mode`
  takes only a listed mode, at its fastest rate without one (`advertised`,
  `:357`), and a scale is rounded up to one that fits (`clean_scale`, `:263`).
  `save` (`:526`) records without applying, for Omarchy's persist.
- **The panel** (`share/haseen/shell/plugins/haseen.monitor-settings/`): one
  monitor at a time, the focused one on open, picked from a row or by
  clicking it on the map; its brightness (the first backlight for the
  built-in panel, `ddc:<connector>` for an external one, from `haseen
  brightness list` once per open); its resolutions with 4.6's labels, 5K2K
  included; 4.6's refresh rates; scale, rotation and on/off; the map's drop is
  4.6's (`Model.dropDisplay`, 12 px snap on screen), sent as one `haseen
  hardware monitor layout`. No timer was added: it still reads on open, after
  a change and on Hyprland's monitor events (one 200 ms settle timer, as
  before).
- **The stranded workspace.** `reclaim()` (`monitor-workspaces.lua:375-387`)
  as 2dfb187fa.
- **Omarchy's commands** (`share/haseen/omarchy/commands.tsv`): identity and
  layout are shims to `haseen hardware monitor identity` and `layout`;
  persist, resolution and rotate are translations to `save` and `set`;
  config-upgrade stays refused.

## Rejected

- **Applying after the user's `monitors.lua`, as 4.6 does.** CLAUDE.md keeps
  the user's files in charge; haseen's toggles load before them
  (`init.lua:268-285`). 4.6's own escape hatch,
  `omarchy_monitor_panel_settings = false`, is not needed when the user's
  rule already wins.
- **Migrating `~/.config/hypr/monitors.lua`.** It is the user's file after
  seeding (CLAUDE.md); haseen keeps its own record and toggle instead, and
  `omarchy-hyprland-monitor-config-upgrade` stays refused.
- **Keeping `desc:` rules.** Hyprland handles hotplug for them natively, but
  `desc:` matches both monitors of an identical pair, which is the case
  per-physical-monitor keys exist for.
- **GDK_SCALE from the lowest scale.** `omarchy-hyprland-monitor-scaling` and
  the user's files own GDK_SCALE in haseen (plan 093); two writers would
  fight.
- **Routing `omarchy-hyprland-monitor-scaling` through the record.** Its row
  is a port from plan 093, not one plan 204 refused, and the brief limits
  this plan to those rows. It still keeps its per-connector toggle; moving it
  to the record is a follow-up.
- **The 5 s poll, the keyboard cursor, the text size row and the rotate
  menu.** The poll breaks the resource rules' spirit for no gain (Hyprland's
  events cover changes); haseen font owns the text size; rotation is a row.
- **A position-only rule for neighbours, as 4.6 sends.** Safe only if
  `hl.monitor()` merges a rule; plan 098's code says it replaces one
  (`git show 43ffde43:bin/haseen-hardware-monitor`, `:209`), so a whole rule
  is sent.

## Evidence

- The stranded-workspace bug, proved first: the scenario "a workspace left
  without a monitor comes back on its key" (adapted from Omarchy's test in
  2dfb187fa) failed on the unchanged `monitor-workspaces.lua`:
  `tests/test-omarchy45-workspaces.sh` 124/125, "lua: …fake.lua:45: Workspace
  has no monitor" from `reclaim` via `M.focus`. After the fix: 125/125.
- `tests/test-monitor-layout.sh` (new) 103/103: identities (a pair's "#2",
  the per-monitor workspaces name, a stale name ignored), the record by
  identity following a monitor from DP-1 to DP-7, a plan 098 record read and
  rewritten, an identical pair, a hand-edited record that cannot put code in
  the toggle, `layout` (one eval, dry run, refusals), `--resized` shrinking,
  growing and a quarter turn, modes and scale rounding, `save`, Omarchy's
  persist, resolution, rotate, layout and config-upgrade, the toggle loaded
  by the real `monitor-settings.lua` (a monitor on another connector, one
  plugged in later and once only, the user's rule left alone, an identical
  pair, a mirror), the map's drop and placing, 5K2K, refresh rates, the specs
  line, brightness, and the panel in the real Quickshell.
- `tests/test-monitor-settings.sh` 73/73 after its record and model checks
  moved to identities.

## Owner steps

- Nothing changes until the owner uses the panel or the command: the panel
  is off by default. To try it: `haseen plugin enable haseen.monitor-settings`
  (bar widget and panel), or `haseen hardware monitor list`.
- A record written before this plan keeps working: its toggle's `desc:` rules
  load as before until the next change rewrites the toggle by identity.
- After the merge on IO and luna: `haseen update`, then reload Hyprland. A
  monitor with saved settings keeps them on any dock port.

## Review

Claude Sonnet 5.5 approved the first head of pull request #166 with one
should-fix, now made: a user rule naming the connector in single quotes or
long brackets (`output = 'DP-1'`) was not recognised, so on a later plug-in
haseen's saved rule overrode it and `list` reported `userRule: false`. Both
`user_names` in `default/hypr/monitor-settings.lua` and `user_rule` in
`bin/haseen-hardware-monitor` now match `"name"`, `'name'` and `[[name]]`
(tests: "a connector the user's monitors.lua names in single quotes is left
to it too", "list: a single-quoted user rule is reported too"). Nits taken:
the reflow comment no longer claims no intermediate step overlaps (one
eval means none is shown; a 344-case fuzz found one transient overlap and no
final one), and the identical-pair limit is stated above. The NOTICE.md row
cites Omarchy's upstream paths in its upstream column, as every row does.
