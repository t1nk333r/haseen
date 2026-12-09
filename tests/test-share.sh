# shellcheck shell=bash
# haseen:covers bin/haseen-setup-share share/haseen/lib/flat-toml.sh share/haseen/lib/packages.sh
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# `haseen setup share` (plan 250): the dry-run plan for a CIFS automount, the
# password kept out of argv and output, no second fstab line for a mount or
# source already there (haseen's or not), and remove deleting only its block.
sandbox share
PW='s3cr3t-Pa55word'
UIDGID="uid=$(id -u),gid=$(id -g)"
OPTS="credentials=/etc/samba/credentials/nas,$UIDGID,file_mode=0664,dir_mode=0775,iocharset=utf8,vers=3.1.1,nofail,_netdev,x-systemd.automount,x-systemd.idle-timeout=600,x-systemd.mount-timeout=30"
USER_LINES='UUID=0000-1111 / btrfs rw,noatime 0 0
# a comment of the user
UUID=2222-3333 /boot vfat defaults 0 2'

# systemd-escape -p --suffix=S PATH, for the plain paths the tests use.
stub systemd-escape 'for a; do case $a in --suffix=*) s=${a#--suffix=} ;; -*) ;; *) p=$a ;; esac; done
p=${p#/}; printf "%s.%s\n" "$(printf %s "$p" | tr / -)" "$s"'
# systemctl answers is-active only; anything else is a stubbed state change.
stub systemctl 'case $1 in is-active) echo active; exit 0 ;; esac; echo "STUB-CALLED: systemctl $*" >&2; exit 97'

# sysroot NAME [FSTAB] — a machine with that /etc/fstab and no cifs-utils.
sysroot() {
    local root="$SANDBOX/$1"
    mkdir -p "$root/etc" "$root/var/lib/pacman/local"
    printf '%s\n' "${2:-$USER_LINES}" >"$root/etc/fstab"
    printf '%s\n' "$root"
}

# recorder — sudo that logs its argv to sudo.log and what reaches tee or sh on
# stdin to stdin.log, and runs nothing.
recorder() {
    : >"$SANDBOX/sudo.log"
    : >"$SANDBOX/stdin.log"
    stub sudo "printf '%s\n' \"\$*\" >>'$SANDBOX/sudo.log'; case \"\$1\" in tee | sh) cat >>'$SANDBOX/stdin.log' ;; esac; exit 0"
}

add_flags=(--source //nas.example/share --mount /mnt/share --user alice)
printf '%s\n' "$PW" >"$SANDBOX/pw"
chmod 0600 "$SANDBOX/pw"

# --- dry-run on a machine without the share ------------------------------------
export HASEEN_SYSROOT
HASEEN_SYSROOT="$(sysroot fresh)"
capture haseen setup share add nas "${add_flags[@]}" --dry-run </dev/null
assert_status "dry-run succeeds" 0 "$STATUS"
assert_dry_pure "dry-run" "$OUTPUT"
assert_contains "it installs cifs-utils from the repos" "$OUTPUT" "DRYRUN: sudo pacman -S --needed cifs-utils"
assert_contains "the credentials directory is root-only" "$OUTPUT" "DRYRUN: sudo install -d -m 0700 -o root -g root /etc/samba/credentials"
assert_contains "the credentials file is planned 0600" "$OUTPUT" "DRYRUN: write /etc/samba/credentials/nas (mode 0600):"
assert_contains "the plan names the user" "$OUTPUT" "| username=alice"
assert_contains "the password is hidden in the plan" "$OUTPUT" "| password=<password hidden>"
assert_contains "it appends to fstab" "$OUTPUT" "DRYRUN: append to /etc/fstab:"
assert_contains "the block opens with its marker" "$OUTPUT" "| # haseen:share nas begin"
assert_contains "the line carries the automount options" "$OUTPUT" "| //nas.example/share /mnt/share cifs $OPTS 0 0"
assert_contains "the block closes with its marker" "$OUTPUT" "| # haseen:share nas end"
assert_contains "the mount point is made" "$OUTPUT" "DRYRUN: sudo mkdir -p /mnt/share"
assert_contains "systemd rereads fstab" "$OUTPUT" "DRYRUN: sudo systemctl daemon-reload"
assert_contains "the automount starts" "$OUTPUT" "DRYRUN: sudo systemctl start mnt-share.automount"
assert_contains "without a terminal it warns a real run would refuse" "$OUTPUT" "a real run refuses"
reload_line="$(grep -n 'daemon-reload' <<<"$OUTPUT" | cut -d: -f1)"
start_line="$(grep -n 'systemctl start' <<<"$OUTPUT" | cut -d: -f1)"
append_line="$(grep -n 'append to /etc/fstab' <<<"$OUTPUT" | cut -d: -f1)"
assert_eq "fstab, then daemon-reload, then the automount" "yes" \
    "$( ((append_line < reload_line && reload_line < start_line)) && echo yes || echo no)"
# The block exactly as the plan would append it, for the cases below.
BLOCK="$(sed -n '/DRYRUN: append to \/etc\/fstab:/,/haseen:share nas end/p' <<<"$OUTPUT" | sed -n 's/^    | //p' | sed '/./,$!d')"

capture haseen setup share add nas "${add_flags[@]}" --password-file "$SANDBOX/pw" --dry-run </dev/null
assert_status "dry-run with a password file succeeds" 0 "$STATUS"
assert_not_contains "a dry run never shows the password" "$OUTPUT" "$PW"
assert_not_contains "a password file silences the refusal warning" "$OUTPUT" "a real run refuses"

# --- values from shares.toml; the command line wins ------------------------------
mkdir -p "$XDG_CONFIG_HOME/haseen"
cat >"$XDG_CONFIG_HOME/haseen/shares.toml" <<'EOF'
# shares for this machine
[nas]
source = "//nas.example/share"
mount = '/mnt/share'
username = alice   # a bare word
vers = "3.0"
domain = "WORKGROUP"
options = "noserverino"

[media]
source = "//198.51.100.7/media"
mount = "/mnt/media"
username = "alice"
EOF
capture haseen setup share add nas --dry-run </dev/null
assert_status "add from the file succeeds" 0 "$STATUS"
assert_contains "vers, domain and options come from the file" "$OUTPUT" \
    "| //nas.example/share /mnt/share cifs ${OPTS/vers=3.1.1/vers=3.0,domain=WORKGROUP},noserverino 0 0"
capture haseen setup share add nas --vers 2.1 --mount /mnt/other --dry-run </dev/null
assert_contains "flags override the file" "$OUTPUT" "| //nas.example/share /mnt/other cifs "
assert_contains "flags override the file (vers)" "$OUTPUT" ",vers=2.1,domain=WORKGROUP,"
assert_contains "and the automount follows the mount point" "$OUTPUT" "DRYRUN: sudo systemctl start mnt-other.automount"

# --- refused values -----------------------------------------------------------
capture haseen setup share add bad --source '//nas.example/my share' --mount /mnt/x --user alice --dry-run </dev/null
assert_status "a source with a space is refused" 1 "$STATUS"
capture haseen setup share add bad --source //nas.example/s --mount /mnt/x --user alice --options password=hunter2 --dry-run </dev/null
assert_status "a password in options is refused" 1 "$STATUS"
assert_contains "and says where the password goes" "$OUTPUT" "/etc/samba/credentials/bad"
capture haseen setup share add bad --source //nas.example/s --mount relative/dir --user alice --dry-run </dev/null
assert_status "a relative mount point is refused" 1 "$STATUS"
capture haseen setup share add ../etc --source //nas.example/s --mount /mnt/x --user alice --dry-run </dev/null
assert_status "a name with a slash is refused" 1 "$STATUS"
capture haseen setup share add none --dry-run </dev/null
assert_status "a share with no source anywhere is refused" 1 "$STATUS"
assert_contains "and says how to give one" "$OUTPUT" "--source"

# --- no second line: a foreign line for the mount point or the source -----------
rm "$XDG_CONFIG_HOME/haseen/shares.toml"
HASEEN_SYSROOT="$(sysroot foreign-mount "$USER_LINES
//198.51.100.9/other /mnt/share cifs credentials=/root/c,nofail 0 0")"
recorder
capture haseen setup share add nas "${add_flags[@]}" --password-file "$SANDBOX/pw" --yes </dev/null
assert_status "a foreign line for the mount point refuses the share" 1 "$STATUS"
assert_contains "it names the line" "$OUTPUT" "//198.51.100.9/other /mnt/share cifs"
assert_contains "it says why" "$OUTPUT" "fstab generator"
assert_eq "nothing privileged ran" "" "$(cat "$SANDBOX/sudo.log")"

HASEEN_SYSROOT="$(sysroot foreign-source "$USER_LINES
//nas.example/share /srv/nas/ cifs guest 0 0")"
capture haseen setup share add nas "${add_flags[@]}" --dry-run </dev/null
assert_status "a foreign line for the source refuses the share" 1 "$STATUS"
assert_not_contains "and plans no append" "$OUTPUT" "append to /etc/fstab"

HASEEN_SYSROOT="$(sysroot other-block "$USER_LINES

# haseen:share old begin
//nas.example/share /mnt/old cifs credentials=/etc/samba/credentials/old 0 0
# haseen:share old end")"
capture haseen setup share add nas "${add_flags[@]}" --dry-run </dev/null
assert_status "another haseen share on the same source refuses too" 1 "$STATUS"

# --- ours already there: as it should be, or differing ---------------------------
HASEEN_SYSROOT="$(sysroot same "$USER_LINES

$BLOCK")"
recorder
capture haseen setup share add nas "${add_flags[@]}" --keep-credentials --yes </dev/null
assert_status "a second add succeeds" 0 "$STATUS"
assert_contains "it says the block is already right" "$OUTPUT" "already there as it should be"
log="$(cat "$SANDBOX/sudo.log")"
assert_not_contains "no second line is appended" "$log" "tee -a /etc/fstab"
assert_not_contains "fstab is not rewritten" "$log" "tee /etc/fstab"
assert_not_contains "--keep-credentials writes no credentials" "$log" "tee /etc/samba"
assert_contains "the automount still starts" "$log" "systemctl start mnt-share.automount"

capture haseen setup share add nas "${add_flags[@]}" --vers 3.0 --keep-credentials --dry-run </dev/null
assert_status "a differing block is rewritten" 0 "$STATUS"
assert_dry_pure "the rewrite plan" "$OUTPUT"
assert_contains "fstab is backed up first" "$OUTPUT" "DRYRUN: sudo cp -a /etc/fstab /etc/fstab.haseen-bak-"
assert_contains "fstab is written whole" "$OUTPUT" "DRYRUN: write /etc/fstab (mode 0644):"
assert_contains "with the new vers" "$OUTPUT" ",vers=3.0,"
assert_not_contains "without the old one" "$OUTPUT" ",vers=3.1.1,"
assert_contains "the user's root line is kept" "$OUTPUT" "    | UUID=0000-1111 / btrfs rw,noatime 0 0"
assert_contains "the user's comment is kept" "$OUTPUT" "    | # a comment of the user"
assert_eq "one block, not two" 1 "$(grep -c '| # haseen:share nas begin' <<<"$OUTPUT")"
assert_not_contains "nothing is appended" "$OUTPUT" "append to /etc/fstab"

HASEEN_SYSROOT="$(sysroot unterminated "$USER_LINES
# haseen:share nas begin
//nas.example/share /mnt/share cifs nofail 0 0")"
capture haseen setup share add nas "${add_flags[@]}" --dry-run </dev/null
assert_status "a begin marker without its end stops" 1 "$STATUS"
assert_contains "and says to fix it by hand" "$OUTPUT" "fix the file by hand"

# --- the password: never in argv, never printed ----------------------------------
HASEEN_SYSROOT="$(sysroot real)"
recorder
capture haseen setup share add nas "${add_flags[@]}" --password-file "$SANDBOX/pw" --yes </dev/null
assert_status "a real add succeeds" 0 "$STATUS"
log="$(cat "$SANDBOX/sudo.log")"
assert_not_contains "the password is in no sudo argv" "$log" "$PW"
assert_not_contains "the password is not printed" "$OUTPUT" "$PW"
assert_contains "the password reaches root on stdin" "$(cat "$SANDBOX/stdin.log")" $'username=alice\npassword='"$PW"
assert_contains "the credentials file is written by root" "$log" "tee /etc/samba/credentials/nas"
assert_contains "and made 0600" "$log" "chmod 0600 /etc/samba/credentials/nas"
assert_contains "the fstab block is appended" "$log" "tee -a /etc/fstab"
assert_contains "the appended block has the line" "$(cat "$SANDBOX/stdin.log")" "//nas.example/share /mnt/share cifs $OPTS 0 0"
assert_contains "the automount starts" "$log" "systemctl start mnt-share.automount"
first_root="$(head -n1 "$SANDBOX/sudo.log")"
assert_contains "the package comes first" "$first_root" "pacman -S --needed --noconfirm cifs-utils"

recorder
capture haseen setup share add nas "${add_flags[@]}" --yes </dev/null
assert_status "--yes with no terminal and no password file refuses" 1 "$STATUS"
assert_contains "it says how to give the password" "$OUTPUT" "--password-file"
assert_eq "and nothing privileged ran" "" "$(cat "$SANDBOX/sudo.log")"

: >"$SANDBOX/empty-pw"
capture haseen setup share add nas "${add_flags[@]}" --password-file "$SANDBOX/empty-pw" --yes </dev/null
assert_status "an empty password is refused" 1 "$STATUS"
assert_eq "before anything ran" "" "$(cat "$SANDBOX/sudo.log")"

# --- remove: only our block ------------------------------------------------------
HASEEN_SYSROOT="$(sysroot remove "$USER_LINES

# haseen:share other begin
//198.51.100.7/media /mnt/media cifs credentials=/etc/samba/credentials/other 0 0
# haseen:share other end

$BLOCK
UUID=4444-5555 /data ext4 defaults 0 2")"
capture haseen setup share remove nas --dry-run
assert_status "remove dry-run succeeds" 0 "$STATUS"
assert_dry_pure "remove dry-run" "$OUTPUT"
assert_contains "it stops the automount and the mount" "$OUTPUT" "DRYRUN: sudo systemctl stop mnt-share.automount mnt-share.mount"
assert_contains "it backs fstab up" "$OUTPUT" "DRYRUN: sudo cp -a /etc/fstab /etc/fstab.haseen-bak-"
assert_contains "it writes fstab" "$OUTPUT" "DRYRUN: write /etc/fstab (mode 0644):"
assert_not_contains "our block is gone" "$OUTPUT" "haseen:share nas"
assert_not_contains "our line is gone" "$OUTPUT" "| //nas.example/share"
assert_contains "the other haseen share stays" "$OUTPUT" "| # haseen:share other begin"
assert_contains "the user's line after the block stays" "$OUTPUT" "| UUID=4444-5555 /data ext4 defaults 0 2"
assert_contains "the user's root line stays" "$OUTPUT" "| UUID=0000-1111 / btrfs rw,noatime 0 0"
assert_contains "systemd rereads fstab" "$OUTPUT" "DRYRUN: sudo systemctl daemon-reload"
assert_contains "the credentials stay" "$OUTPUT" "/etc/samba/credentials/nas stays"
assert_not_contains "nothing is deleted without --purge" "$OUTPUT" "rm -f"
written="$(sed -n '/DRYRUN: write \/etc\/fstab/,/DRYRUN: sudo systemctl daemon-reload/p' <<<"$OUTPUT" | sed -n 's/^    | //p')"
assert_eq "the file is the old one minus our block, blank lines kept" \
    "$USER_LINES

# haseen:share other begin
//198.51.100.7/media /mnt/media cifs credentials=/etc/samba/credentials/other 0 0
# haseen:share other end

UUID=4444-5555 /data ext4 defaults 0 2" "$written"

capture haseen setup share remove nas --purge --dry-run
assert_contains "--purge deletes the credentials" "$OUTPUT" "DRYRUN: sudo rm -f /etc/samba/credentials/nas"

HASEEN_SYSROOT="$(sysroot remove-foreign "$USER_LINES
//nas.example/share /mnt/share cifs guest 0 0")"
capture haseen setup share remove nas --dry-run
assert_status "remove with no block of ours succeeds" 0 "$STATUS"
assert_contains "and says so" "$OUTPUT" "no haseen block for nas"
assert_not_contains "a foreign line is never touched" "$OUTPUT" "write /etc/fstab"
assert_not_contains "nor its unit" "$OUTPUT" "systemctl stop"

# --- status ------------------------------------------------------------------
cat >"$XDG_CONFIG_HOME/haseen/shares.toml" <<'EOF'
[nas]
source = "//nas.example/share"
mount = "/mnt/share"
username = "alice"

[media]
source = "//198.51.100.7/media"
mount = "/mnt/media"
username = "alice"
EOF
HASEEN_SYSROOT="$(sysroot status "$USER_LINES

$BLOCK")"
capture haseen setup share
assert_status "status is the default verb" 0 "$STATUS"
assert_dry_pure "status" "$OUTPUT"
assert_contains "it lists the share in fstab" "$OUTPUT" $'nas\n  source:    //nas.example/share\n  mount:     /mnt/share\n  fstab:     haseen\n  automount: active'
assert_contains "and the configured one that is not" "$OUTPUT" $'media\n  source:    //198.51.100.7/media\n  mount:     /mnt/media\n  fstab:     no'
sed -i 's/^username = "alice"$/username = "bob"/' "$XDG_CONFIG_HOME/haseen/shares.toml"
sed -i 's/^mount = "\/mnt\/share"$/mount = "\/mnt\/elsewhere"/' "$XDG_CONFIG_HOME/haseen/shares.toml"
capture haseen setup share status
assert_contains "a config that moved on shows as differing" "$OUTPUT" "differs from the config"

# --- review round 1 (plan 250) -------------------------------------------------
rm -f "$XDG_CONFIG_HOME/haseen/shares.toml"
HASEEN_SYSROOT="$(sysroot places)"
# Mount points: only below /mnt, /media, /run/media, /srv or the home.
for bad in /home /etc /usr/lib/nas /mnt /boot/efi /var/lib/nas /run/user/1000/nas "$HOME"; do
    capture haseen setup share add nas --source //nas.example/share --mount "$bad" --user alice --dry-run </dev/null
    assert_status "mount point $bad is refused" 1 "$STATUS"
done
assert_contains "and the refusal names the places" "$OUTPUT" "below /mnt, /media, /run/media, /srv or your home"
for good in /mnt/share /media/nas /run/media/alice/nas /srv/nas "$HOME/nas"; do
    capture haseen setup share add nas --source //nas.example/share --mount "$good" --user alice --dry-run </dev/null
    assert_status "mount point $good is taken" 0 "$STATUS"
done

# Repeated slashes are the same mount unit to systemd.
capture haseen setup share add nas --source //nas.example//share/ --mount /mnt//share/ --user alice --dry-run </dev/null
assert_contains "the plan writes the squeezed paths" "$OUTPUT" "| //nas.example/share /mnt/share cifs "
HASEEN_SYSROOT="$(sysroot slashes "$USER_LINES
//198.51.100.9/other /mnt//share/ cifs guest 0 0")"
capture haseen setup share add nas "${add_flags[@]}" --dry-run </dev/null
assert_status "an existing /mnt//share/ counts as /mnt/share" 1 "$STATUS"
HASEEN_SYSROOT="$(sysroot slashes2 "$USER_LINES
//198.51.100.9/other /mnt/share cifs guest 0 0")"
capture haseen setup share add nas --source //nas.example/share --mount /mnt//share --user alice --dry-run </dev/null
assert_status "--mount /mnt//share counts as /mnt/share" 1 "$STATUS"
HASEEN_SYSROOT="$(sysroot slashes3 "$USER_LINES
//nas.example//share /srv/x cifs guest 0 0")"
capture haseen setup share add nas "${add_flags[@]}" --dry-run </dev/null
assert_status "an existing //nas.example//share counts as the same source" 1 "$STATUS"

# Backslashes are fstab escapes: refused in every value.
HASEEN_SYSROOT="$(sysroot escapes)"
capture haseen setup share add nas --source '//nas.example/my\040share' --mount /mnt/share --user alice --dry-run </dev/null
assert_status "an escape in the source is refused" 1 "$STATUS"
assert_contains "and says why" "$OUTPUT" "backslash"
capture haseen setup share add nas --source //nas.example/share --mount '/mnt/a\040b' --user alice --dry-run </dev/null
assert_status "an escape in the mount point is refused" 1 "$STATUS"
capture haseen setup share add nas --source //nas.example/share --mount /mnt/share --user 'DOM\alice' --dry-run </dev/null
assert_status "a backslash in the user is refused" 1 "$STATUS"

# Options: case does not matter, and haseen's own flags are not overridden.
for opt in Password=x PASSWORD=x Credentials=/tmp/c UID=0 vers=2.0 Domain=X; do
    capture haseen setup share add nas "${add_flags[@]}" --options "$opt" --dry-run </dev/null
    assert_status "option $opt is refused" 1 "$STATUS"
done
capture haseen setup share add nas "${add_flags[@]}" --options sec=krb5i,noserverino --dry-run </dev/null
assert_status "sec= and other options are taken" 0 "$STATUS"
assert_contains "and land after haseen's" "$OUTPUT" "x-systemd.mount-timeout=30,sec=krb5i,noserverino 0 0"

# A password file others can read is named.
cp "$SANDBOX/pw" "$SANDBOX/pw-open"
chmod 0644 "$SANDBOX/pw-open"
capture haseen setup share add nas "${add_flags[@]}" --password-file "$SANDBOX/pw-open" --dry-run </dev/null
assert_contains "an open password file is warned about" "$OUTPUT" "readable by others (mode 644)"
capture haseen setup share add nas "${add_flags[@]}" --password-file "$SANDBOX/pw" --dry-run </dev/null
assert_not_contains "a 0600 one is not" "$OUTPUT" "readable by others"

# The password stays out of every child's environment, whatever the caller exports.
: >"$SANDBOX/env.log"
: >"$SANDBOX/sudo.log"
stub sudo "printf '%s\n' \"\$*\" >>'$SANDBOX/sudo.log'; env >>'$SANDBOX/env.log'; case \"\$1\" in tee | sh) cat >/dev/null ;; esac; exit 0"
PASSWORD=envleak _haseen_share_pw=inherited capture haseen setup share add nas "${add_flags[@]}" --password-file "$SANDBOX/pw" --yes </dev/null
assert_status "the add runs" 0 "$STATUS"
assert_contains "the environment stub ran" "$(cat "$SANDBOX/env.log")" "PASSWORD=envleak"
assert_not_contains "the password is in no child's environment" "$(cat "$SANDBOX/env.log")" "$PW"
assert_not_contains "nor in any argv" "$(cat "$SANDBOX/sudo.log")" "$PW"

# Two begin markers: add and remove refuse, status says so.
HASEEN_SYSROOT="$(sysroot twice "$USER_LINES
$BLOCK
$BLOCK")"
capture haseen setup share add nas "${add_flags[@]}" --keep-credentials --dry-run </dev/null
assert_status "add refuses a doubled block" 1 "$STATUS"
assert_contains "and names it" "$OUTPUT" '2 "# haseen:share nas begin" lines'
capture haseen setup share remove nas --dry-run
assert_status "remove refuses it too" 1 "$STATUS"
assert_not_contains "and writes nothing" "$OUTPUT" "write /etc/fstab"
capture haseen setup share status
assert_contains "status reports it" "$OUTPUT" "fstab:     broken:"

# Byte for byte: a sudo that applies fstab and credentials writes to the sysroot.
applier() {
    local root="$1"
    : >"$SANDBOX/sudo.log"
    cat >"$SANDBOX/stubs/sudo" <<STUB
#!/bin/sh
printf '%s\n' "\$*" >>'$SANDBOX/sudo.log'
case "\$1" in
tee)
    if [ "\$2" = -a ]; then d='$root'"\$3"; else d='$root'"\$2"; fi
    mkdir -p "\${d%/*}"
    if [ "\$2" = -a ]; then cat >>"\$d"; else cat >"\$d"; fi ;;
sh) for a; do last=\$a; done; cat >>'$root'"\$last" ;;
esac
exit 0
STUB
    chmod +x "$SANDBOX/stubs/sudo"
}
HASEEN_SYSROOT="$(sysroot bytes)"
printf '%s\n\n\n' "$USER_LINES" >"$HASEEN_SYSROOT/etc/fstab"
cp "$HASEEN_SYSROOT/etc/fstab" "$SANDBOX/fstab.orig"
applier "$HASEEN_SYSROOT"
capture haseen setup share add nas "${add_flags[@]}" --password-file "$SANDBOX/pw" --yes </dev/null
assert_status "add applies" 0 "$STATUS"
assert_contains "the block is in the file" "$(cat "$HASEEN_SYSROOT/etc/fstab")" "$BLOCK"
capture haseen setup share add nas "${add_flags[@]}" --vers 3.0 --keep-credentials --yes </dev/null
assert_status "a changed vers rewrites" 0 "$STATUS"
assert_contains "the file has the new vers" "$(cat "$HASEEN_SYSROOT/etc/fstab")" ",vers=3.0,"
capture haseen setup share remove nas --yes </dev/null
assert_status "remove applies" 0 "$STATUS"
if cmp -s "$SANDBOX/fstab.orig" "$HASEEN_SYSROOT/etc/fstab"; then _pass; else
    _fail "add, rewrite and remove give the file back byte for byte" "$(diff "$SANDBOX/fstab.orig" "$HASEEN_SYSROOT/etc/fstab")"
