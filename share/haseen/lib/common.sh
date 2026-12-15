# shellcheck shell=bash
# common.sh — helpers shared by every haseen script. Sourced, never executed.
#
# Adapted from omacachy bin/lib/common.sh (t1nk33r, own code).
#
# The dry-run contract: every state-changing command flows through one of the
# helpers below. In dry-run mode they print the command (and, for file writes,
# the full content) instead of running it. Review enforces "no sudo outside
# run_root / run_cold / write_root_file / append_root_file / install_root_file"
# with one grep, and tests/run.sh enforces "no state change under --dry-run"
# with PATH stubs that fail on any privileged binary. All but run_cold reach
# sudo through _as_root, which skips it for a caller that is root already.
#
# Reads of system state go through sysroot_path so the fixture trees under
# tests/fixtures/<name>/ can stand in for a real machine (HASEEN_SYSROOT).

[[ -n ${HASEEN_COMMON_SH:-} ]] && return 0
HASEEN_COMMON_SH=1

# Every helper tests these by running them (`if $DRY_RUN`), so a value from the
# environment other than true or false would run as a command: DRY_RUN=1 runs
# `1`, which is not found, the test fails, and the helper did the real thing
# (plan 185). The usual spellings are read here, once; anything else stops.
_common_bool() {
    case "${!1:-}" in
    true | 1 | yes | on) printf -v "$1" true ;;
    false | 0 | no | off | "") printf -v "$1" false ;;
    *)
        printf 'Error: %s=%s is neither true nor false\n' "$1" "${!1}" >&2
        exit 1
        ;;
    esac
}
_common_bool DRY_RUN
_common_bool ASSUME_YES

# Where the installed tree lives: share/haseen next to bin/. Works for the repo
# checkout, /usr/local (installer) and /usr (package) alike. As root it is
# always the tree this file was sourced from, whatever HASEEN_PATH says, so a
# root command never sources a library from a tree an inherited variable
# names (plan 101; bin/haseen does the same before it runs a command). A
# command started directly with a hostile HASEEN_PATH has already sourced
# this file from it: only the router, sudo's env_reset and pacman's clean
# hook environment close that, and the pacman hooks start at the router.
if ((EUID == 0)) || [[ -z ${HASEEN_PATH:-} ]]; then
    HASEEN_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fi
export HASEEN_PATH

# Test fixtures set this to a directory that mirrors / . Empty on a real host.
HASEEN_SYSROOT=${HASEEN_SYSROOT:-}

# System-wide state written by layers (applied markers). Root-owned.
HASEEN_STATE_DIR=${HASEEN_STATE_DIR:-/var/lib/haseen}
# Per-user locations. The shell, themes and hooks read these.
HASEEN_USER_CONFIG=${HASEEN_USER_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/haseen}
HASEEN_USER_STATE=${HASEEN_USER_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/haseen}

# sysroot_path /etc/os-release -> the path to READ for that system file.
sysroot_path() { printf '%s%s\n' "$HASEEN_SYSROOT" "$1"; }

# True when we are inspecting a fixture rather than the live machine. Probes
# that need a live kernel/firmware (bootctl, lsblk, sbctl) must skip then.
in_sysroot() { [[ -n $HASEEN_SYSROOT ]]; }

# root_node_stat PATH... — "uid mode type<TAB>path", NUL-terminated, one per
# PATH that exists, in one stat(1) call. The root-only checks below read
# ownership and mode only through it (tests/test-omarchy-guard.sh stands in a
# stat that answers as root would).
root_node_stat() { LC_ALL=C stat --printf '%u %a %F\t%n\0' -- "$@" 2>/dev/null; }

