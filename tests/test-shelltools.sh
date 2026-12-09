# shellcheck shell=bash
# haseen:covers bin/haseen-install bin/haseen-seed-user share/haseen/default/catalog.json
# haseen:covers share/haseen/default/{btop,environment.d,fcitx5,fontconfig,herdr,shell}/**
# haseen:covers share/haseen/default/{tmux,xcompose,yazi}/**
# haseen:covers share/haseen/layers/base/{lib.sh,packages.txt} share/haseen/lib/catalog.sh
# haseen:covers share/haseen/lib/packages.sh share/haseen/lib/shellrc.sh
# haseen:covers share/haseen/lib/terminal.sh share/haseen/seeds/** tests/fixtures/seeds-plain/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Shell tools: the packages, the rc fragment (default/shell/*.sh), the one-line
# include seed (seeds/60-shell.sh), the multiplexer resolver and the layouts.
sandbox shelltools

SHELLDIR="$HASEEN_PATH/default/shell"
PKGS="$HASEEN_PATH/layers/base/packages.txt"
export HASEEN_SYSROOT="$FIXTURES/seeds-plain"

# --- packages ----------------------------------------------------------------
for p in zoxide eza bat; do
    assert_eq "base installs $p" "1" "$(grep -c "^$p " "$PKGS")"
    assert_eq "$p says why it is there" "yes" \
        "$(grep "^$p " "$PKGS" | grep -q '#.\{20,\}' && echo yes)"
done
# The developer CLIs are offered, not installed by default (owner, 2026-10-08).
for p in tealdeer yt-dlp lazygit dua-cli github-cli mise; do
    assert_eq "base does not install $p" "0" "$(grep -c "^$p " "$PKGS")"
    assert_eq "the catalogue offers $p" "1" \
        "$(jq --arg p "$p" '[.entries[] | select(.source == "pacman" and .ref == $p)] | length' "$HASEEN_PATH/default/catalog.json")"
done
assert_eq "fastfetch is not shipped (haseen about covers it)" "0" "$(grep -c '^fastfetch' "$PKGS")"
assert_eq "no launcher duplicate is shipped" "0" "$(grep -cE '^(walker|elephant)' "$PKGS")"

# --- the fragment parses in both shells ---------------------------------------
for f in "$SHELLDIR"/*.sh; do
    capture bash -n "$f"
    assert_status "bash -n ${f##*/}" 0 "$STATUS"
    if command -v zsh >/dev/null 2>&1; then
        capture zsh -n "$f"
        assert_status "zsh -n ${f##*/}" 0 "$STATUS"
    fi
done
command -v zsh >/dev/null 2>&1 || echo "  (note: zsh is not installed; zsh -n was skipped)"

# --- every function is defined ------------------------------------------------
# A bare PATH: none of the optional tools exist, which is also the "missing
# tool" case below.
BARE="$SANDBOX/bare"
mkdir -p "$BARE"
# git is deliberately absent here: the sandbox's git is a stub, and the
# worktree test below names the real binary itself.
for c in bash sh env dirname pwd basename grep sed awk sort tr tar gzip rm cat ls; do
    [[ -e $BARE/$c ]] || ln -s "$(PATH=/usr/bin:/bin command -v "$c")" "$BARE/$c" 2>/dev/null || true
done

# source_fragment PATHVALUE COMMAND... — source init.sh with that PATH, then run.
source_fragment() {
    local path="$1"
    shift
    capture env -i HOME="$HOME" PATH="$path" bash --noprofile --norc -c \
        ". '$SHELLDIR/init.sh'; $*"
}

source_fragment "$BARE" 'declare -F | sed "s/^declare -f //" | sort | tr "\n" " "'
assert_status "the fragment sources cleanly with no tools installed" 0 "$STATUS"
# Matched as whole names: ff is inside _haseen_diff_watch, tdl inside tdlm.
for fn in compress decompress ga gd fip dip lip rsw lsw dsw \
    tdl tds tdlm tsl hdl hds hdlm hsl ff y _haseen_mux; do
    assert_contains "$fn is defined" " $OUTPUT" " $fn "
done

# --- command -v guards: a missing tool is a no-op -----------------------------
source_fragment "$BARE" 'alias; echo "MANPAGER=${MANPAGER:-}"'
assert_status "no tool, no error" 0 "$STATUS"
assert_not_contains "no ls alias without eza" "$OUTPUT" "alias ls="
assert_not_contains "no man pager without bat" "$OUTPUT" "MANPAGER=sh"
assert_eq "and nothing is printed at all" "MANPAGER=" "$OUTPUT"

# With the tools present the wiring appears.
TOOLED="$SANDBOX/tooled"
mkdir -p "$TOOLED"
cp -a "$BARE"/. "$TOOLED/"
printf '#!/bin/sh\necho "eza $*"\n' >"$TOOLED/eza"
printf '#!/bin/sh\necho "bat $*"\n' >"$TOOLED/bat"
# init.sh evals what these print, so they report themselves as a variable.
printf '#!/bin/sh\necho "ZOXIDE_INIT_FOR=$2"\n' >"$TOOLED/zoxide"
printf '#!/bin/sh\necho "MISE_ACTIVATE_FOR=$2"\n' >"$TOOLED/mise"
chmod +x "$TOOLED/eza" "$TOOLED/bat" "$TOOLED/zoxide" "$TOOLED/mise"
source_fragment "$TOOLED" 'alias; echo "MANPAGER=$MANPAGER"; echo "zoxide=$ZOXIDE_INIT_FOR mise=$MISE_ACTIVATE_FOR"'
assert_contains "eza backs ls" "$OUTPUT" "eza -lh --group-directories-first"
assert_contains "eza backs lsa" "$OUTPUT" "alias lsa="
assert_contains "eza backs lt" "$OUTPUT" "eza --tree"
assert_contains "eza backs lta" "$OUTPUT" "alias lta="
assert_contains "bat is the man pager" "$OUTPUT" "MANPAGER=sh -c 'col -bx | bat -l man -p'"
assert_contains "zoxide is initialised for this shell" "$OUTPUT" "zoxide=bash"
assert_contains "mise is activated, not advised" "$OUTPUT" "mise=bash"

