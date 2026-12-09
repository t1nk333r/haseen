# shellcheck shell=bash
# haseen:covers bin/haseen-install share/haseen/lib/packages.sh share/haseen/lib/catalog.sh
# haseen:covers tests/fixtures/install-list/** tests/fixtures/desk-cachyos-amd/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Plan 252: `haseen install list FILE`, a personal package manifest installed
# through haseen's own routes: plain/aur:/omarchy: entries through
# pkg_install_manifest's source order, flatpak:, app: and dev: through the
# Flathub, catalogue and mise routes. Hermetic: a copy of the
# desk-cachyos-amd fixture, stub PATH, scratch HOME.

LIST="$FIXTURES/install-list/extras.txt"

# list_root — the fixture copy read as /, with Chaotic-AUR and [omarchy]
# enabled; REPO.pkgs lists what each repo carries (sets ROOT).
list_root() {
    ROOT="$SANDBOX/root"
    cp -a "$FIXTURES/desk-cachyos-amd" "$ROOT"
    mkdir -p "$ROOT/var/lib/pacman/local" "$ROOT/var/lib/pacman/sync" "$ROOT/var/lib/flatpak/app"
    printf '\n[chaotic-aur]\nInclude = /etc/pacman.d/chaotic-mirrorlist\n[omarchy]\nInclude = /etc/pacman.d/omarchy-mirrorlist\n' >>"$ROOT/etc/pacman.conf"
    printf '%s\n' visual-studio-code-bin paru >"$ROOT/var/lib/pacman/sync/chaotic-aur.pkgs"
    printf '%s\n' herdr flea >"$ROOT/var/lib/pacman/sync/omarchy.pkgs"
    export HASEEN_SYSROOT="$ROOT"
    stub mise 'echo "STUB-CALLED: mise $*" >&2; exit 97'
    stub fzf 'echo "STUB-CALLED: fzf $*" >&2; exit 97'
    export HASEEN_INLINE=1
}

# lst NAME CONTENT — a manifest in the sandbox (sets L).
lst() {
    L="$SANDBOX/$1.txt"
    printf '%s' "$2" >"$L"
}

sandbox install-list
list_root

# --- routing: one entry of each kind -------------------------------------------
capture haseen install list "$LIST" --dry-run
assert_status "list: exit" 0 "$STATUS"
assert_dry_pure "list" "$OUTPUT"
assert_contains "list: says what it installs" "$OUTPUT" "4 package(s), 1 Flatpak(s), 2 catalogue app(s), 1 toolchain(s)"
assert_contains "repo entry: pacman" "$OUTPUT" "DRYRUN: sudo pacman -S --needed htop"
assert_contains "aur entry Chaotic-AUR carries: prebuilt from it" "$OUTPUT" "DRYRUN: sudo pacman -S --needed chaotic-aur/visual-studio-code-bin"
assert_contains "aur entry nobody carries: the AUR, last" "$OUTPUT" "DRYRUN: paru -S --needed hyprmod"
assert_not_contains "aur entry Chaotic-AUR carries: not built" "$OUTPUT" "paru -S --needed visual-studio-code-bin"
assert_contains "omarchy entry: [omarchy] only" "$OUTPUT" "DRYRUN: sudo pacman -S --needed omarchy/herdr"
assert_contains "flatpak entry: the user installation" "$OUTPUT" "DRYRUN: flatpak install --user flathub com.github.tchx84.Flatseal"
assert_contains "app entry from pacman: the catalogue route" "$OUTPUT" "installing Kitty (pacman: kitty)"
assert_contains "app entry from pacman: installed" "$OUTPUT" "DRYRUN: sudo pacman -S --needed kitty"
assert_contains "app entry from Flathub: installed" "$OUTPUT" "DRYRUN: flatpak install --user flathub org.mozilla.firefox"
assert_contains "dev entry: mise" "$OUTPUT" "DRYRUN: mise use --global python@latest"
assert_not_contains "comments are not entries" "$OUTPUT" "Chaotic-AUR carries"
assert_not_contains "no stray empty entry" "$OUTPUT" "pacman -S --needed "$'\n'

capture haseen install list "$LIST" --dry-run --yes
assert_contains "--yes reaches pacman" "$OUTPUT" "DRYRUN: sudo pacman -S --needed --noconfirm htop"
assert_contains "--yes reaches flatpak" "$OUTPUT" "DRYRUN: flatpak install --user -y flathub com.github.tchx84.Flatseal"

capture haseen install list "$LIST"
assert_status "a real run reaches the stubs" 97 "$STATUS"
assert_contains "a real run installs through sudo pacman" "$OUTPUT" "STUB-CALLED: sudo pacman -S --needed htop"

# --- the omarchy guard ---------------------------------------------------------
for denied in omarchy aur:omarchy-settings omarchy:omarchy; do
    lst denied "htop
flatpak:com.github.tchx84.Flatseal
$denied   # never
"
    capture haseen install list "$L" --dry-run
    assert_status "denied $denied: refused" 1 "$STATUS"
    assert_contains "denied $denied: names the line" "$OUTPUT" "$L:3: haseen never installs"
    assert_not_contains "denied $denied: nothing planned" "$OUTPUT" "DRYRUN: "
