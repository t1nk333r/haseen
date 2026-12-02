# shellcheck shell=bash
# omarchy-guard.sh — keep Omarchy's own packages from undoing haseen on a
# machine that still has them (plan 101). Sourced, never executed.
#
# The `omarchy` package ships Omarchy's migrations, and `omarchy-settings`
# rewrites /etc/plymouth/plymouthd.conf on every install and upgrade. haseen
# answers `omarchy-migrate` by name (plan 093), but /usr/bin/omarchy-migrate,
# and Omarchy's own /usr/bin/omarchy-update, which runs it right after its
# pacman transaction, still run Omarchy's scripts: in 4.5 they edit
# /boot/limine.conf without re-enrolling it, delete a link in the owner's
# read-only plugin directory, drop Ctrl+Space from fcitx5, uninstall Tensaku
# and enable a second wallpaper daemon. So haseen records every one of them as
# done in Omarchy's own ledger ("sealing"): from a haseen migration once, and
# from a pacman hook (default/omarchy-guard/50-haseen-omarchy.hook, installed
# by the base layer) whenever either package is installed or upgraded.
#
# The ledger rule is Omarchy's bin/omarchy-migrate (MIT, Copyright (c) David
# Heinemeier Hansson), unchanged from v4.0.6 to v4.5.0-rc1: a script in
# ${OMARCHY_PATH:-/usr/share/omarchy}/migrations/<name>.sh is done when the
# regular file ${OMARCHY_MIGRATION_STATE:-$HOME/.local/state/omarchy/migrations}/<name>.sh
# exists; its content is never read. v4.6.0-rc2 keeps the rule (a migration
# that exits 75 stays pending, which a sealed one never reaches; plan 203).
#
# Omarchy 4.6 adds two ways for its packages to rebuild the boot images
# behind haseen (plan 203), and both are closed here, from the base layer, on
# every machine, before either package can arrive (and again by haseen
# update, and by the package guard before an install that brings them):
#   - the omarchy package's 91-omarchy-initcpio-rebuild.hook runs
#     omarchy-boot-rebuild (limine-mkinitcpio on a Limine machine) after every
#     install or upgrade of omarchy-settings whose initcpio inputs changed,
#     the first time included; none of haseen's Secure Boot hook's triggers
#     match such a transaction, so Limine's enrolled config would no longer
#     match. A /dev/null link of the same name in /etc/pacman.d/hooks
#     disables it (alpm-hooks(5), "OVERRIDING HOOKS"). It must exist before
#     the transaction: pacman reads its hook directories once per phase
#     (libalpm's _alpm_hook_run), so the PostTransaction guard is too late
#     for the transaction it runs in. haseen update writes it before its
#     pacman step, and default/omarchy-guard/50-haseen-omarchy-pre.hook, a
#     PreTransaction hook, puts it back when it is missing, also when pacman
#     is run directly;
#   - omarchy-settings' HOOKS baseline names omarchy-splash in plymouth's
#     place, so the next initramfs would draw Omarchy's splash and disk
#     prompt; default/omarchy-guard/zz-haseen-splash.conf puts plymouth back.
#     With it, 90-omarchy-boot-splash.hook, which rebuilds after a sway,
#     seatd, quickshell or wlroots upgrade, finds no omarchy-splash in HOOKS
#     and exits.

[[ -n ${HASEEN_OMARCHY_GUARD_SH:-} ]] && return 0
HASEEN_OMARCHY_GUARD_SH=1

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

