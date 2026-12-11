# Plan 282: omARR audit and debug, 2026-12-12

## Status

- **Priority**: P2 (outage notifications went silent after the first one,
  and Enter in Seerr's search closed the panel)
- **Effort**: S
- **Risk**: LOW. Every change stays inside `haseen.omarr`, which is off by
  default (plan 097). Two changes reach shared helpers inside the plugin:
  `safeCurlCmd` now checks the status before it installs an image, and
  `shouldNotify` treats health changes differently.
- **Depends on**: 097 (the plugin), 193 and 237 (the earlier audits)
- **Category**: plugins
- **Planned at**: 2026-12-12, from the owner ("please audit omarr plugin and
  debug and"; the message ends there)
- **State**: DONE 2026-12-12 (`tests/test-omarr.sh` 115/115; gates in the PR)

## Debug: the live plugin

On luna the plugin is on with seven services. `feed.json` (updated
2026-12-12 01:39) shows all seven `health: "up"`, and the shell's log
(`qs log`) has no line from `haseen.omarr`. The installed copy
(`/usr/local/share/haseen`, commit a0bd5ba) differs from main df6b0c08 only
by plan 281's spelling. Its one rename in code, SeerrRow's signal
`cancelled` → `canceled`, is matched by both handlers
(`SeerrPane.qml:208`, `:405`). On main, `tests/test-omarr.sh` passed
111/111 before this plan. Nothing was failing at runtime, so the bugs
below came from reading the code.

## Audit

Three auditors (Service.qml, Model.js, the QML UI) read df6b0c08. Every
finding fixed here was traced again in the code before the fix. Line
numbers are df6b0c08's.

### 1. A service's outage notifies once, then never again

`eventsFromPoll` named health events `"health-down-" + id` and
`"health-up-" + id` (`Model.js:2566`, `:2576`). `commitSnapshot` remembered
each notified id in `seenIds` (`Service.qml:591`), which is saved to
`seen.json`. `shouldNotify` refused any id in that list (`Model.js:2696`).
So after a service's first outage and recovery, every later one was
silent, across restarts, until 400 newer ids pushed the old one out.

**Fix.** `Model.isHealthEvent` marks `service-down` and `service-up`.
`shouldNotify` skips the seen check for them, and `Model.seenEventIds`
keeps them out of `seen.json`. They are already edge-triggered:
`eventsFromPoll` emits one only when health flips, behind `decideHealth`'s
hysteresis. A `seen.json` that already holds their ids no longer silences
them.

### 2. A stopped torrent counted as downloading

`isActiveDownload` (`Model.js:1974-1982`) fell back to
`progress > 0 && progress < 1`. qBittorrent 5's `stoppeddl` (the plugin
already calls `torrents/stop`), 4's `pauseddl`, and `error` or
`missingfiles` with partial progress therefore counted as active. That
showed a download badge and the "downloading" fleet line, and for
`stoppeddl` it also kept `downloaderBusy` true, so the 2 s poll never
stopped (architecture §6).

**Fix.** For qBittorrent, a state starting with `paused` or `stopped`, or
`error` or `missingfiles`, is not active.

### 3. A downloader that stops answering keeps the card and the 2 s poll

A failed request marks the snapshot down but keeps its last queue
(`Service.qml:1017`, `cloneSnap`). `progressToastCandidates`
(`Model.js:2024`) never looked at health. With the laptop away from home
mid-download, the card stayed at its last percentage, and the 2 s timer
kept asking a host that was not there.

**Fix.** `progressToastCandidates` skips snapshots with `health: "down"`.
`downloaderBusy` and the card read it, so both stop. The card comes back
when the client answers again.

### 4. `seen.json` rewritten on every queue drain

`persistSeen` ran on each drain (`Service.qml:1911`): about every 2 s while
a download ran or the panel was open, one atomic write (sh, mktemp, mv…)
for an unchanged file.

**Fix.** `seenWritten` holds the text last read or written, and
`persistSeen` writes only when it differs.

### 5. A failed poster download was cached as art

`safeCurlCmd` installed curl's output whatever the status
(`Model.js:1302-1307`). `finishArt` refused a 4xx for the session, but the
cache index marks every `*.jpg` ready at startup (`Service.qml:1811-1821`).
So a 401 or 404 page saved as a poster became blank art for good. A 3xx
was taken as art at once (`Service.qml:753`, `< 400`).

**Fix.** For an output file, the wrapper reads the status curl writes
(`-w`), passes it on unchanged, and installs the file only for a 2xx; the
EXIT trap removes the temporary. `finishArt` takes only 2xx. Redirects are
not followed: curl would carry the `X-Api-Key` header to another host.

### 6. Calendar days

- Sonarr: `airDate` is the day in the network's time zone
  (`Model.js:911`). At UTC+3 a US evening episode was filed a day early.
  `episodeDayKey` reads `airDateUtc` in local time, with `airDate` as the
  fallback.
- Radarr: `inCinemas || digitalRelease || physicalRelease`
  (`Model.js:910`). Radarr lists a movie when any of the three falls in
  range, so a movie listed for its digital release showed under a
  theatrical date months gone. `movieDayKey` takes the first release from
  today on, else the latest.

### 7. Times over a day

`formatTimeLeft` matched `H:MM:SS` only (`Model.js:2345`). SABnzbd's
`2:05:30:00` (2 days 5 h) read as 2 h 5 m. It now takes SABnzbd's
`[D:]HH:MM:SS` and the .NET `[D.]HH:MM:SS[.fff]` that Sonarr and Radarr
write.

### 8. Enter in Seerr's search closed the panel

The search field is a `TextInput`. On Return it emits `accepted` and lets
the key go on to its parents, up to the panel's `keyCatcher`
(`Panel.qml:388-392`). `handleKey` stopped keys only for the settings
editor (`:335`), so Return ran `openSelected()` (`:349`): it opened Seerr
in the browser and closed the panel before the results showed. Up and
Down moved the fleet cursor behind the field. Left with the cursor at the
start closed the detail. The engine test called `d.search()` directly
and never pressed a key.

**Fix.** The field handles keys after itself (`Keys.priority:
Keys.AfterItem`). Enter searches. The arrows and Tab stop there. Escape
still reaches the host and closes the panel.

### 9. A hidden search field kept the keys

A focused field keeps the keyboard when its tab hides. After leaving
SEARCH by a click, j, k, s and Space typed into the hidden field instead.
SeerrPane now gives the keys back (`releaseField`) when the tab leaves
SEARCH or the detail changes service.

### 10. Search paging used the field's current text

Next and Previous read the field, so editing it without searching paged
another query. They now page `seerrBrowse.query`, the query searched.

### 11. A URL typed without a scheme was dropped

`normalizeService` blanks a URL that is not http(s) (`Model.js:289`). An
address such as `192.168.1.10:8989` was therefore saved as "", and the
service waited forever. The form now saves it through `Model.withScheme`,
which adds `http://` to an address that has no scheme. Another scheme is
still refused.

### 12. A torrent removed on queue page 2 or later stayed

Polls ask for page 1 only. After a remove, pause or resume on a later
page, `runControl` only polled (`Service.qml:1668`), so the row stayed and
its Remove button asked again. For SABnzbd and qBittorrent, the page shown
is asked for again behind the command, as Seerr's decline already did
(`:1665-1666`).

## Tests

- `haseen.omarr/tests/Model.test.js`:
  - a second outage and a second recovery notify, even with their ids
    seen, and are not remembered;
  - `stoppedDL`, `pausedDL`, `error` and `missingFiles` are not active and
    keep no poll;
  - a down downloader keeps no poll;
  - an episode is filed under its local day, and without `airDateUtc`
    under `airDate`;
  - a movie is filed under its next release, or the latest when all are
    past;
  - SABnzbd and .NET day spans and fractions are parsed;
  - `withScheme`;
  - the wrapper passes curl's status on and installs nothing for a 404 or
    a 302, with no partial file left.
- `tests/test-omarr.sh`, keys engine probe with QtTest's `TestEvent`
  (skipped where QtTest is missing). Real key events go into the search
  field: Left at the start, Up and Down leave the detail and the fleet
  cursor alone. Enter searches "matrix", hands the keys back, and sends no
  `qs ipc … panel close` (`qs` stubbed to a log). After leaving SEARCH, a
  pressed j does not reach the hidden field.

Against df6b0c08's plugin, with these tests copied in (a detached
worktree), the model suite fails at its first new assertion and the four
new engine checks fail. The keys probe's two scroll checks also failed in
that worktree with main's own test file, so that failure is the `/tmp`
location's and not this plan's. In the checkout all 115 pass.

