# Plan 234: Notification card and pager fixes from the plugin audit

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. Eleven small fixes in two plugins and one CLI: a card takes
  right and middle clicks, two panels change width, eight panel buttons get
  hover text, one held-list time follows `timeFormat`, transient
  notifications stop being written to disk, an update during a fade-out is
  shown instead of closed, a failed KDE Connect reply keeps its text,
  `haseen notification dismiss --all` reaches every deck, and one dead
  property goes. Nothing changes what is shown or held for an ordinary
  notification.
- **Depends on**: 025 (haseen.pager), 219 (`PanelToolTip`), 221 (the cards),
  222 (`Theme.panelWidth`)
- **Category**: shell, CLI, tests
- **Planned at**: 2026-12-08, owner decision (below)
- **State**: DONE 2026-12-08 (branch `plugins/notification-fixes`; test
  counts under Evidence)

## Decision (owner, 2026-12-08)

The owner first asked "there are movemet on plugin i forked see which is
which and tell me", then: "start\nand reaudit all of the plugins and do easy
wins and QoL changes". The coordinator re-audited every plugin read-only on
`origin/main` e36d543d. This plan implements the audit's findings for
haseen.notifications (all three) and for haseen.pager (eight of ten; the
other two wait on the owner, below). Model allocation follows the owner's
standing choice for haseen: Opus builds, Sonnet reviews.

Every cited line was rechecked on `origin/main` e36d543d before the change;
all eleven findings reproduced, so none was dropped. Omarchy lines are
v4.6.0-rc2 (c3bc97e5, `shell/plugins/notifications/`).

## Change

