# shellcheck shell=bash
# haseen:covers core/console/** share/haseen/layers/console/** share/haseen/lib/console.sh
# haseen:covers bin/haseen-console-* share/haseen/systemd/system/haseen-console* share/haseen/systemd/system/service.d/10-haseen-console-env.conf
# haseen:covers share/haseen/lib/sshd.sh bin/haseen-setup-sshd
# haseen:covers share/haseen/default/sysusers.d/haseen-console.conf tools/build-sidecar.sh share/haseen/console-release.sha256 share/haseen/migrations/*-console.sh
# haseen:covers tests/fixtures/cachyos-grub-plain/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# haseen console, Phase 0 (plan 275): the layer against a fixture tree (status
# is a pure read, apply and remove are dry-run pure), the units' sandboxing,
# the console's own download beside the sidecar's, and, where cargo runs, the
# crate's tests, lints and a build. Without cargo the crate part skips; CI
# (HASEEN_REQUIRE_ENGINE=1) fails instead.
rustup_home="${RUSTUP_HOME:-$HOME/.rustup}"
sandbox console
[[ ! -d $rustup_home ]] || export RUSTUP_HOME="$rustup_home"
CRATE="$REPO/core/console"
UNITS="$HASEEN_PATH/systemd/system"

# Stand-ins for the two binaries, at a path that needs systemd quoting (a
# space, %) and that bash 5.2's patsub_replacement would mangle unquoted (&).
bins="$SANDBOX/tree with space 100% r&d"
mkdir -p "$bins"
printf '#!/bin/sh\necho fake\n' >"$bins/haseen-console"
cp "$bins/haseen-console" "$bins/haseen-console-helper"
chmod +x "$bins/haseen-console" "$bins/haseen-console-helper"
export HASEEN_CONSOLE_BIN="$bins/haseen-console" HASEEN_CONSOLE_HELPER="$bins/haseen-console-helper"

root="$SANDBOX/root"
cp -a "$FIXTURES/cachyos-grub-plain" "$root"
console_layer() { # VERB ARGS... — the layer alone, through the real runner
    local verb="$1"
    shift
    capture env HASEEN_SYSROOT="$root" bash -c 'source "$HASEEN_PATH/lib/layers.sh"; verb=$1; shift; "layer_run_$verb" console "$@"' _ "$verb" "$@"
}

# --- nothing installed -------------------------------------------------------
console_layer status
assert_status "status: not applied" 1 "$STATUS"
assert_contains "names the socket unit" "$OUTPUT" "missing: haseen-console-helper.socket not installed"
assert_contains "and the web half's socket" "$OUTPUT" "missing: haseen-console.socket not installed"
assert_contains "and the user" "$OUTPUT" "missing: user haseen-console"
assert_contains "loopback only" "$OUTPUT" "listening on 127.0.0.1:8743 only"

# --- apply ---------------------------------------------------------------------
DRY_RUN=true console_layer apply
assert_status "apply dry-run succeeds" 0 "$STATUS"
assert_dry_pure "apply" "$OUTPUT"
assert_contains "installs the system user" "$OUTPUT" \
    "DRYRUN: sudo install -Dm0644 $HASEEN_PATH/default/sysusers.d/haseen-console.conf /etc/sysusers.d/haseen-console.conf"
assert_contains "and creates it" "$OUTPUT" "DRYRUN: sudo systemd-sysusers /etc/sysusers.d/haseen-console.conf"
assert_contains "it makes the folders the helper writes into" "$OUTPUT" "DRYRUN: sudo install -d -m 0755 /etc/samba /etc/environment.d /etc/xdg/uwsm/env-hyprland.d /etc/claude-code/managed-settings.d /etc/systemd/system/haseen-console.service.d"
assert_contains "and newt's, for its release (plan 289)" "$OUTPUT" "DRYRUN: sudo install -d -m 0755 /var/lib/haseen-console-connector"
assert_contains "and CPA's, the ai group's" "$OUTPUT" "DRYRUN: sudo install -d -m 2750 -o root -g ai /etc/cpa"
assert_contains "every service reads its variables through one drop-in" "$OUTPUT" "/systemd/system/service.d/10-haseen-console-env.conf /etc/systemd/system/service.d/10-haseen-console-env.conf"
assert_contains "named after the unit, optional" "$(cat "$REPO/share/haseen/systemd/system/service.d/10-haseen-console-env.conf")" "EnvironmentFile=-/etc/haseen/console/env/%n.env"

# --- a default with nothing to install (plan 275 part 5) ---------------------------
# Without binaries, as a default (install.sh, the migration), the layer steps
# aside unrecorded and the install goes on; asked for by name, it is an error.
none="$SANDBOX/none"
HASEEN_CONSOLE_BIN="$none/haseen-console" HASEEN_CONSOLE_HELPER="$none/haseen-console-helper" \
    HASEEN_CONSOLE_OPTIONAL=1 DRY_RUN=true console_layer apply
assert_status "a default console without binaries steps aside (the runner's skip status)" 75 "$STATUS"
assert_contains "and says how to get it" "$OUTPUT" "haseen console skipped: its binaries are not built"
assert_not_contains "writing nothing" "$OUTPUT" "DRYRUN: write"
assert_not_contains "and is not recorded" "$OUTPUT" "layer console applied"
HASEEN_CONSOLE_BIN="$none/haseen-console" HASEEN_CONSOLE_HELPER="$none/haseen-console-helper" \
    DRY_RUN=true console_layer apply
assert_status "asked for by name, it is an error" 1 "$STATUS"
assert_contains "naming the fix" "$OUTPUT" "sudo pacman -S rust"
HASEEN_CONSOLE_HELPER="$none/haseen-console-helper" HASEEN_CONSOLE_OPTIONAL=1 DRY_RUN=true console_layer apply
assert_status "a half-built pair steps aside too" 75 "$STATUS"
capture env HASEEN_SYSROOT="$root" HASEEN_CONSOLE_BIN="$none/haseen-console" HASEEN_CONSOLE_HELPER="$none/haseen-console-helper" \
    HASEEN_CONSOLE_OPTIONAL=1 haseen layer apply console --dry-run
