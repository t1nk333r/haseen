# Plan 273: the haseen theme gets Greek Noir's backgrounds

## Status

- **Priority**: P2
- **Effort**: XS
- **Risk**: LOW. Images are still never shipped; three more are fetched at a
  pinned commit and checked by size, type and sha256, like Omarchy's. Every
  Omarchy theme's URL, manifest and cache are unchanged. The migration only
  starts the detached fetch `haseen theme set` already starts, and only for a
  user on `haseen` with no background at all.
- **Depends on**: 020 (`haseen theme fetch`), 066 (`haseen`, the default
  theme), 106 (the Omarchy image pin)
- **Category**: themes
- **Planned at**: 2026-12-11, owner request (below)
- **State**: DONE 2026-12-11 (`tests/test-theme-haseen.sh` 96/96,
  `tests/test-themes2.sh` 235/235)

## Request (owner, 2026-12-11)

On luna, freshly installed, the owner said "haseen theme does not have
wallpapers" and ran:

```
~ ✗ haseen theme fetch
Error: 'haseen' is not an Omarchy stock theme; it has no images to fetch (put your own in ~/.config/haseen/backgrounds/haseen/)
```

Their own akane images were restored from the old disk into
`~/.config/haseen/backgrounds/haseen/` as a machine step, and then the owner
said "fix it in haseen repo". haseen's default theme should not start with no
background on every new install.

## Why it had none

- `share/haseen/themes/haseen/UPSTREAM.md` (plan 066): the backgrounds were
  not shipped because "the 'akane' images have no known licence".
- `haseen theme fetch` read only `omarchy-assets.txt` and built every URL as
  `https://raw.githubusercontent.com/omacom/omarchy/<pin>/themes/<name>/…`
  (`theme-lib.sh`, `theme_asset_base`), so a theme that is not Omarchy's had
  nothing to fetch and the command refused it.
- So `haseen theme set haseen`, which the theme layer runs for a new user,
  started no fetch (`theme_fetch_in_background` returns when
  `theme_assets_missing` finds no rows), and `current/background` was never
  linked.

## What changed

- **Source per theme.** `THEME_UPSTREAM_SOURCES` in `theme-lib.sh` maps a
  stock theme to `owner/repo commit`. `haseen` maps to
  `HANCORE-linux/omarchy-greek-noir-theme` at
  `50152bb8392fae480950e2dae33b10c91035dc56` (its `HEAD` on 2026-12-11, `gh
  api repos/HANCORE-linux/omarchy-greek-noir-theme/commits/HEAD`; the repo is
  MIT, `gh api repos/… --jq .license.spdx_id`). New helpers:
  `theme_asset_repo`, `theme_asset_commit`, `theme_asset_manifest`;
  `theme_asset_base NAME` now returns the theme's folder URL
  (`<host>/<commit>/themes/<name>` for Omarchy, `<host>/<commit>` for an
  upstream of its own, whose repository root is the theme).
  `theme_asset_names` lists both manifests, so `--all` includes `haseen`.
- **Manifest.** `share/haseen/layers/theme/upstream-assets.txt` holds the
  three rows, measured from the files at the pin:

  ```
  52e7fa1c…846a 1565673 haseen/backgrounds/BG1.png  (PNG 3840x2400)
  83fcd419…4c7f 1262459 haseen/backgrounds/BG2.jpg  (JPEG 4096x2905)
  fa3dd867…0740  115263 haseen/backgrounds/BG3.png  (PNG 3840x2160)
  ```

  The upstream tree (`gh api …/git/trees/HEAD?recursive=1`) has
  `backgrounds/{BG1.png,BG2.jpg,BG3.png,omarchy.png}` and a `preview.png`.
- **`bin/haseen-theme-fetch`** builds each URL from the theme's own base, names
  the theme's own commit in a hash mismatch, and its refusal reads "has no
  images to fetch: it is not an Omarchy stock theme or haseen's own".
- **Migration `1797012979-haseen-theme-backgrounds.sh`.** A user already on
  `haseen` (`theme_current_name`, so the old `greek-noir-akane` counts) with
  no candidate at all (`theme_backgrounds haseen` empty) gets
  `theme_fetch_in_background haseen`, which links the first image once it
  lands (`haseen-theme-fetch`, "The theme was set before its images
  existed"). New installs need nothing: the theme layer's `haseen theme set`
  starts the fetch. `HASEEN_THEME_FETCH=0` turns both off.
- Docs: `UPSTREAM.md`, `docs/architecture.md` (Backgrounds), `NOTICE.md`
  (Greek Noir's row: image hashes only), the end-user skill's `theming.md`.

## Rejected

- **Ship the akane images.** No known license (plan 066); that has not
  changed.
- **Ship Greek Noir's backgrounds.** haseen ships no artwork (plan 020,
  `docs/architecture.md` "Images are never shipped"): an MIT repository does
  not tell us who holds the rights to an image in it, the same reason
  Omarchy's are fetched. 2.9 MB more in the tree for every install, too.
- **Fetch `omarchy.png`.** It is Omarchy's logo; haseen's own theme should not
  show it. Left out of the manifest.
- **Fetch `preview.png`.** It is a screenshot of Greek Noir under Waybar, not
  haseen's desktop; the theme picker would show the wrong desktop.
- **Rows in `omarchy-assets.txt` with a fourth column for the source.** That
  file is generated from Omarchy's tree at its pin (its header says how), and
  the tests replace it with their own; a second manifest keeps each one
  checkable against one commit.
- **A migration that fetches for every `haseen` user.** A user with images of
  their own did not ask for a download; `haseen theme fetch haseen` and
  `haseen theme set haseen` still get them.

## Evidence

- `tests/test-theme-haseen.sh` 96/96 (80 before): the pin and manifest, the
  dry-run URL
  `https://raw.githubusercontent.com/HANCORE-linux/omarchy-greek-noir-theme/50152bb…/backgrounds/BG1.png`,
  three images, `--all` covering both sources, and the migration starting the
  fetch only for `haseen` with no background.
- `tests/test-themes2.sh` 235/235: a fetch of `haseen` from a `file://`
  mirror at `<mirror>/<commit>/backgrounds/`, intact bytes, no `themes/`
  folder in its URLs, a hash mismatch naming Greek Noir's commit, and every
  Omarchy assertion unchanged.