done
# A package that pulls omarchy in as a dependency gets the closure guard,
# which --yes never answers for anything but flea.
printf '%s\n' omarchy-settings omarchy >"$ROOT/var/lib/pacman/sync/learn-omarchy.deps"
printf 'learn-omarchy\n' >>"$ROOT/var/lib/pacman/sync/omarchy.pkgs"
lst pulls "omarchy:learn-omarchy
"
capture env HASEEN_INLINE=1 bash -c 'haseen install list "$1" --yes </dev/null' _ "$L"
assert_status "closure guard: refused under --yes" 1 "$STATUS"
assert_contains "closure guard: says why" "$OUTPUT" "which --yes never accepts"
assert_not_contains "closure guard: nothing ran" "$OUTPUT" "STUB-CALLED"

# --- malformed lines stop the run first ------------------------------------------
check_bad() { # LABEL CONTENT NEEDLE
    lst bad "htop
$2"
    capture haseen install list "$L" --dry-run
    assert_status "$1: refused" 1 "$STATUS"
    assert_contains "$1: line-numbered message" "$OUTPUT" "$3"
    assert_not_contains "$1: nothing planned" "$OUTPUT" "DRYRUN: "
}
check_bad "unknown prefix" $'\n# c\nsnap:foo\n' "bad.txt:4: unknown source prefix in 'snap:foo'"
check_bad "bad package name" $'Bad;Name\n' "bad.txt:2: invalid package name 'Bad;Name'"
check_bad "bad aur name" $'aur:\n' "bad.txt:2: invalid package name ''"
check_bad "bad flatpak id" $'flatpak:notanid\n' "bad.txt:2: invalid flatpak entry 'notanid'"
check_bad "empty prefix" $':foo\n' "bad.txt:2: unknown source prefix in ':foo'"
check_bad "unknown app" $'app:kitty\napp:no-such-app\n' "bad.txt:3: 'no-such-app' is not in the catalogue"
check_bad "unknown language" $'dev:cobol\n' "bad.txt:2: 'cobol' is not in the catalogue (development)"
check_bad "app is not a dev toolchain" $'dev:kitty\n' "bad.txt:2: 'kitty' is not in the catalogue (development)"

capture haseen install list "$SANDBOX/missing.txt" --dry-run
assert_status "missing file: refused" 1 "$STATUS"
assert_contains "missing file: says so" "$OUTPUT" "manifest not readable"
mkdir -p "$SANDBOX/a-dir"
capture haseen install list "$SANDBOX/a-dir" --dry-run
assert_status "a directory: refused" 1 "$STATUS"
assert_contains "a directory: says so" "$OUTPUT" "manifest not readable"
# An entry whose guard fails here (steam is x86_64 only) stops the run before
# the repo package on the line above it is installed.
stub uname 'echo aarch64'
check_bad "an entry not for this machine" $'app:steam\n' "bad.txt:2: 'steam' is not available on this machine"
rm -f "$SANDBOX/stubs/uname"
capture haseen install list --dry-run
assert_status "no file: usage" 1 "$STATUS"
lst empty $'# only comments\n\n'
capture haseen install list "$L" --dry-run
assert_status "empty list: fine" 0 "$STATUS"
assert_contains "empty list: says so" "$OUTPUT" "lists nothing to install"

# A Flathub entry without flatpak stops before any package is installed,
# unless the list installs flatpak itself.
# The stub PATH keeps /usr/bin, so this runs only where the host has no
# flatpak of its own (CI's runner).
rm "$SANDBOX/stubs/flatpak"
if ! command -v flatpak >/dev/null; then
    lst noflatpak $'htop\nflatpak:com.github.tchx84.Flatseal\n'
    capture env HASEEN_INLINE=1 bash -c 'haseen install list "$1" --yes </dev/null' _ "$L"
    assert_status "no flatpak: refused" 1 "$STATUS"
    assert_contains "no flatpak: says how" "$OUTPUT" "haseen layer apply flatpak"
    assert_not_contains "no flatpak: nothing ran" "$OUTPUT" "STUB-CALLED"
    lst withflatpak $'flatpak\nflatpak:com.github.tchx84.Flatseal\n'
    capture env HASEEN_INLINE=1 bash -c 'haseen install list "$1" --yes </dev/null' _ "$L"
    assert_contains "no flatpak, but the list installs it: goes ahead" "$OUTPUT" "STUB-CALLED: sudo pacman -S --needed --noconfirm flatpak"
fi

# --- layers keep rejecting the new kinds ------------------------------------------
lst layer $'htop\nflatpak:com.github.tchx84.Flatseal\n'
capture bash -c 'source "$HASEEN_PATH/lib/packages.sh"; manifest_entries "$1" repo' _ "$L"
assert_status "layer manifest: flatpak: refused" 1 "$STATUS"
assert_contains "layer manifest: unknown prefix, with the line" "$OUTPUT" "layer.txt:2: unknown source prefix in 'flatpak:com.github.tchx84.Flatseal'"

capture haseen install --help
assert_contains "help: list" "$OUTPUT" "list FILE"
