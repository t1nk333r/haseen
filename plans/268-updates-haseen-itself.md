# Plan 268: haseen.updates shows a newer haseen beside the packages

## Status

- **Priority**: P3
- **Effort**: XS
- **Risk**: LOW. `haseen update check` gains one `git fetch` of haseen's own
  copy of its repository, only where that copy already exists. A fetch that
  fails is not reported as an error. The widget and panel draw no new
  element: the existing count gets one more.
- **Depends on**: 095 (haseen.updates), 183 (haseen's own copy and the update
  notice), 230 (the recount after an update)
- **Category**: shell, updates
- **Planned at**: 2026-12-11, owner decision (below)
- **State**: DONE 2026-12-11 (`tests/test-update-all.sh` 93/93, `tests/test-bar-basics.sh` 153/153)

## Decision (owner, 2026-12-11)

The owner asked for "a small plugin to check if haseen has an update or not
that check periodclly". Asked through the ask dialog, with what already
exists (`haseen-update-notify.timer` fetches haseen every four hours and
notifies once per new commit; haseen.updates, on luna's bar, counts repo and
AUR packages only), the owner chose "Extend haseen.updates": the same icon
notices a new haseen commit, counts it and lists it in its panel, and a click
runs `haseen update`. Not chosen: a separate bar widget, and only making the
notice more frequent.

## What it does

- `bin/haseen-update-check` adds `"haseen"` to its JSON:
  `{"target": "<commit>"}` when the installed tree lacks the branch's commit,
  else `null`. It fetches haseen's copy (`self_update_fetch`,
  `share/haseen/lib/self-update.sh`) and compares the commits with
  `self_update_relation`, the comparison `haseen update`'s preview uses:
  `behind`, `apart` and `unknown` count as waiting, and `same`, `ahead` and
  `local` do not. It never clones the copy: the copy is made by the first
  `haseen update` or update notice, so a bar's check starts no download of
  the whole repository. Offline it is `null` without an error, as for the
  notice (`bin/haseen-update-notify`, "A copy that cannot be fetched
  (offline) counts as nothing new"). The answer is cached with the packages
  for 60 seconds.
- `--packages-only` leaves haseen out and neither reads nor writes the cache.
  The notice and `haseen update`'s preview use it: both have just compared
  haseen themselves, so a second fetch would only repeat theirs.
- `Model.js`: `parse` keeps `haseen` as a short hex commit or "".
  `packages()` is the old count, and `total()` adds one for haseen. The bar's
  number includes it, and `splitAur` puts it on the repository side. The
  summary reads "A new haseen is ready" when haseen is the only update, and
  `listed()` puts "haseen: new version <commit>" before the packages in the
  tooltip and the panel.
- The panel's title is "Updates" (was "Package updates"), and its count line
  still counts packages only. The manifest's name and description say the
  same.
- Arabic for the three new strings (machine, as `i18n/ar/provenance.json`
  records).

## Evidence

- luna, the branch's check against the live machine:
  `{"repo":2,"aur":0,"haseen":null,"errors":[]}` in 2.5 s; a6116e8 was both
  installed and main's tip.
- `tests/test-update-all.sh` 93/93. The new section runs on a real bare
  origin: nothing when installed up to main; the new commit named and cached
  after a push; `--packages-only` leaves haseen and the cache alone; no copy
  means no haseen and no clone; a missing remote means no haseen and no
  error; the dry run prints the fetch.
- `tests/test-bar-basics.sh` 153/153. It has 15 new Model.js units under the
  real Qt JS engine, and its exact-JSON expectations gain `"haseen":null`.

## Rejected

- **A separate plugin.** It would put a second update icon in the bar for
  the same click (AGENTS.md, "No visual clutter"). The owner chose to extend
  haseen.updates.
- **A JSON field from a second command run by the widget.** It would need two
  processes and two caches for one icon. `haseen update check` already holds
  the lock and the cache that every bar shares.
- **Cloning the copy from the check.** It would start a download of the
  whole repository from a bar widget.
- **A plural string for "N updates · haseen · repo · AUR".** It would add
  six Arabic plural forms for a line that the panel's first row already
  explains.
