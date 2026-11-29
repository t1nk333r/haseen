# Plan 202: laqta, where it is installed, instead of Omasnap

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. Only a machine with laqta installed changes: there PRINT,
  the capture menu, `haseen capture screenshot --edit`, Omarchy's screenshot
  and clipboard answers start `laqta` instead of `omasnap`, and the desktop
  layer and migration 1792634179 stop installing Omasnap. A machine without
  laqta behaves as before. Nothing in haseen installs laqta or removes
  Omasnap. The runner gains one optional layer hook, `layer_skip_package`,
  in shared infrastructure (`share/haseen/lib/{layers,packages}.sh`), which
  widens the affected test selection.
- **Depends on**: 107 (Omasnap as haseen's screenshot tool), 184 (the shell
  counts the capture tools' layers), 024 (`omarchy:` entries from
  `[omarchy]` only)
- **Category**: capture, desktop, packages
- **Planned at**: 2026-11-29, owner decision (below)
- **State**: DONE 2026-11-29 (branch `capture/laqta`; `tests/run.sh
  --affected` 18556/18559, 130 of 181 tests because of the shared libraries,
  its three failures in `tests/test-agent-accounts.sh` and
  `tests/test-omarchy-45.sh` reproducing on `origin/main` fee08264 on the
  same laptop; installing laqta and removing Omasnap on the owner's machine
  are owner steps)

## Decision (owner, 2026-11-29)

The owner said "also remove omasnao and install laqta", and when asked how
far, chose **"luna + haseen uses laqta"**: "Build and install the laqta
package on luna and remove Omasnap. A haseen PR makes PRINT, the editor and
the window rule use laqta when it's installed (Omasnap otherwise), and stops
the desktop layer reinstalling Omasnap next to laqta. Other machines keep
Omasnap until laqta has a package source."

laqta (https://github.com/t1nk333r/laqta, MIT, fonts OFL-1.1) is the owner's
fork of Omasnap with every name renamed by its `tools/rename-upstream.sh`
(laqta 71985de, plan 001 there), plus a switchable sketch style (a29a428).
It is in no pacman repository: it is built from its `packaging/PKGBUILD`.

## Problem

Every part of haseen that starts the screenshot tool names Omasnap, so an
installed laqta is never used, and the desktop layer would install Omasnap
again beside it (all on `origin/main` fee08264):

- `share/haseen/lib/omasnap.sh:37`: `auto) have omasnap ;;`, the only choice
  `HASEEN_SCREENSHOT_TOOL` had besides `grim`; `:52` reads
  `~/.config/omasnap/omasnap.conf`; `:93-99` pass `OMASNAP_SCREENSHOT_DIR`
  and `OMASNAP_OCR_LANGS`, which laqta does not read (laqta
  `src/capture.cpp:436` reads `LAQTA_SCREENSHOT_DIR`, `:2834`
  `LAQTA_OCR_LANGS`; `src/output-config.cpp:111` `/laqta/laqta.conf`).
- `bin/haseen-capture-screenshot:225` `editor=omasnap`, `:295-296`
  `omasnap --file`, `:361` the failure notice naming Omasnap.
- `share/haseen/omarchy/bin/omarchy-capture-screenshot:42` maps
  `OMARCHY_SCREENSHOT_DIR` to `OMASNAP_SCREENSHOT_DIR` only;
  `omarchy-clipboard-open:52` opens images in Omasnap only.
- `share/haseen/default/hypr/windowrules.lua:250`
  `match = { namespace = "^omasnap$" }`, while laqta's overlay layer is
  `laqta` (laqta `src/main.cpp:573` `setScope("laqta")`).
- `share/haseen/shell/Haseen/Capture.js:8`: the shell's capture-layer list
  (plan 184) has `omasnap` and not `laqta`, so PRINT under laqta would close
  the menu it was meant to capture again.
- `share/haseen/layers/desktop/packages.txt:35` `omarchy:omasnap`, installed
  by the runner before `layer_apply` (`share/haseen/lib/layers.sh:181`), and
  `share/haseen/migrations/1792634179-omasnap.sh:20`
  `pkg_install_omarchy omasnap`: each `haseen layer apply desktop` or a new
  migration run puts Omasnap back next to laqta.

`haseen doctor` and the end-user skill do not mention Omasnap, so they need
no change.

## Change

- `share/haseen/lib/omasnap.sh`: one "snap tool". `snap_use` sets
  `SNAP_TOOL` (`laqta` or `omasnap`), `SNAP_NAME` and `SNAP_VAR`
  (`LAQTA`/`OMASNAP`). `HASEEN_SCREENSHOT_TOOL` takes `auto` (laqta, else
  Omasnap, else haseen's grim capture), `laqta` and `omasnap` (that one,
  required, even with the other installed) and `grim`. `snap_conf` reads the
  chosen tool's conf file, `snap_env` names its variables, `snap_exec` runs
  it. The functions were renamed from `omasnap_*` because three of the four
  callers now start either tool; the file keeps its name (its tests, notices
  and handoff rows point at it). `laqta_replaces_omasnap` answers whether
  laqta is installed (the package database, a fixture's under
  `HASEEN_SYSROOT`; on the live machine an unpackaged `laqta` on `PATH` too)
  and says it skips Omasnap.
- `bin/haseen-capture-screenshot`: the picks and the editor use the snap
  tool (`$SNAP_TOOL --file`, `${SNAP_VAR}_SCREENSHOT_DIR` for the private
  folder, the quiet `omarchy-notification-send` stub, failure messages by the
  tool's name; the notice became `"%1 failed (exit %2): …"` in both
  catalogs). laqta announces through the same command with the same English
  words: it translates only the toasts of `--notify` (laqta
  `src/capture.cpp:2960`), which haseen never passes. Help names laqta.
- `share/haseen/omarchy/bin/omarchy-{capture-screenshot,clipboard-open}`:
  the same, with `OMARCHY_SCREENSHOT_DIR` mapped to the chosen tool's folder
  variable.
- `share/haseen/default/hypr/windowrules.lua`: the overlay rule matches
  `^(omasnap|laqta)$`, the alternation the file's other rules use (e.g. its
  `^(haseen-osd|haseen-panel|omarchy-keyboard-panel)$` layer rule). haseen
  has no window rule for either tool's editor or pins: laqta writes its own
  pin rule (`src/pin.cpp:1840`).
