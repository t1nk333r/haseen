# Plan 251: `haseen setup firewall`, named inbound firewall profiles

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: LOW. A new opt-in command; nothing runs it at install. `haseen
  setup sshd`, `haseen setup kdeconnect` and the mobile layer now tag their
  ufw rules and follow an optional scope; with no `firewall.toml` they open
  the same ports as before.
- **Depends on**: 040 (mobile layer), 098 (setup kdeconnect), 185 (setup sshd)
- **Category**: waydots fold, wave 1
- **Planned at**: 2026-12-09, owner decision (below)
- **State**: DONE 2026-12-09 (branch `setup-firewall`)

## Decision (owner, 2026-12-09)

> evaluate and take the best of the waydots and bake it inside haseen and tell
> me which is private not to be exposed and then we drop waydots for haseen

waydots is the owner's private dotfiles repository. This plan takes the
generic part of its firewall allow-list, `.local/share/waydots/lib/firewall.sh`
and `.local/share/waydots/packages/ufw.txt` (read with `git --git-dir=<yadm
repo> show haseen:<path>`), into haseen.

## What haseen had

- The base layer sets ufw to deny incoming and allow outgoing, and leaves an
  enabled firewalld in charge (`share/haseen/layers/base/layer.sh:70-83`; the
  firewalld guard at `:71-73`).
- `haseen setup sshd` opened `22/tcp` from everywhere when ufw was installed
  (`bin/haseen-setup-sshd`, the old `run_root ufw allow 22/tcp` after
  `systemctl reload-or-restart`).
- `haseen setup kdeconnect on` and the mobile layer opened 1714:1764 tcp and
  udp (`bin/haseen-setup-kdeconnect`, the old `on()`;
  `share/haseen/layers/mobile/layer.sh` `mobile_apply_firewall`).
- No LocalSend, Syncthing or mosh rule anywhere (`git grep -n -e 53317 -e
  22000 -e 21027 -e 60000 origin/main -- bin share` on `ad55f6db` finds only
  unrelated timer and UID constants), and mDNS only as one of Sunshine's
  ports (`share/haseen/omarchy/bin/omarchy-install-service-sunshine:23`).

## What waydots did, and what its audit found

`lib/firewall.sh` read `packages/ufw.txt` and ran `sudo ufw allow <rule>` for
each line, then `ufw --force enable`. Its list: `22/tcp`, the `mosh` and
`syncthing`/`syncthing-gui` ufw app profiles, Steam's game and query ranges,
STUN 3478/udp, and three commented-out unidentified ports.

Findings fixed here by design:

1. **App profiles silently skipped.** `firewall_rule_kind` answers `invalid`
   for `syncthing` when `/etc/ufw/applications.d` has no such profile, i.e.
   whenever syncthing is not installed yet, and the loop only warns. haseen's
   profiles are ports (22000/tcp, 22000/udp, 21027/udp), not ufw app names.
2. **LocalSend 53317 tcp+udp was missing** (the file's header says Omarchy
   opened it; on CachyOS nothing does).
3. **No scoping.** Every rule was from anywhere, SSH included. haseen scopes a
   profile to interfaces and IPv4 networks from a private file.
4. **firewalld ignored.** waydots only knew ufw. haseen uses firewalld's
   services when firewalld is in charge, and refuses a scope it cannot express.
5. **Rules not removable.** waydots had no way to take a rule back. haseen's
   rules carry `comment 'haseen:<profile>'`; `off` deletes those and nothing
   else.

## What this adds

- `share/haseen/default/firewall/profiles.tsv` (haseen-owned): name, rules,
  firewalld service, description. kdeconnect 1714:1764 tcp+udp; syncthing
  22000/tcp, 22000/udp, 21027/udp; localsend 53317 tcp+udp; mdns 5353/udp;
  mosh 60000:61000/udp; ssh 22/tcp.
- `share/haseen/lib/firewall.sh`: the profile table, `firewall.toml` reader,
  backend detection, ufw and firewalld appliers, status.
