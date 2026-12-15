# shellcheck shell=bash
# haseen:covers bin/haseen-boot-into bin/haseen-system tests/fixtures/boot-into/**
# haseen:covers share/haseen/shell/plugins/haseen.menu/Panel.qml
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Reboot into… (plan 302): what the next boot can start, read from
# efibootmgr, bootctl and the Boot Loader Interface's EFI variables (Limine's
# and systemd-boot's); the exact commands a dry run plans; a reboot that does
# not start clearing what was set; nothing offered without UEFI.
sandbox boot-into

FIX="$FIXTURES/boot-into"
LOADER=4a67b082-0a4c-41cf-b6c7-440b29bb8c4f
GLOBAL=8be4df61-93ca-11d2-aa0d-00e098032b8c
sysroot="$SANDBOX/sysroot"
vars="$sysroot/sys/firmware/efi/efivars"
export HASEEN_SYSROOT="$sysroot"
export HASEEN_BOOT_FIXTURE="$FIX/efibootmgr.txt"
LOG="$SANDBOX/argv.log"

# efivar_bytes NAME BYTES… — an EFI variable: 4 attribute bytes, then BYTES.
efivar_bytes() {
    local name="$1" b
    shift
    {
        printf '\x07\x00\x00\x00'
        for b in "$@"; do printf "\\x$b"; done
    } >"$vars/$name"
}
# efivar_strings NAME < lines — the UTF-16LE, NUL-separated strings a boot
# loader writes (LoaderEntries, LoaderInfo, LoaderEntrySelected).
efivar_strings() {
    {
        printf '\x07\x00\x00\x00'
        while IFS= read -r line; do printf '%s\0' "$line"; done | iconv -f UTF-8 -t UTF-16LE
    } >"$vars/$1"
}
# machine LOADER-NAME FEATURE-BYTE SELECTED — a UEFI machine running a boot
# loader that reports these Boot Loader Interface variables.
machine() {
    rm -rf "$sysroot"
    mkdir -p "$vars"
    efivar_bytes "OsIndicationsSupported-$GLOBAL" 1f 00 00 00 00 00 00 00
    echo "$1" | efivar_strings "LoaderInfo-$LOADER"
    efivar_bytes "LoaderFeatures-$LOADER" "$2" 20 00 00 00 00 00 00
    echo "$3" | efivar_strings "LoaderEntrySelected-$LOADER"
}

stub efibootmgr 'cat "$HASEEN_BOOT_FIXTURE"'
# A user's bootctl cannot read the ESP: it fails, and the variables answer.
stub bootctl 'echo "Failed to open /boot/loader/loader.conf: Permission denied" >&2; exit 1'

# --- Limine with its one-shot entry (the owner's machines) ------------------
# Limine 12 reports 0x0f in LoaderFeatures' first byte: bit 3 is the one-shot.
machine "Limine 12.11.3" 0f CachyOS.linux-cachyos
efivar_strings "LoaderEntries-$LOADER" <"$FIX/limine-entries.txt"

capture haseen boot into --json
json="$OUTPUT"
assert_status "Limine: the list reads" 0 "$STATUS"
assert_eq "Limine: the loader is named" "Limine 12.11.3" "$(jq -r .loader <<<"$json")"
assert_eq "Limine: its one-shot entry is seen" true "$(jq -r .oneShot <<<"$json")"
assert_eq "firmware setup is offered where the firmware reports it" true "$(jq -r .firmware <<<"$json")"
assert_eq "every entry, in order: firmware, EFI, loader" \
    "firmware efi:0000 efi:0003 efi:0004 loader:CachyOS.linux-cachyos-lts loader:CachyOS.Snapshots.42-----2026-12-11-06-09-01.linux-cachyos loader:CachyOS.Snapshots.41-----2026-12-11-06-08-46.linux-cachyos loader:Windows 11" \
    "$(jq -r '[.entries[].id] | join(" ")' <<<"$json")"
assert_eq "efibootmgr: the running entry (Limine) is left out" "" "$(jq -r '.entries[] | select(.id == "efi:0001") | .id' <<<"$json")"
assert_eq "efibootmgr: an inactive entry is left out" "" "$(jq -r '.entries[] | select(.label == "Setup") | .id' <<<"$json")"
assert_eq "efibootmgr: the label stops at the tab" "Windows Boot Manager" "$(jq -r '.entries[] | select(.id == "efi:0000") | .label' <<<"$json")"
assert_eq "efibootmgr: a removable slot behind \"UEFI: \" is noise" true "$(jq -r '.entries[] | select(.id == "efi:0004") | .noise' <<<"$json")"
assert_eq "Limine: the running entry is left out" "" "$(jq -r '.entries[] | select(.id == "loader:CachyOS.linux-cachyos") | .id' <<<"$json")"
assert_eq "Limine: limine-snapper-sync's snapshots are marked" 2 "$(jq '[.entries[] | select(.snapshot)] | length' <<<"$json")"

