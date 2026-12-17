# Plan 303: the console's door is Drivetek Connect, not Pangolin

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: MEDIUM. An open door's files and units change names on a live
  machine. Until the move runs, the new web half ignores the old socket and
  the door stays closed; the loopback console keeps working.
- **Depends on**: 275 (the console and its doors), 280 (the connector), 289
  (the door from the Overview)
- **Category**: distribution
- **Planned at**: 2026-12-17, owner request
- **State**: DONE 2026-12-17 (`tests/test-console.sh` and the crate's tests;
  the live move on luna is the owner's `haseen update`, `sudo` cannot run
  where it was built)

## Request

The owner, 2026-12-17: "Remove the mention of pangolin add DriveTek Connect
in it's place everywhere". The owner's network is Drivetek Connect, forks
of Pangolin's apps. Their contract, `NAMING.md` in the drivetek-connect
umbrella repository (owner's decision, 2026-12-13), drops the Pangolin name
from everything the forks name or show, and from source identifiers, files,
services, sockets and environment variables. It keeps only what the stock
server, its wire protocol or an upstream dependency defines. This plan
applies the same rule to haseen. The display name is **Drivetek Connect**,
written as the brand kit writes it (the request typed "DriveTek").

## Names

| What | Before | Now |
|---|---|---|
| The door, as people read it | the Pangolin door | the Drivetek Connect door |
| The door's name (CLI, `Door`, fd name, claim codes) | `pangolin` | `drivetek-connect` |
| `haseen console door` / `claim --door` | `pangolin` | `drivetek-connect` |
| Helper verbs | `door.pangolin.open`, `door.pangolin.close` | `door.drivetek-connect.open`, `door.drivetek-connect.close` |
| Web API | `/api/door/pangolin/open`, `/close` | `/api/door/drivetek-connect/open`, `/close` |
| Socket unit | `haseen-console-pangolin.socket` | `haseen-console-drivetek-connect.socket` |
| Socket's `FileDescriptorName` | `pangolin` | `drivetek-connect` |
| Web half's drop-in | `haseen-console.service.d/door-pangolin.conf` | `haseen-console.service.d/door-drivetek-connect.conf` |
| Door settings | `HASEEN_CONSOLE_PANGOLIN_HOST`, `_USER_ID`, `_OVERLAY` | `HASEEN_CONSOLE_DRIVETEK_CONNECT_HOST`, `_USER_ID`, `_OVERLAY` |
| Connector blueprint | `/etc/haseen/console/pangolin-blueprint.yaml` | `/etc/haseen/console/drivetek-connect-blueprint.yaml` |
| `door.status` and `status` JSON | `"pangolin"` | `"drivetek_connect"` |
| Web half's test flag | `--pangolin-listen` | `--drivetek-connect-listen` |
| Rust | `mod pangolin`, `doors::Pangolin`, `Door::Pangolin`, `Verb::DoorPangolin*` | `mod drivetek_connect`, `doors::DrivetekConnect`, `Door::DrivetekConnect`, `Verb::DoorDrivetekConnect*` |
| Shell | `CONSOLE_PG_LISTEN` | `CONSOLE_DC_LISTEN` |
| Plans | `280-console-pangolin-door.md`, `289-console-pangolin-door-from-the-dashboard.md` | `280-console-drivetek-connect-door.md`, `289-console-drivetek-connect-door-from-the-dashboard.md` |

Verb names have no character check (`proto::VERBS` is a list matched
whole), so the door keeps its kebab name in them, as in its socket and URL.

## What keeps the old name, and why

- **newt and what it reads.** newt is upstream (`fosrl/newt`), downloaded
  from its GitHub releases (`core/console/newt-release.txt`). Its
  variables keep their names: `NEWT_ID`, `NEWT_SECRET`,
  `PANGOLIN_ENDPOINT` (`render_env` and `haseen-console-newt.service` say
  so). The same goes for the blueprint's keys, the server's `Newt` site
  type, and the headers the server sends (`Remote-User-Id`).
- **Old names the move reads**, in one place: `CONSOLE_OLD_*` in
  `share/haseen/lib/console.sh`. Also the `pangolin` alias on
  `Door::DrivetekConnect`, so a claim code that was waiting in
  `claim.json` during the update still reads.
- **Upstream citations in plans**: the `docs.pangolin.net` links in plan
  275's sources, and plan 280's `pangolin up site` (upstream's CLI command,
  cited as evidence).

## The move on machines that have the door

`console_rename_door` (`lib/console.sh`) runs in the console layer's apply,
before the units are written:

1. If `door-pangolin.conf` exists, it is rewritten as
   `door-drivetek-connect.conf` (`console_renamed_dropin` renames the
   socket and variable names, which gives the text the helper writes now:
   `drivetek_connect::tests::the_files_say_what_the_command_wrote` and
   `tests/test-console.sh` hold the same text), and the old file goes.
2. The old socket is disabled and stopped, and its unit file goes.
3. With a connector (newt's unit enabled), root moves the blueprint to its
   new path. It is in a folder only root can read, so root checks it is
   there (`sudo test -f`).

After the units are written and systemd has read them,
`console_rename_door_finish` enables and starts the new socket and
restarts newt onto the new blueprint path. The layer restarts the web half
itself. Nothing runs when there is nothing under the old names, so a second
run changes nothing.

`haseen update` installs the tree only and then runs migrations, so
`share/haseen/migrations/1797467213-drivetek-connect-console.sh` applies
the console again where it is applied, the way
`1797066362-console.sh` applies it. `haseen layer apply console` does the
same move. The layer's remove also clears the old socket, drop-in and
blueprint (`console_old_door_remove`, `console_newt_remove`).

Between the tree install and the move, the new web half finds a socket
named `pangolin` and no `HASEEN_CONSOLE_DRIVETEK_CONNECT_*` settings: it
ignores the socket ("ignoring the socket named"), and the door is closed
until the move runs. Loopback keeps working.

## Rejected

- **Keeping `pangolin` as a CLI alias** (`haseen console door pangolin`).
  The move needs no alias, and the rule is no old names in anything haseen
  names.
- **A helper verb for the move.** It would rewrite the drop-in in the same
  format, but the helper writes no unit files and could not rename the
  socket unit; the layer already writes both.
- **Running the move only from the migration.** `haseen layer apply
  console` would then leave an old door behind.
- **`door.drivetekconnect.open`** for the verbs: unreadable, and nothing
  limits verbs to letters and dots.
- **Replacing newt with the Drivetek Connect CLI's site mode.** That is a
  change of connector, not of names. It is left for its own plan.

## Checked

- The crate's unit and binary tests (`proto::tests::the_door_keeps_reading_its_old_name`,
  `drivetek_connect::tests::the_files_say_what_the_command_wrote`), clippy
  `-D warnings` and fmt.
- `tests/test-console.sh`: a fixture tree with the old drop-in, the old
  socket enabled and a connector. The dry-run apply writes the new
  drop-in, removes the old one, stops the old socket, moves the blueprint,
  and after the units starts the new socket and restarts newt. A tree
  without the old names moves nothing. The remove clears the old names,
  and the migration runs.
