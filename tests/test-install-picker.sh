# shellcheck shell=bash
# haseen:covers bin/haseen-{hook,hw-apply,layer-apply,migrate,seed-user,setup-dotfiles}
# haseen:covers bin/haseen-{setup-fingerprint,setup-geoclue,setup-keyd,setup-nvim,theme-set}
# haseen:covers share/haseen/VERSION share/haseen/branding/** share/haseen/default/**
# haseen:covers share/haseen/hardware/**
# haseen:covers share/haseen/layers/{ai,base,chaotic,desktop,dms,flatpak,gaming,mobile}/**
# haseen:covers share/haseen/layers/{omarchy-repo,secureboot,shell,theme}/**
# haseen:covers share/haseen/layers/vapt/layer.sh
# haseen:covers share/haseen/lib/{branding,cairn,catalog,greeter,hardware,install-picker,layers}.sh
# haseen:covers share/haseen/lib/{ledger,migrate,packages,preflight,shellrc,terminal}.sh
# haseen:covers share/haseen/migrations/** share/haseen/seeds/** share/haseen/systemd/user/**
# haseen:covers share/haseen/themed/** share/haseen/themes/** tests/fixtures/cachyos-grub-plain/**
# haseen:covers install.sh
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# ./install.sh's guided picker (plan 063), driven through --pick with scripted
# stdin and --dry-run: the layer list it hands to `haseen layer apply`, the
# optional setup steps (all off unless ticked), install.toml and its reuse,
# and that a run without a terminal and without --pick is unchanged.
sandbox install-picker
export HASEEN_SYSROOT="$FIXTURES/cachyos-grub-plain"
TOML="$HOME/.config/haseen/install.toml"
DEFAULT_ORDER="[*] apply order: base chaotic omarchy-repo desktop theme flatpak shell console"
# The plain picker's numbers: the eight default layers (flatpak among them
# for Zen, plan 248; console, plan 275 part 5), then the optional ones sorted
# (9 ai, 10 dms, 11 gaming, 12 mobile, 13 secureboot), 14 continues.
# Setup steps: 1 keyd, 2 fingerprint, 3 geoclue, 4 dotfiles, 5 continues.

install_with() { # STDIN ARG... — run install.sh with STDIN as its input
    local input="$1"
    shift
    capture "$REPO/install.sh" "$@" <<<"$input"
}

saved() { # FILE-CONTENT — a choice saved by an earlier run
    mkdir -p "$(dirname "$TOML")"
    printf '%s\n' "$1" >"$TOML"
}

# --- no terminal, no --pick: unchanged -----------------------------------------
capture "$REPO/install.sh" --dry-run </dev/null
assert_status "piped run succeeds" 0 "$STATUS"
assert_dry_pure "piped run" "$OUTPUT"
assert_contains "piped run applies the default layers" "$OUTPUT" "$DEFAULT_ORDER"$'\n'
assert_not_contains "piped run shows no picker" "$OUTPUT" "Toggle a number"
assert_not_contains "piped run saves no choice" "$OUTPUT" "install.toml"
assert_not_contains "piped run runs no setup step" "$OUTPUT" "setup step:"

saved 'layers = ["base", "flatpak"]
setup = ["keyd"]'
capture "$REPO/install.sh" --dry-run </dev/null
assert_contains "piped run ignores a saved choice" "$OUTPUT" "$DEFAULT_ORDER"$'\n'
assert_not_contains "piped run offers no reuse" "$OUTPUT" "last install choices"
assert_not_contains "piped run runs no saved setup step" "$OUTPUT" "setup step:"
rm -f "$TOML"

capture "$REPO/install.sh" --dry-run --layers base,flatpak </dev/null
assert_contains "--layers still decides alone" "$OUTPUT" "[*] apply order: base chaotic desktop flatpak"
assert_not_contains "--layers shows no picker" "$OUTPUT" "Toggle a number"

install_with "" --pick --layers base --dry-run
assert_status "--pick with --layers is refused" 1 "$STATUS"
assert_contains "and says why" "$OUTPUT" "does not combine"
install_with "" --pick --yes --dry-run
assert_status "--pick with --yes is refused" 1 "$STATUS"
install_with "" --pick --vapt-groups web --dry-run
assert_status "--pick with --vapt-groups is refused" 1 "$STATUS"
assert_contains "and names it" "$OUTPUT" "--vapt-groups"
assert_not_contains "and applies nothing" "$OUTPUT" "apply order"