- `bin/haseen-setup-firewall [status|list|on PROFILE...|off PROFILE...]`
  with `--dry-run`, `--yes`, `--help`.
- `~/.config/haseen/firewall.toml`, never seeded, private:
  `lan = ["192.0.2.0/24"]`, `interfaces = ["tailscale0"]`, and `[profile]`
  sections that replace both for one profile. The two keys are a union, not
  an intersection: a packet is allowed when it comes from any listed network
  OR arrives on any listed interface (one rule each, below).

### How it works

- **Backend.** firewalld when `firewalld.service` is enabled, the base layer's
  own test (`unit_enabled`, `share/haseen/layers/base/lib.sh:14-18`), else ufw
  when `/usr/bin/ufw` or `/etc/ufw/ufw.conf` exists, else none. None is an
  error with a pointer to `haseen layer apply base`; nothing is installed.
- **ufw rules.** Unscoped: `ufw allow P/proto comment haseen:<p>`. Scoped:
  `ufw allow in on IFACE to any port P proto X comment haseen:<p>` per
  interface and `ufw allow from CIDR to any port P proto X comment ...` per
  network, so `lan` and `interfaces` together give one rule per network
  (any interface) plus one per interface (any source, v4 and v6): either
  admits a packet. `ufw` takes the comment as a word, so the argv carries no
  quotes (the test checks the comment reaches sudo as one argument).
- **Reading back.** ufw writes each rule as `### tuple ### action proto dport
  dst sport src direction[_iface] comment=<hex>` in `/etc/ufw/user.rules` and
  `user6.rules` (`/usr/lib/python3.14/site-packages/ufw/backend_iptables.py`
  lines 866-897; the comment is `binascii.hexlify` of the text, `util.py`
  1076-1082). Both files are 0644 (`stat` on this host: `644 root
  /etc/ufw/user.rules`), so status reads them through `sysroot_path` with no
  root. A rule's key is proto, port, source and interface; the v4 and v6
  tuples of one rule collapse into one key, and one `ufw delete` removes both.
- **Idempotent.** `on` adds only keys not already tagged, then deletes tagged
  keys the current scope no longer wants (adds first, so narrowing SSH to a
  scope never closes it in between). `off` deletes only tagged keys; off
  twice prints "already off" and runs nothing.
- **The user's rules are never replaced.** ufw's `UFWRule.match` answers -2
  for a rule that differs only in comment and -1 for one that differs in
  action or log type, and `set_rule` replaces the stored rule in both cases
  (`backend_iptables.py` 1049-1057), so a plain `ufw allow` over a user's
  `limit 22/tcp` or `deny 22/tcp` would silently turn it into haseen's, and
  `off` would then delete it. Before adding, `on` looks for a rule with the
  same proto, port, source and interface that is not haseen's: an allow is
  left as it is ("your own rule ... stays", and `off` leaves it); a limit,
  deny or reject refuses the profile, naming the rule and the `ufw delete`
  that removes it. Conflicts are checked for every profile of the call before
  any rule changes.
- **Rules from before this plan.** The old `haseen setup kdeconnect on` wrote
  `comment 'KDE Connect'`. That exact comment on exactly kdeconnect's unscoped
  tuples counts as haseen's: `off` removes those rules, `on` retags them
  (delete, then add with `haseen:kdeconnect`), `status` says they predate
  this plan. The old `haseen setup sshd` wrote a bare `ufw allow 22/tcp`;
  that is indistinguishable from the user's own, so it stays theirs: `status`
  and `off` name it as an untagged rule matching the profile with the
  command that removes it, and `on` with a scope warns by name that this wide
  rule is still open and prints `sudo ufw delete allow 22/tcp`. haseen does
  not delete it (the rule above).
- **Unreadable rule files** (a distribution shipping them 0640; Arch ships
  0644): `status` warns that existing rules cannot be seen; `on` and `off`
  refuse and change nothing (`on` could otherwise replace a limit or deny
  haseen cannot see, since ufw reads the file as root).
