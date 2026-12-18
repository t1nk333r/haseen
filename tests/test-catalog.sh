# shellcheck shell=bash
# haseen:covers bin/haseen-font-set bin/haseen-hook bin/haseen-install bin/haseen-layer-apply
# haseen:covers bin/haseen-layer-status bin/haseen-password bin/haseen-refresh bin/haseen-remove
# haseen:covers bin/haseen-restart bin/haseen-shell-ipc bin/haseen-shell-restart bin/haseen-time
# haseen:covers bin/haseen-update share/haseen/VERSION share/haseen/branding/**
# haseen:covers share/haseen/default/catalog.json share/haseen/default/foot/**
# haseen:covers share/haseen/default/hypr/** share/haseen/default/shell.json
# haseen:covers share/haseen/layers/{base,chaotic,desktop,gaming,flatpak,shell}/**
# haseen:covers share/haseen/migrations/1797028001-strata.sh share/haseen/migrations/1797031577-strata-file-chooser.sh
# haseen:covers share/haseen/migrations/1797246845-omacut.sh
# haseen:covers share/haseen/lib/strata.sh
# haseen:covers share/haseen/lib/{branding,catalog,greeter,layers,packages,preflight,shellrc}.sh
# haseen:covers share/haseen/lib/terminal.sh tests/fixtures/desk-cachyos-amd/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Plan 017: the app catalog, `haseen install|remove` dispatch per source,
# update/time/password/restart/refresh plans, the LUKS typed-confirmation
# gate, the flatpak layer and the floating-terminal re-exec. Hermetic: a copy
# of the desk-cachyos-amd fixture extended per case, stub PATH, scratch HOME.

CATALOG="$HASEEN_PATH/default/catalog.json"

# cat_root — the fixture copy every case reads as / (sets ROOT).
cat_root() {
    ROOT="$SANDBOX/root"
    cp -a "$FIXTURES/desk-cachyos-amd" "$ROOT"
    mkdir -p "$ROOT/var/lib/pacman/local" "$ROOT/proc/self" "$ROOT/sys/block" \
        "$ROOT/usr/share/zoneinfo/Europe" "$ROOT/var/lib/flatpak/app"
    touch "$ROOT/usr/share/zoneinfo/Europe/Berlin"
    export HASEEN_SYSROOT="$ROOT"
    # Read-only probes and user-level tools a dry run must never reach.
    local c
    for c in mise fwupdmgr timedatectl passwd rfkill nmcli fzf foot kitty alacritty ghostty; do
        stub "$c" "echo \"STUB-CALLED: $c \$*\" >&2; exit 97"
    done
    unset HYPRLAND_INSTANCE_SIGNATURE
    # Commands run inline: stdin here is not a TTY, and the real terminal must
    # never open on the live session. The re-exec test below unsets this.
    export HASEEN_INLINE=1 TERMINAL=foot
}

pkg_fixture() { mkdir -p "$ROOT/var/lib/pacman/local/$1-1.0-1"; }

# --- catalog validity --------------------------------------------------------
assert_eq "catalog: valid JSON" 0 "$(jq empty "$CATALOG" >/dev/null 2>&1; echo $?)"
assert_eq "catalog: unique ids" "" "$(jq -r '[.entries[].id] | group_by(.) | map(select(length > 1) | .[0]) | .[]' "$CATALOG")"
assert_eq "catalog: known sources only" "" "$(jq -r '.entries[] | select(.source | IN("flatpak","pacman","aur","omarchy","mise") | not) | .id' "$CATALOG")"
assert_eq "catalog: required fields" "" "$(jq -r '.entries[] | select([.id,.label,.icon,.source,.ref,.category] | any(. == null or . == "")) | .id' "$CATALOG")"
assert_eq "catalog: categories exist" "" "$(jq -r '[.categories[].id] as $c | .entries[] | select(.category | IN($c[]) | not) | .id' "$CATALOG")"
assert_eq "catalog: no web apps" "" "$(jq -r '.entries[] | select((.id + " " + .label + " " + .ref | ascii_downcase) | test("webapp|web app|https?:|xbox cloud|xbox-cloud")) | .id' "$CATALOG")"
assert_eq "catalog: flatpak refs are app ids" "" "$(jq -r '.entries[] | select(.source == "flatpak") | .ref' "$CATALOG" | grep -Ev '^[A-Za-z][A-Za-z0-9_-]*(\.[A-Za-z0-9_-]+){2,}$' || true)"
assert_eq "catalog: package refs are package names" "" "$(jq -r '.entries[] | select(.source == "pacman" or .source == "aur" or .source == "omarchy") | .ref | split(" ")[]' "$CATALOG" | grep -Ev '^[a-z0-9@._+][a-z0-9@._+-]*$' || true)"
assert_eq "catalog: fonts carry a family" "" "$(jq -r '.entries[] | select(.category == "font" and (.family // "") == "") | .id' "$CATALOG")"
# The development category holds language toolchains (mise), the Docker
# databases and plain CLI tools (gh, lazygit, mise, dua, tealdeer: plan 038;
# tmux, herdr: plan 044).
# What still has to hold: a versioned "tool@version" ref is a mise entry, and a
# container entry is run by the docker package.
assert_eq "catalog: versioned dev refs go through mise" "" "$(jq -r '.entries[] | select(.category == "development" and (.ref | test("@")) and .source != "mise") | .id' "$CATALOG")"
assert_eq "catalog: dev databases run in docker" "" "$(jq -r '.entries[] | select(.container != null and .ref != "docker") | .id' "$CATALOG")"
# pullsOmarchy lets --yes accept omarchy as a dependency: flea alone (owner).
assert_eq "catalog: only flea pulls omarchy" "flea" "$(jq -r '.entries[] | select(.pullsOmarchy == true) | .id' "$CATALOG")"
assert_eq "catalog: an omarchy puller comes from a repo, not Flathub" "aur" "$(jq -r '.entries[] | select(.pullsOmarchy == true) | .source' "$CATALOG")"
# Strata, the desktop layer's GUI file manager, comes from [omarchy] and needs
# no omarchy package (plan 285).
assert_eq "catalog: strata comes from [omarchy]" "omarchy strata" "$(jq -r '.entries[] | select(.id == "strata") | "\(.source) \(.ref)"' "$CATALOG")"
assert_contains "the desktop layer installs strata from [omarchy]" \
    "$(cat "$REPO/share/haseen/layers/desktop/packages.txt")" "omarchy:strata "