# A bad --layers entry stops before the tree is installed.
capture "$REPO/install.sh" --dry-run --layers ,mobile, </dev/null
assert_status "an empty layer name is refused" 1 "$STATUS"
assert_contains "and says which" "$OUTPUT" "unknown layer: ''"
assert_not_contains "before the tree is copied" "$OUTPUT" "cp -R"
capture "$REPO/install.sh" --dry-run --layers base,nosuch </dev/null
assert_status "an unknown layer is refused" 1 "$STATUS"
assert_contains "and named" "$OUTPUT" "unknown layer: 'nosuch'"
assert_not_contains "before the tree is copied (unknown)" "$OUTPUT" "cp -R"

# A zero-padded number toggles the same entry as the plain one (not octal).
install_with $'010\n14\n5' --pick --dry-run
assert_status "a zero-padded reply works" 0 "$STATUS"
assert_not_contains "no arithmetic error" "$OUTPUT" "value too great for base"
assert_contains "010 toggles dms, as 10 does" "$OUTPUT" "[*] apply order: base chaotic omarchy-repo desktop theme flatpak shell console dms"$'\n'

# --- the picker's defaults: core layers on, every optional piece off -----------
install_with "" --pick --dry-run
assert_status "picker at end of input succeeds" 0 "$STATUS"
assert_dry_pure "picker defaults" "$OUTPUT"
assert_contains "picker lists the layers" "$OUTPUT" "[ ] secureboot"
assert_contains "core layers start ticked" "$OUTPUT" "[x] omarchy-repo"
assert_contains "optional setup starts off" "$OUTPUT" "[ ] keyd"
assert_contains "defaults apply the default layers" "$OUTPUT" "$DEFAULT_ORDER"$'\n'
assert_contains "defaults are saved (dry-run: printed)" "$OUTPUT" "DRYRUN: write $TOML:"
assert_contains "saved setup is empty" "$OUTPUT" '| setup = []'
assert_not_contains "no setup step runs" "$OUTPUT" "setup step:"
assert_eq "dry-run writes no install.toml" "absent" "$([[ -e $TOML ]] && echo present || echo absent)"

# --- a scripted pick: drop omarchy-repo, add mobile, tick keyd and geoclue -----
install_with $'3\n12\n14\n1\n3\n5' --pick --dry-run
assert_status "scripted pick succeeds" 0 "$STATUS"
assert_dry_pure "scripted pick" "$OUTPUT"
assert_contains "the picked layers are applied" "$OUTPUT" "[*] apply order: base chaotic desktop theme flatpak shell console mobile"$'\n'
assert_contains "the pick is saved" "$OUTPUT" '| layers = ["base", "chaotic", "desktop", "theme", "flatpak", "shell", "console", "mobile"]'
assert_contains "the setup steps are saved" "$OUTPUT" '| setup = ["keyd", "geoclue"]'
assert_contains "keyd runs after the layers" "$OUTPUT" "[*] setup step: haseen setup keyd on"
assert_contains "keyd plans its config" "$OUTPUT" "DRYRUN: write /etc/keyd/default.conf"
assert_contains "geoclue runs after the layers" "$OUTPUT" "[*] setup step: haseen setup geoclue on"
assert_contains "geoclue plans its drop-in" "$OUTPUT" "DRYRUN: write /etc/geoclue/conf.d/90-haseen.conf"
assert_not_contains "fingerprint stays off" "$OUTPUT" "setup fingerprint"
order="$(grep -nE 'layer shell applied|setup step: haseen setup keyd' <<<"$OUTPUT" | cut -d: -f1 | paste -sd' ')"
read -r shell_line keyd_line <<<"$order"
assert_eq "setup steps follow the layers" "yes" "$( ((keyd_line > shell_line)) && echo yes || echo no)"

# --- reuse the last choice -------------------------------------------------------
saved '# written by an earlier run
layers = ["base", "chaotic", "desktop", "theme", "shell", "flatpak"]
setup = ["geoclue"]'
install_with "y" --pick --dry-run
assert_status "reuse succeeds" 0 "$STATUS"
assert_dry_pure "reuse" "$OUTPUT"
assert_contains "reuse is offered with the last choice" "$OUTPUT" "    layers: base, chaotic, desktop, theme, shell, flatpak"
assert_contains "reused layers are applied" "$OUTPUT" "[*] apply order: base chaotic desktop theme flatpak shell"$'\n'
assert_contains "reused setup step runs" "$OUTPUT" "[*] setup step: haseen setup geoclue on"
assert_not_contains "reuse shows no picker" "$OUTPUT" "Toggle a number"
assert_not_contains "a reused choice is not rewritten" "$OUTPUT" "DRYRUN: write $TOML"

