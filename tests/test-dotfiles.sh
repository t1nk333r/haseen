# shellcheck shell=bash
# haseen:covers bin/haseen-{gestures-apply,import-omarchy,setup-dotfiles} share/haseen/VERSION
# haseen:covers share/haseen/default/hypr/** share/haseen/default/nvim/**
# haseen:covers share/haseen/default/shell.json
# haseen:covers share/haseen/layers/theme/{omarchy-assets.txt,theme-lib.sh}
# haseen:covers share/haseen/lib/{gestures,omarchy-import,packages,shellrc,terminal}.sh
# haseen:covers share/haseen/shell/lib/plugin.sh share/haseen/shell/plugins/*/manifest.json
# haseen:covers share/haseen/shell/plugins/haseen.gestures/** tests/fixtures/omarchy-import/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# haseen setup dotfiles (plan 055): a yadm repo cloned into a home that already
# has files. Conflicts are backed up before the repo wins, an Omarchy
# hyprland.lua never replaces haseen's seed, plugin sources are never
# rewritten, an Omarchy config triggers the import, and a yadm repo with
# another remote is refused. yadm and pacman are stubs; the repo is a local
# bare git repository built here.
IMPORT_FIXTURE="$FIXTURES/omarchy-import"
SEED="$HASEEN_PATH/default/hypr/user/hyprland.lua"
REAL_GIT="$(PATH=/usr/local/bin:/usr/bin:/bin type -P git)"
export HASEEN_INLINE=1
export OMARCHY_PATH="$IMPORT_FIXTURE/sysroot/usr/share/omarchy"

# --- fixture: a bare repo with an Omarchy-era `main` and a haseen `haseen` ---
FIX="$OUT/dotfiles-fixture"
rm -rf "$FIX"
mkdir -p "$FIX/src"
fgit() { "$REAL_GIT" -C "$FIX/src" -c user.name=fixture -c user.email=fixture@example.invalid "$@"; }
fput() { # PATH CONTENT
    mkdir -p "$(dirname "$FIX/src/$1")"
    printf '%s\n' "$2" >"$FIX/src/$1"
}
fgit init -q -b main
fput .bashrc 'export EDITOR=nvim # from the dotfiles'
fput .gitconfig $'[user]\n\tname = Fixture'
fput .config/kitty/kitty.conf 'font_size 11'
fput .config/mpv/mpv.conf 'hwdec=auto'
mkdir -p "$FIX/src/.config/hypr" "$FIX/src/.config/omarchy/plugins/me.keep" "$FIX/src/.config/omarchy/plugins/me.new"
cp "$IMPORT_FIXTURE/hypr.omarchy-20261006"/{hyprland,bindings,monitors}.lua "$FIX/src/.config/hypr/"
cp "$IMPORT_FIXTURE/omarchy/shell.json" "$FIX/src/.config/omarchy/shell.json"
fput .config/omarchy/plugins/me.keep/manifest.json '{"id":"me.keep","version":"2"}'
fput .config/omarchy/plugins/me.new/manifest.json '{"id":"me.new","version":"1"}'
fgit add -A
fgit commit -q -m main
fgit switch -q -c haseen
{
    cat "$SEED"
    echo "-- from the dotfiles"
} >"$FIX/src/.config/hypr/hyprland.lua"
printf '%s\n' 'haseen.bind("SUPER + RETURN", "Terminal", "uwsm-app -- kitty")' >"$FIX/src/.config/hypr/bindings.lua"
fput .config/haseen/shell.json '{"bar":{"position":"top"}}'
fgit add -A
fgit commit -q -m haseen
fgit switch -q main
"$REAL_GIT" clone -q --bare "$FIX/src" "$FIX/dotfiles.git"
URL="$FIX/dotfiles.git"

# dot_sandbox NAME — a haseen home (seeded hyprland.lua, own monitors.lua, an
# Omarchy plugin) with stubs: git is real, pacman installs yadm by marker,
# yadm does what `yadm clone` does with git underneath.
dot_sandbox() {
    sandbox "$1"
    export DOT_LOG="$SANDBOX"
    stub git "exec '$REAL_GIT' \"\$@\""
    cat >"$SANDBOX/stubs/pacman" <<'EOF'
#!/bin/sh
case "$1" in
-Qq) [ -e "$DOT_LOG/yadm-installed" ] ;;
-S) echo "pacman $*" >>"$DOT_LOG/pacman.log" && touch "$DOT_LOG/yadm-installed" ;;
*) echo "STUB-CALLED: pacman $*" >&2; exit 97 ;;
esac
EOF
    cat >"$SANDBOX/stubs/yadm" <<'EOF'
