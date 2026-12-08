# UPSTREAM — haseen.todoist

`haseen.todoist` is a port of **omarchy-todoist**, MIT, Copyright (c) 2026
aryan-techie. `LICENSE` in this directory is the upstream licence, unchanged.

| | |
|---|---|
| Upstream | https://github.com/Aryan-Techie/omarchy-todoist (Omarchy plugin `io.github.aryan-techie.todoist`) |
| Ported from | the owner's fork `t1nk33r.todoist` 1.14.0, tracked as files in the owner's dotfiles (no commit of its own); its last change there is `e0e33cd todoist: close the credential-lifecycle holes and the badge lie (review)`, then the Qt 6.12 palette fix `88c47f7` |
| Copies compared | the haseen copy on IO (`~/.config/haseen/plugins/t1nk33r.todoist/`), the Omarchy copy on IO and luna's copy (`~/.config/omarchy/plugins/t1nk33r.todoist/`) are byte-identical (`diff -rq`, 2026-10-20) |
| Fork file hashes | `Model.js` sha256 `498655ea…be06`, `Panel.qml` sha256 `691aa91b…d20d` |
| Adopted | 2026-10-20 by the owner as a first-party plugin, off by default; ported in `plans/097-productivity-panels.md` |
| Upstream base | `367fd54` (2026-10-27): v1.16.0 plus two fixes after it, ported in `plans/228-todoist-upstream-1-16.md`. Before that the closest upstream commit by file content was `f391bf4` (2026-08-19) |

## What changed

- **Names.** Plugin id `haseen.todoist`, display name "Todoist", IPC target
  `haseen.todoist`, role `todoist`.
- **Structure.** Upstream's bar widget kept a hidden `Panel.qml` alive to own
  the token, the list and the count, once per bar. Here `Service.qml` owns
  them once per shell, `Widget.qml` and `Panel.qml` read it through
  `Plugins.roles.todoist`, and the panel exists only while it is open. The
  task row, the settings section, the text field and the section label are
  their own files.
- **The token.** It stays where the owner keeps it: a private `settings.json`
  (0600) in a 0700 state directory, never in `shell.json`. The directory is
  `$XDG_STATE_HOME/haseen/todoist`, except that a HOME which already has
  upstream's `~/.local/state/omarchy/t1nk33r.todoist` and no haseen one keeps
  using that one in place, so a token stored there is never copied or moved.
  The shell no longer holds the token at all: `haseen-todoist.sh` takes it
  once on stdin (`set`), and for each request reads it from the file and gives
  curl the Authorization header as a config on a pipe (`-K <(printf …)`), so it
  is in no argv. Upstream kept the token in a QML property and a second copy in
  `curl-headers.conf`, kept in sync by synchronous FileView reads; that file is
  no longer written, and it is emptied whenever the token changes or is
  removed. Requests go only to `https://api.todoist.com/api/v1/` (the helper
  takes a path, never a URL).
- **Requests.** Upstream's rules are kept: `-w "\n%{http_code}"`, no `-f`, a
  10 s limit, the status classes and wording of `Model.statusMessage`, the
  paging (limit 200, `next_cursor`, at most 10 pages, `+` on a capped count),
  401/403 dimming the mark until the next good answer. New: `--proto =https`.
  Close, edit and delete go to the server one at a time, in order, through
  one queue, so a second edit or delete sent while the first runs is not
  lost. The bar count drops an answer fetched for a mode changed meanwhile
  and asks for the new mode (plan 193).
- **Theme.** Theme tokens and the shared `Pill` instead of `qs.Ui` and
  `qs.Commons`. Todoist's fixed priority colours (`#eb5757`, `#f2b84b`,
  `#4a90d2`) become the theme's urgent, warning and accent roles
  (`Model.priorityTone`).
- **Opening.** Tasks and todoist.com open with `xdg-open` through
  `Apps.launch`, outside the shell's cgroup.
- **Keys.** As upstream, except: Escape always closes the panel (haseen's host
  owns it; upstream first backed out of an edit or Settings); the Settings
  view has no Tab focus chain; Delete works beside `x`.
- **Model.js.** Upstream's file, plus `taskListPath`, `quickAddText`,
  `readSettings` (the token itself is never returned), the panel-size clamps,
  `priorityTone` and `sectionTitle`; and, for the 1.15-1.16 ports,
  `projectNamesById`, `labelNames`, `quickAddMentionsLabel` and `mergeLabels`.
- **Upstream 1.15-1.16 (plan 228).** Taken from `6077410` "added tags and
  projects", `83d044d` "Match quick-add @labels like the app's autocomplete",
  `ed25e87` "Restore fixed bar-pill width when Bar Count shows a number" and
  `367fd54` "Fix keyboard focus lost after closing help overlay or delete
  dialog", onto haseen's files:
  - the `#Project  @label` line under each task (`Model.taskMetaLabel`,
    upstream's). Its switch is in Settings › General and is **off** by
    default, where upstream's is on: a line under every row is new clutter,
    and a setting new to haseen keeps today's look until the owner turns it
    on. Project names come from one `/projects?limit=200` page (upstream asks
    for `/projects`, whose default page is 50), fetched while the line is on
    and no names are known, and are forgotten when the token is saved or
    removed, since another token may be another account;
  - quick add matches each `@word` to a label (`Model.resolveQuickAddLabels`,
    upstream's) from one `/labels?limit=200` page and sets the labels on the
    new task with a second request. The label list is asked for only when the
    text has an `@` that starts a word. A text made only of labels is sent as
    typed rather than as an empty task (upstream sent " today");
  - while a count shows, the bar cell keeps the width of a three-digit count;
  - the panel's keys are handed back whenever the key list or Settings opens
    or closes. haseen's delete question and Back button already handed them
    back (plan 097); the loss left was a focused field (quick add, a Settings
    field) hidden by the view change.

## What was dropped, and why

- **The keyboard-shortcut recorder and `set-keybind.sh`.** They edited
  `~/.config/hypr/bindings.lua`; haseen never edits a user's files after
  seeding them (CLAUDE.md). Bind `haseen shell ipc panel toggle haseen.todoist`
  in your own binds instead. A `keybind` key left in the settings file is kept
  and ignored.
- **The rotating header phrases.** A 2.8 s timer and a fade animation for
  decoration (architecture 6). The header shows the view and the sync time.
  Upstream 1.16's switch for them (`2488cad`) has nothing to switch here.
- **Omarchy host plumbing.** `KeyboardPanel`, popout switching, Tab to the
  neighbouring panel, `centerOnBar`: haseen's panel host places and closes
  panels itself.
- **Assets and docs.** The hero banner, preview, theme screenshot, Todoist SVG
  (unused by the fork, which draws a glyph), CHANGELOG, CONTRIBUTING, CODE OF
  CONDUCT and SECURITY files. The source rules in `tests/contract.test.mjs`
  were about the header file and are replaced by `tests/test-todoist.sh`.

## Tests

`tests/model.test.mjs` is upstream's suite, unchanged, and passes against this
`Model.js`. `tests/haseen.test.mjs` covers the additions. `tests/test-todoist.sh`
runs both, the helper (token only on the pipe, only to Todoist, 0700/0600, the
legacy directory, `--dry-run`) and the service, bar widget and panel in the
real Quickshell engine against a scripted curl.
