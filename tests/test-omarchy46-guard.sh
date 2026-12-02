# shellcheck shell=bash
# haseen:covers share/haseen/lib/omarchy-guard.sh share/haseen/default/omarchy-guard/**
# haseen:covers bin/haseen-omarchy-guard bin/haseen-migrate-omarchy bin/haseen-doctor
# haseen:covers share/haseen/layers/base/** share/haseen/lib/{boot,omarchy-import,packages,plymouth}.sh
# haseen:covers share/haseen/migrations/1796155431-omarchy46-boot-guard.sh bin/haseen-update
# haseen:covers share/haseen/migrations/1796166600-omarchy46-boot-guard-all.sh
# haseen:covers bin/haseen-install share/haseen/lib/catalog.sh share/haseen/default/catalog.json
# haseen:covers tests/fixtures/omarchy-4.6/** tests/fixtures/desk-cachyos-amd/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Plan 203: Omarchy 4.6's packages on a haseen machine. Its 394 migrations
# stay sealed; its 91-omarchy-initcpio-rebuild.hook, which would rebuild the
# boot images behind haseen's Secure Boot hook, is disabled by a /dev/null
# override, which a PreTransaction hook and haseen update put in place before
# a transaction can bring it; its HOOKS baseline's omarchy-splash gives way to
# haseen's Plymouth splash, which also stops 90-omarchy-boot-splash.hook; the
# doctor, the base layer, the pacman hook's guard and a migration say and do
# so; an install that brings Omarchy's packages in (flea) writes the guards
# before pacman runs (plan 209); and its new shell.json still imports. The fixtures in tests/fixtures/omarchy-4.6
# are v4.6.0-rc2's files (MIT, NOTICE.md).

O46="$FIXTURES/omarchy-4.6"
DROPIN_SRC="$REPO/share/haseen/default/omarchy-guard/zz-haseen-splash.conf"
PRE_SRC="$REPO/share/haseen/default/omarchy-guard/50-haseen-omarchy-pre.hook"
MIGRATION="$REPO/share/haseen/migrations/1796155431-omarchy46-boot-guard.sh"
MIGRATION_ALL="$REPO/share/haseen/migrations/1796166600-omarchy46-boot-guard-all.sh"

# make_root46 NAME — an Omarchy 4.6 machine: both packages, 4.6's two pacman
# hooks, its mkinitcpio drop-ins and omarchy-splash's initcpio hook, one
# installed kernel, and a user with haseen state; sets ROOT.
make_root46() {
    ROOT="$SANDBOX/$1"
    mkdir -p "$ROOT"
    cp -a "$O46/etc" "$O46/usr" "$ROOT/"
    mkdir -p "$ROOT/var/lib/pacman/local/omarchy-4.6.0rc2-1" "$ROOT/var/lib/pacman/local/omarchy-settings-4.6.0rc2-1" \
        "$ROOT/usr/lib/modules/6.18.0-1-cachyos" "$ROOT/users/alice/.local/state/haseen"
    printf 'linux-cachyos\n' >"$ROOT/usr/lib/modules/6.18.0-1-cachyos/pkgbase"
    printf 'root:x:0:0::/root:/usr/bin/bash\nalice:x:1000:1000::/users/alice:/usr/bin/bash\n' >"$ROOT/etc/passwd"
}

# hooks_line — the HOOKS mkinitcpio would build ROOT with, on one line.
hooks_line() { HASEEN_SYSROOT="$ROOT" bash -c 'source "$HASEEN_PATH/lib/boot.sh"; boot_hooks' | paste -sd' '; }

# hooks_line_bare — hooks_line on a PATH without the host's /usr/bin: the
# sandbox's stubs and links to the few tools boot_hooks runs. 4.6's baseline
# looks sway and seatd-launch up with command -v, so on a host that has them
# (any machine with the omarchy package) the sandbox's PATH would find them.
hooks_line_bare() {
    local tools="$SANDBOX/bare-tools" t
    if [[ ! -d $tools ]]; then
        mkdir -p "$tools"
        for t in bash cat dirname find grep paste sed sort; do
            ln -s "$(command -v "$t")" "$tools/$t"
        done
    fi
    PATH="$SANDBOX/stubs:$tools" hooks_line
}

