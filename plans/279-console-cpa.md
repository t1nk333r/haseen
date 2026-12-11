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
- **State**: PLANNED 2026-12-11 (Phase 4 of plan 275)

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
