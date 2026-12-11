# Plan 275: haseen console, an owner-only web console for each haseen machine

## Status

- **Priority**: P2
- **Effort**: L (this plan: design and Phase 0; Phases 1–5 are plans 276–280)
- **Risk**: HIGH. A root helper driven from a browser. The design keeps it
  small: loopback only until the owner opens a door, identity from the
  network (Tailscale whois, Pangolin's tunnel identity), a passkey for every
  write, and a root helper that knows a fixed list of verbs and builds no
  shell strings.
- **Depends on**: 001 (dry-run contract), 028 (migration ledger), 124 and 269
  (CPA in the agents panel), 127 and 167 (Rust crates and the sidecar
  release), 159 (the tailscale test stub), 185 and 251 (`haseen setup sshd`,
  firewall profiles), 014 (the CachyOS lab VM)
- **Category**: distribution, security
- **Planned at**: 2026-12-10 (research and design, the owner's private notes)
  and 2026-12-11 (imported here; decisions 3 and 6 answered)
- **State**: IN PROGRESS 2026-12-12 (Phase 0, part 1 of 5: the skeleton;
  `tests/test-console.sh` 85/85, the crate's 20 unit and 9 binary tests)

## Decisions (owner)

- 2026-12-10, scope: "The panel would be for haseen only so if haseen is
  installed the panel would install with it." The console is a haseen layer
  and only for haseen machines (CachyOS/Arch desktops). Servers, containers,
  the Pi, TrueNAS and Eris are out of scope.
- 2026-12-10: custom code in Rust under `core/`, beside `core/sidecar`,
  `core/palette` and `core/wootingd`, with the same CI and packaging.
- 2026-12-10: the command and layer are named `console` (`haseen console …`),
  because "panel" already means a shell panel in haseen.
- 2026-12-10: a **default layer, listening on loopback only**. No network door
  opens until `haseen console door tailscale|pangolin`. Installed is not the
  same as exposed. Phase 0 adds the layer to the default list in `CLAUDE.md`
  and `AGENTS.md`, the way plan 161 did for the background service.
- 2026-12-10: the Pangolin door's name is `console-<host>.<edge domain>`, with
  the domain read from config.
- 2026-12-11, decision 3: on the Tailscale door, a whois match (with the
  self-node check below) gives a **read-only** session with no passkey. Every
  write asks for the passkey.
- 2026-12-11, decision 6: the Pangolin door uses **one newt site connector
  per machine**, installed as a system unit by `haseen console door
  pangolin`, with the upstream on loopback.

## Why

The owner wants one small place, reachable from a phone, to do the admin
jobs they now do over SSH: turn SSH on and off, manage Samba shares, set
environment variables, point the AI harnesses at CPA system-wide, and a few
more. Every option already on the market costs more than it gives (below).

## Build or reuse (rejected options)

| Option | Gives | Costs | Verdict |
|---|---|---|---|
| Cockpit and plugins | PAM login, polkit, TLS, maintained (v374, 2026-12-04); its Services page already toggles sshd | the 45Drives Samba plugin moves Samba to registry mode (opaque `.tdb`, unsupported on Arch); env vars and harnesses would be custom plugins anyway; multi-host was deprecated in Cockpit 322 | rejected; the fallback |
| Webmin, CasaOS, 1Panel, OMV, Umbrel | — | too big, Docker-only, or they take over the host; all have root-level CVE history (CVE-2019-15107, CVE-2023-37265/37266, CVE-2024-39911, CVE-2025-54424) | rejected |
| Go with tsnet | an in-process tailnet node | a second tailnet node per machine, a second toolchain in `core/` | rejected 2026-12-10 for Rust |
| **Custom Rust**, OliveTin-style allow-listed verbs | exactly these features, identity from the network, one look | haseen owns the code and its security | **chosen** |

Four of the five features are custom code even inside Cockpit. Cockpit would
save only the SSH page. What these panels' CVEs teach: never on the internet,
no home-made passwords or JWTs, argv only (never a shell string), and an
allow-list of actions (never "run any command").

## Architecture

```mermaid
flowchart LR
  B1[device on the tailnet] -->|"host's tailnet name, HTTPS"| W
  B2[device with a Pangolin client] -->|"private HTTPS resource"| S
  subgraph host["each haseen machine"]
    S["newt site connector<br/>TLS ends here"] -->|"127.0.0.1 + Remote-* headers"| W
    W["haseen-console (unprivileged)<br/>Rust + htmx"]
    W -->|"LocalAPI whois"| TS[(tailscaled)]
    W -->|"verb + typed args<br/>unix socket 0660"| H["haseen-console-helper (root, sandboxed)<br/>fixed verbs, no shell"]
    H --> F["sshd_config.d · samba include · profile.d · environment.d · /etc/cpa"]
    H --> L[(audit log + backups)]
  end
```

- **One instance per machine.** It is reached at that machine's own name,
  never through another machine. Cockpit dropped multi-host for the same
  reason: one bad host can't reach the others through the browser. A
  read-only fleet view can come later.
- **Two processes.**
  - `haseen-console` runs unprivileged. It serves the UI, checks identity and
    runs `cpa.test`, so the helper needs no network.
  - `haseen-console-helper` runs as root. It accepts only named verbs
    (`ssh.enable`, `ssh.disable`, `share.upsert`, `env.set`, `cpa.apply`, …)
    with typed, validated arguments, checks the caller with `SO_PEERCRED`,
    and runs under systemd's sandbox: `ProtectSystem=strict`,
    `ReadWritePaths=` for exactly the directories its verbs write,
    `IPAddressDeny=any` and `NoNewPrivileges=yes`. It never installs packages.
- **Rust has no tsnet**, so the Tailscale door listens on the machine's own
  tailnet addresses (IPv4 and IPv6) and asks the host's `tailscaled` LocalAPI
  (unix socket) `whois` for the peer. That answer is as unforgeable as tsnet's
  and needs no second node.
- **htmx is embedded** in the binary. The build targets x86_64 only.

## Identity and sessions

```mermaid
flowchart TD
  R[request on a door] --> T{door}
  T -- Tailscale --> W["LocalAPI whois"] --> SN{"node == this machine?"}
  SN -- yes --> X[403: a local process]
  SN -- no --> U{"user == claimed owner?"} -- yes --> RO[read-only session]
  T -- Pangolin --> H{"loopback peer, Remote-User-Id == owner,<br/>X-Forwarded-For in the overlay?"} -- yes --> PK[passkey] --> RW[full session]
  RO -->|any write| PK
```

- **Claim.** haseen is public, so no owner is built in. `sudo haseen console
  claim` prints a 10-minute one-time code, and the loopback page asks for it.
  Requiring root stops another local user or process from claiming first.
  The owner enrolls a passkey (webauthn-rs) and links a Tailscale login and/or
  a Pangolin user id. All of it is saved in `/etc/haseen/console/owner.toml`.
  `sudo haseen console claim --reset` is the recovery path after a lost phone.
- **A passkey per door.** WebAuthn binds a credential to its site name, so a
  passkey made on `127.0.0.1` doesn't work on the tailnet name or the Pangolin
  name. The claim's code also allows enrolling on the first visit through each
  door.
- **Tailscale door.** Layer 1 is a tailnet grant, owner → machine on the
  console port. Layer 2 is `whois` on every request: the user must be the
  claimed owner, and the node must **not** be this machine. `tailscale whois`
  on a machine's own address returns the machine and its owner (checked on
  luna, 2026-12-10), so without that check any local process looks like the
  owner. Compare against `Self.ID` from LocalAPI `/status`, and refuse sources
  outside the tailnet. The door needs HTTPS, because passkeys and `__Host-`
  cookies need a secure context. Use `tailscale cert`, which needs HTTPS
  enabled on the tailnet (UNVERIFIED).
- **Pangolin door.** It uses a private HTTPS resource granted to the owner's
  user only. It is never a public resource, so no Badger login page is on the
  internet. newt on the same machine terminates TLS and forwards to a listener
  bound to `127.0.0.1`, and the console refuses any peer that isn't loopback.
  Through newt, the `Remote-*` headers can be trusted. They can't be trusted
  locally, because any local process can send them to `127.0.0.1` (shown with
  a direct curl, 2026-12-10). So this door **always** asks for the passkey at
  login. Two cheap checks are added on top: `Remote-User-Id` must equal the
  stored owner id (it stays stable when the email changes), and
  `X-Forwarded-For` must fall inside the organization's overlay range (from
  config). Optional: an nftables `meta skuid` rule so only newt's user can
  open the port. A device using browser DNS-over-HTTPS or a stale DNS cache
  shows Pangolin's placeholder page instead of the console. That's a known
  gotcha, not a fault.
- **Sessions.** The cookie is a `__Host-` cookie with `SameSite=Strict`, a
  15-minute idle limit and a 12-hour maximum. Every request is checked for a
  CSRF token, `Sec-Fetch-Site` and an allowed Host (`127.0.0.1`, `localhost`
  and the two door names) to block DNS rebinding. A passkey step-up lasts
  5 minutes.
- **Never** Cloudflare Tunnel, Tailscale Funnel or a public Pangolin resource.

Pre-Phase-0 results (2026-12-10, a throwaway private resource in front of an
echo server on loopback):

| Question | Answer | Evidence |
|---|---|---|
| Does a client-sent `Remote-*` header reach the upstream? | No. newt deletes all six `Remote-*` headers, then sets them from the identity of the client's tunnel address | newt `netstack2/client_identity.go` `setRemoteHeaders` (newt ≥ 1.20); the live phone check was still pending |
| Can a private HTTP resource add a custom header? | No. newt sets only `X-Forwarded-For/Host/Proto` and `Remote-*` | newt `http_handler.go` |
| Machine clients? | They get `Remote-Client-Id/Name/Role` but no email, so the owner check refuses them | same file |

## One pipeline for every change

```mermaid
flowchart LR
  A[edit] --> P[preview diff] --> V{"validate<br/>sshd -t · testparm -s · parser"}
  V -- fail --> X[error, nothing written]
  V -- ok --> BK[backup] --> W["atomic write<br/>temp + fsync + rename"] --> R[reload]
  R --> C{healthy?}
  C -- no --> RB[restore the backup]
  C -- yes --> L[audit log]
```

- The console owns **whole files with a marker header** and never edits
  vendor files in place. A change that leaves the file as it already is
  writes nothing.
- haseen's bash commands keep `write_root_file`, which is `tee` through
  `_as_root` (`share/haseen/lib/common.sh:358-367`, plan 264). It is not
  atomic. The Rust helper owns its own atomic write and backup.
- Any change that could cut the owner off, to SSH or to the console's own
  door, arms a `systemd-run --on-active=120` rollback. If the owner doesn't
  click **Confirm** within 2 minutes, it reverts.
- Every `haseen console …` verb takes `--dry-run` and prints the diff, as
  plan 001 requires.

## Fit with haseen

| Console feature | haseen already has | The console |
|---|---|---|
| SSH on/off | `haseen setup sshd`, which writes `/etc/ssh/sshd_config.d/01-haseen.conf` (first value wins, plan 185; `bin/haseen-setup-sshd:12-16`) and opens the firewall's `ssh` profile (plan 251; `bin/haseen-setup-sshd:55-59`) | shares the drop-in's bytes through a new `lib/sshd.sh`. The script refuses root (`require_not_root`, `bin/haseen-setup-sshd:37`), so the helper can't simply run it. The console adds off, the rollback and the lockout guard. There's never a second drop-in |
| Firewall | `haseen setup firewall` profiles in `share/haseen/default/firewall/profiles.tsv` (ufw or firewalld) | uses those profiles and never writes rules itself |
| AI harnesses and CPA | the agents panel, `haseen agent account …`, CPA usage (plans 124, 269) | owns only the system-wide `/etc/cpa` files and the managed harness configs. Accounts and sign-in stay in the agents panel. Plan 269's management key is a separate secret and stays in the Secret Service |
| Health | `haseen doctor` | adds a row: door, listen addresses, socket permissions, pending rollbacks |
| Rust packaging | `tools/build-sidecar.sh` builds `core/` crates or downloads the `sidecar-v<VERSION>` release (plan 127; `install.sh:242-250`) | both binaries join the build script, `tools/release-sidecar.sh`, the release and CI. Without that, a default layer fails on machines with no cargo |

## Phase 0 (this plan): skeleton

Deliverables:
- the `console` layer in `share/haseen/layers/console/`, added to
  `DEFAULT_LAYERS` (`install.sh:36`), with `layer_status` reading only through
  `sysroot_path` (unit links under the fixture tree, never the live socket);
- `core/console` with both binaries, in the build and release scripts and CI;
- `haseen-console.service` (unprivileged) and `haseen-console-helper.service`
  (root, sandboxed), with a 0660 socket;
- the root-code claim, per-door passkey enrollment and `claim --reset`;
- the front-door interface with the Tailscale door (whois, self-node check,
  HTTPS) and the Pangolin door (loopback, owner id, overlay check, passkey);
- `haseen console status`, `haseen console door …` (`--dry-run`) and the
  `haseen doctor` row;
- the audit log, a read-only dashboard, and a rate limit with a lock after N
  failed passkeys;
- a migration (plan 028) that runs `haseen layer apply console` only on
  machines whose `install.toml` picked it.

Done when:
- a fresh `./install.sh` in the lab VM (plan 014) gives a console on
  `127.0.0.1` and **no** network listener;
- after `haseen console door …` it opens for the owner on both doors and
  returns 403 for anyone else;
- a forged `Remote-Email` from a local process gets 403;
- a local process on the tailnet listener gets 403;
- the helper rejects unknown verbs.

Tests:
- `cargo test` for the crate. The helper's verbs run against a temporary
  sysroot.
- LocalAPI is stubbed with a fake unix socket, as `tests/lib.sh` stubs
  `tailscale` (plan 159).
- A golden test checks that the helper's sshd drop-in equals the bash one.
- Each change runs only the affected tests (`tests/run.sh --affected`).

## Phase 0 progress

The owner said "start" on 2026-12-12. Phase 0 lands in five parts, one pull
request each, so each security piece is reviewed on its own:

| Part | What | State |
|---|---|---|
| 1 | The skeleton: `core/console` with both binaries, the `console` layer, the three units, `haseen console status`, the build, release and CI wiring | this change |
| 2 | The claim (`sudo haseen console claim`), passkeys and sessions on the loopback door | next |
| 3 | The Tailscale door: whois, the self-node check, HTTPS | |
| 4 | The Pangolin door: loopback peer, owner id, overlay check, passkey at login | |
| 5 | The default layer (`DEFAULT_LAYERS`, `CLAUDE.md`, `AGENTS.md`), the migration and the lab acceptance in "Done when" | |

### Part 1: what is built

- `core/console/src/bin/haseen-console-helper.rs`, the root half. It reads
  one JSON request line (64 KiB at most, 5 s to send it) per connection, one
  connection at a time, and asks the kernel who connected (`SO_PEERCRED`,
  `core/console/src/sys.rs`) before reading a byte: only root and
  `haseen-console` may ask. The verb table is `core/console/src/proto.rs`:
  `status` and `audit.tail` so far, every other name refused by name,
  unexpected arguments refused (`deny_unknown_fields`, per-verb key lists).
  Changes and every refusal go to `/var/lib/haseen-console/audit.jsonl`
  (0600, moved to `.1` at 8 MiB); reads do not, or the dashboard's page loads
  would bury what matters. A connection that closes without a byte is a
  probe, not a request, and is not recorded.
- `core/console/src/bin/haseen-console.rs`, the web half: hyper on a
  one-thread tokio runtime, 32 connections at most, a 10 s header timeout and
  a 120 s cap per connection. It refuses to start on an address that is not
  loopback. Every request passes `web::admit` first (`core/console/src/web.rs`):
  a loopback peer, a Host of the listen address or `localhost` with its port
  (DNS rebinding), and GET or HEAD only. Every answer, refusals included,
  carries a CSP that allows no script, `frame-ancestors 'none'`, `nosniff`,
  `no-referrer`, COOP/CORP `same-origin` and `no-store`. The dashboard is
  server-rendered with every helper value escaped.
- The units (`share/haseen/systemd/system/haseen-console*`): the socket is
  0660 root:haseen-console. The helper has no capabilities, no network
  (`PrivateNetwork=yes`, `IPAddressDeny=any`, `AF_UNIX` only), a read-only
  system and `@system-service` minus `@privileged @resources`; each later
  verb widens it by exactly what it needs. The web half runs as
  `haseen-console` with `IPAddressAllow=localhost` and `IPAddressDeny=any`,
  so "no network listener" holds twice. `systemd-analyze verify` is clean.
- The layer (`share/haseen/layers/console/layer.sh`, `share/haseen/lib/console.sh`):
  the sysusers file, the units rendered with the tree's binaries quoted for
  systemd (as wootingd's unit, plan 099), the socket and web half enabled.
  `layer_remove` keeps the audit log, the claim and the user. It is not a
  default layer yet (part 5).

### Part 1: decisions and rejected options

- **hyper and tokio for the web half**, not a hand-written HTTP parser (the
  sidecar's one-dependency rule, plan 167, is right for a sampler, wrong for
  a server that faces a browser), not axum (routing the console does not
  need) and not tiny_http (no release since 2022). The helper uses only libc
  and serde_json. The test pins the dependency list, so a new one is a
  decision recorded here.
- **The console builds in every `tools/build-sidecar.sh` run** and is
  downloaded where it cannot be built, in a download of its own: every
  release before the console's lacks its binaries, and a shared download
  would have stopped the sidecar and the palette from installing
  (`tests/test-console.sh`, "a release without the console still installs").
  `HASEEN_BUILD_CONSOLE=0` leaves it out; the other build tests set it.
- **amd64 only** in the release (`tools/release-sidecar.sh`): haseen's
  desktops are x86_64.
- **Port 8743 on loopback**, and the same port on every door. The plan
  named 8443, but on luna 8443 is already taken on the tailnet addresses
  (`ss -ltn`, 2026-12-12), where part 3's door must listen; 8743 is free
  there and in no IANA entry (`/etc/services`). The Pangolin door's upstream
  becomes `127.0.0.1:8743`.
- **Not in the install picker** (`LAYER_PICKABLE=false`) until part 5: the
  picker numbers every pickable layer, and a half-built console should not
  be one tick away in a new install.
- **Passkeys (part 2) need a choice.** webauthn-rs links OpenSSL, which the
  static musl release cannot carry without vendoring it. To weigh in part 2:
  vendored OpenSSL, or a narrow ES256-only verifier on RustCrypto's `p256`.

### Part 1: independent review (2026-12-12)

A fresh reviewer, given the code and not these notes, found nine problems,
none high. Each is fixed in this change unless said otherwise:

| # | Finding | Fix | Evidence |
|---|---|---|---|
| 1 | The root unit ran whatever `$HASEEN_PATH` pointed to; from a checkout outside `/home`, any process of the user could swap the helper and get root on the next connection | the layer refuses a binary unless it and every directory above it are root-owned and writable by root only (`console_trusted_binary`), and checks its `--version`; the stand-in variables work only in a fixture tree | `tests/test-console.sh` "a binary in a user's tree is not"; a live dry run refused the worktree's own build |
| 2 | Refusals rotated the audit log away in about a second (130,000 lines in 0.9 s) | refusals capped at 30 a minute with one counting line, changes never capped, every entry also to the journal, 3 generations kept | `audit::tests::refusals_are_capped_and_counted_changes_are_not`, `rotates_keeping_generations` |
| 3 | A client sending a byte every 4 s held the one-at-a-time helper (5 s was per read) | one 5 s deadline for the whole request | `helper_drops_a_client_that_trickles` |
| 4 | Any local user could bind 127.0.0.1:8443 while the console was down and collect part 2's claim code | systemd binds the port (`haseen-console.socket`) from boot and across restarts; the binary takes the passed socket and refuses one that is not loopback | a `systemd-socket-activate` run: loopback served, `0.0.0.0` refused |
| 5 | `&` and `\` in the binary path were mangled in `ExecStart=` (bash 5.2 `patsub_replacement`) | quoted replacements; a path with a control character is refused | the test's stand-in path holds `"`, `%`, `&` and `\` |
| 6 | A read error in `audit.tail` spun forever | only non-JSON and non-UTF-8 lines are skipped; other errors end the read | `a_read_error_ends_the_tail` |
| 7 | Two Host headers (first won) or an absolute-form target passed the Host check | exactly one Host, and an absolute-form target's own host must be allowed too | `web::tests::refuses_other_peers_hosts_and_methods`, the binary test |
| 8 | 32 idle connections kept the console unavailable | 64 connections, each closed after 30 s | — (a local denial of service; the doors in parts 3 and 4 put identity in front) |
| 9 | A downloaded helper is trusted as far as the release it came from, and a failed build could leave an older one to be installed | a failed build removes the old pair, and the layer checks the version; **open**: pin each version's console hashes in the tree, or sign the release, before part 5 makes the layer a default | `tests/test-console.sh` "no build and no download removes an older helper" |

The same reviewer re-checked the fixes. Six held, three only in part, and
the fixes brought six more problems, all fixed here:

| | Problem | Fix | Evidence |
|---|---|---|---|
| A | The new version check refused every real install: `install.sh` stamps the installed tree `0.2.5+N` (`install_build_version`), the binaries say `0.2.5` | `console_version_ok` compares the plain version | `tests/test-console.sh` "a binary of 0.2.5 suits a tree stamped 0.2.5+123" |
| B | The trust check resolved links but the unit kept the linked path, which a user could repoint after apply | the unit gets the resolved path | "a linked helper is written resolved" |
| C | A fixture tree (`HASEEN_SYSROOT`) skipped the checks but a real apply still wrote the live `/etc` | the layer refuses a fixture tree unless it is a dry run | "a real apply into a fixture tree is refused" |
| D | Silent connections queued: each held the one-at-a-time helper 5 s (30.9 s behind six) | each connection is read on its own thread under its deadline, 16 at most; only the verbs run one at a time | `helper_is_not_held_by_a_queue_of_silent_clients` |
| E | The refusal budget was shared, so one user's flood hid another's; the count came late or never | a budget per user, the count names the user and is written when anything is next recorded or read | `refusals_are_capped_and_counted_changes_are_not`, `a_count_is_written_when_its_minute_has_passed_and_the_log_is_read` |
| F | systemd refuses `"` and `\` in an executable path however escaped, and the test asserted on such a unit | both refused with control characters; units rendered for a path with a space, `%` and `&` pass `systemd-analyze verify` | "apply refuses the path …" |

Finding 8 stays a known limit: 64 held connections delay a new request by the
10 s header timeout. It needs a local user, and the doors in parts 3 and 4
put identity in front of every connection.

Notes for part 2 from the same review: cookies and WebAuthn are not scoped
by port, so `Sec-Fetch-Site` must be `same-origin` (not `same-site`) and the
WebAuthn origin check must include the port.

## Later phases

| Plan | Phase | Done when |
|---|---|---|
| 276 | SSH on/off | the rollback fires when not confirmed, in the lab VM |
| 277 | Samba shares and users | `testparm` is clean and a share mounts from another machine |
| 278 | Environment variables | each scope is checked in its own shell, session or service |
| 279 | AI harnesses on CPA | each harness lists models through CPA in the lab VM, then on luna |
| 280 | Pangolin door blueprint, migration, polish | an existing machine gets the console on `haseen migrate`, a new one on install |

Ideas not yet planned:
- Tailscale status and exit node;
- newt status and version;
- allow-listed systemd units, timers and the journal;
- pending updates and the reboot flag;
- disks and SMART;
- users, hostname and timezone;
- Gotify on every applied change and every 403;
- a read-only mode while tailscaled is down;
- one CPA client key per machine, so a lost machine can be revoked alone;
- the console as a shell panel on the desktop itself.

## Review (2026-12-10)

An independent review found the shape sound but turned up two identity holes
and some contradictions with haseen's code. All of its fixes are folded in
above:
- the self-node check;
- HTTPS on the Tailscale door;
- a passkey per door;
- a claim that needs root;
- the Host allow-list;
- the fenced verbs (`env.set` on a service refuses `LD_*`, `PATH` and
  `*PRELOAD*` and accepts only allow-listed units; `share.upsert` accepts
  paths only under `/home`, `/srv`, `/mnt` and `/media`, with no symlink
  escape and no `preexec`, `postexec` or `root *` options);
- the helper's exact writable paths;
- the packaging;
- tests against fixtures, not the live machine.

The mockup and the header-test files stay in the owner's private notes, not
in this repository.

## Sources

- Cockpit: https://github.com/cockpit-project/cockpit; 45Drives file sharing
  (registry mode): https://github.com/45Drives/cockpit-file-sharing#samba
- OliveTin (allow-listed actions): https://github.com/OliveTin/OliveTin
- Tailscale grants https://tailscale.com/kb/1324/grants; tsnet
  https://pkg.go.dev/tailscale.com/tsnet
- Pangolin forwarded headers
  https://docs.pangolin.net/manage/access-control/forwarded-headers; private
  HTTP resources https://docs.pangolin.net/manage/resources/private/private-http
- OWASP session and CSRF cheat sheets: https://cheatsheetseries.owasp.org/
- systemd sandboxing: https://man7.org/linux/man-pages/man5/systemd.exec.5.html
- Samba: https://www.samba.org/samba/docs/current/man-html/
- environment.d: https://man7.org/linux/man-pages/man5/environment.d.5.html
- CVEs: nvd.nist.gov, the numbers in the table above