# The vendor mimeapps.list names these, so the catalog has to carry them.
assert_eq "catalog: every default handler app is listed" "" "$(for id in strata yazi flea imv mpv papers; do jq -e --arg i "$id" 'any(.entries[]; .id == $i)' "$CATALOG" >/dev/null || echo "$id"; done)"
assert_contains "catalog: Flathub verification date" "$(jq -r .flathubVerified "$CATALOG")" "2026-"
assert_contains "catalog: browsers are Flatpaks" "$(jq -r '[.entries[] | select(.category == "browser") | .source] | unique | join(",")' "$CATALOG")" "flatpak"
# Helium is not on Flathub (plan 070): helium-browser-bin from Chaotic-AUR.
# Brave Origin neither (plan 068, merged menu): brave-origin-bin.
assert_eq "catalog: browsers only Flatpaks, but Helium and Brave Origin" "flatpak" "$(jq -r '[.entries[] | select(.category == "browser" and .id != "helium" and .id != "brave-origin") | .source] | unique | join(",")' "$CATALOG")"

# --- install dispatch per source (dry-run) ------------------------------------
sandbox catalog-install
cat_root
all=""

capture haseen install app firefox --dry-run
all+="$OUTPUT"
assert_status "flatpak: exit" 0 "$STATUS"
assert_contains "flatpak: adds Flathub for the user" "$OUTPUT" "DRYRUN: flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo"
assert_contains "flatpak: installs into the user installation" "$OUTPUT" "DRYRUN: flatpak install --user flathub org.mozilla.firefox"

mkdir -p "$HOME/.local/share/flatpak/repo"
printf '[remote "flathub"]\nurl=https://dl.flathub.org/repo/\n' >"$HOME/.local/share/flatpak/repo/config"
capture haseen install flatpak com.spotify.Client --dry-run --yes
all+="$OUTPUT"
assert_not_contains "flatpak: remote not re-added" "$OUTPUT" "remote-add"
assert_contains "flatpak id: -y with --yes" "$OUTPUT" "DRYRUN: flatpak install --user -y flathub com.spotify.Client"
capture haseen install flatpak 'evil;rm -rf' --dry-run
assert_status "flatpak id: bad id refused" 1 "$STATUS"
assert_contains "flatpak id: bad id message" "$OUTPUT" "not a Flatpak app id"

capture haseen install app kitty --dry-run
all+="$OUTPUT"
assert_contains "pacman: repo package" "$OUTPUT" "DRYRUN: sudo pacman -S --needed kitty"

capture haseen install app Cursor --dry-run
all+="$OUTPUT"
assert_contains "aur: by label, via the helper" "$OUTPUT" "DRYRUN: paru -S --needed cursor-bin"

capture haseen install app xbox-controllers --dry-run
all+="$OUTPUT"
assert_contains "aur: xpadneo" "$OUTPUT" "DRYRUN: paru -S --needed xpadneo-dkms"
assert_contains "aur: xpad blacklisted" "$OUTPUT" "DRYRUN: write /etc/modprobe.d/haseen-xpadneo.conf"
assert_contains "aur: input group" "$OUTPUT" "usermod -aG input"

capture haseen install dev python --dry-run
all+="$OUTPUT"
assert_contains "mise: python" "$OUTPUT" "DRYRUN: mise use --global python@latest"
assert_contains "mise: uv" "$OUTPUT" "DRYRUN: mise use --global uv@latest"
capture haseen install dev ruby --dry-run
all+="$OUTPUT"
assert_contains "mise: build deps from pacman" "$OUTPUT" "DRYRUN: sudo pacman -S --needed libyaml"
capture haseen install dev cobol --dry-run
assert_status "dev: unknown language refused" 1 "$STATUS"

capture haseen install font "Fira Code" --dry-run
all+="$OUTPUT"
assert_contains "font: nerd font package" "$OUTPUT" "DRYRUN: sudo pacman -S --needed ttf-firacode-nerd"
if [[ -x $REPO/bin/haseen-font-set || -x $REPO/bin/haseen-font ]]; then
    assert_contains "font: switches to it" "$OUTPUT" "FiraCode Nerd Font"
else
    assert_contains "font: hint without font set" "$OUTPUT" "installed FiraCode Nerd Font"
fi
capture haseen install font kitty --dry-run
assert_status "font: non-font refused" 1 "$STATUS"

capture haseen install app postgresql --dry-run
all+="$OUTPUT"
assert_contains "docker db: engine" "$OUTPUT" "DRYRUN: sudo pacman -S --needed docker"
assert_contains "docker db: socket" "$OUTPUT" "DRYRUN: sudo systemctl enable --now docker.socket"
assert_contains "docker db: loopback container" "$OUTPUT" "DRYRUN: sudo docker run -d --restart unless-stopped -p 127.0.0.1:5432:5432 --name postgres18 -e POSTGRES_HOST_AUTH_METHOD=trust postgres:18"

capture haseen install app steam --dry-run
all+="$OUTPUT"
assert_status "steam: exit" 0 "$STATUS"
assert_contains "steam: through the gaming layer" "$OUTPUT" "apply order: base chaotic desktop gaming"
assert_contains "steam: 32-bit drivers come along" "$OUTPUT" "lib32-vulkan-radeon"

capture haseen install package htop 'bad;name' --dry-run
assert_status "package: bad name refused" 1 "$STATUS"
assert_contains "package: bad name message" "$OUTPUT" "invalid package name"
capture haseen install package htop --dry-run
all+="$OUTPUT"
assert_contains "package: named" "$OUTPUT" "DRYRUN: sudo pacman -S --needed htop"
capture haseen install package --dry-run
all+="$OUTPUT"
assert_contains "package: picker plan" "$OUTPUT" "pick packages from 'pacman -Slq' with fzf"
capture haseen install aur --dry-run
all+="$OUTPUT"
assert_contains "aur: picker plan" "$OUTPUT" "-Slqa' with fzf"
# The picked names take the source order, not a direct build (plan 185).
assert_contains "aur: picker plan names the source order" "$OUTPUT" "then: haseen install aur <picked> (an official repo, Chaotic-AUR, [omarchy], the AUR last)"
assert_not_contains "aur: picker plan builds nothing directly" "$OUTPUT" "-S --needed <picked>"
capture haseen install app no-such-app --dry-run
assert_status "app: unknown refused" 1 "$STATUS"
assert_contains "app: unknown message" "$OUTPUT" "not in the catalog"

