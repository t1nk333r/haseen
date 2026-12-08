# Plan 237: omARR, omaconnect, syncthing and wooting fixes from the plugin re-audit

## Status

- **Priority**: P3
- **Effort**: S
- **Risk**: LOW. Nine small fixes in four plugins that are off by default; no
  setting, default, package or on-screen element is added.
- **Depends on**: 097, 098, 099
- **Category**: plugins
- **Planned at**: 2026-12-08, owner decision (below)
- **State**: DONE 2026-12-08 (branch `plugins/integration-fixes`)

## Decision (owner, 2026-12-08)

The owner first asked "there are movemet on plugin i forked see which is which
and tell me", then: "start\nand reaudit all of the plugins and do easy wins and
QoL changes". A read-only re-audit of the integration plugins (haseen.omarr,
haseen.omaconnect, haseen.syncthing, haseen.wooting) on `origin/main` e36d543d
found nine findings, all effort S, and two questions for the owner. This plan
implements the nine and leaves the two questions to the owner. Opus builds and
Sonnet reviews, the owner's standing choice for haseen.

The audit also checked upstream omARR's two newest commits (luccast/omARR
de2d27f, "Fix panel stuck open on Omarchy 4.5", and ef33ad6, "Load settings
from barConfig on Omarchy 4.5"). Neither defect exists in haseen's port: the
port dropped the reveal-suppression write and the toast (`UPSTREAM.md:63-69`,
`:116`, `:119-121`), and the service reads its settings through the host's live
binding (`share/haseen/shell/ServiceHost.qml:62`), not from Omarchy's document.
Nothing to port.

## Findings

Every finding was rechecked on `origin/main` e36d543d (the current main when
this branch was cut) and reproduced: each new check below failed on main's
plugin code and passes with the fix. None was dropped.

| # | Finding | Fix | Test | Commit |
|---|---------|-----|------|--------|
| 1 | omARR: j/k walk `snapshots` (settings order) while the fleet is drawn grouped (`Model.groupedServices`, groups by name, ungrouped last), so with groups the cursor jumps between rows (audit: Sonarr, SABnzbd, Radarr in settings order) | `fleetGroups` and the flattened `fleetOrder` (`haseen.omarr/Panel.qml:52-63`); `selectedSnap` (:105), `clampSelection` and `indexOfId` index `fleetOrder`; the fleet Repeater draws `fleetGroups` (:584), so keys and rows share one grouping | `tests/test-omarr.sh` keys harness (from :773): three Downs give `k-1,k-3,f-00` (main: `k-1,k-2,k-3`) | omarr commit |
| 2 | omARR: j/k never scroll the fleet Flickable, so on a long fleet the cursor goes off screen | `revealCursor()` (`Panel.qml:165`) after each move (:230) clamps `fleetFlick.contentY` to the row, found by `objectName: "fleetRow:<id>"` (:614); a group's first row brings its heading into view too (`firstInGroup`, the heading named `fleetHeading:<group>`; a review follow-up); the first row or the overview scrolls to the top so the FLEET heading shows | same harness, 18 services: the last drawn row (`k-4`) is reached and the view sits at its bottom; k back up to the first row of the Mid group (`f-00`, above the view) shows its heading (failed with the row-only scroll); k back past the first row returns to 0 | omarr commit |
| 3 | omARR: with no service the 5 s tick still runs, and `publishFeed` rewrites an empty `feed.json` every `FEED_MAX_WRITE_MS` (120 s, `Model.js:2415`) | the tick runs on `root.ready && root.configured` (`Service.qml:1929`); `pollTicking` (:163, also in the debug IPC state, :1987) reports it, because Quickshell's `Scope` does not expose its child timers to a test. `addService` already polls the first service at once | same harness: `false` with `services: []`, `true` after one is set | omarr commit |
| 4 | omARR: Seerr's SEARCH tab opens without focus in its field, so typing moves the fleet cursor or opens the settings | `showTab("search")` calls `searchField.forceActiveFocus()` (`SeerrPane.qml:139`); `search()` already hands the keys back | same harness: the field has `activeFocus` after `showTab("search")` | omarr commit |
| 5 | omaconnect: `announced[id]` is never cleared, so a device that asks to pair again after a rejection, timeout or unpair is never notified again | `applyScan` rebuilds the map each scan (`haseen.omaconnect/Service.qml:132-151`): only a request still being made stays announced; a stopped request or a device gone from the scan is dropped | `tests/test-omaconnect.sh` repeat harness (from :286): request, no request, request gives two notifications (main: one) | omaconnect commit |
| 6 | omaconnect: the "wants to pair" notification has no action, though its body points to the panel | `--action-label Open --exec <bin>/haseen shell ipc panel toggle haseen.omaconnect` (`Service.qml:148`), omARR's pattern (`haseen.omarr/Model.js:2753`); still `execDetached`, because the sender waits on the click | same harness: the logged `notify-send` carries `-A exec=Open`, and a click (the fake answers `exec`) reaches `qs … ipc call panel toggle haseen.omaconnect` | omaconnect commit |
| 7 | syncthing: `serviceProc` runs only at start and after the panel's own service actions, so a unit stopped from a terminal still reads "active" and the button says Restart | `onOnlineChanged` reads the unit again when Syncthing stops answering (`haseen.syncthing/Service.qml:139`); one `is-active` call, no polling | `tests/test-syncthing.sh` unit harness (from :282): the fakes flip to inactive and down mid-run; `serviceState` becomes `inactive` (main: times out) | syncthing commit |
| 8 | syncthing: `cleaning`, `clean-waiting` and the helper's `unknown` (`bin/haseen-syncthing:146`) show raw and untranslated, and `clean-waiting` is not busy | `folderText` names both cleaning states "Cleaning up" and `unknown` "State unknown" (`Model.js:102-106`); `clean-waiting` joins the busy regex (:77); the raw fallback stays for later states | `tests/test-syncthing.sh:170`: `["Cleaning up","Cleaning up","State unknown","Brand-new","syncing","syncing"]` | syncthing commit |
| 9 | wooting: with `hideWhenAbsent` off, an unplugged keyboard draws a full-colour glyph | `color: keyboard.present ? Theme.barForeground : Theme.muted` (`haseen.wooting/Widget.qml:36`), as the syncthing and omaconnect glyphs dim | `tests/test-wooting.sh:821,876`: muted with no socket, bar colour once the daemon is up | wooting commit |

