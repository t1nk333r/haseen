# Plan 257: pick and install any Flathub app from a search

## Status

- **Priority**: P3
- **Effort**: S
- **Risk**: LOW. A new mode of an existing command that runs only when
  called, and one row inside the Install menu. No default package, seeded
  file, binding or service; nothing runs on its own.
- **Depends on**: 017 (Flatpak-first apps), 252 (`haseen install list`)
- **Category**: commands, waydots fold (wave 2)
- **Planned at**: 2026-12-09, owner decision (below)
- **State**: DONE 2026-12-09 (branch `flathub-picker`)

## Decision (owner, 2026-12-09)

The owner is retiring the private dotfiles repository ("waydots"):

> evaluate and take the best of the waydots and bake it inside haseen and
> tell me which is private not to be exposed and then we drop waydots for
> haseen

In wave 2 the coordinator asked, through the ask dialog, "Which of these new
haseen commands should I build?" The owner picked "Drive mount pickers",
"Flathub search picker" and "Archiver". This plan is the Flathub search
picker.

## Source: the waydots Flathub picker

The waydots repository (read only, `git show main:<path>`) has a Flathub
picker among its Omarchy-style commands. Its header calls it "the Flathub
counterpart of omarchy-pkg-aur-install": it is shaped after Omarchy's AUR
picker (MIT), not after a GPL script. haseen's own pickers are already
adapted from that Omarchy pair, with the notice in `bin/haseen-install:5-6`.
Nothing of the waydots code is copied; the behaviour is reimplemented in
`bin/haseen-install`. No new NOTICE.md row: no new third-party code.

What it did: list every Flathub app once (`flatpak remote-ls --cached
flathub --app`, a network fetch only when the cache is empty), show
"name — summary" in fzf with multi-select, preview the name, summary, id,
version and size from the row, and `flatpak install -y flathub <ids>`.

What changes in haseen, and why:

| waydots | haseen | Why |
|---|---|---|
| a separate command | `haseen install flatpak` with no id, or `--search [QUERY]` | the existing install surface; `flatpak ID` keeps working |
| the whole catalogue only | also `flatpak search QUERY` (names, summaries, keywords) | the brief asks for search results; a query is faster to answer than 3 000 rows |
| tab-separated `--columns` text | `--json`, read with jq | a tab or newline inside a summary is a character, not a field or a row |
| fzf `{3} {4}` placeholders in the preview | the preview gets only `{n}` (the row number) and a temp file's path; awk prints the fields | the app's text never reaches a shell, even quoted |
| `--user` or `--system` | the user installation only | haseen's Flatpak convention (`share/haseen/lib/catalog.sh:19-21`) |
| `flatpak install -y` | `flatpak_install_app` per id, `-y` only with `--yes` | one route: id check, Flathub remote, "already installed", dry run |
| download size in the preview | whether the app is installed | the brief's preview; installed state is a file read (`flatpak_app_installed`) |

## What changed

- **`bin/haseen-install`.** `flatpak` with no argument, or `--search
  [QUERY]` (`bin/haseen-install:260`), calls `install_flathub_pick`
  (`:125`):
  - It needs flatpak and the user's Flathub remote, and says so with the
    fix (`haseen layer apply flatpak`) when either is missing. It does not
    add the remote itself, as `flatpak_install_app` would: the picker has
    nothing to search without it, and adding it unasked would install
    something.
  - `flathub_rows` (`:91`) reads `flatpak search --user --json -- QUERY`
    (kept to entries whose `remotes` include flathub), or without a query
    `flatpak remote-ls --user --cached --app --json flathub`; only a real
    run falls back to the network list when the cache is empty, so a dry
    run stays a read. A search keeps every component Flathub serves,
    extensions and plugins included; an id listed in two branches shows
    once, with the first branch's version. jq turns every control
    character, Unicode format character (bidi overrides) and line or
    paragraph separator into a space and
    joins the fields with the unit separator (which `read` does not merge
    when a field is empty, as it would a tab). A row whose id fails
    `FLATPAK_ID_RE` (`share/haseen/lib/catalog.sh:39`) is dropped, and a
    duplicate id is kept once.
  - Rows go to fzf with the existing `FZF_ARGS` (`:69`, multi-select, the
    preview toggle) and `--with-nth 2` ("name — summary"). The preview is
    `awk -v n={n} 'NR == n + 1 {…}' FILE`: name, summary, ID, version
    (`unknown` when empty) and `Installed: yes|no`. fzf runs it with
    `SHELL=$BASH` (`:148`) so the quoting holds whatever the login shell is.
    The temp file is removed by an EXIT trap (`:134`).
  - Every picked id is checked against `FLATPAK_ID_RE` again and installed
    through `flatpak_install_app` (`share/haseen/lib/catalog.sh:167`), so
    `--dry-run` prints the `flatpak install --user flathub ID` it would run
    and `--yes` adds `-y`. Nothing picked: "nothing selected".
  - A query that looks like an option (`--search --columns=all`) stays
    flatpak's search text, after `--`.
  - With `--dry-run` the picker still searches and opens: both sources are
    local reads of downloaded appstream data, and seeing what would be
    installed is the point of a dry run here. The package and AUR pickers
    print a plan and stop instead; their list commands need no install
    decision to preview.