# writing_sudo — a sudo that runs ln and install with /etc/* paths moved into
# $ROOT and records every call in $LOG; anything else (pacman) is only
# recorded, and exits $SUDO_STATUS. SUDO_FAIL makes ln and install fail.
writing_sudo() {
    stub sudo 'echo "sudo $*" >>"$LOG"
case "$1" in ln | install) ;; *) exit "${SUDO_STATUS:-0}" ;; esac
[ -z "${SUDO_FAIL:-}" ] || exit 1
c=$1; shift
for a; do shift; case $a in /etc/*) set -- "$@" "$ROOT$a" ;; *) set -- "$@" "$a" ;; esac; done
exec "$c" "$@"'
}

# splash_programs on|off — the three programs 4.6's baseline looks for
# before it names omarchy-splash (quickshell is a stub in every sandbox).
# The detector 4.6's baseline asks first (/usr/bin/omarchy-hw-platform) is a
# stand-in that names an x86 machine, so the host's copy, if any, is never run.
splash_programs() {
    stub omarchy-hw-platform 'echo x86_64'
    if [[ $1 == on ]]; then
        stub sway 'exit 0'
        stub seatd-launch 'exit 0'
    else
        rm -f "$SANDBOX/stubs/sway" "$SANDBOX/stubs/seatd-launch"
    fi
}

put_dropin() { install -Dm0644 "$DROPIN_SRC" "$ROOT/etc/mkinitcpio.conf.d/zz-haseen-splash.conf"; }
put_override() { mkdir -p "$ROOT/etc/pacman.d/hooks" && ln -sfT /dev/null "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"; }
put_prehook() { install -Dm0644 "$PRE_SRC" "$ROOT/etc/pacman.d/hooks/50-haseen-omarchy-pre.hook"; }

# --- the seal covers 4.6's migrations ---------------------------------------------
sandbox omarchy46-seal
ROOT="$SANDBOX/seal"
mkdir -p "$ROOT/usr/share/omarchy/migrations"
while IFS= read -r m; do
    [[ $m == \#* ]] && continue
    printf 'echo "%s ran" >>"$HOME/omarchy-migrations-ran"\nexit 75\n' "$m" >"$ROOT/usr/share/omarchy/migrations/$m"
done <"$O46/migrations.txt"
export HASEEN_SYSROOT="$ROOT"
ledger="$HOME/.local/state/omarchy/migrations"
# would_run — what 4.6's runner would run: its rule
# (bin/omarchy-migrate@v4.6.0-rc2:47-56), a script with no regular file of its
# name in the ledger.
would_run() {
    local f
    for f in "$ROOT/usr/share/omarchy/migrations"/*.sh; do
        [[ -f $ledger/${f##*/} ]] || printf '%s\n' "${f##*/}"
    done
}
assert_eq "the fixture has v4.6.0-rc2's 394 migrations" "394" "$(would_run | grep -c .)"
capture haseen migrate omarchy
assert_status "the seal succeeds" 0 "$STATUS"
assert_contains "it seals all 394" "$OUTPUT" "sealed 394"
assert_eq "4.6's runner has nothing left to run, the deferring kind included" "" "$(would_run)"
assert_eq "no migration ran" "absent" "$([[ -e $HOME/omarchy-migrations-ran ]] && echo present || echo absent)"
unset HASEEN_SYSROOT

# --- what 91-omarchy-initcpio-rebuild.hook would do ---------------------------------
sandbox omarchy46-initcpio
make_root46 initcpio
hook="$(cat "$ROOT/usr/share/libalpm/hooks/91-omarchy-initcpio-rebuild.hook")"
assert_eq "it fires on every install or upgrade of omarchy-settings, after the transaction" \
    $'Install\nUpgrade\nomarchy-settings\nomarchy-settings-dev\nPostTransaction' \
    "$(sed -n 's/^\(Operation\|Target\|When\) = //p' <<<"$hook")"
assert_contains "and runs Omarchy's sync" "$hook" "Exec = /usr/bin/omarchy-boot-sync-initcpio --pacman-hook"
# Omarchy's own script, against the fixture root, with its backend and its
# rebuild answered by stand-ins (its OMARCHY_INITCPIO_* variables).
stub fake-backend 'echo limine'
stub fake-rebuild 'echo rebuilt >>"$REBUILD_LOG"'
export REBUILD_LOG="$SANDBOX/rebuild.log"
sync46() {
    capture env OMARCHY_INITCPIO_ROOT="$ROOT" OMARCHY_INITCPIO_BACKEND_CMD=fake-backend \
        OMARCHY_INITCPIO_REBUILD_CMD=fake-rebuild "$ROOT/usr/bin/omarchy-boot-sync-initcpio" --pacman-hook
}
sync46
assert_status "on a Limine machine with a kernel, Omarchy's sync" 0 "$STATUS"
assert_eq "rebuilds the boot images the first time, with no state recorded" "rebuilt" "$(cat "$REBUILD_LOG" 2>/dev/null)"
sync46
assert_eq "not again while nothing changed" "rebuilt" "$(cat "$REBUILD_LOG")"
put_dropin
sync46
assert_eq "haseen's own mkinitcpio drop-ins are among its inputs" $'rebuilt\nrebuilt' "$(cat "$REBUILD_LOG")"
rm "$REBUILD_LOG"
# What haseen puts in its way: pacman's override, a /dev/null link of the
# same name in the higher-priority hook directory (alpm-hooks(5)).
fx="$SANDBOX/desk"
cp -a "$FIXTURES/desk-cachyos-amd" "$fx"
capture env HASEEN_SYSROOT="$fx" haseen layer apply base --dry-run
assert_status "base layer dry run" 0 "$STATUS"
assert_dry_pure "base with the boot guard" "$OUTPUT"
assert_contains "even without Omarchy's packages, the base layer disables the hook" "$OUTPUT" \
    "DRYRUN: sudo ln -sfT /dev/null /etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
assert_contains "making the hook directory first" "$OUTPUT" "DRYRUN: sudo install -d -m 0755 /etc/pacman.d/hooks"
assert_contains "and installs the splash drop-in" "$OUTPUT" \
    "DRYRUN: sudo install -Dm0644 $DROPIN_SRC /etc/mkinitcpio.conf.d/zz-haseen-splash.conf"
