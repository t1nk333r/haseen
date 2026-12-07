# Plan 221: Lock, notifications, OSD and polkit, as Omarchy draws them

## Status

- **Priority**: P1
- **Effort**: L
- **Risk**: MEDIUM. Every change is visual except three: the lock's
  failure line reads "Authentication failed (N)" (IPC and the tests read it),
  notification lifetimes follow Omarchy's rule, and `haseen theme bg
  set|next`, `haseen theme set` and `haseen theme fetch` start one detached
  ImageMagick run after a background change. The polkit agent's flow calls
  and the lock's PAM and fingerprint logic are unchanged and their tests
  pass unchanged apart from the failure line's words.
- **Depends on**: 025 (haseen.pager), 079 (the OSD kinds), 103 and 117 (the
  lock field), 115 (Theme in Omarchy's vocabulary, `BorderRing`), 141 (one
  font, Omarchy's type roles), 207 and 210 (the lock shake and its wiring),
  214 and 217 (the screensaver, the lock tests' PAM wait)
- **Category**: shell, overlays, theme
- **Planned at**: 2026-12-06, owner decision (below)
- **State**: DONE 2026-12-07 (branch `polish/overlays`, on `main` at
  `02bb006e`; test counts under Evidence)

## Decision (owner, 2026-12-06)

The owner asked "/unslop rewrite and redisgne and give me a polished shell
akin to omarchy". Asked which job (polish pass against Omarchy, redesign
selected surfaces, full shell rewrite, unslop the text), the owner answered
"all 4". Asked whether the rewrite also replaces the host, the owner
answered "keep it": every visible surface is rebuilt, and the host, the
plugin manifest and schema, every IPC target and signature, config keys and
the Omarchy/DMS compat stay.

Asked which Omarchy choices that conflict with earlier rules should change,
the owner chose only **"Lock on blurred wallpaper"**. Not chosen: "Remove the
lock clock", so the lock keeps its clock and date. The owner's key chords,
the list launcher and "no dimmed backdrop behind the menu, launcher and
pickers" stay. Workers: "Opus builds, Sonnet reviews (Recommended)".

This plan is the overlays part of that batch: the lock, the notification
cards, the OSD and the polkit prompt. The reference is Omarchy 4.6 at
`v4.6.0-rc2` (the clone's tag, merge c3bc97e5a), which haseen already
follows for the lock (plans 203-217), checked against Omarchy 4.5's
installed shell (`pacman -Q omarchy`: `omarchy 4.5.0-3`).

## Problem

The overlay audit (Part A, written over 43ffde43 and rechecked here on
`02bb006e`) found twenty differences. Those this plan fixes:

1. **The lock has no wallpaper.** Omarchy draws the wallpaper through a live
   MultiEffect blur (`shell/plugins/lock/LockView.qml` at `v4.6.0-rc2`,
   :119-150: blur 1.0, blurMax 128, blurMultiplier 1.25, contrast -0.08).
   haseen painted `Theme.background` (`haseen.lock/LockView.qml` on
   `02bb006e`, `color: Theme.background`). haseen runs on Qt's software
   renderer, which has no MultiEffect, and §6 said "no blur".
2. **The lock field.** Omarchy's outline is always border-active, or
   border-error after a failure, through the border spec with its gradient
   (:43-45); haseen used `lock.border` while unfocused and a flat colour. No
   2 px cursor (:208-213). Strings "Password" and "Wrong password" where
   Omarchy says "Enter Password" and "Authentication failed (%1)"
   (`default/i18n/en/shell.json` at the tag, lines 408-411). A reader that
   kept failing just vanished; Omarchy crosses its glyph out in text-error
   and says "Fingerprint reader unavailable" 18 px under the field
   (:261-294). The clock and date pushed the field about 60 px below centre.
3. **Notification cards** (haseen.pager, the default daemon): a grey 1 px
   border, red for a critical card, where Omarchy uses the [notifications]
   border spec max(1, space(2)) wide with its gradient for every card
   (`shell/plugins/notifications/Toast.qml` :244-252); the title at
   subtitle size, the body at body size in plain foreground, the time in
   muted (Omarchy: title at font.title bold, body at font.title darker 1.15,
   time at bodySmall darker 1.4, :76-77, :427-440, :493-501, :545-562); a
   bordered close button; buttons as rounded pills behind a "More" overflow
   (Omarchy: a hairline-split bar, three to a line, :567-625,
   `DeedButton.qml`); a slight-overshoot curve [0.21, 1.02, 0.73, 1] over
   320 ms both ways and a 30 px drop (Omarchy: Style.easeOut, 250 ms in,
   200 ms out, space(24) of travel both ways, `Service.qml` :466-471,
   :825-834); decks gap*2 = 12 apart (Omarchy space(11), :561); a sender's
   timeout cut to 30 s but never raised to the urgency's floor (Omarchy:
   `Math.min(30000, Math.max(base, requested))`, :158-168); 380 px unscaled
   and 12 px from the edge (Omarchy space(380) and Style.gapsOut, :75,
   `Delivery.js` :87-100). haseen.notifications, the fallback, had its own
   older card (a header row, a 36 px image, pills) and 5 s for everything.
4. **OSD**: the glyph at heading (16) in a fixed column, a pill-shaped bar
   on `surfaceAlt`, the percent at body size, gap*2 = 12 everywhere, a flat
   border, Font Awesome mic/sun/keyboard glyphs and 1500 ms. Omarchy:
   displayLarge (28) in an ink-measured column pinned to the widest volume
   glyph, a square-ended bar space(142) x 6 on popups.text at 0.45 easing
   over 140 ms, percent and message at title size bold, 16 px gap and two
   thirds of it beside a message, the popups border spec, MDI U+F036C,
   U+F036D, U+F0379, U+F030C, and 1200 ms (`shell/plugins/osd/Osd.qml`
   :19, :27-45, :88-113, :135-200; `OsdModel.js` :7-18).
5. **Polkit**: a full dialog (title row, message, identity, a boxed field,
   Cancel and Authenticate buttons) on `[popups]` tokens with no scrim and a
   bodySmall "Authentication failed, try again". Omarchy: the [polkit]
   tokens, a scrim, a 312 x 78 card with one row (padlock, field with dots,
   "Enter password", a 2 px cursor), the message in a pill above, a square
   with the fingerprint glyph while PAM waits on a finger, a Cancel pill
   once the pointer moves, and a failure flash: border-error, text-error,
   "Wrong" for 1200 ms, a -8 / 8 / 0 px shake
   (`shell/plugins/polkit/PolkitAgent.qml` :14-25, :87-90, :290-311,
   :438-700).

## Change

### 1. The lock's blurred background

- `theme_lock_background_render` (`share/haseen/layers/theme/theme-lib.sh`)
  blurs the image `current/background` resolves to into
  `$HASEEN_USER_STATE/lock/background.jpg` at the largest monitor's size
  (`hyprctl monitors -j`, device pixels, a rotated monitor's sides swapped;
  1920x1080 without Hyprland), and writes `background.source` beside it:
  "path<TAB>mtime" of the source. An up-to-date record renders nothing; no
  background removes both files. One render at a time (`flock`), and the
  second re-reads the link, so the last change wins. A dry run prints the
  render and the record and writes nothing.
- magick reads the picture through a link with a plain name
  (`lock/.source.<ext>`, removed afterwards): it reads a file name as a
  pattern, so "%d" became a frame number and "[1]" a selection, and a
  wallpaper named with them failed. ImageMagick's limits are 1 GiB of
  memory, no memory map and no disk: an 8K RGBA PNG is 531 MiB at the
  Q16-HDRI float pixels Arch's ImageMagick 7.1.2 uses, so at 512 MiB it
  failed with "cache resources exhausted" and the lock stayed flat; at
  1 GiB it renders in 1.0 s. Raising the limit was chosen over downscaling
  on read, which only JPEG's `-define jpeg:size` offers (review, PR #179).
- The blur approximates MultiEffect's: blurMax 128 times (1 +
  blurMultiplier 1.25) is a radius of about 288 logical pixels, taken as a
  Gaussian of sigma 96; it runs on an eighth of the picture (sigma 12 times
  the monitor's scale) and is scaled back up, which looks the same at this
  width and takes 0.31 s for a 3840x2160 picture (`time magick …` below).
  Contrast -0.08 is `-function polynomial 0.92,0.04` (each channel 8 %
  towards mid grey). This is an approximation of Qt's shader, whose source
  is not on this machine; the value test checks the contrast arithmetic, not
  Qt's output.
- `haseen theme bg blur [--screen WxH]` runs it. `haseen theme bg set|next`,
  `haseen theme set` and `haseen theme fetch` (when it links a first
  background) call `theme_lock_background_refresh` after
  `theme_background_reload` has started the transition: `setsid -f nice -n
  19 haseen-theme-bg blur`, only in a graphical session (WAYLAND_DISPLAY or
  HYPRLAND_INSTANCE_SIGNATURE set), never in a headless theme set, and
  `HASEEN_LOCK_BLUR=0` turns it off. A dry run prints the plan.
- `haseen.lock`'s Service reads the record (a FileView reload) and asks once
  what `current/background` is now (`readlink -f` and `stat -c %Y`, the same
  line) at shell start and at every lock; never polled. LockView shows the
  picture (`Image`, PreserveAspectCrop, asynchronous, uncached) only while
  the two agree, over the flat background. A missing or stale record leaves
  the flat background; locking never waits for the check.
- Why the state dir and not `~/.cache/haseen`: the shell and the CLI already
  agree on `HASEEN_USER_STATE` (`Paths.userState` mirrors `common.sh`), and
  there is no shared cache root (theme-lib's `HASEEN_USER_CACHE` has no
  shell counterpart); and nothing renders the picture again until the next
  background change, so a cache cleanup would leave the lock flat until
  then.
- Migration `1796598523-lock-blur.sh` renders the current background once on
  machines that chose it before this plan.
- §6 of `docs/architecture.md` and CLAUDE.md's resource line record the
  owner's exception, dated 2026-12-06: a pre-rendered image, no live blur.

### 2. The lock field

The field is centred on the screen, with the date and clock above it
(spacing gap*2, as before). The outline is `_lockBorder("border-active")`,
or `"border-error"` after a failure: `Theme.surfaceSpec` with every colour
at `lock.border-alpha`, as Omarchy reads it (:43-45), drawn flat on the
rectangle or as a `BorderRing` for a gradient, 3 px. A 2 px cursor in
`lock.text` once something is typed. Placeholder "Enter Password"; the
failure line "Authentication failed (%1)" with the count (`Service.qml`
counts first, then fails with it); typing again clears the failure, as
Omarchy's `clearFailureRequested` does (`Service.clearFailure`). A reader
given up on (`_fingerprintGaveUp`) is now `fingerprintUnavailable`: U+F0EB1
in `lock.textError` and "Fingerprint reader unavailable", italic, heading
size, 18 px under the field. A failed scan colours the glyph in
`lock.textError` rather than `Theme.urgent`. The shake (plan 207) is kept.

### 3. Notification cards

haseen.pager's `Toast.qml` keeps every behaviour (decks, reply, snooze menu,
codes, marks for codes, links vetted by `Security.openArgv`) and takes
Omarchy's drawing: the plate is a `PanelSurface` with
`Theme.notifications.background` and `Theme.notifications.borderSpec`, the
same for a critical card; space(12) sides, space(10)/space(7) above and below;
a space(40) mark whose lettered tile is the normal fill; the title at
font.title bold up to three lines (eight open); the body at font.title in
darker(text, 1.15); the time at bodySmall in darker(text, 1.4); a plain ✕
at caption*1.44 that crossfades in under the pointer (right-click still
opens the sender menu); links in `notifications.countdown`. The buttons are
Omarchy's bar along the bottom edge: hairline above, equal segments split by
hairlines, three to a line (`DeedButton.qml` is now Omarchy's segment). The
bar shows on the front card of a collapsed deck and under the pointer in an
open one, as Omarchy's does; a critical card keeps it in an open deck too
(haseen's rule, plan 075: its button can be the only way to stop what it
announces). The sender menu draws as full-width segments in the same place;
the reply field sits along the bottom edge. With every button in the bar,
"More" and the measuring that fed it are gone; the `actionsAlign` setting
and `align` verb still answer but no longer move anything (config keys
stay). The headline marks only a code (Omarchy :131-137): the bar says the
rest.

`Service.qml`: the scene curve is `Theme.easeOut`; 250 ms for arrivals and
moves, 200 ms for a card leaving, which rises space(24) as it fades; a new
card drops in from space(24) above; decks space(11) apart; `durationFor` is
Omarchy's; the card is `Theme.space(width)` (setting still 380, now in
unscaled pixels) and `edgeSpacing`'s new default -1 follows `Theme.gapsOut`.

`Theme.qml` gains `easeOut` with exactly the lines, comment and place that
plans 219 and 220 use, so git merges the three into one property (checked
with `git merge-tree`; a duplicate would merge silently and QML would then
reject the file).

haseen.notifications (the fallback) draws the same card in its own
`NotificationCard.qml`: the same surface, border, metrics, colours, close
mark and button bar, the time from when it arrived (kept by id in the
Service), an arrival drop of space(24) at easeOut over 250 ms, Omarchy's
timeouts (the `timeout` setting is now the normal base, default 8000; low
5000 at most; a sender's own clamped to [base, 30000]), `Theme.space(380)`
wide and `Theme.gapsOut` from the edges.

Font: Omarchy sets "Liberation Sans" for the title and body. haseen uses the
theme's one font throughout (owner, plan 141; memory "haseen Omarchy look").

### 4. OSD

The card moves into `OsdCard.qml` so a test can draw it offscreen;
`CardWindow.qml` keeps the window. Omarchy's measured columns: pad and gap
space(16), messageGap round(16*2/3) = 11, the glyph at displayLarge with
its column measured by `tightBoundingRect` and pinned on a level card to
`Osd.widestIcon` (U+F028), a square-ended bar space(142) x max(space(6),
spacing.sm) on `popups.text` at 0.45 with a 140 ms OutCubic fill, the
percent (`I18n.formatNumber`) and the message at title size bold, the
message elided past space(190), and the popups border spec through
`BorderRing`. Glyphs: mic U+F036C/U+F036D, brightness U+F0379, keyboard
U+F030C. The card stays 1200 ms. haseen keeps its dimmed state for a muted
or off reading and its layout-code cell.

### 5. Polkit

The prompt moves into `PolkitPrompt.qml`, and what it shows (submitted,
the flash and shake, the Cancel pill, fingerprint mode, PAM's question) into
`PolkitState.qml`, so `tests/test-polkit.sh` builds both offscreen with a
stub flow; the agent and the `PanelWindow` stay in the Service. It is
Omarchy's compact prompt on the [polkit] tokens:

- the scrim in `polkit.scrim`;
- a card min(space(312), max(space(260), width - gapsOut*2)) by fieldHeight
  + 2 * panelPadding = 78, border spec max(1, space(2)) (border-error on a
  failure), holding one row: the padlock U+F023 in `polkit.accent` and the
  field, with U+2022 dots and a 2 x 24 cursor;
- polkit's message in a pill 10 px above the card;
- a Cancel pill 10 px below once the pointer moves 8 px or the scrim is
  clicked;
- a square with U+F0237 while PAM waits on a finger;
- a failure (`flow`'s `authenticationFailed`) flashes border-error and
  text-error, says "Wrong" for 1200 ms (a marked ui-timeout) and shakes
  -8 / 8 / 0 px over 35 / 50 / 55 ms (none with animations off).

The empty field reads, at 0.36: "Wrong" during the flash, "Checking…" while
polkit answers, then PAM's question when it asks for something other than
the password ("Verification code:", "PIN:"), then PAM's error in text-error
or its message, then Omarchy's "Enter password". pam_unix's "Password:"
reads as "Enter password". The question comes before the error because
Quickshell's AuthFlow keeps `supplementaryMessage` and
`supplementaryIsError` until another message replaces them: after
pam_fprintd's "Failed to match fingerprint", the code prompt would
otherwise read as that failure, in red (review, PR #179).

Only the English "Password:" (any case, with or without the colon) counts
as the plain password prompt. A translated one ("Passwort:", or Arabic)
shows as a question, and so comes before a fresh PAM message, which it can
hide. Nothing is lost for safety: the field still asks for the password,
in PAM's own words (review, PR #179).

Omarchy dims the screen behind this prompt; the owner declined a dimmed
backdrop for the menu, the launcher and the pickers only, so the polkit
prompt follows Omarchy.

Unchanged: the flow calls (`submit`, `cancelAuthenticationRequest`, the
identity, now the pill's second line: "As root" for one, "As alice  (click
to switch)" and the cycle for several), Escape cancels, the field is
disabled until polkit asks and takes focus when it opens, the window's namespace `haseen-polkit` and its
exclusive keyboard. Fingerprint mode reads PAM's message (no input asked and
a message about a finger) where Omarchy parses `/etc/pam.d/polkit-1`.

## Rejected options

- **A live blur** (MultiEffect, or Qt's `FastBlur`): the software renderer
  has neither, and §6 allows no shader beyond the background transition's.
- **Blurring at full resolution**: 5 to 10 times slower for no visible
  difference at sigma 96.
- **A PNG**: a blurred photo at 4K is several megabytes as PNG and about
  270 kB as JPEG quality 90, with no visible loss in a blur.
- **The cache dir** for the picture: see Change 1.
- **Telling stale from fresh by the file's age or a version in the URL**:
  the shell cannot `stat` or `readlink`; one `sh` per lock is cheaper and
  exact.
- **Rendering again from the lock when the record is stale**: work at lock
  time on a laptop, for a case the CLI hooks and the migration already
  cover.
- **Removing the lock clock and date** (the audit's item 2): the owner did
  not choose "Remove the lock clock".
- **Omarchy's narrower one-line toasts** (`dynamicWidth`, Toast.qml) and its
  keyboard mode for the deck: new behaviour beyond the brief; left for a
  later plan.
- **Keeping "More"**: the bar has room for every button; three to a line is
  Omarchy's answer to many.
- **A leave animation for the fallback's popups**: its plain Column removes
  a card at once; the fallback gets the arrival only, as the audit asked.
- **Parsing `/etc/pam.d/polkit-1`** for fingerprint mode: a new read of
  system state in the shell; PAM's own message says the same.

Deferred, out of scope here: Omarchy's reminder prompt (ReminderFlow, the
audit's item 20) and the wallpaper transition (item 17, plan 223).

## Owner steps

1. After `haseen update`, the migration renders the current background for
   the lock. To render it by hand: `haseen theme bg blur`.
2. Lock once (`SUPER + ESCAPE`, or `haseen shell ipc lock lock`) and check
   the blurred wallpaper, the field and a wrong password on the real
   session; trigger a polkit prompt (`pkexec true`) and a notification with
   buttons (`notify-send -A open=Open -A again=Again Test Body`) to see the
   new cards. The real session lock and the polkit prompt were never
   exercised on a live session by tests (handoff, "Still unproven").

## Evidence

- Blur speed, 3840x2160: `time magick … -resize 12.5% … -blur 0x12 …
  -resize 3840x2160!` took 0.314 s total, 270550 bytes out.
- `tests/test-lock-background.sh` (new): 34/34, then 38/38 with a
  wallpaper named "3-shot %d [1].png".
- 8K PNG at the old and new limits: `MAGICK_MEMORY_LIMIT=512MiB … magick
  8k.png[0] …` "cache resources exhausted"; `1GiB` 1.02 s, 283532 bytes;
  an RGBA 8K PNG (`srgba`) also renders at 1 GiB.
- `tests/test-polkit.sh` (new): 32/32. With three mutations (the identity
  line at more than one, no read-only during the flash, fingerprint mode
  while an answer is wanted) it fails 5 of 32. Then 41/41 with the
  placeholder's order and colour (no message, a message, an error, a stale
  error before a new question, a message before one), Enter submitting and
  nothing sent while polkit asks for nothing. Each mutation fails it: the
  message above the question 39/41, no error colour 40/41, the error first
  40/41, no `onAccepted` 34/41, no `isResponseRequired` guard 38/41.
- `tests/test-lock.sh`: 68/68, including the new background harness
  (a record naming the current background shows the picture, a stale one
  falls back) and `fingerprintUnavailable` after the reader is given up on.
- `tests/test-pager.sh`: 80/80 (78/80 at first: the pager manifest may not name Omarchy, so two setting descriptions were reworded).
- Affected set (`tools/affected-tests.sh origin/main`, 96 files, run as
  four chunks, the VAPT files from the worktree and the rest from copies
  under short bind mounts): VAPT 593/593; the second and third chunks
  3252/3254 and 2631/2635, every failure the new migration, which lacked
  `source common.sh` (`HASEEN_USER_CONFIG: unbound variable`); the first
  chunk failed `tests/test-ambient.sh`'s "a sender's app name is plain
  text" (the fallback card now shows only its first letter: the check now
  reads the letter tile and adds "no sender text is drawn as rich text")
  and timed out in `tests/test-compat-ipc.sh`, whose `mktemp` socket dir
  under the long scratch `TMPDIR` passes the 108-byte limit. After the
  fixes, the first chunk's files and the failed ones again: 453/453,
  1660/1660 and 2534/2535 (test-keyboard's unit count, 53 to 55 for the two
  new glyph checks; `tests/test-keyboard.sh` then 46/46), and
  `tests/test-compat-ipc.sh` 13/13 with `TMPDIR=/tmp/t221`.
- After the review fixes, the affected set (99 files: the new
  `tests/test-polkit.sh` and the `Theme.qml` and `packages.txt` selections
  added) in the same four chunks: VAPT 593/593, then 4571/4571, 3547/3547
  and 2566/2566.
- `git merge-tree` of this branch with `origin/polish/widgets` (plan 219),
  with `origin/polish/bar` (plan 220) and with both: one `easeOut` in
  `Theme.qml` each time and no conflict there; the first head, `d22024cd`,
  merged with plan 219 gave two.
- Offscreen renders checked (Quickshell, software renderer, the tokyo-night
  theme in a scratch HOME): the lock at rest and after a failure with the
  reader unavailable, the pager card and the fallback card at rest and
  under the pointer, a level OSD card and a Caps Lock card, the polkit
  prompt at rest and in its failure flash. None shows the owner's machine.
- `tools/lint.sh`: lint OK. `tools/check-docs.sh`: check-docs OK. gitleaks over the
  branch's range and the privacy grep: clean.

## Review
