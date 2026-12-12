# shellcheck shell=bash
# Plan 285: Strata is haseen's file manager, on SUPER + SHIFT + F (owner,
# 2026-12-12, "add a migration so existing machines get strata"). The desktop
# layer installs it on a new machine. This installs it where the desktop layer
# was applied before, from Omarchy's [omarchy] repo only, as the layer does
# (pkg_install_omarchy, the omarchy: entry in layers/desktop/packages.txt).
# Without that repo it is skipped with a warning that names
# `haseen layer apply omarchy-repo desktop`, and the key keeps opening the
# folder handler (omarchy-launch-files).
#
# Once it is installed, haseen's vendor mimeapps.list opens folders in it,
# unless the user chose another folder handler, which stays: this installs
# the package and writes no setting. Safe to re-run: an installed
# Strata, or a machine without the desktop layer, is left alone.

# shellcheck source=../lib/layers.sh
source "$HASEEN_PATH/lib/layers.sh"

layer_is_applied desktop || exit 0
# The skip warning names the layer to apply again.
LAYER_NAME=desktop
pkg_install_omarchy strata