# shellcheck disable=SC2034  # read by bin/haseen-omarchy-guard and the base layer
OMARCHY_GUARD_HOOK=/etc/pacman.d/hooks/50-haseen-omarchy.hook
OMARCHY_GUARD_SRC="$HASEEN_PATH/default/omarchy-guard"
# Omarchy's login notice for pending migrations (default/systemd/user/ in
# Omarchy, /usr/lib/systemd/user/ in its package). Its ExecStart is an
# absolute path, so haseen's `omarchy-migrate-notify` answer never replaces it.
OMARCHY_NOTIFY_UNIT='omarchy-migrate-notify.service'
# Omarchy 4.6's hash-gated rebuild hook, as the omarchy package installs it,
# and haseen's override of it (plan 203).
OMARCHY_INITCPIO_HOOK=/usr/share/libalpm/hooks/91-omarchy-initcpio-rebuild.hook
OMARCHY_INITCPIO_OVERRIDE=/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook
# The PreTransaction hook that keeps that override in place. It runs only
# coreutils, never haseen's tree, so it needs no trust check.
OMARCHY_PRE_HOOK=/etc/pacman.d/hooks/50-haseen-omarchy-pre.hook
# haseen's mkinitcpio drop-in that keeps plymouth over omarchy-splash, and the
# initcpio hook omarchy-settings 4.6 installs for omarchy-splash.
OMARCHY_SPLASH_DROPIN=/etc/mkinitcpio.conf.d/zz-haseen-splash.conf
OMARCHY_SPLASH_INITCPIO=/etc/initcpio/install/omarchy-splash

# omarchy_migrations_dir — where Omarchy's runner looks, on the machine being
# inspected.
omarchy_migrations_dir() { sysroot_path "${OMARCHY_PATH:-/usr/share/omarchy}/migrations"; }

# omarchy_ledger_dir — this user's Omarchy ledger. $HOME, not XDG_STATE_HOME:
# that is what omarchy-migrate reads.
omarchy_ledger_dir() { printf '%s\n' "${OMARCHY_MIGRATION_STATE:-$HOME/.local/state/omarchy/migrations}"; }

# omarchy_migrations_count — how many migrations the installed package ships.
omarchy_migrations_count() {
    local f n=0
    for f in "$(omarchy_migrations_dir)"/*.sh; do
        [[ -f $f ]] && n=$((n + 1))
    done
    printf '%s\n' "$n"
}

# omarchy_migrations_unsealed — the names Omarchy's runner would run for this
# user, in its order (the glob's), one per line.
omarchy_migrations_unsealed() {
    local f ledger
    ledger="$(omarchy_ledger_dir)"
    for f in "$(omarchy_migrations_dir)"/*.sh; do
        [[ -f $f ]] || continue
        [[ -f $ledger/${f##*/} ]] || printf '%s\n' "${f##*/}"
    done
}

