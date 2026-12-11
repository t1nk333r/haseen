# Plan 272: The window screenshot captures the window by itself

## Status

- **Priority**: P2
- **Effort**: XS
- **Risk**: LOW. One mode of one command. If grim cannot capture the
  toplevel, the command crops the screen to the window's rectangle as it did
  before.
- **Depends on**: 107 (Omasnap), 202 (laqta), 233 (no focused window)
- **Category**: desktop, capture
- **Planned at**: 2026-12-11, owner decision (below)
- **State**: DONE 2026-12-11 (`tests/test-omasnap.sh` 278/278; live capture
  on luna)

## Decision (owner, 2026-12-11)

The owner took a window screenshot (SHIFT + PRINT), and a notification that
sat over the window was in the picture. They asked: "can we isolate
screenshots if it was for window?" Told that the window mode crops the screen
and that `grim -T` captures a single window, they answered "do the haseen fix
now".

## Why the notification was in it

SHIFT + PRINT runs `haseen capture screenshot window`
(`share/haseen/default/hypr/binds.lua`, asserted in `tests/test-omasnap.sh`
"SHIFT + PRINT stays the focused window at once"). Only `smart`, `region`
and `scroll` go to the snap tool (`bin/haseen-capture-screenshot`, the
`snap_use` branch). `window` read `hyprctl activewindow -j` and ran
`grim -g "X,Y WxH"`, which crops the composited screen to that rectangle. A
notification, a layer surface or another floating window over that rectangle
ends up in the picture. Installing laqta would not change this: laqta never
sees this mode.

## What changed

- `bin/haseen-capture-screenshot` `window`: reads the active window once and
  passes its `stableId` to `grim -T`. grim 1.5 captures one toplevel through
  `ext-foreign-toplevel-list-v1` and `ext-image-copy-capture-v1`
  (`grim -h`: "-T <identifier> Set the identifier of a foreign toplevel
  handle to capture"), and Hyprland's identifier for that handle is its
  `stableId` (Evidence). The rectangle is kept as a fallback plan.
- New helper `shoot TARGET`. It runs the first plan with grim's stderr
  silenced. If that fails, it warns once ("grim could not capture the window
  by itself; cropping the screen to it instead") and runs `grim -g` with the
  same options. grim writes nothing until it has the picture (Evidence), so
  the fallback never follows a half-written file or stdout. `--format`,
  `--quality` and `--cursor` reach both plans through `grim_opts`. The three
  grim call sites (`--stdout`, the editor's original, the plain shot) all use
  `shoot`. `--stdout` no longer `exec`s grim, because the fallback has to run
  after it.
- With no `stableId` (an older Hyprland), the mode uses `grim -g` and has no
  fallback, as before.
- A dry run prints `grim -T <focused window> …` followed by
  `if that fails: grim -g <focused window> …`.
- Help: "the focused window by itself, at once: nothing drawn over it, such
  as a notification, is in the picture".
- `tests/test-omasnap.sh`: the sandbox's Hyprland reports a `stableId`. New
  cases:
  - the dry-run plans, with and without `--stdout`;
  - `-T 1800004c` with `-t jpeg -q 70 -c`;
  - a grim whose `-T` fails ("cannot find toplevel"): the `-g` retry with
    the same options, the warning on stderr, grim's own message not shown,
    `--stdout` writing the picture once;
  - no `stableId`: `-g` alone.

`--geometry` is untouched: it names a rectangle on purpose.

## Rejected options

- **Hand `window` to laqta** (`laqta active-window`, laqta's plan 004):
  laqta's own window capture also crops the frozen monitor frame (laqta
  README), and the mode does not exist yet. haseen's grim path also serves
  machines without laqta. If laqta ships a clean mode, routing to it can
  come later.
- **Hyprland's private `hyprland-toplevel-export-v1`**: needs a client of its
  own. grim already speaks the standard protocols.
- **Hiding notifications for the capture** (do-not-disturb on, capture,
  off): races the compositor's next frame and still keeps other overlapping
  windows in the picture.
- **Checking grim's version before trying `-T`**: grim and the compositor
  both have to support it. Trying it and falling back covers either one
  missing, and costs nothing when both are present.

## Evidence

- luna, Hyprland v0.57.2, grim 1.5.0-2.1 (cachyos-extra-v4; extra has
  1.5.0-2). The desktop layer installs `grim`
  (`share/haseen/layers/desktop/packages.txt:16`).
- `hyprctl activewindow -j` →
  `{"stableId":"1800004c","size":[1264,721],"class":"app.zen_browser.zen"}`.
  `HASEEN_PATH=$PWD/share/haseen bin/haseen-capture-screenshot window
  --file … --no-copy --no-notify` exited 0 and wrote a `PNG image data,
  1264 x 721`: that window's contents alone, at monitor scale 1 (checked by
  viewing it, then deleted).
- Earlier the same day, `grim -T <stableId>` of a T3 Code window captured
  only that window (2536×1390). The owner's SHIFT + PRINT of that window
  had included a notification over it.
- `grim -T deadbeef "$d/x.png"` → "cannot find toplevel", exit 1, and `$d`
  stayed empty. `grim -T deadbeef - | wc -c` → 0.
