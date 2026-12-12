# shellcheck shell=bash
# haseen:covers bin/haseen-installer share/haseen/lib/system-install.sh
# haseen:covers share/haseen/installer/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Plan 260: `haseen installer` puts CachyOS and haseen on one disk from the
# live ISO, and the first boot runs install.sh as the new user. Every run here
# is a dry run against a fake live system: nothing may touch a disk, and the
# passwords never reach the output.
sandbox installer

live() { # a UEFI live system with CachyOS's pacman.conf
    local r="$SANDBOX/live"
    rm -rf "$r"
    mkdir -p "$r/sys/firmware/efi/efivars" "$r/usr/share/zoneinfo/Asia" "$r/usr/share/i18n" "$r/etc"
    : >"$r/usr/share/zoneinfo/UTC"
    : >"$r/usr/share/zoneinfo/Asia/Riyadh"
    printf 'en_US.UTF-8 UTF-8\nar_SA.UTF-8 UTF-8\nen_US ISO-8859-1\n' >"$r/usr/share/i18n/SUPPORTED"
    printf '[options]\nArchitecture = auto\n\n[cachyos]\nInclude = /etc/pacman.d/cachyos-mirrorlist\n\n[core]\nInclude = /etc/pacman.d/mirrorlist\n' >"$r/etc/pacman.conf"
    export HASEEN_SYSROOT="$r"
}
cpu() { # LEVEL: what the dynamic loader says this CPU supports
    local lines='  x86-64-v2 (supported, searched)'
    [[ $1 == v3 || $1 == v4 ]] && lines+=$'\n  x86-64-v3 (supported, searched)'
    [[ $1 == v4 ]] && lines+=$'\n  x86-64-v4 (supported, searched)'
    printf '#!/bin/sh\ncat <<"X"\n%s\nX\n' "$lines" >"$SANDBOX/ldso"
    chmod +x "$SANDBOX/ldso"
    export SI_LDSO="$SANDBOX/ldso"
}
conf() { # KEY=VALUE... over a complete answer set
    local f="$SANDBOX/install.conf"
    printf '%s\n' disk=/dev/nvme0n1 wipe=/dev/nvme0n1 hostname=lab username=sara \
        'password=pw-Secret-1' 'luks_passphrase=disk Secret 22' timezone=Asia/Riyadh \
        finish=poweroff "$@" >"$f"
    echo "$f"
}

