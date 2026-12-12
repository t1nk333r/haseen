# Plan 285: Strata is the file manager, the folder handler and the file chooser

## Status

- **Priority**: P2
- **Effort**: XS
- **Risk**: LOW to MEDIUM. One package, one key, one vendor default, and
  Strata's own portal installer run once per user. Where Strata is missing,
  the key and folders open in yazi and dialogs stay gtk's, as before. A
  broken Strata breaks Open and Save dialogs until
  `strata --uninstall-portal`.
- **Depends on**: 037 (default handlers), 043 (default keybinds), 093 and 204
  (haseen's answers to Omarchy's launchers)
- **Category**: desktop, packages, keybinds
- **Planned at**: 2026-12-12, owner decision (below)
- **State**: DONE 2026-12-12 (counts under Evidence)

## Decision (owner, 2026-12-12)

On luna the owner tried flea, removed it, and installed Strata 1.3.1 from
`[omarchy]`, then bound it to SUPER + SHIFT + F in their own
`~/.config/hypr/local.lua`. They then asked to "update the installer to have
strata". They were asked how far haseen should go: install only; install plus
the key; or install, the key, and Strata as the folder handler too. They
picked "Install + key", then asked to "add a migration so existing machines
get strata", to "make strata the default folder handler too" and to "make
strata the system file picker too". For the file chooser they were told that
it means running Strata's own `strata --install-portal`, which edits the
portal configuration haseen seeds and so breaks "never edit the user's files
after seeding them". Their answer was "Run it everywhere": new installs and
existing machines, with an owner-approved exception to the rule.

## What changed

- `share/haseen/layers/desktop/packages.txt`: `omarchy:strata`. Like herdr
  and Omasnap, it comes only from `[omarchy]`. Without the omarchy-repo
  layer it is skipped with a warning. The comment on `xdg-terminal-exec` now
  names Strata as a dependent too.
