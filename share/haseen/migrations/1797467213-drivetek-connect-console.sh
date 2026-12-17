# shellcheck shell=bash
# Plan 303: the console's Pangolin door is the Drivetek Connect door (the
# owner, 2026-12-17, "Remove the mention of pangolin add DriveTek Connect in
# it's place everywhere"). Its socket unit, the web half's drop-in, the
# variables in it and the connector's blueprint have new names. `haseen
# update` installs the tree only, so this applies the console again where it
# is applied: the layer writes the new units and moves an open door's files
# to the new names (console_rename_door). Safe to re-run: an applied console
# with nothing under the old names is written again unchanged, and a machine
# without the console is left alone.

# shellcheck source=../lib/layers.sh
source "$HASEEN_PATH/lib/layers.sh"
# shellcheck source=../lib/console.sh
source "$HASEEN_PATH/lib/console.sh"

layer_is_applied console || exit 0
# Errexit off around the call, not `||`, which would make bash ignore it in
# the layer's steps; the runner turns it on again inside.
set +e
HASEEN_CONSOLE_OPTIONAL=1 layer_run_apply console
rc=$?
set -e
((rc == 0 || rc == LAYER_SKIPPED)) || exit "$rc"