- **Menu.** One row, Install › Flathub ("search every Flathub app",
  `share/haseen/default/menu.jsonc:279`), with its English and Arabic
  catalog entries. Reason under "no visual clutter": the Install menu
  reached the catalogue's apps, repo packages and the AUR, but an arbitrary
  Flathub app only from the command line with its exact id. The row lives in
  a panel opened on demand; nothing new is always visible.
- **Docs.** `--help`, the `haseen:args` header and the end-user skill's
  `haseen install` row name the picker.

## Checked on this host (2026-12-09)

- `flatpak --version`: "Flatpak 1.18.6". `flatpak search --help` lists
  `-u, --user`, `-j, --json` and the columns name, description,
  application, version, branch, remotes. `flatpak remote-ls --help` lists
  `--cached` and `-j, --json`.
- `flatpak search --user --json -- firefox`: an array of objects with
  `name`, `description`, `application_id`, `version`, `branch`, `remotes`.
  `flatpak remote-ls --user --cached --app --json
  --columns=application,version,name,description flathub`: objects with
  `application_id`, `version`, `name`, `description`.
- `flatpak search --user --columns=application,remotes -- -x` printed
  results: GLib's option parser ends options at `--`.
- A dry run against the real Flathub data with a recording fzf: 18 rows for
  "firefox", the preview read "Firefox / Fast, Private & Safe Web Browser /
  ID: org.mozilla.firefox / Version: 162.0 / Installed: no", and the plan
  "DRYRUN: flatpak install --user flathub org.mozilla.firefox".
- `fzf --version`: 0.75.0. The real fzf accepted `--delimiter '\t'
  --with-nth 2 --preview 'awk -v n={n} 1'` with the existing preview
  window (checked with `--filter fox`, which printed the matching rows).

## Rejected

- **Placeholders in the preview** (`{3} {4}`, as waydots did). fzf quotes
  them, but the app's text would still be parsed by a shell; the row number
  is the only value that has to be.
- **`haseen menu select` as the picker.** `haseen install package` and
  `aur` already use fzf with a preview in a floating terminal
  (`in_floating_terminal`); the menu has no preview pane for a summary and
  version, and one picker for every `haseen install` source is simpler.
- **Adding the Flathub remote from the picker.** `flatpak_install_app` adds
  it for an explicit id, but a picker with no remote has no data to show;
  pointing at the layer is honest and installs nothing unasked.
- **System-wide installs** (`--system`). haseen's apps go to the user
  installation; `haseen remove flatpak` already handles a system copy.
- **Prefilling fzf with the query.** `flatpak search` also matches keywords
  that are not in the visible name or summary, and fzf would hide those
  rows again.
- **Download size in the preview.** It needs `flatpak remote-info` per
  row, a subprocess on every cursor move; installed state is a file test.
- **A new `bin/haseen-install-flatpak`.** `install` is one command with
  sources as its first argument; a picker mode keeps `flatpak ID` and adds
  no new name.

## Tests

`tests/test-flathub-picker.sh` (new; a scripted flatpak answers `search` and
`remote-ls` from sandbox JSON and records every call, a scripted fzf records
its input, runs the preview command for the first row and prints the rows a
test names):

- no flatpak (a minimal PATH without the host's) and no Flathub remote:
  refused with `haseen layer apply flatpak`, no flatpak call, no picker;
- a search reaches the picker: the query after `--`, one row per Flathub app,
  six fields on every row, another remote's app, an option as an id, a
  command as an id and a duplicate dropped, an escape character removed;
- hostile names and summaries (`$(touch …)`, backticks, a tab, a newline):
  shown as text in the row and the preview, no file created;
- the preview's name, summary, id, version and installed state; an empty
  version shown as `unknown`;
- install through `flatpak_install_app`: the dry-run plan, `-y` with
  `--yes`, the real `flatpak install --user flathub ID` call, and an
  installed pick not reinstalled;
- a forged pick (an id with `;touch`, an option) refused before any install;
  nothing picked; an invalid explicit id refused;
- an empty search, no output and malformed JSON: "no Flathub app matches";
- no query: the cached list only in a dry run, one network fetch in a real
  run when the cache is empty;
- the dry runs pure (no install call, nothing written in HOME, the temp file
  removed); the help text; two ids a usage error; the menu row.

Results: see the pull request and plans/README.md.
