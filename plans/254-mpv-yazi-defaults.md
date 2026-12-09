# Plan 254: mpv's seeded settings and `y`, yazi that leaves the shell where it was

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. One new seed (a file that does not exist yet is copied; an
  existing one is never touched) and one shell function that is defined only
  where the name `y` is free.
- **Depends on**: 037 (mpv as the video handler), 038 (the shell fragment),
  044 (yazi as the file manager)
- **Category**: defaults (waydots fold)
- **Planned at**: 2026-12-09, owner decision (below)
- **State**: DONE 2026-12-09 (branch `mpv-yazi-defaults`)

## Decision (owner, 2026-12-09)

The owner retires their private dotfiles repo (waydots) and asked:

> evaluate and take the best of the waydots and bake it inside haseen and tell
> me which is private not to be exposed and then we drop waydots for haseen

The coordinator then asked, through the ask dialog:

- Question: "Which of these new haseen defaults should I build?"
- Answer: the owner picked "mpv default config", "xdph share-picker",
  "y yazi cd-on-exit" and "MT7927 Wi-Fi quirk" (owner, 2026-12-09).

This plan builds the first and third. The share-picker and the Wi-Fi quirk are
other plans of the same wave. The owner did not pick plugin adoption, audio
idle inhibit or the upstream drift tool; none of that is here.

## 1. mpv: `~/.config/mpv/mpv.conf`, seeded once

### Why

haseen installs mpv with the desktop layer as the default video handler
(`share/haseen/layers/desktop/packages.txt:32`, `mpv  # default video/* and
application/ogg handler`; `share/haseen/default/applications/mimeapps.list:53-55`,
`video/mp4=mpv.desktop`). A double-clicked video from yazi or the file picker
therefore opens in mpv, which by default plays that one file, closes at its
end and forgets where it stopped.

waydots carries three generic lines that fix exactly that
(`.config/mpv/mpv.conf:9`, `:12`, `:14` on its `haseen` branch, commit 12d804a):

```
script=/usr/share/mpv/scripts/autoload.lua
keep-open=yes
save-position-on-quit=yes
```

Its other lines (`no-window-dragging`, `volume=16`, a `screenshot-template`,
`:1-3`) are the owner's taste and are not taken.

### The playlist line: the native option, not the script

The script exists in Arch's package (`pacman -Ql mpv` lists
`mpv /usr/share/mpv/scripts/autoload.lua`), but mpv now does the same job
itself. The repositories carry `mpv 1:0.42.0-3` (`pacman -Q mpv`), and
`mpv --list-options` there prints:

```
 --autocreate-playlist            Choices: no filter same (default: no)
 --directory-filter-types         String list (default: video,audio,image,archive,playlist)
```

`man mpv` (0.42.0): "`--autocreate-playlist=<no|filter|same>` When opening a
local regular file, act as if the parent directory is opened and create a
playlist automatically … `filter` Create a playlist from the parent directory
with files matching `--directory-filter-types`." The option arrived in mpv
0.39.0 ("demux: add --autocreate-playlist", mpv's v0.39.0 release notes,
described there as a native replacement for autoload.lua).

So the seed uses:

```
autocreate-playlist=filter
directory-filter-types=video,audio,image
```

The type list matches what the bundled script loads by default
(`/usr/share/mpv/scripts/autoload.lua:44-46`, `images = true`, `videos = true`,
`audio = true`); mpv's own default would also put archives and playlist files
from the folder into the list.

