# shellcheck shell=bash
# root-hooks.sh — files through which root runs haseen on an event: a system
# unit, a system-sleep hook, a udev rule. Sourced, never executed.
#
# Each names this tree's router by absolute path (@HASEEN_BIN@ in the shipped
# file), never `haseen` looked up on PATH: /usr/local/bin/haseen may lead
# into a tree a user can write, and that user would be root at the next boot,
# resume or power change. They are written only from a tree only root can
# change (root_trusted_haseen, as the secureboot and Omarchy guard pacman
# hooks, the splash unit and the greeter are), plan 296.

[[ -n ${HASEEN_ROOT_HOOKS_SH:-} ]] && return 0
HASEEN_ROOT_HOOKS_SH=1

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

# haseen_router — this tree's router, bin/haseen beside share/haseen, links
# resolved (the greeter names haseen-greeter the same way).
haseen_router() { printf '%s/haseen\n' "$(readlink -f "$HASEEN_PATH/../../bin")"; }

# root_hook_render SRC — SRC with @HASEEN_BIN@ as this tree's router.
root_hook_render() { sed "s|@HASEEN_BIN@|$(haseen_router)|g" "$1"; }

# root_hook_current SRC DEST — DEST holds SRC as root_hook_render renders it.
root_hook_current() { cmp -s <(root_hook_render "$1") "$(sysroot_path "$2")"; }

# root_hook_trusted ROUTE [DIR...] — root may run this tree's router for
# ROUTE: the router, haseen-ROUTE, share/haseen and each DIR of it the
# command sources are files only root can change (root_trusted_haseen), and
# the router's path is one word a unit's Exec, a udev RUN and the sed above
# all carry as it is. Prints why not.
root_hook_trusted() {
    local router
    router="$(haseen_router)"
    [[ $router =~ ^/[A-Za-z0-9._/+-]+$ ]] || {
        echo "$router has a character a unit or udev rule cannot carry"
        return 1
    }
    root_trusted_haseen "$router" "$@"
}

# root_hook_install SRC DEST MODE — write SRC, rendered, as DEST.
root_hook_install() { root_hook_render "$1" | write_root_file "$2" "$3"; }