# --- the rc's own choices stay (plan 191) --------------------------------------
# The include is the rc's last line, so whatever the rc set above it would be
# replaced: a MANPAGER of its own, and a Ctrl-R bound by atuin or by hand.
capture env -i HOME="$HOME" PATH="$TOOLED" MANPAGER='nvim +Man!' bash --noprofile --norc -c \
    ". '$SHELLDIR/init.sh'; echo \"MANPAGER=\$MANPAGER MANROFFOPT=\${MANROFFOPT-unset}\""
assert_eq "a MANPAGER set before the include stays" "MANPAGER=nvim +Man! MANROFFOPT=unset" "$OUTPUT"
# fzf binds Ctrl-R through the distro's key-bindings file, or through `fzf
# --bash` where there is none; this stub stands in for the second with fzf's
# own switch (an empty FZF_CTRL_R_COMMAND leaves Ctrl-R alone).
FZFBIN="$SANDBOX/fzfbin"
mkdir -p "$FZFBIN"
cp -a "$BARE"/. "$FZFBIN/"
cat >"$FZFBIN/fzf" <<'EOF'
#!/bin/sh
[ "$1" = --bash ] || exit 0
cat <<'EOS'
__fzf_history__() { :; }
fzf-file-widget() { :; }
bind -m emacs-standard -x '"\C-t": fzf-file-widget'
if [[ ${FZF_CTRL_R_COMMAND-x} != "" ]]; then
    bind -m emacs-standard -x '"\C-r": __fzf_history__'
fi
EOS
EOF
chmod +x "$FZFBIN/fzf"
# rc_ctrl_r RC_LINES — Ctrl-R and Ctrl-T in an interactive bash after RC_LINES
# and the include, one binding per line.
rc_ctrl_r() {
    capture env -i HOME="$HOME" PATH="$FZFBIN" bash -c \
        "bash --noprofile --norc -i -c '$1 . \"$SHELLDIR/init.sh\"; bind -X; echo \"cmd=\${FZF_CTRL_R_COMMAND-unset}\"' 2>/dev/null"
}
rc_ctrl_r ''
assert_contains "a default Ctrl-R is fzf's" "$OUTPUT" '"\C-r" "__fzf_history__"'
assert_contains "and Ctrl-T is bound" "$OUTPUT" '"\C-t" "fzf-file-widget"'
rc_ctrl_r 'atuin_search() { :; }; bind -x "\"\\C-r\": atuin_search";'
assert_contains "a Ctrl-R the rc bound stays" "$OUTPUT" '"\C-r" "atuin_search"'
assert_not_contains "fzf does not take it" "$OUTPUT" '__fzf_history__"'
assert_contains "fzf's other keys still come" "$OUTPUT" '"\C-t" "fzf-file-widget"'
assert_contains "the switch is not left behind" "$OUTPUT" "cmd=unset"
if command -v zsh >/dev/null 2>&1; then
    ZFZF="$SANDBOX/zfzf"
    mkdir -p "$ZFZF"
    cp -a "$FZFBIN"/. "$ZFZF/"
    ln -sf "$(PATH=/usr/bin:/bin command -v zsh)" "$ZFZF/zsh"
    cat >"$ZFZF/fzf" <<'EOF'
#!/bin/sh
[ "$1" = --zsh ] || exit 0
cat <<'EOS'
fzf-history-widget() { :; }; zle -N fzf-history-widget
fzf-file-widget() { :; }; zle -N fzf-file-widget
bindkey '^T' fzf-file-widget
if [[ ${FZF_CTRL_R_COMMAND-x} != "" ]]; then bindkey '^R' fzf-history-widget; fi
EOS
EOF
    chmod +x "$ZFZF/fzf"
    capture env -i HOME="$HOME" PATH="$ZFZF" zsh -f -i -c \
        "mine() { :; }; zle -N mine; bindkey '^R' mine; . '$SHELLDIR/init.sh'; bindkey '^R'; bindkey '^T'"
    assert_contains "zsh: a Ctrl-R the rc bound stays" "$OUTPUT" '"^R" mine'
    assert_contains "zsh: fzf's other keys still come" "$OUTPUT" '"^T" fzf-file-widget'
    capture env -i HOME="$HOME" PATH="$ZFZF" zsh -f -i -c ". '$SHELLDIR/init.sh'; bindkey '^R'"
    assert_contains "zsh: a default Ctrl-R is fzf's" "$OUTPUT" '"^R" fzf-history-widget'
fi

# ff needs fzf and says so rather than failing obscurely.
source_fragment "$BARE" 'ff; echo "rc=$?"'
assert_contains "ff without fzf explains itself" "$OUTPUT" "ff: needs fzf"
assert_contains "ff without fzf fails" "$OUTPUT" "rc=1"

# --- y: yazi, then the shell is where yazi was (plan 254) -------------------------
# The stub yazi stands for a session that ends in $YAZI_DIR: it writes that
# directory, with no newline as yazi does, to the file --cwd-file names, and
# records its arguments and the file's path so the test can check both.
YAZIPATH="$SANDBOX/yazipath"
mkdir -p "$YAZIPATH" "$SANDBOX/yazi-tmp" "$SANDBOX/yazi-end dir" "$SANDBOX/yazi-start"
cp -a "$BARE"/. "$YAZIPATH/"
ln -sf "$(PATH=/usr/bin:/bin command -v mktemp)" "$YAZIPATH/mktemp"
cat >"$YAZIPATH/yazi" <<'EOF'
#!/bin/sh
for a in "$@"; do
    case "$a" in
    --cwd-file=*) f="${a#--cwd-file=}" ;;
    *) printf 'arg:%s\n' "$a" >>"$YAZI_LOG" ;;
    esac
