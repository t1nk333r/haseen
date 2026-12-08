# Plan 239: haseen vpn awg: the four review follow-ups from plan 227

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. haseen.vpn is off by default (plan 096). The change is to one
  command, `haseen vpn awg`, which only refuses more than before: `.` and
  `..` as interface names, and profiles with `SaveConfig = true`. The one
  comment that over-claimed is corrected.
- **Depends on**: 227 (the AmneziaWG backend and `bin/haseen-vpn-awg`)
- **Category**: plugins (follow-up of a review)
- **Planned at**: 2026-12-08, owner decision (below)
- **State**: DONE 2026-12-08 (branch `plugins/vpn-followups`)

## Decision (owner, 2026-12-08)

The owner asked the batch to "reaudit all of the plugins and do easy wins and
QoL changes". After the batch merged, the coordinator listed four nits from
the independent review of pull request #186 (plan 227, which approved it) as
not done and offered them as plan 239. The owner said: "lets finish it
tonight so we install cachyos towomrrow". Opus builds and Sonnet reviews, the
owner's standing allocation for haseen.

## Problem

The review of pull request #186 approved `bin/haseen-vpn-awg` with four nits:

1. The panel's comment said a profile changed since the listing "cannot slip
   a PostUp past the row's check"
   (`share/haseen/shell/plugins/haseen.vpn/AmneziaWgBackend.qml:49-51` on
   main). The helper re-reads the file before polkit is asked, but polkit's
   prompt sits between that read and awg-quick's own, and the file can change
   while the prompt is open.
2. A profile with `SaveConfig = true` passed the check. wg-quick, which
   awg-quick forks, reads the key in `parse_options`
   (WireGuard/wireguard-tools@ba8556c:src/wg-quick/linux.bash:69, under
   `shopt -s nocasematch` from line 49), and `cmd_down` then calls
   `save_config` (line 349), which writes the running state to
   `$CONFIG_FILE.tmp` and moves it over the profile as root (lines 284-286):
   the user's file becomes a root-owned one with its comments gone.
3. `valid_interface` (`bin/haseen-vpn-awg:50` on main) is wg-quick's
   character rule `^[a-zA-Z0-9_=+.-]{1,15}$` (linux.bash:43), which lets `.`
   and `..` through, so `haseen vpn awg down ..` reached polkit, and a
   profile named `..conf` passed the basename check.
4. No test covered a profile that is a symlink.

## What changed

- `bin/haseen-vpn-awg`:
  - The header says what the check guarantees (the file awg-quick is handed
    had no hook and no `SaveConfig = true` when the helper read it) and what
    it does not (it does not hold the file still through polkit's prompt;
    the profile's owner can change it). `AmneziaWgBackend.qml`'s comment says
    the same in two lines.
  - `scan` replaces `has_hooks`: one pass over the file with the same parsing
    (a `#` starts a comment, key before the first `=`, trimmed, any case),
    reporting hooks and `SaveConfig = true` (any case, as `read_bool` reads
    under `nocasematch`, linux.bash:77-83). A profile with `SaveConfig =
    true` is refused for `up` and `down` alike, with "refused: … has
    SaveConfig = true, so awg-quick down would overwrite it as root. Remove
    the line or set it to false." `SaveConfig = false` is allowed.
  - `valid_interface` also refuses `.` and `..`, for the bare interface name
    `down` takes and for a profile's basename. `/` was already outside the
    character class, so nothing else path-like passes; `haseen vpn awg` is
    the only VPN command that takes an interface name (`haseen vpn warp`
    takes a step, `haseen vpn openconnect` a NetworkManager connection).
  - A symlinked profile is checked as awg-quick reads it. wg-quick takes the
    interface name from the path as given (the match at linux.bash:45, used
    at line 48) and reads the file it resolves to (`readlink -f`, line 46).
    So the name check keeps the given basename, the scan reads
    `readlink -e`'s result, which must be a regular readable file, and
    awg-quick is still given the panel's path, because the panel matches up
    interfaces by that name (`model/AmneziaWg.js` `interfaceFor`).
- `tests/test-vpn.sh`: seventeen new checks. Against main's helper nine
  fail (the `.`/`..` names, `SaveConfig` both ways, the symlink to a
  `SaveConfig` profile, and "nothing refused reached polkit"); the other
  symlink checks pass there too, because main's `[[ -f ]]` and `<"$file"`
  already followed the link to the file awg-quick reads. Those checks pin
  that behaviour: a link to a clean file runs under the link's own path; a
  link to a hooked file, to a `SaveConfig` file, to a directory, a dangling
  link and a link whose own name is too long for an interface are refused.

## Rejected

- **Closing the race with a root-owned copy.** The check would have to run on
  the root side of the prompt (a `pkexec sh -c` that copies to a root-owned
  directory, checks the copy and runs awg-quick on it). The copy's directory
  becomes part of the profile's identity: `down` by path would need the same
  copy, and the bare-interface `down` resolves against awg-quick's own
  directory, so the two would disagree. The threat it closes is the profile's
  owner, or a program running as them, changing the file during the prompt;
  that program could ask polkit itself. Not cheap and not clean, so the
  comment says what the check does instead.
- **Stripping or warning on `SaveConfig`.** Stripping means a modified copy
  (haseen never edits a user's file after seeding it, and the copy has the
  problems above); a warning still lets root replace the user's file.
- **Resolving the symlink and handing awg-quick the target.** The first
  version of this change did that, assuming awg-quick names the interface
  after the target. wg-quick's source says otherwise (linux.bash:45-48): the
  interface would have taken the target's name, which the panel would not
  match. The tests now pin the given path.
- **Blocking `SaveConfig` in the panel's listing too.** The helper's refusal
  reaches the panel's error line through stderr (`AmneziaWgBackend.qml`
  `connectStderr`); a second rule in `model/AmneziaWg.js` and a new row state
  would be more than this follow-up needs.

## Tests

Run from the worktree with the hermetic wrapper:

- `tests/run.sh tests/test-vpn.sh` with main's `bin/haseen-vpn-awg`: 61/70,
  the nine checks above failing; with this change: 70/70 (the engine
  scenarios ran, `HASEEN_REQUIRE_ENGINE=1`).
- `tests/run.sh --affected origin/main` (twelve files: test-adopted-tools, test-aipanel, test-core, test-i18n, test-keybinds, test-menu, test-native-imports, test-notice, test-omarchy-commands, test-shell, test-surfaces, test-vpn): 1852/1852.
- `tools/lint.sh`: lint OK. `tools/check-docs.sh`: check-docs OK.

## Owner steps

None. haseen.vpn stays off by default; `haseen update` carries the change.