capture haseen boot into
assert_contains "the list shows firmware setup" "$OUTPUT" "Firmware setup"
assert_contains "the list shows another OS's boot manager" "$OUTPUT" "efi:0000"
assert_contains "the list shows a Limine entry" "$OUTPUT" "loader:CachyOS.linux-cachyos-lts"
assert_not_contains "the list hides snapshots" "$OUTPUT" "Snapshots"
assert_not_contains "the list hides removable slots" "$OUTPUT" "SanDisk"
capture haseen boot into --list --all
assert_contains "--all shows snapshots" "$OUTPUT" "loader:CachyOS.Snapshots.42"
assert_contains "--all shows removable slots" "$OUTPUT" "SanDisk"

capture haseen boot into --available
assert_status "--available: something to reboot into" 0 "$STATUS"

# --- the exact commands a dry run plans -------------------------------------
capture haseen boot into firmware --dry-run --yes
assert_dry_pure "firmware dry run" "$OUTPUT"
assert_contains "firmware: systemctl reboot --firmware-setup" "$OUTPUT" "DRYRUN: systemctl reboot --firmware-setup"
assert_contains "firmware: cleared through logind if the reboot fails" "$OUTPUT" \
    "DRYRUN: busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager SetRebootToFirmwareSetup b false"

capture haseen boot into efi:0000 --dry-run --yes
assert_dry_pure "EFI dry run" "$OUTPUT"
assert_contains "EFI: BootNext through polkit" "$OUTPUT" "DRYRUN: pkexec efibootmgr --bootnext 0000"
assert_contains "EFI: then a plain reboot" "$OUTPUT" "DRYRUN: systemctl reboot"
assert_contains "EFI: BootNext deleted if the reboot fails" "$OUTPUT" "DRYRUN: pkexec efibootmgr --delete-bootnext"
assert_not_contains "EFI: never sudo, from the desktop" "$OUTPUT" "sudo"

capture haseen boot into "loader:CachyOS.linux-cachyos-lts" --dry-run --yes
assert_dry_pure "Limine dry run" "$OUTPUT"
assert_contains "Limine: logind's one-shot entry" "$OUTPUT" "DRYRUN: systemctl reboot --boot-loader-entry=CachyOS.linux-cachyos-lts"
assert_contains "Limine: the one-shot cleared if the reboot fails" "$OUTPUT" "SetRebootToBootLoaderEntry s"
assert_not_contains "Limine: no BootNext" "$OUTPUT" "efibootmgr"

capture haseen boot into 0003 --dry-run --yes
assert_contains "a bare Boot#### id is an EFI entry" "$OUTPUT" "DRYRUN: pkexec efibootmgr --bootnext 0003"
capture haseen boot into "windows boot manager" --dry-run --yes
assert_contains "a label names an entry, case-blind" "$OUTPUT" "DRYRUN: pkexec efibootmgr --bootnext 0000"
capture haseen boot into efi:0000 --label "Fedora" --dry-run --yes
assert_status "a renumbered entry is refused" 1 "$STATUS"
assert_contains "the refusal says what the id is now" "$OUTPUT" "is now 'Windows Boot Manager'"
capture haseen boot into efi:0001 --dry-run --yes
assert_status "the running entry cannot be chosen" 1 "$STATUS"
capture haseen boot into --bogus
assert_status "an unknown flag is a usage error" 2 "$STATUS"
capture haseen system shutdown --firmware-setup --dry-run
assert_status "the one-shot flags are reboot's only" 2 "$STATUS"

# --- Limine without the one-shot: its menu only as a whole EFI entry --------
machine "Limine 8.0.0" 07 CachyOS.linux-cachyos
efivar_strings "LoaderEntries-$LOADER" <"$FIX/limine-entries.txt"
capture haseen boot into --json
assert_eq "no one-shot bit, no loader entries" "0 false" \
    "$(jq -r '"\([.entries[] | select(.kind == "loader")] | length) \(.oneShot)"' <<<"$OUTPUT")"