done
printf 'file:%s\n' "$f" >>"$YAZI_LOG"
[ -n "$YAZI_DIR" ] && printf '%s' "$YAZI_DIR" >"$f"
exit "${YAZI_RC:-0}"
EOF
chmod +x "$YAZIPATH/yazi"
YAZI_LOG="$SANDBOX/yazi.log"
# run_y SHELL PRELUDE COMMAND — in SHELL, run PRELUDE, source init.sh, go to
# yazi-start and run COMMAND; the stub yazi ends in "yazi-end dir".
run_y() {
    local sh="$1" prelude="$2" cmd="$3"
    local -a argv=(bash --noprofile --norc -c)
    [ "$sh" = zsh ] && argv=(zsh -f -c)
    : >"$YAZI_LOG"
    capture env -i HOME="$HOME" PATH="$YAZIPATH" TMPDIR="$SANDBOX/yazi-tmp" YAZI_LOG="$YAZI_LOG" \
        YAZI_DIR="$SANDBOX/yazi-end dir" "${argv[@]}" \
        "$prelude . '$SHELLDIR/init.sh'; builtin cd '$SANDBOX/yazi-start' && $cmd"
}
y_shells=(bash)
if command -v zsh >/dev/null 2>&1; then
    ln -sf "$(PATH=/usr/bin:/bin command -v zsh)" "$YAZIPATH/zsh"
    y_shells+=(zsh)
else
    echo "  (note: zsh is not installed; y under zsh was skipped)"
fi
for sh in "${y_shells[@]}"; do
    run_y "$sh" "" 'y "some arg"; echo "rc=$? pwd=$PWD"'
    assert_status "$sh: y runs" 0 "$STATUS"
    assert_contains "$sh: the shell ends where yazi did" "$OUTPUT" "rc=0 pwd=$SANDBOX/yazi-end dir"
    assert_contains "$sh: y passes its arguments to yazi" "$(cat "$YAZI_LOG")" "arg:some arg"
    assert_contains "$sh: and a cwd file under TMPDIR" "$(cat "$YAZI_LOG")" "file:$SANDBOX/yazi-tmp/yazi-cwd."
    assert_eq "$sh: the cwd file is removed" "" "$(ls -A "$SANDBOX/yazi-tmp")"
    # Q in yazi writes nothing: the shell stays where it was.
    run_y "$sh" "" 'YAZI_DIR= y; echo "pwd=$PWD"'
    assert_contains "$sh: an empty cwd file leaves the shell in place" "$OUTPUT" "pwd=$SANDBOX/yazi-start"
    assert_eq "$sh: that cwd file is removed too" "" "$(ls -A "$SANDBOX/yazi-tmp")"
    run_y "$sh" "" 'YAZI_RC=3 y; echo "rc=$?"'
    assert_contains "$sh: y returns yazi's status" "$OUTPUT" "rc=3"
    # Under set -e a failing yazi still leaves no cwd file behind.
    run_y "$sh" "set -e;" 'YAZI_RC=3 y; echo "not reached"'
    assert_status "$sh: under set -e, y's failure ends the shell" 3 "$STATUS"
    assert_eq "$sh: and the cwd file is removed first" "" "$(ls -A "$SANDBOX/yazi-tmp")"
    # A y of the user's own, defined before the include, is kept.
    run_y "$sh" 'function y { echo USER-Y; };' 'y; echo "pwd=$PWD"'
    assert_contains "$sh: your own y function survives the include" "$OUTPUT" "USER-Y"
    assert_contains "$sh: and haseen's y never ran" "$OUTPUT" "pwd=$SANDBOX/yazi-start"
    assert_eq "$sh: yazi was not started" "" "$(cat "$YAZI_LOG")"
done
# y needs yazi and says so.
source_fragment "$BARE" 'y; echo "rc=$?"'
assert_contains "y without yazi explains itself" "$OUTPUT" "y: needs yazi"
assert_contains "y without yazi fails" "$OUTPUT" "rc=1"

# --- the multiplexer resolver -------------------------------------------------
MUX="$SANDBOX/mux"
mkdir -p "$MUX"
cp -a "$BARE"/. "$MUX/"
printf '#!/bin/sh\necho "herdr $*"\n' >"$MUX/herdr"
printf '#!/bin/sh\necho "tmux $*"\n' >"$MUX/tmux"
chmod +x "$MUX/herdr" "$MUX/tmux"

mux_says() { # PATH ENV... -- COMMAND
    local path="$1"
    shift
    capture env -i HOME="$HOME" PATH="$path" "$@" bash --noprofile --norc -c \
        ". '$SHELLDIR/init.sh'; _haseen_mux"
}

mux_says "$MUX"
assert_eq "both installed: herdr wins" "herdr" "$OUTPUT"
mux_says "$MUX" TMUX=/tmp/tmux-1000/default,1,0
assert_eq "inside tmux: the session you are in wins" "tmux" "$OUTPUT"
mux_says "$MUX" HERDR_PANE_ID=p1 TMUX=/tmp/tmux-1000/default,1,0
assert_eq "inside herdr: herdr wins" "herdr" "$OUTPUT"

TMUX_ONLY="$SANDBOX/tmuxonly"
mkdir -p "$TMUX_ONLY"
cp -a "$BARE"/. "$TMUX_ONLY/"
cp "$MUX/tmux" "$TMUX_ONLY/tmux"
mux_says "$TMUX_ONLY"
assert_eq "only tmux installed: tmux" "tmux" "$OUTPUT"
mux_says "$BARE"
assert_eq "neither installed: no answer" "" "$OUTPUT"
assert_status "and the resolver fails" 1 "$STATUS"

