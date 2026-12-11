# Plan 269: CLIProxyAPI as a provider, read from its management API

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. Nothing changes until a `managementUrl` and a key are both
  set. The collector only GETs `auth-files`. The key is kept in the Secret
  Service and reaches curl on stdin.
- **Depends on**: 124 (the CLIProxyAPI row and its collector), 266 (the
  background refresh that writes the records an Omarchy agents panel reads)
- **Category**: agents
- **Planned at**: 2026-12-11, owner decision (below)
- **State**: DONE 2026-12-11 (`tests/test-agent-usage-cpa.sh` 49/49)

## Decision (owner, 2026-12-11)

The owner asked to "add cpa as a providfer", then answered "cliproxyapi",
pointed at the proxy's `management.html`, and said "ask for managmetn key".
The key was asked for in a private card and used for the probes below. It
is not in this repository.

This reverses one of plan 124's rejected options ("Scraping CPA's management
API from the collector"), which gave two reasons: a bearer key on every
desktop, and a destructive usage queue. The owner has now chosen the key, on
luna, kept in the Secret Service. The queue is still never read: `auth-files`
is a plain listing.

## Why the exporter path did not serve luna

- luna's agents panel is the owner's `t1nk33r.agents`. It lists one provider
  for each `*.json` record in `~/.local/state/haseen/agents/usage`
  (`UsageService.qml:37`), so a `cpa.json` record is all it takes to add a
  provider.
- No `usageUrl` was set on luna or on the old system (`shell.json`, both
  disks). The owner's `cpa-exporter` runs in the NAS's monitoring stack, but
  `:9185` did not answer from luna (`curl` 000), and SSH to the NAS was
  refused (publickey).

## Probes (2026-12-11, with the owner's key)

- `GET /v0/management/usage`: 404. Since v6.10.0 CPA no longer keeps usage
  there (plan 124). `config` reports `usage-statistics-enabled=true` and a
  `redis-usage-queue-retention-seconds`, which is the queue the exporter
  drains.
- `GET /v0/management/usage-queue`: 200, 3194 bytes. **This drained those
  records from the queue the exporter consumes**, so the owner's Grafana
  undercounts the few requests in that window. The collector never reads it,
  and the test asserts it.
- `GET /v0/management/auth-files`: 200. Three Claude OAuth credentials (two
  enabled), each with `success`, `failed` and `quota.signals`: the
  `Anthropic-Ratelimit-Unified-*` headers the proxy last saw, including
  `…-7d-Utilization` (0.07 and 0.17) and `…-7d-Reset` (epoch seconds).

## What it does

- `share/haseen/libexec/agent-usage-cpa` reads a management URL
  (`--management-url`, `HASEEN_CPA_MANAGEMENT_URL`, or haseen.agents'
  `managementUrl`, ending in `/v0/management`) and its key
  (`HASEEN_CPA_MANAGEMENT_KEY`, else `secret-tool lookup haseen-cpa
  management`). It GETs `auth-files`, sending the header on stdin
  (`curl -H @-`), never in argv.
  - The status is "Accounts active: 2/3 · requests: 34.6k · failed: 86",
    counting enabled credentials only.
  - The limits are every `…-Unified-<window>-Utilization` of every enabled
    credential: `{label: "<credential label> · <window>", percent,
    resetsAt}`, fullest first, at most six. The header names are matched
    without regard to case.
  - A missing key, a refused key (401/403) and an unreachable API each give a
    not-ready row that says which.
  - With an exporter `usageUrl` as well, the exporter's totals (tokens, cost)
    stay the status, and the credentials' windows become the limits.
- `bin/haseen-agent-cpa-key`, `haseen agent cpa key set|clear|status`,
  stores the key in the Secret Service as `haseen ai key set` does.
  `status` never prints the key.
- haseen.agents' manifest gains the `managementUrl` setting.
- Arabic for the four new strings.

Live on luna, with the branch's collector and the key from the environment:
`ready: true`, "Accounts active: 2/3 · requests: 34655 · failed: 86" (before
the counts were shortened) and two 7d windows at 0.17 and 0.07 with their
reset times.

## Owner steps on luna

```sh
haseen agent cpa key set                     # paste the management key
printf '{"settings":{"managementUrl":"https://<proxy>/v0/management"}}' |
    haseen plugin settings haseen.agents
haseen agent usage on                        # plan 266: refresh every 5 minutes
```

## Rejected

- **Reading `usage-queue` for request and token totals.** It is destructive:
  a second reader takes records away from the exporter (proved above).
- **Keeping the key in `shell.json` or a file.** shell.json is configuration
  that gets copied and shown, and haseen already keeps API keys in the
  Secret Service.
- **Only `cpa-exporter`.** It is not reachable from luna, and opening its
  port is a change on the NAS that this session could not reach.
- **One limit per credential (the fullest window only).** The panel draws
  each limit separately, and two accounts with one window each is two
  lines either way.