assert_dry_pure "install" "$all"
assert_eq "install dry-runs wrote nothing but the fixture remote" "$HOME/.local/share/flatpak/repo/config" "$(find "$HOME" -type f)"

# --- installed detection (files only) -------------------------------------------
pkg_fixture kitty
pkg_fixture ttf-firacode-nerd
mkdir -p "$HOME/.local/share/flatpak/app/org.mozilla.firefox" "$ROOT/var/lib/flatpak/app/com.spotify.Client" \
    "$HOME/.local/share/mise/installs/python/3.14.0" "$HOME/.local/share/mise/installs/uv/0.9.0"
capture haseen install app --installed
assert_eq "installed: ids from files" "$(printf '%s\n' firefox kitty spotify fira-code python)" "$OUTPUT"
capture haseen install app --installed kitty
assert_status "installed: one id yes" 0 "$STATUS"
capture haseen install app --installed zed
assert_status "installed: one id no" 1 "$STATUS"
capture haseen install app --list font
assert_contains "list: fonts" "$OUTPUT" $'iosevka\tpacman\tIosevka'
assert_not_contains "list: category filter" "$OUTPUT" "firefox"

capture haseen install app firefox --dry-run
assert_contains "flatpak: already installed is a no-op" "$OUTPUT" "org.mozilla.firefox is already installed"
assert_not_contains "flatpak: no reinstall" "$OUTPUT" "flatpak install"

# --- remove dispatch -----------------------------------------------------------
all=""
capture haseen remove app firefox --dry-run
all+="$OUTPUT"
assert_contains "remove flatpak: user scope" "$OUTPUT" "DRYRUN: flatpak uninstall --user org.mozilla.firefox"
capture haseen remove flatpak com.spotify.Client --dry-run
all+="$OUTPUT"
assert_contains "remove flatpak: system scope fallback" "$OUTPUT" "DRYRUN: flatpak uninstall --system com.spotify.Client"
capture haseen remove app kitty --dry-run
all+="$OUTPUT"
assert_contains "remove pacman" "$OUTPUT" "DRYRUN: sudo pacman -Rns kitty"
capture haseen remove app helix --dry-run
all+="$OUTPUT"
assert_contains "remove pacman: not installed is a no-op" "$OUTPUT" "not installed: helix"
capture haseen remove dev python --dry-run
all+="$OUTPUT"
assert_contains "remove mise" "$OUTPUT" "DRYRUN: mise unuse --global python"
assert_contains "remove mise: every tool" "$OUTPUT" "DRYRUN: mise unuse --global uv"
capture haseen remove font fira-code --dry-run
all+="$OUTPUT"
assert_contains "remove font" "$OUTPUT" "DRYRUN: sudo pacman -Rns ttf-firacode-nerd"
capture haseen remove app redis --dry-run
all+="$OUTPUT"
assert_contains "remove docker db: container only" "$OUTPUT" "DRYRUN: sudo docker rm -f redis"
assert_not_contains "remove docker db: engine stays" "$OUTPUT" "pacman -Rns docker"
capture haseen remove package --dry-run
all+="$OUTPUT"
assert_contains "remove package: picker plan" "$OUTPUT" "'pacman -Qqe' with fzf"
assert_dry_pure "remove" "$all"

# --- update, time, password user, restart, refresh (dry-run) ------------------
all=""
capture haseen update system --dry-run
all+="$OUTPUT"
assert_contains "update: opens on haseen's name" "$OUTPUT" "[*] haseen update: system"
assert_not_contains "update: never Omarchy's" "$OUTPUT" "Omarchy"
assert_contains "update: repos" "$OUTPUT" "DRYRUN: sudo pacman -Syu"
# Plan 103: the AUR phase runs cold. Its PKGBUILDs never see the timestamp
# pacman's step left, and paru uses the sudo on PATH, with no sudo loop.
assert_contains "update: AUR, cold" "$OUTPUT" \
    $'DRYRUN: sudo -k\nDRYRUN: paru --sudo sudo --nosudoloop -Sua (each sudo it runs is sudo -N: it asks, and caches nothing)\nDRYRUN: sudo -k'
assert_contains "update: the repositories come before the cold AUR phase" "$OUTPUT" \
    $'DRYRUN: sudo pacman -Syu\n[*] AUR (paru)\nDRYRUN: sudo -k'
assert_contains "update: user flatpaks" "$OUTPUT" "DRYRUN: flatpak update --user"
assert_contains "update: system flatpaks when present" "$OUTPUT" "DRYRUN: flatpak update --system"
# A machine that still carries the omarchy package has a pacman hook that aborts
# any -Syu not started by `omarchy update`; haseen update must get through it.
guard_root="$SANDBOX/omarchy-guard"
mkdir -p "$guard_root/usr/share/libalpm/hooks"
: >"$guard_root/usr/share/libalpm/hooks/00-omarchy-update-guard.hook"
capture env HASEEN_SYSROOT="$guard_root" haseen update system --dry-run
assert_contains "update: passes Omarchy's pacman guard where it is installed" "$OUTPUT" \
    "DRYRUN: sudo env OMARCHY_ALLOW_DIRECT_PACMAN=1 pacman -Syu"
# Under systemd, pacman runs in a scope of PID 1's, so a logout or systemd's
# own re-exec mid-upgrade cannot kill the transaction (plan 103). The guard's
# variable is set outside the scope, which runs pacman as its own child.
mkdir -p "$guard_root/run/systemd/system"
capture env HASEEN_SYSROOT="$guard_root" haseen update system --dry-run
assert_contains "update: pacman runs in its own scope under systemd" "$OUTPUT" \
    "DRYRUN: sudo env OMARCHY_ALLOW_DIRECT_PACMAN=1 systemd-run --scope --quiet --collect pacman -Syu"
assert_dry_pure "update with a scope" "$OUTPUT"
# systemd running but no systemd-run to be found (plan 111): pacman runs
# without the scope rather than not at all. The PATH is this one's, with
# systemd-run taken out of it.
nosr="$SANDBOX/no-systemd-run"
mkdir -p "$nosr/bin"
cp -as /usr/bin/. "$nosr/bin/"
rm -f "$nosr/bin/systemd-run"
mv "$SANDBOX/stubs/systemd-run" "$SANDBOX/systemd-run.off"
capture env PATH="$SANDBOX/stubs:$REPO/bin:$nosr/bin" HASEEN_SYSROOT="$guard_root" haseen update system --dry-run
mv "$SANDBOX/systemd-run.off" "$SANDBOX/stubs/systemd-run"
assert_status "update: systemd without systemd-run still updates" 0 "$STATUS"
assert_contains "update: and pacman runs without the scope" "$OUTPUT" \
    "DRYRUN: sudo env OMARCHY_ALLOW_DIRECT_PACMAN=1 pacman -Syu"
