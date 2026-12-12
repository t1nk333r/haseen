# shellcheck shell=bash disable=SC2034  # SI_* constants are read by bin/haseen-installer
# system-install.sh — the pieces of `haseen installer` (plan 260): put CachyOS
# and haseen on an empty disk from the live ISO. Sourced, never executed.
#
# The installer runs as root on the live medium. It only lays down a CachyOS
# base (disk, LUKS, btrfs, pacstrap, Limine, the user) and leaves haseen's own
# install.sh to the first boot, where it runs as that user inside a real login
# session: the layers then see the system they were written for (a user bus,
# systemctl that starts things, makepkg that refuses root) instead of a
# chroot. Everything here that is not a probe goes through common.sh, so
# `--dry-run` prints the whole install and touches no disk.

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=layers.sh
source "$HASEEN_PATH/lib/layers.sh"
# shellcheck source=hardware.sh
source "$HASEEN_PATH/lib/hardware.sh"

# Where the new system is assembled. Not configurable: every path below is
# built from it, and a wrong value would format into a live tree.
SI_ROOT=/mnt
# The default layers install.sh applies (install.sh DEFAULT_LAYERS).
SI_DEFAULT_LAYERS="base chaotic omarchy-repo desktop theme flatpak shell console"
# The shortest disk passphrase accepted (owner, 2026-12-11, plan 265: was 8).
# cryptsetup itself sets no minimum here.
SI_LUKS_MIN=4
# Answers a config file may carry, and nothing else.
SI_KEYS=(disk wipe serial hostname username password encrypt luks_passphrase
    timezone keymap locale layers finish localpkgs kernel_params protect)

declare -gA SI=()

si_defaults() {
    SI=([encrypt]=yes [timezone]=UTC [keymap]=us [locale]=en_US.UTF-8
        [layers]="$SI_DEFAULT_LAYERS" [finish]=reboot [hostname]=haseen)
}

