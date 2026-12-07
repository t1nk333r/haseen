# Plan 224: Polish batch cleanup: review follow-ups, duplicate controls, IPC table

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: LOW. One safety-relevant text fix (a VAPT tool request no longer
  shows the endpoint helpers' network line), one migration that matches more
  old rules, per-side theme widths drawn where they were ignored, two compat
  controls that now wrap haseen's own with the same API and output, and docs.
  The lock field's flat outline now takes a uniform `[lock]` width a theme
  sets, as Omarchy's does; without one it is the 3 px it was.
- **Depends on**: 218 (#175), 220 (#177), 221 (#179), 225 (#178); 096
  (browser picker), 088 (the Security panel), 115 (the panel controls)
- **Category**: shell, docs, tests
- **Planned at**: 2026-12-07, owner decision (below)
- **State**: DONE 2026-12-07 (branch `polish/cleanup`, on `main` at
  `f64ba56b`, then merged with `main` at `3279c3e3`, plan 222 (#180), for the
  review round; test counts under Evidence)

## Decision (owner, 2026-12-06)

The owner asked "/unslop rewrite and redisgne and give me a polished shell
akin to omarchy". Asked which job (polish pass against Omarchy, redesign
selected surfaces, full shell rewrite, unslop the text), the owner answered
"all 4". Asked whether the rewrite also replaces the host, the owner
answered "keep it": the host, the plugin manifest and schema, every IPC
target and signature, config keys and the Omarchy/DMS compat stay. This plan
collects what the reviews of plans 218, 220, 221 and 225 and the
architecture audit left over; the compat change (item 8) keeps what a
third-party Omarchy plugin sees, as "keep it" requires.

## Change

1. **The Security panel's text for a tool request.** On `main`,
   `Panel.qml:164` chose the text with one ternary chain: `service`,
   `certificate` and `client` had their own, and every other source fell to
   the endpoint helpers' branch, `"tool"` included (`Panel.qml:327`). A tool
   request then read "Serves only this file, as bytes, at /file…" and a
   loopback or "Exposed to the network…" line computed from `draft.address`,
   the endpoint form's last draft: wrong, and the exposure line is the
   safety-relevant one. The text now comes from `intentText(source, verb)`
   (`Panel.qml:162`): `tool` has its own sentence per verb, from what
   `haseen vapt tool-help` and `tool-run` do (`layers/vapt/workflow.py:493`
   `show_help`: print the owned document or run the reviewed help argv
   (`:505`), and for `tool-run` then `execv` an interactive shell (`:528`),
   never the tool; skill `vapt.md:64-69` says the same). Both verbs' text
   names the reviewed help command as well as the documentation (the
   `tool-run` one since the review round). Neither opens a port, so the tool
   text says so in place of an exposure line. The endpoint
   branch now matches only `source === "endpoint"` (`:170`) and names its
   three helpers explicitly; an unknown source or helper gets no borrowed
   text. Two new strings, with Arabic.
2. **Browser picker rules written against the old labels.** Plan 218 changed
   a profile row's label from `"$icon  $name — $profile"` to
   `"$name ($profile)"` (`bin/haseen-browser-scan`, #175).
   `migrateLegacyRules` matched a v2 rule's target as a substring of the
   label, so a rule naming "Chrome — Work" no longer found "Chrome (Work)".
   `legacyLabel(entry)` (`Model.js:463`) rebuilds the old form from the row's
   `browser` and label, keeps the scanner's " (2)" duplicate suffix after it,
   and gives "" for a generic row, whose label did not change; the migration
   matches either (`:493`). The comments at `Overlay.qml:14` and
   `Model.js:281` now show "Chrome (Design Studio)".
3. **Omaconnect exit 64.** `tests/test-omaconnect.sh` checked 127, 69 and 1;
   it now checks that 64 reads "The … request was invalid" for a known action,
   the address, and an unknown one (`Model.js:313`; the helper exits 64 on a
   bad argument, `bin/haseen-kdeconnect:40`).
4. **The VAPT menu row.** Plan 218 turned "Installed status and explicit local
   helpers; nothing runs on entry." into "Installed status and local helpers.
   Nothing runs when you open it.", dropping that helpers run only on request.
   The description of `setup.security.vapt` now reads "Installed status and
   local helpers that run only when you ask. Nothing runs when you open it."
   `share/haseen/default/menu.jsonc` is plan 223's file: this one description
   string is the only edit there. The menu catalog is regenerated and has the
   Arabic.
5. **Plan 220 follow-ups.** Plan 220's Owner steps now say that a
   `shell.json` whose own `bar.right` lists `haseen.weather` but which has no
   `bar.center` gets the weather in the centre and loses it on the right
   (`Overflow.sections`, `share/haseen/shell/Overflow.js:20`, keeps each id
   once, left, centre, right), and that `haseen bar move haseen.weather right`
   keeps it there (it writes all three sections, `bin/haseen-bar-move:94-99`).
   Plan 180's "on by default" pill line carries a superseded note; the
   manifest default is `false` (`haseen.weather/manifest.json:33-36`).
6. **Plan 225's wording.** Its Status said "Same behaviour in every changed
   line". One line changed behaviour: in `omarchy-cmd-browser-handoff`, with
   the system flags file missing, `cat` exits non-zero and, under pipefail,
   the old pipe failed even when the user's file held a custom flag, so the
   handoff went ahead and ignored it; now grep's status alone counts and the
   handoff defers to the launcher, as its comment says. Plan 225 now names it
   a latent bug fix. No test: the branch runs only for a browser at a real
   `/usr/bin/chromium` (or Chrome, Brave, Edge) path (`case $(type -P "$1")`),
   which a hermetic test cannot stub.
7. **Per-side border widths on the overlays.** `Theme.surfaceSpec` returns
   `widths` per side (`Theme.qml:367-371`), but the lock field, the
   notification card, the OSD card and the polkit card drew a flat
   `Rectangle.border` of the top width and used `BorderRing` only for a
   gradient; the lock's and polkit's border-alpha path also rebuilt the spec
   without `widths`. Each now sets `ringBorder: Geometry.needsOverlay(spec)`
   (a gradient, or widths that are not uniform; `BorderGeometry.js:151`, the
   rule `PanelSurface.qml:34` already used) and keeps `Rectangle.border` for
   an even, flat border; the faded specs keep `widths`
   (`LockView.qml:137`, `PolkitState.qml:57`). Content insets use the widest
   side, so text clears a thicker one; polkit's row used `card.border.width`,
   which is 0 while a ring draws, and now uses that inset too. The lock
   field's flat outline is the spec's width (3 px unless a theme sets one),
   as Omarchy draws its field from the spec
   (`shell/plugins/lock/LockView.qml:43-45, 159-192` at v4.6.0-rc2).
   `BorderGeometry.js` itself is unchanged (held in step with its compat copy
   by `tests/test-shell-tokens.sh:451`); the plugins import it by relative
   path, as `haseen.security` imports `Haseen/Ink.js`.
8. **Duplicate controls.** `Haseen/Widgets/` and `Compat/Omarchy/Ui/` both
   had `PanelSectionHeader`, `PanelSeparator` and `CursorSurface`:
   - `PanelSeparator`: the same API (`foreground`, `strength`) and the same
     rule. The compat file is now a wrapper over haseen's with
     `foreground: Commons.Color.foreground`.
   - `PanelSectionHeader`: the same caption; Omarchy's adds `fontFamily` and
     `fontSize` (v4.6.0-rc2 `shell/Ui/PanelSectionHeader.qml:11-13`). The
     compat file wraps haseen's and binds `font.family`/`font.pixelSize` to
     those two, so they still set it (and its 0.15 top padding).
   - `CursorSurface`: left as two. Omarchy's is a `BorderSurface` with
     gradient and per-side control borders and `fill`, `currentFill` and
     `outline` (v4.6.0-rc2 `shell/Ui/CursorSurface.qml:15-26`); haseen's is a
     flat `Rectangle` with none of them. Wrapping either way would change
     what a third-party plugin sees or put a compat type under native code.
     A comment in the compat file records why.
   `tests/test-compat.sh` builds both wrappers from `qs.Ui` in the real
   engine and checks Omarchy's defaults and the `fontSize`/`fontFamily`
   overrides.
9. **Architecture §5.5 and the import rule.** The IPC table gains `keybinds`
   (`toggle()`, `open()`, `close()`; `haseen.keybinds/Overlay.qml:140-154`,
   bound to SUPER + F1 in `default/hypr/binds.lua:42`) and
   `haseen.browser-picker` (`pick(request): string`,
   `haseen.browser-picker/Service.qml:294-301`, called by
   `bin/haseen-browser-picker:101`), and the `pager` row names
   `bin/haseen-notification-dismiss`'s `dismiss(summary)` and `dismissAll()`
   (`:37-42`). §5.1 said "a test enforces" that native code never imports the
   compat modules; none did (the audit found only per-plugin greps).
   `tests/test-native-imports.sh` now scans `plugins/haseen.*`, `Haseen/` and
   the shell root's QML and JS for `import qs.Commons|Ui|Common|Services|
   Widgets|Modules` (a JS `.import` too), and proves its scanner on a planted
   tree. Plans 222 and 223 remove the two known breaches
   (`haseen.weather/Panel.qml:7`, `haseen.launcher/Panel.qml:5-6`). The test
   allow-listed exactly those two files and fails once a listed one is clean,
   so the list cannot outlive the breach. Plan 222 (#180, `3279c3e3`) removed
   the weather panel's, so its line is gone; the launcher's stays until plan
   223 merges.
10. **The VolumeRow mute check** (`tests/test-wheel.sh`, added by plan 222,
    review round). Its last step left-clicked after the second right-click
    had already unmuted the row and expected `false`, so it held whatever the
    left button did. The row is now muted, then left-clicked, then
    right-clicked, and the check expects `[true, true, true, false]`: still
    muted after the left click, the level unchanged, unmuted by the second
    right-click. The left click lands in the row's inset beside the track,
    where only the row's own mouse area can take it: on the track it moves
    the level, and `setVolume` unmutes above 0 by design
    (`haseen.audio/VolumeRow.qml:28-33`), so a click there proves nothing.

## Rejected options

- **A tool text with the exposure line computed from the tool.** A tool
  request has no bind address; the commands open no port, and anything the
  user runs in the shell is outside what haseen can state.
- **Matching old rules by stripping every non-letter.** Fuzzy enough to send a
  "Work" rule to "Workshop"; rebuilding the exact old label keeps the old
  script's substring rule.
- **A `Theme.ringBorder(spec)` helper.** It would put a one-line wrapper over
  `BorderGeometry.needsOverlay` in a shared singleton and widen every test
  that covers `Haseen/**`; the relative import has precedent.
- **Per-side content insets.** Under a right-to-left layout the anchors swap
  sides while the ring stays physical, so a per-side inset would pad the
  wrong side; the widest side is correct both ways.
- **Making native `CursorSurface` a wrapper over the compat one.** Native code
  must not import compat modules (item 9).
- **Dropping the allow-list at once.** The breaches were in files plans 222
  and 223 own; editing them here would have conflicted with both.
- **Left-clicking the VolumeRow track for the mute check.** It moves the
  level, which unmutes above 0 by design; a click at the track's start did
  not reach the track at all (the level stayed), which is why the check
  clicks the inset on purpose and asserts the level is unchanged.

## Owner steps

None to run. The coordinator drops the launcher's `ALLOWED` line in
`tests/test-native-imports.sh` when plan 223 merges (the test fails once the
file is clean).

## Evidence

Hermetic wrapper from the batch's common brief; TMPDIR under
`~/.cache/haseen-wt/t/`.

- `tests/test-vapt-security-ui.sh`: 132/132. With `main`'s `Panel.qml` the
  new checks fail ("tool run text names the shell", "tool text is not the
  file server's", "tool text has no endpoint exposure line", and
  `intentText` missing).
- `haseen.browser-picker/tests/model.test.js` (`node`): 44 passed.
- `tests/test-omaconnect.sh`: 92/92.
- `tests/test-border-sides.sh` (new): 21/21. With `main`'s five card files
  (and only the `lockField` objectName added), 11 of the 21 fail: every
  per-side ring, inset and faded-widths check, and the lock's uniform width.
- `tests/test-compat.sh`: 172/172.
- `tests/test-native-imports.sh` (new): 4/4.
- Offscreen render (Quickshell, software renderer) of the four cards on a
  fixture theme with `lock.border-width` "2 8", `notifications.border-width`
  "1 6", `popups.border-width` "6 1" and `polkit.border-width-left` "10":
  each side drawn at its own width, the text inside the widest side.
- `tools/i18n.py check`: "catalogs fresh and complete for en, ar".
- `tests/run.sh --affected origin/main` (66 files): 6454/6458. The four
  failures: `test-adopted-tools`' pinned browser-picker suite count (42, now
  44, fixed) and three socket-path aborts from the worktree's long path
  (`test-media` "AF_UNIX path too long", `test-menu-back` "Failed to start
  IPC server", `test-wooting` "no daemon socket"). Those four files from a
  short bind mount: 623/623.
- `SHELLCHECK=<0.12.0 binary> tools/lint.sh`: "lint OK";
  `tools/check-docs.sh`: "check-docs OK"; gitleaks on the range: no leaks;
  the privacy pattern over `git log -p`: nothing.

## Review round

The independent review approved the first head with no blockers. Plan 222
merged as `3279c3e3` (#180), and `main` was merged into this branch (one
conflict, the `plans/README.md` rows, kept sorted; no plan 222 panel file is
touched here). Then: the tool-run text names the reviewed help command
(item 1, a review nit, with Arabic and a security UI check), the weather
allow-list line is gone (item 9), and the VolumeRow mute check is fixed
(item 10).

- `tests/test-wheel.sh`: 10/10. With `acceptedButtons: Qt.LeftButton |
  Qt.RightButton` in `VolumeRow.qml` the mute check fails (actual
  `[true,false,true,true]`: the left click unmuted); the mutation was
  reverted (`git diff` of the file empty).
- `grep -rnE 'qs\.(Commons|Ui|Common|Services|Widgets|Modules)\b'
  share/haseen/shell/plugins/haseen.weather/`: no match.
- `tests/test-native-imports.sh`, `tests/test-vapt-security-ui.sh` and
  `tests/test-wheel.sh` together: 146/146.
- `tests/run.sh --affected origin/main` after the merge (67 files):
  6465/6468; the failures are the same three socket-path aborts as before
  (`test-media`, `test-menu-back`, `test-wooting`), which pass 374/374 from a
  short bind mount.
- `SHELLCHECK=<0.12.0 binary> tools/lint.sh`: "lint OK";
  `tools/check-docs.sh`: "check-docs OK"; `tools/i18n.py check`: "catalogs
  fresh and complete for en, ar".
