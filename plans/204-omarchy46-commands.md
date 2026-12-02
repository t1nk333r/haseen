# Plan 204: Answer Omarchy 4.6's commands

## Status

- **Priority**: P1
- **Effort**: L
- **Risk**: MEDIUM (155 more names in `/usr/local/bin` shadow an installed
  Omarchy's `/usr/bin` copies. Omarchy's packaged code reaches two of them by
  name: every initramfs build asks `omarchy-hw-platform`, and fastfetch's
  About box asks `omarchy-branding-about-cpu`. Both answer as Omarchy's do.
  The boot-image names its pacman hooks reach through Omarchy's own scripts
  are refused, so those scripts stop before they rebuild anything. Every new
  answer has a test)
- **Depends on**: 093 and 102 (the command model this extends), 100 (affected
  tests), 108 (haseen's own agent accounts)
- **Category**: compat, CLI
- **Planned at**: 2026-12-01, in the Omarchy 4.6 batch (plans 203 onward)
- **State**: DONE 2026-12-01 (pull request; review and merge are the
  coordinator's, the live install on IO and luna is an owner step)

## Decision (owner)

The owner wrote "Omarchy 4.6" and read a survey of v4.6.0-rc2. Asked "Which
parts of Omarchy 4.6 should haseen take on?", the owner chose "Compatibility
(Recommended)", "Desktop features" and "Agents / local models". Not chosen:
"System tuning" (keeping things off swap, Btrfs mount options, shader caches,
ntsync, rtkit, boot not waiting on the network). Asked "Start now from rc2, or
wait for 4.6.0 final?", the owner chose "Start now on rc2 (Recommended)". For
agents, the owner sent a screenshot of 4.6's agents panel with "Maybe the
agents plugin".

Standing decisions kept: adopt every Omarchy command except Apple-hardware
ones (plan 093); a new built-in plugin or optional behaviour is off by default
unless the owner approved it on; no dock, no titlebars, no video or live
wallpapers, no theme intros, no blur; Omarchy's new apps (Folio, Omaview,
Plain, Omawrite, Fantasi, Flowtunes, Game Vibes, Chrome as default) do not
replace the owner's approved defaults (yazi, imv, mpv, papers, Helium).

This plan is the command half of "Compatibility (Recommended)". The package
safety (plan 203), the agents panel (plan 205) and local models (a later plan)
are other plans of the batch; the rows below leave room for them.

## Problem

`commands.tsv` held 540 rows (plan 102): Omarchy 4.0.6's 446, the 93 that
`v4.5.0-rc1` added and `omarchy-kernel`. Measured against `v4.6.0-rc2`
(c3bc97e5), with `comm` over the sorted `bin/` lists of `v4.5.0` (ac2690cd)
and `v4.6.0-rc2`:

1. **132 names are new in 4.6** and 18 of 4.5's are gone.
2. **26 names of `v4.5.0` final had no row either**: plan 102 counted from
   `v4.5.0-rc1`. Three of them (`omarchy-debug`, `omarchy-debug-idle`,
   `omarchy-upload-log`) are not in the `omarchy` package
   (`pkgbuilds/omarchy/PKGBUILD:149` in omacom/omarchy-pkgs 40bdaf84), as plan
   093 found; the other 23 ship and are still in 4.6. So 155 shipped names had
   no answer, and each one's `/usr/bin` copy ran whenever it was called.
3. **Omarchy's packaged code reaches some of them** (`git grep` over `etc/`,
   `default/systemd/`, `default/libalpm/`, `default/boot/` and the package
   scripts at `v4.6.0-rc2`):
   - `etc/fastfetch/config.jsonc:32,38` (omarchy-settings) runs
     `omarchy-branding-about-cpu name` and `... details` by name; haseen's
     copy comes first on `PATH`, so a refusal would print into fastfetch's box;
   - every other packaged caller uses an absolute `/usr/bin/` path:
     `default/libalpm/hooks/90-omarchy-boot-splash.hook:21`
     (`omarchy-update-boot-splash`), `91-omarchy-initcpio-rebuild.hook:12`
     (`omarchy-boot-sync-initcpio`), `default/boot/pacman/{60-mkinitcpio-remove,90-mkinitcpio-install,95-omarchy-boot-trial}.hook`
     (`omarchy-boot-rebuild`), the units `omarchy-boot-sync.service:8`,
     `omarchy-boot-confirm.service:11`, `omarchy-boot-notify.service:7`,
     `omarchy-high-memory.service:8`, `omarchy-powerprofiles-floor.service:6-7`,
     `omarchy-browser-prewarm.service:14`, the WirePlumber drop-ins
     (`omarchy-hw-wait-camera-access`, `omarchy-hw-wait-soundwire`), the sleep
     drop-ins (`omarchy-system-login-recover`), greetd's
     (`omarchy-system-wait-drm`) and `etc/sudoers.d/omarchy-theme-splash:8`.
     Those run Omarchy's own copies, but the copies call more names by name:
     `bin/omarchy-update-boot-splash:16-20` asks `omarchy-boot-backend` and
     runs `omarchy-boot-rebuild`, `bin/omarchy-boot-rebuild:159` asks
     `omarchy-boot-backend --managed`, `bin/omarchy-boot-sync-initcpio:76-83`
     reads its list, and `bin/omarchy-theme-set-splash-colors:150` does too.
     Whatever haseen answers there decides whether an Omarchy hook rebuilds a
     boot image behind haseen's back.
4. **The detector changed.** `bin/omarchy-hw-platform@v4.6.0-rc2:253-256`
   names a `qcom,` device tree `aarch64-qualcomm` only when the machine boots
   through UEFI; phones, handhelds and Chromebooks with Snapdragon chips are
   plain `aarch64`. `etc/mkinitcpio.conf.d/00-omarchy-hooks.conf:11` still
   runs whichever `omarchy-hw-platform` comes first, so haseen's must follow.