fi
backup_name="$(grep -oE 'fstab\.haseen-bak-[^ ]+' "$SANDBOX/sudo.log" | head -n1)"
assert_eq "the backup name has a sub-second part" "yes" \
    "$([[ $backup_name =~ ^fstab\.haseen-bak-[0-9]{8}-[0-9]{6}\.[0-9]{9}$ ]] && echo yes || echo no)"

# A file without a final newline keeps it missing when the block goes.
HASEEN_SYSROOT="$(sysroot nonl)"
printf 'UUID=0000-1111 / btrfs rw 0 0\n%s\nUUID=4444-5555 /data ext4 defaults 0 2' "$BLOCK" >"$HASEEN_SYSROOT/etc/fstab"
applier "$HASEEN_SYSROOT"
capture haseen setup share remove nas --yes </dev/null
assert_status "remove applies on a file without a final newline" 0 "$STATUS"
assert_eq "the file loses its block and keeps no final newline" \
    "$(printf 'UUID=0000-1111 / btrfs rw 0 0\nUUID=4444-5555 /data ext4 defaults 0 2' | od -An -c)" \
    "$(od -An -c "$HASEEN_SYSROOT/etc/fstab")"

# --- review round 2 (plan 250): a failed read never writes ----------------------
# An awk that fails for the fstab reads named in FAIL_AWK (rest, replace,
# block, or problem: the marker check), and is the real awk otherwise.
real_awk="$(PATH=/usr/bin:/bin command -v awk)"
cat >"$SANDBOX/stubs/awk" <<STUB
#!/bin/sh
if [ -n "\${HASEEN_SHARE_B:-}" ]; then
    case " \${FAIL_AWK:-} " in
    *" \${HASEEN_SHARE_MODE:-problem} "*) cat >/dev/null; exit 2 ;;
    esac
