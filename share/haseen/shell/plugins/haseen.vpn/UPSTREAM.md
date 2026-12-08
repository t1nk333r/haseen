# UPSTREAM — haseen.vpn

`haseen.vpn` is a port of **omarchy-vpn**, MIT, Copyright (c) 2026 Justin
Köstinger (`LICENSE`), with the NordVPN plugin of guiestrela folded in as a
fifth backend, MIT, Copyright (c) 2026 Guilherme Estrela (`LICENSE.nordvpn`).

| | |
|---|---|
| Upstream | https://github.com/jkoestinger/omarchy-vpn (`jkoestinger.vpn`), base `1d61a54ed8e4a1c5fd6083503bf7d5ce0699fbf8`; https://github.com/guiestrela/omarchy-norvpn-plugin at `7ad62aa2099efc55ea9c333372009e497a9cd82d` |
| Ported from | the owner's fork `t1nk33r.vpn` 1.4.1-t1nk33r.1, luna yadm last `88c47f7`; the IO copies are identical |
| Fork file hashes (sha256, first 12) | `VpnController.qml` `18a056ea85e0`, `Panel.qml` `e9b8128bba1c`, `model/Shared.js` `10e06af188ae`, `model/NetworkManager.js` `7c04dd6b997b` |
| Ported | 2026-10-20, plan `plans/096-adopt-tools-forks.md` |
| Upstream 1.5.0 | base `e0f2d979bf7f13f61af9c3759af5f5a0c18b137c` (jkoestinger/omarchy-vpn 1.5.0, 2026-09-19), taken 2026-12-08, plan `plans/227-vpn-upstream-1-5.md` |

## What changed

- **Unchanged:** `model/*.js` and their tests (113 cases), apart from a notice
  and the interface-language marks below.
- **Interface language (plan 109):** every string the panel shows is marked
  (`N_` in `model/*.js`, `I18n.mark` in the QML) and stays English in the
  service and backends, so the IPC status and the settings matching read
  what they always did. A sentence around a value is built with
  `Shared.compose`/`composeCount`, which return the same English and remember
  the template; the panel's `say()` translates it whole.
- **Backends:** `command -v` instead of `omarchy-cmd-present`; every Timer
  marked; the post-command re-reads every 2 s instead of 1.5 s.
- **Controller → `Service.qml`** (role `vpn`): one instance for all bars; IPC
  target `haseen.vpn`; the exclusive-connect wait reads every 2 s for up to
  10 s (was 700 ms); the refresh is a literal 5 s sampler acting every
  `refreshIntervalSec`; credentials prompts open in `haseen config terminal`.
- **Panel:** a native lazy panel; the fork's five-section keyboard cursor is
  reduced to the target list (j/k, Enter, Tab tool, Space switch, r, /).
- **OpenConnect helper:** `bin/haseen-vpn-openconnect`
  (`HASEEN_OPENCONNECT_AUTH_DIALOG`). Privilege stays with each tool's
  daemon and NetworkManager's polkit rules; nothing runs as root.

## Upstream 1.5.0 (plan 227)

Ported onto haseen's code from `1d61a54..e0f2d97`; haseen's own changes above
and NordVPN stay.

- **Cloudflare WARP** (`WarpBackend.qml`, `model/Warp.js`; 6cf0b4a, 763b0bd,
  f16aeb9, 58edfbb, 74c9c3e): `warp-cli --json` status, settings, stats and
  registration; the targets are its two tunnel modes. haseen: the three setup
  steps are `haseen vpn warp terms|service|register` (`bin/haseen-vpn-warp`,
  `--dry-run`, systemctl through `run_root`) instead of the raw warp-cli and
  `sudo systemctl` lines; the settle re-reads every 2 s for 10 s (was every
  1 s); the probe reads the settings with the status. warp-cli is never
  installed: `haseen install app cloudflare-warp` (catalogue, AUR last).
- **AmneziaWG** (`AmneziaWgBackend.qml`, `model/AmneziaWg.js`; 89679ff,
  496ec1c, 77afbc5, fdab93c): `*.conf` profiles brought up with awg-quick.
  haseen: the profiles live in `~/.config/haseen/vpn/awg-profiles`
  (`profilesDir`); up and down go through `haseen vpn awg`
  (`bin/haseen-vpn-awg`), which reads the profile again, refuses root hooks
  and asks through `run_polkit`, instead of upstream's `sudo -n` probe and
  pkexec in QML; the settle re-reads every 2 s.
- **Proton keyring crash** (7aad652): the poll asks
  `nmcli … connection show --active` whether the Proton tunnel moved and runs
  `protonvpn status` only then. haseen had the defect (the 1-in-4 cadence).
- **Clickable setup hint** (48efd31): `setupCommand` beside `setupHint`
  (`Shared.pickSetup`); the panel's status line runs it in
  `haseen config terminal`, as does IPC `setup`. A `blocked` target is dimmed.
- **Not taken:** upstream's CI, release and agent documents, and README.

