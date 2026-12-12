# shellcheck shell=bash
# xdg-desktop-portal. Sourced by bin/haseen-seed-user.
#
# haseen:seed $CONFIG/xdg-desktop-portal/hyprland-portals.conf|portal backends, gnome-keyring as the Secret portal
# haseen:seed $CONFIG/hypr/xdph.conf|screen sharing: the previewing picker, restore token allowed
#
# Adapted from Omarchy (MIT, Copyright (c) David Heinemeier Hansson):
# config/xdg-desktop-portal/hyprland-portals.conf and migration 1788261467.
#
# The hyprland package's /usr/share/xdg-desktop-portal/hyprland-portals.conf
# names hyprland and gtk, and neither implements the Secret portal, so Flatpak
# apps had no way into gnome-keyring. The portal reads one file, the first it
# finds, with the desktop's own name ahead of portals.conf in each directory:
# a portals.conf of the user's would lose to this seed, so its presence means
# the user already chose, and nothing is seeded (plan 103).
#
# xdph.conf names haseen-share-picker, which chooses between the previewing
# picker and xdph's own one each time the portal asks, not here: a picker
# chosen at seed time would outlive the package it named, in a file haseen
# never edits again (plan 255).
#
# Strata is the file chooser where it is installed (owner, 2026-12-12, plan
# 285): once the portal file is in place, Strata's own installer adds itself
# to it (lib/strata.sh). It runs here, after the seed, never before it: on an
# empty directory Strata copies the hyprland package's file, which lacks the
# keyring, and the seed would then see a file and step aside.

# shellcheck source=../lib/packages.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/packages.sh" # pkg_installed
# shellcheck source=../lib/strata.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/strata.sh" # strata_portal_setup

seed_main() {
    seed_user_file "$DEFAULTS/hypr/xdph.conf" "$CONFIG/hypr/xdph.conf"

    local dir="$CONFIG/xdg-desktop-portal"
    # -L too: a dangling link is the user's, never written through.
    if [[ ! -e $dir/portals.conf && ! -L $dir/portals.conf ]]; then
        seed_user_file "$DEFAULTS/xdg-desktop-portal/hyprland-portals.conf" "$dir/hyprland-portals.conf"
    fi
    strata_portal_setup
}
