# Plan 226: haseen.browser-picker takes upstream's six fixes

## Status

- **Priority**: P1
- **Effort**: M
- **Risk**: LOW. The plugin stays off by default and its new setting
  (`newWindow`) is off. Two behaviours change for a user who has turned the
  picker on: flags other than the five launch modes no longer reach the
  browser, and a link that arrives while the plugin is turned off gives the
  default back to the browser `--default` replaced. A rules or rankings file
  that has not loaded yet is no longer overwritten.
- **Depends on**: 096 (the port), 198 (the request queue), 218 and 224 (rule
  migration); upstream K53N0/omarchy-browser-picker `680ad11..377a275`
- **Category**: plugins, shell, tests
- **Planned at**: 2026-12-08, owner decision (below)
- **State**: DONE 2026-12-08 (branch `plugins/browser-picker-upstream`; test
  counts under Evidence)

## Decision (owner, 2026-12-08)

The owner asked: "there are movemet on plugin i forked see which is which and
tell me". The coordinator compared every forked plugin with its upstream and
recommended porting browser-picker's default-browser fix first, among four.
The owner then said: "start\nand reaudit all of the plugins and do easy wins
and QoL changes". This plan ports all six upstream commits since the base the
port was taken from (plan 096, `UPSTREAM.md`).

## Change

Upstream is the read-only clone of K53N0/omarchy-browser-picker; every
citation below is `browser-picker@377a275:<path>:<line>` unless it names
another commit. Each fix is ported as behaviour onto haseen's code, which
already differs from upstream (desktop-entry discovery, the service and FIFO
handshake of plan 096, the queue of plan 198), never by copying files.

