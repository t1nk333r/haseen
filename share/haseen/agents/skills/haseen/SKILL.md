---
name: haseen
description: >
  REQUIRED for end-user customization of a haseen desktop (Hyprland Lua +
  the haseen Quickshell shell on CachyOS or Arch). Use when editing
  ~/.config/hypr/*.lua, ~/.config/haseen/ (shell.json, ai.json, plugins/,
  themes/, themed/, hooks/), writing or changing a shell plugin (bar widget,
  panel, service, launcher provider, overlay), changing keybindings, monitors,
  window rules, gaps, themes, fonts, the bar, the local AI setup, or running
  user-facing `haseen` commands. Not for developing haseen's own source tree.
---

<!--
Structure adapted from Omarchy's agent skill (default/agents/skills/omarchy),
MIT License, Copyright (c) David Heinemeier Hansson. Content rewritten for haseen.
-->

# haseen

haseen is a small desktop layered onto CachyOS or Arch: Hyprland with a Lua
config, plus its own Quickshell shell (one thin
bar; everything else is a panel opened on demand). This skill lets you change
it for the user without breaking updates.

## When to use this skill

- Any edit under `~/.config/hypr/` or `~/.config/haseen/`.
- Bar layout, bar widgets, panels, a new shell plugin.
- Keybindings, monitors, window rules, gaps, borders, animations.
- Themes, colors, fonts, the shell's look.
- The local AI endpoint (`~/.config/haseen/ai.json`).
- Optional security tooling (`haseen vapt …`).
- Running `haseen …` commands for the user.

**About to edit a file under `~/.config/` on this machine? Read this skill
first.** Not for work on the haseen repository itself.

## Topic guides

Read the matching guide before you start:

- [`plugins.md`](plugins.md): shell plugins (create, validate, enable, reload), the manifest, Theme tokens, resource rules.
- [`hyprland.md`](hyprland.md): keybindings, monitors, window rules, look and feel in Lua.
- [`theming.md`](theming.md): themes, colors, fonts, templates, hooks.
- [`ai.md`](ai.md): the local AI endpoint, `ai.json`, the `local` policy, the AI panel.
- [`vapt.md`](vapt.md): optional VAPT groups, source opt-in, owned inventory, explicit usage/shell/local actions and the off-by-default Security workstation panel (terminal confirmation, never optimistic success).

## The one hard rule: never edit `$HASEEN_PATH`

`$HASEEN_PATH` is the installed haseen tree: `/usr/local/share/haseen`
(installer) or `/usr/share/haseen` (package). Updates replace it. **Never
write there**, never `sudo` into it.
Reading it is safe and useful: it holds the defaults you build on.

```
$HASEEN_PATH/               READ-ONLY (reading is fine)
├── default/hypr/*.lua      Hyprland defaults (input, looknfeel, binds, windowrules, autostart)
├── default/shell.json      default bar layout
├── default/ai.json         default AI endpoints and policy
├── shell/                  the Quickshell shell, built-in plugins, plugin.schema.json, templates/
├── themes/  themed/        stock themes and the templates rendered from them
└── layers/                 what `haseen layer apply` installs
```

Where changes go instead:

| You want to change | Edit (user-owned) |
|---|---|
| Hyprland (binds, monitors, rules, anything) | `~/.config/hypr/bindings.lua`, `monitors.lua`, `local.lua` (create them; `hyprland.lua` loads them) |
| Hyprland on one machine only | `~/.config/hypr/hosts/<hostname>.lua`, named after `/etc/hostname` (haseen loads it when it exists; see hyprland.md) |
| Bar layout, plugin settings, services | `~/.config/haseen/shell.json` |
| A shell plugin | `~/.config/haseen/plugins/<id>/` |
| A built-in plugin's behavior | copy it to `~/.config/haseen/plugins/<same id>/`; the user copy wins |
| Theme colors | `~/.config/haseen/themes/<name>/colors.toml` |
| Extra themed app configs | `~/.config/haseen/themed/<file>.tpl` |
| AI endpoints, policy | `~/.config/haseen/ai.json` |
| Scripts on events | `~/.config/haseen/hooks/<event>.d/` (via `haseen hook install`) |

User files are seeded once and never rewritten by haseen. Anything in
`~/.local/state/haseen/` (rendered theme, `active-shell`) is generated: do
not hand-edit it, change the source and re-run the command that renders it.

Use `sudo` only for things the user asked for that need it (packages, system
services), in a terminal where they can type the password. haseen's own
commands call `sudo` themselves where needed; do not wrap them in `sudo`.

## Command discovery

One router, `haseen <group> <verb>`, dispatches to `haseen-<group>-<verb>`
scripts. Every command takes `--help`; every command that changes something
takes `--dry-run`, which prints the plan and touches nothing.

```bash
haseen commands             # every command with its arguments and summary
haseen commands plugin      # one group
haseen plugin new --help    # help for one command (does not run it)
cat "$(command -v haseen-plugin-new)"   # read the source
```

| Group | For | Example |
|---|---|---|
| `haseen plugin` | shell plugins | `haseen plugin new alice.uptime --kind bar-widget` |
| `haseen shell` | the running shell | `haseen shell ipc shell reload`, `haseen shell restart` |
| `haseen theme` | themes | `haseen theme list`, `haseen theme set tokyo-night` |
| `haseen hook` | event scripts | `haseen hook install theme-set ./notify.sh` |
| `haseen ai` | local AI | `haseen ai status`, `haseen ai models`, `haseen ai chat "hi"` |
| `haseen install` | apps (Flathub first), packages, fonts, toolchains, a personal package list (`pkg`, `aur:`, `omarchy:`, `flatpak:`, `app:`, `dev:` lines) | `haseen install app flatseal`, `haseen install list ~/extras.txt --dry-run`; any Flathub app by search: `haseen install flatpak --search gimp` |
| `haseen layer` | optional features (packages + config) | `haseen layer list`, `haseen layer apply ai --dry-run` |
| `haseen vapt` | optional security provisioning, owned inventory and explicit local actions (see `vapt.md`) | `haseen vapt install --groups sdr --dry-run`, `haseen vapt tool-list --json`, `haseen vapt doctor --json`, `haseen vapt service-list --json`, `haseen vapt net-proxy-ca status --json` |
| `haseen doctor` | what haseen detects, layer health, shell RSS; `gaming`: readiness for games (VRR, refresh rate, Vulkan driver, gamemode, ntsync, shader cache, anti-cheat advice), read-only | `haseen doctor`, `haseen doctor gaming --json` |

Prefer `--dry-run` first for anything that installs packages or touches
`/etc` (`haseen layer apply …`, `haseen secureboot …`), show the user the plan,
and run it for real only when they agree.

### Omarchy's command names

Every Omarchy command (`omarchy …`, `omarchy-*`) except the Apple-hardware
ones is answered by haseen: the installer links haseen's copies into
`/usr/local/bin`, ahead of an installed Omarchy's `/usr/bin` ones. Each one
runs the haseen command that does the same job, a haseen port of Omarchy's
script, or, when Omarchy's behavior would break haseen (its pacman, Limine or
SDDM config, its own release machinery), prints why and the haseen way and
fails. `omarchy commands` lists what each one does here. So an Omarchy plugin,
keybind or habit (`omarchy-update`, `omarchy-restart-shell`,
`omarchy theme set nord`) reaches haseen, and never starts Omarchy's shell.
Prefer the `haseen …` command when you write something new; read
`$HASEEN_PATH/omarchy/commands.tsv` to translate one. `haseen doctor` says
whether haseen's copies come first on the terminal's and the compositor's
`PATH`, and fails when Omarchy's do (an old Omarchy `~/.config/uwsm/env` can
prepend them; `haseen layer apply desktop` and a new login put haseen's
first).

### Shell functions

The line `haseen seed user` adds to `~/.bashrc` (and `~/.zshrc`) sources
`$HASEEN_PATH/default/shell/init.sh`, which defines a few functions in bash
and zsh: `compress`/`decompress`, `ga`/`gd` (git worktrees), `fip`/`dip`/`lip`
(ssh port forwards), `rsw`/`lsw`/`dsw` (rsync watchers), the multiplexer
layouts `tdl`/`tds`/`tdlm`/`tsl` and `hdl`/`hds`/`hdlm`/`hsl`, `ff` (pick a
file with fzf) and `y` (yazi; quit with `q` and the shell is in the directory
yazi was in, `Q` leaves it where it was). Each is described in
`$HASEEN_PATH/default/shell/functions.sh`. A name the user already uses (their
alias or function, defined before the include, or a program on `PATH`) stays
theirs: haseen's function is then not defined.

## Shell IPC

`haseen shell ipc <target> <function> [args]` talks to the running shell (or
to DankMaterialShell when the user switched to it with `haseen shell use dms`):

| Call | Effect |
|---|---|
| `shell reload` | reload the shell (needed after creating a plugin or editing plugin QML) |
| `shell plugins` | JSON: every plugin, valid/enabled/listed, roles, errors |
| `panel toggle <id>` / `panel close` | open or close a panel plugin |
| `launcher toggle`, `lock lock`, `notifications clear`, `notifications toggleDnd` | go to the plugin that `provides` that role |

## Workflow for any change

1. **Read first**: the user file you will edit, and the default it builds on
   (`$HASEEN_PATH/default/…`, a built-in plugin, `haseen <cmd> --help`).
2. **Back up** a user file before a non-trivial edit:
   `cp file file.bak.$(date +%s)`.
3. **Make the smallest change** in the user-owned location from the table above.
4. **Apply** it:
   - Hyprland: saving reloads it; then run `hyprctl reload` and check `hyprctl configerrors` (must be empty).
   - `shell.json`: applies live.
   - Plugin QML or a new plugin: `haseen shell ipc shell reload`.
   - Theme: `haseen theme set <name>`.
5. **Verify** (below). If it fails, fix it or restore the backup; never leave
   the user with a broken bar or config.

## Verification

- Hyprland: `hyprctl configerrors` prints nothing; `hyprctl binds -j | jq …`
  shows a new bind; `hyprctl monitors` shows a monitor change.
- Shell: `haseen shell ipc shell plugins | jq '.errors'` is `[]`, and your
  plugin shows `"valid": true, "enabled": true, "listed": true`.
- Plugin manifest: `haseen plugin validate <id>` prints `ok:`.
- Shell log: `journalctl --user -u haseen-shell -n 50` when it runs as the
  service, else `qs log -p "$HASEEN_PATH/shell" -t 50`. Look for `haseen:` and
  `WARN` lines naming your plugin.
- Look: a screenshot (`grim /tmp/check.png`) when the change is visual.
- Resources: `haseen doctor` prints the shell's RSS; the idle budget is under
  200 MiB. A plugin that adds more than ~10 MiB idle needs a reason.

## Troubleshooting

```bash
haseen doctor                         # machine facts, layer health, shell RSS
haseen layer status                   # health of applied layers
haseen shell restart                  # restart the shell (service or qs instance)
haseen plugin disable <id>            # take a broken plugin out of the bar
haseen shell recover status           # safe mode, the last failure and its suspect plugin
haseen shell recover safe-mode on     # built-in plugins only, live; `off` undoes it
hyprctl configerrors                  # Hyprland errors after an edit
```

A Hyprland user file that throws is caught: the error is printed and shown as
a notification, and the rest of the config still loads.

A shell that keeps failing opens a recovery terminal. It names the suspect
plugin and offers to disable it, safe mode, the last good `shell.json`
(`haseen shell recover restore-last`) or a plain restart.

## Decision framework

1. A `haseen` command does it? Use it (`haseen commands`).
2. A setting? Edit the user-owned file from the table above, never `$HASEEN_PATH`.
3. Something new on screen? Prefer a **panel** opened by a keybinding over an
   always-visible bar widget (haseen avoids clutter); follow `plugins.md`.
4. Colors or fonts? `theming.md`; a custom theme, never a patched stock one.
5. Automation on theme change, boot or update? `haseen hook install`.
6. Packages? Ask first; `sudo pacman -S …` in a terminal.

## Example requests

- "Add a bar widget showing uptime" → `plugins.md`: `haseen plugin new <user>.uptime --kind bar-widget`, edit, validate, enable, reload.
- "Move the clock to the right" → `haseen bar move haseen.clock right [--before <id>]` (saved in `~/.config/haseen/shell.json`); the user can also drag it on the bar, no mode needed. "Put the bar at the bottom" → `haseen bar position bottom`, or hold empty bar space and drag it there.
- "Use 24-hour time with seconds" → `~/.config/haseen/shell.json`: `"plugins": {"haseen.clock": {"settings": {"format": "HH:mm:ss"}}}`.
- "Hide the battery" → `haseen plugin disable haseen.battery`.
- "The workspaces that slide in from the left edge" (Stage Manager, on by default): push the pointer against the left edge for 200 ms; click a stack to go there. Turn it off → `haseen plugin disable haseen.stage`. Right edge, a longer push, flat stacks → `"plugins": {"haseen.stage": {"settings": {"edge": "right", "dwell": 400, "tilt": 0}}}`. A key for it → bind `haseen shell ipc stage toggle` (none by default).
- "Dim the screen" / "keyboard light off" / "monitor brightness" → `haseen brightness set 30%`, `haseen brightness set kbd 0%`, `haseen brightness list` (ids; `ddc:DP-1` for a monitor). External monitors need `haseen setup ddc on` once. Sliders: `haseen plugin enable haseen.display`, then `haseen shell ipc panel toggle haseen.display` or Setup › Display.
- "Mount my USB stick" / "open the encrypted drive" / "eject it" → `haseen drive mount` and `haseen drive unmount` (a picker; menu Trigger › Hardware). A LUKS drive asks for its passphrase in a floating terminal; unmount locks it again and powers a USB disk off once nothing on it is in use (`--keep-power` keeps it on). Phones appear only when `simple-mtpfs` is installed. "Mount drives by themselves" → `haseen toggle automount on` (off by default; installs udiskie only then, no tray icon; drives land under /run/media and `haseen drive unmount` takes them out).
- "Warn me earlier" / "suspend at 5%" → `~/.config/haseen/shell.json`: `"plugins": {"haseen.battery": {"settings": {"warnAt": 30, "criticalAt": 5, "criticalAction": "suspend"}}}` (`none` by default; `suspend`, `hibernate`, `poweroff` run 60 s after a critical notification with Cancel). The power panel (charge, profile, charge limit): click the bar battery or `haseen shell ipc panel toggle haseen.battery`.
- "Show the keyboard layout in the bar" → `haseen plugin enable haseen.kblayout` (EN/AR; no room with one layout; click switches). "Show Caps Lock on screen" → `~/.config/haseen/shell.json`: `"plugins": {"haseen.osd": {"settings": {"lockKeys": true}}}` (the default binds already call `haseen shell ipc osd lockkeys`); `mic` and `layout` OSD cards are on, set them to false to hide.
- "Type the clipboard into a field that blocks paste" / "ask which browser opens a link" / "a VPN switcher" / "manage plugins and their settings" → `haseen plugin enable haseen.typist` (snippets in `~/.config/haseen/typist.json`), `haseen.browser-picker` then `haseen setup default browser browser-picker` (Zen stays the default until then), `haseen.vpn`, `haseen.settings` (deletes only plugins under `~/.config/haseen/plugins`). All four are off by default.
- "Show the player" / "skip this song" / "switch to Spotify" → right or middle click the bar's now-playing label, or `haseen shell ipc panel toggle haseen.media` (left click plays/pauses). "Show Spotify's album art" → `~/.config/haseen/shell.json`: `"plugins": {"haseen.media": {"settings": {"remoteArt": true}}}`; off by default because the https fetch tells the art server what is playing.
- "Switch windows / pick emoji / run menu commands / search the web from the launcher" → `haseen plugin enable haseen.windows` (`@`), `haseen.emojisearch` (`:`, Enter types the emoji; `>` rows paste), `haseen.commands` (`/`, the menu's actions) or `haseen.websearch` (`?`, opens the browser; all off by default; Setup › Launcher Prefixes toggles them). Another search engine → `"plugins": {"haseen.websearch": {"settings": {"url": "https://www.startpage.com/do/search?q=%s"}}}` (http(s) only; `%s` is the encoded query). The empty launcher lists the prefixes in use.
- "SSH to a host from the launcher" → type `/ssh` (haseen.ssh, on by default): the hosts in `~/.ssh/config` and its Includes, recent first; Enter connects in the terminal (a herdr or tmux session named after the host when `~/.config/haseen/mux` says so), Shift + Enter copies `ssh <alias>`. The same from a terminal: `haseen ssh hosts`, `haseen ssh open <alias>`.
- "Suspend after 15 minutes idle" / "lock sooner on battery" → `haseen setup idle set suspend 900`, `haseen setup idle set --battery lock 120` (`haseen setup idle` prints both columns; `prompt [--battery]` asks for each; Setup › Idle and Suspend). Keys: screensaver, lock, dpms, suspend; seconds, 0 = never; suspend is never by default. Suspend waits while an app inhibits idle, Stay Awake is on or the game/present context runs.
- "Turn the screen off" / "screen on" → `haseen screen off` (DPMS, after 1 s so the key or click that asked does not wake it; `--delay MS`, 0 = now) and `haseen screen on`; also menu System › Screen Off / Screen On and the buttons in the battery panel. Any key press or pointer motion turns the displays back on; the idle lock still comes at `lockAfter`.
- "Game mode" / "I'm presenting" / "Let me focus" → `haseen context game|present|focus`; `haseen context normal` puts every switch back as it was. Game also turns VRR on for fullscreen games (`misc.vrr = 3`), the performance power profile and scx's Gaming mode, all put back on leaving. Game starts by itself when a Steam game or gamescope opens and ends when the last one closes (on by default; `haseen context auto-game set CLASS…` for other games, `auto-game off` to stop it); `haseen context game off` during a game stays off until the next game starts. Do not flip `haseen toggle dnd|idle|…` by hand during a context: leaving it restores the record.
- "Three-finger swipe up opens the menu" → `haseen gestures apply --set '{"g3Up":"menu"}'` (the gestures panel in the bar does the same; `haseen gestures apply --help` lists every key). Never hand-edit `~/.local/state/haseen/toggles/hypr/gestures.lua`: every apply rewrites it.
- "Omarchy's gestures" / "the 4.6 gestures" → `haseen toggle default-gestures on` (off by default; also a switch in the gestures panel): three fingers sideways switch workspaces, up the console, down haseen's menu; four sideways take the window to the next workspace, down fullscreen. Swipes the user set keep their choice. If they also write their own `hl.gesture(...)` in `~/.config/hypr`, the set stays out; after adding one, run `haseen gestures apply` so Hyprland does not refuse it.
- "Swipes stopped working" → `haseen gestures apply --print` says `Gestures are off` when `plugins."haseen.gestures".settings.enabled` is false (the first switch in the gestures panel; turning it off sends a notification). Turn them back on with `haseen gestures apply --set '{"enabled":true}'`.
- "The update failed" / "what did the install do?" → `haseen logs` lists the logs of the last runs of `haseen update`, `install.sh` and `haseen layer apply|remove` (`~/.local/state/haseen/logs`, the newest 20 of each); `haseen logs show update` prints the newest update's (in a pager at a terminal), `haseen logs path update` its path. A failed run's last lines name its log. Dry runs keep none.
- "Super+E opens the file manager" → `~/.config/hypr/bindings.lua` (see `hyprland.md`).
- "Smaller gaps" → `~/.config/hypr/local.lua` with `hl.config({ general = { gaps_out = 2 } })`.
- "Switch to gruvbox" → `haseen theme set gruvbox`. The boot splash follows about 2 minutes later in the background when `haseen plymouth follow status` says `on` (`haseen plymouth set` turns it on; not on a Secure Boot machine, where `haseen plymouth set` rebuilds it by hand).
- "Use the shield logo" → `haseen branding mark shield` (or `kufic`, the default, or `gate`): menu, About, screensaver and app icon follow at once, the boot splash as the theme does. The bar logo `haseen.logo` (first in `bar.left`, on by default since plan 070) opens the menu on a click; put it back after removing it with `haseen bar add haseen.logo left --before haseen.workspaces`.
- "Add a widget to the bar" → `haseen bar add <id> <left|center|right> [--before <id>] [--dry-run]` (a widget not in the bar yet; turns it on if it was off; a widget already there is refused, use `haseen bar move`).
- "Default browser" → `haseen setup default browser zen|chromium|helium|firefox|chrome|brave`. haseen's default browsers, in order: Zen and Chromium (Flathub), Helium (`helium-browser-bin`, Chaotic-AUR; not on Flathub), all via `haseen install app <id>`. The shell layer installs Zen (Flathub) and Helium, and Zen opens links (Helium where Zen is missing, plan 248).
- "Cairn is missing from Helium" / "Update Cairn" → the shell layer installs Helium with Cairn, the extensions and bookmarks backup (plan 073). `haseen setup cairn status` says whether Helium has it, `haseen setup cairn` hands the pinned release over again, `haseen setup cairn update` moves to the latest release; Helium picks either up on its next start. Never delete `~/.config/net.imput.helium/External Extensions/bddeidknhkokohcgdkpgdmlppgfkblig.json`: Helium then uninstalls Cairn and its settings. Removing Cairn in chrome://extensions is the user's choice and haseen keeps it removed.
- "Mount my NAS share" / "SMB share at /mnt/share" → `haseen setup share add NAME --source //HOST/SHARE --mount /mnt/share --user NAME` (or a `[NAME]` table with `source`, `mount`, `username`, optional `vers`, `domain`, `options` in `~/.config/haseen/shares.toml`). It asks for the password in a hidden prompt (`--password-file FILE` without a terminal), keeps it in `/etc/samba/credentials/NAME` (root, 0600), adds one fstab line between `# haseen:share NAME begin/end` markers (the mount point must be below `/mnt`, `/media`, `/run/media`, `/srv` or the home) and starts the systemd automount (mounts on first access, never holds up boot). `haseen setup share` lists shares; `remove NAME [--purge]` deletes only haseen's block. Never put the password in shares.toml, the options or a command line, and never add a second fstab line for a mount point that already has one.
- "Open the firewall for Syncthing / LocalSend / KDE Connect" / "SSH only over Tailscale and my LAN" → `haseen setup firewall on syncthing` (profiles: kdeconnect, syncthing, localsend, mdns, mosh, ssh; `list`, `status`, `off PROFILE` removes only haseen's rules). Scope in `~/.config/haseen/firewall.toml`: `lan = ["192.0.2.0/24"]` (IPv4, host bits zero) and `interfaces = ["tailscale0"]` add up (a packet is allowed from any listed network OR on any listed interface), a `[ssh]` section for one profile; then run `on` again. A rule of the user's on the same port is never replaced: an allow stays, a limit/deny makes `on` refuse; `status` names untagged rules. firewalld refuses a scoped profile (use its zones), and its `off` also removes a service the user added. `haseen setup sshd` opens the ssh profile.
- "Make the accent orange in tokyo-night" → `~/.config/haseen/themes/tokyo-night/colors.toml` with `accent = "#ff9e64"`, then `haseen theme set tokyo-night`.
- "Make a theme from this wallpaper" → `haseen theme generate <image>` (matugen; `--scheme`, `--mode light`, `--no-apply`; needs `haseen install package matugen`). The panel is `haseen.themegen` (off by default: `haseen plugin enable haseen.themegen`). `haseen theme wallpaper <image>` is the extractor without matugen.
- "Get me a wallpaper from Wallhaven" / "make a theme from a Wallhaven picture" → `haseen wallhaven search [query] [--sort toplist|date_added|random|…]`, `haseen wallhaven get <id>` (saves `~/.config/haseen/backgrounds/wallhaven/<id>.<ext>`), `haseen wallhaven random`; then `haseen theme generate <that path>`. SFW only unless the user keeps an API key in `~/.config/haseen/wallhaven.key` (mode 600; never print it). The `haseen.themegen` panel has a Wallhaven source with search, sort chips and a paged grid.
- "Chat with my local model" → SUPER+A opens the AI panel; `ai.md` for endpoints.
