# Plan 252: `haseen install list FILE`, and seven Flathub apps in the catalogue

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. A new subcommand nothing calls by default; layer manifests
  read exactly as before (the extra kinds stay rejected for them); the seven
  catalogue entries are offered, never installed by default.
- **Depends on**: 017 (catalogue, `haseen install`), 024 (`omarchy:`), 037
  (`PKG_DENY` and the closure guard), 185 (source order fixes)
- **Category**: packages, waydots fold (wave 1)
- **Planned at**: 2026-12-09, owner decision (below)
- **State**: DONE 2026-12-09 (branch `install-list`)

## Decision (owner, 2026-12-09)

> evaluate and take the best of the waydots and bake it inside haseen and
> tell me which is private not to be exposed and then we drop waydots for
> haseen

The coordinator's brief for this part: the owner's private overlay should
carry one `extras.txt` installed through haseen's own source order, instead
of waydots' `packages/*.txt` lists and its own installer. The list of
packages itself is private and stays in the overlay; only the mechanism comes
to haseen. The brief also names seven Flathub apps the owner uses, to be
offered in the catalogue.

## What changed

### `haseen install list FILE`

- `bin/haseen-install`: a `list FILE` subcommand (`install_list`,
  `bin/haseen-install:95`). FILE uses the layer manifest format
  (`share/haseen/lib/packages.sh:3-12`: plain `pkg`, `aur:pkg`,
  `omarchy:pkg`, `#` comments, blank lines) plus three prefixes:
  `flatpak:APP.ID`, `app:ID` (a catalogue id or package, as
  `haseen install app` resolves it) and `dev:LANG` (the development
  category, as `haseen install dev`).
- No source-order logic is duplicated. The package lines go through
  `pkg_install_manifest` (`packages.sh`), the function every layer uses, so
  `aur:` takes repo, Chaotic-AUR, `[omarchy]`, the AUR last
  (`pkg_install_aur`) and `omarchy:` comes from `[omarchy]` alone
  (`pkg_install_omarchy`), each with `pkg_guard_closure`. `flatpak:` lines
  go through `flatpak_install_app`, `app:` and `dev:` through
  `catalog_install` (`share/haseen/lib/catalog.sh`), the same calls
  `install flatpak|app|dev` make.
- Everything is checked before anything is installed: every line's syntax
  (each `manifest_entries` call reads the whole file), every `PKG_DENY` name
  among the package lines (`bin/haseen-install:102-104`; dying there, before
  `pkg_install_manifest`, where `pkg_refuse_denied` would only have stopped
  the run after earlier kinds installed), every `app:`/`dev:` name against
  the catalogue (`list_resolve`, `bin/haseen-install:77`), and flatpak's
  presence when the list has a Flathub app and does not install `flatpak`
  itself (`bin/haseen-install:116-124`). Errors name `FILE:LINE`.
- `--dry-run` prints the plan, `--yes` passes through to pacman, paru and
  flatpak (through `ASSUME_YES`, as every route does).

### `manifest_entries` (lib/packages.sh)

- New optional kinds: `MANIFEST_EXTRA_KINDS` (`packages.sh:38`), kind ->
  name regex, empty by default. Layers never set it, so a `flatpak:` line in
  a layer's `packages.txt` is still "unknown source prefix", as before; only
  `install_list` fills it (`bin/haseen-install:97`). Checked by
  `tests/test-install-list.sh` ("layer manifest: flatpak: refused").
- Errors now carry the line number (`FILE:N:`). Existing callers match on the
  message text only (`tests/test-core.sh:99` "invalid package name"), which
  is unchanged.
- An optional third argument `numbered` prints `LINE<TAB>NAME`, which
  `install_list` uses to name the line of a denied package or an unknown
  catalogue name.

### Catalogue (share/haseen/default/catalog.json)

Seven Flatpak entries, placed in their category's block after the closest
neighbour, icons from the same Nerd Font sets (nf-fa / nf-md) as the
neighbours:

