# Plan 296: three root and permission gaps from the security audit

## Status

- **Priority**: P1
- **Effort**: S
- **Risk**: LOW. `haseen setup battery-limit on` and `haseen setup
  sleep-stats on` now refuse to run from a checkout, as the greeter, the
  splash unit and the pacman hooks already do. An installed haseen (owned by
  root, `./install.sh`) behaves as before. `write_root_file` prints the same
  dry-run lines. wootingd no longer starts without `XDG_RUNTIME_DIR` or
  `WOOTINGD_SOCKET`, which its systemd user unit always has.
- **Depends on**: 060 (battery limit), 101 (`root_trusted_haseen`), 111,
  185 (`write_root_file`'s parent), 099 (wootingd), 213 (the rule and sleep
  stats), 264 (`_as_root`)
- **Category**: security
- **Planned at**: 2026-12-16, the "This week" lane's security audit
- **State**: IN PROGRESS 2026-12-16

## 1. Root hooks ran `haseen` from PATH

Four files run haseen as root on an event, and each looked it up on PATH
(origin/main 49fffd57):

- `share/haseen/systemd/system/haseen-charge-limit.service`:
  `ExecStart=/usr/bin/env haseen battery limit restore` (boot), and
  `ExecStop` (shutdown);
- `share/haseen/systemd/system-sleep/haseen-charge-limit` and
  `haseen-sleep-stats`: `PATH=${PATH:+$PATH:}/usr/local/bin:/usr/bin exec
  haseen …` (every resume, and before every sleep);
- `share/haseen/default/udev/90-haseen-charge-limit.rules:12-13`:
  `/usr/bin/env … PATH=/usr/local/bin:/usr/bin:/bin haseen battery limit
  rearm` (a charger going offline, a full battery).

`bin/haseen-setup-battery-limit:71-73` and `bin/haseen-setup-sleep-stats`
copied them with `install_root_file` and checked nothing. Root resolves
`/usr/local/bin/haseen`, and the router as root takes its tree from its own
`readlink -f` (`bin/haseen:14-19`). If that link, or any directory on the
way, leads into a tree a user can write (a checkout linked into
`/usr/local/bin`), that user is root at the next boot, sleep or power change.
The pacman hooks (secureboot, Omarchy guard), the splash unit and the greeter
already refuse that case with `root_trusted_haseen`
(`share/haseen/lib/common.sh:200`) or `root_trusted_exec`/`root_trusted_dir`
(`share/haseen/lib/greeter.sh:84`).

**Change**, the same approach those callers use:

- The four files carry `@HASEEN_BIN@`, which the setup fills in with this
  tree's router by absolute path, links resolved, as the greeter does
  (`greeter_command`). The new `share/haseen/lib/root-hooks.sh` holds the
  shared steps: `haseen_router`, `root_hook_render`, `root_hook_current`,
  `root_hook_trusted` and `root_hook_install`. The router prepends its own
  `bin/` to PATH, so the commands it runs are found next to it. The hooks
  keep systemd's PATH, or fall back to `/usr/bin:/bin`, for the tools.
- `root_hook_trusted ROUTE DIR...` runs `root_trusted_haseen` on the router,
  `haseen-ROUTE`, `share/haseen` and each DIR that command sources. It also
  refuses a router path with a character that a unit's `Exec`, a udev `RUN`
  or the `sed` could not carry as one word. The battery limit checks
  `battery-limit lib layers/base`, because `bin/haseen-battery-limit` sources
  `lib/common.sh`, `lib/terminal.sh` and `layers/base/lib.sh`. Sleep stats
  checks `battery-sleep lib`.
- `on` runs that check before it asks, and dies with the reason and what to
  do, as `haseen setup greeter haseen` does. A stale install (files that
  are not what this tree renders) does not count as "already on".
- A hidden `refresh` verb rewrites only the installed files that differ, and
  enables nothing new. Migration `1797370488-root-hooks-by-path.sh` runs it
  for both setups, so a machine set up before this plan gets the path. From a
  tree that root may not run, `refresh` warns with what to do (install as
  root, or turn it off) and changes nothing.
- The `sudo() { "$@"; }` shims in `bin/haseen-battery-limit` and
  `bin/haseen-battery-sleep` are gone. Every root step there goes through
  `run_root` or `write_root_file`, and `_as_root` (plan 264) already runs
  those directly as root.

Rejected:

- **Pin `/usr/local/bin/haseen` in the files and check it at run time.** The
  check would run inside the code it is meant to vet. A check at write time,
  with the absolute path frozen in a root-owned file, matches the other root
  callers.
- **Let the migration remove the hooks where the tree is untrusted.** That
  would silently turn off a battery limit restore the owner chose. The
  migration warns and names `haseen setup battery-limit off`. `install.sh`
  installs haseen as root, so an installed tree passes.
- **`# haseen:seal run` on the migration.** Only `haseen setup … on` puts
  these files on a machine, and the first account to run it is the one whose
  ledger runs the migration. Sealing it would also change the fixed sealed
  list in `tests/test-migrate.sh`.

