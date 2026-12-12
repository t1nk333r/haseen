# shellcheck shell=bash
# haseen:covers bin/haseen-setup-firewall bin/haseen-setup-sshd share/haseen/lib/firewall.sh share/haseen/lib/sshd.sh
# haseen:covers share/haseen/default/firewall/** share/haseen/layers/base/lib.sh
# haseen:covers share/haseen/lib/{packages,terminal}.sh share/haseen/layers/mobile/**
# haseen:covers tests/fixtures/firewall-ufw/** tests/fixtures/firewall-firewalld/**
# haseen:covers tests/fixtures/firewall-none/** tests/fixtures/mobile-plain/**
# haseen:covers tests/fixtures/firewall-ufw-*/** tests/fixtures/mobile-applied/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# `haseen setup firewall` (plan 251): named inbound profiles. ufw rules carry
# the comment haseen:<profile>, read back from user.rules/user6.rules for
# status and off; firewall.toml scopes them to interfaces and IPv4 networks;
# firewalld gets its service names and refuses a scope; no firewall is an
# error. Also `haseen setup sshd` and the mobile layer, which use the profiles.
sandbox firewall
export HASEEN_INLINE=1
UFW="$FIXTURES/firewall-ufw"
FWD="$FIXTURES/firewall-firewalld"
NONE="$FIXTURES/firewall-none"
TOML="$XDG_CONFIG_HOME/haseen/firewall.toml"
mkdir -p "${TOML%/*}"
fw() { capture env HASEEN_SYSROOT="$1" haseen setup firewall "${@:2}"; }

# empty_ufw — the ufw fixture with no rules at all.
EMPTY="$SANDBOX/ufw-empty"
cp -a "$UFW" "$EMPTY"
sed -i '/^### tuple ###/,/^-A /d' "$EMPTY/etc/ufw/user.rules" "$EMPTY/etc/ufw/user6.rules"

# --- list and the profile table ----------------------------------------------
fw "$UFW" list
assert_status "list" 0 "$STATUS"
for want in "kdeconnect  1714:1764/tcp 1714:1764/udp" "syncthing   22000/tcp 22000/udp 21027/udp" \
    "localsend   53317/tcp 53317/udp" "mdns        5353/udp" "mosh        60000:61000/udp" "ssh         22/tcp"; do
    assert_contains "list: $want" "$OUTPUT" "$want"
done
assert_not_contains "list: no Syncthing web UI" "$OUTPUT" "8384/tcp"
assert_not_contains "list: no STUN" "$OUTPUT" "3478"
assert_not_contains "list: no game ranges" "$OUTPUT" "27015"
capture haseen setup firewall --help
assert_status "--help" 0 "$STATUS"
assert_contains "--help names the scope file" "$OUTPUT" "firewall.toml"

# --- status: parsed from ufw's world-readable rule files ----------------------
fw "$UFW" status
assert_status "status" 0 "$STATUS"
assert_dry_pure "status" "$OUTPUT"
assert_contains "status: the firewall in charge" "$OUTPUT" "firewall: ufw"
assert_contains "status: haseen's kdeconnect rules are on" "$OUTPUT" "kdeconnect  on    anywhere"
assert_contains "status: syncthing off" "$OUTPUT" "syncthing   off"
assert_contains "status: an untagged 8384 rule is not a profile" "$OUTPUT" "localsend   off"
assert_contains "status: scoped ssh rules without that scope are stale" "$OUTPUT" "ssh         on    not the scope"
printf '# private\nlan = ["192.0.2.0/24"]\ninterfaces = ["tailscale0"]\n' >"$TOML"
fw "$UFW" status
assert_contains "status: with its scope, ssh is on there" "$OUTPUT" "ssh         on    tailscale0,192.0.2.0/24"
assert_contains "status: kdeconnect wide is stale under a scope" "$OUTPUT" "kdeconnect  on    not the scope"
rm -f "$TOML"

