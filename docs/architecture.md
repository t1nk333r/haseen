# haseen architecture

حصين (*haseen*): fortified, hard to breach. A clean, low-resource desktop
layered onto an existing **CachyOS** install (Arch also works; NixOS is not
supported). It runs on Hyprland (Lua config) with its own Quickshell shell, and
it can load DankMaterialShell and Omarchy add-ons without depending on either
project.

This file is the **contract** between the parts. When an interface changes, this
file changes in the same commit.

## 1. Requirements → where they live

| # | Requirement | Owner |
|---|---|---|
| 1 | clean | layers are opt-in; `base chaotic omarchy-repo desktop theme flatpak shell` is the whole default |
| 2 | extendable with AI | plugin manifest + JSON schema + `haseen plugin new/validate`, agent skill in `share/haseen/agents/skills/haseen/` |
| 3 | no visual clutter | shell defaults: one thin bar, no blur, no dock, no desktop widgets; everything else is a panel opened on demand |
| 4 | DMS and Omarchy add-ons | `layers/dms` (run DMS in place of the haseen shell), the compat adapters in `shell/Compat/`, and the Omarchy `colors.toml` theme format |
| 5 | not a resource hog | §6 resource rules |
| 6 | local AI | `layers/ai` (Ollama/llama.cpp bound to loopback only) + the `haseen.ai` panel plugin |
| 7 | Arch / CachyOS | installer (CachyOS, Arch); NixOS is detected and refused |
| 8 | Secure Boot for Windows dual boot | `layers/secureboot` |
| 9 | CapsLock as a hyper key (opt-in) | `haseen setup keyd on`: keyd from `extra`, `share/haseen/default/keyd/default.conf` → `/etc/keyd/default.conf` (a different one is backed up), hold = `SUPER + SHIFT + ALT + CTRL`, tap = Escape, CapsLock under a held RightAlt (keyd's `[altgr]` layer) = Caps Lock |
| 10 | Brightness (plan 077) | `haseen brightness`: backlights and `*::kbd_backlight` via brightnessctl (logind), DDC/CI monitors via ddcutil (bus map cached in `$XDG_CACHE_HOME/haseen/ddc-displays.tsv`); `haseen setup ddc on` (opt-in) installs ddcutil and loads i2c-dev; the `haseen.display` panel (off) slides each device |
| 11 | optional VAPT workstation environment, no AUR or tool execution | `layers/vapt`, 25 explicit group manifests and owned native environments (plans 007, 087) |

## 2. Filesystem

| Path | What | Owner |
|---|---|---|
| `bin/haseen*` | CLI (router + commands) | repo → `PREFIX/bin` |
| `share/haseen/omarchy/` | haseen's answer to every Omarchy command but the Apple ones (§5.4, plan 093): `commands.tsv`, `dispatch`, `lib.sh`, `bin/omarchy*` | repo → `PREFIX/share/haseen`; `bin/*` linked into `PREFIX/bin` |
| `share/haseen/` | everything else; `$HASEEN_PATH` at runtime | repo → `PREFIX/share/haseen` |
| `share/haseen/lib/*.sh` | `common.sh` (dry-run contract), `preflight.sh`, `packages.sh`, `layers.sh` | core |
| `share/haseen/layers/<name>/` | one directory per layer (§3) | one per slice |
| `share/haseen/default/` | defaults never edited by users (`hypr/`, `shell.json`, `ai.json`, …) | per slice |
| `share/haseen/themes/<name>/` | stock themes (Omarchy `colors.toml` format) | theme |
| `share/haseen/themed/*.tpl` | theme templates | theme |
| `share/haseen/shell/` | Quickshell config root (§5) | shell |
| `share/haseen/systemd/user/*` | user units → `PREFIX/lib/systemd/user` | per slice |
| `share/haseen/seeds/NN-<name>.sh` | one user-config seed each: defines `seed_main`, declares `# haseen:seed <path>\|<description>`; `bin/haseen-seed-user` runs them in name order | per slice |
| `share/haseen/default/applications/mimeapps.list` | vendor default handlers → `PREFIX/share/applications/mimeapps.list` (lowest XDG precedence, so the user always wins) | desktop |
| `share/haseen/default/xdg-terminal-exec/` | terminal preference → `PREFIX/share/xdg-terminal-exec/` | desktop |
| `share/haseen/branding/` | haseen's marks (§11): `<mark>/{mark,symbolic,symbolic-24,wordmark}.svg` and `logo-<mark>.txt` | shell |
| `share/haseen/sidecar/` | compiled helpers put into the tree by `tools/build-sidecar.sh`, never tracked: `haseen-sidecar` (Rust, `core/sidecar/`, plan 167) and `haseen-palette` (Rust, `core/palette/`, plan 167), either fetched from the `sidecar-v<version>` release when its toolchain is missing (plan 127), `wootingd` (Rust, `core/wootingd/`, plan 099) | build |
| `share/haseen/default/applications/*.desktop` | desktop entries (the `dms://` link handler, `haseen plugin url`) → `PREFIX/share/applications` | shell |
| `share/haseen/agents/skills/haseen/` | end-user agent skill | AI |
| `share/haseen/i18n/` | interface language catalogs (§5.8, plan 109): `locales.json` (each language's name, direction, date locale, digits), `<code>/{shell,menu,notify}.json`; `en/` is generated from the code by `tools/i18n.py extract`, `ar/provenance.json` says who translated it and what the owner reviewed | shell |
| `/var/lib/haseen/layers/<name>` | applied-layer marker | core |
| `/etc/pacman.d/hooks/50-haseen-omarchy.hook` | the Omarchy package guard (§5.4, plan 101), from `share/haseen/default/omarchy-guard/`; fires only when `omarchy` or `omarchy-settings` is installed or upgraded; `install.sh --uninstall-tree` removes it with the tree its `Exec` names (plan 186) | base |
| `/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook` → `/dev/null`, `/etc/pacman.d/hooks/50-haseen-omarchy-pre.hook`, `/etc/mkinitcpio.conf.d/zz-haseen-splash.conf` | Omarchy 4.6's boot image rebuilds guarded (§5.4, plan 203): its initcpio rebuild hook disabled, a PreTransaction hook that puts that link back before any Omarchy transaction, and plymouth kept where its HOOKS baseline puts `omarchy-splash`; on every machine, before Omarchy's packages arrive, and by `haseen update` before its pacman step; left by `--uninstall-tree`, since none runs a haseen file | base |
| `/etc/systemd/{system/systemd-binfmt.service.d,system/proc-sys-fs-binfmt_misc.mount.d,system.conf.d}/*-haseen-*.conf` | Omarchy 4.5's boot drop-ins (binfmt mounted before formats register, a higher mount-event allowance), from `share/haseen/default/systemd/`; not installed where `omarchy-settings` installs its own copies (plan 104) | base |
| `/etc/limine-entry-tool.d/haseen-cmdline.conf` | the root= pin: what limine-entry-tool would stop reading once haseen's first `+=` drop-in lands (§9, plan 104) | boot.sh |
| `/etc/systemd/system/haseen-splash@.service`, `/etc/polkit-1/rules.d/50-haseen-splash.rules` | the boot splash following the theme (§9, plan 110): the root template unit, rendered from `share/haseen/default/systemd/` with this tree's router and the ESP, and the polkit rule from `share/haseen/default/polkit/` that lets wheel members start its instances; installed by `haseen plymouth follow on` only from a tree root owns | plymouth |
| `/var/lib/haseen/splash` | the colors and mark the boot image was last built with (`BG-FG-ACCENT-MARK`, plan 110) | plymouth |
| `/var/lib/haseen/boot-menu/` | `original` (the `timeout:`/`quiet:` values `haseen setup boot-menu fast` replaced), `colors` (the color options `haseen setup boot-menu colors` replaced; while it exists the menu follows the splash, plan 175), a copy of `limine.conf` from before each change, and `limine.conf.followed`, the one copy from before the last followed recoloring (§9, plan 104) | boot menu |
| `/etc/fstab` blocks between `# haseen:share NAME begin` and `end`, `/etc/samba/credentials/NAME` | network shares (plan 250): `haseen setup share add NAME` appends one CIFS line with `x-systemd.automount` (mounts on first access, `nofail`, unmounts after 10 min idle) and writes the password, from a hidden prompt or `--password-file`, to the root-only credentials file (mode 0600, directory 0700); values from the command line or `~/.config/haseen/shares.toml`; mount points only below `/mnt`, `/media`, `/run/media`, `/srv` or the home; a mount point or source another fstab line already has (runs of `/` squeezed) is refused, `remove` deletes only the marked block | `haseen setup share` |
| `PREFIX/lib/systemd/user/omarchy-migrate-notify.service.d/haseen.conf` | silences Omarchy's own pending-migration notice (plan 101) | repo → installed with the user units |
| `~/.config/haseen/` | user config: `shell.json`, `ai.json`, `plugins/`, `themes/`, `hooks/`, `language` (the interface language's code, written by `haseen language`; absent = English, plan 109) | user |
| `~/.config/haseen/firewall.toml` | optional and private, never seeded: the IPv4 networks (`lan`) and interfaces (`interfaces`) `haseen setup firewall` opens its profiles to (a union: one rule per network and one per interface), top level or per `[profile]` (plan 251); the profiles themselves are `default/firewall/profiles.tsv`, and haseen's ufw rules carry the comment `haseen:<profile>` | user |
| `~/.local/state/haseen/` | `current/theme/` (rendered), `active-shell`, `dotfiles-backup/<timestamp>/` (files `haseen setup dotfiles` replaced), `rc-include` (the rcs `haseen seed user` added its include line to, one path per line), `splash-follow` (the last boot splash request: `ok`, `failed` or `skipped`, plan 110), `theme-backgrounds/<theme>` (the background each theme last showed, one path per file, plan 106), `toggles/hypr/*.lua` (Hyprland toggles, below), `monitor-workspaces` and `monitor-workspaces-merged` (per-monitor workspaces, below), `updates/` (`haseen update check`'s cache and lock when there is no `$XDG_RUNTIME_DIR`, never a shared temp dir, plan 186), `logs/` (0700: one log per run of `haseen update`, `install.sh` and `haseen layer apply\|remove`, `KIND-YYYYmmddTHHMMSS.log`, 0600, the newest 20 of each kind, `latest-KIND.log` the newest; `haseen logs` reads them, plan 297) | runtime |
| `~/.local/share/haseen/checkout/` | haseen's own clone of the repository (blobless, `HASEEN_UPDATE_REMOTE`, default GitHub, branch `HASEEN_UPDATE_BRANCH`, default `main`): what `haseen update` installs and what `haseen-update-notify.timer` compares the install stamp with; never a developer's checkout (plan 183) | self-update.sh |
| `~/.local/state/haseen/update-notified` | the updates the last update notice was about, one per line; a notice goes out only for one not on it (plan 183) | update notify |
| `~/.local/share/haseen/extensions/cairn/<version>/` | Cairn's release `.crx`, downloaded and checked; Helium installs it from `~/.config/net.imput.helium/External Extensions/<id>.json` (plan 073) | shell |

`PREFIX` is `/usr/local` for the installer. When the PKGBUILD phase lands it
becomes `/usr`. Code never hard-codes either one: resolve `$HASEEN_PATH`, or use
`bin/../share/haseen`.

## 3. Layers

The contract is the header of `share/haseen/lib/layers.sh`. In short:
`layer.sh` sets `LAYER_SUMMARY`, `LAYER_REQUIRES`, `LAYER_CONFLICTS` and
`LAYER_DISTROS`, and defines `layer_status`, `layer_apply` and optionally
`layer_remove`. A layer that needs its own arguments sets `LAYER_PICKABLE=false`
so the install picker never offers it (`vapt`: its groups come from
`./install.sh --vapt-groups`). An optional `packages.txt` installs first.
Preflight globals are already set when the layer runs.

| Layer | Requires | Summary |
|---|---|---|
| `base` | — | essentials, firewall, snapper sanity, pacman hygiene on CachyOS, the Omarchy package guard hook (§5.4), Omarchy 4.5's boot drop-ins (§9); no remove step (`haseen layer remove base` refuses), and `install.sh --uninstall-tree` removes the hook with the tree it runs (plan 186) |
| `chaotic` | base | Chaotic-AUR (pinned key `EF925EA6…87B78AEB`), so `aur:` entries install prebuilt |
| `omarchy-repo` | base | Omarchy's signed repo, appended last in pacman.conf: leaf packages (ttfx) prebuilt, and the only source of `omarchy:` entries (herdr, xdg-terminal-exec); `omarchy`/`omarchy-settings` refused (ADR 0001) |
| `desktop` | base chaotic | Hyprland (Lua), uwsm, greetd + tuigreet, portals, audio, fonts, GPU session env |
| `theme` | base | theme pipeline, the 23 Omarchy stock themes (the 4.5 set) plus haseen's own `haseen` (the default), pinned background fetch, `haseen-background.service` (swaybg) |
| `shell` | desktop theme flatpak | the haseen Quickshell shell as `haseen-shell.service`; Helium (`aur:helium-browser-bin`) with the Cairn extension, its release `.crx` fetched at a pinned SHA-256 and handed over as a per-user external extension (`lib/cairn.sh`, `haseen setup cairn`, plan 073); Zen from Flathub (`app.zen_browser.zen`), the vendor default for web links (plan 248) |
| `flatpak` | desktop | Flathub remote in the per-user installation; `haseen install` is Flatpak-first for apps (catalog `share/haseen/default/catalog.json`) |
| `secureboot` | base | sbctl own keys + Microsoft + firmware keys, signing hooks, Limine config enrollment |
| `ai` | base | Ollama (or llama.cpp) on 127.0.0.1, GPU-matched backend |
| `dms` | desktop | DankMaterialShell, installed so it can be switched in for the haseen shell |
| `gaming` | desktop | Steam, gamemode, MangoHud, Proton (CachyOS gaming packages) |
| `vapt` | — | explicit owner tool groups (plus the oniomarchy-category groups of plan 087), checked binary/native sources (the private oniomarchy source only per operation, last), passive PATH and the optional shared COAE Python environment; dependency-only packages are never roots; no assessment execution or service activation (plans 007, 087) |
| `console` | base | haseen console (plan 275; a default layer since part 5, which steps aside with a warning where its binaries are not built and no release this tree pins carries them; its pages are plans 276 to 280: SSH, Sharing, Variables, AI tools on CPA, and the Drivetek Connect door's connector): the web half `haseen-console.service` as the system user `haseen-console`, started by `haseen-console.socket` and `haseen-console-v6.socket`, which hold 127.0.0.1:8743 and [::1]:8743 from boot (`IPAddressDeny=any` but localhost; the owner opens `http://localhost:8743`, since passkeys cannot belong to an IP address); the owner claims it with `sudo haseen console claim` and signs in with passkeys checked in the web half against `/etc/haseen/console/owner.json`; `haseen console door tailscale|drivetek-connect` adds a door (the Drivetek Connect door also from the Overview, through the helper, which downloads newt's pinned release; plan 289): a socket of its own (a 0600 root unix socket behind `tailscale serve`, or 127.0.0.1:8744 behind newt) and a drop-in with its settings, and the listener, never a header, decides the door; and the root helper `haseen-console-helper.service`, started by its 0660 root:haseen-console socket and run only from a root-owned binary of this version, sandboxed with no capabilities and no network; it does only what its fixed verb table names, checks the caller with `SO_PEERCRED` and records changes and refusals in `/var/lib/haseen-console/audit.jsonl`; the claim lives in `/etc/haseen/console/` |
| `mobile` | desktop | phones: KDE Connect (with its ufw ports), scrcpy, adb, MTP, and the iOS stack (usbmuxd, libimobiledevice, gvfs-afc/gphoto2); `ifuse` refused while the repos ship the data-corrupting 1.2.0 (plan 040) |

Rules every layer follows:

- **Idempotent.** A re-apply converges and never duplicates anything.
- **Dry-run pure.** Every mutation goes through `run`, `run_root`, `run_polkit` (pkexec, for a command started from the desktop with no terminal for sudo), `run_cold` (code haseen did not write, such as an AUR helper's PKGBUILDs: the sudo timestamp is dropped around it and every sudo it runs is `sudo -N`, plan 103; `haseen update` and every `pkg_install_aur` build, plan 185), `write_root_file` (its content never readable under a wider mode than the one asked for, plan 296), `append_root_file`, `install_root_file`, `write_user_file`, `replace_user_file` (atomic, for a file an application reads while it runs) or `seed_user_file`.
- **User files are seeded once** (`seed_user_file`). After that they belong to the user, and haseen-owned behavior lives in `share/haseen/default/` and is included from the user file. Nothing appends to or edits a user file after seeding, with one exception (owner, 2026-10-08, plan 038): `haseen seed user` appends one line sourcing `share/haseen/default/shell/init.sh` to `~/.bashrc`, and to `~/.zshrc` if it exists, once per rc. `~/.local/state/haseen/rc-include` records it, so a line the user deletes is never added back; the seed never changes or removes a line. `haseen setup dotfiles` drops an rc's record when it puts a repo rc without the include in its place (§10, plan 191). The fragment keeps what the rc set above the include: an alias, a `MANPAGER`, a Ctrl-R binding (plan 191). The optional VAPT layer seeds only its owned link `~/.config/haseen/vapt/shell.sh` and never edits `~/.bashrc`/`~/.zshrc`. When no rc sources the link, it prints the line the user may add (plan 087).
- **Never clobber system files.** Use drop-ins (`/etc/*.d/`, `pacman.d/hooks`, `limine-entry-tool.d`). These exceptions are necessary:
  - `ENABLE_ENROLL_LIMINE_CONFIG=yes` has to be appended to `/etc/default/limine`, because limine-entry-tool resets that key after it reads the drop-ins (`limine-common-functions:143-144`, plan 002).
  - The `chaotic` and `omarchy-repo` layers append their repository stanzas to `/etc/pacman.conf`, because pacman has no repository drop-ins (plans 023 and 024). `[omarchy]` stays last: a `chaotic` applied after it puts `[chaotic-aur]` before the `[omarchy]` section instead (plan 185). The optional VAPT layer appends a reviewed BlackArch stanza the same way, and only after its reviewed upgrade commits (plan 007).
  - `haseen setup boot-menu fast|normal`, an opt-in command no layer runs, changes the `timeout:` and `quiet:` lines of the ESP's `limine.conf`, because limine-entry-tool has no key for Limine's menu wait (§9, plan 104).
  - `haseen setup boot-menu colors|colors-off`, opt-in the same way, changes the header's color options (`term_*`, `backdrop`, `interface_*_colour`) to the boot splash's colors, and `haseen plymouth apply` keeps them following the theme once it has (§9, plan 175).
- **Package sources, in order** (owner decision 2026-10-04, `lib/packages.sh`):
  1. official and CachyOS repositories;
  2. Chaotic-AUR;
  3. Omarchy's `[omarchy]` repo;
  4. the AUR, only as the last resort, with a warning.

  Every `aur:` manifest entry, catalog `"source": "aur"` app and `haseen install aur` goes through `pkg_install_aur`, which applies this order.
  `haseen install list FILE` installs a personal manifest in the same format, plus `flatpak:`, `app:` and `dev:` lines: its package lines go through `pkg_install_manifest` like a layer's, the rest through the `install flatpak|app|dev` routes. Every line, and `PKG_DENY` among them, is checked before anything is installed; a layer manifest still refuses the three extra prefixes (`MANIFEST_EXTRA_KINDS` in `lib/packages.sh`, plan 252).
  An `omarchy:` manifest entry (desktop's herdr and xdg-terminal-exec, owner 2026-10-08, and omasnap, plan 107), and the catalog's `"source": "omarchy"` herdr, comes from `[omarchy]` alone; `pkg_install_omarchy` skips it with a warning when that repo is not enabled or does not list it, and never builds it (plan 024 amendment).
  A layer may define `layer_skip_package NAME` (`share/haseen/lib/layers.sh`) to leave a manifest entry out after saying why. The desktop layer's leaves out omasnap where laqta, the owner's fork of Omasnap that haseen's screenshots then use, is installed (owner 2026-11-29, plan 202); laqta has no package source yet, so haseen never installs it, and nothing removes Omasnap.
  `PKG_DENY` (`omarchy`, `omarchy-settings`) is refused as a target, and `pkg_guard_closure` asks before any install whose `pacman -Sp` closure brings either in; `--yes` accepts that only for the catalog's `flea` (plan 037). Before an AUR build, `pkg_guard_aur_closure` does the same with the dependencies the helper would install, read from the AUR, and `--yes` refuses a build whose dependencies cannot be read (plan 185).
  VAPT keeps its own order as an explicit exception (owner decision,
  2026-10-13): explicit repository pins, BlackArch, pinned native adapters,
  already-enabled Chaotic-AUR, CachyOS, then Arch. It differs because it
  reproduces the source policy of the owner's waydots security inventory,
  which consults BlackArch before the general repositories (`docs/vapt.md`),
  and it has no Omarchy or AUR tier at all. A source's mirror must be HTTPS
  and, apart from Arch's own `core`, `extra` and `multilib`, must not be an
  Omarchy host: a mirror is transport, not provenance, and the sources that
  publish their own packages never reach the trust path through Omarchy's
  channel (owner, 2026-10-31, plan 148). An Omarchy host is a supported VAPT
  host for the same reason haseen supports one at all. Each tier matches only
  the tool's name or a reviewed alias, checked against any canonical upstream
  identity; a Provides line counts only through such a reviewed identity,
  and only after every tier's name. Its dedicated transaction path
  excludes AUR/Omarchy dependencies, reports unavailable items, and never runs
  the tools it installs. oniomarchy's repository is an opt-in, per-operation,
  x86_64-only last tier (`--with-oniomarchy`, `haseen vapt repo-*`) whose
  stanza stays in haseen's root state and VAPT's own configuration, never
  `/etc/pacman.conf`; it keeps `Required DatabaseRequired`, admits only 52
  reviewed names, is never a base vendor, and its key import into the shared
  pacman keyring is global (plan 087). See `docs/vapt.md` for its trust, environment, and
  limited owned-link removal contracts. It does not require the desktop or
  default layers.
  Plan 088 adds a separate read-only installed workflow: `workflow.py` reuses
  plan 087's metadata for provenance/native state and discovers actual owned files,
  not guessed commands. `vapt tool-list`, JSON status/doctor and `vapt menu`
  execute no listed tool. Explicit `tool-help` needs owned documentation or a
  reviewed help-only argv; `tool-run` shows that usage then opens an ordinary
  shell, never the selected tool. The optional Security surface requires literal
  merged `enabled: true`, without bar/service insertion. Feature workflow
  defaults are seeded once on explicit provisioning, never by observation.
  Explicit service actions select only reviewed package/unit bindings and
  separately require unique package provenance, owned non-template units and current
  `FragmentPath`, rechecking at the root gateway; no enable/preset/init path.
  Local helpers use reviewed owned adapters and loopback defaults; a server or
  non-loopback listener needs consent at an interactive terminal (`--yes`
  cannot give it). HTTP pins descriptors, serves bytes only and answers 421 to
  a request whose Host is not local; the file helper serves one owned file. CA
  trust requires a typed fingerprint, immutable public bytes, an owned updater
  and a journal that records the certificate. Failed or interrupted updates
  expose `anchor.transaction` and `unknown` state; retry or removal revalidates
  under the root lock, foreign or modified anchors remain refusals, and only
  updater success completes recovery (plan 090). Observation never changes
  trust or launches a proxy/browser.
- **Commands are `haseen <layer> <verb>`** (`bin/haseen-<layer>-<verb>`) with the `# haseen:summary` header.

## 4. CLI conventions

- `bin/haseen-<group>-<verb>`, bash, `set -Eeuo pipefail`. Source `lib/common.sh` via `${HASEEN_PATH:-$(dirname "$(readlink -f "$0")")/../share/haseen}`. As root, `bin/haseen` and `lib/common.sh` set `HASEEN_PATH` to their own tree whatever the environment says (plan 101), so `sudo haseen …`, pacman hooks and system units never source code from a tree an inherited variable names; start root commands at `bin/haseen`.
- Metadata goes in header comments: `# haseen:summary …` and `# haseen:args …`.
- Every command takes `--help`. Mutating commands also take `--dry-run` and `--yes`.
- Exit codes: 0 ok, 1 failure, 2 usage error.
- **Run logs** (plan 297): `haseen update` (`haseen update haseen` too), `install.sh` (after its picker) and `haseen layer apply|remove` (apply once the first layer to run gets past `layer_run_precheck`, remove after its confirmation: a refusal is no run and leaves nothing on disk) call `start_logging KIND` (`lib/common.sh`), which tees the run's output, stderr included, into `~/.local/state/haseen/logs/KIND-<time>.log`; the terminal gets it unchanged, the file through `log_redact` (URL passwords, Authorization headers, bearer tokens, `*_TOKEN=`/`password=`-style values, `--password`/`--token`/`--*-key` flag values, GitHub/GitLab/Slack/`sk-` key shapes). Nothing writes the environment into a log. A command started under a logging one (`HASEEN_LOG_FILE`) writes into that log; the process that opened it ends it, also after `haseen update`'s exec into its second stage, and a failure's last lines name the file (`haseen logs show KIND`). A dry run keeps none and says so once (`[*] dry run: no log is kept`, not a `DRYRUN:` step); a log that cannot be opened is a warning, never a stop. A command that logs runs with stdout on a pipe: output only for a terminal asks `stdout_is_terminal`.

## 5. The shell (Quickshell)

`share/haseen/shell/shell.qml` runs as `qs -p $HASEEN_PATH/shell`, started by
`bin/haseen-shell-run` from `haseen-shell.service`. That unit is
`PartOf=graphical-session.target`, `Conflicts=dms.service`.

Recovery (plan 061): one crash restarts the shell (`RestartMode=direct`).
Four failures within 60 s reach the start limit, and the unit's
`OnFailure=` starts `haseen-shell-recover.service`, which runs
`haseen shell recover present` (`bin/haseen-shell-recover`). It matches
the tail of the shell's journal against every plugin's directory and id. A
plugin that is not built in beats a built-in, and a later mention beats an
earlier one. It records the failure and the suspect in
`~/.local/state/haseen/recovery/last-failure.json`. Then a floating terminal
offers four choices: disable the suspect, safe mode, restore the last good
`shell.json`, or start the shell as it is. Each fix starts the failed unit
again. A second Quickshell config was rejected for the offer: whatever
stopped the shell may stop it too. `haseen-crash-watch.service` asks
`haseen shell recover snapshot` every 5 minutes. That copies `shell.json`
to `recovery/last-good.json` once the shell has been active for 10 minutes
(`HASEEN_SHELL_HEALTHY_MINUTES`) and the file has not changed for as long,
but never while safe mode is on.

Spawning (plan 074): whatever qs starts lands in `haseen-shell.service`'s
cgroup, and the unit's `KillMode=control-group` kills it on every restart.
An app that moves itself into its own scope (Chromium, Helium) leaves the
`cat` readers of its stdout/stderr behind, and the restart breaks its pipes.
So every user-facing app, terminal or menu action goes through `Apps.launch`
(`qs.Haseen`), which execs it in its own scope as `haseen.launch` does in
Hyprland: `uwsm-app --` in a uwsm session, else
`systemd-run --user --scope --slice=app-graphical.slice` as
`app-haseen-<id>-<random>.scope`, else the bare argv. `Apps.launchEntry`
runs a desktop entry's `command` without field codes, in `$TERMINAL -e`
for `Terminal=true`. `Quickshell.execDetached` and `Process` remain for the
shell's own helpers: `qs ipc`, `wl-copy`, `haseen` CLI writes, probes.

### 5.1 QML modules

- `qs.Haseen` (`shell/Haseen/`) holds the singletons:
  - `Theme`: tokens from `~/.local/state/haseen/current/theme/shell.json`, watched, in Omarchy 4.5's vocabulary and values; its radius and edge gap follow Hyprland (§7, plan 115).
  - `Config`: `default/shell.json` deep-merged with `~/.config/haseen/shell.json`, watched.
  - `Paths`: path constants.
  - `Plugins`: plugin registry.
  - `Branding`: the selected mark and its file paths (§11).
  - `Sidecar`: the connection to haseen-sidecar (§5.6).
  - `BorderWipe`: holds the `borderwipe` subscription while the theme asks for a wipe (§5.6, §7).
  - `Apps`: starts user apps outside the shell's cgroup (§5, plan 074).
  - `Keyboard`: the keyboard layout from one `hyprctl -j devices` read plus Hyprland's `activelayout` event, and the lock-key reader (plans 079, 080).
  - `ClockDayName`: pure date-format handling shared by the `haseen.clock` widget and calendar panel.
  - `I18n`: the interface language (§5.8): `tr`, `tn`, `mark`, `formatDate`, `formatNumber`, `rightToLeft`, `locale`, `menuEntry`; its catalogs and `~/.config/haseen/language` are watched.
  - `SecurityRoute`: the one-shot page/item hand-off from the menu's Security rows to the optional `haseen.security` panel (plan 088); `shell/Haseen/SecurityEvidence.js` validates the VAPT CLI's JSON for both, so neither plugin imports the other's files.
- `qs.Haseen.Widgets` holds the shared primitives (`BarButton`, `Glyph`, `PanelSurface`, `BrandImage`, `Pill`, `TrackBar`) and, since plan 115, Omarchy's panel controls on Theme tokens: `PanelButton` (Omarchy's `Button`), `PanelSwitch` (`ToggleSwitch`), `PanelSectionHeader`, `PanelSeparator`, `CursorSurface` and `BorderRing` (a gradient border); since plan 152, `SkewCarousel` and `SkewSlice`, Omarchy's image-picker carousel and its slanted slice, with the arithmetic in `Carousel.js`; since plan 219, `PanelHero` (a panel's head: display glyph, bold title, uppercase caption in `Theme.dim()`, a trailing control), `PanelActionButton` (a borderless square icon button, `urgent` and `outlined` variants), `PanelToolTip` (Omarchy's 400 ms hint) and `FilterInput` (a search line with its caret hidden at the end that takes input-method text); since plan 223, `MenuCard` (Omarchy's menu card: the `[menu]` background and border, `Theme.radius`, 18 px padding, shared by the menu, launcher, clipboard and emoji picker) and `MenuEmptyState` (their empty state: a display-large glyph over one line of title text), with `TrackBar` drawn as Omarchy's PanelSlider and `PanelButton` and `Pill` giving to 0.97 under a press. Since plan 220 it also holds the bar's own primitives after Omarchy's: `BarButton`'s bar look (`inBar`, set by `BarSlot`: an iconSlot cell, the label left of the icon, no hover fill, the 0.9 press), `OpticalGlyph` (an icon's ink scaled to `Theme.barMetrics.iconSize`), `BarOpenMark` (the 2 px accent mark on a widget whose panel is open) and `BarTooltip` (400 ms before the first tooltip, at once for 400 ms after one hides, shared through the `BarTooltipWarmth` singleton). `Theme.easeOut` is Omarchy's ease-out curve for motion that answers the pointer. The `Panel` prefix keeps them from shadowing a plugin's own `Button.qml` or `ToggleSwitch.qml`: an explicit module import outranks the plugin directory's implicit one.
- Compat modules: the code lives in `shell/Compat/{Omarchy,Dms}/`. Quickshell 0.3.1 resolves `import qs.X.Y` only to `<shell dir>/X/Y` (`qsintercept.cpp`), so six relative symlinks at the shell root expose the foreign module names: `Commons`, `Ui` (Omarchy) and `Common`, `Services`, `Widgets`, `Modules` (DMS). They are **only** for adapted plugins (§5.4). Native code never imports them, and `tests/test-native-imports.sh` enforces this (plan 224).

### 5.2 Plugin manifest (`manifest.json`, schema `share/haseen/shell/plugin.schema.json`)

```json
{
  "schemaVersion": 1,
  "id": "haseen.clock",
  "name": "Clock",
  "version": "1.0.0",
  "description": "Time and date in the bar",
  "kinds": ["bar-widget"],
  "entry": { "bar-widget": "Widget.qml" },
  "settings": {
    "format": { "type": "string", "default": "dddd HH:mm", "description": "Qt date format" },
    "showDayName": { "type": "boolean", "description": "Unset follows the date format" }
  },
  "permissions": []
}
```

- `id`: `^[a-z0-9-]+(\.[a-z0-9-]+)+$`. Built-in plugins use `haseen.*`; user plugins use `<user>.*`.
- `kinds` (each kind needs an `entry`):
  - `bar-widget`: an `Item` placed in a bar section.
  - `panel`: an `Item` the host shows in a popup surface. Toggle it with `panel toggle <id>`. A toggle within 1.5 s of a press on a bar widget opens the popup centered under (or beside) that widget on its screen, clamped to the bar; any other toggle (a key, the CLI, the menu) opens it under the panel's own widget on the focused screen's bar, the widget whose press last opened it or else the one with the panel's id, and centers it on the bar edge when neither is on the bar (`share/haseen/shell/PanelPlacement.js`, plan 219). The card (`PanelCard.qml`) fades and grows in over 180 ms and goes in 120 ms before the window is destroyed, animates height changes over 200 ms, and is capped to the screen less a top or bottom bar and gapsOut off each end, scrolling inside; the popup sits on the overlay layer, over a fullscreen window.
  - `service`: a non-visual object created once at startup.
  - `launcher-provider`: a `QtObject` with `prefix: string` and `function query(text): [{title, subtitle, icon, exec(): void, altExec(): void}]`. Input goes to the provider with the **longest** prefix it starts with, so `/ssh` is not a `/` query (plan 301). `altExec` is optional: Shift + Enter runs it, and a row without one runs `exec`.
    Prefixes in use: `>` clipboard history (haseen.clipboard), `=` calculator (haseen.calculator); off by default (plan 081): `@` windows (haseen.windows, `hyprctl dispatch` focus), `:` emoji (haseen.emojisearch, haseen.emoji's list, wl-copy), `/` menu commands (haseen.commands, MenuModel.js leaves; a `when`/`disabled` row only once its guard answered, from the menu's cache or one batch per open) and `?` web search (haseen.websearch, http(s) `url` template, `xdg-open` through `Apps.launch`, no request from the shell).
    The empty launcher lists the enabled prefixes. A provider with an **empty** prefix is asked beside the apps on every non-empty query and adds nothing at rest, so a word the user types finds it without a prefix: `haseen.accounts` (plan 132) lists the Claude, Codex and Grok accounts, runs the switch, an add and the list through the CLI in a floating terminal, and reads `haseen agent account list --json` once per open.
    `/ssh` SSH hosts (haseen.ssh, plan 301, on by default) lists the concrete Host aliases of `~/.ssh/config` and its Includes from `haseen ssh hosts --json`, the recently opened first (`$XDG_STATE_HOME/haseen/ssh-recent`). The helper parses the file as text and caches the parse until a file it read changes; `ssh -G` resolves only the rows on screen, and never where a `Match exec` would make it run a command. Enter runs `haseen terminal run -- haseen ssh open -- <alias>` (a herdr or tmux session named after the host when `~/.config/haseen/mux` says so), and Shift + Enter copies `ssh <alias>`.
  - `overlay`: a full-screen layer surface the plugin owns, such as OSD or lock.
- `settings`: `{ name: { type, default, description, choices } }`. `choices` (plan 305) lists the only values a `string`, `number` or `integer` setting takes, each a value of that type or `{ value, label }`; the default must be one of them, and a repeated value is refused. The Settings panel (haseen.settings) shows such a setting as a button whose list opens in place under it, instead of a text field, and refuses a value outside the list. An Omarchy `enum` or `select` option list becomes `choices` in both adapters (`Compat/Manifest.js`, `shell/lib/plugin.sh`) only when every option is a value of the setting's type, none repeats and the default is among them; any other list leaves the setting typed, so it never makes the plugin invalid.
- `permissions`: declarative. Values: `exec`, `network`, `network:local`, `files:read`, `files:write`, `notifications`. `haseen plugin validate` and `haseen plugin info` show them, and `network` triggers a warning. QML cannot sandbox, so this field is review metadata, not enforcement. The docs say so.
- `requires` (plan 064): `{ "bins": ["cmd"], "tools": ["cmd-or-package"], "layers": ["gaming"], "haseen": "0.2.0" }`, all optional. Unlike `permissions` it is enforced: while a `bins` command is not on PATH, a `tools` name is neither a command nor an installed package (or provider, `pacman -T`), a layer is not applied (`/var/lib/haseen/layers/<name>`) or haseen's `VERSION` is older (major.minor.patch only, so `0.1.0-dev` satisfies `0.1.0`), the plugin is not valid and nothing loads it. Other plugins are unaffected. A `tools` name that no repository knows (`pacman -Si` fails, e.g. Debian's `pulseaudio-utils`) cannot be checked and counts as met. `haseen plugin validate`/`list`/`info` show a refused plugin as `unmet` with the reason (`share/haseen/shell/lib/plugin.sh` `plugin_unmet`); the shell (`Haseen/Plugins.qml` with `Haseen/Requires.js`) probes the facts in one `bash` run per new set, puts the same messages in its plugin errors and sends one notification when a host asks for a refused plugin. The facts are probed again when a plugin directory appears or goes, and on `haseen shell ipc shell reload`. DMS `dependencies` (and its deprecated `requires`) map to `tools`, dropping entries that are not plain names; Omarchy manifests have no requirement field, so an Omarchy plugin may carry haseen's `requires` object as is (an array is read as `tools`).
- Search order: `~/.config/haseen/plugins/<id>/`, then `$HASEEN_PATH/shell/plugins/<id>/`. The first match wins, so a user copy overrides the built-in one.
- Every entry component gets these properties:
  - `pluginId: string`
  - `settings: var` (manifest defaults merged with `shell.json` → `plugins.<id>.settings`)
  - `screen: var` (the `ShellScreen` for bar widgets and panels)
- Credentials (plan 097): a plugin never keeps a token, API key or password
  in `shell.json`, which is configuration and may be shared. `haseen.todoist`
  and `haseen.omarr` keep theirs in a 0600 file in a 0700 directory under
  `$XDG_STATE_HOME/haseen/<name>/` (or upstream's legacy directory, used in
  place so stored secrets are never copied), and hand them to curl through a
  pipe or a 0600 header file, never an argv.
- `haseen.security` (plan 088) is explicitly off in shipped `shell.json`,
  panel-only and lazy. Its read-only `Read.qml` processes consume the CLI's
  versioned evidence; `Haseen/SecurityEvidence.js` validates their schemas and
  `Model.js` builds fixed verb/argv shapes, not a second ownership or
  privilege policy. `haseen.menu` keeps its static
  provider map: Security rows use fixed enable/package guards and one exact
  panel-toggle action. Internal typed page/item roles transfer one consumed
  in-memory selection through `SecurityRoute`, never shell source or a
  dynamic contribution registry.
  Every action goes through `Apps.launch`; previews use Process argv only.
  Service argv includes the displayed unit/FragmentPath expectations; the CLI
  checks them before terminal consent and revalidates again before the root
  gateway. Detached launch has no completion contract: Refresh/reopen only,
  no polling, optimistic success, persisted addresses/drafts or settings writer.
  Identical menu guard expressions share one result per finite batch. The
  menu answers the enablement guard `haseen vapt menu --enabled` from the
  shell's own plugin flag without running it; the CLI itself reads
  configuration without loading provisioning or local-action modules.
  Disabled Security providers still read no inventory.
- Safe mode (plan 061): while `~/.local/state/haseen/safe-mode` exists (JSON `{reason, since}`; `haseen shell recover safe-mode on|off`), `Plugins.held(id)` is true for every plugin whose origin is not `builtin` (user, user:omarchy, user:dms, omarchy, dms). A held plugin has no `entryUrl` and `Config.isEnabled` is false for it, so the running shell unloads it without a restart. A user copy of a built-in id gives way to the built-in. `shell plugins` over IPC reports `held` per plugin and a `safeMode` object. `haseen shell run` creates the state directory, because a `FileView` watch needs its parent to exist.

### 5.3 `shell.json`

```json
{
  "bar": { "position": "top|bottom|left|right", "height": 26, "transparent": false, "mist": false,
           "left": ["haseen.workspaces"], "center": ["haseen.indicators", "haseen.clock", "…"], "right": ["haseen.tray", "…"],
           "overflow": [], "pinned": [] },
  "frame": { "enabled": false, "thickness": 6 },
  "branding": { "mark": "kufic|shield|gate" },
  "plugins": { "haseen.clock": { "enabled": true, "settings": { "format": "HH:mm" } },
               "haseen.tray": { "settings": { "pinned": false } } },
  "services": ["haseen.notifications", "haseen.osd", "haseen.polkit", "haseen.idle", "haseen.lock", "…"]
}
```

`share/haseen/default/shell.json` holds the full default. The screen frame is
off by default (`frame.enabled: false`; owner, 2026-10-25, "No frame by
default", plan 115) and turns on only where shell.json says `true`.
`frame.radius` defaults to `Theme.radius`, which mirrors Hyprland's
`decoration:rounding` (plan 115). Window corners are no longer the frame's
(plan 114, reversing plan 046's direction): Hyprland's `decoration.rounding`
is the theme's own, as in Omarchy, where `looknfeel.lua` leaves it at 0 and a
theme's `hyprland.lua` may set it (`solitude` 6, `haseen` 4); the shell reads
Hyprland's value back, as Omarchy's `Style.cornerRadius` does. `haseen theme
set` no longer writes `current/theme/rounding.lua`. Double-clicking the bar toggles `bar.transparent`: on
empty space and, as in Omarchy's bar, on a widget too (a passive `PointHandler`
over the bar, so the widget still gets both clicks), but not on the overflow
chevron or in arrange mode. The text color then comes from
`Theme.barForeground`, which is set at runtime from the wallpaper under the
bar (`bin/haseen-bar-text-color`) and is not a theme key. Every bar widget's
normal-state text uses `Theme.barForeground`. The script point-samples the
strip and runs only when transparency, `bar.mist`, the bar's edge or size, the
theme colors, the screen or the wallpaper link's target changes, never on a
timer; one run is a bounded ImageMagick pass (a 1920 px canvas, 512 MiB, no
disk or map spill, 5 s). With `bar.mist` on (off by default, `haseen bar
mist`, plan 211), a strip neither theme color can carry gets
`BarMist.qml`, a gradient of `Theme.bar.background` on the bottom layer
behind a transparent bar (no blur), and keeps the theme's text.

A bar widget that is invisible (`visible: false`, also inside an Omarchy or
DMS host) or reports `implicitWidth` 0 gets a zero-size slot: no room and no
press area.

**The bar's look (plan 220, after Omarchy 4.6's bar).** 26 px high on a top
or bottom bar unless `bar.height` says otherwise; the sections sit 8 px from
the ends with nothing between widgets, each icon in a fixed iconSlot cell
(`Theme.barMetrics`) with its ink normalized to the icon size; status widgets
are icon-only, their figures left of the icon when a widget's
`showPercentage` (the weather's `temperature`) asks for them. No hover fill:
a pointing hand and, after 400 ms, Omarchy's tooltip; a press shrinks the
mark to 0.9. A muted, off, paused or disconnected state keeps
`Theme.barForeground` and changes only the glyph; a state that wants
attention takes `Theme.bar.active`. While a widget's panel is open, a 2 px
accent mark sits on its inner edge (`BarSlot.qml` reads `openPanels` from
`shell.qml`; a widget opening another plugin's panel names it in
`barPanel`). The default order is Omarchy's: indicators, clock and weather
in the center (media after them), and the right section ends with
bluetooth, network, audio, battery.

**Tray anchor.** `haseen.tray` anchors the right section: when listed in
`bar.right` it is always drawn first there, whatever its index, and nothing is
placed before it (`Overflow.sections`). An id listed in two sections is shown
once, where it comes first (left, center, right).

**Overflow.** When the sections do not fit the bar's length, widgets move into
a panel behind a chevron at the end of the bar (the right end, or the bottom of
a vertical bar), shown only while something is in it or the panel is open.
"Does not fit" means a side section comes within `Theme.gap` of the centered
center section (or, with no center, of the other side section).
`share/haseen/shell/Overflow.js` decides, and `tests/test-bar-overflow.sh`
tests it:

- `bar.overflow` ids are always in the panel, first, in their order, from any
  section. The tray never is.
- Then, automatically, the right section gives up widgets from its innermost
  end (the first after the tray) outwards; if the left section still reaches
  the center, it gives up its innermost (last) widgets. The center section never
  overflows on its own. `bar.pinned` ids, the tray and zero-width widgets are
  never moved automatically; `bar.overflow` wins over `bar.pinned`.
- The chevron's own length counts. A widget that left comes back only once it
  fits with `2 × Theme.gap` to spare, so a width that wobbles does not flip it.
- Each screen's bar computes its own, again whenever a widget's size, the bar's
  length or these settings change (bindings and a deferred call, no timer).

**Nook** (plan 095). `haseen.nook` (off by default), placed in a bar section,
is the panel's opener instead of the chevron: the panel opens under it
(`Bar.toggleOverflowFrom`), the chevron shows only in arrange mode and during
a drag, the nook's
length replaces the chevron's in the fit, and `Overflow.fit`'s `never` keeps
it out of the panel, `bar.overflow` included. It takes no room while the panel
would be empty.

The widgets live in a pool, one slot per shown widget per bar
(`BarStrip.qml`, `BarSlot.qml`), in an order that does not depend on the
sections; each section only keeps a cell for each of its ids
(`BarSection.qml`), and the slot moves into it. The panel
(`BarOverflowPanel.qml`, lazy) slides out under the chevron, placed by
`PanelPlacement.offset`, and holds the widgets live: each one's slot is moved
into the panel's cell while it is open and back to a zero-size, clipped cell in
the bar when it closes. A widget is never rebuilt or hidden by any of this, nor
by a move within or between sections (an id leaving the pool goes a moment
later, so a move written one list at a time keeps it), so widgets keep their
state, IPC targets stay single, and a click opens their own popup as in the
bar.
Its window spans the bar edge from the popups' origin, transparent and without
input outside the card, so native panels open under the widget and Omarchy
popups (`Ui/KeyboardPanel.qml`) below the panel; the panel stays open under such a
popup and closes with it. Escape or a click outside closes it.

**Dragging** (plan 112, after Omarchy 4.5's bar) needs no mode. A press on a
widget belongs to the widget: a click, the wheel, the right and middle buttons
and a double click reach it as if nothing were around it. A `DragHandler` on the
widget's slot only watches until the pointer has traveled one and a half times
Qt's drag distance (`BarDrag.threshold`, 15 px by default) with the left button
held; then it takes the pointer over, the widget's own press is canceled (no
click), and the widget moves:

- its ghost follows the pointer (`BarDragOverlay.qml`, an overlay window with
  an empty input mask, only while a drag lasts) and its cell folds away; the
  section it would land in opens a room of its length there, so the widgets
  make way as the pointer moves. Where it lands is worked out by
  `Overflow.dropTarget` from the bar as the drag found it, so the room moving
  does not move the target: within its section, in another one, onto the
  chevron (which shows during every drag; the panel's end) or, while the panel
  is open, in front of the panel cell under the pointer (into
  `bar.overflow`); out of the panel into the bar it is pinned (out of
  `bar.overflow`, into `bar.pinned`). A drag that starts in one window (bar or
  panel) keeps the pointer until the release, so the bar maps the panel's
  coordinates onto its own;
- letting go saves it with `haseen bar move <id> <left|center|right|overflow>
  [--before <id>] [--pin]` (`Overflow.move` holds the rule; a drop where it
  already was writes nothing). Nothing ever lands in front of the tray, and
  the tray never moves. Letting go anywhere else, Escape in the overflow
  panel, or a grab the compositor takes away puts it back with nothing saved.
  The bar never takes the keyboard: exclusive focus requested mid-drag made
  Hyprland drop the pointer grab the moment the ghost appeared (plan 120), so
  Escape cancels only from the overflow panel, which already has it; a drag
  that hears nothing for 15 s also ends;
- the overflow fit waits while a widget is dragged.

A widget keeps a drag of its own: a `MouseArea` with `drag.target` or
`preventStealing`, or a `Slider`, holds the mouse grab from Qt's own, smaller,
drag distance on, and the bar never takes it over; a native widget can also
set `barDraggable: false`. Hold empty bar space for 200 ms, or drag it past the
same threshold, and the bar moves instead: the screen edge nearest the
pointer, on the screen being dragged on, is previewed as a bar, and letting go
there saves it like `haseen bar position`. `bar.position` is one for every
screen, so every bar moves. A short press never moves the bar; a double click
on empty space still asks for transparency and a right click still arranges.

**Arrange mode** stays for what dragging does not do: it opens the panel (even
with nothing in it) from its footer's **Arrange**, a right click on the
chevron or on empty bar space, `haseen bar arrange` or Appearance › Bar › Arrange
widgets in the menu. Widgets then show an outline and a click moves a widget
between the bar and the panel instead of reaching it (`haseen bar overflow
add` from the bar, `pin`, "keep in bar", from the panel), and four edge
buttons in the footer move the bar to another screen edge (`haseen bar
position`), live, with the panel following. A drag works there too.

A modifier gesture could not have done any of this: Wayland only tells the
client with keyboard focus about Shift, and a bar never has it until a drag
starts. The same edits from a terminal: `haseen bar overflow
add|remove|pin|unpin <id>`, `list`, and `haseen bar move`. A widget that is
in no section yet goes in with `haseen bar add <id> <left|center|right>
[--before <id>]`, which turns the plugin on when it was off and refuses a
widget already in the bar.

Shared state flags live in `~/.local/state/haseen/flags/<name>`; the file
existing means on. The names are `dnd`, `idle-off`, `screensaver-off`,
`nightlight`, `recording` and `gestures`. Commands write them, and QML reads
them only through the `qs.Haseen.Flags` singleton. `gestures` is written by the
`gestures` hardware quirk on a machine with a touchpad; the `haseen.gestures`
widget is listed in the default `bar.right` and takes no room without it, so
enabling it never rewrites the user's `shell.json`. Omarchy 4.6's default
gestures are its `defaultGestures` setting, off until
`haseen toggle default-gestures on` or the panel's switch: every gesture slot
`shell.json` leaves unset then takes Omarchy's action in haseen's terms, and
`haseen gestures apply` leaves the set out while a file in `~/.config/hypr`
calls `hl.gesture` itself (plan 215).

Settings live in **six** stores, and `share/haseen/lib/settings.sh` is the map
over all of them (`haseen settings list`, `haseen settings set <key> [value]`,
plan 045). The split is deliberate and the index does not change it:
`shell.json` is the user's hand-edited document (a plugin's settings fall back
to its manifest's defaults); other one-value files under `~/.config/haseen`
(the mono font) are each owned by one command; `flags/` is session state a
command must be able to flip several times an hour without rewriting a config
file; `~/.local/state/haseen/toggles/hypr/*.lua` is Lua because Hyprland reads
Lua; other `~/.local/state/haseen` files hold the theme name, the active shell
and the remembered power profile; `~/.config/uwsm/env.d/60-haseen-defaults` is
read by uwsm before anything could read `shell.json`. `haseen settings set`
owns no state: it `exec`s the command that already owns the key. Each row says
what that command takes, so on/off always mean the setting as listed (`gaps
off` runs `haseen toggle gaps on`, the no-gaps mode), and a key an editor owns
takes no value.

Runtime contexts (plan 062): `haseen context normal|focus|game|present`
switches several of those flags as one. Entering from normal records them in
`~/.local/state/haseen/context/saved`; leaving sets every one back to that
record, and a second context replaces the first against the same record. The
flag `context` holds the active name (absent = normal) and is read through
`Flags.context`; only the command writes it. Game also writes
`toggles/hypr/context-game.lua` and applies it live, and restores the
animations, blur, shadow and VRR values it read with `hyprctl getoption`; it
also sets the performance power profile and scx_loader's Gaming mode and
puts back what it changed (plan 298). The game watcher is the
`haseen.indicators` service, a default service: a Steam or gamescope window
opening enters game, the last one closing leaves it, and `haseen context
auto-game off` empties its patterns and unlists it.

Workspaces (plan 105): `toggles/hypr/workspace-layout-<id>.lua` calls
`haseen.workspace_mode({ workspace, mode })` (`default/hypr/workspace-modes.lua`),
dwindle and scrolling as Hyprland layouts, floating by floating the
workspace's windows, tagged `haseen-mode-floated` so only those tile again,
each where it tiled or, if it had the screen, was out of view, or opened or
arrived there later, cascading down from the center (plan 207); `haseen toggle workspace-layout` steps
dwindle, floating, scrolling (Omarchy 4.6's order) and its `current` answers
for Omarchy's command. Per-monitor workspaces are off until
`haseen toggle monitor-workspaces on` writes `toggles/hypr/monitor-workspaces.lua`,
which calls `haseen.workspaces.enable()` (`default/hypr/monitor-workspaces.lua`):
SUPER + 1..0 then address the focused monitor's block of ten Hyprland ids.
Hyprland writes the blocks to `monitor-workspaces`, one line per monitor ever
seen, `block<TAB>connector<TAB>identity` (make, model and serial; no connector
while it is unplugged), and the haseen.workspaces bar widget reads that file
and the toggle (FileView watches; the toggle again on `configreloaded`) to
show its own monitor's block. `monitor-workspaces-merged` remembers, for the
session, where a workspace that joined another monitor's block came from. A
bind whose action is a Lua function records the expression `hyprctl dispatch`
replays in `haseen.bind_expressions`, which the keybind sheet reads. Hyprland
has no getter for animations, so `init.lua` remembers the last `hl.animation`
spec per leaf in `haseen.animations`, from the defaults to the user's files;
the SUPER + GRAVE console (`default/hypr/qconsole.lua`) borrows
`decoration.dim_special` and the `specialWorkspaceIn/Out` leaves while it shows
and hands back what the config set, so the scratchpad and the screensaver's
workspaces keep the user's.

Idle (`haseen.idle`, plans 019, 082) runs one ext-idle-notify monitor per
non-zero timeout: `screensaverAfter`, `lockAfter`, `dpmsAfter` and
`suspendAfter` (0 = never, the default), which runs `haseen system suspend`.
`onBattery` holds any of those four and wins while UPower's `onBattery` is
true; a plug event recreates only the monitors whose timeout changed, and a
monitor replaced while idle keeps its idle state (displays stay off). Every
timeout is held at 2147483 s: Quickshell's IdleMonitor turns a longer one
into 0 ms. The
`idle-off` flag (Stay Awake, the game and present contexts) removes every
monitor, and the suspend monitor always honors Wayland idle inhibitors.
Hyprland counts only inhibitors on windows, not on layer-shell surfaces.
`haseen setup idle` (Setup › Idle and Suspend) prints and sets the timeouts.
`haseen screen off|on` (plan 084) is the manual DPMS switch, from the menu
(System) and the battery panel too: off waits `--delay` (1000 ms) so the
releasing click or key cannot wake the displays. haseen.idle sends `dpms.on`
only for an off it made itself (`_dpmsOff`), so it never undoes a manual off;
its lock and dpms monitors keep counting from the last input.

The screensaver starts a **screensaver cycle** (plan 140), which lasts until
the next input. Hyprland 0.56 re-checks idle inhibitors on every window map,
focus change and fullscreen change. Each re-check makes every monitor that
honors inhibitors report activity, even when nothing inhibits, and the
screensaver's own terminal sets that off. During a cycle, therefore:
- a monitor reporting activity does nothing;
- the lock and dpms monitors still counting are replaced by input-only ones
  for the time they had left when it started, so they fire at the
  `lockAfter` and `dpmsAfter` in force then; a settings change or a plug
  event during the cycle does not restart them;
- a 1 s input-only presence monitor ends the cycle; ending it dismisses the
  screensaver and turns back on only the displays the service turned off. A
  cycle that ends without input (its screensaver monitor dropped) leaves the
  displays as they are.

A plugin is enabled when it appears in a bar section or in `services`, and
`plugins.<id>.enabled` is not `false`. Unknown ids are skipped with one log line.
Nothing appears on screen for them. A panel or launcher provider needs no
place, so installing does not leave it on: `haseen plugin install` without
`--enable` writes a new id as `enabled: false` (an id `shell.json` already
places or switches keeps that, and so does a reinstall over a plugin that is
already there), and refuses the reserved `haseen.*` namespace (plan 187).

### 5.4 Compat adapters (`shell/Compat/`)

- **Omarchy plugins** (`manifest.json` with `kinds` and `entryPoints`): bar widgets, services, panels and overlays are adapted to native registry records. The source directories `~/.config/omarchy/plugins/` and `~/.config/haseen/plugins/` are read without modifying them. Whole-bar replacements still require their original Omarchy bar host; they are not treated as slot widgets.
- Omarchy imports `qs.Ui` and `qs.Commons` provide the shared panel, keyboard, popup, control, border and theme contracts. A real scoped facade supplies dependencies, popup ownership and settings. Settings writes go atomically to **haseen's** `shell.json`, which stays the record. An accepted asynchronous mutation is not durable until `Runtime.settingsWritten(id, success)` fires.
- `qs.Commons.I18n` and `qs.Commons.Translations` (plan 109) answer Omarchy 4.5's plugin API (`t`, `tn`, `formatNumber`, `rightToLeft`; a plugin's own `i18n/<code>.json`). The language, direction and digits are haseen's (§5.8); Omarchy's own keys read Omarchy's installed catalogs (`$OMARCHY_PATH`, else `/usr/share/omarchy`, `default/i18n/<code>/shell.json`) when its package is there, else the plugin's fallback. Omarchy and DMS panels are not mirrored for a right-to-left language; a plugin that reads `Commons.I18n.rightToLeft` can mirror itself.
- Qt 6.12 added a QtQuick `Color` singleton, and it wins every bare `Color.` whatever the import order, even over a real module imported after QtQuick. So compat files read the palette as `Commons.Color.<role>` (`import qs.Commons as Commons`), as Omarchy 4.0.6 does, and `tests/test-compat.sh` holds it statically and in the engine. A plugin's own bare `Color.` reads QtQuick's singleton (undefined roles) under Qt 6.12. haseen cannot redirect it without editing the plugin, so its author must qualify it (plan 092).
- The one exception: Omarchy plugins may read their settings back from Omarchy's own `~/.config/omarchy/shell.json` (t1nk33r.nearby-share keeps its receiver, mode and device name there), so `updateEntryInline` of an Omarchy plugin also mirrors that plugin's own entry into that file with Omarchy's rule (its object entry in `bar.layout`, in any of Omarchy 4.5's sections `left`, `centerBegin`, `center`, `centerEnd`, `right` and `tray`, else its `plugins[]` marker, becomes `{id, ...entry}`). Only an existing file and an existing entry are touched; the write is atomic and the first one keeps `shell.json.haseen-bak`.
- A compat `KeyboardPanel` remembers the input mask the panel asked for and presents an empty one only while it is closed (fade-out). Its own empty region is never adopted as the panel's request: the `mask` binding notifies before `Component.onCompleted`, and adopting it there left every open Omarchy panel without pointer input.
- Omarchy's font family is the fontconfig `monospace` alias, and its plugins draw Nerd Font codepoints as plain text in it. So `Style.font.family` and the bar facade's `fontFamily` are the monospace: `Theme.font.family`, which since plan 115 is `Theme.fontMono` for haseen's own panels too.
- Compat `Style` and `Color` (plan 115) are facades over `Theme`: the same `shellValues`, state tokens, spacing, type scale, surfaces, radius and edge gap, so an Omarchy plugin and a native panel draw from one source. The host bar's thickness (`Config.barHeight`) stays the plugin's `Style.bar.size*`.
- A plugin's bar widget draws its text at the bar's size and font, whatever it asks for (plan 141). `Compat/BarFonts.qml`, given the widget by `OmarchyHost` and `DmsHost`, walks its visual children (popouts are windows of their own, outside the walk) and binds each `Text` to `Theme.font.body`, or `Theme.barMetrics.iconFont` when it shows only Nerd Font icons, in the bar font; icons and text in a script the bar font lacks (Arabic, CJK) keep their family. A qs.Ui `WidgetButton` with a bar rebinds its own `fontSize` and `fontFamily` (`adoptBarFont()`), so a plugin measuring `button.fontSize` measures what is drawn; a `Text` inside any other component that owns a `fontSize` follows it. Children that appear later are walked on `childrenChanged`. The owner's plugin files are not changed.
- Companion services and overlays of listed Omarchy widgets start once per plugin, shared across monitors. Distinct stable `service:<id>` / `overlay:<id>` keys avoid restarting them during unrelated config edits. Initial settings, source metadata and host APIs exist before plugin completion handlers run.
- Legacy single-segment ids receive a namespace in haseen's registry (`omaconnect` → `omarchy.omaconnect`), while dependency lookups retain the original identity. Original directory names never change.
- **DMS plugins** (`plugin.json`): a `widget` surface is a bar widget (`Compat/DmsHost.qml`) and a `daemon` surface a service (`Compat/DmsServiceHost.qml`, started once like any service, with `pluginId` and `pluginService` set as DMS sets them). A `desktop` surface is an overlay (`Compat/DmsDesktopHost.qml`, below). Other surfaces (launcher, dash) are listed as `unsupported`, and a `settings` component is not shown: haseen has no plugin settings UI. `qs.Common` / `qs.Services` / `qs.Widgets` / `qs.Modules.Plugins` provide the subset these plugins use, drawn with haseen's theme. `savePluginData` applies at once and is written to haseen's `shell.json` through `haseen plugin settings`, the Omarchy settings writer; `PluginService` global variables last as long as the shell. Layer effects (`MultiEffect` drop shadows) draw nothing in the software renderer and would hide what they wrap, so both hosts turn them off once the plugin is built (`Compat/Layers.js`). The source directory is read-only.
- DMS bar widgets beyond the basics: a widget's `popoutContent` opens in `Compat/Dms/Modules/Plugins/PluginPopout.qml`, a popup of the bar window drawn as a haseen panel card, centered on the widget and `Theme.gap` off the bar; its height follows the content, the content exists only while it is open, and `Compat.Runtime.requestPopout` keeps one popout or panel open at a time (a click outside, Escape or the widget again closes it). `PluginService` plugin state (`loadPluginState`/`savePluginState`) is one JSON file per plugin, `~/.local/state/haseen/plugins/<DMS id>_state.json`, written atomically at every change, so the save a plugin makes while the shell tears it down is kept. `Proc.runCommand` runs a plugin's command unchanged: haseen neither rewrites nor blocks a state-changing one (`tlp`, `pkexec`), which is the plugin's to make. `BatteryService` reads UPower and changes nothing. `PopoutService.openSettingsWithTab(page)` opens the haseen panel of the same subject (`network*` → `haseen.network`, audio, theme, wallpaper, notifications) and otherwise logs once.
- DMS desktop widgets, startup checks and services: the surface map is `widget` → bar-widget, `daemon` → service, `desktop` → overlay; `launcher` and `dash` stay unsupported. `Compat/DmsDesktopHost.qml` gives each chosen screen a bottom-layer window (`Compat/DmsDesktopWindow.qml`) holding its own instance of the plugin's component. DMS places widget instances by dragging in an edit mode; haseen has one instance per enabled plugin, placed by `shell.json` `plugins.<id>.settings.desktop` `{ x, y, anchorX, anchorY, width, height, screens }`: x/y are offsets from the anchored edge (`start`, `center`, `end`), without them the widget is centered, without width/height it takes the plugin's `defaultWidth`/`defaultHeight` (`Compat/DesktopGeometry.js`), and `screens` lists output names (absent or `["all"]`: every screen). A manifest `startupCheck` runs through `Compat/DmsStartupGate.qml` before any host of the plugin loads it: once per plugin however many hosts ask, a pass is remembered for the life of the shell, and a refusal (`done("msg")` or `{ title, details }`) keeps the plugin unloaded, is reported through `Plugins.reportError` and a notification, and is checked again on the next request. `qs.Services` adds `DgopService` (system figures from haseen-sidecar's `sysusage` stream, the sampler haseen.sysusage uses), `MprisController`, `CavaService` (cava while a `qs.Common.Ref` holds it), `WeatherService` (the reading of the `weather` role provider; no request of its own) and a read-only `DMSNetworkService` (Quickshell's NetworkManager binding; no control functions).
- Adapted records expose `compat`, `upstreamId` and `unsupported`; component errors affect that plugin alone. This is **not a sandbox**. Package prerequisites, device permissions, credentials, direct original IPC handlers and hard-coded Omarchy config/scripts remain the plugin's responsibility. Native equivalents are not assumed identical.
- Omarchy `ShellIpc` helpers negotiate one target owner and hand it to the next enabled instance on teardown. Immutable original direct `IpcHandler` children cannot be universally deduplicated by host injection. Native panels remain lazy; existing legacy inline Item bodies preserve their ids and may be eager.
- Verification compiles every original entry without activating it first. Hazardous original services are exercised only inside a read-only, offline namespace with a private home/run/dev/proc and non-activating D-Bus, never directly on the owner's account.
- **Command shims** (`shell/Compat/bin/`): `haseen shell run` (the unit and `haseen shell restart` both go through it) puts this directory, then `share/haseen/omarchy/bin`, first on the shell's `PATH`. `dms` (DMS plugins) → `haseen capture screenshot` for `dms screenshot` (modes and flags translated), `haseen shell ipc` for `dms ipc`, and a desktop notification for its `toast` target. `ydotool` (DMS on-screen keyboards) is not an `exec`: `ydotool key CODE:STATE …` becomes Hyprland `send_key_state` dispatches (key code + 8, modifiers held between calls in `$XDG_RUNTIME_DIR/haseen`) aimed at the active window of the shell's own Hyprland instance, because haseen runs no root `ydotoold` and gives nothing `/dev/uinput`; it takes `--dry-run`, which creates nothing (not that directory, not its lock), and other ydotool commands go to a real ydotool further down `PATH`.
- **Omarchy's commands** (`share/haseen/omarchy/`, plans 093 and 102; plans 052, 057 and 060 began it as shell shims): every command Omarchy 4.0.6, 4.5 and 4.6 ship (`omarchy` and 694 `omarchy-*`: 4.0.6's 445, the 93 that 4.5.0-rc1 adds, `omarchy-kernel` from after its tag, and the 155 that 4.5.0 and 4.6.0-rc2 add, plan 204) except the Apple-hardware ones has an answer here, so Omarchy plugins, keybinds, habits and Omarchy's own scripts reach haseen. Omarchy's own code reaches some of them, so they answer exactly as Omarchy's do and are never `refuse` or `inert`: `omarchy-hw-platform`, which every initramfs build runs through Omarchy's mkinitcpio drop-in, and the predicates that run it stand alone (`bash -p`, nothing of haseen's sourced); the other hardware predicates, `omarchy-i18n` and `omarchy-agent-account-exec` (which Omarchy's mise wrappers put in front of every `claude`, `codex` and `grok`) are faithful ports. The other agent-account commands run Omarchy's installed copy until haseen has accounts of its own (plan 108). Omarchy's fastfetch config asks `omarchy-branding-about-cpu` for its CPU rows by name, so that one is faithful too. The commands haseen has no answer of its own for yet (4.6's agent, local-model, camera, Game Vibes, network and Bluetooth control commands) run Omarchy's installed copy (`omarchy_passthrough_row`) and refuse where Omarchy is not installed; the agent ones go to the agents panel (plan 205) and the model ones to a later plan. 4.6's boot-image commands (`omarchy-boot-*`, `omarchy-update-boot-splash`, `omarchy-theme-set-splash*`) are refused, so an Omarchy hook that reaches them by name stops before it rebuilds a boot image (plan 203 owns the hooks). `commands.tsv` records each one as `name<TAB>kind<TAB>target<TAB>note`, kind one of:
  - `shim`: `bin/<name>` links to `dispatch`, which `exec`s the haseen command in `target` (`omarchy-update` → `haseen update`);
  - `translate`: a script mapping Omarchy's arguments, verbs or output onto a haseen command (`omarchy-notification-send`, `omarchy-menu`, `omarchy-toggle-idle`, `omarchy-shell` onto `haseen shell ipc`);
  - `port`: Omarchy's script adapted under MIT, its state, paths and branding haseen's (hardware probes, window helpers, `omarchy-launch-shell`);
  - `refuse`: a link to `dispatch`, which prints `<name>: not available under haseen.`, the note (why) and `The haseen way: <target>` (`No haseen equivalent: …` for a target of `none: …`) and exits 1: Omarchy's behavior would break a haseen rule (ADR 0001's `pacman.conf`, mirrorlist, HOOKS, Limine and SDDM; `PKG_DENY`; the package order) or belongs to Omarchy's own install, release or development machinery;
  - `inert`: nothing to do under haseen; one line on stderr, exit 0;
  - `apple`: recorded, not provided.

  `lib.sh` finds haseen from the script's own location (they run from `/usr/local/bin` with no `HASEEN_PATH`) and sources `lib/common.sh`, so every change honors `--dry-run`. `bin/omarchy` routes `omarchy a b` to the longest `omarchy-a-b…`, with Omarchy's aliases, and `omarchy commands` lists what each does here. `install.sh` links every `bin/<name>` into `PREFIX/bin` as `../share/haseen/omarchy/bin/<name>`, ahead of an installed Omarchy's `/usr/bin` copies; a file there that is not that link is never replaced, and `--uninstall-tree` removes only the links. An Omarchy-seeded `~/.config/uwsm/env` can prepend `$OMARCHY_PATH/bin` to the session's `PATH`, so the desktop layer's `~/.config/uwsm/env.d/10-haseen` (sourced after it) and the shell init (`default/shell/init.sh`) put `share/haseen/omarchy/bin` first; `haseen doctor` checks the compositor's `PATH` (from Hyprland's `/proc/<pid>/environ`) and the terminal's, and fails when another directory's `omarchy-launch-shell` comes first. Shell restarts never start Omarchy's shell: `omarchy-launch-shell` (where Omarchy's own `omarchy-restart-shell` ends, through `hyprctl dispatch exec_cmd`) and `omarchy-restart-shell` stop any Quickshell instance of `$OMARCHY_PATH/shell` and start or restart the desktop shell haseen uses (`haseen-shell.service`, or `dms.service` after `haseen shell use dms`); `omarchy-update` is `haseen update`. `omarchy-battery-status [--shell]` → `haseen battery status` (plan 060): the charge-limit window comes from `charge_control_*_threshold`, not UPower's fixed 75-80% default. `haseen battery limit set|off|save|restore` writes and records it in `/etc/haseen/charge-limit`; `haseen setup battery-limit on` (opt-in, laptops only) installs `haseen-charge-limit.service` and a system-sleep hook to restore it, and a udev rule (plan 213) that runs `haseen battery limit rearm` when a charger goes offline or the battery reports Full, which ends `haseen battery limit once` (charge to 100% one time; `omarchy-battery-limit once`). The unit, both system-sleep hooks and the rule name the installed router by absolute path (`lib/root-hooks.sh`), never `haseen` on `PATH`, and are written only from a tree root owns (`root_trusted_haseen`, plan 296); a migration rewrites older ones. The power panel's 24-hour chart reads UPower's own history (`haseen battery history`, `GetHistory`, when the panel opens); its Last sleep row reads `/run/haseen/last-sleep`, which `haseen battery sleep record` writes from the opt-in hook `haseen setup sleep-stats on` installs. Absolute-path calls (`/usr/bin/omarchy-*`, `$OMARCHY_PATH/bin/…`, Omarchy's own units) still run Omarchy's copies; their inner calls by name reach haseen. `haseen doctor` reports whose commands come first on `PATH` and an Omarchy shell running beside haseen's.
- **Omarchy's own packages** (plan 101, `share/haseen/lib/omarchy-guard.sh`). On a machine that keeps `omarchy` and `omarchy-settings`, two absolute paths matter: `/usr/bin/omarchy-migrate` and Omarchy's own `/usr/bin/omarchy-update` (which runs it right after its pacman transaction) run Omarchy's migrations, which edit Limine, the owner's plugin directory, fcitx5 and haseen's packages; and `omarchy-settings`' install scriptlet copies `Theme=omarchy` over `/etc/plymouth/plymouthd.conf`. So:
  - every migration the package ships is recorded as done in Omarchy's own ledger (`~/.local/state/omarchy/migrations/<name>.sh`, or `$OMARCHY_MIGRATION_STATE`): `haseen migrate omarchy` for the user, the migration `1792605416-seal-omarchy-migrations.sh` once, and the base layer's pacman hook `50-haseen-omarchy.hook` after every transaction that installs or upgrades either package, which runs `haseen omarchy guard` as root: the seal for each login account with `~/.local/state/haseen`, through `runuser` as that user, and `plymouth-set-default-theme haseen` when haseen's splash is installed and the file names Omarchy's. The hook sorts before the initramfs and Limine hooks, so an initramfs built in the same transaction embeds haseen's splash. Its Exec names `PREFIX/bin/haseen`, so `install.sh --uninstall-tree` removes it with the tree when it names that prefix's haseen; a hook naming another one stays (plan 186);
  - the ledger is Omarchy's own state, never a file haseen seeded, so writing it is not editing a user's file: haseen only adds a marker for a migration that has none, never changes or removes one Omarchy wrote, and never touches a ledger entry that is not a regular file (it names it and seals the rest);
  - the hook runs its `Exec` as root, so it is written only when what that runs is root's alone (`root_trusted_haseen` in `lib/common.sh`): the `haseen` it names, followed as the router resolves it, the `haseen-omarchy-guard` beside the router's target, the `share/haseen` tree there with every entry in it, and every file in its `lib/`, each checked along every directory and symbolic link on its path: the installed tree, never a checkout. The Secure Boot hook is held to the same check, which adds `layers/secureboot/` (`secureboot.sh`, and `limine-hash-assets.sh`, which it runs as root);
  - Omarchy's machine fixes the seal skips have haseen equivalents or need none: its polkit-1 repair is the migration `1792605417-polkit-faillock.sh`, which a first install runs rather than seals, as it does `1792605416-seal-omarchy-migrations.sh` (both carry `# haseen:seal run`: a HOME new to haseen says nothing about the machine, plan 186); the sysctl apply-now migrations only apply files that boot applies anyway;
  - `omarchy-migrate-notify.service` (absolute `ExecStart`, so haseen's answer to that name never ran) runs `/usr/bin/true` through a drop-in installed with the user units;
  - Omarchy 4.6 (plan 203) adds two boot image rebuilds that would bypass haseen's Secure Boot hook, whose triggers an `omarchy-settings` or `quickshell` transaction does not match: the `omarchy` package's `91-omarchy-initcpio-rebuild.hook` (its `omarchy-boot-rebuild` is `limine-mkinitcpio` on a Limine machine, the first time included) and `90-omarchy-boot-splash.hook` (after sway, seatd, quickshell or wlroots upgrades, when HOOKS names `omarchy-splash`). `omarchy-settings`' HOOKS baseline names `omarchy-splash` in plymouth's place once sway, seatd and quickshell are installed. The base layer, on every machine, links `/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook` to `/dev/null` (pacman's override; never over a file that is not haseen's link) and installs `default/omarchy-guard/zz-haseen-splash.conf` as the last `mkinitcpio.conf.d` drop-in, which puts plymouth back, and so the splash hook exits at its own check. pacman reads its hook directories once per phase, so the link must exist before the transaction that brings 4.6: `haseen update` writes the guards before `pacman -Syu` (its migrations run after it), and `default/omarchy-guard/50-haseen-omarchy-pre.hook`, a PreTransaction hook running only coreutils, puts a missing link back before any `omarchy` or `omarchy-settings` transaction, `pacman` run directly included. `haseen omarchy guard` writes the link and the drop-in once 4.6's files are on disk, and migration `1796155431-omarchy46-boot-guard.sh` reaches machines set up before;
  - `haseen doctor` reports unsealed migrations, a missing hook, plan 203's three guards and `omarchy-splash` in HOOKS, Omarchy's splash over haseen's, and every enabled Omarchy user unit (`omarchy-*`, `bt-agent`, OWE's `owed`), with what to do.

### 5.5 IPC

`haseen shell ipc <target> <fn> [args]` calls `qs -p $HASEEN_PATH/shell ipc call …`.
When `~/.local/state/haseen/active-shell` contains `dms`, it hands the call to
`$HASEEN_PATH/layers/dms/ipc-translate`, so Hyprland binds work with either shell.

| target | functions |
|---|---|
| `shell` | `reload()`, `plugins(): string` |
| `panel` | `toggle(id)`, `close()` |
| `compat` | `summon(id, payload): string`, `toggle(id, payload): string`: Omarchy's `shell summon\|toggle` as `omarchy-shell` hands them on for any id that is not a `haseen.*` panel (plan 145); the JSON payload reaches the plugin, and the answer is `ok` only when something opened or closed, else `unavailable: <id>` (where the shell knows why, the reason is in its log; a plugin's `open` that returns false gives none); a plugin whose `open` throws leaves the answer empty (the error is in the log), which is no `ok` either |
| `launcher` | `toggle()` |
| `menu` | `toggle(path)`; `haseen menu [path]` wraps it. `select(request): string`: the card as a pick list (plan 071) on a JSON request file `{prompt, options, selectionFile, doneFile, width, height}`; the choice goes to `selectionFile`, then one line to the caller's FIFO `doneFile`, also when nothing was chosen; answers the shell's PID, or `unavailable` when no menu plugin is on (a menu that is on but does not take the request gets the FIFO line instead, plan 196). `haseen menu select` wraps it and exits 1 on `unavailable` |
| `lock` | `lock(): string`: `ok` once the plugin that provides `lock` has the request, `unavailable` when none does (off, failed to load, not loaded yet); `haseen system lock` then asks logind, and the sleep lock warns (plan 196) |
| `notifications` | `clear()`, `toggleDnd()` (also writes the `dnd` flag); Omarchy 4.6's verbs, each answering `ok`, or `unavailable` when the provider lacks the role function (plan 244): `act(): string` and `invokeLast(): string` (the role's `invokeLast()`: click the newest card), `dismissAll(): string` (`dismissShown()`: every card shown, Recent and history kept), `dismissOne(): string` (`dismissOne()`), `showHistory(): string` (`showHistory()`: the last few back on screen). haseen.pager provides all of these; haseen.notifications only `clear` and `toggleDnd` |
| `bar` | `toggle()`, `transparent(mode)`, `mist(mode)`, `position(pos)`, `tray(mode)`, `overflow(verb, id)`, `move(id, to, before, pin)`, `arrange(mode)` (focused screen, session only), `status()` (with each screen's `overflow` panel and `arranging`) |
| `screensaver` | `start(style)` (`ttfx`, `omarchy`, `native` or `default`; `omarchy` is Omarchy 4.6's native screensaver binary, plan 214) |
| `nightlight` | `on()`, `off()`, `toggle()`, `refresh()`, `status(): string` |
| `pager` | `count()`, `probe()`, `cards()`, `clear()`, `dnd()`, `expand()`, `snooze(minutes)`, `snoozeAll(minutes)`, `unsnooze(key)`, `snoozes()`, `codes(state)`, `open(deckKey)`, `act(identifier)`, `reply(text)`, `dismissOne()`, `dismissAll()`, `dismissShown()`, `invokeLast()`, `showHistory()`, `forgetHistory()`, `dismiss(summary)`, `recent(action)`, … (plan 025); `bin/haseen-notification-dismiss` calls `dismiss(summary)` and, with `--all`, `dismissShown()` (every card shown, across decks; `dismissAll()` closes one deck, plan 234) |
| `haseen.prayers` | `refresh()`, `status()` (plan 026) |
| `keybinds` | `toggle()`, `open()`, `close()`: the haseen.keybinds sheet; the default SUPER + F1 bind calls `toggle()` (`default/hypr/binds.lua`) |
| `haseen.browser-picker` | `pick(request): string` on a JSON request file `{urls, flags, selectionFile, doneFile}`: the chosen argv goes to `selectionFile`, then one line to the caller's FIFO `doneFile`, also when nothing was chosen; answers the shell's PID. `bin/haseen-browser-picker` calls it once per link (plan 096) |
| `background` | haseen.background's transition (plan 161), called by `theme_background_reload` in `share/haseen/layers/theme/theme-lib.sh`: `begin(oldPath, newPath): string` (`loading`, or `skip <reason>`), `state(): string` (`idle`, `loading`, `playing`, `holding`, `leaving`; the last three mean the screens are covered), `shown(): string` (swaybg has been restarted), `status(): string` (JSON) |
| `osd` | `lockkeys()`: read Caps/Num Lock once and show a change (the default `code:66`/`code:77` release binds call it; plan 079), `level(kind, percent)`: show a keyboard backlight's (`keyboard`) or a DDC monitor's (`brightness`) level, which `haseen brightness up\|down` reports (plan 231), `state(): string` |
| `stage` | `toggle(): string` on the focused screen (`opened`, `closed`, or `refused: <reason>`: `locked`, `game`, `fullscreen`, `empty`), `close()`, `status(): string` (plan 163); no key is bound by default |

Plugins with `settings.debugIpc` expose test-only targets named after the
plugin, for example `haseen.menu`, `haseen.launcher` and `haseen.themepicker`.
Smoke tests drive the UI through these, never through injected input.

### 5.6 haseen-sidecar

`core/sidecar/` (Rust, plan 167; it replaced the Go daemon of plan 032 and answers as it did, byte for byte, but for the differences plan 167 lists: an idle exit up to 1 s sooner, the later of two clients' GPU choices, `bad json` past 100 levels of nesting, and a theme's pace clamped to one frame of 100 ms, with `inf` asking for no wipe; since plan 199 it also stops `nvidia-smi` when the last sysusage subscriber leaves and forgets its CPU, process and GPU baselines over a gap, so the first sample after one is -1, not an average over the gap) builds `haseen-sidecar` into `share/haseen/sidecar/` with `cargo build --release --locked` (`tools/build-sidecar.sh`), in a target directory outside the tree (`$CARGO_TARGET_DIR`, else `$XDG_CACHE_HOME/haseen/sidecar-target`). Its one dependency is `libc`. A machine without a working cargo, or whose compiler cannot build the crate, fetches the binary from the `sidecar-v<share/haseen/VERSION>` release, checked against its `SHA256SUMS` (plan 127), so an install needs no toolchain. `tools/release-sidecar.sh` publishes static musl builds for `linux/amd64` and `linux/arm64`, and runs each one's `-version` (arm64 under `qemu-aarch64-static`) before it uploads. `qs.Haseen.Sidecar` (`shell/Haseen/Sidecar.qml`) starts it on demand and talks JSON lines over `$XDG_RUNTIME_DIR/haseen/sidecar.sock` (`core/sidecar/src/proto.rs`). The daemon greets with its capabilities, runs a stream only while some client subscribes to it, and exits 5 minutes after its last client leaves. `haseen sidecar status` (`bin/haseen-sidecar`) shows the binary, the socket and the border wipe's state; without socat it tells a live socket from a stale one with `ss`, and `stop` sends SIGTERM (plan 199).

| stream | what | subscriber |
|---|---|---|
| `sysusage` | CPU, memory, GPU, processes (plan 032); with `system`, the CPU temperature and clock, network rates and disks | the haseen.sysusage widget, the DMS `DgopService`, the haseen.computer service, which keeps the panel's 90 s history (with `system`, every 3 s, for the life of the shell; plans 162, 165), or the panel itself while open when that service is off |
| `borderwipe` | turns the active border's gradient for a theme that asks (§7, plan 069) | `qs.Haseen.BorderWipe`, while the theme's `colors.toml` has `border_wipe` |

Methods: `subscribe`/`unsubscribe` (with `stream`), `capabilities`, `status` (answers `{"borderwipe": {state, reason, secondsPerTurn, angle, frames}}`), `shutdown`.

The border wipe loop (`core/sidecar/src/borderwipe/`) is a port of the owner's `hypr-border-wipe` from luna. Each frame is one `eval hl.config(...)` on Hyprland's request socket (connect, send, receive, close), built in a reused buffer, with no process started. Frames run at most 10 a second, a degree each at 36 s a turn. Its states:

- `off`: nobody subscribed, or the theme asks for no wipe.
- `waiting`: Hyprland is not answering. It retries every 2 s and reconnects when the socket returns. A shell started after a Hyprland restart subscribes with the new instance's signature.
- `native`: Hyprland's `borderangle` leaf loops. The loop stands aside, so the two never run together.
- `paused`: the `game` context (`flags/context`), `animations:enabled` false, or no window focused. The first two are read every 2 s; focus and reloads come from Hyprland's event socket.
- `running`.

A reload that hands the border back (a theme without the wipe, or one that `borderangle` turns) after frames went out gets one more `reload`, so that a late frame cannot keep the old gradient.

`haseen-palette` (`core/palette/`, Rust since plan 167's third phase; plan 034) is built beside the daemon by the same script and fetched from the same release. It is the wallpaper extractor behind `haseen theme wallpaper`: a port of the Go generator it replaced that writes the same palette and `--json` line, byte for byte, for the corpus in `core/palette/tests/corpus/` (PNG, GIF, JPEG and WebP; the Go answers are `core/palette/tests/golden/`). Its `colors.toml` differs from Go's in one key: `selection_foreground` is the foreground, which the clamp holds at 4.5:1 on the selection, where Go wrote the background, 1.4:1 under every terminal's selection (plan 194). Its decoders, scaler and float functions follow Go's, so a palette does not move by a step. It has no dependencies. Images over 20000 px a side or 200 M pixels are refused from their header. Palettes are cached on the image's SHA-256 under `$HASEEN_PALETTE_CACHE`, else `$XDG_CACHE_HOME/haseen/palette/`, written atomically (a temporary file of the writer's own, named with its PID, renamed); a palette that could not be cached is still printed, with the error as a warning (plan 194). The cache version is 3, so no palette the Go generator cached is reused.

### 5.7 wootingd (plan 099)

haseen has one compiled language, Rust: haseen-sidecar and haseen-palette
(§5.6, plan 167) and `core/wootingd/`. wootingd is the daemon the owner wrote for the t1nk33r.wooting plugin,
vendored by owner decision (2026-10-21) with its behavior unchanged; plan 153
added each profile's settings and color to what it publishes, decoded from
replies it already read.
`tools/build-sidecar.sh` builds it with `cargo build --release --locked`
in a target directory outside the tree (`$CARGO_TARGET_DIR`, else
`$XDG_CACHE_HOME/haseen/wootingd-target`) and installs the binary as
`share/haseen/sidecar/wootingd`. Without a working cargo, or when the build
fails, it says so and skips it (no release carries it): the daemon
serves one off-by-default plugin and never stops an install.
`HASEEN_REQUIRE_CARGO=1` makes that an error. Its
one dependency is `parking_lot`; no Wooting SDK is linked. CI installs
`rust` and runs its 60 unit tests (`tests/test-wootingd.sh`).

- **One owner.** Only one process may hold a Wooting keyboard's vendor
  command interface (HID usage page 0xFF55; 0x1337 on standard firmware).
  wootingd is that process; everything else asks it over
  `$WOOTINGD_SOCKET`, else `$XDG_RUNTIME_DIR/wootingd.sock`, one verb line in
  and one JSON line back (`share/haseen/lib/wooting.sh`). It refuses to start
  beside a live socket, without either variable (never a name in `/tmp`), in a
  directory another user owns or that its group or others can write, and over
  a name that is not its own socket; the socket is 0600 from `bind(2)` on
  (plan 296).
- **Device-gated.** `haseen setup wooting on` installs
  `/etc/udev/rules.d/70-wootingd.rules` (`share/haseen/default/udev/`) and
  `~/.config/systemd/user/wootingd.service` with `ExecStart` set to the
  installed daemon (`share/haseen/default/systemd/`). The rule tags the
  keyboard (vendor 31e3) `uaccess` and `systemd` and pulls the unit in with
  `SYSTEMD_USER_WANTS`; the unit `BindsTo=` the keyboard's device unit and is
  never enabled. So wootingd runs only while a Wooting is attached, and
  removes its socket on SIGTERM.
- **Resource profile: a recorded exception to §6.** The daemon is vendored
  (owner, 2026-10-21, plan 099), and plan 153 added no device I/O, so §6's
  2 s floor does not hold inside it. While it runs:
  - one thread reads the active profile every 1.5 s, which is one HID round
    trip, and the profile list every 30 s (`core/wootingd/src/main.rs:52`,
    `:274`, loop at `:992`);
  - a second thread owns the analog interface for the daemon's whole life,
    whether or not anyone subscribed (`main.rs:529`, spawned at `:1015`).
    - It blocks in `poll(2)` for at most 250 ms (`ANALOG_READ_TIMEOUT_MS`,
      `main.rs:513`), so an idle keyboard wakes it about 4 times a second.
    - While keys move, every analog report, up to 1 kHz, is decoded and given
      to the Fn-layer learner (`fnmap.observe`, `main.rs:598`). Broadcasts
      are coalesced to at most 60 a second, and the learned map is written
      to disk only on a release that taught it something.
    - While the interface is absent it retries every 1.5 s (`ANALOG_RETRY`,
      `main.rs:515`).

  The shell side never polls. The 250 ms read timeout only bounds how fast
  an unplug is noticed, so the owner could raise it later.
- **Coexistence.** The owner's t1nk33r.wooting plugin installs the same two
  names. haseen keeps them and takes them over: one rule wants one unit name,
  the name resolves to one file, and the user's unit directory outranks the
  system ones, so the keyboard starts one daemon. `on` saves the plugin's
  copies to `~/.local/state/haseen/wooting/replaced-<time>/` first, removes
  its old always-on `default.target.wants` link, and restarts the one unit;
  it refuses a file of either name that is neither haseen's nor the
  plugin's. `off` removes only haseen's copies.
- **The shell side.** `haseen.wooting` (off by default) has no HID code and
  no timer but a bounded 2 s connect retry: it watches the socket file
  through `FileView` (inotify), so with no keyboard it takes no room and does
  nothing. The panel lists the stored profiles, each with its own actuation
  point, Rapid Trigger and Tachyon Mode and its color (plan 153); its
  keyboard drawing opens
  the shell's analog subscription only while it is shown, and receives at
  most 60 frames a second, coalesced by the daemon. The daemon reads the
  analog interface whether or not anyone subscribed (above).
- **Commands.** `haseen wooting` (status, get, list, set, analog, fn) and
  `haseen wooting doctor` use exit codes beyond §4's: 3 daemon not
  reachable, 4 no keyboard, 5 dependency missing.

### 5.8 Interface language (plan 109)

haseen's menus, panels and notifications are in English (the default) or
Arabic. `haseen language ar|en|status|list` writes the code to
`~/.config/haseen/language` (English removes it); the shell watches the file
and re-renders at once. Only haseen's interface follows it: the session
locale (`LANG`), other apps and terminal output are left alone, and
`haseen language status` says how to change the locale by hand.

- **Keys are the English.** QML writes `I18n.tr("Sign in to network")`,
  `I18n.tr("%1 of %2", a, b)` (one-pass `%1..%9`) and
  `I18n.tn("%1 update", "%1 updates", n)` (the plural is the key; Arabic has
  six CLDR forms). A string a catalog lacks shows in English, never as a key.
  JS helpers keep returning English and mark it `N_("…")`; QML translates the
  result. Data stays as it is: names, titles, paths, command output, IPC
  replies and console messages are never translated.
- **Catalogs** (`share/haseen/i18n/<code>/`): `shell.json` (the shell, the
  catalog's categories, the keybind sheet's bind descriptions and
  sections), `menu.json` (by menu id: `label`, `title`, `description`; the
  user's own `menu.jsonc` rows win, and an English label stays searchable)
  and `notify.json` (desktop notifications bash commands send, through
  `share/haseen/lib/i18n.sh`'s `i18n`/`i18n_n`). `en/` is what
  `tools/i18n.py extract` collects from the code; `tools/i18n.py check`
  (run by `tests/test-i18n.sh`) fails when it is stale, when another
  language lacks a string or changes its placeholders, when a QML text
  property holds bare English, or when a literal sits inside a computed
  `I18n.tr(…)` argument, where `extract` cannot see it. A new interface
  string therefore needs its
  Arabic in the same change, recorded as machine-made until the owner
  reviews it (`ar/provenance.json`).
- **Right to left.** For Arabic, `PanelPopup` mirrors every native panel
  (`LayoutMirroring` on its surface; the menu, launcher and pickers are
  panels too), and plugins that own a window (toasts, OSD, lock, polkit)
  mirror their own content. The bar is never mirrored: its sections are the
  user's layout. Media transport controls, seek bars, time graphs and
  color strips opt out; sliders and level meters fill from the right;
  `TrackBar` follows its `LayoutMirroring`. Left and Right keys follow the
  screen in the menu and the grids. In Arabic, day and month names come
  from the language's `formatLocale` (`ar_AE`: Arabic names, Western
  digits) whatever `LANG` is; in English they are what they were before
  plan 109 (`I18n.formatDate` is `Qt.formatDateTime`, which names days and
  months as the `Qt.formatDate` and `Qt.formatDateTime` calls it replaced
  did; `I18n.locale` is the session's `Qt.locale()`).
- **Fonts.** The base layer's `noto-fonts` (official repositories) carries
  Noto Sans Arabic and its UI cut, Naskh and Kufi, and the desktop layer adds
  Vazirmatn (`aur:vazirmatn-fonts`, prebuilt in Chaotic-AUR). The theme's
  fontconfig lists them after the theme's Latin family (plan 047): the
  interface (sans-serif, monospace, the CSS system stacks) takes Vazirmatn
  first, then Noto Sans Arabic; reading text (serif) takes Naskh (plan 271).

## 6. Resource rules (enforced in review)

- Every `Timer` is marked on the line above it, and `tests/test-shell.sh` enforces both kinds. Prefer events: Hyprland IPC, PipeWire, UPower and NetworkManager D-Bus, `FileView` watches.
  - `// haseen:ui-timeout`: a single-shot UI timeout. Two are re-armed as a clock: the `haseen.media` panel's seek bar emits `positionChanged()` once a second while the panel is open and the player plays (plan 078); the panel is freed on close, and a tick makes no D-Bus call. The optional `haseen.capture` service (plan 150) moves its recording's elapsed time once a second while a recording runs and its toolbar or its pill shows it; a tick reads only the clock, and with neither on screen nothing ticks.
  - `// haseen:sample`: a repeating sampler with an interval of 2 s or more and a `running:` binding gated on visibility or enablement.
  - A command may repeat only when a click started it and only for a bounded time: the network panel's Sign in row (plan 106) runs `haseen network portal`, which asks NetworkManager to check the connection every 3 s for at most 5 minutes, then leaves it to NetworkManager's own schedule. The panel itself re-checks every 5 s only while it is open on a portal or limited link.
  - A background timer outside the shell exists only while something needs it: `haseen-agent-usage.timer` (plan 146) asks Anthropic for each Claude account's limits every 15 minutes. `haseen agent account add` enables it when a second Claude account is registered and `remove` disables it when one is left, and its run does nothing unless the agents panel's usage section is on. The panel only reads the record it writes.
- No blur, no shaders, no wallpaper-derived color generation at runtime. One exception (owner, 2026-11-12, plan 161): the wallpaper transition's fragment shader, `share/haseen/shell/plugins/haseen.background/transition.frag`, compiled into a versioned `transition-2.frag.qsb` and drawn only by `share/haseen/shell/plugins/haseen.background/ShaderView.qml`, the one `ShaderEffect` in the shell (`tests/test-bg-transition.sh` fails on any other). It exists only while a background change runs, from `haseen theme bg set|next` or `haseen theme set` to the cover's fade-out: about 1.4 s with the default 0.84 s wipe (2.3 s with a 1.8 s shader effect), and at most 9.7 s (the 1.5 s load bound, a `transitionDuration` of at most 5 s, the 3 s safety hold when no `shown` arrives, and the 0.16 s fade; it draws nothing new while it holds), only on a GPU scene graph (`GraphicsInfo.api` not `Software`), and only for the `contagion` and `outline` effects; on the software renderer, haseen's default, the change is a plain opacity crossfade and the file is never instantiated. Nothing of it is loaded at idle. A second exception (owner, 2026-12-06, "Lock on blurred wallpaper", plan 221): the lock screen shows the wallpaper blurred, as Omarchy's does, but as a pre-rendered image, never a live blur. `haseen theme bg blur` (theme-lib.sh's `theme_lock_background_render`) blurs `current/background` once with ImageMagick into `$HASEEN_USER_STATE/lock/background.jpg`, at the largest monitor's size, about a third of a second for 4K; `haseen theme bg set|next`, `haseen theme set` and `haseen theme fetch` start it detached at nice 19 after the background change has begun, only in a graphical session. `haseen.lock` shows the file as a plain `Image` while its `background.source` record names the image `current/background` resolves to (one `readlink`/`stat` at shell start and at each lock, never polled), and the flat background otherwise; locking never waits for it. No Python for shell startup or polling. The optional Security panel invokes its Python workflow only for finite, explicit reads and actions (§3), never as a background sampler. The optional `haseen.capture` toolbar's controller listener (`gamepad.py`, plan 150) runs only when its `controller` setting is on and the toolbar is open or a recording runs; it sleeps in `select()` on the controllers' evdev nodes and an inotify watch on `/dev/input`, so only a press or a plug wakes it.
- Panels are `LazyLoader`s: nothing is instantiated until first open.
- haseen.stage (on by default, plan 163) keeps one transparent strip two pixels wide per screen at rest, with no timer but the dwell's single shot while the pointer rests on it. The stage's window is a `LazyLoader` created on each open and destroyed when it has slid out, and its window pictures (one Hyprland toplevel capture each, `live: false`) exist only while it is out.
- The border wipe (§7) is the one continuous animation. Its sidecar loop draws at most 10 frames a second, with one socket round trip and no process per frame. While it is paused or off, no frame is drawn. Plan 069 measured it at 36 s a turn: 0.27 % of a core for haseen-sidecar and 1.67 % for Hyprland. Hyprland's native `borderangle` loop at 10 s a turn redraws at the refresh rate and cost 6.9 %. haseen-sidecar holds 3.2 MiB RSS and 4 threads while sampling every 3 s, 2.7 MiB idle (Rust, plan 167; the Go daemon it replaced held 12.1 MiB and 14 threads, measured the same minute).
- Measure before claiming. `haseen doctor` matches the shell by canonicalizing absolute `qs -p` paths and resolving relative ones against that process's working directory; equivalent path spellings are recognized. It also prints the running shell's RSS and PSS. The idle budget is **< 200 MiB RSS, ~0 % CPU**. It was revised from an unmeasured 150 MiB after plan 005's measurement on the reference machine (Iris Xe, quickshell 0.3.1):
  - bare `qs` with an empty config: 122 MiB RSS
  - haseen default bar on the software backend: 178 MiB RSS / 126 MiB PSS, 0.01 s CPU per 60 s
  - omarchy-shell beside it: 630 MiB RSS / 554 MiB PSS

  Any change that adds more than 10 MiB idle must say so in its plan.

## 7. Themes

- **Format:** Omarchy `colors.toml` (de-facto community standard), so Omarchy themes install unchanged. The keys are `mode`, `accent`, `selection`, `muted`, `background` (+ `dark_`/`darker_`/`lighter_` variants), `foreground` (+ variants), and the eight ANSI color names plus their `bright_` variants.
- **Rendering:** `haseen theme set <name>` renders `share/haseen/themed/*.tpl` (plus user templates in `~/.config/haseen/themed/`) into `~/.local/state/haseen/current/theme/`. App configs include those outputs with one line each.
- **Default:** `haseen` (`THEME_DEFAULT` in `theme-lib.sh`) is haseen's own theme, derived from HANCORE's Greek Noir (MIT) with the owner's "akane" border wipe; the theme layer sets it for a user who has none. Renamed stock themes are aliases (`THEME_ALIASES`): `haseen theme set greek-noir-akane` and a `theme.name` of `greek-noir-akane` resolve to `haseen` with a one-line notice, and `haseen` also finds backgrounds in `~/.config/haseen/backgrounds/greek-noir-akane/`. The migration `1791356361-theme-haseen.sh` renames `theme.name` and moves that folder to `backgrounds/haseen/`, only for a user whose current theme is `greek-noir-akane` (plan 066).
- **Border wipe:** a theme may ask for the active border's gradient to turn clockwise with two `colors.toml` keys: `border_wipe` (the stops, `rgba(RRGGBBAA)`, `rgb(RRGGBB)` or `0xAARRGGBB`, space-separated) and `border_wipe_seconds` (one turn). The `haseen` theme declares four orange stops at 36 s, the pace of the owner's loop on luna. Its `hyprland.lua` reads both keys from the `colors.toml` beside it. Up to 10 s a turn it enables Hyprland's `borderangle` animation in `loop` style, at speed = seconds × 10, with the built-in `linear` curve. Hyprland 0.56 refuses a speed above 100. Slower than that, it turns `borderangle` off and haseen-sidecar's `borderwipe` loop does the turning (§5.6). Either way a theme switch carries the wipe along, and the two never run together. Hyprland starts the native loop when a window maps, so windows that were already open before a reload into a ≤ 10 s pace stay still until they are reopened (plan 069).
- **Neovim:** in a LazyVim or haseen.nvim config, `haseen theme set` links `~/.config/nvim/lua/plugins/theme.lua` to `current/theme/neovim.lua` when it is missing or links to an Omarchy or haseen theme (a file of the user's stays), plus `haseen-theme-hotreload.lua` and `haseen-all-themes.lua` from `share/haseen/default/nvim/`. lazy.nvim's change detection sees the new spec and fires `User LazyReload`, and the hot-reload applies its colorscheme in running nvims. While Omarchy's `omarchy-theme-hotreload.lua`/`all-themes.lua` are there, haseen's twins are not added; `haseen import omarchy` moves them to `<file>.bak-<timestamp>` (plan 058).
- **haseen.nvim:** haseen's Neovim config is the owner's plain lazy.nvim config, fetched rather than shipped. `haseen setup nvim` (`bin/haseen-setup-nvim`) clones it at a pinned commit (`NVIM_REPO_URL`, `NVIM_COMMIT`) into `~/.config/nvim` and links `share/haseen/default/nvim/haseen-colorscheme.lua` into its `lua/plugins/`. That bridge disables the theme spec's `LazyVim/LazyVim` entry and applies its colorscheme on `User LazyDone`; its presence is what makes `haseen theme set` link a config that is not LazyVim. A first install runs it with `--if-absent`; an existing config is replaced only with `--replace`, after it moves to `~/.config/nvim.bak-<timestamp>` (plan 065).
- **Shell tokens** (plan 115: Omarchy 4.5's look). `current/theme/shell.json` has these keys:
  `mode background surface surfaceAlt foreground muted accent accentFg urgent warning success border selection fontFamily fontMono fontSize radius gap borderWidth shellValues`.
  - `shellValues` is Omarchy's `default/themed/shell.toml.tpl` (v4.5.0-rc1), every key and value as a flat `"section.key"` dictionary of strings, rendered by `share/haseen/themed/shell.json.tpl` with the same template expressions: `[bar]`, `[hyprland]` (`active-border` is the theme's `hyprland_active_border` gradient or its accent, `active-border-foreground` that or its foreground), `[controls]`, `[spacing]`, `[font]`, `[popups]`, `[tooltip]`, `[notifications]`, `[launcher]`, `[menu]`, `[polkit]`, `[lock]`, `[image-picker]`. Surfaces are bordered with `hyprland.active-border` (popups, notifications, polkit, lock) or `hyprland.active-border-foreground` (tooltip, menu, launcher), as Omarchy's are. `tests/test-shell-tokens.sh` pins the list.
  - The legacy color keys are Omarchy's card and control alphas, opaque: `surface` = background (`[popups]` background), `surfaceAlt` = foreground 8 % over it (hover-cursor fill), `border` = 40 % (normal border), `selection` = 18 % (selected fill); `accentFg` = background. `fontFamily` and `fontMono` are both the user's monospace (`haseen font set`, else the theme's `font_mono`; owner, 2026-10-25); a theme's `font_family` still drives fontconfig's `sans-serif`, not the shell. `fontSize` is Omarchy's base size, 12; colors.toml's `font_size` now sizes only the terminal font `haseen font set` writes. `radius` is the corner radius until Hyprland answers, `gap` a 6 px spacing step (Omarchy's `spacing.md`), `borderWidth` the normal control border.
  - `Theme.qml` falls back to built-in values for any key that is missing; they are the `haseen` theme's rendered `shell.json`, so a missing file still looks like the default. A missing `shellValues` falls back value by value to Omarchy's own defaults (its `Color.qml`/`Style.qml`).
- **Shell token API** (`qs.Haseen` `Theme`, the contract for native panels and plans 116 and 117). The names and derivations are Omarchy's `shell/Commons/Style.qml` and `Color.qml`:
  - palette: `foreground background accent urgent muted`, plus haseen's `warning success accentFg` and the legacy `surface surfaceAlt border selection separator` (separator = Omarchy's `PanelSeparator`, foreground 0.12); `barForeground`; `subtle(bg)`, `over(fg, alpha, bg)`.
  - surfaces: `Theme.bar` (`background text active`), `popups`, `tooltip`, `notifications`, `menu`, `launcher` (`background text border`, menu/launcher also `scrim selectedBackground selectedText selectedBorder`), `polkit`, `lock`, `imagePicker`; `borderSpec` on popups, tooltip, notifications, menu and launcher is `{ color, width, gradient: { colors, angle, enabled } }` (popups: 2 px). `Theme.shellValues`, `pick`, `pickAlpha`, `flatColor`, `composed`, `surfaceSpec(section, key, fallbackColor, width)`, `controlSpec(state, fg, accent)`.
  - interactive states (normal, hover-cursor = hover or a panel's keyboard cursor, focus = Qt activeFocus, selected, pressed, selection): `normalFill hoverFill selectedFill pressedFill focusFillColor selectionFill selectedAccentFill`, `normalBorderColor hoverBorderColor selectedBorderColor focusBorderColor`, `normalBorderWidth hoverBorderWidth selectedBorderWidth focusBorderWidth`, the `*Alpha` values, `*FillFor(fg, accent)`, `*BorderFor`, `*StateColor`, `controlFill(focused, hot, fg, accent)`, `controlBorder`, `controlBorderWidth`. Defaults: fills 0.04 / 0.08 / 0.18 / 0.22 / 0.35, borders 0.4 / 0.25 / 1.0 at widths 1 / 1 / 0.
  - type: `Theme.font.family resolvedFamily menuFamily baseSize caption bodySmall body subtitle title heading display displayLarge iconSmall icon iconLarge` (10 11 12 13 14 16 24 28 11 14 18 px at base 12); `fontFamily` = `fontMono`; `fontSize` = `font.baseSize`; `fontPx(mult)`. Every built-in text element takes its pixel size from these tokens (or `barMetrics.iconFont` in the bar) and its family from `fontFamily`/`fontMono`; `Theme.fontSize` is left to geometry. `tools/fonts.py check` (lint, `tests/test-shell.sh`) enforces it, with `// fonts-ignore: <why>` for full-screen surfaces and Arabic script (plan 141).
  - spacing: `Theme.spacing.hairline xxs xs sm md lg xl xxl xxxl huge` (1 2 3 4 6 8 10 12 14 18) and `controlGap controlPaddingX controlPaddingY inputPaddingY controlHeight popupRowHeight dropdownWidth searchableDropdownWidth numberFieldWidth searchablePopupMinHeight rowGap rowPaddingX labelGap panelGap panelPadding popupPadding`; `space(px)`, `spaceReal(px)` scale with `[spacing] scale` and the base size.
  - bar: `Theme.barMetrics.sizeHorizontal sizeVertical iconSlot iconCanvas iconFont iconSize statusSlot` (26 28 27 16 13 12 21); the bar's own thickness is still `Config.barHeight`.
  - geometry and motion: `Theme.radius` (= `cornerRadius`) mirrors Hyprland's `decoration:rounding`; `Theme.gapsOut` is half of `general:gaps_out` (5 before Hyprland answers), the gap between a panel and the bar or screen edge; `Theme.reduceMotion` is `animations:enabled` off, and `Theme.duration(ms)` is then 0. Read with `hyprctl -j getoption` on start and on Hyprland's `configreloaded`, which `haseen theme set` triggers through `hyprctl reload`; nothing polls. Hyprland holds the theme's rounding and the user's overrides (plan 114).
  - `qs.Haseen.Widgets`: `PanelSurface` is Omarchy's panel card (`[popups]` background, active border 2 px with its gradient through `BorderRing`, `Theme.radius`, 14 px padding inside the border); `PanelPopup` fades it in over 140 ms and places it `Theme.gapsOut` off the bar. `Pill` is Omarchy's bordered `Button` (the network panel's band pills), `TrackBar` its `PanelSlider`; `PanelButton`, `PanelSwitch`, `PanelSectionHeader`, `PanelSeparator` and `CursorSurface` are Omarchy's `Button`, `ToggleSwitch`, `PanelSectionHeader`, `PanelSeparator` and `CursorSurface`, rendered pixel for pixel like Omarchy's own in the real engine (plan 115). `MenuCard` and `MenuEmptyState` are Omarchy's menu card and its empty state on `Theme.menu` tokens (plan 223).
- **Hooks:** `~/.config/haseen/hooks/<event>` and `<event>.d/*`, run by `haseen hook run <event> [args]`. Events: `theme-set` (`haseen theme set`, with the theme's name), `post-update` (`haseen update`), `post-boot` (Hyprland's start) and `layer-applied` (`haseen layer apply`, once for each layer it applies, with the layer's name; plan 200). `tests/test-core.sh` checks that every event `haseen hook install` accepts has a caller.
- **Generated themes:** two commands turn an image into an ordinary user theme (`~/.config/haseen/themes/<name>/colors.toml` plus the image as its background), on demand only. `haseen theme wallpaper` uses haseen's own extractor (`haseen-palette`, plan 034); its link to the image replaces the one an earlier run made (never a picture of the user's own under the link's name, which is refused), and the image becomes the background remembered for that theme (plan 194). `haseen theme generate` runs matugen (Material You, an optional package called as a program with `--json hex --dry-run` and haseen's `share/haseen/layers/theme/matugen.toml`). It maps the Material roles onto `colors.toml` keys and takes the ANSI hues from matugen custom colors. Foreground, accent and selection are held to plan 064's contrast floors. Neither command overwrites a theme of the user's own or writes under a stock theme's name: each replaces only a `colors.toml` whose first line is its own mark (plan 194 for `haseen theme wallpaper`). Its panel `haseen.themegen` (image strip, scheme, dark/light, swatches and a mock desktop, Save/Apply; menu Appearance › Theme Generator) is off by default (plan 067).
- **Wallhaven** (plan 072): `haseen wallhaven search|get|random|thumb` (`share/haseen/lib/wallhaven.sh`) call the Wallhaven API v1 with curl (https only, timeouts, haseen's User-Agent).
  - SFW (purity 100) unless the user keeps an API key in `~/.config/haseen/wallhaven.key` (mode 600); the key travels only in an `X-API-Key` header file, never in an argv, URL or log.
  - A local count keeps to the API's 45 calls a minute.
  - Thumbnails are cached in `~/.cache/haseen/wallhaven/thumbs` (a week unused, 600 files at most).
  - `thumb <id> <url>` (plan 242) caches one listed thumbnail, without an API call, for haseen.themegen's Quick Look: the large one beside the search's small ones, as `<id>-lg.<ext>` under the same bounds, from wallhaven's thumbnail host only.
  - `get` saves `~/.config/haseen/backgrounds/wallhaven/<id>.<ext>` only from wallhaven's image host, announced and sniffed as JPEG/PNG/WebP, at most 50 MiB and the size the API gave.
  - `haseen.themegen` has a source switch (My wallpapers | Wallhaven). Its `WallhavenGrid.qml` searches, pages when scrolled to the end and downloads the pick, which then previews and applies through `haseen theme generate` like a local image.
- **Backgrounds:**
  - Images are never shipped. `haseen theme fetch [NAME|--all]` downloads them from Omarchy at a pinned commit, checked against the hashes in `share/haseen/layers/theme/omarchy-assets.txt`, into `~/.cache/haseen/themes/<name>/`. A stock theme with an upstream of its own (`THEME_UPSTREAM_SOURCES`) is fetched from that repository at its pinned commit instead, checked against `upstream-assets.txt`: `haseen` gets HANCORE's Greek Noir backgrounds `BG1`–`BG3`, never the "akane" images (no known license) or Omarchy's logo (plan 273). The migration `1797012979-haseen-theme-backgrounds.sh` starts that fetch for a user on `haseen` with no background.
  - `haseen theme bg list|set|next` maintains `current/background`, which `haseen-background.service` (swaybg) draws.
  - The transition (plan 161, on by default): `theme_background_reload` reads the image swaybg shows from its main process's `--image` (`haseen theme set` keeps that file past the theme swap, which deletes it, and passes it in), asks the shell's `background` target to `begin` with it and the new image, waits up to 1.2 s until `state` reads covered, restarts swaybg, and says `shown`. haseen.background's service (`Transition.qml`) opens one cover per screen on the Bottom layer (namespace `haseen-background-transition`, no Hyprland layer animation by the default `windowrules.lua`), decoded at the screen's size (one decode for screens of one size) and shown like swaybg's `fill`, plays the effect from the old image to the new one, and fades out over two renders of the same picture 0.5 s after `shown` at the earliest, or 3 s after the effect ended without one. Setting `transition`: `auto` (contagion and outline in turn on a GPU scene graph, plan 270; Omarchy's wipe on the software renderer, plan 223), `omarchy` (Omarchy's slanted wipe from the middle outward, 840 ms on OutCubic; `SlantWipe.qml` cuts the band by shearing a layer, as `SkewSlice` cuts a slice, so it draws on the software renderer without a shader), `contagion`, `outline`, `fade` or `none`; `transitionDuration` 0, the effect's own length (840 ms for `omarchy`, 1800 ms for the others). Skipped while `animations:enabled` is off and in the `game` context. One reload runs at a time (a lock beside the background link), and a change during a change keeps the covers on screen. Every step is best effort: without a haseen shell, under DMS or past a bound, swaybg restarts as before.
  - Each theme keeps its background (plan 106, after Omarchy's #7718): as a theme is left, `haseen theme set` records the image `current/background` shows in `~/.local/state/haseen/theme-backgrounds/<theme>`, and switching back restores it while the file exists; a theme never shown before starts on its first image. Every way a theme becomes current runs `haseen theme set` (`haseen theme install`, the generated themes, `omarchy-theme-set`).
  - The pin is Omarchy `v4.5.0-rc1` (plan 106): it adds the Starship theme (colors only; its four SpaceX photographs are fetched like every other image) and puts Liftoff first in Tokyo Night. Migration `1792681032-tokyo-night-liftoff.sh` renames the cached Tokyo Night copies and the picks that name them.
  - Pickers on Omarchy's keys: the panels `haseen.themepicker` (SUPER + CTRL + SHIFT + SPACE, menu Appearance › Theme) and `haseen.background` (SUPER + CTRL + SPACE, menu Appearance › Background), and `haseen.imagepicker` (plan 223). All three open Omarchy's image-picker carousel over the whole screen, without the shade Omarchy puts on unselected slices (plan 152), and show it in one frame once the pictures on screen have decoded, or after 400 ms (plan 223). `SkewSlice` cuts the slant without a shader. It draws the content into a layer with the inverse shear and shears the layer back. On the software renderer it renders that layer unflipped and flips the content itself, because Qt 6.12's software renderer loses part of a flipped layer at any scale other than 1 (plan 156). Each slice decodes at the selected item's size times its window's pixel ratio. The theme picker shows a theme's picture as Omarchy's switcher finds it, a preview, else the first background (plan 158). The user's theme comes first, then a stock preview from the cache of `haseen theme fetch` or the installed Omarchy's own themes (`$OMARCHY_PATH/themes`, read in place), then a stock background. `bg next` is SUPER + CTRL + ALT + SPACE and Appearance › Next Background.
  - `~/.config/haseen/font` overrides `fontMono`.


## 8. Secure Boot model

- **Keys:** sbctl (version 0.17 or newer, which ships the Microsoft 2023 CAs next to the 2011 ones that expired in June 2026; sbctl commit 6df94e4) creates our own PK/KEK/db and enrolls them **together with the Microsoft keys, always, and the firmware's built-in keys when the firmware has them**, so Windows, Microsoft-signed GPU option ROMs and anti-cheat (which require Secure Boot to be on) keep working. `--firmware-builtin` is passed only when the `dbDefault` and `KEKDefault` efivars exist: sbctl aborts the whole enrollment when either is missing (plan 002, decision 7). Without them, setup warns and runs `sbctl enroll-keys --microsoft`.
- **Limine:** the Limine EFI binary is signed. `limine-enroll-config` embeds the hash of `limine.conf`, and every path in the config carries `#blake2b`. The fallback `EFI/BOOT/BOOTX64.EFI` is a **copy of the enrolled, signed binary**, never a separately signed raw one: Limine treats Secure Boot as inactive when no config hash is enrolled, so a signed raw fallback would boot unhashed kernels. A pacman hook (`zz-haseen-secureboot.hook`, sorted after Limine's and Omarchy's hooks and before `zz-sbctl.hook`) re-signs and re-enrolls whenever Limine, a kernel or the config changes.
- **systemd-boot / GRUB:** UKIs and the loader are signed by the sbctl pacman hook. GRUB needs `--disable-shim-lock` plus its modules embedded, which is documented as the weakest path.
- **Safety:** enrollment needs Setup Mode and a typed confirmation, and refuses if any boot file sbctl tracks is unsigned. When Windows is on the ESP, the layer prints the BitLocker warning before enrolling: changing `db` changes PCR 7, so BitLocker will ask for its recovery key once.

## 9. Login

From the bootloader to the desktop, every step is switchable on its own and the
default is the one that cannot lock you out.

- **Kernel command line:** `boot_cmdline_add` (`share/haseen/lib/boot.sh`) is the one writer, for Plymouth's `quiet splash` and hibernation's `resume=`. On Limine it writes a `KERNEL_CMDLINE[default]+=` drop-in, and a `+=` ends limine-entry-tool's fallback to `/etc/kernel/cmdline` or `/proc/cmdline` (its README, "Kernel Command Line Configuration"). So it first merges the config layers in the tool's order (`/usr/share` drop-ins, `/etc/limine-entry-tool.conf`, `/etc` drop-ins, `/etc/default/limine`; `=` replaces, `+=` appends) with the new drop-in, and when the result states no `root=`, it pins one in `/etc/limine-entry-tool.d/haseen-cmdline.conf` before the drop-in: the whole fallback line when no layer set the key before, else the running kernel's root parameters (Omarchy's list in 393a43d46, without `resume=`). It refuses, writing nothing, when that line has no `root=`, comes from a snapshot or live boot, or a later `=` would replace the pin; a drop-in a later `=` replaces is written, and the caller is told to add its words there (status 2). `haseen hibernation setup` then exits 1 instead of saying hibernation is set up, and `haseen hibernation status` reads `resume=` from that merged line (on GRUB from the uncommented `GRUB_CMDLINE_LINUX` lines), never from raw file text, so it says not ready (plan 188). On systemd-boot it reads `/etc/kernel/cmdline`, which reaches only the entries kernel-install builds, and notes that a static loader entry's `options` line is not checked until the running kernel shows `resume=`. On systemd-boot a new `/etc/kernel/cmdline` starts from the line kernel-install and mkinitcpio use while it is absent (`/usr/lib/kernel/cmdline`, else `/proc/cmdline` without `BOOT_IMAGE=`/`initrd=`), never from nothing (plan 104).
- **Boot menu (opt-in):** `haseen setup boot-menu fast` makes Limine wait 1 second, quietly (`timeout: 1`, `quiet: yes`, Omarchy 4.5's values); a key pressed in that second shows the menu. `normal` puts back the lines `fast` replaced (recorded in `/var/lib/haseen/boot-menu/original`), `status` shows the wait and the enrolled config hash. Only a layout haseen understands is edited: menu entries present, at most one uncommented `timeout:` and `quiet:` above the first entry, documented values, no config that shadows the ESP's (`share/haseen/lib/bootmenu.sh`). Only those two lines change, under Limine's own boot-partition lock and through a rename (`share/haseen/lib/limine-header.sh`, run as root); the file is copied to `/var/lib/haseen/boot-menu/` first. When a config hash is enrolled or wanted, the edited file is enrolled again before the command returns: `haseen secureboot sign` (§8) with haseen's keys, else `limine-enroll-config`; if that fails, the copy goes back and is enrolled again. A hash nothing would renew, or Secure Boot on with keys sbctl does not hold, is refused before anything changes (plan 104).
- **Boot menu colors (opt-in, plan 175):** `haseen setup boot-menu colors` gives Limine's menu the boot splash's three colors: the current theme's background, text and accent, the latter two drawn readable as on the splash. They become `term_background`, `backdrop`, `term_foreground(_bright)`, the branding and key-help colors, and a palette whose cyan (the entries' comments) is the text faded 40% toward the background; the selected entry is reverse video. Each option keeps its line and spelling (`interface_*_color` is Limine's alias), a missing one goes above the first entry, and a header that sets one twice, or to a value `colors-off` could not put back (`0x…`, a palette spaced after `;`, `#…`, empty), is refused. The same steps as the menu wait follow: the shadow check, enrollment plan, confirmation, backup, the helper under Limine's lock, enrollment or the way back. The values it replaced are recorded once in `/var/lib/haseen/boot-menu/colours`, and `colors-off` puts them back and deletes the record. While the record exists, `haseen plymouth apply` (the splash following the theme, below) recolors the menu after each rebuild, with one rolling backup. A failure there is only a warning, and it never runs where a config hash is enrolled, because following does not either.
- **Boot drop-ins:** the base layer installs Omarchy 4.5's binfmt and mount-event drop-ins (§2) where `omarchy-settings` has not installed them already, and removes haseen's copy where it has, so each is said once. They take effect at the next boot (plan 104).
- **Log out, reboot, shut down:** `haseen system logout|reboot|shutdown` (`bin/haseen-system`; the system menu, SUPER + SHIFT + ESCAPE, the battery's critical action, and Omarchy's `omarchy-system*` answers) first asks every window to close and waits for the processes that own them, 2 s at most (`pidwait`), so a browser saves its session (Omarchy 4bf51ed1a). A window whose process is an ancestor of the command (the terminal it was typed in) stays open for the session's end to close (plan 104). Before that, reboot and shutdown bring a following boot splash up to date (`haseen plymouth follow now`, below; plan 177).

- **Splash:** `haseen plymouth set` installs `share/haseen/default/plymouth/` into `/usr/share/plymouth/themes/haseen`, colored from the current theme's `colors.toml`, adds the `plymouth` hook, puts `quiet splash` on the kernel command line through `share/haseen/lib/boot.sh`, and rebuilds the initramfs. The theme is a plymouth script that draws its own password prompt. Its two images are rendered in the accent color at install time, so no images ship here: `logo.png`, the selected mark (§11) from its SVG, and `block.png`, an 8 px square that it stretches into the scanner, the caret and the brackets. Every string it draws is ASCII, because the initramfs's freetype label plugin decodes text with `mbrtowc` in the C locale and draws any multibyte character as a missing glyph. The asterisks and caret are one line centered on the screen's exact center, inside brackets centered on it too (plan 174). `haseen plymouth status` says which of the three preconditions is missing, and whether the boot image carries the current theme (`matches: yes / pending / no`). Whether the hook is there is read as mkinitcpio reads it (`boot_hooks` in `share/haseen/lib/boot.sh`): `mkinitcpio.conf` and its version-sorted drop-ins concatenated and sourced in a subshell, so code in a drop-in (Omarchy 4.5's platform `case`, haseen's own `sed` edit) counts; a configuration that does not source stops `haseen plymouth set` and `haseen hibernation setup` instead of reading as "missing" (plan 101). On a machine with Omarchy's `omarchy-settings`, its upgrades put `Theme=omarchy` back; the Omarchy package guard (§5.4) names haseen's splash again.
- **Splash follows the theme (plan 110):** `haseen plymouth set` also turns on following (`haseen plymouth follow on|off|status`; a migration turns it on where haseen's splash is shown). `haseen theme set` (every way a theme becomes current goes through it) and `haseen branding mark` restart the user's `haseen-splash-follow.timer` (`OnActiveSec=2min`), so it fires once a change has stood 2 minutes. Its service compares the current theme's colors and the mark with `/var/lib/haseen/splash` and, when they differ, runs `systemctl start --no-ask-password haseen-splash@BG-FG-ACCENT-MARK.service` and waits; it notifies only a failure. The template unit runs `haseen plymouth apply` as root at `Nice=19`, `IOSchedulingClass=idle`, with `ProtectHome=tmpfs`: it parses its instance name again (six lowercase hex digits per color, one of haseen's marks), reads nothing in a home, installs what `haseen plymouth set` installs, runs `boot_initramfs_rebuild` and records the request, one rebuild at a time (a lock in the root-only `/run/haseen`, waited for 5 s at a time so a stop ends the wait) and at most 6 an hour. Both paths draw a text or accent color under 4.5:1 on the background in white or black, whichever reads better, so the disk-password prompt stays readable; `haseen plymouth status` says when. A stop holds until a rebuild that has begun is written (`KillMode=mixed`, a TERM trap, `TimeoutStopSec=5min`), and `RequiresMountsFor=` the ESP orders it before the unmount. `haseen system reboot` and `shutdown` (the session menu, SUPER + SHIFT + ESCAPE) first run `haseen plymouth follow now`: when the boot image is behind the current theme, it notifies, starts the user's service at once and waits, at most 5 minutes, so a reboot inside the 2 minutes still boots in the theme in use; a matching image, following off or a signed machine costs one comparison, and a failure only warns (plan 177). The polkit rule allows wheel members to `start` such an instance and nothing else; because systemd 257+ sends the same unit and verb details for a transient unit (`systemd-run --unit=…`), it also requires the message systemd sends for starting a unit from a file, and the template is installed and loaded before the rule and removed after it, so systemd refuses a transient unit of that name. The unit and rule are written only from a tree root owns (`root_trusted_haseen`). Following is never set up, and a request never rebuilds, on a machine that checks its boot files (Secure Boot on or unreadable on UEFI, sbctl keys, which a user who cannot read sbctl's root-only key directory must assume, `ENABLE_ENROLL_LIMINE_CONFIG=yes`): there `haseen plymouth set`, then `haseen secureboot sign`, rebuild by hand.
- **Greeter:** greetd starts either tuigreet (default) or `bin/haseen-greeter`, which runs a throwaway Hyprland whose config only starts `share/haseen/shell/greeter/`. Authentication is `Quickshell.Services.Greetd`; `GreeterSession.qml` holds the logic and the `greeter` IPC target, `GreeterCard.qml` only draws it, and `GreeterPalette.qml` keeps the login screen free of `qs.Haseen` singletons that read a logged-in user's files.
- **Only an installed greeter:** greetd runs `haseen-greeter` as `greeter`, the account every user's password is typed into, so `haseen setup greeter haseen` (and autologin with it chosen) refuses unless that command, `share/haseen`, its `lib` and `shell/greeter` are files only root can change (`greeter_trusted` in `lib/greeter.sh`, built on `root_trusted_exec`/`root_trusted_dir`). A checkout fails that check. `haseen layer apply desktop` from a checkout leaves greetd's config as it is, or writes tuigreet's when there is none (plan 196).
- **Autologin:** `haseen setup greeter autologin <user>` writes greetd's `[initial_session]`, which runs once at boot. With an encrypted root the disk password at the splash is that boot's authentication; without one, the command warns that it means no password at all.
- **Replacing another display manager:** `haseen layer apply desktop` keeps an enabled SDDM/GDM; `haseen setup greeter tuigreet|haseen` is the explicit request to replace it. It asks, installs greetd and tuigreet, disables the old unit before enabling greetd (`display-manager.service` is an alias only one unit holds), starts nothing, and prints the way back.
- **Getting back:** `sudo haseen setup greeter tuigreet && sudo systemctl restart greetd` from a TTY, which is why tuigreet stays the default.

## 10. Dotfiles (yadm)

`haseen setup dotfiles <git-url> [--branch B] [--bootstrap]`
(`bin/haseen-setup-dotfiles`, menu Setup › Dotfiles) puts a yadm repository in
`$HOME`. It is optional and never runs on its own: no layer calls it, and the
installer runs it only when it is ticked in the install picker (plan 063).

- **Plan first.** A throwaway bare clone lists what is new, what is identical and what would be replaced. That clone is the only thing `--dry-run` runs.
- **Backup, then the repo wins.** Every file the repo replaces is copied to `~/.local/state/haseen/dotfiles-backup/<timestamp>/` first. Then `yadm clone --no-bootstrap` runs, followed by `yadm checkout` of those files.
- **haseen's entry point stays.** If the repo's `~/.config/hypr/hyprland.lua` does not load `default/hypr/init.lua` (the desktop layer's seed test), the repo's `.config/hypr` is Omarchy's:
  - haseen's files there are kept, and the seed is restored when it is missing;
  - the repo's Omarchy files are taken back out;
  - the repo's copy goes to `~/.local/state/haseen/dotfiles-omarchy/<timestamp>/` for the import.
- **Plugin sources stay read-only.** Existing files under `~/.config/omarchy/plugins` and `~/.config/DankMaterialShell/plugins` are never replaced; new files are added.
- **Omarchy config.** A repo that carries `~/.config/omarchy` gets `haseen import omarchy --merge`, unless it also tracks `~/.config/haseen/shell.json` (it is set up for haseen already).
- **The repo's code does not run.** The repo's yadm hooks (`~/.config/yadm/hooks/`) are placed but not run by the clone or the checkout: those two calls get a yadm directory with an empty `hooks/` (plan 191). The plan lists the hooks; the user's later yadm commands run them. A repo that also keeps alternates in `~/.config/yadm/alt/` has them linked by `yadm alt` afterwards, which the command names.
- **The shell include comes back.** A repo `~/.bashrc` or `~/.zshrc` without haseen's include that takes the place of an rc `rc-include` lists loses its record there, so the next `haseen seed user` adds the line to it (plan 191). A repo rc that is a link is judged by the tracked file it names; a link out of the repo keeps its record. The plan and the summary name each such rc, and the installer's picker runs `haseen seed user` again after the dotfiles step, also when it failed (plan 249).
- **Alternates are backed up too.** yadm links an alternate (`path##condition`, or a file under `~/.config/yadm/alt/`) to its target at the clone, replacing a file already there. Every existing target is backed up with the replaced files first, and an rc an alternate may replace loses its `rc-include` record like a replaced rc (plan 249). A target that is a directory is named in the plan; a link to one of the repo's own alternates is yadm's and is left alone. An alternate for a file in a plugin directory (`~/.config/omarchy/plugins/`, `~/.config/DankMaterialShell/plugins/`) is never linked over the owner's file: yadm cannot skip one target, so its linking is off for that clone and the summary says to run `yadm alt` once those alternates are resolved.
- **yadm bootstrap** runs only with `--bootstrap`, and a failed bootstrap makes the command fail after its summary. With the repo already cloned (same remote), `--bootstrap` runs the bootstrap alone, and a `--branch` other than the clone's is warned about (plan 249). The installer's picker can name the branch and the bootstrap (`dotfiles_branch`, `dotfiles_bootstrap` in `install.toml`; the bootstrap is off unless asked). If a yadm repo with a different remote already exists, the command refuses. `haseen setup dotfiles status` prints the remote, the branch and the number of changed files.

## 11. Branding

haseen has three original marks (plan 059): `kufic` (the default, a square-Kufic
حصين), `shield` and `gate`. Each lives in `share/haseen/branding/<mark>/` as
`mark.svg`, `symbolic.svg` (16 px grid), `symbolic-24.svg` and `wordmark.svg`,
all filled with `currentColor`, plus a terminal logo `logo-<mark>.txt` (at most
81 columns).

- **One setting.** `branding.mark` in `shell.json`; `haseen branding mark <name>` writes it. `share/haseen/lib/branding.sh` (`branding_mark`, `branding_file`) and `qs.Haseen.Branding` (`mark`, `paths`, `pathsFor()`) read it with one rule: anything but the three names is `kufic`.
- **Color.** QML draws the SVGs through `qs.Haseen.Widgets.BrandImage`, which writes a `Theme` color into the SVG text (the software renderer has no shader recoloring). Files outside the shell get a baked color: the plymouth `logo.png` and the scalable app icon use the theme accent.
- **Where it shows.** The menu header, the About panel (the wordmark, unless `haseen branding about` set a text or image), `haseen about --logo`, the screensaver's default text (both styles), the boot splash, and the app icon `haseen` / `haseen-symbolic` in hicolor (installed by `install.sh` under `PREFIX`, and per user by `haseen branding mark`). The bar widget `haseen.logo`, first in `bar.left` by default (plan 070), opens the menu. The greeter shows no logo.
- **Applying a change.** The shell follows `shell.json` at once; the splash follows about 2 minutes later when `haseen plymouth follow` is on (§9, plan 110), else at the next `haseen plymouth set` (it lives under `/usr` and in the initramfs).