## 2. `write_root_file` had a mode race

`share/haseen/lib/common.sh:358-369` (origin/main) ran `tee DEST` and then
`chmod MODE DEST`. Under the usual umask a new sudoers drop-in
(`bin/haseen-setup-passwordless-sudo:64`, `bin/haseen-installer:228,302`,
0440) or a 0600 record (`bootmenu`, the credential store) was 0644 until the
chmod. A root caller (plan 264) also keeps its own umask, and a caller under
umask 000 got 0666: a sudo that logged DEST's mode before the chmod read
`666` against origin/main's `common.sh`.

**Change** (`write_root_file`, `share/haseen/lib/common.sh:366`): before
`tee`, a root `sh` under `umask 077` creates a missing DEST empty and 0600,
or sets an existing one to MODE. Root can see the file even in a directory
this user cannot list, such as `/etc/sudoers.d`. Then a plain `tee DEST`
writes into that file, which keeps its mode, and the final `chmod MODE`
follows. That shell reads no stdin (`</dev/null`), so the content still goes
to `tee`. The dry-run lines are unchanged.

A first version ran `tee` itself inside the `umask 077` shell. The affected
run then failed `tests/test-omarchy-remove.sh`, `tests/test-share.sh` and
`tests/test-omarchy45-boot.sh`, whose sudo stubs capture the content when
the command is `tee`. With the create step separate, only the exact-order
check in `tests/test-omarchy45-boot.sh` needed a change: it now leaves the
step out, as it already leaves out `install -d` and `chmod`.

Rejected:

- **`install -m MODE /dev/stdin DEST`.** On a DEST that already exists it
  writes a new file and renames it over DEST. That replaces a link, such as
  a stowed `/etc` file, and drops DEST's owner and ACLs, which `tee` keeps.
- **A temporary file and `mv`.** Same objection, and it leaves files behind
  in `/etc/sudoers.d`, where sudo reads every file that has no dot in its
  name.

## 3. wootingd's socket fell back to a predictable path

`core/wootingd/src/main.rs:673-681` (origin/main) used
`/tmp/wootingd-UID.sock` when `XDG_RUNTIME_DIR` was unset. Another user could
create that name first. The socket was also never chmodded (`:967`), so it
had the umask's mode, while the sidecar sets 0600
(`core/sidecar/src/server.rs:189`).

**Change**:

- `socket_path` (`main.rs:677`) returns an error, and the daemon exits 1,
  when neither `WOOTINGD_SOCKET` nor `XDG_RUNTIME_DIR` is set (empty counts
  as unset).
- `check_socket_path` (`main.rs:691`) refuses three cases before anything
  is removed or bound: a directory owned by anyone but this user or root, a
  directory its group or others can write (sticky `/tmp` included), and an
  existing name that is not this user's own socket.
- `bind(2)` runs under `umask(0o177)`, and the socket is then set to 0600
  (`main.rs:1014-1032`). If that chmod fails, the daemon removes the socket
  and exits.
- The clients (`share/haseen/lib/wooting.sh`, `WootingLink.qml`) fall back
  to `/run/user/UID/wootingd.sock`, never `/tmp`.

Rejected: **a private 0700 `/tmp/wootingd-UID/`.** Another user can take
that name first too, so the daemon would have to refuse it anyway. Every
session that runs wootingd (its systemd user unit) has
`XDG_RUNTIME_DIR`.

## Evidence

- `cargo build --locked` and `cargo test --locked` for `core/wootingd`:
  `test result: ok. 60 passed; 0 failed` (two new tests:
  `socket_path_is_private`, `socket_path_has_no_shared_fallback`).
- `tests/test-wootingd.sh` checks that the socket is 600, that the daemon
  refuses to start without `XDG_RUNTIME_DIR` or in a 1777 directory, and
  that it leaves a regular file in place. Run from a short path:
  `/tmp/h296 → this worktree`. This worktree's own path makes the test
  socket's path longer than `sun_path` allows (`path must be shorter than
  SUN_LEN`), on `main` too.
- `tests/test-battery-limit.sh` 80/80:
  - setup refuses from a checkout and plans nothing;
  - from a planted root-owned tree (`root_stat`), it writes all three files
    with `$ROUTER` and nothing else;
  - a group-writable `layers/base/lib.sh` is refused and named;
  - `refresh` and the migration rewrite only stale files, and an untrusted
    `refresh` warns.
- `tests/test-omarchy46-battery.sh` 143/143: the same checks for the rule
  and sleep stats, plus a group-writable `haseen-battery-sleep`.
- `tests/test-core.sh` 176/176: under umask 000, a new 0440 file is 600 at
  the final chmod, and an existing 0644 file is narrowed before it is
  rewritten. Both checks fail on origin/main's `common.sh`, where the mode
  before the chmod is 666 for the new file and 644 for the existing one.