# The seeded preference file beats the installed-binary probe.
mkdir -p "$HOME/.config/haseen"
echo tmux >"$HOME/.config/haseen/mux"
mux_says "$MUX"
assert_eq "the user's ~/.config/haseen/mux wins over the probe" "tmux" "$OUTPUT"
mux_says "$MUX" HERDR_PANE_ID=p1
assert_eq "but not over the session you are in" "herdr" "$OUTPUT"
echo "nonsense" >"$HOME/.config/haseen/mux"
mux_says "$MUX"
assert_eq "an unknown preference is ignored, not fatal" "herdr" "$OUTPUT"
rm -f "$HOME/.config/haseen/mux"

# Both name sets reach the same resolver, so tdl outside a session complains
# about herdr when herdr is the one haseen picked.
capture env -i HOME="$HOME" PATH="$MUX" bash --noprofile --norc -c \
    ". '$SHELLDIR/init.sh'; tdl claude"
assert_contains "tdl routes to herdr when both are installed" "$OUTPUT" "start herdr first"
capture env -i HOME="$HOME" PATH="$TMUX_ONLY" bash --noprofile --norc -c \
    ". '$SHELLDIR/init.sh'; hdl claude"
assert_contains "hdl falls back to tmux where that is all there is" "$OUTPUT" "start tmux first"
capture env -i HOME="$HOME" PATH="$BARE" bash --noprofile --norc -c \
    ". '$SHELLDIR/init.sh'; tdl claude"
assert_contains "with neither, the layouts say so" "$OUTPUT" "neither herdr nor tmux is installed"

# --- the seed: one line, idempotent, never rewrites ---------------------------
INCLUDE="$HASEEN_PATH/default/shell/init.sh"
capture haseen seed user --dry-run
assert_status "a dry run succeeds" 0 "$STATUS"
assert_dry_pure "seed dry run" "$OUTPUT"
assert_contains "the rc append is planned" "$OUTPUT" "DRYRUN: append to $HOME/.bashrc:"
assert_contains "the plan shows the include line" "$OUTPUT" "| [ -r \"$INCLUDE\" ] && . \"$INCLUDE\""
assert_eq "the dry run wrote no rc" "" "$([[ -e $HOME/.bashrc ]] && echo yes)"
assert_not_contains "no zshrc is planned for a user without one" "$OUTPUT" ".zshrc"

printf '# my own rc\nexport MINE=1\n' >"$HOME/.bashrc"
capture haseen seed user
assert_status "seeding succeeds" 0 "$STATUS"
assert_eq "the include landed exactly once" "1" "$(grep -cF "$INCLUDE" "$HOME/.bashrc")"
assert_contains "the user's own rc is untouched" "$(cat "$HOME/.bashrc")" $'# my own rc\nexport MINE=1'
assert_eq "the include is the last line" "[ -r \"$INCLUDE\" ] && . \"$INCLUDE\"" "$(tail -n1 "$HOME/.bashrc")"

capture haseen seed user
assert_status "a second run succeeds" 0 "$STATUS"
assert_eq "and appends nothing" "1" "$(grep -cF "$INCLUDE" "$HOME/.bashrc")"
capture haseen seed user --dry-run
assert_not_contains "a re-run plans no rc append" "$OUTPUT" "append to $HOME/.bashrc"

# A zshrc is only written when the user already has one.
printf '# zsh of mine\n' >"$HOME/.zshrc"
capture haseen seed user
assert_eq "an existing zshrc gets the same one line" "1" "$(grep -cF "$INCLUDE" "$HOME/.zshrc")"
assert_contains "and keeps its content" "$(cat "$HOME/.zshrc")" "# zsh of mine"
capture haseen seed user
assert_eq "the zshrc append is idempotent too" "1" "$(grep -cF "$INCLUDE" "$HOME/.zshrc")"

capture haseen seed user --help
assert_status "--help exits 0" 0 "$STATUS"
assert_contains "--help names the rc" "$OUTPUT" "$HOME/.bashrc"

# A rc that sources haseen is a rc that activates mise: no advice is printed.
stub mise 'echo "STUB-CALLED: mise $*" >&2; exit 97'
capture env HASEEN_INLINE=1 haseen install dev python --dry-run
assert_status "a mise toolchain dry run succeeds" 0 "$STATUS"
assert_contains "the toolchain is planned" "$OUTPUT" "DRYRUN: mise use --global python@latest"
assert_not_contains "an rc that includes haseen gets no mise advice" "$OUTPUT" "mise tools reach PATH"
mv "$HOME/.bashrc" "$HOME/.bashrc.mine"
mv "$HOME/.zshrc" "$HOME/.zshrc.mine"
RCMARK="$HOME/.local/state/haseen/rc-include"
mv "$RCMARK" "$RCMARK.mine"
capture env HASEEN_INLINE=1 haseen install dev python --dry-run
assert_contains "without the include, the advice is to seed, not to hand-edit" "$OUTPUT" \
    "mise tools reach PATH through haseen's shell fragment: run 'haseen seed user'"
assert_not_contains "no hand-edited rc line is suggested" "$OUTPUT" "add this line"
mv "$RCMARK.mine" "$RCMARK"
# The seed added its line to ~/.bashrc once already, so it would add nothing
# now: sending the user to it led nowhere (plan 191). The advice is the line.
capture env HASEEN_INLINE=1 haseen install dev python --dry-run
assert_contains "after the seed's one addition, the advice is the line itself" "$OUTPUT" \
    "add this line to ~/.bashrc: [ -r \"$INCLUDE\" ] && . \"$INCLUDE\""
