# shellcheck shell=bash
# haseen:covers bin/haseen-archive-{create,extract}
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# `haseen archive create|extract` (plan 258), with the real bsdtar (libarchive
# is a pacman dependency, so every Arch host has it) on files in the sandbox:
# round trips, a crafted archive that tries to leave its folder, destinations
# that already exist, a missing 7z or unrar, and dry-run purity.
sandbox archive
root="$SANDBOX/root"
mkdir -p "$root/var/lib/pacman/local"
export HASEEN_SYSROOT="$root"

if ! command -v bsdtar >/dev/null 2>&1 || ! command -v file >/dev/null 2>&1; then
    echo "  skip: bsdtar or file is not installed, haseen archive not exercised" >&2
    return 0
fi

W="$SANDBOX/work"
mkdir -p "$W/src/sub" "$W/out"
echo alpha >"$W/src/a"
echo beta >"$W/src/sub/b"

# --- create, then extract: tar.zst --------------------------------------------
capture haseen archive create "$W/out/b.tar.zst" "$W/src" --dry-run
assert_status "create dry-run succeeds" 0 "$STATUS"
assert_dry_pure "create" "$OUTPUT"
assert_contains "create: zstd tar, each source under its own name" "$OUTPUT" "DRYRUN: bsdtar -c -H --zstd -f $W/out/b.tar.zst -C $W src"
assert_eq "create dry-run writes nothing" "no" "$([[ -e $W/out/b.tar.zst ]] && echo yes || echo no)"

capture haseen archive create "$W/out/b.tar.zst" "$W/src"
assert_status "create tar.zst" 0 "$STATUS"
assert_eq "it is zstd" "application/zstd" "$(file -b --mime-type "$W/out/b.tar.zst")"
assert_eq "stored without the folders above" "src/" "$(bsdtar -tf "$W/out/b.tar.zst" | head -n1)"

capture haseen archive create "$W/out/b.tar.zst" "$W/src/a"
assert_status "an existing archive is refused" 1 "$STATUS"
assert_contains "it says why" "$OUTPUT" "never writes an archive over a file"
assert_eq "the first archive is intact" "src/" "$(bsdtar -tf "$W/out/b.tar.zst" | head -n1)"

# Two inputs with one name would be stored as one entry name twice.
mkdir -p "$W/twin1" "$W/twin2"
echo one >"$W/twin1/x"
echo two >"$W/twin2/x"
capture haseen archive create "$W/out/twins.tar" "$W/twin1/x" "$W/twin2/x"
assert_status "two inputs with one name are refused" 1 "$STATUS"
assert_contains "it names the clash" "$OUTPUT" "two inputs would both be stored as 'x'"
assert_eq "nothing is written" "no" "$([[ -e $W/out/twins.tar ]] && echo yes || echo no)"
capture haseen archive create "$W/out/twins.tar" "$W/twin1/x" "$W/twin1/./x"
assert_status "the same file twice, spelled with ./, is a clash too" 1 "$STATUS"

# The archive's name is a link: dangling, or to a file. Neither is written
# through.
ln -s newtarget.tar "$W/out/dangling.tar"
capture haseen archive create "$W/out/dangling.tar" "$W/src"
assert_status "a dangling link as the name is refused" 1 "$STATUS"
assert_contains "as an existing file" "$OUTPUT" "never writes an archive over a file"
assert_eq "nothing is created where it points" "no" "$([[ -e $W/out/newtarget.tar ]] && echo yes || echo no)"
echo keep >"$W/out/target.tar"
ln -s target.tar "$W/out/link.tar"
capture haseen archive create "$W/out/link.tar" "$W/src"
assert_status "a link to a file as the name is refused" 1 "$STATUS"
assert_eq "the file it points to is untouched" "keep" "$(cat "$W/out/target.tar")"

# A link given as input is followed: its target is stored under its name.
ln -s src "$W/srclink"
capture haseen archive create "$W/out/followed.tar" "$W/srclink"
assert_status "a link as input" 0 "$STATUS"
assert_contains "the folder it points to is stored under the link's name" "$(bsdtar -tf "$W/out/followed.tar")" "srclink/sub/b"

