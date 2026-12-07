# shellcheck shell=bash
# haseen:covers share/haseen/shell/plugins/haseen.*/** share/haseen/shell/Haseen/**
# haseen:covers share/haseen/shell/*.qml share/haseen/shell/*.js docs/architecture.md
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Native code never imports the compat modules (architecture 5.1, plan 224).
# qs.Commons and qs.Ui are Omarchy's, qs.Common, qs.Services, qs.Widgets and
# qs.Modules DMS's: symlinks at the shell root for adapted plugins only. A
# native plugin (plugins/haseen.*), qs.Haseen or a shell-root file that
# imports one takes a foreign type or singleton (I18n, Style) in place of
# haseen's own, depending on import order.

SHELL_DIR="$HASEEN_PATH/shell"
FOREIGN='^[[:space:]]*\.?import[[:space:]]+qs\.(Commons|Ui|Common|Services|Widgets|Modules)([.[:space:]]|$)'

# Known breaches, each with the plan that removes it. None is left: plan 222
# (#180) removed the weather panel's and plan 223 the launcher's (it took
# BorderSurface and Border from qs.Commons and qs.Ui). A file listed here is
# let through, and the test fails once a listed file is clean, so an entry
# cannot outlive its breach.
ALLOWED=()

# native_breaches ROOT: one "relative/path:line:text" per foreign import in
# ROOT's native QML and JS.
native_breaches() {
    local root=$1
    (
        cd "$root" || exit 1
        shopt -s nullglob
        local -a native=(plugins/haseen.* Haseen ./*.qml ./*.js)
        ((${#native[@]})) || exit 0
        grep -rnE --include='*.qml' --include='*.js' "$FOREIGN" "${native[@]}" | sed 's|^\./||'
    ) || true
}

breaches="$(native_breaches "$SHELL_DIR")"
# An empty list lets nothing through: `printf` of no paths would print a
# bare ":" pattern, which every breach line matches.
if ((${#ALLOWED[@]})); then
    unlisted="$(grep -vF -f <(printf '%s:\n' "${ALLOWED[@]}") <<<"$breaches" || true)"
else
    unlisted="$breaches"
fi
assert_eq "no native file imports a compat module" "" "${unlisted//$'\n'/ | }"
for f in "${ALLOWED[@]}"; do
    assert_contains "allow-listed $f still breaches (drop it from ALLOWED once clean)" "$breaches" "$f:"
done

# The scanner itself: a breach planted in each place native code lives is
# found, in QML and in a JS .import, and compat code is not native.
sandbox native-imports
fake="$SANDBOX/shell"
mkdir -p "$fake/plugins/haseen.fixture" "$fake/plugins/vendor.fixture" "$fake/Haseen" "$fake/Compat/Omarchy/Ui"
printf 'import QtQuick\nimport qs.Commons as Commons\nItem {}\n' >"$fake/plugins/haseen.fixture/Panel.qml"
printf '.pragma library\n.import qs.Services as Dms\n' >"$fake/plugins/haseen.fixture/Model.js"
printf 'import QtQuick\nimport qs.Ui\nItem {}\n' >"$fake/plugins/vendor.fixture/Widget.qml"
printf 'import QtQuick\nimport qs.Widgets.Sub\nQtObject {}\n' >"$fake/Haseen/Thing.qml"
printf 'import QtQuick\nimport qs.Haseen.Widgets\nimport qs.Common\nItem {}\n' >"$fake/shell.qml"
printf 'import QtQuick\nimport qs.Commons\nItem {}\n' >"$fake/Compat/Omarchy/Ui/Thing.qml"
printf 'import QtQuick\nimport qs.Haseen\nimport qs.Haseen.Widgets\nimport qs.Commonsense\nItem {}\n' >"$fake/plugins/haseen.fixture/Clean.qml"
found="$(native_breaches "$fake" | cut -d: -f1,2 | sort | tr '\n' ' ')"
assert_eq "the scanner finds a breach in a plugin, a JS .import, qs.Haseen and the shell root, and only there" \
    "Haseen/Thing.qml:2 plugins/haseen.fixture/Model.js:2 plugins/haseen.fixture/Panel.qml:2 shell.qml:3 " "$found"