assert_not_contains "and not the seed, which would add nothing" "$OUTPUT" "run 'haseen seed user'"
DEAD='[ -r "/nonexistent/share/haseen/default/shell/init.sh" ] && . "/nonexistent/share/haseen/default/shell/init.sh"'
printf '%s\n' "$DEAD" >"$HOME/.bashrc"
capture env HASEEN_INLINE=1 haseen install dev python --dry-run
assert_contains "an include of a path that is gone activates no mise" "$OUTPUT" "add this line to ~/.bashrc"
mv "$HOME/.bashrc.mine" "$HOME/.bashrc"
mv "$HOME/.zshrc.mine" "$HOME/.zshrc"

# --- once: a deleted include stays deleted -----------------------------------
# install.sh and the seed migration both run the seed; the approval is one
# line, added once.
MARKER="$HOME/.local/state/haseen/rc-include"
assert_eq "both rcs are recorded as done" "$HOME/.bashrc $HOME/.zshrc" "$(tr '\n' ' ' <"$MARKER" | sed 's/ $//')"
printf '# my own rc\nexport MINE=1\n' >"$HOME/.bashrc"
capture haseen seed user
assert_status "seeding after the user deleted the include succeeds" 0 "$STATUS"
assert_eq "a deleted include is not added again" "# my own rc"$'\n'"export MINE=1" "$(cat "$HOME/.bashrc")"

# A home seeded before the record existed: its live include counts as the one
# addition, so deleting it afterwards is respected too.
rm -f "$MARKER"
printf '[ -r "%s" ] && . "%s"\n# mine\n' "$INCLUDE" "$INCLUDE" >"$HOME/.bashrc"
capture haseen seed user
assert_eq "an existing include is not doubled" "1" "$(grep -cF "$INCLUDE" "$HOME/.bashrc")"
assert_contains "and is recorded" "$(cat "$MARKER")" "$HOME/.bashrc"
printf '# mine\n' >"$HOME/.bashrc"
capture haseen seed user
assert_eq "so deleting it afterwards is respected" "# mine" "$(cat "$HOME/.bashrc")"

# An rc shared with a machine where haseen has another prefix: that include
# names a path that does not exist here and activates nothing, so this
# machine's line goes under it, once. The other machine's line is kept.
rm -f "$MARKER"
printf '%s\n' "$DEAD" >"$HOME/.bashrc"
capture haseen seed user
assert_status "seeding over a dead include succeeds" 0 "$STATUS"
assert_eq "a dead include gets this tree's include" "1" "$(grep -cF "$INCLUDE" "$HOME/.bashrc")"
assert_eq "the user's line is kept, first" "$DEAD" "$(head -n1 "$HOME/.bashrc")"
capture haseen seed user
assert_eq "and the next run adds nothing" "1" "$(grep -cF "$INCLUDE" "$HOME/.bashrc")"
# haseen moved after it added its line: the record says the line was added,
# so the seed only says how to fix it.
printf '%s\n' "$DEAD" >"$HOME/.bashrc"
capture haseen seed user
assert_contains "a dead include haseen added is reported with the fix" "$OUTPUT" \
    "replace that line with: [ -r \"$INCLUDE\" ] && . \"$INCLUDE\""
assert_eq "and the rc is not touched" "$DEAD" "$(cat "$HOME/.bashrc")"
printf '[ -r "%s" ] && . "%s"\n' "$INCLUDE" "$INCLUDE" >"$HOME/.bashrc"

# --- the fragment really works ------------------------------------------------
WORK="$SANDBOX/work"
mkdir -p "$WORK"
echo "round trip" >"$WORK/payload.txt"
capture env -i HOME="$HOME" PATH="$BARE" bash --noprofile --norc -c \
    ". '$SHELLDIR/init.sh'; cd '$WORK' && compress payload.txt && rm payload.txt && decompress payload.txt.tar.gz && cat payload.txt"
assert_status "compress/decompress round-trips" 0 "$STATUS"
assert_contains "the file comes back" "$OUTPUT" "round trip"
assert_eq "the archive is beside the file" "yes" "$([[ -f $WORK/payload.txt.tar.gz ]] && echo yes)"
capture env -i HOME="$HOME" PATH="$BARE" bash --noprofile --norc -c \
    ". '$SHELLDIR/init.sh'; compress"
assert_contains "compress without an argument explains itself" "$OUTPUT" "Usage: compress"
assert_status "and fails" 1 "$STATUS"

# ga/gd against a throwaway repository. git is stubbed in the sandbox PATH, so
# the real binary is named explicitly for the fixture repo. The sandbox lives
# inside this checkout: the ceiling keeps git from ever finding the checkout's
# own repository, where ga and gd would add and delete real branches.
GIT="$(PATH=/usr/bin:/bin command -v git)"
CEILING="GIT_CEILING_DIRECTORIES=$SANDBOX/wt"
REPOD="$SANDBOX/wt/project"
mkdir -p "$REPOD"
(
    cd "$REPOD" || exit 1
    "$GIT" -c init.defaultBranch=main init -q .
    "$GIT" -c user.email=t@example.invalid -c user.name=t commit -q --allow-empty -m first
) >/dev/null
GITPATH="$SANDBOX/gitpath"
mkdir -p "$GITPATH"
cp -a "$BARE"/. "$GITPATH/"
ln -sf "$GIT" "$GITPATH/git"
capture env -i HOME="$HOME" PATH="$GITPATH" "$CEILING" bash --noprofile --norc -c \
    ". '$SHELLDIR/init.sh'; cd '$REPOD' && ga feature >/dev/null && basename \"\$PWD\" && gd -y >/dev/null && basename \"\$PWD\""