assert_status "haseen layer apply goes on past a layer that steps aside" 0 "$STATUS"
assert_contains "and says it was skipped" "$OUTPUT" "layer console skipped"
assert_not_contains "running no layer-applied hook for it" "$OUTPUT" "haseen-hook run layer-applied console"
doctor_line() { capture env HASEEN_SYSROOT="$root" "$@" bash -c 'source "$HASEEN_PATH/lib/layers.sh"; source "$HASEEN_PATH/lib/console.sh"; console_doctor_line'; }
doctor_line HASEEN_CONSOLE_BIN="$none/haseen-console" HASEEN_CONSOLE_HELPER="$none/haseen-console-helper"
assert_contains "doctor: not installed, and how" "$OUTPUT" "console=not installed: its binaries are not built"
doctor_line
assert_eq "doctor: built, not applied" "console=not applied: haseen layer apply console" "$OUTPUT"
mkdir -p "$root/var/lib/haseen/layers"
: >"$root/var/lib/haseen/layers/console"
doctor_line
assert_contains "doctor: applied" "$OUTPUT" "console=http://localhost:8743"
doctor_line HASEEN_CONSOLE_BIN="$none/haseen-console"
assert_contains "doctor: applied, but an update took the binaries" "$OUTPUT" "console=broken: applied, but its binaries are not built"
rm -f "$root/var/lib/haseen/layers/console"
migration="$(ls "$HASEEN_PATH"/migrations/*[0-9]-console.sh)"
migrate_console() { capture env HASEEN_SYSROOT="$root" HASEEN_MIGRATION=console DRY_RUN=true "$@" bash -Eeuo pipefail -c 'source "$HASEEN_PATH/lib/common.sh"; source "$1"' _ "$migration"; }
migrate_console
assert_status "the migration leaves a machine without the desktop alone" 0 "$STATUS"
assert_not_contains "doing nothing" "$OUTPUT" "DRYRUN"
: >"$root/var/lib/haseen/layers/desktop"
migrate_console
assert_status "on a desktop machine it applies the console" 0 "$STATUS"
assert_contains "the layer's units" "$OUTPUT" "DRYRUN: write /etc/systemd/system/haseen-console.service (mode 0644)"
migrate_console HASEEN_CONSOLE_BIN="$none/haseen-console" HASEEN_CONSOLE_HELPER="$none/haseen-console-helper"
assert_status "without binaries it still succeeds" 0 "$STATUS"
assert_contains "and says why the console waits" "$OUTPUT" "haseen console skipped"
mkdir -p "$root/var/lib/haseen-console"
migrate_console
assert_not_contains "a console the owner removed stays removed" "$OUTPUT" "DRYRUN"
rmdir "$root/var/lib/haseen-console"
: >"$root/var/lib/haseen/layers/console"
migrate_console
assert_not_contains "an applied console is left alone" "$OUTPUT" "DRYRUN"
rm -f "$root/var/lib/haseen/layers/console" "$root/var/lib/haseen/layers/desktop"

DRY_RUN=true console_layer apply
UNIT_NAMES=(haseen-console-helper.socket haseen-console-helper.service haseen-console.socket haseen-console-v6.socket haseen-console.service haseen-console-recover.service haseen-console-drivetek-connect.socket haseen-console-newt.service)
for u in "${UNIT_NAMES[@]}"; do
    assert_contains "writes $u" "$OUTPUT" "DRYRUN: write /etc/systemd/system/$u (mode 0644)"
done
quoted="$SANDBOX/tree with space 100%% r&d"
assert_contains "the helper runs the tree's binary, quoted for systemd" "$OUTPUT" \
    "ExecStart=\"$quoted/haseen-console-helper\" --allow-user haseen-console"
assert_contains "and so does the web half" "$OUTPUT" \
    "ExecStart=\"$quoted/haseen-console\" --helper /run/haseen-console/helper.sock"
assert_contains "enables both sockets; the services start from them" "$OUTPUT" \
    "DRYRUN: sudo systemctl enable --now haseen-console-helper.socket haseen-console.socket haseen-console-v6.socket"$'\n'
assert_contains "the recovery is enabled for boot only" "$OUTPUT" "DRYRUN: sudo systemctl enable haseen-console-recover.service"$'\n'
assert_contains "and runs the tree's helper" "$OUTPUT" "ExecStart=\"$quoted/haseen-console-helper\" --recover"
assert_contains "says where it answers" "$OUTPUT" "http://localhost:8743 (this machine only)"
assert_contains "and how to claim it" "$OUTPUT" "sudo haseen console claim"

# systemd refuses `"` and `\` in an executable path however they are escaped,
# and a newline would end the line.
for bad in "new"$'\n'"line" 'a"quote' 'back\slash'; do
    bad_dir="$SANDBOX/$bad"
    mkdir -p "$bad_dir" && cp "$bins/haseen-console" "$bins/haseen-console-helper" "$bad_dir/"
    capture env HASEEN_CONSOLE_BIN="$bad_dir/haseen-console" HASEEN_SYSROOT="$root" DRY_RUN=true \
        bash -c 'source "$HASEEN_PATH/lib/layers.sh"; layer_run_apply console'
    assert_status "apply refuses the path ${bad@Q}" 1 "$STATUS"
    assert_contains "and says why (${bad@Q})" "$OUTPUT" "which a systemd unit cannot run"
done

# A fixture tree skips the trust checks, so it may only dry-run.
capture env HASEEN_SYSROOT="$root" DRY_RUN=false bash -c 'source "$HASEEN_PATH/lib/layers.sh"; layer_run_apply console'
assert_status "a real apply into a fixture tree is refused" 1 "$STATUS"
assert_contains "and named" "$OUTPUT" "only as a dry run"
assert_dry_pure "before anything runs" "$OUTPUT"

# The unit gets the path with its links resolved: the path the trust check
# passed is the one systemd runs.
ln -s "$bins" "$SANDBOX/linked"
capture env HASEEN_SYSROOT="$root" HASEEN_CONSOLE_HELPER="$SANDBOX/linked/haseen-console-helper" \
    bash -c 'source "$HASEEN_PATH/lib/common.sh"; source "$HASEEN_PATH/lib/console.sh"; console_render_unit haseen-console-helper.service'
assert_contains "a linked helper is written resolved" "$OUTPUT" "ExecStart=\"$quoted/haseen-console-helper\""
assert_not_contains "never through the link" "$OUTPUT" "$SANDBOX/linked"

capture env HASEEN_CONSOLE_BIN="$SANDBOX/absent" HASEEN_SYSROOT="$root" DRY_RUN=true \
    bash -c 'source "$HASEEN_PATH/lib/layers.sh"; layer_run_apply console'
assert_status "apply refuses without the binaries" 1 "$STATUS"
assert_contains "and names the fix" "$OUTPUT" "$SANDBOX/absent is missing: its binaries are not built"

# --- applied -------------------------------------------------------------------
mkdir -p "$root/etc/systemd/system/sockets.target.wants"
for u in "${UNIT_NAMES[@]}"; do
    (export HASEEN_SYSROOT="$root" && source "$HASEEN_PATH/lib/common.sh" && source "$HASEEN_PATH/lib/console.sh" && console_render_unit "$u") \
        >"$root/etc/systemd/system/$u"
