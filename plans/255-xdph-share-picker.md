# Plan 255: Screen sharing asks with a previewing picker, restore token allowed

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. One seeded file, written only where the user has none; one
  `[omarchy]` package, skipped with a warning without that repo; one wrapper
  that falls back to the picker xdph already ships.
- **Depends on**: 037 (`omarchy:` manifest entries), 103 (the portals seed)
- **Category**: defaults (waydots fold)
- **Planned at**: 2026-12-09, owner decision (below)
- **State**: DONE 2026-12-09 (branch `xdph-share-picker`)

## Decision (owner, 2026-12-09)

The owner retires the private dotfiles repo ("waydots") for haseen:

> evaluate and take the best of the waydots and bake it inside haseen and
> tell me which is private not to be exposed and then we drop waydots for
> haseen

The coordinator then asked, through the ask dialog:

- Question: "Which of these new haseen defaults should I build?"
- Answer: the owner picked "mpv default config", "xdph share-picker",
  "y yazi cd-on-exit" and "MT7927 Wi-Fi quirk".

This plan is "xdph share-picker". The approved default: screen sharing asks
with a previewing picker, and the portal's restore token is allowed by
default. Line added to AGENTS.md's default list (owner, 2026-12-09, plan 255).

## What waydots did

`git --git-dir=~/.local/share/yadm/repo.git show haseen:.config/hypr/xdph.conf`:

```
screencopy {
    allow_token_by_default = true
    custom_picker_binary = hyprland-preview-share-picker
}
```

Nothing in it is private; it names no host, address or account.

## Evidence

- The package is only in Omarchy's repo. `pacman -Si hyprland-preview-share-picker`:
  `Repository : omarchy`, `Version : 0.3.1.r3.g90ee200-1`, `Licenses : MIT`,
  `Depends On : gtk4 gtk4-layer-shell xdg-desktop-portal-hyprland hyprland`.
- It installs one binary and a schema, no config or CSS
  (`pacman -Ql hyprland-preview-share-picker`): `/usr/bin/hyprland-preview-share-picker`,
  `/usr/share/hyprland-preview-share-picker/schema.json`. Its own optional
  config is `~/.config/hyprland-preview-share-picker/config.yaml` (string in
  the binary); it runs without one, so haseen seeds none.
- xdph's own picker ships with the portal: `pacman -Ql xdg-desktop-portal-hyprland`
  lists `/usr/bin/hyprland-share-picker`, and the desktop layer already
  installs `xdg-desktop-portal-hyprland` (`share/haseen/layers/desktop/packages.txt:6`).
- xdph 1.5.0 reads `~/.config/hypr/xdph.conf` and the keys
  `screencopy:allow_token_by_default` and `screencopy:custom_picker_binary`,
  and falls back to `hyprland-share-picker`; it passes `--allow-token` to the
  picker (`strings /usr/lib/xdg-desktop-portal-hyprland`: `/.config/hypr/xdph.conf`,
  `screencopy:allow_token_by_default`, `screencopy:custom_picker_binary`,
  `hyprland-share-picker`, `--allow-token`). The preview picker takes the same
  flag (`strings /usr/bin/hyprland-preview-share-picker`: `allow-token`,
  "Allow the restore token by default").
- The picker name is found on PATH, as waydots' bare name shows. The systemd
  user manager's PATH, which the portal service inherits, includes
  `/usr/local/bin` where `install.sh` links `haseen-*`
  (`systemctl --user show-environment`).
- `omarchy:` entries are installed only from `[omarchy]` and skipped with a
  warning otherwise (`share/haseen/lib/packages.sh:7-9`, `:417-425`).

## Change

- `share/haseen/layers/desktop/packages.txt`: `omarchy:hyprland-preview-share-picker`
  after `omarchy:omasnap`, in the same comment style.
- `share/haseen/default/hypr/xdph.conf`: `screencopy { allow_token_by_default = true;
  custom_picker_binary = haseen-share-picker }`.
- `share/haseen/seeds/70-portals.sh`: `seed_user_file` it to
  `$CONFIG/hypr/xdph.conf` (a new `# haseen:seed` line). `seed_user_file`
  (`share/haseen/lib/common.sh:436`) writes nothing where the file, or a
  dangling link, exists. The portals.conf early return stays after it, so a
  user's portals.conf does not stop the xdph seed.
- `bin/haseen-share-picker`: execs `hyprland-preview-share-picker` when it is
  on PATH, else `hyprland-share-picker`, with xdph's arguments and
  environment unchanged; neither found is an error on stderr (xdph reads the
  picker's stdout as the answer, so the wrapper prints nothing there).
  `--dry-run` and `--help` as every command.
- AGENTS.md: the owner-approval line.

## Rejected

- **Seed the picker line only when the binary exists at seed time.** The seed
  runs once and the file then belongs to the user: a machine seeded before
  `[omarchy]` was added would never get the preview picker, and one seeded
  with it would keep naming it after the package is removed, and sharing
  would fail with xdph's "Could not open the share picker". The wrapper
  decides each time sharing starts.
- **Name `hyprland-preview-share-picker` directly, as waydots did.** Breaks
  sharing on every machine without `[omarchy]`.
- **Install the picker from the AUR or Chaotic-AUR.** AGENTS.md: `omarchy:`
  packages come only from `[omarchy]`; this one is there and nowhere in the
  official repos.
- **Seed a `config.yaml` or CSS for the picker.** It runs without one, and a
  theme for it is a separate decision.

## Tests

`tests/test-seeds.sh` (covers now names `bin/haseen-share-picker`): the first
seed writes the shipped file; both keys sit in `screencopy`; a user's edited
file survives a re-seed; a dangling link is not written through; the wrapper
picks the preview picker when both are present, xdph's own when it is
missing, fails clearly with neither, passes `--allow-token` through, and its
dry run runs nothing. `tests/test-desktop.sh` and `tests/test-omasnap.sh`: the
exact `omarchy/...` pacman lines and skip warnings now end in
`hyprland-preview-share-picker`, and the fixtures' `omarchy.pkgs` list it.

Runs: `tests/test-seeds.sh` 129/129, `tests/test-desktop.sh` 245/245,
`tests/test-omasnap.sh` 262/262; affected selection in the PR body.