1. **No write before the files load** (upstream `1cdbbb1`). Upstream wired
   up `stateLoaded` and added `configLoaded` (`Picker.qml:152`, `:158`,
   `:305`). haseen's port had the same defect: on `main`, `Service.qml:143`
   wrote the rankings and `Service.qml:172` the rules on every pick, loaded
   or not, and `importLegacyRules` (`:191`) ran on the first scan. A pick in
   the first moments after a shell start replaced the whole history: with
   only `Service.qml` reverted to `main`, `tests/test-browser-picker.sh`
   shows the rules file reduced to `["early.example"]` and the ranking count
   of 40 gone (`null`). Now `finish` records a choice only when
   `stateLoaded` (`Service.qml:146`), `writeRules` refuses until
   `configLoaded` (`:178`), and the legacy import waits for it (`:207`); the
   rules FileView sets `configLoaded` on load and on a missing file, then
   retries the import. Upstream treats every load failure as an empty file;
   haseen counts only `FileViewError.FileNotFound` as loaded (`:292`, `:319`),
   so a rules or rankings file that exists but cannot be read (permissions,
   a directory) stays unloaded and no pick replaces it (review of pull
   request #187). Both files recover once readable, without a shell
   restart: both are watched (`:277`, `:307`), and since a watch cannot
   attach to a file this user could not read, a refused pick also retries
   the load (`:154`, `:187`), so the pick after the fix is saved.
2. **Only launch-mode flags** (upstream `44b2ae6`, `bin/browser-picker:40`).
   On `main` the shim forwarded every `-*` argument (`bin/haseen-browser-picker:55`)
   and `Model.launchArgs` pushed it to the browser. The shim now keeps
   `--incognito`, `--inprivate`, `--private-window`, `--new-window` and
   `--new-tab`, turns `--private` into `--incognito`, and warns on stderr
   about the rest (`bin/haseen-browser-picker:75`); `Model.launchArgs` applies
   the same list (`isLaunchFlag`, `Model.js:421`) to any request that reaches
   the service.
3. **The default-browser slot** (upstream `377a275`). Upstream found that
   Omarchy routes links through `omarchy-browser.desktop` in
   `~/.config/hyprland-mimeapps.list` and moved its writes to
   `mimeapps.list` with `XDG_CURRENT_DESKTOP` cleared
   (`bin/browser-picker:71`), never recorded that router
   (`bin/browser-picker:80`) and stopped with the handler's name when a
   desktop list sends https elsewhere (`bin/browser-picker:141`).
   **haseen's slot is `~/.config/mimeapps.list`.** `haseen setup default
   browser` writes it with `xdg-settings set default-web-browser`
   (`bin/haseen-setup-default:315`) and `xdg-mime default` for http, https
   and text/html, and exports `BROWSER` (`:319`); xdg-utils 1.2.1's
   `xdg-mime default` always writes `$XDG_CONFIG_HOME/mimeapps.list`
   (`/usr/bin/xdg-mime:1007-1015`), and haseen's vendor default sits below it
   (`share/haseen/default/applications/mimeapps.list:92`). Two things in that
   path fail in a live session, as upstream found: `xdg-settings` refuses
   while `BROWSER` is set (`/usr/bin/xdg-settings:1208-1211`), which haseen's
   own session exports, and with `XDG_CURRENT_DESKTOP` set it reads the
   desktop list back after writing and undoes the write when that list names
   another handler (`/usr/bin/xdg-settings:715-718`). `--default` now runs
   `haseen setup default browser browser-picker` with both cleared
   (`set_default`, `bin/haseen-browser-picker:89`), then asks `xdg-mime query
   default x-scheme-handler/https` as a link would be opened: its own entry,
   Omarchy's router (which hands links on through haseen's
   `omarchy-launch-browser` to `mimeapps.list`) or nothing pass; any other
   handler fails `--default`, naming the browser first and then the list
   (`check_effective`, `:138`). The panel reads the default from the same
   slot (`Panel.qml:91`; upstream's bar asks `omarchy-cmd-default-browser`,
   which a native plugin may not call, `tests/test-adopted-tools.sh:102`) and
   shows `--default`'s error in place of the status line.
4. **Survive plugin removal** (upstream `7dcd7ab`, `377a275`). Upstream's
   desktop entry pointed into the plugin folder, which `omarchy plugin remove`
   deletes; it moved the entry to a wrapper that restores the previous default
   (`bin/browser-picker:94`, `:102`). haseen's handler cannot dangle: it is a
   vendor entry, `Exec=haseen-browser-picker %U`, running a haseen command,
   and a built-in plugin is only ever disabled
   (`bin/haseen-plugin-uninstall` refuses built-ins;
   `bin/haseen-plugin-disable:30-36` drops it from `services` and sets
   `enabled: false`, so `Plugins.qml:87` never starts the service). On
   `main` a link then met a shell that does not answer and fell to the fzf
   list in a terminal, or to the first browser found: never dead, but every
   link asked again. Ported intent: `--default` records the browser it
   replaces (`record_fallback`, `bin/haseen-browser-picker:123`) in
   `~/.local/state/haseen/browser-picker-fallback`. The record is what
   `mimeapps.list` says (`live_default`, `:96`), not `haseen setup default
   browser`'s answer, which prefers the env file it wrote last
   (`bin/haseen-setup-default:232-238`); it is stored as the name `haseen
   setup default browser` takes, found by matching each name's dry run
   (`browser_name`, `:105`; its names come from that command's `--help`, a
   parse the tests pin and that records nothing if the format changes), so
   a browser that command cannot set back, the
   picker and Omarchy's router are never recorded. While `shell.json` has
   the plugin off (`picker_off`, `:267`; a shell that is merely slow or down
   keeps the default), and only while the picker is still the default in
   `mimeapps.list` (`:293`), the shim gives that browser the default back
   through `haseen setup default`, says so in a notification and reopens the
   links with `xdg-open`, marked by `HASEEN_BROWSER_PICKER_FALLBACK`
   (`hand_back`, `:282`). Once the default has moved on, a stray call to the
   shim (a file manager's "Open with", a stale association) drops the
   record and takes the fallback list: the review of pull request #187
   showed the first version resetting a later choice to the recorded
   browser. No answer at all (xdg-settings missing or failing) keeps the
   record and takes the fallback list. A link that comes straight back (a desktop list still names the
   picker) takes the fallback list instead of looping (`:321`), and the
   mark is dropped before any browser starts. With nothing recorded, the
   fallback list opens the link and one notice a session says how to choose
   a browser (`off_notice`, `:311`).
5. **Zen profiles in the XDG config dir** (upstream `93f9136`,
   `bin/browser-picker-scan:135`, `:153`). haseen's scanner already tried
   `.zen` and `.config/zen` (`bin/haseen-browser-scan:136` on `main`), and an
   empty `~/.zen` already fell through to `~/.config/zen` (the first new
   scanner case passes on `main`). The part that was missing is "readable,
   not merely present": `family_of_dir` tested `profiles.ini` with `-e`
   (`:259` on `main`), so an unreadable leftover claimed Zen and every profile
   collapsed into one generic row. It now tests `-r` (`:263`).
6. **newWindow** (upstream `60270bf`, `Model.js:79`, `:395`,
   `bin/browser-picker:242`). A new setting, off by default as upstream's is
   (`manifest.json:38`, `Model.js:112`): `launchArgs` adds `--new-window`
   unless the caller passed `--new-window` or `--new-tab`, and only for the
   Chromium and Firefox families (`Model.js:465`); a browser of unknown family
   gets no flag it did not ask for, the rule the port already applies to
   private flags. The shim's fallback honours it from `shell.json`
   (`bin/haseen-browser-picker:243`). The panel has a row for it among the
   other settings (`Panel.qml:245`), not a new on-screen element.

`UPSTREAM.md` records the new base `377a275f61bc2a0f19c5e810ddbc9779d51a66eb`
and what each commit became; `NOTICE.md`'s row names plan 226; the manifest
version is 1.1.0.

## Rejected options

- **Copying upstream's files.** The port is a service with a FIFO handshake
  and desktop-entry discovery; upstream's `Picker.qml` and shim are a
  different shape. Overwriting would undo plans 096, 198, 218 and 224.
- **Upstream's wrapper outside the plugin folder** (`7dcd7ab`). haseen's
  vendor entry already runs a haseen command; a wrapper written into
  `~/.local/share` would be a second copy of the handler to keep in step.
- **Removing the picker's lines from `~/.config/mimeapps.list`** when no
  browser is recorded (upstream's wrapper does, `377a275`). That edits a
  user file from a link click; the fallback list and a notice keep the link
  working without it.
- **Handing the default back whenever the shell does not answer.** A shell
  restart would then take the default away from a picker that is still on;
  only `shell.json`'s off state counts.
- **Fixing `haseen setup default browser` for every browser.** The same
  `BROWSER` refusal affects `haseen setup default browser zen` in a live
  session, but `bin/haseen-setup-default` is not this plan's to change and
  its dry-run output is asserted by other tests. Recorded as a follow-up
  below.
- **`--new-window` for every family.** Unknown families keep today's
  behaviour; a guessed flag can stop a browser from opening the link at all.

## Follow-up

`bin/haseen-setup-default:315` runs `xdg-settings` with the session's
`BROWSER` and `XDG_CURRENT_DESKTOP`, so `haseen setup default browser <any>`
fails in a haseen session that exports `BROWSER` (xdg-utils 1.2.1,
`/usr/bin/xdg-settings:1208-1211`). This plan clears both only on the
picker's own `--default`.

## Owner steps

None to install. If the picker is your default browser, run
`haseen browser picker --default` once after updating, so the browser it
replaced is recorded for the day the plugin is turned off.

## Evidence

- New `tests/test-browser-picker.sh`: shim flags, fallback newWindow,
  `--default` (slot, record, router, desktop list, dry run), the plugin-off
  hand-back, loop guard and notice, and the service's load guards and
  newWindow in the real engine. 46/46. Against `main`'s shim, scanner,
  service, model and manifest: 20/46, every new behaviour failing; with only
  `Service.qml` reverted: 39/46 (the load-guard and newWindow cases).
- `tests/model.test.js` 49 passed (5 new; red on `main`'s `Model.js`), and
  `tests/scan.test.sh` 29 passed (2 new; the unreadable-`profiles.ini` case
  red on `main`'s scanner); `tests/test-adopted-tools.sh` 249/249 with the
  new counts, the plugin enabled for its shim scenarios and `xdg-settings`
  stubbed.
- Offscreen render of the panel (`qs`, software renderer, scratch HOME): the
  new row sits with the other four and matches them; the status line shows a
  `--default` error in the urgent colour, wrapped to two lines with the
  browser's name first.
- `tests/run.sh --affected origin/main` (75 files; the i18n catalogs,
  `NOTICE.md` and the plugin globs widen it): 6942/6948. The six failures:
  `test-media`, `test-menu-back` and 18 checks of `test-wooting` hit the
  108-byte socket-path limit from the long worktree path and pass under a
  short bind mount (374/374 for the three files); `test-handlers` "vendor
  list: covers every type Omarchy's does" and `test-theme-haseen`'s two
  "Hyprland accepts the theme" checks (this laptop's Hyprland caps
  `decoration.shadow.render_power` at 4) fail the same way on `origin/main`
  (166/169 for those two files there).
- Review round (pull request #187, Sonnet at the first head): `hand_back`
  now acts only while the picker is still the default; the record comes
  from `mimeapps.list` and only names `haseen setup default browser` can
  set; the shell.json read is cached in the caller, not a subshell; an
  unreadable rules or rankings file stays unloaded. Eight new checks in
  `tests/test-browser-picker.sh` (another default with the plugin off, the
  record from `mimeapps.list` over the env file, an unsettable browser, the
  unreadable files in the real engine); 5 of them fail on the first head.
  `tests/test-browser-picker.sh` 54/54; the affected selection through the
  batch's test lane 6950/6956, the same six failures as below (socket paths
  pass under a short bind, 374/374; three host checks fail on `origin/main`
  too).
- Second review round (pull request #187, Sonnet at the second head): the
  rankings file is watched and a refused pick retries both loads, so an
  unreadable file recovers without a restart; `hand_back` keeps the record
  when `xdg-settings` gives no answer; the `--help` parse is pinned by a
  test. Six new checks; 3 fail on the second head (the rankings never
  recovered, the empty answer dropped the record).
  `tests/test-browser-picker.sh` 60/60; the affected selection through the
  test lane 6956/6962, the same six failures (socket paths 374/374 under a
  short bind; three host checks fail on `origin/main` too).
- `tools/lint.sh`: lint OK. `tools/check-docs.sh`: OK (upstream's hashes
  listed in `plans/.known-external-refs`). gitleaks on the range: no leaks;
  the privacy grep prints nothing.