#!/bin/sh
repo="${XDG_DATA_HOME:-$HOME/.local/share}/yadm/repo.git"
# Like yadm: -Y moves the yadm dir, whose hooks/post_<command> runs as the
# command exits when it is executable (/usr/bin/yadm exit_with_hook).
ydir="${XDG_CONFIG_HOME:-$HOME/.config}/yadm"
if [ "$1" = -Y ]; then
    ydir="$2"
    echo "yadm-dir $ydir" >>"$DOT_LOG/yadm.log"
    shift 2
fi
echo "yadm $*" >>"$DOT_LOG/yadm.log"
g() { git --git-dir="$repo" --work-tree="$HOME" "$@"; }
cmd="$1"
rc=0
case "$1" in
introspect) echo "$repo" ;;
clone)
    shift
    b=""
    while [ $# -gt 1 ]; do
        case "$1" in -b) b="$2" && shift ;; esac
        shift
    done
    [ -e "$repo" ] && { echo "ERROR: Git repo already exists. [$repo]" >&2; exit 1; }
    if [ -n "$b" ]; then git clone -q --bare -b "$b" "$1" "$repo"; else git clone -q --bare "$1" "$repo"; fi || exit 1
    g config core.bare false && g config core.worktree "$HOME" && g config status.showUntrackedFiles no
    g reset -q
    # Like yadm: check out only what is missing; differing files stay.
    g ls-files --deleted | while IFS= read -r f; do g checkout -- ":/$f"; done
    ;;
bootstrap)
    touch "$DOT_LOG/bootstrap-ran"
    [ -z "${DOT_BOOTSTRAP_RC:-}" ] || exit "$DOT_BOOTSTRAP_RC"
    ;;
*) git --git-dir="$repo" --work-tree="$HOME" "$@" || rc=$? ;;
esac
[ -x "$ydir/hooks/post_$cmd" ] && "$ydir/hooks/post_$cmd"
exit "$rc"
EOF
    chmod +x "$SANDBOX/stubs/pacman" "$SANDBOX/stubs/yadm"
    mkdir -p "$HOME/.config/hypr" "$HOME/.config/omarchy/plugins/me.keep" "$HOME/.config/mpv/mpv.conf"
    cp "$SEED" "$HOME/.config/hypr/hyprland.lua"
    printf '%s\n' '-- haseen monitors' >"$HOME/.config/hypr/monitors.lua"
    printf '%s\n' 'old local bashrc' >"$HOME/.bashrc"
    printf '[user]\n\tname = Fixture\n' >"$HOME/.gitconfig"
    printf '%s\n' '{"id":"me.keep","version":"1"}' >"$HOME/.config/omarchy/plugins/me.keep/manifest.json"
}
home_sum() { (cd "$HOME" && find . -printf '%p %m\n' -type f -exec sha256sum {} \; | LC_ALL=C sort | sha256sum); }
backup_of() { compgen -G "$XDG_STATE_HOME/haseen/dotfiles-backup/*/$1" | head -n1; }

# --- usage -------------------------------------------------------------------
dot_sandbox dotfiles-usage
capture haseen-setup-dotfiles --help
assert_status "--help exits 0" 0 "$STATUS"
assert_contains "--help names the backup dir" "$OUTPUT" "dotfiles-backup/<timestamp>/"
capture haseen-setup-dotfiles
assert_status "no URL is a usage error" 2 "$STATUS"
capture haseen-setup-dotfiles status
assert_status "status without a repo" 0 "$STATUS"
assert_contains "status without a repo says so" "$OUTPUT" "dotfiles: not set up"