assert_not_contains "update: no systemd-run is planned" "$OUTPUT" "systemd-run"
rm -rf "$nosr" "$guard_root/run/systemd/system" "$guard_root/usr/share/libalpm/hooks/00-omarchy-update-guard.hook"
mkdir -p "$guard_root/elsewhere"
ln -s ../../elsewhere "$guard_root/run/systemd/system"
capture env HASEEN_SYSROOT="$guard_root" haseen update system --dry-run
assert_contains "update: a linked /run/systemd/system is not systemd" "$OUTPUT" "DRYRUN: sudo pacman -Syu"
assert_not_contains "update: and gets no scope" "$OUTPUT" "systemd-run"
# yay gets its own spelling of "no sudo loop". Only where no real paru would
# be found once the sandbox's stub is gone (a dry run executes neither).
if [[ ! -e /usr/bin/paru && ! -e /bin/paru ]]; then
    mv "$SANDBOX/stubs/paru" "$SANDBOX/stubs/paru.off"
    capture haseen update system --dry-run
    assert_contains "update: yay runs cold too" "$OUTPUT" \
        "DRYRUN: yay --sudo sudo --sudoloop=false -Sua (each sudo it runs is sudo -N: it asks, and caches nothing)"
    mv "$SANDBOX/stubs/paru.off" "$SANDBOX/stubs/paru"
fi
capture haseen update firmware --dry-run --yes
all+="$OUTPUT"
assert_contains "firmware: refresh" "$OUTPUT" "DRYRUN: fwupdmgr refresh --force"
assert_contains "firmware: update as root" "$OUTPUT" "DRYRUN: sudo fwupdmgr update"
capture haseen update kernel --dry-run
assert_status "update: unknown target" 2 "$STATUS"

# A real (not dry) update on a terminal, as the floating terminal runs it:
# the banner must not stop it (plan 060: it read a file plan 059 removed, so
# every click on an update button ended at "No such file" before pacman).
# Root, AUR and Flatpak are stubs that only record their arguments.
tty_bin="$SANDBOX/update-tty"
mkdir -p "$tty_bin"
for c in sudo paru flatpak; do
    printf '#!/bin/sh\necho "RAN: %s $*"\n' "$c" >"$tty_bin/$c"
    chmod +x "$tty_bin/$c"
done
# No Flatpak updates pending: haseen would ask about them on this terminal,
# and the test types nothing (plan 306).
printf '#!/bin/sh\n[ "$1" = remote-ls ] && exit 0\necho "RAN: flatpak $*"\n' >"$tty_bin/flatpak"
capture env PATH="$tty_bin:$PATH" script -qec "haseen update system" /dev/null
assert_status "update on a TTY: completes" 0 "$STATUS"
assert_not_contains "update on a TTY: no missing banner file" "$OUTPUT" "No such file"
assert_contains "update on a TTY: shows the mark's logo" "$OUTPUT" "$(head -n1 "$HASEEN_PATH/branding/logo-kufic.txt")"
assert_contains "update on a TTY: reaches pacman" "$OUTPUT" "RAN: sudo pacman -Syu"
assert_contains "update on a TTY: reaches the AUR" "$OUTPUT" "RAN: paru --sudo sudo --nosudoloop -Sua"
# That stub's -h names no -N, as sudo-rs's would not: the AUR phase still
# drops the timestamp before and after, and says what it could not do.
tty_out="${OUTPUT//$'\r'/}"
assert_contains "update without sudo -N: cold before, and says so" "$tty_out" \
    $'RAN: sudo -k\nWarning: this sudo has no -N (--no-update)'
assert_contains "update without sudo -N: and cold after" "$tty_out" \
    $'RAN: paru --sudo sudo --nosudoloop -Sua\nRAN: sudo -k'

# The cold AUR phase for real (plan 103), with a sudo that has -N and a paru
# that runs sudo the way a helper and a PKGBUILD would: every sudo it runs
# carries -N but the stand-alone modes, its sudo is the one run_cold put on
# PATH, the timestamp is dropped around it, and nothing is left behind.
cold_bin="$SANDBOX/update-cold"
cold_log="$SANDBOX/update-cold.log"
cold_tmp="$SANDBOX/update-cold-tmp"
mkdir -p "$cold_bin" "$cold_tmp"
: >"$cold_log"
cat >"$cold_bin/sudo" <<EOF
#!/bin/sh
echo "SUDO: \$*" >>"$cold_log"
if [ "\$1" = -h ]; then
    echo 'usage: sudo -h | -K | -k | -V'
    echo 'usage: sudo [-ABbEHkNnPS] [-C num] [-D directory]'
fi
EOF
cat >"$cold_bin/paru" <<EOF
#!/bin/sh
echo "PARU: \$*" >>"$cold_log"
echo "PARU-SUDO: \$(command -v sudo)" >>"$cold_log"
sudo pacman -U example-1-1-x86_64.pkg.tar.zst
sudo -n true
sudo -k
EOF
printf '#!/bin/sh\n' >"$cold_bin/flatpak"
chmod +x "$cold_bin/sudo" "$cold_bin/paru" "$cold_bin/flatpak"
capture env PATH="$cold_bin:$PATH" TMPDIR="$cold_tmp" script -qec "haseen update system" /dev/null
assert_status "cold AUR phase: the update completes" 0 "$STATUS"
assert_eq "cold AUR phase: what sudo was asked, in order" \
    "SUDO: pacman -Syu|SUDO: -k|SUDO: -h|PARU: --sudo sudo --nosudoloop -Sua|SUDO: -N pacman -U example-1-1-x86_64.pkg.tar.zst|SUDO: -N -n true|SUDO: -k|SUDO: -k" \
    "$(grep -v '^PARU-SUDO' "$cold_log" | paste -sd'|' -)"
assert_contains "cold AUR phase: paru's sudo is run_cold's" "$(grep '^PARU-SUDO' "$cold_log")" "$cold_tmp/haseen-sudo."
assert_eq "cold AUR phase: the wrapper is removed after" "" "$(find "$cold_tmp" -mindepth 1)"
assert_not_contains "cold AUR phase: no warning with -N" "$OUTPUT" "no -N"

