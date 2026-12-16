# Plan 297: a log file for install, update and layer runs

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. Each real run of `haseen update`, `install.sh` and `haseen
  layer apply|remove` now writes its output to a 0600 file under
  `~/.local/state/haseen/logs/` as well as to the terminal. The command's
  stdout becomes a pipe to `tee`, so tools it runs see no terminal on stdout
  (pacman draws no progress bars; prompts, which read stdin, still work).
  A log that cannot be opened is a warning, never a stop. Dry runs keep none.
  `share/haseen/lib/common.sh` is a GLOBAL path for the affected-test
  selector, so this change runs the whole suite.
- **Depends on**: 183 (the one-step update and its notification), 134
  (`haseen update haseen`), 186 (install stamps), 200 (layer-applied hooks)
- **Category**: core, update
- **Planned at**: 2026-12-16, "This week" lane
- **State**: DONE 2026-12-16 (tests below)

## The problem

A failed `haseen update` that the update notice's Update button started
(plan 183, `bin/haseen-update-notify`) runs in a floating terminal. Once the
terminal closes, nothing is left to read. `start_logging` existed at
`share/haseen/lib/common.sh:548` on `49fffd57` but nothing called it
(`git grep start_logging` finds only its definition), and as written it was
unsafe to call: no file mode (umask-dependent, usually 0644), no rotation, no
dry-run check, and the caller had to choose the path. Only the live
installer keeps a log (`bin/haseen-installer:415`, `/var/log/haseen-installer.log`).

## What it does

1. **`start_logging KIND [ARGS...]`** (`share/haseen/lib/common.sh`) replaces
   the unused helper:
   - The file is `$HASEEN_USER_STATE/logs/KIND-YYYYmmddTHHMMSS.log`
     (local time; `-2`, `-3` for a second run in the same second). It is
     created exclusively (`noclobber`, umask 077) with mode 0600, in a
     directory that is `chmod 700`ed and is never followed when it is a
     symbolic link.
   - A header records the kind, the start time, haseen's version and tree,
     and the command line, redacted.
   - `_log_prune` keeps the newest `HASEEN_LOG_KEEP` (20) logs of the kind,
     ordered by the time in the name and then the suffix. The run's own log
     is never pruned, even when the clock is behind the logs kept.
   - `latest-KIND.log` is a relative symbolic link to the new file.
   - `exec > >(tee >(log_redact >>FILE)) 2>&1`: the terminal gets the output
     unchanged, partial lines (prompts) included; the file gets it through
     `log_redact`.
   - The process that opened the log sets an EXIT trap, `_log_end`. On a
     non-zero exit other than 130 (Ctrl-C), it prints `Error: haseen KIND
     failed (exit N). Its log: FILE` and `Read it with: haseen logs show
     KIND`. Then it closes its output and waits up to 2 s for the tee, so
     the floating terminal's `[failed: exit N]` line comes after the log's
     last line.
   - `HASEEN_LOG_FILE`, `HASEEN_LOG_KIND` and `HASEEN_LOG_OWNER` (the PID)
     are exported. A command started under a logging one (install.sh under
     `haseen update haseen`, the layers, migrations and seeds under
     install.sh) finds the log open and writes into it through the
     inherited pipe. `haseen update all` execs into its second stage, which
     keeps the PID: that stage takes the trap back.
   - Under `--dry-run` it prints `[*] dry run: no log is kept (a real run
     logs to …/KIND-<time>.log)` once for the whole run (`HASEEN_LOG_NOTED`)
     and creates nothing. It is not a `DRYRUN:` line: those stand for steps
     a run would take, and `tests/test-vapt.sh` checks that a refused run
     plans none.
   - `stdout_is_terminal` answers for output that only suits a terminal:
     `haseen update`'s logo, which checked `-t 1`.
2. **Redaction** (`log_redact`, `sed -u`, one line at a time) masks:
   - a URL's `user:password@`;
   - `Authorization:` headers and `"token":`-style fields (the rest of the
     line), and bearer and basic credentials;
   - `NAME_TOKEN=`, `password=`, `secret=`, `api_key=` and `access_key=`
     values;
   - `--password`, `--token`, `--secret` and `--*-key` flag values;
   - the shapes of GitHub (`ghp_`, `github_pat_`), GitLab (`glpat-`), Slack
     (`xox?-`) and `sk-` keys.

   Nothing writes the environment into a log, and the header carries only
   the version, the tree and the command line. sudo's password prompt goes
   to the terminal device, not to stdout, and typed input is never logged.