fi
exec '$real_awk' "\$@"
STUB
chmod +x "$SANDBOX/stubs/awk"

# fails LABEL — the last run failed, said nothing was written, ran nothing as
# root, and left fstab byte for byte.
fails() {
    assert_status "$1: fails" 1 "$STATUS"
    assert_contains "$1: says so" "$OUTPUT" "could not read /etc/fstab; nothing written"
    assert_eq "$1: runs nothing as root" "" "$(cat "$SANDBOX/sudo.log")"
    if cmp -s "$SANDBOX/fstab.before" "$HASEEN_SYSROOT/etc/fstab"; then _pass; else
        _fail "$1: leaves fstab byte for byte" "$(diff "$SANDBOX/fstab.before" "$HASEEN_SYSROOT/etc/fstab")"
    fi
}

HASEEN_SYSROOT="$(sysroot awkfail "$USER_LINES
$BLOCK
UUID=4444-5555 /data ext4 defaults 0 2")"
cp "$HASEEN_SYSROOT/etc/fstab" "$SANDBOX/fstab.before"
applier "$HASEEN_SYSROOT"

FAIL_AWK=rest capture haseen setup share remove nas --yes </dev/null
fails "remove with a failing read"
FAIL_AWK=replace capture haseen setup share add nas "${add_flags[@]}" --vers 3.0 --password-file "$SANDBOX/pw" --yes </dev/null
fails "a rewrite with a failing read"
FAIL_AWK=rest capture haseen setup share add nas "${add_flags[@]}" --password-file "$SANDBOX/pw" --yes </dev/null
fails "add whose duplicate check cannot read"
FAIL_AWK=problem capture haseen setup share remove nas --yes </dev/null
fails "remove whose marker check cannot read"
FAIL_AWK=block capture haseen setup share remove nas --yes </dev/null
fails "remove whose block read fails"
capture haseen setup share remove nas --dry-run </dev/null
assert_status "the same remove plans fine once awk works" 0 "$STATUS"