capture haseen time sync --dry-run
all+="$OUTPUT"
assert_contains "time sync: ntp" "$OUTPUT" "DRYRUN: sudo timedatectl set-ntp true"
assert_contains "time sync: restart" "$OUTPUT" "DRYRUN: sudo systemctl restart systemd-timesyncd.service"
capture haseen time timezone Europe/Berlin --dry-run
all+="$OUTPUT"
assert_contains "timezone: set" "$OUTPUT" "DRYRUN: sudo timedatectl set-timezone Europe/Berlin"
# Set for real (sudo and the shell stand-ins), the bar clock is told at once
# (plan 216).
tz_bin="$SANDBOX/tz-bin"
mkdir -p "$tz_bin"
printf '#!/bin/sh\necho "sudo $*" >>"%s"\n' "$SANDBOX/tz.log" >"$tz_bin/sudo"
printf '#!/bin/sh\necho "haseen $*" >>"%s"\n' "$SANDBOX/tz.log" >"$tz_bin/haseen"
chmod +x "$tz_bin/sudo" "$tz_bin/haseen"
capture env PATH="$tz_bin:$PATH" HASEEN_INLINE=1 "$REPO/bin/haseen-time" timezone Europe/Berlin
assert_eq "timezone: set, then the bar clock resyncs" "sudo timedatectl set-timezone Europe/Berlin
haseen shell ipc clock resync" "$(cat "$SANDBOX/tz.log")"
capture haseen time timezone ../../etc/passwd --dry-run
assert_status "timezone: path climb refused" 1 "$STATUS"
capture haseen time timezone Mars/Olympus --dry-run
assert_status "timezone: unknown refused" 1 "$STATUS"
capture haseen time timezone --dry-run
all+="$OUTPUT"
assert_contains "timezone: picker plan" "$OUTPUT" "timedatectl list-timezones' with fzf"

capture haseen password user --dry-run
all+="$OUTPUT"
assert_contains "password user" "$OUTPUT" "DRYRUN: passwd"

printf 'i2c_hid_acpi 16384 0 - Live 0x0\nhid_multitouch 36864 0 - Live 0x0\n' >"$ROOT/proc/modules"
for t in audio wifi bluetooth trackpad shell; do
    capture haseen restart "$t" --dry-run
    assert_status "restart $t: exit" 0 "$STATUS"
    all+="$OUTPUT"
done
capture haseen restart audio --dry-run
assert_contains "restart audio" "$OUTPUT" "DRYRUN: systemctl --user restart pipewire.service pipewire-pulse.service wireplumber.service"
capture haseen restart trackpad --dry-run
assert_contains "restart trackpad: unload" "$OUTPUT" "DRYRUN: sudo modprobe -r i2c_hid_acpi"
assert_contains "restart trackpad: reload" "$OUTPUT" "DRYRUN: sudo modprobe i2c_hid_acpi"
capture haseen restart bluetooth --dry-run
assert_contains "restart bluetooth" "$OUTPUT" "DRYRUN: sudo systemctl restart bluetooth.service"
capture haseen restart wifi --dry-run
assert_contains "restart wifi" "$OUTPUT" "DRYRUN: nmcli radio wifi on"

mkdir -p "$HOME/.config/hypr"
echo '-- mine' >"$HOME/.config/hypr/hyprland.lua"
capture haseen refresh hyprland --dry-run
all+="$OUTPUT"
assert_contains "refresh hyprland: backup first" "$OUTPUT" "DRYRUN: cp -a -- $HOME/.config/hypr/hyprland.lua $HOME/.config/hypr/hyprland.lua.bak."
assert_contains "refresh hyprland: default copied" "$OUTPUT" "DRYRUN: install -Dm644 -- $HASEEN_PATH/default/hypr/user/hyprland.lua $HOME/.config/hypr/hyprland.lua"
assert_eq "refresh hyprland: dry-run left the file" "-- mine" "$(<"$HOME/.config/hypr/hyprland.lua")"
capture haseen refresh shell --dry-run
all+="$OUTPUT"
assert_contains "refresh shell: seeded when missing" "$OUTPUT" "DRYRUN: install -Dm644 -- $HASEEN_PATH/layers/shell/files/shell.json $HOME/.config/haseen/shell.json"
assert_dry_pure "update/time/password/restart/refresh" "$all"

# refresh for real (user files only, scratch HOME): backup holds the old file.
capture haseen refresh hyprland --yes
assert_status "refresh hyprland: exit" 0 "$STATUS"
assert_eq "refresh hyprland: default in place" "$(<"$HASEEN_PATH/default/hypr/user/hyprland.lua")" "$(<"$HOME/.config/hypr/hyprland.lua")"
bak=("$HOME"/.config/hypr/hyprland.lua.bak.*)
assert_eq "refresh hyprland: backup kept" "-- mine" "$(<"${bak[0]}")"
mkdir -p "$HOME/.config/haseen"
printf '{"bar":{"position":"left"},"plugins":{"haseen.nightlight":{"enabled":true,"settings":{"temperature":3000}}}}\n' >"$HOME/.config/haseen/shell.json"
capture haseen refresh nightlight --dry-run
assert_dry_pure "refresh nightlight" "$OUTPUT"
assert_contains "refresh nightlight: ipc planned" "$OUTPUT" "shell ipc nightlight refresh"
capture haseen refresh nightlight --yes
assert_eq "refresh nightlight: settings dropped, rest kept" '{"bar":{"position":"left"},"plugins":{"haseen.nightlight":{"enabled":true}}}' "$(jq -c . "$HOME/.config/haseen/shell.json")"
bak=("$HOME"/.config/haseen/shell.json.bak.*)
assert_contains "refresh nightlight: backup kept" "$(<"${bak[0]}")" '"temperature":3000'

# --- password drive: LUKS detection and the typed confirmation ---------------
luks_dm() { # DM NAME UUID [SLAVE...]
    local d="$ROOT/sys/block/$1" s
    mkdir -p "$d/dm" "$d/slaves"
    echo "$2" >"$d/dm/name"
    echo "$3" >"$d/dm/uuid"
    shift 3
    for s in "$@"; do mkdir -p "$d/slaves/$s"; done
}
mountinfo() { printf '22 1 0:26 /@ / rw,relatime shared:1 - btrfs %s rw,subvol=/@\n' "$1" >"$ROOT/proc/self/mountinfo"; }

