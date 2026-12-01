# shellcheck shell=bash
# haseen:covers share/haseen/lib/omarchy-guard.sh share/haseen/default/omarchy-guard/**
# haseen:covers bin/haseen-omarchy-guard bin/haseen-migrate-omarchy bin/haseen-doctor
# haseen:covers share/haseen/layers/base/** share/haseen/lib/{boot,omarchy-import,packages,plymouth}.sh
# haseen:covers share/haseen/migrations/1796155431-omarchy46-boot-guard.sh
# haseen:covers tests/fixtures/omarchy-4.6/** tests/fixtures/desk-cachyos-amd/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Plan 203: Omarchy 4.6's packages on a haseen machine. Its 394 migrations
# stay sealed; its 91-omarchy-initcpio-rebuild.hook, which would rebuild the
# boot images behind haseen's Secure Boot hook, is disabled by a /dev/null
# override; its HOOKS baseline's omarchy-splash gives way to haseen's
# Plymouth splash, which also stops 90-omarchy-boot-splash.hook; the doctor,
# the base layer, the pacman hook's guard and a migration say and do so; and
# its new shell.json still imports. The fixtures in tests/fixtures/omarchy-4.6
# are v4.6.0-rc2's files (MIT, NOTICE.md).

O46="$FIXTURES/omarchy-4.6"
DROPIN_SRC="$REPO/share/haseen/default/omarchy-guard/zz-haseen-splash.conf"
MIGRATION="$REPO/share/haseen/migrations/1796155431-omarchy46-boot-guard.sh"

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
assert_contains "from a tree root does not own too" "$OUTPUT" "pacman hook not written"
assert_eq "the override has Omarchy's hook's name" "91-omarchy-initcpio-rebuild.hook" \
    "$(HASEEN_PATH="$REPO/share/haseen" bash -c 'source "$HASEEN_PATH/lib/omarchy-guard.sh"; basename "$OMARCHY_INITCPIO_OVERRIDE"; [[ ${OMARCHY_INITCPIO_OVERRIDE%/*} == /etc/pacman.d/hooks ]]')"
ROOT="$fx"
put_override
put_dropin
capture env HASEEN_SYSROOT="$fx" haseen layer apply base --dry-run
assert_not_contains "both in place: the override is not planned again" "$OUTPUT" "ln -sfT"
assert_not_contains "nor the drop-in" "$OUTPUT" "zz-haseen-splash.conf"
capture env HASEEN_SYSROOT="$fx" haseen layer status base
assert_contains "the status reports the override" "$OUTPUT" \
    "ok: Omarchy's initcpio rebuild hook disabled (/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook)"
assert_contains "and the drop-in" "$OUTPUT" "ok: haseen's splash kept over omarchy-splash (/etc/mkinitcpio.conf.d/zz-haseen-splash.conf)"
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
rm -r "$fx/etc/pacman.d/hooks" "$fx/etc/mkinitcpio.conf.d/zz-haseen-splash.conf"
capture env HASEEN_SYSROOT="$fx" haseen layer status base
assert_not_contains "without Omarchy's packages a missing guard is no fault" "$OUTPUT" "91-omarchy-initcpio-rebuild"
mkdir -p "$fx/var/lib/pacman/local/omarchy-settings-4.6.0rc2-1"
capture env HASEEN_SYSROOT="$fx" haseen layer status base
assert_contains "with them it is" "$OUTPUT" \
    "missing: Omarchy's initcpio rebuild hook disabled /etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook (haseen layer apply base)"
assert_contains "and so is the drop-in" "$OUTPUT" \
    "missing: haseen's splash kept over omarchy-splash /etc/mkinitcpio.conf.d/zz-haseen-splash.conf (haseen layer apply base)"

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
with="$(hooks_line)"
rm "$ROOT/etc/mkinitcpio.conf.d/zz-haseen-splash.conf"
assert_eq "without sway the baseline keeps plymouth, and the drop-in changes nothing" "$(hooks_line)" "$with"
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
make_root46 migrate
migrate46
assert_contains "so does a machine with Omarchy's packages" "$OUTPUT" "DRYRUN: sudo ln -sfT /dev/null"
put_dropin
mkdir -p "$ROOT/etc/pacman.d/hooks"
printf '[Trigger]\n' >"$ROOT/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook"
migrate46
assert_status "an override that is not haseen's does not fail the migration" 0 "$STATUS"
assert_contains "it is named" "$OUTPUT" "is not haseen's /dev/null link"
grep -qx '# haseen:seal run' "$MIGRATION" && sealrun=yes || sealrun=no
assert_eq "a first install runs it rather than sealing it" "yes" "$sealrun"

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
assert_status "guarded, it passes" 0 "$STATUS"
assert_contains "the override is reported" "$OUTPUT" \
    "omarchy initcpio hook=disabled (/etc/pacman.d/hooks/91-omarchy-initcpio-rebuild.hook -> /dev/null)"
assert_contains "and the drop-in" "$OUTPUT" "omarchy boot splash=kept out (/etc/mkinitcpio.conf.d/zz-haseen-splash.conf): plymouth stays in HOOKS"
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
