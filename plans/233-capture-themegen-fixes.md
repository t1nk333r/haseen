# Plan 233: capture toolbar and theme generator fixes from the 2026-12-08 audit

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. Eleven small fixes in two plugins that ship off
  (`haseen.capture`, `haseen.themegen`) and in the capture scripts; each one
  has a check that fails on `main` and passes with the fix.
- **Depends on**: 072 083 150 154 184 197 202
- **Category**: bug fixes, quality of life
- **Planned at**: 2026-12-08, owner decision (below)
- **State**: DONE 2026-12-08 (branch `plugins/capture-themegen-fixes`)

## Decision (owner, 2026-12-08)

The owner first asked about the forked plugins ("there are movemet on plugin i
forked see which is which and tell me"), then:

> start
> and reaudit all of the plugins and do easy wins and QoL changes

A read-only re-audit of the launcher group (haseen.launcher through
haseen.capture) on `main` at e36d543d filed 26 findings. This plan takes every
finding under haseen.capture (5) and haseen.themegen (6); plan 232 takes the
launcher, clipboard, emoji, menu and keybinds findings. Opus builds and Sonnet
reviews, as the owner chose for haseen (plans 218 to 225).

Every cited line below was rechecked on `main` at e36d543d (still
`origin/main` when this branch was cut) before it was changed. All eleven
findings reproduced; none was dropped.

## Findings and fixes

`P` is `share/haseen/shell/plugins`. Line numbers are `main`'s.

| # | Finding | Fix | Test | Commit |
|---|---------|-----|------|--------|
| 1 | Capture: reopening the toolbar during a capture delay leaves the delayed capture armed, so the toolbar lands in the screenshot or recording; Space in the reopened toolbar does nothing (`P/haseen.capture/Service.qml:76-88`, `capture()` returns false while `pending`) | `onPanelOpenChanged: if (panelOpen && pending) cancel()`. The toolbar's own capture sets `pending` while it is still open and closes after (`P/haseen.capture/Panel.qml:103-114`), so it is unaffected | `tests/test-capture-toolbar.sh` engine probe: after the pending capture the toolbar is destroyed (the capture still waits) and a new one created; `pending` is false and the command empty | capture |
| 2 | Capture: the recording pill's `screen` was a binding on `focusedScreen()` (`P/haseen.capture/PillWindow.qml:23-24`), which reads `Hyprland.focusedMonitor`, so the pill followed the focus despite its comment | `Service.qml` sets `pillScreen` once in `onRecordingChanged` and clears it when the recording ends; the pill binds to `service.pillScreen` | the probe checks `pillScreen` is the screen while recording and `null` after the stop, and a grep that `PillWindow.qml` no longer calls `focusedScreen()` | capture |
| 3 | Capture: a Window screenshot or recording on an empty workspace (`hyprctl activewindow -j` answers `{}`) dies on stderr only (`bin/haseen-capture-screenshot:196`, `bin/haseen-capture-screenrecord:228`); the toolbar and PRINT start them detached, so nothing happens and nothing says why | a critical notice "No window to capture" / "Focus a window first" before each `die`, under `$announce` in the screenshot so `--no-notify` stays silent; both strings in `share/haseen/i18n/{en,ar}/notify.json` | `tests/test-omasnap.sh`: exit 1, the notice logged, no grim, and no notice with `--no-notify`; `tests/test-trigger.sh`: the same for `screenrecord --window`, no recorder, no flag | capture |
| 4 | Capture: PRINT opens a toolbar that cannot capture when the panel is valid and enabled but its service never loaded (`bin/haseen-capture-toolbar:33-38` checked `.valid` and `.enabled` only) | the jq test also needs `.roles.capture == "haseen.capture"`: `shell plugins` reports roles (`share/haseen/shell/Haseen/Plugins.qml:288-301`) and the service takes `capture` only once loaded (`share/haseen/shell/ServiceHost.qml:86-88`); usage text says so | `tests/test-trigger.sh` plan 154 block: the toolbar-on answers carry the role, and two new fallback cases (no role, another plugin's role) take the screenshot | capture |
| 5 | Capture: a controller error (`error cannot read eventN: …`) stays in the toolbar after udev grants access; `controllerError` was only ever set (`P/haseen.capture/Service.qml:57`, `:111`) | the listener's `onExited` clears it with the controller count: each run reports what is true now | the probe runs the real listener wiring against a stub `python3` first on PATH (it prints the error and waits; anything else goes to the real python3): the error shows, and turning the setting off ends the listener and the error | capture |
| 6 | Themegen: back on My wallpapers the old filter still applies under an empty field (`P/haseen.themegen/Panel.qml:363-374`: `input.text = ""` changes nothing when the field was already empty on Wallhaven, so `onTextChanged` never resets `query`) | `setSource` clears `query` next to the field | `tests/test-themegen-keys.sh`: filter, switch to Wallhaven and back; the filter is empty and all six pictures show | themegen |
| 7 | Themegen: a Wallhaven download that lands after switching to My wallpapers replaces the local pick, and the local pick's Save/Apply stay disabled for the whole download (`Panel.qml:112`, `:260-266`, `:391-409`) | `useDownload` and `downloadFailed` return when the source is local (`awaitDownload` too, though `started` only comes from `select()`, `P/haseen.themegen/WallhavenGrid.qml:115-127`); `ready` and `confirm` count the download only on Wallhaven; a download's notes are not shown while the local images are | `tests/test-themegen-keys.sh` with `SLOW_GET`: Enter on a cell, switch to My wallpapers; the local pick is ready during the download and stays after it lands | themegen |
| 8 | Themegen: AVIF images are listed though `haseen theme generate` refuses them (`Panel.qml:536-543` used `Images.EXTENSIONS`; `bin/haseen-theme-generate:31` lists jpg jpeg png webp gif bmp) | the scan asks `find` for `Images.extensionsFor(false)`, the background list plan 197 added for haseen.imagepicker | `tests/test-themegen-keys.sh`: a `0.avif` beside the six JPEGs; the panel's first state still counts six (seven on `main`) | themegen |
| 9 | Themegen: the name note and Save/Apply speak for the name previewed last, not the one typed: `onTextEdited` only set `name` (`Panel.qml:854-873`), and the Save/Apply pills take no focus, so `editingFinished` never ran before a click | `previewName` records the name each preview was made for (as `previewImage` does the image) and `ready` needs it to be `name`; a valid name typed is previewed at once (`previewQueued` folds a burst of keys into one more run), and `refresh()` runs nothing for an invalid name and drops a run queued while the name was still valid (review): typing `ab!` during a preview otherwise ran the queued preview without `--name` (`Themegen.js` `baseArgv` passes only a valid one), so its note spoke for the picture's own name; `write()` says "previewing %1…" instead of returning silently | `tests/test-themegen-keys.sh` with a new `SLOW_PREVIEW`: a key typed in the name field leaves nothing ready, Enter says "previewing cx…" and keeps the field, then the preview lands and Enter saves under the typed name; `xy!` typed during a slow preview runs only the preview of `cx` | themegen |
| 10 | Themegen: a filter with no match leaves a blank grid, the previous palette without its picture and a red name field (`Panel.qml:215-225`, `:851`) | `pick()` drops the palette with the picture; the name field turns urgent only while a picture is picked; a subtle line over the empty strip says "Loading…" during the scan or `No matches for "%1"` (both strings existed), as a plain Text, not MenuEmptyState, which carries the `[menu]` card colours | `tests/test-themegen-keys.sh`: `setQuery zzz` shows no picture, no palette, nothing ready and the no-match line; clearing it previews a picture again | themegen |
| 11 | Themegen: after a mouse click the keyboard stays in the search or name field: a local card click only moved `strip.currentIndex` (`Panel.qml:762`), a Wallhaven click left the stage at search, and Enter in the name field kept the focus there (`:872`) | a local card click sets the images stage; `awaitDownload` (a Wallhaven pick, by key or click) sets the palette stage; Enter in the name field moves to the palette once it saved, deferred with `Qt.callLater` so the same Return does not reach the panel, and keeps the field while a preview is still to land | `tests/test-themegen-keys.sh`: a real mouse click (the harness's new `clickCard`) on the second card, then `l` moves the selection (not the filter); a click on a Wallhaven card ends on the palette with the picture downloaded; Enter in the name field ends on the palette | themegen |

The test hooks added are `focusName()` on the panel's `debugIpc` target (the
name field takes the keys, as a click in it does), `filter`, `empty`,
`previewName` and `nameFocus` in its `state`, and `clickCard(n)` in the
test harness, which clicks the Nth visible picture card through QtTest.

## Not done, and why

- **A Timer to fold the name's keystrokes.** Rejected in plan 072, and
  `tests/test-themegen-keys.sh` asserts the panel has none; `previewQueued`
  already runs one more preview after a burst.
- **The hint string in `Themegen.js`.** The audit suggested a
  `tests/test-themegen.sh` check for one; the new message lives in
  `Panel.qml`'s `write()`, beside the other run messages, so there is nothing
  new in `Themegen.js` to test.
- **MenuEmptyState for the no-match line.** It draws the menu's card colours;
  the theme generator's card is a panel.
- **A failed download's error while My wallpapers shows.** Dropped with the
  download's other notes: it is about a pick the user left, and the
  Wallhaven grid shows its own state when they return.
- **Re-placing the pill when its monitor goes away.** The pill keeps the
  screen focused when the recording started (finding 2); if that monitor is
  unplugged mid-recording, the pill is not moved to another one (review
  note). The recording itself is unaffected, and the toolbar and the
  controller's Guide button still stop it.
- **Quick Look's doubled key line** (the audit's "also seen, not filed"): the
  header hint and Quick Look's footer both show it. Not a filed finding;
  left for a later cleanup.

## Left for the owner

The audit's "Needs the owner" questions for these two plugins, none
implemented:

1. Capture delay countdown: a 3, 5 or 10 s delay gives no feedback once the
   toolbar closes. A small countdown (in the pill's spot) would be a new
   on-screen element. Wanted?
2. Capture: Space, Start or Stop in the toolbar stops a recording but leaves
   the toolbar open on its idle bar; starting closes it. Should stopping close
   it too?
3. Capture "saved" notices show only the path; Omarchy 4.6's "Recording saved"
   has open and cut actions and lists length and size
   (`bin/omarchy-capture-screenrecording:528-531` in v4.6.0-rc2). Add an Open
   action (xdg-open)?
4. The "started" notices say "Run it again to stop", command-line wording when
   the toolbar started the recording. Reword?
5. Reopening the toolbar during a delay now cancels the capture (finding 1).
   If the owner would rather the reopened toolbar showed the pending capture
   with Esc to cancel, that is about 30 more lines.
6. Theme generator Quick Look on Wallhaven shows the cached `thumbs.small`
   (about 300 px) stretched to 85% of the screen. Keep it, or fetch
   `thumbs.large` for Quick Look only?
7. The theme generator's name field needs the mouse: no key in the palette
   stage reaches it. Bind one, such as `n`?

The audit's other four owner questions (the launcher's `:` and `>` rows, the
keybinds sheet's Escape and dim, the menu's back arrow) belong to plan 232.

## Tests

Each finding's checks were run against `main`'s code (a detached worktree of
`origin/main` with this branch's test files) and fail there:

- `tests/test-capture-toolbar.sh` 67/67 (62/67 on `main`: the reopened
  capture, the pill's screen, the pill's binding and the controller error;
  the probe now reports what it saw before a timeout, so one failure no
  longer fails every engine check);
- `tests/test-trigger.sh` 249/249 (244/249 on `main`: the two new fallback
  cases and the window-recording notice);
- `tests/test-omasnap.sh` 260/260 (259/260 on `main`: the notice);
- `tests/test-themegen-keys.sh` 112/112 (of the first 107, 78 pass on
  `main`, where the AVIF makes the first state count seven and the later
  checks cascade, and 90 on `main` without the AVIF, every plan 233 check
  failing on its own; the review's invalid-name check, 111/112 on the first
  head of this branch).

The affected selection, lint, docs and secrets results are in the pull
request.

## Owner steps

None. Both plugins ship off; the capture scripts' notice needs no setup.