luks_dm dm-0 luks-root CRYPT-LUKS2-0123abcd-luks-root nvme0n1p2
mountinfo /dev/mapper/luks-root
capture haseen password drive --dry-run
assert_status "drive: dry-run exit" 0 "$STATUS"
assert_dry_pure "drive" "$OUTPUT"
assert_contains "drive: warning shown" "$OUTPUT" "the data"
assert_contains "drive: root LUKS partition" "$OUTPUT" "DRYRUN: sudo cryptsetup luksChangeKey --verify-passphrase --pbkdf argon2id /dev/nvme0n1p2"

# The gate: no dry-run, prompts read from a pipe (HASEEN_INLINE skips the
# terminal). A wrong word, an empty answer and --yes all refuse before any
# privileged binary runs.
capture env HASEEN_INLINE=1 bash -c 'echo change | haseen password drive'
assert_status "drive: wrong word refused" 1 "$STATUS"
assert_contains "drive: refusal message" "$OUTPUT" "not confirmed; nothing was changed"
assert_not_contains "drive: nothing ran on refusal" "$OUTPUT" "STUB-CALLED"
capture env HASEEN_INLINE=1 bash -c 'haseen password drive --yes </dev/null'
assert_status "drive: --yes does not bypass" 1 "$STATUS"
assert_not_contains "drive: nothing ran with --yes" "$OUTPUT" "STUB-CALLED"
capture env HASEEN_INLINE=1 bash -c 'echo CHANGE | haseen password drive'
assert_contains "drive: typed word reaches cryptsetup" "$OUTPUT" "STUB-CALLED: sudo cryptsetup luksChangeKey --verify-passphrase --pbkdf argon2id /dev/nvme0n1p2"

# LVM on LUKS1: follow dm slaves down to the crypt mapping.
rm -rf "$ROOT/sys/block"
luks_dm dm-0 cryptlvm CRYPT-LUKS1-89ef-cryptlvm sda2
luks_dm dm-1 vg-root LVM-abcdef dm-0
mountinfo /dev/mapper/vg-root
capture haseen password drive --dry-run
assert_contains "drive: LVM on LUKS1, no argon2" "$OUTPUT" "DRYRUN: sudo cryptsetup luksChangeKey --verify-passphrase /dev/sda2"
mountinfo /dev/nvme0n1p3
capture haseen password drive --dry-run
assert_status "drive: plain root refused" 1 "$STATUS"
assert_contains "drive: plain root message" "$OUTPUT" "no disk encryption"

# --- flatpak layer -------------------------------------------------------------
sandbox catalog-layer
cat_root
capture haseen layer apply flatpak --dry-run
assert_status "layer flatpak: exit" 0 "$STATUS"
assert_dry_pure "layer flatpak" "$OUTPUT"
assert_contains "layer flatpak: order" "$OUTPUT" "apply order: base chaotic desktop flatpak"
assert_contains "layer flatpak: package" "$OUTPUT" "DRYRUN: sudo pacman -S --needed flatpak"
assert_contains "layer flatpak: user remote" "$OUTPUT" "DRYRUN: flatpak remote-add --user --if-not-exists flathub"
capture haseen layer status flatpak
assert_contains "layer flatpak: status names the remote" "$OUTPUT" "Flathub remote"

# --- floating terminal re-exec ------------------------------------------------
stub foot 'echo "FOOT $*"'
capture env -u HASEEN_INLINE bash -c 'haseen time sync </dev/null'
assert_contains "terminal: re-exec in foot with the floating app-id" "$OUTPUT" "FOOT --app-id=haseen.floating --title=haseen -e bash -c"
assert_contains "terminal: runs the same command" "$OUTPUT" "$REPO/bin/haseen-time sync"
assert_not_contains "terminal: nothing ran outside it" "$OUTPUT" "STUB-CALLED"
stub kitty 'echo "KITTY $*"'
capture env -u HASEEN_INLINE TERMINAL=kitty bash -c 'haseen password user </dev/null'
assert_contains "terminal: \$TERMINAL honored" "$OUTPUT" "KITTY --class=haseen.floating"
capture env -u HASEEN_INLINE bash -c 'haseen install app --installed </dev/null'
assert_not_contains "terminal: read-only queries stay inline" "$OUTPUT" "FOOT"

# --- the [omarchy] dependency pull --------------------------------------------
# omarchy and omarchy-settings stay refused as targets. An install whose
# closure brings them in prints the closure and asks; --yes answers only for
# flea, the entry the owner approved ("pullsOmarchy"), and refuses for the
# rest ([omarchy]'s learn-omarchy and elsewhen also depend on omarchy). The
# fixture's NAME.deps stands in for pacman -Sp.
sandbox catalog-flea
cat_root
printf '\n[omarchy]\nInclude = /etc/pacman.d/omarchy-mirrorlist\n' >>"$ROOT/etc/pacman.conf"
mkdir -p "$ROOT/var/lib/pacman/sync"
printf '%s\n' flea localsend omacalc herdr xdg-terminal-exec learn-omarchy elsewhen >"$ROOT/var/lib/pacman/sync/omarchy.pkgs"
for p in flea learn-omarchy elsewhen; do
    printf '%s\n' omarchy-keyring omarchy-settings omarchy sddm limine-snapper-sync >"$ROOT/var/lib/pacman/sync/$p.deps"
done
printf 'libayatana-appindicator\n' >"$ROOT/var/lib/pacman/sync/localsend.deps"

capture haseen install app flea --dry-run
assert_status "flea: exit" 0 "$STATUS"
assert_dry_pure "flea" "$OUTPUT"
assert_contains "flea: names what it drags in" "$OUTPUT" "installing flea also installs omarchy omarchy-settings"
assert_contains "flea: prints the closure pacman resolves" "$OUTPUT" \
    "pacman would install: flea omarchy-keyring omarchy-settings omarchy sddm limine-snapper-sync"
for f in /etc/fonts/conf.d/50-omarchy.conf /etc/limine-entry-tool.d/omarchy-uki.conf \
    /etc/mkinitcpio.conf.d/omarchy_hooks.conf /etc/sddm.conf.d/10-wayland.conf \
    /usr/share/applications/mimeapps.list; do
    assert_contains "flea: collision $f" "$OUTPUT" "$f"
done
assert_contains "flea: says which subsystem each file lands on" "$OUTPUT" "haseen uses greetd + tuigreet"
# haseen remove runs pacman -Rns, which takes dependencies nothing else needs.
assert_contains "flea: removal takes the omarchy packages too" "$OUTPUT" \
    "removing flea with haseen remove (pacman -Rns) removes omarchy omarchy-settings and their files again"
