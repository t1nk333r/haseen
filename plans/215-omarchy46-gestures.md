# Plan 215: Omarchy 4.6's touchpad gestures, off until asked

## Status

- **Priority**: P3
- **Effort**: S
- **Risk**: LOW. Nothing changes until the owner turns the set on: the new
  `defaultGestures` setting defaults to false, and with it false
  `haseen gestures apply` writes the same file as before (the existing
  `tests/test-gestures.sh` checks still compare the default rendering byte for
  byte). `share/haseen/lib/gestures.sh` is covered by one test file, so the
  affected selection stays small.
- **Depends on**: 048 (haseen.gestures), 105 (the SUPER + GRAVE console),
  109 (interface languages), 204 (Omarchy 4.6's commands)
- **Category**: desktop, Hyprland, shell
- **Planned at**: 2026-12-02, owner decisions (below)
- **State**: DONE 2026-12-02 (branch `omarchy46/gestures`; test counts under
  Evidence)

## Decision (owner, 2026-12-01 and 2026-12-02)

The owner wrote "Omarchy 4.6" and read a survey of v4.6.0-rc2. Asked "Which
parts of Omarchy 4.6 should haseen take on?", the owner chose "Compatibility
(Recommended)", "Desktop features" and "Agents / local models". Asked "Start
now from rc2, or wait for 4.6.0 final?", the owner chose "Start now on rc2
(Recommended)". After the wave 1 audit, on 2026-12-02, the owner wrote "go
until you finish everything".

This plan is part of **"Desktop features"**: the release-notes item
"Touchpad gestures on by default: Three- and four-finger gestures are now on
for switching workspaces, the agent console, the Omarchy menu, moving a
window, and fullscreen; the update leaves custom gestures alone, or set
`omarchy_default_gestures = false` in `~/.config/hypr/hyprland.lua` to turn
them off." (`v4.6.0-rc2.md:60` in the survey's directory).

Standing decisions kept:
- A new optional behaviour is off unless the owner approved it (CLAUDE.md,
  "Never ship optional plugins by default"). haseen.gestures itself is
  approved on (CLAUDE.md:51, the bar list, plan 048); Omarchy's new default
  set is not, so it ships off.
- Never edit the user's files after seeding them (CLAUDE.md, ground rules).

## Problem

Omarchy 4.6 registers seven gestures from `default/hypr/gestures.lua@v4.6.0-rc2`
(lines 11-21), loaded by `default/hypr/omarchy.lua@v4.6.0-rc2:22-24` unless the
user's `hyprland.lua` sets `omarchy_default_gestures = false` above the
require (`config/hypr/hyprland.lua@v4.6.0-rc2:13-17`):

| Gesture | Omarchy 4.6 | Line |
| --- | --- | --- |
| 3 left / right | `hl.dsp.focus({ workspace = "r-1" / "r+1" })` | 11-12 |
| 3 up | `action = "special", workspace_name = "qconsole"` (the AI console) | 15 |
| 3 down | `hl.dsp.global("omarchy:menu.root")` | 16 |
| 4 left / right | `hl.dsp.window.move({ workspace = "r-1" / "r+1" })` | 19-20 |
| 4 down | `action = "fullscreen"` | 21 |

Hyprland refuses a second gesture on the same fingers and direction
(`default/hypr/gestures.lua@v4.6.0-rc2:3-5`), so Omarchy's migration
`migrations/1793179949.sh@v4.6.0-rc2` turns the set off for anyone whose
`~/.config/hypr` already calls `hl.gesture` (line 11), by inserting
`omarchy_default_gestures = false` into their `hyprland.lua` with
`sed -i` (line 18).

haseen had none of this. haseen.gestures (plan 048) renders a mapping from
its manifest defaults and `shell.json` into
`$XDG_STATE_HOME/haseen/toggles/hypr/gestures.lua`, which
`default/hypr/init.lua:268-287` loads after haseen's defaults and before the
user's files. Its defaults are three fingers sideways for workspaces and four
fingers in every direction for resizing (`manifest.json`, `g3Left`…`g4Down`).
It had no action for the console or for taking a window to the next
workspace (`GESTURES_JQ_VALID` in `share/haseen/lib/gestures.sh`).

`omarchy-device-touchpad`, the other touchpad command the brief names, is
already answered: `share/haseen/omarchy/commands.tsv:157` shims it to
`haseen-hardware-touchpad` (plan 204), so it is neither pass-through nor
refused and this plan leaves that row alone.

## Change

**One setting, one renderer.** Omarchy's set is haseen.gestures'
`defaultGestures` setting (`manifest.json`, boolean, default false), so the
existing renderer, the panel and `haseen gestures apply` all see it, and
there is still one writer of `gestures.lua`.

- `share/haseen/lib/gestures.sh`:
  - two new actions: `console` toggles the SUPER + GRAVE console through
    `haseen.console.toggle()` (`default/hypr/qconsole.lua:329`, the same
    function `binds.lua:304` binds), guarded so the file still loads on its
    own; `send_window` dispatches `hl.dsp.window.move({ workspace = "r-1" })`
    on a left, up or pinch-in half and `"r+1"` on the others, as Omarchy's
    lines 19-20 do. Both fire once per swipe through the existing
    `haseen_gesture_once` latch, as the `menu` action already did. A
    `send_window` axis never collapses into the combined direction, which has
    no sign.
  - `GESTURES_OMARCHY46`: the set in haseen's actions. 3 sideways
    `workspace`, 3 up `console`, 3 down `menu` (haseen's menu, the role of
    `omarchy:menu.root`), 4 sideways `send_window`, 4 down `fullscreen`.
  - `gestures_omarchy46`, called from `gestures_settings` while
    `defaultGestures` is true: every `g*` slot the user's `shell.json` does
    not set to a valid action takes the set's action, or `none` where the
    set has none (4 up, the pinches). A slot the user set keeps it, even
    when it is `none`.
  - `gestures_custom`: the first file under `~/.config/hypr` (recursively,
    `*.lua`) with a line calling `hl.gesture`, Omarchy's migration's own test
    (`GESTURES_CUSTOM_RE`, after line 11). While one exists the set stays out
    entirely, a warning names the file, and the rendered file says why
    (`defaultGesturesHeld`). The user's files are only read.
  - `gestures_save`: the `--set` transaction moved out of
    `bin/haseen-gestures-apply` unchanged, so the toggle reuses it.
- `bin/haseen-toggle-default-gestures` (`haseen toggle default-gestures
  [on|off|toggle|status] [--dry-run]`): saves `defaultGestures` and applies,
  reloading Hyprland only when the file changed.
- haseen.gestures' panel shows the mapping the renderer writes:
  `Model.effective` lays `OMARCHY_46` over the settings for the slots
  `Config.pluginEntry(id).settings` (the user's `shell.json` alone) leaves
  open. One switch, "Omarchy's gestures", in the panel that is already opened
  on demand, is the same setting as the toggle; it is the one new element and
  it lives where the gestures it changes are shown. The two new actions are
  offered in every gesture control, with Arabic strings.
- Docs: `docs/architecture.md` (flags paragraph), `handoff.md`, and the
  end-user skill's gestures lines (`share/haseen/agents/skills/haseen/SKILL.md`).

Limits, kept: the panel cannot see the user's `~/.config/hypr`, so while a
user gesture holds the set out it still shows the set (the rendered file and
`haseen gestures apply` say why). `haseen import omarchy` judges a 3-finger-up
gesture against the manifest's `g3Up` (`bin/haseen-import-omarchy:236-241`),
not the set; any gesture it imports holds the set out at the next apply.

## Rejected options

- **On by default, as 4.6 does.** Not approved; the standing rule keeps a new
  behaviour off. haseen.gestures' own defaults stay as they are.
- **A second toggle file (`toggles/hypr/default-gestures.lua`).** It would
  register gestures beside `gestures.lua` on the same directions, and
  Hyprland keeps the first and refuses the second. One renderer decides.
- **Writing `omarchy_default_gestures = false` or anything else into the
  user's `hyprland.lua`, as Omarchy's migration does.** The ground rule
  forbids editing user files; the check is read-only and runs on every apply
  instead. Honouring Omarchy's flag was rejected too: it lives in the user's
  file, which loads after haseen's toggles, so it cannot gate them.
- **Checking for user gestures inside Hyprland on every reload** (an
  `io.popen` grep from the rendered Lua). That reads the user's tree on every
  reload and needs the file to carry two mappings. The render-time check runs
  on every panel change, toggle and hardware-quirk apply; a gesture the user
  adds later needs one `haseen gestures apply`, which the skill says.
- **Omarchy's unanimated workspace switch** (`hl.dsp.focus` with `r±1` on each
  half). haseen's `workspace` action is Hyprland's native swipe, which follows
  the fingers and honours the panel's reach and swipe-forever settings; a
  second, different workspace switch would make those settings lie.
- **Plain Lua functions as gesture actions** (Omarchy's form). The renderer's
  table form (`start`/`update`/`finish`) is what haseen already ships and
  `Hyprland --verify-config` accepts; one form is enough.
- **Two tokens for the window move (previous and next).** One `send_window`
  token whose direction is the half it sits on keeps the panel's per-axis
  control: picking it for "Swipe ← →" does the natural thing.
- **"Keep the touchpad live while typing in games"** (#20938,
  `default/hypr/apps/games.lua@v4.6.0-rc2:13-40`). It needs Omarchy's `game`
  window tag, which haseen does not have (no `+game` rule under
  `share/haseen/default/`); haseen's games are plan 062's game context, whose
  code is outside this plan's paths. Left for a plan that owns the game
  context.

## Owner steps

- Nothing changes on IO or luna until the set is turned on. To try it:
  `haseen toggle default-gestures on`, or the "Omarchy's gestures" switch in
  the gestures panel. `haseen gestures apply --print` shows what Hyprland
  loads. `haseen toggle default-gestures off` returns to haseen's defaults.
- A real swipe of each gesture on IO's touchpad (three up opens the console,
  down the menu, four sideways carries the focused window) is an owner check;
  the tests fire each action under a stub `hl` and run
  `Hyprland --verify-config`, not a touchpad.

## Evidence

- `default/hypr/gestures.lua@v4.6.0-rc2` lines 11-21, read with
  `git show v4.6.0-rc2:default/hypr/gestures.lua` in the read-only clone
 ; `default/hypr/omarchy.lua@v4.6.0-rc2:22-24`;
  `migrations/1793179949.sh@v4.6.0-rc2:9-18`;
  `bin/omarchy-device-touchpad@v4.6.0-rc2` (`exec omarchy-toggle-input-device
  touchpad`).
- `tests/test-gestures.sh`: the set's six registrations and nothing else; a
  user's slot (including `none`) kept; `send_window` halves never collapsed;
  the set off while gestures are off; a four-finger drag under the set; a
  commented `hl.gesture` ignored, a real one in `conf.d/input.lua` naming the
  file, holding the set out and leaving the user's files byte-identical;
  `luac -p` on four renderings; each gesture of the set fired under a stub
  `hl` (console once, `haseen menu` once, `r-1`, `r+1`, the native
  `workspace` and `fullscreen`); `Hyprland --verify-config` accepting the set;
  the toggle's status, help, dry run (pure, writes nothing), on, no-op, bare
  toggle off and refusal; `Model.js`'s table equal to `GESTURES_OMARCHY46`;
  and the panel in the real engine showing the set for open slots and the
  user's pick for the rest.
- Commands run (2026-12-02): `tests/run.sh tests/test-gestures.sh` 203/203;
  `tests/run.sh --affected origin/main` (67 files, widened by the plugin
  manifest and the Arabic catalogue) 6144/6148, its failures three aborts on
  the worktree's long socket path (test-media, test-menu-back, test-wooting)
  and one engine-timing check in test-omarr; those four files 474/474 from a
  short bind mount. `tools/lint.sh` lint OK, `tools/check-docs.sh` OK,
  gitleaks and the privacy patterns on the branch range clean.

## Review

Claude Sonnet 5.5 approved the first head of pull request #171. Its two
should-fix items and two nits are taken:

- **The custom-gesture check missed valid Lua.** Omarchy's migration rule
  (a line starting `hl.gesture(`) missed `hl.gesture{…}`, a call after
  `then`/`do`/`;`, `local g = hl.gesture` and `hl["gesture"](…)`; with the
  set on, each would have rendered beside the user's gesture and Hyprland
  would flag the duplicate. `GESTURES_CUSTOM_RE` now matches any
  non-comment line that names `hl.gesture` or indexes `hl["gesture"]`
  (`grep -P`); a false positive only keeps the optional set out
  (`tests/test-gestures.sh`, "a gesture registered as form 1" to "form 5").
- **Status said "on" while the set was held out.** `haseen toggle
  default-gestures status` now prints `on (held out by <file>)`. The panel
  still shows the set in that case; it cannot read `~/.config/hypr`, and the
  rendered file and the apply warning say why.
- **The console gesture built a closure per swipe**, each registered in
  `haseen.bind_expressions`. It is now built once, on the first swipe
  (`haseen_gesture_console`), since `qconsole.lua` may load after the
  gestures file.
- **NOTICE.md** gains a row for the adapted set.

