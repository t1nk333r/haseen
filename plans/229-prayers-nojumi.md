# Plan 229: haseen.prayers takes upstream's Nojumi method and the 2.4.0 reminder lead

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. A new method no one has saved yet; every existing method
  computes the same times (the engine suites pass unchanged). One behaviour
  change, only with notifications on and no `notifyBeforeMinutes` saved: the
  advance reminder comes at the accent lead (15 minutes by default) instead
  of the old default 10 (below). A saved `notifyBeforeMinutes` keeps its time.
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
  reminder (`omaprayers@e101d4c:Panel.qml:452`); upstream drops `notifyBeforeMinutes`
  (haseen still honours a saved one, below).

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
  `midnightMode` (`Service.qml:81`–`:85`); a `reminderLead` binding (`:115`)
  that is a saved `notifyBeforeMinutes` when shell.json has one and the
  accent lead otherwise, which the tick passes to `notificationEvents`
  (`:533`).
- **Panel.** The Asr chips are disabled at half opacity under Nojumi, as
  `PrayerButton.qml` dims, and the note shows beneath them in the caption
  role and the faint colour (`PanelDisplay.qml:301`, `:317`). No new
  always-visible element: the note shows only inside the settings fold, and
  only while Nojumi is selected.
- **Horizon, 12-hour clocks.** The clock column grows to its text
  (`PanelHorizon.qml:458`); the imsak caption hides before the Fajr name would
  be cut (`:422`, `:438`); the night labels sit in a Flow (`:615`) that wraps.
- **Manifest.** `notifyBeforeMinutes` is no longer declared, so it is a
  hidden legacy key; the method, `hanafi`, `midnightMode` and
  `highlightBeforeMinutes` descriptions say what Nojumi and the accent lead
  now do, and the last says a saved `notifyBeforeMinutes` still wins.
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
nothing; with them on and no saved `notifyBeforeMinutes`, the reminder comes
15 minutes ahead instead of the old default 10.

### Unlike upstream, a saved `notifyBeforeMinutes` is still honoured

Upstream 2.4.0 ignores a saved `notifyBeforeMinutes`. The review of pull
request #185 asked haseen to keep it: people do have it saved in shell.json
(the batch coordinator found it set on one of the owner's machines), and
dropping it would silently move their reminder. So a saved value wins, as
`reminderLead`; everyone else gets the accent lead. A saved value also wins
when the accent lead is 0, so someone who turned the bar tint off that way
keeps their reminders, and a saved 0 sends no advance reminder, as before.

This only works because the manifest no longer declares the key: the plugin
host merges manifest defaults into the settings it hands the service
(`share/haseen/shell/Haseen/Plugins.qml:162`–`:173`), so with the old
declaration (default 10) every user would read as having saved 10.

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
- **Ignoring a saved `notifyBeforeMinutes`, as upstream does.** The first
  head of pull request #185 did; review rejected it because it silently moved
  saved reminder times (above).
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
- `tests/NotificationLead.test.js` (new, adapted from upstream's, 14 cases):
  runs `Service.qml`'s bindings and `tick()` under a fake clock: one reminder
  at accent leads 5, 15, 20, 60 and 120 with no other; with nothing saved, the
  manifest's default lead; the manifest does not declare the legacy key; a
  saved `notifyBeforeMinutes` of 10 or 30 gives its own reminder time over an
  accent lead of 15, and no second one; a saved 0 sends no advance reminder;
  accent lead 0 with a saved 10 still reminds at 10; accent lead Off with
  nothing saved keeps the prayer-time notification; notifications off sends
  none; a lead change applies at once. The four legacy cases fail against the
  first head's `Service.qml` (10 pass, 4 fail) and pass now.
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
- Second head (review round, legacy key honoured), `tests/run.sh --affected
  origin/main` from a short-path checkout: 6266/6268; the two failures are
  `test-theme-haseen`'s Hyprland checks above, which fail on `main` too.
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

- None where `~/.config/haseen/shell.json` has `notifyBeforeMinutes`: the
  reminder keeps that time. To let the panel's Accent lead slider move the
  reminder instead, remove that line.
- With prayer notifications on and no `notifyBeforeMinutes` saved, the advance
  reminder now comes at the accent lead (15 minutes unless you changed it)
  instead of 10. To keep 10, set Accent lead to 10.