- `share/haseen/shell/Haseen/Capture.js`: `laqta` joins the capture layers.
- Packages: the runner calls an optional `layer_skip_package NAME` for each
  `packages.txt` entry (`lib/packages.sh` `pkg_install_manifest`, contract in
  `lib/layers.sh`). The desktop layer's skips `omasnap` when
  `laqta_replaces_omasnap`, which prints
  `[*] skipping omasnap: laqta is installed, and haseen's screenshots use it instead (plan 202)`,
  in a dry run too. The manifest keeps its `omarchy:omasnap` line, so every
  other machine still gets it with herdr and xdg-terminal-exec in one pacman
  transaction.
- Migration 1792634179 exits after the same message where laqta is
  installed.
- Docs: `AGENTS.md` (`CLAUDE.md` is a link to it), `handoff.md`,
  `docs/architecture.md`, `docs/reference-shell-gaps.md`, `NOTICE.md` (a
  facts-only row for laqta, as Omasnap's), comments in the binds, the seed,
  the toolbar command, `Capture.qml`, the capture plugin's setting text and
  Omarchy's command table.

## Rejected options

- **laqta as haseen's default everywhere** (owner): it needs a package
  source first; a separate plan.
- **A packages-only swap** (owner): leaves PRINT, the editor and the overlay
  rule on Omasnap.
- **Installing laqta from haseen** (by building its PKGBUILD or from the
  AUR): it has no package source, and building from a git checkout is not a
  source order haseen has (AGENTS.md, "The AUR is the last resort").
- **Removing Omasnap where laqta is installed**: removal stays an owner step
  (the decision above), as Tensaku's was in plan 107.
- **Moving `omasnap` out of `packages.txt` into `layer_apply`**: it would
  split the one `[omarchy]` transaction and its one skip warning into two,
  and take Omasnap out of the list that says what the desktop layer installs.
- **A general conditional-manifest syntax** (e.g. `omarchy:omasnap
  unless:laqta`): one entry needs it; a per-layer hook is smaller and lives
  in the layer that has the reason.
- **`have laqta` alone for the package check**: inside a fixture tree it
  would read the host's `PATH` (this author's laptop has `/usr/bin/laqta`),
  so the desktop tests would depend on the machine they run on.
- **Keeping the `omasnap_*` names**: `omasnap_exec` starting laqta would
  mislead every reader of the three callers.
- **A second lib file for laqta**: two copies of the same conf reader and
  environment rules for one program under two names.

## Owner steps

- Install laqta on another machine:
  `git clone https://github.com/t1nk333r/laqta && cd laqta/packaging && makepkg -si`
