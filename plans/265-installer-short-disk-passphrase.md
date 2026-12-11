# Plan 265: a disk passphrase of 4 characters, refused at once when shorter

## Status

- **Priority**: P2
- **Effort**: XS
- **Risk**: LOW. Only the installer's disk passphrase rule changes: the
  minimum goes from 8 to 4, and the interactive prompt checks it before the
  second entry. `--config` answers are checked against the same constant.
- **Depends on**: 260 (the installer)
- **Category**: distribution
- **Planned at**: 2026-12-11, after luna's install (below)
- **State**: DONE 2026-12-11 (`tests/test-installer.sh` 110/110)

## What happened (luna, 2026-12-11)

The owner installed luna with `haseen installer` (plans 262–264) and found
afterwards that the disk passphrase had to be 8 characters or more, without
having seen that rule: "haseen forced 8 charchteris make them at least 4 never
show that it need 4".

## Cause

- The rule was `[[ ${#SI[luks_passphrase]} -ge 8 ]]` in `si_check_disk_answers`
  (`share/haseen/lib/system-install.sh`, before this plan at line 115).
- The only place the prompt named it was the placeholder of
  `gum input --password --placeholder 'Disk passphrase (8 characters or more)'`
  (`bin/haseen-installer`, before this plan at line 96). gum draws a
  placeholder only while the field is empty, so it is gone at the first key.
- A short passphrase was refused only by `si_validate_disk`, after it had been
  typed twice, with `Error: luks_passphrase needs at least 8 characters`.
- cryptsetup itself sets no minimum on this machine: `cryptsetup --version`
  prints `cryptsetup 2.8.9 flags: UDEV BLKID KEYRING KERNEL_CAPI HW_OPAL`, and
  `ldd` shows no libpwquality or passwdqc linked.

## Change

- `SI_LUKS_MIN=4` in `system-install.sh`; `si_check_disk_answers` checks
  against it and names it in its error, so `--config` and presets follow too.
- `ask_secret PROMPT [MIN]` in `bin/haseen-installer` refuses a first entry
  shorter than MIN with `Needs at least MIN characters; try again.` and asks
  again before the confirmation entry. The disk prompt is `Disk passphrase`,
  with no rule up front, as the owner asked (2026-12-11, "Say it only when
  too short").
- The user password keeps no minimum, as before.

## Rejected

- **Showing the rule up front** (a header line above the box): offered to the
  owner, who chose to see it only when a passphrase is too short.
- **No minimum at all**: the owner asked for at least 4.
- **Checking after the second entry, as before**: typing a passphrase twice to
  learn it is too short is the complaint.

## Evidence

- `tests/test-installer.sh`: a 3-character answer in `--config` is refused
  with `luks_passphrase needs at least 4`; at the terminal a 3-character first
  entry logs `Needs at least 4 characters; try again.`, is asked again, and a
  4-character one is accepted; no disk prompt names a rule.