done
ln -s ../haseen-console-helper.socket ../haseen-console.socket ../haseen-console-v6.socket "$root/etc/systemd/system/sockets.target.wants/"
mkdir -p "$root/etc/systemd/system/multi-user.target.wants"
ln -s ../haseen-console-recover.service "$root/etc/systemd/system/multi-user.target.wants/"
echo 'haseen-console:x:960:960:haseen console:/:/usr/bin/nologin' >>"$root/etc/passwd"
console_layer status
assert_status "status: applied and healthy" 0 "$STATUS"
assert_not_contains "nothing missing" "$OUTPUT" "missing:"
assert_contains "not claimed yet" "$OUTPUT" "ok: not claimed yet"
mkdir -p "$root/etc/haseen/console" && : >"$root/etc/haseen/console/owner.json"
console_layer status
assert_contains "a claim is seen" "$OUTPUT" "ok: claimed"

# --- haseen console claim (part 2) ----------------------------------------------
capture env HASEEN_SYSROOT="$root" haseen console claim --dry-run
assert_status "claim dry-run succeeds" 0 "$STATUS"
assert_contains "asks the helper as root for a code" "$OUTPUT" \
    "DRYRUN: sudo $bins/haseen-console call claim.begin {\"reset\":false,\"door\":\"loopback\"}"
capture env HASEEN_SYSROOT="$root" haseen console claim --reset --dry-run
assert_contains "--reset asks for a reset code" "$OUTPUT" "call claim.begin {\"reset\":true,\"door\":\"loopback\"}"
capture env HASEEN_SYSROOT="$root" haseen console claim --door tailscale --dry-run
assert_contains "--door names the code's one door" "$OUTPUT" "call claim.begin {\"reset\":false,\"door\":\"tailscale\"}"
capture env HASEEN_SYSROOT="$root" haseen console claim --reset --door drivetek-connect --dry-run
assert_status "a reset only on this machine" 1 "$STATUS"
assert_contains "and says so" "$OUTPUT" "works on this machine only"
capture env HASEEN_SYSROOT="$root" haseen console claim --door lan --dry-run
assert_status "an unknown door is a usage error" 2 "$STATUS"
capture env HASEEN_SYSROOT="$root" haseen console claim
assert_status "a fixture tree only dry-runs" 1 "$STATUS"
assert_contains "and says so" "$OUTPUT" "works on the live machine only"
capture env HASEEN_SYSROOT="$root" haseen console claim --nope
assert_status "an unknown flag is a usage error" 2 "$STATUS"
assert_contains "with the usage" "$OUTPUT" "Usage: haseen console claim [--reset]"
claim_root="$SANDBOX/claim-root"
cp -a "$FIXTURES/cachyos-grub-plain" "$claim_root"
capture env HASEEN_SYSROOT="$claim_root" haseen console claim --dry-run
assert_status "no claim before the console is installed" 1 "$STATUS"
assert_contains "and the way to install it" "$OUTPUT" "haseen layer apply console"
report() { (source "$HASEEN_PATH/lib/common.sh" && source "$HASEEN_PATH/lib/console.sh" && console_claim_report "$@"); }
capture report '{"code":"AB12-CD34-EF56","mode":"claim","expires":1796983245}'
assert_status "a code is reported" 0 "$STATUS"
assert_contains "the code itself" "$OUTPUT" "    AB12-CD34-EF56"
assert_contains "what it does" "$OUTPUT" "This code claims this machine."
assert_contains "where to type it" "$OUTPUT" "Open http://localhost:8743 and enter it."
capture report '{"code":"AB12-CD34-EF56","mode":"reset","expires":1796983245}'
assert_contains "a reset says so" "$OUTPUT" "replaces every passkey and signs everyone out"
capture report '{"code":"AB12-CD34-EF56","mode":"add","expires":1796983245}' https://box.tail0.ts.net:8743
assert_contains "a door's code names its address" "$OUTPUT" "Open https://box.tail0.ts.net:8743 and enter it."
for bad in '{"mode":"claim"}' '{"code":"<b>x</b>","mode":"claim"}' 'not json' ''; do
    capture report "$bad"
    assert_status "no code is reported from ${bad@Q}" 1 "$STATUS"
done

capture env HASEEN_SYSROOT="$root" haseen console status
assert_status "haseen console status agrees" 0 "$STATUS"
assert_contains "and lists the units" "$OUTPUT" "ok: haseen-console.socket enabled"
assert_dry_pure "console status in a sysroot runs nothing" "$OUTPUT"

echo '# changed by hand' >>"$root/etc/systemd/system/haseen-console.service"
console_layer status
assert_status "status: a unit that is not this haseen's degrades" 2 "$STATUS"
assert_contains "and says so" "$OUTPUT" "missing: haseen-console.service is not this haseen's"

# --- haseen console door (parts 3 and 4) -------------------------------------------
# tailscale status --json as tailscaled gives it; the addresses are built
# from octets, since the privacy scan refuses dotted tailnet addresses.
ts_self="$(printf '%d.%d.1.1' 100 100)"
ts_status() { # STATE CERT-DOMAIN USER-LOGIN [TAG]
    jq -n --arg s "$1" --arg c "$2" --arg l "$3" --arg t "${4:-}" --arg ip "$ts_self" '{
        BackendState: $s, CertDomains: (if $c == "" then null else [$c] end),
        Self: {DNSName: "box.tail0.ts.net.", ID: "n1", UserID: 7, TailscaleIPs: [$ip, "fd7a:115c:a1e0::1"],
               Tags: (if $t == "" then null else [$t] end)},
        User: (if $l == "" then {} else {"7": {LoginName: $l}} end)}' >"$SANDBOX/ts-status.json"
}
stub tailscale 'if [ "$1 $2" = "status --json" ]; then cat "'"$SANDBOX"'/ts-status.json"; else echo "STUB-CALLED: tailscale $*" >&2; exit 97; fi'
door() { capture env HASEEN_SYSROOT="$root" DRY_RUN=true haseen console door "$@"; }

ts_status Running box.tail0.ts.net owner@github
door tailscale
assert_status "the Tailscale door opens (dry run)" 0 "$STATUS"
assert_dry_pure "door tailscale" "$OUTPUT"
assert_contains "installs its socket" "$OUTPUT" \
    "DRYRUN: sudo install -Dm0644 $HASEEN_PATH/systemd/system/haseen-console-tailscale.socket /etc/systemd/system/haseen-console-tailscale.socket"
