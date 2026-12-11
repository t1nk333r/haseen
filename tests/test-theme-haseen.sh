# shellcheck shell=bash
# haseen:covers bin/haseen-hw-apply bin/haseen-layer-apply bin/haseen-migrate bin/haseen-seed-user
# haseen:covers bin/haseen-setup-nvim bin/haseen-theme-{bg,current,set} share/haseen/VERSION
# haseen:covers share/haseen/branding/** share/haseen/default/** share/haseen/hardware/**
# haseen:covers share/haseen/layers/{base,chaotic,omarchy-repo,desktop,theme,shell}/**
# haseen:covers share/haseen/lib/{branding,cairn,greeter,hardware,install-picker,layers,ledger}.sh
# haseen:covers share/haseen/lib/{migrate,packages,preflight,shellrc,wooting}.sh
# haseen:covers share/haseen/migrations/** share/haseen/seeds/** share/haseen/shell/Haseen/Theme.qml
# haseen:covers share/haseen/shell/lib/plugin.sh share/haseen/systemd/user/** share/haseen/themed/**
# haseen:covers share/haseen/themes/{gruvbox,haseen}/** tests/fixtures/cachyos-grub-plain/**
# haseen:covers install.sh NOTICE.md
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Plan 066: greek-noir-akane became haseen's own theme `haseen`, the default.
# The old name still sets it (with a notice), an old theme.name reads as
# haseen, the old background folder is still found, the migration renames
# both for a user on the old name only, and install.sh runs migrations for
# any existing haseen HOME (sealing them only in a fresh one).

MIGRATION=1791356361-theme-haseen.sh

haseen_sandbox() {
    sandbox "$1"
    stub pgrep 'exit 1'
    unset HYPRLAND_INSTANCE_SIGNATURE DBUS_SESSION_BUS_ADDRESS
    export HASEEN_THEME_HEADLESS=1 HASEEN_THEME_FETCH=0 XDG_RUNTIME_DIR="$SANDBOX/run"
    export HASEEN_SYSROOT="$FIXTURES/cachyos-grub-plain"
    CUR="$HOME/.local/state/haseen/current"
    BGS="$HOME/.config/haseen/backgrounds"
    LEDGER="$HOME/.local/state/haseen/migrations"
}

# old_user THEME — a HOME from before plan 066: THEME current, the owner's
# images in backgrounds/greek-noir-akane/, current/background on one of them.
old_user() {
    mkdir -p "$BGS/greek-noir-akane"
    printf 'jpg' >"$BGS/greek-noir-akane/1-akane.jpg"
    printf 'jpg' >"$BGS/greek-noir-akane/2-akane.jpg"
    haseen theme set gruvbox >/dev/null 2>&1
    printf '%s\n' "$1" >"$CUR/theme.name"
    ln -nsf "$BGS/greek-noir-akane/1-akane.jpg" "$CUR/background"
}

# --- the theme --------------------------------------------------------------
theme="$HASEEN_PATH/themes/haseen"
assert_eq "greek-noir-akane is no longer a separate theme" "no" "$([[ -e $HASEEN_PATH/themes/greek-noir-akane ]] && echo yes || echo no)"
assert_contains "the Greek Noir licence is kept" "$(cat "$theme/LICENSE")" "Copyright (c) 2026 HANCORE"
assert_contains "UPSTREAM credits HANCORE's Greek Noir" "$(cat "$theme/UPSTREAM.md")" "HANCORE-linux/omarchy-greek-noir-theme"
assert_contains "colors.toml names its origin" "$(head -5 "$theme/colors.toml")" "HANCORE's Greek Noir (MIT"
assert_contains "NOTICE lists the theme under its new path" "$(cat "$REPO/NOTICE.md")" '`share/haseen/themes/haseen/`'

