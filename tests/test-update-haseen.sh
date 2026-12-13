# shellcheck shell=bash
# haseen:covers bin/haseen-update-haseen share/haseen/lib/install-stamp.sh
# haseen:covers share/haseen/lib/self-update.sh
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# `haseen update haseen` (plan 134): pull the checkout, run its install.sh,
# reload Hyprland and the shell. A real bare repository stands in for origin,
# so fetch, fast-forward and the commit comparison are the real thing; only
# the installer, hyprctl and systemctl are stubs. The sandbox stubs git, so
# everything here runs with the real one back on PATH.

sandbox update-haseen
LOG="$SANDBOX/calls.log"
: >"$LOG"
export LOG
# The harness stubs git itself, and Hyprland's and systemd's own binaries
# exist on a real machine: these two stubs go in a directory of their own,
# ahead of /usr/bin, while the real git comes from /usr/bin.
mkdir -p "$SANDBOX/tools-stubs" "$SANDBOX/stubs"
printf '%s\n' '#!/bin/sh' 'echo "hyprctl $*" >>"$LOG"' >"$SANDBOX/tools-stubs/hyprctl"
# SYSTEMCTL_NO_MANAGER makes daemon-reload fail, as it does when no user
# manager answers (ssh without XDG_RUNTIME_DIR); SYSTEMCTL_SHELL_STOPPED makes
# is-active report the shell stopped.
printf '%s\n' '#!/bin/sh' 'echo "systemctl $*" >>"$LOG"' \
    '[ "$2" = daemon-reload ] && [ -n "${SYSTEMCTL_NO_MANAGER:-}" ] && exit 1' \
    '[ "$2" = is-active ] && [ -n "${SYSTEMCTL_SHELL_STOPPED:-}" ] && exit 3' \
    '[ "$1" = list-units ] && [ -n "${SYSTEMCTL_PROMPT_WAITING:-}" ] && echo "polkit-agent-helper@7-1-2_3-$(id -u).service loaded active running polkit"' \
    'exit 0' >"$SANDBOX/tools-stubs/systemctl"
