# Plan 227: haseen.vpn takes upstream 1.5.0 (Cloudflare WARP and AmneziaWG backends, Proton keyring fix)

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: LOW. haseen.vpn is off by default (plan 096). Each new backend
  appears only where its tool is installed; the Proton change makes the poll
  run `protonvpn` less, never more. Two new commands, both with `--dry-run`.
- **Depends on**: 096 (the port), 109 (interface strings)
- **Category**: plugins (upkeep of a forked plugin)
- **Planned at**: 2026-12-08, owner decision (below)
- **State**: DONE 2026-12-08 (branch `plugins/vpn-upstream-1.5`)

## Decision (owner, 2026-12-08)

The owner asked: "there are movemet on plugin i forked see which is which and
tell me". The coordinator compared every forked plugin with its upstream and
recommended porting four things first, among them "the VPN plugin's new
backends". The owner then said: "start\nand reaudit all of the plugins and do
easy wins and QoL changes". Opus builds and Sonnet reviews, the owner's
standing allocation for haseen (plans 218-225 used it).

## Problem

haseen.vpn was ported (plan 096) from the owner's fork at upstream
jkoestinger/omarchy-vpn 1d61a54 plus guiestrela's NordVPN backend
(`share/haseen/shell/plugins/haseen.vpn/UPSTREAM.md`). Upstream reached 1.5.0
at e0f2d97 (22 commits, `git log 1d61a54..e0f2d97` in the read-only clone):

- a Cloudflare WARP backend (6cf0b4a, follow-ups 763b0bd, f16aeb9, 58edfbb,
  74c9c3e);
- an AmneziaWG backend (89679ff, 496ec1c, 77afbc5, fdab93c);
- 7aad652, the Proton poll crashing gnome-keyring-daemon;
- 48efd31, a setup hint that opens a terminal running its fix.

haseen's Proton backend had the keyring defect: on main it still ran
`protonvpn status` on a 1-in-4 cadence of the poll
(`git show origin/main:share/haseen/shell/plugins/haseen.vpn/ProtonBackend.qml`
lines 115 and 136, `_statusEvery`), the code 7aad652 replaced
(vpn@1d61a54:ProtonBackend.qml:107, :128).

## What changed

All behaviour is upstream's, ported onto haseen's files (plans 096, 109, 119,
185-201 and 218-225 kept); upstream's files were not copied over haseen's.

