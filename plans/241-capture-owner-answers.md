# Plan 241: capture toolbar and notices, the owner's answers

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. The toolbar, its service and the countdown are in
  `haseen.capture`, which ships off; the notices change in three capture
  scripts. Each behaviour has a check that fails on `main`.
- **Depends on**: 150 154 202 233
- **Category**: quality of life
- **Planned at**: 2026-12-08, owner decision (below)
- **State**: DONE 2026-12-08 (branch `plugins/capture-owner-answers`)

## Decision (owner, 2026-12-08)

The owner asked earlier in the plugin upkeep batch:

> reaudit all of the plugins and do easy wins and QoL changes

The re-audit left questions for the owner (plan 233's "Left for the owner",
items 1 to 5). After that batch merged, the owner said:

> lets finish it tonight so we install cachyos towomrrow

The coordinator then asked four multiple-choice questions, and the owner ticked
every option. This plan builds the capture items.

Question: "Capture: which of these should I build tonight?"

- "Stop closes the toolbar": "Stopping a recording from the toolbar closes
  it, as starting does. Today it stays open on its idle bar until Esc."
  Ticked (owner, 2026-12-08).
- "Open button on saved notices": "The "saved" notices for screenshots and
  recordings get an Open action (xdg-open), as Omarchy 4.6's do." Ticked
  (owner, 2026-12-08).
- "Reword 'Run it again to stop'": "The start notice says how to stop in
  words that fit the toolbar, PRINT and the controller, not command-line
  wording." Ticked (owner, 2026-12-08).
- "Delay countdown": "A small countdown in the recording pill's spot during a
  3, 5 or 10 s delay (a new on-screen element, only during the delay)."
  Ticked (owner, 2026-12-08).

Question: "Theme generator and the capture delay: which of these should I
build tonight?"

- "Reopen shows pending capture": "Reopening the toolbar during a capture
  delay shows the pending capture, with Esc to cancel, instead of cancelling
  it (about 30 lines)." Ticked (owner, 2026-12-08).

The other options of these two questions (the theme generator's) belong to
plan 242. Opus builds and Sonnet reviews, as the owner chose for haseen.

## What changed

`P` is `share/haseen/shell/plugins/haseen.capture`.

### Stopping from the toolbar closes it

Space, the Stop button and the controller's Start or Guide stopped a recording
and left the toolbar on its idle bar (`main`'s `P/Panel.qml:103-108`, `:138-139`,
`:160-161`). All three now go through `stopRecording()`, which stops and
closes (`P/Panel.qml:110-115`), as a started capture already closes
(`P/Panel.qml:126-127`). The pill's own Stop and the Guide button with the
toolbar closed are unchanged.

### An Open button on the saved notices

Omarchy 4.6's "Recording saved" has actions (Omarchy's tag v4.6.0-rc2,
`bin/omarchy-capture-screenrecording:528-531`). haseen's helper for an action is `haseen notification send
--exec` (`bin/haseen-notification-send:30`, `:172-174`), a freedesktop action it
waits on and then runs. Each capture script gets a `notify_saved FILE ...`
beside its `notify` (`bin/haseen-capture-screenshot:79-89`,
`bin/haseen-capture-screenrecord:51-61`, `bin/haseen-capture-audiorecord:44-54`)
that sends the notice with an "Open" button running `xdg-open FILE`. Because
the helper waits on the button, it runs in the background with stdin, stdout
and stderr closed: `haseen capture screenshot` prints the saved path and a
caller reading it (`$(haseen capture screenshot)`) must not wait on the toast,
and a recording's `--stop` waits for the supervisor to end
(`bin/haseen-capture-screenrecord`'s `stop_recording`), which must not wait on
it either. The notices that change: "Screenshot saved" (`:424`), "Screen
recording saved" (`:165`), "Sound recording saved" (`:142`).

### The start notices say how to stop

"Run it again to stop" was command-line wording. The new bodies name the ways
that stop what started the recording:

- screen: "Stop it as you started it: PRINT then Space, ALT + PRINT, or the
  controller's Guide button" (`bin/haseen-capture-screenrecord:157`);
- sound: "Stop it as you started it: PRINT then Space, or the controller's
  Guide button" (`bin/haseen-capture-audiorecord:136`).

PRINT opens the toolbar while haseen.capture is on, and Space in it stops
(`share/haseen/default/hypr/binds.lua:166`); ALT + PRINT toggles a screen
recording (`:169`); the Guide button stops one while the controller listener
runs (`P/Service.qml`'s `padLine`). A sound recording starts only from the
toolbar, so its notice leaves ALT + PRINT out. Both catalogs carry the new
strings and drop the old one.

### The delay's countdown

With a 3, 5 or 10 s delay the toolbar closed and nothing showed until the
capture. The service now keeps `pendingUntil`, `countdown` and
`countdownScreen` (`P/Service.qml:35-37`): the capture's time, the whole
seconds left and the screen focused when the capture was asked for (the one
Output, Window and Region capture), set once as the pill's screen is.
`Model.countdownLeft` and `Model.countdownNext` (`P/Model.js:200-217`) count
down and drop to 0 at `COUNTDOWN_CLEAR_MS`, 300 ms before the capture, the
same floor the toolbar's own close gets (`Model.waitMs`), so the countdown is
off the screen before grim or the snap tool grabs it. One single-shot
`// haseen:ui-timeout` Timer (`P/Service.qml:188-196`) is armed for the next
change only while a capture waits: 1 s, then 0.7 s for the last second.

`CountdownWindow.qml` (new) shows it in the recording pill's spot, beside the
bar, with the delay's timer mark and the seconds in the pill's mono title size.
The service's LazyLoader creates it only while `countdown > 0`
(`P/Service.qml:230-237`). It takes no keyboard and, unlike the pill, no
pointer either (`mask: Region {}`, as `share/haseen/shell/FrameEdge.qml:33`):
it has no button.