# --- an encrypted install on an NVMe disk, CPU with x86-64-v3 ----------------
live
cpu v3
capture haseen-installer --config "$(conf)" --yes --dry-run
assert_status "the dry run succeeds" 0 "$STATUS"
assert_dry_pure "encrypted install" "$OUTPUT"
assert_contains "it wipes the named disk" "$OUTPUT" "sgdisk --zap-all /dev/nvme0n1"
assert_contains "NVMe partitions take a p" "$OUTPUT" "mkfs.fat -F32 -n EFI /dev/nvme0n1p1"
assert_contains "LUKS2 on the second partition" "$OUTPUT" "luksFormat --type luks2 --batch-mode --label cryptroot --key-file=- /dev/nvme0n1p2"
assert_contains "btrfs goes on the opened mapping" "$OUTPUT" "mkfs.btrfs -f -L root /dev/mapper/root"
assert_contains "the root subvolume is mounted" "$OUTPUT" "subvol=@ /dev/mapper/root /mnt"
assert_contains "sd-encrypt is in the initramfs" "$OUTPUT" "block sd-encrypt filesystems"
assert_contains "Limine unlocks the LUKS volume" "$OUTPUT" 'KERNEL_CMDLINE[default]="rd.luks.name=<uuid-of-/dev/nvme0n1p2>=root root=/dev/mapper/root rootflags=subvol=@'
assert_contains "the v3 repositories come first" "$OUTPUT" "[cachyos-v3]"
v3_line="$(grep -n 'cachyos-core-v3\]' <<<"$OUTPUT" | head -1 | cut -d: -f1)"
generic_line="$(grep -n '| \[cachyos\]' <<<"$OUTPUT" | head -1 | cut -d: -f1)"
assert_eq "before the generic one" 1 "$((v3_line < generic_line))"
assert_contains "pacstrap installs the CachyOS kernel" "$OUTPUT" "pacstrap -K -P /mnt base base-devel linux-cachyos"
assert_contains "and cryptsetup with it" "$OUTPUT" " cryptsetup"
assert_contains "no NVIDIA GPU: the firmware parts" "$OUTPUT" "linux-firmware-amdgpu linux-firmware-atheros"
assert_not_contains "without the NVIDIA part" "$OUTPUT" "linux-firmware-nvidia"
assert_not_contains "or the meta package that pulls it" "$OUTPUT" "linux-firmware "
assert_contains "the user is in wheel" "$OUTPUT" "useradd -m -G wheel -s /bin/bash sara"
assert_contains "root is locked" "$OUTPUT" "passwd -l root"
assert_not_contains "the password never shows" "$OUTPUT" "pw-Secret-1"
assert_not_contains "nor the disk passphrase" "$OUTPUT" "disk Secret 22"
assert_contains "the checkout becomes haseen's own copy" "$OUTPUT" "sara/.local/share/haseen/checkout"
assert_contains "the first boot logs sara in on tty1" "$OUTPUT" "--autologin sara %I"
assert_contains "with the default layers" "$OUTPUT" "layers=base chaotic omarchy-repo desktop theme flatpak shell console"
assert_contains "and a passwordless rule for that run" "$OUTPUT" "sara ALL=(ALL:ALL) NOPASSWD: ALL"
assert_contains "CachyOS branding and drivers" "$OUTPUT" "cachyos-hooks chwd snapper snap-pac limine-snapper-sync"
assert_contains "chwd picks the drivers" "$OUTPUT" "arch-chroot /mnt chwd -a"
assert_contains "snapper gets its root config" "$OUTPUT" "snapper --no-dbus -c root create-config /"
assert_contains "and @snapshots goes back over its nested subvolume" "$OUTPUT" "subvol=@snapshots /dev/mapper/root /mnt/.snapshots"
assert_contains "snapshot boot entries follow" "$OUTPUT" "enable limine-snapper-sync.service snapper-cleanup.timer"
assert_contains "Limine's entry is written after the branding" "$OUTPUT" "rm -f /mnt/boot/limine.conf"
assert_contains "the mapping closes" "$OUTPUT" "cryptsetup close root"
assert_contains "and the machine powers off as asked" "$OUTPUT" "systemctl poweroff"

# --- unencrypted, generic CPU ---------------------------------------------------
cpu v2
capture haseen-installer --config "$(conf disk=/dev/vda wipe=/dev/vda encrypt=no)" --yes --dry-run
assert_status "unencrypted dry run succeeds" 0 "$STATUS"
assert_dry_pure "unencrypted install" "$OUTPUT"
assert_not_contains "no LUKS" "$OUTPUT" "luksFormat"
assert_contains "btrfs on the partition itself" "$OUTPUT" "mkfs.btrfs -f -L root /dev/vda2"
assert_contains "the root is found by UUID" "$OUTPUT" "root=UUID=<uuid-of-/dev/vda2>"
assert_not_contains "no sd-encrypt hook" "$OUTPUT" "sd-encrypt"
assert_not_contains "no optimized repositories" "$OUTPUT" "cachyos-v"$'3]'
assert_contains "generic repositories" "$OUTPUT" "CachyOS repositories: generic x86-64"
assert_contains "@snapshots comes back on the partition" "$OUTPUT" "subvol=@snapshots /dev/vda2 /mnt/.snapshots"