assert_contains "and the PreTransaction hook" "$OUTPUT" \
    "DRYRUN: sudo install -Dm0644 $PRE_SRC /etc/pacman.d/hooks/50-haseen-omarchy-pre.hook"
assert_contains "from a tree root does not own too" "$OUTPUT" "pacman hook not written"
assert_eq "the override has Omarchy's hook's name" "91-omarchy-initcpio-rebuild.hook" \
    "$(HASEEN_PATH="$REPO/share/haseen" bash -c 'source "$HASEEN_PATH/lib/omarchy-guard.sh"; basename "$OMARCHY_INITCPIO_OVERRIDE"; [[ ${OMARCHY_INITCPIO_OVERRIDE%/*} == /etc/pacman.d/hooks ]]')"
ROOT="$fx"
put_override
put_dropin
put_prehook
capture env HASEEN_SYSROOT="$fx" haseen layer apply base --dry-run
assert_not_contains "all in place: the override is not planned again" "$OUTPUT" "ln -sfT"
assert_not_contains "nor the drop-in" "$OUTPUT" "zz-haseen-splash.conf"
assert_not_contains "nor the PreTransaction hook" "$OUTPUT" "50-haseen-omarchy-pre.hook"
capture env HASEEN_SYSROOT="$fx" haseen layer status base
assert_contains "the status reports the override" "$OUTPUT" \
    "ok: Omarchy's initcpio rebuild hook disabled (/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook)"
assert_contains "and the drop-in" "$OUTPUT" "ok: haseen's splash kept over omarchy-splash (/etc/mkinitcpio.conf.d/zz-haseen-splash.conf)"
assert_contains "and the PreTransaction hook" "$OUTPUT" \
    "ok: Omarchy's initcpio rebuild hook kept disabled before each Omarchy transaction (/etc/pacman.d/hooks/50-haseen-omarchy-pre.hook)"
printf '# kept stale\n' >"$fx/etc/mkinitcpio.conf.d/zz-haseen-splash.conf"
capture env HASEEN_SYSROOT="$fx" haseen layer apply base --dry-run
assert_contains "an older drop-in is replaced" "$OUTPUT" \
    "DRYRUN: sudo install -Dm0644 $DROPIN_SRC /etc/mkinitcpio.conf.d/zz-haseen-splash.conf"
capture env HASEEN_SYSROOT="$fx" haseen layer status base
assert_contains "and reported until then" "$OUTPUT" "warn: /etc/mkinitcpio.conf.d/zz-haseen-splash.conf differs from the shipped one"
put_dropin
rm "$fx/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
printf '[Trigger]\n' >"$fx/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
capture env HASEEN_SYSROOT="$fx" haseen layer apply base --dry-run
assert_contains "someone else's override is left alone" "$OUTPUT" "is not haseen's /dev/null link"
assert_not_contains "and not replaced" "$OUTPUT" "ln -sfT"
capture env HASEEN_SYSROOT="$fx" haseen layer status base
assert_contains "and reported" "$OUTPUT" "warn: /etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook is not haseen's /dev/null link"
printf '# kept stale\n' >"$fx/etc/pacman.d/hooks/50-haseen-omarchy-pre.hook"
capture env HASEEN_SYSROOT="$fx" haseen layer status base
assert_contains "an older PreTransaction hook is reported" "$OUTPUT" "warn: /etc/pacman.d/hooks/50-haseen-omarchy-pre.hook differs from the shipped one"
put_prehook
rm -r "$fx/etc/pacman.d/hooks" "$fx/etc/mkinitcpio.conf.d/zz-haseen-splash.conf"
capture env HASEEN_SYSROOT="$fx" haseen layer status base
assert_not_contains "without Omarchy's packages a missing guard is no fault" "$OUTPUT" "91-omarchy-initcpio-rebuild"
mkdir -p "$fx/var/lib/pacman/local/omarchy-settings-4.6.0rc2-1"
capture env HASEEN_SYSROOT="$fx" haseen layer status base
assert_contains "with them it is" "$OUTPUT" \
    "missing: Omarchy's initcpio rebuild hook disabled /etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook (haseen layer apply base)"
assert_contains "and so is the drop-in" "$OUTPUT" \
    "missing: haseen's splash kept over omarchy-splash /etc/mkinitcpio.conf.d/zz-haseen-splash.conf (haseen layer apply base)"
assert_contains "and the PreTransaction hook" "$OUTPUT" \
    "missing: Omarchy's initcpio rebuild hook kept disabled /etc/pacman.d/hooks/50-haseen-omarchy-pre.hook (haseen layer apply base)"

# --- the PreTransaction hook --------------------------------------------------------
# pacman reads its hook directories once per phase (libalpm's _alpm_hook_run,
# called before and after the transaction), so a link the PreTransaction hook
# makes disables Omarchy's hook after that same transaction, even one that
# installs it. Its fields, then its command run against a fixture root.
pre="$(cat "$PRE_SRC")"
assert_eq "it fires before every install or upgrade of either Omarchy package" \
    $'Install\nUpgrade\nomarchy\nomarchy-settings\nPreTransaction' \
    "$(sed -n 's/^\(Operation\|Target\|When\) = //p' <<<"$pre")"