capture haseen archive create "$W/out/b.rar" "$W/src"
assert_status "an unknown format is refused" 1 "$STATUS"
assert_contains "the formats are named" "$OUTPUT" "use .tar.zst, .tar.gz"

capture haseen archive extract "$W/out/b.tar.zst" --dry-run
assert_status "extract dry-run succeeds" 0 "$STATUS"
assert_dry_pure "extract" "$OUTPUT"
assert_contains "extract: a new folder beside it" "$OUTPUT" "DRYRUN: mkdir -- $W/out/b"
assert_contains "extract: bsdtar keeps existing files" "$OUTPUT" "DRYRUN: bsdtar -x -k --no-same-owner -f $W/out/b.tar.zst -C $W/out/b"
assert_eq "extract dry-run writes nothing" "no" "$([[ -e $W/out/b ]] && echo yes || echo no)"

capture haseen archive extract "$W/out/b.tar.zst"
assert_status "extract tar.zst" 0 "$STATUS"
assert_eq "round trip: a" "alpha" "$(cat "$W/out/b/src/a")"
assert_eq "round trip: sub/b" "beta" "$(cat "$W/out/b/src/sub/b")"

echo mine >"$W/out/b/src/a"
capture haseen archive extract "$W/out/b.tar.zst"
assert_status "extract again" 0 "$STATUS"
assert_eq "an existing folder is not reused" "alpha" "$(cat "$W/out/b (2)/src/a")"
assert_eq "what was there is untouched" "mine" "$(cat "$W/out/b/src/a")"

# --- zip, 7z and tar.gz, written and read by bsdtar ------------------------------
for ext in zip 7z tar.gz; do
    capture haseen archive create "$W/out/c.$ext" "$W/src"
    assert_status "create $ext" 0 "$STATUS"
    capture haseen archive extract "$W/out/c.$ext"
    assert_status "extract $ext" 0 "$STATUS"
    assert_eq "round trip $ext" "beta" "$(cat "$W/out/c/src/sub/b" 2>/dev/null)"
    rm -rf "$W/out/c"
done
assert_eq "zip is a zip" "application/zip" "$(file -b --mime-type "$W/out/c.zip")"
assert_eq "7z is a 7z" "application/x-7z-compressed" "$(file -b --mime-type "$W/out/c.7z")"

# Two archives with one stem: the dry run previews both names the real run
# would make.
capture haseen archive extract "$W/out/c.zip" "$W/out/c.tar.gz" --dry-run
assert_contains "dry run: the first gets c/" "$OUTPUT" "DRYRUN: mkdir -- $W/out/c"$'\n'
assert_contains "dry run: the second gets c (2)/" "$OUTPUT" "DRYRUN: mkdir -- $W/out/c (2)"

# The type comes from the content: a zip named .tar.gz is still unpacked.
cp "$W/out/c.zip" "$W/out/misnamed.tar.gz"
capture haseen archive extract "$W/out/misnamed.tar.gz"
assert_status "a misnamed zip" 0 "$STATUS"
assert_eq "unpacked as the zip it is" "alpha" "$(cat "$W/out/misnamed/src/a" 2>/dev/null)"

# --- -C DIR keeps what DIR has -----------------------------------------------------
mkdir -p "$W/into/src"
echo mine >"$W/into/src/a"
capture haseen archive extract "$W/out/c.zip" -C "$W/into"
assert_status "extract -C" 0 "$STATUS"
assert_eq "-C: an existing file is kept" "mine" "$(cat "$W/into/src/a")"
assert_eq "-C: the rest is added" "beta" "$(cat "$W/into/src/sub/b")"
assert_contains "-C: the kept file is counted" "$OUTPUT" "1 existing file(s) in $W/into kept, not overwritten"