# --- an NVIDIA GPU keeps the whole of linux-firmware (plan 263) ----------------
gpu="$HASEEN_SYSROOT/sys/bus/pci/devices/0000:01:00.0"
mkdir -p "$gpu"
echo 0x10de >"$gpu/vendor"
echo 0x030000 >"$gpu/class"
echo 0x2684 >"$gpu/device"
capture haseen-installer --config "$(conf disk=/dev/vda wipe=/dev/vda encrypt=no)" --yes --dry-run
assert_status "NVIDIA dry run succeeds" 0 "$STATUS"
assert_contains "the meta package with an NVIDIA GPU" "$OUTPUT" "linux-cachyos-headers linux-firmware amd-ucode"
assert_not_contains "not the parts" "$OUTPUT" "linux-firmware-amdgpu"
rm -rf "$HASEEN_SYSROOT/sys/bus"

# --- at a terminal: the disk first, the rest while the base system installs --
cpu v4
stub lsblk 'echo "/dev/vda 40G QEMU HARDDISK"'
stub timedatectl 'printf "UTC\nAsia/Riyadh\n"'
# gum answers by question; each question is logged in the order asked.
stub gum '
printf "%s\n" "$*" >>"'"$SANDBOX"'/gum.log"
case "$*" in
choose\ --header\ Disk*) echo "/dev/vda 40G QEMU HARDDISK" ;;
choose*) echo ai ;;
confirm*) exit 0 ;;
*--password*Disk*) printf %s "disk-Pass-99" ;;
*--password*) printf %s "user-Pass-7" ;;
*Computer\ name*) echo tty-lab ;;
*user\ name*) echo noor ;;
*keymap*) echo us ;;
filter*) echo Asia/Riyadh ;;
style*) ;;
esac'
: >"$SANDBOX/gum.log"
capture haseen-installer --dry-run
assert_status "the terminal flow succeeds" 0 "$STATUS"
assert_dry_pure "terminal install" "$OUTPUT"
first_q="$(grep -v '^style' "$SANDBOX/gum.log" | head -3 | paste -sd'|')"
assert_contains "the disk is asked first" "$first_q" "choose --header Disk to erase"
assert_contains "then its encryption" "$first_q" "confirm --default=yes Encrypt the disk"
partition_line="$(grep -n 'sgdisk --zap-all /dev/vda' <<<"$OUTPUT" | cut -d: -f1)"
user_line="$(grep -n 'useradd' <<<"$OUTPUT" | cut -d: -f1)"
assert_eq "the disk work comes before the user's" 1 "$((partition_line < user_line))"
assert_contains "the answers asked later are used" "$OUTPUT" "useradd -m -G wheel -s /bin/bash noor"
assert_contains "the picked layer joins the defaults" "$OUTPUT" "layers=base chaotic omarchy-repo desktop theme flatpak shell console ai"
assert_contains "the host name asked later" "$OUTPUT" "| tty-lab"
assert_not_contains "no password shows" "$OUTPUT" "user-Pass-7"
assert_not_contains "no passphrase shows" "$OUTPUT" "disk-Pass-99"

# Plan 265: a disk passphrase of 4 characters is enough. The rule is not shown
# up front; a shorter one is refused at once, before it is typed again.
stub gum '
printf "%s\n" "$*" >>"'"$SANDBOX"'/gum.log"
case "$*" in
choose\ --header\ Disk*) echo "/dev/vda 40G QEMU HARDDISK" ;;
choose*) echo ai ;;
confirm*) exit 0 ;;
*--password*Disk\ passphrase\ \(again\)*) printf %s "abcd" ;;
*--password*Disk*) n=$(cat "'"$SANDBOX"'/disk-tries" 2>/dev/null || echo 0); echo $((n + 1)) >"'"$SANDBOX"'/disk-tries"
    if ((n == 0)); then printf %s "abc"; else printf %s "abcd"; fi ;;