- **A key shared with the user.** ufw deletes a rule's v4 and v6 tuples
  together, so where haseen's tag sits on one family and the user's untagged
  rule on the other, `off` and a scope change leave the key and say why.
- **Status.** `on` (with its scope), `off`, "not the scope in
  firewall.toml" when haseen's rules exist but differ from what the file now
  asks, or the pre-251 note; under each profile, the user's rules on its
  ports. firewalld: `on`, `off`, `part`.
- **firewalld.** `firewall-cmd --permanent --add-service=` for kdeconnect,
  syncthing, mdns, mosh and ssh, which upstream ships
  (`firewalld/config/services/{kdeconnect,syncthing,mdns,mosh,ssh}.xml`,
  fetched 2026-12-09: syncthing is 22000/tcp, 22000/udp, 21027/udp; mosh
  60000-61000/udp; mdns 5353/udp; ssh 22/tcp; kdeconnect 1714-1764 both).
  LocalSend has none (`localsend.xml` is a 404), so its ports go in with
  `--add-port`. Changes go to the default zone, then one `--reload`. State is
  read from `/etc/firewalld/zones/<zone>.xml` or the shipped
  `/usr/lib/firewalld/zones/<zone>.xml`. firewalld has no tags, so `off`
  removes the service or port from the zone even when the user added it, and
  `status` reports a service the user added (or the zone ships, such as ssh
  in `home`) as on; `--help` says both.
- **Scope under firewalld is refused**, naming the profile and the scope:
  firewalld scopes by zone, not by rule source, so opening the profile would
  open it to every network the zone covers. An empty `[profile]` section
  opts that profile out of the scope.
- **Validation.** Profile names `^[a-z][a-z0-9-]*$`, rules
  `PORT[:END]/tcp|udp` within 1-65535. Interfaces
  `^[A-Za-z0-9][A-Za-z0-9_.-]{0,14}$` (ufw's own rule: under 16 bytes, no
  `/`, `:`, `!` or space, `ufw/common.py` `set_interface`). Networks are IPv4
  `a.b.c.d/N`, N 1-32, octets without leading zeros, host bits zero (ufw
  rewrites `192.0.2.5/24` to `192.0.2.0/24`, so another spelling would never
  match its stored tuple). Unknown keys, sections that name no profile and
  anything but a one-line array of quoted strings stop with the line number.

### The commands that moved onto it

- `haseen setup sshd`: opens the ssh profile (and its scope) when ufw or
  firewalld is there; a bad `firewall.toml` stops before sshd is touched; a
  refused scope under firewalld leaves sshd on and warns that port 22 was not
  opened. Before: `ufw allow 22/tcp` unscoped.
- `haseen setup kdeconnect on|off|status`: the kdeconnect profile. The
  comment changes from `KDE Connect` to `haseen:kdeconnect`
  (`tests/test-omaconnect.sh` updated; it now reads a fixture sysroot instead
  of the live machine, which the old `have ufw` check never needed).
- The mobile layer keeps its own presence check (it accepts a hand-written or
  untagged rule, `share/haseen/layers/mobile/mobile.sh`
  `mobile_ufw_rule_present`) and its firewalld home-zone policy; its ufw rules
  now carry `haseen:kdeconnect`, and a scoped kdeconnect profile goes through
  the library instead. `tests/test-mobile.sh` passed unchanged.
- `omarchy-remove-security-sshd` also removes haseen's ssh rules, scoped ones
  included (`firewall_ufw_off ssh || true`, so a failed delete does not skip
  the authorized-keys question), before Omarchy's standard ones.
- The mobile layer's `mobile_ufw_rule_present` is anchored on the whole
  iptables line: ufw writes `-i IFACE` before `-p` and `-s CIDR` after the
  ports (`ufw/common.py` `format_rule`, lines 116-136), and a scoped rule left
  by `haseen setup firewall` must not count as the wide one when the layer
  runs unscoped.

