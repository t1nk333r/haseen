# Plan 242: theme generator name key and Quick Look's large image

## Status

- **Priority**: P3
- **Effort**: S
- **Risk**: LOW. One panel key and a sharper Quick Look in `haseen.themegen`,
  which ships off; one new fetch-only CLI command that reuses the search's
  thumbnail cache and its checks. Each behaviour has a check that fails on
  `main`'s code and passes here.
- **Depends on**: 072 083 233
- **Category**: quality of life
- **Planned at**: 2026-12-08, owner decision (below)
- **State**: DONE 2026-12-08 (branch `plugins/themegen-owner-answers`)

## Decision (owner, 2026-12-08)

The batch began with the owner's "reaudit all of the plugins and do easy wins
and QoL changes". The re-audit of the launcher group left "Needs the owner"
questions 10 and 11 for the theme generator; plan 233 carried them as "Left for
the owner" 6 and 7. After that batch merged the owner said:

> lets finish it tonight so we install cachyos towomrrow

The coordinator then asked four multiple-choice questions, and the owner ticked
every option. This plan builds two options of the third question:

Q "Theme generator and the capture delay: which of these should I build
tonight?"

- "n focuses the name field" — In the palette stage, n puts the keys in the
  theme name field, so naming a theme needs no mouse. **Ticked** (owner,
  2026-12-08).
- "Large image in Quick Look" — Wallhaven Quick Look fetches the large
  thumbnail for the preview only, instead of stretching the cached 300 px one
  to 85% of the screen. **Ticked** (owner, 2026-12-08).

The third option of that question ("Reopen shows pending capture") is the
capture toolbar's and belongs to plan 241. Opus builds and Sonnet reviews, as
the owner chose for haseen (plans 218 to 225).

### No visual clutter

Nothing new is always on screen. The palette's key hint, which already lists
its keys, gains "n names". Quick Look, opened on demand, shows a sharper
picture in the place it already had. The owner's ticks above approve both.

## What changed

`P` is `share/haseen/shell/plugins/haseen.themegen`. Line numbers are this
branch's unless marked `main`.

### 1. n puts the keys in the name field

- Before: no key in the palette stage reached the name field (plan 083's keys
  were `/`, Backspace, Tab, Ctrl+S, `main` `P/Panel.qml:24-33`); only a click
  or the debug IPC's `focusName` did.
- Now: n in the palette stage calls the panel's `focusName()`
  (`P/Panel.qml:350-355`, `:373-376`), which focuses the field and selects the
  suggested name, so a typed name replaces it. The key press is accepted by the
  panel, so the n itself is not typed. Enter in the field then saves and gives
  the keys back to the palette, as it did (plan 233). The palette hint names
  the key (`P/Panel.qml:138`), and the header comment lists it.
- n stays text where text is typed: `handleKey` returns false in the search
  stage and whenever the panel itself lacks the focus (`P/Panel.qml:307`), so
  the search field and the name field take n as a letter. In the pictures stage
  and in Quick Look n does nothing.
- Shift+N is the same key, as h/j/k/l are; Ctrl, Alt and Super chords stay the
  shortcuts'.

### 2. Quick Look shows Wallhaven's large thumbnail

- Before: Quick Look on Wallhaven showed the cached `thumbs.small` (`main`
  `P/WallhavenGrid.qml:46`, `main` `P/Panel.qml:107`), stretched to 85% of the
  screen; plan 083's "Not verified" left it to the owner.
- The panel never touches the network: every call is the CLI's (`main`
  `P/WallhavenGrid.qml:12-14`). So the CLI now passes the listing's large
  thumbnail URL along unfetched (`thumb_large_url`,
  `share/haseen/lib/wallhaven.sh:176`), and a new command,
  `haseen wallhaven thumb <id> <url>` (`bin/haseen-wallhaven-thumb`), caches
  one listed thumbnail and prints its path. It makes no API call (so the 45 a
  minute limit is untouched), accepts only an https URL on
  `th.wallhaven.cc/(small|lg|orig)/` naming that id, and goes through the
  search's own `wh_thumbs` (https only, haseen's User-Agent, 5 MiB, sniffed as
  JPEG/PNG/WebP, a week unused or 600 files at most). `wh_thumbs` takes an
  optional file-name suffix (`share/haseen/lib/wallhaven.sh:137-143`), so the
  large one is `<id>-lg.<ext>` beside the search's `<id>.<ext>`.
