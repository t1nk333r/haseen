# Plan 277: haseen console, Samba shares and users

## Status

- **Priority**: P3
- **Effort**: M
- **Risk**: MEDIUM. A share can expose more than intended. The fenced
  `share.upsert` below and the shown Unix permissions keep that in view.
- **Depends on**: 275 (the console skeleton), 251 (firewall profiles)
- **Category**: distribution
- **Planned at**: 2026-12-10 (the owner's private notes), imported 2026-12-11
- **State**: IN PROGRESS 2026-12-12 (Phase 2 of plan 275: built and tested
  against a fixture tree with stand-in tools, against the real testparm
  4.25.1 and in headless Helium; mounting a share from another machine is
  left to the lab VM, `sudo` cannot run where it was built)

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

## What is built (2026-12-12)

- **The Sharing page** (`/samba`, `core/console/src/ui.rs` `samba`): the
  server and nmbd's state, one switch pair for both (now, at boot), the
  console's shares with each folder's owner, group and mode in words
  ("owner read and write, group read, others no access"), the shares
  `smb.conf` defines itself (listed, never touched), a form to add or
  change a share with a folder picker, and Samba's users with Enable,
  Disable, Remove and Set the password.
- **Eight verbs** (`core/console/src/samba.rs`): `samba.status`,
  `samba.browse`, `samba.share.set`, `samba.share.remove`,
  `samba.user.add`, `samba.user.remove`, `samba.user.set` and
  `samba.service`. Each change is written to the audit log in words
  ("share media added (/srv/media)"), never with a password; the Activity
  page now says what SSH and Samba changes did instead of their verb names.
- **One file of the console's own.** `share.set` and `share.remove` write
  `/etc/samba/haseen-console-shares.conf` whole (0644), add `include =
  /etc/samba/haseen-console-shares.conf` to the end of `smb.conf` the first
  time (or write a minimal `smb.conf` where there is none: Arch's samba
  ships without one), run `testparm -s`, and put both files back when it
  refuses, or when the share it should load is missing from its output.
  smbd reloads with `systemctl reload smb.service` when it runs.
- **Only what the form writes.** The file is read back strictly: an option
  the page does not write (`preexec`, `root preexec`, `force user`...) means
  the file was edited by hand, and the console changes no share until it is
  put right; the page says so. Values are checked before anything is
  written: names (32 characters, Samba's reserved names and every other
  share's name refused, in any case), folders (plain absolute paths under
  `/home`, `/srv`, `/mnt` or `/media`, not one of those itself, no `%` or
  `\`, a real folder, and the same path once links are resolved), users and
  groups by Unix name rules, the group must exist, and the create mask is
  octal up to 0777.
- **Users** are this machine's people (uid 1000 to 60000). `smbpasswd -a -s`
  gets the password twice on its standard input; `-x`, `-d` and `-e` remove,
  disable and enable; `pdbedit -L -v` lists them, and only the name and the
  disabled flag are kept.
- **The firewall** gets a `samba` profile, firewalld's `samba` service's
  ports: 137 and 138/udp for nmbd's names, 139 and 445/tcp
  (`share/haseen/default/firewall/profiles.tsv`); the page names `haseen
  setup firewall on samba`.
- **The sandbox** widens by `ReadWritePaths=-/etc/samba` and nothing else.

## Decisions and rejected options (2026-12-12)

- **Samba's tools run outside the helper's sandbox**, each in a transient
  unit (`systemd-run --quiet --wait --pipe --collect`) with
  `ProtectSystem=strict`, Samba's own directories writable,
  `PrivateNetwork=yes` and `NoNewPrivileges=yes`. They change user and
  groups even when root runs them (`setresuid`, `setgroups`), which the
  helper's `SystemCallFilter=~@privileged` refuses
  (`systemd-analyze syscall-filter @privileged` lists both). Allowing
  `@setuid` in the helper itself was rejected: every verb would keep it.
- **`systemctl reload smb.service`, not `smbcontrol smbd reload-config`**:
  smb.service's `ExecReload` sends HUP from PID 1; smbcontrol would need
  Samba's messaging sockets from inside the helper's private network.
- **No two-minute rollback.** A share or a user cannot cut the owner off;
  each is undone by changing it back. Every change is still backed up and
  put back when testparm refuses it.
- **testparm's verdict** is its exit code and "Loaded services file OK", as
  smbd's own: testparm 4.25.1 exits 0 on an unknown parameter and smbd
  starts with it (run here against a scratch file), so an old option in the
  owner's `smb.conf` does not block every change. The console's own file
  holds only options it knows.
- **The share name is the key.** Editing keeps the name; renaming is remove
  and add, so the page fixes the name while editing.
- **The picker reads, so it needs a session and its CSRF token but no
  passkey check**; a Tailscale visit without a passkey has no token and
  cannot browse.
- **Guest shares** need `map to guest = Bad User` in `[global]`, which is
  the owner's `smb.conf`: the page warns when a share lets guests in and
  testparm says unknown users are not mapped, rather than editing
  `[global]`.
- **`/run/media` is not a root**: removable drives come and go under it, and
  a share on one would point at nothing once it is unplugged.

## Independent review (2026-12-12)

A fresh reviewer, given the code, ran `systemd-run --wait --pipe` (the
tool's exit code and standard input come through; a killed tool gives 255)
and testparm under the helper's system call filter, and checked that Samba
4.25's lock, state, private and cache folders are inside the transient
unit's writable paths. Each finding is fixed here unless said otherwise:

| # | Finding | Fix | Evidence |
|---|---|---|---|
| 1 | HIGH: `ReadWritePaths=-/etc/samba` is skipped when the folder is missing at start, so with Samba installed after the console, every share failed with a read-only file system until the helper restarted | the console layer makes `/etc/samba` (`CONSOLE_ETC_DIRS`) before the sockets start; a read-only error says to restart the helper | `tests/test-console.sh` "it makes the folders the helper writes into" |
| 2 | MEDIUM: adding the include line left `smb.conf` 0600 (shown by running), so smbclient and the desktop's file managers lost the owner's settings | `smb.conf` keeps its mode; 0644 when the console writes the first one | the binary tests check 0644 after the include and for a fresh `smb.conf` |
| 3 | MEDIUM: `force group` took system groups (root, disk), and a user could later swap the folder for a link that smbd follows | people's groups only (gid 1000 to 60000); never with guests | `samba::tests::checks_names_paths_and_options`; the binary test's `wheel` |
| 4 | MEDIUM-LOW: any stderr line with "unknown parameter", "error" or "failed" refused the configuration, though smbd runs with it | the exit code and "Loaded services file OK" decide | the binary test's `bogus = 1` in `smb.conf` |
| 5 | LOW-MEDIUM: killing a slow `systemd-run` left its unit holding Samba's locks and the one-at-a-time helper | `RuntimeMaxSec=20`, `TimeoutStopSec=5` on every transient unit | — |
| 6 | LOW: `systemd-run` expands `${VAR}` in arguments (shown on systemd 262) | `--expand-environment=no` | — |
| 7 | LOW: a failed restore still said "nothing changed"; a failed reload logged a live share as a failed change | a failed restore is said; a failed reload is a change with a warning the page shows | the binary test's failed reload |
| 8 | LOW: the firewall opened 445 only while nmbd announced names | the profile opens firewalld `samba`'s four ports | `profiles.tsv` |
| 9 | LOW: guests with a list of users looked open and were closed; a comment with spaces at its ends was rewritten every save | both refused | `samba::tests::checks_names_paths_and_options` |

Also from the review: the picker looks at 5000 entries of a folder at most
(a million subfolders filled the helper's 64 MiB), and the binary tests
remove their scratch trees. A testparm that does not load the console's
share (an include line in a section `smb.conf` turns off) is refused and
put back (`samba_writes_a_fresh_smb_conf_and_refuses_an_include_testparm_skips`).

Kept as designed, and said here: the folder check runs when the share is
written, and smbd follows a share folder later swapped for a link. With
system groups refused, whoever connects keeps their own rights there, as
anywhere else on the machine. The picker lists folders in other users'
homes (the helper has `CAP_DAC_READ_SEARCH`); the console's owner is the
machine's.

## The firewall warning (2026-12-17)

The owner shared a folder from the Sharing page on luna, and no other
machine could open it (the owner, 2026-12-17, "Tried to create an smb share
but it did not take"). The share was written and loaded (`testparm -s`
listed it; the audit log has `samba.share.set` at 02:50 and
`samba.user.add` at 02:51). ufw dropped the port: its default input policy
is DROP, haseen's `samba` profile was off (`haseen setup firewall status`),
and the only rules for 445/tcp named an old LAN, an address luna no longer
had and the tunnel's interface under a name it had dropped. The page's
footnote about `haseen setup firewall on samba` was the only clue.

What the page does now (`firewall.rs`):

- The helper adds `firewall` to `samba.status`: whether ufw runs
  (`ufw.service` active and `ENABLED=yes`), its default input policy, and
  the saved rules for 445/tcp from `/etc/ufw/user.rules` and `user6.rules`,
  read from ufw's `### tuple ###` lines (the format
  `ufw/backend_iptables.py` writes). For firewalld it says only whether a
  zone names the `samba` service or the port.
- The helper runs with `PrivateNetwork=yes` and sees no interface or
  address, so the web half adds `net`: interface names from
  `/sys/class/net` and the machine's addresses. A rule naming a missing
  interface, or a destination that is not this machine's, matches nothing.
- The page warns "The firewall blocks Samba" when no live rule allows the
  port, says "Samba is open to some networks only" with each scope when
  only scoped rules do, lists the rules that match nothing now, and offers
  `haseen setup firewall on samba` (without sudo: it refuses root and asks
  for sudo itself). An open port, a DROP-less ufw, or a firewall it does
  not read shows nothing.
- `sys::local_addrs` fell back to nothing in the web half: getifaddrs talks
  netlink, and the unit allows only AF_UNIX, AF_INET and AF_INET6
  (EAFNOSUPPORT under `systemd-run` with the same
  `RestrictAddressFamilies`). It now falls back to SIOCGIFCONF and
  `/proc/net/if_inet6`. The Tailscale door used it for its self-address
  check and refused every request while it failed.

Rejected: running `ufw status` (needs root, netfilter and the network the
helper does not have); judging a rule's source network (whether a remote
network can reach this machine is a routing question the page cannot
answer, so a source is shown, not judged); listing a missing interface's
rule for every port (often a USB link that comes and goes, not about
Samba).

Checked: the crate's 102 unit and 21 binary tests (`firewall::tests`, the
Sharing page test), clippy and fmt; luna's real rules judged by the built
code, also under `systemd-run` with the web half's
`RestrictAddressFamilies`: three live scopes, the stale address and
interface rules listed, the USB links' rules not.