5. **4.6 callers pass new flags to commands haseen answers.** Diffing each
   changed command's `omarchy:args` header between `v4.5.0` and `v4.6.0-rc2`
   gives 45 changes; the ones a caller that runs on a haseen machine depends
   on are those inside the commands this plan runs through Omarchy's copy:
   - `bin/omarchy-dictation-hex:52` pastes with
     `omarchy-clipboard-paste-text --universal`, which haseen's port took as
     the text to type;
   - `bin/omarchy-agent-instructions:120` runs
     `omarchy-launch-editor --terminal`, which haseen's took as a file name;
   - `bin/omarchy-agent-account-add:139` and the agents panel send
     `omarchy-notification-send --sticky`, which haseen's took as the
     headline (first) or refused as an unknown option (later); `--transient`,
     from 4.5, was the same;
   - Omarchy 4.6's menu offers `omarchy-system firmware`
     (`default/omarchy/omarchy-menu.jsonc:47`), which haseen's answered with
     a usage error.

## Evidence

- Omarchy, cloned read-only with no blobs and never checked out:
  `v4.5.0` = ac2690cd, `v4.6.0-rc2` = c3bc97e5. Its packaging,
  omacom/omarchy-pkgs at 40bdaf84 (still pinned to `v4.5.0`). Every port and
  translation names its upstream file (`bin/<name>@v4.6.0-rc2`) in its header
  and was written from that file.
- The fixture `tests/fixtures/omarchy-4.6/bin.txt` (671 names) is the 674 of
  `bin/` at `v4.6.0-rc2` without the three debug helpers. `comm -13` of the
  older lists' union and it gives the 155; `comm -23` of `v4.5.0-rc1`'s list
  and it gives the 18 removed names. `tests/test-omarchy-commands.sh` asserts
  all of them.
- Verified in Omarchy's code: the callers in Problem 3 and their invocation
  (absolute or by name), the detector change, the four flag changes and what
  each does upstream (`o.universal_paste` at
  `bin/omarchy-clipboard-paste-text:75`, `--terminal` at
  `bin/omarchy-launch-editor:17-32`, the `omarchy-sticky` hint at
  `bin/omarchy-notification-send:223`), and every script ported, translated
  or passed through.
- Hex's licence: `pkgbuilds/hex-bin/PKGBUILD:16` (MIT; Anomaly's local
  dictation), which is why it is a backend here and Superwhisper is not.

## Design

### Inventory

`commands.tsv` now has 695 rows: 540 from plans 093 and 102 and the 155 names
above.

| Kind | Before | Added here | Now |
|---|---|---|---|
| shim | 80 | 3 | 83 |
| translate | 106 | 71 | 177 |
| port | 287 | 17 | 304 |
| refuse | 54 | 51 | 105 |
| inert | 9 | 11 | 20 |
| apple | 4 | 2 | 6 |
| total | 540 | 155 | 695 |

(Plan 102's table said 79 shims and 288 ports; plan 166 (4a908ed6) made
`omarchy-network-qr` a shim. The "before" column is `main` at eaa2718e.)

The counts are as this plan left them. Plan 212 later answered five monitor
rows (identity and layout as shims; persist, resolution and rotate as
translations), and the rows below show their kinds now.

`share/haseen/omarchy/bin/` holds 689 entries (every row but the six Apple
ones). The 18 names 4.6 removed keep their rows: 4.5 callers still exist.

### Faithful answers where Omarchy's own code asks

- `omarchy-hw-platform` takes 4.6's rule: a `qcom,` device tree is
  `aarch64-qualcomm` only with `/sys/firmware/efi` (through `HASEEN_SYSROOT`
  for an unprivileged caller), else `aarch64`. Omarchy also keeps the device
  tree's answer for a fixture that names no sysfs root; haseen's fixture root
  always has one, so that case does not arise. It still stands alone.
- `omarchy-branding-about-cpu` prints exactly what Omarchy's does (fastfetch's
  CPU name, core counts, top clock, split at 47 columns). It exits 0 where
  Omarchy's ends on a test that leaves 1 for an empty details row; fastfetch
  hides an empty row either way.
- The new predicates are ports, never inert or refused, since an inert
  predicate says "yes": `omarchy-hw-pci` (sysfs ids, never lspci),
  `omarchy-hw-razer`, `omarchy-region`, `-cn`, `-global` (Omarchy's
  `/etc/omarchy/region`, global without it), `omarchy-hibernation-encrypted`,
  `omarchy-theme-available`. `omarchy-hw-software-rendering` runs Omarchy's
  Python EGL probe where Omarchy is installed and otherwise exits 2, its own
  "cannot read the renderer"; a refusal would exit 1, "a GPU renders this".
- `omarchy-hw-facetimehd` and `omarchy-system-sleep-facetimehd` are the
  FaceTime HD camera of Intel Macs: Apple rows, recorded and not provided.

### Boot images (plan 203 owns the hooks)

`omarchy-boot-backend`, `-cmdline`, `-notify`, `-rebuild`, `-switch`, `-sync`,
`-sync-initcpio`, `omarchy-update-boot-splash` and `omarchy-theme-set-splash`,
`-colors` and `-icon` are refused. A refusal prints nothing on stdout and
exits 1, so:

- Omarchy's `omarchy-update-boot-splash` reads an empty backend, runs
  `omarchy-boot-rebuild`, which is refused, and fails under `set -e` without
  running mkinitcpio;
- Omarchy's `omarchy-boot-sync-initcpio` and `omarchy-boot-rebuild` read an
  empty `--managed` list and rebuild nothing;
- a pacman post-transaction hook that fails prints an error and does not undo
  the transaction.

Plan 203 neutralises the package's pacman hooks themselves; these rows are
safe without it. `tests/test-omarchy-46.sh` runs both callers' lines with
haseen first on `PATH`.

### Commands that run Omarchy's own copy

