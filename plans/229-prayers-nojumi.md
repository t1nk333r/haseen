# Plan 229: haseen.prayers takes upstream's Nojumi method and the 2.4.0 reminder lead

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. A new method no one has saved yet; every existing method
  computes the same times (the engine suites pass unchanged). One behaviour
  change for people who turned notifications on: the advance reminder now
  comes at the accent lead (15 minutes by default) instead of 10 (below).
- **Depends on**: 026 109 197
- **Category**: shell
- **Planned at**: 2026-12-08, owner request (below)
- **State**: DONE 2026-12-08 (branch `plugins/prayers-nojumi`; counts below)

## Decision (owner, 2026-12-08)

The owner asked: "there are movemet on plugin i forked see which is which and
tell me". The coordinator compared each forked plugin with its upstream and
listed omaprayers' Nojumi method among the moves. The owner then said:
"start\nand reaudit all of the plugins and do easy wins and QoL changes".
This plan ports omaprayers' 2.4.0 and 2.5.0 into haseen.prayers. Opus builds
and Sonnet reviews, as for plans 218 to 225 (memory: haseen-reviewer-model).

## Problem

`UPSTREAM.md` named `e101d4c` (tag v2.5.0) as the upstream base
(`share/haseen/shell/plugins/haseen.prayers/UPSTREAM.md`, before this plan),
yet the plugin had no Nojumi method, which upstream has at
`omaprayers@e101d4c:Engine.js:349`.

**The true base was v2.3.4.** Counting changed lines between haseen's files
on `main` (e36d543d) and each upstream commit
(`diff <(git -C omaprayers show $c:$f) $f | grep -c '^[<>]'`):

| upstream commit | Engine.js | Model.js | PanelHorizon.qml | PanelDisplay.qml |
|---|---:|---:|---:|---:|
| `omaprayers@e101d4c` (v2.5.0) | 107 | 251 | 256 | 499 |
| `omaprayers@4a4ae4e` (v2.4.0) | 57 | 238 | 233 | 483 |
| `omaprayers@7ec587c` | 86 | 248 | 233 | 486 |
| `omaprayers@6110123` (v2.3.4) | 57 | 238 | 233 | 483 |
| `omaprayers@c5f5e12` (v2.3.3) | 57 | 308 | 237 | 483 |

`omaprayers@6110123` and `omaprayers@4a4ae4e` tie on these four files (4a4ae4e changed only
`Panel.qml`, the manifest and docs). 4a4ae4e removed `notifyBeforeMinutes`
(`omaprayers@4a4ae4e:Panel.qml`), and haseen still read it
(`Service.qml:107` and `:524` on `main`), so the port is v2.3.4. The 57
`Engine.js` lines that remain are all haseen's own: the `N_` markers of plan
109, the provider string, and plan 197's Asr guard. The fork's 2.6.0–2.8.0
numbers are its own and do not mean it had upstream 2.4.0 or 2.5.0.

## What upstream changed after v2.3.4

- `omaprayers@7ec587c` added Nojumi as method 24 and turned Hanafi off for
  Qum (0) and Tehran (7) too (`omaprayers@7ec587c:Engine.js:350`, `:90`,
  `:106`).
- `omaprayers@182dd52` finished it: local id 1000, outside AlAdhan's range;
  only Nojumi fixes Asr; the saved `hanafi` and `midnightMode` are never
  rewritten, the value in effect is derived (`omaprayers@e101d4c:Engine.js:568`
  `hanafiSupported`, `effectiveSchool`, `effectiveMidnightMode`); Maghrib 4.5°
  for `Asia/Tehran`, 3.75° elsewhere (`:615`); the panel greys the Asr choice
  and shows a note (`omaprayers@e101d4c:PanelDisplay.qml:300`, `:314`); 12-hour
  clocks keep the Horizon timetable readable
  (`omaprayers@e101d4c:PanelHorizon.qml:373`, `:409`, `:522`).
- `omaprayers@4a4ae4e` (2.4.0): one lead for the bar accent and the advance
  reminder (`omaprayers@e101d4c:Panel.qml:452`); `notifyBeforeMinutes` is gone.

## Change

- **Engine.** Nojumi in `METHODS` before Custom
  (`share/haseen/shell/plugins/haseen.prayers/Engine.js:357`), with its English
  and Arabic names as upstream has them; `hanafiSupported`, `effectiveSchool`
  and `effectiveMidnightMode` (`:578`–`:592`); the Iran angle (`:625`); the
  effective values used by `prayerTimes`, `dayTimes` and `normalizedConfig`.
  Plan 197's Asr guard and plan 109's `N_` markers stay.