*--password*) printf %s "user-Pass-7" ;;
*Computer\ name*) echo tty-lab ;;
*user\ name*) echo noor ;;
*keymap*) echo us ;;
filter*) echo Asia/Riyadh ;;
style*) ;;
esac'
: >"$SANDBOX/gum.log"; rm -f "$SANDBOX/disk-tries"
capture haseen-installer --dry-run
assert_status "a 4-character disk passphrase is accepted" 0 "$STATUS"
disk_qs="$(grep -- '--password --placeholder Disk' "$SANDBOX/gum.log")"
assert_not_contains "the rule is not shown up front" "$disk_qs" "characters"
assert_contains "a shorter one is refused at once" "$(cat "$SANDBOX/gum.log")" "Needs at least 4 characters; try again."
assert_eq "it is asked again, and confirmed once" "Disk passphrase|Disk passphrase|Disk passphrase (again)" \
    "$(sed -n 's/^input --password --placeholder //p' <<<"$disk_qs" | paste -sd'|')"
rm -f "$SANDBOX/disk-tries"
rm -f "$SANDBOX/stubs/gum" "$SANDBOX/stubs/lsblk" "$SANDBOX/stubs/timedatectl"

# --- a machine's preset: local packages, kernel parameters, protected disks --
# Plan 262: a patched kernel shipped on the ISO is installed after the base,
# held with IgnorePkg and booted first; protected serials are never offered.
pkgs="$HASEEN_SYSROOT/opt/haseen-local/pkgs"
mkdir -p "$pkgs"
: >"$pkgs/linux-7.3.7.arch1-1-x86_64.pkg.tar.zst"
: >"$pkgs/linux-headers-7.3.7.arch1-1-x86_64.pkg.tar.zst"
stub bsdtar '
case "$*" in
-xOf*linux-headers-*) echo "pkgname = linux-headers" ;;
-xOf*) printf "pkgbase = linux\npkgname = linux\n" ;;
-tf*linux-headers-*) echo usr/lib/modules/7.3.7-arch1-1/build/Makefile ;;
-tf*) printf "usr/lib/modules/7.3.7-arch1-1/modules.order\nusr/lib/modules/7.3.7-arch1-1/vmlinuz\n" ;;
esac'
capture haseen-installer --config "$(conf localpkgs=/opt/haseen-local/pkgs kernel_params=amdgpu.runpm=0 protect='TESTSERIAL0990 TESTSERIAL0500')" --yes --dry-run
assert_status "a preset's extras are accepted" 0 "$STATUS"
assert_dry_pure "local packages" "$OUTPUT"
assert_contains "the summary names them" "$OUTPUT" "local     linux linux-headers (held; boots first: linux)"
assert_contains "they are held from updates" "$OUTPUT" "| IgnorePkg = linux linux-headers"
assert_contains "the local kernel boots first" "$OUTPUT" 'BOOT_ORDER="linux, linux-cachyos, '
assert_contains "the kernel parameter joins the command line" "$OUTPUT" "rootfstype=btrfs quiet amdgpu.runpm=0\""
assert_contains "the files go to pacman's cache on the new system" "$OUTPUT" "linux-headers-7.3.7.arch1-1-x86_64.pkg.tar.zst /mnt/var/cache/pacman/pkg/"
assert_contains "and pacman installs them there" "$OUTPUT" "arch-chroot /mnt pacman -U --noconfirm /var/cache/pacman/pkg/linux-7.3.7.arch1-1-x86_64.pkg.tar.zst /var/cache/pacman/pkg/linux-headers-7.3.7.arch1-1-x86_64.pkg.tar.zst"
local_line="$(grep -n 'pacman -U' <<<"$OUTPUT" | cut -d: -f1)"
pacstrap_line="$(grep -n 'pacstrap -K' <<<"$OUTPUT" | cut -d: -f1)"
limine_line="$(grep -n 'limine-update' <<<"$OUTPUT" | tail -1 | cut -d: -f1)"
assert_eq "after the base system" 1 "$((pacstrap_line < local_line))"
assert_eq "and before Limine's entries are written" 1 "$((local_line < limine_line))"
capture haseen-installer --config "$(conf)" --yes --dry-run
assert_not_contains "without a preset nothing is held" "$OUTPUT" "IgnorePkg"
capture haseen-installer --config "$(conf localpkgs=/opt/none 'kernel_params=quiet "$(id)"' 'protect=a;b')" --yes --dry-run
assert_status "bad extras refuse" 1 "$STATUS"
assert_contains "a missing package directory" "$OUTPUT" "localpkgs '/opt/none' is not a directory"
assert_contains "quotes in kernel parameters" "$OUTPUT" "kernel_params 'quiet"
assert_contains "a protect list that is not serials" "$OUTPUT" "protect must be disk serials"
capture haseen-installer --config "$(conf)" --defaults "$(conf)" --dry-run
assert_status "--config and --defaults do not mix" 1 "$STATUS"
# At a terminal the preset fills the answers and hides the protected disks.
stub lsblk 'printf "%s\n" "/dev/nvme0n1 1.8T Samsung SSD 990 EVO Plus 2TB TESTSERIAL0990" "/dev/nvme1n1 1.8T Samsung SSD 980 PRO 2TB TESTSERIAL0980"'
stub timedatectl 'printf "UTC\nAsia/Riyadh\n"'
stub gum '
printf "%s\n" "$*" >>"'"$SANDBOX"'/gum.log"
case "$*" in
choose\ --header\ Disk*) echo "/dev/nvme1n1 1.8T Samsung SSD 980 PRO 2TB TESTSERIAL0980" ;;
choose*) ;;
confirm*) exit 0 ;;
*--password*) printf %s "pass-word-1" ;;
*Computer\ name*) a="$*"; a="${a##*--value }"; echo "${a%% *}" ;;
*user\ name*) echo noor ;;
*keymap*) echo us ;;
filter*) echo Asia/Riyadh ;;
style*) ;;
esac'
: >"$SANDBOX/gum.log"
printf '%s\n' hostname=luna localpkgs=/opt/haseen-local/pkgs protect=TESTSERIAL0990 >"$SANDBOX/preset.conf"
capture haseen-installer --defaults "$SANDBOX/preset.conf" --dry-run
assert_status "the terminal flow takes a preset" 0 "$STATUS"
disk_q="$(grep 'choose --header Disk' "$SANDBOX/gum.log")"
assert_not_contains "the protected disk is not offered" "$disk_q" "990 EVO"
assert_contains "the other one is" "$disk_q" "980 PRO"
assert_contains "and the header says one is hidden" "$disk_q" "(1 protected disk(s) not shown)"
assert_contains "the preset's host name is the default" "$OUTPUT" "| luna"
assert_contains "its kernel is installed" "$OUTPUT" "pacman -U --noconfirm /var/cache/pacman/pkg/linux-7.3.7"
rm -f "$SANDBOX/stubs/gum" "$SANDBOX/stubs/lsblk" "$SANDBOX/stubs/timedatectl" "$SANDBOX/stubs/bsdtar"

