# Plan 279: haseen console, AI harnesses on CPA system-wide

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: MEDIUM. The CPA key is a shared secret. It never goes inline in
  any config, only behind a helper command or a file reference.
- **Depends on**: 275 (the console skeleton), 124 and 269 (CPA in the agents
  panel)
- **Category**: ai
- **Planned at**: 2026-12-10 (the owner's private notes), imported 2026-12-11
- **State**: IN PROGRESS 2026-12-12 (Phase 4 of plan 275: CPA's address
  and key, the Test, and Claude Code's adapter built and tested against a
  fixture tree and the real curl; the other harnesses are listed without
  adapters until their system files are checked; nothing was applied on
  luna, where the console is not installed)

## What it does

Today each harness keeps the CPA URL and key in its own user config, and
Claude Code's copy is inline. The target is one system-wide source:

- `/etc/cpa/base_url` (0644) and `/etc/cpa/key` (`root:ai`, 0640);
- an adapter for each harness:

| Harness | System file | Locked? | How it reads the key |
|---|---|---|---|
| Claude Code | `/etc/claude-code/managed-settings.d/50-cpa.json` | yes (managed settings win) | `apiKeyHelper` |
| Codex | `/etc/codex/config.toml` (+ `requirements.toml`) | through requirements (UNVERIFIED for the provider) | `auth.command` |
| opencode | `/etc/opencode/opencode.json` | yes | `{file:/etc/cpa/key}` |
| Crush | `/etc/crush/crush.json` | no | `$(cat …)` |
| Gemini CLI | `/etc/gemini-cli/settings.json` | no (env wins) | `GEMINI_API_KEY` (the CPA route is UNVERIFIED) |
| omp | per-user `models.yml` | no | `!cat …` |
| Cursor CLI | — | — | not supported (its own protocol) |

- The page has one CPA card: the base URL, the key (pasted once, shown masked
  as a SHA-256 prefix) and **Test** (`GET /v1/models`, run by the unprivileged
  process). The harness table shows installed, version, on CPA, locked, key
  source, **Repair** and a dry-run diff.
- Telemetry toggles per harness.
- Known gaps through CPA are shown as notes: Claude's plan usage meter, Remote
  Control and voice.
- Accounts and sign-in stay in the agents panel. Plan 269's management key is
  a different secret.
- **Eris stays on CPA** (the owner's standing instruction). Eris isn't a
  haseen machine, so the console never runs there.
- **luna care.** A Claude session talking to CPA runs through this config.
  Write the managed file with the same URL first, test with a fresh
  `claude -p`, and only then remove the inline key from the user config.

## Done when

Each harness lists its models through CPA in the lab VM, then on luna.

## What is built (2026-12-12)

- **The AI tools page** (`/cpa`): CPA's address, whether a key is set (a
  keyed fingerprint, never the key), who may read it, a form that takes the
  key once (empty keeps the one set), **Test**, each harness, and what goes
  through CPA less well.
- **Four verbs** (`core/console/src/cpa.rs`): `cpa.status`, `cpa.set`,
  `cpa.repair` and `cpa.test`. A key is never logged.
- **One source.** `/etc/cpa/base_url` (0644) and `/etc/cpa/key` (0640) in
  `/etc/cpa`, which the layer makes `root:ai` 2750: setgid, so the key the
  helper writes belongs to `ai` without the helper changing an owner (it
  holds no CAP_CHOWN), and only `ai`'s members read it. The sysusers file
  adds the `ai` group; the page names `sudo gpasswd -a USER ai` (the helper
  never edits `/etc/group`).
- **Claude Code** gets `/etc/claude-code/managed-settings.d/50-haseen-cpa.json`
  (Claude Code 2.1.341 reads that folder: "managed-settings.d read failed"
  is in its binary): `ANTHROPIC_BASE_URL` and `apiKeyHelper: /usr/bin/cat
  /etc/cpa/key`, and with **Telemetry off** `DISABLE_TELEMETRY` and
  `DISABLE_ERROR_REPORTING`. Managed settings win over each user's, so the
  page calls it locked; the page shows the file before it is written. A
  changed address shows "points elsewhere" until it is repaired.
- **Test** asks `GET <address>/v1/models` from a transient unit with a
  dynamic user (`systemd-run --pipe --wait`, `DynamicUser=yes`): the helper
  has no network, and the web half talks to localhost only. The key and the
  address reach curl as a config on its standard input (`--config -`),
  never an argument; checked with the real curl against a local server
  that wanted both headers.
- **Installed** is read from `pacman -Qo`, never by running a harness: the
  helper is root, and a command may be anyone's code.

## Decisions and rejected options (2026-12-12)

- **Only Claude Code gets an adapter now.** Codex, opencode, Crush, Gemini
  CLI and omp are listed with what holds them back: none is installed on
  the machine this was built on, and the plan's own table marks their
  system-wide files UNVERIFIED. Writing a file a harness may not read would
  have the page say "on CPA" when it is not. Cursor CLI stays unsupported.
- **The console never edits a user's settings** (haseen's ground rule):
  the page tells the owner to start a new session on the managed file
  before taking the inline address and key out of their own settings, as
  the plan's luna care asks.
- **The Test needs a passkey check**, like a write: it uses the key.
- **Eris** is not a haseen machine, and the console never runs there.

## Independent review (2026-12-12)

Reviewed with plan 275's part 5 and plan 280; the reviewer confirmed in
Claude Code 2.1.341's binary that `managed-settings.d` and `apiKeyHelper`
in managed settings are supported. CPA's findings, each fixed here:

| # | Finding | Fix | Evidence |
|---|---|---|---|
| 1 | MEDIUM: removing the console layer left Claude Code's drop-in, keeping every user on CPA with nothing left to undo it | `layer_remove` removes it (`/etc/cpa` stays) | `tests/test-console.sh` "and Claude Code's CPA drop-in" |
| 2 | MEDIUM: putting Claude on CPA with nobody in `ai` broke every `claude` at `cat: Permission denied`, past any user's override | refused until someone is in the group, naming `gpasswd` and a new login | the binary test's empty group |
| 9 | LOW: files took their name at 0600 and their mode after, so a crash between left the drop-in unreadable | `write_atomic_mode` sets the mode before the rename | the binary test checks 0644 and 0640 |
| 10 | LOW: the test did not re-check a key placed by hand, allowed `[` and `]` without `globoff`, and could put CPA's body, which may echo the key, in the log | the key checked again, `globoff`, curl's own words only | — |

Not verified offline, and said on the page: a user whose own environment
sets `ANTHROPIC_API_KEY` or `ANTHROPIC_AUTH_TOKEN` may keep that key.
