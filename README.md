# haseen

[![ci](https://github.com/t1nk333r/haseen/actions/workflows/ci.yml/badge.svg)](https://github.com/t1nk333r/haseen/actions/workflows/ci.yml)

حصين (*haseen*, "fortified"): a desktop that installs on top of
**CachyOS** (plain Arch works too). It is built on
Hyprland (Lua config) and a small Quickshell shell of its own, and it can load
add-ons made for Omarchy and DankMaterialShell.

- **Layers.** Every part is an opt-in layer. The default is `base chaotic omarchy-repo desktop theme flatpak shell`.
- **One thin bar.** The bar is the only thing always on screen. A slim frame around the screen is off by default; set `frame.enabled` in your `shell.json` to draw it. Double-click the bar to make it transparent; its text then takes a color that contrasts with the wallpaper. The tray hides behind a chevron until you hover over it or pin it. Indicators (privacy dots, stay-awake, do-not-disturb) appear only while something is active. Everything else is a panel opened on demand: menu, launcher, notifications, AI, clipboard, calendar, Wi-Fi, Bluetooth.
- **Memory use.** The idle shell, with every default widget, measures 176 MiB RSS / 123 MiB PSS with ~0 % CPU on the reference laptop (omarchy-shell beside it: 630 MiB). Sampling lives in one small Rust daemon (`haseen-sidecar`, 3 MiB), not in QML timers: several widgets share one sampler, nothing is read while nothing is shown, and without the daemon the features that need it hide.
- **Plugins, written with AI.** Plugins are a `manifest.json` plus QML, checked against a JSON schema (`haseen plugin new/validate/enable`). An agent skill (`haseen ai skill install`) teaches coding agents haseen's plugin rules: the schema, the dry-run contract and where plugins may write.
- **Local AI.** Ollama or llama.cpp, listening on 127.0.0.1 only, with a chat panel in the shell.
- **Secure Boot for Windows dual boot.** `haseen secureboot setup` enrolls the sbctl keys **with** Microsoft's (2011 and 2023 CAs) and the firmware's, so Windows and anti-cheat keep working. It also enrolls the Limine config hash, and a pacman hook re-signs after updates. `haseen boot list` shows what the firmware can start and the power menu has a row per other system: it sets `BootNext` and reboots, so Windows starts once without touching the boot order. Reboot into… (`haseen boot into`) also offers firmware setup and the boot loader's own entries (Limine's, systemd-boot's), each for the next boot only.
- **Omarchy and DMS add-ons.** All 23 Omarchy themes are included; haseen fetches their backgrounds on first use from a pinned commit. Omarchy's menu, workspaces and ttfx screensaver are ported. The compatibility host supports Omarchy bar widgets, panels, services and overlays while preserving their original directories; DMS bar-widget compatibility is unchanged. Imported plugins are opt-in and not sandboxed. Some need their original helper or config backends. DMS can replace the shell entirely (`haseen shell use dms`).
- **Everyday tools.** Screenshots, screen recording, OCR, QR, color picker, emoji, reminders, night light, stay awake, do not disturb, CPU/RAM/GPU usage, iPhone-style privacy dots (green camera, orange mic, red recording/share, blue location), media, weather, clipboard history, Flatpak-first app installs.
- **A keybinding sheet.** `SUPER + F1` opens a searchable sheet of the bindings the compositor actually has, grouped by the section they were written under (`haseen keybinds` prints the same in a terminal). Menu Learn › Keybindings lists them Omarchy's way, and Enter runs the one you pick; Learn › Tmux lists tmux's keys with your config.
- **Upgrades in place.** `haseen migrate` runs one-off upgrade steps once per user and records them in your state dir; a login notice offers to run what is pending. `install.sh` also seeds haseen's user defaults (`haseen seed user`) on every run: only files you do not have yet are written.
- **Hardware quirks.** `haseen hw match` reads the firmware's DMI identity and lists the quirks that apply to it, from one table; `haseen hw apply` runs each matched fix once and records it, and a quirk nobody has written yet is reported, not hidden.
- **Defaults:**
  - Theme: `haseen`, haseen's own theme: HANCORE's Greek Noir with the "akane" border wipe (formerly `greek-noir-akane`, which still works as a name).
  - Cursor: Bibata Modern Ice at 20 px.
  - Notifications: **haseen.pager**, a stacking, grouping notification daemon with snooze, ported from omapager.
  - Prayer times: **haseen.prayers**, calculated offline with Umm al-Qura and Hijri dates, ported from omaprayers. It defaults to the city center of Riyadh; set your own location in its panel.

## Install (CachyOS / Arch)

Install CachyOS with its own installer (disk, LUKS, Limine), then:

```sh
git clone <this repo> haseen && cd haseen
./install.sh --dry-run          # pick, then print the full plan; change nothing
./install.sh                    # pick layers and optional steps, then install
./install.sh --yes              # no questions: base chaotic omarchy-repo desktop theme flatpak shell console
haseen layer apply ai gaming    # optional layers, later
haseen secureboot setup         # interactive; firmware must be in Setup Mode
```

At a terminal the installer first offers a picker: the default layers start
ticked, while the optional layers (secureboot, ai, dms, gaming, mobile) and setup
steps (keyd, fingerprint, geoclue, dotfiles) start off. It uses gum when
installed, else a numbered list. The choice is saved to
`~/.config/haseen/install.toml`, and the next run offers to reuse it. Piped,
`--yes` and `--layers a,b,c` runs ask nothing; `--pick` forces the picker.
The picker never offers `vapt`, which needs explicit groups
(`./install.sh --vapt-groups GROUP,...`, see [docs/vapt.md](docs/vapt.md)).

The installer copies the tree to `/usr/local` (`bin/haseen*`, `share/haseen/`)
and applies layers through `haseen layer apply`. Every command that changes the
system accepts `--dry-run`.

Coming from Omarchy? `haseen import omarchy --dry-run` shows how your bar,
add-on plugins, idle times, branding, hooks, themes and Hyprland overrides
translate, and lists what has no haseen equivalent; run it without
`--dry-run` to write them. Omarchy's own files are only read.

| Layer | What it adds |
|---|---|
| `base` | essentials, ufw, snapper check |
| `chaotic` | Chaotic-AUR. Packages come from the official/CachyOS repos first, then Chaotic-AUR, then Omarchy's repo (all prebuilt); the AUR is the last resort |
| `omarchy-repo` | Omarchy's repo, last in pacman.conf, as a source for leaf packages like ttfx, and the only source of herdr and xdg-terminal-exec (without it the desktop layer skips those two with a warning). Omarchy itself (`omarchy`, `omarchy-settings`) is never installed |
| `desktop` | Hyprland (Lua) + uwsm, greetd/tuigreet (only if no display manager is enabled), portals, fonts, GPU session env |
| `theme` | theme pipeline, the 23 Omarchy themes plus haseen's own (the default), background fetch + `haseen-background.service`, `haseen theme set/install/bg` |
| `flatpak` | Flathub (per user); `haseen install app …` is Flatpak-first |
| `shell` | the haseen Quickshell shell as `haseen-shell.service` |
| `secureboot` | sbctl, signing hook; `haseen secureboot setup` enrolls the keys |
| `ai` | Ollama (GPU-matched) or llama.cpp on loopback; `haseen ai chat/models/pull` |
| `dms` | DankMaterialShell, available to swap in with `haseen shell use dms` |
| `gaming` | CachyOS gaming packages (Steam, gamemode, MangoHud, Proton) |
| `vapt` | optional security tool inventory in 25 explicit groups (the owner's lists plus oniomarchy's tool categories) and native/COAE environments; an opt-in, per-run, signature-required private oniomarchy source (`--with-oniomarchy`) that never touches `/etc/pacman.conf`; no AUR or Omarchy dependency, no assessment execution, no service started ([details](docs/vapt.md)) |
| `mobile` | phones: KDE Connect, scrcpy, adb, MTP and the iOS stack; `haseen mobile status/mirror/backup` |

`haseen commands` lists everything; `haseen doctor` shows what was detected and
how each layer is doing.
`haseen vapt tool-list --json` lists verified installed tools and their owned
entrypoints; `vapt tool-help` shows owned usage on request and `vapt tool-run`
then opens an ordinary shell, not the tool. `vapt status --json`,
`vapt doctor --json` and `vapt menu --enabled` are read-only and offline
([workflow contract](docs/vapt.md#installed-inventory-and-explicit-usage-plan-088)).
The explicit `vapt service-*` and `vapt net-*` helpers are never provisioning
hooks: owned-unit controls, consent-gated foreground local servers and
typed-fingerprint CA trust ([local action contract](docs/vapt.md#explicit-services-and-local-helpers-plan-088)).
The built-in `haseen.security` panel is **off by default**; enable it with
`haseen plugin enable haseen.security` and open Setup › Security › VAPT
Workstation. Rows inspect first and previews change nothing. The terminal asks
before a service start or restart, a local server, a non-loopback listener or a
CA trust change; Stop and the remote desktop client have no prompt. The panel
never claims success or runs anything during discovery
([panel guide](docs/vapt.md#optional-security-workstation-panel-plan-088)).

NixOS is not supported: the installer refuses it.

## Docs

- [`docs/architecture.md`](docs/architecture.md): the contract between parts
- [`docs/decisions/`](docs/decisions/): ADRs
- [`plans/README.md`](plans/README.md): the engineering record and its status
- [`AGENTS.md`](AGENTS.md): conventions and gates (`tools/lint.sh`, `tests/run.sh --affected` before a
  commit, `tools/check-docs.sh`). CI runs the affected selection on every pull request and on every
  push to `main`; the full `tests/run.sh` runs only from a manual run of the `ci` workflow or when a
  change touches a global path (plan 176)

## Status

0.1.0-dev. Covered so far:
- Fixture-tested.
- The shell was run live next to an existing session.

Not run yet: a real install on a CachyOS machine, Secure Boot enrollment on real firmware, and greetd login (plan 014).

## License

MIT. Third-party code and references are listed in [`NOTICE.md`](NOTICE.md).