`keep-open=yes` (`man mpv`: "Do not terminate when playing or seeking beyond
the end of the file, and there is no next file to be played … Instead, pause
the player") and `save-position-on-quit=yes` (`man mpv`: unlike
quit-watch-later, "bound to Shift+Q by default", it "will save the playback
position even when mpv is closed with a method other than a keybinding, such
as clicking the close button") are taken as they are. Each line in
`share/haseen/default/mpv/mpv.conf` carries a comment saying why.

### How

`share/haseen/seeds/67-mpv.sh` declares
`# haseen:seed $CONFIG/mpv/mpv.conf|…` (so `haseen seed user --help` lists it,
`bin/haseen-seed-user` `seed_declared`) and calls `seed_user_file`, which
returns at once when the file or a link exists (`share/haseen/lib/common.sh`,
`seed_user_file`, `[[ -e $dest || -L $dest ]] && return 0`). It runs after the
yazi seed (66) by name order; nothing depends on that order.

### Rejected

- `script=/usr/share/mpv/scripts/autoload.lua`, as waydots has it: works, but
  it hard-codes a path into the package's examples directory for what mpv now
  does natively.
- `autocreate-playlist=same` (only files of the opened file's kind): opening
  a picture would then never reach the videos beside it, and the bundled
  script's default mixes the three kinds too.
- An include of a haseen-owned file from the user's mpv.conf (the btop or
  fontconfig shape): mpv's `include=` works, but three plain options are the
  whole default; a user who wants them gone deletes a line, and nothing of
  haseen's needs to change them later.
- The volume, window-dragging and screenshot lines: personal, not defaults.

## 2. `y`: yazi, and the shell ends where yazi did

### Why

waydots defines `y` for bash (`.config/bash/functions.bash:15-22`) and fish
(`.config/fish/functions/y.fish`): yazi's documented shell wrapper, which
passes `--cwd-file` and changes the shell's directory to the one yazi was in
when it quit. haseen ships yazi as the file manager (`share/haseen/seeds/66-yazi.sh`)
but had no such wrapper.

### How

`share/haseen/default/shell/functions.sh:549-572` adds `y` under the file's
existing guard, `_haseen_free y && function y {` (`:26`, a name that is an
alias, function, builtin or command stays the user's). It:

- says `y: needs yazi` and fails when yazi is missing, like `ff` does for fzf;
- makes the cwd file with `mktemp -t yazi-cwd.XXXXXX` (under `$TMPDIR`);
- runs `command yazi "$@" --cwd-file="$tmp"`;
- reads the file, removes it, and `builtin cd -- "$dir"` when it names a
  directory other than `$PWD`; yazi's `Q` writes nothing
  (`strings /usr/bin/yazi`: `{ on = "Q", run = "quit --no-cwd-file", desc =
  "Quit without outputting cwd-file" }`, yazi 26.9.1), so the shell stays;
- returns yazi's exit status. The variable is `rc`: `status` is read-only in
  zsh.

It uses `function y {` and `builtin cd` for the reasons the file's header
gives (an alias named `y` in an interactive rc would otherwise break parsing;
a user's `cd` alias must not run).

waydots calls `zoxide add "$PWD"` after the cd. haseen does not need to: its
init runs `zoxide init` (`share/haseen/default/shell/init.sh:78`), whose hook
records every directory change, `builtin cd` included. zoxide 0.10.0's bash
init appends `__zoxide_hook` to `PROMPT_COMMAND` and adds when `$PWD` differs
from the last one (`zoxide init bash`, lines 27-48); its zsh init adds the
hook to `chpwd_functions` (`zoxide init zsh`, line 37).

`share/haseen/agents/skills/haseen/SKILL.md` (§ Shell functions) now lists the
fragment's functions with `y` among them; nothing listed them before.

### Rejected

- `lf` and `lfcd` aliases for yazi (waydots `:23-24`): old names from lf, the
  owner's habit, not a default.
- A `--cwd-file` path under `$XDG_RUNTIME_DIR`: `mktemp -t` already honours
  `$TMPDIR` and is what yazi's own recipe uses.

## Tests

- `tests/test-seeds.sh` (116/116): the dry run plans
  `DRYRUN: seed $CONFIG/mpv/mpv.conf`; the applied seed equals the shipped
  file and sets exactly the four options, with no `script=`; the desktop layer
  installs mpv; a user's edited `mpv.conf` survives a second seed. On `main`
  the new checks fail (no seed exists).
- `tests/test-shelltools.sh` (213/213, 188 before): `y` is defined with no
  tools installed; under bash and zsh (zsh is skipped with a note where it is
  missing) a stub yazi that writes a directory with a space into the
  `--cwd-file` leaves the shell in it, receives the arguments, gets a cwd file
  under `$TMPDIR` that is removed afterwards; an empty cwd file (yazi's `Q`)
  leaves the shell in place; yazi's exit status is `y`'s; a `y` function the
  user defined before the include is not replaced and yazi is never started;
  without yazi, `y` says so and fails. 25 new assertions: 11 per shell, 3
  shared.
