# Plan 275: haseen console, an owner-only web console for each haseen machine

## Status

- **Priority**: P2
- **Effort**: L (this plan: design and Phase 0; Phases 1–5 are plans 276–280)
- **Risk**: HIGH. A root helper driven from a browser. The design keeps it
  small: loopback only until the owner opens a door, identity from the
  network (Tailscale whois, Drivetek Connect's tunnel identity), a passkey for every
  write, and a root helper that knows a fixed list of verbs and builds no
  shell strings.
- **Depends on**: 001 (dry-run contract), 028 (migration ledger), 124 and 269
  (CPA in the agents panel), 127 and 167 (Rust crates and the sidecar
  release), 159 (the tailscale test stub), 185 and 251 (`haseen setup sshd`,
  firewall profiles), 014 (the CachyOS lab VM)
- **Category**: distribution, security
- **Planned at**: 2026-12-10 (research and design, the owner's private notes)
  and 2026-12-11 (imported here; decisions 3 and 6 answered)
- **State**: IN PROGRESS 2026-12-12 (Phase 0 complete in code: part 5
  makes the console a default layer, with a migration, a doctor line and
  pinned release hashes; parts 1 to 4 merged in #235, #239 and #240; the
  phases in plans 276 to 280. Left: a real root install and the lab VM's
  checks, which `sudo` could not run where it was built, and the owner's
  open decisions below)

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
  opens until `haseen console door tailscale|drivetek-connect`. Installed is not the
  same as exposed. Phase 0 adds the layer to the default list in `CLAUDE.md`
  and `AGENTS.md`, the way plan 161 did for the background service.
- 2026-12-10: the Drivetek Connect door's name is `console-<host>.<edge domain>`, with
  the domain read from config.
- 2026-12-11, decision 3: on the Tailscale door, a whois match (with the
  self-node check below) gives a **read-only** session with no passkey. Every
  write asks for the passkey.
- 2026-12-12, "dilever a polished app": build the console through to a
  finished, polished app, not more skeleton. Part 2 takes the narrow ES256
  verifier recommended in part 1's notes (below).
- 2026-12-11, decision 6: the Drivetek Connect door uses **one newt site connector
  per machine**, installed as a system unit by `haseen console door
  drivetek-connect`, with the upstream on loopback.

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
  B2[device with a Drivetek Connect client] -->|"private HTTPS resource"| S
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
  T -- Drivetek Connect --> H{"loopback peer, Remote-User-Id == owner,<br/>X-Forwarded-For in the overlay?"} -- yes --> PK[passkey] --> RW[full session]
  RO -->|any write| PK
```

- **Claim.** haseen is public, so no owner is built in. `sudo haseen console
  claim` prints a 10-minute one-time code, and the loopback page asks for it.
  Requiring root stops another local user or process from claiming first.
  The owner enrolls a passkey (webauthn-rs) and links a Tailscale login and/or
  a Drivetek Connect user id. All of it is saved in `/etc/haseen/console/owner.json`
  (part 2 chose JSON: the crate already parses it, and TOML would be one more
  dependency).
  `sudo haseen console claim --reset` is the recovery path after a lost phone.
- **A passkey per door.** WebAuthn binds a credential to its site name, so a
  passkey made on `127.0.0.1` doesn't work on the tailnet name or the Drivetek Connect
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
- **Drivetek Connect door.** It uses a private HTTPS resource granted to the owner's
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
  shows the server's placeholder page instead of the console. That's a known
  gotcha, not a fault.
- **Sessions.** The cookie is a `__Host-` cookie with `SameSite=Strict`, a
  15-minute idle limit and a 12-hour maximum. Every request is checked for a
  CSRF token, `Sec-Fetch-Site` and an allowed Host (`127.0.0.1`, `localhost`
  and the two door names) to block DNS rebinding. A passkey step-up lasts
  5 minutes.
- **Never** Cloudflare Tunnel, Tailscale Funnel or a public Drivetek Connect resource.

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
  HTTPS) and the Drivetek Connect door (loopback, owner id, overlay check, passkey);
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
| 1 | The skeleton: `core/console` with both binaries, the `console` layer, the three units, `haseen console status`, the build, release and CI wiring | done (#235) |
| 2 | The claim (`sudo haseen console claim`), passkeys and sessions on the loopback door, and the app's pages | done (#239) |
| 3 | The Tailscale door: identity, the self-node check, HTTPS | this change |
| 4 | The Drivetek Connect door: its own listener, owner id, overlay check, passkey at login | this change |
| 5 | The default layer (`DEFAULT_LAYERS`, `CLAUDE.md`, `AGENTS.md`), the migration and the lab acceptance in "Done when" | |

### Part 5: what is built (2026-12-12)

- **A default layer.** `console` joins `install.sh`'s `DEFAULT_LAYERS` and
  the system installer's (`SI_DEFAULT_LAYERS`), and the install picker
  offers it ticked (`LAYER_PICKABLE` is gone). It listens on 127.0.0.1 only
  until the owner opens a door, and does nothing until claimed.
- **It steps aside rather than stop an install.** Where neither binary is
  there (no cargo build, no release this tree pins), `layer_precheck` warns
  and leaves the layer runner's subshell before any package or file, so the
  layer is not recorded and the rest of the install goes on
  (`HASEEN_CONSOLE_OPTIONAL=1`, which `install.sh` and the migration set);
  asked for by name, it is an error naming the fix (`sudo pacman -S rust`,
  then `./install.sh` and `haseen layer apply console`).
- **A migration** (`share/haseen/migrations/*-console.sh`) applies it where
  the desktop layer was applied before it was a default, the same way; an
  applied console is left alone.
- **`haseen doctor`** says `console=http://localhost:8743 (claimed)`, or
  why it is not installed and how to get it (`console_doctor_line`):
  `haseen layer status` covers only applied layers.
- **Pinned release hashes** (open item 9 of part 1's review). A downloaded
  console pair runs as root, so `tools/build-sidecar.sh` installs it only
  when it matches both the release's `SHA256SUMS` and the hash pinned in
  `share/haseen/console-release.sha256` for this version; no pin installs
  nothing (not an error), a different hash refuses everything.
  `tools/release-sidecar.sh` prints the lines to pin once a release is up.
  A release replaced whole, sums and all, still fails the tree's pin
  (`tests/test-console.sh`).

### Part 5: decisions and rejected options (2026-12-12)

- **Pinned hashes, not signed releases** (the owner's question, asked on
  2026-12-12 and left open; decided here so the default could land, and
  the owner may reverse it): a pin changes only through a reviewed pull
  request on protected `main`, which a stolen release upload cannot touch,
  and there is no signing key to keep safe or lose. Signing would protect
  a release made from a tree without the pin; the console's releases are
  made from this tree.
- **No release carries the console yet** (`gh release view sidecar-v0.2.5`
  lists the sidecar and palette only), and none is published here: a
  release is the owner's to make (`tools/release-sidecar.sh`). Until one is
  made and pinned, a machine without cargo gets the console when it builds
  one, and `haseen doctor` says so.
- **"Only where install.toml picked the layer"** (plan 280's first notes)
  became "where the desktop layer is applied": no existing machine's
  `install.toml` could have picked a layer the picker never offered, and the
  owner asked that every haseen machine have the console (2026-12-10).
- **The Tailscale view without a passkey stays** (decision 3, asked again
  on 2026-12-12 and left open): reading over the owner's own tailnet as
  the owner is what decision 3 chose; changing it is one setting away.

### Part 5: independent review (2026-12-12)

A fresh reviewer, given part 5, the connector (plan 280) and CPA (plan 279)
together, ran the layer runner on a scratch tree (a missing pair skips and
records nothing; the rest of the apply goes on) and found no high
problem. Part 5's findings, each fixed here:

| # | Finding | Fix | Evidence |
|---|---|---|---|
| 3 | MEDIUM: the migration reinstalled a console the owner had removed | it leaves a machine alone where the console's state or claim is still there (`layer_remove` keeps both) | `tests/test-console.sh` "a console the owner removed stays removed" |
| 4 | MEDIUM: an update without cargo and without a pin for the new version takes the binaries away, and doctor still said all was well | doctor checks the binaries first: `console=broken: applied, but ...` | "doctor: applied, but an update took the binaries" |
| 5 | LOW: only both binaries missing skipped; one missing stopped the install and blocked every later migration | either missing skips | "a half-built pair steps aside too" |
| 6 | LOW: a pin mismatch stopped the whole install or update | a loud warning, the console not installed, the rest goes on | "loudly, without stopping the rest of an update" |
| 7 | LOW: doctor always said "not claimed": the claim's folder is root's | the claim is said only where it can be seen | — |
| 8 | LOW: a skipped layer still ran its layer-applied hooks, and `--layers console` was optional too | a skip has its own status, `LAYER_SKIPPED` (75), which `haseen layer apply` reports and runs no hook for; `install.sh` makes the console optional only among its defaults | "haseen layer apply goes on past a layer that steps aside" |

### Parts 3 and 4: what is built

- **One listener per door, and the listener decides the door** (part 2
  review). systemd passes every socket of `haseen-console.service` with its
  `FileDescriptorName`: `loopback` (127.0.0.1 and ::1), `tailscale`,
  `drivetek-connect` (`sys::systemd_fds`). A door's settings arrive in the same
  drop-in as its socket, as `HASEEN_CONSOLE_TAILSCALE_*` and
  `HASEEN_CONSOLE_DRIVETEK_CONNECT_*`, checked again by the web half
  (`src/doors.rs`); a door's socket without its settings stops the start.
  Each door has its own sign-in state, ceremonies and cookies: a session or
  a passkey of one door does nothing at another.
- **The Tailscale door does not use LocalAPI whois of its own: `tailscale
  serve` does it.** `haseen console door tailscale` runs `tailscale serve
  --bg --https=8743 unix:/run/haseen-console/tailscale.sock`. tailscaled ends
  TLS with the machine's own certificate (no certificate files, no renewal
  timer, no TLS library in the console) and forwards to a socket only root
  may open (0600 root:root; the web half checks SO_PEERCRED for uid 0
  as well). tailscale 1.106.4's `ipn/ipnlocal/serve.go`, read 2026-12-12:
  `addTailscaleIdentityHeaders` deletes every `Tailscale-User-*` header a
  client sent (in any spelling, `delHeaderVariants`) and sets them from its
  own `WhoIs` of the connection, and sends none for tagged nodes or Funnel;
  `addProxyForwardedHeaders` sets `X-Forwarded-For` to the connection's
  source (its `Rewrite` proxy drops what the client sent) and
  `X-Forwarded-Host` to the name the browser used; a unix-socket backend gets
  `Host: localhost`. The web half checks all of that: `Host: localhost`, the
  door's name, HTTPS, no Funnel, one login equal to the owner's (this
  machine's Tailscale user unless `--login` names another), and a source in
  the tailnet's ranges that is **not** one of this machine's own addresses,
  which the door records when it opens: `WhoIs` of this machine's own
  address names its owner, so without the check any local process could
  reach the console through its own tailnet name.
- **Read-only without a passkey on Tailscale** (owner's decision 3): a
  request that passes reads every page, with a banner and *Sign in to
  change*; every change needs a passkey made for the tailnet name, added
  with a code from `sudo haseen console claim` at that address. Cookies there
  are `__Host-` and Secure.
- **The Drivetek Connect door** listens on its own loopback port, 127.0.0.1:8744,
  for newt, apart from the loopback door's (part 2 review: the door must
  never come from a header). Any local user can reach that port and send any
  header, so this door always asks for a passkey; `Remote-User-Id` equal to
  the owner's id and a last `X-Forwarded-For` hop inside the overlay range
  (when one is given) only turn away what plainly is not the owner.
  Installing newt and the private resource is plan 280; until then the
  command says what to create in Drivetek Connect.
- **`haseen console door`** lists the doors; `tailscale` and `drivetek-connect` open
  one (checks first: Tailscale running, MagicDNS, HTTPS certificates on the
  tailnet; a plain login or id; a full name), `--off` closes it, and removing
  the layer closes every door first. Every step is a `common.sh` helper and
  `--dry-run` prints it. `haseen console status` lists the open doors.

### Parts 3 and 4: decisions and rejected options

- **`tailscale serve` to a unix socket, not the console's own TLS listener
  on the tailnet addresses** (the design above): no rustls and ring (ring
  needs a C compiler for the musl release, `CC_x86_64_unknown_linux_musl=clang`
  measured 2026-12-12), no certificate files for the unprivileged user, no
  renewal, and no listener on an address that comes and goes with
  tailscaled. The cost: trusting tailscaled's headers, which is safe only
  because nothing but root can reach the socket.
- **The machine's own addresses are recorded when the door opens**, not
  asked of LocalAPI per request: the web half needs no LocalAPI access, and
  a machine's tailnet addresses do not change; `haseen console door
  tailscale` again updates them.
- **The Drivetek Connect door keeps a TCP port**, not a unix socket: newt's targets
  are host and port. Its own port keeps the door told by the socket.
- **Settings in the drop-in's environment**, not a file the web half reads:
  `/etc/haseen/console` is the root helper's (0700), and the socket and its
  settings then come and go in one write.

### Parts 3 and 4: independent review (2026-12-12)

A fresh reviewer, given the code, checked tailscaled's claims in its source
(confirmed, with one correction: dropping a client's `X-Forwarded-*` is Go's
`httputil.ReverseProxy` with `Rewrite`, not serve.go) and found no high
problem. Fixed here unless said otherwise:

| # | Finding | Fix | Evidence |
|---|---|---|---|
| 1 | MEDIUM: the self-node check used the addresses recorded when the door opened; after the machine's tailnet address changed, a local process read the console (shown by running it) | every request also refuses each address on this machine's interfaces (`sys::local_addrs`, getifaddrs; unreadable: refused) | `doors::tests::the_tailscale_door_refuses_everything_else`, `sys::tests::this_machine_has_loopback` |
| 2 | MEDIUM (design): the read-only view trusts every device Tailscale attributes to the owner, so another user or program on the owner's other machine reads it | **open, the owner's decision**: kept as decision 3 says; the choices are a passkey for reads too, a tailnet capability granted only to the owner's personal devices (`Tailscale-App-Capabilities`, which tailscaled also strips and sets), or an allow-list of devices | — |
| 3 | LOW-MEDIUM: a claim code worked at every door, and a code typed at the Drivetek Connect name passes the Drivetek Connect server | a code works at the one door it was made for (`sudo haseen console claim --door tailscale`); a reset only on this machine; `door drivetek-connect --off` asks that the resource go first | `owner::tests::a_code_works_at_its_own_door_and_a_reset_only_here`; the Tailscale door test refuses a loopback code |
| 4 | LOW: "sign out everywhere" signed out one door | every door's sessions, and the count across doors | — |
| 5 | LOW: bash took names and ports Rust refuses, and a door's bad settings stopped the loopback door too | bash checks what `doors::check_host` checks; bad settings close that door only, and an unknown socket name is closed unanswered | `tests/test-console.sh` "--name …:0, :99999, :00443" |
| 6 | LOW: one connection budget for all doors | each door its own | — |
| 7 | NITS | a tagged machine needs `--login`; `--off` touches `tailscale serve` only for an open door; opening on a new port clears the old one | `tests/test-console.sh` |

### Part 2: what is built

- **The claim.** `sudo haseen console claim` (`bin/haseen-console-claim`)
  runs `haseen-console call claim.begin` as root after the same trust check
  as the layer (`console_trusted_binary`). The helper's `claim.begin` answers
  root only (`Verb::root_only`, `src/helper.rs`; a test-only
  `--claimer-uid` that no unit passes). A code is 12 Crockford base32
  characters (60 bits), printed `XXXX-XXXX-XXXX`, kept as its SHA-256 in
  `/var/lib/haseen-console/claim.json` (0600), good for ten minutes, and used
  up by the enrollment (`src/owner.rs`). Wrong tries do not burn it, and a
  wrong, expired or absent code all read the same (review, finding 4). Unclaimed, it
  claims; claimed, it adds one passkey (a new phone, a new door); `--reset`
  replaces every passkey and raises the owner's generation, which ends every
  older session.
- **Passkeys** (`src/webauthn.rs`, `src/cbor.rs`, `src/b64.rs`): WebAuthn
  §7.1 and §7.2 for ES256 only, user verification required, attestation not
  checked (the console does not care which make of authenticator the owner
  uses, and asks for `none`). Client data: type, challenge, the exact origin
  with its port, no frame. Authenticator data: the relying party's SHA-256,
  UP and UV, valid backup flags, nothing after the key unless the extension
  flag says so. The signature is parsed as strict DER and normalized to low
  S; a counter that moves must keep moving up. The CBOR reader takes only
  definite lengths, integers, strings, arrays, maps, booleans and null, with
  nesting and item caps, and checks every length against what is left.
- **The owner record**, `/etc/haseen/console/owner.json` (0600): the
  generation, a random user handle, and each passkey's id, public key,
  relying party id, name and date. Counters and last use go to
  `/var/lib/haseen-console/passkeys.json`, so a sign-in does not rewrite
  /etc. Every write is a temporary file, fsync, rename and a directory fsync.
  The last passkey cannot be removed.
- **Sessions** (`src/session.rs`) live in the web half's memory: a random
  256-bit token in an HttpOnly, SameSite=Strict cookie, 15 minutes idle and
  12 hours at most, ended by a reset, by another door, or by removing the
  passkey it signed in with. A passkey check lets a session change things for
  five minutes; after that the page asks for the passkey again (`stepup`) and
  retries. Failed passkeys are recorded (capped like any refusal) and never
  lock anyone out. A signed-out visitor's ceremony is kept by nobody: its id
  is a token signed with a key the process makes at start (HMAC-SHA256), its
  challenge derived from it, and only answered tokens are remembered, until
  they would expire; so no budget can be filled. A session's own ceremonies
  (a step-up, a new passkey) are kept, four per session.
- **Writes** are JSON POSTs to `/api/…` that pass `web::check_write`: Origin
  exactly the door's, `Sec-Fetch-Site: same-origin` where sent, and a JSON
  body (no form can send one). A signed-in write also sends the session's
  CSRF token in `X-CSRF-Token`, compared in constant time. The token is in
  no page: the sign-in and every step-up answer with it, and the script keeps
  it in the origin's `localStorage`, which other ports cannot read. A cookie
  alone reads pages, signs out and asks for a passkey check, nothing more.
- **The address.** WebAuthn does not allow an IP address as a relying party
  (§5.1.4.1), so the loopback door is `http://localhost:8743`, its relying
  party `localhost`. `localhost` resolves to `::1` first, so systemd holds
  `[::1]:8743` (`haseen-console-v6.socket`, `FreeBind=yes`, wanted) as well
  as `127.0.0.1:8743` (`haseen-console.socket`, required), and the web half
  serves both; `127.0.0.1` and `[::1]` redirect to `localhost` (308) and
  refuse writes.
- **New helper verbs**, each with its own strict argument struct
  (`deny_unknown_fields`, length caps): `claim.begin`, `claim.check`,
  `owner.read`, `owner.enroll`, `passkey.add`, `passkey.remove`,
  `passkey.used`, `event.record`. The audit log records codes made, claims,
  passkeys added and removed, sign-ins, sign-outs and the pause, with the
  door; a failed passkey is a capped refusal, so it cannot bury the log.
- **The app.** Server-rendered pages (`src/ui.rs`): the claim, sign-in,
  Overview (uptime, load, memory, disk, the machine, the ways in, recent
  activity), Activity (the last 200 entries in plain words) and Security
  (passkeys, this session, sign out everywhere, recovery). A sidebar on wide
  screens and a tab bar on phones, light and dark from the device, an icon
  and a web manifest so a phone can keep it on its home screen. Every value
  that is not from `ui.rs` is escaped. `static/app.js` is the only script:
  the ceremonies, the writes with the CSRF token, the step-up and retry, copy
  buttons and times in the reader's zone. The CSP now allows `script-src
  'self'` and `connect-src 'self'`, still no inline script or style, no
  forms (`form-action 'none'`) and no frames.
- **Units.** The helper may write `/etc/haseen/console` and nothing else in
  /etc (`ConfigurationDirectory=haseen/console`, mode 0700,
  `ReadWritePaths=`). The web half drops `ProcSubset=pid` to read
  `/proc/meminfo` for the overview (`ProtectProc=invisible` still hides
  every other process).

### Part 2: decisions and rejected options

- **An ES256 verifier of our own on RustCrypto's `p256`**, not webauthn-rs:
  webauthn-rs links OpenSSL, which the static musl release cannot carry
  without vendoring it. The cost is this code; the gain is two pure-Rust
  crates (`p256`, `sha2`) and `getrandom`, and a release that stays two
  static binaries (1.0 MB and 650 KB, musl, checked 2026-12-12).
- **ES256 only.** Chrome warns when RS256 is not offered ("can result in
  registration failures on incompatible authenticators"). Phones, Apple and
  Google password managers and security keys all make ES256 keys; offering
  RS256 would mean verifying RSA as well, for TPM-bound Windows Hello keys,
  and the console is for haseen's Linux machines and the owner's phone.
- **A strict CBOR reader of our own**, not `ciborium`: WebAuthn sends two
  small, fixed shapes, and the reader that faces unauthenticated input is
  150 lines with its limits in plain sight.
- **`owner.json`, not `owner.toml`**: the crate already reads JSON; TOML
  would be one more dependency for one file only the helper writes.
- **The relying party is `localhost`.** An IP address is not allowed, so
  `127.0.0.1` redirects. The cookie on plain `http://localhost` is not
  `__Host-`/Secure: not every browser keeps a Secure cookie from plain
  `http://localhost`. The HTTPS doors (parts 3 and 4) use `__Host-` with
  Secure (`web::cookie_name`).
- **Sessions in memory.** A restart signs everyone out, which is the safe
  way to lose them, and the web half keeps no file.
- **Plain JavaScript**, not htmx: passkeys need a script anyway, and one
  small file under `script-src 'self'` is less to trust than a library.
- **A code that is wrong costs a try at `claim.check`**, before the passkey
  dialog, so a typo is said at once; it is checked again and used up at
  `owner.enroll`.
- **No lock after failed passkeys**, though Phase 0's deliverables named one:
  an ECDSA signature cannot be guessed, so a lock protected nothing and let
  any visitor keep the owner out, writes included (review, finding 3).
- **Known limit: other ports on localhost.** Cookies are not separated by
  port. A program of another local user, listening on another localhost
  port, can receive the session cookie when the owner's browser visits it.
  With the CSRF token out of every page, such a cookie reads pages for at
  most 15 idle minutes and changes nothing. The network doors have their own
  host names and do not share it.
- **Known limit: a forced sign-out on the loopback door.** A program of
  another local user, serving another localhost port the owner's browser
  visits, can set a cookie of the same name: cookies are not separated by
  port, and plain `http://localhost` cannot have a `__Host-` cookie. That
  signs the owner out; it gives the program nothing. Failed passkeys it sends
  are recorded, capped. The network doors are HTTPS with `__Host-` cookies.
- **The web half reads /proc's system files** (`ProcSubset=pid` dropped) for
  MemAvailable: the same files every local user can read, read by an
  unprivileged system user (review, finding 9, kept).

### Part 2: independent review (2026-12-12)

A fresh reviewer, given the code and not these notes, confirmed five
findings with a proof of concept, fuzzed the CBOR, base64url and DER readers
(300,000 and 200,000 inputs, no panic) and found the WebAuthn checks sound.
Each finding is fixed in this change unless said otherwise:

| # | Finding | Fix | Evidence |
|---|---|---|---|
| 1 | HIGH: `localhost` resolves to `::1` first and only `127.0.0.1:8743` was held, so any local user could bind `[::1]:8743`, be the console's exact origin, collect a typed code and own the console | systemd holds `[::1]:8743` too; the web half serves every socket it is passed (`sys::systemd_fds`) | `tests/test-console.sh` "on ::1 too"; `systemd-socket-activate -l 127.0.0.1:P -l [::1]:P`: both answer 200 |
| 2 | HIGH: the CSRF token was in every page, so a cookie taken through another localhost port could add a passkey during the owner's five minutes | the token is in no page; sign-in and step-up hand it to the script, which keeps it in `localStorage`; without it a write asks for the passkey | `claim_sign_in_step_up_and_passkeys` "a stolen cookie without the token cannot write"; headless Helium with storage cleared |
| 3 | MEDIUM: five bad passkeys paused sign-in, step-up included, for anyone, forever | no lock; failures recorded, capped | the same test: eight failures, then the owner signs in |
| 4 | MEDIUM: a stranger could tell a code was waiting and burn it with five tries | no try budget (60 bits); one message for wrong, expired and absent | `a_code_expires_and_wrong_tries_do_not_burn_it`; the binary test's eight wrong codes |
| 5 | MEDIUM/LOW: removing a passkey left its sessions signed in | a session keeps its passkey; removal ends those sessions | "removing a passkey ends its sessions" |
| 6 | LOW: 64 sign-ins pushed the owner's ceremony out | signed-out budget refuses when full; each session has its own | `strangers_cannot_crowd_out_a_ceremony_under_way` |
| 7 | LOW: a planted cookie of the same name made every write fail | every cookie of the name is tried against the sessions | `every_cookie_of_the_name_is_offered` |
| 8 | LOW/NIT: root's temporary file had a predictable name and was opened without O_EXCL or O_NOFOLLOW | a random name, `create_new`, `O_NOFOLLOW` | `owner.rs` `write_atomic` |
| 9 | NIT: the web half reads /proc's system files | kept, with the reason above | — |

The reviewer's notes for the network doors: Drivetek Connect needs a listener of
its own, not the loopback one local users reach; the door must come from the
listener, never from a header; and budgets must be per door.

The same reviewer re-checked the fixes: findings 2, 3, 4 and 8 held; no way
in was found. Four problems remained, each shown by running it, and each is
fixed here:

| | Problem | Fix | Evidence |
|---|---|---|---|
| A | MEDIUM: with IPv6 off, one socket unit holding both addresses failed whole, freeing 127.0.0.1:8743 (finding 1's fix) | `[::1]` in its own unit, wanted not required, with `FreeBind=yes` | user units: a failed second socket left the service answering on the first; in a namespace with IPv6 off on lo, `::1` binds with IP_FREEBIND and not without; `tests/test-console.sh` "::1 only wanted" |
| B | MEDIUM-LOW: 32 `login/begin` every 3 minutes kept the owner's sign-in refused (finding 6's fix) | signed-out ceremonies are signed tokens; nothing to fill | `a_signed_out_token_works_once_briefly_and_on_its_door`, `…cannot_be_forged_or_altered`; the binary test's 100 begins |
| C | LOW: four planted cookies with longer paths hid the real one (finding 7's fix capped at four) | every value is tried, up to 32 | the binary test's five cookies |
| D | LOW: a passkey removed through the helper directly left its sessions signed in (finding 5's fix) | every request ends sessions whose passkey the owner no longer has | `sessions_whose_passkey_is_gone_end`; the binary test removes one through the helper |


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
  there and in no IANA entry (`/etc/services`). The Drivetek Connect door's upstream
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
| 280 | Drivetek Connect door blueprint, migration, polish | an existing machine gets the console on `haseen migrate`, a new one on install |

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

## The overview's cards (2026-12-12)

The owner could not read the Load and Disk cards (a screenshot, "??").
Load now shows its bar as the last minute's load over the online CPUs
(`sysconf(_SC_NPROCESSORS_ONLN)`, read by the web half; 16 on luna) and says
"of 16 cores · 1.30 over 15 min"; without a CPU count it keeps the three
averages. Disk says what it measures: "227 GiB free of 1.8 TiB on /"
(owner, 2026-12-12, "yes, change both"). `ui::tests::the_load_and_disk_cards_say_what_they_measure`.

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
- The upstream server's forwarded headers
  https://docs.pangolin.net/manage/access-control/forwarded-headers; private
  HTTP resources https://docs.pangolin.net/manage/resources/private/private-http
- OWASP session and CSRF cheat sheets: https://cheatsheetseries.owasp.org/
- systemd sandboxing: https://man7.org/linux/man-pages/man5/systemd.exec.5.html
- Samba: https://www.samba.org/samba/docs/current/man-html/
- environment.d: https://man7.org/linux/man-pages/man5/environment.d.5.html
- CVEs: nvd.nist.gov, the numbers in the table above
