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
- **State**: PLANNED 2026-12-11 (nothing built or installed)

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
