# Plan 230: Bar widget fixes from the plugin re-audit

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. Six small fixes, one per finding; each changes one control
  or one comment and none changes a default.
- **Depends on**: 095 (haseen.power, haseen.updates), 183 (`haseen update`
  in one step), 220 (icon-only battery, the open-panel mark)
- **Category**: bar widgets
- **Planned at**: 2026-12-08, owner decision (below)
- **State**: DONE 2026-12-08 (branch `plugins/bar-fixes`)

## Decision (owner, 2026-12-08)

The owner asked to "start", then: "and reaudit all of the plugins and do easy
wins and QoL changes". The re-audit of the bar group ran read-only on `main`
at e36d543d. This plan takes its findings for haseen.bluetooth,
haseen.updates, haseen.sysusage, haseen.battery, haseen.power and
haseen.clock. The battery's right click reuses haseen.power's code and keeps
today's icon-only default. The three hover-text findings (network,
active-window and media, kblayout) are left for the owner: plan 207 left
tooltips off bar widgets (plans/207-omarchy46-lock-bar-layout.md:181-182).

Every cited line was rechecked on `main` at e36d543d before the change; all six
findings reproduce, and none was dropped.

## Findings and fixes

| Finding | Fix | Test | Commit |
|---|---|---|---|
| haseen.bluetooth: the power switch and the right click cannot turn on Bluetooth that rfkill blocks | both run `omarchy-bluetooth-power on\|off` | `tests/test-widgets-b.sh` | `bluetooth: power on and off through the rfkill helper` |
| haseen.updates: the bar keeps the old count for up to 30 minutes after `haseen update` | `haseen update` counts again when the packages are done | `tests/test-update-all.sh` | `update: count the updates again when the update is done` |
| haseen.sysusage: process command lines are drawn as rich text | every Text in the panel is plain text; the header comment names the sidecar | `tests/test-widgets-a.sh` | `sysusage: draw the panel's text as plain text` |
| haseen.battery: no right click to show or hide the percentage | haseen.power's toggle and writer | `tests/test-battery.sh` | `battery: show or hide the charge on a right click` |
| haseen.power: the open-panel mark never shows under it | `barPanel: "haseen.battery"`; Model.js names the right test | `tests/test-bar-basics.sh` | `power: mark the power button while the battery panel is open` |
| haseen.clock: the click is the only bar IPC call addressed by config path | `qs ipc --pid` | `tests/test-widgets-a.sh` | `clock: open the calendar in the clock's own shell` |

### haseen.bluetooth

On `main`, the bar's right click wrote `adapter.enabled = !adapter.enabled`
(plugins/haseen.bluetooth/Widget.qml:35), and so did the panel's switch
(plugins/haseen.bluetooth/Panel.qml:139). That is BlueZ's `Powered`, which
BlueZ refuses while rfkill soft-blocks the radio. haseen's own helper turns
Bluetooth off with that block (share/haseen/omarchy/bin/omarchy-bluetooth-power:62),
and so does an airplane key. After either, the switch flipped back and the
right click did nothing, beside the panel's own "Bluetooth is blocked
(rfkill)." (Panel.qml:152).

Both controls now run `Paths.haseenPath + "/omarchy/bin/omarchy-bluetooth-power"`
with `off` while on and `on` while off. The helper's `on` unblocks rfkill,
waits for the adapter and falls back to `bluetoothctl power on`
(omarchy-bluetooth-power:48-58). Its `off` sets the block, which
systemd-rfkill keeps across a reboot; `Powered=false` did not survive
bluetoothd's AutoEnable. Omarchy's panel does the same through
`omarchy-bluetooth on|off` (shell/plugins/panels/bluetooth/Panel.qml:638-641,
v4.6.0-rc2). The switch stays bound to `root.on`, so it follows BlueZ when
the adapter comes up. The audio panel already runs a helper by this path
(plugins/haseen.audio/Panel.qml:41).

### haseen.updates

`haseen update` ran `haseen update check --force` once, in the preview,
before anything was upgraded (bin/haseen-update:207). `update_system`
(:159) and `update_rest` (:265) never checked again. The widget adopts a
cache whose text changed, re-reading it once a minute, and runs its own check
every `interval` minutes, 30 by default
(plugins/haseen.updates/Widget.qml:81-89,122-136). So after an update it
showed the old count for up to half an hour. The desktop reload only
happens when haseen's tree changed, so a package-only update never cleared it.

A new `recount` runs `haseen update check --force` at the end of
`update_system` (after the post-update hooks) and of `update_rest` (after the
AUR step, before the reload). The check reads its own copy of the
databases (bin/haseen-update-check:66-68), skips under `--dry-run`, and a
failed check does not change the update's result. The widget's next minute
tick reads the changed cache, so the widget itself is unchanged.

The report named `tests/test-bar-basics.sh` for the test. The checks went into
`tests/test-update-all.sh` instead: it already runs the real `haseen update`
against stub sudo, pacman, paru and flatpak, and covers `bin/haseen-update`
too. Its checkupdates stub answers one upgrade until the log shows
`pacman -Syu`.

### haseen.sysusage