assert_not_contains "it runs no haseen file, so it needs no trusted tree" "$(grep '^Exec' <<<"$pre")" "haseen"
assert_not_contains "and never stops a transaction" "$pre" "AbortOnFail"
script="$(sed -n "s/^Exec = \/usr\/bin\/sh -c '\(.*\)'\$/\1/p" <<<"$pre")"
assert_contains "its command is one sh -c script" "$script" "/usr/bin/ln -s /dev/null"
prehook_run() { capture sh -c "${script//\/etc\/pacman.d\/hooks\//$ROOT/etc/pacman.d/hooks/}"; }
ROOT="$SANDBOX/prehook"
mkdir -p "$ROOT/etc/pacman.d/hooks"
prehook_run
assert_status "with no override it" 0 "$STATUS"
assert_eq "makes haseen's link" "/dev/null" "$(readlink "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook")"
prehook_run
assert_status "with the link there it" 0 "$STATUS"
assert_eq "leaves it" "/dev/null" "$(readlink "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook")"
rm "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
printf '# mine\n' >"$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
prehook_run
assert_eq "someone else's file of that name stays as it is" "# mine" "$(cat "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook")"
rm "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
ln -s /nowhere "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
prehook_run
assert_eq "so does a dangling link" "/nowhere" "$(readlink "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook")"

# --- omarchy-splash and haseen's splash -------------------------------------------
sandbox omarchy46-splash
make_root46 splash
splash_programs on
assert_eq "with sway, seatd and quickshell, 4.6's baseline names omarchy-splash where plymouth was" \
    "base udev omarchy-splash keyboard autodetect microcode modconf kms keymap consolefont block encrypt filesystems fsck omarchy-snapshot-overlay omarchy-restore" \
    "$(hooks_line)"
put_dropin
assert_eq "haseen's drop-in puts plymouth back in its place" \
    "base udev plymouth keyboard autodetect microcode modconf kms keymap consolefont block encrypt filesystems fsck omarchy-snapshot-overlay omarchy-restore" \
    "$(hooks_line)"
# haseen plymouth set's own drop-in (bin/haseen-plymouth-set), written where
# plymouth was missing, adds one after base udev: still exactly one.
printf '%s\n' '# Added by haseen plymouth set: the splash needs its hook in the initramfs.' \
    'HOOKS=($(echo "${HOOKS[@]}" | sed -E "s/\b(base udev|systemd)\b/& plymouth/"))' \
    >"$ROOT/etc/mkinitcpio.conf.d/haseen-plymouth.conf"
assert_eq "beside haseen plymouth set's drop-in, plymouth is listed once and omarchy-splash not at all" \
    "base udev plymouth keyboard autodetect microcode modconf kms keymap consolefont block encrypt filesystems fsck omarchy-snapshot-overlay omarchy-restore" \
    "$(hooks_line)"
rm "$ROOT/etc/mkinitcpio.conf.d/haseen-plymouth.conf"
# NVIDIA: 4.6's omarchy_hooks.conf swaps kms for omarchy-kms; the drop-in
# leaves that alone.
printf 'MODULES+=(nvidia_drm)\n' >"$ROOT/etc/mkinitcpio.conf.d/nvidia.conf"
assert_eq "an NVIDIA machine keeps Omarchy's omarchy-kms and gets plymouth" \
    "base udev plymouth keyboard autodetect microcode modconf omarchy-kms keymap consolefont block encrypt filesystems fsck omarchy-snapshot-overlay omarchy-restore" \
    "$(hooks_line)"
rm "$ROOT/etc/mkinitcpio.conf.d/nvidia.conf"
splash_programs off
with="$(hooks_line_bare)"
rm "$ROOT/etc/mkinitcpio.conf.d/zz-haseen-splash.conf"
assert_eq "without sway the baseline keeps plymouth" \
    "base udev plymouth keyboard autodetect microcode modconf kms keymap consolefont block encrypt filesystems fsck omarchy-snapshot-overlay omarchy-restore" \
    "$(hooks_line_bare)"
assert_eq "and the drop-in changes nothing" "$(hooks_line_bare)" "$with"
printf 'HOOKS="base udev omarchy-splash block filesystems"\n' >"$SANDBOX/string-hooks.conf"
capture bash -c 'source "$1"; source "$2"; declare -p HOOKS' _ "$SANDBOX/string-hooks.conf" "$DROPIN_SRC"
assert_eq "a HOOKS string is left for mkinitcpio to split" 'declare -- HOOKS="base udev omarchy-splash block filesystems"' "$OUTPUT"
capture bash -uc 'unset HOOKS; source "$1"; echo "ok"' _ "$DROPIN_SRC"
assert_status "the drop-in sources under set -u with no HOOKS" 0 "$STATUS"
assert_eq "and sets none" "ok" "$OUTPUT"
capture bash -n "$DROPIN_SRC"
assert_status "the drop-in parses" 0 "$STATUS"

