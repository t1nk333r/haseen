# Plan 277: haseen console, Samba shares and users

## Status

- **Priority**: P3
- **Effort**: M
- **Risk**: MEDIUM. A share can expose more than intended. The fenced
  `share.upsert` below and the shown Unix permissions keep that in view.
- **Depends on**: 275 (the console skeleton), 251 (firewall profiles)
- **Category**: distribution
- **Planned at**: 2026-12-10 (the owner's private notes), imported 2026-12-11
- **State**: PLANNED 2026-12-11 (Phase 2 of plan 275)

## What it does

- Shares live in one managed file, `/etc/samba/haseen-console-shares.conf`,
  pulled in by an `include =` line in `smb.conf`. Registry mode (an opaque
  `.tdb`) and usershares (non-root only) are rejected.
- Each change builds a candidate file, checks it with `testparm -s`, writes it
  and runs `smbcontrol smbd reload-config`.
- The form has the name, the path (a folder picker), read-only, guest, valid
  users, force group and create mask. The page shows the path's Unix
  permissions, because Samba can't grant more than Unix does.
- `share.upsert` accepts paths only under `/home`, `/srv`, `/mnt` and
  `/media`. It refuses `/` and any symlink that escapes those, and it rejects
  the `preexec`, `postexec` and `root *` options.
- Users: `smbpasswd -a -s`, `-x`, `-d` and `-e`, listed with `pdbedit -L`.
- The units are `smb` and `nmb`. `samba` must already be installed. The
  helper never installs packages and tells the owner how to install it.
  The share's LAN port opens only on request, through a firewall profile.

## Done when

`testparm` is clean, and a share mounts from another machine.
