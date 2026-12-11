# Plan 283: Nautilus and Sushi with the desktop layer, Quick Look on Space

## Status

- **Priority**: P3
- **Effort**: XS
- **Risk**: LOW. Two official-repo packages and a migration that only
  installs them. Nothing about handlers, binds or settings changes.
- **Depends on**: 003 (desktop layer), 037 (default handlers), 182
  (migrations carry new default packages to existing machines)
- **Category**: desktop, packages
- **Planned at**: 2026-12-12, owner decision (below)
- **State**: DONE 2026-12-12 (counts under Evidence)

## Decision (owner, 2026-12-12)

The owner asked "can we get quick look in nautiles". On luna, Nautilus was
installed by hand (`pacman -Qi nautilus`: "Install Reason: Explicitly
installed", "Required By: None"); haseen installed neither it nor Sushi.
They were told that Sushi, GNOME's previewer, is what gives Nautilus a
Space-bar preview, and that haseen did not ship Nautilus. When offered, they
answered "add it to the desktop layer".

## What changed

- `share/haseen/layers/desktop/packages.txt:34-40`: `nautilus` and `sushi`,
  both from the official repos (`pacman -Si`: `extra/nautilus 51.2-1`,
  `extra/sushi 51.2-1`; CachyOS rebuilds both in `cachyos-extra-v4`).
- `share/haseen/migrations/1797029826-nautilus-sushi.sh`: where the desktop
  layer was applied before, `pkg_install nautilus sushi`. `haseen update`
  "applies no layers" (`share/haseen/migrations/README.md:22`), so without
  this only new installs would get them. Installed packages are skipped; a
  machine without the desktop layer is left alone.
- `tests/test-desktop.sh:555-586`: the layer's pacman line carries
  ` papers nautilus sushi `; the migration plans both, only Sushi where
  Nautilus is installed, nothing where both are, and nothing without the
  desktop layer.
- `AGENTS.md`: the decision in the desktop-layer list.

Nothing else was needed:

- The previewer already floats, centered:
  `share/haseen/default/hypr/windowrules.lua:38` tags
  `org.gnome.NautilusPreviewer` `+floating-window` (ported from Omarchy).
- Sushi is started over D-Bus by Nautilus
  (`/usr/share/dbus-1/services/org.gnome.NautilusPreviewer.service`, owned
  by `sushi 51.2-1.1`), so it needs no GNOME session and no unit.
- yazi stays the folder handler:
  `share/haseen/default/applications/mimeapps.list:29`,
  `inode/directory=haseen-yazi.desktop`. Nautilus's own desktop file claims
  `inode/directory`, but the vendor `mimeapps.list` decides.

## Resources (docs/architecture.md §6)

Nautilus requires `localsearch` (its `Depends On` list), a file indexer. Its
autostart entry `/etc/xdg/autostart/localsearch-3.desktop` carries
`OnlyShowIn=GNOME;KDE;XFCE;X-IVI;Unity;`, and its user unit
`localsearch-3.service` is `static`, so under Hyprland it does not start at
login. On luna with Nautilus installed: `systemctl --user is-active
localsearch-3.service` printed `inactive`, and no `localsearch-3` process
was running. It can still be D-Bus-activated by a search in Nautilus.
That is the user's action, so it is left as is.

## Rejected

- **Nautilus as the folder handler.** yazi stays (plan 037); the owner asked
  for the preview, not a new default.
- **A catalog entry (`haseen install app nautilus`).** The layer and the
  migration already install it everywhere the desktop layer runs.
- **Masking localsearch.** It does not run unless Nautilus asks for it, and
  masking it would break Nautilus's full-text search. The owner can ask
  for it separately.
- **Sushi only.** Without Nautilus, which haseen did not install, Sushi
  has nothing to preview for.

## Interaction with plan 282

Plan 282 (open as #234 at the time of writing) installs Strata and binds it to
SUPER + SHIFT + F. The two plans don't depend on each other. Both add lines to
`packages.txt`, `AGENTS.md` and `plans/README.md`, so whichever lands second
rebases.

## Evidence

- `tests/run.sh tests/test-desktop.sh`: 273/275 with this change. The two
  failures ("no default agent: Claude becomes it", "the export names
  claude") also fail on unchanged `origin/main` c1632faf on luna (265/267),
  so they come from the host, not this change.
- `tests/run.sh --affected` (14 files): every file passes in full except
  `test-desktop.sh` (above) and `test-wooting.sh`, 250/300, which is
  selected only through `AGENTS.md` and scores the same 250/300 on
  unchanged `origin/main` on luna.
- `tools/lint.sh`: lint OK. `tools/check-docs.sh`: check-docs OK.
