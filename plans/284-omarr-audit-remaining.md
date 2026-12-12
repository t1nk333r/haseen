# Plan 284: omARR, the rest of the 2026-12-12 audit

## Status

- **Priority**: P3
- **Effort**: S
- **Risk**: LOW. Every change stays inside `haseen.omarr`, which is off by
  default (plan 097). One poll gains a request: qBittorrent asks for the
  torrents that left page 1 by hash, and only when one that was
  downloading is gone.
- **Depends on**: 282 (the audit, and the fixes that landed first)
- **Category**: plugins
- **Planned at**: 2026-12-12, from the owner ("fix the remaining findings
  too", after plan 282)
- **State**: DONE 2026-12-12 (`tests/test-omarr.sh` 119/119; gates in the PR)

Plan 282 listed these findings under "Not fixed". Each was traced again on
edf03498, plan 282's head, before it was fixed.

## 1. A torrent finishing off page 1 gave no notification

The poll asks for page 1 sorted by speed (`Model.qbitTorrentsUrl`). A
finished torrent drops to 0 B/s, ties with every seeding torrent, and often
leaves the page. `eventsFromPoll` diffed only torrents present in both
polls, so its finish was never seen.

**Fix.** `Model.qbitGoneHashes` lists the torrents that were downloading at
the last poll and are missing now, at most a page of them. When there are
any, the page waits for a `qbit-gone` request,
`torrents/info?hashes=a%7Cb` (`Model.qbitTorrentsByHashUrl`; hashes only).
Its answer rides on the snapshot as `offPage`, which `eventsFromPoll` diffs
with the page. `cloneSnap` does not copy `offPage`, so it lasts one commit.
If the follow-up fails, the page is committed without it.

## 2. An old Seerr request announced as new

Only page 1 of the waiting requests is polled, newest first. Approving one
slid an older request into the page, and it read as new. **Fix.** While the
last page left some out (`pendingTotal` above the rows listed), a request
older than the newest one listed is skipped. Seerr numbers requests in
order. With every request listed, any new id is still news. This keeps the
existing case, a 7 after a lone 9, which can only be a real change.

## 3. A removed service left state behind

- A Seerr title lookup answered after its service was removed hit
  `handleSuccess`'s `if (!service) return` before the `seerr-title` branch.
  Its key stayed in `seerrLooking`, and `seerrTitlesSettled` held every
  later Seerr page that named that title, for the session. Posters,
  browse pages and created requests settled their marks after the same
  return. `onReadyChanged` dropped queued requests without releasing
  their marks either. **Fix.** The four kinds settle before the service
  lookup. `releaseRequests` frees the marks of requests taken out unsent,
  from `onReadyChanged` and from `removeService`.
- `newServiceId` handed a removed `svc-N` to the next service. That
  service inherited the old one's cached art (`svc-N-<id>-poster-hd.jpg`
  is keyed by service and item), its cookie jar and session state.
  **Fix.** Ids are retired. `Model.cachedServiceIds` reads the ids the
  cache holds files for at startup, `removeService` adds the removed id,
  and the credentials' ids count too. `newServiceId(services, retired)`
  goes past all of them. `removeService` also drops the service's queued
  requests and clears what the session kept under its id (`qbitReady`,
  `healthMisses`, `snapshotMap`, `seerrAsked`).
- `header.txt` and `body.txt` kept the last key or password sent.
  **Fix.** After a removal they are emptied once the queue is idle
  (`pump`), not at once. A request waits between its header write and its
  curl, so emptying the file then would send it without its key.

## 4. `feed.json` kept a removed last service

A changed feed is not written within `FEED_MIN_WRITE_MS` (10 s) of the last
write, and nothing else asked again once polling stopped. **Fix.** A change
held back by that floor starts `feedRetry`, a one-shot timer of the floor's
length, which publishes again when it fires. A write stops it.

## 5. A late page answer replaced the page the user went back to

`setDetailQueue` showed any page answer. Next, then Previous, then page 3's
answer jumped the view to page 3. Two quick clicks on Next also asked twice
for the same page, because `turnQueuePage` counted from the page shown.
**Fix.** `turnQueuePage` records the page asked for (`detailWantId`,
`detailWantPage`) and counts from it. `setDetailQueue` drops an answer for
any other page, and `clearDetailQueue` clears the record.

## 6. The add and edit form opened without the keys

`startAdd` and `startEdit` focused no field. `editorOpen` was true only
while a field had focus, so `s` reached `Panel.handleKey`, closed settings,
and lost the form. Tab never reached a field. **Fix.** Both functions
focus the name field. `editorOpen` is true for the whole time the form is
open, so the panel's keys stay off it. Escape is the host's and still
closes.

## 7. Jellyfin's art id was 0 in `feed.json`

`FEED_MEDIA_FIELDS.posterId` was typed as a number, and Jellyfin's 32-hex
item id became 0. **Fix.** A new type, `"i"`, keeps a number for digits
(Sonarr's and Radarr's, as before) and text otherwise.

## Tests

- `Model.test.js`:
  - retired ids are skipped, and the cache's ids are read;
  - an older Seerr request sliding into a partial page is no news, while
    a newer one, or any new id with every request listed, is;
  - only a torrent that was downloading is asked for when it leaves the
    page; the URL carries hashes only; without the answer nothing is
    guessed; its finish off the page notifies;
  - Jellyfin's art id stays text in the feed;
  - the shipped `publishFeed`, run with a fake `feedRetry`: a held-back
    change schedules the retry, the next due publish writes and stops it,
    and an unchanged feed schedules nothing.
- `tests/test-omarr.sh`, keys probe:
  - a page answer after turning back is dropped;
  - the add form takes the keys, and a real `s` and Tab keep it open;
  - a removed Seerr's queued title lookup goes, leaving no lookup marked,
    and its id is retired;
  - `header.txt` and `body.txt` are empty once the queue is idle.
- The probe's fleet-scroll step now waits for the fleet to lay out. It
  pressed keys at the first tick after the panel was created. On edf03498
  it failed from a `/tmp` worktree (plan 282), and on this branch in the
  checkout, until it waited.

Against edf03498's plugin, with these tests copied in (a detached
worktree), the model suite fails at its first new assertion and the keys
scenario fails with every one of its checks: it reads properties that
code does not have. Here all 119 pass.

## Rejected

- Deleting a removed service's cached files: it needs a deleting shell
  command keyed by an id from `shell.json`. Retiring ids is enough to keep
  them from a new service.
- A separate `filter=completed` poll for finishes: a second request on
  every poll, where the hash lookup goes out only when a downloading
  torrent left the page.
- Emptying the request files right in `removeService`: it races a request
  waiting between its header write and its curl (above).
