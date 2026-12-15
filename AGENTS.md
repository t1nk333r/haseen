# haseen — agent guide

Read `handoff.md` first, then `docs/architecture.md`, which is the contract
between parts. The engineering record is `plans/`, indexed by
`plans/README.md`.

## Ground rules

- **Dry-run contract.** Every state change goes through the helpers in
  `share/haseen/lib/common.sh`, and every mutating command takes `--dry-run`.
  `sudo` appears nowhere else. Check with
  `grep -rn 'sudo ' bin share | grep -v common.sh`.
- **Read system state through `sysroot_path`.** Tests run against fixture trees
  in `tests/fixtures/`, never against the live machine.
- **Never edit the user's files after seeding them.** Behavior that haseen owns
  lives in `share/haseen/default/`, and user files include it. Two exceptions:
  - (owner, 2026-10-08; confirmed 2026-10-13, plan 038) `haseen seed user`
    appends one include line for `share/haseen/default/shell/init.sh` to an
    existing `~/.bashrc` (and `~/.zshrc`), once.
  - (owner, 2026-12-12, "Run it everywhere", plan 285) where the strata
    package is installed, the portal seed and a migration run Strata's own
    `strata --install-portal` once, which adds `strata;` to the FileChooser
    line of the user's portal configuration and keeps a record for
    `strata --uninstall-portal` (`share/haseen/lib/strata.sh`). It does not
    run again over an answer Strata already has.
- **Never remove the owner's plugins.** `~/.config/omarchy/plugins/` and
  `~/.config/DankMaterialShell/plugins/` are read-only sources. No command,
  layer, migration or cleanup may delete, move or rewrite anything in them.
  haseen writes plugins only under `~/.config/haseen/plugins/`, and
  `tests/test-core.sh` checks this. A full copy of the owner's set from the
  machine luna is kept at `~/Backups/luna/omarchy-plugins-20261004/`.