# omarchy_seal_migrations — record every unsealed migration as done in this
# user's Omarchy ledger, without running it. A marker Omarchy wrote is never
# touched; haseen's say who wrote them, for a later bug report. Idempotent.
# One migration that cannot be sealed (its name in the ledger is not a regular
# file, or the write fails) does not stop the others: all are attempted, every
# failure is named, and the status is 1.
omarchy_seal_migrations() {
    local ledger name n=0 stamp failed=()
    ledger="$(omarchy_ledger_dir)"
    stamp="sealed by haseen $(cat "$HASEEN_PATH/VERSION") on $(date -Is): never run here (plan 101)"
    while IFS= read -r name; do
        [[ -n $name ]] || continue
        if [[ -e $ledger/$name || -L $ledger/$name ]]; then
            warn "$ledger/$name exists but is not a regular file, so Omarchy's runner would still run $name; remove it and run haseen migrate omarchy again"
            failed+=("$name")
        elif printf '%s\n' "$stamp" | write_user_file "$ledger/$name"; then
            n=$((n + 1))
        else
            warn "could not write $ledger/$name"
            failed+=("$name")
        fi
    done < <(omarchy_migrations_unsealed)
    if ((n > 0)); then
        info "Omarchy's migrations: sealed $n"
    elif ((${#failed[@]} == 0)); then
        info "Omarchy's migrations: nothing to seal ($(omarchy_migrations_count) recorded)"
    fi
    if ((${#failed[@]})); then
        warn "Omarchy's migrations: ${#failed[@]} not sealed, so /usr/bin/omarchy-migrate would still run them: ${failed[*]}"
        return 1
    fi
    ((n == 0)) || info "Omarchy's migrations: /usr/bin/omarchy-migrate runs none of them"
}

# omarchy_guard_prefix — haseen's PREFIX (/usr/local, or /usr after the
# PKGBUILD phase), from HASEEN_PATH = PREFIX/share/haseen.
omarchy_guard_prefix() { (cd "$HASEEN_PATH/../.." && pwd); }

# omarchy_guard_hook_render [HASEEN_BIN] — the pacman hook as installed: its
# Exec names the haseen this tree belongs to.
omarchy_guard_hook_render() {
    local bin="${1:-$(omarchy_guard_prefix)/bin/haseen}"
    sed "s|@HASEEN_BIN@|$bin|" "$OMARCHY_GUARD_SRC/50-haseen-omarchy.hook"
}

omarchy_guard_hook_current() {
    cmp -s <(omarchy_guard_hook_render) "$(sysroot_path "$OMARCHY_GUARD_HOOK")"
}

# omarchy_guard_exec_trusted — the hook's Exec runs as root: the haseen it
# names, the command that routes to, and the libraries that command sources
# (lib/: omarchy-guard.sh, common.sh, plymouth.sh and theirs) must be files
# only root can change, along the router's own resolution
# (root_trusted_haseen), so a hook is never written for a checkout or any
# other tree a user owns. install.sh copies the tree as root
# (install.sh:233-235). So must the template the hook is rendered from, which
# decides its Exec, and every directory on its path (plan 111), and the
# mkinitcpio drop-in the guard copies into /etc, which mkinitcpio sources as
# root (plan 203). Prints why not.
omarchy_guard_exec_trusted() {
    root_trusted_haseen "$(omarchy_guard_prefix)/bin/haseen" omarchy-guard lib &&
        root_trusted_exec "$OMARCHY_GUARD_SRC/50-haseen-omarchy.hook" &&
        root_trusted_exec "$OMARCHY_GUARD_SRC/zz-haseen-splash.conf"
}

# omarchy_guard_untrusted_note WHY — what to do about it.
omarchy_guard_untrusted_note() {
    printf "the hook's %s runs as root, but %s; install haseen as root (./install.sh) and apply the base layer with the installed haseen\n" \
        "$(omarchy_guard_prefix)/bin/haseen" "$1"
}

# omarchy_notify_dropin [PREFIX] — the drop-in that silences Omarchy's login
# notice. systemd merges <unit>.d/ from every user unit path, so it sits next
# to haseen's own units, as the dms layer's drop-in does.
omarchy_notify_dropin() {
    printf '%s/lib/systemd/user/%s.d/haseen.conf\n' "${1:-$(omarchy_guard_prefix)}" "$OMARCHY_NOTIFY_UNIT"
}

omarchy_notify_dropin_src() { printf '%s\n' "$OMARCHY_GUARD_SRC/omarchy-migrate-notify.conf"; }

# --- Omarchy 4.6's boot image rebuilds (plan 203) ------------------------------

# omarchy_initcpio_override_state — haseen's override of Omarchy's rebuild
# hook: "disabled" (a link to /dev/null), "missing", or "other" (something
# else holds the name: whoever put it there decides what that hook does).
omarchy_initcpio_override_state() {
    local p
    p="$(sysroot_path "$OMARCHY_INITCPIO_OVERRIDE")"
    if [[ -L $p && $(readlink -- "$p") == /dev/null ]]; then
        echo disabled
    elif [[ -e $p || -L $p ]]; then
        echo other
    else
        echo missing
    fi
}

# omarchy_splash_dropin_state — "ok" (the shipped drop-in), "stale" or
# "missing".
omarchy_splash_dropin_state() {
    local p
    p="$(sysroot_path "$OMARCHY_SPLASH_DROPIN")"
    if cmp -s "$OMARCHY_GUARD_SRC/zz-haseen-splash.conf" "$p"; then
        echo ok
    elif [[ -e $p || -L $p ]]; then
        echo stale
    else
        echo missing
    fi
}

# omarchy_pre_hook_state — haseen's PreTransaction hook: "ok" (the shipped
# one), "stale" or "missing".
omarchy_pre_hook_state() {
    local p
    p="$(sysroot_path "$OMARCHY_PRE_HOOK")"
    if cmp -s "$OMARCHY_GUARD_SRC/50-haseen-omarchy-pre.hook" "$p"; then
        echo ok
    elif [[ -e $p || -L $p ]]; then
        echo stale
    else
        echo missing
    fi
}

# omarchy_guard_root CMD... — a privileged step: as root (the pacman hook,
# which must work without sudo(8)) it runs directly, otherwise through sudo;
# both honour --dry-run.
omarchy_guard_root() {
    if ((EUID == 0)); then
        run "$@"
    else
        run_root "$@"
    fi
}

# omarchy_guard_boot_apply [--if-omarchy46] — put the guards in place: the
# /dev/null override, the splash drop-in and the PreTransaction hook (an
# older copy of either of the last two is replaced; they are haseen's files
# by name). An override that is something else is left alone and reported.
# With --if-omarchy46 (the PostTransaction pacman hook), the override and the
# drop-in are written only once Omarchy's file each answers is on disk, and
# the PreTransaction hook not at all, since that run copies from the tree as
# root: the drop-in still reaches an initramfs built later in the same
# transaction (mkinitcpio reads drop-ins when it builds), the override only
# the next transaction (pacman reads its hooks once per phase), which is why
# the base layer and haseen update write them up front. Returns 1 when one
# is not in place.
omarchy_guard_boot_apply() {
    local only46=false status=0 dir
    [[ ${1:-} == --if-omarchy46 ]] && only46=true
    case "$(omarchy_initcpio_override_state)" in
    disabled) ;;
    other)
        warn "$OMARCHY_INITCPIO_OVERRIDE is not haseen's /dev/null link, so it decides what Omarchy's initcpio rebuild hook does: left alone"
        status=1
        ;;
    missing)
        if ! $only46 || [[ -e $(sysroot_path "$OMARCHY_INITCPIO_HOOK") ]]; then
            info "Omarchy package guard: disabling Omarchy's initcpio rebuild hook ($OMARCHY_INITCPIO_OVERRIDE -> /dev/null)"
            dir="${OMARCHY_INITCPIO_OVERRIDE%/*}"
            if [[ ! -d $(sysroot_path "$dir") ]]; then
                omarchy_guard_root install -d -m 0755 "$dir" || status=1
            fi
            omarchy_guard_root ln -sfT /dev/null "$OMARCHY_INITCPIO_OVERRIDE" || status=1
        fi
        ;;
    esac
    if [[ $(omarchy_splash_dropin_state) != ok ]]; then
        if ! $only46 || [[ -e $(sysroot_path "$OMARCHY_SPLASH_INITCPIO") ]]; then
            info "Omarchy package guard: keeping haseen's Plymouth splash in the initramfs ($OMARCHY_SPLASH_DROPIN)"
            omarchy_guard_root install -Dm0644 "$OMARCHY_GUARD_SRC/zz-haseen-splash.conf" "$OMARCHY_SPLASH_DROPIN" ||
                status=1
        fi
    fi
    if ! $only46 && [[ $(omarchy_pre_hook_state) != ok ]]; then
        info "Omarchy package guard: keeping that hook disabled before every Omarchy transaction ($OMARCHY_PRE_HOOK)"
        omarchy_guard_root install -Dm0644 "$OMARCHY_GUARD_SRC/50-haseen-omarchy-pre.hook" "$OMARCHY_PRE_HOOK" ||
            status=1
    fi
    return "$status"
}

# omarchy_guard_boot_ready — the guards are in place, or the override's name
# is held by someone else's file (theirs to decide; reported, never
# replaced). False while one of haseen's is missing or stale.
omarchy_guard_boot_ready() {
    [[ $(omarchy_initcpio_override_state) != missing &&
        $(omarchy_splash_dropin_state) == ok && $(omarchy_pre_hook_state) == ok ]]
}

# omarchy_guard_ensure — the step before a pacman transaction that may bring
# Omarchy 4.6's rebuild hook: write whichever guard is missing, since the base
# layer or a migration may not have run yet on this machine. Returns 1 when
# one of haseen's could not be written, so that pacman is not run without
# them; someone else's override does not count (omarchy_guard_boot_ready). A
# dry run only plans them.
omarchy_guard_ensure() {
    omarchy_guard_boot_ready && return 0
    omarchy_guard_boot_apply || true
    $DRY_RUN || omarchy_guard_boot_ready
}

# omarchy_guard_before_upgrade — haseen update's step before pacman -Syu
# (plan 203): where Omarchy's packages are installed, the next upgrade may
# bring 4.6 and its rebuild hook, and the migration runs after pacman. An
# install whose closure brings them in takes the same step from the package
# guard (_pkg_guard, plan 209).
omarchy_guard_before_upgrade() {
    # shellcheck source=packages.sh
    source "$HASEEN_PATH/lib/packages.sh"
    pkg_installed omarchy || pkg_installed omarchy-settings || return 0
    omarchy_guard_ensure
}

# omarchy_splash_in_hooks — omarchy-splash is in the HOOKS mkinitcpio would
# build with; false when they cannot be read (boot_hooks warns).
omarchy_splash_in_hooks() {
    local hooks
    hooks="$(boot_hooks 2>/dev/null)" || return 1
    grep -qx omarchy-splash <<<"$hooks"
}

# omarchy_guard_boot_report — "key=value" lines for both guards and for the
# HOOKS they protect; returns 1 when one leaves Omarchy able to rebuild the
# boot images behind haseen or to replace its splash. Needs boot.sh.
omarchy_guard_boot_report() {
    local ok=0
    case "$(omarchy_initcpio_override_state)" in
    disabled)
        echo "omarchy initcpio hook=disabled ($OMARCHY_INITCPIO_OVERRIDE -> /dev/null): an omarchy-settings upgrade rebuilds no boot image behind haseen's Secure Boot step"
        ;;
    other)
        echo "omarchy initcpio hook=$OMARCHY_INITCPIO_OVERRIDE is not haseen's /dev/null link: read it, then remove it and run haseen layer apply base"
        ok=1
        ;;
    missing)
        if [[ -e $(sysroot_path "$OMARCHY_INITCPIO_HOOK") ]]; then
            echo "omarchy initcpio hook=active: the next omarchy-settings upgrade can rebuild the boot images without haseen's Secure Boot step; haseen layer apply base"
        else
            echo "omarchy initcpio hook=not disabled yet (Omarchy 4.6 adds it): haseen layer apply base"
        fi
        ok=1
        ;;
    esac
    case "$(omarchy_splash_dropin_state)" in
    ok) echo "omarchy boot splash=kept out ($OMARCHY_SPLASH_DROPIN): plymouth stays in HOOKS" ;;
    stale)
        echo "omarchy boot splash=$OMARCHY_SPLASH_DROPIN differs from this tree's: haseen layer apply base"
        ok=1
        ;;
    missing)
        echo "omarchy boot splash=not kept out yet: Omarchy 4.6 would put omarchy-splash in plymouth's place; haseen layer apply base"
        ok=1
        ;;
    esac
    case "$(omarchy_pre_hook_state)" in
    ok) echo "omarchy pre-transaction hook=installed ($OMARCHY_PRE_HOOK): puts the override back before an Omarchy transaction" ;;
    stale)
        echo "omarchy pre-transaction hook=$OMARCHY_PRE_HOOK differs from this tree's: haseen layer apply base"
        ok=1
        ;;
    missing)
        echo "omarchy pre-transaction hook=missing: a removed override would not come back before Omarchy's next transaction; haseen layer apply base"
        ok=1
        ;;
    esac
    if omarchy_splash_in_hooks; then
        echo "initramfs HOOKS=omarchy-splash: the next boot image draws Omarchy's splash and disk prompt, not haseen's; haseen layer apply base, then rebuild"
        ok=1
    fi
    return "$ok"
}