### Reopening during the delay shows the waiting capture

Plan 233 cancelled the capture when the toolbar reopened during the delay. Now
the reopened toolbar shows it: the bar is the capture's mark, its countdown and
a cancel button, with close (`Model.rows` returns `[["cancel", "close"]]`
while `pending`, `P/Model.js:261-267`; the bar at `P/Panel.qml:633-662`); the
hint reads "Cancel · Esc cancels the capture". Escape or B cancels it and
leaves the toolbar on its idle bar (`back()`, `P/Panel.qml:131-139`: the
options card first, then the waiting capture, then the toolbar); the cancel
button does the same. While it waits the controller only moves the cursor,
presses and goes back (`Model.padAction`, `P/Model.js:400-401`).

The toolbar must still never be in its own capture. When the countdown leaves
the screen with the toolbar open, the toolbar closes itself
(`onCountdownChanged`, `P/Panel.qml:217-221`), 300 ms ahead of the capture.
`cancel()` drops `pending` before the countdown, so a cancelled capture keeps
the toolbar open. In those last 300 ms, or for a capture with no delay (which
waits only the 300 ms floor and has no countdown), reopening still cancels the
capture as plan 233 did (`P/Service.qml:44-45`).

## No visual clutter

The countdown is a new on-screen element. The owner approved it by ticking
"Delay countdown", whose description named it "a new on-screen element, only
during the delay" (owner, 2026-12-08). It exists only while a delay runs,
leaves before the capture, takes no input, and sits where the recording pill
sits, so it adds no new place on the screen. The reopened toolbar's waiting
bar replaces the idle bar's controls rather than adding to them. The Open
button is on a notice that already showed.

## Rejected

- **Omarchy's Cut action and the length and size in the notice body**
  (v4.6.0-rc2 `bin/omarchy-capture-screenrecording:528-531`). The owner's
  option names an Open action; haseen has no `omacut`.
- **Running `haseen notification send` in the foreground.** It waits on the
  button until the toast closes, which would hold the screenshot's printed
  path and the recorder's stop for as long as the toast stays.
- **Naming the pill or the bar's red dot in the start notice.** haseen.capture
  ships off, so by default there is no pill, and the privacy dot can be
  turned off; the notice would point at something that may not be there.
- **Choosing the notice's words by how the recording started** (a toolbar
  flag in `Model.startCommand`). It changes the commands and every caller for
  one sentence; "as you started it" says the same thing.
- **Naming the Guide button only when the controller setting is on.** The
  script would have to read the plugin's settings; the sentence already
  limits itself to the way the recording was started.
- **Tying the countdown to the `pill` setting.** That setting is about the
  recording pill; without the countdown a delayed capture gives no sign.
- **A 1 s Timer only.** With ticks on whole seconds the countdown would leave
  the screen at the same moment the capture starts. The single-shot Timer
  takes one shorter step (0.7 s) to leave 300 ms ahead.
- **Esc closing the toolbar as well as cancelling.** Escape steps back one
  level everywhere else in the toolbar (the card, then the toolbar); after a
  cancel the idle bar is there to capture again without the delay.

## Tests

Each new check was run against `main`'s code (a detached worktree of
`origin/main` with this branch's three test files): 27 checks failed there
(564/591), among them every new one below.

- `tests/test-capture-toolbar.sh`: six Model units (the waiting rows,
  home, cancel's action and label, the controller while waiting, the countdown
  and its next change); the engine probe gives the harness window a
  `closeRequested` signal so the toolbar's close requests can be counted, and
  checks that starting and stopping from the toolbar close it, that the
  reopened toolbar shows the waiting capture, its countdown and the Escape
  hint, that Escape cancels and keeps the toolbar on its idle bar, and that an
  open toolbar closes as the countdown leaves, while the capture still waits;
  the sound recorder's start wording and its saved notice's Open button.
- `tests/test-trigger.sh`: the screen recording's start wording; a stub
  notification server that shows every notice and clicks the action of one
  that has it, so the saved notice's Open button is shown and runs
  `xdg-open` on the video.
- `tests/test-omasnap.sh`: a saved screenshot prints only its path (the
  backgrounded notice does not hold the output) and its notice has the Open
  button.

The three files together: 586/586. `tools/lint.sh`, `tools/check-docs.sh`
and `tools/i18n.py check` pass.

Seen offscreen: the reopened toolbar's waiting bar (the capture mark, "5", the
cancel and close buttons, the hint "Cancel · Esc cancels the capture") and the
countdown pill (the timer mark and "5"), rendered from a Quickshell harness
with `QT_QPA_PLATFORM=offscreen` and `grabToImage`; the pill's PanelWindow
replaced by a FloatingWindow there, since offscreen has no layer-shell backend.

## Owner steps

None. haseen.capture stays off until `haseen plugin enable haseen.capture`;
the notices change for everyone after `haseen update`.

## Review follow-up

Sonnet's review asked for two changes, made by the coordinator in one commit:

- The saved notice with its Open action was started as a background job
  (`&`). A job starts with SIGINT ignored, so `haseen-notification-send`
  could not close its `notify-send`, and a toast whose close never comes (held
  under quiet, a shell reload) kept both processes alive. All three scripts
  now start it with `setsid -f timeout 120`, in its own session and bounded.
- The kept branch "reopening with no countdown showing cancels the capture"
  (`Service.qml` `onPanelOpenChanged`) had no test. `tests/test-capture-toolbar.sh`
  now starts a capture with no delay, reopens, and expects it cancelled; the
  check fails with that branch removed (73/74) and passes with it.
