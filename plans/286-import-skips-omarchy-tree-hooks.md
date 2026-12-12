# Plan 286: the Omarchy import skips hooks that use Omarchy's install tree

## Status

- **Priority**: P3
- **Effort**: XS
- **Risk**: LOW. Only `haseen import omarchy` changes: it carries fewer
  hooks. Hooks already imported stay where they are.
- **Depends on**: 200 (Omarchy commands called by path are not imported)
- **Category**: import, hooks
- **Planned at**: 2026-12-12, owner decision (below)
- **State**: DONE 2026-12-12 (counts under Evidence)

## Decision (owner, 2026-12-12)

After a `haseen update` on luna, the post-update hooks ended with:

```
grep: /usr/share/omarchy/shell/Commons/Style.qml: No such file or directory
bar-icon-font: Style.qml reset by update; re-applying...
...
bar-icon-font: FAILED to re-apply (no elevation granted)
```

The hook was `~/.config/haseen/hooks/post-update.d/ensure-style-icon-font.hook`,
carried over from Omarchy by `haseen import omarchy`. It patches Omarchy's
`/usr/share/omarchy/shell/Commons/Style.qml` so that Omarchy's bar accepts the
`icon-font`, `icon-slot`, `icon-canvas` and `status-slot` keys. On luna
Omarchy is not installed (`ls /usr/share/omarchy`: "No such file or
directory"; `pacman -Q omarchy`: "was not found"), so the hook fails on every
update. haseen's bar reads those four keys itself
(`share/haseen/shell/Haseen/Theme.qml:739-743`), so the patch does nothing for
haseen even where Omarchy's files exist. The import let the hook through
because it only refuses hooks that run Omarchy commands (`OMARCHY_CMD_ERE`,
plan 200), and this one runs none.

The live hook was renamed to `ensure-style-icon-font.hook.sample`, which
`haseen hook run` skips (`bin/haseen-hook:45`). The owner was offered a fix to
the import and answered "yes, make the import skip those".

## What changed

- `bin/haseen-import-omarchy:33-38`: `OMARCHY_TREE_ERE` matches
  `/usr/share/omarchy`, Omarchy 3's `~/.local/share/omarchy` and
  `$OMARCHY_PATH`/`${OMARCHY_PATH}`, each ending at a path or word boundary.
  `~/.config/omarchy` does not match because it is the user's config, which the
  import reads and which a hook may still use.
- `bin/haseen-import-omarchy:323-324`: a hook that runs no Omarchy command
  but matches the ERE is not copied, and is reported as "uses Omarchy's
  install tree, not imported". The command check comes first, so a hook that
  does both keeps plan 200's message.
- `bin/haseen-import-omarchy:59-62`: `--help` names the new rule.
- `tests/test-omarchy-import.sh:327-340`: hooks using each of the three forms
  are reported and not copied. A look-alike (`/usr/share/omarchy-notes`,
  `$OMARCHY_PATHS`) is still copied.

## Rejected

- **Skipping only hooks that write to the tree.** Telling a read from a write
  in a shell script means parsing it. A hook that only reads Omarchy's tree is
  equally useless under haseen: the files are absent, or belong to a desktop
  that is not running.
- **Checking whether the path exists on the machine at import time.** An
  in-place migration still has Omarchy installed when the import runs and
  removes it later, so the hook would be copied and then fail.
- **Removing hooks that were already imported.** A migration could delete
  them, but haseen does not edit the user's files after seeding them
  (`AGENTS.md`, "Never edit the user's files after seeding them"). A failing
  hook names its file, and the owner's one copy is already switched off.

## Evidence

- `tests/run.sh tests/test-omarchy-import.sh`: 186/186.
- With `bin/haseen-import-omarchy` reverted to 4a9a90a8, the same file gives
  182/186. The four new install-tree checks fail, and the look-alike check
  passes either way.