# root_only_record LABEL RECORD — RECORD (root_node_stat's) is owned by root
# and writable by neither its group nor others; prints why not, about LABEL.
root_only_record() {
    local uid mode
    read -r uid mode _ <<<"${2%%$'\t'*}"
    ((uid == 0)) || {
        echo "$1 is owned by uid $uid, not root"
        return 1
    }
    if ((8#$mode & 8#022)); then
        echo "$1 is writable by its group or by others"
        return 1
    fi
}

# root_only_node PATH — PATH (as the inspected system sees it) is owned by
# root and writable by neither its group nor others; prints why not.
root_only_node() {
    local rec
    rec="$(root_node_stat "${HASEEN_SYSROOT%/}$1" | tr -d '\0')" || rec=""
    [[ -n $rec ]] || {
        echo "$1 does not exist"
        return 1
    }
    root_only_record "$1" "$rec"
}

# root_trusted_resolve PATH — resolves PATH one directory entry at a time, as
# namei(1) walks it, following every symbolic link (inside HASEEN_SYSROOT
# when set; `..` after a link is the parent of its target): every directory
# an entry is read from, and what PATH resolves to, must pass root_only_node.
# Prints the resolved path, or why not with status 1. Whoever can write a
# directory on the way decides what the entry in it is: a link kept in one a
# user can write can be pointed elsewhere later, whatever it points at now.
root_trusted_resolve() {
    local path="$1" rest comp cur="" target hops=0
    [[ $path == /* ]] || {
        echo "$path is not an absolute path"
        return 1
    }
    rest="$path"
    while [[ -n $rest ]]; do
        rest="${rest#/}"
        comp="${rest%%/*}"
        if [[ $rest == */* ]]; then rest="${rest#*/}"; else rest=""; fi
        case "$comp" in
        "" | .) continue ;;
        ..)
            cur="${cur%/*}"
            continue
            ;;
        esac
        root_only_node "${cur:-/}" || return 1
        if [[ -L ${HASEEN_SYSROOT%/}$cur/$comp ]]; then
            ((++hops <= 40)) || {
                echo "$path: too many levels of symbolic links"
                return 1
            }
            target="$(readlink -- "${HASEEN_SYSROOT%/}$cur/$comp")"
            [[ $target == /* ]] && cur=""
            rest="$target${rest:+/$rest}"
            continue
        fi
        cur="$cur/$comp"
    done
    root_only_node "${cur:-/}" || return 1
    printf '%s\n' "${cur:-/}"
}

# root_trusted_exec PATH... — every PATH resolves (root_trusted_resolve) to a
# regular file only root can change. A pacman hook runs its Exec as root, so
# an Exec a user could replace, or point somewhere else, is root for that
# user: a haseen run from a checkout fails at the checkout's first directory.
# Prints why not, with the path as the inspected system sees it.
root_trusted_exec() {
    local path real
    for path in "$@"; do
        real="$(root_trusted_resolve "$path")" || {
            printf '%s\n' "$real"
            return 1
        }
        [[ -f ${HASEEN_SYSROOT%/}$real ]] || {
            echo "$real is not a regular file"
            return 1
        }
    done
}

# root_trusted_dir DIR... — every DIR resolves to a directory only root can
# change, and so does every entry directly in it (a link is resolved the same
# way): a file root sources from it can be neither replaced nor edited by
# anyone else. Prints why not.
root_trusted_dir() {
    local dir real top="${HASEEN_SYSROOT%/}" rec name why dir_nodes=()
    for dir in "$@"; do
        real="$(root_trusted_resolve "$dir")" || {
            printf '%s\n' "$real"
            return 1
        }
        [[ -d $top$real ]] || {
            echo "$real is not a directory"
            return 1
        }
        mapfile -d '' dir_nodes < <(find "$top$real" -mindepth 1 -maxdepth 1 -print0)
        ((${#dir_nodes[@]})) || continue
        while IFS= read -r -d '' rec; do
            name="${rec#*$'\t'}"
            name="${name#"$top"}"
            if [[ ${rec%%$'\t'*} == *' symbolic link' ]]; then
                why="$(root_trusted_resolve "$name")" || {
                    printf '%s\n' "$why"
                    return 1
                }
            else
                root_only_record "$name" "$rec" || return 1
            fi
        done < <(root_node_stat "${dir_nodes[@]}")
    done
}

# root_trusted_haseen ROUTER ROUTE [DIR...] — what a pacman hook whose Exec is
# ROUTER (a haseen bin/haseen) with ROUTE's words runs as root is root's
# alone, checked along the router's own resolution (bin/haseen:14-19) so the
# check and what runs are the same files: the router; the command it
# executes, haseen-ROUTE next to the router's readlink -f; the tree it sets as
# HASEEN_PATH, ../share/haseen from there, with every entry in it; and each
# DIR of that tree the command sources from (lib holds common.sh and the
# libraries), with every entry in it. Prints why not.
root_trusted_haseen() {
    local router="$1" route="$2" real bin dir
    shift 2
    real="$(root_trusted_resolve "$router")" || {
        printf '%s\n' "$real"
        return 1
    }
    [[ -f ${HASEEN_SYSROOT%/}$real ]] || {
        echo "$real is not a regular file"
        return 1
    }
    bin="${real%/*}"
    root_trusted_exec "$bin/haseen-$route" || return 1
    root_trusted_dir "$bin/../share/haseen" || return 1
    for dir in "$@"; do
        root_trusted_dir "$bin/../share/haseen/$dir" || return 1
    done
}

run() {
    if $DRY_RUN; then
        echo "DRYRUN: $*"
    else
        "$@"
    fi
}

# _as_root CMD... — run CMD as root: directly when this is root already,
# through sudo otherwise. A root caller gains nothing from sudo, and sudo
# borrows its controlling terminal: it saves the terminal's modes, runs CMD
# on a pty and restores them when it exits. `haseen installer` runs as root
# on tty1 with the base system installing in the background, so each of
# those sudos rewrote the terminal under the prompt in front: the last one
# left gum's raw mode cooked, and Enter stopped answering (luna, 2026-12-11;
# reproduced in the lab, plan 264). A root caller keeps its own environment
# and umask, which sudo would have reset (env_reset, a 022 floor); the
# helpers set modes themselves where they matter.
_as_root() {
    if ((EUID == 0)); then
        "$@"
    else
        sudo "$@"
    fi
}

run_root() {
    if $DRY_RUN; then
        echo "DRYRUN: sudo $*"
    else
        _as_root "$@"
    fi
}

# run_polkit CMD... — run CMD as root through polkit (pkexec), for a command
# started from the desktop, where no terminal exists for sudo to ask in.
run_polkit() {
    if $DRY_RUN; then
        echo "DRYRUN: pkexec $*"
    else
        pkexec "$@"
    fi
}

# run_cold CMD... — run CMD, which runs code haseen did not write (an AUR
# helper building PKGBUILDs), without the sudo authorization an earlier step
# cached. The timestamp is dropped before CMD and again after it, and CMD finds
# a `sudo` first on PATH that adds -N (--no-update): every sudo it runs, its
# own or a PKGBUILD's, asks and caches nothing, so no build inherits the
# password the update asked for. A sudo without -N (older, or another
# implementation), or a temporary directory where the wrapper cannot be made
# or run (full, read-only, mounted noexec), gets the dropped timestamp only,
# with a warning. Adapted from Omarchy bin/omarchy-update and
# default/omarchy/sudo-no-update/sudo (MIT, Copyright (c) David Heinemeier
# Hansson), plan 103.
#
# CMD runs in a subshell whose EXIT trap removes the wrapper and drops the
# timestamp, however it ends (plan 111): a Ctrl+C, a closed terminal or a
# SIGTERM, to the whole job or to this shell alone, still runs both once CMD
# has stopped, and the caller's own traps are untouched.
run_cold() {
    if $DRY_RUN; then
        echo "DRYRUN: sudo -k"
        echo "DRYRUN: $* (each sudo it runs is sudo -N: it asks, and caches nothing)"
        echo "DRYRUN: sudo -k"
        return 0
    fi
    local real help tmp
    real="$(command -v sudo)" || die "run_cold: no sudo on PATH"
    # The wrapper's directory goes first on PATH, so it must be absolute and
    # free of ':': a relative entry would be looked up from whatever directory
    # CMD is in (a PKGBUILD's), and a ':' would split it into two entries.
    tmp="${TMPDIR:-/tmp}"
    if [[ $tmp != /* ]]; then
        tmp="$(realpath -e -- "$tmp" 2>/dev/null)" || tmp=/tmp
    fi
    [[ $tmp != *:* ]] || tmp=/tmp
    sudo -k
    # sudo -h prints its usage lines; -N is in their option brackets when this
    # sudo has it (the long-option list does not always name it).
    help="$(LC_ALL=C "$real" -h 2>&1)" || true
    (
        dir="" status=0 why=""
        # shellcheck disable=SC2317  # run by the EXIT trap
        cold_end() {
            [[ -z $dir ]] || rm -rf -- "$dir"
            dir=""
            sudo -k || true
        }
        trap cold_end EXIT
        trap 'exit 130' INT
        trap 'exit 143' TERM
        trap 'exit 129' HUP
        if ! grep -Eq '^usage: sudo .*\[[^]]*N[^]]*\]' <<<"$help"; then
            why="this sudo has no -N (--no-update)"
        elif ! dir="$(mktemp -d "$tmp/haseen-sudo.XXXXXX")"; then
            dir=""
            why="no directory for the wrapper could be made in $tmp"
        elif ! _cold_sudo_wrapper "$dir/sudo" "$real"; then
            why="the wrapper could not be written in $tmp"
        elif ! "$dir/sudo" --haseen-probe 2>/dev/null; then
            why="$tmp cannot run programs"
        fi
        if [[ -n $why ]]; then
            [[ -z $dir ]] || rm -rf -- "$dir"
            dir=""
            warn "$why: $1 runs with the cached authorization dropped, but a password it asks for is cached again"
            "$@" || status=$?
        else
            PATH="$dir:$PATH" "$@" || status=$?
        fi
        exit "$status"
    )
}

# _cold_sudo_wrapper FILE REAL — write run_cold's sudo, which execs REAL with
# -N. The timestamp and informational modes stand alone: -N beside them is an
# error. --haseen-probe only asks whether the wrapper runs at all; an argument,
# so nothing a command inherits can trigger it.
_cold_sudo_wrapper() {
    local q="'${2//\'/\'\\\'\'}'"
    cat >"$1" <<EOF || return 1
#!/bin/sh
if [ \$# -eq 1 ]; then
    case \$1 in
    --haseen-probe) exit 0 ;;
    -k | --reset-timestamp | -K | --remove-timestamp | -h | --help | -V | --version) exec $q "\$1" ;;
    esac
fi
exec $q -N "\$@"
EOF
    chmod 0755 "$1"
}

# write_root_file DEST [MODE] — write stdin as privileged file DEST. Parent
# directories that are missing are created 0755; one that exists keeps its
# mode (install -d would chmod it: /etc/sudoers.d is 0750, plan 185).
# Dry-run prints the content indented so the plan shows exactly what would
# land.
#
# The new content is never readable under a wider mode than MODE (plan 296):
# before tee writes, a root shell under umask 077 (whatever umask the caller
# or sudo's policy would give) creates a missing DEST empty and 0600, or sets
# one that exists to MODE; root sees it even in a directory this user cannot
# list (/etc/sudoers.d). tee then writes into that file, which keeps its
# mode, and DEST gets MODE. A sudoers drop-in (0440) or a 0600 record was
# briefly 0644 before. The shell reads no stdin: the content is tee's.
write_root_file() {
    local dest="$1" mode="${2:-0644}"
    if $DRY_RUN; then
        echo "DRYRUN: write $dest (mode $mode):"
        sed 's/^/    | /'
    else
        [[ -d $(dirname "$dest") ]] || _as_root install -d -m 0755 "$(dirname "$dest")"
        # shellcheck disable=SC2016  # expanded by the root shell
        _as_root sh -c 'umask 077 && if [ -e "$1" ]; then chmod "$2" "$1"; else : >"$1"; fi' sh "$dest" "$mode" </dev/null
        _as_root tee "$dest" >/dev/null
        _as_root chmod "$mode" "$dest"
    fi
}

# append_root_file DEST — append stdin to privileged file DEST; an existing
# file keeps its mode. sudo keeps the caller's umask, so a DEST that does not
# exist yet is created under umask 022 (0644): a plain `tee -a` under umask
# 077 would leave a root config file only root can read. A DEST this user
# cannot see takes that path too, which still appends.
append_root_file() {
    local dest="$1"
    if $DRY_RUN; then
        echo "DRYRUN: append to $dest:"
        sed 's/^/    | /'
    elif [[ -e $dest ]]; then
        _as_root tee -a "$dest" >/dev/null
    else
        # shellcheck disable=SC2016  # $1 expands in the root shell
        _as_root sh -c 'umask 022 && exec tee -a -- "$1" >/dev/null' sh "$dest"
    fi
}

# install_root_file SRC DEST [MODE] — copy a file shipped in the tree.
install_root_file() {
    local src="$1" dest="$2" mode="${3:-0644}"
    if $DRY_RUN; then
        echo "DRYRUN: sudo install -Dm$mode $src $dest"
    else
        _as_root install -Dm"$mode" "$src" "$dest"
    fi
}

# write_user_file DEST — write stdin as unprivileged file DEST.
write_user_file() {
    local dest="$1"
    if $DRY_RUN; then
        echo "DRYRUN: write $dest:"
        sed 's/^/    | /'
    else
        mkdir -p "$(dirname "$dest")"
        cat >"$dest"
    fi
}

# replace_user_file DEST — write stdin over unprivileged file DEST atomically:
# a temporary file beside it, then a rename, so an application reading DEST
# (an editor's state file) never sees it half written. A DEST that is a link
# (a stowed or yadm-managed dotfile) stays one: the file it points to is
# replaced. That file keeps its mode; a new one gets the umask's, as a plain
# write would, not mktemp's 0600.
replace_user_file() {
    local dest tmp
    if $DRY_RUN; then
        echo "DRYRUN: write $1:"
        sed 's/^/    | /'
        return 0
    fi
    dest="$(readlink -m -- "$1")"
    mkdir -p "$(dirname "$dest")"
    tmp="$(mktemp "$dest.XXXXXX")" || return 1
    if [[ -e $dest ]]; then
        chmod --reference="$dest" "$tmp"
    else
        chmod "$(printf '%04o' $((0666 & ~$(umask))))" "$tmp"
    fi
    if ! cat >"$tmp" || ! mv -fT -- "$tmp" "$dest"; then
        rm -f -- "$tmp"
        return 1
    fi
}

# append_user_file DEST — append stdin to unprivileged file DEST, creating it
# and its parents if needed. The caller decides whether appending is right:
# this helper never looks at what is already there.
append_user_file() {
    local dest="$1"
    if $DRY_RUN; then
        echo "DRYRUN: append to $dest:"
        sed 's/^/    | /'
    else
        mkdir -p "$(dirname "$dest")"
        cat >>"$dest"
    fi
}

# seed_user_file SRC DEST — copy SRC to DEST only if DEST does not exist.
# User files are seeded once and then belong to the user; re-runs never
# overwrite them. A dangling link counts as existing: it is the user's (a
# dotfiles checkout not cloned yet), and following it would create its target.
seed_user_file() {
    local src="$1" dest="$2"
    [[ -e $dest || -L $dest ]] && return 0
    if $DRY_RUN; then
        echo "DRYRUN: seed $dest from $src"
    else
        mkdir -p "$(dirname "$dest")"
        cp -- "$src" "$dest"
    fi
}

have() { command -v "$1" &>/dev/null; }

info() { printf '[*] %s\n' "$*"; }
warn() { printf 'Warning: %s\n' "$*" >&2; }
die() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

require_not_root() {
    [[ $EUID -eq 0 ]] || return 0
    die "do not run this as root: it works on \$HOME and calls sudo itself where needed."
}

require_cmds() {
    local missing=() c
    for c in "$@"; do
        have "$c" || missing+=("$c")
    done
    ((${#missing[@]} == 0)) || die "missing required command(s): ${missing[*]}"
}

# confirm PROMPT — true unless the user declines. Auto-true under ASSUME_YES
# or DRY_RUN so a plan can always be printed unattended.
confirm() {
    local reply
    { $ASSUME_YES || $DRY_RUN; } && return 0
    read -r -p "$1 [y/N] " reply
    [[ $reply =~ ^[Yy]$ ]]
}

# confirm_typed PROMPT WORD — for irreversible steps (firmware key enrollment):
# the user must type WORD exactly. --yes does NOT bypass this; only dry-run does.
confirm_typed() {
    local prompt="$1" word="$2" reply
    $DRY_RUN && return 0
    read -r -p "$prompt Type '$word' to continue: " reply
    [[ $reply == "$word" ]]
}
# sudo_keep_warm — ask for sudo's password now, once, and keep its timestamp
# fresh while this process runs (plan 183): a long download between two root
# steps of `haseen update` must not stop to ask again halfway. The loop ends
# with this process (an exec keeps the PID, so it carries over to the tree
# the update just installed) or as soon as sudo answers no: run_cold drops the
# timestamp before the AUR builds, and they get no warm sudo. Adapted from
# Omarchy bin/omarchy-update's authorize_update (MIT, Copyright (c) David
# Heinemeier Hansson). HASEEN_SUDO_WARM_INTERVAL (seconds, 60) is for tests.
sudo_keep_warm() {
    if $DRY_RUN; then
        echo "DRYRUN: sudo true (kept warm while the update runs)"
        return 0
    fi
    sudo true || return 1
    local owner=$$ interval=${HASEEN_SUDO_WARM_INTERVAL:-60}
    [[ $interval =~ ^[1-9][0-9]*$ ]] || interval=60
    (
        # The sleep is waited on, not run in the foreground, so a stop ends
        # it at once instead of leaving it to run out.
        nap=""
        trap - EXIT ERR
        trap '[[ -z $nap ]] || kill "$nap" 2>/dev/null; exit 0' TERM
        while :; do
            sleep "$interval" &
            nap=$!
            wait "$nap"
            nap=""
            kill -0 "$owner" 2>/dev/null || exit 0
            sudo -n true 2>/dev/null || exit 0
        done
    ) </dev/null >/dev/null 2>&1 &
    HASEEN_SUDO_WARM_PID=$!
    export HASEEN_SUDO_WARM_PID
}

# sudo_keep_warm_stop — end sudo_keep_warm's loop, also one an exec'd
# predecessor of this process started.
sudo_keep_warm_stop() {
    [[ -n ${HASEEN_SUDO_WARM_PID:-} ]] || return 0
    kill "$HASEEN_SUDO_WARM_PID" 2>/dev/null || true
    HASEEN_SUDO_WARM_PID=""
}

# --- run logs (plan 297) ---------------------------------------------------------
#
# start_logging KIND [ARGS...] — keep this run's output in a file of its own as
# well as on the terminal: $HASEEN_USER_STATE/logs/KIND-YYYYmmddTHHMMSS.log
# (local time; a second run in the same second gets -2), mode 0600 in a 0700
# directory, the newest HASEEN_LOG_KEEP of each KIND kept, and
# logs/latest-KIND.log pointing at it. KIND is one lowercase word (update,
# install, layer); ARGS, the command's own, go into the file's header. The
# terminal gets the output as it was; the file gets it through log_redact.
#
# A command that another one started while it logs (install.sh under `haseen
# update haseen`, the layers under install.sh) writes into that log: its output
# already reaches the tee. The process that opened the log ends it, also after
# an exec, which keeps the PID (`haseen update`'s second stage): on a failure
# it names the file, then it lets the tee finish, so the floating terminal's
# "[failed]" line comes last. It sets the EXIT trap; a caller that needs one of
# its own must chain _log_end.
#
# A dry run keeps no log and prints one note for the whole run. A log that
# cannot be opened is a warning: logging never stops the command.
HASEEN_LOG_KEEP=20

log_dir() { printf '%s/logs\n' "$HASEEN_USER_STATE"; }

# log_redact — stdin to stdout, line by line and unbuffered, with what looks
# like a credential masked: a URL's user:password@, Authorization headers and
# bearer tokens, NAME_TOKEN=/password=/secret=/api_key= values, "token":
# fields, --password/--token/--*-key flag values, and the shapes of GitHub,
# GitLab, Slack and sk- API keys. Nothing haseen prints should carry one;
# this is for the output of the tools it runs.
log_redact() {
    LC_ALL=C sed -u -E \
        -e 's#([A-Za-z][A-Za-z0-9+.-]*://)[^/@[:space:]]+@#\1***@#g' \
        -e 's/(^|[^A-Za-z0-9_-])(["'"'"']?(authorization|proxy-authorization|token|password|passwd|secret|api[_-]?key|access[_-]?key|private[_-]?key)["'"'"']?[[:space:]]*:[[:space:]]*)[^[:space:]].*$/\1\2***/Ig' \
        -e 's/(^|[^A-Za-z0-9_])([A-Za-z0-9_]*(token|password|passwd|secret|api_?key|access_?key)=)[^[:space:]&]+/\1\2***/Ig' \
        -e 's/(^|[^A-Za-z0-9_])(bearer|basic)[[:space:]]+[A-Za-z0-9._~+\/=-]{8,}/\1\2 ***/Ig' \
        -e 's/(--[A-Za-z0-9-]*(token|password|passwd|secret|key))([= ])[^-[:space:]][^[:space:]]*/\1\3***/Ig' \
        -e 's/(gh[pousr]_|github_pat_|glpat-|xox[abprs]-|sk-)[A-Za-z0-9_-]{16,}/\1***/g'
}

start_logging() {
    local kind="$1" dir file stamp n=1 head
    shift
    [[ $kind =~ ^[a-z]+$ ]] || die "start_logging: not a log kind: '$kind'"
    dir="$(log_dir)"
    if $DRY_RUN; then
        if [[ -z ${HASEEN_LOG_NOTED:-} && -z ${HASEEN_LOG_FILE:-} ]]; then
            # Not a DRYRUN: line, which stands for a step a run would take.
            info "dry run: no log is kept (a real run logs to $dir/$kind-<time>.log)"
            export HASEEN_LOG_NOTED=1
        fi
        return 0
    fi
    if [[ -n ${HASEEN_LOG_FILE:-} && -f $HASEEN_LOG_FILE ]]; then
        # Its output goes to that log already. The opener, after an exec,
        # takes back the trap the exec dropped.
        if [[ ${HASEEN_LOG_OWNER:-} == "$$" ]]; then
            trap '_log_end $?' EXIT
        fi
        return 0
    fi
    if [[ -L $dir ]] || ! (umask 077 && mkdir -p -- "$dir") 2>/dev/null || ! chmod 700 -- "$dir" 2>/dev/null; then
        warn "this run keeps no log: $dir cannot be used"
        return 0
    fi
    stamp="$(date +%Y%m%dT%H%M%S)"
    file="$dir/$kind-$stamp.log"
    # noclobber makes the create exclusive: an existing name, or a link left
    # in its place, is never written through.
    while ! (set -o noclobber && umask 077 && : >"$file") 2>/dev/null; do
        if ((++n > 50)); then
            warn "this run keeps no log: $dir/$kind-$stamp.log is taken"
            return 0
        fi
        file="$dir/$kind-$stamp-$n.log"
    done
    chmod 600 -- "$file"
    head="${0##*/}"
    (($# == 0)) || head+="$(printf ' %q' "$@")"
    {
        printf '# haseen %s log, started %s\n' "$kind" "$(date -Iseconds)"
        printf '# haseen %s from %s\n' "$(cat "$HASEEN_PATH/VERSION" 2>/dev/null || echo unknown)" "$HASEEN_PATH"
        printf '# command: %s\n' "$head"
    } | log_redact >>"$file"
    _log_prune "$dir" "$kind" "${file##*/}"
    ln -sfn -- "${file##*/}" "$dir/latest-$kind.log" 2>/dev/null ||
        warn "logs/latest-$kind.log could not be pointed at this run's log"
    # Decided before the redirect, for output that only suits a terminal (the
    # update's logo): from here stdout is the tee's pipe.
    if [[ -t 1 ]]; then
        export HASEEN_LOG_TERMINAL=1
    fi
    export HASEEN_LOG_FILE="$file" HASEEN_LOG_KIND="$kind" HASEEN_LOG_OWNER=$$
    exec > >(tee >(log_redact >>"$file")) 2>&1
    HASEEN_LOG_TEE=$!
    export HASEEN_LOG_TEE
    trap '_log_end $?' EXIT
    info "log: $file"
}

# stdout_is_terminal — stdout is a terminal, or the tee of a run log that
# writes to one.
stdout_is_terminal() { [[ -t 1 || ${HASEEN_LOG_TERMINAL:-} == 1 ]]; }

# _log_prune DIR KIND KEEP — remove all but the newest HASEEN_LOG_KEEP logs of
# KIND, by the time in their names (a sequence suffix after it). KEEP, this
# run's own, always stays: with a clock behind the logs kept, it would sort
# oldest.
_log_prune() {
    local dir="$1" kind="$2" own="$3" f name seq runs=() drop
    for f in "$dir/$kind"-*.log; do
        name="${f##*/}"
        [[ $name != "$own" ]] || continue
        [[ -f $f && ! -L $f && $name =~ ^$kind-([0-9]{8}T[0-9]{6})(-([0-9]+))?\.log$ ]] || continue
        seq="${BASH_REMATCH[3]:-1}"
        runs+=("$(printf '%s %04d %s' "${BASH_REMATCH[1]}" "$((10#$seq))" "$name")")
    done
    ((${#runs[@]} >= HASEEN_LOG_KEEP)) || return 0
    while read -r _ _ drop; do
        rm -f -- "${dir:?}/$drop"
    done < <(printf '%s\n' "${runs[@]}" | LC_ALL=C sort | head -n "$((${#runs[@]} - HASEEN_LOG_KEEP + 1))")
}

# _log_end STATUS — the EXIT trap of the process that opened the log.
_log_end() {
    local rc="$1" pid=${HASEEN_LOG_TEE:-} i
    trap - EXIT
    if ((rc != 0 && rc != 130)); then
        printf 'Error: haseen %s failed (exit %s). Its log: %s\n' "${HASEEN_LOG_KIND:-run}" "$rc" "$HASEEN_LOG_FILE" >&2
        printf '       Read it with: haseen logs show %s\n' "${HASEEN_LOG_KIND:-}" >&2
    fi
    # The tee ends once nothing writes to its pipe; wait for it (2 s at most:
    # a child that kept the pipe open must not hold the exit).
    exec >&- 2>&-
    [[ $pid =~ ^[0-9]+$ ]] || return 0
    for ((i = 0; i < 40; i++)); do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.05
    done
}

# parse_common_flags "$@" — consumes --dry-run/--yes/-h and leaves the rest in
# the REST array. Callers print their own usage for -h via a usage() function.
parse_common_flags() {
    REST=()
    local arg
    for arg in "$@"; do
        case "$arg" in
        --dry-run) DRY_RUN=true ;;
        --yes | -y) ASSUME_YES=true ;;
        -h | --help)
            if declare -F usage >/dev/null; then usage; else echo "Usage: $(basename "$0") [--dry-run] [--yes]"; fi
            exit 0
            ;;
        *) REST+=("$arg") ;;
        esac
    done
}