assert_contains "flea: comes from the [omarchy] repo, not the AUR" "$OUTPUT" "DRYRUN: sudo pacman -S --needed omarchy/flea"
assert_not_contains "flea: nothing is built from the AUR" "$OUTPUT" "paru -S --needed flea"
pkg_fixture flea
capture haseen remove app flea --dry-run
assert_contains "flea: removal is pacman -Rns, as the prompt says" "$OUTPUT" "DRYRUN: sudo pacman -Rns flea"
rm -rf "$ROOT/var/lib/pacman/local/flea-1.0-1"

# The question is real: a refusal installs nothing, --yes answers it for flea.
capture env HASEEN_INLINE=1 bash -c 'echo n | haseen install app flea'
assert_status "flea: a refusal stops it" 1 "$STATUS"
assert_contains "flea: refusal message" "$OUTPUT" "not confirmed; nothing was installed"
assert_not_contains "flea: nothing ran on refusal" "$OUTPUT" "STUB-CALLED"
capture env HASEEN_INLINE=1 bash -c 'haseen install app flea --yes </dev/null'
assert_contains "flea: --yes answers the question" "$OUTPUT" "STUB-CALLED: sudo pacman -S --needed --noconfirm omarchy/flea"

# The bare routes ask the same question, and --yes answers it for flea there too.
for route in package aur; do
    capture haseen install "$route" flea --dry-run
    assert_contains "install $route flea: shows the closure" "$OUTPUT" "installing flea also installs omarchy omarchy-settings"
    assert_dry_pure "install $route flea" "$OUTPUT"
    capture env HASEEN_INLINE=1 bash -c 'echo n | haseen install "$1" flea' _ "$route"
    assert_status "install $route flea: a refusal stops it" 1 "$STATUS"
    assert_not_contains "install $route flea: nothing ran on refusal" "$OUTPUT" "STUB-CALLED"
    capture env HASEEN_INLINE=1 bash -c 'haseen install "$1" flea --yes </dev/null' _ "$route"
    assert_contains "install $route flea --yes: reaches pacman" "$OUTPUT" "STUB-CALLED: sudo pacman -S --needed --noconfirm"
    capture haseen install "$route" omarchy/flea --dry-run
    assert_status "install $route omarchy/flea: refused" 1 "$STATUS"
    assert_not_contains "install $route omarchy/flea: nothing planned" "$OUTPUT" "DRYRUN: "
done

# Any other package that brings omarchy in: asked about, refused under --yes.
for case in "package learn-omarchy" "aur elsewhen" "package flea learn-omarchy"; do
    read -ra args <<<"$case"
    capture env HASEEN_INLINE=1 bash -c 'haseen install "$@" --yes </dev/null' _ "${args[@]}"
    assert_status "install $case --yes: refused" 1 "$STATUS"
    assert_contains "install $case --yes: says why" "$OUTPUT" "which --yes never accepts"
    assert_not_contains "install $case --yes: nothing ran" "$OUTPUT" "STUB-CALLED"
    capture haseen install "${args[@]}" --dry-run --yes
    assert_status "install $case --dry-run --yes: refused as the real run would be" 1 "$STATUS"
done
capture haseen install package learn-omarchy --dry-run
assert_status "learn-omarchy dry run: plans after the question" 0 "$STATUS"
assert_contains "learn-omarchy dry run: shows the closure" "$OUTPUT" "installing learn-omarchy also installs omarchy omarchy-settings"
capture env HASEEN_INLINE=1 bash -c 'echo n | haseen install package learn-omarchy'
assert_status "learn-omarchy: a refusal stops it" 1 "$STATUS"
assert_not_contains "learn-omarchy: nothing ran on refusal" "$OUTPUT" "STUB-CALLED"
capture env HASEEN_INLINE=1 bash -c 'echo y | haseen install package learn-omarchy'
assert_contains "learn-omarchy: a typed yes installs it" "$OUTPUT" "STUB-CALLED: sudo pacman -S --needed learn-omarchy"

# A closure without them asks nothing.
capture haseen install package localsend --dry-run --yes
assert_status "localsend: exit" 0 "$STATUS"
assert_not_contains "install package localsend: no omarchy question" "$OUTPUT" "also installs omarchy"
capture haseen install app localsend --dry-run --yes
assert_contains "localsend: straight from the [omarchy] repo" "$OUTPUT" "DRYRUN: sudo pacman -S --needed --noconfirm omarchy/localsend"
assert_not_contains "localsend: no omarchy question" "$OUTPUT" "also installs omarchy"

# herdr comes from [omarchy] alone (owner, 2026-10-08), even when Chaotic-AUR
# carries it, and is skipped with a warning without [omarchy].
printf '\n[chaotic-aur]\nInclude = /etc/pacman.d/chaotic-mirrorlist\n' >>"$ROOT/etc/pacman.conf"
printf 'herdr\n' >"$ROOT/var/lib/pacman/sync/chaotic-aur.pkgs"
capture haseen install app herdr --dry-run
assert_contains "herdr: from [omarchy]" "$OUTPUT" "DRYRUN: sudo pacman -S --needed omarchy/herdr"
assert_not_contains "herdr: never Chaotic-AUR's or the AUR's build" "$OUTPUT" "chaotic-aur/herdr"
sed -i '/^\[omarchy\]/,+1d' "$ROOT/etc/pacman.conf"
capture haseen install app herdr --dry-run
assert_contains "herdr: without [omarchy], skipped with the command that adds it" "$OUTPUT" \
    "skipping herdr: haseen installs them only from Omarchy's [omarchy] repo, which is not enabled. To add them: haseen layer apply omarchy-repo"
assert_eq "herdr: without [omarchy], nothing installed" "" "$(grep -E '^DRYRUN: .*(pacman|paru) .*herdr' <<<"$OUTPUT" || true)"

# The denial itself is unchanged: omarchy is still refused as a target.
capture haseen install package omarchy --dry-run
assert_status "omarchy: still refused directly" 1 "$STATUS"
assert_contains "omarchy: refusal names the decision" "$OUTPUT" "haseen never installs 'omarchy'"
capture haseen install aur omarchy-settings --dry-run
assert_status "omarchy-settings: still refused directly" 1 "$STATUS"

