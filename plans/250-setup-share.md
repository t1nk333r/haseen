# Plan 250: `haseen setup share`, a network share mounted on first use

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: MEDIUM. It writes `/etc/fstab`, and a bad fstab line can stop a
  boot. Mitigated: every line carries `nofail`, a line for a mount point or
  source that is already there is refused, only haseen's marked block is ever
  rewritten or deleted, and a rewrite keeps a dated copy of the file.
- **Depends on**: 041 (upload.toml, whose flat TOML reader this shares)
- **Category**: waydots fold (generic mechanism)
- **Planned at**: 2026-12-09, owner decision (below)
- **State**: DONE 2026-12-09 (branch `setup-share`)

## Decision (owner, 2026-12-09)

> evaluate and take the best of the waydots and bake it inside haseen and
> tell me which is private not to be exposed and then we drop waydots for
> haseen

The owner's dotfiles mount one SMB share with a private fstab snippet and a
setup step that asks for the password. The mechanism is generic; the server
address, share name, mount point and user in it are private and stay out of
haseen. This plan bakes in the mechanism with the values coming from the
user: a private `~/.config/haseen/shares.toml` or the command line.

## What waydots did (read-only reference)

- `lib/smb.sh` (`smb_setup`, waydots branch `haseen`): reads one fstab line
  from a snippet, creates `/etc/samba/credentials/<name>` from a hidden
  prompt only when it is missing (`read -r -s`, then
  `sudo install -m600 /dev/stdin`), skips the prompt with no TTY or under
  `--accept`, appends the line unless a line for the mount point exists,
  then `systemctl daemon-reload` and starts
  `$(systemd-escape -p --suffix=automount "$mp")` unless it is mounted.
- its fstab snippet under `etc/`: the options that proved themselves on the owner's
  machines, kept here as they were: `file_mode=0664,dir_mode=0775,
  iocharset=utf8,vers=3.1.1,nofail,_netdev,x-systemd.automount,
  x-systemd.idle-timeout=600,x-systemd.mount-timeout=30`, with `uid`/`gid`
  fixed at 1000. Its address, share, mount point and user are private and
  are not copied.
- The owner once had a second fstab line for the same mount point; systemd's
  fstab generator then failed at boot (task brief, 2026-12-09). The duplicate
  check below is for that.

## What changed