Strings: "Cleaning up" is new, with the Arabic «جارٍ التنظيف» in
`share/haseen/i18n/ar/shell.json`; "State unknown" and "Open" were already in
the catalog. `ar/provenance.json` lists only owner-reviewed keys, so it is
unchanged.

## Rejected options

- **omARR, a `fleetOrder` built in `Model.js`.** The panel already holds the
  grouping the Repeater draws; flattening it in the panel keeps one source and
  needs no new export.
- **omARR, scrolling with `ListView.positionViewAtIndex`.** The fleet is a
  Flickable of nested Repeaters (group headings between rows), not a ListView;
  turning it into one is a redesign, not an easy win.
- **omARR, finding the tick by walking the service's children in the test.**
  Quickshell's `Scope` has no `data`/`children` list for its timers (tried:
  `svc.data` is undefined), hence the `pollTicking` property.
- **syncthing, re-reading the unit from the panel's `Component.onCompleted`.**
  The audit offered it as an alternative; it misses a stop while the panel is
  open, and `onOnlineChanged` covers both.
- **syncthing, re-reading on every change of `online`.** Only a stop makes the
  offline section show, so a read on the way up has no reader.

## Left for the owner

The audit's "Needs the owner" list, excluded from this plan by its brief:

1. **Bar hover text for these widgets.** OmaConnect, omARR and Wooting each had
   an upstream tooltip haseen dropped; Wooting's `Model.tooltip`
   (`haseen.wooting/Model.js:320-331`) and omaconnect's `Model.mediaLine`
   (`haseen.omaconnect/Model.js:283-288`) are tested but unused. Plan 207
   rejected tooltips on every bar widget
   (`plans/207-omarchy46-lock-bar-layout.md:181-182`). Question: may these
   off-by-default plugins use `BarTooltip` as idle and pager do? If not, the
   dead helpers and their test lines should be deleted.
2. **Escape in an omARR text field.** Escape in omARR's Seerr search and
   settings editor closes the whole panel (deliberate per `UPSTREAM.md`), while
   omaconnect's and syncthing's `Field.qml:23-29` clear a non-empty field
   first. Question: should a non-empty omARR field clear on Escape first?

## Tests

Each new check was run against main's plugin code first (red), then with the
fix:

- `tests/test-omarr.sh` 111/111 (102/110 on main's code: the eight new checks;
  the heading check, added after review, failed with the row-only scroll)
- `tests/test-omaconnect.sh` 97/97 (94/97 on main's code)
- `tests/test-syncthing.sh` 83/83 (79/83 on main's code)
- `tests/test-wooting.sh` 300/300 from a short bind (299/300 on main's code);
  from the worktree's long path its socket checks fail on the 108-byte limit,
  as before this change. Its engine harness passes `WOOTINGD_SOCKET` set to a
  sandbox path, so the absent-keyboard checks never see a real wootingd.
- `tests/run.sh --affected origin/main` (14 files, from the short bind): 1453/1453,
  1454/1454 after the heading check
- `tools/lint.sh` (shellcheck 0.11.0): lint OK; `tools/check-docs.sh`: OK;
  `tools/i18n.py check`: fresh and complete for en, ar

## Owner steps

None: all four plugins are off by default, and the fixes reach a machine that
runs them with the next `haseen update`.