## Private, not in haseen

waydots' list held no LAN addresses or host names; the owner's scope (which
networks and interfaces SSH answers on) goes in their own
`~/.config/haseen/firewall.toml`, which haseen never writes. Tests and docs
use RFC 5737 networks (192.0.2.0/24, 198.51.100.0/24, 203.0.113.0/24).

## Rejected

- **ufw app profiles** (`ufw allow syncthing`): skipped silently when the
  package is missing (finding 1), and firewalld has no equivalent.
- **Syncthing's GUI 8384, STUN 3478, Steam's ranges**: the task excluded
  them; the GUI is local by default, and game ranges belong to a game layer.
- **Opening a scoped profile wide under firewalld**, or translating the scope
  into rich rules: rich rules per source would work but are a second rule
  language to read back; zones are firewalld's answer, and the refusal says so.
- **IPv6 networks in `lan`**: ufw rewrites their spelling too, and checking
  canonical form needs a full parser; an interface scope (tailscale0) covers
  both families.
- **A general TOML parser, or reusing the install picker's reader**: haseen's
  one TOML reader is `_picker_toml_list` in `share/haseen/lib/install-picker.sh`
  (`install.toml`, the same flat subset of one-line string arrays this file
  uses). It accepts unquoted words and skips lines it does not know, which is
  right for a remembered choice and wrong for a firewall scope, and it comes
  with `lib/layers.sh`. `firewall.toml` has two keys; its reader accepts
  exactly them and stops on anything else.
- **Enabling ufw** from this command: the base layer owns that; this command
  warns when ufw is installed but not enabled.
- **Moving the mobile layer fully onto the library**: its presence check
  accepts rules haseen did not tag, and its firewalld path is the home zone,
  not the default; both are tested behaviour, so it only tags and scopes.

## Review round 1 (PR #213)

Three should-fix items and five nits, all taken: the user's rules are not
replaced, legacy rules are recognised, the union is stated everywhere,
firewalld's untagged behaviour is documented, the remover tolerates a failed
delete, `firewall_parse_array` splits with `read -a` (no globbing), an
unreadable rule file is a warning or a refusal, and the mobile probe is
anchored. Fixtures `firewall-ufw-limit-ssh`, `firewall-ufw-bare-ssh` and
`firewall-ufw-legacy-kdeconnect` pin them.

## Review round 2 (PR #213)

Approved, with nits. Two taken because they could touch the user's rules: a
key with both a haseen tuple and a user tuple (one family each) is never
deleted, and `on` refuses an unreadable rule file as `off` does. Left as
they are: the legacy retag deletes then adds (a moment with the range closed,
once per host), `status` printing `off` beside a note for a user allow on a
scoped key, and the mobile layer's own unscoped path having no conflict
check (plan 040's behaviour, unchanged here).

## Tests

`tests/test-firewall.sh` (new): fixtures `tests/fixtures/firewall-ufw`
(tagged kdeconnect rules in v4 and v6, scoped ssh rules, an untagged 8384
rule), `firewall-firewalld` (enabled unit, `DefaultZone=home`, a home zone
with ssh, mdns, kdeconnect and 53317/tcp) and `firewall-none`. It covers the
list, status parsing, unscoped and scoped rendering, on twice and off twice,
off leaving the untagged rule, add-before-delete, firewalld services, ports
and a single reload, the firewalld scope refusal, fourteen invalid scope
files, no firewall, a real run's argv, `haseen setup sshd` and the mobile
layer; after review round 1 also a user's `limit 22/tcp` (refused), a bare
`allow 22/tcp` (left, named, warned about under a scope), the legacy
`KDE Connect` rules (removed, retagged), the two-rule output of lan plus
interfaces, an unreadable `user6.rules`, and the mobile layer going back to
unscoped over scoped rules; after round 2 a key shared with the user (left)
and `on` over an unreadable file (refused).
Counts are in the pull request.
