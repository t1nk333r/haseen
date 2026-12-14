# shellcheck shell=bash
# Plan 292: Omacut trims a saved screen recording from its notice's Trim
# button (owner, 2026-12-14, "Desktop layer" for how haseen gets Omacut). The
# desktop layer installs it on a new machine. This installs it where the
# desktop layer was applied before, from Omarchy's [omarchy] repo only, as the
# layer does (pkg_install_omarchy, the omarchy: entry in
# layers/desktop/packages.txt). Without that repo it is skipped with a warning
# that names `haseen layer apply omarchy-repo desktop`, and the notice shows
# Open and GIF without Trim. Safe to re-run: an installed Omacut, or a machine
# without the desktop layer, is left alone.

# shellcheck source=../lib/layers.sh
source "$HASEEN_PATH/lib/layers.sh"

layer_is_applied desktop || exit 0
# The skip warning names the layer to apply again.
LAYER_NAME=desktop
pkg_install_omarchy omacut
