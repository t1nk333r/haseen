# shellcheck shell=bash
# haseen:covers bin/haseen-doctor-gaming
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# haseen doctor gaming (plan 299): each check's pass, warn and fail, read from
# a scratch sysroot and from stubbed hyprctl and vulkaninfo; --json; and the
# anti-cheat advice, which never fails the run.

sandbox doctor-gaming
ROOT="$SANDBOX/root"

# mkroot — a ready machine: CachyOS, an AMD GPU, the tools, ntsync loaded,
# the shader cache set, Secure Boot on with the vendor's keys, TPM 2.0, IOMMU
# and lockdown. Each case then takes one thing away.
mkroot() {
    rm -rf "$ROOT"
    mkdir -p "$ROOT/etc" "$ROOT/sys/bus/pci/devices/0000:03:00.0" "$ROOT/var/lib/pacman/local" \
        "$ROOT/sys/module/ntsync" "$ROOT/proc/sys/kernel" "$ROOT/sys/firmware/efi/efivars" \
        "$ROOT/sys/class/tpm/tpm0" "$ROOT/sys/class/iommu/ivhd0" "$ROOT/sys/kernel/security" \
        "$ROOT/etc/systemd/system/multi-user.target.wants" "$ROOT/etc/environment.d"
    printf 'ID=cachyos\nPRETTY_NAME="CachyOS Linux"\n' >"$ROOT/etc/os-release"
    echo 0x030000 >"$ROOT/sys/bus/pci/devices/0000:03:00.0/class"
    echo 0x1002 >"$ROOT/sys/bus/pci/devices/0000:03:00.0/vendor"
    local p
    for p in gamemode mangohud gamescope steam; do mkdir -p "$ROOT/var/lib/pacman/local/$p-1.0-1"; done
    echo 7.3.7-1-cachyos >"$ROOT/proc/sys/kernel/osrelease"
    efivar SecureBoot 1
    efivar SetupMode 0
    echo 2 >"$ROOT/sys/class/tpm/tpm0/tpm_version_major"
    echo 'none [integrity] confidentiality' >"$ROOT/sys/kernel/security/lockdown"
    echo 'MESA_SHADER_CACHE_MAX_SIZE=12G' >"$ROOT/etc/environment.d/gaming.conf"
}
efivar() { # NAME BYTE
    # efivarfs: 4 attribute bytes, then the value.
    printf "\\x07\\x00\\x00\\x00\\$(printf %03o "$2")" >"$ROOT/sys/firmware/efi/efivars/$1-8be4df61-93ca-11d2-aa0d-00e098032b8c"
}

# A Hyprland with one VRR-capable monitor at its highest refresh rate.
MONITORS="$SANDBOX/monitors.json"
VRR="$SANDBOX/vrr"
monitors() { # REFRESH VRR_CAPABLE VRR_ACTIVE
    jq -n --argjson r "$1" --argjson cap "$2" --argjson on "$3" '[{name: "DP-1", width: 2560, height: 1440,
        refreshRate: $r, vrr: $on, disabled: false, hardwareDetails: {vrrCapable: $cap},
        availableModes: ["2560x1440@164.96Hz", "2560x1440@143.97Hz", "2560x1440@60.00Hz", "1920x1080@240.00Hz"]}]' >"$MONITORS"
}
stub hyprctl "
case \"\$1\" in
monitors) cat \"$MONITORS\" ;;
getoption) printf '{\"option\": \"%s\", \"int\": %s, \"set\": true }\n' \"\$2\" \"\$(cat \"$VRR\")\" ;;
*) exit 97 ;;
esac"
VK="$SANDBOX/vulkan"
vulkan() { # DRIVER_ID [DEVICE_TYPE]
    printf 'Devices:\n========\nGPU0:\n\tdeviceType         = PHYSICAL_DEVICE_TYPE_%s\n\tdeviceName         = Test GPU\n\tdriverID           = DRIVER_ID_%s\n' \
        "${2:-DISCRETE_GPU}" "$1" >"$VK"
}
stub vulkaninfo "[ \"\$1\" = --summary ] && cat \"$VK\""

