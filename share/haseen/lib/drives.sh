# shellcheck shell=bash
# drives.sh — what `haseen drive mount` and `haseen drive unmount` share:
# the block-device listing, the fstab and busy checks, the picker and the
# notification (plan 256). Sourced after common.sh and i18n.sh, never
# executed.
#
# A filesystem label is written by whoever formatted the drive, so it is
# untrusted input. lsblk's JSON is parsed by jq and leaves it as @tsv, which
# escapes a tab, newline or backslash inside a value: a crafted label stays
# one field of one row. The label is the last field, so `read` hands it over
# whole, and it is only ever printed, never evaluated or split.

[[ -n ${HASEEN_DRIVES_SH:-} ]] && return 0
HASEEN_DRIVES_SH=1

# drive_rows — one tab-separated row per block device, parents first:
#   NAME TYPE SIZE FSTYPE MOUNTPOINT MOUNTS MEDIA PARENT DISK REMOVABLE TRAN
#   OPEN UUID PARTUUID LABEL
# MOUNTPOINT is the first of the device's mountpoints and MOUNTS how many it
# has, so a bind mount or a second mount of the same filesystem is counted;
# swap counts as "[SWAP]". MEDIA is the first mountpoint under /run/media or
# /media, where udisks mounts. REMOVABLE is 1 when the device or a parent is
# removable, hot-pluggable or on a USB, MMC or FireWire (sbp, ieee1394) bus;
# OPEN is 1 for a LUKS container with an unlocked mapping. Empty values are
# "-" (bash's tab-split merges empty fields), except LABEL. util-linux before
# 2.37 printed rm and hotplug as "0"/"1" and had no MOUNTPOINTS.
drive_rows() {
    lsblk -Jpo NAME,TYPE,SIZE,FSTYPE,MOUNTPOINTS,PKNAME,RM,HOTPLUG,TRAN,UUID,PARTUUID,LABEL |
        jq -r '
            def flag: . == true or . == "1" or . == 1;
            def rows($disk; $parent; $rem; $tran):
                (.tran // $tran) as $t
                | ($rem or (.rm | flag) or (.hotplug | flag)
                   or (($t // "") | test("^(usb|mmc|sbp|ieee1394)$"))) as $r
                | ((.mountpoints // [.mountpoint]) | map(select(. != null and . != ""))) as $mps
                | ([$mps[] | select(startswith("/run/media/") or startswith("/media/"))][0] // "-") as $media
                | ([.children[]? | select(.type == "crypt")] | length > 0) as $open
                | ([.name, .type, (.size // "-"), (.fstype // "-"),
                    ($mps[0] // "-"), ($mps | length | tostring), $media,
                    $parent, $disk, (if $r then "1" else "0" end), ($t // "-"),
                    (if $open then "1" else "0" end), (.uuid // "-"),
                    (.partuuid // "-"), (.label // "")] | @tsv),
                  (.name as $n | .children[]? | rows($disk; $n; $r; $t));
            .blockdevices[]? | rows(.name; "-"; false; null)'
}

# drive_unescape TEXT — undo the kernel's and fstab's octal escapes for
# space, tab, newline and backslash.
drive_unescape() {
    local s=$1
    s=${s//\\040/ }
    s=${s//\\011/$'\t'}
    s=${s//\\012/$'\n'}
    printf '%s\n' "${s//\\134/\\}"
}

# drive_in_fstab NAME UUID PARTUUID LABEL — true when /etc/fstab names the
# device by its path, UUID=, PARTUUID=, LABEL= or a /dev/disk/by-* link. A
# device fstab mounts is the system's, not a picker's, even on a USB bus.
DRIVE_FSTAB=()
DRIVE_FSTAB_READ=false
drive_in_fstab() {
    local name=$1 uuid=${2,,} partuuid=${3,,} label=$4 spec value file
    if ! $DRIVE_FSTAB_READ; then
        DRIVE_FSTAB_READ=true
        file="$(sysroot_path /etc/fstab)"
        if [[ -r $file ]]; then
            while read -r spec _; do
                [[ -n $spec && $spec != \#* ]] || continue
                spec="$(drive_unescape "$spec")"
                case $spec in
                /dev/disk/by-uuid/*) spec="UUID=${spec#/dev/disk/by-uuid/}" ;;
                /dev/disk/by-partuuid/*) spec="PARTUUID=${spec#/dev/disk/by-partuuid/}" ;;
                /dev/disk/by-label/*) spec="LABEL=${spec#/dev/disk/by-label/}" ;;
                esac
                DRIVE_FSTAB+=("$spec")
            done <"$file"
        fi
    fi
    # UUIDs compare case-insensitively: vfat's are upper case, and fstab
    # entries are written either way.
    for spec in "${DRIVE_FSTAB[@]}"; do
        value=${spec#*=}
        case $spec in
        UUID=*) [[ $uuid != - && ${value,,} == "$uuid" ]] && return 0 ;;
        PARTUUID=*) [[ $partuuid != - && ${value,,} == "$partuuid" ]] && return 0 ;;
        LABEL=*) [[ -n $label && $value == "$label" ]] && return 0 ;;
        /dev/*) [[ $spec == "$name" ]] && return 0 ;;
        esac
    done
    return 1
}

# drive_disk_busy DISK [GONE] — true when anything on DISK is still in use:
# a mountpoint of any kind (/, swap, a bind mount, a second mount), or a
# holder that is neither a disk nor a partition (an unlocked mapping, LVM,
# RAID). lsblk is read afresh, after the unmount and lock. A dry run changed
# nothing, so it names in GONE the device it would have unmounted: one of its
# mounts and, for a mapping it would lock, the mapping itself are discounted.
drive_disk_busy() {
    local disk=$1 gone=${2:-} row name type mounts odisk
    while IFS= read -r row; do
        IFS=$'\t' read -r name type _ _ _ mounts _ _ odisk _ <<<"$row"
        [[ $odisk == "$disk" ]] || continue
        if [[ -n $gone && $name == "$gone" ]]; then
            ((mounts > 1)) && return 0
            continue
        fi
        ((mounts > 0)) && return 0
        [[ $type == disk || $type == part || $type == rom ]] || return 0
    done < <(drive_rows)
    return 1
}

# drive_notify ARGS... — notify-send -a haseen; a dry run prints it instead.
# Callers put -- before the headline, so text from a drive or a tool is never
# read as an option. A missing notification daemon never fails the command.
drive_notify() {
    if $DRY_RUN; then
        echo "DRYRUN: notify-send -a haseen $*"
        return 0
    fi
    have notify-send || return 0
    notify-send -a haseen "$@" 2>/dev/null || true
}

# drive_pick PROMPT — the menu picker over PICK_ROWS ("glyph<TAB>label<TAB>
# detail" lines). Prints the index of the row chosen; exits 1 on none. The
# answer is matched by its detail, which this command writes and keeps
# unique, never by the label a drive brings.
drive_pick() {
    local choice detail i
    choice="$(printf '%s\n' "${PICK_ROWS[@]}" | haseen-menu-select "$1" --width 560)" || return 1
    detail=${choice##*$'\t'}
    for i in "${!PICK_ROWS[@]}"; do
        [[ ${PICK_ROWS[i]##*$'\t'} == "$detail" ]] && {
            printf '%s\n' "$i"
            return 0
        }
    done
    return 1
}

# shellcheck disable=SC2034  # ATTEMPT_OUT is read by the commands
# drive_attempt CMD... — run CMD, keeping its output in ATTEMPT_OUT for the
# failure notification. A dry run prints it and succeeds.
drive_attempt() {
    ATTEMPT_OUT=""
    if $DRY_RUN; then
        run "$@"
        return 0
    fi
    ATTEMPT_OUT="$("$@" 2>&1)"
}

# drive_mtp_mounts — the simple-mtpfs FUSE mounts, one mountpoint per line.
drive_mtp_mounts() {
    local target fstype
    [[ -r $(sysroot_path /proc/self/mounts) ]] || return 0
    while read -r _ target fstype _; do
        [[ $fstype == fuse.simple-mtpfs ]] || continue
        drive_unescape "$target"
    done <"$(sysroot_path /proc/self/mounts)"
}