- `bin/haseen-setup-share` (new): `status` (default), `add NAME` (also
  `apply`), `remove NAME [--purge]`, with `--dry-run`, `--yes`, `--help`.
  - Values: `load_share` (`bin/haseen-setup-share:176`) takes `--source`,
    `--mount`, `--user`, `--vers`, `--domain`, `--options`, each falling back
    to `[NAME]` in `~/.config/haseen/shares.toml` (`HASEEN_SHARES_CONFIG`
    overrides the path). It squeezes runs of `/` in the mount point and in
    the source's path (`squeeze_slashes`, `:167`): `/mnt//a` and `/mnt/a`
    are one mount unit to systemd-escape.
  - `check_values` (`:117`) refuses anything fstab would split into another
    field or option (whitespace, commas, `#`, `..`) or read as an escape (a
    backslash in any value: fstab decodes `\040`-style octal escapes, so the
    written line would name another path than the one compared). It refuses
    `password`, `username`, `credentials`, `uid`, `gid` in `options` in any
    case (mount.cifs reads option names case-insensitively), since fstab is
    world-readable and haseen sets those itself, and `vers`, `domain`
    (`dom`, `workgroup`), which have their own flags (the message names
    `--vers` or `--domain`). `sec=` stays allowed:
    haseen never sets it, and Kerberos needs it.
  - Mount points (`mount_allowed`, `:157`): only a directory below `/mnt`,
    `/media`, `/run/media`, `/srv` or `$HOME`, never one of them itself.
    An allowlist rather than a denylist of system paths: an automount over
    `/home`, `/etc` or `/usr/lib/x` hides the files below it, and a denylist
    would have to name every such path (`/var/lib`, `/boot/efi`,
    `/run/user/…`) and still miss the next one. These five are where
    removable and network mounts go (FHS 3.0 §3.11 `/media`, §3.12 `/mnt`,
    §3.17 `/srv`; udisks mounts under `/run/media`), plus the user's own
    files.
  - Options: `share_options` (`:199`) — `credentials=<file>,uid=$(id -u),
    gid=$(id -g)` and waydots' options above, `vers` defaulting to 3.1.1,
    then `domain=` and the user's `options` when given.
  - Password: `read_password` (`:359`) reads `--password-file`'s first line
    (warning when the file is readable by group or others) or a hidden
    prompt (`read -r -s`), before any change is made (`:484`), so a refusal
    changes nothing. With no terminal and no password file it refuses,
    naming `--password-file` (under `--yes` too). It is kept in
    `_haseen_share_pw`, unset and un-exported at start (`:354`) and unset
    after the write, so an exported `PASSWORD` (or that name) in the
    caller's environment never carries it into a child's environment. It
    reaches root on stdin (`printf`, a builtin, piped to `write_root_file`,
    `:396`): it is in no argv. A dry run never asks and prints
    `password=<password hidden>`. `--keep-credentials` reuses the file an
    earlier `add` wrote, so a changed option can be applied unattended.
  - Credentials: `/etc/samba/credentials` is made 0700 root first, then
    the file is written 0600 by root, so it is never readable by anyone
    else, even between `tee` and `chmod` (`write_credentials`, `:384`).
  - fstab is read through `sysroot_path /etc/fstab` only (`fstab_read`,
    `:220`). Strings reach awk through `ENVIRON`, never `-v`, which would
    decode backslash escapes. `fstab_problem` (`:231`) refuses a begin
    marker without its end or a second begin marker for the same name, in
    add and remove (status reports it). `fstab_conflict` (`:282`) finds any
    active line outside this share's block whose source or mount point is
    the same once runs of `/` are squeezed and a trailing `/` dropped,
    haseen's other blocks included; one refuses the share before anything
    changes.
  - A missing block is appended, on a fresh line and with nothing else
    added (`append_root_file`); one that differs from what the values give
    is replaced where it stands (`fstab_split … replace`, `:260`) after a
    copy `/etc/fstab.haseen-bak-<date>-<time>.<nanoseconds>`
    (`fstab_backup`, `:306`; two runs in one second keep both); an equal one
    is left. `fstab_compose` (`:318`) reads the new content whole, before
    anything changes (writing truncates the file the split reads, and
    remove composes before it stops the units), and keeps every byte
    outside the block: blank lines, trailing blank lines and a missing final
    newline. Every read of fstab is checked (`fstab_unreadable`, `:244`):
    a failed read stops the command with "nothing written" instead of
    passing for "no block" (add would append a second one) or for an empty
    file, and an empty result for a file that was not empty is refused
    (`:324`). `fstab_commit` (`:331`) writes it. add then remove gives back
    a file that ended in a newline byte for byte; one that did not keeps
    the newline add put after its last line, so the block could start on a
    line of its own.
  - Then `run_root mkdir -p` the mount point when missing,
    `run_root systemctl daemon-reload` and
    `run_root systemctl start <escaped>.automount` (`:518`), skipped while
    the path is already mounted (systemd refuses an automount over a mount).
  - `remove` stops `<escaped>.automount` and `.mount` (`:536`), writes
    fstab without the block, and keeps the credentials file unless
    `--purge` (`:543`). With no block of its own it changes nothing: a line
    haseen did not write is never touched.
  - `status` lists each share in shares.toml or with a haseen block:
    source, mount, whether fstab has haseen's block (and whether it matches
    the config), another line, a broken block, or none, and
    `systemctl is-active` of the automount.
- `share/haseen/lib/flat-toml.sh` (new): `flat_toml_get` is
  `bin/haseen-upload`'s former `cfg` reader moved unchanged (it now calls it,
  `bin/haseen-upload:78`), plus `flat_toml_sections`. No new dependency.
- Docs: `docs/architecture.md` §2 row for the fstab blocks and credentials
  files; the end-user skill's example requests.

## Review round 1 (2026-12-09)

The first review asked for: system directories refused as mount points;
repeated slashes and backslash escapes closed as ways round the duplicate
check; the password kept out of an exported `PASSWORD`; remove exact byte
for byte; a doubled block refused; case-insensitive option checks with
`vers`/`domain` reserved; a warning for an open password file; a backup
name that two runs in one second do not share. All are in the list above,
each with a test. Writing the round's byte-for-byte test found a real bug:
the first `fstab_replace` piped the split straight into `sudo tee
/etc/fstab`, which can truncate the file before the split has read it; the
content is now read whole first.

Refusing the same source at a second mount point is deliberate: fstab
allows it, but one share mounted at two places under one set of
credentials is more likely a stale line than a wish, and the user can
still write such a line by hand.

## Review round 2 (2026-12-09)

The second review found data loss: `content="$(fstab_split …; printf x)"`
printed the sentinel even when the split failed, so a failing awk produced
an empty `/etc/fstab` and the command still said "removed" (the reviewer
turned a 376-byte fstab into 0 bytes with an awk stub that exits 2). The
sentinel now follows `&&`, the status is checked with `|| fstab_unreadable`
rather than left to errexit, an empty result for a non-empty file is
refused, and the block, marker and duplicate reads stop on failure too.
The rewrite is composed before any change, so a failure runs nothing as
root. Two nits: the round-trip comment and this plan claimed a missing
final newline survives add then remove (it cannot: add's newline stays on
the line before the block), and `dom`/`workgroup` in `--options` named
flags that do not exist; both corrected.