HASEEN_SYSROOT="$(sysroot awkfail-add)"
cp "$HASEEN_SYSROOT/etc/fstab" "$SANDBOX/fstab.before"
applier "$HASEEN_SYSROOT"
FAIL_AWK=block capture haseen setup share add nas "${add_flags[@]}" --password-file "$SANDBOX/pw" --yes </dev/null
fails "add whose block read fails (no second block appended)"
FAIL_AWK=problem capture haseen setup share add nas "${add_flags[@]}" --password-file "$SANDBOX/pw" --yes </dev/null
fails "add whose marker check cannot read"
printf '[nas]\nsource = "//nas.example/share"\nmount = "/mnt/share"\nusername = "alice"\n' >"$XDG_CONFIG_HOME/haseen/shares.toml"
FAIL_AWK=block capture haseen setup share
assert_status "status with a failing read fails too" 1 "$STATUS"
assert_contains "and does not report no block" "$OUTPUT" "could not read /etc/fstab"
rm "$XDG_CONFIG_HOME/haseen/shares.toml"

# An fstab that exists but cannot be read is not an empty one: add must not
# miss a foreign line and append a second one for the same mount point.
HASEEN_SYSROOT="$(sysroot unreadable "$USER_LINES
//198.51.100.9/other /mnt/share cifs credentials=/root/c,nofail 0 0")"
recorder
if [[ $(id -u) != 0 ]]; then
    chmod 000 "$HASEEN_SYSROOT/etc/fstab"
    capture haseen setup share add nas "${add_flags[@]}" --password-file "$SANDBOX/pw" --yes </dev/null
    chmod 644 "$HASEEN_SYSROOT/etc/fstab"
    assert_status "an unreadable fstab: add fails" 1 "$STATUS"
    assert_contains "an unreadable fstab: says so" "$OUTPUT" "could not read /etc/fstab"
    assert_eq "an unreadable fstab: runs nothing as root" "" "$(cat "$SANDBOX/sudo.log")"