# --- a single compressed file ------------------------------------------------------
mkdir -p "$W/single"
printf 'one line\n' | gzip -c >"$W/single/note.txt.gz"
capture haseen archive extract "$W/single/note.txt.gz"
assert_status "a lone .gz" 0 "$STATUS"
assert_eq "it becomes note.txt" "one line" "$(cat "$W/single/note.txt")"
capture haseen archive extract "$W/single/note.txt.gz"
assert_eq "a second run does not overwrite it" "one line" "$(cat "$W/single/note.txt (2)")"
if command -v zstd >/dev/null 2>&1; then
    printf 'zst line\n' | zstd -q -c >"$W/single/z.txt.zst"
    capture haseen archive extract "$W/single/z.txt.zst"
    assert_eq "a lone .zst" "zst line" "$(cat "$W/single/z.txt" 2>/dev/null)"
fi

echo "just text" >"$W/plain.txt"
capture haseen archive extract "$W/plain.txt"
assert_status "plain text is not an archive" 1 "$STATUS"
assert_contains "it says what it is" "$OUTPUT" "it is text/plain"

# --- entries that try to leave the destination ---------------------------------------
mkdir -p "$W/evil" "$SANDBOX/outside"
python3 -I - "$W/evil" "$SANDBOX" <<'EOF'
import io, sys, tarfile, zipfile
out, sandbox = sys.argv[1], sys.argv[2]
def add(t, name, data=b"evil\n"):
    ti = tarfile.TarInfo(name)
    ti.size = len(data)
    t.addfile(ti, io.BytesIO(data))
with tarfile.open(out + "/evil.tar", "w") as t:
    add(t, "ok.txt")
    add(t, "../escaped")
    add(t, "sub/../../escaped2")
    add(t, sandbox + "/abs-escaped")
    ln = tarfile.TarInfo("link")
    ln.type = tarfile.SYMTYPE
    ln.linkname = sandbox + "/outside"
    t.addfile(ln)
    add(t, "link/through-link")
with zipfile.ZipFile(out + "/evil.zip", "w") as z:
    z.writestr("ok.txt", "ok")
    z.writestr("../zip-escaped", "evil")
    z.writestr(sandbox + "/zip-abs-escaped", "evil")
EOF
for a in evil.tar evil.zip; do
    capture haseen archive extract "$W/evil/$a"
    assert_status "$a: reported as incomplete" 1 "$STATUS"
    assert_contains "$a: says what happened" "$OUTPUT" "could not unpack all of"
    assert_eq "$a: the safe entry is there" "yes" "$([[ -e $W/evil/evil/ok.txt ]] && echo yes || echo no)"
    rm -rf "$W/evil/evil"
done
escaped="$(find "$W" "$SANDBOX/outside" -maxdepth 1 \( -name 'escaped*' -o -name 'zip-escaped' -o -name through-link \) -print)"
assert_eq "nothing landed next to the archive or through the link" "" "$escaped"
assert_eq "no absolute entry was written where it points" "no" \
    "$([[ -e $SANDBOX/abs-escaped || -e $SANDBOX/zip-abs-escaped ]] && echo yes || echo no)"

# --- the real 7z, where this host has it --------------------------------------------
if command -v 7z >/dev/null 2>&1; then
    # bsdtar writes a 7z with the crafted tar's names: `..`, absolute, a link.
    bsdtar -c --format 7zip -f "$W/evil/evil.7z" "@$W/evil/evil.tar" 2>/dev/null
    capture haseen archive extract "$W/evil/evil.7z"
    assert_status "real 7z: climbing names refused" 1 "$STATUS"
    assert_contains "real 7z: names them" "$OUTPUT" "sub/../../escaped2"
    assert_eq "real 7z: no folder left" "no" "$([[ -e $W/evil/evil ]] && echo yes || echo no)"

    # Only a link, then a file through it: names pass, 7z will not write
    # through the link.
    python3 -I - "$W/evil/link.tar" "$SANDBOX/outside" <<'EOF'
