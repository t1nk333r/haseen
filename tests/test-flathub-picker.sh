# shellcheck shell=bash
# haseen:covers bin/haseen-install share/haseen/lib/catalog.sh share/haseen/default/menu.jsonc
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Plan 257: `haseen install flatpak` with no app id, or with --search QUERY,
# picks Flathub apps with fzf and installs them through flatpak_install_app.
# Hermetic: a scripted flatpak answers search and remote-ls from JSON files in
# the sandbox, a scripted fzf records what it was given, runs the preview
# command for the first row and prints the rows a test asks for.

sandbox flathub-picker
export HASEEN_INLINE=1
export TMPDIR="$SANDBOX/tmp"
mkdir -p "$TMPDIR"
FP="$SANDBOX/fp"
mkdir -p "$FP"
: >"$FP/search.json"
: >"$FP/list.json"
: >"$FP/list-online.json"

# flatpak: search and remote-ls read the sandbox's JSON, every call is logged,
# and anything else (install) is what a real run would change.
stub flatpak "echo \"\$*\" >>'$FP/calls'
case \"\$1\" in
search) cat '$FP/search.json' ;;
remote-ls) case \" \$* \" in *' --cached '*) cat '$FP/list.json' ;; *) cat '$FP/list-online.json' ;; esac ;;
*) echo \"STUB-CALLED: flatpak \$*\" >&2 ;;
esac"
# fzf: stdin to fzf.in, the preview of row n=0 to fzf.preview, then the rows
# whose id is \$FZF_PICK, or the file \$FZF_OUT verbatim.
stub fzf "cat >'$FP/fzf.in'
: >'$FP/fzf.preview'
while [ \$# -gt 0 ]; do
    if [ \"\$1\" = --preview ]; then
        shift
        cmd=\$(printf '%s' \"\$1\" | sed 's/{n}/0/g')
        \"\$SHELL\" -c \"\$cmd\" >'$FP/fzf.preview' 2>&1
    fi
    shift
done
if [ -n \"\${FZF_OUT:-}\" ]; then cat \"\$FZF_OUT\"; exit 0; fi
awk -F '\t' -v id=\"\${FZF_PICK:-}\" '\$1 == id' '$FP/fzf.in'"

flathub_remote() {
    mkdir -p "$HOME/.local/share/flatpak/repo"
    printf '[remote "flathub"]\nurl=https://dl.flathub.org/repo/\n' >"$HOME/.local/share/flatpak/repo/config"
}

# fresh — forget the previous run's records.
fresh() { rm -f "$FP/calls" "$FP/fzf.in" "$FP/fzf.preview"; }

# Search results with hostile text: command substitutions, backticks, a tab
# and a newline in the summary, an escape sequence, an id that is an option
# and a command, a duplicate, and an app only another remote serves.
cat >"$FP/search.json" <<EOF
[
  {"name": "Good \$(touch $SANDBOX/pwned-name)", "description": "\`touch $SANDBOX/pwned-desc\` one\ttwo\nthree \u001b[31mred", "application_id": "org.example.Good", "version": "1.2.3", "branch": "stable", "remotes": "flathub"},
  {"name": "Other", "description": "already\u202ehere\u2028now", "application_id": "org.example.Other", "version": "", "branch": "stable", "remotes": "flathub-beta,flathub"},
  {"name": "Beta only", "description": "not Flathub", "application_id": "org.example.Beta", "version": "0.1", "branch": "stable", "remotes": "flathub-beta"},
  {"name": "Option", "description": "x", "application_id": "--system", "version": "1", "branch": "stable", "remotes": "flathub"},
  {"name": "Command", "description": "x", "application_id": "org.example.x;touch $SANDBOX/pwned-id", "version": "1", "branch": "stable", "remotes": "flathub"},
  {"name": "Duplicate", "description": "x", "application_id": "org.example.Good", "version": "9", "branch": "beta", "remotes": "flathub"}
]
EOF
mkdir -p "$HOME/.local/share/flatpak/app/org.example.Other"

# --- prerequisites ---------------------------------------------------------------
# No flatpak: a PATH with the stubs (flatpak's removed) and only the host
# tools haseen-install itself needs, so a host flatpak cannot answer.
minbin="$SANDBOX/minbin"
mkdir -p "$minbin"
for t in bash env sed grep awk head tail tr wc basename dirname mkdir readlink cat jq mktemp rm id uname tty; do
    p="$(PATH=/usr/bin:/bin command -v "$t")" || continue
    ln -sf "$p" "$minbin/$t"
done
mv "$SANDBOX/stubs/flatpak" "$SANDBOX/flatpak.off"
capture env PATH="$SANDBOX/stubs:$REPO/bin:$minbin" haseen install flatpak --search good --dry-run
assert_status "no flatpak: refused" 1 "$STATUS"
assert_contains "no flatpak: names the layer" "$OUTPUT" "flatpak is not installed. Run: haseen layer apply flatpak"
assert_eq "no flatpak: no picker" "" "$(cat "$FP/fzf.in" 2>/dev/null)"
mv "$SANDBOX/flatpak.off" "$SANDBOX/stubs/flatpak"

fresh
capture haseen install flatpak --search good --dry-run
assert_status "no Flathub remote: refused" 1 "$STATUS"
assert_contains "no Flathub remote: names the layer" "$OUTPUT" "Flathub is not set up for your user, so there is nothing to search. Run: haseen layer apply flatpak"
assert_eq "no Flathub remote: flatpak not asked to add it" "" "$(cat "$FP/calls" 2>/dev/null)"
assert_eq "no Flathub remote: no picker" "" "$(cat "$FP/fzf.in" 2>/dev/null)"
flathub_remote

# --- a search reaches the picker, safely -----------------------------------------
fresh
capture env FZF_PICK=org.example.Good haseen install flatpak --search good --dry-run
assert_status "search: exit" 0 "$STATUS"
assert_dry_pure "search" "$OUTPUT"
assert_eq "search: the query is flatpak's text, after --" "search --user --json -- good" "$(cat "$FP/calls")"
assert_contains "search: installs the pick through flatpak_install_app" "$OUTPUT" "DRYRUN: flatpak install --user flathub org.example.Good"
rows="$(cat "$FP/fzf.in")"
assert_eq "search: one row per Flathub app, the duplicate and the rest dropped" "org.example.Good|org.example.Other" "$(cut -f1 <<<"$rows" | paste -sd'|' -)"
assert_eq "search: every row has six fields (no tab or newline from the text)" "" "$(awk -F '\t' 'NF != 6' <<<"$rows")"
assert_contains "search: the display column is name and summary" "$rows" $'\tGood $(touch '"$SANDBOX"'/pwned-name)  —  `touch '"$SANDBOX"'/pwned-desc` one two three  [31mred'$'\t'
assert_not_contains "search: no escape character reaches fzf" "$rows" $'\e'
assert_contains "search: a bidi override and a line separator become spaces" "$rows" $'\talready here now\t'
assert_not_contains "search: no bidi override reaches fzf" "$rows" $'\u202e'
assert_contains "search: an empty version is shown as unknown" "$rows" $'\tunknown\tyes'
assert_not_contains "search: another remote's app is not offered" "$rows" "org.example.Beta"
assert_not_contains "search: an option is not an app" "$rows" "--system"
assert_not_contains "search: a command is not an app" "$rows" "pwned-id"
preview="$(cat "$FP/fzf.preview")"
assert_contains "preview: name" "$preview" 'Good $(touch '
assert_contains "preview: summary, as text" "$preview" '`touch '"$SANDBOX"'/pwned-desc` one two three'
assert_contains "preview: app id" "$preview" "ID:        org.example.Good"
assert_contains "preview: version" "$preview" "Version:   1.2.3"
assert_contains "preview: installed state" "$preview" "Installed: no"
assert_eq "hostile text ran nothing" "" "$(find "$SANDBOX" -maxdepth 1 -name 'pwned-*')"
assert_eq "search: the rows file is removed" "" "$(find "$TMPDIR" -mindepth 1)"
assert_eq "search: the dry run wrote nothing in HOME" \
    "$HOME/.local/share/flatpak/repo/config" "$(find "$HOME" -type f)"

capture env FZF_PICK=org.example.Good haseen install flatpak --search good --dry-run --yes
assert_contains "--yes reaches flatpak" "$OUTPUT" "DRYRUN: flatpak install --user -y flathub org.example.Good"

fresh
capture env FZF_PICK=org.example.Good haseen install flatpak --search good
assert_status "real run: exit" 0 "$STATUS"
assert_contains "real run: one install, in the user installation" "$OUTPUT" "STUB-CALLED: flatpak install --user flathub org.example.Good"
assert_eq "real run: flatpak calls" "search --user --json -- good|install --user flathub org.example.Good" "$(paste -sd'|' "$FP/calls")"

fresh
capture env FZF_PICK=org.example.Other haseen install flatpak --search good --dry-run
assert_contains "an installed pick is not reinstalled" "$OUTPUT" "org.example.Other is already installed"
assert_not_contains "an installed pick: no install" "$OUTPUT" "flatpak install"

# --- what comes back from the picker is checked ------------------------------------
fresh
printf 'org.example.x;touch %s/pwned-forged\tx\n--system\tx\n' "$SANDBOX" >"$FP/forged"
capture env FZF_OUT="$FP/forged" haseen install flatpak --search good
assert_status "forged pick: refused" 1 "$STATUS"
assert_contains "forged pick: says why" "$OUTPUT" "not a Flatpak app id: org.example.x\\;touch"
assert_not_contains "forged pick: nothing installed" "$OUTPUT" "STUB-CALLED"
assert_eq "forged pick: ran nothing" "" "$(find "$SANDBOX" -maxdepth 1 -name 'pwned-*')"

fresh
capture env FZF_PICK=none haseen install flatpak --search good
assert_status "nothing picked: fine" 0 "$STATUS"
assert_contains "nothing picked: says so" "$OUTPUT" "nothing selected"
assert_not_contains "nothing picked: nothing installed" "$OUTPUT" "STUB-CALLED"

capture haseen install flatpak 'evil;rm -rf' --dry-run
assert_status "an invalid id: refused" 1 "$STATUS"
assert_contains "an invalid id: says why" "$OUTPUT" "not a Flatpak app id"

# --- an empty search ---------------------------------------------------------------
fresh
printf '[]\n' >"$FP/search.json"
capture haseen install flatpak --search zzz --dry-run
assert_status "empty search: fine" 0 "$STATUS"
assert_contains "empty search: says so" "$OUTPUT" "no Flathub app matches 'zzz'"
assert_eq "empty search: no picker" "" "$(cat "$FP/fzf.in" 2>/dev/null)"
: >"$FP/search.json"
capture haseen install flatpak --search zzz --dry-run
assert_contains "no search output: says so" "$OUTPUT" "no Flathub app matches 'zzz'"
printf 'not json' >"$FP/search.json"
capture haseen install flatpak --search zzz --dry-run
assert_status "malformed search output: fine" 0 "$STATUS"
assert_contains "malformed search output: no match" "$OUTPUT" "no Flathub app matches 'zzz'"

# A query that looks like an option stays flatpak's search text.
fresh
capture haseen install flatpak --search --columns=all --dry-run
assert_eq "dash query: after --" "search --user --json -- --columns=all" "$(cat "$FP/calls")"

# --- no query: every app the user's Flathub lists -----------------------------------
fresh
cat >"$FP/list.json" <<'EOF'
[
  {"application_id": "org.example.Listed", "version": "3", "name": "Listed", "description": "from the cache"},
  {"application_id": "bad id", "version": "3", "name": "Bad", "description": "x"}
]
EOF
capture env FZF_PICK=org.example.Listed haseen install flatpak --dry-run
assert_status "list: exit" 0 "$STATUS"
assert_dry_pure "list" "$OUTPUT"
assert_eq "list: the cached list only" "remote-ls --user --cached --app --json --columns=application,version,name,description flathub" "$(cat "$FP/calls")"
assert_eq "list: rows" "org.example.Listed" "$(cut -f1 "$FP/fzf.in")"
assert_contains "list: installs the pick" "$OUTPUT" "DRYRUN: flatpak install --user flathub org.example.Listed"

fresh
: >"$FP/list.json"
printf '[{"application_id": "org.example.Online", "name": "Online"}]\n' >"$FP/list-online.json"
capture haseen install flatpak --dry-run
assert_contains "list, nothing cached, dry run: says so" "$OUTPUT" "Flathub lists no apps here yet"
assert_eq "list, nothing cached, dry run: no fetch" "1" "$(wc -l <"$FP/calls")"
fresh
capture env FZF_PICK=org.example.Online haseen install flatpak
assert_eq "list, nothing cached, real run: fetched once" \
    "remote-ls --user --cached --app --json --columns=application,version,name,description flathub|remote-ls --user --app --json --columns=application,version,name,description flathub|install --user flathub org.example.Online" \
    "$(paste -sd'|' "$FP/calls")"

menu_row="$(grep '"install.flathub"' "$REPO/share/haseen/default/menu.jsonc")"
assert_contains "menu: an Install row opens the picker" "$menu_row" '"action":"haseen install flatpak"}'

capture haseen install --help
assert_contains "help: the picker" "$OUTPUT" "flatpak [--search [QUERY]]"
capture haseen install flatpak a.b.c d.e.f --dry-run
assert_status "two ids: usage" 1 "$STATUS"
assert_contains "two ids: usage text" "$OUTPUT" "usage: haseen install flatpak"
