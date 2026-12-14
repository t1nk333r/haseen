# Plan 292: trim a saved recording, or make a GIF of it, from its notice

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. The saved screen recording's notice gets three buttons
  instead of one. `haseen notification send` and `omarchy-notification-send`
  gain Omarchy 4.6's `--action` and `--with`, which nothing used before. A new
  command, `haseen capture gif`, writes only a new file next to the video. The
  desktop layer adds one `[omarchy]` package, and a migration adds it where
  the layer was applied.
- **Depends on**: 107 and 285 (the `[omarchy]` migrations this copies), 241
  (the saved notice), 291 (the workflow's decisions and the hidden-copy
  rename)
- **Category**: desktop, capture
- **Planned at**: 2026-12-14, owner request (plan 291, "The request, and the
  workflow decided")
- **State**: DONE 2026-12-14 (tests below; Omacut on luna arrives with the
  migration on the next `haseen update`)

## The request

The second of the four pieces plan 291 records. The owner's answers that
apply here: Omacut comes with the desktop layer ("Desktop layer"), and the
notice's export is a GIF ("GIF").

## What it does

1. **Three buttons on "Screen recording saved"**: Open (xdg-open), Trim
   (Omacut, only where it is installed) and GIF (`haseen capture gif`), as
   Omarchy v4.6.0's notice has Open and Cut (`bin/omarchy-capture-screenrecording`,
   the `--action` lines after `finalize_recording`). The body adds the length
   and the size, "~/Videos/….mp4 · 1:07 · 12.4 MB", as Omarchy's
   `recording_details` does. Each button starts its program with `setsid -f`:
   the notice runs under `timeout 120`, which would otherwise end an Omacut
   window or a GIF still being made.
2. **`haseen notification send --action <label> <program> [words...]` and
   `--with <args...>`**, Omarchy 4.6's argument shape
   (`bin/omarchy-notification-send` at v4.6.0, MIT): up to three buttons. Each
   button's words end at the next `--action`, `--with` or `--exec`. `--with`
   takes the rest of the line and goes after every button's words, so data
   such as a file name never sits among the caller's literals. The buttons
   are freedesktop actions `a0` to `a2`, and the clicked one is exec'd as
   `--exec` is, never through a shell. `--exec` with `--action`, `--with`
   without a button, a fourth button and a quoted command string are
   refused, as Omarchy refuses them.
3. **`omarchy-notification-send` passes `--action` and `--with` through.**
   laqta's `--notify` ("Needs an omarchy-notification-send that takes
   --action", `laqta --help`) and 4.6's own callers use them. Before this,
   the shim said "Unknown option: --action".
4. **`haseen capture gif FILE`** makes `FILE.gif` beside the video
   (`FILE-1.gif` and so on when that exists). One ffmpeg pass builds a
   palette and maps the clip onto it, as
   https://blog.pkh.me/p/21-high-quality-gif-with-ffmpeg.html describes:
   - 15 frames a second, at most 960 px wide (never wider than the video),
     scaled with lanczos;
   - `palettegen=stats_mode=diff`, which weighs what moves;
   - `paletteuse=dither=bayer:bayer_scale=5:diff_mode=rectangle`: Bayer
     dithering keeps its pattern still between frames and compresses better
     than error diffusion, and only the changed rectangle is redrawn.

   `--width`, `--fps`, `--start`, `--end` (before the input, so the palette
   sees the same frames) and `--output` change that. The whole clip is made,
   however long: the Snipping Tool's silent 30 s cut is the complaint this
   avoids. A "Making a GIF" notice turns into "GIF saved" with the size and
   an Open button, or into "GIF failed". The GIF is written as a hidden file
   and renamed into place, as plan 291's finalize step does.
5. **Omacut with the desktop layer**: `omarchy:omacut` in
   `layers/desktop/packages.txt`, and migration `1797246845-omacut.sh`
   installs it where the desktop layer was applied, from `[omarchy]` only,
   as Strata's (plan 285) does. Without that repo it is skipped with a
   warning, and the notice has no Trim button. `AGENTS.md` lists it among the
   desktop layer's packages.

## Not done, and why

- **The `default` action for a click on the card**, which Omarchy's notice
  runs as its first button: haseen.pager draws a `default` action as an
  "Open in app" button (`haseen.pager/Service.qml`, `senderActions`), so the
  notice would show four buttons.
- **gifski**: AGPL-3.0 and one more dependency. ffmpeg's palette pass is
  close enough for screen recordings.
- **Animated WebP**: the owner chose GIF.
- **A trimmer of haseen's own**: Omacut is MIT, packaged in `[omarchy]` and
  what Omarchy 4.6 ships for this.
- **A size warning over 10 MB** (GitHub's limit for images): the notice
  shows the size, and `--width` makes it smaller.
- **No test for a notice without Trim**: the sandbox's PATH keeps
  `/usr/bin`, so a host with Omacut installed would answer for it. The
  button list is built with `have omacut`, as the layer's other optional
  tools are.

## Evidence (2026-12-14)

- Live on luna, ffmpeg 9.1, on a 4 s 1920×1080 60 fps test clip
  (`testsrc2`): the whole clip made a 2.3 MB GIF, 960 px wide with 60
  frames, in 0.7 s; `--start 1 --end 2.5 --width 480` made a 292 KB one,
  480 px wide with 23 frames.
- `tests/test-trigger.sh` 313/313: the three buttons, the size, Trim handing
  the video to Omacut, GIF making one beside it and announcing it, and the
  GIF command's plan, options, refusals, naming, failure and `--no-notify`.
- `tests/test-notification.sh` and `tests/test-omarchy-46.sh` 242/242: the
  buttons' argv, `--with` kept whole, the refusals, an unknown answer, the
  dry run and the shim's pass-through.
- `tests/test-catalog.sh` 242/242: the migration with `[omarchy]`, already
  installed, without the repo and without the desktop layer.
- `tests/test-desktop.sh` 275/275: Omacut joins the `[omarchy]` packages
  the desktop layer installs, and the warnings that name them.
- `tests/run.sh --affected` (41 files): 7155/7187 from a short symlinked
  path. The 27 failures outside `test-desktop.sh` compared against the
  symlink's own path, not the resolved one; those 12 files from the real
  path pass but for `test-desktop.sh`'s five package lists, fixed above.
- With `main`'s `bin/` and `share/` and these tests, 37 checks fail.