# --- on: unscoped, idempotent --------------------------------------------------
fw "$EMPTY" on syncthing localsend --dry-run
assert_status "on exit" 0 "$STATUS"
assert_dry_pure "on" "$OUTPUT"
assert_contains "on: syncthing by port, not app profile" "$OUTPUT" "DRYRUN: sudo ufw allow 22000/tcp comment haseen:syncthing"
assert_contains "on: syncthing udp" "$OUTPUT" "DRYRUN: sudo ufw allow 22000/udp comment haseen:syncthing"
assert_contains "on: syncthing discovery" "$OUTPUT" "DRYRUN: sudo ufw allow 21027/udp comment haseen:syncthing"
assert_contains "on: localsend tcp" "$OUTPUT" "DRYRUN: sudo ufw allow 53317/tcp comment haseen:localsend"
assert_contains "on: localsend udp" "$OUTPUT" "DRYRUN: sudo ufw allow 53317/udp comment haseen:localsend"
assert_not_contains "on: no reload needed for ufw" "$OUTPUT" "ufw reload"
fw "$EMPTY" on mdns mosh --dry-run
assert_contains "on: mdns" "$OUTPUT" "DRYRUN: sudo ufw allow 5353/udp comment haseen:mdns"
assert_contains "on: mosh range" "$OUTPUT" "DRYRUN: sudo ufw allow 60000:61000/udp comment haseen:mosh"
fw "$UFW" on kdeconnect --dry-run
assert_status "on twice exit" 0 "$STATUS"
assert_not_contains "on twice: no duplicate rule" "$OUTPUT" "ufw allow"
assert_contains "on twice: says so" "$OUTPUT" "kdeconnect already on"
fw "$EMPTY" on ssh --dry-run
assert_contains "on ssh unscoped" "$OUTPUT" "DRYRUN: sudo ufw allow 22/tcp comment haseen:ssh"
assert_contains "on ssh unscoped: says how to scope it" "$OUTPUT" "SSH is open from every network"
fw "$EMPTY" on nope --dry-run
assert_status "on: unknown profile" 1 "$STATUS"
fw "$EMPTY" on --dry-run
assert_status "on: no profile is a usage error" 2 "$STATUS"

# --- off: only haseen's rules, idempotent ------------------------------------
fw "$UFW" off kdeconnect ssh --dry-run
assert_status "off exit" 0 "$STATUS"
assert_dry_pure "off" "$OUTPUT"
assert_contains "off: kdeconnect tcp" "$OUTPUT" "DRYRUN: sudo ufw delete allow 1714:1764/tcp"
assert_contains "off: kdeconnect udp" "$OUTPUT" "DRYRUN: sudo ufw delete allow 1714:1764/udp"
assert_contains "off: the tailscale0 ssh rule" "$OUTPUT" "DRYRUN: sudo ufw delete allow in on tailscale0 to any port 22 proto tcp"
assert_contains "off: the LAN ssh rule" "$OUTPUT" "DRYRUN: sudo ufw delete allow from 192.0.2.0/24 to any port 22 proto tcp"
assert_eq "off: one delete per rule (v4 and v6 tuples are one rule)" 4 "$(grep -c 'ufw delete' <<<"$OUTPUT")"
assert_not_contains "off: the user's own 8384 rule stays" "$OUTPUT" "8384"
fw "$UFW" off mdns --dry-run
assert_status "off twice exit" 0 "$STATUS"
assert_not_contains "off twice: nothing deleted" "$OUTPUT" "ufw delete"
assert_contains "off twice: says so" "$OUTPUT" "mdns already off"

# --- scope: firewall.toml ------------------------------------------------------
cat >"$TOML" <<'EOF'
lan = ["192.0.2.0/24", "198.51.100.0/24"]   # trusted networks
interfaces = ["tailscale0"]

