# Plan 278: haseen console, environment variables by scope

## Status

- **Priority**: P3
- **Effort**: S
- **Risk**: MEDIUM. A service's environment can give root (`LD_PRELOAD`,
  `PATH`). Those keys are refused.
- **Depends on**: 275 (the console skeleton)
- **Category**: distribution
- **Planned at**: 2026-12-10 (the owner's private notes), imported 2026-12-11
- **State**: IN PROGRESS 2026-12-12 (Phase 3 of plan 275: built and tested
  against a fixture tree, against the real systemd 262 and bash, and in
  headless Helium; checking each scope in its own shell, session and
  service in the lab VM is left, `sudo` cannot run where it was built)

## What it does

The owner picks a scope, and the console says when the change applies:

| Scope | File | Applies after |
|---|---|---|
| Login shells | `/etc/profile.d/haseen-console.sh` | a new login shell |
| The graphical session | `/etc/environment.d/60-haseen-console.conf` | logging in again |
| One service | `/etc/systemd/system/<unit>.d/50-haseen-console.conf` with `EnvironmentFile=` | a service restart |
| `/etc/environment` | an exact line edit only | logging in again |

- Each format has its own writer, because quoting differs. A key must match
  `[A-Za-z_][A-Za-z0-9_]*`, and no value may hold a newline.
- A secret value goes to a 0600 `EnvironmentFile`. It shows masked and never
  appears in `systemctl show`.
- A service scope accepts only allow-listed units, and refuses `LD_*`, `PATH`
  and `*PRELOAD*`.
- A compose app's `.env` was in the first notes. It is left out, because
  haseen machines don't run compose stacks.

## Done when

Each scope is checked in its own shell, session or service in the lab VM.

## What is built (2026-12-12)

- **The Variables page** (`/env`, `core/console/src/ui.rs` `env`): one card
  per scope with its file and when a change applies, the services that have
  variables from the console, and one form. Its fields follow the scope: a
  service asks which one (a list of this machine's services), whether the
  value is secret, and whether to restart it now.
- **Three verbs** (`core/console/src/env.rs`): `env.status`, `env.set` and
  `env.remove`. Each change is logged in words ("TOKEN set for
  caddy.service"), never with its value.
- **A writer for each format.** Login shells get `export KEY='value'`, so
  any printable value is safe. The session's `environment.d` file, a
  service's `EnvironmentFile` and `/etc/environment` all expand `$` and
  treat `\` and quotes their own ways (environment.d(5), systemd.exec(5),
  pam_env.conf(5)), so their values are plain: no `$ \ " ' \``, no space at
  either end. The console's own files are read back strictly; one edited by
  hand is reported and not rewritten.
- **`/etc/environment` is pam's.** A change replaces that variable's first
  line, drops later ones and keeps every other line byte for byte; it is
  written in place, because the helper may write the file but not create
  files beside it in `/etc`.
- **A service** gets `/etc/haseen/console/env/<unit>.env` (0600). Every
  service reads its own through one top-level drop-in the layer installs,
  `/etc/systemd/system/service.d/10-haseen-console-env.conf`
  (`EnvironmentFile=-/etc/haseen/console/env/%n.env`; the dash ignores a
  missing file, systemd.exec(5); `service.d/` applies to every service,
  systemd.unit(5)). No unit file changes and systemd needs no reload; the
  service restarts only when asked and running (`try-restart --no-block`).
  The values never show in `systemctl show`. A secret one is never sent to
  the page either, only a keyed fingerprint to tell values apart, and
  changing it means typing it again.
- **Refused keys, one list for every scope** (a login shell,
  `/etc/environment` and the session reach root's own sessions: `sudo -i`,
  `su -`, pam_env in system-auth): `PATH`, `HOME`, `SHELL`, `USER`,
  `LOGNAME`, `TMPDIR`; the shell's start (`ENV`, `PROMPT_COMMAND`, `PS1`
  to `PS4`, `IFS`, `SHELLOPTS`, `BASHOPTS`, `BASH_*`, `UID`, `EUID`,
  `PPID`, `GROUPS`, `ZDOTDIR`); every way an interpreter or library loads
  other code (`LD_*`, `*PRELOAD*`, `PYTHON*`, `PERL*`, `RUBY*`, `GEM_*`,
  `NODE_*`, `LUA_*`, `OPENSSL_*`, `GIO_*`, `GST_PLUGIN*`, `GCONV_PATH`,
  the Java options, `GTK_PATH`, `GTK_MODULES`, `QT_PLUGIN_PATH`,
  `TCLLIBPATH`); systemd's own protocol (`NOTIFY_SOCKET`, `LISTEN_*`,
  `SYSTEMD_*`) and `GIT_*`. `/etc/environment` refuses `#` (pam ends a
  value there) and the session an empty value (systemd drops `KEY=`).
- **Units.** A loaded `.service` by its full name, not a template, and never
  the console itself, sshd, systemd's own units, D-Bus, polkit, login
  prompts, display managers, the network (NetworkManager, iwd,
  wpa_supplicant, connman) or a door's connector (tailscaled, newt), under
  any of its names (`systemctl show -p Id -p Names`). A service since
  uninstalled can still have its variables removed.
- **The layer** makes `/etc/environment.d`, which systemd reads but nothing
  creates (`CONSOLE_ETC_DIRS`), and installs the `service.d` drop-in; the
  sandbox widens by `-/etc/profile.d -/etc/environment.d -/etc/environment`.

## Decisions and rejected options (2026-12-12)

- **A refusal list of units, not an allow-list.** An allow-list would have
  to name services haseen does not know; the refused list keeps out the
  units whose environment could take the machine or lock the owner out.
- **Secrets only for services.** `profile.d` and `environment.d` are read
  by every user's session, so a secret there would not be one; the page
  offers the switch only for a service.
- **No rollback timer**: a variable applies at the next login or restart,
  past any two minutes, and cannot cut the owner off the console. Each
  service change is put back whole if the reload fails.
- **Values checked twice**: the page says what is refused before sending,
  and the helper checks everything again.

Checked against the real tools (2026-12-12): systemd's environment-d
generator read `EDITOR=nvim` and `GREET=one two  three` from the session
file as written; a user unit with `EnvironmentFile=` got `A=one two` and
the secret; bash sourced `export GREETING='it'\''s $HOME'` as `it's $HOME`.

## Independent review (2026-12-12)

A fresh reviewer, given the code, checked every format against the real
tools (systemd 262's environment-d generator, `EnvironmentFile=` in a user
unit, pam 1.7.3's `pam_env.so` through a `pam_start_confdir` program, bash
and sh) and found the read-back exact for every odd value tried, and no
format injection, XSS or CSRF gap. Each finding is fixed here unless said
otherwise:

| # | Finding | Fix | Evidence |
|---|---|---|---|
| 1 | MEDIUM: the deny lists missed ways to load code into root services (`PYTHONUSERBASE`, `OPENSSL_CONF`, `LUA_INIT`, the Java options, module paths, `TMPDIR`), and login shells and `/etc/environment`, which reach root's sessions, refused only three | one longer list for every scope (above) | `env::tests::keys_and_values_are_checked_by_scope`; the binary test's `UID` and `OPENSSL_CONF` |
| 2 | MEDIUM: the Tailscale view without a passkey showed service values and fingerprints | names only there | `ui::tests::the_variables_page_hides_secrets_and_offers_changes_only_when_it_may` |
| 3 | MEDIUM: pam_env ends a value at `#` where systemd keeps it (shown by running) | `#` refused in `/etc/environment` | the binary test's `x#y` |
| 4 | MEDIUM: the in-place write kept no copy, and after the file was replaced by rename it wrote the helper's stale bind mount and said it worked | the old text is written back when a write fails; a file no longer linked in /etc is refused, naming the restart | — (needs the root unit) |
| 5 | LOW-MEDIUM: `ReadWritePaths=-/etc/systemd/system` let the helper write any unit, its own included | one top-level drop-in from the layer; the helper writes only `/etc/haseen/console/env` | `tests/test-console.sh`; the binary test asserts no unit file and no reload |
| 6 | LOW: the session generator drops `KEY=` (shown by running) | an empty session value refused | the binary test |
| 7 | LOW: `export UID=...` ends `/etc/profile` under sh (shown by running) | bash's read-only names refused | the binary test |
| 8 | LOW: an uninstalled service's variables could not be removed; a missing file stopped the service | removal skips the installed check; the drop-in's `-` ignores a missing file | the binary test's `gone-missing.service` |
| 9 | LOW: editing a secret saved it blank | a secret needs its value typed again | the binary test |
| 10 | LOW: the fingerprint was an unkeyed 32-bit hash | an HMAC with a key in the helper's state | — |
| 11 | LOW: the unit list matched the typed name only, and missed some display managers and the network | every name of the unit is checked; the list grew | the binary test's alias of sshd |
| 12 | LOW: a failed restore said "nothing changed"; a slow restart held the helper | the restore's failure is said; `try-restart --no-block` | — |

Kept as designed, and said here: the console is root-equivalent for its
owner, through a passkey check from the last five minutes, as SSH and
Samba already are; the refused keys keep a value from turning a stolen
session, or a file the owner's account can write, into lasting root. The
top-level drop-in's `%n` expansion is from systemd's documentation; the
lab VM checks it live, since this machine's safety settings would not let
the check run on a live user manager.

## Hyprland, a fifth scope (2026-12-12)

The owner asked for Hyprland's variables too (2026-12-12, "add hyprland env
as well"). haseen starts Hyprland through uwsm and launches apps with
`uwsm-app`, so `hl.env()` in the Hyprland config would reach Hyprland and
its direct children but not the apps uwsm starts. uwsm instead sources
`uwsm/env-hyprland.d/*` from every XDG config directory, the system's
first and the user's last (`/usr/lib/uwsm/prepare-env.sh`,
`process_config_dirs_reversed`, `source_dir`), and exports the result to the
session. So the Hyprland scope is `/etc/xdg/uwsm/env-hyprland.d/60-haseen-console`:

- The file is in the login shell's format (`export NAME='value'`), because uwsm
  sources it with `sh` after `sh -n`. Any printable value is safe, and it
  is read back strictly like the others.
- The layer makes the folder (`CONSOLE_ETC_DIRS`), and the helper may write
  only there (`ReadWritePaths=-/etc/xdg/uwsm/env-hyprland.d`). The page offers
  the command when the folder is missing.
- The change applies at the next Hyprland login, to Hyprland and every app.
  The user's own `~/.config/uwsm/env*` files load later and win.

Checked with uwsm 0.27.3's real `prepare-env.sh` and its Hyprland plugin on
a scratch XDG tree. It sourced the console's file, then a user's
`env-hyprland.d` file. `export GDK_SCALE='it'\''s $2'` came out as
`it's $2`, and the user's value for the same name won. Tests:
`variables_by_scope` (set, read back, remove, a refused name),
`the_variables_page_hides_secrets_and_offers_changes_only_when_it_may`,
`tests/test-console.sh` (the folder and the helper's paths).

Rejected: `hl.env()` from a file haseen's `init.lua` reads, which misses
apps started through uwsm; writing the user's `~/.config/uwsm/env`, which is
the owner's file and is never edited after seeding.