ready() {
    mkroot
    monitors 164.96 true false
    echo 3 >"$VRR"
    vulkan MESA_RADV
}
doctor() { capture env HASEEN_SYSROOT="$ROOT" haseen doctor gaming "$@"; }
# line CHECK — the result line of CHECK in the last run.
line() { grep -E "^  [a-z]+ +$1 " <<<"$OUTPUT" | head -n1; }
status_of() { line "$1" | awk '{print $1}'; }
fix_of() { grep -A1 -E "^  [a-z]+ +$1 " <<<"$OUTPUT" | sed -n '2s/^ *fix: //p'; }

# --- a ready machine passes everything but the anti-cheat advice -------------------
ready
doctor
assert_status "a ready machine exits 0" 0 "$STATUS"
for c in vrr "refresh DP-1" gpu vulkan gamemode mangohud gamescope steam ntsync cache secureboot tpm iommu lockdown; do
    assert_eq "ready: $c passes" pass "$(status_of "$c")"
done
assert_contains "ready: VRR names the capable monitor" "$(line vrr)" "DP-1 can do adaptive sync"
assert_contains "ready: the driver is named" "$(line vulkan)" "MESA_RADV"
assert_contains "ready: the shader cache says where it is set" "$(line cache)" "/etc/environment.d/gaming.conf: 12G"
assert_contains "ready: EAC v2 is explained" "$OUTPUT" "Easy Anti-Cheat v2 checks that Secure Boot runs on a key Epic trusts"
assert_contains "ready: the EAC note on CachyOS names its kernel" "$OUTPUT" "linux-cachyos-eac"
assert_not_contains "a pass has no fix line" "$OUTPUT" "fix:"
assert_contains "sections are headed" "$OUTPUT" $'display\n'
assert_dry_pure "doctor gaming" "$OUTPUT"

capture env HASEEN_SYSROOT="$ROOT" haseen doctor gaming --bogus
assert_status "an unknown flag is refused" 2 "$STATUS"
capture haseen doctor gaming --help
assert_contains "--help" "$OUTPUT" "Usage: haseen doctor gaming"

# --- --json --------------------------------------------------------------------------
doctor --json
assert_status "--json exits 0 when ready" 0 "$STATUS"
assert_eq "--json: one object per check" 14 "$(jq length <<<"$OUTPUT")"
assert_eq "--json: the fields" '["check","detail","fix","section","status"]' "$(jq -c '.[0] | keys' <<<"$OUTPUT")"
assert_eq "--json: all pass" '["pass"]' "$(jq -c '[.[].status] | unique' <<<"$OUTPUT")"

# --- display ---------------------------------------------------------------------------
ready
monitors 60 true false
doctor
assert_eq "below its highest refresh rate: warn" warn "$(status_of "refresh DP-1")"
assert_contains "the rate it can do at this resolution, not another" "$(line "refresh DP-1")" "60 Hz; it can do 164.96 Hz"
assert_contains "and how to set it" "$(fix_of "refresh DP-1")" "haseen hardware monitor set DP-1 --mode 2560x1440@164.96"
monitors 164.96 true true
doctor
assert_contains "VRR running now is named" "$(line vrr)" "adaptive sync is on now for DP-1"
echo 0 >"$VRR"
monitors 164.96 true false
doctor
assert_eq "misc.vrr 0 on a capable monitor: warn" warn "$(status_of vrr)"
assert_contains "the fix names the game context" "$(fix_of vrr)" "haseen context game"
echo 3 >"$VRR"
monitors 164.96 false false
doctor
assert_eq "no monitor can do VRR: warn" warn "$(status_of vrr)"
assert_contains "the fix is the monitor's own menu" "$(fix_of vrr)" "monitor's own menu"
stub hyprctl 'exit 1'
doctor
assert_eq "no Hyprland: one warn instead of the display checks" warn "$(status_of hyprland)"
assert_eq "no Hyprland: no VRR line" "" "$(line vrr)"
assert_status "no Hyprland is not a failure" 0 "$STATUS"
stub hyprctl "
case \"\$1\" in
monitors) cat \"$MONITORS\" ;;
getoption) printf '{\"option\": \"%s\", \"int\": %s, \"set\": true }\n' \"\$2\" \"\$(cat \"$VRR\")\" ;;
*) exit 97 ;;
esac"