assert_contains "writes the web half's drop-in" "$OUTPUT" "DRYRUN: write /etc/systemd/system/haseen-console.service.d/door-tailscale.conf (mode 0644)"
assert_contains "with the socket" "$OUTPUT" "| Sockets=haseen-console-tailscale.socket"
assert_contains "the name and port" "$OUTPUT" '| Environment="HASEEN_CONSOLE_TAILSCALE_HOST=box.tail0.ts.net:8743"'
assert_contains "the machine's Tailscale user" "$OUTPUT" '| Environment="HASEEN_CONSOLE_TAILSCALE_LOGIN=owner@github"'
assert_contains "and its own addresses, for the self-node check" "$OUTPUT" "| Environment=\"HASEEN_CONSOLE_TAILSCALE_SELF=$ts_self,fd7a:115c:a1e0::1\""
assert_contains "enables the socket" "$OUTPUT" "DRYRUN: sudo systemctl enable --now haseen-console-tailscale.socket"
assert_contains "restarts the web half onto it" "$OUTPUT" "DRYRUN: sudo systemctl restart haseen-console.service"
assert_contains "and serves it on the tailnet" "$OUTPUT" \
    "DRYRUN: sudo tailscale serve --bg --https=8743 unix:/run/haseen-console/tailscale.sock"
assert_not_contains "never funnel" "$OUTPUT" "funnel"
door tailscale --port 443 --login other@github
assert_contains "port 443 is the bare name" "$OUTPUT" '| Environment="HASEEN_CONSOLE_TAILSCALE_HOST=box.tail0.ts.net"'
assert_contains "--login picks the owner" "$OUTPUT" '| Environment="HASEEN_CONSOLE_TAILSCALE_LOGIN=other@github"'
ts_status Stopped box.tail0.ts.net owner@github
door tailscale
assert_status "Tailscale down" 1 "$STATUS"
assert_contains "says so" "$OUTPUT" "Tailscale is not up"
ts_status Running "" owner@github
door tailscale
assert_status "no HTTPS certificates" 1 "$STATUS"
assert_contains "says where to turn them on" "$OUTPUT" "turn on HTTPS in the Tailscale admin console"
ts_status Running box.tail0.ts.net ""
door tailscale
assert_status "a machine without a user needs --login" 1 "$STATUS"
assert_contains "and says so" "$OUTPUT" "give --login"
ts_status Running box.tail0.ts.net tagged-devices tag:server
door tailscale
assert_status "a tagged machine needs --login" 1 "$STATUS"
assert_contains "and says it is tagged" "$OUTPUT" "this machine is tagged"
door tailscale --login owner@github
assert_status "and takes one" 0 "$STATUS"
ts_status Running box.tail0.ts.net owner@github
for bad in 'a b' 'a"b' 'x%y'; do
    door tailscale --login "$bad"
    assert_status "--login ${bad@Q} is refused" 1 "$STATUS"
done
door tailscale --port 0
assert_status "--port 0 is refused" 1 "$STATUS"
door tailscale --off
assert_status "closing a door that is not open is fine" 0 "$STATUS"
assert_not_contains "and leaves tailscale serve alone" "$OUTPUT" "tailscale serve"
capture env HASEEN_SYSROOT="$root" haseen console door tailscale
assert_status "a fixture tree only dry-runs" 1 "$STATUS"

# The Drivetek Connect door: the command asks the helper (plan 289), as the
# Overview does; a dry run shows the request, never the secret.
door drivetek-connect --name Console-Box.Example.org --user-id u_owner --overlay 10.90.128.0/24
assert_status "the Drivetek Connect door opens (dry run)" 0 "$STATUS"
assert_contains "through the helper" "$OUTPUT" "door.drivetek-connect.open -"
assert_contains "the name, lowercase" "$OUTPUT" '"name":"console-box.example.org"'
assert_contains "the owner's user id" "$OUTPUT" '"user_id":"u_owner"'
assert_contains "the overlay" "$OUTPUT" '"overlay":"10.90.128.0/24"'
assert_not_contains "no connector asked" "$OUTPUT" '"connector"'
door drivetek-connect --name console-box.example.org
assert_status "no user id" 1 "$STATUS"
door drivetek-connect --name box --user-id u
assert_status "a name without a domain" 1 "$STATUS"
for bad in console-box.example.org:0 console-box.example.org:99999 console-box.example.org:00443; do
    door drivetek-connect --name "$bad" --user-id u
    assert_status "--name $bad is refused, as the web half would" 1 "$STATUS"