install_with "" --pick --dry-run
assert_contains "end of input reuses" "$OUTPUT" "[*] apply order: base chaotic desktop theme flatpak shell"$'\n'

install_with $'n\n14\n2\n5' --pick --dry-run
assert_contains "declining opens the picker from the last choice" "$OUTPUT" "[x] flatpak"
assert_contains "and keeps the last setup ticked" "$OUTPUT" "[x] geoclue"
assert_contains "the new pick is saved" "$OUTPUT" '| setup = ["fingerprint", "geoclue"]'
assert_contains "the new setup step runs" "$OUTPUT" "[*] setup step: haseen setup fingerprint"

saved 'layers = ["base", "nonesuch"]
setup = ["keyd", "warp"]'
install_with "y" --pick --dry-run
assert_contains "an unknown layer is dropped" "$OUTPUT" "unknown layer 'nonesuch', dropped"
assert_contains "an unknown step is dropped" "$OUTPUT" "unknown setup step 'warp', dropped"
assert_contains "the rest is reused" "$OUTPUT" "[*] apply order: base"$'\n'
assert_contains "with its known step" "$OUTPUT" "[*] setup step: haseen setup keyd on"

saved 'setup = ["keyd"]'
install_with $'14\n5' --pick --dry-run
assert_not_contains "a choice without layers is not offered" "$OUTPUT" "last install choices"
assert_contains "the picker starts from the defaults" "$OUTPUT" "$DEFAULT_ORDER"$'\n'
rm -f "$TOML"

# --- dotfiles needs its URL ------------------------------------------------------
install_with $'14\n4\n5\n' --pick --dry-run
assert_contains "an empty dotfiles URL skips the step" "$OUTPUT" "skipping the dotfiles step"
assert_contains "and it is not saved" "$OUTPUT" '| setup = []'

# git answers like an unreachable remote: the step fails, the install does not.
stub git 'echo "fatal: unreachable in tests" >&2; exit 128'
install_with $'14\n4\n5\nhttps://example.invalid/dots.git' --pick --dry-run
assert_status "a failing setup step does not fail the install" 0 "$STATUS"
assert_contains "the URL is saved" "$OUTPUT" '| dotfiles_url = "https://example.invalid/dots.git"'
assert_contains "dotfiles runs with it" "$OUTPUT" "[*] setup step: haseen setup dotfiles https://example.invalid/dots.git"
assert_contains "its failure is reported" "$OUTPUT" "haseen setup dotfiles https://example.invalid/dots.git failed"

install_with $'14\n4\n5\nhttps://example.invalid/my dots.git' --pick --dry-run
assert_contains "a URL with a space is refused" "$OUTPUT" "skipping the dotfiles step"

# The installer seeds before the setup steps; the dotfiles step is followed
# by one more seed, so an rc the repo replaced has haseen's include again
# before the first login (plan 191). Also when the step failed (plan 249): a
# failed bootstrap leaves the dotfiles in place, and a seed writes only what
# is missing.
PICKBIN="$SANDBOX/pick-bin/bin"
mkdir -p "$PICKBIN"
cat >"$PICKBIN/haseen" <<'EOF'
#!/bin/sh
echo "RAN: $*"
[ "$2" != "$PICK_FAIL" ]
EOF
chmod +x "$PICKBIN/haseen"
pick_run() { # FAIL-STEP STEP... — picker_run_setup with a stub haseen
    local fail="$1"
    shift
    capture env PICK_FAIL="$fail" bash -c 'source "$1/lib/common.sh"; source "$1/lib/install-picker.sh"
        bin="$2"; shift 2; PICK_SETUP=("$@"); PICK_DOTFILES_URL=https://example.invalid/dots.git
        picker_run_setup "$bin" --dry-run' _ "$HASEEN_PATH" "$PICKBIN/haseen" "$@"
}
pick_run none keyd dotfiles
assert_contains "dotfiles: the step runs" "$OUTPUT" "RAN: setup dotfiles https://example.invalid/dots.git --dry-run"$'\n'"[*] setup step: haseen seed user (after the dotfiles)"$'\n'"RAN: seed user --dry-run"
assert_eq "dotfiles: only that step seeds again" "1" "$(grep -c '^RAN: seed user' <<<"$OUTPUT")"
pick_run dotfiles dotfiles
assert_contains "dotfiles: a failed step is reported" "$OUTPUT" "haseen setup dotfiles https://example.invalid/dots.git failed"
assert_contains "dotfiles: and seeds again all the same" "$OUTPUT" "RAN: seed user --dry-run"

