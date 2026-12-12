# shellcheck shell=bash
# strata.sh — Strata as the system file chooser (owner, 2026-12-12, "make
# strata the system file picker too", then "Run it everywhere", plan 285).
# Sourced after common.sh, never executed.
#
# Strata ([omarchy]/strata, MIT, https://github.com/lgse/strata) serves the
# XDG Desktop Portal FileChooser interface. Its own `strata --install-portal`
# writes strata.portal and a D-Bus activation file under $XDG_DATA_HOME and
# puts `strata;` ahead of the backends the user's portal configuration
# already names for org.freedesktop.impl.portal.FileChooser. It keeps a
# record ($XDG_DATA_HOME/strata/portal-install/state.toml), so
# `strata --uninstall-portal` restores the file exactly. Running it twice
# changes nothing. It reloads D-Bus and restarts the portal frontend, and
# with no session bus it says to log out and back in and still succeeds
# (checked on luna, 2026-12-12).
#
# The portal file has to exist only where Strata is installed. With a
# strata.portal present and the program missing, the frontend picks Strata
# and the dialog fails; it falls back to gtk only when the metadata is
# absent. So haseen ships no portal file of its own and runs Strata's
# installer where the package is installed.
#
# This edits the portal configuration haseen seeded
# (~/.config/xdg-desktop-portal/hyprland-portals.conf), an owner-approved
# exception to "never edit the user's files after seeding them" (AGENTS.md).

[[ -n ${HASEEN_STRATA_SH:-} ]] && return 0
HASEEN_STRATA_SH=1

# strata_portal_answered — Strata already has the user's answer: they
# accepted or declined its own one-time offer, ran --install-portal or
# --uninstall-portal (each writes portal-opt-in-v1), or the portal is set up
# (state.toml). haseen never asks again over that answer.
strata_portal_answered() {
    [[ -e ${XDG_CONFIG_HOME:-$HOME/.config}/strata/portal-opt-in-v1 ||
        -e ${XDG_DATA_HOME:-$HOME/.local/share}/strata/portal-install/state.toml ]]
}

# strata_portal_setup — make Strata the file chooser for this user where the
# strata package is installed and Strata has no answer yet. Never fatal: the
# gtk chooser stays where Strata's installer fails. Reads the package database
# (pkg_installed: the sysroot in tests), so callers source packages.sh first.
strata_portal_setup() {
    pkg_installed strata || return 0
    strata_portal_answered && return 0
    info "strata: making Strata the file chooser (undo: strata --uninstall-portal)"
    run strata --install-portal ||
        warn "Strata was not made the file chooser; run: strata --install-portal"
}