| # | Finding | Fix | Test | Commit |
|---|---|---|---|---|
| 1 | notifications: a right or middle click on a card does nothing (`NotificationCard.qml:164-169`, left button only) | `acceptedButtons` takes all three; `clickedWith(button)`: left calls `activated()`, the others `closeClicked()`, as Omarchy's toast (`Toast.qml:635-641`) and haseen.pager's card do | `tests/test-ambient.sh` card probe: right and middle accepted; two dismissals and one open from right, middle, left | notifications |
| 2 | notifications: a card's time never moves (`NotificationCard.qml:86` reads `Date.now()` once; `:272` binds only to `arrived`) | `property double now`, read by `ago()`; a `// haseen:sample` Timer sets it every 60 s while the card is visible and has an arrival time (a minute is the stamp's finest step), and reads the clock again when the card is shown again (review round) | `tests/test-ambient.sh`: a 20 s old card says `now`, and `2m` once `now` moves two minutes on; a card hidden and shown again in a window reads the clock | notifications |
| 3 | notifications: the panel is a raw 360 px (`Panel.qml:22`) where popups are `Theme.space(width \|\| 380)` (`Service.qml:41`) | `Theme.panelWidth(width \|\| 380)`, as its sibling panels are sized (`haseen.audio/Panel.qml:50`, `Theme.qml:130`, plan 222): a 380 px card scaled with the font. Rejected: the audit's `Theme.space(...)`, which makes the panel's card wider than every sibling's by the padding and border PanelSurface adds | `tests/test-surfaces.sh`: `Theme.panelWidth(` and `: 380)` | notifications |
| 4 | pager: `dismiss --all` closes one deck (`bin/haseen-notification-dismiss:37` → `dismissAll` → `clearDeck`, `Service.qml:2353`, `:1628`) where its help says "every notification that is showing" | `--all` calls `pager dismissShown` (`Service.qml:1647`: every card shown, across decks, history and Recent kept). The header comment, the demo script's comment (`omarchy-dev-notification-demo:283`) and architecture §5.5's `pager` row say so. The pager's own `dismissAll` stays as it is: it is an IPC verb with its own callers. `dismissShown` does nothing while a reply is being typed into a card, so `--all` then prints `ok` and leaves everything up; the help text says so (review round) | `tests/test-notification.sh`: the `--all` call and the `dismissShown(): string` verb | pager |
| 5 | pager: a failed KDE Connect reply loses what was typed (`Toast.qml:892`, `:912` clear on send; the error is only a placeholder, `:854`); IPC `reply("")` shows another card's stale error (`Service.qml:2338`) | The text stays until the field closes (`onReplyingChanged`), so a refused reply can be sent again; the field's border turns `Theme.urgent` while there is an error; `sendReply` clears `replyError` once its guards pass (a refused send keeps the last error; review round), and the IPC `reply("")` path clears it before opening the field | `tests/test-pager.sh` qs harness: Enter sends, the text survives while replying, and clears when replying ends; static checks for both `replyError = ""` and the border | pager |
| 6 | pager: the panel is `Math.max(300, width \|\| 380)` (`Panel.qml:146`): unscaled, unclamped, wider than its siblings | `Theme.panelWidth(service.widthSetting)`, the cards' clamped width (`Service.qml:114`, 240-800) | `tests/test-pager.sh`: `Theme.panelWidth(root.service ? root.service.widthSetting`, no `Math.max(300,` | pager |
| 7 | pager: eight glyph-only panel buttons have no hover text (`Panel.qml:259-287`, `:549-570`; `SectionHeader.qml:53-67`) | A `HoverHandler` and `PanelToolTip` in each, plan 219's pattern; the section header takes a `clearTip`. Fifteen new strings, with Arabic. "Clear" alone is not used: its catalogue key is the weather's ("صافٍ"), so each Clear names what it clears | `tests/test-pager.sh`: eight `PanelToolTip`s, every text through `I18n.tr` (or the header's `clearTip`) | pager |
| 8 | pager: the held list's times are `"HH:mm"` (`Panel.qml:593`) where Recent and History follow `timeFormat` through `clockTime` (`:80`) | `root.clockTime(...)` | `tests/test-pager.sh`: `"HH:mm"` appears once, inside `clockTime` | pager |
| 9 | pager: the spec's `transient` hint is ignored, so transient notifications go to `live.json`, history and Held Back (`Store.js:54`, `:130`; `Service.qml:1452`; the server advertises `persistenceSupported: true`, `:2148`) | `Store.snapshot` reads `transient` (a boolean, or a byte as some senders send it; Omarchy's `Store.js:47`), and `SHAPE` defaults it to false. Muted and transient: nothing is stored or held, the sender's object is let go of. Shown and transient: shown, never written to `live.json`, so `storeClose` finds nothing to record. `storeForget` drops a live entry an earlier, non-transient version of the same notification left. `Store.putLive` also refuses a transient row and takes an older entry with its key out with it (review round). Recent is in memory only and keeps it | `tests/baseline.cjs` (run by `tests/test-pager.sh`): `transient: true`, `1`, absent, and an old row; `putLive` refuses a transient row and drops the older entry; each branch in `handleNotification` pinned as its whole block, so deleting either fails the test (checked by deleting the shown branch) | pager |
| 10 | pager: an update that lands while its card fades out is closed with it (`Service.qml:1415` still finds the leaving key; `:1545` updates it in place; `:1341` then closes it and tells the sender) | `unmarkLeaving(key)` (shared with `finishClose`) runs in `showRow` after the snapshot and before `Store.applyTo`, so the existing `retarget` brings the card back from where it was, as Omarchy does (`Service.qml:749`, `:865`). A revived card's expiry timer had already fired, and `onArrivalChanged` restarted it only while running, so it never expired again; it now restarts whenever the card is ticking with time left (review round) | `tests/test-pager.sh`: `showRow` unmarks the key right before `Store.applyTo`; the qs harness expires a 400 ms card, updates it, and sees it expire a second time | pager |
| 11 | pager: `sharingDetectionStatus` (`Service.qml:235`) is read by nothing and untranslated | Deleted | `tests/test-pager.sh`: absent from `Service.qml` | pager |

## Rejected options

- **The audit's `Theme.space(...)` for the notifications panel** (finding 3):
  the panel's card would be 32 px wider than haseen.pager's and every other
  panel's at the default theme. `Theme.panelWidth` keeps them one width; the
  offscreen render below shows both at 348 px of content in a 380 px card.