52 rows run Omarchy's installed copy through `omarchy_passthrough` (plan
102's helper) and refuse with the haseen way where Omarchy is not installed.
`lib.sh` gains `omarchy_passthrough_row`, which reads the row's note for
`--help`, so each of these scripts is the header and one call:

- plan 205 (the agents panel) takes these over, and their notes say so:
  `omarchy-agent-account-dispatch`, `-instructions`, `-integrate-herdr`,
  `-launcher`, `-logo`, `-look-app`, `-look-page`, `-look-plugin`,
  `-look-theme`, `-make`, `-pi-defaults`, `-resume`, `-skills-link` and 16 of
  the 18 `omarchy-agent-usage-*` collectors;
- a later plan for local models takes these, noted "local models":
  `omarchy-models`, `-launchers`, `-warmup`, `omarchy-agent-usage-local`,
  `-ollama`;
- hardware and control tools haseen has no answer for: `omarchy-bluetooth`,
  `omarchy-network-wifi`, `-ethernet`, `omarchy-audio-mv7plus`,
  `omarchy-camera*` (five), `omarchy-rollcall`, `omarchy-drive-automount`,
  `omarchy-launch-versions`, `omarchy-setup-git`;
- Game Vibes, Omarchy's own app (not a default here): `omarchy-games-vibes-*`.

`omarchy-agent-account-threshold` is the one `omarchy-agent-*` row refused
instead: haseen keeps its own accounts (plan 108), whose
`omarchy-agent-account-mode` already refuses automatic switching.

### Behaviour changes in older answers

- `omarchy-clipboard-paste-text --universal` presses SUPER + V's own keys:
  Ctrl+Shift+V when the focused window carries haseen's `terminal` tag
  (`default/hypr/windowrules.lua`), Ctrl+V elsewhere, the choice
  `default/hypr/binds.lua`'s universal paste makes. Omarchy's dispatches its
  own Lua function `o.universal_paste`, which haseen's Hyprland config does
  not define. As in 4.6, a `--history-index` with no index is a usage error
  and the text is passed after `--`.
- `omarchy-launch-editor --terminal` edits in the calling terminal; a GUI
  `$EDITOR` gives way to vi. 4.6 also falls back to vi in a session without a
  display; haseen's GUI editors keep their uwsm path there (the sandboxed
  tests have no display, and the rule is not one a 4.6 caller depends on).
- `omarchy-notification-send` accepts `--sticky` and `--transient` and drops
  them: they are hints to Omarchy's own daemon.
- `omarchy-system firmware` is refused with `systemctl reboot
  --firmware-setup`: haseen system has no such verb.

### New translations and ports