capture haseen boot into
assert_contains "the list says why" "$OUTPUT" "Limine 8.0.0 takes no one-shot entry"

# --- systemd-boot: its entries from bootctl list ----------------------------
machine "systemd-boot 262.2-1-arch" 7f arch.conf
stub bootctl "cat '$FIX/bootctl-list.json'"
capture haseen boot into --json
json="$OUTPUT"
assert_eq "systemd-boot: its entries, by bootctl's titles" \
    "loader:arch-fallback.conf=Arch Linux (fallback initramfs)|loader:auto-windows=Windows Boot Manager" \
    "$(jq -r '[.entries[] | select(.kind == "loader") | "\(.id)=\(.label)"] | join("|")' <<<"$json")"
capture haseen boot into loader:auto-windows --dry-run --yes
assert_contains "systemd-boot: systemctl reboot --boot-loader-entry" "$OUTPUT" "DRYRUN: systemctl reboot --boot-loader-entry=auto-windows"

# --- a reboot that does not start clears what was set -----------------------
# pkexec runs its command; systemctl refuses the reboot (a canceled polkit
# prompt, an inhibitor); efibootmgr, busctl and systemctl log their argv.
machine "Limine 12.11.3" 0f CachyOS.linux-cachyos
efivar_strings "LoaderEntries-$LOADER" <"$FIX/limine-entries.txt"
stub bootctl 'exit 1'
: >"$LOG"
stub pkexec "printf 'pkexec|%s\n' \"\$*\" >>'$LOG'; exec \"\$@\""
stub efibootmgr "[ \$# -eq 0 ] && exec cat '$FIX/efibootmgr.txt'; printf 'efibootmgr|%s\n' \"\$*\" >>'$LOG'"
stub busctl "printf 'busctl|%s\n' \"\$*\" >>'$LOG'; case \"\$*\" in *CanReboot*) echo 's \"yes\"' ;; esac"
stub systemctl "printf 'systemctl|%s\n' \"\$*\" >>'$LOG'; case \"\$1\" in is-system-running) echo running ;; reboot) echo 'Access denied' >&2; exit 1 ;; esac"
capture haseen boot into efi:0000 --yes
assert_status "a canceled reboot is an error" 1 "$STATUS"
assert_contains "it says nothing stays set" "$OUTPUT" "nothing stays set for the next boot"
assert_eq "BootNext set, the reboot refused, BootNext deleted" \
    "pkexec|efibootmgr --bootnext 0000;efibootmgr|--bootnext 0000;systemctl|reboot;systemctl|is-system-running;pkexec|efibootmgr --delete-bootnext;efibootmgr|--delete-bootnext" \
    "$(grep -v CanReboot "$LOG" | paste -sd';')"

: >"$LOG"
capture haseen boot into loader:CachyOS.linux-cachyos-lts --yes
assert_status "a canceled loader reboot is an error" 1 "$STATUS"
assert_contains "the loader one-shot is cleared through logind" "$(cat "$LOG")" \
    "busctl|call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager SetRebootToBootLoaderEntry s "
assert_not_contains "no root step for a loader entry" "$(cat "$LOG")" "pkexec"

: >"$LOG"
capture haseen boot into firmware --yes
assert_contains "firmware setup is cleared through logind" "$(cat "$LOG")" "SetRebootToFirmwareSetup b false"

# A system already going down keeps what it was given.
: >"$LOG"
stub systemctl "printf 'systemctl|%s\n' \"\$*\" >>'$LOG'; case \"\$1\" in is-system-running) echo stopping ;; reboot) exit 1 ;; esac"
capture haseen boot into efi:0000 --yes
assert_not_contains "a stopping system keeps BootNext" "$(cat "$LOG")" "--delete-bootnext"

# logind will not reboot: nothing is set at all.
: >"$LOG"
stub busctl "printf 'busctl|%s\n' \"\$*\" >>'$LOG'; echo 's \"no\"'"
capture haseen boot into efi:0000 --yes
assert_status "a reboot logind refuses is refused first" 1 "$STATUS"
assert_not_contains "and BootNext is never written" "$(cat "$LOG")" "efibootmgr"

# The reboot starts: nothing is cleared.
: >"$LOG"
stub busctl "printf 'busctl|%s\n' \"\$*\" >>'$LOG'; echo 's \"yes\"'"
stub systemctl "printf 'systemctl|%s\n' \"\$*\" >>'$LOG'"
capture haseen boot into efi:0000 --yes
assert_status "a reboot that starts exits 0" 0 "$STATUS"
assert_contains "it rebooted" "$(cat "$LOG")" "systemctl|reboot"
assert_not_contains "and kept BootNext" "$(cat "$LOG")" "--delete-bootnext"