# --- graphics --------------------------------------------------------------------------
ready
vulkan AMD_OPEN_SOURCE
doctor
assert_eq "AMDVLK on an AMD GPU: warn" warn "$(status_of vulkan)"
assert_contains "the fix removes amdvlk" "$(fix_of vulkan)" "remove amdvlk"
vulkan MESA_LLVMPIPE CPU
doctor
assert_eq "only llvmpipe: fail" fail "$(status_of vulkan)"
assert_status "a failed check exits 1" 1 "$STATUS"
: >"$VK"
doctor
assert_eq "no Vulkan device: fail" fail "$(status_of vulkan)"
ready
rm -rf "$ROOT/sys/bus/pci/devices/0000:03:00.0"
doctor
assert_eq "no GPU: fail" fail "$(status_of gpu)"
ready
mkroot
echo 0x10de >"$ROOT/sys/bus/pci/devices/0000:03:00.0/vendor"
vulkan NVIDIA_PROPRIETARY
rm -f "$ROOT/etc/environment.d/gaming.conf"
doctor
assert_eq "NVIDIA's own driver on NVIDIA: pass" pass "$(status_of vulkan)"
assert_eq "NVIDIA: the Mesa shader cache does not apply" pass "$(status_of cache)"
# vulkaninfo missing: a PATH without it, though this machine may have it.
ready
NOVK="$SANDBOX/novk"
mkdir -p "$NOVK/bin" "$NOVK/stubs"
for f in /usr/bin/*; do [[ ${f##*/} == vulkaninfo ]] || ln -s "$f" "$NOVK/bin/" 2>/dev/null || true; done
for f in "$SANDBOX"/stubs/*; do [[ ${f##*/} == vulkaninfo ]] || ln -s "$f" "$NOVK/stubs/"; done
capture env PATH="$NOVK/stubs:$REPO/bin:$NOVK/bin" HASEEN_SYSROOT="$ROOT" haseen doctor gaming
assert_eq "vulkaninfo missing: warn" warn "$(status_of vulkan)"
assert_contains "the fix installs vulkan-tools" "$(fix_of vulkan)" "vulkan-tools"

# --- tools -----------------------------------------------------------------------------
ready
ln -s /usr/lib/systemd/system/ananicy-cpp.service "$ROOT/etc/systemd/system/multi-user.target.wants/ananicy-cpp.service"
doctor
assert_eq "gamemode and ananicy-cpp both: warn" warn "$(status_of gamemode)"
assert_contains "the fix keeps one" "$(fix_of gamemode)" "keep one"
rm -rf "$ROOT/var/lib/pacman/local/gamemode-1.0-1"
doctor
assert_eq "ananicy-cpp alone: pass" pass "$(status_of gamemode)"
ready
rm -rf "$ROOT"/var/lib/pacman/local/{gamemode,mangohud,gamescope,steam}-1.0-1
doctor
for c in gamemode mangohud gamescope steam; do
    assert_eq "$c missing: warn" warn "$(status_of "$c")"
done
assert_contains "MangoHud's fix" "$(fix_of mangohud)" "install mangohud"
mkdir -p "$XDG_DATA_HOME/flatpak/app/com.valvesoftware.Steam"
doctor
assert_contains "Steam from Flathub counts" "$(line steam)" "Steam (Flathub)"
rm -rf "$XDG_DATA_HOME/flatpak"