- Once laqta is in use there, remove Omasnap: `sudo pacman -R omasnap`.
  haseen will not reinstall it while laqta is installed. To go back,
  `HASEEN_SCREENSHOT_TOOL=omasnap` (with Omasnap installed) or remove laqta
  and apply the desktop layer again.
- After merging, `haseen update` (or reload the Hyprland config) so the
  overlay rule takes the `laqta` namespace.
- A session that exports `OMASNAP_SCREENSHOT_DIR` or `OMASNAP_OCR_LANGS`
  loses them once laqta is the tool: laqta reads `LAQTA_SCREENSHOT_DIR` and
  `LAQTA_OCR_LANGS` (haseen's own `HASEEN_SCREENSHOT_DIR` and
  `HASEEN_OCR_LANGS` work for both).

## Review

Sonnet reviewed PR #160 at `6518fc5e`: nothing blocking; it ran
`test-omasnap`, `test-capture-hold`, `test-trigger` (518/518) and
`test-i18n`, `test-desktop`, `test-migrate`, `test-notice`,
`test-omarchy-commands` (600/600), and confirmed the three affected failures
on unchanged `main`. Fixed in the same PR:

- `HASEEN_SCREENSHOT_TOOL=omasnap` without Omasnap pointed at
  `haseen layer apply omarchy-repo desktop`, which skips Omasnap while laqta
  is installed; with laqta present the message now names
  `sudo pacman -S omarchy/omasnap`.
- The live-machine branch of the skip (laqta on PATH, no package) had no
  test; `tests/test-omasnap.sh` now runs it without `HASEEN_SYSROOT` (it
  fails when the branch is removed).
- The migration's header says it counts as done where laqta made it skip,
  and the owner steps name the `OMASNAP_*` variables laqta does not read.

CI's `lint` then failed on both heads, from outside this change: the
container's `qt6-declarative` moved to 6.12.1 (`main`'s last green run,
2026-11-24, had an older one), whose `qmllint` prints a finding for
`share/haseen/shell/Compat/Dms/Common/Theme.qml:53` and quotes the line,
`readonly property color onError: …`. `tools/lint.sh` failed on any line
containing `Error:`, so the quoted property name counted as an error. It now
matches qmllint's `Error: ` prefix at the start of a line and prints the two
lines after it. `qmllint` is not installed on the owner's machine (no
`qmllint` in its `qt6-declarative` 6.12.0-2), so CI is where this runs.

Left as they are: a live run with a narrow PATH may miss an unpackaged
laqta (commented at `laqta_installed`); reflowed comment lines over the
usual width; one laqta line cite that moved by a line in laqta's later
`main`.

## Evidence

- laqta's names, read from its checkout at a29a428: `src/main.cpp:131`
  application name and `:156` desktop file name `laqta`, `:573` layer scope
  `laqta`; `src/output-config.cpp:111` `~/.config/laqta/laqta.conf`;
  `src/capture.cpp:436` `LAQTA_SCREENSHOT_DIR`, `:2834-2837`
  `LAQTA_OCR_LANGS` then `OMARCHY_OCR_LANGS`; `src/cli-path.cpp:86-144` the
  same `--copy`, `--save`, `--file`, `--editor` and modes; README "Exit
  codes" 0, 1, 2 as Omasnap's; `packaging/PKGBUILD` `license=('MIT'
  'OFL-1.1' 'ISC')`, no `conflicts`.
- `tests/test-omasnap.sh` 254/254 (250 before the review): the pick table (auto prefers laqta, falls
  back to Omasnap, then grim; `=omasnap` with laqta installed; `=laqta`
  without it fails and says where laqta comes from), laqta's folder,
  languages and conf file, its editor plan and run, its failure notice,
  Omarchy's command and the clipboard under laqta, the desktop layer's dry
  run with and without laqta in the fixture's package database, the
  migration's skip, and the overlay rule's two namespaces.
- `tests/test-capture-hold.sh` (laqta's layer counts, `laqta-pin` does not)
  and `tests/test-trigger.sh` (PRINT's fallback plans laqta's pick), 268/268
  together.
- `tests/run.sh --affected`: 18556/18559. The three failures ("and says
  where a plain CLI follows it"; "an upgrade runs as root in a PID 1 scope"
  and "DRY_RUN=true from the environment is a dry run too", which find
  `LC_ALL=en_US.UTF-8` in the planned command) fail the same way on a clean
  `origin/main` worktree: `tests/run.sh tests/test-omarchy-45.sh
  tests/test-agent-accounts.sh` 634/637.
