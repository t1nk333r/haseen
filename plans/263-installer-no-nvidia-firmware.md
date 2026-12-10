# Plan 263: no NVIDIA firmware from `haseen installer` on a machine without an NVIDIA GPU

## Status

- **Priority**: P3
- **Effort**: XS
- **Risk**: LOW. The base system takes linux-firmware's vendor parts one by
  one instead of the meta package. A part Arch adds to linux-firmware later is
  not installed until it is listed here.
- **Depends on**: 260 (the installer), 262 (luna's preset)
- **Category**: distribution
- **Planned at**: 2026-12-11, owner decision (below)
- **State**: DONE 2026-12-11 (`tests/test-installer.sh` 106/106; lab in the PR)

## Decision (owner, 2026-12-11)

After luna's stick was written (plan 262), the owner said:

> no nvidia stuff

luna has two AMD GPUs (`lspci`: Navi 31 `1002:744c` and Granite Ridge
`1002:13c0`) and no NVIDIA one. On that hardware nothing in the install chose
an NVIDIA driver:

- chwd 1.25.0, run in the lab container against luna's `/sys`, matches only
  its `amd` and `fallback` profiles for both GPUs; the `amd` profile installs
  `mesa lib32-mesa vulkan-radeon lib32-vulkan-radeon xf86-video-amdgpu
  gst-plugin-va linux-firmware-amdgpu cachyos-drm-awaiter`.
- haseen's own NVIDIA handling (the desktop layer's `gpu_profile`, the
  `nvidia-gsp` and `nvidia-no-gsp` quirks, the ai layer's backend) runs only
  when `hw_probe_nvidia` or preflight's `GPU_VENDORS` sees an NVIDIA device.

The one NVIDIA package left was `linux-firmware-nvidia` (104.02 MiB,
`pacman -Si`), which the base system's `linux-firmware` pulls in: that
package is a meta package whose dependencies are `linux-firmware-amd
amdgpu atheros broadcom cirrus intel mediatek nvidia other radeon realtek ti`
in both `core` and `cachyos`. The live image carried it too (the image's
`arch/pkglist.x86_64.txt`).

## What it does

`si_firmware` (`share/haseen/lib/system-install.sh`) asks
`hw_probe_nvidia` (`share/haseen/lib/hardware.sh`, the cached sysfs ids,
read through `sysroot_path`). With an NVIDIA display device the base system
keeps `linux-firmware`. Without one it takes every other part
(`SI_FIRMWARE_PARTS`), so `linux-firmware-nvidia` is never installed.

In haseen-iso, `build.sh --no-nvidia` does the same for the live image's
package list. It is a flag rather than a default because an image built
for a machine with an NVIDIA GPU needs that firmware for nouveau.

## Rejected

- **Removing `linux-firmware-nvidia` after pacstrap** (`pacman -Rdd`): it
  breaks the meta package's dependency, and the next update would complain.
- **Choosing parts by the hardware found** (only `amdgpu` on luna): Wi-Fi,
  Bluetooth and Ethernet chips each need their own part, and missing one
  leaves a machine without its network. Only the NVIDIA part has a reliable
  probe and nothing else that needs it.
- **Reading the parts from `pacman -Si linux-firmware` at install time**:
  the live system's database may be out of date before pacstrap syncs it,
  and the list would then differ between a dry run and a real one.
- **A preset key for it**: no NVIDIA GPU means no use for the firmware on
  any machine, so it needs no per-machine setting.

## Not yet

- A machine that gains an NVIDIA GPU later needs `linux-firmware-nvidia`
  installed by hand for nouveau. The proprietary and open drivers ship their
  own GSP firmware in `nvidia-utils`.