import io, sys, tarfile
with tarfile.open(sys.argv[1], "w") as t:
    ln = tarfile.TarInfo("link")
    ln.type = tarfile.SYMTYPE
    ln.linkname = sys.argv[2]
    t.addfile(ln)
    ti = tarfile.TarInfo("link/through-7z")
    ti.size = 5
    t.addfile(ti, io.BytesIO(b"evil\n"))
EOF
    bsdtar -c --format 7zip -f "$W/evil/link.7z" "@$W/evil/link.tar"
    capture haseen archive extract "$W/evil/link.7z"
    assert_eq "real 7z: nothing written through a link" "no" "$([[ -e $SANDBOX/outside/through-7z ]] && echo yes || echo no)"

    # Password-protected, header and contents: refused at once, no prompt.
    mkdir -p "$W/pw"
    (cd "$W" && 7z a -psecret -mhe=on pw/he.7z src >/dev/null && 7z a -psecret pw/data.7z src >/dev/null)
    for f in he data; do
        capture timeout 20 haseen archive extract "$W/pw/$f.7z" </dev/null
        assert_status "real 7z: $f-encrypted refused" 1 "$STATUS"
        assert_contains "real 7z: $f-encrypted says so" "$OUTPUT" "is password-protected; haseen archive does not unpack those"
        assert_eq "real 7z: $f-encrypted leaves no folder" "no" "$([[ -e $W/pw/$f ]] && echo yes || echo no)"
    done
else
    echo "  skip: 7z is not installed, the real 7z checks did not run" >&2
fi

# --- 7z and unrar: missing, then names checked first -------------------------------
# A PATH without them: every other program of this host, linked one by one.
farm="$SANDBOX/farm"
mkdir -p "$farm"
for f in /usr/bin/*; do
    case "${f##*/}" in 7z | 7za | 7zr | 7zz | unrar) continue ;; esac
    ln -s "$f" "$farm/${f##*/}" 2>/dev/null || true
done
saved_path="$PATH"
export PATH="$SANDBOX/stubs:$REPO/bin:$farm"
# Magic bytes only: file calls them 7z and rar, bsdtar cannot read them.
printf '7z\274\257\047\034not really' >"$W/fake.7z"
printf 'Rar!\032\007\001\000not really' >"$W/fake.rar"

# A 7z that bsdtar reads needs no 7z.
capture haseen archive extract "$W/out/c.7z"
assert_status "no 7z: bsdtar unpacks a 7z it reads" 0 "$STATUS"
assert_eq "no 7z: round trip" "beta" "$(cat "$W/out/c/src/sub/b" 2>/dev/null)"
assert_not_contains "no 7z: no install offered" "$OUTPUT" "not installed"

capture haseen archive extract "$W/fake.7z" --dry-run
assert_status "missing 7z, dry-run" 0 "$STATUS"
assert_dry_pure "missing 7z" "$OUTPUT"
assert_contains "names the package" "$OUTPUT" "7z is not installed; it comes with the 7zip package"
assert_contains "offers to install it from the repos" "$OUTPUT" "DRYRUN: sudo pacman -S --needed 7zip"
assert_contains "then 7z unpacks, keeping existing files" "$OUTPUT" "DRYRUN: 7z x -y -aos -bso0 -bsp0 -p -o$W/fake -- $W/fake.7z"

capture haseen archive extract "$W/fake.7z" </dev/null
assert_status "missing 7z, declined" 1 "$STATUS"
assert_contains "it says what to install" "$OUTPUT" "install 7zip and run this again"
assert_not_contains "nothing installed without a yes" "$OUTPUT" "STUB-CALLED"

capture haseen archive extract "$W/fake.7z" --yes </dev/null
assert_contains "--yes installs it through pacman" "$OUTPUT" "STUB-CALLED: sudo pacman -S --needed --noconfirm 7zip"

capture haseen archive extract "$W/fake.rar" --dry-run
assert_dry_pure "missing unrar" "$OUTPUT"
assert_contains "names unrar's package" "$OUTPUT" "unrar is not installed; it comes with the unrar package"
assert_contains "unrar keeps existing files" "$OUTPUT" "DRYRUN: unrar x -o- -p- -idq -- $W/fake.rar $W/fake/"