# --- hidden when useless ----------------------------------------------------
rm -rf "$sysroot"
mkdir -p "$sysroot/sys/firmware"
capture haseen boot into --available
assert_status "no UEFI: --available says no" 3 "$STATUS"
capture haseen boot into --json
assert_eq "no UEFI: noEfi and no entries" "noEfi 0" "$(jq -r '"\(.status) \(.entries | length)"' <<<"$OUTPUT")"
capture haseen boot into firmware --dry-run --yes
assert_status "no UEFI: nothing to reboot into" 3 "$STATUS"

# UEFI, but only the running system and no firmware setup bit.
mkdir -p "$vars"
printf 'BootCurrent: 0001\nBoot0001* Limine\tHD(1)\nBoot0004* UEFI: USB Stick\tUSB(1)\n' >"$SANDBOX/lonely.txt"
export HASEEN_BOOT_FIXTURE="$SANDBOX/lonely.txt"
stub efibootmgr 'cat "$HASEEN_BOOT_FIXTURE"'
capture haseen boot into --available
assert_status "nothing listable but noise: --available says no" 1 "$STATUS"

# --- the menu's provider rows (System › Reboot Into…) -----------------------
QS_BIN=${QS_BIN:-/usr/bin/qs}
if [[ ! -x $QS_BIN ]]; then
    echo "  skip: qs missing; the menu's Reboot Into… rows not built" >&2
else
    harness="$SANDBOX/shell"
    mkdir -p "$harness"
    for module in Haseen Compat Ui Commons; do
        ln -s "$HASEEN_PATH/shell/$module" "$harness/$module"
    done
    ln -s "$HASEEN_PATH/shell/plugins" "$harness/plugins"
    machine "Limine 12.11.3" 0f CachyOS.linux-cachyos
    efivar_strings "LoaderEntries-$LOADER" <"$FIX/limine-entries.txt"
    export HASEEN_BOOT_FIXTURE="$FIX/efibootmgr.txt"
    stub efibootmgr 'cat "$HASEEN_BOOT_FIXTURE"'
    HASEEN_SYSROOT="$sysroot" haseen boot into --json >"$SANDBOX/into.json"
    cat >"$harness/shell.qml" <<QML
import QtQuick
import Quickshell
import Quickshell.Io
import "plugins/haseen.menu" as Menu

ShellRoot {
    Menu.Panel {
        id: menu
        pluginId: "haseen.menu"
    }
    FileView {
        id: listing
        path: "$SANDBOX/into.json"
        blockLoading: true
    }
    Component.onCompleted: {
        const rows = menu.rebootIntoRows("system.reboot-into", listing.text());
        console.warn("RESULT " + JSON.stringify(rows.map(r => ({ id: r.id, parent: r.parent, kind: r.kind, label: r.label, title: r.title, action: r.action }))));
        Qt.quit();
    }
}
QML
    capture env QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout 60 "$QS_BIN" -p "$harness"
    RESULT="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | head -1)"
    assert_eq "menu: one submenu per entry, snapshots and slots left out" \
        "firmware efi-0000 efi-0003 loader-cachyos-linux-cachyos-lts loader-windows-11" \
        "$(jq -r '[.[] | select(.kind == "menu") | .id | ltrimstr("system.reboot-into.")] | join(" ")' <<<"${RESULT:-[]}")"
    assert_eq "menu: the submenu asks the question" "Reboot into Windows Boot Manager?" \
        "$(jq -r '.[] | select(.id == "system.reboot-into.efi-0000") | .title' <<<"${RESULT:-[]}")"
    assert_eq "menu: its one row reboots, the id and label quoted" \
        "haseen boot into 'efi:0000' --label 'Windows Boot Manager' --yes" \
        "$(jq -r '.[] | select(.parent == "system.reboot-into.efi-0000") | .action' <<<"${RESULT:-[]}")"
    assert_eq "menu: a label with a space stays one word" \
        "haseen boot into 'loader:Windows 11' --label 'Windows 11' --yes" \
        "$(jq -r '.[] | select(.parent == "system.reboot-into.loader-windows-11") | .action' <<<"${RESULT:-[]}")"
    assert_eq "menu: firmware setup by its own name" "Firmware setup" \
        "$(jq -r '.[] | select(.id == "system.reboot-into.firmware") | .label' <<<"${RESULT:-[]}")"
fi
