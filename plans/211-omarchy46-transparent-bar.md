# Plan 211: Omarchy 4.6's transparent bar: the contrast decision, the mist, and fewer samples

## Status

- **Priority**: P3
- **Effort**: S
- **Risk**: LOW. Nothing changes on a default install: the bar stays solid
  (`bar.transparent: false`) and the new mist is off (`bar.mist: false`).
  A user who already turned transparency on gets a better choice of text
  colour, made about ten times cheaper, and far fewer samples. The mist
  appears only for a user who turns both settings on, and only over a
  wallpaper the bar's text cannot read on. `share/haseen/lib/settings.sh`
  and `shell.qml` change, so the affected selection widens.
- **Depends on**: 015 (the transparent bar and its text colour), 045 (the
  settings index), 101 and 203 (the Omarchy import's `bar.background`)
- **Category**: shell, bar
- **Planned at**: 2026-12-02, owner decision (below)
- **State**: DONE 2026-12-02 (branch `omarchy46/transparent-bar`; test
  counts under Evidence)

## Decision (owner)

On 2026-12-01 the owner wrote "Omarchy 4.6" and read a survey of
v4.6.0-rc2. Asked "Which parts of Omarchy 4.6 should haseen take on?", the
owner chose "Compatibility (Recommended)", "Desktop features" and "Agents /
local models". Asked "Start now from rc2, or wait for 4.6.0 final?", the
owner chose "Start now on rc2 (Recommended)". On 2026-12-02, after the
wave 1 audit, the owner wrote "go until you finish everything".

This plan is part of **"Desktop features"**. The rc2 release notes list
"Default new installs to a transparent menu bar with adaptive text contrast
and soft mist over low-contrast wallpapers" (#20624, #20591, #20671;
`v4.6.0-rc2.md:71`) and "Cut the bar's video memory use by about 155 MiB per
4K screen" (#20230; `v4.6.0-rc2.md:120`).

A new optional behaviour is off until the owner approves it on (CLAUDE.md).
So haseen does not take 4.6's new default: the bar stays solid unless
`haseen bar transparent` turns it clear, and the mist stays off unless
`haseen bar mist` turns it on.

## What Omarchy 4.6 does

Read from the read-only clone, pinned to `v4.6.0-rc2` (c3bc97e5).