# A 7z whose names climb out is refused before 7z unpacks anything.
rm -rf "$W/fake" "$W/fake (2)"
# shellcheck disable=SC2016  # the stub's own $1 and $*
stub 7z 'case "$1" in l) printf "Path = ok.txt\nPath = ../escaped\n" ;; *) echo "STUB-CALLED: 7z $*" >&2; exit 97 ;; esac'
capture haseen archive extract "$W/fake.7z"
assert_status "unsafe 7z names" 1 "$STATUS"
assert_contains "refused, naming the entry" "$OUTPUT" "../escaped"
assert_not_contains "7z never ran x" "$OUTPUT" "STUB-CALLED: 7z x"
assert_eq "no folder is left behind" "no" "$([[ -e $W/fake ]] && echo yes || echo no)"

rm -rf "$W/fake"
stub 7z "case \"\$1\" in l) printf 'Path = ok.txt\n' ;; *) printf '%s\n' \"\$*\" >'$SANDBOX/7z.log' ;; esac"
capture haseen archive extract "$W/fake.7z"
assert_status "safe 7z names" 0 "$STATUS"
assert_eq "7z unpacks into the new folder" "x -y -aos -bso0 -bsp0 -p -o$W/fake -- $W/fake.7z" "$(cat "$SANDBOX/7z.log" 2>/dev/null)"

# A stubbed 7z that reports an encrypted header, then encrypted contents.
rm -rf "$W/fake"
# shellcheck disable=SC2016  # the stub's own $1
stub 7z 'case "$1" in l) echo "ERROR: x.7z : Cannot open encrypted archive. Wrong password?" >&2; exit 2 ;; *) echo "STUB-CALLED: 7z $*" >&2; exit 97 ;; esac'
capture haseen archive extract "$W/fake.7z"
assert_contains "stub: an encrypted header is refused" "$OUTPUT" "is password-protected"
assert_not_contains "stub: 7z x never ran" "$OUTPUT" "STUB-CALLED: 7z x"
# shellcheck disable=SC2016  # the stub's own $1
stub 7z 'case "$1" in l) printf "Path = a\nEncrypted = +\n" ;; *) echo "STUB-CALLED: 7z $*" >&2; exit 97 ;; esac'
capture haseen archive extract "$W/fake.7z"
assert_contains "stub: encrypted contents are refused" "$OUTPUT" "is password-protected"
# shellcheck disable=SC2016  # the stub's own $*
stub unrar 'case "$1" in lb) case "$*" in *-p-*) echo "encrypted" >&2; exit 11 ;; esac; sleep 30 ;; *) echo "STUB-CALLED: unrar $*" >&2; exit 97 ;; esac'
capture timeout 20 haseen archive extract "$W/fake.rar"
assert_status "stub: unrar is never asked for a password" 1 "$STATUS"
assert_contains "stub: unrar's failure names the password case" "$OUTPUT" "password-protected archive?"
rm -f "$SANDBOX/stubs/unrar"

# An installed 7z wins even over a 7z that bsdtar reads.
rm -rf "$W/out/c" "$SANDBOX/7z.log"
stub 7z "case \"\$1\" in l) printf 'Path = src/sub/b\n' ;; *) printf '%s\n' \"\$*\" >'$SANDBOX/7z.log' ;; esac"
capture haseen archive extract "$W/out/c.7z"
assert_eq "7z, when there, unpacks every 7z" "x -y -aos -bso0 -bsp0 -p -o$W/out/c -- $W/out/c.7z" "$(cat "$SANDBOX/7z.log" 2>/dev/null)"
export PATH="$saved_path"

# --- the group ----------------------------------------------------------------------
capture haseen archive
assert_contains "haseen archive lists create" "$OUTPUT" "haseen archive create"
assert_contains "haseen archive lists extract" "$OUTPUT" "haseen archive extract"