# --- refusals -------------------------------------------------------------------
capture haseen-installer --config "$(conf serial=TESTSERIAL0990)" --yes --dry-run
assert_status "a serial is accepted in the answers" 0 "$STATUS"
assert_contains "the confirmation names what is on the disk" "$OUTPUT" "now holding:"
capture haseen-installer --yes --dry-run
assert_status "--yes without --config refuses" 1 "$STATUS"
assert_contains "it says why" "$OUTPUT" "an unattended install must name its disk"
capture haseen-installer --config "$(conf wipe=/dev/sda)" --yes --dry-run
assert_status "wipe must repeat the disk" 1 "$STATUS"
assert_contains "it names the disk" "$OUTPUT" "needs wipe=/dev/nvme0n1"
assert_not_contains "nothing ran" "$OUTPUT" "sgdisk"
capture haseen-installer --config "$(conf username=Root! luks_passphrase=abc timezone=Mars/Base layers='base vapt nope')" --yes --dry-run
assert_status "bad answers refuse" 1 "$STATUS"
assert_contains "bad user name" "$OUTPUT" "username 'Root!'"
assert_contains "short passphrase" "$OUTPUT" "luks_passphrase needs at least 4"
assert_contains "unknown time zone" "$OUTPUT" "unknown timezone 'Mars/Base'"
assert_contains "vapt is not offered" "$OUTPUT" "the vapt layer is not offered"
assert_contains "unknown layer" "$OUTPUT" "unknown layer 'nope'"
assert_not_contains "and nothing ran" "$OUTPUT" "DRYRUN"
capture haseen-installer --config "$(conf username=systemd-network)" --yes --dry-run
assert_contains "system accounts are refused" "$OUTPUT" "is a system account"
capture haseen-installer --config "$(conf timezone=../../etc/passwd)" --yes --dry-run
assert_contains "a time zone cannot climb out" "$OUTPUT" "unknown timezone"
capture haseen-installer --config "$(conf 'rm=-rf /')" --yes --dry-run
assert_contains "unknown keys refuse" "$OUTPUT" "unknown key 'rm'"
capture haseen-installer --config "$(conf locale=en_US)" --yes --dry-run
assert_contains "a non-UTF-8 locale refuses" "$OUTPUT" "locale 'en_US' is not a UTF-8 locale"
rm -rf "$HASEEN_SYSROOT/sys/firmware/efi"
capture haseen-installer --config "$(conf)" --yes --dry-run
assert_status "BIOS boots refuse" 1 "$STATUS"
assert_contains "UEFI only" "$OUTPUT" "supports UEFI only"

