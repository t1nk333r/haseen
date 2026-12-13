# Plan 287: the usage collectors on Omarchy 4.6.1, as haseen's own commands

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: MEDIUM. Five collectors are rewritten onto upstream's shared
  plumbing, and they read sign-ins and ask providers. The Omarchy names keep
  answering as shims, and the records keep their path and shape.
- **Depends on**: 093 (Omarchy's commands), 102 (4.5's collectors), 108 and
  146 (agent accounts), 124 and 269 (the CLIProxyAPI row), 204 (4.6's
  passthrough collectors), 235 (the updater skips them without Omarchy),
  266 (`haseen agent usage`)
- **Category**: agents, compat
- **Planned at**: 2026-12-13, owner decision (below)
- **State**: DONE 2026-12-13 (counts under Evidence)

## Decision (owner, 2026-12-13)

The owner asked to compare haseen on the machine io with main and to be asked
which of its divergences to adopt. io's checkout (`~/Projects/cachyos-quickshellarchy`,
branch `agent-usage-haseen` at `da49e267`, 144 commits behind main) held this
work staged and never committed, numbered plan 150 (main's 150 is the capture
toolbar). It ported Omarchy `v4.5.0-rc2`'s collectors onto upstream's shared
`collectors.py` and made them haseen commands. Asked "Which parts of io's
uncommitted agent-usage work (Nov 1) should main adopt?", the owner chose
both **"Newer collectors (Recommended)"** and **"Per-agent commands"**. io's
WIP Aether integration (plan 053) was offered too; the owner kept it dropped,
as plan 067 records.

## Why

- Main's Codex, Fireworks, Grok and Kimi collectors were ports of Omarchy
  4.0.6 and `v4.5.0-rc1`, each with its own copy of the plumbing
  (`share/haseen/omarchy/bin/omarchy-agent-usage-grok:9` at `d728392d`:
  "`v4.5.0-rc1`"). Upstream moved all of them onto one
  `shell/plugins/agents/collectors.py` in `v4.5.0-rc2` and kept changing them
  through `v4.6.1` (`9cf54d396`): `git diff --stat v4.5.0-rc2 v4.6.1` touches
  claude (63 lines), codex (32), fireworks (336), grok (25), the updater (31)
  and `collectors.py` (139).
- haseen had no command of its own for a record: the implementation sat under
  Omarchy's names in `share/haseen/omarchy/bin`, and cpa apart in
  `share/haseen/libexec`.

## What changed

- **Collectors.** `bin/haseen-agent-usage-{claude,codex,fireworks,grok,kimi}`
  carry Omarchy `v4.6.1`'s Python, and `share/haseen/lib/agent-usage/collectors.py`
  its shared plumbing. They were built by a three-way merge per file: io's
  rc2 port as ours, `v4.5.0-rc2` as the base, `v4.6.1` as theirs
  (`git merge-file`). Two hunks conflicted, both resolved toward 4.6.1 (below).
  What stays haseen's, against `v4.6.1`:
  - the plumbing loads from `$HASEEN_PATH/lib/agent-usage`, not
    `$OMARCHY_PATH/shell/plugins/agents`;
  - the cache is `~/.cache/haseen/agent-usage`, the refresh stamp
    `HASEEN_AGENT_USAGE_REFRESH_AT`, the local Codex providers file in haseen's
    state, the argparse names `haseen-agent-usage-*`, and Codex's app-server
    client name `haseen-agent-usage` (`bin/haseen-agent-usage-codex:632`);
  - `registered_accounts` reads haseen's account registry first, then
    Omarchy's (`collectors.py:3856`), as `acct_registry_source` does;
  - Claude takes its login lock beside haseen's registry
    (`bin/haseen-agent-usage-claude:740`), where `acct_lock` takes the same
    `.<provider>.lock` (`share/haseen/lib/agent-accounts.sh:266`). 4.6.1
    added the lock for Omarchy's account switch, which moves logins between
    homes; haseen's never moves one, so the shared lock only waits on
    haseen's own registry writes.
- **Fireworks follows 4.6.1.** It now reads everything with the API key: the
  account from `/v1/accounts` (`bin/haseen-agent-usage-fireworks:356`), its
  rate-limit tier as the plan, the month's spend against the tier's cap and
  each day's cost. The credits file `~/.config/haseen/agents/fireworks.json`
  (`fundedAmount`, `fundedAt`, `accountId`) and the estimated balance are
  gone. `FIREWORKS_ACCOUNT_ID` or firectl's `account_id` still pick an
  account when the key reaches several.
