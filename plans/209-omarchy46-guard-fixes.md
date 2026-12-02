# Plan 209: The boot guards reach every path that installs Omarchy

## Status

- **Priority**: P1
- **Effort**: S
- **Risk**: LOW. An install whose closure brings in `omarchy` or
  `omarchy-settings` now writes plan 203's three boot guards before pacman
  runs, and stops before pacman when it cannot write them. One new
  migration writes the same three files on machines that still lack them.
  Both use plan 203's own functions, so `--dry-run` and the rule for
  someone else's override are unchanged. On a machine still missing a
  guard, `haseen migrate` asks for sudo once. A user who cannot use sudo
  stays at this migration, and the ones after it, until an administrator
  runs `haseen layer apply base`. Migration
  1796155431 already behaved this way on machines with Omarchy.
- **Depends on**: 203 (the boot guards), 037 (flea's `pullsOmarchy`
  exception), 185 (the AUR closure guard)
- **Category**: Omarchy compatibility, boot, packages (audit fixes)
- **Planned at**: 2026-12-02, from the wave 1 audit
  (`audit-2026-12-02.json`, dimensions boot and tests)
- **State**: DONE 2026-12-02 (branch `omarchy46/guard-fixes`;
  `tests/test-omarchy46-guard.sh` 145/145, `tests/test-catalog.sh` 220/220,
  the affected selection 11770/11770 over 63 files, run one file at a time)

## Decision

Owner, 2026-12-01: asked "Which parts of Omarchy 4.6 should haseen take
on?", the owner chose **"Compatibility (Recommended)"**, "Desktop features"
and "Agents / local models". Asked "Start now from rc2, or wait for 4.6.0
final?", the owner chose **"Start now on rc2 (Recommended)"**.

Owner, 2026-12-02, after the wave 1 audit (15 confirmed findings, 1
uncertain): **"go until you finish everything"**. This plan fixes the three
audit findings about plan 203: one in the boot dimension, one in tests and
one in docs.

The owner's standing exception for flea (CLAUDE.md: owner, 2026-10-05;
confirmed 2026-10-08 and 2026-10-13, plan 037) is unchanged: `--yes` may
still accept `omarchy` and `omarchy-settings` for that entry alone. This
plan changes only what happens after that answer.

## Problem

1. **An approved Omarchy pull ran pacman without the boot guards**
   (audit, boot, confirmed, low). Omarchy 4.6's
   `default/libalpm/hooks/91-omarchy-initcpio-rebuild.hook@v4.6.0-rc2:1-12`
   fires PostTransaction on every install or upgrade of
   `omarchy-settings`. Its `bin/omarchy-boot-sync-initcpio@v4.6.0-rc2:114-131`
   rebuilds the boot images whenever the stored hash differs, including
   when no state file exists yet (`previous_hash=""`). That is the very
   transaction that installs the package. Plan 203 meets this with a
   `/dev/null` override, written before pacman by the base layer, by
   `haseen update` (`omarchy_guard_before_upgrade`) and by migration
   1796155431, and kept in place by a PreTransaction hook. Two paths
   were missing:
   - The package guard. `_pkg_guard` (`share/haseen/lib/packages.sh:158`)
     prints the closure and asks. For the catalogue's flea
     (`share/haseen/default/catalog.json:116`, `"pullsOmarchy": true`,
     read into `PKG_OMARCHY_APPROVED` at `share/haseen/lib/catalog.sh:298`),
     `--yes` answers too. It then returned to `pkg_install`,
     `pkg_install_aur` or `pkg_install_omarchy`
     (`packages.sh:281,370,399,459`), which ran pacman (or the AUR helper,
     which installs the dependencies itself) with no guard step.
     `omarchy_guard_before_upgrade` returns at once when neither package is
     installed, and only `bin/haseen-update:86` calls it.
   - Migration `1796155431-omarchy46-boot-guard.sh:26` exits 0, and so is
     recorded as done, on a machine with neither plan 101's pacman hook nor
     an Omarchy package. A machine whose base layer ran before plan 203 from
     a tree root does not own is in that state: at `eaa2718e`,
     `base_omarchy_guard` returned before writing anything when
     `omarchy_guard_exec_trusted` failed (`git show
     eaa2718e:share/haseen/layers/base/layer.sh`, lines 101-106). Such a
     machine stayed unguarded until the base layer ran again. A flea install
     there, on a Secure Boot machine with Limine, would run
     `limine-mkinitcpio` and leave a `limine.conf` whose enrolled hash no
     longer matches (plan 203, problem 2).