# --- dry run: the plan, nothing changed ----------------------------------------
dot_sandbox dotfiles-dry
before="$(home_sum)"
capture haseen-setup-dotfiles "$URL" --dry-run
assert_status "dry run" 0 "$STATUS"
assert_dry_pure "dry run" "$OUTPUT"
assert_eq "dry run: home unchanged" "$before" "$(home_sum)"
assert_eq "dry run: no yadm repo" "" "$(compgen -G "$XDG_DATA_HOME/yadm/*" || true)"
assert_not_contains "dry run: yadm never clones" "$(cat "$DOT_LOG/yadm.log" 2>/dev/null)" "clone"
assert_contains "plan: counts" "$OUTPUT" "10 files: 3 new, 1 already identical, 1 replaced"
assert_contains "plan: new files by directory" "$OUTPUT" "  ~/.config/omarchy"
assert_contains "plan: the conflict is listed for backup" "$OUTPUT" $'after a backup to '"$XDG_STATE_HOME/haseen/dotfiles-backup/"
assert_contains "plan: .bashrc is replaced" "$OUTPUT" $'\n    ~/.bashrc\n'
assert_contains "plan: Omarchy hyprland.lua keeps haseen's" "$OUTPUT" "repo's hyprland.lua does not load haseen"
assert_contains "plan: haseen's monitors.lua is kept" "$OUTPUT" $'Kept (haseen\'s, differ from the repo):\n    ~/.config/hypr/hyprland.lua\n    ~/.config/hypr/monitors.lua'
assert_contains "plan: Omarchy bindings.lua is not placed" "$OUTPUT" $'Not placed (the repo\'s, Omarchy format):\n    ~/.config/hypr/bindings.lua'
assert_contains "plan: a plugin source is never replaced" "$OUTPUT" $'never rewritten):\n    ~/.config/omarchy/plugins/me.keep/manifest.json'
assert_contains "plan: a directory in the way is skipped" "$OUTPUT" $'in the way):\n    ~/.config/mpv/mpv.conf'
assert_contains "plan: yadm is installed from the repos" "$OUTPUT" "DRYRUN: sudo pacman -S --needed yadm"
assert_contains "plan: the backup copy" "$OUTPUT" "DRYRUN: cp -a --parents -- .bashrc $XDG_STATE_HOME/haseen/dotfiles-backup/"
assert_contains "plan: yadm clone without bootstrap" "$OUTPUT" "DRYRUN: yadm clone --no-bootstrap $URL"
assert_contains "plan: the repo wins after the backup" "$OUTPUT" "DRYRUN: yadm checkout -- .bashrc"
assert_contains "plan: Omarchy hypr files go back out" "$OUTPUT" "DRYRUN: rm -f -- .config/hypr/bindings.lua"
assert_contains "plan: the import runs with the repo's hypr" "$OUTPUT" "haseen-import-omarchy --merge --hypr $XDG_STATE_HOME/haseen/dotfiles-omarchy/"
assert_contains "plan: bootstrap only on request" "$OUTPUT" "yadm bootstrap: not run (pass --bootstrap to run it)"
assert_not_contains "plan: no bootstrap call" "$OUTPUT" "DRYRUN: yadm bootstrap"
# yadm runs from $HOME, so a relative local path is made absolute first.
capture bash -c 'cd "$1" && haseen-setup-dotfiles dotfiles.git --dry-run' _ "$FIX"
assert_contains "a relative repo path is cloned by its absolute path" "$OUTPUT" "DRYRUN: yadm clone --no-bootstrap $URL"

# --- clone: backup, the repo wins, haseen's seed stays, import runs --------------
dot_sandbox dotfiles-clone
stub sudo 'exec "$@"'
capture haseen-setup-dotfiles "$URL" --yes
assert_status "clone" 0 "$STATUS"
assert_contains "yadm installed through pkg_install" "$(cat "$DOT_LOG/pacman.log" 2>/dev/null)" "pacman -S --needed --noconfirm yadm"
assert_contains "yadm clone --no-bootstrap" "$(cat "$DOT_LOG/yadm.log")" "yadm clone --no-bootstrap $URL"
assert_eq "the repo's .bashrc wins" "export EDITOR=nvim # from the dotfiles" "$(<"$HOME/.bashrc")"
bak="$(backup_of .bashrc)"
assert_eq "the old .bashrc is backed up first" "old local bashrc" "$(cat "$bak" 2>/dev/null)"
assert_eq "only conflicts are backed up" "" "$(compgen -G "$XDG_STATE_HOME/haseen/dotfiles-backup/*/.gitconfig" || true)"
assert_eq "haseen's hyprland.lua is kept" "$(<"$SEED")" "$(<"$HOME/.config/hypr/hyprland.lua")"
assert_contains "haseen's monitors.lua is kept" "$(<"$HOME/.config/hypr/monitors.lua")" "-- haseen monitors"
assert_not_contains "Omarchy's bindings.lua is not loaded by haseen" "$(cat "$HOME/.config/hypr/bindings.lua" 2>/dev/null)" "Keep only your personal keybinding overrides"
assert_eq "the plugin source is not rewritten" '{"id":"me.keep","version":"1"}' "$(<"$HOME/.config/omarchy/plugins/me.keep/manifest.json")"
assert_eq "a new plugin file is added" '{"id":"me.new","version":"1"}' "$(cat "$HOME/.config/omarchy/plugins/me.new/manifest.json" 2>/dev/null)"
assert_eq "a new file lands" "font_size 11" "$(cat "$HOME/.config/kitty/kitty.conf" 2>/dev/null)"
assert_eq "the directory in the way stays" "dir" "$([[ -d $HOME/.config/mpv/mpv.conf ]] && echo dir)"
ohypr="$(compgen -G "$XDG_STATE_HOME/haseen/dotfiles-omarchy/*/.config/hypr" | head -n1)"
assert_eq "the repo's Omarchy hypr is copied for the import" "$(<"$IMPORT_FIXTURE/hypr.omarchy-20261006/bindings.lua")" "$(cat "$ohypr/bindings.lua" 2>/dev/null)"
assert_contains "the Omarchy import ran" "$OUTPUT" "Imported:"
assert_contains "the import carried the repo's bindings" "$OUTPUT" "hypr/bindings.lua -> bindings.lua"
assert_contains "the import wrote haseen's shell.json" "$(cat "$XDG_CONFIG_HOME/haseen/shell.json" 2>/dev/null)" "t1nk33r.active-window"
assert_eq "no bootstrap without --bootstrap" "" "$(compgen -G "$DOT_LOG/bootstrap-ran" || true)"
assert_contains "the kept hypr dir is explained" "$OUTPUT" "/.config/hypr stays: \`yadm status\` lists it as changed"

# --- status ---------------------------------------------------------------------
capture haseen-setup-dotfiles status
assert_status "status" 0 "$STATUS"
assert_contains "status: remote" "$OUTPUT" "remote:   $URL"
assert_contains "status: branch" "$OUTPUT" "branch:   main"
# hyprland.lua and monitors.lua (haseen's), bindings.lua (the import's),
# me.keep (the plugin source) and mpv.conf (a directory) differ from the repo.
assert_contains "status: changed files" "$OUTPUT" "changed:  5"

# --- an existing yadm repo -----------------------------------------------------------
capture haseen-setup-dotfiles "$URL/" --yes
assert_status "same remote: nothing to do" 0 "$STATUS"
assert_contains "same remote: says so" "$OUTPUT" "yadm already manages"
assert_eq "same remote: yadm clones once" "1" "$(grep -c 'yadm clone' "$DOT_LOG/yadm.log")"
capture haseen-setup-dotfiles "$FIX/other.git" --yes
assert_status "different remote: refused" 1 "$STATUS"
assert_contains "different remote: names both" "$OUTPUT" "with remote '$URL', not $FIX/other.git; refusing"
capture haseen-setup-dotfiles "$FIX/other.git" --dry-run
assert_status "different remote: refused under --dry-run too" 1 "$STATUS"

# --- the repo's yadm hooks do not run, the shell include comes back (plan 191) ---
# yadm clone checks out ~/.config/yadm/hooks/post_clone and runs it as it
# exits, and the checkout of the replaced files runs post_checkout: repo code
# without --bootstrap. A repo .bashrc without haseen's include replaced the
# one haseen added, and rc-include kept `haseen seed user` from adding it back.
HOOKFIX="$OUT/dotfiles-hooks-fixture"
rm -rf "$HOOKFIX"
mkdir -p "$HOOKFIX/src/.config/yadm/hooks"
hgit() { "$REAL_GIT" -C "$HOOKFIX/src" -c user.name=fixture -c user.email=fixture@example.invalid "$@"; }
printf '%s\n' 'export EDITOR=nvim # from the hooks repo' >"$HOOKFIX/src/.bashrc"
for h in post_clone post_checkout; do
    printf '#!/bin/sh\ntouch "$DOT_LOG/%s-ran"\n' "$h" >"$HOOKFIX/src/.config/yadm/hooks/$h"
    chmod 0755 "$HOOKFIX/src/.config/yadm/hooks/$h"
done
hgit init -q -b main
hgit add -A
hgit commit -q -m hooks
"$REAL_GIT" clone -q --bare "$HOOKFIX/src" "$HOOKFIX/dotfiles.git"
HURL="$HOOKFIX/dotfiles.git"

dot_sandbox dotfiles-hooks
INCLUDE="$HASEEN_PATH/default/shell/init.sh"
printf '# mine\n[ -r "%s" ] && . "%s"\n' "$INCLUDE" "$INCLUDE" >"$HOME/.bashrc"
mkdir -p "$XDG_STATE_HOME/haseen"
printf '%s\n' "$HOME/.bashrc" "$HOME/.zshrc" >"$XDG_STATE_HOME/haseen/rc-include"
capture haseen-setup-dotfiles "$HURL" --dry-run
assert_status "hooks: dry run" 0 "$STATUS"
assert_contains "hooks: the plan lists the repo's hooks" "$OUTPUT" \
    $'not run by this clone; your later yadm commands run them):\n    ~/.config/yadm/hooks/post_checkout\n    ~/.config/yadm/hooks/post_clone'
assert_contains "hooks: the clone gets a yadm dir without them" "$OUTPUT" "/yadm-dir clone --no-bootstrap $HURL"
assert_contains "hooks: so does the checkout" "$OUTPUT" "/yadm-dir checkout -- .bashrc"
assert_contains "include: the plan names the rc that loses it" "$OUTPUT" \
    $'(`haseen seed user` adds it again):\n    ~/.bashrc'
assert_contains "include: the record is rewritten" "$OUTPUT" "DRYRUN: write $XDG_STATE_HOME/haseen/rc-include:"
assert_contains "include: the other rc keeps its record" "$OUTPUT" "    | $HOME/.zshrc"
assert_not_contains "include: the replaced rc's record goes" "$OUTPUT" "    | $HOME/.bashrc"
stub sudo 'exec "$@"'
capture haseen-setup-dotfiles "$HURL" --yes
assert_status "hooks: clone" 0 "$STATUS"
assert_eq "hooks: the repo's .bashrc wins" "export EDITOR=nvim # from the hooks repo" "$(<"$HOME/.bashrc")"
assert_eq "hooks: post_clone is placed" "yes" "$([[ -x $HOME/.config/yadm/hooks/post_clone ]] && echo yes)"
assert_eq "hooks: post_clone did not run" "" "$(compgen -G "$DOT_LOG/post_clone-ran" || true)"
assert_eq "hooks: post_checkout did not run" "" "$(compgen -G "$DOT_LOG/post_checkout-ran" || true)"
assert_eq "include: only the other rc stays recorded" "$HOME/.zshrc" "$(cat "$XDG_STATE_HOME/haseen/rc-include")"
assert_contains "include: the user is told how it comes back" "$OUTPUT" \
    "the repo's ~/.bashrc does not include haseen's shell fragment: run 'haseen seed user'"
capture haseen seed user
assert_status "include: seeding afterwards succeeds" 0 "$STATUS"
assert_eq "include: the seed adds the line to the repo's rc" "1" "$(grep -cF ". \"$INCLUDE\"" "$HOME/.bashrc")"
assert_contains "include: the rc is recorded again" "$(cat "$XDG_STATE_HOME/haseen/rc-include")" "$HOME/.bashrc"

# A repo rc that is a link: git's blob is the link's target, not the rc, so
# the check reads the tracked file the link names. A link that leaves the repo
# has no text to check, and its record stays (the seed would append through
# the link into a file the repo does not hold).
LINKFIX="$OUT/dotfiles-link-fixture"
rm -rf "$LINKFIX"
mkdir -p "$LINKFIX/src/.config/bash" "$LINKFIX/src/.config/zsh"
lgit() { "$REAL_GIT" -C "$LINKFIX/src" -c user.name=fixture -c user.email=fixture@example.invalid "$@"; }
printf '[ -r "%s" ] && . "%s"\n' "$INCLUDE" "$INCLUDE" >"$LINKFIX/src/.config/bash/bashrc"
printf '%s\n' 'export EDITOR=nvim # zsh from the link repo' >"$LINKFIX/src/.config/zsh/zshrc"
ln -s .config/bash/bashrc "$LINKFIX/src/.bashrc"
ln -s .config/zsh/zshrc "$LINKFIX/src/.zshrc"
lgit init -q -b main
lgit add -A
lgit commit -q -m links
"$REAL_GIT" clone -q --bare "$LINKFIX/src" "$LINKFIX/dotfiles.git"

dot_sandbox dotfiles-links
mkdir -p "$XDG_STATE_HOME/haseen"
printf '%s\n' "$HOME/.bashrc" "$HOME/.zshrc" >"$XDG_STATE_HOME/haseen/rc-include"
capture haseen-setup-dotfiles "$LINKFIX/dotfiles.git" --dry-run
assert_status "links: dry run" 0 "$STATUS"
assert_contains "links: a link to a file without the include loses its record" "$OUTPUT" \
    $'(`haseen seed user` adds it again):\n    ~/.zshrc\n'
assert_contains "links: so the record is rewritten" "$OUTPUT" "    | $HOME/.bashrc"
assert_not_contains "links: a link to a file with the include keeps it" "$OUTPUT" "    | $HOME/.zshrc"

rm "$LINKFIX/src/.bashrc"
ln -s /etc/bash.bashrc "$LINKFIX/src/.bashrc"
lgit add -A
lgit commit -q -m outside
rm -rf "$LINKFIX/dotfiles.git"
"$REAL_GIT" clone -q --bare "$LINKFIX/src" "$LINKFIX/dotfiles.git"
dot_sandbox dotfiles-links-out
mkdir -p "$XDG_STATE_HOME/haseen"
printf '%s\n' "$HOME/.bashrc" >"$XDG_STATE_HOME/haseen/rc-include"
capture haseen-setup-dotfiles "$LINKFIX/dotfiles.git" --dry-run
assert_status "links: dry run, a link out of the repo" 0 "$STATUS"
assert_not_contains "links: a link out of the repo keeps its record" "$OUTPUT" "haseen seed user\` adds it again"
assert_not_contains "links: and the record is not rewritten" "$OUTPUT" "write $XDG_STATE_HOME/haseen/rc-include"

# --- a haseen branch: its hyprland.lua wins, no import, bootstrap on request ---------
dot_sandbox dotfiles-branch
stub sudo 'exec "$@"'
capture haseen-setup-dotfiles "$URL" --branch haseen --bootstrap --yes
assert_status "branch clone" 0 "$STATUS"
assert_contains "branch: clone -b" "$(cat "$DOT_LOG/yadm.log")" "yadm clone --no-bootstrap -b haseen $URL"
assert_contains "branch: a hyprland.lua that loads haseen wins" "$(<"$HOME/.config/hypr/hyprland.lua")" "-- from the dotfiles"
assert_eq "branch: haseen's seed is backed up" "$(<"$SEED")" "$(cat "$(backup_of .config/hypr/hyprland.lua)" 2>/dev/null)"
assert_contains "branch: the repo's bindings.lua lands" "$(cat "$HOME/.config/hypr/bindings.lua" 2>/dev/null)" "haseen.bind"
assert_contains "branch: import skipped for a haseen repo" "$OUTPUT" "Omarchy import: skipped"
assert_not_contains "branch: the import did not run" "$OUTPUT" "Imported:"
assert_eq "branch: --bootstrap runs yadm bootstrap" "yes" "$([[ -e $DOT_LOG/bootstrap-ran ]] && echo yes)"
capture haseen-setup-dotfiles status
assert_contains "branch: status shows the branch" "$OUTPUT" "branch:   haseen"

# --- the bootstrap: a failure fails, and a second run can run it (plan 249) ------
# A bootstrap that failed used to warn and exit 0, which the installer's
# setup step counted as done; and a second run with --bootstrap stopped at
# "already manages" before reaching it.
rm -f "$DOT_LOG/bootstrap-ran"
capture env DOT_BOOTSTRAP_RC=3 haseen-setup-dotfiles "$URL" --branch haseen --bootstrap --yes
assert_status "existing clone, --bootstrap: a failed bootstrap fails" 1 "$STATUS"
assert_contains "existing clone, --bootstrap: says so and how to retry" "$OUTPUT" \
    "yadm bootstrap failed (exit 3); the dotfiles are in place, run it again with: yadm bootstrap"
assert_eq "existing clone, --bootstrap: it ran" "yes" "$([[ -e $DOT_LOG/bootstrap-ran ]] && echo yes)"
assert_eq "existing clone, --bootstrap: nothing is cloned again" "1" "$(grep -c 'yadm clone' "$DOT_LOG/yadm.log")"
rm -f "$DOT_LOG/bootstrap-ran"
capture haseen-setup-dotfiles "$URL" --branch haseen --bootstrap --yes
assert_status "existing clone, --bootstrap: a good bootstrap succeeds" 0 "$STATUS"
assert_eq "existing clone, --bootstrap: and ran" "yes" "$([[ -e $DOT_LOG/bootstrap-ran ]] && echo yes)"
rm -f "$DOT_LOG/bootstrap-ran"
capture haseen-setup-dotfiles "$URL" --yes
assert_status "existing clone, no --bootstrap: nothing to do" 0 "$STATUS"
assert_eq "existing clone, no --bootstrap: no bootstrap" "" "$(compgen -G "$DOT_LOG/bootstrap-ran" || true)"
capture haseen-setup-dotfiles "$URL" --branch main --yes
assert_contains "existing clone on another branch: a warning names both" "$OUTPUT" \
    "the clone is on branch haseen, not main; switch with: yadm checkout main"

dot_sandbox dotfiles-bootstrap-fails
stub sudo 'exec "$@"'
capture env DOT_BOOTSTRAP_RC=4 haseen-setup-dotfiles "$URL" --branch haseen --bootstrap --yes
assert_status "fresh clone: a failed bootstrap fails the command" 1 "$STATUS"
assert_contains "fresh clone: the summary still prints first" "$OUTPUT" "dotfiles from $URL are in place"
assert_contains "fresh clone: then the failure" "$OUTPUT" "yadm bootstrap failed (exit 4)"
assert_contains "fresh clone: the dotfiles are in place" "$(cat "$HOME/.config/hypr/bindings.lua" 2>/dev/null)" "haseen.bind"

# --- yadm alternates: their targets are backed up (plan 249) ----------------------
# yadm links path##condition to path at the clone (ln -fs / cp -f), replacing
# a file already there: a repo's .zshrc##os.Linux took the place of the
# ~/.zshrc haseen had seeded.
ALTFIX="$OUT/dotfiles-alt-fixture"
rm -rf "$ALTFIX"
mkdir -p "$ALTFIX/src/.config/fish" "$ALTFIX/src/.config/foo##os.Linux"
agit() { "$REAL_GIT" -C "$ALTFIX/src" -c user.name=fixture -c user.email=fixture@example.invalid "$@"; }
printf '%s\n' 'export EDITOR=nvim # zsh from the alt repo' >"$ALTFIX/src/.zshrc##default"
printf '%s\n' 'set -gx EDITOR nvim' >"$ALTFIX/src/.config/fish/config.fish##os.Linux"
printf '%s\n' 'bar' >"$ALTFIX/src/.config/foo##os.Linux/bar"
printf '%s\n' 'plain' >"$ALTFIX/src/.gitconfig"
agit init -q -b main
agit add -A
agit commit -q -m alt
"$REAL_GIT" clone -q --bare "$ALTFIX/src" "$ALTFIX/dotfiles.git"
AURL="$ALTFIX/dotfiles.git"

dot_sandbox dotfiles-alt
printf '# mine\n[ -r "%s" ] && . "%s"\n' "$INCLUDE" "$INCLUDE" >"$HOME/.zshrc"
mkdir -p "$HOME/.config/fish" "$HOME/.config/foo" "$XDG_STATE_HOME/haseen"
printf '%s\n' 'fish from the distro' >"$HOME/.config/fish/config.fish"
printf '%s\n' "$HOME/.bashrc" "$HOME/.zshrc" >"$XDG_STATE_HOME/haseen/rc-include"
capture haseen-setup-dotfiles "$AURL" --dry-run
assert_status "alt: dry run" 0 "$STATUS"
assert_dry_pure "alt: dry run" "$OUTPUT"
assert_contains "alt: the targets are listed for backup" "$OUTPUT" \
    $'where one matches this machine, after a backup to '"$XDG_STATE_HOME/haseen/dotfiles-backup/"
assert_contains "alt: both existing targets" "$OUTPUT" $':\n    ~/.config/fish/config.fish\n    ~/.zshrc\n'
assert_contains "alt: a directory target is named, not backed up" "$OUTPUT" \
    $'(yadm decides; check it after the clone):\n    ~/.config/foo\n'
assert_contains "alt: the backup copies both" "$OUTPUT" "DRYRUN: cp -a --parents -- .gitconfig .config/fish/config.fish .zshrc $XDG_STATE_HOME/haseen/dotfiles-backup/"
assert_contains "alt: an rc an alternate replaces loses its record" "$OUTPUT" \
    $'(`haseen seed user` adds it again):\n    ~/.zshrc\n'
assert_not_contains "alt: and its record goes" "$OUTPUT" "    | $HOME/.zshrc"
stub sudo 'exec "$@"'
capture haseen-setup-dotfiles "$AURL" --yes
assert_status "alt: clone" 0 "$STATUS"
assert_contains "alt: the summary says the alternate may lack it" "$OUTPUT" "an alternate for ~/.zshrc may lack haseen's shell fragment"
assert_contains "alt: ~/.zshrc is backed up" "$(cat "$(backup_of .zshrc)" 2>/dev/null)" "# mine"
assert_eq "alt: the fish config is backed up" "fish from the distro" "$(cat "$(backup_of .config/fish/config.fish)" 2>/dev/null)"

# An alternate for a file in a plugin directory: never linked over the
# owner's file (AGENTS.md). yadm cannot skip one target, so its linking is off
# for the clone and the summary names `yadm alt`.
PROTFIX="$OUT/dotfiles-alt-protected-fixture"
rm -rf "$PROTFIX"
mkdir -p "$PROTFIX/src/.config/omarchy/plugins/me.keep"
pgit2() { "$REAL_GIT" -C "$PROTFIX/src" -c user.name=fixture -c user.email=fixture@example.invalid "$@"; }
printf '%s\n' '{"id":"me.keep","version":"9"}' >"$PROTFIX/src/.config/omarchy/plugins/me.keep/manifest.json##os.Linux"
printf '%s\n' 'export EDITOR=nvim # zsh' >"$PROTFIX/src/.zshrc##default"
pgit2 init -q -b main
pgit2 add -A
pgit2 commit -q -m protected
"$REAL_GIT" clone -q --bare "$PROTFIX/src" "$PROTFIX/dotfiles.git"
dot_sandbox dotfiles-alt-protected
capture haseen-setup-dotfiles "$PROTFIX/dotfiles.git" --dry-run
assert_status "alt in a plugin dir: dry run" 0 "$STATUS"
assert_contains "alt in a plugin dir: named as never rewritten" "$OUTPUT" \
    $'(run `yadm alt` once these are resolved):\n    ~/.config/omarchy/plugins/me.keep/manifest.json\n'
assert_not_contains "alt in a plugin dir: not offered as a replace" "$OUTPUT" "cp -a --parents -- .config/omarchy"
assert_contains "alt in a plugin dir: the clone runs with linking off" "$OUTPUT" "/yadm-dir clone --no-bootstrap"
stub sudo 'exec "$@"'
capture haseen-setup-dotfiles "$PROTFIX/dotfiles.git" --yes
assert_status "alt in a plugin dir: clone" 0 "$STATUS"
assert_eq "alt in a plugin dir: the owner's file is untouched" '{"id":"me.keep","version":"1"}' \
    "$(cat "$HOME/.config/omarchy/plugins/me.keep/manifest.json")"
assert_contains "alt in a plugin dir: the summary says to run yadm alt later" "$OUTPUT" \
    "the repo's alternates are not linked: some are for plugin files haseen never rewrites"
assert_contains "alt in a plugin dir: the shim config turns auto-alt off" \
    "$(grep -h 'auto-alt' "$DOT_LOG"/yadm.log 2>/dev/null; cat "$DOT_LOG"/yadm.log)" "yadm-dir"

# A target that already links to one of the repo's alternates is yadm's own.
dot_sandbox dotfiles-alt-linked
ln -s '.zshrc##default' "$HOME/.zshrc"
capture haseen-setup-dotfiles "$AURL" --dry-run
assert_not_contains "alt: yadm's own link is not backed up" "$OUTPUT" $'\n    ~/.zshrc\n'