haseen_sandbox theme-haseen-set
capture haseen theme set haseen
assert_status "set haseen" 0 "$STATUS"
assert_eq "theme.name" "haseen" "$(cat "$CUR/theme.name")"
assert_eq "the shell selection is the selected fill (plan 115)" "#383838" "$(jq -r .selection "$CUR/theme/shell.json")"
# The windows round at the theme's own corners, 4 (UPSTREAM.md), as an
# Omarchy theme's do; the shell frame's radius no longer reaches them (plan 114).
assert_contains "the windows round at haseen's own corners" "$(cat "$CUR/theme/hyprland.lua")" "rounding = 4,"
assert_eq "no rounding.lua is written" "no" "$([[ -e $CUR/theme/rounding.lua ]] && echo yes || echo no)"

# --- the border wipe (plan 069) ------------------------------------------------
# hyprland.lua reads border_wipe and border_wipe_seconds from the colors.toml
# beside it. Up to 10 s a turn Hyprland's borderangle loop turns the border;
# slower, borderangle stays off and haseen-sidecar does it. Run the installed
# file under Lua with a recording `hl`.
wipe_hl() { # — what the installed hyprland.lua asks of Hyprland
    lua - "$CUR/theme/hyprland.lua" <<'LUA'
local out = {}
hl = {
  animation = function(t)
    if t.leaf == "borderangle" or t.leaf == "border" then
      out[#out + 1] = ("%s enabled=%s speed=%s style=%s"):format(t.leaf, tostring(t.enabled), tostring(t.speed), tostring(t.style))
    end
  end,
  config = function(t)
    local b = t.general and t.general.col and t.general.col.active_border
    if type(b) == "table" then out[#out + 1] = "active_border " .. table.concat(b.colors, " ") end
    local g = t.group and t.group.col and t.group.col.border_active
    if type(g) == "table" then out[#out + 1] = "group " .. table.concat(g.colors, " ") end
  end,
}
dofile(arg[1])
print(table.concat(out, "\n"))
LUA
}
wipe_toml() { # SED-SCRIPT — the installed colors.toml, rewritten from the stock one
    local stock="$HASEEN_PATH/themes/haseen/colors.toml" cur="$CUR/theme/colors.toml"
    # A fresh file, never written through: the installed one may link to the repo.
    sed "$1" "$stock" >"$cur.new"
    rm -f "$cur"
    mv "$cur.new" "$cur"
}
if command -v lua >/dev/null; then
    assert_contains "colors.toml declares the owner's pace" "$(cat "$CUR/theme/colors.toml")" "border_wipe_seconds = 36"
    capture wipe_hl
    assert_contains "36 s a turn: borderangle stays off, the sidecar turns it" "$OUTPUT" "borderangle enabled=false speed=nil"
    # Each sidecar frame is a new border; Hyprland 0.56.2 restarts the border
    # fade on every one (Window.cpp:1901-1908), so the fade goes off.
    assert_contains "36 s a turn: the border fade is off" "$OUTPUT" "border enabled=false"
    assert_contains "the gradient is colors.toml's" "$OUTPUT" \
        "active_border rgba(F25623ff) rgba(F25623cc) rgba(F2562311) rgba(F25623cc)"
    assert_contains "and the group border's too" "$OUTPUT" \
        "group rgba(F25623ff) rgba(F25623cc) rgba(F2562311) rgba(F25623cc)"
    wipe_toml 's/^border_wipe_seconds = .*/border_wipe_seconds = 10/'
    capture wipe_hl
    assert_contains "10 s a turn: Hyprland's own loop, at its slowest" "$OUTPUT" "borderangle enabled=true speed=100 style=loop"
    assert_eq "10 s a turn: no border leaf of its own" "" "$(grep '^border ' <<<"$OUTPUT")"
    wipe_toml 's/^border_wipe_seconds = .*/border_wipe_seconds = 4/'
    capture wipe_hl
    assert_contains "4 s a turn: speed 40" "$OUTPUT" "borderangle enabled=true speed=40 style=loop"
    wipe_toml '/^border_wipe/d'
    capture wipe_hl
    assert_contains "no declaration: no turning" "$OUTPUT" "borderangle enabled=false"
    assert_eq "no declaration: the border fade is looknfeel's" "" "$(grep '^border ' <<<"$OUTPUT")"
    assert_contains "and the accent stands still" "$OUTPUT" "active_border rgba(F25623ff)"$'\n'
else
    echo "  skip: lua missing; the haseen theme's border wipe is not exercised" >&2
fi
if command -v Hyprland >/dev/null; then
    # Hyprland refuses an animation speed above 100: the theme must never ask.
    mkdir -p "$SANDBOX/verify" "$SANDBOX/run"
    chmod 700 "$SANDBOX/run"
    for seconds in 36 10; do
        wipe_toml "s/^border_wipe_seconds = .*/border_wipe_seconds = $seconds/"
        printf 'dofile("%s")\n' "$CUR/theme/hyprland.lua" >"$SANDBOX/verify/wipe-$seconds.lua"
        capture env XDG_RUNTIME_DIR="$SANDBOX/run" timeout 30 Hyprland --verify-config -c "$SANDBOX/verify/wipe-$seconds.lua"
        assert_contains "Hyprland accepts the theme at $seconds s a turn" "$OUTPUT" "config ok"
    done
else
    echo "  skip: Hyprland not installed; --verify-config not run" >&2
fi

# --- Theme.qml falls back to the haseen palette -----------------------------
qml="$HASEEN_PATH/shell/Haseen/Theme.qml"
while IFS=$'\t' read -r key value; do
    if [[ $value =~ ^[0-9]+$ ]]; then
        assert_contains "Theme.qml fallback $key = haseen's $value" "$(cat "$qml")" "            $key: $value"
    else
        assert_contains "Theme.qml fallback $key = haseen's $value" "$(cat "$qml")" "            $key: \"$value\""
    fi
done < <(jq -r 'to_entries[] | select(.value | type != "object") | "\(.key)\t\(.value)"' "$CUR/theme/shell.json")

# --- the old name is an alias -------------------------------------------------
haseen_sandbox theme-haseen-alias
capture haseen theme set Greek-Noir-Akane
assert_status "the old name sets the theme" 0 "$STATUS"
assert_contains "with a one-line notice" "$OUTPUT" "theme 'greek-noir-akane' is now called 'haseen'"
assert_eq "theme.name is the new name" "haseen" "$(cat "$CUR/theme.name")"
capture haseen theme set greek-noir-akane --dry-run
assert_contains "dry run plans the new name" "$OUTPUT" "DRYRUN: write $CUR/theme.name: haseen"
printf 'greek-noir-akane\n' >"$CUR/theme.name"
assert_eq "an old theme.name reads as haseen (stdout)" "haseen" "$(haseen theme current 2>/dev/null)"
capture haseen theme current
assert_contains "and says so" "$OUTPUT" "is now called 'haseen'"

# A user theme of the old name is the user's own: no alias.
haseen_sandbox theme-haseen-user-old
mkdir -p "$HOME/.config/haseen/themes/greek-noir-akane"
cp "$theme/colors.toml" "$HOME/.config/haseen/themes/greek-noir-akane/"
capture haseen theme set greek-noir-akane
assert_not_contains "a user theme of the old name is not aliased" "$OUTPUT" "is now called"
assert_eq "it is set under its own name" "greek-noir-akane" "$(cat "$CUR/theme.name")"

# --- backgrounds under the old folder are still found ------------------------
haseen_sandbox theme-haseen-bg
mkdir -p "$BGS/greek-noir-akane"
printf 'jpg' >"$BGS/greek-noir-akane/1-akane.jpg"
haseen theme set haseen >/dev/null 2>&1
assert_eq "haseen links an image from backgrounds/greek-noir-akane" "$BGS/greek-noir-akane/1-akane.jpg" "$(readlink "$CUR/background")"
mkdir -p "$BGS/haseen"
printf 'png' >"$BGS/haseen/a.png"
assert_eq "backgrounds/haseen first, then the old folder" \
    "$BGS/haseen/a.png"$'\n'"$BGS/greek-noir-akane/1-akane.jpg" "$(haseen theme bg list 2>/dev/null)"

# --- the migration --------------------------------------------------------------
haseen_sandbox theme-haseen-migrate
old_user greek-noir-akane
capture haseen migrate --pending
assert_contains "the rename is a pending migration" "$OUTPUT" "$MIGRATION"
capture haseen migrate
assert_status "migrate" 0 "$STATUS"
assert_eq "theme.name renamed" "haseen" "$(cat "$CUR/theme.name")"
assert_eq "background folder moved" "1-akane.jpg 2-akane.jpg" "$(ls "$BGS/haseen" | tr '\n' ' ' | sed 's/ $//')"
assert_eq "old folder gone" "no" "$([[ -e $BGS/greek-noir-akane ]] && echo yes || echo no)"
assert_eq "the same image still shows" "$BGS/haseen/1-akane.jpg" "$(readlink "$CUR/background")"
assert_contains "recorded as applied" "$(cat "$LEDGER/$MIGRATION")" "applied"
capture haseen migrate
assert_contains "a second run has nothing pending" "$OUTPUT" "no pending migrations"
capture env HASEEN_MIGRATION="$MIGRATION" bash -Eeuo pipefail "$HASEEN_PATH/migrations/$MIGRATION"
assert_status "re-running the script itself" 0 "$STATUS"
assert_eq "re-run: theme.name" "haseen" "$(cat "$CUR/theme.name")"
assert_eq "re-run: link" "$BGS/haseen/1-akane.jpg" "$(readlink "$CUR/background")"
assert_eq "re-run: folder" "1-akane.jpg 2-akane.jpg" "$(ls "$BGS/haseen" | tr '\n' ' ' | sed 's/ $//')"

# Any other current theme: nothing moves.
haseen_sandbox theme-haseen-migrate-other
old_user gruvbox
capture haseen migrate
assert_status "migrate on gruvbox" 0 "$STATUS"
assert_eq "theme.name kept" "gruvbox" "$(cat "$CUR/theme.name")"
assert_eq "old folder kept" "yes" "$([[ -d $BGS/greek-noir-akane && ! -e $BGS/haseen ]] && echo yes || echo no)"
assert_eq "link kept" "$BGS/greek-noir-akane/1-akane.jpg" "$(readlink "$CUR/background")"

# backgrounds/haseen already there: it is not overwritten, the old folder stays.
haseen_sandbox theme-haseen-migrate-both
old_user greek-noir-akane
mkdir -p "$BGS/haseen"
printf 'png' >"$BGS/haseen/mine.png"
capture haseen migrate
assert_status "migrate with both folders" 0 "$STATUS"
assert_eq "theme.name renamed" "haseen" "$(cat "$CUR/theme.name")"
assert_eq "backgrounds/haseen untouched" "mine.png" "$(ls "$BGS/haseen")"
assert_eq "old folder and link kept" "$BGS/greek-noir-akane/1-akane.jpg" "$(readlink "$CUR/background")"

# --- install.sh: seal only in a fresh HOME ------------------------------------
haseen_sandbox theme-haseen-install-fresh
capture "$REPO/install.sh" --dry-run </dev/null
assert_status "fresh install dry run" 0 "$STATUS"
assert_contains "a fresh HOME plans the default theme" "$OUTPUT" "DRYRUN: write $CUR/theme.name: haseen"
assert_contains "a fresh HOME seals the migration" "$OUTPUT" "DRYRUN: record migrations $MIGRATION (sealed)"
# Only the migrations marked `# haseen:seal run` run there: they repair the
# machine, which a HOME new to haseen says nothing about (plan 186).
assert_eq "a fresh HOME runs only the system repairs" \
    "1792605416-seal-omarchy-migrations.sh 1792605417-polkit-faillock.sh 1796155431-omarchy46-boot-guard.sh" \
    "$(sed -n 's/^DRYRUN: run migration //p' <<<"$OUTPUT" | xargs)"

haseen_sandbox theme-haseen-install-theme
old_user greek-noir-akane
capture "$REPO/install.sh" --dry-run </dev/null
assert_status "upgrade dry run (theme.name, no ledger)" 0 "$STATUS"
assert_contains "an existing theme.name runs the migration" "$OUTPUT" "DRYRUN: run migration $MIGRATION"
assert_not_contains "and seals nothing" "$OUTPUT" "(sealed)"

haseen_sandbox theme-haseen-install-shell
mkdir -p "$HOME/.config/haseen"
printf '{}\n' >"$HOME/.config/haseen/shell.json"
capture "$REPO/install.sh" --dry-run </dev/null
assert_contains "an existing shell.json runs the migration" "$OUTPUT" "DRYRUN: run migration $MIGRATION"

# --- Greek Noir's backgrounds (plan 273) --------------------------------------
# haseen ships no images; `theme fetch` takes Greek Noir's three backgrounds
# from HANCORE's repository at a pinned commit, never the akane images or
# Omarchy's logo. The migration starts that fetch only for a user on haseen
# with no background at all.
GN_PIN=50152bb8392fae480950e2dae33b10c91035dc56
GN_MIGRATION=1797012979-haseen-theme-backgrounds.sh
haseen_sandbox theme-haseen-fetch
CACHE="$HOME/.cache/haseen/themes"
upstream="$HASEEN_PATH/layers/theme/upstream-assets.txt"
assert_contains "the pin is Greek Noir's" "$(cat "$HASEEN_PATH/layers/theme/theme-lib.sh")" \
    "[haseen]=\"HANCORE-linux/omarchy-greek-noir-theme $GN_PIN\""
assert_contains "the manifest records the same pin" "$(head -6 "$upstream")" "$GN_PIN"
assert_eq "three backgrounds hashed, no logo, no akane" \
    "haseen/backgrounds/BG1.png haseen/backgrounds/BG2.jpg haseen/backgrounds/BG3.png" \
    "$(awk '!/^#/ && NF == 3 { print $3 }' "$upstream" | tr '\n' ' ' | sed 's/ $//')"
assert_eq "BG1's hash at the pin" "52e7fa1c4b066c907a49d7b8c1e913a1d43d770c981b1e066450f2689272846a 1565673" \
    "$(awk '$3 == "haseen/backgrounds/BG1.png" { print $1, $2 }' "$upstream")"
capture haseen theme fetch haseen --dry-run
assert_status "fetch haseen --dry-run" 0 "$STATUS"
assert_contains "Greek Noir's backgrounds come from HANCORE at the pin" "$OUTPUT" \
    "DRYRUN: fetch https://raw.githubusercontent.com/HANCORE-linux/omarchy-greek-noir-theme/$GN_PIN/backgrounds/BG1.png -> $CACHE/haseen/backgrounds/BG1.png (1565673 bytes"
assert_eq "three images planned" "3" "$(grep -c '^DRYRUN: fetch' <<<"$OUTPUT")"
assert_dry_pure "fetch haseen" "$OUTPUT"
capture haseen theme fetch --all --dry-run
assert_contains "--all includes haseen" "$OUTPUT" "/$GN_PIN/backgrounds/BG3.png -> $CACHE/haseen/backgrounds/BG3.png"
assert_contains "--all still includes Omarchy's themes" "$OUTPUT" "/omacom/omarchy/"

# run_gn_migration — the migration with fetching on, as a dry run.
run_gn_migration() {
    capture env -u HASEEN_THEME_FETCH DRY_RUN=true HASEEN_MIGRATION="$GN_MIGRATION" \
        bash -Eeuo pipefail "$HASEEN_PATH/migrations/$GN_MIGRATION"
}
haseen theme set haseen >/dev/null 2>&1
run_gn_migration
assert_status "migration on haseen, no background" 0 "$STATUS"
assert_contains "it starts the fetch" "$OUTPUT" "DRYRUN: haseen-theme-fetch --quiet haseen (detached)"
mkdir -p "$BGS/haseen"
printf 'jpg' >"$BGS/haseen/mine.jpg"
run_gn_migration
assert_status "migration with the user's own image" 0 "$STATUS"
assert_eq "no download the user did not ask for" "" "$OUTPUT"
rm -rf "$BGS/haseen"
haseen theme set gruvbox >/dev/null 2>&1
run_gn_migration
assert_status "migration on another theme" 0 "$STATUS"
assert_eq "another theme is left alone" "" "$OUTPUT"
