# shellcheck shell=bash
# Plan 296: the battery limit restore (its unit, system-sleep hook and udev
# rule) and the sleep stats hook ran `haseen` looked up on PATH as root, so
# a /usr/local/bin/haseen leading into a tree a user can write made that
# user root at the next boot, resume or power change. `haseen setup
# battery-limit on` and `haseen setup sleep-stats on` now write this tree's
# router by absolute path, and only from a tree only root can change. This
# rewrites what an earlier setup installed; from a tree root may not run, it
# says what to do and changes nothing. Safe to re-run: what is not
# installed, or already holds the path, is left alone.

# shellcheck source=../lib/root-hooks.sh
source "$HASEEN_PATH/lib/root-hooks.sh"

flags=()
! $DRY_RUN || flags+=(--dry-run)
"$(haseen_router)" setup battery-limit refresh "${flags[@]+"${flags[@]}"}"
"$(haseen_router)" setup sleep-stats refresh "${flags[@]+"${flags[@]}"}"