[localsend]
lan = ["203.0.113.0/24"]
EOF
fw "$EMPTY" on ssh localsend --dry-run
assert_status "scoped on" 0 "$STATUS"
assert_contains "scoped: per interface" "$OUTPUT" "DRYRUN: sudo ufw allow in on tailscale0 to any port 22 proto tcp comment haseen:ssh"
assert_contains "scoped: per network" "$OUTPUT" "DRYRUN: sudo ufw allow from 192.0.2.0/24 to any port 22 proto tcp comment haseen:ssh"
assert_contains "scoped: second network" "$OUTPUT" "DRYRUN: sudo ufw allow from 198.51.100.0/24 to any port 22 proto tcp comment haseen:ssh"
assert_not_contains "scoped: never wide" "$OUTPUT" "allow 22/tcp"
assert_contains "scoped: a section replaces the top level" "$OUTPUT" "DRYRUN: sudo ufw allow from 203.0.113.0/24 to any port 53317 proto udp comment haseen:localsend"
assert_not_contains "scoped: the section has no interfaces" "$OUTPUT" "in on tailscale0 to any port 53317"
# A scope narrowing wide rules adds the scoped ones before it drops the wide.
fw "$UFW" on kdeconnect --dry-run
first_add="$(grep -n 'ufw allow' <<<"$OUTPUT" | head -1 | cut -d: -f1)"
first_del="$(grep -n 'ufw delete' <<<"$OUTPUT" | head -1 | cut -d: -f1)"
((first_add < first_del)) && _pass || _fail "scoped: new rules before the wide ones go" "$OUTPUT"
assert_contains "scoped: the wide rule goes" "$OUTPUT" "DRYRUN: sudo ufw delete allow 1714:1764/tcp"
# firewalld has no per-rule sources: refuse rather than open wide.
fw "$FWD" on mosh --dry-run
assert_status "firewalld refuses a scoped profile" 1 "$STATUS"
assert_contains "firewalld: says why" "$OUTPUT" "will not open it to every network"
assert_not_contains "firewalld: opened nothing" "$OUTPUT" "DRYRUN"
printf '[mosh]\n' >>"$TOML"
fw "$FWD" on mosh --dry-run
assert_status "firewalld: an empty section opens it in the zone" 0 "$STATUS"
assert_contains "firewalld: mosh service" "$OUTPUT" "DRYRUN: sudo firewall-cmd --permanent --add-service=mosh"

# Strict validation: nothing from the file reaches ufw unchecked.
bad_toml() { # LABEL CONTENT NEEDLE
    printf '%s\n' "$2" >"$TOML"
    fw "$EMPTY" on ssh --dry-run
    assert_status "refused: $1" 1 "$STATUS"
    assert_contains "refused: $1 says why" "$OUTPUT" "$3"
    assert_not_contains "refused: $1 opens nothing" "$OUTPUT" "DRYRUN"
}
bad_toml "host bits set" 'lan = ["192.0.2.1/24"]' "host bits zero"
bad_toml "octet over 255" 'lan = ["192.0.2.256/32"]' "not an IPv4 network"
bad_toml "no prefix" 'lan = ["192.0.2.0"]' "not an IPv4 network"
bad_toml "anywhere" 'lan = ["0.0.0.0/0"]' "not an IPv4 network"
bad_toml "an option" 'lan = ["--force"]' "not an IPv4 network"
bad_toml "IPv6" 'lan = ["2001:db8::/32"]' "scope by interface"
bad_toml "shell in an interface" 'interfaces = ["eth0; reboot"]' "not an interface name"
bad_toml "interface alias" 'interfaces = ["eth0:1"]' "not an interface name"
bad_toml "interface too long" 'interfaces = ["abcdefghijklmnop"]' "not an interface name"
bad_toml "unknown key" 'ports = ["22/tcp"]' "expected lan"
bad_toml "not an array" 'lan = "192.0.2.0/24"' "one-line array"
bad_toml "unknown section" '[telnet]' "no profile named 'telnet'"
bad_toml "a trailing comma" 'lan = ["192.0.2.0/24",]' "one-line array"
bad_toml "a glob" 'interfaces = [*]' "one-line array"
rm -f "$TOML"

