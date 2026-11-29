#!/usr/bin/env bash
# tools/lint.sh — the static gate. Run before every commit, with
# tests/run.sh --affected (plan 100).
#   bash -n + shellcheck --severity=warning -x  over every shell file: install.sh,
#                                               tests/*.sh and every script under
#                                               bin/, share/haseen/ and tools/
#   luac -p                                     over every Lua file (Hyprland)
#   qmllint (if present)                        over the Quickshell shell
#   jq empty                                    over every JSON file
#   tools/i18n.py check                         interface catalogs fresh and
#                                               complete, no bare English
#                                               (plan 109; also tests/test-i18n.sh)
#   tools/fonts.py check                        one font family and one type
#                                               scale in the shell (plan 141;
#                                               also tests/test-shell.sh)
#   tools/affected-tests.sh --check             every file covered by a test,
#                                               global or exempt (plan 100)
# SHELLCHECK / QMLLINT env vars override the binaries (CI pins versions).
set -Eeuo pipefail
cd "$(dirname "$0")/.."

SHELLCHECK=${SHELLCHECK:-shellcheck}
QMLLINT=${QMLLINT:-$(command -v qmllint || echo /usr/lib/qt6/bin/qmllint)}
fail=0

# Picked by content, not by name or place: a shell shebang or a shellcheck
# directive on the first line, or a .sh name. The system-sleep hook, which runs
# as root on every resume, a libexec helper and the DMS IPC translator have
# neither a .sh name nor a bin/ directory (plan 201). Symbolic links (the
# omarchy-* names of share/haseen/omarchy/dispatch) are linted as their target.
mapfile -t sh_files < <(
    {
        printf '%s\0' install.sh tests/*.sh
        find bin share/haseen tools -type f -print0
    } | sort -zu | LC_ALL=C xargs -0 awk '
        FNR == 1 {
            if ($0 ~ /^#!.*(ba)?sh|shellcheck shell=/ || FILENAME ~ /[.]sh$/) print FILENAME
            nextfile
        }'
)

for f in "${sh_files[@]}"; do
    bash -n "$f" || { echo "bash -n: $f" >&2; fail=1; }
done
"$SHELLCHECK" --severity=warning -x "${sh_files[@]}" || fail=1
echo "shell: ${#sh_files[@]} files"

mapfile -t lua_files < <(find share/haseen -name '*.lua' 2>/dev/null)
for f in "${lua_files[@]}"; do
    luac -p "$f" || fail=1
done
echo "lua: ${#lua_files[@]} files"

mapfile -t json_files < <(find share/haseen tests/fixtures -name '*.json' 2>/dev/null)
for f in "${json_files[@]}"; do
    jq empty "$f" 2>/dev/null || { echo "json: $f" >&2; fail=1; }
done
echo "json: ${#json_files[@]} files"

# share/haseen/VERSION is data no test depends on (tools/affected-tests.sh
# NOWIDEN, plan 135), so its format is checked here rather than by a test that
# would have to run for every bump: three numbers, an optional suffix.
version="$(cat share/haseen/VERSION 2>/dev/null || true)"
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]] ||
    { echo "version: share/haseen/VERSION is not x.y.z[-suffix]: '${version}'" >&2; fail=1; }

# The interface language's catalogs (plan 109): the English one regenerated
# from the code, every other language complete with the same placeholders,
# no bare English in a QML text property. tests/test-i18n.sh runs it too;
# here it fails before any test runs.
python3 tools/i18n.py check || fail=1

# One family and one type scale (plan 141): every built-in text element
# takes its family and pixel size from Theme's tokens.
python3 tools/fonts.py check >/dev/null || fail=1

if [[ -x $QMLLINT && -d share/haseen/shell ]]; then
    mapfile -t qml_files < <(find share/haseen/shell -name '*.qml')
    if ((${#qml_files[@]} > 0)); then
        # Quickshell types are not visible to qmllint without a generated
        # module index; syntax errors still fail, unresolved imports do not.
        out="$("$QMLLINT" --import warning --unqualified disable --missing-property disable \
            --unresolved-type disable "${qml_files[@]}" 2>&1)" || true
        # qmllint starts each finding with its severity and quotes the source
        # line under it, so match the prefix: a quoted line such as
        # `property color onError: …` (Compat/Dms/Common/Theme.qml) is not one.
        if grep -q '^Error: ' <<<"$out"; then
            grep -A2 '^Error: ' <<<"$out" >&2
            fail=1
        fi
        echo "qml: ${#qml_files[@]} files"
    fi
fi

# The daemon and the palette (core/sidecar/, core/palette/, Rust, plan 167)
# are formatted where cargo runs; clippy needs a build, so it runs in their
# tests (tests/test-sidecar.sh, tests/test-wallpaper.sh). wootingd is
# vendored unchanged and is neither formatted nor linted here.
if command -v cargo >/dev/null && cargo fmt --version >/dev/null 2>&1; then
    for crate in core/sidecar core/palette; do
        cargo fmt --check --manifest-path "$crate/Cargo.toml" >&2 || fail=1
    done
    echo "rust: $(find core/sidecar core/palette -name '*.rs' | wc -l) files"
fi

# Every file is claimed by a test's `# haseen:covers` glob, or is global or
# exempt, and every glob still matches a file: otherwise a pull request could
# skip a test it breaks, or run everything for a file nobody claimed (plan 100).
tools/affected-tests.sh --check || fail=1

((fail == 0)) && echo "lint OK"
exit "$fail"
