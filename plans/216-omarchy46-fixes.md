# Plan 216: The fixes Omarchy 4.6 made in code haseen ported

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: LOW. Each fix is small and has its own test. What a user can see
  change: the bar clock and the calendar catch up right after a resume; the
  weather fills in as soon as the network is up; Wi-Fi bars stop flipping
  between two counts; the audio panel no longer lists an empty headset jack;
  a Wine tray icon answers a double-click and a right click (and its menu
  opens on a monitor left of the origin); a bare capture click snaps on any monitor;
  `tsl`/`hsl` pass the whole command. The rest is not visible. Keeping a
  copy after its app closes is a new `persist` setting, off by default.
- **Depends on**: 093, 102 and 204 (the Omarchy command ports), 196 (the
  sleep lock), 106 and 166 (the network panel), 179 (weather), 202 (capture)
- **Category**: fixes
- **Planned at**: 2026-12-02, owner decision (below)
- **State**: DONE 2026-12-02 (branch `omarchy46/fixes`; test counts under
  Evidence)

## Decision (owner, 2026-12-01 and 2026-12-02)

The owner wrote "Omarchy 4.6" and read a survey of v4.6.0-rc2. Asked "Which
parts of Omarchy 4.6 should haseen take on?", the owner chose "Compatibility
(Recommended)", "Desktop features" and "Agents / local models". "System
tuning" was not chosen. Asked "Start now from rc2, or wait for 4.6.0 final?",
the owner chose "Start now on rc2 (Recommended)". On 2026-12-02, after the
wave 1 audit, the owner wrote "go until you finish everything".

This plan goes through the "## Fixes" section of the rc2 release notes
(`v4.6.0-rc2.md` in the survey directory) and asks, for each fix, whether
haseen has the same bug, either in code it ported from Omarchy or in its own
equivalent. A fix is made only where a test fails without it. These are bug
fixes in plugins and commands the owner already has on by default (clock,
calendar, weather, network, audio, tray, the capture picker), so nothing new
is turned on. One is not a fix but new behaviour: keeping a copy after its
app closes changes what closing an app does to the clipboard, so it ships
off behind haseen.clipboard's new `persist` setting (Problem 6), as the wave
2 rule asks of new 4.6 behaviour that CLAUDE.md does not approve. Two
candidates need more than a fix and are left to the owner (below).

Skipped as other plans' work: battery (plan 213), idle and the screensaver
(plan 214), the lock (plans 207 and 210), stranded workspaces (plan 212).
The pull requests open when this started, #166, #167, #168, #169 and #170,
were read (`gh pr diff`). None of them touches a file this plan changes
except `NOTICE.md`, where each adds its own row. #166, #170 and plan 215's
#171 merged meanwhile; this branch is rebased on them.

## Candidates

Every upstream commit was read with `git show <commit>` in the read-only
Omarchy clone, tag `v4.6.0-rc2`. "main" is haseen's `origin/main` at
`b53dd355`, where this work started; none of the cited files changed up to
`bed6bfca`, the base the branch is rebased on.

