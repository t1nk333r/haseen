# Plan 301: SSH hosts in the launcher

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: LOW. One new launcher provider, on by default, and two launcher
  rules. Nothing runs while the launcher is closed. The first `/ssh` query
  of an open runs one read-only helper, and up to ten `ssh -G` follow for
  the rows on screen. Nothing from `~/.ssh/config` runs while hosts are
  listed. The launcher change touches every provider: input now goes to the
  longest matching prefix, and Shift + Enter runs a row's second action.
  Without `altExec`, Shift + Enter does what Enter does, as before.
- **Depends on**: 044 (the multiplexer setting), 081 (launcher providers),
  132 (a provider's first query, the provider pattern), 232 (hint rows),
  235 (no binding loop from a first query)
- **Category**: launcher, desktop
- **Planned at**: 2026-12-16, owner approval in the "This week" lane
- **State**: DONE 2026-12-16 (tests below; the live launcher on luna and a
  live herdr are owner checks)

## Decision (owner, 2026-12-16)

The owner approved an SSH host provider in the launcher, on by default.
Until now no haseen code read `~/.ssh/config`. Before this change,
`grep -rn '\.ssh/config' bin share` found nothing.

## What changed

- **`bin/haseen-ssh-hosts`** parses the config. The provider uses it
  instead of a QML regex.
  - It lists the concrete `Host` aliases of `~/.ssh/config`. It follows
    `Include` lines as ssh does: globs are expanded and sorted (C locale),
    relative paths resolve from `~/.ssh`, `~/` is expanded, and nesting
    stops at 16 (ssh's `READCONF_MAX_DEPTH`).
  - An Include with a `%` or `${` token is skipped. Those are ssh's to
    expand, and the list does not guess.
  - A pattern with `*`, `?` or `!` is never a host. Neither is an alias
    with a blank or control character (ssh_config cannot name one), nor
    one that starts with `-` (it would read as an option).
  - HostName and User come from the alias's own blocks, first value wins,
    as ssh reads them. `Host = x`, quoted arguments and `#` comments
    tokenize as in ssh's `argv_split`.
  - `--json` adds `matchExec`, `localUser` and the recent list.
  - `--resolve ALIAS...` runs `ssh -G -- <alias>` (3 s timeout, stdin
    closed) for aliases the config lists, and for no other string. Results
    are cached.
  - **`Match exec`.** `ssh -G` runs `Match exec` commands. Checked on this
    machine: a fixture config with `Match exec "touch $d/ran"` left `ran`
    behind after `ssh -F cfg -G foo`. So the helper scans the user's files
    and `/etc/ssh/ssh_config` (read through `sysroot_path`) with its
    includes, because `ssh -G` reads both. When any `Match` line names
    `exec`, `--resolve` prints `{}` and runs nothing. Those rows keep the
    values written in the file. ProxyCommand and the other commands run
    only when ssh connects, which is what Enter asks for.
  - **The cache** is `$XDG_CACHE_HOME/haseen/ssh-hosts.json`. It holds the
    parse, the `ssh -G` answers, and a stamp of every file read and every
    globbed folder (`stat` `%.9Y` mtime, inode, size). A launcher open with
    an unchanged config costs those `stat` calls and nothing else. Any
    change to the stamp re-reads the config and drops the answers.
    `--dry-run` writes no cache.
- **`bin/haseen-ssh-open <alias>`** runs inside the terminal and connects:
  - tmux (when `~/.config/haseen/mux` says `tmux` and it is installed):
    `tmux new-session -A -s <name> ssh -- <alias>`. The session is named
    after the host, with `.` and `:` changed to `_` as tmux would. Opening
    the same host again attaches the session it already has. tmux runs a
    command given as several arguments without a shell (tmux(1) shows
    `new-window vi ~/.tmux.conf` running vi "directly without invoking the
    shell").
  - herdr: `herdr workspace create --label <alias> --env
    HASEEN_SSH_HOST=<alias> --focus`, then `herdr pane run <pane> 'exec ssh
    -- "$HASEEN_SSH_HOST"'`, then `exec herdr` to attach. herdr's
    `pane run` types a line into the pane's shell. The line is constant,
    and the alias reaches that shell only as an environment value. The
    line reads the same in bash, zsh and fish. If herdr's server is down,
    `herdr server` starts it detached, with a bounded 5 s wait for its
    socket at start. That wait is not a poll. `.result.root_pane.pane_id`
    is the shape `share/haseen/default/shell/functions.sh:481` already
    reads.
  - Otherwise: `ssh -- <alias>`.
  - The setting is read, not guessed. Unlike `_haseen_mux`
    (`functions.sh:208`), there is no session to inherit, and a host the
    user never asked to multiplex should not land in one because herdr
    happens to be installed. A missing file or another word
    (`zellij`) means a plain ssh.
  - It refuses an empty alias, one with a blank or control character, and
    one starting with `-`.
  - It puts the host first in `$XDG_STATE_HOME/haseen/ssh-recent` (newest
    first, each host once, eight at most) through `replace_user_file`.
    `--dry-run` prints each step and writes nothing.
- **`share/haseen/shell/plugins/haseen.ssh/`** is the provider, prefix
  `/ssh`, on by default.
  - The first `/ssh` query of an open runs `haseen ssh hosts --json`. Until
    it answers, a "Reading ~/.ssh/config…" row shows. A missing config, or
    one with no hosts, shows "No SSH hosts". A query that matches nothing
    shows "No matching host". Enter on any of these hint rows runs nothing
    (plan 232).
  - Rows show the alias over `user@hostname`, with ssh's defaults left
    out: the local user, and a HostName equal to the alias.
  - Search matches every query word against the alias and HostName. Hosts
    opened recently come first, newest first. Then come aliases that start
    with the query, then config order.
  - After each query, the first ten aliases (the launcher's rows) are
    resolved in one `--resolve` run, once per open, skipped when
    `matchExec` is set.
  - Enter runs `Apps.launch([haseen, terminal, run, --, haseen, ssh, open,
    --, alias])`. That is haseen's terminal runner (`$TERMINAL -e`, foot
    otherwise), so the alias stays an argv element all the way.
  - Shift + Enter copies `ssh <alias>` with `wl-copy`. The alias is
    single-quoted when it has anything a shell would read, so pasting the
    copy into a terminal runs nothing else.
  - `SshHosts.js` holds the pure functions the Qt JS engine tests.
- **`haseen.launcher`**:
  - **Longest prefix wins.** The launcher used to hand input to the first
    provider whose prefix it started with, in registry order. With
    haseen.commands on, `/ssh` would then have been a `/` query.
  - **`altExec`**, an optional second action on a row, runs on Shift +
    Enter. A row without one runs `exec`, so Shift + Enter on an app
    launches it as before. The IPC test hook gets `acceptAlt()`.
  - Both are documented in `docs/architecture.md` §5.2.
- `share/haseen/default/menu.jsonc`: Setup › Launcher Prefixes gains
  `/ssh SSH Hosts` with On and Off, as plan 132 added Agent Accounts.
  `AGENTS.md` lists the new default. The en and ar catalogs carry the new
  strings (`tools/i18n.py extract`; Arabic written for them). The plugin
  skill names `/ssh`.

## Prefix: `/ssh`, and not `ssh `

`ssh ` (a word and a space) does not also open the list:

- A provider has one `prefix` (architecture §5.2). Every prefix in use is
  a symbol or starts with one (`= > : @ / ?`). A word prefix would be a
  second mechanism.
- Plan 132's convention for words is the empty prefix, searched beside the
  apps. Taking `ssh ` that way would mean asking the provider on every
  query and reading `~/.ssh/config` whenever a word happened to match. It
  would also put host rows above the apps for any query starting with
  "ssh", including app names such as "SSH Askpass".
- `/ssh` extends `/`, which already means "a command" in the launcher
  (haseen.commands). The longest-prefix rule keeps the two apart.

## Evidence

- `tests/test-launcher-ssh.sh` → 71/71:
  - **Missing config**: `exists:false`, no hosts, `{}` from `--resolve`.
  - **Include with a glob**: `config.d/*.conf` read in sorted order,
    `not-matched.txt` skipped, `~/.ssh/extra/one` read.
  - **Wildcards skipped**: `*.lan`, `!blocked`, `*`, `??` and `gate*` are
    never hosts.
  - **Hostile aliases**: `x;touch${IFS}<path>` and `x$(touch${IFS}<path>)`
    are listed as data. A quoted alias with a blank and `-oProxyCommand=…`
    are left out. The fixture's ProxyCommand and both `Match exec` lines
    name the same file, and it is still absent at the end of the test.
  - **Cache**: a tampered cache is served while the stamps match. A new
    file in the globbed folder, or a newer config mtime, re-reads.
  - **`--resolve`**: one `ssh -G` per listed alias, after `--`. Never for
    an unlisted alias. Answered from the cache the second time. With
    `Match exec` in the user's or the system's config, ssh never runs.
  - **`ssh open`**, plain, tmux and herdr with stubs: the exact argv, the
    hostile alias one argument each time, herdr's constant line.
  - **Recent order**: newest first, once each, eight kept.
  - **The model, 24 JS units**: ranking, recent first, matches on HostName
    including a resolved one, `target`, `toResolve`, copy quoting, argv.
  - **The real Quickshell engine** with haseen.commands on: `/ssh` lists
    the hosts with the recent one first. The visible rows get `ssh -G`'s
    `deploy@192.0.2.10`. Enter logs the terminal argv through
    `systemd-run`, and Shift + Enter logs `wl-copy -- ssh '<alias>'`.
    `/s` stays a commands query, and there is no binding loop.
- `tests/test-launcher-providers.sh` → 89/89. The provider list includes
  `haseen.ssh=/ssh`.
- `tools/lint.sh` → lint OK (1132 shell, 394 QML, 219 JSON files; i18n
  fresh for en and ar).
- `tests/run.sh --affected` → 79 files (the new manifest matches every
  `plugins/*/manifest.json` cover), 8380/8388.
  - test-idle, test-pager and test-omarr aborted in `qmltestrunner`
    because the session's `QT_QUICK_BACKEND` leaked into the sandbox
    (plan 295). Run again with `env -u QT_QUICK_BACKEND`, they pass:
    138/138, 108/108 and 119/119.
  - test-media, test-menu-back and test-wooting fail at socket setup with
    "AF_UNIX path too long". The `sun_path` limit is hit under this deep
    checkout, the same environmental failure plan 132 recorded. None of
    them exercises this change.
- `tools/check-docs.sh` → OK. `tools/secrets.sh` → OK.

## Not verified live

The brief forbids driving the live session, so herdr's part was checked
against herdr 0.9.5's own `--help`, not a running server. That covers
`workspace create --label/--env/--focus`, `pane run <PANE_ID> <COMMAND>`,
`server` ("Run as headless server") and bare `herdr` ("Launch or attach
to the persistent session"). The owner should check on luna that a
headless `herdr server`, started when none runs, is the session bare
`herdr` attaches to.

## Rejected options

- **Parsing in QML with a regex.** The brief ruled it out. It also cannot
  expand Include globs.
- **`ssh -G` for every host.** One process per host on every config
  change, and it runs `Match exec`. Only the visible rows are resolved,
  and never with `Match exec` present.
- **A `.pragma library` cache in the shell instead of the helper's file
  cache.** The shell cannot stat files without a process either, and the
  file cache also serves `haseen ssh hosts` typed in a terminal.
- **A file watcher (FileView `watchChanges`) on the config.** The
  provider lives only while the launcher is open, and Include globs would
  need a watcher per folder. Checking the stamps once per open is enough.
- **herdr through `herdr pane run "ssh <alias>"`.** That puts the alias in
  a shell string. An environment value with a constant line does not.
- **herdr's `--session <host>` (a server per host) or a `$SHELL` swap.**
  herdr cannot start a session with a command, and `default_shell` in the
  user's herdr config would override `$SHELL` silently.
- **`_haseen_mux`'s probing (herdr if installed).** The brief asks for
  the user's setting, and a launcher row has no session to inherit.
- **Copying the bare alias.** A pasted `ssh x;rm …` would run the rest.
  The copy is quoted for a shell.
- **A right click for the copy.** The launcher's rows take one click.
  Shift + Enter keeps the copy on the keyboard, where the launcher is
  used.
