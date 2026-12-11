# Plan 270: `auto` plays haseen's own transitions again on the GPU

## Status

- **Priority**: P2
- **Effort**: XS
- **Risk**: LOW. Only the effect that `transition: auto` picks changes, and
  only on a GPU scene graph. The software renderer, haseen's default, still
  gets Omarchy's wipe. A fixed setting is unchanged, and the CLI hand-over
  and the bounds are untouched.
- **Depends on**: 161 (the wallpaper transition), 223 (Omarchy's wipe as
  `auto`)
- **Category**: shell, themes
- **Planned at**: 2026-12-11, owner decision (below)
- **State**: DONE 2026-12-11 (`tests/test-bg-transition.sh` 154/155; the
  one failure is pre-existing, see Evidence)

## Decision (owner, 2026-12-11)

On luna the owner said: "the wallpaper transation is not the one we made".
The live shell's `background status` read
`{"state":"idle","effect":"omarchy",…,"durationMs":840,"last":"played"}`.
Plan 223 (2026-12-07) had made `auto` Omarchy's slanted wipe on every
renderer (`Transition.js` `pick`, `return s === "auto" ? "omarchy" : s`), in
place of plan 161's contagion and outline in turn.

Asked whether to change haseen's `auto` or only luna's setting, the owner
chose "Change haseen's auto (Recommended)": on a GPU scene graph `auto`
takes turns between contagion and outline again, and Omarchy's wipe stays
only on the software renderer, where those two would be a plain crossfade
(plan 161, "The shader, and the crossfade").

Asked in the same session, the owner also had luna's old drop-in
`~/.config/systemd/user/haseen-shell.service.d/10-gpu-renderer.conf`
(`Environment=QT_QUICK_BACKEND=rhi`, 399 bytes, 2026-10-29) restored from the
990. The CachyOS reinstall had dropped it, so luna's shell ran on the
software renderer (`shell.qml:2`, `DefaultEnv QT_QUICK_BACKEND = software`).
That is a machine step, not part of this change.

## What changed

- `share/haseen/shell/plugins/haseen.background/Transition.js`: `pick(value,
  previous, rand, software)`. `auto` is `omarchy` when `software` is true.
  Otherwise it is contagion or outline, alternating, with the first picked
  at random: plan 161's `pick`, as at 8526d97.
- `Transition.qml` `begin`: `software` is `Quickshell.env("QT_QUICK_BACKEND")
  === "software"`, the check that `Compat/DmsHost.qml:105`,
  `Compat/DmsDesktopWindow.qml:127` and `Compat/DmsServiceHost.qml:72`
  already make. `shell.qml`'s `DefaultEnv` sets the variable unless the user
  set it, so it names the renderer the shell runs on.
- `manifest.json`: the `transition` description.
- `docs/architecture.md` §7: `auto`'s meaning.
- `tests/test-bg-transition.sh`: `pick` on a GPU and on the software
  renderer, and a service run with `QT_QUICK_BACKEND=rhi` that picks
  contagion or outline.

## Rejected options

- **Only luna's `shell.json`** (`transition: "contagion"`): one effect every
  time, with no alternation. The owner chose the default.
- **Contagion and outline under `auto` on every renderer**, as plan 161
  had: on the software renderer they are a crossfade, and the reason plan
  223 gave for the wipe still holds there.
- **Reading `GraphicsInfo.api` in the service**: `Transition.qml` is a
  `Scope` with no window until a change begins, and `GraphicsInfo` reports
  `Unknown` without one. The effect has to be known before the covers open,
  because it sets `durationMs` and the easing.

## Evidence

- `tests/run.sh tests/test-bg-transition.sh`: 154/155 without a GL display.
  The one failure, "the committed .qsb matches transition.frag", is
  pre-existing and unrelated to this change. luna's CachyOS ships `qsb
  6.12.1` (`qt6-shadertools 6.12.1-1.1`), the check runs for any `6.12.x`,
  and that version's output differs byte for byte from the committed file.
  `transition.frag` and its `.qsb` are untouched here. CI has no qsb and
  skips the check.
