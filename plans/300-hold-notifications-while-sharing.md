# Plan 300: hold notifications while the screen is shared or recorded

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. On by default (owner, 2026-12-16, "This week" lane), turned
  off by the `holdWhileSharing` setting. The hold never writes the `dnd`
  flag, so a shell that dies mid-share leaves nothing behind, and every
  notification it holds is still in history. Critical ones and
  verification codes get through as they do under Do Not Disturb.
- **Depends on**: 019 (the `dnd` flag), 025 (haseen.pager), 150 and 291 (the
  `recording` flag), 207 (the bell's hover lines), 244 (Held Back)
- **Category**: shell, notifications
- **Planned at**: 2026-12-16, owner request ("This week" lane)
- **State**: DONE 2026-12-16 (tests below)

## The request

While any screen share or recording runs, new notifications are held: no
popups, but still saved to history and the notification center. When the
share ends, Do Not Disturb is back exactly as it was, and a DND change the
user made during the share is respected. The reason shows through the
existing DND indicator, with no new always-visible element (CLAUDE.md's
no-clutter rule). Critical urgency follows DND. A setting turns it off.
Event-driven, nothing polled.

## What was there

- **Portal sharing.** haseen.pager already counted the Hyprland portal's
  PipeWire video sources named `xdph-streaming-N`, for its snooze offer
  (`Service.qml` before this plan, the `sharingCandidates` /
  `sharingStreams` block, gated on `offerSnoozeWhenSharing`). The privacy
  dot finds the same streams from PipeWire link groups
  (`share/haseen/shell/plugins/haseen.privacy/Privacy.js`, `classify`).
- **Recording.** `haseen capture screenrecord` writes the `recording` flag
  (`bin/haseen-capture-screenrecord:57`), which `Flags.recording` watches
  (`share/haseen/shell/Haseen/Flags.qml:32`) and the privacy dot shows
  (`haseen.privacy/Widget.qml:69`). Pause (plan 291) keeps the flag, with
  `paused EPOCH` on its second line. Instant replay (plan 294) has its own
  `replay` flag (`Flags.qml:41`). haseen.capture's `Capture` singleton
  tracks screenshot tool layers (plan 184), not recordings.
- **Do Not Disturb** is the `dnd` flag (plan 019). The pager mutes with it
  in `handleNotification` (`muted = … "silenced"`, critical and codes
  excepted) and keeps muted ones in Held Back. The fallback
  haseen.notifications skips the popup but keeps the notification tracked
  for its panel, and clears non-critical popups when DND turns on.

## What it does

1. **`qs.Haseen` ShareHold** (`share/haseen/shell/Haseen/ShareHold.qml`): a
   small state object with the inputs `enabled`, `sharing`, `recording` and
   `dnd`, and the outputs `holding` and `reason` (`sharing` or
   `recording`). It is pure QtQuick, with no Quickshell, so the plain `qml`
   engine can test it.
   - A share starting holds.
   - DND turned off during the share ends the hold for the rest of that
     share. So does `letThrough()`.
   - The next share holds again.
   - It never writes a flag.
2. **`qs.Haseen` ScreenShareWatch**
   (`share/haseen/shell/Haseen/ScreenShareWatch.qml`): the pager's
   `xdph-streaming-` count, moved so both daemons read one count. It binds
   nothing while `watching` is off.
3. **haseen.pager** (`Service.qml:207-236`). The hold is fed by the share
   count and `Flags.recording`, and `silencedNow = doNotDisturb ||
   sharingHold` replaces DND in three places:
   - the muting decision (`Service.qml:1456`), so critical notifications
     and codes pass as they do under DND, and held ones go to Held Back;
   - Recent (`:611`, `:656`);
   - the snooze offer (`:239`), which no longer appears on top of a hold.

   The DND key (`toggleDnd`, `:158`) lets held notifications through
   instead of turning DND on underneath the hold. The `pager probe` IPC
   verb reports `holdWhileSharing`, `sharingHold` and `sharingHoldReason`.
4. **haseen.notifications** (the fallback daemon) uses the same two objects
   (`Service.qml:52-74`).
   - Its popup gate is `silencedNow` (`:209`).
   - Popups on screen when a hold starts are cleared, as DND clears them
     (`onSilencedNowChanged`, `:115`).
   - `toggleDnd` works as in the pager (`:108`).
5. **The indicator.**
   - The pager's bell (`Widget.qml`) takes the bell-off glyph while held. Its
     hover names the reason: "Notifications held while sharing the screen" or
     "… recording the screen". A right click lets everything through, the hold
     included.
   - The panel's state line and its notifications switch (`Panel.qml`) do the
     same.
   - The fallback's DND bell shows while held, with the same tooltip (a
     BarTooltip). Its click lets everything through.
   - No new element: these are the DND indicators that existed before.
