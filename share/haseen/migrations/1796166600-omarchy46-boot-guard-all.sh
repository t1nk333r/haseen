# shellcheck shell=bash
# Plan 209: Omarchy 4.6's boot guards (plan 203) on every machine, as the base
# layer writes them. Migration 1796155431 wrote them only where plan 101's
# pacman hook or Omarchy's packages were present, and recorded itself done
# elsewhere. A machine whose base layer ran before plan 203 from a tree root
# does not own has neither, so it stayed unguarded, and an Omarchy package
# that arrived later (flea, plan 037) met 91-omarchy-initcpio-rebuild.hook in
# its first transaction. Applied migrations never run again, so this one does
# what 1796155431 skipped.
# Safe to re-run: what is in place is left alone, and an override of that
# hook that is not haseen's is never replaced.
#
# A first install runs it too rather than sealing it: a HOME new to haseen
# says nothing about /etc.
# haseen:seal run

# shellcheck source=../lib/omarchy-guard.sh
source "$HASEEN_PATH/lib/omarchy-guard.sh"

# An override someone else put in /etc/pacman.d/hooks is theirs to decide:
# haseen doctor reports it, and this does not fail at every run over it. A
# write that failed does fail, so the migration runs again.
omarchy_guard_boot_apply || omarchy_guard_boot_ready
