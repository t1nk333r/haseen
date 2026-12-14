# Plan 294: instant replay, the last minute of the screen on a key

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: LOW. Off by default: nothing runs until `haseen toggle replay
  on` enables `haseen-replay.service`. While on, it holds about 110 MB of
  memory and a hardware encoder while the computer is plugged in. A screen
  recording stops it while it records, and it starts again after. The
  privacy dot shows a ring while it runs.
- **Depends on**: 189 (peripheral batteries), 241 (the saved notice), 261
  (the toggle's shape), 291 (the workflow's decisions, the finalize step),
  292 (the notice's buttons), 293 (the folder record)
- **Category**: desktop, capture
- **Planned at**: 2026-12-14, owner request (plan 291, "The request, and the
  workflow decided")
- **State**: DONE 2026-12-14 (tests below; turning it on on luna is an owner
  step)

## The request

The last of the four pieces plan 291 records. The owner's answers that
apply here: 60 s ("60 s"), stopped on battery with one notice each time
("Stop, notify once"), a mark of its own on the privacy dot ("Yes, a
distinct dot"), and CTRL + ALT + PRINT to save. The recommendation's "off
until turned on" stands: nothing records quietly by default.

## What it does

1. **`haseen toggle replay on|off|toggle|status`** enables or disables
   `haseen-replay.service`, as `haseen toggle automount` does its unit
   (plan 261): the state is the unit's link in
   graphical-session.target.wants. Trigger › Toggle has an Instant Replay row.
2. **The service** runs `haseen capture replay run`:
   - `gpu-screen-recorder -w <focused monitor> -r 60 -replay-storage ram
     -bm cbr -q 15000 -a default_output -ac aac -ipc …/gsr.sock`. That is
     60 s in memory at a constant 15 Mb/s (constant, as the man page advises
     for a replay), about 110 MB. It records the desktop's sound and never
     the microphone, at 60 fps with the screen recorder's own encoder
     choices.
   - The `replay` flag (`flags/replay`, its first line the length) exists
     while the recorder runs.
   - **On battery** (a mains supply exists and none is online; a desktop has
     none and counts as plugged in; a mouse's battery does not count, as in
     plan 189) it stops the recorder and says "Instant replay paused" once,
     then "Instant replay is on again" when the power comes back. udev's
     `power_supply` events wake it (`udevadm monitor`); nothing polls, and
     the state is read again once udevadm listens, so a change in between is
     not missed.
   - A recorder that ends by itself (a monitor gone) ends the service, which
     systemd starts again after 5 s. Stopping the recorder gives it 3 s after
     SIGINT, then SIGKILL, so the service never hangs on it.
3. **`haseen capture replay save [SECONDS]`** on CTRL + ALT + PRINT (and the
   menu's Save Instant Replay, and a click on the ring): `gsr-cli
   save-replay` waits for the clip and prints its path. Then
   `haseen capture screenrecord --replay-saved` moves it into the recordings
   folder as `screenrecording-DATE-replay.mp4` under a hidden name until it is
   done, moves the index to the front without the 400 ms mute (the capture
   opened long before), records the folder for the recent captures panel
   (plan 293), and sends "Replay saved" with Open, Trim and GIF. While it is
   off, save says so with a Turn on button. While it is paused, a notice
   says why.
4. **A screen recording stops it**: the recorder's supervisor runs
   `haseen capture replay hold` before it starts (stop the unit, remember
   that it did) and `resume` as it releases (start it again only if it held
   it and the toggle is still on). gpu-screen-recorder-ui does the same by
   default (`suspend_replay_while_recording`).
5. **The privacy dot's ring**: while the flag exists and no recording shows
   the red dot, a hollow ring in the same red (`Privacy.showsReplayRing`); its
   tooltip says "Instant replay keeps the last minute" and "Click the ring to
   save it", and a click saves.
6. **A fix found on the way**: `haseen capture screenrecord --fullscreen`
   fell back to `-w focused` when Hyprland did not answer, which
   gpu-screen-recorder accepts on X11 only ("option -s is required when
   using '-w focused'", luna, 2026-12-14). Both recorders now fall back to
   `screen`, the first monitor, and the dry run says `<focused monitor>`.
   The finalize step's ffmpeg is quiet: its failure keeps the file, and
   `--replay-saved` prints only the path.

## Not done, and why

- **Recording the microphone into the buffer**: it would keep a minute of
  the room at all times.
- **A buffer on disk** (`-replay-storage disk`): the man page warns of SSD
  wear, and a minute fits in memory.
- **Other lengths on keys** (gsr-ui's 1 and 10 minutes): one key, one
  length; `save SECONDS` and the menu cover the rest.
- **Following the focus to another monitor**: the buffer records the monitor
  focused when it started; a restart (toggle, power, a recording) picks
  again.
- **Running the buffer during a recording** with gsr's `-ro`: it would
  record one screen through one process, but the recorder's own options
  (region, window, webcam) differ.
- **Low-power mode on battery** (`-low-power yes`): helps AMD only; the
  owner chose to stop.

## Evidence (2026-12-14)

- Live on luna (gpu-screen-recorder 6.2.3, HDMI-A-1 at 2560×1440):
  - `gsr-cli save-replay 2` after 3.5 s wrote a 3.39 s clip and the whole
    buffer 4.42 s: a save starts on a keyframe.
  - `haseen capture replay run` with a stub notifier and temporary folders:
    the flag read 60, `status` said on, and `save 3` wrote
    `screenrecording-…-replay.mp4` (4.9 s) with the notice "Replay saved
    … · 0:05 · 8.7 MB" and its Open and GIF buttons (Omacut is not
    installed there).
  - After SIGTERM no recorder or udevadm process was left.
  - The first run failed on `-w focused` because the test's own
    XDG_RUNTIME_DIR hid Hyprland's socket, which found the fallback bug
    above.
- `tests/test-trigger.sh` 399/399, covering:
  - the toggle and its unit;
  - save while off (the Turn on button), while paused, a dry run, a bad
    time, and a real save into a dated folder with its notice and folder
    record;
  - hold and resume, including after the toggle went off;
  - the service loop on a fixture power supply, with a fake recorder and
    udev events: plugged in, unplugged (flag gone, recorder stopped, one
    notice even after a second event), plugged in again, stopped (nothing
    left), and a desktop with only a mouse's battery.

  The loop starts with default signal handling, as systemd starts it.
- `tests/test-widgets-a.sh` 95/95: the ring's rule, its reading of
  `Flags.replay`, the click and the flag watch.
- With `main`'s `bin/` and `share/` and these tests, 45 checks fail.
- `tests/run.sh --affected`: 10822/10842. The 20 failures are the ones plan
  291 recorded, in the same files: `test-menu-back.sh`'s long socket path
  (it passes from a short one) and the three VAPT suites, which fail the
  same 19 checks on `main`.