chmod 755 "$SANDBOX/tools-stubs"/*
REAL_PATH="$SANDBOX/tools-stubs:$REPO/bin:/usr/bin:/bin"
g() { env PATH="$REAL_PATH" git "$@"; }

# seed → a bare origin → two clones: the one that gets updated, and a second
# machine that pushes the new commit.
seed="$SANDBOX/seed" origin="$SANDBOX/origin.git" work="$SANDBOX/work" other="$SANDBOX/other"
prefix="$SANDBOX/prefix"
g init -q -b main "$seed"
g -C "$seed" config user.email t@example.invalid
g -C "$seed" config user.name Test
mkdir -p "$seed/share/haseen"
printf '0.2.0-dev\n' >"$seed/share/haseen/VERSION"
cat >"$seed/install.sh" <<'SH'
#!/usr/bin/env bash
echo "install: $*"
SH
chmod 755 "$seed/install.sh"
g -C "$seed" add -A
g -C "$seed" commit -qm one
g clone -q --bare "$seed" "$origin"
g clone -q "$origin" "$work"
g clone -q "$origin" "$other"
for d in "$work" "$other"; do
    g -C "$d" config user.email t@example.invalid
    g -C "$d" config user.name Test
done

# hx ARGS... — the command under test, with the checkout and prefix it needs.
# HASEEN_INLINE=1 is the documented test hook: without it the command, started
# without a terminal, would open a floating one for sudo's prompt (and there
# is no compositor here to open it in).
hx() { env PATH="$REAL_PATH" HASEEN_INLINE=1 haseen update haseen --source "$work" --prefix "$prefix" "$@"; }

# --- a checkout that is behind -------------------------------------------------
printf '0.3.0-dev\n' >"$other/share/haseen/VERSION"
g -C "$other" commit -qam two
g -C "$other" push -q origin main
commit="$(g -C "$other" rev-parse --short HEAD)"

capture hx --check
assert_status "--check reports" 0 "$STATUS"
assert_contains "--check names the checkout" "$OUTPUT" "source     $work"
assert_contains "--check counts what would be pulled" "$OUTPUT" "origin/main, 1 commit(s) to pull"
assert_contains "--check names the commit the checkout has" "$OUTPUT" "checkout   $(g -C "$work" rev-parse --short HEAD) (0.2.0-dev)"
assert_contains "--check says when nothing is installed yet" "$OUTPUT" "installed  unknown: no install stamp under $prefix"
assert_contains "--check says an update is available" "$OUTPUT" "update     available: 1 commit(s) to pull"
assert_eq "--check changes nothing" "" "$(cat "$LOG")"
assert_eq "--check does not merge" "0.2.0-dev" "$(cat "$work/share/haseen/VERSION")"

capture hx --dry-run
assert_status "--dry-run reports a plan" 0 "$STATUS"
assert_contains "--dry-run prints the fast-forward" "$OUTPUT" "DRYRUN: git -C $work merge --ff-only --quiet origin/main"
assert_contains "--dry-run prints the install" "$OUTPUT" "DRYRUN: (cd $work && ./install.sh --yes --prefix $prefix)"
assert_contains "--dry-run prints the Hyprland reload" "$OUTPUT" "DRYRUN: hyprctl reload"
assert_contains "--dry-run prints the unit reload" "$OUTPUT" "DRYRUN: systemctl --user daemon-reload"
assert_not_contains "--dry-run reloads no units" "$(cat "$LOG")" "daemon-reload"
assert_not_contains "--dry-run installs nothing" "$OUTPUT" "install: --yes"
assert_eq "--dry-run leaves the checkout where it was" "0.2.0-dev" "$(cat "$work/share/haseen/VERSION")"

# --- the update ---------------------------------------------------------------
capture hx
assert_status "the update runs" 0 "$STATUS"
assert_contains "the checkout is fast-forwarded" "$OUTPUT" "pulling 1 commit(s) into $work"
assert_contains "the tree is installed through install.sh" "$OUTPUT" "install: --yes --prefix $prefix"
assert_contains "Hyprland is reloaded" "$(cat "$LOG")" "hyprctl reload"
assert_contains "the shell is restarted" "$(cat "$LOG")" "systemctl --user restart haseen-shell.service"
# install.sh rewrote the units: the manager reads them again first, or the
# restart runs the old haseen-shell.service (plan 142).
assert_eq "the units are read again, then the shell restarts" \
    "systemctl --user daemon-reload|systemctl --user restart haseen-shell.service" \
    "$(grep -E 'daemon-reload|restart haseen-shell' "$LOG" | paste -sd'|')"
assert_contains "the update says what it did" "$OUTPUT" "haseen-shell.service restarted"

# A password prompt waiting (plan 290): the shell is its polkit agent, and a
# restart would count it as a failed password, so the update leaves the
# shell running and says why.
reload_desktop() {
    capture env PATH="$REAL_PATH" "$@" bash -c 'source "$HASEEN_PATH/lib/common.sh"; source "$HASEEN_PATH/lib/install-stamp.sh"; source "$HASEEN_PATH/lib/self-update.sh"; self_update_reload_desktop'
}
: >"$LOG"
reload_desktop SYSTEMCTL_PROMPT_WAITING=1
assert_status "a prompt waiting does not fail the reload" 0 "$STATUS"
assert_contains "it says a prompt waits" "$OUTPUT" "1 password prompt(s) are waiting"
assert_contains "and what to do" "$OUTPUT" "haseen shell restart"
assert_not_contains "the shell is not restarted" "$(cat "$LOG")" "restart haseen-shell.service"
assert_contains "Hyprland still reloads" "$(cat "$LOG")" "hyprctl reload"
: >"$LOG"
reload_desktop
assert_contains "with none waiting, the shell restarts" "$(cat "$LOG")" "systemctl --user restart haseen-shell.service"
assert_eq "the checkout is at the new commit" "$commit" "$(g -C "$work" rev-parse --short HEAD)"
assert_eq "and at the new version" "0.3.0-dev" "$(cat "$work/share/haseen/VERSION")"

# --- an installed commit is not installed again -------------------------------
mkdir -p "$prefix/share/haseen"
printf 'prefix=%s\ncommit=%s\nversion=0.3.0-dev\ndate=2026-10-26T00:00:00+03:00\n' "$prefix" "$commit" \
    >"$prefix/share/haseen/.installed"
: >"$LOG"
capture hx
assert_status "a current install exits cleanly" 0 "$STATUS"
assert_contains "it says the commit is already installed" "$OUTPUT" "haseen 0.3.0-dev ($commit) is already installed under $prefix"
assert_not_contains "and installs nothing" "$OUTPUT" "install: --yes"
assert_eq "and reloads nothing" "" "$(cat "$LOG")"

capture hx --check
assert_contains "--check calls it up to date" "$OUTPUT" "update     none: the installed tree is this commit"

# A --tree-only install of the commit is its tree, not its layers or
# migrations (plan 186): a full update still runs the installer, and only
# another --tree-only run takes it as current.
printf 'prefix=%s\ncommit=%s\nversion=0.3.0-dev\nscope=tree\ndate=2026-10-26T00:00:00+03:00\n' "$prefix" "$commit" \
    >"$prefix/share/haseen/.installed"
: >"$LOG"
capture hx --no-reload
assert_status "a full update over a tree-only install runs" 0 "$STATUS"
assert_contains "and runs the installer" "$OUTPUT" "install: --yes --prefix $prefix"
capture hx --tree-only --no-reload
assert_contains "another --tree-only run takes it as current" "$OUTPUT" "is already installed under $prefix"
assert_not_contains "and installs nothing" "$OUTPUT" "install: --yes"
capture hx --check
assert_contains "--check says the layers wait" "$OUTPUT" "update     layers and migrations: this commit is installed tree-only"
printf 'prefix=%s\ncommit=%s\nversion=0.3.0-dev\nscope=full\ndate=2026-10-26T00:00:00+03:00\n' "$prefix" "$commit" \
    >"$prefix/share/haseen/.installed"
capture hx --no-reload
assert_contains "a full install of the commit is current" "$OUTPUT" "is already installed under $prefix"

capture hx --force
assert_status "--force reinstalls" 0 "$STATUS"
assert_contains "--force runs the installer again" "$OUTPUT" "install: --yes --prefix $prefix"
assert_contains "--force reloads too" "$(cat "$LOG")" "hyprctl reload"

: >"$LOG"
capture env SYSTEMCTL_NO_MANAGER=1 PATH="$REAL_PATH" HASEEN_INLINE=1 haseen update haseen --source "$work" --prefix "$prefix" --force
assert_status "a user manager that does not answer is not a failure" 0 "$STATUS"
assert_contains "it says the units wait for the next login" "$OUTPUT" "systemctl --user daemon-reload failed; the units are read again at the next login"
assert_contains "and goes on to the shell" "$(cat "$LOG")" "systemctl --user restart haseen-shell.service"

# A stopped shell is not restarted, but its unit and the others are read
# again all the same: its next start must run the new unit (plan 142).
: >"$LOG"
capture env SYSTEMCTL_SHELL_STOPPED=1 PATH="$REAL_PATH" HASEEN_INLINE=1 haseen update haseen --source "$work" --prefix "$prefix" --force
assert_status "an update with the shell stopped runs" 0 "$STATUS"
assert_contains "the units are read again with the shell stopped" "$(cat "$LOG")" "systemctl --user daemon-reload"
assert_not_contains "a stopped shell is not restarted" "$(cat "$LOG")" "restart haseen-shell.service"
assert_contains "and the update says it is not running" "$OUTPUT" "haseen-shell.service is not running"

# --- the flags ----------------------------------------------------------------
: >"$LOG"
capture hx --force --tree-only --no-reload
assert_status "--tree-only --no-reload runs" 0 "$STATUS"
assert_contains "--tree-only is passed on" "$OUTPUT" "install: --yes --prefix $prefix --tree-only"
assert_eq "--no-reload touches neither Hyprland nor the shell" "" "$(cat "$LOG")"
assert_contains "--no-reload says so" "$OUTPUT" "not reloading (--no-reload)"

# --- what it refuses ----------------------------------------------------------
printf 'x\n' >>"$work/install.sh"
capture hx --force
assert_status "a dirty checkout is refused" 1 "$STATUS"
assert_contains "and says why" "$OUTPUT" "the checkout has uncommitted changes"
g -C "$work" checkout -q -- install.sh

capture env PATH="$REAL_PATH" HASEEN_INLINE=1 haseen update haseen --source "$SANDBOX" --prefix "$prefix"
assert_status "a directory that is not a checkout is refused" 1 "$STATUS"
assert_contains "and names what is missing" "$OUTPUT" "not a haseen checkout: $SANDBOX"


# --- the stamp itself ---------------------------------------------------------
capture env PATH="$REAL_PATH" bash -c '
    source "$1/lib/install-stamp.sh"
    write_root_file() { mkdir -p "$(dirname "$1")"; cat >"$1"; }
    run_root() { "$@"; }
    install_stamp_write "$2/stamp-prefix" abc123 0.3.0-dev
    printf "%s|%s|%s|%s\n" "$(install_stamp_get "$2/stamp-prefix" commit)" \
        "$(install_stamp_get "$2/stamp-prefix" version)" \
        "$(install_stamp_get "$2/stamp-prefix" prefix)" \
        "$(install_stamp_get "$2/stamp-prefix" scope)"
    install_stamp_write "$2/stamp-prefix" abc123 0.3.0-dev tree
    printf "scope %s\n" "$(install_stamp_get "$2/stamp-prefix" scope)"
    install_stamp_get "$2/no-stamp" commit || echo "none"
' bash "$HASEEN_PATH" "$SANDBOX"
assert_status "the stamp round-trips" 0 "$STATUS"
assert_contains "it keeps the commit, version and prefix, and a full scope by default" "$OUTPUT" "abc123|0.3.0-dev|$SANDBOX/stamp-prefix|full"
assert_contains "a tree-only install says so (plan 186)" "$OUTPUT" "scope tree"
assert_contains "a missing stamp answers nothing" "$OUTPUT" "none"

# --- the version counts up between bumps (plan 147) ----------------------------
# VERSION is set by hand and stays put between bumps, so every install printed
# 0.2.0-dev however many merges it carried (owner, 2026-10-31). The build adds
# the commits since the file last changed.
printf 'notes\n' >"$other/NOTES"
g -C "$other" add NOTES
g -C "$other" commit -qm three
g -C "$other" push -q origin main
three="$(g -C "$other" rev-parse --short HEAD)"
capture hx --check
assert_contains "the checkout at the bump is the version as set" "$OUTPUT" "checkout   $commit (0.3.0-dev)"
capture hx
assert_status "an update past the bump runs" 0 "$STATUS"
assert_contains "it installs one commit past the bump as .1" "$OUTPUT" "installing $work (0.3.0-dev.1, $three) under $prefix"

# bv DIR — install_build_version on its own, with the real git.
bv() { env PATH="$REAL_PATH" bash -c 'source "$1/lib/install-stamp.sh"; install_build_version "$2"' bash "$HASEEN_PATH" "$1"; }
assert_eq "a checkout at the commit that set VERSION is the file" "0.2.0-dev" "$(bv "$seed")"
assert_eq "one commit on is .1" "0.3.0-dev.1" "$(bv "$work")"
rel="$SANDBOX/release"
g init -q -b main "$rel"
g -C "$rel" config user.email t@example.invalid
g -C "$rel" config user.name Test
mkdir -p "$rel/share/haseen"
printf '0.3.0\n' >"$rel/share/haseen/VERSION"
g -C "$rel" add -A
g -C "$rel" commit -qm release
for n in 1 2; do
    printf '%s\n' "$n" >"$rel/f"
    g -C "$rel" add f
    g -C "$rel" commit -qm "after $n"
done
assert_eq "a release version takes the count as build metadata" "0.3.0+2" "$(bv "$rel")"
printf '0.4.0-dev\n' >"$rel/share/haseen/VERSION"
assert_eq "an uncommitted bump is the file as edited" "0.4.0-dev" "$(bv "$rel")"
rm -rf "$rel/.git"
assert_eq "a tree without git is the file" "0.4.0-dev" "$(bv "$rel")"

# --- a checkout that follows another branch -----------------------------------
# luna stayed on compat/summon-answers, a branch whose pull request was
# squash-merged, so every update found nothing to pull while main moved on
# (owner, 2026-10-31). The update still runs from it, and says so.
g -C "$work" switch -q -c topic
g -C "$work" push -q -u origin topic
capture hx --check
assert_not_contains "a topic branch that has all of main is not warned about" "$OUTPUT" "the checkout follows"
printf 'four\n' >"$other/NOTES"
g -C "$other" commit -qam four
g -C "$other" push -q origin main
capture hx --check
assert_status "--check on a topic branch still reports" 0 "$STATUS"
assert_contains "it names the branch it follows and what main has" "$OUTPUT" \
    "Warning: the checkout follows origin/topic, not origin/main (1 commit(s) there are not in this checkout); to follow it: git -C $work switch main"
g -C "$work" switch -q main
capture hx --check
assert_not_contains "on main there is no warning" "$OUTPUT" "the checkout follows"

# --- haseen's own copy (plan 183) ----------------------------------------------
# Without --source or $HASEEN_SOURCE the update clones the remote into
# $XDG_DATA_HOME/haseen/checkout and installs its main from there. The
# developer's checkout that `haseen bar edit` names is not read: dirty or on a
# topic branch, it kept IO and luna from getting main (owner, 2026-11-21).
data="$SANDBOX/data" mprefix="$SANDBOX/mprefix"
copy="$data/haseen/checkout"
mkdir -p "$HOME/.config/haseen"
printf '%s\n' "$work" >"$HOME/.config/haseen/source"
hm() { env -u HASEEN_SOURCE PATH="$REAL_PATH" HASEEN_INLINE=1 XDG_DATA_HOME="$data" HASEEN_UPDATE_REMOTE="$origin" \
    haseen update haseen --prefix "$mprefix" "$@"; }
# stamp COMMIT DATE — what install.sh would have written under $mprefix.
stamp() {
    mkdir -p "$mprefix/share/haseen"
    printf 'prefix=%s\ncommit=%s\nversion=0.3.0-dev\ndate=%s\n' "$mprefix" "$1" "$2" >"$mprefix/share/haseen/.installed"
}
tip="$(g -C "$origin" rev-parse --short main)"

: >"$LOG"
capture hm --dry-run
assert_status "a dry run without a copy reports" 0 "$STATUS"
assert_contains "it plans the clone" "$OUTPUT" "DRYRUN: git clone --quiet --filter=blob:none --branch main $origin $copy"
assert_eq "and makes none" "" "$(ls -A "$data" 2>/dev/null)"

capture hm --check
assert_status "--check clones haseen's copy" 0 "$STATUS"
assert_contains "it names the copy and what it follows" "$OUTPUT" "source     $copy (haseen's copy of $origin main)"
assert_contains "it names main's commit" "$OUTPUT" "latest     $tip ("
assert_contains "it says when nothing is installed yet" "$OUTPUT" "installed  unknown: no install stamp under $mprefix"
assert_contains "an unstamped tree is updated" "$OUTPUT" "update     available: the installed tree is not on origin/main"
assert_not_contains "the developer's checkout is not read" "$OUTPUT" "$work"
assert_eq "--check installs nothing" "" "$(cat "$LOG")"

capture hm
assert_status "the update from the copy runs" 0 "$STATUS"
assert_contains "it installs the copy" "$OUTPUT" "installing $copy ("
assert_contains "under the prefix" "$OUTPUT" "install: --yes --prefix $mprefix"
assert_eq "the copy is at main" "$tip" "$(g -C "$copy" rev-parse --short HEAD)"
assert_contains "and the desktop is reloaded" "$(cat "$LOG")" "hyprctl reload"

# A stamp from another clone may abbreviate the same commit to more characters.
stamp "$(g -C "$origin" rev-parse --short=12 main)" 2026-01-01T00:00:00+00:00
: >"$LOG"
capture hm
assert_status "main installed: nothing to do" 0 "$STATUS"
assert_contains "it says so" "$OUTPUT" "is already installed under $mprefix"
assert_eq "and installs nothing" "" "$(cat "$LOG")"
capture hm --check
assert_contains "--check calls it the latest" "$OUTPUT" "update     none: the installed tree is the latest"

printf 'five\n' >"$other/NOTES"
g -C "$other" commit -qam five
g -C "$other" push -q origin main
five="$(g -C "$other" rev-parse --short HEAD)"
capture hm --check
assert_contains "--check counts the new commits" "$OUTPUT" "update     available: 1 new commit(s)"
capture hm
assert_status "a newer main is installed" 0 "$STATUS"
assert_contains "it installs the new commit" "$OUTPUT" "($(cd "$copy" && env PATH="$REAL_PATH" bash -c 'source "$1/lib/install-stamp.sh"; install_build_version .' bash "$HASEEN_PATH"), $five) under $mprefix"

# An installed tree newer than main stays: a reinstall of main would go back.
printf 'six\n' >"$other/NOTES"
g -C "$other" commit -qam six
six="$(g -C "$other" rev-parse --short HEAD)"
g -C "$other" push -q origin HEAD:refs/heads/next
g -C "$copy" fetch -q origin next
stamp "$six" 2026-01-01T00:00:00+00:00
: >"$LOG"
capture hm
assert_status "a newer installed tree is left" 0 "$STATUS"
assert_contains "it says why" "$OUTPUT" "the installed tree ($six) is newer than origin/main ($five); leaving it"
assert_eq "and installs nothing" "" "$(cat "$LOG")"
capture hm --check
assert_contains "--check says it is newer" "$OUTPUT" "update     none: the installed tree is newer than origin/main"
capture hm --force
assert_contains "--force installs main all the same" "$OUTPUT" "install: --yes --prefix $mprefix"

# A pull request's tree, installed before it is merged: a commit the copy does
# not have. Installed after main's latest commit, it stays until main moves;
# installed before, main replaces it.
stamp 0123abc "$(date -Iseconds -d '+1 hour')"
: >"$LOG"
capture hm
assert_status "a newer tree from elsewhere is left" 0 "$STATUS"
assert_contains "it says so" "$OUTPUT" "is not on origin/main but was installed after its latest commit"
assert_eq "and installs nothing" "" "$(cat "$LOG")"
capture hm --check
assert_contains "--check agrees" "$OUTPUT" "update     none: the installed tree is not on origin/main but was installed after its latest commit"
stamp 0123abc 2000-01-01T00:00:00+00:00
capture hm --check
assert_contains "an older tree from elsewhere is updated" "$OUTPUT" "update     available: the installed tree is not on origin/main"
# install.sh stamps "unknown" for a tree without git: never current, whatever
# its date.
stamp unknown "$(date -Iseconds -d '+1 hour')"
capture hm --check
assert_contains "a tree of unknown commit is updated" "$OUTPUT" "update     available: the installed tree is not on origin/main"

# The copy is haseen's: a change made in it by hand is refused, not lost.
printf 'by hand\n' >>"$copy/install.sh"
stamp "$tip" 2026-01-01T00:00:00+00:00
capture hm
assert_status "a copy changed by hand is refused" 1 "$STATUS"
assert_contains "and says how to start over" "$OUTPUT" "has changes made by hand"
g -C "$copy" checkout -q -- install.sh

# Another remote (a fork, a mirror): the copy follows it from the next run.
mirror="$SANDBOX/mirror.git"
g clone -q --bare "$origin" "$mirror"
g -C "$other" push -q "$mirror" HEAD:refs/heads/main 2>/dev/null || true
printf 'seven\n' >"$other/NOTES"
g -C "$other" commit -qam seven
g -C "$other" push -q "$mirror" HEAD:main
stamp "$five" 2026-01-01T00:00:00+00:00
capture env -u HASEEN_SOURCE PATH="$REAL_PATH" HASEEN_INLINE=1 XDG_DATA_HOME="$data" HASEEN_UPDATE_REMOTE="$mirror" \
    haseen update haseen --prefix "$mprefix" --check
assert_contains "a new remote is followed" "$OUTPUT" "source     $copy (haseen's copy of $mirror main)"
assert_eq "the copy's origin is changed" "$mirror" "$(g -C "$copy" remote get-url origin)"
assert_contains "and its commits are counted" "$OUTPUT" "update     available: 2 new commit(s)"

capture env -u HASEEN_SOURCE PATH="$REAL_PATH" HASEEN_INLINE=1 XDG_DATA_HOME="$SANDBOX/no-net" \
    HASEEN_UPDATE_REMOTE="$SANDBOX/missing.git" haseen update haseen --prefix "$mprefix"
assert_status "a remote that cannot be reached fails" 128 "$STATUS"