## Not fixed, and why

All of these but the last were fixed in plan 284 (owner, 2026-12-12), and
the last one too: the request files are emptied after a removal.

- A torrent that finishes and drops off page 1 (sorted by speed) gets no
  "finished" notification. The fix needs a second request per poll for
  the hashes that went missing; left for its own plan.
- A Seerr request already waiting that slides into page 1 after an
  approval is announced as new. This only happens with more pending
  requests than the page size.
- A Seerr title lookup still queued when its service is removed stays
  marked as asked for the session. The same goes for a reused `svc-N` id,
  which inherits the old service's cached posters, and for `feed.json`
  listing a removed last service until the next start. All three are
  narrow, and each needs state cleared in several places.
- A late answer for a queue page can replace the page the user went back
  to. The form opens without focus, so `s` closes it unsaved. Jellyfin's
  `posterId` is 0 in `feed.json`. All three are small.
- `header.txt` and `body.txt` keep the last key after a service is
  removed. They are 0600 in a 0700 directory, as the design intends.

## Rejected

- Unique per-occurrence ids for health events (a timestamp): they would
  fill `seen.json` with ids that are never matched again, and push out
  the event ids it exists for.
- Clearing a down downloader's queue: the panel shows the last known jobs
  while the client is away, and a queue diff against an empty list would
  read as every job finished.
- `curl --fail` for images: it covers 4xx and 5xx but not a 3xx, and the
  wrapper would still need the status for the 3xx.
- `-L` for images: curl would send the `X-Api-Key` header to wherever a
  redirect points.