1. **The default.** Omarchy d306dcd27 (#20624) ships
   `"background": "none"` in `config/omarchy/shell.json@v4.6.0-rc2:9`, and
   Omarchy 360230899 (#20654) reads a missing `background` as `none` unless
   the legacy `transparent` is `false`
   (`shell/plugins/bar/Bar.qml@v4.6.0-rc2:837`; it was `opaque` in
   `shell/plugins/bar/Bar.qml@v4.5.0:799`).
2. **How it measures contrast.** `bin/omarchy-bar-text-color@v4.6.0-rc2`
   crops the strip under the bar from the wallpaper, scaled to cover the
   screen. It point-samples a prime grid coprime to the strip's sides (239 or
   241 by 7, 11 or 5; `:79-101`), so 1 px stripes cannot alias onto one phase.
   It works out each theme colour's WCAG contrast at every sample. The better
   worst tenth (p10) wins (`:211-221`). It answers `mist` when the winner's
   p10 is under 2.2:1, or under 3.2:1 with a median under 4.5:1 (`:224`).
   Earlier versions averaged the strip to one pixel. Omarchy 95a1c3475
   (#20671) explains why it stopped: "averaging smears high-frequency
   stippling ... into a false mid-tone" (`:134-140`).
3. **At what cost.** One run is one bounded ImageMagick pass: a canvas no
   wider than 1920 px (`:68-74`), JPEG decoded at about that size,
   `MAGICK_MEMORY_LIMIT=512MiB`, no map or disk spill, 5 s and 2 threads, and
   `timeout --kill-after=1s 5s` (`:142-147`). Any failure answers the theme
   text.
4. **How often.** Never on a timer. A run follows a change of transparency,
   bar position or theme colours (`shell/plugins/bar/Bar.qml@v4.6.0-rc2:1541-1544`),
   debounced by a 50 ms single shot (`:1554-1559`). It also follows a write
   in `current/`, seen through a FileView on `current/theme`
   (`:1603-1610`). Omarchy bc220e702 (#8307) records why a directory watch
   was not enough: Quickshell's FileView on a directory "re-emitted
   fileChanged for every entry created, renamed or removed" in the directory
   above, and one plugin saving every 10 s "held ~40% of a core".
5. **The mist is a plain gradient, not blur.** `BarMistPanel`
   (`shell/plugins/bar/Bar.qml@v4.6.0-rc2:1794-1844`) is a PanelWindow on the
   bottom layer, below windows, with an empty mask and no exclusive zone. It
   is 1.5 times the bar's thickness deep (`:1797`) and fills a
   `Rectangle` with eight gradient stops of `bar.background` at alphas from
   0.62 down to 0. It stays mapped while transparency is requested (`:1807`),
   so a fade-in does not lose frames to a remap. Over the mist the text is the
   theme's own (`:1575-1581`).
6. **The video memory cut.** Before Omarchy e33c5a8fe (#20230) the bar's
   layer surface covered the whole screen, transparent past the strip
   (`shell/plugins/bar/Bar.qml@e33c5a8fe^:1748`, `implicitHeight: ... screen.height`):
   "a full-screen buffer per output, about 155 MiB of VRAM per 4K screen at
   1.5x" (commit message). rc2 sizes the surface to the strip
   (`shell/plugins/bar/Bar.qml@v4.6.0-rc2:1923`).

4.6 added no theme key for the mist: `default/themed/shell.toml.tpl`'s
`[bar]` section is the same in v4.5.0 and v4.6.0-rc2
(`git diff --stat v4.5.0 v4.6.0-rc2 -- default/themed/shell.toml.tpl` prints
nothing).

## What haseen had

Plan 015 ported the transparent bar from Omarchy 4.x, off by default
(`share/haseen/default/shell.json:5`, `share/haseen/shell/Haseen/Config.qml:34`),
with `haseen bar transparent` and a double click to turn it on. Its text
colour came from `bin/haseen-bar-text-color`, a port of the averaging
script: one ImageMagick `-resize '1x1!'` pass with no resource bounds
(`bin/haseen-bar-text-color@origin/main:128-132`), on the screen's physical
size from hyprctl (`:102`).
`share/haseen/shell/FrameTextColor.qml` ran it on a FileView over the
`current/` directory (`share/haseen/shell/FrameTextColor.qml@origin/main:107-110`).

**Measured for this plan:** a probe shell (Quickshell offscreen, two
FileViews) shows that a directory watch on `<state>/current` fires for a
tmp-and-rename write in `<state>` (twice), for an append to a file there,
and for a new subdirectory there. Each of those reran ImageMagick. A FileView
on `current/theme.name` did not fire when the background link beside it
moved. haseen writes many files in `$HASEEN_USER_STATE`
(`monitor-settings.json`, `browser-picker.json`, `update-notified`,
`theme-fetch.log` and more; `grep -rhoE '\$HASEEN_USER_STATE/[A-Za-z0-9._-]+' bin share`).

**Measured cost of one sample**, a 5120 x 2880 JPEG on a 3840 x 2160 screen
with a 42 px bar, three runs each (`bash` `time`, children included):

| Script | CPU (user + sys) | Wall |
| --- | --- | --- |
| `origin/main` | 1.30, 1.33, 1.31 s | 0.43, 0.42, 0.43 s |
| this plan | 0.13, 0.13, 0.11 s | 0.13, 0.12, 0.11 s |

## Changes

1. **The contrast decision** (`bin/haseen-bar-text-color`). The script now
   follows 4.6's. It caps the canvas at 1920 px (`:105`), point-samples the
   coprime grid (`:113-133`) and applies Omarchy's resource bounds and timeout
   (`:168-178`). It picks by p10 and answers `mist` on 4.6's thresholds
   (`:237`), but only when called with `--mist`. Without it, it answers the
   better colour as before. The screen size from hyprctl is logical
   (rotation and scale, `:88-95`), as the bar's size is. The awk is portable:
   a shell sort (`:199`) and a hex parser replace gawk's `asort` and
   `strtonum`, which nothing else in haseen uses
   (`grep -rln 'asort\|strtonum\|gawk' bin share tools tests` prints nothing).
2. **Fewer samples** (`share/haseen/shell/FrameTextColor.qml`). The watch on
   `current/` now only runs `readlink -f current/background` (`:136`). A
   sample runs only when that answer differs from the last one (`:137-145`),
   as in Omarchy bc220e702. The first answer is the baseline: the start
   already sampled. Transparency, `bar.mist`, the edge, the size, the theme
   colours and the screen still trigger a sample directly (`_inputs`).
3. **The mist, off by default.** `bar.mist` is read by
   `share/haseen/shell/Haseen/Config.qml:38` and defaults to `false` in
   `share/haseen/default/shell.json:6`. With it on, FrameTextColor passes
   `--mist` (`:66-67`). A `mist` answer sets `mist` and keeps the theme's
   text (`:94-99`). `share/haseen/shell/BarMist.qml` is Omarchy's
   `BarMistPanel`: the same depth, stops and 180/156 ms fades, tinted with
   `Theme.bar.background` (the token for Omarchy's `bar.background`). It sits
   on the bottom layer with an empty mask and `ExclusionMode.Ignore`.
   `shell.qml` creates it per screen in a `LazyLoader` that is active only
   while `bar.transparent` and `bar.mist` are both on and the bar is shown
   (`share/haseen/shell/shell.qml:262-269`). Like Omarchy's, it then stays
   mapped while the wallpaper is readable.
4. **Turning it on.** `haseen bar mist [on|off|toggle] [--dry-run]`
   (`bin/haseen-bar-mist`, the shape of `haseen bar transparent`) saves
   `bar.mist` and tells the shell over the new `bar.mist(mode)` IPC call
   (`share/haseen/shell/shell.qml:144-150`, `:439-441`). The settings index
   lists `bar.mist` (`share/haseen/lib/settings.sh:139-141`), so
   `haseen settings set bar.mist on` works too. `bar.status()` reports `mist`
   and `mistShown`.
5. **The record.** `NOTICE.md`'s Omarchy bar row names `BarMist.qml`;
   `docs/architecture.md` §5.3 and the IPC table describe the setting;
   `handoff.md`'s feature row adds this plan.

### Why something new can appear on screen (CLAUDE.md, "No visual clutter")

The mist exists for legibility. A clear bar over a wallpaper that neither
theme colour can carry (glare, stipple, a mid-tone that suits neither) has
text a user cannot read, and picking the better colour does not help there.
4.6's answer is a soft band of the bar's own background behind the strip,
which keeps the clear look elsewhere. It appears only when a user has turned
on both `bar.transparent` and `bar.mist`, and only over such a wallpaper. It
fades out when the wallpaper changes to one the text can read on.

### The video memory cut does not apply

haseen's bar has no full-screen surface to cut. Its window is the strip
(`share/haseen/shell/Bar.qml:100-101`, three edges anchored). The frame's
strips and corner rows are a few pixels deep
(`share/haseen/shell/FrameEdge.qml:29-30`,
`share/haseen/shell/FrameCorners.qml:32`). The one full-screen surface,
`BarDragOverlay.qml` (`share/haseen/shell/BarDragOverlay.qml:24-29`), exists
only while a drag lasts (`share/haseen/shell/Bar.qml:164`). The new mist adds
one surface per screen, only with both settings on: 1.5 times the bar deep,
about 1920 x 42 logical px at a 28 px bar (about 315 KiB at scale 1). Its
`Rectangle` draws nothing while the wallpaper is readable.

### The import stays as it was

`haseen import omarchy` maps an explicit `bar.background`: `none` becomes
`bar.transparent: true`, and `opaque` and `glassy` become `false`
(`share/haseen/lib/omarchy-import.sh:179-185`, plan 101). A missing key
leaves haseen's solid default. 4.6's shipped `shell.json` names `none`
explicitly, so a fresh 4.6 config still imports as transparent. Plan 203
kept that mapping and gave the default to a later plan; this plan keeps the
default. The import does not touch `bar.mist`, which has no Omarchy
counterpart: Omarchy shows the mist whenever it is needed.

## Rejected options

- **Taking 4.6's default (a transparent bar on new installs).** It is a
  change to the default look. The owner approves defaults one by one, and the
  brief asks for an option that is off.
- **Showing the mist with transparency alone, as Omarchy does.** That would
  change the look of every bar already set to transparent without the owner's
  approval. A separate setting keeps today's transparent bar as it is.
- **A blurred mist.** haseen draws no blur (architecture §6), and 4.6's mist
  is no blur either.
- **Drawing the mist inside the bar's own surface.** That saves a surface,
  but the band would end at the bar's inner edge. Omarchy's fades out half a
  bar's depth further, under the windows, and keeps windows clear by sitting
  on the bottom layer.
- **Mapping the mist window only while it shows.** That saves a mapped empty
  surface. Omarchy keeps it mapped because a layer surface's remap took
  about 150 ms and ate the fade-in, so the window lives as long as both
  settings are on.
- **Watching a file inside `current/` instead of resolving the link.** The
  probe above showed a FileView on `current/theme.name` does not fire when
  the background link beside it moves. A watch on the image itself would make
  FileView read the whole wallpaper.
- **Theme keys for the mist (`bar.mist`, `bar.mist-alpha` in
  `share/haseen/themed/shell.json.tpl`).** 4.6 has none, and
  `tests/test-shell-tokens.sh` keeps `shellValues` equal to Omarchy's
  `shell.toml.tpl`.
- **A menu entry next to Transparency.** `haseen bar mist` and the settings
  index are enough for an option that is off. A menu row would need a
  translated label too.

## Evidence

- `tests/test-bar-mist.sh` (new), 76/76. It checks the defaults (a solid bar,
  no mist, nothing sampled under the real shell) and `haseen bar mist`
  (dry-run purity, toggle, IPC, `--no-apply`, a usage error, the settings
  round trip). It runs the script on light, dark and low-contrast (mid-grey,
  1 px stripes) fixtures, with and without `--mist`. It also checks the
  strip each edge reads, a 4K screen, hyprctl's logical size, the coprime
  grid and the ImageMagick limits, plus the fallbacks and the mist's static
  contract: bottom layer, no input, no space, no blur, the theme token and
  the gate. Under Quickshell offscreen, with real ImageMagick behind a
  counting wrapper, it runs five phases:
  - a low-contrast wallpaper under a transparent bar gets the mist and theme
    text;
  - writes in the state directory sample nothing;
  - moving the wallpaper link samples once and picks the dark colour on a
    light wallpaper;
  - `bar.mist` off gives a colour and no mist window;
  - a solid bar goes back to the theme text.

  With the old watch restored, the guard's two assertions fail ("run run",
  74/76).
- `tests/test-frame.sh` 149/149 (plan 015's text-colour tests, unchanged,
  pass on the new script).
- `tests/run.sh --affected origin/main` (102 of 186 test files: `shell.qml`,
  `Config.qml`, `settings.sh` and `NOTICE.md` are widely covered):
  11214/11226. The 12 failures are in test-brightness, test-media,
  test-menu-back and test-wooting, which bind Unix sockets under the T3
  worktree's long path (test-media: "AF_UNIX path too long"; menu-back and
  wooting: no IPC socket). Rerun from a short `bwrap` bind of the worktree,
  the four pass, 546/546.
- `tools/lint.sh` "lint OK"; `tools/check-docs.sh` OK;
  `tools/affected-tests.sh --check` OK; gitleaks over the branch range finds
  nothing, nor does the privacy pattern.

## Owner steps

None are needed: nothing changes until you turn it on. To try it on a
machine that runs this version:

```sh
haseen bar transparent on   # a clear bar, text picked from the wallpaper
haseen bar mist on          # the soft mist where no text colour can read
```

Turn the mist off with `haseen bar mist off`; the bar stays transparent.
Both settings are in `~/.config/haseen/shell.json` (`bar.transparent`,
`bar.mist`) and in `haseen settings list`.