The top-processes rows showed `modelData.command`
(plugins/haseen.sysusage/Panel.qml:144), the whole `/proc/<pid>/cmdline` of
any process the sidecar can read (core/sidecar/src/sysusage/mod.rs). The Text
had no `textFormat`, so Qt's AutoText drew a command line containing a tag
as markup, and an `<img src=…>` argument would make the panel fetch it.
BarButton's comment forbids that for outside strings
(share/haseen/shell/Haseen/Widgets/BarButton.qml:110-112). All six Texts in
the panel are now `Text.PlainText`, the GPU card and driver detail included.
The header comment said the processes came "from a `top -b -n 2` snapshot"
(:8); the sidecar reads /proc since plan 032 (Usage.js:3-5), and the comment
now says so.

### haseen.battery

Since plan 220 the battery is icon-only and the charge waits behind
`showPercentage` (plugins/haseen.battery/Widget.qml:34). Omarchy's power
button toggles the percentage on a right click
(shell/plugins/panels/power/Panel.qml:307-310,461-466), and haseen.power does
the same (plugins/haseen.power/Widget.qml:40-86). haseen.battery ignored
right clicks (:36-39).

haseen.battery's widget now has haseen.power's `togglePercentage()` and its
one-writer `Process`: `Config.setRuntime` at once, then
`haseen-plugin-settings haseen.battery --yes` with
`{"settings":{"showPercentage":…}}` on stdin. The one difference is the
default: here it is false, so `want = settings.showPercentage !== true`. The
manifest gains `files:write`, as haseen.power's has, and its descriptions
mention the right click. A shared component in `qs.Haseen.Widgets` was
rejected: it would sit outside this plan's paths for 40 lines two plugins
use.

### haseen.power

A left click opens haseen.battery's panel, but BarSlot marks a widget only
when the open panel is its own id or its `barPanel`
(share/haseen/shell/BarSlot.qml:58). haseen.power declared none, so nothing
on the bar showed where the open panel came from. The clock names its
calendar for this (plugins/haseen.clock/Widget.qml:33). haseen.power now
declares `barPanel: "haseen.battery"`. Its Model.js comment named a
`tests/test-power.sh` that does not exist; it now names
`tests/test-bar-basics.sh`, which runs the file.

### haseen.clock

Every other widget in the group calls `qs ipc --pid <Quickshell.processId>`;
the clock called `qs -p Quickshell.shellDir ipc` (plugins/haseen.clock/Widget.qml:44).
That reaches the newest instance running the tree, which a test, a preview
shell or an overlapping reload can be. The clock now calls by pid. The test
also checks that no bar widget addresses IPC by config path.

## Rejected options

- The Bluetooth helper's `toggle`: it reads the power state itself, which
  can disagree with what the bar shows. `root.on ? "off" : "on"` sends what
  the user clicked against.
- Refreshing the count from the updates widget (a file watch on the
  `haseen update` unit, or a faster tick): it would mean more polling for a
  count the update itself can write.
- A behavioural engine check for the sysusage panel with a fake sidecar
  stream: the text checks are the report's own proposal and catch a Text
  added later without a format.

## Left for the owner

From the brief's exclusions and the report's "Needs the owner" list. None of
them was changed.

- Hover text on haseen.network (a limited or captive link), haseen.active-window
  and haseen.media (a cut title), and haseen.kblayout (the layout's name).
  Plan 207 left tooltips off bar widgets, before plan 220 made the status
  widgets icon-only. Question: take these four, which follow Omarchy, or keep
  plan 207's line?
- haseen.kblayout's tooltip, if taken: append " · Super + I", as Omarchy does,
  or name the layout only?
- haseen.media shows a stopped player with no track
  (plugins/haseen.media/Media.js:11-27). Question: hide the widget while the
  chosen player has no title and no artist, as Omarchy does?
- haseen.audio's right click does nothing; Omarchy's mutes output and inputs
  on a right click, haseen mutes the output on a middle click. Question:
  should a right click also mute, and the output only or inputs too?

## Tests

Each new check failed on `main`'s code first, then passed:

- `tests/test-widgets-b.sh`: 3 of 109 failed before, 109/109 after.
- `tests/test-update-all.sh`: 3 of 81 failed before, 81/81 after.
- `tests/test-widgets-a.sh`: 5 of 92 failed before, 92/92 after.
- `tests/test-battery.sh`: 3 of 59 failed before, 59/59 after (the widget runs
  on `tools/fake-upower.py` in the real engine).
- `tests/test-bar-basics.sh`: 1 of 148 failed before, 148/148 after.

`tests/run.sh --affected origin/main` (73 files): 7392/7398 passed. Four of
the failing files fail on socket paths from the long worktree path
(test-media, test-menu-back and test-wooting: "AF_UNIX path too long") or
on timing (test-omarr); from a short bind mount they pass. The fifth,
test-omarchy46-guard's "without sway the baseline keeps plymouth, and the
drop-in changes nothing", fails the same way on `main` at e36d543d (110/111
from a clean checkout): the test turns its sway stub off, but the laptop
running it has a real sway on PATH. It is not in this plan's paths and is
left alone. `tools/lint.sh` OK, `tools/check-docs.sh` OK,
`tools/i18n.py check` clean (no string added), gitleaks and the privacy
patterns clean on the branch's range.

## Owner steps

None. The change reaches a machine with `haseen update`. Turning Bluetooth
on from the bar after an rfkill block is the visible change worth one try.