- **The updater.** `bin/haseen-agent-usage-update` (hidden) is main's
  updater with 4.6.1's run rules: each collector takes only idle CPU and disk
  time (`chrt --idle`, `ionice -c 3`, line 80), they run two at a time
  (`max_jobs=2`, line 120), `--except` needs an agent, and the refresh stamp
  is exported (line 116) so collectors forced together share one read of the
  stores. It runs haseen's collectors, then the Omarchy names that are not
  shims to them, which are plan 204's passthrough collectors (line 126), so
  plan 235's rule for those is unchanged.
- **Commands.** `haseen agent usage claude` (codex, cpa, fireworks, grok,
  kimi) prints that agent's record. The router takes the longest match, so
  these never reach `bin/haseen-agent-usage`, whose on, off and status are
  unchanged. `haseen agent usage refresh` now takes agent names
  (`bin/haseen-agent-usage:60`). The cpa collector moved from
  `share/haseen/libexec/agent-usage-cpa` to `bin/haseen-agent-usage-cpa`; the
  directory is gone.
- **Omarchy's names.** `omarchy-agent-usage-{claude,codex,fireworks,grok,kimi,update}`
  are `shim` rows in `share/haseen/omarchy/commands.tsv`, links to `dispatch`
  like every shim. There is still no `omarchy-agent-usage-cpa`: Omarchy has
  no such command.

## Not done

- Omarchy's account alert at the end of an update
  (`omarchy-agent-account-state alert`, 4.6.1's replacement for rc2's
  autoswitch). haseen's `omarchy-agent-account-state` has neither verb.
- io's other change in this area, the Claude-accounts timer also collecting
  CLIProxyAPI: plan 266's refresh timer collects every agent, cpa included,
  and the owner did not pick it.
- A haseen command for plan 204's 18 passthrough collectors. Each still runs
  Omarchy's own copy where Omarchy is installed.

## Rejected options

- **Taking io's rc2 port as it was.** Upstream is at `v4.6.1`, and io's
  updater ran only haseen's collectors, which would have dropped plan 204's
  passthrough ones from every run on a machine with Omarchy.
- **Keeping the collectors under Omarchy's names with a haseen wrapper.**
  The implementation would stay under Omarchy's name, and a wrapper adds a
  hop for every record.
- **A visible `haseen agent usage update`.** `refresh` already runs one
  collection; two verbs for it would be one too many. `update` is hidden and
  stays the shims' target.
- **Keeping the Fireworks credits file.** 4.6.1 dropped it upstream for
  numbers the API gives; keeping it would mean carrying a fork of the
  collector.

## Evidence

- `tests/run.sh tests/test-omarchy-system.sh` 186/186: the Claude, Codex and
  Fireworks collectors run through Omarchy's names; Fireworks against a
  loopback API finds its account with the key, reads tier, cap and spend,
  never reads the old credits file and never prints the key; the updater
  stores each record.
- `tests/run.sh tests/test-agent-usage-refresh.sh` 33/33: refresh runs
  `haseen-agent-usage-update`, takes agents, runs cpa, and runs each agent
  once; every per-agent command answers.
- The rest of the affected selection. `tools/affected-tests.sh` answers
  `all`, because the removed `share/haseen/libexec/agent-usage-cpa` is covered
  by no test now; locally the union of what every other changed path selects
  ran instead (26 files), and CI runs its own selection. 3817/3831 on the
  first run: two failures were this change's (`test-agent-accounts.sh`
  expected the old updater path, `test-omarchy-commands.sh` plan 102's old
  kinds for grok and kimi), both fixed, 561/561 after. The other twelve, in
  `test-agents-panel.sh` and `test-agents-local.sh`, fail the same way on a
  clean `origin/main` (`d728392d`): the shell running the tests had
  `HASEEN_AGENT` set, which `tests/lib.sh`'s sandbox does not clear, so
  Claude read as the default agent. With `env -u HASEEN_AGENT`: 404/404.
- CI's full run (pull request #252, run 49081151178): 25107/25110. Three
  files aborted, `test-greeter.sh`, `test-omarchy-guard.sh` and
  `test-secureboot.sh`: their fixtures copied `share/haseen/lib/*` with a
  plain `cp`, and `lib/agent-usage/` is the first directory in `lib/`. They
  copy with `cp -R` now (the installer already copies the tree recursively,
  `install.sh:258`): 562/562.
- `tools/lint.sh`, `tools/check-docs.sh` and `tools/secrets.sh` pass.