| Upstream fix | Omarchy commit | haseen code | Verdict |
|---|---|---|---|
| Bar clock behind after a clock or timezone change (#20255) | merge 0f240028b (9ffdab639 WallClock.resync, 0eaa278b3 the timer) | `haseen.clock/Widget.qml:34` and `haseen.calendar/Panel.qml:89` on main: Quickshell `SystemClock` | **Fixed.** Same bug (Problem 1) |
| Weather and update status refetch when the network comes online (#18083) | 7bec2a589 | `haseen.weather/Service.qml:382` (port of Omarchy's weather; 15-minute timer, first run at start) | **Fixed** for weather. `haseen.updates` left (Problem 2) |
| Wi-Fi bars that agree (#18091) | 9305a184f | `haseen.network/Model.js:19` (port, `NOTICE.md:70`) | **Fixed.** Same formula (Problem 3) |
| Unplugged microphones out of the audio panel (#18725) | eda4adb32 | `haseen.audio/Panel.qml:27,202` (port, `NOTICE.md:31`); `omarchy-audio-sink-availability` (plan 093 port) | **Fixed**, inputs and outputs (Problem 4) |
| Quake console on the key above Tab (#17708) | 6adb5fee8 | `share/haseen/default/hypr/binds.lua:304-305` binds `SUPER + code:49` already | **Not affected** |
| Mute Hyprland's system bell (#17152, #18047) | c019850d7, 598e4ebc5 | `share/haseen/default/hypr/looknfeel.lua:120` (port of Omarchy's looknfeel): no `bell_sound` (`grep -c bell` prints 0) | **Fixed**, guarded as 4.6 does (Problem 5) |
| Animations off when Hyprland renders on the CPU (#17035) | cfd8106fa | none. Plan 204 answers `omarchy-hyprland-software-rendering` as inert ("haseen draws no blur", `commands.tsv`) | **Same gap for animations, not fixed** (left to the owner, below) |
| Overlays on the focused monitor after monitor changes (#20543, #20622) | 1298c0e27 | `share/haseen/shell/shell.qml:60-66,93` and nine services (`grep -rn focusedMonitor share/haseen/shell`) read `Hyprland.focusedMonitor` when they open | **Exposed, not proven** (left to the owner, below) |
| Clipboard selection kept when its app closes (#20762) | bc3d44bd7 | `haseen.clipboard/Service.qml:36` on main: `wl-paste --watch cliphist store` only | **Ported, off by default** behind `persist` (Problem 6) |
| Wine tray icons answer a double-click and a right click (#18597) | e1266465d | `haseen.tray/Widget.qml:102` and `TrayItem.qml:51` on main (port, `NOTICE.md:26`) | **Fixed** (Problem 7) |
| Snap a bare capture click on any monitor (#19030) | 1b38e5831 | `share/haseen/omarchy/bin/omarchy-capture-region:51,63` on main (port) | **Fixed** (Problem 8) |
| tdlm escapes what it queues (#18822) | 0f152103e | `functions.sh:336,433` on main quote with `printf %q` already | **Not affected** |
| eff opens no editor on a cancelled pick (#18821) | 25724bb46 | haseen defines no `eff` (`grep -rn eff share/haseen/default/shell` prints nothing) | **Not affected** |
| notification-send `--help` prints usage (#18819) | 49e538be5 | `omarchy-notification-send:18` calls `omarchy_help`, which looks only at `$1` (`share/haseen/omarchy/lib.sh:77-86`) | **Not affected** |
| Every swarm pane gets the whole command (#18818) | aed3b574f | `functions.sh:357,453` on main: `cmd="$2"` | **Fixed** (Problem 9) |
| Keyboard and input-method errors translated (#18815) | f1afc61ed | haseen ports no `typing_setup.py`; `omarchy-setup-input` installs the engine and opens fcitx5-configtool (its header, lines 2-8) | **Not affected** |
| tailscale-send `-h/--help` (#18806) | 3b717fad3 | `omarchy-tailscale-send:25` handles both | **Not affected** |
| Quit ChatGPT before removing it (#18799) | e5fb78ae7 | `omarchy-remove-ai-chatgpt:32` on main removes the package and asks to delete `~/.config/Codex` with the app running | **Fixed** (Problem 10) |
| Exit 1 when a command needing an argument runs bare (#18797) | 84c4c5586 | haseen's router `share/haseen/omarchy/bin/omarchy:91` execs the command, so its own status stands; it shows no help in its place | **Not affected** |
| Clipboard paste with no history file (#18794) | 41cb6438b | `omarchy-clipboard-paste-text:56` reads `cliphist list 2>/dev/null` and exits 1 without a word on no entry | **Not affected** |
| Unknown omarchy-snapshot subcommand (#18792) | dd0de87cd | `omarchy-snapshot:70-72` prints usage and exits 1 already | **Not affected** |
| Background name on its own line (#18790) | 61d7530f0 | `omarchy-theme-bg-current:21` uses GNU sed, which never sees the line's newline (perl's `$` matched before it and `[^.]+` ate it) | **Not affected** |

## Problem and fix

1. **Clock.** A Quickshell `SystemClock` arms a `QTimer` for the next whole
   minute (`src/core/clock.cpp`, `schedule()`, at quickshell 2b4501a, the
   build installed here, `quickshell 0.3.2.r7.g2b4501a-1`). Qt's timers count
   on the monotonic clock, which stands still while the machine sleeps, so
   after a resume the label keeps the old time until the countdown ends, up
   to a minute later. The calendar's clock ticks hourly (`Panel.qml:89`), so
   its today can be an hour late after a sleep across midnight. A new
   timezone has the same wait. The only way `SystemClock` offers to re-read
   is turning it off and on (`setEnabled` calls `update()`). Fix: a
   `ClockSync` singleton in `qs.Haseen` registers the IPC target `clock`
   with `resync()`. The clock widget and the calendar turn their clock off
   and on when it fires. `haseen-lock-before-sleep`, which already sees
   logind's `PrepareForSleep(false)` on resume, calls
   `haseen shell ipc clock resync`, and so does `haseen time timezone` after
   it sets the zone. Upstream also catches an NTP step and a timezone set by
   other means through a user timer with `OnClockChange=`/`OnTimezoneChange=`.
   That is rejected here (below).
2. **Weather.** The service fetched at start, retried three times 2.5 s
   apart, then waited 15 minutes (`Service.qml:382`). A slow Wi-Fi join at
   boot or wake left the bar blank that long. Fix, as upstream: `online` is
   `Networking.connectivity === NetworkConnectivity.Full`, and turning true
   restarts the refresh timer, which fetches at once (`triggeredOnStart`).
   `haseen.updates`, the update count, is off by default. It checks every 30
   minutes, not every six hours as Omarchy's widget did, and its minute tick
   adopts any newer result another check cached
   (`haseen.updates/Widget.qml:120-134`). haseen's default update notice is
   `haseen-update-notify.timer`, first run 15 minutes after boot
   (`OnActiveSec=15min`). So it is left as it is.
3. **Wi-Fi bars.** `wifiIconFor` cut NetworkManager's strength into 20 %
   buckets (`Model.js:19`). NetworkManager computes that strength two ways:
   scan results map -100..-40 dBm onto 0..100, and the connected access
   point's refresh uses dBm + 120. So a -50 dBm link read 83 (four bars)
   after a scan and 70 (three) between scans. Fix: upstream's cut-offs (60,
   50, 40, 15).
4. **Audio.** The panel listed every PipeWire source and sink
   (`Panel.qml:27,202`), so a headset jack with nothing plugged in showed as
   a microphone to pick. haseen's port had dropped Omarchy's sink
   availability, so unplugged outputs showed too. PipeWire's nodes do not
   carry port availability. Fix: `omarchy-audio-sink-availability` takes
   `sources`, as 4.6's does, and reads pactl in the C locale, because pactl
   translates "Name:", "Ports:" and "not available". The panel runs it for
   sinks and sources every 5 s while it is open (`// haseen:sample`; the
   panel exists only while open) and leaves out a device whose ports are all
   unplugged. The current device always stays. Nothing is hidden before the
   first answer. One more thing follows from using the port: with a speaker
   tuning on, the physical speaker behind it is reported unavailable, as in
   Omarchy, since picking it bypasses the tuning.
5. **Bell.** Hyprland 0.57 plays a sound for every xdg-system-bell ring, and
   terminals forward each BEL there. Fix: `misc.bell_sound = "none"` where
   `hl.get_config("misc.bell_sound")` exists, otherwise unset, as upstream's
   second commit does for an older compositor. This laptop runs Hyprland
   0.56.2 (`pacman -Q hyprland`), which has no such option, so the line does
   nothing until 0.57 arrives.
6. **Clipboard.** On Wayland the selection lives in the app it was copied
   from, so closing that app empties the clipboard. Ctrl+V pastes nothing,
   although ALT + V's history still has the copy. This is how Wayland
   works rather than a bug, and keeping the copy changes it, so it ships off:
   haseen.clipboard's new `persist` setting (manifest default `false`),
   read when the service starts, like `maxItems`. The watchers run
   `watch.sh` per change with the setting as an argument. Off, `watch.sh`
   is the old `cliphist store` for every change and keeps no record. On, a
   copy is stored as before and the id of the newest history row is
   recorded. When wl-paste reports the clipboard empty
   (`CLIPBOARD_STATE=nil`) and `wl-paste --list-types` agrees, that row is
   offered again with `wl-copy`, which keeps serving it. Nothing is offered
   after a sensitive copy, or when that row is no longer the newest (deleted
   or wiped from the history). A lock keeps the text and image watchers from
   both offering it, and wl-copy does not inherit the lock. Turning the
   setting off drops the record, so turning it on later cannot bring back a
   copy from before. Upstream does the same from QML with its own JSON
   history.

   The limit, stated plainly: wl-paste 2.3.0 (the version installed, and
   Arch's current one) reports only `data`, `sensitive` and `nil`. Its man
   page documents a `clear` state for `wl-copy --clear`, but the binary
   never sets it (`strings -n 3 /usr/bin/wl-paste` lists `nil`, `data` and
   `sensitive`, no `clear`). So with `persist` on, `wl-copy --clear` or an
   auto-clear timer looks exactly like an app closing, and the last copy
   comes back. Only a copy that wl-paste marks sensitive is kept out: a
   password manager's (`x-kde-passwordManagerHint`) or one made with
   `wl-copy --sensitive`. A script that copies a secret and wants it gone
   later must copy it with `--sensitive`. The manifest's description says
   so. A future wl-paste that does send `clear` gets cliphist's own handling
   and nothing offered again.
7. **Wine tray.** A right click on an item with no D-Bus menu did nothing
   (`Widget.qml:102` showed only `hasMenu` items), and Wine needs two
   activates in quick succession to see a double-click. Fix: `Items.js`'s
   `activatesOnDoubleClick` (upstream's, Wine items only) drives a second
   `activate()` on a double-click. A menu-less item runs the new hidden
   `haseen bar tray menu <id>` (`bin/haseen-bar-tray-menu`), upstream's
   `omarchy-tray-context-menu`: find the item by Id over D-Bus, refuse when
   two items or a silent Wine app could share it, and ask for
   `StatusNotifierItem.ContextMenu` at the pointer. Every `busctl call` ends
   its options with `--` before the bus name: busctl reads anything after
   `call` that starts with a dash as an option, so a pointer on a monitor
   left of the origin failed with `unrecognized option '-5'` (busctl 262),
   and a name such as `--host=...` would be taken as one. haseen does not install
   xrandr, which upstream adds to its base packages. Without it the pointer's
   layout position is used, which is right on a monitor at scale 1. The
   Battle.net window rule in upstream's commit is not ported: haseen has no
   Battle.net rule.
8. **Capture click.** `omarchy-capture-region` built its rectangles from the
   focused monitor's workspace only (`:51,63`), but slurp spans every output.
   So a bare click on another monitor snapped to nothing and captured a
   1x1 region. Fix, as upstream: every laid-out monitor and the windows of
   every visible workspace, and no rectangle for a mirroring monitor.
9. **tsl/hsl.** `cmd="$2"` (`functions.sh:357,453`) dropped every word after
   the first, so `tsl 3 claude --resume` started a bare `claude` in each
   pane. Fix, as upstream: one argument is typed as written; several are
   quoted with `%q`. One helper, `_haseen_sl_command`, serves both
   multiplexers.
10. **ChatGPT removal.** The app rewrites `~/.config/Codex` while it runs, so
    `--purge` deleted the directory and the running app wrote it straight
    back. Fix: `quiet pkill -x ChatGPT` first, as the Amp and Claude removals
    already do. A dry run prints it.

A test change outside the fixes: `tests/test-sleeplock.sh`'s order check
failed about one run in six on main too (6 runs, 1 failure), because the
first inhibitor starts in the background and could log after the lock call.
The fake `dbus-monitor` now waits 0.3 s before announcing the sleep, and the
order checks leave out the clock resync, which runs alongside the new
inhibitor in no fixed order (10 runs, 0 failures). The resync gets
`timeout 3`, so a shell that hangs on it cannot hold up the next sleep's
lock.

## Left to the owner

- **Animations on a CPU-rendered session (#17035).** The same gap exists for
  animations; haseen draws no blur or shadows. Upstream's fix is a feature: a
  228-line EGL probe of the DRM device Hyprland holds
  (`bin/omarchy-hw-software-rendering`), a session marker, a reload, a toggle
  that keeps animations on, and a one-time notice. A notice is new on-screen
  behaviour that needs the owner's approval, and plan 204 answered the
  command as inert. Proposed as its own plan if wanted.
- **Overlays after a monitor change (#20543, #20622).** Quickshell's monitor
  refresh can overwrite `Hyprland.focusedMonitor` with an answer older than
  the latest `focusedmon` event. `refreshMonitors()` issues `j/monitors` on
  `monitoraddedv2`, and `HyprlandMonitor::updateFromObject` makes a monitor
  focused from that answer's `focused` field (`src/wayland/hyprland/ipc/
  connection.cpp`, `monitor.cpp:39,64` at quickshell 2b4501a). haseen reads
  that value when a panel opens (`shell.qml:60-66,93`) and in nine services.
  The race needs a live hot-plug and cannot be shown in a test here.
  Upstream's fix leaves the overlay's screen unbound so the compositor places
  it. haseen's panels need their screen to sit beside the bar, so the change
  would reach every panel and those services. It should be its own plan,
  checked on a two-monitor machine.

## Rejected options

- **A user timer with `OnClockChange=` and `OnTimezoneChange=`**, as upstream
  ships. It would also catch an NTP step and a timezone set outside
  `haseen time`. Rejected for now: it is a new always-enabled unit (a layer
  change, a migration and doctor coverage) for cases the resume hook and
  `haseen time` mostly cover. It is the natural follow-up if a late clock is
  still seen.
- **Re-arming the clock from QML on a poll.** Breaks the resource rule (no
  polling under 2 s) to cover a once-a-day event.
- **Hiding unplugged devices without pactl,** from PipeWire node properties.
  The nodes carry no port availability. Upstream reads pactl for the same
  reason.
- **Unshifting the current device to the top of the list,** as upstream's
  `availableDevices` does. haseen shows the current device above its list
  and keeps the list's own order; it is only kept from being filtered out.
- **Adding `xorg-xrandr` to a layer** for the tray menu's placement. Package
  defaults are the owner's call. The fallback is exact at scale 1.
- **Restoring the clipboard from QML,** as upstream does. haseen's history is
  cliphist's, kept outside the shell, so the watcher's own command is where
  the copy is.
- **`wl-clip-persist`**: an AUR package, and it would replace the watcher's
  sensitive-copy handling with its own.
- **Shipping the clipboard re-offer on**, as upstream does. It changes what
  closing an app does, and with wl-paste 2.3.0 it cannot tell
  `wl-copy --clear` from an app closing, so it would bring back a copy a
  script cleared on purpose. Off by default, with the limit in the setting's
  description.
- **A switch for `persist` in the clipboard panel.** The manifest setting is
  enough for an opt-in, and a switch would add a string to translate and an
  element to a panel that has no settings row.
- **An engine test of the audio panel's lists.** Its nodes are bound to
  Quickshell.Services.Pipewire, which offers no way to inject fake nodes
  without a PipeWire daemon, so an offscreen run lists no devices. The unit
  tests run `Model.js` under the real engine, and source checks pin the
  panel's wiring to it.
- **Fixing `haseen.updates` the same way as the weather.** Off by default,
  checks every 30 minutes, and adopts newer results from the cache every
  minute (Problem 2).
- **Putting the new checks in `tests/test-omarchy-46.sh`.** Pull requests
  #168 and #169 change that file. They went into the tests that already
  cover each changed file and are untouched by open pull requests.

## Owned paths

`bin/haseen-bar-tray-menu` (new), `bin/haseen-lock-before-sleep`,
`bin/haseen-time`, `share/haseen/shell/Haseen/{ClockSync.qml,qmldir}`,
`share/haseen/shell/plugins/haseen.{audio,calendar,clipboard,clock,network,tray,weather}/`
(the files the diff shows), `share/haseen/omarchy/bin/omarchy-{audio-sink-availability,capture-region,remove-ai-chatgpt}`,
`share/haseen/default/hypr/looknfeel.lua`,
`share/haseen/default/shell/functions.sh`, `NOTICE.md` (one row),
`tests/test-clock-resync.sh` (new) and the checks added to
`tests/test-{audio-panel,catalog,desktop,frame,network-panel,omarchy-45,omarchy-system,shelltools,sleeplock,weather,widgets-b}.sh`.

## Evidence

Each fix's new checks were run against the file as it is on main (copied
back with `git show HEAD:<path>`) and failed, then against the fix and
passed:

| Fix | Test file | On main's code | With the fix |
|---|---|---|---|
| Wi-Fi bars | `tests/test-network-panel.sh` | 93/99 | 95/95 |
| tsl/hsl | `tests/test-shelltools.sh` | 175/177 | 177/177 |
| Capture click | `tests/test-omarchy-system.sh` | 178/181 | 181/181 |
| Audio command | `tests/test-omarchy-system.sh` | 181/183 | 183/183 |
| Audio panel model | `tests/test-audio-panel.sh` | 5/8 (no `parseAvailability`) | 7/7 |
| ChatGPT | `tests/test-omarchy-45.sh` | 282/284 | 284/284 |
| Bell | `tests/test-desktop.sh` | 236/237 | 237/237 |
| Weather | `tests/test-weather.sh` | 116/119 (no second fetch) | 118/118 |
| Clock, resume | `tests/test-sleeplock.sh` | 10/11 | 11/11 |
| Clock, timezone | `tests/test-catalog.sh` | 220/221 | 221/221 |
| Clock, widgets | `tests/test-clock-resync.sh` | 3/6 | 6/6 |
| Wine tray | `tests/test-frame.sh` | 149/157 | 157/157 |
| Tray menu `--` (review) | `tests/test-frame.sh` | 156/159 (the first head's script) | 159/159 |
| Clipboard | `tests/test-widgets-b.sh` | aborts (no `watch.sh`) | 96/96 |
| Clipboard `persist` (review) | `tests/test-widgets-b.sh` | 102/105 (the first head's `watch.sh`) | 105/105 |
| Resync timeout (review) | `tests/test-sleeplock.sh` | 11/12 (the first head's script) | 12/12 |
| Audio panel wiring (review) | `tests/test-audio-panel.sh` | 7/14 (main's `Panel.qml`) | 14/14 |
| NOTICE row | `tests/test-notice.sh` | 3/4 | 4/4 |

Gates: `tests/run.sh --affected origin/main` selects 79 files (the `qs.Haseen`
qmldir line widens it), run in three lanes on the rebased branch: the five
VAPT files and test-capture-upload from the worktree's real path, 954/954;
the other 73 from a short `bwrap` bind of the worktree, because a T3
worktree's long path breaks Unix socket names (test-compat-ipc failed 12
checks from the long path and passes 13/13 from the short one, as on main),
3411/3411 and 4910/4911. The one failure was this plan's own weather check,
which counted fetches and lost to a start that fetches once or twice; it now
waits for the start to go quiet before the network comes back, and passes
118/118 in four runs in a row (116/119 on main's `Service.qml`).
`tools/lint.sh`: lint OK (its first run caught `mkdir -p -m` in `watch.sh`,
SC2174, and test-shell caught the audio panel's sampler gated on `true`;
both fixed). `tools/check-docs.sh`: check-docs OK.

## Review

The independent review of pull request #172 (Claude Sonnet 5.5) asked for
changes. Its should-fix: the clipboard re-offer shipped on, against the wave
2 rule, and did not honour a clear. wl-paste 2.3.0 never sets
`CLIPBOARD_STATE=clear` (checked above), so after `wl-copy --clear` or an
auto-clear timer the watcher saw `nil` and brought the copy back; the test
passed only because its fake cliphist handled a `clear` state wl-paste never
sends. Fixed: the re-offer runs only with the new `persist` setting on (off
by default), turning it off drops the record, the false `clear` claims in
`watch.sh`, `Service.qml` and this plan are corrected, the limit is stated in
Problem 6, the setting's description and the owner steps, and the fake
cliphist and wl-paste now model only the states wl-paste 2.3.0 sets (`data`,
`sensitive`, `nil`). New checks: with the setting off a `nil` never re-offers
and nothing is recorded; with it on it does, except after a sensitive copy,
when the entry is gone, or for a record left from before it was turned off.

Its nits, all taken: every `busctl call` in `haseen-bar-tray-menu` ends its
options with `--` (which also fixed a menu on a monitor left of the origin,
whose negative coordinate busctl rejected); the resume-time clock resync
gets `timeout 3`, with a check that a hung resync no longer holds up the
next sleep's lock; and the audio panel's wiring is pinned by source checks,
since an engine test cannot fake PipeWire nodes (Rejected options). The
branch also merged `main` after #168 and #169, keeping both sides' rows in
`NOTICE.md`.

## Owner steps

- After `haseen update` on IO and luna, reload the shell. The clock catches
  up after the next resume, the weather when the network next comes up.
- Optional, off by default: to keep a copy after the app it came from
  closes, set haseen.clipboard's `persist` to true in
  `~/.config/haseen/shell.json`
  (`"plugins": {"haseen.clipboard": {"settings": {"persist": true}}}`) and
  reload the shell. With it on, `wl-copy --clear` brings the last copy back
  (wl-paste 2.3.0 cannot tell it from an app closing), so scripts that copy
  secrets should use `wl-copy --sensitive`.
- Optional: `haseen install package xorg-xrandr` so a Wine tray menu opens exactly at
  the pointer on a monitor at a scale other than 1.
- Decide whether the two items under "Left to the owner" get plans of their
  own.