# --- the dotfiles branch and bootstrap (plan 249) --------------------------------
# The owner's repo keeps Omarchy on its default branch and haseen on another,
# so the installer can name the branch; the bootstrap runs the repo's code and
# is off unless asked.
pick_branch() { # TOML-LINES... — picker_load + picker_run_setup with a stub haseen
    printf '%s\n' "$@" >"$SANDBOX/pick.toml"
    capture env PICK_FAIL=none bash -c 'source "$1/lib/common.sh"; source "$1/lib/install-picker.sh"
        picker_load "$3" && picker_run_setup "$2" --dry-run' _ "$HASEEN_PATH" "$PICKBIN/haseen" "$SANDBOX/pick.toml"
}
pick_branch 'layers = ["base"]' 'setup = ["dotfiles"]' 'dotfiles_url = "https://example.invalid/dots.git"' \
    'dotfiles_branch = "haseen"' 'dotfiles_bootstrap = true'
assert_contains "branch and bootstrap reach the step" "$OUTPUT" \
    "RAN: setup dotfiles https://example.invalid/dots.git --branch haseen --bootstrap --dry-run"
pick_branch 'layers = ["base"]' 'setup = ["dotfiles"]' 'dotfiles_url = "https://example.invalid/dots.git"'
assert_contains "without them: the default branch, no bootstrap" "$OUTPUT" \
    "RAN: setup dotfiles https://example.invalid/dots.git --dry-run"
pick_branch 'layers = ["base"]' 'setup = ["dotfiles"]' 'dotfiles_url = "https://example.invalid/dots.git"' \
    'dotfiles_branch = "--upload-pack=x"' 'dotfiles_bootstrap = maybe'
assert_contains "an option as a branch is dropped" "$OUTPUT" "is not a branch name, dropped"
assert_contains "a bootstrap that is not true or false is dropped" "$OUTPUT" "dotfiles_bootstrap must be true or false, dropped"
assert_contains "and neither reaches the step" "$OUTPUT" "RAN: setup dotfiles https://example.invalid/dots.git --dry-run"

install_with $'14\n4\n5\nhttps://example.invalid/dots.git\nhaseen\ny' --pick --dry-run
assert_contains "picker: the branch is saved" "$OUTPUT" '| dotfiles_branch = "haseen"'
assert_contains "picker: the bootstrap is saved" "$OUTPUT" '| dotfiles_bootstrap = true'
assert_contains "picker: the step gets both" "$OUTPUT" "setup step: haseen setup dotfiles https://example.invalid/dots.git --branch haseen --bootstrap"
install_with $'14\n4\n5\nhttps://example.invalid/dots.git' --pick --dry-run
assert_not_contains "picker: end of input means no bootstrap" "$OUTPUT" "dotfiles_bootstrap"
assert_not_contains "picker: and the default branch" "$OUTPUT" "dotfiles_branch"
saved 'layers = ["base"]
setup = ["dotfiles"]
dotfiles_url = "https://example.invalid/dots.git"
dotfiles_branch = "haseen"'
install_with $'n\n14\n5\n\n-' --pick --dry-run
assert_not_contains "picker: - clears a saved branch" "$OUTPUT" "--branch haseen"
rm -f "$TOML"

# --- the banner names the checkout ----------------------------------------------
# The installer builds whatever is checked out, so a tree that never fetched
# installs old code in silence: IO ran 90d9c2c on 2026-10-27 and met the mise/go
# trap plan 130 had already closed (plan 136). git is still stubbed, so these
# runs answer the two read-only questions the banner asks.
stub git 'case "$*" in
*"rev-parse --short HEAD") echo abc1234 ;;
*"log -1 --format=%cd --date=short") echo 2026-10-24 ;;
*"rev-parse --abbrev-ref --symbolic-full-name @{u}") echo origin/main ;;
*"rev-list --count HEAD..origin/main") echo 12 ;;
esac
exit 0'
capture "$REPO/install.sh" --dry-run </dev/null
assert_status "a named checkout still installs" 0 "$STATUS"
assert_contains "the banner names the commit and its date" "$OUTPUT" "    checkout=abc1234 (2026-10-24)"$'\n'
assert_contains "a checkout behind its upstream says so" "$OUTPUT" "    behind=origin/main by 12 commit(s); run: git fetch && git pull --ff-only"$'\n'
assert_dry_pure "a stale checkout" "$OUTPUT"