# 90-omarchy-boot-splash.hook: Omarchy's own script, its absolute paths
# pointed at the fixture root, its rebuilders stand-ins.
make_root46 splash-hook
splash_programs on
hook="$(cat "$ROOT/usr/share/libalpm/hooks/90-omarchy-boot-splash.hook")"
assert_contains "the splash hook fires on every quickshell upgrade, which haseen's shell takes" "$hook" "Target = usr/bin/quickshell"
assert_contains "and runs Omarchy's rebuild check" "$hook" "Exec = /usr/bin/omarchy-update-boot-splash"
sed "s|/etc/mkinitcpio|$ROOT/etc/mkinitcpio|g" "$ROOT/usr/bin/omarchy-update-boot-splash" >"$SANDBOX/update-boot-splash"
chmod +x "$SANDBOX/update-boot-splash"
stub omarchy-boot-backend 'echo "backend $*" >>"$REBUILD_LOG"; echo limine'
stub omarchy-boot-rebuild 'echo "rebuild $*" >>"$REBUILD_LOG"'
export REBUILD_LOG="$SANDBOX/splash-rebuild.log"
capture "$SANDBOX/update-boot-splash"
assert_eq "without haseen's drop-in a quickshell upgrade rebuilds the boot images" $'backend \nrebuild ' "$(cat "$REBUILD_LOG" 2>/dev/null)"
rm -f "$REBUILD_LOG"
put_dropin
capture "$SANDBOX/update-boot-splash"
assert_status "with it the hook's script" 0 "$STATUS"
assert_eq "finds no omarchy-splash and rebuilds nothing" "absent" "$([[ -e $REBUILD_LOG ]] && echo present || echo absent)"
assert_dry_pure "the splash hook" "$OUTPUT"

# --- the pacman hook's guard ------------------------------------------------------
sandbox omarchy46-hook
make_root46 hook
export HASEEN_SYSROOT="$ROOT"
capture haseen omarchy guard --dry-run
assert_status "a dry run plans as any user" 0 "$STATUS"
assert_dry_pure "guard 4.6" "$OUTPUT"
assert_contains "with 4.6's hook on disk, the guard disables it" "$OUTPUT" \
    "DRYRUN: sudo ln -sfT /dev/null /etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
assert_contains "and with omarchy-splash's initcpio hook there, installs the drop-in" "$OUTPUT" \
    "DRYRUN: sudo install -Dm0644 $DROPIN_SRC /etc/mkinitcpio.conf.d/zz-haseen-splash.conf"
assert_not_contains "the PostTransaction guard copies no PreTransaction hook from the tree" "$OUTPUT" "50-haseen-omarchy-pre.hook"
rm "$ROOT/usr/share/libalpm/hooks/91-omarchy-initcpio-rebuild.hook" "$ROOT/etc/initcpio/install/omarchy-splash"
capture haseen omarchy guard --dry-run
assert_not_contains "on Omarchy 4.5 the guard adds neither" "$OUTPUT" "ln -sfT"
assert_not_contains "of them" "$OUTPUT" "zz-haseen-splash.conf"
unset HASEEN_SYSROOT

# --- the migration ----------------------------------------------------------------
sandbox omarchy46-migration
migrate46() { capture env DRY_RUN=true HASEEN_SYSROOT="$ROOT" HASEEN_MIGRATION=1796155431-omarchy46-boot-guard bash -Eeuo pipefail -c 'source "$1"' _ "$MIGRATION"; }
ROOT="$SANDBOX/none"
mkdir -p "$ROOT/var/lib/pacman/local"
migrate46
assert_status "without Omarchy or the base layer's hook the migration succeeds" 0 "$STATUS"
assert_eq "and does nothing" "" "$OUTPUT"
mkdir -p "$ROOT/etc/pacman.d/hooks"
: >"$ROOT/etc/pacman.d/hooks/50-haseen-omarchy.hook"
migrate46
assert_contains "a machine with plan 101's hook gets the override" "$OUTPUT" "DRYRUN: sudo ln -sfT /dev/null /etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
assert_contains "and the drop-in" "$OUTPUT" "/etc/mkinitcpio.conf.d/zz-haseen-splash.conf"
assert_contains "and the PreTransaction hook" "$OUTPUT" "/etc/pacman.d/hooks/50-haseen-omarchy-pre.hook"
make_root46 migrate
migrate46
assert_contains "so does a machine with Omarchy's packages" "$OUTPUT" "DRYRUN: sudo ln -sfT /dev/null"
put_dropin
put_prehook
mkdir -p "$ROOT/etc/pacman.d/hooks"
printf '[Trigger]\n' >"$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
migrate46
assert_status "an override that is not haseen's does not fail the migration" 0 "$STATUS"
assert_contains "it is named" "$OUTPUT" "is not haseen's /dev/null link"
grep -qx '# haseen:seal run' "$MIGRATION" && sealrun=yes || sealrun=no
assert_eq "a first install runs it rather than sealing it" "yes" "$sealrun"
# Plan 209: 1796155431 recorded itself done on a machine with neither plan
# 101's hook nor Omarchy's packages, such as one whose base layer ran from a
# tree root does not own, so a later Omarchy pull (flea) met Omarchy's hook
# unguarded. Applied migrations never run again: a second one guards every
# machine, as the base layer does.
migrate_all() { capture env DRY_RUN="${1:-true}" HASEEN_SYSROOT="$ROOT" HASEEN_MIGRATION=1796166600-omarchy46-boot-guard-all bash -Eeuo pipefail -c 'source "$1"' _ "$MIGRATION_ALL"; }
ROOT="$SANDBOX/bare"
mkdir -p "$ROOT/var/lib/pacman/local"
migrate46
assert_eq "1796155431 still passes over a machine with neither" "" "$OUTPUT"
migrate_all
assert_status "the second migration" 0 "$STATUS"
assert_dry_pure "the second migration" "$OUTPUT"
assert_contains "writes the override there" "$OUTPUT" "DRYRUN: sudo ln -sfT /dev/null /etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
assert_contains "the drop-in" "$OUTPUT" "DRYRUN: sudo install -Dm0644 $DROPIN_SRC /etc/mkinitcpio.conf.d/zz-haseen-splash.conf"
assert_contains "and the PreTransaction hook" "$OUTPUT" "DRYRUN: sudo install -Dm0644 $PRE_SRC /etc/pacman.d/hooks/50-haseen-omarchy-pre.hook"
export LOG="$SANDBOX/migrate-sudo.log" ROOT
: >"$LOG"
writing_sudo
migrate_all false
assert_status "for real it succeeds" 0 "$STATUS"
assert_eq "the override is haseen's link" "/dev/null" "$(readlink "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook")"
assert_eq "the drop-in and the PreTransaction hook are the shipped ones" "same same" \
    "$(cmp -s "$DROPIN_SRC" "$ROOT/etc/mkinitcpio.conf.d/zz-haseen-splash.conf" && echo same) $(cmp -s "$PRE_SRC" "$ROOT/etc/pacman.d/hooks/50-haseen-omarchy-pre.hook" && echo same)"