- **Cloudflare WARP** (`WarpBackend.qml`, `model/Warp.js`): `warp-cli --json`
  status, settings, tunnel stats and registration; targets are the two tunnel
  modes (vpn@e0f2d97:model/Warp.js). haseen changes:
  - the three setup steps are haseen's command `haseen vpn warp
    terms|service|register` (`bin/haseen-vpn-warp`), not upstream's
    `warp-cli registration show`, `sudo systemctl enable --now warp-svc` and
    `warp-cli registration new` (vpn@e0f2d97:model/Warp.js:270-272 for the
    service). The service step is `run_root systemctl enable --now
    warp-svc.service` (`bin/haseen-vpn-warp:54`), so sudo stays inside
    common.sh's helpers and every step takes `--dry-run`. `terms` never passes
    `--accept-tos`: accepting is the user's answer at the terminal;
  - the settle re-reads every 2 s up to five times (upstream every 1 s, ten
    times, vpn@e0f2d97:WarpBackend.qml:156), for architecture §6;
  - the registration probe reads the settings with the status
    (`WarpBackend.qml:225`), so a live tunnel's Mode row and ticked target show
    at once instead of one poll interval (15 s by default) later. Found by the
    engine test below;
  - warp-cli is never installed. `haseen install app cloudflare-warp` is a new
    catalogue entry (`source: aur`, `cloudflare-warp-bin`) that applies the
    package-source order; no layer installs it, and `haseen vpn warp` names it
    when warp-cli is missing.
- **AmneziaWG** (`AmneziaWgBackend.qml`, `model/AmneziaWg.js`): `*.conf`
  profiles brought up and down with awg-quick; a profile with
  PreUp/PostUp/PreDown/PostDown is listed and blocked; a tunnel started outside
  the panel gets a row so it can be taken down. haseen changes:
  - up and down run `haseen vpn awg up|down` (`bin/haseen-vpn-awg`), which
    reads the profile again with awg-quick's parsing rules
    (`bin/haseen-vpn-awg:53`, after model/AmneziaWg.js `confDirective`),
    refuses one with hooks, and asks for root only through `run_polkit`
    (`bin/haseen-vpn-awg:88`). Upstream probed `sudo -n awg-quick --help` and
    ran `sudo -n` or `pkexec` from QML (vpn@e0f2d97:AmneziaWgBackend.qml:48,
    :230); plugin QML may not escalate (`tests/test-adopted-tools.sh:104`);
  - the profile directory is `~/.config/haseen/vpn/awg-profiles`
    (`profilesDir`; upstream `~/.config/omarchy/vpn/awg-profiles`,
    vpn@e0f2d97:AmneziaWgBackend.qml:85), passed to the listing as `$1`
    rather than quoted into the script;
  - the settle re-reads every 2 s (upstream 1.5 s,
    vpn@e0f2d97:AmneziaWgBackend.qml:387).
- **Proton keyring crash** (7aad652): each tick asks
  `nmcli -t -f NAME,STATE connection show --active` for the "ProtonVPN …"
  connection (`ProtonBackend.qml:329`) and reads `protonvpn status` only when
  that fingerprint moves (`model/Proton.js:95` `protonProbe`, `:125`
  `protonTunnel`); a failed read or a missing nmcli retries once a minute
  (`ProtonBackend.qml:366`).
- **Clickable setup hint** (48efd31): a backend may offer `setupCommand`
  beside `setupHint`; `Shared.pickSetup` takes both from the first visible,
  undetected backend (`Service.qml:134`). The panel draws that hint in the
  foreground colour, underlines it on hover, and a click runs it in `haseen
  config terminal` and closes (`Service.qml:144` `runSetup`,
  `Panel.qml:75`); IPC `setup` does the same. Upstream ran
  `omarchy-launch-floating-terminal-with-presentation`
  (vpn@e0f2d97:Panel.qml:93). A `blocked` target is drawn muted
  (`Panel.qml:559`); upstream's hover tooltip was not added, since the hint
  already names the command.
- **Order:** chips and hints run Proton VPN, Mullvad, Windscribe, NordVPN,
  Cloudflare WARP, NetworkManager, AmneziaWG (`Service.qml:64`; upstream's
  order, vpn@e0f2d97:VpnController.qml:39, with NordVPN kept before WARP).
- **Manifest** 1.5.0: `profilesDir`; the description, `preferredBackend` and
  `hiddenBackends` name the new tools (`warp`, `amneziawg`).
- **Strings:** 40 new English keys, marked (`N_`, `I18n.mark`), with Arabic
  values; "the widget" in two AmneziaWG rows reads "the panel", haseen's word.

## Rejected

- Installing warp-cli or amneziawg-tools from a layer: the owner approves
  defaults; WARP is AUR-only, so it is an install hint at most.
- A catalogue entry for AmneziaWG: a working tunnel also needs the kernel
  module (amneziawg-dkms or a kernel that carries it), which a one-package
  entry cannot promise. The panel's install line names AmneziaWG.
- Keeping upstream's `sudo -n` fast path: it puts sudo in plugin QML and a
  probe in auth.log on every listing machine; a polkit rule gives a
  password-less connect without either.
- Not creating the profile directory: a profile holds a private key, so an
  owner-only directory under haseen's own config is safer than one the user
  makes by hand.
- Upstream's CI, release-please and agent documents, README and
  ARCHITECTURE.md: haseen keeps its own.

## Tests

- `share/haseen/shell/plugins/haseen.vpn/tests/run.js` under node: 176 passed,
  0 failed (113 before: 25 WARP cases, 27 AmneziaWG, 9 Proton probe, 1 setup
  pick, and 1 haseen case that no WARP setup line names sudo or systemctl).
- `tests/test-vpn.sh` (new): 53/53. `haseen vpn warp` and `haseen vpn awg`
  against stubbed warp-cli, sudo, systemctl, awg-quick and pkexec (usage,
  `--dry-run` runs nothing, hook refusal in up and down including lower case
  and tabs, a hook only in a comment allowed, path and name checks); the
  catalogue entry; both backends in the real engine on a PATH of stubs (WARP's
  rows, AmneziaWG's blocked and outside-started rows, a blocked connect
  refused before anything runs, the disconnect through polkit, no private key
  in the output, and the setup command for unaccepted terms).
- `tests/run.sh --affected origin/main` (81 files): 8292/8298 checks from the
  worktree path. test-media, test-menu-back and test-wooting failed only on
  Unix socket path length and pass from a short bind mount (the five files
  rerun: 540/543). The three left, test-handlers' vendor-list check and
  test-theme-haseen's two Hyprland config checks, fail the same way on a
  clean origin/main checkout (166/169 for those two files), outside this
  plan's paths.
- `tools/lint.sh`: lint OK (shellcheck 0.11.0); `tools/check-docs.sh` OK;
  gitleaks and the privacy patterns over the branch: nothing found.
- Seen offscreen: the panel in the AmneziaWG state (blocked row muted) and in
  the WARP-terms state (hint in the foreground colour), rendered with
  `grabToImage` from a scratch harness.

## Owner steps

- To use WARP: `haseen install app cloudflare-warp`, then open the VPN panel
  and click the hint (accept the terms, start the service, register).
- To use AmneziaWG: install amneziawg-tools and the module your kernel needs,
  and put `*.conf` profiles in `~/.config/haseen/vpn/awg-profiles`.