# The new catalog categories reach the CLI.
capture haseen install app --list media
assert_contains "list: media" "$OUTPUT" $'mpv\tpacman\tmpv (video player)'
assert_not_contains "list: category filter" "$OUTPUT" "firefox"
capture haseen install app --list mobile
assert_contains "list: mobile" "$OUTPUT" "scrcpy"
capture haseen install app zathura --dry-run
assert_contains "zathura: the PDF backend comes with it" "$OUTPUT" "DRYRUN: sudo pacman -S --needed zathura zathura-pdf-mupdf"
capture haseen install app hyprmod --dry-run
assert_contains "hyprmod: built from the AUR" "$OUTPUT" "DRYRUN: paru -S --needed hyprmod"

# Plan 285: a migration installs Strata where the desktop layer was applied
# before Strata joined it, from [omarchy] only, as the layer does.
sandbox catalog-strata-migration
strata_migration="$HASEEN_PATH/migrations/1797028001-strata.sh"
# strata_root NAME — a CachyOS machine whose desktop layer haseen applied.
strata_root() {
    MROOT="$SANDBOX/$1"
    cp -a "$FIXTURES/desk-cachyos-amd/." "$MROOT/"
    mkdir -p "$MROOT/var/lib/haseen/layers" "$MROOT/var/lib/pacman/sync"
    printf 'version=0.1\napplied=2026-10-14T00:00:00Z\n' >"$MROOT/var/lib/haseen/layers/desktop"
}
strata_migrate() {
    capture env DRY_RUN=true HASEEN_SYSROOT="$MROOT" HASEEN_MIGRATION=1797028001-strata.sh \
        bash -Eeuo pipefail "$strata_migration"
}
strata_root repo
printf '[omarchy]\nSigLevel = Required DatabaseOptional\nServer = x\n' >>"$MROOT/etc/pacman.conf"
printf 'omarchy-keyring\nherdr\nstrata\n' >"$MROOT/var/lib/pacman/sync/omarchy.pkgs"
strata_migrate
assert_status "strata migration: plans with [omarchy]" 0 "$STATUS"
assert_dry_pure "strata migration" "$OUTPUT"
assert_eq "strata migration: Strata from [omarchy], and nothing else" \
    "DRYRUN: sudo pacman -S --needed omarchy/strata" "$OUTPUT"
mkdir -p "$MROOT/var/lib/pacman/local/strata-1.3.1-1"
strata_migrate
assert_eq "strata migration: installed already, nothing to do" "0 " "$STATUS $OUTPUT"
strata_root norepo
strata_migrate
assert_status "strata migration: without [omarchy] it still succeeds" 0 "$STATUS"
assert_contains "strata migration: without [omarchy] it says how to add Strata" "$OUTPUT" \
    "skipping strata: haseen installs them only from Omarchy's [omarchy] repo, which is not enabled. To add them: haseen layer apply omarchy-repo desktop"
assert_not_contains "strata migration: without [omarchy] nothing is installed" "$OUTPUT" "DRYRUN"
strata_root nodesktop
rm "$MROOT/var/lib/haseen/layers/desktop"
printf '[omarchy]\nServer = x\n' >>"$MROOT/etc/pacman.conf"
printf 'strata\n' >"$MROOT/var/lib/pacman/sync/omarchy.pkgs"
strata_migrate
assert_eq "strata migration: without the desktop layer, nothing to do" "0 " "$STATUS $OUTPUT"

# Plan 292: the same for Omacut, the saved recording's Trim button.
omacut_migrate() {
    capture env DRY_RUN=true HASEEN_SYSROOT="$MROOT" HASEEN_MIGRATION=1797246845-omacut.sh \
        bash -Eeuo pipefail "$HASEEN_PATH/migrations/1797246845-omacut.sh"
}
assert_contains "the desktop layer installs omacut from [omarchy]" \
    "$(cat "$REPO/share/haseen/layers/desktop/packages.txt")" "omarchy:omacut "
strata_root omacut-repo
printf '[omarchy]\nSigLevel = Required DatabaseOptional\nServer = x\n' >>"$MROOT/etc/pacman.conf"
printf 'omarchy-keyring\nomacut\n' >"$MROOT/var/lib/pacman/sync/omarchy.pkgs"
omacut_migrate
assert_dry_pure "omacut migration" "$OUTPUT"
assert_eq "omacut migration: Omacut from [omarchy], and nothing else" \
    "0|DRYRUN: sudo pacman -S --needed omarchy/omacut" "$STATUS|$OUTPUT"
mkdir -p "$MROOT/var/lib/pacman/local/omacut-0.8.4-1"
omacut_migrate
assert_eq "omacut migration: installed already, nothing to do" "0 " "$STATUS $OUTPUT"
strata_root omacut-norepo
omacut_migrate
assert_status "omacut migration: without [omarchy] it still succeeds" 0 "$STATUS"
assert_contains "omacut migration: without [omarchy] it says how to add Omacut" "$OUTPUT" \
    "skipping omacut: haseen installs them only from Omarchy's [omarchy] repo, which is not enabled. To add them: haseen layer apply omarchy-repo desktop"
strata_root omacut-nodesktop
rm "$MROOT/var/lib/haseen/layers/desktop"
omacut_migrate
assert_eq "omacut migration: without the desktop layer, nothing to do" "0 " "$STATUS $OUTPUT"

# Plan 285: a second migration makes Strata the file chooser through Strata's
# own installer, once the package is installed and Strata has no answer yet.
chooser_migration="$HASEEN_PATH/migrations/1797031577-strata-file-chooser.sh"
chooser_migrate() {
    capture env DRY_RUN=true HASEEN_SYSROOT="$MROOT" HASEEN_MIGRATION=1797031577-strata-file-chooser.sh \
        bash -Eeuo pipefail "$chooser_migration"
}
strata_root chooser
chooser_migrate
assert_eq "file chooser migration: without Strata, nothing to do" "0 " "$STATUS $OUTPUT"
mkdir -p "$MROOT/var/lib/pacman/local/strata-1.3.1-1"
chooser_migrate
assert_status "file chooser migration: with Strata it plans" 0 "$STATUS"
assert_dry_pure "file chooser migration" "$OUTPUT"
assert_contains "file chooser migration: Strata's own installer" "$OUTPUT" "DRYRUN: strata --install-portal"
mkdir -p "$HOME/.config/strata"
: >"$HOME/.config/strata/portal-opt-in-v1"
chooser_migrate
assert_eq "file chooser migration: Strata's answer stays" "0 " "$STATUS $OUTPUT"
rm -r "$HOME/.config/strata"
