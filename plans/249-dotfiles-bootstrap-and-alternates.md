# Plan 249: `haseen setup dotfiles` fails on a failed bootstrap, runs it on a second run, backs up alternates, and the installer names the branch

## Status

- **Priority**: P1 (the owner's reinstall on 2026-12-10 restores the dotfiles with this command)
- **Effort**: S
- **Risk**: LOW. One command and the installer's picker; nothing runs that did not run before, a few more files are backed up, and a failure that was hidden is reported.
- **Depends on**: 055 (setup dotfiles), 063 (install picker), 191 (rc include record, yadm hooks)
- **Category**: dotfiles, install
- **Planned at**: 2026-12-09, owner decision (below), from a 15-auditor read-only audit of the dotfiles restore
- **State**: DONE 2026-12-09 (branch `dotfiles-hardening`)

## Decision (owner, 2026-12-09)

> evaluate and take the best of the waydots and bake it inside haseen and tell me which is private not to be exposed and then we drop waydots for haseen

The owner retires their yadm dotfiles repo ("waydots") for haseen plus a small private overlay, restored on luna's reinstall the next day with `haseen setup dotfiles`. A read-only audit of that restore found four faults in the command and the installer. They are haseen's to fix whatever the overlay holds.

## Problem (origin/main ad55f6d)

1. **A failed bootstrap exits 0.** `bin/haseen-setup-dotfiles:415-417` ran `run yadm bootstrap || warn "yadm bootstrap failed (exit $?)"` and fell through to the summary and exit 0. `picker_run_setup` (`share/haseen/lib/install-picker.sh:299`) counts an exit 0 as a step that worked.
2. **A second run with `--bootstrap` never bootstraps.** With the same remote already cloned, `:154-160` printed "yadm already manages", the status, and exited before the bootstrap at `:415`. A bootstrap that failed, or was left out the first time, could not be run through haseen.
3. **yadm alternates replace files without a backup.** The plan (`:183-251`) classifies only tracked paths. `yadm clone` then runs yadm's auto-alt (`/usr/bin/yadm:159`, `auto_alt` at `:2087-2095`), which links each matching alternate to its target with `ln -fs` (`:751`) or `cp -f` with alt-copy (`:732`), replacing a file that is already there. The owner's repo has `.zshrc##os.Linux` on one branch: it took the place of the `~/.zshrc` haseen seeds the include into, with no backup. The rc check (`:287-293`) matched only a tracked `.bashrc` or `.zshrc`, so the `rc-include` record stayed, and `haseen seed user` would never add the include back.
4. **The installer can only clone the default branch.** `install.toml` had `dotfiles_url` alone (`install-picker.sh:13-15, 104-106, 282, 296`). The owner's repo keeps the Omarchy setup on its default branch (`main`) and the haseen setup on `haseen`, so the installer's dotfiles step would clone the wrong one.

## What changes

- `bin/haseen-setup-dotfiles`:
  - `run_bootstrap` keeps the bootstrap's exit status; the summary prints, then the command dies with "yadm bootstrap failed (exit N); the dotfiles are in place, run it again with: yadm bootstrap".
  - Same remote already cloned: with `--bootstrap` it asks, then runs the bootstrap alone (and fails as above); with a `--branch` other than the clone's it warns with the `yadm checkout` to run.
  - `alt_target` maps an alternate (`path##condition`, or a file under `~/.config/yadm/alt/`) to its target. Every existing target that is not itself tracked is backed up with the replaced files and listed in the plan ("Replaced by a yadm alternate where one matches this machine"). Which alternate wins is yadm's decision, so a target that no alternate matches here is backed up needlessly, never lost. A target that already links to one of the repo's own alternates is yadm's and is skipped; a directory target is named, not copied.
  - An alternate whose target is in a plugin directory (`protected`, AGENTS.md: plugin sources are never rewritten) is not backed up and replaced: it is listed as never rewritten, and the clone runs through the `-Y` shim with `auto-alt = false` (plan 191's mechanism), because yadm cannot skip a single target. The summary says to run `yadm alt` once those alternates are resolved. Found by the independent review (Sonnet, round 1), reproduced with real yadm 3.5.0.
  - An `rc-include`-recorded `.bashrc`/`.zshrc` that an alternate may replace loses its record when any of its alternates lacks a live include, like a replaced rc (plan 191). Dropping it is safe when the winner has the include: the seed appends only where it is missing (`share/haseen/seeds/60-shell.sh`). The summary says the alternate *may* lack the include, since a non-matching alternate can trigger the reset.
- `share/haseen/lib/install-picker.sh`: `dotfiles_branch` (validated: no option, no spaces, no `..`) and `dotfiles_bootstrap` (true/false, default false: it runs the repo's own code) are read, written and passed as `--branch`/`--bootstrap`. The picker asks for the branch (empty = the repo's default, or keeps a saved one; `-` clears it) and for the bootstrap (end of input = no). `picker_run_setup` now runs `haseen seed user` after the dotfiles step even when it failed: a failed bootstrap leaves the dotfiles in place, and a seed writes only what is missing. This reverses plan 191's "a failed one is not" for that reason.
- `docs/architecture.md` §10 describes the alternates, the bootstrap and the new keys.

## Rejected

- **Stopping auto-alt at the clone whenever the repo has alternates** (the `-Y` shim with `auto-alt = false`, as plan 191 does for repos with hooks, then `yadm alt` after the backups). It changes when links appear for every repo and adds a step; backing the targets up first gives the same safety with the existing policy (the repo wins after a backup).
- **Predicting which alternate yadm picks** (os, hostname, class, distro, template scoring). It would copy yadm's resolution logic, which changes between versions; backing up every existing target costs a few small files.
- **Keeping "no seed after a failed dotfiles step".** The new failure mode is mostly a failed bootstrap after a successful clone, which is exactly when the include must come back.

## Tests

- `tests/test-dotfiles.sh` (125/125): a failed bootstrap on an existing clone and on a fresh one exits 1 with the message after the summary; a second run with `--bootstrap` runs it and succeeds; without it nothing runs; a `--branch` other than the clone's warns; a repo with `.zshrc##default`, `.config/fish/config.fish##os.Linux` and a directory alternate backs up the two existing files, names the directory, drops `~/.zshrc`'s record, and leaves a target that links to the repo's own alternate alone; an alternate for a plugin file is named as never rewritten, is not backed up or replaced, and turns yadm's linking off for the clone. Against origin/main's script, 13 of these fail.
- `tests/test-install-picker.sh` (108/108): branch and bootstrap from `install.toml` reach the step; an option as a branch and a non-boolean bootstrap are dropped with a warning; the interactive picker saves both; end of input means the default branch and no bootstrap; `-` clears a saved branch; a failed dotfiles step still seeds again.