The inventory below lists each. The ones with a haseen interface:
`omarchy-battery-limit` (status, on = `set 80`, off, toggle; `once` needs
Omarchy's charger watch and is refused), `omarchy-install-ai-cli` and
`omarchy-remove-ai-cli` (Omarchy's agent-to-package table, through `haseen
install aur` and `remove_pkgs`), `omarchy-install-cli-{basecamp,hey}`,
`omarchy-install-gaming-tools` and `omarchy-remove-gaming-tools`, the Hex
dictation backend (`omarchy-dictation-hex` beside haseen's Voxtype adapter,
installed through `haseen install aur hex-bin`), `omarchy-network-captive-portal`
(haseen network portal, which never opens an address the network supplies, so
the URL argument is accepted and not opened), `omarchy-pkg-add-curated`
(`omarchy-pkg-add`, no polkit shortcut), `omarchy-launch-files{,-cwd}` (the
folder handler, yazi by default, through `omarchy-launch-nautilus{,-cwd}`),
the icon commands (Omarchy's "Original" set, every app's own icon, is what
haseen shows), `omarchy-theme-default` (`THEME_DEFAULT`), and the removers of
Amp, Antigravity and Moonlight, which ask before deleting data as plan 093's
removers do.

### Outside the brief's owned paths

The brief owns `commands.tsv`, `share/haseen/omarchy/bin/`, the detector and
its predicates, and `tests/test-omarchy-46.sh`. This plan also touches:

- `share/haseen/omarchy/lib.sh`: `omarchy_passthrough_row`, and the header's
  version list;
- `tests/test-omarchy-commands.sh` and `tests/fixtures/omarchy-4.6/`: the
  count checks and the 4.6 list;
- `tests/test-omarchy-45.sh`: its two Snapdragon fixtures boot through UEFI
  now (`mkdir -p "$ROOT/sys/firmware/efi"`), as the 4.6 detector requires;
- `docs/architecture.md` §5.4, `handoff.md`'s map row and `NOTICE.md`: the
  command total, the pass-through and boot rules, and the MIT row for the 4.6
  code adapted here.

Plan 205's brief owns `omarchy-agent*`. The rows here pass through and are
marked "plan 205" so that plan can replace them; a merge conflict there is
expected and goes to whichever plan lands second.

## Rejected options

- **Refusing every agent command until plan 205.** Omarchy users who use 4.6's
  agents panel would lose it under haseen; passing through keeps it working
  and the rows easy to change, as plan 102 did for accounts before plan 108.
- **Passing `omarchy-agent-account-threshold` through.** It writes Omarchy's
  account registry, which haseen does not read since plan 108.
- **Inert boot rows.** An inert `omarchy-boot-rebuild` exits 0, so Omarchy's
  splash hook would report a rebuild that never happened; an inert
  `omarchy-boot-backend` prints nothing and exits 0, which
  `omarchy-update-boot-splash` follows to the same refused rebuild anyway.
- **A faithful `omarchy-boot-backend`.** It would print `limine` on haseen's
  machines, and Omarchy's rebuild scripts would then rebuild Limine's images
  themselves.
- **Answering `none` from `omarchy-boot-backend`.** Omarchy's
  `omarchy-update-boot-splash` runs `mkinitcpio -P` on `none`.
- **Porting `omarchy-hw-software-rendering`.** 228 lines of Python driving
  EGL through ctypes on the compositor's DRM node, for a predicate only
  Omarchy's own session code reads.
- **Porting the camera relay, Bluetooth, Wi-Fi and Ethernet CLIs** (about
  4,000 lines). They control state through standard tools and keep none of
  Omarchy's; running Omarchy's copy serves the machines that have it.
- **Translating the monitor commands onto `haseen hardware monitor`.** They
  read and write Omarchy's `monitors.lua`; the refusals name the haseen
  command for each.
- **Shipping Omarchy's icon sets.** Omarchy ships them with the `omarchy`
  package; haseen's launcher shows each app's own icon.
- **`omarchy-launch-editor`'s vi fallback without a display.** No 4.6 caller
  needs it, and it would change what the existing ports and tests do.
- **Porting `omarchy-region-formats` and `omarchy-locale-session`.** They
  write `~/.config/uwsm/env.d`, which haseen seeds; haseen's language is plan
  109's.
- **Porting `omarchy-device-keyboard-toprow`.** It writes a modprobe drop-in
  and rebuilds the boot images.

## Inventory

The 155 rows added (`share/haseen/omarchy/commands.tsv`):

| Command | Kind | haseen | What it does here |
|---|---|---|---|
| `omarchy-agent-account-dispatch` | translate | own script | plan 205: runs Omarchy's own dispatcher writer when Omarchy is installed; its dispatchers call haseen's omarchy-agent-account-exec |
| `omarchy-agent-account-threshold` | refuse | `haseen agent account use` | Omarchy offers to switch accounts once one fills up; haseen's accounts switch only when told, as omarchy-agent-account-mode says. |
| `omarchy-agent-instructions` | translate | own script | plan 205: runs Omarchy's own instructions linker when Omarchy is installed |
| `omarchy-agent-integrate-herdr` | translate | own script | plan 205: runs Omarchy's own herdr agent integration when Omarchy is installed |
| `omarchy-agent-launcher` | translate | own script | plan 205: runs Omarchy's own agent launcher writer when Omarchy is installed |
| `omarchy-agent-logo` | translate | own script | plan 205: prints the path of Omarchy's agents-panel logo when Omarchy is installed |
| `omarchy-agent-look-app` | translate | own script | plan 205: runs Omarchy's own app screenshotter for agents when Omarchy is installed |
| `omarchy-agent-look-page` | translate | own script | plan 205: runs Omarchy's own page screenshotter for agents when Omarchy is installed |
| `omarchy-agent-look-plugin` | translate | own script | plan 205: runs Omarchy's own plugin screenshotter for agents when Omarchy is installed |
| `omarchy-agent-look-theme` | translate | own script | plan 205: runs Omarchy's own theme preview for agents when Omarchy is installed |
| `omarchy-agent-make` | translate | own script | plan 205: runs Omarchy's "Make something cool" when Omarchy is installed |
| `omarchy-agent-pi-defaults` | translate | own script | plan 205: runs Omarchy's own Pi defaults when Omarchy is installed |
| `omarchy-agent-resume` | translate | own script | plan 205: runs Omarchy's own session resume when Omarchy is installed |
| `omarchy-agent-skills-link` | translate | own script | plan 205: runs Omarchy's own skills linker when Omarchy is installed |
| `omarchy-agent-usage-agy` | translate | own script | plan 205: runs Omarchy's Antigravity usage collector when Omarchy is installed |
| `omarchy-agent-usage-copilot` | translate | own script | plan 205: runs Omarchy's GitHub Copilot usage collector when Omarchy is installed |
| `omarchy-agent-usage-cursor` | translate | own script | plan 205: runs Omarchy's Cursor usage collector when Omarchy is installed |
| `omarchy-agent-usage-deepseek` | translate | own script | plan 205: runs Omarchy's DeepSeek usage collector when Omarchy is installed |
| `omarchy-agent-usage-devin` | translate | own script | plan 205: runs Omarchy's Devin usage collector when Omarchy is installed |
| `omarchy-agent-usage-grokbot` | translate | own script | plan 205: runs Omarchy's Grok Bot usage collector when Omarchy is installed |
| `omarchy-agent-usage-hermes` | translate | own script | plan 205: runs Omarchy's Hermes Agent usage collector when Omarchy is installed |
| `omarchy-agent-usage-kimchi` | translate | own script | plan 205: runs Omarchy's Kimchi usage collector when Omarchy is installed |
| `omarchy-agent-usage-local` | translate | own script | local models: runs Omarchy's self-hosted model usage collector when Omarchy is installed |
| `omarchy-agent-usage-minimax` | translate | own script | plan 205: runs Omarchy's MiniMax usage collector when Omarchy is installed |
| `omarchy-agent-usage-muse` | translate | own script | plan 205: runs Omarchy's Muse usage collector when Omarchy is installed |
| `omarchy-agent-usage-ollama` | translate | own script | local models: runs Omarchy's Ollama Cloud usage collector when Omarchy is installed |
| `omarchy-agent-usage-opencode` | translate | own script | plan 205: runs Omarchy's OpenCode usage collector when Omarchy is installed |
| `omarchy-agent-usage-openrouter` | translate | own script | plan 205: runs Omarchy's OpenRouter usage collector when Omarchy is installed |
| `omarchy-agent-usage-qwen` | translate | own script | plan 205: runs Omarchy's Qwen Code usage collector when Omarchy is installed |
| `omarchy-agent-usage-synthetic` | translate | own script | plan 205: runs Omarchy's Synthetic usage collector when Omarchy is installed |
| `omarchy-agent-usage-vibe` | translate | own script | plan 205: runs Omarchy's Mistral Vibe usage collector when Omarchy is installed |
| `omarchy-agent-usage-zai` | translate | own script | plan 205: runs Omarchy's Z.ai usage collector when Omarchy is installed |
| `omarchy-apply-fingerprint-pam` | refuse | `haseen setup fingerprint` | It rewrites the sudo and polkit PAM stacks; haseen sets fingerprint sign-in up through its own command. |
| `omarchy-apply-gpu-memory` | refuse | none: haseen does not tune the kernel command line (System tuning was not adopted) | It adds a kernel parameter so an integrated GPU can map almost all of RAM, from the next boot. |
| `omarchy-apply-high-memory` | refuse | none: haseen does not tune memory limits (System tuning was not adopted) | It caps the graphical apps' memory from Omarchy's boot unit on machines with 64 GiB or more. |
| `omarchy-apply-pacman` | refuse | `haseen update (repositories: haseen layer apply chaotic / omarchy-repo)` | It rewrites pacman.conf and the mirrorlist for Omarchy's release channel and region, which haseen never replaces. |
| `omarchy-audio-mv7plus` | translate | own script | runs Omarchy's own Shure MV7+ microphone control when Omarchy is installed |
| `omarchy-battery-limit` | translate | `haseen-battery-limit` | status, on (80%), off and toggle through haseen battery limit; once is refused |
| `omarchy-bluetooth` | translate | own script | runs Omarchy's own Bluetooth control CLI when Omarchy is installed |
| `omarchy-boot-backend` | refuse | `haseen boot list (Limine's entries)` | It names the loader whose boot images Omarchy manages, so Omarchy's rebuilds act on it; haseen never lets Omarchy rebuild boot images (plan 203 owns the pacman hooks). |
| `omarchy-boot-cmdline` | refuse | none: haseen changes the kernel command line only through its own commands (haseen plymouth set, haseen hibernation setup) | It writes named groups of kernel parameters for Omarchy's boot images. |
| `omarchy-boot-notify` | refuse | `haseen boot list` | It reports Omarchy's boot-loader switch and snapshot boots, which haseen does not run. |
| `omarchy-boot-rebuild` | refuse | none: Limine's own mkinitcpio hook rebuilds the boot images | It rebuilds the boot images Omarchy manages; haseen never rebuilds boot images behind your back (plan 203 owns the pacman hooks). |
| `omarchy-boot-switch` | refuse | `haseen boot list (Limine stays the loader; haseen secureboot setup signs it)` | It moves the machine from Limine to systemd-boot; haseen never replaces the boot loader. |
| `omarchy-boot-sync` | refuse | none: Limine's own mkinitcpio hook keeps the boot entries current | It builds and publishes systemd-boot's images and snapshot entries; haseen never rebuilds boot images behind your back (plan 203 owns the pacman hooks). |
| `omarchy-boot-sync-initcpio` | refuse | none: Limine's own mkinitcpio hook rebuilds the boot images | It rebuilds the boot images when Omarchy's initramfs inputs change; haseen never rebuilds boot images behind your back (plan 203 owns the pacman hooks). |
| `omarchy-branding-about-cpu` | port | own script | prints the About box's CPU line, split in two when it is too long, as fastfetch's About config asks |
| `omarchy-camera` | translate | own script | runs Omarchy's own webcam image controls when Omarchy is installed |
| `omarchy-camera-guard` | translate | own script | runs Omarchy's own webcam relay guard when Omarchy is installed |
| `omarchy-camera-relay` | translate | own script | runs Omarchy's own userland webcam relay when Omarchy is installed |
| `omarchy-camera-relay-daemon` | translate | own script | runs Omarchy's own webcam relay daemon when Omarchy is installed |
| `omarchy-camera-tuning` | translate | own script | runs Omarchy's own webcam relay tuning when Omarchy is installed |
| `omarchy-cmd-editor-mimetypes` | refuse | `haseen setup default text` | It rewrites ~/.config/mimeapps.list to point text files at Omarchy's editor launcher. |
| `omarchy-default-browser-offer-chrome` | inert | — | it offers Google Chrome in place of Chromium, and haseen's default browser stays the one you chose |
| `omarchy-default-browser-switch-to-chrome` | refuse | `haseen setup default browser chrome` | It moves Omarchy's default browser from Chromium to Google Chrome; haseen sets the default browser itself. |
| `omarchy-dev-pack-chrome-extensions` | refuse | none: haseen ships no browser extensions of its own | It repacks Omarchy's bundled extensions for Omarchy's release. |
| `omarchy-device-gpu-hybrid` | shim | `haseen-hardware-hybrid-gpu toggle` | switches the hybrid GPU between integrated and hybrid (supergfxctl) |
| `omarchy-device-keyboard-toprow` | refuse | none: set fnmode of hid_apple or fnlock_default of asus_wmi in /etc/modprobe.d yourself | It writes a modprobe drop-in and rebuilds the boot images. |
| `omarchy-device-touchpad` | shim | `haseen-hardware-touchpad` | turns the touchpad on, off, or toggles it |
| `omarchy-device-touchscreen` | shim | `haseen-hardware-touchscreen` | turns the touchscreen on, off, or toggles it |
| `omarchy-dictation-hex` | port | own script | Hex's dictation adapter: hex dictation start, stop or toggle, pasting the transcript |
| `omarchy-drive-automount` | translate | own script | runs Omarchy's own removable-drive automounter when Omarchy is installed |
| `omarchy-drive-unlock` | refuse | none: udisksctl unlock --block-device DEVICE | It asks for the password through Omarchy's shell, which haseen does not run. |
| `omarchy-games-vibes-copy` | translate | own script | runs Omarchy's own Game Vibes copy when Omarchy is installed |
| `omarchy-games-vibes-install` | translate | own script | runs Omarchy's own Game Vibes installer when Omarchy is installed |
| `omarchy-games-vibes-launch` | translate | own script | opens Omarchy's Game Vibes Studio when Omarchy is installed |
| `omarchy-games-vibes-remove` | translate | own script | runs Omarchy's own Game Vibes removal when Omarchy is installed |
| `omarchy-games-vibes-update` | translate | own script | runs Omarchy's own Game Vibes update when Omarchy is installed |
| `omarchy-hibernation-encrypted` | port | own script | exit 0 when every disk swap a hibernation image can go to is encrypted |
| `omarchy-hw-facetimehd` | apple | — | true only with a FaceTime HD camera, found in Intel Macs |
| `omarchy-hw-pci` | port | own script | exit 0 when a PCI device of a vendor:device id (and class) is present |
| `omarchy-hw-razer` | port | own script | exit 0 on a Razer laptop |
| `omarchy-hw-software-rendering` | translate | own script | asks Omarchy's own renderer probe when Omarchy is installed; otherwise exit 2, cannot tell |
| `omarchy-hw-wait-camera-access` | inert | — | it waits at login for camera access for Omarchy's camera units, which haseen does not install |
| `omarchy-hw-wait-soundwire` | inert | — | it waits at login for SoundWire codecs for Omarchy's WirePlumber drop-in, which haseen does not install |
| `omarchy-hyprland-animations-off` | translate | own script | exit 0 when Hyprland's animations are off |
| `omarchy-hyprland-monitor-config-upgrade` | refuse | `haseen hardware monitor` | It rewrites your ~/.config/hypr/monitors.lua onto Omarchy's template. |
| `omarchy-hyprland-monitor-identity` | shim | `haseen-hardware-monitor identity` | plan 212: prints the physical monitor on a connector, as per-monitor workspaces name it, else the connector |
| `omarchy-hyprland-monitor-layout` | shim | `haseen-hardware-monitor layout` | plan 212: places monitors in one step and keeps each position for its physical monitor |
| `omarchy-hyprland-monitor-persist` | translate | own script | plan 212: keeps a monitor's settings for its physical monitor without applying them (haseen hardware monitor save) |
| `omarchy-hyprland-monitor-resolution` | translate | own script | plan 212: shows or sets a listed resolution (haseen hardware monitor set OUTPUT --mode) |
| `omarchy-hyprland-monitor-rotate` | translate | own script | plan 212: shows or sets a quarter turn (haseen hardware monitor set OUTPUT --transform) |
| `omarchy-hyprland-software-rendering` | inert | — | it turns off blur, shadows and animations for a session drawn on the CPU; haseen draws no blur |
| `omarchy-hyprland-window-tile` | port | own script | tiles a floating window, the active one by default |
| `omarchy-icons-current` | translate | own script | prints Original: haseen's launcher shows each app's own icon |
| `omarchy-icons-extras` | port | — | a predicate (Omarchy's menu shows "Extra Icons" `when` it exits 0): no git icon sets under haseen, so it exits 1 quietly |
| `omarchy-icons-install` | refuse | none: haseen's launcher shows each app's own icon | It installs one of Omarchy's launcher and dock icon sets from git. |
| `omarchy-icons-list` | translate | own script | prints Original, the only icon set: each app's own icon |
| `omarchy-icons-preview` | refuse | none: haseen's launcher shows each app's own icon | It draws a preview of one of Omarchy's icon sets. |
| `omarchy-icons-remove` | refuse | none: haseen's launcher shows each app's own icon | It removes one of Omarchy's icon sets. |
| `omarchy-icons-set` | translate | own script | original succeeds, since it is what haseen shows; any other set is refused |
| `omarchy-icons-switcher` | refuse | none: haseen's launcher shows each app's own icon | It opens Omarchy's icon set picker in Omarchy's shell. |
| `omarchy-icons-update` | inert | — | it pulls the icon sets cloned with git, and haseen has none |
| `omarchy-install-ai-cli` | translate | `haseen-install aur` | installs a coding agent's CLI (repositories first, the AUR last); --check and --package answer as Omarchy's |
| `omarchy-install-ai-herdr` | refuse | `haseen layer apply omarchy-repo (herdr, the terminal multiplexer)` | It downloads and runs Herdr's own installer script for its desktop app; herdr comes only from Omarchy's repository. |
| `omarchy-install-browser-extensions` | refuse | `haseen setup cairn` | It installs Omarchy's bundled extensions; haseen's browser is Helium with Cairn. |
| `omarchy-install-chromium-system-title-bar` | refuse | none: chrome://settings/appearance, Use system title bar and borders | It edits your Chromium profiles' Preferences files, which haseen never changes. |
| `omarchy-install-cli-basecamp` | translate | `haseen-install aur` | installs the Basecamp CLI (repositories first, the AUR last) and runs its setup |
| `omarchy-install-cli-hey` | translate | `haseen-install aur` | installs the HEY CLI (repositories first, the AUR last) and runs its setup |
| `omarchy-install-dictation-hex` | translate | `haseen-install aur` | installs Hex (repositories first, the AUR last) and makes it the dictation backend |
| `omarchy-install-gaming-tools` | translate | `haseen-install package` | installs MangoHud, Gamescope and GameMode, and adds you to the gamemode group |
| `omarchy-launch-browser-prewarm` | inert | — | it starts the browser hidden at login, and haseen keeps no hidden browser |
| `omarchy-launch-files` | translate | own script | opens your home folder in the folder handler, as omarchy-launch-nautilus |
| `omarchy-launch-files-cwd` | translate | own script | opens the focused terminal's folder in the folder handler, as omarchy-launch-nautilus-cwd |
| `omarchy-launch-manual` | refuse | `haseen keybinds (SUPER + F1) and haseen --help` | It opens Omarchy's online manual, which describes Omarchy rather than haseen. |
| `omarchy-launch-versions` | translate | own script | runs Omarchy's own launcher version list when Omarchy is installed |
| `omarchy-locale-session` | refuse | `haseen language` | It is Omarchy's library for generating locales and handing them to the session; haseen's language is its own. |
| `omarchy-menu-region-formats` | refuse | `haseen language` | It writes date and number formats into ~/.config/uwsm/env.d for Omarchy's region menu. |
| `omarchy-models` | port | own script | local models: runs the omarchy-local-ai engine with the same commands; use installs Podman and crun first (plan 206; plan 204 had it run Omarchy's own copy) |
| `omarchy-models-launchers` | translate | own script | local models: runs Omarchy's own local model launcher writer when Omarchy is installed |
| `omarchy-models-warmup` | port | own script | local models: starts a local model that is set up and waits while it loads (plan 206; plan 204 had it run Omarchy's own copy) |
| `omarchy-network-captive-portal` | translate | `haseen-network-portal` | opens a captive portal's sign-in page and re-checks until online |
| `omarchy-network-ethernet` | translate | own script | runs Omarchy's own wired network control CLI when Omarchy is installed |
| `omarchy-network-wifi` | translate | own script | runs Omarchy's own Wi-Fi control CLI when Omarchy is installed |
| `omarchy-pkg-add-curated` | translate | `haseen-install` | installs packages in haseen's order, as omarchy-pkg-add (no polkit shortcut) |
| `omarchy-powerprofiles-floor` | refuse | none: haseen sets no CPU frequency floor (System tuning was not adopted) | It holds a CPU frequency floor for logged-in users from Omarchy's root unit. |
| `omarchy-provision-next-boot` | refuse | none: haseen keeps no queue of Omarchy commands | It queues Omarchy commands for the next login and runs them, which haseen does not do. |
| `omarchy-realtime-repair` | refuse | `haseen install package rtkit` | It repairs realtime CPU budgets for Omarchy's audio tuning (System tuning was not adopted). |
| `omarchy-refresh-dock` | refuse | none: haseen has no dock; the launcher and the bar hold the apps | It resets Omarchy's dock, a shell element haseen does not have. |
| `omarchy-refresh-herdr-app` | refuse | none: haseen does not install the Herdr desktop app | It overwrites the Herdr desktop app's keys with Omarchy's. |
| `omarchy-region` | port | own script | prints the region Omarchy was installed for: cn, or global |
| `omarchy-region-cn` | port | own script | exit 0 when Omarchy was installed for mainland China |
| `omarchy-region-formats` | refuse | `haseen language` | It writes date and number formats into ~/.config/uwsm/env.d, a file haseen seeds. |
| `omarchy-region-global` | port | own script | exit 0 when Omarchy was installed for no region in particular |
| `omarchy-region-set` | refuse | none: haseen has one edition | It switches Omarchy's China or global edition, its mirrors and defaults. |
| `omarchy-remove-ai-amp` | port | own script | removes the Amp desktop app; asks before deleting its settings and caches |
| `omarchy-remove-ai-antigravity` | port | own script | removes the Antigravity desktop app; asks before deleting its settings and caches |
| `omarchy-remove-ai-cli` | translate | `haseen-remove` | removes a coding agent's CLI package; its sign-ins and settings stay |
| `omarchy-remove-dictation-hex` | translate | `haseen-remove` | removes Hex and forgets it as the dictation backend |
| `omarchy-remove-gaming-moonlight` | port | own script | removes Moonlight; asks before deleting its paired hosts and settings |
| `omarchy-remove-gaming-tools` | translate | `haseen-remove` | removes MangoHud, Gamescope and GameMode |
| `omarchy-restart-browser` | inert | — | it restarts the browser kept running hidden, and haseen keeps none |
| `omarchy-rollcall` | translate | own script | runs Omarchy's own hardware rollcall when Omarchy is installed |
| `omarchy-setup-git` | translate | own script | runs Omarchy's own git and GitHub setup when Omarchy is installed |
| `omarchy-setup-hostname` | port | own script | renames this computer with hostnamectl, as root |
| `omarchy-setup-security-fingerprint-enroll` | refuse | `haseen setup fingerprint` | It is the event backend of Omarchy's fingerprint panel, which haseen does not run. |
| `omarchy-setup-security-passwordless-login` | refuse | `haseen setup greeter` | It turns on password-free boot and wake through Omarchy's login screen. |
| `omarchy-system-login` | refuse | `haseen setup greeter` | It sets who Omarchy's login screen signs in; haseen logs in with its own greeter. |
| `omarchy-system-login-recover` | refuse | `haseen setup greeter` | It restarts Omarchy's login screen after sleep. |
| `omarchy-system-sleep-facetimehd` | apple | — | unloads the FaceTime HD camera driver of an Intel Mac for hibernation |
| `omarchy-system-wait-drm` | inert | — | it waits for the display device before Omarchy's login screen starts |
| `omarchy-theme-available` | port | own script | exit 0 when a theme Omarchy ships is offered on this computer |
| `omarchy-theme-bg-generate` | refuse | `haseen theme generate` | It draws a background with Omarchy's mark into a theme's folder. |
| `omarchy-theme-default` | translate | own script | prints the theme a new haseen user starts on |
| `omarchy-theme-icon-palette` | refuse | none: haseen's launcher shows each app's own icon | It derives icon colors for Omarchy's icon sets from a theme. |
| `omarchy-theme-set-herdr-app` | inert | — | it themes the Herdr desktop app, which haseen does not install |
| `omarchy-theme-set-icons` | inert | — | it recolors Omarchy's icon set; haseen shows each app's own icon |
| `omarchy-theme-set-keyboard-razer` | port | own script | sets a Razer laptop keyboard's color from the theme's keyboard.rgb |
| `omarchy-theme-set-qt` | inert | — | it writes the icon theme into qtengine's config; haseen leaves that file to you |
| `omarchy-theme-set-splash` | refuse | `haseen plymouth set` | It recolors Omarchy's boot splash and rebuilds the boot images (plan 203 owns the pacman hooks). |
| `omarchy-theme-set-splash-colors` | refuse | `haseen plymouth set` | It writes Omarchy's boot splash colors as root and rebuilds the boot images (plan 203 owns the pacman hooks). |
| `omarchy-theme-set-splash-icon` | refuse | `haseen plymouth set` | It draws Omarchy's shutdown icon for its boot splash. |
| `omarchy-tray-context-menu` | refuse | none: right-click the item in haseen's tray | It opens a tray item's menu through Omarchy's shell. |
| `omarchy-update-boot-splash` | refuse | `haseen plymouth set` | It rebuilds the boot images with Omarchy's splash; haseen never rebuilds boot images behind your back (plan 203 owns the pacman hooks). |
| `omarchy-update-qualcomm-device-trees` | refuse | `haseen boot list (Limine's entries)` | It installs Snapdragon device trees into the boot images; haseen never edits Limine's configuration. |

The five rows changed (Omarchy 4.6's callers pass new flags): `omarchy-hw-platform`
(Snapdragon needs UEFI), `omarchy-clipboard-paste-text` (`--universal`),
`omarchy-launch-editor` (`--terminal`), `omarchy-notification-send`
(`--sticky`, `--transient`) and `omarchy-system` (`firmware` refused). Their
kinds stay.

## Tests

Run with the batch's hermetic wrapper on 2026-12-01, base `origin/main` at
eaa2718e:

| Run | Result |
|---|---|
| `tests/run.sh --affected origin/main` (28 test files) | 4837/4839; the two failures are below |
| `tests/test-omarchy-46.sh` (new) | 133/133 |
| `tests/test-omarchy-commands.sh` | 195/195 |
| `tests/test-omarchy-45.sh` (Snapdragon fixtures boot through UEFI) | 279/279 |
| `tests/test-wooting.sh` under a short bind mount (`bwrap --bind <worktree> /tmp/s204`) | 298/298 |
| `tests/test-agent-accounts.sh` on `main` (eaa2718e), in a detached worktree | 357/358, the same failure |
| `tools/affected-tests.sh --check` | 3038 files, 182 tests, 2014 covers globs: every file covered |
| `tools/lint.sh` (shellcheck 0.11) | lint OK |
| `tools/check-docs.sh` | check-docs OK |

The two failures of the affected run are not this change's:
`tests/test-wooting.sh` aborts from the worktree's long path because its Unix
socket path passes 108 bytes ("no daemon socket at .../ipc.sock"), and passes
from the short bind mount; `tests/test-agent-accounts.sh` "and says where a
plain CLI follows it" reads the laptop's own mise config, which wraps `claude`
(the message says "every mise shim"), and fails the same way on `main`.

Two first-run failures were this change's and are fixed: test-omarchy-commands'
list of Apple rows lacked the two FaceTime HD rows, and lint's fixture check
asked `tests/test-omarchy-46.sh` to cover the 4.0.6 and 4.5 lists it reads.

- `tests/test-omarchy-commands.sh` pins the 695-name union to the four
  fixture lists, the 671 and 155 counts, the 18 removed rows, the six Apple
  rows, the sourced scripts (now with `omarchy-locale-session`), and that this
  plan's inventory lists every 4.6 name with its kind; its generic checks
  cover every new refusal (says why and the haseen way, exits 1), no-op (says
  so, exits 0) and `--help`.
- `tests/test-omarchy-46.sh` runs each new answer against fixture roots,
  recorders of haseen's commands and fake Omarchy copies: the detector with
  and without UEFI; the PCI, Razer, region, hibernation-encryption and
  renderer predicates; fastfetch's two CPU rows through `PATH`; all 52
  pass-throughs without Omarchy (refused, with the plan 205 and local-model
  notes) and with it (arguments and `--` untouched, `--dry-run` runs nothing,
  haseen's own link never taken for Omarchy's); every boot row refused, and
  Omarchy's splash and initcpio callers stopping without mkinitcpio; the Hex
  adapter pasting with `--universal`, `--terminal`, `--sticky`/`--transient`
  and `firmware`; and every translation and port above, dry and, for the
  removers' `--yes`/`--purge` and the Razer write, for real in the sandbox.

## Owner steps

1. After merging, install haseen on IO and luna as usual (`./install.sh`
   relinks `/usr/local/bin`; a new link appears only where no other file holds
   the name).
2. On a machine with Omarchy, check that fastfetch's About box still shows the
   CPU: `fastfetch` (it runs haseen's `omarchy-branding-about-cpu`).
3. On a machine with Omarchy 4.6, check that `sudo mkinitcpio -P` still
   builds: `sudo env -i PATH=/usr/local/bin:/usr/bin omarchy-hw-platform`
   must print `x86`.

## Not done

- Behaviour changes no 4.6 caller on a haseen machine depends on: the
  `omarchy:args` diff also adds `--dir` to `omarchy-launch-terminal`,
  `--title` to `omarchy-launch-tui`, a `-- <command>` form to
  `omarchy-launch-or-focus`, `--monitor` to `omarchy-hyprland-monitor-scaling`,
  explicit layouts to `omarchy-hyprland-workspace-layout-toggle`, `list` and
  `boot` to `omarchy-snapshot`, `--folders` to `omarchy-theme-list`, and new
  choices to `omarchy-default-{browser,editor,agent}` and `omarchy-dns`. Their
  4.6 callers are Omarchy's menus, shell and its own scripts, which haseen
  answers itself; a later re-sync can take them.
- The agents panel (plan 205) and local models (a later plan) replace the
  pass-through rows marked for them.
- `omarchy-launch-editor`'s vi fallback in a session without a display.

## Review

Claude Sonnet 5.5 approved the first head of pull request #164 with one
low-priority should-fix, now made: `omarchy-icons-extras` was `inert`
(exit 0), but upstream it is also a predicate that exits 1 when no git icon
set exists (`bin/omarchy-icons-extras@v4.6.0-rc2`), and
`default/omarchy/omarchy-menu.jsonc@v4.6.0-rc2:505` shows "Extra Icons"
`when` it succeeds. It is now a port that lists nothing and exits 1
(`tests/test-omarchy-46.sh`, "no git icon sets: the predicate fails"); the
kind table above counts it as a port.