assert_status "ga then gd succeeds" 0 "$STATUS"
assert_contains "ga lands in the worktree" "$OUTPUT" "project--feature"
assert_eq "gd leaves no worktree behind" "" "$(ls -d "$SANDBOX/wt/project--feature" 2>/dev/null)"
assert_eq "gd deleted the branch" "" "$("$GIT" -C "$REPOD" branch --list feature)"
capture env -i HOME="$HOME" PATH="$GITPATH" "$CEILING" bash --noprofile --norc -c \
    ". '$SHELLDIR/init.sh'; cd '$REPOD' && gd -y"
assert_contains "gd refuses outside a worktree" "$OUTPUT" "is not a <repo>--<branch> worktree"
assert_status "and fails" 1 "$STATUS"

# --- your names win --------------------------------------------------------------
# haseen's functions never replace a name you already use: a function or alias
# from your rc, or a program on PATH. haseen's gd removes a worktree and
# deletes its branch; it must never stand in for yours.
SHADOW="$SANDBOX/shadow"
mkdir -p "$SHADOW"
cp -a "$BARE"/. "$SHADOW/"
printf '#!/bin/sh\necho NCOMPRESS\n' >"$SHADOW/compress"
chmod +x "$SHADOW/compress"
capture env -i HOME="$HOME" PATH="$SHADOW" bash --noprofile --norc -c \
    "function gd { echo USER-GD; }; . '$SHELLDIR/init.sh'; builtin cd '$WORK' && gd; compress; type -t decompress"
assert_status "the fragment sources over your own names" 0 "$STATUS"
assert_contains "your gd function survives the include" "$OUTPUT" "USER-GD"
assert_contains "a compress program on PATH is not hidden" "$OUTPUT" "NCOMPRESS"
assert_contains "a name nobody uses is still defined" "$OUTPUT" "function"

# --- an interactive rc with the user's own aliases ----------------------------
# Interactive bash expands aliases while it parses a sourced file, so the
# fragment has to survive the aliases a real rc defines before the include:
# Omarchy's `alias cd=zd` (a jump function that prints) and its decompress, ga,
# gd and ff aliases, which share names with the functions here.
RC="$SANDBOX/interactive.bashrc"
cat >"$RC" <<EOF
zd() { echo "ZD-JUMPED \$*"; }
alias cd=zd
alias decompress='tar -xzf'
alias ga='git add'
alias gd='git diff'
alias ff='flatpak'
alias ls='ls --my-own-flags'
[ -r "$INCLUDE" ] && . "$INCLUDE"
EOF
FAKE_EZA="$SANDBOX/fake-eza"
mkdir -p "$FAKE_EZA"
cp -a "$GITPATH"/. "$FAKE_EZA/"
printf '#!/bin/sh\nexit 0\n' >"$FAKE_EZA/eza"
chmod +x "$FAKE_EZA/eza"
interactive() { # COMMAND — run it in `bash -i` after the rc above, from $WORK
    capture env -i HOME="$HOME" PATH="$FAKE_EZA" "$CEILING" bash --noprofile --rcfile "$RC" -i -c \
        "builtin cd '$WORK' && $1"
}
interactive 'printf "dir=%s\n" "$HASEEN_SHELL_DIR"; for f in decompress ga gd ff tdl _haseen_mux; do printf "%s=%s\n" "$f" "$(type -t "$f")"; done'
assert_status "an aliased rc still sources the fragment" 0 "$STATUS"
assert_not_contains "no syntax error from an alias named like a function" "$OUTPUT" "syntax error"
assert_not_contains "no missing sibling file" "$OUTPUT" "No such file"
assert_not_contains "the user's cd alias never ran" "$OUTPUT" "ZD-JUMPED"
assert_contains "the fragment finds its own directory" "$OUTPUT" "dir=$(builtin cd "$SHELLDIR" && pwd -P)"
for fn in decompress ga gd ff; do
    assert_contains "the user's $fn alias is left alone, no function under it" "$OUTPUT" "$fn=alias"
done
for fn in tdl _haseen_mux; do
    assert_contains "$fn, a name the rc does not use, is defined" "$OUTPUT" "$fn=function"
done
interactive 'alias ls'
assert_contains "the user's own ls alias wins over haseen's" "$OUTPUT" "ls --my-own-flags"

# ga and gd move with the real cd, not a user's cd alias.
cat >"$RC" <<EOF
zd() { echo "ZD-JUMPED \$*"; }
alias cd=zd
[ -r "$INCLUDE" ] && . "$INCLUDE"
EOF
interactive "builtin cd '$REPOD' && ga feature2 >/dev/null && basename \"\$PWD\" && gd -y >/dev/null && basename \"\$PWD\""
assert_status "ga then gd work with cd aliased" 0 "$STATUS"
assert_contains "ga moves with the real cd, not the alias" "$OUTPUT" "project--feature2"
assert_not_contains "ga/gd never ran the user's cd alias" "$OUTPUT" "ZD-JUMPED"
assert_eq "gd removed the second worktree" "" "$(ls -d "$SANDBOX/wt/project--feature2" 2>/dev/null)"

# An alias that quietly changes directory and succeeds must not move the
# fragment's notion of where it lives either (it would source $PWD/aliases.sh).
mkdir -p "$WORK/decoy"
echo 'echo DECOY-SOURCED' >"$WORK/decoy/aliases.sh"
cat >"$RC" <<EOF
zd() { builtin cd '$WORK/decoy'; }
alias cd=zd
[ -r "$INCLUDE" ] && . "$INCLUDE"
EOF
interactive 'type -t tdl'
assert_not_contains "a silent cd alias cannot redirect the sources" "$OUTPUT" "DECOY-SOURCED"
assert_contains "and the functions still load" "$OUTPUT" "function"