- **Changing the pager's `dismissAll` IPC verb to close every deck**
  (finding 4): `dismissShown` already does that, and the verb's one-deck
  meaning is an IPC contract (`docs/architecture.md` §5.5).
- **A runtime harness for the transient and fade-out paths**: building
  `Service.qml` needs a NotificationServer on a session bus; the static checks
  pin the two branches, and `baseline.cjs` runs the hint parsing in node and
  the plugin loads in the offscreen render.
- **Gating the card clock on `!popup`** (the audit's suggestion for finding
  2): a critical popup stays until dismissed, so it ages too.

## Known limits

- `storeForget` drops only the live entry. If an earlier, non-transient
  version of the same notification arrived while quiet, its history row
  (closed as held) stays; a transient update to it does not take that row
  back. Rare: a sender would have to switch a notification to transient
  in a later update.

## Left for the owner

The brief excludes these, from the audit's "Needs the owner" list:

1. **The bell's held count** (`Widget.qml:53` counts `service.heldRows`,
   which outlive the quiet; the panel's Held Back does not). Question: should
   the panel keep listing held notifications, and let them be cleared, after
   the quiet ends, or should the bell stop counting them?
2. **Collapsing duplicates** (Omarchy's `Store.isDuplicate`, a 2 s window).
   Question: should the pager merge identical notifications? It changes what
   shows.
3. **Forwarding `--transient` from the shim**: `omarchy-notification-send`
   still drops it (`omarchy-notification-send:11`, plan 204). The pager now
   honours the hint. Question: pass `-e` to notify-send?
4. **The `notifications` IPC target and Omarchy's six keys** (unchanged).
   Question: should SUPER + SHIFT + comma dismiss shown cards (keeping Recent)
   as Omarchy's does, and should the other verbs be routed to the pager?

## Owner steps

None. `haseen update` picks the change up; a shell reload shows it.

## Evidence

- Red first: `tests/test-ambient.sh` 274/278 (four new card checks failing),
  `tests/test-surfaces.sh` 121/123, `tests/test-pager.sh` 80/96,
  `tests/test-notification.sh` 49/50.
- Offscreen render (Quickshell, `QT_QPA_PLATFORM=offscreen`, software
  renderer, scratch HOME): the pager panel, the notifications panel and a
  section header with Clear and fold load without QML errors; both panels are
  348 px of content (`Theme.panelWidth(380)`), a 380 px card. Tooltips need a
  hover and were not drawn.
- First head (pull request #189): affected 21 files, 3055/3055; lint, docs,
  i18n and secrets clean.

## Review round

The Sonnet review of the first head requested changes; this round merged
`main` (plan 227, #186) and fixed them:

- **A revived card never expired again** (should-fix): the review reproduced
  it in the `tests/test-pager.sh` harness. The harness now expires a 400 ms
  card, updates it, and needs a second expiry: red at 97/98, green after the
  `Toast.qml` `onArrivalChanged` change (finding 10).
- **The transient checks were substrings of each other** (should-fix): each
  branch is now pinned as its whole block; deleting the shown branch fails
  the test (97/98). `Store.putLive` refuses a transient row, which
  `baseline.cjs` checks at run time (red, then green; finding 9).
- **Nits**: the dismiss help text says `--all` leaves cards up while a reply
  is being typed (finding 4); a card reads the clock when shown again, tested
  in a window, red without the handler (finding 2); `sendReply` clears the
  error only past its guards (finding 5); the history row an earlier muted
  version leaves is a known limit (above).

After the round: `tests/test-pager.sh` 98/98, `tests/test-notification.sh`
50/50, `tests/test-ambient.sh` 279/279, `tests/test-surfaces.sh` 123/123;
`tests/run.sh --affected origin/main` (21 files: aipanel, ambient,
bar-tooltips, bg-transition, border-sides, capture-toolbar, core, i18n,
keybinds, menu, native-imports, notice, notification, omarchy-45,
omarchy-commands, omarchy-menu, pager, polkit, shell, surfaces, vapt)
3058/3058; `tools/lint.sh` lint OK; `tools/check-docs.sh` OK;
`tools/i18n.py check` fresh and complete for en, ar.