# omarchy_user_units_enabled — "unit<TAB>target" for every Omarchy user unit
# enabled for this user or globally (systemctl --global), read from the
# .wants/ links so it needs no running user manager. Omarchy's own are
# omarchy-*; its first run also enables bt-agent and OWE's owed
# (install/user/first-run/enable-user-units.sh@v4.5.0-rc1:21-32).
omarchy_user_units_enabled() {
    local dir link unit
    for dir in "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user" "$(sysroot_path /etc/systemd/user)"; do
        for link in "$dir"/*.wants/*; do
            [[ -L $link || -e $link ]] || continue
            unit="${link##*/}"
            case "$unit" in
            omarchy-* | owed.* | owe-* | bt-agent.service) ;;
            *) continue ;;
            esac
            link="${link%/*}"
            link="${link##*/}"
            printf '%s\t%s\n' "$unit" "${link%.wants}"
        done
    done | LC_ALL=C sort -u
}

# omarchy_unit_note UNIT — why an enabled Omarchy unit matters under haseen;
# empty for one that does no harm.
omarchy_unit_note() {
    case "$1" in
    "$OMARCHY_NOTIFY_UNIT" | omarchy-update-user-notify.service)
        if [[ -f $(sysroot_path "$(omarchy_notify_dropin)") ]]; then
            echo "silenced by haseen's drop-in; haseen-migrate-notify.service tells you about haseen's"
        else
            echo "a second, Omarchy-branded pending-migration notice: reinstall haseen's tree (./install.sh --tree-only)"
        fi
        ;;
    owed.service)
        echo "a second wallpaper daemon beside haseen-background.service: systemctl --user disable --now owed.service"
        ;;
    esac
}