- **The AUR is the last resort.** Package sources are tried in this order:
  official/CachyOS repos, then Chaotic-AUR, then Omarchy's `[omarchy]` repo,
  then the AUR. Never call paru/yay directly to install anything: use
  `pkg_install` for repo packages and `pkg_install_aur` for everything else,
  which applies the order. Prefer a repo, Chaotic-AUR or `[omarchy]` package
  over an AUR one when choosing a dependency. herdr and `xdg-terminal-exec`
  (`omarchy:` manifest entries, catalog `"source": "omarchy"`) come only
  from `[omarchy]` (owner, 2026-10-08; herdr's AUR build is AGPL-3.0). Never add `omarchy` or `omarchy-settings`
  (`PKG_DENY`), as a target or as a dependency: `pkg_guard_closure` prints the
  closure of every pacman install that would bring them in, asks, and refuses
  under `--yes`. One exception (owner, 2026-10-05; confirmed 2026-10-08 and
  2026-10-13, plan 037): for the catalog's `flea` entry
  (`"pullsOmarchy": true`) `--yes` may accept them. No other entry may set
  `pullsOmarchy`.
- **License: MIT.** You may adapt Omarchy and DMS code (MIT): keep the upstream
  notice in the file header and add a row to `NOTICE.md`. end-4 and caelestia
  are GPL-3.0 and are reference only. Never paste their code.
- **Resource rules** are in `docs/architecture.md` §6. No polling under 2 s, no
  blur (one exception, owner, 2026-12-06, plan 221: the lock shows a
  pre-rendered blurred image of the wallpaper; no live blur), panels load lazily.
- **No visual clutter.** A new on-screen element needs a reason in its plan.
  Default to a panel opened on demand, not something always visible.
- **Never ship optional plugins by default.** The owner approves the default
  set plugin by plugin; anything else ships off or not at all.
  - Approved on by default (owner, 2026-10-07):
    - bar: logo (owner, 2026-10-07, plan 070), workspaces, clock, tray, audio, network, battery, bluetooth,
      privacy, idle, pager, media, prayers, sysusage, weather, gestures;
    - services: lock, idle, osd, polkit, screensaver, nightlight, clipboard,
      keybinds, battery (low-battery warnings; owner, 2026-10-07, plan 075;
      `criticalAction` stays `none`), background (the wallpaper transition,
      haseen.background's service, `transition: auto`; owner, 2026-11-12,
      plan 161), stage (the Stage Manager edge; owner,
      2026-11-12, plan 163; no key bound);
    - also: calculator, indicators, calendar, emoji, ai, agents and the pickers;
    - also: the update notice, `haseen-update-notify.timer` (every four hours,
      one notification per new set of haseen or package updates; its Update
      button runs `haseen update`; owner, 2026-11-21, "One notification",
      plan 183);
    - also: the launcher's agent accounts, no prefix: type `account` (owner,
      2026-10-26, plan 132);
    - also: the launcher's SSH hosts, haseen.ssh: type `/ssh` (owner,
      2026-12-16, "This week" lane, plan 301);
    - also: the Your computer panel, haseen.computer (owner, 2026-11-12,
      plan 162), and its service, which keeps the panel's 90 s history in
      the background (owner, 2026-11-13, plan 165);
    - also: the recent captures panel, haseen.captures (owner,
      2026-12-14, plan 293), opened on demand;
    - also: the game profile (owner, 2026-12-16, "This week" lane,
      plan 298): `haseen context game` sets `misc.vrr = 3` and
      `cursor.no_break_fs_vrr = 2` live, the performance power profile and,
      where scx_loader runs a scheduler, its Gaming mode, and restores each
      recorded value on leaving; haseen.indicators' service (a default
      service) enters game when a `steam_app_*` or `gamescope` window opens
      and leaves when the last closes (`gameClasses`, `haseen context
      auto-game off`); a manual `haseen context game off` during a game
      stays off until another game starts. Tearing is not approved:
      `allow_tearing` stays as it is;
    - also: Reboot into… in the session panel and the menu's System
      (`haseen boot into`: firmware setup, EFI entries, the boot loader's
      one-shot entries, for the next boot only; owner, 2026-12-16,
      "This week" lane, plan 302);
    - the desktop itself, never optional: launcher, menu, notifications,
      session, background.
  - Installed with the shell layer (owner, 2026-10-07, plan 073): the Helium
    browser (`helium-browser-bin`) and its Cairn extension, downloaded from
    Cairn's releases (AGPL-3.0, never vendored). Zen joins it from Flathub
    (`app.zen_browser.zen`), and Zen opens web links, Helium where Zen is
    missing (owner, 2026-12-08, plan 248); the shell layer requires the
    flatpak layer for it.
  - Installed with the desktop layer (owner, 2026-12-08, plan 248): Claude
    Code (`claude-code`, Chaotic-AUR; skipped where a `claude` of the user's
    own is on PATH) and T3 Code (`t3code-bin`, `[omarchy]` only). Claude is
    the default agent when the user has none; a default they chose stays.
  - Installed with the desktop layer (owner, 2026-12-14, plan 292): Omacut
    (`omacut`, `[omarchy]` only), for the saved screen recording's Trim button.
  - Installed with the desktop layer: the default file handlers `yazi`,
    `imv`, `mpv`, `papers` and `xdg-terminal-exec` (owner, 2026-10-08;
    confirmed 2026-10-13, plan 037), and the capture tools `omasnap` (from
    `[omarchy]` only) and `tesseract-data-ara` (owner, 2026-10-08, plan 041;
    Omasnap replaced Tensaku, owner 2026-10-21, plan 107; Tensaku had
    replaced `satty`, owner 2026-10-14). Where the owner's fork `laqta` is
    installed, haseen's screenshots use it instead and the desktop layer
    does not install `omasnap` (owner, 2026-11-29, plan 202); haseen never
    installs laqta (no package source yet) and never removes Omasnap.
  - Installed with the desktop layer (owner, 2026-12-12, plan 283): the GUI
    file manager `nautilus` and its Quick Look previewer `sushi` (select a
    file, press Space), with a migration for existing machines. Nautilus is
    not the folder handler; Strata is (plan 285).
  - Installed with the desktop layer (owner, 2026-12-12, "Install + key",
    plan 285): the GUI file manager Strata (`strata`, `[omarchy]` only, MIT;
    it needs no omarchy package). SUPER + SHIFT + F opens it through
    `omarchy-launch-files`, which opens the folder handler where Strata is
    missing. A migration installs it on machines that already had the
    desktop layer. Strata is also the default folder handler (owner,
    2026-12-12, "make strata the default folder handler too"): the vendor
    `mimeapps.list` names it first and `haseen-yazi.desktop` after it, for a
    machine without Strata. Strata is also the system file chooser (owner,
    2026-12-12, "make strata the system file picker too"), through Strata's
    own installer (see the exception to the seeding rule above).
  - Screen sharing asks with a previewing picker (owner, 2026-12-09,
    plan 255): the desktop layer installs `hyprland-preview-share-picker`
    (`[omarchy]` only), and `haseen seed user` seeds `~/.config/hypr/xdph.conf`
    once with `allow_token_by_default = true` and `haseen-share-picker`, which
    falls back to xdph's own picker where the preview one is missing.
  - Default packages (owner, 2026-10-08; confirmed 2026-10-13): `zoxide`,
    `eza`, `bat` (plan 038) and `tmux` (plan 044) with the base layer, and the
    `herdr` multiplexer with the desktop layer (plan 044). Without the
    `omarchy-repo` layer the desktop layer skips herdr and `xdg-terminal-exec`
    with a warning.
  - mpv's seeded `~/.config/mpv/mpv.conf` (the folder as a playlist,
    `keep-open`, resume on quit) and the shell function `y` (yazi; the shell
    ends where yazi did) (owner, 2026-12-09, plan 254).
  - Automatic hardware quirk `mt7927` (owner, 2026-12-09, plan 259): on a
    machine with a MediaTek MT7927 Wi-Fi card (PCI 14c3:7927), `haseen hw
    apply` installs the headers for every installed kernel and
    `mediatek-mt7927-dkms` (AUR as the last resort), as waydots did; a held
    (IgnorePkg) kernel's headers are left to the owner.
  - Default keybinds (owner, 2026-10-08, plan 043): the owner's waydots layout
    in `share/haseen/default/hypr/binds.lua` is everyone's default (SUPER + F1
    sheet, ALT + V clipboard, vim focus and move, a silent SUPER + SHIFT + n,
    the HYPER snap layer); Omarchy's arrows and SUPER + W stay bound. Omarchy
    4.5's keys join them (owner, 2026-10-21, "New binds" and "Quake console",
    plan 105): SUPER + GRAVE console, SUPER + CTRL + ALT + F full-screen
    desktop, SUPER + CTRL + ALT + C screenshot, SUPER + SHIFT + CTRL + arrows
    window to monitor. ALT + SHIFT + PRINT pauses or resumes a screen
    recording (owner, 2026-12-14, plan 291), SUPER + ALT + PRINT opens
    the recent captures panel (plan 293), and CTRL + ALT + PRINT saves the
    instant replay (plan 294). Per-monitor workspaces on SUPER + 1..0 are off until
    `haseen toggle monitor-workspaces on` (plan 105). PRINT opens
    haseen.capture's toolbar while that plugin is on, and is Omasnap's (or
    laqta's, plan 202) screenshot otherwise (owner, 2026-11-02, "bind the printscreen button",
    plan 154). SUPER + SHIFT + D opens the Your computer panel (owner,
    2026-11-12, plan 162). SUPER + SHIFT + F opens Strata, Omarchy's file manager key
    (owner, 2026-12-12, plan 285). SUPER + SHIFT + CTRL + A opens the default agent (owner, 2026-12-01, plan 205),
    the one starred in the agents panel, as Omarchy 4.6 binds it. Omarchy 4.6's notification keys
    (owner, 2026-12-08, plan 244): SUPER + comma opens the newest notification, SUPER + SHIFT + comma
    dismisses the shown ones and keeps Recent, SUPER + ALT + comma dismisses the newest,
    SUPER + SHIFT + ALT + comma shows the last few again, and SUPER + CTRL + ALT + comma toggles Do
    Not Disturb; SUPER + CTRL + comma stays haseen's Do Not Disturb (Omarchy's keyboard mode there
    is not bound).
  - haseen.clipboard's preview pane is on by default (owner, 2026-10-08,
    plan 042): it shows only while the clipboard panel is open.
  - `haseen toggle replay` (owner, 2026-12-14, plan 294): instant replay
    keeps the last 60 s of the screen in memory while plugged in; off until
    turned on, paused on battery and during a screen recording, a ring on
    the privacy dot while it runs.
  - `haseen toggle automount` (owner, 2026-12-09, "Yes, as a follow-up",
    plan 261): udiskie automounts removable drives under /run/media; off
    until turned on, installs udiskie only then.
  - Notifications held while the screen is shared or recorded (owner,
    2026-12-16, "This week" lane, plan 300): on by default in haseen.pager
    and haseen.notifications (`holdWhileSharing`); the DND bell names the
    reason, and the `dnd` flag is never written by the hold.
  - A new built-in plugin is off until the owner adds it to this list.
  - Third-party plugins (Omarchy, DMS, any other) are never bundled and never
    added to haseen's defaults. The owner installs them with
    `haseen plugin install`, and installing does not enable them.
  - Adopted as first-party plugins, off by default (owner, 2026-10-20). The
    owner's forks and the third-party ports are an exception to the rule
    above for these plugins only, and keep their MIT notices (`NOTICE.md`):
    - plan 095, the owner's plugins: haseen.active-window, haseen.power,
      haseen.updates, haseen.nook;
    - plan 096, the owner's tools and forks: haseen.typist, haseen.settings,
      haseen.browser-picker, haseen.vpn;
    - plan 097, the owner's forks: haseen.todoist, haseen.omarr;
    - plan 098, third-party ports: haseen.monitor-settings, haseen.omaconnect,
      haseen.syncthing.
    - plan 099, the owner's plugin (owner, 2026-10-21): haseen.wooting,
      with its vendored Rust daemon wootingd.

