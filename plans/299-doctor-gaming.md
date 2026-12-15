# Plan 299: `haseen doctor gaming`

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. Read-only: it reads files through `sysroot_path` and asks
  `hyprctl` and `vulkaninfo`, and changes nothing. The anti-cheat checks are
  advice and never fail the run.
- **Depends on**: 001 (doctor, preflight), 002 (Secure Boot helpers), 298
  (the game context it points VRR at)
- **Category**: cli, gaming
- **Planned at**: 2026-12-16, owner request ("This week" lane)
- **State**: DONE 2026-12-16 (`tests/test-doctor-gaming.sh` 80/80)

## Problem

`haseen doctor` reports what haseen detects and how healthy the layers are
(`bin/haseen-doctor`), but nothing says whether a machine is ready for games.
The causes of a bad session are scattered: VRR off, a monitor left at 60 Hz,
AMDVLK in front of RADV, gamemode fighting ananicy-cpp (CachyOS enables the
second), no ntsync, a 1 GB shader cache, and anti-cheat refusing a boot
whose Secure Boot keys the user enrolled themselves.

## Decision

`bin/haseen-doctor-gaming`, routed as `haseen doctor gaming` (the router's
longest match, `bin/haseen:87`). Each check is one line, `pass`, `warn` or
`fail`, grouped by section, and a non-pass gets one `fix:` line. `--json`
prints the same checks as an array of `{section, check, status, detail, fix}`.
The exit code is 1 only when a check failed.

| section | check | source | fail / warn |
|---|---|---|---|
| display | `vrr` | `hyprctl getoption misc:vrr -j`, `hyprctl monitors -j` `.vrr` (on now) and `.hardwareDetails.vrrCapable` (Hyprland 0.57.2 reports it; checked live, read-only) | warn: 0 on a capable monitor (fix: the game context, plan 298), or no capable monitor |
| display | `refresh <name>` | `refreshRate` against the highest `availableModes` entry at the same `WxH` | warn below it; fix `haseen hardware monitor set NAME --mode WxH@HZ` |
| display | `hyprland` | no session answered | warn; the display checks are skipped |
| graphics | `gpu` | `preflight_gpu` (PCI display class through the sysroot) | fail: none |
| graphics | `vulkan` | `vulkaninfo --summary` `driverID`/`deviceType` | fail: no device or only a CPU one; warn: AMDVLK/AMD's own driver or no RADV on AMD, `vulkaninfo` missing |
| tools | `gamemode` | pacman's local db; `ananicy-cpp.service` enabled (a `*.wants` link) | warn: both, or neither |
| tools | `mangohud`, `gamescope`, `steam` | pacman's local db; Steam from Flathub counts | warn: missing |
| kernel | `ntsync` | `/sys/module/ntsync`, the module under `/usr/lib/modules/<release>`, `modules.builtin` | warn: available but not loaded, or absent |
| shader | `cache` | `MESA_SHADER_CACHE_MAX_SIZE` in this session, `/etc/environment(.d)`, `~/.config/environment.d`, uwsm env | warn: unset (NVIDIA alone passes: not Mesa) |
| anticheat | `secureboot` | `preflight_firmware` (efivars), `sb_keys_exist` (sbctl's keys) | warn only: off, Setup Mode, unknown, or on with self-enrolled keys |
| anticheat | `tpm`, `iommu`, `lockdown` | `/sys/class/tpm/tpm0/tpm_version_major`, `/sys/class/iommu/*`, `/sys/kernel/security/lockdown` | warn only |

The Secure Boot line explains that Easy Anti-Cheat v2 checks Secure Boot
runs on a key Epic trusts and that keys the user enrolled (sbctl, `haseen
secureboot`) do not pass. Only on CachyOS (`preflight_distro`) does it name
`linux-cachyos-eac` (in CachyOS's repos: "configured for Easy Anti-Cheat
Linux v2", `pacman -Ss eac`) and `eac-status`, where installed. Nothing is
changed; the fixes are advice.

## Rejected

- **A section inside `haseen doctor`.** Its output is machine facts and layer
  health with tests that compare its lines; a separate subcommand keeps both
  readable and lets `--json` stay cheap.
- **`bootctl status` / `mokutil --sb-state` for Secure Boot.** Both need the
  live firmware and are stubbed in tests; the efivars `preflight_firmware`
  reads give the same state through the sysroot.
- **`systemctl is-active` for ananicy-cpp.** Not readable through a sysroot;
  the enabled link is the state that persists.
- **Failing on anti-cheat readiness.** Most games need none of it, and the
  owner asked for advice only.
- **Reading the PK/db efivars for Microsoft's certificate.** sbctl can
  enroll Microsoft's keys beside the user's (`-m`), which still fails EAC v2;
  whether sbctl's own keys exist is the fact that matters.

## Verification

`tests/run.sh tests/test-doctor-gaming.sh` (80): a ready scratch sysroot
passes all 14 checks and exits 0; each check's warn and fail cases one by
one (a 60 Hz monitor named with the rate it can do at that resolution, VRR
running, misc.vrr 0, no capable monitor, no Hyprland, AMDVLK, llvmpipe only,
no Vulkan device, no GPU, NVIDIA, no `vulkaninfo` on PATH, gamemode with
ananicy-cpp, each tool missing, Steam from Flathub, ntsync available,
built in or absent, the shader cache in each place, self-enrolled keys,
Secure Boot off, Setup Mode, BIOS, no TPM, TPM 1.2, no IOMMU, lockdown off,
the CachyOS-only advice); `--json`'s fields; a failure exits 1; the anti-cheat
warnings never do; no stubbed command runs.