- **Model.** The note (`Model.js:89`, both languages in the plugin's own
  pairs; the English is reworded without a semicolon, the meaning is
  upstream's), `hanafiSupported` (`:235`), and the method description that
  says Isha is estimated (`:257`).
- **Service.** `hanafiSupported`, the effective `hanafi`/`school` and
  `midnightMode` (`Service.qml:81`–`:85`); the tick passes
  `highlightBeforeMinutes` as the reminder lead (`:530`), and
  `notifyBeforeMinutes` is no longer read.
- **Panel.** The Asr chips are disabled at half opacity under Nojumi, as
  `PrayerButton.qml` dims, and the note shows beneath them in the caption
  role and the faint colour (`PanelDisplay.qml:301`, `:317`). No new
  always-visible element: the note shows only inside the settings fold, and
  only while Nojumi is selected.
- **Horizon, 12-hour clocks.** The clock column grows to its text
  (`PanelHorizon.qml:458`); the imsak caption hides before the Fajr name would
  be cut (`:422`, `:438`); the night labels sit in a Flow (`:615`) that wraps.
- **Manifest.** `notifyBeforeMinutes` removed; the method, `hanafi`,
  `midnightMode` and `highlightBeforeMinutes` descriptions say what Nojumi and
  the accent lead now do.
- **Records.** `UPSTREAM.md` gives `e101d4c` as the base since this plan and
  says the port matched `omaprayers@6110123` before; `NOTICE.md`'s row says
  so too.

### Reminder lead: ported, haseen's own features do not cover it

The fork's 2.6.0–2.8.0 features are iqama offsets, Jumu'ah, Friday's
istijabah reminders and the chime controls (`UPSTREAM.md`). The istijabah
reminders have their own lead and repeat (`Service.qml:139`–`:146` on `main`,
`Model.js` `notificationEvents`), and the chime only plays with a
notification; none sets when the advance prayer reminder comes. That lead was
`notifyBeforeMinutes`, which no panel control edited: the panel's slider is
the accent lead (`PanelDisplay.qml:955`–`:957` on `main`). So upstream's
change is the fix here too: the one slider people can reach now moves the
reminder. Notifications are off by default, so a default setup changes
nothing; with them on, the reminder comes 15 minutes ahead instead of 10.

## Rejected

- **Nojumi as method 24 with Qum and Tehran losing Hanafi** (`omaprayers@7ec587c`):
  upstream reverted it in `omaprayers@182dd52` because it changed existing
  methods' behaviour.
- **Upstream's `setCalculationMethod()`.** Upstream added it so changing the
  method wrote nothing else. haseen's picker already writes only
  `calculationMethod` (`PanelDisplay.qml:279`), and `tests/Nojumi.test.js`
  runs that handler to prove it.
- **Upstream's left-packed night labels.** Upstream's Flow packs the four
  labels at the start with a 12 px gap. Here they stay spread across the
  width while they fit (the Flow's spacing is the old filler width, floored,
  and at least `sp(12)`), so the 24-hour panel looks as before; they wrap only
  where upstream's would.
- **Honouring a saved `notifyBeforeMinutes`.** It would keep a value no panel
  control shows, under a slider that would then not do what its row says;
  upstream ignores it too. Owner steps say how to keep 10 minutes.
- **Upstream's QML lifecycle tests and probes** (`IpcLifecycle`,
  `EngineProbe.qml`, `engine-probe.js`): Omarchy host tests, not ported since
  plan 026.
- **Upstream's docs** (CHANGELOG, CONFIGURATION, VALIDATION, the desktop test
  report): haseen does not carry them; the manifest descriptions say the same.

## Tests

- `tests/Engine.test.js`: upstream's two Nojumi cases with its reference
  clocks (Fajr 05:17, Maghrib 19:39, midnight 00:21 in Stafford, Virginia on
  2026-09-11), plus the 3.75° angle outside Iran; the catalogue now 25
  methods; the property matrix expects equal Asr under Nojumi. 15 scenarios
  pass (13 before).
- `tests/Model.test.js`: Nojumi's labels, short name, description and
  `hanafiSupported`. 64 scenarios pass.
- `tests/Nojumi.test.js` (new, upstream's, 7 cases): Nojumi equals Custom
  18/3.75/15 with standard Asr and sunset-to-Fajr midnight without mutating
  the config, the Iran angle and tuning, every other method keeps both
  schools and midnights, `Service.qml`'s real bindings and PanelDisplay's real
  picker handler restore saved choices after leaving Nojumi, the Asr choice is
  disabled with its note, both languages disclose the estimate, and the
  schedule metadata matches.
- `tests/NotificationLead.test.js` (new, upstream's, 10 cases): runs
  `Service.qml`'s bindings and `tick()` under a fake clock: one reminder at
  leads 5, 15, 20, 60 and 120 with no legacy 10-minute one, the manifest's
  default lead with an old saved value, the manifest no longer declares the
  old key, Off keeps the prayer-time notification, notifications off sends
  none, and a lead change applies at once.
- `tests/test-prayers.sh` runs both new suites: 46/46 (44 before).
- `tests/run.sh --affected origin/main` (68 files, the plugin-tree scans
  included): 5892/5897 from the T3 worktree. The five are not this change:
  `test-media`, `test-menu-back` and `test-wooting` abort on Unix socket
  paths past 108 bytes ("AF_UNIX path too long", "Failed to start IPC
  server") and pass from a short checkout, and `test-theme-haseen`'s two
  "Hyprland accepts the theme" checks fail on `main` too (this machine's
  Hyprland caps `decoration.shadow.render_power` at 4). Those four files from
  short checkouts: 452/454 on `main` (e36d543d) and 452/454 on this branch,
  the same two failing.
- `tools/lint.sh`: lint OK. `tools/check-docs.sh`: OK. gitleaks on the
  branch's range: no leaks; the privacy grep prints nothing.
- Seen offscreen: a scratch Quickshell harness (software renderer,
  `QT_QPA_PLATFORM=offscreen`) loaded `Service.qml` with Nojumi, Qom,
  `Asia/Tehran`, `hanafi: true` and a 12-hour clock, and `grabToImage` saved
  the Horizon panel with its settings fold, English and Arabic (mirrored): the
  Asr chips dimmed with Shafi selected, the note under them, "Nojumi" in the
  footer and picker, no QML warnings. At a narrow width the imsak caption hid
  and the night labels wrapped onto two lines.

## Owner steps

- After `haseen update`, if you had prayer notifications on, the advance
  reminder comes at the accent lead (15 minutes unless you changed it). To
  keep 10 minutes, set the panel's Accent lead slider to 10. A
  `notifyBeforeMinutes` line in `~/.config/haseen/shell.json` is now ignored
  and can be removed.
