# shellcheck shell=bash
# Plan 283: Nautilus and its Quick Look previewer, Sushi, ship with the desktop
# layer (owner, 2026-12-12). The layer installs them on a new machine; this
# installs them where the desktop layer was applied before, from the official
# repos (pkg_install, as the layer's plain packages.txt entries do).
#
# Safe to re-run: installed packages are skipped, and a machine without the
# desktop layer is left alone. Nothing else changes: the folder handler is
# not touched (Strata's, then yazi's, in the vendor mimeapps.list; plan 285).

# shellcheck source=../lib/layers.sh
source "$HASEEN_PATH/lib/layers.sh"

layer_is_applied desktop || exit 0
pkg_install nautilus sushi
