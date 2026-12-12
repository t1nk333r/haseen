# shellcheck shell=bash
# Plan 275, part 5: haseen console is a default layer (owner, 2026-12-10,
# "if haseen is installed the panel would install with it"). install.sh
# applies it on a new machine; this applies it where haseen's desktop was
# applied before it was a default. It listens on 127.0.0.1 only until the
# owner opens a door, and does nothing until claimed
# (sudo haseen console claim).
#
# Where its binaries are not there (no cargo build, no release this tree
# pins), the layer steps aside with a warning, unrecorded, and `haseen
# doctor` keeps naming how to get it. Safe to re-run: an applied console, or
# a machine without the desktop layer, is left alone.

# shellcheck source=../lib/layers.sh
source "$HASEEN_PATH/lib/layers.sh"
# shellcheck source=../lib/console.sh
source "$HASEEN_PATH/lib/console.sh"

layer_is_applied desktop || exit 0
layer_is_applied console && exit 0
# An owner who applied the console before and removed it keeps its record
# (layer_remove leaves the audit log and the claim): that choice stands.
for d in "$CONSOLE_STATE_DIR" "$CONSOLE_CONFIG_DIR"; do
    [[ ! -e $(sysroot_path "$d") ]] || exit 0
done
# Errexit off around the call, not `||`, which would make bash ignore it in
# the layer's steps; the runner turns it on again inside.
set +e
HASEEN_CONSOLE_OPTIONAL=1 layer_run_apply console
rc=$?
set -e
((rc == 0 || rc == LAYER_SKIPPED)) || exit "$rc"
