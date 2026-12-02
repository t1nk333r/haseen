# Plan 213: Battery history, sleep drain, health and a charge to 100% once, from Omarchy 4.6

## Status

- **Priority**: P3
- **Effort**: M
- **Risk**: LOW-MEDIUM (two new root-installed files, both opt-in: a udev
  rule, installed by `haseen setup battery-limit on`, that runs `haseen
  battery limit rearm` on a power_supply change only while a charge to 100%
  once is marked, and a system-sleep hook
  installed only by `haseen setup sleep-stats on`. The panel only reads.
  Every root write goes through `common.sh` and has a dry run)
- **Depends on**: 060 (the charge limit and its boot and resume restore),
  075 and 076 (haseen.battery's warnings and panel), 204 (the
  `omarchy-battery-limit` translation)
- **Category**: desktop, power
- **Planned at**: 2026-12-02, in the Omarchy 4.6 batch (plans 203 onward),
  wave 2
- **State**: DONE 2026-12-02 (pull request; review and merge are the
  coordinator's, turning the two opt-in pieces on is an owner step)

## Decision (owner)

The owner wrote "Omarchy 4.6" and read a survey of v4.6.0-rc2. Asked "Which
parts of Omarchy 4.6 should haseen take on?", the owner chose "Compatibility
(Recommended)", "Desktop features" and "Agents / local models". Not chosen:
"System tuning" (keeping things off swap, Btrfs mount options, shader caches,
ntsync, rtkit, boot not waiting on the network). Asked "Start now from rc2, or
wait for 4.6.0 final?", the owner chose "Start now on rc2 (Recommended)".
After the wave 1 audit the owner wrote "go until you finish everything"
(2026-12-02), which covers the rest of the 4.6 work the owner chose.

This plan is part of "Desktop features": 4.6's battery history, sleep drain,
battery health and charge limit in the power panel.

Standing decisions kept: a new optional behaviour is off by default unless
the owner approved it on (CLAUDE.md). haseen.battery's service is approved on
(owner, 2026-10-07, plan 075), and its panel is part of the desktop. Neither
new background piece here is approved: the sleep recorder and the rule that
ends a charge once are both off until the owner turns them on (Owner steps).
No polling under 2 s (`docs/architecture.md` §6).

## Problem

Omarchy 4.6 added five battery changes. haseen's power panel
(`share/haseen/shell/plugins/haseen.battery/Panel.qml`, plan 076) already had
the charge, time, draw, energy, UPower's health, cycles, the power profile and
charge-limit pills (60, 80, Full) through `haseen battery limit` (plan 060).

1. **Battery history** (f3efe0800, #20881). The power panel charts the last
   24 hours: level per hour, time on external power, battery used, and
   screen-on time. Omarchy's battery service tallies them itself: a 30 s
   timer records an hour's usage in memory
   (`shell/plugins/services/battery/Service.qml@v4.6.0-rc2:64-79,213-220`,
   `BatteryModel.js@v4.6.0-rc2:67`), and `omarchy-brightness-display` tells it
   when the screen blanks (`bin/omarchy-brightness-display@v4.6.0-rc2:98-104`).
   The panel draws `usageChart`
   (`shell/plugins/panels/power/Model.js@v4.6.0-rc2:187`). haseen had no
   history.
2. **Sleep drain** (f7bdd8378, #20379). A system-sleep hook records the
   battery's energy before and after each sleep and the hardware sleep
   residency (`default/systemd/system-sleep/omarchy-sleep-stats@v4.6.0-rc2`:
   `/run/omarchy/last-sleep`, `:22`; design voltage for charge-based
   batteries, `:69,89`; `/sys/power/suspend_stats/last_hw_sleep`, `:172`;
   the low-power-idle counter, `:103`), and `omarchy-battery-status --shell`
   prints it for the panel. haseen recorded nothing.
3. **Battery health** (same commit). `omarchy-battery-status` computes full
   against design capacity, from UPower or sysfs. haseen's panel showed
   UPower's `healthPercentage` only (`Model.health`, plan 076), so a battery
   UPower reports no capacity for showed no health.
4. **The charge limit and `omarchy-battery-limit`** (same commit). 4.6 adds
   `status`, `on`, `off`, `toggle` and `once`: charge to 100% one time, then
   cap again. It sets the cap through UPower's `EnableChargeThreshold`
   (`bin/omarchy-battery-limit@v4.6.0-rc2:93`), keeps a `top-up-once` file
   (`:13`, `:141`) and re-arms from its shell when the battery is full or
   unplugged, 2 s after an unplug
   (`Service.qml@v4.6.0-rc2:128,163-165,234-236`,
   `BatteryModel.js@v4.6.0-rc2:41`). Plan 204 translated status, on, off and
   toggle onto `haseen battery limit` and refused `once`
   (`share/haseen/omarchy/bin/omarchy-battery-limit` before this plan). In
   haseen the limit is a root write of `charge_control_*_threshold` (plan
   060), so a re-arm from the shell would ask for the password in a terminal.
5. **Two fixes.** "Warn on low battery even when line power is online"
   (#11161, a91badb52): `isDischarging` required UPower's `OnBattery`, which
   a dock weaker than the machine keeps false
   (`BatteryModel.js@v4.6.0-rc2:8`). "Keep the charging icon while the
   battery's charge rate is still stale" (#19046, d7586fb52): right after
   plugging in, a battery reporting 0 W made `chargeThresholdActive` show the
   threshold glyph and label; 4.6 waits 90 s (`rateFresh`,
   `panels/power/Model.js@v4.6.0-rc2:55,65`, `Panel.qml@v4.6.0-rc2:109-114`).

## Change

### History from UPower, not a recorder

- New `bin/haseen-battery-history` (`haseen battery history [--hours N]`):
  finds the system battery over `EnumerateDevices` (`:79`; Type 2 and
  PowerSupply true, so not a mouse and not the display device, which UPower
  keeps no history for) and calls
  `org.freedesktop.UPower.Device.GetHistory("charge", N h, 400)` (`:88`)
  through `busctl --system`. Prints `EPOCH<tab>PERCENT<tab>STATE`, oldest
  first; nothing without busctl, UPower or a battery. UPower records a point
  whenever the charge or state changes and saves them in `/var/lib/upower`,
  so haseen samples nothing.
- `Model.js`: `historyPoints` (`:230`), `historyChart` (`:259`): 24 hourly
  columns (UTC hours, as Omarchy's); each column's level is its last point,
  an hour with none keeps the level before it, marked unmeasured; seconds on
  external power from each point's state (charging, fully charged, pending
  charge) to the next point; battery used as every drop between points that
  ends in the hour, leaving out a drop from a point older than the window (as
  4.6's third commit of #20881). `historySummary` (`:310`) and
  `historyCaption` (`:325`) write "On power 7 h 40 min · 60% used" and one
  hour's line.
- `Panel.qml`: `historyProc` (`:145`) runs the command when the panel opens
  and again on a state change, as the status read does; never on a timer. A
  "Last 24 hours" section (`chartBox`, `:300`) draws one bar per hour in
  Rectangles (success where the hour had time on power, accent on battery,
  faint where nothing changed) with the summary under it, or the hovered
  hour's line. Reason for the on-screen element (CLAUDE.md "No visual
  clutter"): it is inside the power panel, which opens on demand, and it is
  the panel's answer to "where did the battery go".

### Sleep drain, opt-in

- New `bin/haseen-battery-sleep`: `record pre|post ACTION` (root, from the
  hook) notes the energy before a sleep (`record_pre`, `:98`) and after it
  writes `/run/haseen/last-sleep` (`record_post`, `:111`): duration, drain in
  % and %/h and W, whether a charger was in at either end, and for s2idle the
  share in the deepest state, from `last_hw_sleep` (`:131`) else the
  low-power-idle counter's change. Charge-based batteries use the design
  voltage (`:61`). `status` prints one line. Every write goes through
  `write_root_file` and `run_root`.
- New `share/haseen/systemd/system-sleep/haseen-sleep-stats`, a hook that
  only execs `haseen battery sleep record "$1" "$2"`, as plan 060's hook
  does.
- New `bin/haseen-setup-sleep-stats on|off|status`: installs or removes the
  hook (`install_root_file`, `run_root rm`). Off by default.
- `haseen battery status --shell` prints `sleep_*` keys (`sleep_lines`,
  `bin/haseen-battery-status:168`) for a sleep of 5 minutes or more on
  battery; the panel adds a "Last sleep" row (`Panel.qml:61`), in the warning
  colour when s2idle spent under 80% in the deepest state (Omarchy's
  `isLowS0ix` threshold).

### Health

`haseen battery status --shell` prints `health` from `energy_full` against
`energy_full_design` (or the charge pair), capped at 100% (`health`,
`bin/haseen-battery-status:146`). The panel uses UPower's figure first and
this one when UPower has none (`Panel.qml:59`).

### A charge to 100% once

- `bin/haseen-battery-limit`: `once` (`:265`) needs a limit below 100%, held
  now or recorded, and the rule below; it writes 0-100, records the limit and
  marks the charge with `/etc/haseen/charge-once` (`record`, `:160`). `rearm`
  (`:287`) and `restore` end it, removing the mark, when the battery is full
  (`full`, `:114`) or no Mains or USB supply is online (`plugged`, `:103`),
  believing an unplug only when it still holds 2 s later
  (`HASEEN_REARM_SETTLE`, `:184-192`), Omarchy's debounce for USB-C
  renegotiation. `save` at shutdown keeps the pending charge (`:295`); `set`
  and `off` clear it. `status` names it.
- New `share/haseen/default/udev/90-haseen-charge-limit.rules`: while the
  mark is there (`TEST==`), on a charger going offline or a battery reporting
  Full or Not charging, run `haseen battery limit rearm` as root. The rest of
  the time no power_supply event runs anything. `haseen setup battery-limit on` installs it
  with the unit and hook and reloads udev; `off` removes it
  (`bin/haseen-setup-battery-limit:19,79,93`). An install from before this
  plan has no rule, so `on` installs it again (`any_installed`, `:52`).
- `haseen battery status --shell` prints `limit_once`, `limit_cap` and
  `limit_rearm` (`:159-199`); the panel's limit pills show the limit the
  charge returns to, and a "100% once" pill appears where the rule is
  installed (`chargeOnce`, `Panel.qml:106,408`; a second press puts the limit
  back now).
- `omarchy-battery-limit once` is `haseen battery limit once`, and `toggle`
  counts a pending charge once as capped, as 4.6's toggle counts `once` as on
  (`bin/omarchy-battery-limit@v4.6.0-rc2:147-151`); its `commands.tsv` row
  says so. This changes plan 204's shim and its one test line
  (`tests/test-omarchy-46.sh`).

### The two fixes: haseen has neither bug

- **#11161.** haseen's warnings read the battery's own state, never
  `OnBattery`: `BatteryLogic.power()` maps UPower's state and `reading()`
  takes no `onBattery` (`BatteryLogic.js`, plan 075). The new tests feed a
  draining battery with `onBattery: false` and get the warning, and check
  that neither `Service.qml` nor `BatteryLogic.js` mentions `onBattery`. They
  pass on `main` too: there was no failing test to write, and nothing to port.
- **#19046.** haseen's glyph comes from the state alone (`Model.glyph` with
  `isCharging(state)`, `Widget.qml`), never the rate. The holding line comes
  from `haseen battery status`, which says holding for a 0 W charging battery
  only at or above the limit's ceiling (`bin/haseen-battery-status`, plan
  060): a stale 0 W at 50% under a 75-80% limit is "charging" (new test). The
  90 s wait is not needed; both tests pass on `main`.

### Tests and fakes

- `tools/fake-upower.py`: the battery answers `GetHistory` from
  `$FAKE_UPOWER_HISTORY`, newest first as UPower does, and the display device
  refuses it as UPower's composite does.
- New `tests/test-omarchy46-battery.sh` (124 checks): the history command
  against a stub busctl (sorting, the mouse and line power skipped, bad
  points dropped, `--hours`) and against the fake over real busctl; `once`,
  `rearm`, `restore`, `save`, `set` and the shim's `toggle` on fixture sysfs
  with sudo logged, the USB-C flap kept, dry runs pure; the rule's two lines;
  setup's install, upgrade and removal of the rule; health from energy and
  charge files; the sleep record through the hook (s2idle, hibernate, a
  charger, a short sleep, a charge-based battery) and its status forms;
  `setup sleep-stats`; 36 model checks under the real Qt JS engine; the panel
  in the real Quickshell engine against the fake (chart, once pill, last
  sleep row, health).

### Docs

`docs/architecture.md` (the plan 060 paragraph) names the new verbs, the rule
and the sleep record; `handoff.md`'s battery row cites this plan;
`NOTICE.md` has a row for what is adapted from 4.6.

## Rejected options

- **Omarchy's in-shell recorder** (a 30 s timer tallying hours,
  `Service.qml@v4.6.0-rc2:213-220`): UPower already records every change, so
  a second recorder adds a background job the owner has not approved and
  wakes every 30 s for nothing. Reading UPower's history costs nothing until
  the panel opens.
- **Screen-on time in the chart**: it needs the shell told of every DPMS
  change (`omarchy-brightness-display@v4.6.0-rc2:98-104`) and a recorder to
  keep it. Without one the chart shows level, time on power and use.
- **Setting the limit through UPower's `EnableChargeThreshold`**, as 4.6
  does: plan 060 found UPower reporting a fixed 75-80% window whatever the
  hardware held, and haseen's limit is the kernel's thresholds with a record;
  two writers would disagree.
- **Re-arming from the shell**, as 4.6 does: in haseen the write needs root,
  so the shell would open a password terminal when the battery fills, maybe
  unattended. The udev rule runs as root on the event itself.
- **A `once` without the rule**: nothing would put the limit back but a
  reboot (and not even that, since `restore` keeps a pending charge), so the
  battery would sit at 100%: refused, naming the setup.
- **Installing the sleep hook with the desktop layer**, as Omarchy does:
  a background recorder needs owner approval to be on by default.
- **Keeping a sleep history file** (`/var/lib/omarchy/sleep-history.tsv`,
  `omarchy-sleep-stats@v4.6.0-rc2:23`): the panel shows the last sleep; a
  history no screen reads is not kept.
- **A Canvas chart or QtQuick.Shapes**: bars are 24 Rectangles; Canvas
  draws wrong on the software renderer at fractional scales.
- **Porting 4.6's 90 s charge-rate wait and the OnBattery change**: haseen
  has neither bug (above).

## Owner steps

Both new background pieces are off. To turn them on, on IO and luna:

```sh
haseen update                       # or install this tree
haseen setup battery-limit on       # again, if it was on: installs the udev rule for "100% once"
haseen setup sleep-stats on         # optional: the panel's Last sleep row
```

Then, on a laptop with a limit set, the power panel shows "100% once"; a
press asks for the password once, and the limit comes back by itself when
the battery is full or the charger is unplugged
(`haseen battery limit status` shows it). After the first suspend of 5
minutes or more on battery, the panel shows Last sleep. To turn either off:
`haseen setup sleep-stats off`, `haseen setup battery-limit off`.

The chart needs nothing: UPower keeps the history. On a laptop whose UPower
returns no history (`haseen battery history` prints nothing), the section
stays hidden.

## Verification

- `tests/run.sh tests/test-omarchy46-battery.sh`: 124/124.
- `tests/run.sh --affected origin/main`: 80 files, 8460/8464. Three of the
  four failures are the worktree's long socket paths (test-media's fake bus,
  test-menu-back's and test-wooting's IPC sockets); from a short bind mount
  those three pass. The fourth, test-agent-accounts' "and says where a plain
  CLI follows it", read the laptop's own `/etc/mise` file; plan 210 (pull
  request #165) fixed that, and after rebasing onto it test-agent-accounts,
  this file and test-omarchy-46 pass together (617/617). `tests/test-battery-limit.sh` and
  `tests/test-battery-status.sh` pass with this file (196/196 together).
- `tools/lint.sh`: lint OK; `tools/check-docs.sh`: OK; gitleaks and the
  privacy patterns over the branch range: clean.

## Review

Claude Sonnet 5.5 approved the first head of pull request #169 with no
blocker or should-fix. Two nits are taken: `haseen setup battery-limit
off` during a pending charge to 100% once now puts the recorded limit back
first (`haseen battery limit set END START`), since nothing would after the
rule is gone (`tests/test-omarchy46-battery.sh`, "off during a charge once
puts the recorded limit back first"); and `once` writes its mark before
lifting the limit, so a crash between the two leaves a mark the next rearm
or restore acts on, never an untracked battery at 100%. A duplicated test
helper and assertion are gone. Left as recorded: a battery that sits at 100%
still reporting "Charging" with the charger in raises no rearm event until
it is unplugged or reports Full; the limit then comes back on unplug.

The delta review of those fixes approved them and found that a record
edited by hand into nonsense (`end=0`, or two `end=` lines) made `setup
battery-limit off` stop before removing the rule. The restore now reads the
first value of each and only warns when it fails, so `off` always removes
the rule (test: "a record edited into nonsense does not stop off"); the test
also checks the restored end and that the limit comes back before the rule
goes. Left as recorded: when `once` fails to lift the limit, its mark stays
and `status` says "charging to 100%" while the battery stays limited, the
safe direction, until the next unplug or Full clears it.