3. **Callers**:
   - `bin/haseen-update`, every scope, right after its arguments are parsed.
     The second stage of `all` writes on into the first stage's log.
   - `bin/haseen-update-haseen`, except `--check`. Inline under `haseen
     update`, it writes into that run's log.
   - `install.sh`, after the confirmation and the picker. gum draws the
     picker and must see a terminal, so the log starts after it. Also
     `--uninstall-tree`, after its confirmation.
   - `bin/haseen-layer-apply`, once the first layer to run gets past its
     precheck. `layer_run_precheck` (`share/haseen/lib/layers.sh`) runs the
     distro gate and `layer_precheck` alone, its output kept unless it
     refuses. A refusal (the layer's arguments, this machine) or a layer
     that steps aside is no run, and leaves nothing on disk. The first full
     run of the affected tests caught this: `tests/test-vapt.sh`'s "layer
     refusal changes nothing on disk" compares the whole sandbox, folder
     times included. The apply runs the precheck again in its own subshell,
     where VAPT's selection must be set; that one's output is the one shown.
   - `bin/haseen-layer-remove`, after its checks and its confirmation.

   Each saves its command line as `argv` before the parsing loop shifts it
   away.
4. **`haseen logs`** (`bin/haseen-logs`, read-only):
   - `list [KIND]` (the default) prints time, kind, size and path, newest
     first.
   - `show [KIND|NAME]` prints the newest log, or the newest of KIND, or the
     one named. At a terminal it opens in `$PAGER` (`less`); `--no-pager`
     turns that off.
   - `path [KIND|NAME]` prints the path.

   A name must be a log in the logs folder; a path elsewhere is refused.
5. **Docs**: `docs/architecture.md` §2 (the `logs/` folder) and §4 (run
   logs), and the end-user skill's "The update failed" request.

## Rejected options

- **A notification on failure.** The update the notice starts runs in a
  floating terminal that stays open until Enter, and the failure's last
  lines name the log there. A second notification would add something on
  screen for a case the terminal already shows ("No visual clutter").
- **Logging under `/var/log`.** That needs root for every run. The update
  and install run as the user, and the logs are the user's.
- **`script(1)` to keep a terminal on stdout** (pacman's progress bars).
  The file would also catch control sequences and redraws, and redaction
  would have to parse them. Plain output reads better.
- **Redacting the terminal's copy too.** `sed` works one line at a time, so
  a prompt without a newline (`Update now? [Y/n] `) would not show until
  after it was answered. Only the file is redacted.
- **A per-line bash loop as the writer.** Too slow for pacman's output, and
  it has the same partial-line problem.
- **A footer with the exit status.** The tee's redactor writes the file
  asynchronously, so a footer written at exit could land before the last
  lines unless the two were locked together. The failure lines already go
  into the log.
- **Logging `haseen update check` and `haseen update notify`.** They are
  reports and timer runs that change nothing; logging them would push real
  update logs out of the 20 kept.
- **Logging from the start of install.sh.** The picker (gum) needs stdout
  on the terminal.
- **Deleting a refused run's log at exit (status 2).** The folder would
  already exist, with a new time, and an older log might already be pruned.
  Starting after the precheck leaves nothing to undo.
- **Prechecking every layer before the log starts.** A later layer's
  precheck can depend on an earlier one in the same run (VAPT needs `curl`
  and `gpg`, which base installs). Only the first layer to run is checked
  early; the rest run inside the log.
- **One kind each for layer apply and layer remove.** A `layer` kind, with
  the command in each header, is enough for a handful of runs.

## Tests

- `tests/test-run-logs.sh` (new, 115 checks), against a sandbox state dir:
  - a log with mode 0600 in a 0700 folder, named `update-<time>.log`;
  - the `latest-update.log` link;
  - the terminal output unchanged, prompts and stderr included;
  - redaction of the header and the body;
  - a failure naming the log as its last line, and no message on Ctrl-C;
  - a child writing into its parent's log, and an exec keeping it;
  - pruning to 20, oldest first, other kinds and non-log files untouched;
  - the same-second suffix ordered after its second, and the run's own log
    never pruned;
  - a symbolic-linked folder refused with a warning, and the run going on;
  - a dry run noting once and making no file;
  - `haseen layer apply` and `haseen layer remove` (fixture layers, a
    failing one naming its log), a refused apply leaving the state folder
    unchanged and its precheck's output not doubled, a refused or unknown
    remove keeping no log, layers under an install writing into its log,
    and `install.sh --dry-run`;
  - `haseen logs` list, path, show, refusals and `--help`.
- `tests/test-update-all.sh` (+13 checks, 105/105):
  - a dry run keeps no log and says so once across both stages;
  - a real update keeps exactly one log, mode 0600, holding the first
    stage, haseen's inline install and the second stage to `haseen update:
    done`;
  - a refused sudo names the log.
- The affected selection is the whole suite, because `lib/common.sh` is
  GLOBAL (`tools/affected-tests.sh`).