else
    echo "  (note: running as root; the mode-000 fstab case was skipped)"
fi
dirroot="$SANDBOX/fstab-dir"
mkdir -p "$dirroot/etc/fstab" "$dirroot/var/lib/pacman/local"
capture env HASEEN_SYSROOT="$dirroot" haseen setup share add nas "${add_flags[@]}" --password-file "$SANDBOX/pw" --yes </dev/null
assert_status "a directory at the fstab path: add fails" 1 "$STATUS"
assert_contains "a directory at the fstab path: says so" "$OUTPUT" "could not read /etc/fstab"
assert_eq "a directory at the fstab path: runs nothing as root" "" "$(cat "$SANDBOX/sudo.log")"
capture env HASEEN_SYSROOT="$dirroot" haseen setup share status
assert_status "a directory at the fstab path: status fails" 1 "$STATUS"

# A conflict early in a long fstab is still reported as the conflict (the
# conflict scan reads to the end rather than closing the pipe on the reader).
big="//198.51.100.9/other /mnt/share cifs credentials=/root/c,nofail 0 0"
for _ in $(seq 6000); do big+=$'\n'"tmpfs /tmp tmpfs defaults 0 0"; done
HASEEN_SYSROOT="$(sysroot long-conflict "$big")"
capture haseen setup share add nas "${add_flags[@]}" --password-file "$SANDBOX/pw" --dry-run </dev/null
assert_status "a long fstab with an early conflict refuses" 1 "$STATUS"
assert_contains "and names the conflicting line" "$OUTPUT" "//198.51.100.9/other /mnt/share cifs"

# An fstab that would come out empty is not written.
HASEEN_SYSROOT="$(sysroot only-ours "$BLOCK")"
cp "$HASEEN_SYSROOT/etc/fstab" "$SANDBOX/fstab.before"
applier "$HASEEN_SYSROOT"
capture haseen setup share remove nas --yes </dev/null
assert_status "removing the only block is refused" 1 "$STATUS"
assert_contains "and says why" "$OUTPUT" "would be empty; nothing written"
assert_eq "nothing ran as root" "" "$(cat "$SANDBOX/sudo.log")"
if cmp -s "$SANDBOX/fstab.before" "$HASEEN_SYSROOT/etc/fstab"; then _pass; else _fail "the fstab is unchanged"; fi

# dom and workgroup point at --domain, a flag that exists.
for opt in dom=X workgroup=X; do
    capture haseen setup share add nas "${add_flags[@]}" --options "$opt" --dry-run </dev/null
    assert_contains "option $opt points at --domain" "$OUTPUT" "give it with --domain"
done