# --- what the layouts type is quoted -------------------------------------------
# tdlm types `cd <dir> && …` into a pane, whose shell runs it. A directory name
# is data: one carrying a quote and a command must only be cd'd into.
LAYOUT="$SANDBOX/layout"
EVIL="a'; echo pwned >PWNED; '"
mkdir -p "$LAYOUT/$EVIL" "$LAYOUT/plain"
TYPED="$SANDBOX/typed"
LAYOUTPATH="$SANDBOX/layoutpath"
mkdir -p "$LAYOUTPATH"
cp -a "$BARE"/. "$LAYOUTPATH/"
# The fake tmux records the text each send-keys types (C-m is Enter) and
# answers new-window with a pane id.
cat >"$LAYOUTPATH/tmux" <<'EOF'
#!/bin/bash
case "$1" in
new-window) echo %9 ;;
send-keys)
    shift
    [ "$1" = -t ] && shift 2
    [ "$1" = -l ] && shift
    for a in "$@"; do [ "$a" = C-m ] || printf '%s\n' "$a" >>"$TYPED"; done
    ;;
esac
exit 0
EOF
chmod +x "$LAYOUTPATH/tmux"
capture env -i HOME="$HOME" PATH="$LAYOUTPATH" TYPED="$TYPED" TMUX=/nonexistent,1,0 TMUX_PANE=%1 \
    bash --noprofile --norc -c ". '$SHELLDIR/init.sh'; builtin cd '$LAYOUT' && tdlm claude"
assert_status "tdlm drives tmux" 0 "$STATUS"
assert_eq "one command per subdirectory" "2" "$(wc -l <"$TYPED")"
# Run each typed line as the pane's shell would, with the layout stubbed: the
# first pane is the one tdlm ran in ($LAYOUT), the second opens in its dir.
mapfile -t typed <"$TYPED"
run_typed() { # DIR LINE
    capture env -i PATH="$BARE" bash --noprofile --norc -c \
        'function _haseen_layout { echo "LAYOUT $* in $PWD"; }; function tdl { _haseen_layout dl "$@"; }; builtin cd "$1" && eval "$2"' \
        _ "$1" "$2"
}
run_typed "$LAYOUT" "${typed[0]}"
assert_eq "a quote in a directory name runs nothing" "" "$([[ -e $LAYOUT/PWNED ]] && echo PWNED)"
assert_contains "the pane changes into that directory and starts the layout" "$OUTPUT" \
    "LAYOUT dl claude in $LAYOUT/$EVIL"
run_typed "$LAYOUT/plain" "${typed[1]}"
assert_contains "the next directory gets a window running the layout" "$OUTPUT" "LAYOUT dl claude in $LAYOUT/plain"

# herdr gets the same text through `herdr pane run`.
: >"$TYPED"
cat >"$LAYOUTPATH/herdr" <<'EOF'
#!/bin/bash
case "$1 $2" in
"tab create") echo '{"result":{"root_pane":{"pane_id":"p9"}}}' ;;
"pane run") printf '%s\n' "$4" >>"$TYPED" ;;
esac
exit 0
EOF
chmod +x "$LAYOUTPATH/herdr"
ln -sf "$(PATH=/usr/bin:/bin command -v jq)" "$LAYOUTPATH/jq"
capture env -i HOME="$HOME" PATH="$LAYOUTPATH" TYPED="$TYPED" HERDR_PANE_ID=p1 HERDR_WORKSPACE_ID=w1 \
    bash --noprofile --norc -c ". '$SHELLDIR/init.sh'; builtin cd '$LAYOUT' && hdlm claude"
assert_status "hdlm drives herdr" 0 "$STATUS"
mapfile -t typed <"$TYPED"
assert_eq "one herdr command per subdirectory" "2" "${#typed[@]}"
rm -f "$LAYOUT/PWNED"
run_typed "$LAYOUT" "${typed[0]}"
assert_eq "a quote in a directory name runs nothing under herdr either" "" "$([[ -e $LAYOUT/PWNED ]] && echo PWNED)"
assert_contains "the herdr pane changes into that directory" "$OUTPUT" "LAYOUT dl claude in $LAYOUT/$EVIL"
run_typed "$LAYOUT/plain" "${typed[1]}"
assert_contains "the next directory gets a herdr tab running the layout" "$OUTPUT" "LAYOUT dl claude in $LAYOUT/plain"

# A default agent of local models (plan 206) is no command: the panes run Pi
# through omarchy-agent, on the pinned model or the one named.
: >"$TYPED"
capture env -i HOME="$HOME" PATH="$LAYOUTPATH" TYPED="$TYPED" TMUX=/nonexistent,1,0 TMUX_PANE=%1 HASEEN_AGENT=local \
    bash --noprofile --norc -c ". '$SHELLDIR/init.sh'; builtin cd '$LAYOUT/plain' && tdl"
assert_status "tdl with local models as the default" 0 "$STATUS"
assert_contains "the agent pane runs omarchy-agent on the local model" "$(cat "$TYPED")" "omarchy-agent --inline --local"
assert_eq "never the bare word local" "0" "$(grep -cx 'local' "$TYPED")"
: >"$TYPED"
capture env -i HOME="$HOME" PATH="$LAYOUTPATH" TYPED="$TYPED" TMUX=/nonexistent,1,0 TMUX_PANE=%1 HASEEN_AGENT=local:qwen3.8-27b \
    bash --noprofile --norc -c ". '$SHELLDIR/init.sh'; builtin cd '$LAYOUT/plain' && tds && tdl claude local"
assert_contains "local:<recipe> runs that model" "$(cat "$TYPED")" "omarchy-agent --inline --local-model qwen3.8-27b"
assert_contains "and a second agent of local maps too" "$(cat "$TYPED")" "omarchy-agent --inline --local"
: >"$TYPED"
capture env -i HOME="$HOME" PATH="$LAYOUTPATH" TYPED="$TYPED" HERDR_PANE_ID=p1 HERDR_TAB_ID=t1 HERDR_WORKSPACE_ID=w1 HASEEN_AGENT=local \
    bash --noprofile --norc -c ". '$SHELLDIR/init.sh'; builtin cd '$LAYOUT/plain' && hds"
