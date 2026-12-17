# shellcheck shell=bash disable=SC2034  # LAYER_* are read by lib/layers.sh
# layers/console — haseen console (plan 275): an owner-only web console for
# this machine. The web half runs as the system user haseen-console and
# listens on 127.0.0.1 only; the root helper starts from its socket and does
# only what its fixed verb table names. A default layer (owner, 2026-12-10,
# "if haseen is installed the panel would install with it"; plan 275 part 5),
# offered ticked by the install picker.

LAYER_SUMMARY="haseen console: an owner-only web console on 127.0.0.1, with a root helper that takes a fixed list of verbs"
LAYER_REQUIRES=(base)
LAYER_CONFLICTS=()
LAYER_DISTROS=(cachyos arch omarchy)

# shellcheck source=/dev/null
source "$HASEEN_PATH/lib/console.sh"

layer_status() {
    console_status_lines
}

# Both binaries are there, safe to write into a unit, run as root only from a
# root-owned path, and from this haseen: a build that failed can leave an
# older one behind (plan 275's review). A fixture tree checks presence only.
#
# A fixture tree (HASEEN_SYSROOT) skips the ownership and version checks and
# honors the stand-in binaries, so it may only ever dry-run: the root
# helpers write to the live system whatever the sysroot says.
layer_precheck() {
    local b want
    want="$(haseen_version)"
    if in_sysroot && ! $DRY_RUN; then
        die "the console layer applies to a fixture tree (HASEEN_SYSROOT) only as a dry run"
    fi
    # Not built (or half built) and no pinned release: as a default
    # (install.sh, the migration) the console steps aside, unrecorded, so
    # the rest of the install goes on and `haseen doctor` says how to get
    # it; asked for by name it is an error (plan 275 part 5).
    if [[ ! -x $CONSOLE_BIN || ! -x $CONSOLE_HELPER_BIN ]] && [[ ${HASEEN_CONSOLE_OPTIONAL:-0} == 1 ]]; then
        warn "haseen console skipped: $CONSOLE_MISSING_HINT"
        exit "$LAYER_SKIPPED"
    fi
    for b in "$CONSOLE_BIN" "$CONSOLE_HELPER_BIN"; do
        [[ -x $b ]] || die "$b is missing: $CONSOLE_MISSING_HINT"
        console_path_ok "$b" || die "$b: the path holds a control character, \" or \\, which a systemd unit cannot run"
        in_sysroot && continue
        console_trusted_binary "$b" ||
            die "$b is not owned by root at every level (or someone else may write to it); apply the console from haseen's installed tree (install.sh), not a checkout"
        console_version_ok "$b" "$want" ||
            die "$b is not haseen ${want%%+*}'s ($("$b" --version 2>/dev/null || echo unknown)): run tools/build-sidecar.sh, then install.sh"
    done
}

layer_apply() {
    layer_precheck
    install_root_file "$CONSOLE_SYSUSERS_SRC" "$CONSOLE_SYSUSERS" 0644
    run_root systemd-sysusers "$CONSOLE_SYSUSERS"
    run_root install -d -m 0755 "${CONSOLE_ETC_DIRS[@]}"
    run_root install -d -m 2750 -o root -g ai "$CONSOLE_CPA_DIR"
    run_root install -d -m 0755 "$CONSOLE_NEWT_DIR"
    install_root_file "$CONSOLE_ENV_DROPIN_SRC" "$CONSOLE_ENV_DROPIN" 0644
    # The door was called pangolin until plan 303: its files move first.
    console_rename_door
    local u
    for u in "${CONSOLE_UNITS[@]}"; do
        console_render_unit "$u" | write_root_file "$CONSOLE_UNIT_DIR/$u" 0644
    done
    run_root systemctl daemon-reload
    # The sockets now; the recovery only at the next boot, never on a
    # re-apply, which would undo a change waiting to be kept.
    run_root systemctl enable --now "$CONSOLE_SOCKET_UNIT" "$CONSOLE_WEB_SOCKET_UNIT" "$CONSOLE_WEB_V6_SOCKET_UNIT"
    run_root systemctl enable "$CONSOLE_RECOVER_UNIT"
    # A re-apply after an update runs the new binaries.
    run_root systemctl try-restart "${CONSOLE_SERVICES[@]}"
    console_rename_door_finish
    # A connector set up before plan 289 ran newt-bin's /usr/bin/newt; its
    # unit now runs the release the console downloads, which is not there
    # yet.
    if console_newt_installed && [[ ! -x $(sysroot_path "$CONSOLE_NEWT_DIR/newt") ]]; then
        warn "the Drivetek Connect connector needs newt's release now: open the Drivetek Connect door again from the console's Overview (newt-bin from the AUR is no longer used)"
    fi
    info "haseen console: $CONSOLE_URL (this machine only); claim it with: sudo haseen console claim"
}

# The audit log in $CONSOLE_STATE_DIR, the claim in $CONSOLE_CONFIG_DIR and
# the system user stay: they are the record of what the console did, and a
# re-apply picks them up again.
layer_remove() {
    # A door still under its pre-plan-303 name goes too.
    console_old_door_remove
    # Open doors close first: no tailscale serve pointing at a socket that
    # is gone, no drop-in naming a unit that is gone.
    # Claude Code's CPA drop-in goes: managed settings would keep every user
    # on CPA with nothing left to undo it (plan 279's review). /etc/cpa stays.
    run_root rm -f "$CONSOLE_CLAUDE_DROPIN"
    # The connector first: newt must not go on tunneling to a port that is
    # about to be free (plan 280's review, finding 1).
    if console_newt_installed; then
        console_newt_remove
        info "the Drivetek Connect connector is removed; delete its site in Drivetek Connect too"
    fi
    local d
    for d in "${CONSOLE_DOORS[@]}"; do
        console_door_open "$d" || continue
        if [[ $d == tailscale ]]; then
            local host port=443
            host="$(console_door_setting tailscale HASEEN_CONSOLE_TAILSCALE_HOST)"
            [[ $host != *:* ]] || port="${host##*:}"
            run_root tailscale serve --https="$port" off || true
        fi
        console_door_remove "$d"
    done
    run_root systemctl disable --now "${CONSOLE_ENABLED_UNITS[@]}" "${CONSOLE_SERVICES[@]}"
    local u files=()
    for u in "${CONSOLE_UNITS[@]}"; do
        files+=("$CONSOLE_UNIT_DIR/$u")
    done
    run_root rm -f "${files[@]}" "$CONSOLE_SYSUSERS" "$CONSOLE_ENV_DROPIN" "$CONSOLE_NEWT_DIR/newt"
    run_root systemctl daemon-reload
    info "haseen console removed; $CONSOLE_STATE_DIR (audit log), $CONSOLE_CONFIG_DIR and the user $CONSOLE_USER are kept"
}