## Review round 3 (2026-12-09)

`fstab_read` returned success for a file it could not read (`[[ -r ]] &&
cat; return 0`), so an fstab with mode 000 or a directory at its path read as
empty: `add` missed a foreign line for the same mount point and appended a
second one. A missing fstab is still empty; one that exists and cannot be
read now fails, and every caller's `fstab_unreadable` stops. Two nits: the
conflict scan ended its awk with `exit`, which closed the pipe on a long
fstab and turned a conflict into "could not read" (now it reads to the end),
and `status` read the block names through a process substitution whose
failure looked like no shares (now read first and checked). Tests: a mode-000
fstab (skipped as root), a directory at the path for `add` and `status`, and
a 6001-line fstab with an early conflict; all eight checks fail on the
round-2 script.

## Evidence

- `tests/run.sh tests/test-share.sh`: 191/191. Cases: the dry-run plan
  (pacman, credentials 0700/0600 with the password hidden, the block with
  the exact options, mkdir, daemon-reload before the automount start),
  values from shares.toml with flags overriding, refused values (spaces,
  backslashes in source, mount and user, a password in options in three
  cases, `vers=`/`Domain=` in options; `sec=krb5i` taken), mount points
  (`/home`, `/etc`, `/usr/lib/nas`, `/mnt`, `/boot/efi`, `/var/lib/nas`,
  `/run/user/1000/nas` and `$HOME` refused; `/mnt/share`, `/media/nas`,
  `/run/media/alice/nas`, `/srv/nas`, `$HOME/nas` taken), a foreign line on
  the mount point or the source, with or without repeated slashes, and
  another haseen block on the same source refused with nothing run, an
  equal block left alone, a differing block replaced in place, an
  unterminated or doubled block refused, a real run whose sudo stub logs
  argv and environment (with `PASSWORD=envleak` exported: the password in
  neither, nor in the output; on tee's stdin with `chmod 0600`), an open
  password file warned about, `--yes` with no terminal and no password file
  refused with nothing run, an empty password refused, remove leaving every
  other line, `--purge`, remove with only a foreign line, status, and a sudo
  stub that applies the writes to the sysroot: add, rewrite and remove give
  back a file with trailing blank lines byte for byte (`cmp`), remove on a
  file without a final newline keeps it missing, and the backup name
  carries nanoseconds. Round 2: an awk stub failing in the rest, replace,
  block or marker read makes remove, a rewrite, add and status fail with
  "nothing written", run nothing as root and leave fstab byte for byte
  (`cmp`); with the round-2 fix taken out (the sentinel after `;`), remove
  and the rewrite fail those checks. Removing a block that is the whole
  file is refused, and `dom=`/`workgroup=` name `--domain`.
- `tests/run.sh tests/test-capture-upload.sh` (the moved reader): 361/361.

## Rejected

- A denylist of system paths for mount points: see the allowlist above.
- `x-systemd.requires=network-online.target` from the waydots line: CIFS is
  a network file system, which systemd orders after and pulls in
  `network-online.target` by itself (systemd.mount(5), "Default
  Dependencies"); `_netdev` is kept as the explicit marker.
- Creating the credentials file only when it is missing (waydots): the
  directory is root-only, so seeing whether the file exists needs root in a
  probe, which a dry run must not run. `add` writes it each time;
  `--keep-credentials` is the explicit "it is there already".
- The password in shares.toml or a `--password VALUE` flag: it would sit in a
  user file or in argv and `/proc/<pid>/cmdline`.
- Escaping spaces in a source or mount point as `\040`: refused instead, with
  every backslash; the check is simpler and nothing haseen writes then needs
  unescaping.
- Rewriting a differing block at the end of fstab: replaced where it stands,
  so the file's order is the user's.
- A new TOML parser or jq: shares.toml is flat, like upload.toml.
- A menu entry under Setup › Network: a share needs a name and values, so it
  would only open a terminal; no new on-screen element without a reason.
- Re-running inside a floating terminal when there is no TTY
  (`in_floating_terminal`): a scripted `--yes` run must refuse, not open a
  window.

## Left out

- Atomic fstab writes (a temporary file and a rename): `write_root_file` in
  `share/haseen/lib/common.sh` writes in place with `tee`; making it atomic
  is a change to the shared helper for every caller, left as a follow-up.
  The dated backup taken before every rewrite covers a write cut short.
- Guest shares (no username): `username` is required. Kerberos goes through
  `--options sec=krb5i` (taken, tested) with the user name; the credentials
  file still holds a password line then, which mount.cifs ignores.