# omarchy_guard_doctor — the doctor's view; returns 1 when something leaves
# Omarchy's packages able to undo haseen, 4.6's boot image rebuilds included.
omarchy_guard_doctor() {
    # shellcheck source=packages.sh
    source "$HASEEN_PATH/lib/packages.sh"
    # shellcheck source=plymouth.sh
    source "$HASEEN_PATH/lib/plymouth.sh"
    local ok=0 unsealed count unit target note why
    if ! pkg_installed omarchy && ! pkg_installed omarchy-settings && [[ ! -d $(omarchy_migrations_dir) ]]; then
        echo "omarchy package=not installed (nothing to guard)"
        return 0
    fi
    if [[ -d $(omarchy_migrations_dir) ]]; then
        count="$(omarchy_migrations_count)"
        unsealed="$(omarchy_migrations_unsealed | grep -c . || true)"
        if ((unsealed == 0)); then
            echo "omarchy migrations=sealed ($count): /usr/bin/omarchy-migrate runs none of them"
        else
            echo "omarchy migrations=$unsealed of $count not sealed: /usr/bin/omarchy-migrate would run them; haseen migrate omarchy"
            ok=1
        fi
    fi
    if omarchy_guard_hook_current; then
        if why="$(omarchy_guard_exec_trusted)"; then
            echo "omarchy pacman hook=installed ($OMARCHY_GUARD_HOOK)"
        else
            echo "omarchy pacman hook=unsafe: $(omarchy_guard_untrusted_note "$why")"
            ok=1
        fi
    elif [[ -e $(sysroot_path "$OMARCHY_GUARD_HOOK") ]]; then
        echo "omarchy pacman hook=differs from this tree's: haseen layer apply base"
        ok=1
    else
        echo "omarchy pacman hook=missing: Omarchy's next upgrade is not sealed; haseen layer apply base"
        ok=1
    fi
    omarchy_guard_boot_report || ok=1
    if plymouth_reset_by_omarchy; then
        echo "splash=Omarchy's omarchy-settings put Theme=omarchy back: sudo haseen omarchy guard"
        ok=1
    fi
    while IFS=$'\t' read -r unit target; do
        [[ -n $unit ]] || continue
        note="$(omarchy_unit_note "$unit")"
        echo "omarchy user unit=$unit enabled ($target)${note:+: $note}"
    done < <(omarchy_user_units_enabled)
    return "$ok"
}
