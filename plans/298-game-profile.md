# Plan 298: a better game profile in `haseen context game`

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: LOW. Every change game makes is recorded before it is made and
  put back on leaving, as plan 062 does for the look. The new default (the
  watcher on) enters game only for Steam and gamescope windows, never over a
  context picked by hand, and `haseen context auto-game off` stops it.
- **Depends on**: 062 (runtime contexts), 161 163 165 (default services and
  their migration)
- **Category**: shell, gaming
- **Planned at**: 2026-12-16, owner request ("This week" lane)
- **State**: DONE 2026-12-16 (`tests/test-context.sh` 151/151,
  `tests/test-indicators.sh` 52/52; the live game window is an owner check)

## Problem

Plan 062's game context holds notifications and the idle lock and turns
animations, blur and shadows off (`bin/haseen-context`, plan 062's table).
It did nothing for the frame pacing or the CPU, and it had to be turned on by
hand or by a watcher that was off by default and fired only on a focused
fullscreen window. haseen sets no `vrr` in any default file
(`grep -rn vrr share/haseen/default` finds nothing) and keeps
`allow_tearing = false` (`share/haseen/default/hypr/looknfeel.lua:31`). The
machines run Hyprland 0.57.2 with the Lua config only (`hyprctl version`).

## Decision (owner, 2026-12-16, approved as defaults for every machine)

1. **VRR while gaming.** Entering game sets `misc.vrr = 3` (adaptive sync
   only for a fullscreen window whose content type is game or video) and
   `cursor.no_break_fs_vrr = 2` live with `hyprctl eval`, and writes both into
   `toggles/hypr/context-game.lua` beside the look, so a reload during a game
   keeps them (`enter_game_hypr`, `bin/haseen-context:178`). `save_hypr`
   (`:154`) records both as Hyprland reports them
   (`hyprctl getoption misc:vrr -j` answers
   `{"option": "misc:vrr", "int": 3, "set": true }` on luna, whose
   `local.lua` sets 3), so leaving puts back exactly that, not 0
   (`leave_game_hypr`, `:188`). The user's files are never edited.
2. **Performance.** `enter_game_power` (`:219`) switches
   `powerprofilesctl` to `performance` and, where `scxctl get` says
   `running <sched> in <mode> mode`, `scxctl switch --sched <sched> --mode
   gaming`. Each is recorded (`power.profile`, `scx.sched`, `scx.mode`) only
   when game changed it, and `leave_game_power` (`:265`) puts it back. A
   missing tool is one line (`power profile: powerprofilesctl is not
   installed, skipped`); no scheduler running, or one started with its own
   arguments, is left as it is with a line saying so. A refusal is a warning,
   and the context still enters.
3. **Starts by itself.** haseen.indicators' service is now a default service
   (`share/haseen/default/shell.json`) and `gameClasses` defaults to
   `steam_app_\d+` and `gamescope` (its manifest). It listens to socket2's
   `openwindow` and `closewindow` (`Indicators.js` `gameEvent`, `:244`): a
   matching window opening runs `haseen context game --auto --class CLASS`,
   the last one closing runs `haseen context normal --auto`. At start it scans
   the open windows once (`scanGames`, `:223`). Nothing is polled. The list
   stays a setting (`haseen context auto-game set CLASS…`, `off`).
   Migration `1797370434-game-watcher-service.sh` appends the service to a
   user `shell.json` with its own `services` array (arrays replace), unless
   the user turned the watcher off (an empty `gameClasses`) or the plugin off.
4. **The manual override.** `haseen context game off` (new, with `game on`)
   or `normal` while a game runs writes `context/suppressed`: the classes of
   the games the watcher reported (`REC[games]`, a JSON array). `game --auto`
   for only those classes then answers "Staying in normal"; a class not in
   the list (the next game) enters and ends the override, and the last game
   closing (`normal --auto`) clears it. The list survives a shell restart,
   whose first scan names the same games.
5. **Tearing is not approved**: `allow_tearing` is left as it is, and a test
   checks the game override never names it.

An older record (a game entered before this plan, no VRR recorded) leaves
VRR alone and does not reload Hyprland (`REC[hypr.legacy]`).

## Rejected

- **Keeping plan 062's fullscreen-and-focused trigger.** The owner asked for
  a game window appearing and the last one closing; alt-tabbing out of a game
  no longer drops notifications back on.
- **Editing the user's `misc.vrr`, or writing VRR into a default file.**
  VRR is wanted only while gaming, and the user's own value must come back;
  the live record does both.
- **`allow_tearing` / `immediate` window rules.** Not approved.
- **Starting an scx scheduler when none runs.** Which one is the user's
  choice; game only changes the mode of the one they run.
- **Reading scx_loader over D-Bus (`busctl`).** `scxctl` is the tool the
  owner named, and its `get` line has the scheduler and the mode.
- **Restoring the power profile whatever it is on leaving.** Recording only
  what game changed leaves a profile the user picked during the game alone
  when game had nothing to undo.
- **Suppressing until the shell restarts, or by window address.** The
  classes say "this game"; addresses would let a game's second window (a
  launcher, then the game) enter again after a manual off.
- **Adding `powerprofilesctl`/`scxctl` to `tests/lib.sh`'s stubs.** Shared
  infrastructure, and widens every affected selection; the context tests stub
  both and the "missing" case uses a PATH without them.

## Verification

- `tests/run.sh tests/test-context.sh` (151): the VRR line live and in the
  override file; luna's `misc.vrr = 3` restored as 3, `0` as 0; the power
  profile and scx mode switched and restored, through normal and through game
  → present; nothing switched when they were already as game wants; no
  scheduler, or one with arguments, noted and left; an older record restores
  no VRR and does not reload; dry runs name every change and make none; no
  tearing; with `powerprofilesctl` and `scxctl` off PATH, a note each and a
  clean enter and leave; `game on|off`; the override (another window of a
  running game stays off, a shell restart's scan stays off, the next game
  enters, the last close clears it, a hand-picked game stays when the last
  game closes); `auto-game` on by default, `off` unlisting the service; the
  migration.
- `tests/run.sh tests/test-indicators.sh` (52): `isGameClass` matches whole;
  `scanGames` names each class once, or leaves with none; `gameEvent`
  enters on a game opening, ignores a repeat, other windows and other events,
  and leaves on the last close.

## Live apply

`haseen update` installs the tree and runs the migration; restart the shell
for the service. The first Steam game opened then enters game.