| id | category | ref | icon |
|---|---|---|---|
| telegram | service | org.telegram.desktop | nf-fa-telegram U+F2C6 |
| gimp | media | org.gimp.GIMP | nf-linux-gimp U+F338 |
| inkscape | media | org.inkscape.Inkscape | nf-linux-inkscape U+F33B |
| packet | utility | io.github.nozwock.Packet | nf-md-share_variant U+F0497 |
| flatseal | utility | com.github.tchx84.Flatseal | nf-md-shield_lock U+F099D |
| impression | utility | io.gitlab.adhami3310.Impression | nf-md-usb_flash_drive U+F129E |
| gear-lever | utility | it.mijorus.gearlever | nf-md-package_variant U+F03D7 |

Packet went into utility, next to LocalSend (the other file-sharing app),
not mobile: Quick Share works with any nearby device, and the mobile block
holds phone tools.

Every id was checked on Flathub on 2026-12-09
(`curl -fsS https://flathub.org/api/v2/appstream/<id>`), for example:

```
com.github.tchx84.Flatseal	Flatseal	Manage Flatpak permissions
io.gitlab.adhami3310.Impression	Impression	Create bootable drives
it.mijorus.gearlever	Gear Lever	Manage AppImages
org.gimp.GIMP	GNU Image Manipulation Program	High-end image creation and manipulation
org.inkscape.Inkscape	Inkscape	Vector Graphics Editor
org.telegram.desktop	Telegram	New era of messaging
io.github.nozwock.Packet	Packet	Share files easily
```

The 30 Flatpak refs already in the catalogue were checked the same way and
all answered 200 (a made-up id answers 404), so `flathubVerified` moves from
2026-10-04 to 2026-12-09.

## Review round 1 (PR #214)

Approved, three nits. Two taken: a directory given as FILE is refused as
"manifest not readable" (`[[ -f && -r ]]` in `manifest_entries`) instead of
a bash read error, and an `app:`/`dev:` entry whose catalogue `when` guard
fails here (Cursor, LM Studio and Steam are x86_64 only) stops the run at
check time with its line number, before any other line is installed. The
third is the plan 037 design, unchanged: `PKG_OMARCHY_APPROVED` is keyed on
the package name, so a bare `flea`, `aur:flea` or `omarchy:flea` line gets the
same `--yes` acceptance as `app:flea` and `haseen install package flea`.

## Tests

- New `tests/test-install-list.sh` with `tests/fixtures/install-list/extras.txt`
  (one entry of each kind, comments, a blank line, a tab-indented line):
  routing per kind (repo pacman, Chaotic-AUR prebuilt, AUR build last,
  `[omarchy]` only, Flathub user install, a pacman and a Flathub catalogue
  app, a mise toolchain), `--yes` reaching pacman and flatpak, the deny
  guard for `omarchy`, `aur:omarchy-settings` and `omarchy:omarchy` (with the
  line, nothing planned), the closure guard under `--yes`, line-numbered
  errors for an unknown prefix, an empty prefix, a bad package name, an
  empty `aur:`, a bad Flatpak id, an unknown app, an unknown language and an
  app used as `dev:`; a missing file, an empty list, flatpak missing (only
  where the host has none, since the stub PATH keeps `/usr/bin`), a layer
  manifest still refusing `flatpak:`, and `--help`.
- Existing catalogue checks (`tests/test-catalog.sh`: unique ids, known
  sources, Flatpak id shape, required fields) cover the new entries; no test
  counts catalogue entries.

## Rejected

- Parsing the new prefixes only in `haseen-install`: it would need a second
  copy of the comment, whitespace and name rules, and the line numbers would
  differ from `manifest_entries`'. The opt-in table keeps one parser and
  leaves layers strict.
- Accepting the new prefixes in every manifest: a layer that lists
  `flatpak:` would have them silently ignored by `pkg_install_manifest`.
- Relying on `pkg_refuse_denied` alone for `omarchy` lines: it runs per
  kind inside `pkg_install_manifest`, so a denied `omarchy:` line would stop
  the run after the repo and `aur:` lines were installed.
- `app:` labels with spaces (`app:Fira Code`): manifest whitespace is
  stripped, so only ids and packages are accepted (`LIST_NAME_RE`,
  `bin/haseen-install:133`).
- Putting Packet in the mobile category: see above.
