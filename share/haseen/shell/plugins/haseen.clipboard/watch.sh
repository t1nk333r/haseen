#!/usr/bin/env bash
# haseen.clipboard's watcher command: `wl-paste --type T --watch watch.sh N`
# runs it once per clipboard change, the copy on stdin and wl-paste's
# CLIPBOARD_STATE set. A copy is stored with `cliphist -max-items N store`, as
# the watcher always did (cliphist skips a sensitive copy and handles clear).
#
# On Wayland the selection lives in the app it was copied from, so closing
# that app emptied the clipboard. When wl-paste reports it empty (nil) and it
# still is, the entry this stored last is offered again with wl-copy, which
# keeps serving it. After Omarchy shell/plugins/clipboard/persist.sh
# (bc3d44bd7, #20762; MIT, Copyright (c) David Heinemeier Hansson), plan 216.
# Nothing is offered again after a sensitive or clear copy, or when the entry
# stored last is no longer the newest in the history (deleted, wiped).
set -uo pipefail

max="${1:-750}"
state="${XDG_RUNTIME_DIR:-}"
[[ $state == /* ]] || state=""
mark="${state:+$state/haseen/clipboard-last}"

# The newest history row's id (cliphist's first column).
newest() { cliphist list 2>/dev/null | head -n 1 | cut -f 1; }
# wl-paste --list-types exits 1 when nothing owns the selection.
empty() {
    timeout 1s wl-paste --list-types >/dev/null 2>&1
    (($? == 1))
}

case "${CLIPBOARD_STATE:-data}" in
nil)
    [[ -n $mark && -s $mark ]] || exit 0
    # The text and image watchers both see the selection go; the lock and the
    # second look keep the second from offering it again.
    exec 9>"$mark.lock"
    flock -w 2 9 || exit 0
    empty || exit 0
    id="$(<"$mark")"
    [[ -n $id && $(newest) == "$id" ]] || exit 0
    # wl-copy stays behind to serve the selection: it must not keep the lock.
    cliphist list 2>/dev/null | head -n 1 | cliphist decode 2>/dev/null | wl-copy >/dev/null 2>&1 9>&-
    ;;
sensitive | clear)
    cliphist -max-items "$max" store
    [[ -z $mark ]] || rm -f -- "$mark"
    ;;
*)
    cliphist -max-items "$max" store || exit
    [[ -n $mark ]] || exit 0
    # The runtime dir exists; only haseen's directory in it may be new.
    { [[ -d ${mark%/*} ]] || mkdir -m 700 "${mark%/*}"; } && newest >"$mark"
    ;;
esac
