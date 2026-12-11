# Plan 281: American spelling across haseen

## Status

- **Priority**: P3
- **Effort**: S
- **Risk**: LOW. Spelling only: words in strings, help, docs, comments,
  plans and the names haseen gives its own functions, variables and test
  cases. One command changes its verbs, and the old ones still work
  (below).
- **Depends on**: none
- **Category**: wording
- **Planned at**: 2026-12-11, owner's request (below); first written on 14402df, then replayed on c99a931 after plans 266-272 merged
- **State**: DONE 2026-12-11 (`tools/lint.sh`, `tests/run.sh --affected`, `tools/check-docs.sh`; results in the PR)

## Request

The owner, 2026-12-11: "change haseen wording for colors to colors", then
"use American English over British all over haseen and claude".

## What changed

haseen was written in British spelling. Before this change `git grep -ci colour`
counted 1,260 lines in 345 files, and `catalogue`, `centre`, `behaviour`,
`licence`, `cancelled` and `-ise` verbs were common too. A word-level rewrite
changed them to American spelling in every tracked text file except vendored
code (`*/vendor/*`). That came to 755 files, 178 of them plans. The main
families:

- colour → color (including `colourscheme`, `recolour`, `uncolour`)
- catalogue → catalog, centre → center (centred, centring), behaviour →
  behavior, licence → license, grey → gray, neighbour, honour, favour,
  flavour and armour → -or
- cancelled, labelled, modelled, signalled, travelled, dialled, equalled →
  single l; enrol, enrolment → enroll, enrollment
- -ise, -isation and -iser → -ize, -ization and -izer (normalize, serialize,
  recognize, initialize, finalize, authorize, organization, visualizer and
  others)
- maths → math, learnt → learned, spelt → spelled, towards → toward,
  judgement → judgment, artefact → artifact, programme → program,
  millimetre → millimeter, analogue → analog

The names haseen owns changed with them, such as `bootmenu_color_spec`,
`BOOTMENU_COLOR_RECORD`, `THEME_COLOR_ONLY`, `ERR_BAD_COLOR`, QML's
`signal canceled` and its `onCanceled` handlers, `press.center` and
`acquireCatalog`. The i18n catalogs' English keys changed with their call
sites in both `en` and `ar`. "Maximise" had become a second "Maximize" key in
`share/haseen/i18n/{en,ar}/shell.json`, so it was removed.

`haseen setup boot-menu` now takes `colors` and `colors-off`. Before this
change those were aliases of `colours`/`colours-off`, and the British verbs
remain as aliases (`bin/haseen-setup-boot-menu`, the `case` after
`parse_common_flags`).

`transition.frag`'s local names changed (`cellCentre`, `colour`), so
`transition-2.frag.qsb` was compiled again with qsb 6.12.1 on luna. The
shader does the same thing. The committed `.qsb` did not match that qsb's
output before this change either, so `tests/test-bg-transition.sh`'s
comparison now passes on luna.

`plans/175-limine-menu-colours.md` is now `plans/175-limine-menu-colors.md`,
and the references to it changed with it.

## Kept as they are

Names that another program reads, or that cite something outside haseen:

- Limine's option names `interface_branding_colour`, `interface_help_colour`
  and `interface_help_colour_bright`, the `"_colour"` canonical form in
  `bootmenu.sh`'s awk, and the `INTERFACE_BRANDING_COLOUR` line in
  `tests/test-omarchy45-boot.sh`, which tests both spellings of one option.
  Limine reads `_color` only as an alias.
- tmux's `clock-mode-colour` (`share/haseen/default/tmux/tmux.conf`) and
  `cursor-colour` (`omarchy-theme-set-tmux`).
- The record `/var/lib/haseen/boot-menu/colours`. Renaming it would leave a
  machine that already has one with its menu no longer following the theme,
  and `colors-off` unable to put its values back.
- The `Yaru-grey` icon theme, `calibre-web` and the Spectre browser test entry.
- `share/haseen/shell/plugins/haseen.emoji/emojis.json`, the emoji keywords
  as their source names them ("grey heart", `grey_question`).
- Names cited from removed code: the Go sidecar's tests `CPUTempUnlabelled`
  and `TestConcurrentSamplesAreSerialised` (plan 167), and the screenshot
  `1-centred-search.png` (plan 083).
- `share/haseen/default/systemd/haseen-splash@.service`. Its British is only
  in comments, but `plymouth_follow_root_state` (`share/haseen/lib/plymouth.sh`)
  compares it byte for byte with the installed unit, so changing it would show
  every machine that follows the theme as `stale` (audit, 2026-12-11).
- catppuccin/nvim's option `flavour` (`share/haseen/themes/catppuccin-latte/neovim.lua`).
  The plugin knows no `flavor`.
- The UOIF's French name, "Union des Organisations Islamiques de France"
  (`haseen.prayers/Engine.js`).
- Verbatim quotes in plans: the owner's words (plan 068's "colour scheme",
  the "Neutralise Omarchy's migrations" answer in plans 101–109), the
  Liftoff theme's CREDITS.md (plan 106), the owner's nvim file
  `colourscheme.lua` (plan 065), a brief (plan 219), removed text (plan 197)
  and recorded output (plan 094). Plan 175 again names Limine's canonical
  `_colour` spelling.
- `tests/test-mux.sh` checks tmux.conf for `colou?r[0-9]+`, because tmux's
  palette literal is spelled `colourN`.
- Upstream license texts. The only "licence"s in LICENSE files were haseen's
  own preambles (`core/palette/LICENSE-GO`, `share/haseen/themes/starship/LICENSE`),
  and those changed.
- Words that are also American: afterwards, backwards, forwards, cancellation,
  enrolled, disc.

## Checks

- A 15-agent read-only audit (2026-12-11) found that the second pass of the
  rewrite had turned the `colours`/`colours-off` aliases into
  `colors) verb=colors`, and that the alias test ran `colors` twice. Both are
  fixed: `tests/test-omarchy45-boot.sh` now runs `colours` and expects the
  `colors` helper mode. The audit's other findings are the kept names above.

- After the rewrite, `git grep -niE 'colour'` outside plans lists only the
  kept names above.
- No name collided with one that already existed: for every changed file,
  the identifiers at HEAD went through the same rewrite and were compared
  with the identifiers already there. The only real collision was the
  Maximise/Maximize key, fixed above.
- Every changed JSON file parses with no duplicate keys.
- `AGENTS.md` (Style) now asks for American spelling and lists the kept
  names.

## Rejected

- **Only the user-visible text.** That would leave half the code in each
  spelling, and the owner asked for "all over haseen".
- **Renaming the boot-menu record.** It would need a migration to protect
  machines that already have one, and nobody sees the file's name.
- **Leaving plans alone as history.** The owner asked for everything. Only
  spelling changed, and the citations of removed code are kept.
- **A lint rule that rejects British spellings.** Left for later: the
  `AGENTS.md` rule comes first, and a rule needs its own list of allowed names.
