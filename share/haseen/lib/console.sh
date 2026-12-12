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
CONSOLE_UNITS=("$CONSOLE_SOCKET_UNIT" "$CONSOLE_HELPER_UNIT" "$CONSOLE_WEB_SOCKET_UNIT" "$CONSOLE_WEB_V6_SOCKET_UNIT" "$CONSOLE_UNIT")
# The units that are enabled: both services start from their sockets.
CONSOLE_ENABLED_UNITS=("$CONSOLE_SOCKET_UNIT" "$CONSOLE_WEB_SOCKET_UNIT" "$CONSOLE_WEB_V6_SOCKET_UNIT")
CONSOLE_SERVICES=("$CONSOLE_HELPER_UNIT" "$CONSOLE_UNIT")
CONSOLE_UNIT_DIR=/etc/systemd/system
CONSOLE_SYSUSERS=/etc/sysusers.d/haseen-console.conf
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
            echo "missing: $u (tools/build-sidecar.sh builds it, or downloads it where there is no cargo)"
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
    echo "ok: doors: none open; listening on $CONSOLE_LISTEN only"
    ((missing == 0)) && return 0
    ((ok == 0)) && return 1
    return 2
}

# console_claim_report JSON — prints the code from claim.begin's answer for
# the owner to type (plan 275, part 2). Fails when the answer holds no code
# of the expected shape, so nothing else is ever shown as one.
console_claim_report() {
    local code mode expires what until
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
        "$code" "$what" "$CONSOLE_URL" "$until"
}
