# Handoff — haseen

Orientation for whoever picks this up next, human or agent. Updated 2026-11-24.

## What this repo is

haseen (حصين, "fortified") is the owner's own desktop base. It replaces Omarchy
as the foundation (ADR 0001). It installs on top of an existing CachyOS system
and adds opt-in layers. It lifts selected parts of Omarchy (themes, CLI
conventions, plugin API names for compat) and DankMaterialShell (an optional
runtime shell, plugin API names for compat). It takes design ideas from end-4
and caelestia, which are GPL and used as reference only.

The owner's other repos:
- `t1nk333r/omacachy`: Omarchy on CachyOS. Its helper conventions and ESP
  detection were adopted here.
- `gitlab.com/t1nk33r/waydots`: the owner's yadm overlay. It becomes the
  personal layer on top of haseen. Its `t1nk33r.*` Omarchy plugins load through
  the compat adapter (plan 011); 6 were verified live.

## Map

| Component | Where | Plan |
|---|---|---|
| Core: dry-run helpers, preflight, packages, layer runner | `share/haseen/lib/` | 001 |
| CLI router, layer commands, doctor, installer | `bin/haseen`, `bin/haseen-layer-*`, `bin/haseen-doctor`, `install.sh` | 001 |
| Install picker: layers and optional setup steps, `~/.config/haseen/install.toml`, reuse last choices | `share/haseen/lib/install-picker.sh`, `install.sh` | 063 |
| Live-ISO installer: disk, LUKS2, btrfs, pacstrap CachyOS, Limine, first-boot `install.sh` (the ISO itself is the separate `haseen-iso` repository) | `bin/haseen-installer`, `share/haseen/lib/system-install.sh`, `share/haseen/installer/` | 260 |
| Secure Boot | `share/haseen/layers/secureboot/`, `bin/haseen-secureboot-*` | 002 |
| Base, desktop, gaming, Hyprland Lua defaults | `share/haseen/layers/{base,desktop,gaming}/`, `share/haseen/default/hypr/` | 003 |
| Themes and hooks | `share/haseen/layers/theme/`, `share/haseen/themed/`, `share/haseen/themes/`, `bin/haseen-theme-*`, `bin/haseen-hook` | 004 |
| Shell core and plugin CLI | `share/haseen/shell/`, `bin/haseen-shell-*`, `bin/haseen-plugin-*` | 005 |
| Local AI | `share/haseen/layers/ai/`, `bin/haseen-ai-*` | 006 |
| DMS swap-in | `share/haseen/layers/dms/`, `bin/haseen-shell-use` | 008 |
| Notifications, OSD, launcher, lock, idle, polkit, session | `share/haseen/shell/plugins/haseen.*` | 010 |
| Omarchy and DMS plugin compat | `share/haseen/shell/Compat/` + 6 root symlinks; `tests/test-native-imports.sh` keeps native code off them; the compat `PanelSeparator` and `PanelSectionHeader` wrap haseen's own | 011 224 |
| Omarchy's commands (every `omarchy-*` of 4.0.6, 4.5 and 4.6 but Apple's; table, dispatcher, ports, refusals, pass-throughs to Omarchy's own copy), linked into PREFIX/bin | `share/haseen/omarchy/`, `install.sh`, `tests/test-omarchy-{commands,45,46}.sh` | 093 102 204 |
| Extended luna-plugin compatibility | `share/haseen/shell/Compat/Omarchy/`, `share/haseen/shell/Compat/Runtime.qml`, `share/haseen/shell/Compat/ShellApi.qml`, `bin/haseen-plugin-settings` | 027 |
| AI panel and agent skill | `share/haseen/shell/plugins/haseen.ai/`, `share/haseen/agents/skills/haseen/` | 012 235 |
| Several Claude, Codex and Grok accounts (off until used): registry, the add, list, use, rename, remove, home and exec commands, the `omarchy-agent-account-*` answers, the launch's account pin, the agents panel's optional accounts and usage sections; every Claude account's limits, refreshed by a user timer while Claude has two accounts, and recovery of an interrupted sign-in | `share/haseen/lib/agent-accounts.sh`, `bin/haseen-agent-account-add`, `bin/haseen-agent-account-usage`, `share/haseen/omarchy/bin/omarchy-agent-account-state`, `share/haseen/omarchy/bin/omarchy-agent-usage-claude`, `share/haseen/systemd/user/haseen-agent-usage.{service,timer}`, `share/haseen/shell/plugins/haseen.agents/`, `tests/test-agent-accounts.sh` | 108 146 |
| A background refresh of every agent's usage record for an Omarchy agents panel on a machine without Omarchy (off until `haseen agent usage on`): haseen's updater on a user timer every five minutes, into the directory those panels read | `bin/haseen-agent-usage`, `share/haseen/systemd/user/haseen-agent-usage-refresh.{service,timer}`, `tests/test-agent-usage-refresh.sh` | 266 |
| The usage collectors on Omarchy 4.6.1 as haseen's own commands: `haseen agent usage AGENT` prints a record (claude, codex, cpa, fireworks, grok, kimi), the hidden updater runs them two at a time at idle priority, Omarchy's names are shims | `bin/haseen-agent-usage-*`, `share/haseen/lib/agent-usage/collectors.py`, `tests/test-omarchy-system.sh` | 287 |
| CLIProxyAPI's own row in the agents panel: its exporter's OpenMetrics summed into requests, errors, tokens and estimated cost, beside its fullest quota windows; silent until a `usageUrl` is set, and the exporter, Prometheus target and Grafana dashboard are the owner's | `bin/haseen-agent-usage-cpa`, `share/haseen/omarchy/bin/omarchy-agent-usage-update`, `share/haseen/shell/plugins/haseen.agents/`, `tests/test-agent-usage-cpa.sh` | 124 |
| The agents panel from Omarchy 4.6: one ordered list of your agents with a star for the default, "Add an agent" (a CLI from a binary repo, then its sign-in), "Make something cool", the shared `~/.agents/AGENTS.md` created or linked only where nothing is, SUPER + SHIFT + CTRL + A for the default agent, arrows and Enter in "Add an agent", a refused change's reason under the head, a signed-out account's click signing it in again, a click on the account in use starting it, and every usage record listed | `share/haseen/lib/agents.sh`, `bin/haseen-agent-list`, `bin/haseen-agent-add`, `bin/haseen-agent-instructions`, `share/haseen/shell/plugins/haseen.agents/`, `tests/test-agents-panel.sh` | 205 235 246 |
| Local models from Omarchy 4.6 (off until a model is picked): a line per model the `omarchy-local-ai` engine runs, its state read from the engine's `status.json`, play, pause, update, remove and Pi on it, "Use a local model" in "Add an agent", the star's pin, and Omarchy's `omarchy-models` and `omarchy-agent --local-model` | `share/haseen/lib/agents.sh`, `bin/haseen-agent-local`, `bin/haseen-agent-add`, `share/haseen/omarchy/bin/omarchy-models`, `share/haseen/omarchy/bin/omarchy-agent`, `share/haseen/shell/plugins/haseen.agents/`, `tests/test-agents-local.sh` | 206 |
| Screen frame, transparent bar (and its mist), tray; the bar drawn as Omarchy's (icon slots and optical glyphs, icon-only status widgets, Omarchy's order and clock, the open-panel mark, tooltips with its delay) | `share/haseen/shell/{Frame*,Bar,BarMist}.qml`, `share/haseen/shell/Haseen/Widgets/{BarButton,OpticalGlyph,BarOpenMark,BarTooltip}.qml`, `bin/haseen-bar-*`, `haseen.tray` | 015 211 220 243 |
| Dragging on the bar: widgets anywhere (a pool of slots that moves, never rebuilds; a room where it lands; a ghost), the bar held or dragged to another edge; arrange mode kept for click-to-move and the edge buttons | `share/haseen/shell/{BarStrip,BarSlot,BarSection,BarDragOverlay}.qml`, `share/haseen/shell/BarDrag.js`, `tests/test-bar-drag.sh` | 050 051 112 |
| Menu (Omarchy 4's tree and look, haseen's commands and rows); the launcher, clipboard and emoji cards on the menu's card (`MenuCard`, `MenuEmptyState`) | `share/haseen/shell/plugins/haseen.{menu,launcher,clipboard,emoji}/`, `share/haseen/shell/Haseen/Widgets/{MenuCard,MenuEmptyState}.qml`, `share/haseen/default/menu.jsonc`, `bin/haseen-{menu,about,system,setup-*,font-*,branding,config-*}` | 016 068 223 232 240 |
| Flatpak-first install/remove, update | `share/haseen/default/catalog.json`, `share/haseen/lib/{catalog,terminal}.sh`, `bin/haseen-{install,remove,update,time,password,restart,refresh}`, `share/haseen/layers/flatpak/` | 017 |
| Capture, recording, emoji, toggles, hardware, share, tests | `bin/haseen-{capture,reminder,toggle,hardware,share,test}-*`, `haseen.emoji` | 018 |
| Screensaver (ttfx, Omarchy's native binary + native), night light, stay awake, DND; org.freedesktop.ScreenSaver inhibits (opt-in); notifications held while the screen is shared or recorded, beside DND without writing it | `haseen.{screensaver,nightlight,idle,notifications}`, `share/haseen/shell/plugins/haseen.idle/inhibit.py`, `share/haseen/shell/Haseen/{Flags,ShareHold,ScreenShareWatch}.qml`, `tests/test-omarchy46-idle.sh`, `tests/test-share-hold.sh` | 019 214 300 |
| 23 Omarchy themes, backgrounds, picker | `share/haseen/themes/`, `bin/haseen-theme-{fetch,bg}`, `haseen.themepicker`, `haseen.background`, `haseen.imagepicker` (Omarchy's carousel without the dim, in `share/haseen/shell/Haseen/Widgets/SkewCarousel.qml`), `haseen-background.service` | 020 152 156 158 223 |
| Starter widgets | `haseen.{sysusage,privacy,workspaces,media,calendar,clipboard,weather,bluetooth,network}` | 021, 022, 180 (the weather panel's two tabs), 230 (Bluetooth power through rfkill, plain-text processes) |
| Your computer panel (SUPER + SHIFT + D, Trigger > Your Computer): the processor and memory over the last 90 s, the temperature, the root disk, the uptime and the battery, from haseen-sidecar's `sysusage` stream; its service keeps the 90 s history in the background, so the panel opens on a full graph; graphs in QtQuick.Shapes | `share/haseen/shell/plugins/haseen.computer/`, `tests/test-computer.sh` | 162, 165 |
| Migration ledger | `bin/haseen-migrate*`, `share/haseen/lib/migrate.sh`, `share/haseen/migrations/`, `share/haseen/systemd/user/haseen-migrate-notify.service` | 028 |
| Dual boot (EFI BootNext) and drives; Reboot into… (firmware setup, EFI entries, the boot loader's one-shot entry) in the session panel and the menu's System, clearing what it set when the reboot does not start | `bin/haseen-boot-*`, `bin/haseen-drive-*`, `share/haseen/shell/plugins/haseen.session/`, `tests/test-boot-into.sh` | 029 302 |
| Keybind sheet; Learn's keybinding and tmux lists | `bin/haseen-keybinds`, `bin/haseen-keybinds-list`, `bin/haseen-tmux-keybinds`, `bin/haseen-menu-select`, `share/haseen/lib/keybinds-scan.lua`, `share/haseen/shell/plugins/haseen.keybinds/` | 030 071 232 240 |
| Low-battery warnings, power and battery panel (24-hour history from UPower, last sleep, health, 100% once) | `share/haseen/shell/plugins/haseen.battery/` (`Service.qml`, `BatteryLogic.js`, `Panel.qml`), `share/haseen/migrations/1791397394-battery-service.sh`, `bin/haseen-battery-{history,sleep}`, `bin/haseen-setup-sleep-stats`, `tools/fake-upower.py`, `tests/test-battery.sh`, `tests/test-omarchy46-battery.sh` | 075 076 213 230 (the right click shows the charge) |
| Brightness command, DDC setup, display panel | `bin/haseen-brightness`, `bin/haseen-setup-ddc`, `share/haseen/shell/plugins/haseen.display/` | 077 245 |
| Monitor settings per physical monitor (make, model and serial; Omarchy 4.6): the record and its toggle, applied at load and on arrival before the user's `monitors.lua`; neighbors that follow a change of size; the monitor panel's one-monitor view, brightness, resolutions, snapping map and keyboard cursor (haseen.monitor-settings, off); Omarchy's monitor identity, layout, persist, resolution and rotate | `bin/haseen-hardware-monitor`, `share/haseen/default/hypr/monitor-settings.lua`, `share/haseen/shell/plugins/haseen.monitor-settings/`, `share/haseen/omarchy/bin/omarchy-hyprland-monitor-{persist,resolution,rotate}`, `tests/test-monitor-layout.sh` | 098 212 245 |
| Media panel (cover art, seek, switcher) | `share/haseen/shell/plugins/haseen.media/`, `tools/fake-mpris.py` | 078 243 |
| Shared panel widgets: `Pill`, `TrackBar` (battery, display, media panels) | `share/haseen/shell/Haseen/Widgets/` | 076 077 078 |
| Omarchy 4.5's look for the shell: Theme in Omarchy's vocabulary and values (`shellValues` from its `shell.toml.tpl`, type and spacing scales, state tokens, surfaces), radius and edge gap from Hyprland on `configreloaded`, the user's monospace as the font, the Omarchy panel card and controls (`PanelSurface`, `BorderRing`, `PanelButton`, `PanelSwitch`, `PanelSectionHeader`, `PanelSeparator`, `CursorSurface`, `Pill`, `TrackBar`; plan 219 adds `PanelHero`, `PanelActionButton`, `PanelToolTip`, `FilterInput`, `Theme.easeOut`/`dim()`, per-side borders and the card's motion, height cap and placement under its own widget in `PanelCard.qml`; plan 222 draws the native panels on them at Omarchy's card widths, `Theme.panelWidth`), compat Style/Color as facades, no frame by default | `share/haseen/shell/Haseen/{Theme,Config}.qml`, `share/haseen/shell/{PanelCard,PanelPopup}.qml`, `share/haseen/shell/Haseen/Widgets/`, `share/haseen/themed/shell.json.tpl`, `share/haseen/shell/Compat/Omarchy/Commons/{Style,Color}.qml`, `tests/test-shell-tokens.sh`, `tests/test-panel-controls.sh` | 115 219 222 |
| OSD mic, layout and lock-key cards (Omarchy 4.6's card, `OsdCard.qml`); the keyboard backlight's and DDC monitors' levels, which `haseen brightness up\|down` reports through `osd level`; keyboard state | `share/haseen/shell/plugins/haseen.osd/`, `bin/haseen-brightness`, `share/haseen/shell/Haseen/Keyboard.{qml,js}`, `tests/test-keyboard.sh`, `tests/test-brightness.sh` | 079 221 231 |
| Overlays as Omarchy 4.6 draws them: the lock on its pre-rendered blurred wallpaper (`haseen theme bg blur`, `$HASEEN_USER_STATE/lock/`), the notification cards (haseen.pager and the fallback), the compact polkit prompt | `share/haseen/shell/plugins/haseen.{lock,pager,notifications,polkit}/`, `share/haseen/layers/theme/theme-lib.sh` (`theme_lock_background_*`), `bin/haseen-theme-bg`, `share/haseen/migrations/1796598523-lock-blur.sh`, `tests/test-lock{,-background}.sh`, `tests/test-pager.sh`, `tests/test-border-sides.sh` (per-side border widths ring through `BorderRing`); `haseen notification dismiss --all` reaches every deck, transient notifications are never written down (plan 234); identical notifications collapse into one card, Held Back keeps what quiet held until the panel clears it, and Omarchy 4.6's notification keys reach the pager through the `notifications` target (plan 244) | 221 224 234 244 |
| Keyboard-layout bar widget and list | `share/haseen/shell/plugins/haseen.kblayout/` | 080 243 |
| Launcher providers (`@` windows, `:` emoji, `/` commands, `?` web) | `share/haseen/shell/plugins/haseen.{windows,emojisearch,commands,websearch}/`, `tests/test-launcher-providers.sh` | 081 232 240 |
| Idle suspend, AC/battery timeouts | `share/haseen/shell/plugins/haseen.idle/`, `bin/haseen-setup-idle`, `tests/test-idle.sh` | 019 082 |
| Theme generator keys and Wallhaven paging | `share/haseen/shell/plugins/haseen.themegen/`, `tests/test-themegen-keys.sh` | 083 233 242 |
| Adopted tools, off by default: typist, plugin manager, browser picker, VPN; migration of the old ids | `share/haseen/shell/plugins/haseen.{typist,settings,browser-picker,vpn}/`, `bin/haseen-{typist,browser-picker,browser-scan,vpn-openconnect,vpn-warp,vpn-awg}`, `share/haseen/migrations/1791560100-adopt-tools-forks.sh`, `tests/test-adopted-tools.sh`, `tests/test-vpn.sh`, `tests/test-browser-picker.sh` | 096, 224 (old-label rules), 226 (browser picker: upstream's fixes to 377a275), 227 (VPN at upstream 1.5.0: WARP, AmneziaWG), 236 (audit fixes) 239 247 |
| Screen off / Screen on | `bin/haseen-screen-{off,on}`, menu System rows, the battery panel's Screen row, `tests/test-screen.sh` | 084 |
| Hardware quirks (DMI table) | `share/haseen/lib/hardware.sh`, `share/haseen/hardware/`, `bin/haseen-hw-*` | 031 |
| Sampling daemon (Rust since plan 167's phase 2; the Go one it replaced is gone, its answers kept as `core/sidecar/tests/golden/`) | `core/sidecar/`, `share/haseen/shell/Haseen/Sidecar.qml`, `bin/haseen-sidecar`, `tools/build-sidecar.sh`, `tools/release-sidecar.sh`, `tests/test-sidecar.sh` | 032 167 |
| Wallpaper palettes (Rust since plan 167's phase 3; the Go generator's answers kept as `core/palette/tests/golden/`) | `core/palette/`, `bin/haseen-theme-wallpaper`, `tests/test-wallpaper.sh` | 034 167 |
| Hibernation | `bin/haseen-hibernation-*`, `share/haseen/lib/hibernate.sh` | 033 |
| Power profiles, speaker tuning, web apps, notifications, seeds | `bin/haseen-{powerprofile,audio-tuning,webapp,notification,seed}-*`, `share/haseen/{audio,default}/` | 033 |
| Todoist and omARR (adopted from the owner's plugins, off by default): private token and key files, migration from the old ids; Todoist at upstream 1.16 (the project and label line, quick add's @label matching) | `share/haseen/shell/plugins/haseen.{todoist,omarr}/`, `share/haseen/migrations/1791560200-adopt-todoist-omarr.sh`, `tests/test-{todoist,omarr,migrate-097}.sh` | 097 228 237 |
| Plugin registry and lockfile | `share/haseen/shell/lib/registry.sh`, `bin/haseen-plugin-{registry,search,install,update,restore,uninstall,lock}` | 035 |
| Fonts and Arabic rendering, Qt platform theme, seed modules | `share/haseen/themed/fonts.conf.tpl`, `share/haseen/default/fontconfig/`, `share/haseen/seeds/`, `bin/haseen-seed-user` | 047 271 |
| Default handlers (vendor mimeapps, xdg-terminal-exec) and the grown catalog | `share/haseen/default/applications/`, `share/haseen/default/xdg-terminal-exec/`, `bin/haseen-setup-default`, `share/haseen/default/catalog.json` | 037 |
| Shell rc layer: aliases, functions, tool init | `share/haseen/default/shell/`, `share/haseen/seeds/60-shell.sh` | 038 |
| Phones (Android and iOS) | `share/haseen/layers/mobile/`, `bin/haseen-mobile-*` | 040 |
| Upload, Arabic OCR, circle to search | `bin/haseen-upload`, `bin/haseen-search-screen`, `bin/haseen-capture-text` | 041 |
| Screenshots with Omasnap (pick, preview, editor, OCR), or laqta, the owner's fork, where it is installed (the desktop layer and the migration then skip Omasnap), and haseen's own grim capture for scripts; Omarchy's screenshot and clipboard answers; the migration that installs Omasnap | `bin/haseen-capture-screenshot`, `share/haseen/lib/omasnap.sh`, `share/haseen/omarchy/bin/omarchy-capture-screenshot`, `share/haseen/migrations/1792634179-omasnap.sh`, `share/haseen/layers/desktop/layer.sh`, `tests/test-omasnap.sh` | 041 107 202 |
| Multiplexer, yazi, the VM rig | `share/haseen/default/{herdr,tmux,yazi}/`, `share/haseen/themed/yazi.toml.tpl`, `tools/lab.sh` | 044 |
| Settings index | `share/haseen/lib/settings.sh`, `bin/haseen-settings-*` | 045 |
| Login: splash, greeter, autologin | `share/haseen/lib/{greeter,plymouth,boot}.sh`, `bin/haseen-{greeter,setup-greeter,plymouth-set,plymouth-status}`, `share/haseen/shell/greeter/` | 036 174 |
| Boot splash follows the theme: a 2-minute user timer, a polkit-allowed root template unit that parses its name, the rebuild held across shutdown, a pending change applied before `haseen system reboot` or `shutdown`, nothing on Secure Boot machines | `share/haseen/lib/plymouth.sh`, `bin/haseen-plymouth-{follow,apply}`, `bin/haseen-system`, `share/haseen/default/systemd/haseen-splash@.service`, `share/haseen/default/polkit/50-haseen-splash.rules`, `share/haseen/systemd/user/haseen-splash-follow.{timer,service}`, `share/haseen/migrations/1792669390-splash-follows-theme.sh`, `tests/test-splash-follow.sh` | 110 177 |
| Interface language: English (default) and Arabic, right to left; on-screen text in plain words (no em dashes or hedges, menu rows in Omarchy's Title Case); keyed-by-English catalogs and their checker, the I18n singleton, bash notifications, `haseen language`, the compat host's Omarchy 4.5 I18n and Translations | `share/haseen/i18n/`, `tools/i18n.py`, `share/haseen/shell/Haseen/{I18n.qml,I18nPlural.js}`, `share/haseen/lib/i18n.sh`, `bin/haseen-language`, `share/haseen/shell/Compat/Omarchy/Commons/{I18n,Translations}.qml`, `tests/test-i18n.sh` | 109 218 |
| Optional VAPT provisioning, owned workflow and explicit local actions | `share/haseen/layers/vapt/{workflow.py,workflow.sh,workflow_menu.py,workflow_actions.py,workflow_actions.sh,workflow_ca.py,workflow_support.py,metadata.py}`, `share/haseen/default/vapt/`, `bin/haseen-vapt-*`, `tests/test-vapt-{discovery,workflow,services,net}.sh`, `docs/vapt.md` | 007, 087, 088, 090, 148 |
| Optional Security panel and menu | `share/haseen/shell/plugins/haseen.security/`, `share/haseen/shell/Haseen/{SecurityRoute.qml,SecurityEvidence.js}`, `share/haseen/shell/plugins/haseen.menu/`, `tests/test-vapt-security-ui.sh` | 088, 090, 224 (a tool request's own text) |
| Omarchy package guard: Omarchy's migrations sealed (per user, a migration, the base layer's pacman hook), its notice silenced, its splash reset undone, its polkit repair carried, `boot_hooks` read as mkinitcpio reads them; the importer and settings mirror read 4.5's six bar sections; Omarchy 4.6's initcpio rebuild hook disabled (before `haseen update`'s pacman step, and by a PreTransaction hook) and its `omarchy-splash` kept out of HOOKS | `share/haseen/lib/omarchy-guard.sh`, `bin/haseen-migrate-omarchy`, `bin/haseen-omarchy-guard`, `share/haseen/default/omarchy-guard/`, `share/haseen/lib/boot.sh`, `share/haseen/migrations/1796155431-omarchy46-boot-guard.sh`, `bin/haseen-update`, `tests/test-omarchy-guard.sh`, `tests/test-omarchy46-guard.sh` | 101 203 |
| Boot and logout from Omarchy 4.5: the root= guard before Limine drop-ins, the binfmt and mount-event boot drop-ins, closing apps before logout/reboot/shutdown, the opt-in 1-second boot menu, and the menu in the splash's colors (plan 175) | `share/haseen/lib/boot.sh`, `share/haseen/lib/bootmenu.sh`, `share/haseen/lib/limine-header.sh`, `bin/haseen-setup-boot-menu`, `bin/haseen-system`, `share/haseen/default/systemd/`, `tests/test-omarchy45-boot.sh` | 104 175 |
| Workspaces and binds from Omarchy 4.5: per-monitor workspaces (off; `haseen toggle monitor-workspaces`), the floating workspace layout, the SUPER + GRAVE console, the full-screen desktop and screenshot chords, window to monitor | `share/haseen/default/hypr/{monitor-workspaces,workspace-modes,qconsole,binds}.lua`, `bin/haseen-toggle-{monitor-workspaces,workspace-layout,fullscreen-desktop}`, `share/haseen/shell/plugins/haseen.workspaces/`, `tests/test-omarchy45-workspaces.sh` | 105 207 |
| Captive-portal sign-in, the Starship theme and per-theme wallpaper from Omarchy 4.5: the network panel's sign-in row and `haseen network portal` (NeverSSL, bounded re-check), the image pin at `v4.5.0-rc1` and the Tokyo Night rename migration, `theme-backgrounds/<theme>` | `share/haseen/shell/plugins/haseen.network/`, `bin/haseen-network-portal`, `share/haseen/themes/starship/`, `share/haseen/layers/theme/{theme-lib.sh,omarchy-assets.txt}`, `share/haseen/migrations/1792681032-tokyo-night-liftoff.sh`, `tests/test-omarchy45-themes.sh` | 106 |
| Omarchy import, gestures, lock recovery, crash watch; Omarchy 4.6's default gestures (off; `haseen toggle default-gestures`) | `bin/haseen-{import-omarchy,gestures-apply,lock-release,crash-watch}`, `bin/haseen-toggle-default-gestures`, `share/haseen/lib/{omarchy-import,gestures}.sh`, `share/haseen/shell/plugins/haseen.gestures/`, `tests/test-gestures.sh` | 048 215 |
| Dotfiles (yadm): backup, then the repo wins | `bin/haseen-setup-dotfiles`, `tests/test-dotfiles.sh` | 055 |
| Shell recovery and safe mode | `bin/haseen-shell-recover`, `share/haseen/systemd/user/haseen-shell-recover.service`, `share/haseen/shell/Haseen/Plugins.qml` (`held`) | 061 |
| haseen.nvim: the owner's Neovim config, fetched at a pin; theme bridge | `bin/haseen-setup-nvim`, `share/haseen/default/nvim/`, `tests/test-haseen-nvim.sh` | 065 |
| Adopted integrations: monitor settings, KDE Connect, Syncthing (off by default) | `share/haseen/shell/plugins/haseen.{monitor-settings,omaconnect,syncthing}/`, `bin/haseen-hardware-monitor`, `bin/haseen-kdeconnect`, `bin/haseen-setup-kdeconnect`, `bin/haseen-syncthing`, `share/haseen/migrations/1791560300-adopt-integrations.sh` | 098 237 |
| Capture toolbar (off by default): a floating bar for screenshots, screen and sound-only recordings with a timer pill and a delay countdown, driven by the keyboard, the mouse or a game controller; PRINT opens it while it is on, and during a delay shows the waiting capture; saved notices have an Open button | `share/haseen/shell/plugins/haseen.capture/`, `bin/haseen-capture-toolbar`, `bin/haseen-capture-audiorecord`, `bin/haseen-capture-screenrecord`, `tests/test-capture-toolbar.sh` | 150 151 154 233 241 |
| Wooting keyboards (adopted from the owner's t1nk33r.wooting, off by default): bar widget and panel, the vendored Rust daemon wootingd, its CLI, doctor and device-gated setup, migration of the old id; each profile's actuation, Rapid Trigger, Tachyon Mode and color, read only | `share/haseen/shell/plugins/haseen.wooting/`, `core/wootingd/`, `bin/haseen-wooting`, `bin/haseen-wooting-doctor`, `bin/haseen-setup-wooting`, `share/haseen/lib/wooting.sh`, `share/haseen/migrations/1792577102-adopt-wooting.sh`, `tests/test-wooting.sh`, `tests/test-wootingd.sh` | 099 153 237 |
| haseen console, Phase 0 in progress (off until `haseen layer apply console`): the web half as the system user `haseen-console` on 127.0.0.1:8743 only (systemd holds the port), a read-only dashboard, the root helper behind a 0660 socket with a fixed verb table, an `SO_PEERCRED` check and an audit log; it refuses to install a binary root does not own; not in the install picker yet; no claim, passkey or network door yet | `core/console/`, `share/haseen/layers/console/`, `share/haseen/lib/console.sh`, `bin/haseen-console-status`, `share/haseen/systemd/system/haseen-console*`, `tests/test-console.sh` | 275 |
| Wallpaper transition (on by default): `theme_background_reload` asks the shell to cover a background change, restarts swaybg under the cover and hands over; haseen.background's service draws Omarchy's slanted wipe by default on either renderer without a shader (plan 223), or contagion or outline with the shell's one shader on a GPU scene graph and a crossfade on the software renderer, nothing loaded at idle | `share/haseen/shell/plugins/haseen.background/{Transition.qml,Transition.js,TransitionWindows.qml,TransitionCover.qml,TransitionView.qml,SlantWipe.qml,ShaderView.qml,transition.frag}`, `share/haseen/layers/theme/theme-lib.sh`, `bin/haseen-theme-set`, `share/haseen/migrations/1794511775-background-transition.sh`, `tests/test-bg-transition.sh` | 161, 223 |
| Stage Manager (on by default): push the pointer against a screen's left edge and the monitor's other workspaces slide in as turned stacks of their windows' pictures; click one (or Up/Down and Enter) to switch, move away or Escape to close; one transparent strip per screen at rest | `share/haseen/shell/plugins/haseen.stage/`, `share/haseen/migrations/1794512737-stage-service.sh`, `tests/test-stage.sh` | 163 245 |
| Show Desktop (off by default): push the pointer into a screen corner (bottom left by default) and the monitor moves to an empty workspace of its own, so the windows never move and come back exactly where they were; a bar mark with the hidden count brings them back; corner, dwell, size and the mark are settings | `share/haseen/shell/plugins/haseen.show-desktop/`, `tests/test-show-desktop.sh` | 304 |
| Setting choices: a manifest setting may declare `choices` (values, or `{value, label}`), which `haseen plugin validate` checks; the Settings panel picks such a setting from a list that opens in place instead of a text field; built-in closed sets declare theirs, and clean Omarchy `enum`/`select` options become choices in both adapters | `share/haseen/shell/plugin.schema.json`, `share/haseen/shell/lib/plugin.sh`, `share/haseen/shell/Compat/Manifest.js`, `share/haseen/shell/plugins/haseen.settings/`, `tests/test-adopted-tools.sh` | 305 |
| The Wi-Fi QR code: the network panel's QR button and card (on a personal Wi-Fi network; the code as one Shape path in the theme's colors, the password on click) and `haseen network qr` (`omarchy-network-qr` is a shim over it) | `share/haseen/shell/plugins/haseen.network/`, `bin/haseen-network-qr`, `tests/test-network-panel.sh` | 166 |
| Tests | `tests/run.sh`, `tests/test-*.sh`, `tests/fixtures/*` | each plan |
| Affected tests: `# haseen:covers` per test, `tests/run.sh --affected` before commits, on PRs and on each push to `main`; the full suite only by hand; `# haseen:scans` for a test that sweeps a whole tree (it selects the test and claims nothing), and every fixture a test names in its covers | `tools/affected-tests.sh`, `tests/test-affected.sh`, `.github/workflows/ci.yml` | 100 176 201 |

`plans/README.md` holds the live status of every plan. Plan 007 (security
tooling), dropped by the owner on 2026-10-04, was reinstated on 2026-10-07 as
the optional `vapt` layer; plan 087 extends its inventory and adds the opt-in
private oniomarchy source (`share/haseen/layers/vapt/oniomarchy.sh`,
`bin/haseen-vapt-repo-status`), plan 088 the installed workflow and Security
panel, plan 090 the 2026-10-13 audit fixes, plan 148 support for an Omarchy
host and Arch's own repositories over any HTTPS mirror.

## Decisions

`docs/decisions/` holds the ADRs, all chosen by the owner on 2026-10-04:
- 0001: replace Omarchy
- 0002: MIT
- 0003: own shell, DMS swap-in, plugin compat
- 0004: installer now, PKGBUILDs later

## State and queue (2026-11-24)

- `plans/README.md` is the live status. On `main` the record runs to plan
  184 (pull request #142, 2026-11-22); the fixes for the 2026-11-24 audit
  (35 auditors, every finding re-traced) are plans 185 to 201, one pull
  request per group of findings.
- Still unproven for plan 088: the Security panel on a real compositor and
  through AT-SPI (its row in `plans/README.md`).
- The next free plan number is the one after the last row of
  `plans/README.md`. Check `main`'s copy again before merging: a pull request
  merged meanwhile may have taken it, and `tools/check-docs.sh` fails on a
  number with two rows.

## Gates

Run before every PR, all from the repo root:

```sh
SHELLCHECK=$(command -v shellcheck) tools/lint.sh
QT_QPA_PLATFORM=offscreen tests/run.sh --affected   # before a commit: only the tests your change affects
tools/check-docs.sh
tools/secrets.sh                          # before every push
```

The full suite (`QT_QPA_PLATFORM=offscreen tests/run.sh`, no arguments,
≈ 20,800 checks; run it in tmux) is for when you want it. CI runs the
selection on every pull request and on every push to `main` (plan 176); the
full suite (~85-90 of the job's 150 min) runs there only from a manual run
of the `ci` workflow (`gh workflow run ci --ref main`) or when a change
touches a global path. A test a change broke but its `# haseen:covers` did
not claim is not caught by CI, so a covers line belongs in the change that
makes a test read a new file.

The compiled helpers (`core/sidecar/`, `core/palette/`, `core/wootingd/`,
`core/console/`) are Rust and need only cargo; there is no Go in the tree since plan 167.
Tests are behavioral only and run only through
`tests/run.sh` (`--affected` for a change, no arguments for all); since plan
074 `tests/lib.sh` `sandbox()` cuts every test off the live session. Supported targets are CachyOS and Arch. NixOS support was
dropped by owner decision on 2026-10-05 (plan 009); the installer refuses it.

Every change lands by PR (AGENTS.md). Parallel PRs conflict only in
`plans/README.md`: keep every row, in number order. A PR that is BEHIND gets
`gh pr update-branch N`; one that is CLEAN but stuck is merged by hand.

## Developer tools (`tools/`)

- `tools/nest-launch.sh DIR [MODE]`: the only way to run UI proofs next to a
  live session. It starts a nested Hyprland on workspace 5, silently, through
  the owner's exec rule, and needs the owner session's
  `HYPRLAND_INSTANCE_SIGNATURE`. Wrap it in `flock ~/.cache/haseen-wt/nest.lock`.
  Screenshot with `WAYLAND_DISPLAY=$(cat DIR/socket) grim -o IO shot.png`.
  Stop with `kill -- -$(cat DIR/pid)`, then remove
  `$XDG_RUNTIME_DIR/hypr/$(cat DIR/sig)` and any `at-spi-bus-launcher` whose
  `DBUS_SESSION_BUS_ADDRESS` is a `/tmp/dbus-*` path (nest orphans take over
  the session's at-spi bus).
- `tools/vptr/`: a virtual pointer for drag and hover tests (`build.sh` builds
  it; `d`/`u` left, `rd`/`ru` right, `md`/`mu` middle button). Point it only at
  a nest, never at the live session.
- `tools/fake-upower.py`: a fake UPower and power-profiles-daemon for tests and
  nests (plan 075). Start it on a private `dbus-daemon` and give the shell the same
  `DBUS_SYSTEM_BUS_ADDRESS`. Each stdin line is a property change
  (`sleep=1 Percentage=10 State=2`); a `client` line holds the rest until the
  shell has read the display device, so a script is timed from the shell's
  start. It refuses the real system bus.
- `tools/fake-mpris.py NAME [KEY=VALUE…]`: a fake MPRIS player for tests and
  nests (plan 078): capabilities, metadata, `omit=Shuffle,Volume` for properties
  a player lacks; every call and write is logged. Start it on a private
  `dbus-daemon` and give the shell the same `DBUS_SESSION_BUS_ADDRESS`. It
  refuses the login session's bus, where the owner's players are.
- `tools/sync-apply.sh REPO STAGE_TAR EXPECT_TSV DELETE_TSV`: moves a checkout
  that carries uncommitted WIP onto a new `main`. Per file changed between the
  last synced main and the new one: main's version where the checkout still
  has the old one, a 3-way `git merge-file` where it was edited, and a write
  only if the file still has the expected blob. Snapshot the WIP first with a
  temporary `GIT_INDEX_FILE` commit to `refs/sync/<host>-before-rN`.

## Installing a checkout with WIP on a machine

Build tree = checkout files (`git ls-files -co --exclude-standard`, so WIP is
included) plus `git diff <last-installed-main> origin/main` for code paths
(not docs, plans, NOTICE, AGENTS, handoff, README) applied with
`patch -p1`. Then `./install.sh --tree-only --yes` with cargo on `PATH`,
`systemctl --user daemon-reload`, `hyprctl reload`, `haseen migrate`, and
re-apply the theme. `--tree-only` runs no seeds; `haseen migrate` runs
`haseen seed user` once (migration `1791466288-seed-user.sh`); run it by
hand after a later tree-only install that adds a seed.

## Release gates (open)

- **Plan 032 (sidecar).** The NVIDIA branch of the daemon
  (`nvidia-smi -l` stream) has no hardware here and is unverified; the amdgpu,
  i915 and xe branches were exercised against fixtures, i915 also live. There is
  no `strace` on the author's machine, so "who does the work" was measured with
  `/proc/<pid>/io` read counters.
- **Plan 014.** Run in a CachyOS lab VM on 2026-10-06 (`tools/lab.sh`, a separate
  copy of the lab at `~/.cache/haseen/lab`, `LAB_SECUREBOOT=on`):
  - Install exited 0, greetd/tuigreet login reached the haseen desktop, and Secure
    Boot was enrolled and enforced (`haseen secureboot status` all ok).
  - Fixed along the way:
    - `--firmware-builtin` now applies only when the firmware has default keys;
    - doctor's shell detection (un-normalized `HASEEN_PATH` from `install.sh`).
  - Open:
    - without `omarchy-repo` the AUR fallback for ttfx fails on `rustup`
      (herdr and xdg-terminal-exec are now skipped with a warning instead,
      owner 2026-10-08, plan 024 amendment);
    - a fresh install has no background and the hint points at an impossible
      fetch;
    - whether doctor's root-only "not checked" warnings block "all green";
    - shell RSS reached 204 MiB, over the 200 MiB budget, after about 30
      minutes with two reinstalls (188 MiB at login); not yet measured under
      controlled conditions.
  - Still unproven:
    - the polkit dialog;
    - the real session lock;
    - display power-off;
    - Ollama on hardware;
    - the live DMS switch;
    - Secure Boot on real firmware: the author's laptop is in Setup Mode, so it
      is the natural target, with the owner at the keyboard.
  - Details: `plans/014-vm-acceptance.md`.
- **Plan 013.** PKGBUILDs are a later phase.
- **flea pulls Omarchy in, by owner decision (plan 037).** `flea` hard-depends
  on the `omarchy` package, which depends on `omarchy-settings`. `PKG_DENY`
  still refuses both as direct install targets, but `haseen install app flea`
  is allowed to let pacman pull them as dependencies after printing the
  closure and the files that collide with haseen subsystems:
  `/etc/fonts/conf.d/50-omarchy.conf` (plan 047 defeats it at the user level),
  `/etc/limine-entry-tool.d/omarchy-*.conf` (plan 002),
  `/etc/mkinitcpio.conf.d/omarchy_hooks.conf` (plan 033) and `/etc/sddm.conf.d/*`
  (haseen uses greetd). Nothing else in the catalog does this: `yazi` is the
  default `inode/directory` handler and has no such dependency.
- **Resolved: portal crash notifications.** The "Process crashed:
  xdg-desktop-portal-hyprland" notifications came from scratch shells run
  under `dbus-run-session`. qs activated the portal and xdph on the private
  bus, and xdph segfaulted when that bus was torn down. `tools/smoke-session.conf`
  defines a bus with no service directories, so nothing can be activated, and
  the final integrated smoke left 0 coredumps.
- **Not verified live (would need pointer events):** double-click
  transparency on the bar (the IPC path was verified), tray hover, workspace and
  media clicks, and plan 112's drags (the gestures run offscreen against real
  pointer events in `tests/test-bar-drag.sh`; the compositor's grab, the
  overlay window and Escape need a live session).
- **Legacy source limits (plan 027):** whole-bar clones require the original
  Omarchy bar host; original direct IpcHandler children can duplicate on
  multiple screens. Nearby Share, Nook and several original helpers read or
  write the old Omarchy config directly; the host does not reinterpret or
  modify that source. Backends, device access and credentials were not tested
  by importing a widget alone. Keep native defaults and opt in deliberately.
- **Protected smoke:** all 54 original entries were compiled without
  activation (53 ready; whole-bar clone failed). A read-only offline namespace
  then constructed 29 widgets/companions and showed the original agents,
  Tailscale and KDE Connect panels. No original plugin bytes changed. That
  29-widget configuration measured 278 MiB RSS before opening panels and
  291 MiB after; it is not the default low-resource layout.

## Working rules learned the hard way

- Never inject keystrokes (`wtype`/`ydotool`) on the live session. One agent
  typed into the owner's terminal. Drive panels through IPC (`qs -p … ipc
  call`); `settings.debugIpc` exposes test hooks on the launcher and session
  panels.
- Run scratch shells as `dbus-run-session --config-file=$PWD/tools/smoke-session.conf -- env XDG_CONFIG_HOME=… XDG_STATE_HOME=… XDG_CACHE_HOME=… QT_NO_XDG_DESKTOP_PORTAL=1 qs -p share/haseen/shell`.
  Keep the real `XDG_RUNTIME_DIR`: moving it hides the Hyprland and PipeWire
  sockets. Only run one scratch instance at a time, so IPC cannot cross into
  another instance.
- Kill only the PIDs you started (record `$!`). Two agents killed each other's
  instances with `pkill -f`/`pgrep | head`.
- Disable `haseen.idle`, `haseen.lock`, `haseen.polkit`, `haseen.screensaver`
  and `haseen.nightlight` in scratch configs, or a smoke can lock, blank or
  tint the owner's session.
- Never remove or rewrite the owner's Omarchy/DMS plugin dirs (AGENTS.md).
  A backup of luna's set is at `~/Backups/luna/omarchy-plugins-20261004/`.
- Work in worktrees under `~/.cache/haseen-wt/<dir>` created from
  origin/main, never in a checkout that holds WIP, and always with absolute
  paths: relative paths in agent edits corrupted a checkout twice. Never
  `git reset/stash/checkout --/restore/clean` in a shared worktree.
- No `qs ipc`, panel opens, shell restarts or `hyprctl dispatch/eval` against
  the owner's live shell. A menu opened live grabbed the keyboard while the
  owner typed and launched an app. UI proofs go in a nest (`tools/nest-launch.sh`).
- A shell restart used to kill apps it had launched (they sat in
  `haseen-shell.service`'s cgroup; plan 074 fixed it for new launches). Apps
  started by an older shell still die on restart: close them first.
