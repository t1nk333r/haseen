# Plan 304: show the desktop from a screen corner, and bring the windows back where they were

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. Off by default. At rest it adds one transparent square of
  4 px per screen, which draws nothing, reserves nothing and lets every
  click through while it may not fire. Hiding moves no window, so nothing
  can be lost or reordered.
- **Depends on**: 019 (the context flags), 105 (Hyprland's Lua dispatch),
  163 (haseen.stage, whose hot strip this follows)
- **Category**: shell
- **Planned at**: 2026-12-18, owner request
- **State**: DONE 2026-12-18 (`tests/test-show-desktop.sh` 37/37; a live
  round trip on luna kept three windows' places, sizes and float state
  exactly; the corner push itself is an owner check)

## Request

The owner, 2026-12-18: "when hidding the workspace windows when going to the
left bottom corner give me ability to change settings add an indecator in
the bar that there is a hidden windows and when hidden windows come back
they take there original space".

That corner was the third-party plugin `io.github.sumanthmukkala.hot-corners`
in `~/.config/omarchy/plugins/` (MIT, Sumanth Mukkala). Its `show-desktop`
script moves every window of the workspace into `special:desktop-<id>` and
back (`show-desktop:12-21` in that plugin). Its settings live in
`~/.config/omarchy/hot-corners.json`, a file nothing in haseen offers to edit,
and it has no bar mark.

haseen may not change that plugin: the owner's plugin folders are read-only
sources (AGENTS.md, "Never remove the owner's plugins"), and third-party
plugins are never bundled. So the feature is haseen's own, written from
scratch; nothing of that plugin is copied, so no NOTICE row.

## Why windows came back in the wrong place

Moving a tiled window to another workspace takes it out of the layout;
moving it back inserts it again. Dwindle and master insert at the focused
window and split by the cursor, so the windows come back in a new order and
new sizes, and groups break up. No record of positions can undo that: the
layouts take no position for a tiled window.

## Decision

A new built-in plugin, `haseen.show-desktop`
(`share/haseen/shell/plugins/haseen.show-desktop/`), a service and a bar
widget, **off by default** (AGENTS.md: a new built-in plugin is off until the
owner adds it to the list).

Showing the desktop moves the **monitor**, not the windows: it focuses an
empty named workspace of that monitor's own, `haseen-desktop-<monitor>`
(`ShowDesktop.js` `desktopName`), and remembers the workspace it left. The
windows never leave their workspace, so on the way back each one is where it
was, at its size, in its group, floating or not. Hyprland drops the empty
workspace as soon as it is left. Named workspaces have no positive id, so
haseen.workspaces (`Workspaces.js:106`) and haseen.stage (`Stage.js:61`)
never list it.

- **The corner** (`CornerWindow.qml`): a transparent `PanelWindow` of `size`
  px in the chosen corner, `ExclusionMode.Ignore` on the Overlay layer, so it
  is the screen's own corner even where the bar is (a pointer thrown into a
  corner stops on the bar's last pixel). The pointer rests there for the
  dwell, with no button held, before it fires. Its input mask is empty while
  the screen is locked, in the game context or under a fullscreen window.
- **The push** (`ShowDesktop.js` `decide`): windows on screen, hide them; on
  the desktop, bring them back; an empty workspace or a special one, nothing.
- **Back**: by the corner again, by the bar mark, or by
  `haseen shell ipc show-desktop toggle`. A window opened while the desktop
  showed goes back with the rest (`Service.qml` `restore`). Leaving the
  desktop any other way (SUPER + 1) is fine too: the windows were never moved.
- **The bar mark** (`Widget.qml`): an eye with a stroke and the number of
  hidden windows, shown only while that bar's monitor shows the desktop;
  hover says "3 hidden windows · click to bring them back", a click brings
  them back. It takes no room otherwise (AGENTS.md, no visual clutter).
- **Settings** (`manifest.json`), all editable in haseen.settings' panel:
  `corner` (bottom-left, bottom-right, top-left, top-right, off; default
  bottom-left), `dwell` (0-1000 ms, 150), `size` (1-32 px, 4), `indicator`
  (true).

Nothing polls: the counts are bindings over Quickshell's Hyprland objects,
and the only timer is the corner's single-shot dwell.

To use it: `haseen plugin enable haseen.show-desktop`, add it to `services`
in `~/.config/haseen/shell.json`, and put it on the bar (`bar.left` first, so
the mark sits by the corner). Turn the third-party hot-corners plugin off, or
both fire.

## Rejected

- **Patching the third-party plugin**: its folder is read-only to haseen
  (AGENTS.md).
- **Moving the windows to a special workspace and recording their places**:
  the tiling layouts take no position for a tiled window, so a record cannot
  put them back (above).
- **Hyprland's special workspace shown over the current one**: a special
  workspace draws on top of the windows; it cannot hide them.
- **A bound key**: none was asked for; the IPC is there for a user's own
  bind.
- **On by default**: not approved; the owner decides.

## Tests

`tests/test-show-desktop.sh`: the manifest validates and is off in the
default shell.json; the corner's contract (its own corner over the bar,
Overlay, no zone, no keyboard, an empty mask while quiet, a press stops the
dwell); hiding moves no window (the one move is `restore`'s); 36 checks of
`ShowDesktop.js` under Qt's JS engine (settings and clamps, sides, the
desktop's name, the quiet rules in order, every branch of `decide`, the Lua
and hyprlang commands and their refusals); the service and the mark in the
real Quickshell engine with no compositor (a push does nothing and says
why, the mark takes no room, the game context keeps the corner quiet).

Live, 2026-12-18 on luna (one monitor, DP-1, workspace 1 with three
windows): `toggle` hid them on `haseen-desktop-DP-1` with a count of 3, the
second `toggle` came back to workspace 1, `hyprctl clients` gave the same
`at`, `size` and `floating` for every window before and after, and the
desktop workspace was gone.