- The grid fetches only while Quick Look is open (`wantLarge`,
  `P/WallhavenGrid.qml:47-55`), one at a time; browsing faster than they come
  fetches the cell the keys stop on (`fetchLarge`, `P/WallhavenGrid.qml:138`;
  `thumbProc`, `:262`). A cached one is not fetched again. A failed fetch
  leaves the small one, silently.
- Quick Look shows `largePath`, falling back to the small thumbnail
  (`P/Panel.qml:109`), and draws the small one beneath (`placeholderPath`,
  `P/Panel.qml:114`; `P/QuickLook.qml:34-44`) until the large one is drawn, so
  moving between pictures never flashes "Loading preview…". The grid's cards
  keep `path: thumb`, the small thumbnail (`P/WallhavenGrid.qml`, the
  delegate).
- Wallhaven's `thumbs.large` is about 600 px wide [INFERENCE: wallhaven's
  thumbnail sizes are not in its API documentation; the listing names three,
  `small`, `large` and `original`, `tests/fixtures/wallhaven/search-1.json`].
  It is the largest thumbnail; the full wallpaper (up to 50 MiB) is still
  fetched only on Enter.

## Rejected options

- **Loading the https URL straight into the QML `Image`.** Qt can fetch it,
  but it would bypass the CLI's https-only, size, type and User-Agent checks,
  the thumbnail cache's bounds, and the rule that every Wallhaven call is the
  CLI's; and tests could not stub it with the curl fixture.
- **`haseen wallhaven get --preview`.** `get` knows only the id, so it would
  need an API call (`w/<id>`) for every picture browsed, spending the 45 a
  minute the search's paging also needs.
- **Deriving the large URL from the id** (`/lg/<first two>/<id>.jpg`). The
  listing names the URL; deriving it would break silently if wallhaven changed
  its layout or extension.
- **The full wallpaper in Quick Look.** Up to 50 MiB per picture browsed.
- **n with no selection (cursor at the end).** The suggested name is the
  picture's file name or `wallhaven-<id>`; a typed name usually replaces it,
  as renaming does elsewhere. The debug IPC's `focusName` keeps the cursor at
  the end, which the plan 233 checks use.

## Tests

- `tests/test-themegen-keys.sh` 124/124 (114/124 with `main`'s panel: the ten
  new checks fail): n in the search field is text; n in the pictures stage
  does nothing; the palette hint names n; n focuses the name field with its
  name selected and n not typed; a name typed after n replaces the suggested
  one and Enter saves it under that name and gives the keys back; Wallhaven
  Quick Look shows the small thumbnail while `haseen wallhaven thumb` runs,
  asks for the listing's large URL, then shows the large file over the small
  one; browsing fetches the next picture's, going back reuses the cached one,
  and a closed Quick Look fetches nothing; no full wallpaper is downloaded.
- `tests/test-wallhaven.sh` 159/159: `thumb --help`; the listing names the
  large URL and search fetches no large thumbnail; `thumb`'s dry run (no curl,
  no file); its refusals (another host, http, another id, a gif, a bad id, a
  missing URL) run no curl; it caches the large thumbnail as `<id>-lg.jpg`
  from the thumbnail host with https and 5 MiB, no API call, prints its path,
  reuses it, and refuses and drops one that is not an image; the panel model
  keeps the URL and builds the `thumb` argv; the grid's cards keep the small
  thumbnails.
- Seen offscreen: a harness rendered `QuickLook.qml` with a 300 px
  placeholder and a missing large file (the small picture fills the frame,
  no loading text) and with a 1200 px large file (the sharp picture replaces
  it).

## Owner steps

None. The panel is off by default; with it on, the next `haseen update`
brings both changes.