# --- firewalld --------------------------------------------------------------
fw "$FWD" status
assert_contains "firewalld status: the zone" "$OUTPUT" "firewall: firewalld (zone home)"
assert_contains "firewalld status: a service in the zone" "$OUTPUT" "kdeconnect  on"
assert_contains "firewalld status: half of localsend" "$OUTPUT" "localsend   part"
assert_contains "firewalld status: syncthing off" "$OUTPUT" "syncthing   off"
fw "$FWD" on syncthing localsend kdeconnect --dry-run
assert_status "firewalld on" 0 "$STATUS"
assert_dry_pure "firewalld on" "$OUTPUT"
assert_contains "firewalld: syncthing service" "$OUTPUT" "DRYRUN: sudo firewall-cmd --permanent --add-service=syncthing"
assert_contains "firewalld: localsend has no service, so its missing port" "$OUTPUT" "DRYRUN: sudo firewall-cmd --permanent --add-port=53317/udp"
assert_not_contains "firewalld: the port it has is not added again" "$OUTPUT" "add-port=53317/tcp"
assert_not_contains "firewalld: kdeconnect already there" "$OUTPUT" "add-service=kdeconnect"
assert_eq "firewalld: one reload" 1 "$(grep -c 'firewall-cmd --reload' <<<"$OUTPUT")"
assert_not_contains "firewalld: no ufw" "$OUTPUT" "ufw"
fw "$FWD" on kdeconnect --dry-run
assert_not_contains "firewalld on twice: no reload" "$OUTPUT" "DRYRUN"
fw "$FWD" off mosh --dry-run
assert_not_contains "firewalld off twice: nothing" "$OUTPUT" "DRYRUN"
fw "$FWD" off kdeconnect mdns --dry-run
assert_contains "firewalld off" "$OUTPUT" "DRYRUN: sudo firewall-cmd --permanent --remove-service=kdeconnect"
assert_contains "firewalld off mdns" "$OUTPUT" "DRYRUN: sudo firewall-cmd --permanent --remove-service=mdns"
assert_contains "firewalld off reloads" "$OUTPUT" "DRYRUN: sudo firewall-cmd --reload"

# --- the user's own rules are never replaced (review round 1) -----------------
LIMIT="$FIXTURES/firewall-ufw-limit-ssh"
BARE="$FIXTURES/firewall-ufw-bare-ssh"
LEGACY="$FIXTURES/firewall-ufw-legacy-kdeconnect"
# ufw replaces a rule that differs only in action or comment, so adding
# `allow 22/tcp` over a user's `limit 22/tcp` would turn it into haseen's.
fw "$LIMIT" on ssh --dry-run
assert_status "a user limit rule: on refuses" 1 "$STATUS"
assert_contains "a user limit rule: named" "$OUTPUT" 'your rule "limit 22/tcp"'
assert_contains "a user limit rule: how to remove it" "$OUTPUT" "sudo ufw delete limit 22/tcp"
assert_not_contains "a user limit rule: nothing added" "$OUTPUT" "DRYRUN"
# ufw deletes a rule's v4 and v6 tuples together: where haseen's tag is on
# one family and the user's untagged allow on the other, off leaves both.
SHARED="$SANDBOX/ufw-shared"
cp -a "$BARE" "$SHARED"
sed -i "s|^### tuple ### allow tcp 22 ::/0 any ::/0 in\$|& comment=$(printf 'haseen:ssh' | od -An -tx1 | tr -d ' \n')|" "$SHARED/etc/ufw/user6.rules"
grep -q 'comment=' "$SHARED/etc/ufw/user6.rules" || _fail "shared fixture: the v6 tuple carries haseen's tag" "sed did not match"
fw "$SHARED" off ssh --dry-run
assert_status "a shared key: off succeeds" 0 "$STATUS"
assert_not_contains "a shared key: off deletes nothing" "$OUTPUT" "DRYRUN: sudo ufw delete"
assert_contains "a shared key: off says why" "$OUTPUT" "shares its rule with one of yours"

fw "$LIMIT" on kdeconnect ssh --dry-run
assert_status "a conflict refuses the whole call" 1 "$STATUS"
assert_not_contains "a conflict refuses the whole call: kdeconnect untouched" "$OUTPUT" "DRYRUN"
fw "$LIMIT" status
assert_contains "status names the limit rule" "$OUTPUT" 'untagged rule "limit 22/tcp" matches ssh (on ssh refuses to replace it)'
assert_contains "status: ssh off" "$OUTPUT" "ssh         off"
fw "$LIMIT" off ssh --dry-run
assert_not_contains "off leaves the limit rule" "$OUTPUT" "DRYRUN"
printf 'interfaces = ["tailscale0"]\n' >"$TOML"
fw "$LIMIT" on ssh --dry-run
assert_status "a scope beside a limit rule is no conflict" 0 "$STATUS"
assert_contains "a scope beside a limit rule: the interface rule" "$OUTPUT" \
    "DRYRUN: sudo ufw allow in on tailscale0 to any port 22 proto tcp comment haseen:ssh"