# --- kernel ----------------------------------------------------------------------------
ready
rm -rf "$ROOT/sys/module/ntsync"
mkdir -p "$ROOT/usr/lib/modules/7.3.7-1-cachyos/kernel/drivers/misc"
: >"$ROOT/usr/lib/modules/7.3.7-1-cachyos/kernel/drivers/misc/ntsync.ko.zst"
doctor
assert_eq "ntsync available, not loaded: warn" warn "$(status_of ntsync)"
assert_contains "the fix loads it at boot" "$(fix_of ntsync)" "modules-load.d/ntsync.conf"
rm -f "$ROOT/usr/lib/modules/7.3.7-1-cachyos/kernel/drivers/misc/ntsync.ko.zst"
echo 'kernel/drivers/misc/ntsync.ko' >"$ROOT/usr/lib/modules/7.3.7-1-cachyos/modules.builtin"
doctor
assert_eq "ntsync built in: pass" pass "$(status_of ntsync)"
rm -f "$ROOT/usr/lib/modules/7.3.7-1-cachyos/modules.builtin"
doctor
assert_eq "no ntsync at all: warn" warn "$(status_of ntsync)"
assert_contains "the fix is a newer kernel" "$(fix_of ntsync)" "6.14"

# --- shader cache ----------------------------------------------------------------------
ready
rm -f "$ROOT/etc/environment.d/gaming.conf"
doctor
assert_eq "no shader cache size: warn" warn "$(status_of cache)"
assert_contains "the fix sets it" "$(fix_of cache)" "MESA_SHADER_CACHE_MAX_SIZE=12G"
mkdir -p "$XDG_CONFIG_HOME/environment.d"
echo 'export MESA_SHADER_CACHE_MAX_SIZE="10G"' >"$XDG_CONFIG_HOME/environment.d/mesa.conf"
doctor
assert_contains "set in the user's environment.d" "$(line cache)" "10G"
rm -f "$XDG_CONFIG_HOME/environment.d/mesa.conf"
capture env MESA_SHADER_CACHE_MAX_SIZE=8G HASEEN_SYSROOT="$ROOT" haseen doctor gaming
assert_contains "set in this session" "$(line cache)" "this session: 8G"

# --- anti-cheat: advice only -----------------------------------------------------------
ready
mkdir -p "$ROOT/var/lib/sbctl/keys/db"
: >"$ROOT/var/lib/sbctl/keys/db/db.pem"
doctor
assert_eq "self-enrolled keys: warn" warn "$(status_of secureboot)"
assert_contains "it says why EAC v2 refuses them" "$(line secureboot)" "keys you enrolled yourself (sbctl, haseen secureboot) do not pass"
assert_status "anti-cheat advice never fails the run" 0 "$STATUS"
rm -rf "$ROOT/var/lib/sbctl"
efivar SecureBoot 0
doctor
assert_eq "Secure Boot off: warn" warn "$(status_of secureboot)"
efivar SetupMode 1
doctor
assert_contains "Setup Mode is named" "$(line secureboot)" "Setup Mode"
ready
rm -rf "$ROOT/sys/firmware/efi"
doctor
assert_contains "BIOS boot: state unknown" "$(line secureboot)" "unknown (bios firmware)"
ready
rm -rf "$ROOT/sys/class/tpm" "$ROOT/sys/class/iommu"/*
echo '[none] integrity confidentiality' >"$ROOT/sys/kernel/security/lockdown"
doctor
assert_eq "no TPM: warn" warn "$(status_of tpm)"
assert_eq "no IOMMU: warn" warn "$(status_of iommu)"
assert_eq "lockdown none: warn" warn "$(status_of lockdown)"
assert_status "all of it advice: exit 0" 0 "$STATUS"
mkdir -p "$ROOT/sys/class/tpm/tpm0"
echo 1 >"$ROOT/sys/class/tpm/tpm0/tpm_version_major"
doctor
assert_contains "TPM 1.2 is named" "$(line tpm)" "TPM 1.x, not 2.0"
ready
printf 'ID=arch\nPRETTY_NAME="Arch Linux"\n' >"$ROOT/etc/os-release"
doctor
assert_not_contains "off CachyOS, no CachyOS kernel advice" "$OUTPUT" "linux-cachyos-eac"