## Gates (run both before every commit)

```sh
tools/lint.sh             # bash -n, shellcheck -x --severity=warning, luac -p, jq, qmllint, coverage
tests/run.sh --affected   # hermetic; stub PATH; fixtures; the tests your change affects
tools/check-docs.sh
tools/secrets.sh          # before every push: gitleaks (history) + privacy patterns
```

**Test the affected code, not the whole suite.** The local gate is
`tests/run.sh --affected`; while iterating, run the one file you are changing
(`tests/run.sh tests/test-<name>.sh`). Do not run every test to check one
change, and do not wait for the full suite before a commit. CI runs the
affected selection too, on pull requests and on every push to `main` (owner,
2026-11-17, plan 176); the full suite runs only when someone starts the
workflow by hand or a change touches a global path. If a change touches shared infrastructure (`share/haseen/lib/`,
`tests/lib.sh`, the install flow), say so and let the affected selection widen
— do not fall back to the whole suite by hand.

`tests/run.sh --affected [BASE]` runs only the test files whose
`# haseen:covers` globs match a path changed since the merge base with BASE
(default origin/main), staged, unstaged and untracked files included;
`tools/affected-tests.sh` prints why each path selects what it does. Pull
requests run the same selection in CI, and every push to `main` runs the
selection for that push's own changes. `tests/run.sh` with no arguments still
runs every test, as does a manual run of the `ci` workflow. A
new test declares what it exercises in its leading comments, and lint fails on
a file no test covers that is neither global nor exempt (plan 100).