6. **The setting** `holdWhileSharing` (boolean, default true) is in both
   manifests. The pager's `offerSnoozeWhenSharing` description says the
   offer stays away while something already holds notifications.
7. **Strings**: two new interface strings, in `en` and `ar`.

## Rejected options

- **Turning the `dnd` flag on at share start, off at the end.** That is the
  literal reading of "DND goes back to its previous state", but it rewrites
  a user-owned flag twice per share and needs a saved "previous" value. A
  shell crash or reload mid-share would leave DND stuck on. It also cannot
  tell the user's own DND toggle from the shell's write, and that is what
  "respect a toggle during the share" turns on. A separate hold leaves DND
  exactly as it was by construction.
- **Counting instant replay as recording.** Plan 294's buffer runs all day
  while plugged in. Holding notifications whenever it runs would hold them
  all day. A saved replay is a deliberate act after the fact.
- **Counting sound-only recordings** (`audio-recording`). Nothing on screen
  is captured.
- **Reading screen capture from Hyprland's frame activity**, rejected for
  the pager's offer already (`ScreenShareWatch.qml` header): it includes
  screenshots and VNC, and has no startup snapshot.
- **Using the privacy plugin's link-group classification.** That would bind
  links and both ends of every video capture. The pager's node count already
  answered "is the portal streaming" for the offer, so it was moved, not
  duplicated.
- **Hiding the pager's cards already on screen when a hold starts.** The
  pager leaves cards alone when DND turns on, and a card leaves within
  seconds. The hold follows DND there, as the request asks. The fallback's
  DND already cleared popups, so its hold does too.
- **A new bar element, toast or OSD for the hold.** Ruled out by the
  no-clutter rule. The reason is on the indicator's hover and in the
  panel's state line.

## Evidence (2026-12-16)

- `tests/test-share-hold.sh` (new), 42/42:
  - Wiring checks, and the share count in one place.
  - ShareHold under Qt's `qml` engine (19 units): share start holds; share
    stop leaves DND off, or on if it was on; DND turned on mid-share stays
    on after; DND turned off mid-share or `letThrough()` lets notifications
    through until the next share; a recording holds and names itself; the
    setting off holds nothing.
  - Both daemons in the real Quickshell engine on a private bus, with
    notifications sent through `gdbus` and the `recording` and `dnd` flags
    as files:
    - **fallback:** held ones stay off screen and in history, a critical one
      pops up, and popups on screen are cleared;
    - **pager:** a held one lands in Held Back, not Recent, and a critical
      one is not held;
    - **both:** the end of the share, DND toggled mid-share and the setting
      off all behave as above.
  - The offscreen platform has no layer-shell backend, so the harness loads
    a copy of each `Service.qml` without its one top-level popup window
    block.
- `PATH=/usr/lib/qt6/bin:$PATH tools/lint.sh`: clean (qmllint, i18n,
  shellcheck, coverage).
- `tests/run.sh --affected`: 76 test files. The new `qs.Haseen` files widen
  the selection to everything that covers `share/haseen/shell/Haseen/**`.
  Results are in the pull request.
- Live behavior during a real portal share is an owner check. The engine
  test drives the hold through the `recording` flag, because the test
  sandbox has no PipeWire.
