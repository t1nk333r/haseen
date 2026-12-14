# Plan 291: pause a screen recording, and finalize the saved file

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. `haseen capture screenrecord` gains `--pause`, and its
  supervisor finalizes the saved file with ffmpeg after the recorder exits
  (stream copy, sound encoded again only when there is sound). A failed
  finalize keeps the recorder's file. Sound recordings are unchanged.
- **Depends on**: 018 (the recorder), 150 and 151 (haseen.capture and its
  pill), 199 (recorded PIDs), 241 (the saved notice), 253 (dated folders)
- **Category**: desktop, capture
- **Planned at**: 2026-12-14, owner request (below)
- **State**: DONE 2026-12-14 (tests below; the live key on luna is an owner
  check)

## The request, and the workflow decided

On 2026-12-14 the owner asked for "screenshots and video recording
workflow", then "deep research then recommand a good behivior", picking all
four proposed features: pause/resume, recent captures, trim / GIF export and
instant replay. After the recommendation they said "ask on each", and
answered each question (all the recommended options):

| Question | Answer |
|---|---|
| How haseen gets Omacut for Trim | the desktop layer installs it (`[omarchy]`, MIT) |
| Replay buffer length | 60 s |
| Replay on battery | stops, and says so once each time |
| Privacy dot while the replay buffer runs | yes, a mark of its own |
| The saved notice's export | GIF |
| Keys | ALT + SHIFT + PRINT pause/resume, CTRL + ALT + PRINT save replay, SUPER + ALT + PRINT recent captures |
| Cleaning up a saved recording | faststart and the first 400 ms muted; no loudness normalization |
| Recent captures, a new plugin | on by default |
| How to build it | one piece at a time, each with its own plan and PR |

This plan is the first piece: pause/resume and the cleanup. Trim and GIF,
recent captures and replay follow in their own plans, in that order.

The research behind the recommendation (2026-12-14): macOS's screenshot
toolbar, Windows' Snipping Tool and Game Bar, GNOME's screenshot UI, KDE
Spectacle, ShareX, OBS, Omarchy v4.6.0's `bin/omarchy-capture-screenrecording`
and gpu-screen-recorder 6.2.3's man page. The tools people like save the file
at once and show it with actions, stop with the key that started, show a
clickable recording indicator, and record nothing quietly by default.

## What it does

1. **`haseen capture screenrecord --pause`** pauses the running screen
   recording, or resumes a paused one, by sending gpu-screen-recorder SIGUSR2
   (`man gpu-screen-recorder`, SIGNALS: "SIGUSR2 Pause/unpause recording (not
   for streaming/replay)"). With nothing recording it says "Not recording"
   and exits 1. A lock in the run directory serializes two quick presses.
2. **The flag keeps the clock honest.** The `recording` flag's first line
   stays the start (plan 150). While paused, a second line says
   `paused EPOCH`. Resuming moves the start forward by the pause and drops
   that line, so the first line alone still gives the recorded length, and
   the privacy, indicator and settings readers of the flag are unchanged.
   A pause written as the recorder ended is removed again, so it never
   leaves a flag behind.
3. **A short notice answers the key**: "Screen recording paused" with "ALT +
   SHIFT + PRINT resumes it", then "Screen recording resumed", each shown
   for 2 s. haseen.capture's pill is off by default, and a key press needs an
   answer.
4. **The pill** (haseen.capture) gets a pause/resume button for a screen
   recording. While paused its dot dims and the clock stops at the recorded
   time (`Model.pausedAt`, `Model.recordedSeconds`; `Flags.recordingPause`
   reads the second line through `FlagFile.detail`).
5. **Key and menu**: ALT + SHIFT + PRINT runs `--pause`
   (`share/haseen/default/hypr/binds.lua`), and Capture › Pause or Resume
   Screenrecording shows while a recording runs.
6. **The saved file is finalized** as Omarchy v4.6.0's `finalize_recording`
   does (MIT; the file's header already carries the notice), less what the
   owner left out: `ffmpeg -map 0 -c copy -movflags +faststart`, and when
   ffprobe finds sound, `-c:a aac -b:a 160k -af
   "volume=enable='lt(t,0.4)':volume=0,afade=t=in:st=0.4:d=0.05"`. 160 kb/s is
   the recorder's own AAC default (`man gpu-screen-recorder`, `-ab`). The
   copy replaces the file only when ffmpeg succeeds; without ffmpeg or
   ffprobe nothing changes.
7. **Stopping does not wait for the finalize step.** The supervisor releases
   the flag, its PID files and the webcam as soon as the recorder exits, then
   finalizes and sends the saved notice. The finalizing copy is a hidden file
   beside the recording, renamed over it, so a synced or watched folder never
   sees it half written. The stop waits for the recorder
   alone, so a long finalize never trips the 5 s force-stop. Once released,
   the supervisor's EXIT trap leaves the files alone: they may already be the
   next recording's.

## Not done, and why

- **The `-ipc` socket and `gsr-cli`** (6.0.0 and later), which the
  recommendation named: SIGUSR2 works on every version since 4.1.11 and the
  flag records the state. The socket returns a saved file's path, which a
  regular recording already knows (`-o`). Replay needs the socket (any
  length of save), so its plan takes it.
- **Pausing a sound recording**: `haseen capture audiorecord` is ffmpeg, which
  has no pause; SIGSTOP would stall PipeWire's stream. The pill shows no
  pause button for sound.
- **Omarchy's 0.1 s trim and its -14 LUFS loudness normalization**: the owner
  chose faststart and the pop only. Normalization changes what was recorded,
  and the trim snaps to a keyframe under stream copy.
- **A pause button in the toolbar**: the pill and the key cover it; the
  toolbar's recording row stays stop and close (plan 241).

## Evidence (2026-12-14)

- Live on luna, gpu-screen-recorder 6.2.3 with haseen's own arguments (`-c mp4
  -k auto -f 60 -fm cfr -fallback-cpu-encoding yes -a default_output -ac aac`)
  on a 64×64 region: 1.5 s, paused 2 s, 1 s, then SIGINT saved 2.38 s; paused
  after 1.5 s and stopped while paused saved 1.44 s. The paused time is not in
  the file, and stopping while paused saves.
- `tests/test-trigger.sh` 289/289. Against `main`'s recorder, 17 of the new
  checks fail: finalize, the index flag, the 400 ms mute, `--pause` with
  nothing running, the dry run, pause and resume with their signals,
  the flag's lines and the moved start, the notices, and the saved notice
  coming after the finalize step.
- `tests/test-capture-toolbar.sh` 75/75: `Model.pausedAt`,
  `Model.recordedSeconds` and `Model.pauseCommand` in Qt's engine, and the
  real engine reading a flag paused a minute in as "1:00" with the clock
  stopped.
- The pill's button is not driven in a test: offscreen has no layer-shell
  backend for the pill's window (the test's existing note). The live pill on
  luna is an owner check.