rm -f "$TOML"

# A bare `allow 22/tcp` (the old setup sshd wrote one) is the user's.
fw "$BARE" on ssh --dry-run
assert_status "a user allow rule: on succeeds" 0 "$STATUS"
assert_not_contains "a user allow rule: not taken over" "$OUTPUT" "ufw allow"
assert_contains "a user allow rule: says it stays" "$OUTPUT" 'your own rule "allow 22/tcp" stays as it is'
fw "$BARE" status
assert_contains "status: bare rule, profile off" "$OUTPUT" "ssh         off"
assert_contains "status: names the bare rule" "$OUTPUT" "untagged rule \"allow 22/tcp\" matches ssh (not haseen's; sudo ufw delete allow 22/tcp removes it)"
fw "$BARE" off ssh --dry-run
assert_status "off beside a bare rule" 0 "$STATUS"
assert_not_contains "off: the bare rule is not deleted" "$OUTPUT" "DRYRUN"
assert_contains "off: names the bare rule" "$OUTPUT" 'untagged rule "allow 22/tcp" matches ssh'
printf 'lan = ["192.0.2.0/24"]\n' >"$TOML"
fw "$BARE" on ssh --dry-run
assert_status "scoped beside a bare rule" 0 "$STATUS"
assert_contains "scoped beside a bare rule: the scoped rule" "$OUTPUT" \
    "DRYRUN: sudo ufw allow from 192.0.2.0/24 to any port 22 proto tcp comment haseen:ssh"
assert_contains "scoped beside a bare rule: the wide rule is named" "$OUTPUT" \
    'ufw still allows "allow 22/tcp" from every network'
assert_contains "scoped beside a bare rule: and how to close it" "$OUTPUT" "To close it: sudo ufw delete allow 22/tcp"
assert_not_contains "scoped beside a bare rule: not deleted for the user" "$OUTPUT" "DRYRUN: sudo ufw delete"
rm -f "$TOML"

# Rules the old setup kdeconnect wrote ("KDE Connect") are haseen's.
fw "$LEGACY" status
assert_contains "legacy: status says so" "$OUTPUT" 'kdeconnect  on    rules from before plan 251'
fw "$LEGACY" off kdeconnect --dry-run
assert_status "legacy off" 0 "$STATUS"
assert_contains "legacy off: tcp" "$OUTPUT" "DRYRUN: sudo ufw delete allow 1714:1764/tcp"
assert_contains "legacy off: udp" "$OUTPUT" "DRYRUN: sudo ufw delete allow 1714:1764/udp"
assert_eq "legacy off: only kdeconnect's own tuples" 2 "$(grep -c 'ufw delete' <<<"$OUTPUT")"
assert_not_contains "legacy off: another port with that comment stays" "$OUTPUT" "8000"
fw "$LEGACY" on kdeconnect --dry-run
assert_status "legacy on" 0 "$STATUS"
assert_eq "legacy on: retagged by delete, then add" "DRYRUN: sudo ufw delete allow 1714:1764/tcp
DRYRUN: sudo ufw allow 1714:1764/tcp comment haseen:kdeconnect
DRYRUN: sudo ufw delete allow 1714:1764/udp
DRYRUN: sudo ufw allow 1714:1764/udp comment haseen:kdeconnect" "$(grep DRYRUN <<<"$OUTPUT")"
printf 'lan = ["192.0.2.0/24"]\n' >"$TOML"
fw "$LEGACY" on kdeconnect --dry-run
assert_contains "legacy scoped: the scoped rule" "$OUTPUT" \
    "DRYRUN: sudo ufw allow from 192.0.2.0/24 to any port 1714:1764 proto tcp comment haseen:kdeconnect"
assert_contains "legacy scoped: the old wide rule goes" "$OUTPUT" "DRYRUN: sudo ufw delete allow 1714:1764/tcp"
assert_not_contains "legacy scoped: no wide-rule warning for haseen's own" "$OUTPUT" "still allows"
rm -f "$TOML"