# --- the first boot ---------------------------------------------------------------
live
mkdir -p "$HASEEN_SYSROOT/var/lib/haseen" "$XDG_DATA_HOME/haseen/checkout/share"
ln -s "$REPO/share/haseen" "$XDG_DATA_HOME/haseen/checkout/share/haseen"
printf 'user=%s\nlayers=base desktop shell\n' "$(id -un)" >"$HASEEN_SYSROOT/var/lib/haseen/firstboot.conf"
FB="$REPO/share/haseen/installer/firstboot"
capture "$FB" --dry-run
assert_status "the first boot dry run succeeds" 0 "$STATUS"
assert_dry_pure "first boot" "$OUTPUT"
assert_contains "install.sh runs with the chosen layers" "$OUTPUT" "install.sh --yes --layers base,desktop,shell"
assert_contains "the autologin goes" "$OUTPUT" "rm -f /etc/systemd/system/getty@tty1.service.d/haseen-firstboot.conf"
assert_contains "the hook and the answers go" "$OUTPUT" "rm -f /etc/profile.d/haseen-firstboot.sh /var/lib/haseen/firstboot.conf"
sudo_rm="$(grep -n '90-haseen-firstboot' <<<"$OUTPUT" | cut -d: -f1)"
last_rm="$(grep -n 'sudo rm' <<<"$OUTPUT" | tail -1 | cut -d: -f1)"
assert_eq "the passwordless rule goes last" "$last_rm" "$sudo_rm"
assert_contains "then it reboots" "$OUTPUT" "DRYRUN: systemctl reboot"
assert_not_contains "without sudo, whose rule is gone" "$OUTPUT" "sudo systemctl reboot"
printf 'user=someone-else\nlayers=base\n' >"$HASEEN_SYSROOT/var/lib/haseen/firstboot.conf"
capture "$FB" --dry-run
assert_status "another user's login does nothing" 0 "$STATUS"
assert_eq "and prints nothing" "" "$OUTPUT"
