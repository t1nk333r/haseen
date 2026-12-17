# shellcheck shell=bash disable=SC2034  # CONSOLE_* are read by the layer and bin/haseen-console-status
# console.sh — haseen console's files and their state (plan 275), shared by
# the console layer and `haseen console status`. Sourced after common.sh.
# Every read goes through sysroot_path, so status works against fixtures.

# The binaries tools/build-sidecar.sh builds into the tree. HASEEN_CONSOLE_BIN
# and HASEEN_CONSOLE_HELPER point tests at stand-ins, and only tests: outside
# a fixture tree (HASEEN_SYSROOT) they are ignored, because the helper's
# unit runs that path as root (plan 275's review).
if [[ -n ${HASEEN_SYSROOT:-} ]]; then
    CONSOLE_BIN="${HASEEN_CONSOLE_BIN:-$HASEEN_PATH/sidecar/haseen-console}"
    CONSOLE_HELPER_BIN="${HASEEN_CONSOLE_HELPER:-$HASEEN_PATH/sidecar/haseen-console-helper}"
else
    CONSOLE_BIN="$HASEEN_PATH/sidecar/haseen-console"
    CONSOLE_HELPER_BIN="$HASEEN_PATH/sidecar/haseen-console-helper"
fi

CONSOLE_UNIT=haseen-console.service
CONSOLE_WEB_SOCKET_UNIT=haseen-console.socket
CONSOLE_WEB_V6_SOCKET_UNIT=haseen-console-v6.socket
CONSOLE_HELPER_UNIT=haseen-console-helper.service
CONSOLE_SOCKET_UNIT=haseen-console-helper.socket
# At boot, before sshd: undo a change a restart left waiting (plan 276).
CONSOLE_RECOVER_UNIT=haseen-console-recover.service
# The Drivetek Connect door's socket and its connector are installed with the rest
# and enabled only while the door is open, by the helper (plan 289): it
# writes no unit file of its own.
CONSOLE_UNITS=("$CONSOLE_SOCKET_UNIT" "$CONSOLE_HELPER_UNIT" "$CONSOLE_WEB_SOCKET_UNIT" "$CONSOLE_WEB_V6_SOCKET_UNIT" "$CONSOLE_UNIT" "$CONSOLE_RECOVER_UNIT" haseen-console-drivetek-connect.socket haseen-console-newt.service)
# The units that are enabled: both services start from their sockets; the
# recovery runs at boot.
CONSOLE_ENABLED_UNITS=("$CONSOLE_SOCKET_UNIT" "$CONSOLE_WEB_SOCKET_UNIT" "$CONSOLE_WEB_V6_SOCKET_UNIT" "$CONSOLE_RECOVER_UNIT")
CONSOLE_SERVICES=("$CONSOLE_HELPER_UNIT" "$CONSOLE_UNIT")
CONSOLE_UNIT_DIR=/etc/systemd/system
CONSOLE_SYSUSERS=/etc/sysusers.d/haseen-console.conf
# What to do when the binaries are not there: no cargo build and no release
# whose hashes this tree pins (share/haseen/console-release.sha256).
CONSOLE_MISSING_HINT="its binaries are not built and no release this tree pins carries them; sudo pacman -S rust, run ./install.sh again from the checkout, then haseen layer apply console"
# Folders the helper writes into but cannot create, because /etc is
# read-only to it: made at apply, so a package installed later (samba)
# finds its folder there, already writable to the running helper. Nothing
# creates /etc/environment.d, which systemd reads for the graphical
# session's variables (plan 278), or /etc/xdg/uwsm/env-hyprland.d, which
# uwsm sources for a Hyprland session. The web half's drop-in folder is
# where the helper writes the Drivetek Connect door's settings (plan 289).
CONSOLE_ETC_DIRS=(/etc/samba /etc/environment.d /etc/xdg/uwsm/env-hyprland.d /etc/claude-code/managed-settings.d /etc/systemd/system/haseen-console.service.d)
# CPA's address and key (plan 279): setgid root:ai, so the key the helper
# writes is the ai group's without the helper changing any owner.
CONSOLE_CPA_DIR=/etc/cpa
CONSOLE_CLAUDE_DROPIN=/etc/claude-code/managed-settings.d/50-haseen-cpa.json
# Every service reads its variables from the console, when it has any,
# through one top-level drop-in (plan 278): the helper writes only
# /etc/haseen/console/env/<unit>.env, never a unit file.
CONSOLE_ENV_DROPIN_SRC=$HASEEN_PATH/systemd/system/service.d/10-haseen-console-env.conf
CONSOLE_ENV_DROPIN=/etc/systemd/system/service.d/10-haseen-console-env.conf
CONSOLE_SYSUSERS_SRC="$HASEEN_PATH/default/sysusers.d/haseen-console.conf"
CONSOLE_USER=haseen-console
# Loopback only until a door opens (plan 275). haseen-console.socket names it
# too. Not 8443: that one is often taken (tailscale serve, other consoles).
CONSOLE_LISTEN=127.0.0.1:8743
# What the owner opens: passkeys cannot belong to an IP address, so the
# console sends 127.0.0.1 here (plan 275, part 2).
CONSOLE_URL=http://localhost:8743
CONSOLE_STATE_DIR=/var/lib/haseen-console
CONSOLE_CONFIG_DIR=/etc/haseen/console