# --- lan and interfaces add up: one rule for each ------------------------------
printf 'lan = ["192.0.2.0/24"]\ninterfaces = ["tailscale0"]\n' >"$TOML"
fw "$EMPTY" on mdns --dry-run
assert_eq "lan + interfaces: two rules, either one admits (OR)" "DRYRUN: sudo ufw allow in on tailscale0 to any port 5353 proto udp comment haseen:mdns
DRYRUN: sudo ufw allow from 192.0.2.0/24 to any port 5353 proto udp comment haseen:mdns" "$(grep DRYRUN <<<"$OUTPUT")"
rm -f "$TOML"

# --- a rule file that cannot be read ------------------------------------------
cp -a "$UFW" "$SANDBOX/unreadable"
chmod 0000 "$SANDBOX/unreadable/etc/ufw/user6.rules"
if [[ ! -r $SANDBOX/unreadable/etc/ufw/user6.rules ]]; then
    fw "$SANDBOX/unreadable" off kdeconnect --dry-run
    assert_status "unreadable: off refuses" 1 "$STATUS"
    assert_contains "unreadable: off says which file" "$OUTPUT" "cannot read /etc/ufw/user6.rules"
    assert_not_contains "unreadable: off removes nothing" "$OUTPUT" "DRYRUN"
    fw "$SANDBOX/unreadable" on ssh --dry-run
    assert_status "unreadable: on refuses" 1 "$STATUS"
    assert_contains "unreadable: on says which file" "$OUTPUT" "cannot read /etc/ufw/user6.rules"
    assert_not_contains "unreadable: on adds nothing" "$OUTPUT" "DRYRUN"
    fw "$SANDBOX/unreadable" status
    assert_contains "unreadable: status warns" "$OUTPUT" "cannot read /etc/ufw/user6.rules"
fi
chmod 0644 "$SANDBOX/unreadable/etc/ufw/user6.rules"

# --- neither ------------------------------------------------------------------
fw "$NONE" on ssh --dry-run
assert_status "no firewall: on fails" 1 "$STATUS"
assert_contains "no firewall: says so" "$OUTPUT" "no ufw or firewalld"
assert_not_contains "no firewall: installs nothing" "$OUTPUT" "pacman"
fw "$NONE" status
assert_status "no firewall: status still answers" 0 "$STATUS"
assert_contains "no firewall: status" "$OUTPUT" "firewall: none"

# --- a real run: argv reaches sudo word for word -----------------------------
: >"$SANDBOX/sudo.log"
stub sudo "printf '%s|' \"\$@\" >>'$SANDBOX/sudo.log'; echo >>'$SANDBOX/sudo.log'"
fw "$EMPTY" on mdns --yes
assert_status "real on" 0 "$STATUS"
assert_eq "real on: the comment is one argument" "ufw|allow|5353/udp|comment|haseen:mdns|" "$(cat "$SANDBOX/sudo.log")"

