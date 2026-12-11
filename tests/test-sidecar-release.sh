# shellcheck shell=bash
# haseen:covers tools/release-sidecar.sh
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Plan 127: tools/release-sidecar.sh is what the installer's fetch points at,
# so its tag, architectures and asset names have to stay the ones
# tools/build-sidecar.sh asks for. A stub `cargo` writes the helper its
# manifest names (core/sidecar or core/palette), printing the version it was
# built with, where cargo would put it for each musl target (plan 167); a
# stub `gh` records the calls and answers view/create, and neither a
# toolchain nor the network is touched.
sandbox sidecar-release
export SANDBOX
stub git 'exec /usr/bin/git "$@"'
stub cargo 'target="" crate=""
while [ $# -gt 0 ]; do
    case $1 in
    --target)
        shift
        target=$1
        ;;
    --manifest-path)
        shift
        crate=$(basename "$(dirname "$1")")
        ;;
    esac
    shift
done
[ -n "$target" ] && [ -n "$crate" ] || exit 1
printf "%s %s\n" "$target" "$crate" >>"$SANDBOX/cargo.log"
mkdir -p "$CARGO_TARGET_DIR/$target/release"
printf "#!/bin/sh\necho %s\n" "${FAKE_VERSION:-$HASEEN_VERSION}" >"$CARGO_TARGET_DIR/$target/release/haseen-$crate"
chmod +x "$CARGO_TARGET_DIR/$target/release/haseen-$crate"
if [ "$crate" = console ]; then
    cp "$CARGO_TARGET_DIR/$target/release/haseen-console" "$CARGO_TARGET_DIR/$target/release/haseen-console-helper"
fi'
# The arm64 daemon is tried under qemu; the stub runs the fake directly.
stub qemu-aarch64-static 'exec "$@"'
stub gh 'printf "%s\n" "$*" >>"$SANDBOX/gh.log"
case "$*" in
*"--json url"*)
    echo "https://example.invalid/sidecar"
    exit 0
    ;;
"release view "*)
    [[ -e $SANDBOX/release-exists ]] && exit 0 || exit 1
    ;;
esac
exit 0'
RELEASE="$REPO/tools/release-sidecar.sh"
VERSION="$(cat "$REPO/share/haseen/VERSION")"
TAG="sidecar-v$VERSION"
HEAD_SHA="$(/usr/bin/git -C "$REPO" rev-parse HEAD)"
LOG="$SANDBOX/gh.log"
: >"$LOG"

# --- the release is created at the given commit, then replaced -------------
capture "$RELEASE"
assert_status "publishing succeeds" 0 "$STATUS"
assert_contains "the release is created at HEAD" "$(cat "$LOG")" \
    "release create $TAG --title haseen-sidecar $VERSION --target $HEAD_SHA"
assert_contains "and its URL is reported" "$OUTPUT" "sidecar-v$VERSION updated"
for asset in haseen-sidecar-linux-amd64 haseen-sidecar-linux-arm64 \
    haseen-palette-linux-amd64 haseen-palette-linux-arm64 haseen-palette-LICENSE-GO \
    haseen-console-linux-amd64 haseen-console-helper-linux-amd64 SHA256SUMS; do
    assert_contains "the upload carries $asset" "$(cat "$LOG")" "$asset"
done
assert_contains "assets are replaced, not added" "$(cat "$LOG")" "--clobber"
assert_eq "both helpers are built for both musl targets, the console for amd64 only (plan 275)" \
    "x86_64-unknown-linux-musl sidecar,x86_64-unknown-linux-musl palette,aarch64-unknown-linux-musl sidecar,aarch64-unknown-linux-musl palette,x86_64-unknown-linux-musl console" \
    "$(paste -sd, "$SANDBOX/cargo.log")"
assert_contains "and each one is run before it is published" "$OUTPUT" "haseen-sidecar-linux-arm64 runs ($VERSION)"
assert_contains "the palette too" "$OUTPUT" "haseen-palette-linux-arm64 runs ($VERSION)"
assert_contains "and the console's root helper" "$OUTPUT" "haseen-console-helper-linux-amd64 runs ($VERSION)"
assert_not_contains "which has no arm64 build" "$(cat "$LOG")" "haseen-console-linux-arm64"

# --- an existing release is not created again ------------------------------
: >"$LOG"
touch "$SANDBOX/release-exists"
capture "$RELEASE"
assert_status "an existing release publishes" 0 "$STATUS"
assert_not_contains "without a second create" "$(cat "$LOG")" "release create"
assert_contains "but still uploads" "$(cat "$LOG")" "release upload $TAG"
assert_contains "and rewrites its notes for what it now holds" "$(cat "$LOG")" "release edit $TAG --notes Prebuilt static"

# --- the dry run builds and prints, and calls no gh ------------------------
: >"$LOG"
capture "$RELEASE" --dry-run --target "$HEAD_SHA"
assert_status "the dry run succeeds" 0 "$STATUS"
assert_contains "it names the tag it would create" "$OUTPUT" \
    "DRYRUN: gh release create '$TAG' --title 'haseen-sidecar $VERSION' --target $HEAD_SHA"
assert_contains "and would upload" "$OUTPUT" "DRYRUN: gh release upload '$TAG'"
assert_eq "with no gh call" "0" "$(grep -c . "$LOG" || true)"

# --- a wrong invocation is refused -----------------------------------------
capture "$RELEASE" --nonsense
assert_status "an unknown argument is refused" 2 "$STATUS"
assert_contains "and named" "$OUTPUT" "unknown argument --nonsense"
capture "$RELEASE" --target
assert_status "--target alone is refused" 2 "$STATUS"
assert_contains "with what it needs" "$OUTPUT" "--target needs a ref"

# --- a daemon that does not answer with the version is not published --------
: >"$LOG"
capture env FAKE_VERSION=0.0.0-wrong "$RELEASE"
assert_status "a daemon with the wrong version is refused" 1 "$STATUS"
assert_contains "and says what it said" "$OUTPUT" "-version said '0.0.0-wrong', not $VERSION"
assert_eq "with no upload" "0" "$(grep -c 'release upload' "$LOG" || true)"