- `share/haseen/default/hypr/binds.lua`, Apps: SUPER + SHIFT + F, "File
  manager", runs `omarchy-launch-files`. It is Omarchy's key for its file
  manager, and haseen had nothing on it (`tests/test-keybinds.sh`, "no key
  is bound twice").
- `share/haseen/omarchy/bin/omarchy-launch-files` and
  `omarchy-launch-files-cwd`: start `strata DIR` where Strata is on PATH
  (home, or the focused terminal's folder from `omarchy-cmd-terminal-cwd`).
  In a uwsm session they go through `uwsm-app`, as the folder handler does.
  Otherwise they `exec` the nautilus answers as before. `--dry-run` prints
  the launch. `commands.tsv` describes both.
- `share/haseen/default/catalog.json`: a `strata` entry under files,
  `"source": "omarchy"`, so `haseen install app strata` works where the
  layer was skipped.
- `bin/haseen-setup-default`: `files strata` sets
  `io.github.lgse.Strata.desktop`.
- `share/haseen/default/applications/mimeapps.list` (owner, "make strata the
  default folder handler too"):
  `inode/directory=io.github.lgse.Strata.desktop;haseen-yazi.desktop;`. The
  first installed entry wins, as the Zen-then-Helium link list does (plan
  248), so a machine without `[omarchy]` still opens folders in yazi. This is
  the vendor default, so a user's own `haseen setup default files` choice in
  `~/.config/mimeapps.list` stays. `tests/test-handlers.sh` matches the new
  list, and the check that haseen's yazi entry declares what the list gives
  it now finds the entry in second place.
- `share/haseen/migrations/1797028001-strata.sh` (owner, 2026-12-12, "add
  a migration so existing machines get strata"): where the desktop layer was
  applied before, it installs Strata through `pkg_install_omarchy`, as
  `1792634179-omasnap.sh` did for Omasnap. Without `[omarchy]` it warns with
  `haseen layer apply omarchy-repo desktop` and still succeeds. An installed
  Strata or a machine without the desktop layer is left alone. It writes no
  setting; the vendor list then opens folders in Strata.
- The file chooser (owner, "make strata the system file picker too", then
  "Run it everywhere"). New `share/haseen/lib/strata.sh`:
  `strata_portal_setup` runs `strata --install-portal` where
  `pkg_installed strata`, unless Strata already has an answer. That means
  `~/.config/strata/portal-opt-in-v1`, written when the user answers
  Strata's own offer or runs either portal command, or
  `~/.local/share/strata/portal-install/state.toml`. Its failure is a
  warning, never fatal. It runs through `run`, so a dry run prints it.
  - `share/haseen/seeds/70-portals.sh` calls it after seeding
    `hyprland-portals.conf`. `install.sh` applies the layers before it seeds,
    and on an empty directory Strata copies the hyprland package's file,
    which has no keyring line, and the seed would then step aside. A
    `portals.conf` of the user's still gets no seed, and Strata adds itself
    to that file.
  - `share/haseen/migrations/1797031577-strata-file-chooser.sh` does the
    same on machines that had haseen before. It runs after
    `1797028001-strata.sh`, which installs the package.
- `AGENTS.md`: the decisions in the desktop-layer list and the default
  keybinds, and the second exception to the seeding rule.

## Rejected

- **Strata alone as the folder handler**, without yazi after it. Folders
  would open in nothing on a machine where `[omarchy]` is off.
- **A migration that sets the folder handler for existing users.** It would
  overwrite a choice that the user made with `haseen setup default files`.
- **Shipping `strata.portal` and its D-Bus file in haseen's tree.** With the
  metadata present and Strata missing, the portal frontend picks Strata and
  the dialog fails. Strata's documentation says the fallback after `strata;`
  is used only when the metadata is absent.
- **Running Strata's installer from the desktop layer.** The layers run
  before the seeds (`install.sh`), so the keyring line would be lost
  (above).
- **New installs only, leaving existing users to Strata's one-time offer.**
  This was offered and not chosen.
- **Running it again after the user undoes it.** The opt-in file stays after
  `strata --uninstall-portal`, so haseen does not undo the user's undo.
- **Shell logic in the bind** (`if command -v strata …; else xdg-open …`).
  `tests/test-keybinds.sh` requires every bound command to be a haseen
  command, an Omarchy answer or a listed tool. The launcher is also where
  Omarchy's own menu "Files" entry lands.
- **Following upstream to Folio.** Omarchy 4.6.1's `omarchy-launch-files` is
  `exec setsid uwsm-app -- folio` (read from
  `/var/cache/pacman/pkg/omarchy-4.6.1-1-x86_64.pkg.tar.zst`). The owner
  picked Strata.

## Evidence

- `pacman -Si omarchy/strata`: version 1.3.1-1, MIT. Its dependencies are
  bash, bubblewrap, gtk4, gvfs, xdg-terminal-exec and the media and thumbnail
  libraries. omarchy and omarchy-settings are not among them.
- `pacman -Ql strata`: `/usr/bin/strata` and
  `/usr/share/applications/io.github.lgse.Strata.desktop`. That entry has
  `Exec=strata %U` and `MimeType=inode/directory;x-scheme-handler/trash;`.
- On luna, `hyprctl clients -j` lists class `io.github.lgse.Strata` for the
  window that `strata` opened.
- `strata --install-portal` in a scratch HOME with haseen's seeded
  `hyprland-portals.conf`, no session bus and `XDG_CURRENT_DESKTOP=Hyprland`
  exited 0. It wrote `strata.portal`
  (`DBusName=org.freedesktop.impl.portal.desktop.strata`), the D-Bus service
  (`Exec=/usr/bin/strata --portal`), `state.toml` and `portal-opt-in-v1`. It
  added `org.freedesktop.impl.portal.FileChooser=strata;hyprland;gtk;` and
  printed "Could not reload every portal service … log out and back in". A
  second run left the file byte for byte the same. `strata --uninstall-portal`
  restored haseen's seed exactly (`diff` empty) and kept
  `portal-opt-in-v1`.
- luna had already accepted Strata's own offer (2026-12-11 23:17).
  `~/.local/share/strata/portal-install/state.toml` records the same line,
  so the migration leaves luna alone.
- `/usr/lib/xdg-desktop-portal` 1.22.1 imports `g_get_user_data_dir` and
  `g_get_system_data_dirs`, which is where it finds `.portal` files.
  Strata's per-user files under `$XDG_DATA_HOME` work on luna.
- Tests, each file run alone:
  - `tests/test-keybinds.sh` 206/206
  - `tests/test-omarchy-launch.sh` 199/199. It skipped the "without Strata"
    case because luna has Strata installed; CI runs that case.
  - `tests/test-catalog.sh` 235/235, with both migrations' cases
  - `tests/test-handlers.sh` 89/89, with the folder handler change
  - `tests/test-omasnap.sh` 278/278
  - `tests/test-seeds.sh` 145/145, with the Strata seed cases: no package,
    a dry run, a real run after the seed, both kinds of answer, and a
    failing installer
  - `tests/test-desktop.sh` 265/267. Its skipped-package lists now name
    strata. The two failures are about the agent: "no default agent: Claude
    becomes it" and "the export names claude". They fail the same way on
    origin/main `2d4895e`.
  - `tests/test-omarchy-46.sh` 174/174. It skipped the "without Strata" case
    on luna.
  - `tests/run.sh --affected`: everything else passed. The only other
    failures are `tests/test-agents-local.sh` and
    `tests/test-agents-panel.sh`, which also fail on origin/main `2d4895e`
    (162/167, 230/237).
