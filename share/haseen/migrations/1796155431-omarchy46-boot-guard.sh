# shellcheck shell=bash
# Plan 203: Omarchy 4.6's packages can rebuild the boot images behind haseen.
# The omarchy package's 91-omarchy-initcpio-rebuild.hook runs
# omarchy-boot-rebuild (limine-mkinitcpio on a Limine machine) after an
# omarchy-settings install or upgrade, where none of haseen's Secure Boot
# hook's triggers match, and omarchy-settings' HOOKS baseline puts
# omarchy-splash where plymouth was. The base layer now disables that hook
# and keeps plymouth in HOOKS before either package arrives; this does the
# same on a machine that applied the base layer before plan 203 (it has the
# plan 101 pacman hook) or that has Omarchy's packages, before 4.6 reaches
# Omarchy's stable repository.
# Safe to re-run: what is in place is left alone, an override of that hook
# that is not haseen's is never replaced, and a machine with neither has
# nothing to guard.
#
# A first install runs it too rather than sealing it: a HOME new to haseen
# says nothing about the machine's packages.
# haseen:seal run

# shellcheck source=../lib/omarchy-guard.sh
source "$HASEEN_PATH/lib/omarchy-guard.sh"
# shellcheck source=../lib/packages.sh
source "$HASEEN_PATH/lib/packages.sh"

if [[ ! -e $(sysroot_path "$OMARCHY_GUARD_HOOK") ]] && ! pkg_installed omarchy && ! pkg_installed omarchy-settings; then
    exit 0
fi
omarchy_guard_boot_apply && exit 0
# An override someone else put in /etc/pacman.d/hooks is theirs to decide:
# haseen doctor reports it, and this does not fail at every run over it. A
# write that failed does fail, so the migration runs again.
[[ $(omarchy_initcpio_override_state) == other && $(omarchy_splash_dropin_state) == ok ]]