done
door drivetek-connect --name console-box.example.org --user-id u --overlay nope
assert_status "an overlay that is not a range" 1 "$STATUS"
# The connector (plans 280 and 289): its secret on standard input, never an
# argument, and never printed.
connector=(drivetek-connect --name console-box.example.org --user-id u_owner --connector
    --endpoint https://connect.example.org/ --site-id abc123 --grant owner@example.org)
door "${connector[@]}" <<<"s3cretSiteKey9"
assert_status "the connector is asked for (dry run)" 0 "$STATUS"
assert_contains "newt's download starts first, on its own" "$OUTPUT" "call door.newt.fetch"
assert_contains "the site, the server without its slash, the grant" "$OUTPUT" \
    '"connector":{"endpoint":"https://connect.example.org","site_id":"abc123","secret":"(withheld)","grant":"owner@example.org"}'
assert_not_contains "the secret is never printed" "$OUTPUT" "s3cretSiteKey9"
assert_not_contains "nor in the helper's command line" "$OUTPUT" "secret\":\"s3"
assert_not_contains "no AUR build any more" "$OUTPUT" "newt-bin"
door "${connector[@]}" <<<"short"
assert_status "a secret that is not one is refused" 1 "$STATUS"
assert_not_contains "before the helper is asked" "$OUTPUT" "door.drivetek-connect.open"
for bad in "--endpoint http://connect.example.org" "--endpoint https://x/../y" "--site-id a-b" "--grant owner" '--grant a"b@example.org'; do
    read -r flag value <<<"$bad"
    door "${connector[@]}" "$flag" "$value" <<<"s3cretSiteKey9"
    assert_status "$bad is refused" 1 "$STATUS"
done
# --off with haseen's connector (its unit enabled): no prompt is needed.
mkdir -p "$root/etc/systemd/system/multi-user.target.wants"
ln -s ../haseen-console-newt.service "$root/etc/systemd/system/multi-user.target.wants/"
DRY_RUN=true console_layer apply
assert_contains "an old connector is told to fetch newt's release" "$OUTPUT" "open the Drivetek Connect door again from the console's Overview"
door drivetek-connect --off </dev/null
assert_status "the connector goes with --off" 0 "$STATUS"
assert_contains "the helper closes it" "$OUTPUT" "door.drivetek-connect.close -"
assert_not_contains "no prompt about the resource" "$OUTPUT" "Is the Drivetek Connect resource removed?"
capture env HASEEN_SYSROOT="$root" haseen console door
assert_contains "the listing names the connector" "$OUTPUT" "newt is not in /var/lib/haseen-console-connector"
DRY_RUN=true console_layer remove
assert_contains "removing the layer removes the connector too" "$OUTPUT" "DRYRUN: sudo systemctl disable --now haseen-console-newt.service"
assert_contains "and its credentials" "$OUTPUT" "DRYRUN: sudo rm -f /etc/haseen/console/newt.env /etc/haseen/console/drivetek-connect-blueprint.yaml"
assert_contains "and Claude Code's CPA drop-in" "$OUTPUT" "DRYRUN: sudo rm -f /etc/claude-code/managed-settings.d/50-haseen-cpa.json"
rm -f "$root/etc/systemd/system/multi-user.target.wants/haseen-console-newt.service"
door drivetek-connect --off </dev/null
assert_status "closing a door that is not open is fine" 0 "$STATUS"
assert_contains "and says so" "$OUTPUT" "the Drivetek Connect door is not open"
unit="$(cat "$REPO/share/haseen/systemd/system/haseen-console-newt.service")"
assert_contains "newt holds no capability" "$unit" $'\nCapabilityBoundingSet=\n'
assert_contains "it runs the release the helper keeps" "$unit" $'\nExecStart=/var/lib/haseen-console-connector/newt\n'
assert_contains "and only once it is there" "$unit" $'\nConditionPathIsExecutable=/var/lib/haseen-console-connector/newt\n'
assert_contains "and reads its blueprint as a credential" "$unit" "LoadCredential=blueprint.yaml:/etc/haseen/console/drivetek-connect-blueprint.yaml"
door sideways
assert_status "an unknown door is a usage error" 2 "$STATUS"

# An open door, as the command leaves it.
mkdir -p "$root/etc/systemd/system/haseen-console.service.d"
printf '[Service]\nSockets=haseen-console-tailscale.socket\nEnvironment="HASEEN_CONSOLE_TAILSCALE_HOST=box.tail0.ts.net:9443"\n' \
    >"$root/etc/systemd/system/haseen-console.service.d/door-tailscale.conf"
ln -s ../haseen-console-tailscale.socket "$root/etc/systemd/system/sockets.target.wants/"
capture env HASEEN_SYSROOT="$root" haseen console door
assert_status "the doors are listed" 0 "$STATUS"
assert_contains "with their address" "$OUTPUT" "ok: door tailscale open: https://box.tail0.ts.net:9443"
console_layer status
assert_contains "status shows it too" "$OUTPUT" "ok: door tailscale open"
assert_not_contains "instead of none" "$OUTPUT" "none open"
door tailscale
assert_contains "opening again on another port clears the old one" "$OUTPUT" "DRYRUN: sudo tailscale serve --https=9443 off"
assert_contains "before serving the new one" "$OUTPUT" "DRYRUN: sudo tailscale serve --bg --https=8743"
door tailscale --off
assert_status "the Tailscale door closes (dry run)" 0 "$STATUS"
assert_contains "stops serving its own port" "$OUTPUT" "DRYRUN: sudo tailscale serve --https=9443 off"
assert_contains "disables the socket" "$OUTPUT" "DRYRUN: sudo systemctl disable --now haseen-console-tailscale.socket"
assert_contains "removes the drop-in and the unit" "$OUTPUT" \
    "DRYRUN: sudo rm -f /etc/systemd/system/haseen-console.service.d/door-tailscale.conf /etc/systemd/system/haseen-console-tailscale.socket"
DRY_RUN=true console_layer remove
assert_contains "removing the layer closes the door first" "$OUTPUT" "DRYRUN: sudo tailscale serve --https=9443 off"
rm -f "$root/etc/systemd/system/haseen-console.service.d/door-tailscale.conf" "$root/etc/systemd/system/sockets.target.wants/haseen-console-tailscale.socket"
stub tailscale 'echo "STUB-CALLED: tailscale $*" >&2; exit 97'

DRY_RUN=true console_layer remove
assert_status "remove dry-run succeeds" 0 "$STATUS"
assert_dry_pure "remove" "$OUTPUT"
assert_contains "stops and disables all four" "$OUTPUT" \
    "DRYRUN: sudo systemctl disable --now haseen-console-helper.socket haseen-console.socket haseen-console-v6.socket haseen-console-recover.service haseen-console-helper.service haseen-console.service"
assert_contains "removes the units and the sysusers file" "$OUTPUT" \
    "DRYRUN: sudo rm -f /etc/systemd/system/haseen-console-helper.socket /etc/systemd/system/haseen-console-helper.service /etc/systemd/system/haseen-console.socket /etc/systemd/system/haseen-console-v6.socket /etc/systemd/system/haseen-console.service /etc/systemd/system/haseen-console-recover.service /etc/systemd/system/haseen-console-drivetek-connect.socket /etc/systemd/system/haseen-console-newt.service /etc/sysusers.d/haseen-console.conf /etc/systemd/system/service.d/10-haseen-console-env.conf /var/lib/haseen-console-connector/newt"
assert_not_contains "and keeps the audit log" "$OUTPUT" "rm -rf"
assert_contains "saying so" "$OUTPUT" "/var/lib/haseen-console (audit log)"

# --- the door's old names (plan 303) ------------------------------------------------
# A machine whose door was opened as "pangolin": the helper's drop-in under
# the old names, the old socket enabled, and a connector. Applying moves it
# all to the new names; the drop-in comes out as the helper writes it now
# (drivetek_connect::tests::the_files_say_what_the_command_wrote holds the
# same text).
old_root="$SANDBOX/old-door"
cp -a "$root" "$old_root"
sd="$old_root/etc/systemd/system"
mkdir -p "$sd/haseen-console.service.d" "$sd/sockets.target.wants" "$sd/multi-user.target.wants"
printf '%s\n' "# Written by the haseen console's helper (plans 275 and 289): the Overview" \
    '# or `haseen console door pangolin` closes the door and removes it.' \
    '[Unit]' 'Wants=haseen-console-pangolin.socket' 'After=haseen-console-pangolin.socket' '' \
    '[Service]' 'Sockets=haseen-console-pangolin.socket' \
    'Environment="HASEEN_CONSOLE_PANGOLIN_HOST=console-luna.example.org"' \
    'Environment="HASEEN_CONSOLE_PANGOLIN_USER_ID=u_123"' \
    'Environment="HASEEN_CONSOLE_PANGOLIN_OVERLAY=10.90.128.0/24"' >"$sd/haseen-console.service.d/door-pangolin.conf"
printf '[Socket]\nListenStream=127.0.0.1:8744\n' >"$sd/haseen-console-pangolin.socket"
ln -s ../haseen-console-pangolin.socket "$sd/sockets.target.wants/"
ln -s ../haseen-console-newt.service "$sd/multi-user.target.wants/"
capture env HASEEN_SYSROOT="$old_root" DRY_RUN=true bash -c 'source "$HASEEN_PATH/lib/layers.sh"; layer_run_apply console'
assert_status "the old door's apply succeeds (dry run)" 0 "$STATUS"
assert_dry_pure "old door apply" "$OUTPUT"
assert_contains "says what moves" "$OUTPUT" "the console's Pangolin door is called Drivetek Connect now (plan 303)"
assert_contains "the drop-in under its new name, as the helper writes it now" "$OUTPUT" "DRYRUN: write /etc/systemd/system/haseen-console.service.d/door-drivetek-connect.conf (mode 0644):
    | # Written by the haseen console's helper (plans 275 and 289): the Overview
    | # or \`haseen console door drivetek-connect\` closes the door and removes it.
    | [Unit]
    | Wants=haseen-console-drivetek-connect.socket
    | After=haseen-console-drivetek-connect.socket
    | 
    | [Service]
    | Sockets=haseen-console-drivetek-connect.socket
    | Environment=\"HASEEN_CONSOLE_DRIVETEK_CONNECT_HOST=console-luna.example.org\"
    | Environment=\"HASEEN_CONSOLE_DRIVETEK_CONNECT_USER_ID=u_123\"
    | Environment=\"HASEEN_CONSOLE_DRIVETEK_CONNECT_OVERLAY=10.90.128.0/24\""
assert_contains "the old drop-in goes" "$OUTPUT" "DRYRUN: sudo rm -f /etc/systemd/system/haseen-console.service.d/door-pangolin.conf"
assert_contains "the old socket stops" "$OUTPUT" "DRYRUN: sudo systemctl disable --now haseen-console-pangolin.socket"
assert_contains "and its unit goes" "$OUTPUT" "DRYRUN: sudo rm -f /etc/systemd/system/haseen-console-pangolin.socket"
assert_contains "the blueprint moves, if root finds it" "$OUTPUT" "DRYRUN: sudo mv -f -T /etc/haseen/console/pangolin-blueprint.yaml /etc/haseen/console/drivetek-connect-blueprint.yaml"
assert_contains "the new socket starts" "$OUTPUT" "DRYRUN: sudo systemctl enable --now haseen-console-drivetek-connect.socket"
assert_contains "and newt restarts onto the new path" "$OUTPUT" "DRYRUN: sudo systemctl try-restart haseen-console-newt.service"
assert_contains "after the units are written" "$(sed -n '/write \/etc\/systemd\/system\/haseen-console-newt.service/,$p' <<<"$OUTPUT")" "enable --now haseen-console-drivetek-connect.socket"
DRY_RUN=true console_layer apply
assert_not_contains "a machine without the old names moves nothing" "$OUTPUT" "Pangolin"
assert_not_contains "and starts no door" "$OUTPUT" "enable --now haseen-console-drivetek-connect.socket"
capture env HASEEN_SYSROOT="$old_root" DRY_RUN=true bash -c 'source "$HASEEN_PATH/lib/layers.sh"; layer_run_remove console'
assert_status "the old door's remove succeeds (dry run)" 0 "$STATUS"
assert_contains "removing stops the old socket" "$OUTPUT" "DRYRUN: sudo systemctl disable --now haseen-console-pangolin.socket"
assert_contains "and its drop-in" "$OUTPUT" "DRYRUN: sudo rm -f /etc/systemd/system/haseen-console.service.d/door-pangolin.conf"
assert_contains "and the old blueprint" "$OUTPUT" "/etc/haseen/console/pangolin-blueprint.yaml"
migration="$(compgen -G "$REPO/share/haseen/migrations/*-drivetek-connect-console.sh")"
assert_contains "a migration applies the console again on update" "$(cat "$migration")" "layer_run_apply console"
capture env HASEEN_SYSROOT="$old_root" HASEEN_MIGRATION=x DRY_RUN=true bash -Eeuo pipefail -c 'source "$HASEEN_PATH/lib/common.sh"; source "$1"' _ "$migration"
assert_status "the migration runs (dry run)" 0 "$STATUS"

# --- the units' fences (plan 275) ------------------------------------------------
ts_socket="$(cat "$UNITS/haseen-console-tailscale.socket")"
dc_socket="$(cat "$UNITS/haseen-console-drivetek-connect.socket")"
for line in "ListenStream=/run/haseen-console/tailscale.sock" "SocketUser=root" "SocketGroup=root" "SocketMode=0600" \
    "FileDescriptorName=tailscale" "Service=haseen-console.service"; do
    assert_contains "tailscale socket: $line" "$ts_socket" $'\n'"$line"$'\n'
done
for line in "ListenStream=127.0.0.1:8744" "FileDescriptorName=drivetek-connect" "Service=haseen-console.service" "IPAddressDeny=any"; do
    assert_contains "drivetek-connect socket: $line" "$dc_socket" $'\n'"$line"$'\n'
done
helper_unit="$(cat "$UNITS/haseen-console-helper.service")"
web_unit="$(cat "$UNITS/haseen-console.service")"
socket_unit="$(cat "$UNITS/haseen-console-helper.socket")"
web_socket="$(cat "$UNITS/haseen-console.socket")"
web_v6_socket="$(cat "$UNITS/haseen-console-v6.socket")"
assert_contains "systemd holds the loopback port" "$web_socket" $'\n'"ListenStream=127.0.0.1:8743"$'\n'
assert_not_contains "and only that address" "$web_socket" "ListenStream=[::1]"
assert_contains "::1, where localhost goes first, has a unit of its own" "$web_v6_socket" $'\n'"ListenStream=[::1]:8743"$'\n'
assert_contains "only there" "$web_v6_socket" $'\n'"BindIPv6Only=ipv6-only"$'\n'
assert_contains "bound even with IPv6 off" "$web_v6_socket" $'\n'"FreeBind=yes"$'\n'
assert_contains "for the same service" "$web_v6_socket" $'\n'"Service=haseen-console.service"$'\n'
assert_contains "127.0.0.1 is required" "$web_unit" $'\n'"Requires=haseen-console.socket"$'\n'
assert_contains "::1 only wanted" "$web_unit" $'\n'"Wants=haseen-console-v6.socket"$'\n'
assert_not_contains "never required" "$web_unit" "Requires=haseen-console-v6.socket"
assert_contains "the service takes both" "$web_unit" $'\n'"Sockets=haseen-console.socket haseen-console-v6.socket"$'\n'
assert_contains "and only loopback reaches it" "$web_socket" $'\n'"IPAddressDeny=any"$'\n'
assert_contains "the web half starts from it" "$web_unit" $'\n'"Requires=haseen-console.socket"$'\n'
assert_not_contains "and binds nothing itself" "$web_unit" "--listen"
assert_contains "the socket is root:haseen-console" "$socket_unit" "SocketGroup=haseen-console"
assert_contains "mode 0660" "$socket_unit" "SocketMode=0660"
recover_unit="$(cat "$UNITS/haseen-console-recover.service")"
for line in "Before=sshd.service multi-user.target" "Type=oneshot" "CapabilityBoundingSet=" "PrivateNetwork=yes" \
    "ConditionDirectoryNotEmpty=/var/lib/haseen-console/pending"; do
    assert_contains "recover: $line" "$recover_unit" $'\n'"$line"$'\n'
done
assert_contains "the helper may read 0700 homes, for fingerprints" "$helper_unit" $'\n'"CapabilityBoundingSet=CAP_DAC_READ_SEARCH"$'\n'
for line in "NoNewPrivileges=yes" "ProtectSystem=strict" "PrivateNetwork=yes" \
    "IPAddressDeny=any" "RestrictAddressFamilies=AF_UNIX" "SystemCallFilter=@system-service" \
    "ReadWritePaths=/etc/haseen/console" "ConfigurationDirectoryMode=0700"; do
    assert_contains "helper: $line" "$helper_unit" $'\n'"$line"$'\n'
done
assert_eq "the helper's filter: no privileged calls but setgroups, which sshd makes and which fails without CAP_SETGID" \
    $'SystemCallFilter=@system-service\nSystemCallFilter=~@privileged @resources\nSystemCallFilter=setgroups' "$(grep '^SystemCallFilter=' <<<"$helper_unit")"
assert_eq "and no capability that would make it work" "CapabilityBoundingSet=CAP_DAC_READ_SEARCH" \
    "$(grep '^CapabilityBoundingSet=' <<<"$helper_unit")"
assert_not_contains "the helper has no User= (root)" "$helper_unit" "User="
assert_eq "it writes its own directory, SSH's drop-ins, Samba's folder and the variables' files, nothing else" \
    $'ReadWritePaths=/etc/haseen/console\nReadWritePaths=-/etc/ssh/sshd_config.d\nReadWritePaths=-/etc/samba\nReadWritePaths=-/etc/profile.d -/etc/environment.d -/etc/environment -/etc/xdg/uwsm/env-hyprland.d\nReadWritePaths=-/etc/cpa -/etc/claude-code/managed-settings.d\nReadWritePaths=-/etc/systemd/system/haseen-console.service.d -/var/lib/haseen-console-connector' "$(grep '^ReadWritePaths=' <<<"$helper_unit")"
assert_contains "it reads home only to show key fingerprints" "$helper_unit" $'\n'"ProtectHome=read-only"$'\n'
assert_not_contains "and never writes it" "$helper_unit" "ProtectHome=no"
for line in "User=haseen-console" "IPAddressAllow=localhost" "IPAddressDeny=any" "CapabilityBoundingSet=" \
    "NoNewPrivileges=yes" "ProtectSystem=strict"; do
    assert_contains "web: $line" "$web_unit" $'\n'"$line"$'\n'
done

# --- only a root-owned binary goes into a root unit (plan 275's review) ----------
trusted() { (source "$HASEEN_PATH/lib/common.sh" && source "$HASEEN_PATH/lib/console.sh" && console_trusted_binary "$1") && echo yes || echo no; }
assert_eq "a root-owned system binary is trusted" yes "$(trusted /usr/bin/env)"
assert_eq "a binary in a user's tree is not" no "$(trusted "$bins/haseen-console-helper")"
assert_eq "nor a missing one" no "$(trusted "$SANDBOX/absent")"
ln -s "$bins/haseen-console-helper" "$SANDBOX/link-helper"
assert_eq "nor a link to a user's file" no "$(trusted "$SANDBOX/link-helper")"
# Outside a fixture tree the stand-in variables are ignored: the layer checks
# the tree's own binaries, which a test checkout never has root-owned.
capture env -u HASEEN_SYSROOT DRY_RUN=true bash -c 'source "$HASEEN_PATH/lib/common.sh"; source "$HASEEN_PATH/lib/console.sh"; echo "$CONSOLE_HELPER_BIN"'
assert_eq "the live machine uses the tree's helper" "$HASEEN_PATH/sidecar/haseen-console-helper" "$OUTPUT"

# install.sh stamps the installed tree's version with the merge count; the
# binaries carry the plain version (plan 275's review).
version_ok() { (source "$HASEEN_PATH/lib/common.sh" && source "$HASEEN_PATH/lib/console.sh" && console_version_ok "$1" "$2") && echo yes || echo no; }
printf '#!/bin/sh\necho 0.2.5\n' >"$SANDBOX/v025"
chmod +x "$SANDBOX/v025"
assert_eq "a binary of 0.2.5 suits a tree stamped 0.2.5+123" yes "$(version_ok "$SANDBOX/v025" 0.2.5+123)"
assert_eq "and an unstamped 0.2.5" yes "$(version_ok "$SANDBOX/v025" 0.2.5)"
assert_eq "not 0.2.6" no "$(version_ok "$SANDBOX/v025" 0.2.6+1)"
assert_eq "nor a binary that does not answer" no "$(version_ok "$SANDBOX/absent" 0.2.5)"

# --- the console's own download (plan 275) ---------------------------------------
# Every release before the console's lacks its binaries: the sidecar and the
# palette must still install from it.
stub curl 'exec /usr/bin/curl "$@"'
stub cargo 'exit 1'
rel="$SANDBOX/release"
mkdir -p "$rel"
case "$(uname -m)" in
aarch64 | arm64) arch=arm64 ;;
*) arch=amd64 ;;
esac
for n in haseen-sidecar haseen-palette; do
    printf '#!/bin/sh\necho %s\n' "$n" >"$rel/$n-linux-$arch"
done
chmod +x "$rel"/*
(cd "$rel" && sha256sum haseen-*-linux-* >SHA256SUMS)
capture env HASEEN_SIDECAR_URL="file://$rel" HASEEN_BUILD_WOOTINGD=0 "$REPO/tools/build-sidecar.sh" "$SANDBOX/out/haseen-sidecar"
assert_status "a release without the console still installs" 0 "$STATUS"
assert_eq "the sidecar arrives" "haseen-sidecar" "$("$SANDBOX/out/haseen-sidecar")"
assert_eq "the palette too" "haseen-palette" "$("$SANDBOX/out/haseen-palette")"
assert_contains "the console is named as missing" "$OUTPUT" "haseen-console haseen-console-helper not installed"
mkdir -p "$SANDBOX/stale"
printf '#!/bin/sh\necho old\n' >"$SANDBOX/stale/haseen-console-helper"
chmod +x "$SANDBOX/stale/haseen-console-helper"
capture env HASEEN_FETCH_SIDECAR=0 HASEEN_BUILD_SIDECAR=0 HASEEN_BUILD_WOOTINGD=0 "$REPO/tools/build-sidecar.sh" "$SANDBOX/stale/haseen-sidecar"
assert_eq "no build and no download removes an older helper" no "$([[ -e $SANDBOX/stale/haseen-console-helper ]] && echo yes || echo no)"
assert_eq "and not installed" no "$([[ -e $SANDBOX/out/haseen-console ]] && echo yes || echo no)"
if [[ $arch == amd64 ]]; then
    for n in haseen-console haseen-console-helper; do
        printf '#!/bin/sh\necho %s\n' "$n" >"$rel/$n-linux-$arch"
    done
    chmod +x "$rel"/*
    (cd "$rel" && sha256sum haseen-*-linux-* >SHA256SUMS)
    version="$(cat "$REPO/share/haseen/VERSION")"
    pins="$SANDBOX/pins"
    printf '# none for this version\n0.0.1 %064d haseen-console-linux-amd64\n' 0 >"$pins"
    capture env HASEEN_SIDECAR_URL="file://$rel" HASEEN_CONSOLE_PINS="$pins" HASEEN_BUILD_WOOTINGD=0 "$REPO/tools/build-sidecar.sh" "$SANDBOX/out1/haseen-sidecar"
    assert_status "a release whose console the tree does not pin still installs the rest" 0 "$STATUS"
    assert_contains "and says why the console is not" "$OUTPUT" "no pinned hash for haseen-console-linux-amd64 $version"
    assert_eq "the console is not installed" no "$([[ -e $SANDBOX/out1/haseen-console ]] && echo yes || echo no)"
    for n in haseen-console haseen-console-helper; do
        printf '%s %s %s\n' "$version" "$(sha256sum "$rel/$n-linux-$arch" | cut -d' ' -f1)" "$n-linux-$arch" >>"$pins"
    done
    capture env HASEEN_SIDECAR_URL="file://$rel" HASEEN_CONSOLE_PINS="$pins" HASEEN_BUILD_WOOTINGD=0 "$REPO/tools/build-sidecar.sh" "$SANDBOX/out2/haseen-sidecar"
    assert_status "a release with the console installs it" 0 "$STATUS"
    assert_eq "the web half" "haseen-console" "$("$SANDBOX/out2/haseen-console")"
    assert_eq "the helper" "haseen-console-helper" "$("$SANDBOX/out2/haseen-console-helper")"
    printf '#!/bin/sh\necho tampered\n' >"$rel/haseen-console-helper-linux-$arch"
    capture env HASEEN_SIDECAR_URL="file://$rel" HASEEN_CONSOLE_PINS="$pins" HASEEN_BUILD_WOOTINGD=0 HASEEN_BUILD_SIDECAR=0 "$REPO/tools/build-sidecar.sh" "$SANDBOX/out3/haseen-sidecar"
    assert_contains "a tampered helper is refused" "$OUTPUT" "does not match its SHA256SUMS"
    assert_eq "and nothing is installed" no "$([[ -e $SANDBOX/out3/haseen-console-helper ]] && echo yes || echo no)"
    # A release replaced whole, sums and all, still fails the tree's pin.
    (cd "$rel" && sha256sum haseen-*-linux-* >SHA256SUMS)
    capture env HASEEN_SIDECAR_URL="file://$rel" HASEEN_CONSOLE_PINS="$pins" HASEEN_BUILD_WOOTINGD=0 HASEEN_BUILD_SIDECAR=0 "$REPO/tools/build-sidecar.sh" "$SANDBOX/out4/haseen-sidecar"
    assert_contains "a release replaced with its sums fails the pin" "$OUTPUT" "WARNING: haseen-console-helper-linux-amd64 does not match the hash pinned in this tree"
    assert_status "loudly, without stopping the rest of an update" 0 "$STATUS"
    assert_eq "and nothing is installed" no "$([[ -e $SANDBOX/out4/haseen-console-helper ]] && echo yes || echo no)"
fi
rm -f "$SANDBOX/stubs/cargo"
stub curl 'echo "STUB-CALLED: curl $*" >&2; exit 97'

# --- the crate -------------------------------------------------------------------
required() { # TOOL WHAT — a missing prerequisite: a skip, or a failure in CI
    echo "  skip: $1 missing; $2" >&2
    [[ ${HASEEN_REQUIRE_ENGINE:-0} != 1 ]] || assert_eq "console: required $1 prerequisite" available unavailable
}
# A rustup proxy with no toolchain is on PATH and does not run: no cargo.
if ! command -v cargo >/dev/null || ! cargo --version >/dev/null 2>&1; then
    required cargo "haseen console not built or tested"
    return 0 2>/dev/null || exit 0
fi
export CARGO_HOME="$OUT/cargo-home" CARGO_TARGET_DIR="$OUT/console-target"
VERSION="$(cat "$HASEEN_PATH/VERSION")"
capture env HASEEN_VERSION="$VERSION" cargo test --locked --quiet --manifest-path "$CRATE/Cargo.toml"
assert_status "cargo test --locked passes" 0 "$STATUS"
assert_not_contains "no failed Rust test" "$OUTPUT" "FAILED"
assert_contains "the unit tests ran" "$OUTPUT" "test result: ok. 103 passed; 0 failed"
assert_contains "the binaries' tests ran" "$OUTPUT" "test result: ok. 21 passed; 0 failed"
if cargo clippy --version >/dev/null 2>&1; then
    capture cargo clippy --locked --quiet --all-targets --manifest-path "$CRATE/Cargo.toml" -- -D warnings
    assert_status "clippy finds nothing" 0 "$STATUS"
fi
if cargo fmt --version >/dev/null 2>&1; then
    capture cargo fmt --check --manifest-path "$CRATE/Cargo.toml"
    assert_status "the crate is rustfmt-clean" 0 "$STATUS"
fi
# A new dependency is a decision for the plan, not a side effect.
assert_eq "the crate's dependencies" \
    '["bytes","getrandom","http-body-util","hyper","hyper-util","libc","p256","serde","serde_json","sha2","tokio"]' \
    "$(sed -n '/^\[dependencies\]/,/^\[/p' "$CRATE/Cargo.toml" | sed -n 's/^\([a-z0-9_-]*\) = .*/"\1"/p' | jq -sc .)"

capture env HASEEN_BUILD_SIDECAR=0 HASEEN_BUILD_WOOTINGD=0 HASEEN_FETCH_SIDECAR=0 "$REPO/tools/build-sidecar.sh" "$SANDBOX/built/haseen-sidecar"
assert_status "the console builds" 0 "$STATUS"
assert_eq "the web half knows the tree's version" "$VERSION" "$("$SANDBOX/built/haseen-console" --version)"
assert_eq "and so does the helper" "$VERSION" "$("$SANDBOX/built/haseen-console-helper" --version)"
# The helper writes haseen setup sshd's drop-in byte for byte (plan 276).
assert_eq "the helper's SSH drop-in is haseen setup sshd's" \
    "$(source "$HASEEN_PATH/lib/sshd.sh" && sshd_dropin_text)" "$("$SANDBOX/built/haseen-console-helper" --sshd-dropin)"
crate_files() { (cd "$CRATE" && find . -maxdepth 1 -not -name . -not -name target | LC_ALL=C sort | paste -sd" "); }
assert_eq "no build output in the tracked crate" "./Cargo.lock ./Cargo.toml ./newt-release.txt ./src ./static ./tests" "$(crate_files)"
