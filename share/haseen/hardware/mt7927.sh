# shellcheck shell=bash
# mt7927 — the out-of-tree driver for the MediaTek MT7927 (Filogic 380) Wi-Fi 7
# card, PCI 14c3:7927 (owner, 2026-12-09, plan 259).
#
# The in-kernel mt7925e does not bind this chip, so without the driver the card
# has no interface at all. mediatek-mt7927-dkms patches mt7925e (and btusb for
# the card's Bluetooth half) and ships the firmware it extracts at build time;
# as DKMS it rebuilds on every kernel upgrade, which a hand-built `make install`
# does not. DKMS needs each kernel's headers, so those come first: the package's
# install hook then builds the module for every kernel that has them.

# shellcheck source=../lib/packages.sh
source "$HASEEN_PATH/lib/packages.sh"

# mt7927_kernels — every installed kernel package, one name per line. pacman
# writes the package name beside each kernel's modules (usr/lib/modules/*/
# pkgbase), so linux, linux-cachyos, linux-cachyos-lts and the rest are named
# without a list to keep up. A modules directory a removed kernel left behind
# still has the file; its package is no longer installed and is skipped.
mt7927_kernels() {
    local marker base
    shopt -s nullglob
    for marker in "$(sysroot_path /usr/lib/modules)"/*/pkgbase; do
        base="$(<"$marker")"
        base="${base//[$PKG_SPACE]/}"
        [[ $base =~ $PKG_NAME_RE ]] || continue
        if pkg_installed "$base"; then printf '%s\n' "$base"; fi
    done | sort -u
}

# mt7927_held NAME — pacman.conf holds NAME back (IgnorePkg). A held kernel is
# one its owner built or pinned, and its headers belong to that same build:
# `pacman -S` would bring the repository's headers for another version (and
# --noconfirm accepts pacman's "install anyway?" for a held package), so DKMS
# would build against the wrong kernel. pacman matches IgnorePkg entries as
# globs (`linux*` holds every kernel), so each entry is a pattern here too.
# The sysroot branch reads pacman.conf alone (tests); the live one asks
# pacman-conf, which also follows its Include files.
mt7927_held() {
    local held pat
    if in_sysroot; then
        local conf
        conf="$(sysroot_path /etc/pacman.conf)"
        [[ -r $conf ]] || return 1
        held="$(sed -n 's/#.*//; s/^[[:space:]]*IgnorePkg[[:space:]]*=//p' "$conf" | tr -s '[:space:]' '\n')"
    else
        held="$(pacman-conf IgnorePkg 2>/dev/null || true)"
    fi
    while IFS= read -r pat; do
        [[ -n $pat ]] || continue
        # shellcheck disable=SC2053 # the entry is a glob on purpose
        [[ $1 == $pat ]] && return 0
    done <<<"$held"
    return 1
}

headers=() skipped=0
while IFS= read -r kernel; do
    [[ -n $kernel ]] || continue
    pkg="$kernel-headers"
    if pkg_installed "$pkg"; then
        continue
    elif mt7927_held "$kernel" || mt7927_held "$pkg"; then
        warn "hw mt7927: $kernel is held back (IgnorePkg); install $pkg from the same build, and DKMS builds the driver for it then (or run 'haseen hw apply mt7927 --force' once it is installed)"
        skipped=$((skipped + 1))
    elif [[ $(pkg_source "$pkg") == aur ]]; then
        warn "hw mt7927: no enabled repository carries $pkg; install the headers for $kernel yourself, and DKMS builds the driver for it then (or run 'haseen hw apply mt7927 --force' once it is installed)"
        skipped=$((skipped + 1))
    else
        headers+=("$pkg")
    fi
done < <(mt7927_kernels)

((${#headers[@]} == 0)) || pkg_install "${headers[@]}"
# Not in the official repos or Chaotic-AUR (read 2026-12-09, plan 259), so this
# is the AUR as the last resort, unless an enabled repository carries it by then.
pkg_install_aur mediatek-mt7927-dkms

# A blacklist an earlier hand-built mt76 install wrote keeps the DKMS module
# from loading. It is the owner's file, so it is named, never removed.
if [[ -e $(sysroot_path /etc/modprobe.d/mt76_git.conf) ]]; then
    warn "hw mt7927: /etc/modprobe.d/mt76_git.conf is left from a hand-built mt76 install and can block the DKMS driver; remove it"
fi
if ((skipped > 0)); then
    info "hw mt7927: the Wi-Fi driver loads after a reboot into a kernel that has its headers ('dkms status' lists mediatek-mt7927)"
else
    info "hw mt7927: the Wi-Fi driver loads after a reboot ('dkms status' lists mediatek-mt7927)"
fi