# --- haseen setup sshd uses the ssh profile ------------------------------------
sandbox firewall-sshd
export HASEEN_INLINE=1
mkdir -p "$HOME/.ssh" "$XDG_CONFIG_HOME/haseen"
echo "ssh-ed25519 AAAA test" >"$HOME/.ssh/authorized_keys"
capture env HASEEN_SYSROOT="$EMPTY" haseen setup sshd --dry-run
assert_status "sshd exit" 0 "$STATUS"
assert_dry_pure "sshd" "$OUTPUT"
assert_contains "sshd: the ssh profile" "$OUTPUT" "DRYRUN: sudo ufw allow 22/tcp comment haseen:ssh"
assert_contains "sshd: the drop-in from lib/sshd.sh, keys only" "$OUTPUT" "| PasswordAuthentication no"
assert_contains "sshd: and no root" "$OUTPUT" "| PermitRootLogin no"
printf 'lan = ["192.0.2.0/24"]\ninterfaces = ["tailscale0"]\n' >"$XDG_CONFIG_HOME/haseen/firewall.toml"
capture env HASEEN_SYSROOT="$EMPTY" haseen setup sshd --dry-run
assert_contains "sshd scoped: tailscale0" "$OUTPUT" "DRYRUN: sudo ufw allow in on tailscale0 to any port 22 proto tcp comment haseen:ssh"
assert_contains "sshd scoped: LAN" "$OUTPUT" "DRYRUN: sudo ufw allow from 192.0.2.0/24 to any port 22 proto tcp comment haseen:ssh"
assert_not_contains "sshd scoped: never wide" "$OUTPUT" "allow 22/tcp"
capture env HASEEN_SYSROOT="$FWD" haseen setup sshd --dry-run
assert_status "sshd on firewalld with a scope still enables sshd" 0 "$STATUS"
assert_contains "sshd on firewalld: the port is not opened wide" "$OUTPUT" "port 22 is not open in the firewall"
assert_contains "sshd on firewalld: sshd on" "$OUTPUT" "DRYRUN: sudo systemctl enable --now sshd.service"
printf 'lan = ["192.0.2.0/33"]\n' >"$XDG_CONFIG_HOME/haseen/firewall.toml"
capture env HASEEN_SYSROOT="$EMPTY" haseen setup sshd --dry-run
assert_status "sshd: a bad scope stops first" 1 "$STATUS"
assert_not_contains "sshd: before sshd is touched" "$OUTPUT" "systemctl"
rm -f "$XDG_CONFIG_HOME/haseen/firewall.toml"
capture env HASEEN_SYSROOT="$NONE" haseen setup sshd --dry-run
assert_status "sshd with no firewall" 0 "$STATUS"
assert_not_contains "sshd with no firewall: no rule" "$OUTPUT" "ufw"

# --- the mobile layer tags its rules and honors a scope ----------------------
sandbox firewall-mobile
mobile_apply() { capture env HASEEN_SYSROOT="$FIXTURES/mobile-plain" DRY_RUN=true bash -c 'source "$HASEEN_PATH/lib/layers.sh"; layer_run_apply mobile'; }
mobile_apply
assert_contains "mobile: tagged tcp rule" "$OUTPUT" "DRYRUN: sudo ufw allow 1714:1764/tcp comment haseen:kdeconnect"
mkdir -p "$XDG_CONFIG_HOME/haseen"
printf '[kdeconnect]\nlan = ["192.0.2.0/24"]\n' >"$XDG_CONFIG_HOME/haseen/firewall.toml"
mobile_apply
assert_dry_pure "mobile scoped" "$OUTPUT"
assert_contains "mobile scoped: from the LAN only" "$OUTPUT" "DRYRUN: sudo ufw allow from 192.0.2.0/24 to any port 1714:1764 proto udp comment haseen:kdeconnect"
assert_not_contains "mobile scoped: never wide" "$OUTPUT" "allow 1714:1764/udp"
rm -f "$XDG_CONFIG_HOME/haseen/firewall.toml"
# Back to unscoped after scoped rules: an interface or source rule is not the
# wide one, so the layer still opens the range from everywhere.
cp -a "$FIXTURES/mobile-applied" "$SANDBOX/mobile-scoped"
sed -i -e 's/^-A ufw-user-input -p udp -m multiport --dports 1714:1764 -j ACCEPT$/-A ufw-user-input -p udp -m multiport --dports 1714:1764 -s 192.0.2.0\/24 -j ACCEPT/' \
    -e 's/^-A ufw-user-input -p tcp -m multiport --dports 1714:1764 -j ACCEPT$/-A ufw-user-input -i tailscale0 -p tcp -m multiport --dports 1714:1764 -j ACCEPT/' \
    "$SANDBOX/mobile-scoped/etc/ufw/user.rules"
capture env HASEEN_SYSROOT="$SANDBOX/mobile-scoped" DRY_RUN=true bash -c 'source "$HASEEN_PATH/lib/layers.sh"; layer_run_apply mobile'
assert_contains "mobile: a source rule is not the wide udp rule" "$OUTPUT" "DRYRUN: sudo ufw allow 1714:1764/udp comment haseen:kdeconnect"
assert_contains "mobile: an interface rule is not the wide tcp rule" "$OUTPUT" "DRYRUN: sudo ufw allow 1714:1764/tcp comment haseen:kdeconnect"
