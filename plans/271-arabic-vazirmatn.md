# Plan 271: Arabic in the interface is Vazirmatn, reading text stays Naskh

## Status

- **Priority**: P2
- **Effort**: XS
- **Risk**: LOW. One package and the order of the theme's Arabic fallbacks.
  Latin text is untouched, Noto Sans Arabic still follows Vazirmatn, so a
  machine without the package renders exactly as before, and serif keeps
  Naskh.
- **Depends on**: 047 (fonts and Arabic rendering), 109 (Arabic interface)
- **Category**: desktop, themes
- **Planned at**: 2026-12-11, owner decision (below)
- **State**: DONE 2026-12-11 (`tests/test-i18n.sh` 112/112; live `fc-match`
  and renders on luna; four pre-existing host failures, see Evidence)

## Decision (owner, 2026-12-11)

The owner asked to "fix the arabic font". On luna, Arabic rendered
correctly but in Noto Sans Arabic everywhere except serif, which used
Noto Naskh Arabic. Pango and Qt both drew it that way (Evidence). Asked where it
looked wrong, the owner answered "Wrong style everywhere". Shown the
installed faces (Noto Sans Arabic, Noto Naskh Arabic, Noto Kufi Arabic,
DejaVu Sans) and two packaged ones (Vazirmatn, Readex Pro), the owner chose
"Vazirmatn + Naskh", split as "Sans for UI, Naskh for text":

- sans-serif, monospace, the CSS system stacks (`system-ui`,
  `-apple-system`, `BlinkMacSystemFont`) and the Omarchy remaps
  (`Liberation Sans`, `JetBrainsMono Nerd Font`) list **Vazirmatn** first
  among the Arabic faces, then Noto Sans Arabic and Noto Naskh Arabic as
  before;
- serif (and `Liberation Serif`) keeps **Noto Naskh Arabic** first, with no
  Vazirmatn.

The question had called Vazirmatn an official-repository package. It is not:
`pacman -Si vazirmatn-fonts` reports `Repository : chaotic-aur` (33.003-2,
OFL, no dependencies, 11.21 MiB), and the AUR carries it too. It is
therefore an `aur:` entry, which `pkg_install_aur` resolves in haseen's order
(Chaotic-AUR's prebuilt package, the AUR only as the last resort). It sits
in the desktop layer beside `inter-font`, the other interface font.
Vazirmatn is a package dependency, never vendored.

## What changed

- `share/haseen/themed/fonts.conf.tpl`: `Vazirmatn` ahead of
  `Noto Sans Arabic` in the sans-serif, monospace, `Liberation Sans`,
  `JetBrainsMono Nerd Font` lists and the three CSS system aliases; the
  serif lists unchanged; the header says why.
- `share/haseen/layers/desktop/packages.txt`: `aur:vazirmatn-fonts`.
- `tests/test-i18n.sh`: each generic's Arabic faces in order (sans and mono
  Vazirmatn first, serif Naskh first without Vazirmatn) and the package
  entry; it now covers the desktop layer's `packages.txt`.
- `docs/architecture.md` §5 Fonts.

`share/haseen/default/fontconfig/arabic.conf` is unchanged: its weak Naskh
append for `lang=ar` sits after Vazirmatn, so it stays the last resort, and
the Urdu and Nastaliq rules are untouched.

## Rejected options

- **Vazirmatn for serif too**: the owner split the work, and Naskh is the
  typeset style for reading text (plan 047).
- **Replacing Noto Sans Arabic** instead of putting Vazirmatn ahead of it:
  a machine without the desktop layer, or where the package failed, would
  fall to DejaVu Sans or worse. Keeping it second costs nothing.
- **Base layer**: the base layer installs official packages only, and
  Vazirmatn needs the Chaotic-AUR/AUR order. The desktop layer already
  carries the interface fonts.
- **Vendoring the font files** from Vazirmatn's releases: haseen installs
  fonts as packages.
- **Readex Pro** (`ttf-readex-pro`), **Noto Kufi Arabic**, **Noto Naskh
  Arabic everywhere**: offered, not chosen.

## Evidence

- Before, on luna (`fc-match`, the owner's restored
  `~/.config/fontconfig/fonts.conf`): `sans-serif:charset=0627` → Noto Sans
  Arabic, `monospace:charset=0627` → Noto Sans Arabic,
  `serif:charset=0627` → Noto Naskh Arabic. `pango-view` and a Qt Quick
  `grabToImage` render drew Arabic in those faces, joined and right to left.
- After, a scratch `XDG_CONFIG_HOME` that includes this branch's template
  (rendered with `Inter` and `JetBrainsMono Nerd Font`) and `arabic.conf`,
  with `vazirmatn-fonts` installed:

  | pattern (`:charset=0627`, with and without `:lang=ar`) | face |
  |---|---|
  | `sans-serif`, `monospace`, `Inter`, `system-ui` | Vazirmatn |
  | `Liberation Sans`, `JetBrainsMono Nerd Font` | Vazirmatn |
  | `serif` | Noto Naskh Arabic |
  | `sans-serif:lang=ur` | Noto Nastaliq Urdu |
  | `sans-serif` (Latin) | Inter |

- `tests/run.sh tests/test-i18n.sh`: 112/112.
- `tests/run.sh --affected` (22 of 207 files, selected by the template and
  the desktop layer's manifest): 3525/3529. The four failures also fail on
  an unmodified `origin/main` (a0bd5ba) on luna and touch no font:
  `test-desktop.sh` "no default agent: Claude becomes it" and "the export
  names claude" (luna has a `claude` on PATH), `test-handlers.sh` "vendor
  list: covers every type Omarchy's does" (luna's MIME list), and
  `test-bg-transition.sh`'s `.qsb` check (qsb 6.12.1, plan 270).
- `tools/lint.sh` OK, `tools/check-docs.sh` OK.

## Machine steps (luna, 2026-12-11, not part of this change)

- `pacman -S vazirmatn-fonts` (from Chaotic-AUR).
- luna's `~/.config/fontconfig/fonts.conf` is the owner's restored waydots
  file, not haseen's seeded includes file, so the new template does not
  reach it. With the owner's request, the same order was applied to that
  file (backup `fonts.conf.bak-20261211-arabic`): `fc-match` now gives
  Vazirmatn for sans-serif, monospace, 0xProto, BerkeleyMono and the
  quickshell override, and Naskh for serif. Running applications pick it up
  when they restart.