: >"$LOG"
migrate_all false
assert_status "run again" 0 "$STATUS"
assert_eq "it writes nothing" "" "$(cat "$LOG")"
rm "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
printf '# mine\n' >"$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
migrate_all false
assert_status "someone else's override does not fail it" 0 "$STATUS"
assert_eq "and is left as it is" "# mine" "$(cat "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook")"
rm "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
capture env SUDO_FAIL=1 DRY_RUN=false HASEEN_SYSROOT="$ROOT" HASEEN_MIGRATION=1796166600-omarchy46-boot-guard-all bash -Eeuo pipefail -c 'source "$1"' _ "$MIGRATION_ALL"
assert_status "a write that fails fails it, so it runs again" 1 "$STATUS"
grep -qx '# haseen:seal run' "$MIGRATION_ALL" && sealrun=yes || sealrun=no
assert_eq "a first install runs it too" "yes" "$sealrun"
unset LOG

# --- haseen update guards before its pacman step ----------------------------------
# haseen update runs pacman -Syu before haseen migrate, so on a machine where
# neither the base layer nor the migration has run since plan 203, the
# upgrade that brings 4.6 must not be the one that meets its hook unguarded.
sandbox omarchy46-update
make_root46 update
export HASEEN_SYSROOT="$ROOT"
capture haseen update system --dry-run
assert_status "a dry run of the system update" 0 "$STATUS"
assert_dry_pure "update with Omarchy's packages" "$OUTPUT"
line_of() { { grep -nF -- "$1" <<<"$OUTPUT" || true; } | head -n1 | cut -d: -f1; }
o="$(line_of "DRYRUN: sudo ln -sfT /dev/null /etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook")"
d="$(line_of "/etc/mkinitcpio.conf.d/zz-haseen-splash.conf")"
h="$(line_of "DRYRUN: sudo install -Dm0644 $PRE_SRC /etc/pacman.d/hooks/50-haseen-omarchy-pre.hook")"
p="$(line_of "pacman -Syu")"
assert_eq "plans the override, the drop-in and the PreTransaction hook, all before pacman -Syu" "yes" \
    "$([[ -n $o && -n $d && -n $h && -n $p ]] && ((o < p && d < p && h < p)) && echo yes || echo "no: $o $d $h $p")"
# For real, with a sudo that writes into the fixture root and records what it
# was asked; pacman is only recorded. haseen omarchy guard's library is what
# haseen update calls, so its function is run the same way here.
export LOG="$SANDBOX/sudo.log" ROOT
: >"$LOG"
writing_sudo
before() { capture bash -c 'source "$HASEEN_PATH/lib/omarchy-guard.sh"; omarchy_guard_before_upgrade'; }
before
assert_status "before the upgrade the guards go in" 0 "$STATUS"
assert_eq "the override is haseen's link" "/dev/null" "$(readlink "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook")"
assert_eq "the drop-in is the shipped one" "same" "$(cmp -s "$DROPIN_SRC" "$ROOT/etc/mkinitcpio.conf.d/zz-haseen-splash.conf" && echo same)"
assert_eq "so is the PreTransaction hook" "same" "$(cmp -s "$PRE_SRC" "$ROOT/etc/pacman.d/hooks/50-haseen-omarchy-pre.hook" && echo same)"
: >"$LOG"
before
assert_status "in place, the step" 0 "$STATUS"
assert_eq "writes nothing again" "" "$(cat "$LOG")"
rm "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
printf '# mine\n' >"$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
before
assert_status "someone else's override does not stop the update" 0 "$STATUS"
assert_eq "and is not replaced" "# mine" "$(cat "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook")"
rm "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
: >"$LOG"
capture env SUDO_FAIL=1 HASEEN_INLINE=1 haseen update system
assert_status "when the override cannot be written, the update stops" 1 "$STATUS"
assert_contains "and says pacman was not run" "$OUTPUT" "so pacman was not run"
assert_not_contains "pacman was not run" "$(cat "$LOG")" "pacman -Syu"
desk="$SANDBOX/desk"
cp -a "$FIXTURES/desk-cachyos-amd" "$desk"
capture env HASEEN_SYSROOT="$desk" haseen update system --dry-run
assert_not_contains "without Omarchy's packages the update plans no guard" "$OUTPUT" "91-omarchy-initcpio-rebuild"
assert_contains "and goes straight to pacman" "$OUTPUT" "pacman -Syu"
unset HASEEN_SYSROOT LOG

