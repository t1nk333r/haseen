# Plan 306: haseen asks about the Flatpaks, so an update no longer declines them by itself

## Status

- **Priority**: P1
- **Effort**: S
- **Risk**: LOW. Only `update_flatpak` in `bin/haseen-update` changes;
  `--yes` and `--dry-run` run as before, with `-y` handed to flatpak.
- **Depends on**: 183 (`haseen update` in one step), 297 (run logs)
- **Category**: update
- **Planned at**: 2026-12-18, owner report
- **State**: DONE 2026-12-18 (`tests/test-update-all.sh` 122/122; the
  affected selection)

## Request

The owner, 2026-12-18, after a `haseen update` from the update notice
failed at the Flatpak step: "Proceed with these changes to the user
installation? [Y/n]: n … it choses by it self". The same had happened
earlier that day, when the "n" looked like the owner's answer.

## Cause

flatpak answers its own yes/no question "n", without reading anything, when
its stdout is not a terminal. Reproduced on luna (Flatpak 1.18.6) with no
input sent at all: `sleep 25 | script -qec "flatpak update --user | cat"
/dev/null` printed "Proceed with these changes to the user installation?
[Y/n]: n" and installed nothing. Since plan 297 a real
run's stdout is the log's tee (`exec > >(tee …)` in
`share/haseen/lib/common.sh`), so `flatpak update --user` without `-y`
declined every time and exited 1. The update failed there, before the
post-update hooks, the AUR builds and the desktop reload (`update_rest`,
`bin/haseen-update`), which is why the owner's shell kept the old code after
both runs (logs `update-20261218T185454.log` and `update-20261218T221124.log`
on luna: "Proceed with these changes to the user installation? [Y/n]: n",
then "haseen update failed (exit 1)").

## Design

`flatpak_update SCOPE`, for the user installation and, when it holds apps,
the system one:

1. Under `--yes` or `--dry-run`, `flatpak update --SCOPE -y`, as before.
2. Otherwise haseen lists what `flatpak remote-ls --updates --SCOPE` reports,
   as a preview (flatpak update adds the locales and extensions that go with
   them), and asks "Update the Flatpaks (SCOPE)? [Y/n]" on its own terminal,
   where the prompt reaches the screen through the tee. Enter or yes runs
   `flatpak update --SCOPE -y`, so flatpak has nothing to ask. A no leaves
   them, says so, and the update goes on to the hooks, the AUR and the
   reload.
3. Nothing pending: "up to date", and no question. A list that fails: a
   warning, and the update goes on. Nobody to ask (no terminal on stdin):
   the Flatpaks wait, and the message names `haseen update --yes`.

## Rejected

- **`-y` whenever the opening "Update now?" was answered**: that question
  lists haseen's commits and the package counts, not the Flatpaks, which on
  luna were 26 refs and about 4 GB; the owner should see them first.
- **Running flatpak under `script` for a terminal of its own**: its exact
  list and prompt, but a no exits 1 like a failure, so declining would still
  fail the update, and a real failure could not be told apart.
- **Leaving Flatpak out of the log**: the log would lose the step most
  likely to need it.

## Evidence

- `tests/test-update-all.sh`: through a real pty (`script`), a no is not a
  failed update, the list and the question show, and flatpak is not asked
  to update while the AUR still runs. Enter hands flatpak `-y`. With nobody
  to ask, the update ends well and says the Flatpaks wait. Nothing pending
  asks nothing. A failing list does not fail the update. `--yes` updates
  without listing.
