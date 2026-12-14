# Plan 293: recent captures, a panel opened on demand

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: LOW. A new panel plugin, on by default as the owner approved. It
  draws nothing until SUPER + ALT + PRINT or Capture › Recent Captures opens
  it, and reads the capture folders once each time it opens. A new command,
  `haseen capture recent`, lists, copies, opens the folder of and trashes
  only files with a capture's name. The capture commands write one small
  state file.
- **Depends on**: 223 and 232 (the menu's card, keys and pointer rule this
  copies from haseen.emoji), 253 (dated folders), 291 (the workflow's
  decisions), 292 (Trim and GIF)
- **Category**: desktop, capture
- **Planned at**: 2026-12-14, owner request (plan 291, "The request, and the
  workflow decided")
- **State**: DONE 2026-12-14 (tests below; the live panel on luna is an owner
  check)

## The request

The third of the four pieces plan 291 records. The owner's answers that
apply here: SUPER + ALT + PRINT opens it, and it is on by default ("On by
default").

## What it does

1. **`haseen capture recent`** lists screenshots, screen recordings, their
   GIFs and sound recordings, newest first (`--limit`, default 48):
   - only the names haseen's captures write (`screenshot-*`,
     `screenrecording-*`, `audiorecording-*`), so laqta's and Omasnap's saves
     are there and the other pictures of a shared `~/Pictures` are not;
   - a folder with date tokens (plan 253) is read for this month and the
     last;
   - `--json` gives each capture's path, name, kind, time and size, whether
     Omacut is installed and, with `--thumbs`, a still for each video (ffmpeg,
     0.5 s in, at most 320 px wide), cached under
     `$XDG_CACHE_HOME/haseen/capture-thumbs` and dropped after 30 days unused.

   Its verbs act on a capture alone (an existing file with a capture's name):
   `copy` puts a picture on the clipboard as itself and anything else as a
   `text/uri-list` file, `folder` opens the folder, and `trash` runs
   `gio trash`.
2. **The folder settings reach the panel.** luna sets
   `HASEEN_SCREENSHOT_DIR` and `HASEEN_SCREENRECORD_DIR` with `hl.env` in
   `~/.config/hypr/local.lua`, which the keys see and the shell does not:
   `systemctl --user show-environment` and haseen-shell.service's own
   environment held neither (2026-12-14). So `haseen capture screenshot`,
   `screenrecord` and `audiorecord` run `haseen capture recent remember KIND`,
   which keeps the setting each ran with in
   `$HASEEN_USER_STATE/capture/folders`: the last three of each kind,
   newest first, written only when it changed. The list reads the variable
   where it is set and every recorded setting; an empty one, from a capture
   the shell started (the toolbar), stands for the XDG folder.
3. **haseen.captures**, a panel on the menu's card, as haseen.emoji's
   (plan 223): a grid of 176 px tiles, centered at whole columns, each
   showing the picture, the GIF or the video's still (decoded at most 320×200,
   off the UI thread), a note glyph for a sound, a "GIF" or play badge, and
   "Today 14:05", "Yesterday 09:12" or the date. The bar under the grid names
   the capture under the cursor with its size and shows its buttons:
   - Open (Enter or a click), through `Apps.launch` and `xdg-open`;
   - Copy (C or Ctrl+C), Folder (F);
   - Trim (T) in Omacut, for a video where Omacut is installed, and GIF (G,
     `haseen capture gif`, plan 292), for a video;
   - Trash (Delete): the first press asks ("Press Delete again to move it to
     the trash", in the urgent color), the second moves it and takes it off
     the grid, Escape keeps it.

   The arrows, Home, End and the page keys move (mirrored for right to left),
   R reads the folders again, and Escape closes. Only a pointer that moved
   takes the cursor (plan 232). Every action but Trash closes the panel. The
   list is read when the panel opens, never polled.
4. **Key, menu and default**: SUPER + ALT + PRINT toggles it, and Capture ›
   Recent Captures opens it unless the plugin is switched off. It is on by
   default (not switched off in `default/shell.json`), and `AGENTS.md` lists
   it and the key.

## Not done, and why

- **Dragging a capture into another window**: a layer-shell panel that loses
  the keyboard as the drag starts, for one gesture Copy already covers.
- **A capture log written by haseen's commands** in place of reading the
  folders: laqta and Omasnap save screenshots themselves, so a log would miss
  most of them.
- **Reading Hyprland's environment** (`/proc/PID/environ`): it holds the
  environment Hyprland started with, not what `hl.env` set later.
- **Moving the owner's `hl.env` lines to uwsm's env file**, which would reach
  the shell: that is the owner's config, and plan 293 edits none.
- **Every picture in the folders**: a shared `~/Pictures` would fill the grid
  with photographs.
- **Thumbnails of the pictures themselves**: Qt decodes a screenshot at the
  tile's size asynchronously; a cache would add a write for every capture.

## Evidence (2026-12-14)

- Live on luna: `HASEEN_SCREENSHOT_DIR=~/Nextcloud/Hyprshot/%Y-%m` listed the
  owner's 40 newest screenshots from `2026-12`, newest first. Rendered
  offscreen over eight generated captures (five pictures, a video, its GIF
  and a sound from yesterday), the panel showed the grid, badges, dates and
  the video's buttons as described; the first render's grid sat left and is
  now centered.
- `tests/test-trigger.sh` 355/355: the list's names, order, limit, folders
  (XDG, a `$HOME` music folder, dated this and last month, recorded),
  `remember`'s three settings and dry run, the screen recorder recording its
  setting, `--json` with kinds, sizes and cached stills, copy's types and
  percent-encoded URI, folder, trash and its refusals.
- `tests/test-captures.sh` 23/23: the manifest and its default, the key and
  menu row, 13 `Captures.js` units in Qt's engine, and the panel in the real
  engine over a recorded folder: three captures, a picture's and a video's
  buttons, G on the video, T on a picture doing nothing, Delete asking,
  Escape keeping, Delete twice trashing through `gio`, and no QML warning
  (a fixture that is not a picture makes that check fail).