stub git 'case "$*" in
*"rev-parse --short HEAD") echo abc1234 ;;
*"log -1 --format=%cd --date=short") echo 2026-10-24 ;;
*"rev-parse --abbrev-ref --symbolic-full-name @{u}") echo origin/main ;;
*"rev-list --count HEAD..origin/main") echo 0 ;;
esac
exit 0'
capture "$REPO/install.sh" --dry-run </dev/null
assert_contains "a checkout that is current still names itself" "$OUTPUT" "    checkout=abc1234 (2026-10-24)"$'\n'
assert_not_contains "and says nothing about being behind" "$OUTPUT" "behind="

# A checkout git cannot read (a tarball, a stubbed git) says nothing at all
# rather than guessing.
stub git 'exit 1'
capture "$REPO/install.sh" --dry-run </dev/null
assert_status "a checkout without git still installs" 0 "$STATUS"
assert_contains "the rest of the banner is unchanged" "$OUTPUT" "    distro="
assert_not_contains "no git names no checkout" "$OUTPUT" "checkout="
assert_not_contains "no git claims nothing about being behind" "$OUTPUT" "behind="
assert_contains "with no git the installed version is the file" "$OUTPUT" "| version=$(cat "$REPO/share/haseen/VERSION")"$'\n'

# --- the installed version counts the commits since the last bump (plan 147) ---
# VERSION is set by hand, so every install printed 0.2.0-dev however many
# merges it carried (owner, 2026-10-31). The installed tree, its stamp and the
# closing line carry the build's number instead; the checkout's file stays.
stub git 'case "$*" in
*"rev-parse --short HEAD") echo abc1234 ;;
*"log -1 --format=%H -- share/haseen/VERSION") echo 1111111111111111111111111111111111111111 ;;
*"rev-list --count 1111111111111111111111111111111111111111..HEAD") echo 21 ;;
esac
exit 0'
capture "$REPO/install.sh" --dry-run --tree-only </dev/null
# A pre-release counts on after a dot, a release after a plus (0.2.5+21);
# test-update-haseen.sh checks both forms with real git.
build="$(cat "$REPO/share/haseen/VERSION")"
if [[ $build == *-* ]]; then build+=".21"; else build+="+21"; fi
assert_status "a checkout past its bump installs" 0 "$STATUS"
assert_contains "the installed tree gets the build's version" "$OUTPUT" \
    "DRYRUN: write /usr/local/share/haseen.new/VERSION (mode 0644):"$'\n'"    | $build"$'\n'
assert_contains "the stamp records it" "$OUTPUT" "| version=$build"$'\n'
assert_contains "and the install names it" "$OUTPUT" "haseen $build installed under"
assert_dry_pure "a counted version" "$OUTPUT"

# --- the banner says when the remote last reached the checkout -------------------
# `behind` is only as fresh as the refs git holds: on IO both HEAD and origin/main
# were 90d9c2c, so nothing compared unequal and the tree was silently days old
# (plan 137). The fetch date is the fact that does not lie.
mkdir -p "$SANDBOX/gitdir"
touch -d '2026-10-24 09:12' "$SANDBOX/gitdir/FETCH_HEAD"
stub git "case \"\$*\" in
*\"rev-parse --short HEAD\") echo abc1234 ;;
*\"log -1 --format=%cd --date=short\") echo 2026-10-24 ;;
*\"rev-parse --absolute-git-dir\") echo \"$SANDBOX/gitdir\" ;;
*\"rev-parse --abbrev-ref --symbolic-full-name @{u}\") echo origin/main ;;
*\"rev-list --count HEAD..origin/main\") echo 0 ;;
esac
exit 0"
capture "$REPO/install.sh" --dry-run </dev/null
assert_contains "the banner says when the remote last reached the checkout" "$OUTPUT" "    refs-fetched=2026-10-24"$'\n'
assert_contains "beside the commit it belongs to" "$OUTPUT" "    checkout=abc1234 (2026-10-24)"$'\n'
assert_dry_pure "a dated fetch" "$OUTPUT"

# No FETCH_HEAD (a tree that was never fetched, or a git that cannot say) is
# not an error and prints no date.
rm -f "$SANDBOX/gitdir/FETCH_HEAD"
capture "$REPO/install.sh" --dry-run </dev/null
assert_status "a checkout with no fetch still installs" 0 "$STATUS"
assert_not_contains "no FETCH_HEAD prints no date" "$OUTPUT" "refs-fetched="