# --- an install that brings Omarchy's packages in (flea) ------------------------
# The catalogue's flea (plan 037, "pullsOmarchy") depends on omarchy and
# omarchy-settings, so the transaction that installs it also installs 4.6's
# rebuild hook and fires it. Once the package guard's question is answered,
# the boot guards go in before pacman runs, and pacman does not run without
# them (plan 209). The fixture's NAME.deps stands in for pacman -Sp.
sandbox omarchy46-flea
ROOT="$SANDBOX/flea"
cp -a "$FIXTURES/desk-cachyos-amd" "$ROOT"
mkdir -p "$ROOT/var/lib/pacman/local" "$ROOT/var/lib/pacman/sync"
printf '\n[omarchy]\nInclude = /etc/pacman.d/omarchy-mirrorlist\n' >>"$ROOT/etc/pacman.conf"
printf 'flea\n' >"$ROOT/var/lib/pacman/sync/omarchy.pkgs"
printf '%s\n' omarchy-keyring omarchy-settings omarchy >"$ROOT/var/lib/pacman/sync/flea.deps"
export HASEEN_SYSROOT="$ROOT" HASEEN_INLINE=1 LOG="$SANDBOX/flea-sudo.log" ROOT
capture haseen install app flea --dry-run
assert_status "flea: a dry run" 0 "$STATUS"
assert_dry_pure "flea with the boot guards" "$OUTPUT"
o="$(line_of "DRYRUN: sudo ln -sfT /dev/null /etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook")"
d="$(line_of "DRYRUN: sudo install -Dm0644 $DROPIN_SRC /etc/mkinitcpio.conf.d/zz-haseen-splash.conf")"
h="$(line_of "DRYRUN: sudo install -Dm0644 $PRE_SRC /etc/pacman.d/hooks/50-haseen-omarchy-pre.hook")"
q="$(line_of "installing flea also installs omarchy omarchy-settings")"
p="$(line_of "DRYRUN: sudo pacman -S --needed omarchy/flea")"
assert_eq "flea: after the question, the override, the drop-in and the PreTransaction hook come before pacman -S" "yes" \
    "$([[ -n $q && -n $o && -n $d && -n $h && -n $p ]] && ((q < o && o < p && d < p && h < p)) && echo yes || echo "no: $q $o $d $h $p")"
: >"$LOG"
writing_sudo
capture bash -c 'echo n | haseen install app flea'
assert_status "flea: a refusal stops it" 1 "$STATUS"
assert_eq "and writes no guard" "" "$(cat "$LOG")"
capture bash -c 'haseen install app flea --yes </dev/null'
assert_status "flea --yes (the owner's exception)" 0 "$STATUS"
assert_eq "flea: the override is haseen's link" "/dev/null" "$(readlink "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook")"
assert_eq "flea: the drop-in and the PreTransaction hook are the shipped ones" "same same" \
    "$(cmp -s "$DROPIN_SRC" "$ROOT/etc/mkinitcpio.conf.d/zz-haseen-splash.conf" && echo same) $(cmp -s "$PRE_SRC" "$ROOT/etc/pacman.d/hooks/50-haseen-omarchy-pre.hook" && echo same)"
