# shellcheck shell=bash
# Plan 285: Strata is the system file chooser (owner, 2026-12-12, "make
# strata the system file picker too", then "Run it everywhere"). A new home
# gets it from `haseen seed user` (seeds/70-portals.sh); this does the same
# on a machine that had haseen before, through Strata's own
# `strata --install-portal` (lib/strata.sh), once the strata package is
# installed (migration 1797028001-strata.sh, which runs first).
#
# Safe to re-run: a machine without Strata, or a user who already answered
# Strata's own offer or ran --install-portal or --uninstall-portal, is left
# alone. Strata's installer is never fatal here: the gtk chooser stays.

# shellcheck source=../lib/packages.sh
source "$HASEEN_PATH/lib/packages.sh"
# shellcheck source=../lib/strata.sh
source "$HASEEN_PATH/lib/strata.sh"

strata_portal_setup