# console_systemd_arg PATH — PATH as one double-quoted systemd argument
# (systemd.service(5), "Command lines"): `\` and `"` escaped, `%` doubled so
# it is not read as a specifier. The replacements are quoted: under bash 5.2's
# patsub_replacement an unquoted `&` or `\` in one would be read as a pattern.
console_systemd_arg() {
    local arg=${1//\\/'\\'}
    arg=${arg//\"/'\"'}
    arg=${arg//%/'%%'}
    printf '"%s"' "$arg"
}

# console_path_ok PATH — PATH can go into ExecStart=: no control character
# (a newline would end the line) and no `"` or `\`, which systemd refuses in
# an executable path however they are escaped (systemd-analyze verify,
# systemd 262: "Executable path contains special characters").
console_path_ok() {
    [[ $1 != *[[:cntrl:]]* && $1 != *'"'* && $1 != *'\'* ]]
}

# console_version_ok BINARY VERSION — BINARY says it is VERSION. install.sh
# stamps the installed tree's version with the merge count (0.2.5+123), and
# a binary, built or downloaded, carries only the plain version: the stamp is
# not compared.
console_version_ok() {
    local got
    got="$("$1" --version 2>/dev/null)" || return 1
    [[ $got == "${2%%+*}" ]]
}

# console_render_unit NAME — the unit as installed: @CONSOLE@ and @HELPER@
# become the tree's binaries, with every link resolved: the path the trust
# check passed is the one systemd runs, so no link a user owns can be pointed
# elsewhere afterwards (plan 275's review).
console_render_unit() {
    local line console helper
    console="$(readlink -f -- "$CONSOLE_BIN" || printf '%s' "$CONSOLE_BIN")"
    helper="$(readlink -f -- "$CONSOLE_HELPER_BIN" || printf '%s' "$CONSOLE_HELPER_BIN")"
    console="$(console_systemd_arg "$console")"
    helper="$(console_systemd_arg "$helper")"
    while IFS= read -r line || [[ -n $line ]]; do
        line=${line//@CONSOLE@/"$console"}
        line=${line//@HELPER@/"$helper"}
        printf '%s\n' "$line"
    done <"$HASEEN_PATH/systemd/system/$1"
}

# console_trusted_binary PATH — PATH, with every link resolved, and every
# directory above it are owned by root and writable by no one else. The
# helper's unit runs PATH as root, so a binary any other user could replace
# would be a way to root without a password (plan 275's review). The
# installed tree (install.sh copies it as root) passes; a checkout in a home
# directory does not.
console_trusted_binary() {
    local p mode owner
    p="$(readlink -f -- "$1")" || return 1
    [[ -f $p ]] || return 1
    while :; do
        read -r owner mode < <(stat -c '%u %a' -- "$p") || return 1
        ((owner == 0)) || return 1
        if ((8#$mode & 8#022)); then return 1; fi
        [[ $p == / ]] && return 0
        p="$(dirname -- "$p")"
    done
}

# console_unit_current NAME — the installed unit is the one this tree renders.
console_unit_current() {
    local f
    f="$(sysroot_path "$CONSOLE_UNIT_DIR/$1")"
    [[ -f $f ]] && cmp -s "$f" <(console_render_unit "$1")
}

# console_unit_enabled NAME — an enable link exists (a pure read, as
# layer_status must be).
console_unit_enabled() {
    compgen -G "$(sysroot_path "$CONSOLE_UNIT_DIR")/*.wants/$1" >/dev/null
}

# console_user_exists — the system user the web half runs as.
console_user_exists() {
    grep -q "^$CONSOLE_USER:" "$(sysroot_path /etc/passwd)" 2>/dev/null
}

# console_status_lines — "ok: …" / "missing: …" lines; returns 0 when
# everything is in place, 1 when nothing the layer installs is (the binaries
# are in every tree tools/build-sidecar.sh built, so they do not count as
# applied), 2 when some is.
console_status_lines() {
    local ok=0 missing=0 u
    for u in "$CONSOLE_BIN" "$CONSOLE_HELPER_BIN"; do
        if [[ -x $u ]]; then
            echo "ok: $(basename "$u") built"
        else
            echo "missing: $u ($CONSOLE_MISSING_HINT)"
            missing=$((missing + 1))
        fi
    done
    if console_user_exists; then
        echo "ok: user $CONSOLE_USER"
        ok=$((ok + 1))
    else
        echo "missing: user $CONSOLE_USER"
        missing=$((missing + 1))
    fi
    for u in "${CONSOLE_UNITS[@]}"; do
        if console_unit_current "$u"; then
            echo "ok: $u installed"
            ok=$((ok + 1))
        elif [[ -e $(sysroot_path "$CONSOLE_UNIT_DIR/$u") ]]; then
            echo "missing: $u is not this haseen's (haseen layer apply console)"
            missing=$((missing + 1))
        else
            echo "missing: $u not installed"
            missing=$((missing + 1))
        fi
    done
    for u in "${CONSOLE_ENABLED_UNITS[@]}"; do
        if console_unit_enabled "$u"; then
            echo "ok: $u enabled"
            ok=$((ok + 1))
        else
            echo "missing: $u not enabled"
            missing=$((missing + 1))
        fi
    done
    if [[ -f $(sysroot_path "$CONSOLE_CONFIG_DIR/owner.json") ]]; then
        echo "ok: claimed"
    else
        echo "ok: not claimed yet (sudo haseen console claim)"
    fi
    local doors
    doors="$(console_door_lines)"
    printf '%s\n' "$doors"
    [[ $doors != *missing:* ]] || missing=$((missing + 1))
    ((missing == 0)) && return 0
    ((ok == 0)) && return 1
    return 2
}

# console_doctor_line — `haseen doctor`'s line for the console: where it is
# and whether it is claimed, or why it is not installed (plan 275 part 5).
# `haseen layer status` covers an applied console's parts.
console_doctor_line() {
    local missing=false claimed=""
    [[ -x $CONSOLE_BIN && -x $CONSOLE_HELPER_BIN ]] || missing=true
    # The claim is in a root-only folder: said only where it can be seen.
    if [[ -r $(sysroot_path "$CONSOLE_CONFIG_DIR") && -x $(sysroot_path "$CONSOLE_CONFIG_DIR") ]]; then
        claimed=" (not claimed yet: sudo haseen console claim)"
        [[ ! -f $(sysroot_path "$CONSOLE_CONFIG_DIR/owner.json") ]] || claimed=" (claimed)"
    fi
    if layer_is_applied console && $missing; then
        # An update on a machine without cargo can take the binaries away
        # (no pin for the new version yet): the units point at nothing.
        echo "console=broken: applied, but $CONSOLE_MISSING_HINT"
    elif layer_is_applied console; then
        echo "console=$CONSOLE_URL$claimed"
    elif $missing; then
        echo "console=not installed: $CONSOLE_MISSING_HINT"
    else
        echo "console=not applied: haseen layer apply console"
    fi
}

# console_claim_report JSON [URL] — prints the code from claim.begin's answer
# for the owner to type at URL (this machine's console by default; plan 275,
# part 2). Fails when the answer holds no code of the expected shape, so
# nothing else is ever shown as one.
console_claim_report() {
    local code mode expires what until url="${2:-$CONSOLE_URL}"
    code="$(jq -r '.code // empty' <<<"$1" 2>/dev/null)" || return 1
    mode="$(jq -r '.mode // empty' <<<"$1")"
    expires="$(jq -r '.expires // 0' <<<"$1")"
    [[ $code =~ ^[0-9A-Z]{4}-[0-9A-Z]{4}-[0-9A-Z]{4}$ ]] || return 1
    case "$mode" in
    claim) what="claims this machine" ;;
    add) what="adds one passkey" ;;
    reset) what="replaces every passkey and signs everyone out" ;;
    *) what="enrolls a passkey" ;;
    esac
    [[ $expires =~ ^[0-9]+$ ]] || expires=0
    until="$(date -d "@$expires" +%H:%M 2>/dev/null)" || until=""
    [[ $expires != 0 && -n $until ]] || until="ten minutes from now"
    printf '\n    %s\n\nThis code %s.\nOpen %s and enter it. It works once, until %s.\n' \
        "$code" "$what" "$url" "$until"
}

# --- the network doors (plan 275, parts 3 and 4) -------------------------------

CONSOLE_DOORS=(tailscale drivetek-connect)
CONSOLE_DROPIN_DIR=/etc/systemd/system/haseen-console.service.d
CONSOLE_TS_SOCKET=/run/haseen-console/tailscale.sock
CONSOLE_DC_LISTEN=127.0.0.1:8744
# The Drivetek Connect door's connector (plan 280): one newt for this machine, its
# site credentials root's alone, its private resource as a blueprint. The
# helper downloads newt's release into its folder and checks it against the
# hash core/console/newt-release.txt pins (plan 289): no repository carries
# newt, and the helper cannot build an AUR package.
CONSOLE_NEWT_UNIT=haseen-console-newt.service
CONSOLE_NEWT_ENV=/etc/haseen/console/newt.env
CONSOLE_NEWT_BLUEPRINT=/etc/haseen/console/drivetek-connect-blueprint.yaml
CONSOLE_NEWT_DIR=/var/lib/haseen-console-connector

# console_newt_installed — haseen's connector is on: its unit, which the
# layer installs, is enabled while the door has one.
console_newt_installed() { console_unit_enabled "$CONSOLE_NEWT_UNIT"; }

# console_newt_remove — stops the connector and removes its site credentials
# and its blueprint; the unit stays, disabled, with the layer's others.
console_newt_remove() {
    run_root systemctl disable --now "$CONSOLE_NEWT_UNIT" || true
    run_root rm -f "$CONSOLE_NEWT_ENV" "$CONSOLE_NEWT_BLUEPRINT" "$CONSOLE_OLD_NEWT_BLUEPRINT"
}

# console_newt_lines — the connector's state, for the door listing.
console_newt_lines() {
    console_newt_installed || return 0
    if [[ -x $(sysroot_path "$CONSOLE_NEWT_DIR/newt") ]]; then
        echo "ok: the Drivetek Connect connector (newt) is enabled"
    else
        echo "missing: the Drivetek Connect connector is enabled but newt is not in $CONSOLE_NEWT_DIR (open the Drivetek Connect door again from the console's Overview)"
    fi
}

# console_door_socket DOOR — the door's socket unit.
console_door_socket() { printf 'haseen-console-%s.socket\n' "$1"; }

# console_door_dropin DOOR — the drop-in that gives the web half the door's
# socket and settings.
console_door_dropin() { printf '%s/door-%s.conf\n' "$CONSOLE_DROPIN_DIR" "$1"; }

# console_door_open DOOR — the door's drop-in is written (a pure read).
console_door_open() {
    [[ -f $(sysroot_path "$(console_door_dropin "$1")") ]]
}

# console_door_setting DOOR NAME — a HASEEN_CONSOLE_* value from the door's
# drop-in, as written.
console_door_setting() {
    local f
    f="$(sysroot_path "$(console_door_dropin "$1")")"
    [[ -f $f ]] || return 1
    sed -n "s/^Environment=\"$2=\\(.*\\)\"\$/\\1/p" "$f" | head -1
}

# console_env_value VALUE — VALUE fits in a quoted Environment= line: no
# quote, backslash, % (a specifier), space or control character.
console_env_value() {
    [[ -n $1 && $1 != *[[:cntrl:][:space:]\"\\%]* ]]
}

# console_door_write DOOR NAME=VALUE... — the door's socket unit and its
# drop-in, then the web half restarted onto its new sockets.
console_door_write() {
    local door="$1" kv dropin sock
    shift
    sock="$(console_door_socket "$door")"
    dropin="$(console_door_dropin "$door")"
    local value
    for kv in "$@"; do
        value="${kv#*=}"
        console_env_value "$value" || die "${kv%%=*}: ${value@Q} cannot go into a unit"
    done
    install_root_file "$HASEEN_PATH/systemd/system/$sock" "$CONSOLE_UNIT_DIR/$sock" 0644
    {
        printf '# Written by `haseen console door %s` (plan 275). `--off` removes it.\n' "$door"
        printf '[Unit]\nWants=%s\nAfter=%s\n\n[Service]\n' "$sock" "$sock"
        # Sockets= lists merge across drop-ins; the unit's own two stay.
        printf 'Sockets=%s\n' "$sock"
        for kv in "$@"; do
            printf 'Environment="%s"\n' "$kv"
        done
    } | write_root_file "$dropin" 0644
    run_root systemctl daemon-reload
    run_root systemctl enable --now "$sock"
    # A running web half has the old set of sockets: start it again.
    run_root systemctl restart "$CONSOLE_UNIT"
}

# console_door_remove DOOR — the door's socket and drop-in gone, the web half
# restarted without them.
console_door_remove() {
    local door="$1" sock
    sock="$(console_door_socket "$door")"
    run_root systemctl disable --now "$sock"
    run_root rm -f "$(console_door_dropin "$door")" "$CONSOLE_UNIT_DIR/$sock"
    run_root systemctl daemon-reload
    run_root systemctl try-restart "$CONSOLE_UNIT"
}

# console_door_lines — one "ok: door …" line for each open door, or the one
# line that says none is.
console_door_lines() {
    local d host any=false
    for d in "${CONSOLE_DOORS[@]}"; do
        console_door_open "$d" || continue
        any=true
        case "$d" in
        tailscale) host="$(console_door_setting tailscale HASEEN_CONSOLE_TAILSCALE_HOST)" ;;
        drivetek-connect) host="$(console_door_setting drivetek-connect HASEEN_CONSOLE_DRIVETEK_CONNECT_HOST)" ;;
        esac
        if console_unit_enabled "$(console_door_socket "$d")"; then
            echo "ok: door $d open: https://$host"
        else
            echo "missing: door $d: $(console_door_socket "$d") not enabled (haseen console door $d)"
        fi
    done
    $any || echo "ok: doors: none open; listening on $CONSOLE_LISTEN only"
    console_newt_lines
}

# --- the door's names before plan 303 ------------------------------------------
# The Drivetek Connect door was called pangolin until plan 303 (the owner,
# 2026-12-17). These are the only places the old names are still read: an
# install made under them is moved to the new ones once, by the layer's apply
# (which `haseen update` runs through its migration) and before its remove.
# Until then the new web half ignores the old socket and leaves the door
# closed (loopback keeps working).
CONSOLE_OLD_DOOR_SOCKET=haseen-console-pangolin.socket
CONSOLE_OLD_DOOR_DROPIN=$CONSOLE_DROPIN_DIR/door-pangolin.conf
CONSOLE_OLD_NEWT_BLUEPRINT=/etc/haseen/console/pangolin-blueprint.yaml
CONSOLE_DOOR_RENAMED=false
CONSOLE_DOOR_MOVED=false

# console_renamed_dropin — the old drop-in (stdin) under the new names: the
# helper wrote the same lines with the old socket and variable names, so the
# result is what it writes now.
console_renamed_dropin() {
    sed -e 's/haseen-console-pangolin\.socket/haseen-console-drivetek-connect.socket/g' \
        -e 's/HASEEN_CONSOLE_PANGOLIN_/HASEEN_CONSOLE_DRIVETEK_CONNECT_/g' \
        -e 's/console door pangolin/console door drivetek-connect/g'
}

# console_rename_door — moves the old door's drop-in, socket and connector
# blueprint to the new names. Safe to re-run: with nothing under the old
# names it changes nothing. Run before the units are written; then
# console_rename_door_finish.
console_rename_door() {
    local old new_dropin
    old="$(sysroot_path "$CONSOLE_OLD_DOOR_DROPIN")"
    new_dropin="$(console_door_dropin drivetek-connect)"
    if [[ -f $old ]]; then
        info "the console's Pangolin door is called Drivetek Connect now (plan 303): moving its settings"
        console_renamed_dropin <"$old" | write_root_file "$new_dropin" 0644
        run_root rm -f "$CONSOLE_OLD_DOOR_DROPIN"
        CONSOLE_DOOR_RENAMED=true CONSOLE_DOOR_MOVED=true
    fi
    if [[ -e $(sysroot_path "$CONSOLE_UNIT_DIR/$CONSOLE_OLD_DOOR_SOCKET") ]] ||
        console_unit_enabled "$CONSOLE_OLD_DOOR_SOCKET"; then
        run_root systemctl disable --now "$CONSOLE_OLD_DOOR_SOCKET" || true
        run_root rm -f "$CONSOLE_UNIT_DIR/$CONSOLE_OLD_DOOR_SOCKET"
        CONSOLE_DOOR_RENAMED=true
    fi
    # The blueprint is in a folder only root can read: only a connector has
    # one, and root looks for it.
    if console_newt_installed && run_root test -f "$CONSOLE_OLD_NEWT_BLUEPRINT"; then
        run_root mv -f -T "$CONSOLE_OLD_NEWT_BLUEPRINT" "$CONSOLE_NEWT_BLUEPRINT"
        CONSOLE_DOOR_RENAMED=true
    fi
}

# console_old_door_remove — for the layer's remove: the old door's socket
# and drop-in gone (its blueprint goes with console_newt_remove).
console_old_door_remove() {
    if [[ -e $(sysroot_path "$CONSOLE_UNIT_DIR/$CONSOLE_OLD_DOOR_SOCKET") ]] ||
        console_unit_enabled "$CONSOLE_OLD_DOOR_SOCKET"; then
        run_root systemctl disable --now "$CONSOLE_OLD_DOOR_SOCKET" || true
        run_root rm -f "$CONSOLE_UNIT_DIR/$CONSOLE_OLD_DOOR_SOCKET"
    fi
    if [[ -f $(sysroot_path "$CONSOLE_OLD_DOOR_DROPIN") ]]; then
        run_root rm -f "$CONSOLE_OLD_DOOR_DROPIN"
    fi
}

# console_rename_door_finish — after the units are written and systemd has
# read them: the moved door's socket on again, and newt restarted onto its
# blueprint's new path. The layer restarts the web half itself.
console_rename_door_finish() {
    $CONSOLE_DOOR_RENAMED || return 0
    # The moved drop-in, or one a dry run only showed.
    if $CONSOLE_DOOR_MOVED || console_door_open drivetek-connect; then
        run_root systemctl enable --now "$(console_door_socket drivetek-connect)"
    fi
    if console_newt_installed; then
        run_root systemctl try-restart "$CONSOLE_NEWT_UNIT"
    fi
    info "the Drivetek Connect door has its new names"
}
