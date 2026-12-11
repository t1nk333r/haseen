# Plan 266: `haseen agent usage`, a background refresh for an Omarchy agents panel without Omarchy

## Status

- **Priority**: P2
- **Effort**: XS
- **Risk**: LOW. Off by default: nothing runs until `haseen agent usage on`.
  Once on, it runs haseen's existing updater on a user timer every five
  minutes, the interval the panel itself asks for. Nothing in
  `~/.config/omarchy/plugins/` is touched.
- **Depends on**: 093 (haseen's `omarchy-agent-usage-update`), 146 (the
  Claude accounts timer, the pattern followed here), 011 (Omarchy plugin
  compatibility)
- **Category**: agents, Omarchy compatibility
- **Planned at**: 2026-12-11, owner decision (below)
- **State**: DONE 2026-12-11 (`tests/test-agent-usage-refresh.sh` 22/22)

## What was wrong (luna, 2026-12-11)

The owner asked to "fix agets plugin". luna's bar runs the owner's own
`t1nk33r.agents` ("My AI", `~/.config/haseen/shell.json` `bar.center`), not
haseen.agents. The live shell's log (`/run/user/1000/quickshell/by-pid/<qs>/log.log`)
repeated every five minutes:

```
WARN qml: agents agents-update: /usr/share/omarchy/bin/omarchy-agent-usage-update is missing; running this plugin's collectors only
WARN qml: agents/spend stderr: {"error":"neither codeburn nor npx found in PATH"}
```

`t1nk33r.agents/bin/agents-update:29` runs
`${OMARCHY_PATH:-/usr/share/omarchy}/bin/omarchy-agent-usage-update`. luna is
CachyOS without Omarchy: `/usr/share/omarchy` does not exist and the shell's
environment has no `OMARCHY_PATH`. The plugin reads its records from
`${XDG_STATE_HOME}/haseen/agents/usage` (`UsageService.qml:17`), the
directory haseen's updater writes (`share/haseen/omarchy/bin/omarchy-agent-usage-update:22`).
Nothing refreshed that directory: the records were from 05:55 at 15:37.
haseen.agents is off, and `haseen-agent-usage.timer` (plan 146) runs only
when Claude has two accounts. It was `disabled` on luna. Run by hand,
`omarchy-agent-usage-update claude codex` rewrote both records in 6.9 s.

## Decision (owner, 2026-12-11)

Asked through the ask dialog, with the three log findings and the rule that
`~/.config/omarchy/plugins/` is read-only, the owner chose "haseen compat for
limits": change haseen so the plugin's limits stay fresh, without setting
`OMARCHY_PATH` and without touching the plugin. Not chosen: editing
`t1nk33r.agents`, installing node and codeburn for the Spend tab, and "I
meant haseen.agents".

## What it does

`bin/haseen-agent-usage`, `haseen agent usage [on|off|status|refresh]`:

- `on` and `off` run `systemctl --user enable|disable --now
  haseen-agent-usage-refresh.timer`. The state is the timer's enable link in
  `timers.target.wants`, as with `haseen-agent-usage.timer`
  (`share/haseen/lib/agent-accounts.sh:506`), so nothing else records it.
- `status`, the default, prints on or off.
- `refresh` runs `omarchy-agent-usage-update --limits-only`. That collects
  fresh limits from each provider and reuses local scans under 15 minutes
  old (`omarchy-agent-usage-claude:1031`). A bare run leaves out the
  pass-through collectors that need Omarchy's own copy (plan 235).

`haseen-agent-usage-refresh.service` runs `haseen agent usage refresh`, and
its timer starts it a minute after it is enabled and then every five minutes
(`refreshIntervalSec` 300 in the plugin's manifest). The plugin still runs
its own collectors (omp, pi) through its wrapper; the warning stays in the
log, because the plugin prints it.

## Rejected

- **Setting `OMARCHY_PATH` for the shell to a haseen tree.** haseen's Omarchy
  commands read it as Omarchy's installed tree: `omarchy_installed_copy`
  looks there for Omarchy's own copy to pass through to, and
  `omarchy-guard.sh:74` reads Omarchy's migrations from it
  (`share/haseen/omarchy/lib.sh:90`). Its records would also land in
  `$XDG_STATE_HOME/omarchy`, where the plugin's wrapper moves only what is
  under a scratch `XDG_STATE_HOME`, not haseen's directory.
- **Widening `haseen-agent-usage.timer` (plan 146).** The owner chose it as
  a Claude-accounts job that runs only with two accounts. A second reason to
  enable it would let `haseen agent account remove` disable it under the
  other one.
- **Turning the timer on when an Omarchy agents clone is on the bar.** That
  would need matching plugin manifests (`"omarchy": {"clonedFrom":
  "omarchy.agents"}`), and every background job here starts off.
- **Editing `t1nk33r.agents`.** The owner's plugins are read-only sources
  (AGENTS.md).

## Not done

- The Spend tab needs `codeburn` or `npx`. Neither is on luna, and installing
  node is a restore item for the owner to decide.
- `t1nk33r.agents/assets/opencode.svg` is missing from the plugin itself.

## Owner step

`haseen agent usage on`, once.