# si_load_config FILE — read key=value answers into SI. The file is parsed,
# never sourced: it carries passwords and may come from a USB stick.
si_load_config() {
    local line key value k known
    [[ -r $1 ]] || die "cannot read $1"
    while IFS= read -r line || [[ -n $line ]]; do
        line="${line%$'\r'}"
        [[ $line =~ ^[[:space:]]*(#|$) ]] && continue
        [[ $line == *=* ]] || die "$1: not key=value: $line"
        key="${line%%=*}"
        value="${line#*=}"
        known=false
        for k in "${SI_KEYS[@]}"; do [[ $k == "$key" ]] && known=true; done
        $known || die "$1: unknown key '$key' (known: ${SI_KEYS[*]})"
        SI[$key]="$value"
    done <"$1"
}

# Local packages (localpkgs=DIR, plan 262): package files installed with
# `pacman -U` after the base, held with IgnorePkg, and booted first when one
# is a kernel. si_read_local fills these from the directory.
SI_LOCAL_FILES=()
SI_LOCAL_NAMES=()
SI_LOCAL_KERNELS=()

# si_read_local — read each package's name from its .PKGINFO, and call it a
# kernel when it ships usr/lib/modules/*/vmlinuz (what the kernel install
# hooks look for). Reading only: a dry run probes the files too.
si_read_local() {
    local dir f name
    SI_LOCAL_FILES=() SI_LOCAL_NAMES=() SI_LOCAL_KERNELS=()
    [[ -n ${SI[localpkgs]:-} ]] || return 0
    dir="$(sysroot_path "${SI[localpkgs]}")"
    for f in "$dir"/*.pkg.tar.zst; do
        [[ -f $f ]] || continue
        name="$(bsdtar -xOf "$f" .PKGINFO | sed -n 's/^pkgname = //p' | head -1)"
        [[ $name =~ ^[a-z0-9@._+-]+$ ]] || die "$f: no package name in its .PKGINFO"
        SI_LOCAL_FILES+=("$f")
        SI_LOCAL_NAMES+=("$name")
        if bsdtar -tf "$f" | grep -qE '^usr/lib/modules/[^/]+/vmlinuz$'; then
            SI_LOCAL_KERNELS+=("$name")
        fi
    done
    ((${#SI_LOCAL_FILES[@]})) || die "${SI[localpkgs]} holds no *.pkg.tar.zst"
}

# si_part DISK N — the Nth partition's device: /dev/vda2, /dev/nvme0n1p2.
si_part() {
    if [[ $1 == *[0-9] ]]; then printf '%sp%s\n' "$1" "$2"; else printf '%s%s\n' "$1" "$2"; fi
}

# si_validate — refuse answers that would break the install or the system it
# makes, before anything is written. Prints every problem, then fails.
si_validate() {
    local errs=()
    si_check_disk_answers
    si_check_system_answers
    ((${#errs[@]} == 0)) && return 0
    printf 'Error: %s\n' "${errs[@]}" >&2
    return 1
}

# si_validate_disk / si_validate_system — one half each, for the terminal
# flow (bin/haseen-installer asks the disk first).
si_validate_disk() { si_validate_part si_check_disk_answers; }
si_validate_system() { si_validate_part si_check_system_answers; }
si_validate_part() {
    local errs=()
    "$1"
    ((${#errs[@]} == 0)) && return 0
    printf 'Error: %s\n' "${errs[@]}" >&2
    return 1
}

# The answers the disk needs (disk, encryption). Asked first at a terminal, so
# the base system installs while the rest are asked. Appends to errs.
si_check_disk_answers() {
    [[ ${SI[disk]:-} == /dev/* ]] || errs+=("disk must be a /dev path (got '${SI[disk]:-}')")
    case "${SI[encrypt]:-}" in
    yes) [[ ${#SI[luks_passphrase]} -ge $SI_LUKS_MIN ]] || errs+=("luks_passphrase needs at least $SI_LUKS_MIN characters") ;;
    no) ;;
    *) errs+=("encrypt must be yes or no") ;;
    esac
    # The extras a machine's preset file carries (plan 262). They shape the
    # base system, so they are checked with the disk.
    if [[ -n ${SI[localpkgs]:-} && ! -d $(sysroot_path "${SI[localpkgs]}") ]]; then
        errs+=("localpkgs '${SI[localpkgs]}' is not a directory")
    fi
    [[ ${SI[kernel_params]:-} =~ ^[A-Za-z0-9_.,:/=+-]*( [A-Za-z0-9_.,:/=+-]+)*$ ]] ||
        errs+=("kernel_params '${SI[kernel_params]}' may hold only plain words (no quotes or \$)")
    [[ ${SI[protect]:-} =~ ^[A-Za-z0-9_.-]*( [A-Za-z0-9_.-]+)*$ ]] ||
        errs+=("protect must be disk serials separated by spaces")
}

# Everything else: the system's settings, its user and the layers.
si_check_system_answers() {
    local layer
    [[ ${SI[hostname]:-} =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]] ||
        errs+=("hostname '${SI[hostname]:-}' is not a valid host name")
    if [[ ! ${SI[username]:-} =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]; then
        errs+=("username '${SI[username]:-}' must start with a letter and use a-z 0-9 _ -")
    elif getent_reserved "${SI[username]}"; then
        errs+=("username '${SI[username]}' is a system account")
    fi
    [[ -n ${SI[password]:-} ]] || errs+=("password is empty")
    [[ ${SI[timezone]} != *..* && -f $(sysroot_path "/usr/share/zoneinfo/${SI[timezone]}") ]] ||
        errs+=("unknown timezone '${SI[timezone]}'")
    [[ ${SI[keymap]} =~ ^[A-Za-z0-9_.-]+$ ]] || errs+=("keymap '${SI[keymap]}' is not a keymap name")
    grep -qxF "${SI[locale]} UTF-8" "$(sysroot_path /usr/share/i18n/SUPPORTED)" 2>/dev/null ||
        errs+=("locale '${SI[locale]}' is not a UTF-8 locale in /usr/share/i18n/SUPPORTED")
    for layer in ${SI[layers]}; do
        [[ $layer == vapt ]] && { errs+=("the vapt layer is not offered here; add it after install"); continue; }
        layer_exists "$layer" || errs+=("unknown layer '$layer'")
    done
    case "${SI[finish]}" in reboot | poweroff | none) ;; *) errs+=("finish must be reboot, poweroff or none") ;; esac
}

# getent_reserved NAME — NAME is an account the base system creates.
getent_reserved() {
    case "$1" in
    root | bin | daemon | mail | ftp | http | nobody | dbus | git | polkitd | rtkit | sddm | gdm | greeter)
        return 0 ;;
    esac
    [[ $1 == systemd-* ]]
}

# si_check_disk — the disk is a whole, unused disk that is not the live
# medium. These probes need the live kernel (lsblk, findmnt), so a dry run
# against a fixture skips them.
si_check_disk() {
    local disk="${SI[disk]}" type
    in_sysroot && return 0
    [[ -b $disk ]] || die "$disk is not a block device"
    type="$(lsblk -dno TYPE "$disk")"
    [[ $type == disk ]] || die "$disk is a $type, not a whole disk"
    if lsblk -rno MOUNTPOINTS "$disk" | grep -q .; then
        die "$disk has mounted partitions; unmount them (or pick another disk)"
    fi
    # archiso mounts its medium at /run/archiso/bootmnt.
    if findmnt -no SOURCE /run/archiso/bootmnt 2>/dev/null | grep -q "^$disk"; then
        die "$disk is the live medium"
    fi
    # A preset may list disks that are never to be erased (a backup, another
    # system), by serial so a renumbered device cannot slip past.
    local s serial_now
    serial_now="$(lsblk -dno SERIAL "$disk" | tr -d ' ')"
    for s in ${SI[protect]:-}; do
        [[ $s != "$serial_now" ]] ||
            die "$disk (serial $s) is protected by this machine's preset; nothing was changed"
    done
    if findmnt -rno TARGET "$SI_ROOT" >/dev/null 2>&1; then
        die "$SI_ROOT is already mounted; unmount it first"
    fi
    # Device names move between boots (an NVMe disk can be nvme1n1 on one
    # boot and nvme2n1 on the next); a serial in the answers pins the disk.
    if [[ -n ${SI[serial]:-} ]]; then
        local serial
        serial="$(lsblk -dno SERIAL "$disk" | tr -d ' ')"
        [[ $serial == "${SI[serial]}" ]] ||
            die "$disk has serial '${serial:-none}', not '${SI[serial]}'; nothing was changed"
    fi
}

# si_disk_report — the disk and everything on it, for the confirmation: a
# LUKS volume or a partition label there is the last chance to notice the
# wrong disk.
si_disk_report() {
    in_sysroot && { echo "  (the disk's contents are listed on a live system)"; return 0; }
    lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTLABEL,MODEL,SERIAL "${SI[disk]}" | sed 's/^/  /'
}

# si_check_host — UEFI only: Limine is installed as an EFI application.
si_check_host() {
    ((EUID == 0)) || in_sysroot || die "the installer runs as root on the live medium"
    [[ -d $(sysroot_path /sys/firmware/efi/efivars) ]] ||
        die "this machine booted without UEFI; the installer supports UEFI only"
    in_sysroot || require_cmds sgdisk cryptsetup mkfs.btrfs mkfs.fat pacstrap arch-chroot genfstab
}

# si_cpu_level — the highest x86-64 level CachyOS has repositories for that
# this CPU runs: v4, v3, or empty for the generic one. CachyOS's own
# installer asks the dynamic loader the same question.
si_cpu_level() {
    local out
    out="$("${SI_LDSO:-/lib/ld-linux-x86-64.so.2}" --help 2>/dev/null)" || return 0
    if grep -q 'x86-64-v4 (supported' <<<"$out"; then echo v4
    elif grep -q 'x86-64-v3 (supported' <<<"$out"; then echo v3
    fi
}

# si_pacman_conf LEVEL [HELD...] < pacman.conf — the live medium's
# pacman.conf with CachyOS's optimized repositories for LEVEL put first, as
# CachyOS's own installs carry them, and the local packages HELD under
# [options] so an update never replaces them. Without either it is passed
# through.
si_pacman_conf() {
    local level="$1" line done_=false
    shift
    while IFS= read -r line; do
        if (($# > 0)) && [[ $line == '[options]' ]]; then
            printf '%s\n# haseen installer: local packages, kept off updates (plan 262)\nIgnorePkg = %s\n' "$line" "$*"
            continue
        fi
        if [[ -n $level && $done_ == false && $line == '[cachyos]' ]]; then
            printf '[cachyos-%s]\nInclude = /etc/pacman.d/cachyos-%s-mirrorlist\n\n' "$level" "$level"
            printf '[cachyos-core-%s]\nInclude = /etc/pacman.d/cachyos-%s-mirrorlist\n\n' "$level" "$level"
            printf '[cachyos-extra-%s]\nInclude = /etc/pacman.d/cachyos-%s-mirrorlist\n\n' "$level" "$level"
            done_=true
        fi
        printf '%s\n' "$line"
    done
}

# linux-firmware is a meta package over one package per vendor. Its NVIDIA
# part (104 MiB, for nouveau) is dead weight on a machine with no NVIDIA GPU,
# so there the installer takes every other part instead (owner, 2026-12-11,
# "no nvidia stuff", plan 263). The list follows linux-firmware's
# dependencies; a part Arch adds later is not installed until listed here.
SI_FIRMWARE_PARTS=(amd amdgpu atheros broadcom cirrus intel mediatek other radeon realtek ti)
si_firmware() {
    if hw_probe_nvidia; then
        echo linux-firmware
    else
        printf 'linux-firmware-%s\n' "${SI_FIRMWARE_PARTS[@]}"
    fi
}

# The packages of the base system. haseen's layers bring the desktop at first
# boot; this is what a CachyOS console install has (inetutils: `hostname`,
# which omarchy-theme-set-herdr-machines calls), plus git for the checkout:
# cachyos-hooks brands os-release as CachyOS (its os-release.hook; without it
# haseen's preflight sees Arch, lab, plan 260), chwd installs the GPU drivers,
# and snapper, snap-pac and limine-snapper-sync give the snapshots and their
# boot entries a CachyOS install has (the base layer expects them, plan 003).
si_packages() {
    local firmware pkgs
    mapfile -t firmware < <(si_firmware)
    pkgs=(base base-devel linux-cachyos linux-cachyos-headers "${firmware[@]}"
        amd-ucode intel-ucode btrfs-progs dosfstools limine limine-mkinitcpio-hook
        cachyos-keyring cachyos-mirrorlist cachyos-v3-mirrorlist cachyos-v4-mirrorlist
        cachyos-settings cachyos-hooks chwd snapper snap-pac limine-snapper-sync
        networkmanager inetutils efibootmgr sudo git nano)
    [[ ${SI[encrypt]} == yes ]] && pkgs+=(cryptsetup)
    printf '%s\n' "${pkgs[@]}"
}

# The btrfs mount options, and the device btrfs is on.
SI_MOUNT_OPTS=noatime,compress=zstd:1
si_root_dev() {
    if [[ ${SI[encrypt]} == yes ]]; then echo /dev/mapper/root; else si_part "${SI[disk]}" 2; fi
}

# si_mkinitcpio_conf — a systemd initramfs; sd-encrypt asks for the LUKS
# passphrase. haseen's splash drop-in (zz-haseen-splash.conf) adds its hook
# to this list later.
si_mkinitcpio_conf() {
    local hooks="base systemd autodetect microcode modconf kms keyboard sd-vconsole block"
    [[ ${SI[encrypt]} == yes ]] && hooks+=" sd-encrypt"
    hooks+=" filesystems fsck"
    printf '# Written by haseen installer (plan 260).\nHOOKS=(%s)\n' "$hooks"
}

# si_cmdline LUKS_UUID — the kernel command line limine-entry-tool writes.
si_cmdline() {
    local root=()
    if [[ ${SI[encrypt]} == yes ]]; then
        root=("rd.luks.name=$1=root" root=/dev/mapper/root)
    else
        root=("root=UUID=$1")
    fi
    printf '%s rootflags=subvol=@ rw rootfstype=btrfs quiet%s\n' "${root[*]}" "${SI[kernel_params]:+ ${SI[kernel_params]}}"
}

# si_limine_default CMDLINE — /etc/default/limine for limine-mkinitcpio-hook,
# in the layout CachyOS and Omarchy write (boot.sh reads KERNEL_CMDLINE from
# it, plan 104).
# A local kernel (plan 262) boots before CachyOS's.
si_limine_default() {
    local first=''
    ((${#SI_LOCAL_KERNELS[@]})) && first="$(printf '%s, ' "${SI_LOCAL_KERNELS[@]}")"
    cat <<EOF
# Written by haseen installer (plan 260). limine-update reads it.
ESP_PATH="/boot"
KERNEL_CMDLINE[default]="$1"
BOOT_ORDER="${first}linux-cachyos, linux-cachyos-*, *, *fallback, Snapshots"
EOF
}

# The first boot: tty1 logs the user in once and runs install.sh in that
# session (si_firstboot_*). The script and the profile hook live in the tree.
SI_FIRSTBOOT_CONF=/var/lib/haseen/firstboot.conf
SI_FIRSTBOOT_BIN=/usr/local/lib/haseen/firstboot
SI_FIRSTBOOT_PROFILE=/etc/profile.d/haseen-firstboot.sh
SI_FIRSTBOOT_GETTY=/etc/systemd/system/getty@tty1.service.d/haseen-firstboot.conf
SI_FIRSTBOOT_SUDOERS=/etc/sudoers.d/90-haseen-firstboot

si_firstboot_conf() {
    printf '# haseen first boot (plan 260). Removed when install.sh succeeds.\n'
    printf 'user=%s\nlayers=%s\n' "${SI[username]}" "${SI[layers]}"
}

si_getty_dropin() {
    cat <<EOF
# haseen first boot (plan 260): log ${SI[username]} in on tty1 once, so
# install.sh runs in a real session. Removed when the first boot finishes.
[Service]
ExecStart=
ExecStart=-/sbin/agetty -o '-p -f -- \\\\u' --noclear --autologin ${SI[username]} %I \$TERM
EOF
}

si_sudoers_firstboot() {
    printf '# haseen first boot (plan 260): install.sh runs unattended. Removed after.\n'
    printf '%s ALL=(ALL:ALL) NOPASSWD: ALL\n' "${SI[username]}"
}