VAPT suites create unique scratch sysroots under `${TMPDIR:-/tmp}` and remove
them on exit. Their real ancestry/ownership checks remain enabled: putting
mutable fixture state inside the checkout is unsafe when a CI mount prefix
belongs to another account. Set `TMPDIR` to a sufficiently large, safely owned
real-filesystem directory if `/tmp` is a capacity-limited tmpfs.

`main` on GitHub is protected:
- The CI checks `lint`, `test`, `docs` and `secrets` must pass on an up-to-date branch.
- History stays linear: no force pushes and no deletion.
- Admins are included.

Direct pushes to `main` are rejected. Every change lands through a pull request:

```sh
git switch -c <topic> && git push -u origin <topic>
gh pr create --fill && gh pr merge --squash --auto --delete-branch
```

The repository is public. Never commit:
- the owner's location, hostnames' addresses or tailnet IPs;
- tokens, keys or anything under `~/.config` copied from a live machine.

Plugin defaults use public, city-level values only.

shellcheck is not installed on the author's laptop. Use
`SHELLCHECK=/path/to/shellcheck tools/lint.sh` with the static release binary.

## Style

- Spelling: American English everywhere, in code, strings, docs, plans and
  commits (color, behavior, center, catalog, license, gray, canceled, labeled,
  -ize) (owner, 2026-12-11, plan 281). Keep another program's own names as
  they are: Limine's `interface_*_colour` keys, tmux's `clock-mode-colour` and
  `cursor-colour`, the `/var/lib/haseen/boot-menu/colours` record, the
  `Yaru-grey` icon theme, catppuccin's `flavour`, emoji keywords, and
  verbatim quotes of the owner or upstream.
- Bash: `set -Eeuo pipefail`, 4-space indent, functions `snake_case`. Comments
  say *why*.
- Commands: `bin/haseen-<group>-<verb>` with `# haseen:summary` / `# haseen:args`
  headers and `--help`.
- QML: one component per file. Singletons go in `qs.Haseen`. Theme tokens come
  only from `Theme`, never hex literals in widgets.
- Commits: `scope: lowercase imperative` (e.g. `secureboot: refuse enrollment outside setup mode`).
- Plans: `plans/NNN-slug.md` with a Status block. Add a row to `plans/README.md`
  in the same commit. Every claim cites evidence (a file:line, a command output,
  a commit). Record rejected options.

## Extending the desktop (plugins)

`haseen plugin new <id> --kind bar-widget` scaffolds a plugin in
`~/.config/haseen/plugins/<id>/`. `haseen plugin validate <id>` checks it
against `share/haseen/shell/plugin.schema.json`. The end-user skill in
`share/haseen/agents/skills/haseen/` explains the rest.