2. **A splash test depended on the host** (audit, tests, confirmed, low).
   The "without sway" check (`tests/test-omarchy46-guard.sh:231-234` on
   `main`) removed only the sandbox's stubs. The sandbox PATH still ends in
   `/usr/bin:/bin` (`tests/lib.sh:49`), and 4.6's baseline looks for the
   programs with `command -v sway`, `command -v seatd-launch`
   (`tests/fixtures/omarchy-4.6/etc/mkinitcpio.conf.d/00-omarchy-hooks.conf`,
   from `etc/mkinitcpio.conf.d/00-omarchy-hooks.conf@v4.6.0-rc2:36-38`). So
   the check failed on any host with the omarchy package, which depends on
   both. This laptop has `/usr/bin/seatd-launch`. With a stand-in `sway`
   added to the end of the sandbox PATH, `main`'s file fails that check
   (110/111), and this branch's passes (145/145). Command in Tests.
3. **A wrong citation** (audit, docs, confirmed, low). Plan 203 cited
   `omarchy_guard_exec_trusted` as `:150-154`. Those lines were its comment.
   At this branch's head the function is at
   `share/haseen/lib/omarchy-guard.sh:160-164`, one line lower than at
   `43ffde43` because the header comment gained a line.

## Change

- `share/haseen/lib/omarchy-guard.sh`: `omarchy_guard_ensure` (`:298`) is
  the body `omarchy_guard_before_upgrade` used to have. If the guards are
  ready it returns 0. Otherwise it applies them, and returns 1 when one of
  haseen's is still missing; a dry run only plans. `omarchy_guard_before_upgrade`
  (`:309`) keeps its check that Omarchy's packages are installed, then
  calls it. Someone else's override counts as ready
  (`omarchy_guard_boot_ready`, `:287`), as before: haseen update and the
  doctor treat it the same way.
- `share/haseen/lib/packages.sh` (`_pkg_guard`, `:189-197`): once the
  question about the Omarchy packages is answered yes (by the user, or by
  `--yes` for flea), it sources the guard library and calls
  `omarchy_guard_ensure`. If that fails, it dies with "Omarchy's initcpio
  rebuild hook could not be disabled, so nothing was installed: haseen
  layer apply base, then install … again". All three install paths and the
  AUR closure check go through `_pkg_guard`, so all of them write the
  guards. A closure with no PKG_DENY package returns before this step, as
  it did, and so does a refusal, which writes nothing.
- `share/haseen/migrations/1796166600-omarchy46-boot-guard-all.sh`: a new
  migration, `# haseen:seal run`, that runs
  `omarchy_guard_boot_apply || omarchy_guard_boot_ready` on every machine.
  What is already in place is left alone, someone else's override does not
  fail it, and a failed write does fail it, so it runs again. It is a new
  migration because applied migrations never run again.
  `tests/test-migrate.sh` and `tests/test-theme-haseen.sh` list the shipped
  `seal run` migrations, so both lists gain it. Those two files are outside
  this plan's paths, and plan 203 changed them the same way.
- `tests/test-omarchy46-guard.sh`:
  - `hooks_line_bare` (`:49`) runs the HOOKS check on a PATH of the
    sandbox's stubs and links to eight tools boot_hooks runs (bash, cat,
    dirname, find, grep, paste, sed, sort). The host's `/usr/bin` is not
    on it. The "without sway" check now also asserts the exact plymouth
    line, so a PATH that broke boot_hooks could not pass by comparing two
    empty strings.
  - `writing_sudo` (`:63`) is the update section's sudo stand-in, moved
    into a function so that the new sections can use it too.
  - A second-migration section (`:343` onward). Against a bare root,
    1796155431 still prints nothing. The new migration plans all three
    guards in a dry run and writes them for real. A second run writes
    nothing. Someone else's override passes and stays untouched, and a
    failed write fails the migration.
  - A flea section (`:434` onward), end to end through `haseen install app
    flea` against a fixture root with `[omarchy]` enabled. A dry run plans
    the question first, then the override, the drop-in and the
    PreTransaction hook, all before `pacman -S --needed omarchy/flea`. A
    refusal writes no guard. `--yes` writes all three before pacman runs,
    and nothing a second time. Someone else's override does not stop the
    install and stays untouched. A failed write stops the install before
    pacman ("so nothing was installed"). The AUR route (`haseen install aur
    flea`, no `[omarchy]`) plans the override before `paru -S`, and a
    closure without Omarchy's packages plans no guard.