l="$(grep -n 'sudo ln -sfT /dev/null' "$LOG" | head -n1 | cut -d: -f1)"
p="$(grep -n 'sudo pacman -S --needed --noconfirm omarchy/flea' "$LOG" | head -n1 | cut -d: -f1)"
assert_eq "flea: written before pacman runs" "yes" "$([[ -n $l && -n $p ]] && ((l < p)) && echo yes || echo "no: $l $p")"
: >"$LOG"
capture bash -c 'haseen install app flea --yes </dev/null'
assert_eq "flea: in place, nothing is written again" "sudo pacman -S --needed --noconfirm omarchy/flea" "$(cat "$LOG")"
rm "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
printf '# mine\n' >"$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
capture bash -c 'haseen install app flea --yes </dev/null'
# As in haseen update: theirs to decide, and haseen doctor reports it.
assert_status "flea: someone else's override does not stop it" 0 "$STATUS"
assert_eq "and left as it is" "# mine" "$(cat "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook")"
rm "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
: >"$LOG"
capture env SUDO_FAIL=1 bash -c 'haseen install app flea --yes </dev/null'
assert_status "flea: when the override cannot be written, the install stops" 1 "$STATUS"
assert_contains "and says nothing was installed" "$OUTPUT" "so nothing was installed"
assert_not_contains "pacman was not run" "$(cat "$LOG")" "pacman -S"
# The AUR route: the helper installs the build's dependencies, so the guard
# before it takes the same step. The fixture's NAME.deps stands in for the
# AUR's answer.
sed -i '/^\[omarchy\]/,+1d' "$ROOT/etc/pacman.conf"
capture haseen install aur flea --dry-run
assert_status "flea from the AUR: a dry run" 0 "$STATUS"
o="$(line_of "DRYRUN: sudo ln -sfT /dev/null /etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook")"
p="$(line_of "DRYRUN: paru -S --needed flea")"
assert_eq "flea from the AUR: the override comes before the build" "yes" \
    "$([[ -n $o && -n $p ]] && ((o < p)) && echo yes || echo "no: $o $p")"
# Nothing Omarchy in the closure: no guard step.
printf 'libfoo\n' >"$ROOT/var/lib/pacman/sync/flea.deps"
capture haseen install aur flea --dry-run
assert_not_contains "without Omarchy's packages in the closure, no guard is planned" "$OUTPUT" "91-omarchy-initcpio-rebuild"
unset HASEEN_SYSROOT HASEEN_INLINE LOG

# --- haseen doctor ----------------------------------------------------------------
sandbox omarchy46-doctor
make_root46 doctor
export HASEEN_SYSROOT="$ROOT"
splash_programs on
report() { capture bash -c 'source "$HASEEN_PATH/lib/omarchy-guard.sh"; source "$HASEEN_PATH/lib/boot.sh"; omarchy_guard_boot_report'; }
report
assert_status "an unguarded 4.6 machine fails" 1 "$STATUS"
assert_contains "Omarchy's live hook is named" "$OUTPUT" \
    "omarchy initcpio hook=active: the next omarchy-settings upgrade can rebuild the boot images without haseen's Secure Boot step; haseen layer apply base"
assert_contains "the missing drop-in" "$OUTPUT" "omarchy boot splash=not kept out yet"
assert_contains "and omarchy-splash in HOOKS" "$OUTPUT" "initramfs HOOKS=omarchy-splash: the next boot image draws Omarchy's splash"
put_override
put_dropin
report
assert_status "without the PreTransaction hook it still fails" 1 "$STATUS"
assert_contains "and says so" "$OUTPUT" "omarchy pre-transaction hook=missing"
put_prehook
report
assert_status "guarded, it passes" 0 "$STATUS"
assert_contains "the override is reported" "$OUTPUT" \
    "omarchy initcpio hook=disabled (/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook -> /dev/null)"
assert_contains "and the drop-in" "$OUTPUT" "omarchy boot splash=kept out (/etc/mkinitcpio.conf.d/zz-haseen-splash.conf): plymouth stays in HOOKS"
assert_contains "and the PreTransaction hook" "$OUTPUT" "omarchy pre-transaction hook=installed (/etc/pacman.d/hooks/50-haseen-omarchy-pre.hook)"
assert_not_contains "HOOKS has no omarchy-splash" "$OUTPUT" "initramfs HOOKS"
capture bash -c 'source "$HASEEN_PATH/lib/omarchy-guard.sh"; omarchy_guard_doctor'
assert_contains "haseen doctor's Omarchy check carries the same lines" "$OUTPUT" "omarchy initcpio hook=disabled"
rm "$ROOT/usr/share/libalpm/hooks/91-omarchy-initcpio-rebuild.hook" "$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
report
assert_status "on 4.5, the override missing still fails" 1 "$STATUS"
assert_contains "and says why" "$OUTPUT" "omarchy initcpio hook=not disabled yet (Omarchy 4.6 adds it): haseen layer apply base"
unset HASEEN_SYSROOT

# --- haseen import omarchy reads 4.6's shell.json ----------------------------------
sandbox omarchy46-import
capture bash -c 'source "$HASEEN_PATH/lib/omarchy-import.sh"; omarchy_import_shell "$(cat "$1")" "[]" "[]" "" "{}"' _ "$O46/config/shell.json"
assert_status "4.6's default shell.json imports" 0 "$STATUS"
assert_eq "its background none is haseen's transparent bar" "true" "$(jq -r '.config.bar.transparent' <<<"$OUTPUT")"
assert_eq "its right section maps in order, around the new widgets" \
    '["haseen.tray","haseen.pager","haseen.kblayout","haseen.bluetooth","haseen.audio","haseen.network","haseen.battery"]' \
    "$(jq -c '.config.bar.right' <<<"$OUTPUT")"
assert_contains "the new camera panel is reported" "$(jq -r '.report[]' <<<"$OUTPUT")" \
    "omarchy.camera: Omarchy built-in with no haseen equivalent, dropped"
assert_contains "and so is the MV7+ panel" "$(jq -r '.report[]' <<<"$OUTPUT")" \
    "omarchy.mv7plus: Omarchy built-in with no haseen equivalent, dropped"
