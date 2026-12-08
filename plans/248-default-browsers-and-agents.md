# Plan 248: Zen and Helium by default, with Claude Code and T3 Code

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. Three packages and one Flatpak join the default install;
  the flatpak layer becomes a default; the vendor link handler changes from
  Helium to Zen with Helium as its fallback. Nothing a user chose is
  rewritten.
- **Depends on**: 017 070 073 205
- **Category**: shell, desktop, agents
- **Planned at**: 2026-12-08, owner request: "Zen and Helium will be the
  default as well as T3 code and claude code"
- **State**: DONE 2026-12-08 (branch `defaults-zen-helium-agents`)

## Decisions (owner, 2026-12-08)

Asked which browser opens links, and where each comes from, the owner
answered "zen and both flatpaks", then, told that Helium has no Flathub app,
"Zen as a flatpak". Asked whether Claude should also become the default agent
when none is set: "Yes, Claude by default".

## What changes

- **Zen, from Flathub, in the shell layer.**
  `share/haseen/layers/shell/layer.sh` installs `app.zen_browser.zen` with
  `flatpak_install_app` (`lib/catalog.sh`), the same id the catalogue's `zen`
  entry uses (`share/haseen/default/catalog.json:20`). A Zen already present,
  as a Flatpak or as `zen-browser-bin`/`zen-browser`, counts, and a re-apply
  installs nothing. A failed download warns, as Cairn's does, and the layer
  still applies. `layer_status` reports Zen; `layer_remove` keeps it.
- **The shell layer requires the flatpak layer**, so the installer's default
  set is now `base chaotic omarchy-repo desktop theme flatpak shell`
  (`install.sh` `DEFAULT_LAYERS`). Listing flatpak there keeps the picker
  honest: as an optional, unticked layer it would still be applied through
  the requirement.
- **Zen opens links, Helium where Zen is missing.**
  `share/haseen/default/applications/mimeapps.list` lists
  `app.zen_browser.zen.desktop;zen.desktop;helium.desktop;` for
  `x-scheme-handler/http` and `https`. `zen.desktop` is the native Zen's id
  (`pacman -Ql zen-browser-bin`: `/usr/share/applications/zen.desktop`):
  where the user installed it, the shell layer skips the Flatpak, and links
  must still reach it rather than fall through to Helium. Both readers take the first installed entry of such a list:
  xdg-mime's `check_mimeapps_list` ("$result could be a ; separated list of
  .desktop files / use the first on the system", `/usr/bin/xdg-mime`) and
  GIO. Checked with `gio mime x-scheme-handler/http` against a scratch
  `XDG_DATA_DIRS`: `helium.desktop` with only Helium installed,
  `app.zen_browser.zen.desktop` with both. The Flatpak's desktop entry is
  found through the export directory flatpak's user-environment generator
  adds to `XDG_DATA_DIRS` (plan 017).
- **Claude Code and T3 Code in the desktop layer.**
  `share/haseen/layers/desktop/packages.txt` gains `aur:claude-code`
  (`pacman -Si claude-code`: chaotic-aur 2.1.339-1) and `omarchy:t3code-bin`
  (`pacman -Si t3code-bin`: omarchy 0.1.15-1; not in Chaotic-AUR). T3 Code
  follows herdr's rule: only from `[omarchy]`, skipped with the existing
  warning without the omarchy-repo layer.
- **A claude of the user's own is not doubled.** The desktop layer's
  `layer_skip_package` hook (plan 202) also skips `claude-code` when `claude`
  is on PATH and not from that package: the vendor's installer keeps its copy
  updated, and a second `claude` in `/usr/bin` would only shadow or be
  shadowed by it.
- **Claude is the default agent when none is set.** `desktop_default_agent`
  runs `haseen setup default agent claude` only when `agents_default`
  (`lib/agents.sh`) is empty, which also honours Omarchy's older
  `~/.config/omarchy/defaults/agent`. That is the star in the agents panel
  and SUPER + SHIFT + CTRL + A (plan 205). A failure (no user bus during a
  first install) warns with the command to run.
- AGENTS.md records the new defaults; README, `docs/architecture.md`, the
  end-user skill and `install.sh --help` follow.

## Rejected

- **Zen from Chaotic-AUR (`zen-browser-bin`).** Prebuilt there (1.25.1b-1),
  but the owner chose the Flatpak. A native install is still accepted as
  present.
- **Helium from Flathub.** There is none: `flatpak remote-info --system
  flathub net.imput.helium` finds no ref, and Flathub's search for "helium
  browser" lists only other apps. Helium stays `aur:helium-browser-bin`.
- **Installing Zen from the shell layer without the flatpak layer** (its own
  `flatpak` package and remote). It would duplicate the flatpak layer's
  remote setup and leave `haseen layer status flatpak` reporting a layer that
  is in fact in use.
- **Making Claude the default unconditionally.** It would overwrite a choice
  the user made; the request was for what a fresh install gets.
- **Installing claude-code through `haseen agent add`.** That command never
  builds from the AUR and signs in interactively; a layer apply must not stop
  for a sign-in.

## Tests

- `tests/test-shell.sh`: the requirement on flatpak, the Flathub install
  planned, status degraded without Zen and healthy with it, a re-apply that
  installs nothing.
- `tests/test-handlers.sh`: the vendor link list, and every listed id
  installed by a default layer (the Zen Flatpak through `ZEN_FLATPAK`).
- `tests/test-desktop.sh`: claude-code planned, Claude written as the default
  agent, a chosen default kept, the package skipped next to the user's own
  `claude`; t3code-bin in the `[omarchy]` assertions.
- `tests/test-omasnap.sh`, `tests/test-install-picker.sh`: t3code-bin in the
  `[omarchy]` row; the picker's seven default layers.
- `tests/test-handlers.sh`'s "covers every type Omarchy's does" fails on a
  host with Omarchy 4.6 installed, on `main` too: it reads this machine's
  `/usr/share/omarchy`. Not touched here.