- `tests/test-migrate-defaults.sh` and `tests/test-theme-haseen.sh` run
  `haseen migrate` for real, with a stub sudo that writes nothing, against
  the shared `cachyos-grub-plain` fixture. The new migration stopped there
  (61/63 and 76/80 in the first affected run). Their migrate sections now
  use `guarded_sysroot`, a copy of that fixture with the three guards
  already in place. The shared fixture is unchanged. These files are also
  outside this plan's paths.
- `tests/test-catalog.sh`: the flea section's fixture root now has the
  three guards in place. Its `--yes` cases still reach pacman, and the
  stand-in sudo there writes nothing, so without them the new step would
  stop the install. Writing them is tested in
  `tests/test-omarchy46-guard.sh`.
- `plans/203-omarchy46-package-safety.md`: the citation is now
  `share/haseen/lib/omarchy-guard.sh:160-164`. `handoff.md`'s package-guard
  row names the new migration, `packages.sh` and this plan.

Migration 1796155431 is unchanged. Machines that skipped it have already
recorded it. On a fresh machine it still skips and the new migration writes
the guards, so editing it would change nothing.

## Rejected options

- **Dropping 1796155431's skip condition in place.** The migration is
  recorded on every machine where it ran, skipped or not, so an edit
  reaches no machine that needs it. The new migration does.
- **Guarding only when `--yes` accepts flea.** An interactive yes to any
  install that brings the Omarchy packages in starts the same transaction
  and the same hook, so every accepted closure gets the step.
- **Guarding in each of `pkg_install`, `pkg_install_aur` and
  `pkg_install_omarchy`.** That is three copies to keep in step.
  `_pkg_guard` is where all of them, and the AUR closure check, find out
  that Omarchy is coming.
- **Writing the guards before the question.** A refusal would then have
  written to `/etc` for an install that never happens, through a sudo
  prompt the user did not expect.
- **Warning and going on when the guards cannot be written.** pacman
  would then run unguarded, which is the case the audit found. Plan 203
  rejected this for `haseen update` for the same reason.
- **Masking sway and seatd-launch with failing stubs.** The baseline
  checks only that `command -v` finds them, so a failing stub still counts
  as present. They have to be absent from PATH.
- **Linking all of `/usr/bin` except those two, as test-agents-panel
  does.** The test would still depend on what the host has. Eight named
  tools are enough.

## Owner steps

None for the code: the next `haseen update` installs the tree and runs the
new migration, which asks for sudo where a guard is missing and is silent
where all three are in place (IO and luna since plan 203). To check a
machine: `haseen doctor` shows `omarchy initcpio hook=disabled`,
`omarchy boot splash=kept out` and `omarchy pre-transaction hook=installed`
where Omarchy's packages are installed. Where they are not, `haseen layer
status base` shows the three `ok:` lines. Nothing new is on by default.
flea stays off until the owner installs it, and its install now writes the
guards first.

## Tests

Hermetic wrapper as the batch brief gives it, with TMPDIR and
XDG_RUNTIME_DIR under `~/.cache/haseen-wt/t/`.

- `tests/run.sh tests/test-omarchy46-guard.sh`: 145/145 (111 on `main`).
- `tests/run.sh tests/test-omarchy46-guard.sh tests/test-catalog.sh`:
  365/365.
- The host check for problem 2: a copy of each version of the test file
  with a stand-in `sway` added to the end of the sandbox PATH after
  `splash_programs off` (this laptop has `/usr/bin/seatd-launch`). `main`'s
  file: 110/111, failing "without sway the baseline keeps plymouth, and the
  drop-in changes nothing". This branch's file: 145/145. Both copies were
  deleted afterwards.
- `tests/run.sh --affected origin/main` selects 63 files. One run of all of
  them hit its 50-minute timeout with no output, with the laptop's load
  average at 40 to 62 from parallel workers. So each selected file ran
  alone through `tests/run.sh <file>` with a 20-minute timeout, three at a
  time: 11764/11770. The six failures were the new migration in
  test-migrate-defaults and test-theme-haseen (above). After the fix, those
  two files pass 63/63 and 80/80, so the total is 11770/11770 over 63
  files. No file timed out.
- `tools/check-docs.sh`: check-docs OK.
