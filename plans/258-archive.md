# Plan 258: `haseen archive create|extract`, one entry point for archives

## Status

- **Priority**: P3
- **Effort**: S
- **Risk**: LOW. Two new commands that run only when called. No default
  package, seeded file, menu row or binding; nothing runs on its own.
- **Depends on**: none (uses `lib/common.sh` and `lib/packages.sh`)
- **Category**: commands, waydots fold (wave 2)
- **Planned at**: 2026-12-09, owner decision (below)
- **State**: DONE 2026-12-09 (branch `archive`)

## Decision (owner, 2026-12-09)

The owner is retiring the private dotfiles repository ("waydots"):

> evaluate and take the best of the waydots and bake it inside haseen and
> tell me which is private not to be exposed and then we drop waydots for
> haseen

In wave 2 the coordinator asked, through the ask dialog, "Which new commands
should I build?" The owner picked "Drive mount pickers", "Flathub search
picker" and "Archiver (not Blackout)". This plan is the Archiver.

## Source: waydots `archiver`

`git show haseen:.local/bin/desktop/archiver` in the waydots repository (read
only). Its header says it consolidates the owner's own
`desktop/create-archive.sh` with `system/extract-archive.sh`, which it calls
"plain sh, LARBS-era" (LARBS is Luke Smith's GPL-3.0 bootstrap). Since the
extract half descends from that script, nothing of the waydots code is copied:
`bin/haseen-archive-extract` and `bin/haseen-archive-create` are written from
the behaviour alone (one entry point; unpack into a new folder beside the
archive; name the missing package instead of a shell error). No NOTICE.md row:
no third-party code is used.

What changes against waydots, and why:

| waydots `archiver` | haseen | Why |
|---|---|---|
| tool picked by file extension | type from content (`file --mime-type`) | a misnamed file still unpacks; tested with a zip named `.tar.gz` |
| tar, gzip, unzip, 7z, unrar, unxz … per format | `bsdtar` for everything it reads | one tool, already installed (below) |
| `mkdir -p "${archive%.*}"` then unpack | a folder that did not exist (`name (2)` when it does) | waydots unpacked into an existing folder of the same name and over its files |
| `extract -c` unpacks into the current directory | `-C DIR`, files DIR has are kept | "never spill into the current dir" (task) and never overwrite |
| create: `gum` prompts, tar/tgz/zip/7z, three tools | format from `NAME.EXT`, all written by `bsdtar` | no prompts (scriptable, `--dry-run`), no 7zip needed to write .7z |
| `die "Missing 'tool'"` | names the package, offers `pkg_install` | the haseen way to add a repo package |

## Tools, checked on this host (2026-12-09)

- `pacman -Qo /usr/bin/bsdtar`: "owned by libarchive 3.8.11-2".
  `pacman -Qi libarchive`: Required By includes `pacman` and `mkinitcpio`, so
  every Arch/CachyOS system has bsdtar and bsdcat.
- `bsdtar --version`: "libarchive 3.8.11 zlib/1.4 liblzma/5.8.4 bz2lib/1.0.8
  liblz4/1.11.1 libzstd/1.6.0 …": gzip, xz, bzip2, lz4 and zstd built in.
- `pacman -Si 7zip`: Repository extra, 26.06-1, Provides p7zip.
  `pacman -Si unrar`: Repository extra, 1:7.3.2-1. Both are repo packages, so
  `pkg_install` (pacman) is the right helper, not `pkg_install_aur`.
- `bsdtar -a -cf o.EXT -C … src` for tar.zst, tar.gz, tgz, tar.xz, tar.bz2,
  tar, zip and 7z all exited 0, and `file -b --mime-type` named them
  application/zstd, gzip, gzip, x-xz, x-bzip2, x-tar, zip and
  x-7z-compressed. `7z l -slt` on bsdtar's .7z: `Method = LZMA:23`; with
  `--options 7zip:compression=lzma2`: `LZMA2:23`.

## What `haseen archive extract` does

- **Type by content.** `file -b --mime-type` sorts each archive into bsdtar
  (tar, cpio, zip, jar, ISO, deb, ar), 7z, rar, or compressed. A compressed
  file is a tarball when the start of `bsdcat`'s output is a tar or cpio
  (`o.tar.zst` → application/x-tar; `note.txt.zst` → text/plain), else a lone
  file that is decompressed to `note.txt` beside it. Anything else is refused
  with its MIME type: an allow-list, because bsdtar reads plain text as an
  mtree spec and would "list" it (`bsdtar -tf plain.txt`: "Missing type
  keyword in mtree specification").
- **7z and rar.** 7z (7zip) and unrar are the reference readers and win when
  installed; without them bsdtar takes what it can list; only otherwise is
  the package offered. Rejected: bsdtar first for 7z whenever it lists the
  archive (the task's first idea). A Deflate64 7z made with
  `7z a -m0=Deflate64` lists under `bsdtar -tf` (exit 0), but extraction
  fails: "src/a: Unknown codec ID: 40109". Also, a truncated RAR5 header
  (`Rar!\x1a\x07\x01\x00` and junk) lists nothing and exits 0, so "bsdtar
  reads it" means a non-empty listing. When bsdtar fails on a 7z or rar, the
  error says which package reads more of that format.
- **Destination.** Default: a new folder named after the archive, beside it
  (`photos.tar.zst` → `photos/`, then `photos (2)/`). Never the current
  directory unless asked with `-C .`. `-C DIR` is created when missing.
- **Never overwrite.** bsdtar runs with `-k` (keep existing files), 7z with
  `-aos` (skip existing), unrar with `-o-` (never overwrite); a lone file is
  opened with the shell's noclobber (`set -C`) and the first free
  `name (N)` is chosen. Checked: `bsdtar -xkf o.zip -C k` over a `k/src/a`
  containing `MINE` left `MINE` and exited 0.
- **Missing tools.** `need_tool` prints "7z is not installed; it comes with
  the 7zip package (pacman -S 7zip)", asks (`confirm`), and calls
  `pkg_install 7zip`. Under `--dry-run` the install is printed only
  (`DRYRUN: sudo pacman -S --needed 7zip`), as every helper does. The tool is
  settled before any folder is created, so a declined install leaves nothing.
- `--no-same-owner` keeps files owned by the user even when an archive names
  other owners.

## Path traversal and absolute paths (verified)

A crafted tar (`ok.txt`, `../evil`, `/tmp/abs-evil-haseen`,
`sub/../../evil2`, a symlink `link -> /tmp` and `link/through-link-haseen`)
and a zip (`ok.txt`, `../evilz`, `/tmp/abs-evilz-haseen`), unpacked into
empty folders on this host:

- **bsdtar 3.8.11** without `-P`: "../evil: Path contains '..'",
  "Removing leading '/' from member names" (the absolute entry landed at
  `DEST/tmp/abs-evil-haseen`), "Cannot extract through symlink
  link/through-link-haseen", exit 1. Nothing appeared in `/tmp` or beside the
  archive.
- **7z 26.06** unpacked `../evil` as `DEST/evil` and `sub/../../evil2` as
  `DEST/sub/evil2` (it rewrites rather than refuses), refused to write
  through the link ("Cannot open output file … Not a directory"), and with a
  7z made by `bsdtar --format 7zip @evil.tar` dropped a relative link that
  climbs out ("Dangerous link path was ignored : rel : ../outside") and
  re-rooted an absolute link inside DEST. Containment holds, but entries are
  silently renamed, so haseen lists the names first (`7z l -ba -slt`, whose
  `-ba` hides the archive's own `Path =` header) and refuses an archive with
  an absolute or `..` name before anything is created.
- **unrar** is not installed here, so its own behaviour is not verified.
  haseen does not rely on it: the names (`unrar lb`) get the same check
  first, and `-o-` keeps existing files.

The check (`unsafe_entries`) matches a leading `/` or `\`, a drive path
(`C:\` or `C:/`), and a `..` component with either slash, as zip and rar
names written on Windows use `\`. `c:notes.txt` is an ordinary Linux name
and passes.

Running haseen's extract on the bsdtar-built evil.7z with the real 7z:
"refusing …/evil.7z: these entries would land outside the destination:
../evil sub/../../evil2", exit 1, no folder left.

## What `haseen archive create` does

`haseen archive create NAME.EXT FILE...`: the format follows the suffix
(`.tar.zst`/`.tzst`, `.tar.gz`/`.tgz`, `.tar.xz`/`.txz`, `.tar.bz2`/`.tbz2`,
`.tar`, `.zip`, `.7z`), all written by bsdtar, so creating never needs a
package. Each FILE is stored under its own name (`-C its-parent name` per
FILE), as a file manager's "compress" does. An existing NAME.EXT is refused;
a failed write removes the half-written file, which only this run can have
made (see round 1 below for how that is made true). A name bsdtar would take as an option or as `@archive` is passed as
`./name` (checked: `bsdtar -cf at.tar ./@weird ./-dash` lists both). Archiving
`.` into itself: bsdtar skips the archive ("Can't add archive to itself").

Rejected:
- gum prompts (waydots): not scriptable and not dry-runnable; the desktop
  has no caller that needs them.
- 7z for writing .7z: bsdtar's 7-Zip writer (LZMA2) needs no extra package.
- A `haseen archive` single command with subcommands: haseen's router finds
  `haseen-<group>-<verb>` (`bin/haseen:87-95`) and every group is split that
  way (`haseen capture *`, `haseen share *`); `haseen archive` alone then
  lists both.
- A yazi or menu entry: not asked for, and no obvious place.

## Tests

`tests/test-archive.sh` (real bsdtar and file; skipped with a note where
either is missing): create dry-run purity and exact command; tar.zst round
trip; stored without parent folders; existing archive refused; unknown
format refused; extract dry-run purity; existing folder → `b (2)`, the old
one untouched; zip, 7z and tar.gz round trips; a zip named `.tar.gz`; `-C`
keeps existing files; lone .gz and .zst; plain text refused; the crafted tar
and zip contained (nothing beside the archive, through the link or at the
absolute path); with 7z and unrar off PATH: bsdtar takes a 7z it reads, the
package hint and dry-run install for 7zip and unrar, a declined install,
`--yes` reaching pacman; a 7z whose names climb out refused before `7z x`
with no folder left; an installed 7z wins over bsdtar.

Results: see the pull request and plans/README.md.

## Round 1 review (PR #215, 2026-12-09)

The reviewer asked for three fixes and some nits; all are done.

1. **Two inputs, one stored name.** `create col.tar a/x b/x` stored `x`
   twice and extracting kept one. create now tracks each stored name (after
   `realpath -s`, so `a/./x` is `a/x`) and stops: "two inputs would both be
   stored as 'x'".
2. **A link as the archive's name, and a race.** `realpath -m` resolved the
   last component, so the `-L` test could not see a link: a dangling
   `link.tar -> newtarget.tar` was written through. The name as typed is now
   tested (`-e` or `-L`), `realpath -ms` keeps the link unresolved, and the
   name is reserved before bsdtar runs with `(set -C; : >"$out")`. Checked:
   with noclobber, `: > dl.tar` on a dangling link fails ("cannot overwrite
   existing file") and creates nothing where it points. So the cleanup `rm`
   after a failed bsdtar only ever removes the file this run reserved.
3. **Password prompts.** A header-encrypted 7z (`7z a -psecret -mhe=on`):
   `7z l` printed "Enter password:" and waited, invisible once its output is
   captured; with stdin from /dev/null both `7z l` and `7z x` ended with
   "Break signaled", exit 255. With an empty `-p` `7z l` fails at once:
   "Cannot open encrypted archive. Wrong password?". A contents-only
   encrypted 7z lists, with `Encrypted = +` on each such entry. haseen now
   runs 7z with `-p` and no stdin, refuses either case with one line ("… is
   password-protected; haseen archive does not unpack those"), and passes
   unrar `-p-` (never ask) for `lb` and `x`; unrar's own reaction to an
   encrypted archive is unverified here (not installed), so its listing
   failure names the password case as a possibility. bsdtar, for zip, asks
   for a passphrase on the terminal itself, visibly; that is left as it is.

Nits:
- The drive-path pattern is narrowed as above.
- unrar runs with `-idq` (errors stay visible) instead of `-inul`.
- Names are reserved in the dry run too: `extract c.zip c.tar.gz --dry-run`
  previews `c/` and `c (2)/`.
- A dry run with `file` or bsdtar missing prints the install and stops,
  rather than failing with "command not found".
- With `-C`, the files the destination already has are counted from the
  archive's listing before unpacking ("1 existing file(s) in DIR kept, not
  overwritten"), since bsdtar `-k`, 7z `-aos` and unrar `-o-` say nothing.
- A link given to create is followed (bsdtar `-H`): what it points to is
  stored under the link's name, links inside a folder stay links. Checked:
  `bsdtar -c -H -f h.tar -C ln linkdir` lists `linkdir/` and `linkdir/a`;
  without `-H` it lists `linkdir -> ../src`. Rejected: `-L`, which follows
  every link inside folders too and can pull in a whole tree a link points
  at. The help text says so.
- Real 7z tests, where the host has 7z: a bsdtar-built 7z with the crafted
  names is refused with no folder left; a 7z with a link and a file through
  it writes nothing outside; header- and contents-encrypted 7z are refused
  without a prompt (under `timeout 20`). Stubs cover the same where 7z is
  missing, and an unrar that would wait for a password.