assert_contains "herdr's panes run it the same way" "$(cat "$TYPED")" "omarchy-agent --inline --local"
: >"$TYPED"
capture env -i HOME="$HOME" PATH="$LAYOUTPATH" TYPED="$TYPED" TMUX=/nonexistent,1,0 TMUX_PANE=%1 \
    bash --noprofile --norc -c ". '$SHELLDIR/init.sh'; builtin cd '$LAYOUT/plain' && tdl 'local:x; echo pwned'"
assert_status "a recipe that may not go on a command line is refused" 1 "$STATUS"
assert_contains "saying so" "$OUTPUT" "not a local model"
assert_eq "and nothing is typed" "" "$(cat "$TYPED")"
if command -v zsh >/dev/null 2>&1; then
    capture env -i HOME="$HOME" PATH="$LAYOUTPATH" HASEEN_AGENT=local:glm-5.3-flash \
        "$(command -v zsh)" -f -c "builtin cd '$LAYOUT/plain' && . '$SHELLDIR/functions.sh'; _haseen_agent; _haseen_agent 'local:Bad'"
    assert_contains "zsh maps it too" "$OUTPUT" "omarchy-agent --inline --local-model glm-5.3-flash"
    assert_contains "and refuses the same" "$OUTPUT" "not a local model: Bad"
fi

# tsl/hsl type the whole command into every pane, not only its first word
# (Omarchy #18818, plan 216): words after the count arrive quoted, one string
# arrives as written.
run_sl() { # LINE — run a typed line with a stub agent that prints its words
    capture env -i PATH="$BARE" bash --noprofile --norc -c \
        'function claude { printf "<%s>" "$@"; echo; }; eval "$1"' _ "$1"
}
: >"$TYPED"
capture env -i HOME="$HOME" PATH="$LAYOUTPATH" TYPED="$TYPED" TMUX=/nonexistent,1,0 TMUX_PANE=%1 \
    bash --noprofile --norc -c ". '$SHELLDIR/init.sh'; tsl 2 claude --model 'big one'"
assert_status "tsl drives tmux" 0 "$STATUS"
mapfile -t typed <"$TYPED"
assert_eq "tsl types into each of its panes" "2" "${#typed[@]}"
run_sl "${typed[1]}"
assert_eq "every tsl pane gets the whole command" "<--model><big one>" "$OUTPUT"
: >"$TYPED"
capture env -i HOME="$HOME" PATH="$LAYOUTPATH" TYPED="$TYPED" TMUX=/nonexistent,1,0 TMUX_PANE=%1 \
    bash --noprofile --norc -c ". '$SHELLDIR/init.sh'; tsl 2 'claude --resume'"
mapfile -t typed <"$TYPED"
assert_eq "a one-string tsl command is typed as written" "claude --resume" "${typed[0]}"
: >"$TYPED"
capture env -i HOME="$HOME" PATH="$LAYOUTPATH" TYPED="$TYPED" HERDR_PANE_ID=p1 HERDR_WORKSPACE_ID=w1 \
    bash --noprofile --norc -c ". '$SHELLDIR/init.sh'; hsl 2 claude --model 'big one'"
assert_status "hsl drives herdr" 0 "$STATUS"
mapfile -t typed <"$TYPED"
assert_eq "hsl runs in each of its panes" "2" "${#typed[@]}"
run_sl "${typed[1]}"
assert_eq "every hsl pane gets the whole command" "<--model><big one>" "$OUTPUT"

# --- several agent accounts: a plain claude follows the switch (plan 129) ----
# Omarchy 4.5 routes claude/codex/grok through a system mise wrapper; haseen
# defines the same indirection as a function, and only where an account
# registry exists, so a machine with one account sees nothing new.
stub claude 'echo "CLAUDE $*"'
fragment() { env -i HOME="$HOME" PATH="$PATH" HASEEN_SHELL_DIR="$SHELLDIR" HASEEN_USER_STATE="$1" \
    bash --noprofile --norc -c '. "$HASEEN_SHELL_DIR/functions.sh"; '"$2"; }
capture fragment "$SANDBOX/no-registry" 'type -t claude'
assert_eq "no account registry: claude stays the program" "file" "$OUTPUT"
capture fragment "$SANDBOX/no-registry" 'claude hello'
assert_eq "and runs untouched" "CLAUDE hello" "$OUTPUT"
mkdir -p "$SANDBOX/accounts/agents/accounts"
capture fragment "$SANDBOX/accounts" 'type -t claude'
assert_eq "a registry wraps claude" "function" "$OUTPUT"
capture fragment "$SANDBOX/accounts" 'claude hello'
assert_eq "the wrapper runs the CLI through the account" "CLAUDE hello" "$OUTPUT"
capture fragment "$SANDBOX/accounts" 'type -t grok'
assert_eq "a CLI that is not installed is not wrapped" "" "$OUTPUT"
capture fragment "$SANDBOX/accounts" 'type -P claude'
assert_contains "the program is still reachable, not only the wrapper" "$OUTPUT" "/stubs/claude"
# A machine that used Omarchy 4.5 keeps its registry there; haseen's account
# answers read it, so the wrapper has to be there as well.
mkdir -p "$SANDBOX/omarchy-registry/omarchy/agents/accounts"
capture env -i HOME="$HOME" PATH="$PATH" HASEEN_SHELL_DIR="$SHELLDIR" XDG_STATE_HOME="$SANDBOX/omarchy-registry" \
    bash --noprofile --norc -c '. "$HASEEN_SHELL_DIR/functions.sh"; type -t claude'
assert_eq "Omarchy's registry wraps it too" "function" "$OUTPUT"
