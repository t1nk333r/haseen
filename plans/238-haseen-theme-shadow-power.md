# Plan 238: The haseen theme's shadow power stays inside Hyprland's range

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. One theme value; Hyprland 0.57 already refused the old one, so
  the visible shadow does not change where it was refused.
- **Depends on**: none
- **Category**: themes
- **Planned at**: 2026-12-08, during the plugin upkeep batch (below)
- **State**: DONE 2026-12-08 (branch `theme/render-power`)

## Decision (owner, 2026-12-08)

The owner asked to "reaudit all of the plugins and do easy wins and QoL
changes". While running the affected tests for plans 227-229, three workers
reported the same two failures in `tests/test-theme-haseen.sh` on a clean
`main`, which made every PR's local test run look red. This is the easy win
behind them.

## Problem

`share/haseen/themes/haseen/hyprland.lua:97` sets
`decoration.shadow.render_power = 8`. Hyprland accepts 1 to 4 for that option.
Hyprland 0.57.2 (`pacman -Q hyprland`: `hyprland 0.57.2-12`) refuses the
value outright:

```
$ Hyprland --verify-config -c a.lua      # hl.config({ decoration = { shadow = { render_power = 8 } } })
a.lua:1: error setting 'decoration.shadow.render_power': value 8 is more than the maximum of 4
$ Hyprland --verify-config -c b.lua      # the same with render_power = 4
config ok
```

So on a machine with that Hyprland, the haseen theme (haseen's default) raises
a config error, and `tests/test-theme-haseen.sh:129` ("Hyprland accepts the
theme at 36 s a turn" and "at 10 s a turn") fails. CI's job does not have
`Hyprland` installed, so the check skips there (`test-theme-haseen.sh:121-132`),
which is why `main` stayed green.

## Change

`render_power = 4`, the highest value Hyprland accepts and the one the Lumon
theme already uses (`share/haseen/themes/lumon/hyprland.lua:25`, from
Omarchy's `themes/lumon/hyprland.lua:25` at `v4.6.0-rc2`). Older Hyprland
releases clamped 8 to 4 silently, so the shadow they drew is unchanged.

Rejected: dropping `render_power` (Hyprland's default is 3, a visible
change); keeping 8 and catching the error (the theme would still produce a
config error on every reload).

## Tests

- `tests/test-theme-haseen.sh`: 80/80 (78/80 before, the two
  "Hyprland accepts the theme" checks).
- `tests/run.sh --affected origin/main`: see the pull request.

## Owner steps

None. A `haseen update` brings the new value; the next theme set or Hyprland
reload applies it.
