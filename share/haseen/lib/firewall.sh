# shellcheck shell=bash
# lib/firewall.sh — named inbound firewall profiles (plan 251). Used by
# `haseen setup firewall`, `haseen setup sshd`, `haseen setup kdeconnect`, the
# mobile layer and omarchy-remove-security-sshd. Sourced, never executed.
#
# Profiles come from share/haseen/default/firewall/profiles.tsv. Every ufw rule
# haseen adds carries the comment `haseen:<profile>`, so `off` deletes exactly
# haseen's rules and `on` twice adds nothing. ufw stores a comment hex-encoded
# at the end of its tuple line in /etc/ufw/user.rules and user6.rules
# (ufw/parser.py passes comment=ufw.util.hex_encode(comment);
# backend_iptables.py writes " comment=%s"), and both files are world-readable,
# so status needs no root.
#
# Optional scoping, ~/.config/haseen/firewall.toml (private: never shipped):
#   lan = ["192.0.2.0/24"]          # IPv4 sources allowed, host bits zero
#   interfaces = ["tailscale0"]     # inbound interfaces allowed
#   [ssh]                           # per-profile override of both keys
#   lan = []
# With a scope, each port is opened per interface (`in on IFACE`, any source)
# and per network (`from CIDR`, any interface) instead of from anywhere. The
# rules are a union, not an intersection: a packet is allowed when it comes
# from any listed network OR arrives on any listed interface. firewalld has
# zones for this, not per-rule sources, so a scoped profile is refused there
# rather than opened to every network.
#
# A rule of the user's on the same port, protocol, source and interface is
# never replaced: an allow stays as it is, a limit, deny or reject makes `on`
# refuse (see the ufw section).

[[ -n ${HASEEN_FIREWALL_SH:-} ]] && return 0
HASEEN_FIREWALL_SH=1

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# unit_enabled: the base layer's firewalld check (layers/base/layer.sh).
# shellcheck source=../layers/base/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../layers/base/lib.sh"

FIREWALL_PROFILES_FILE=${FIREWALL_PROFILES_FILE:-$HASEEN_PATH/default/firewall/profiles.tsv}
FIREWALL_COMMENT_PREFIX=haseen:

declare -gA FW_RULES=() FW_SERVICE=() FW_DESC=()
FW_NAMES=()
FW_PROFILES_LOADED=false

# --- validation --------------------------------------------------------------
# Everything that reaches a ufw or firewall-cmd argument passes one of these,
# so a value from the user's file can never become another option or word.

# firewall_valid_rule RULE — PORT[:END]/tcp|udp, ports 1-65535, START < END.
firewall_valid_rule() {
    [[ $1 =~ ^([0-9]{1,5})(:([0-9]{1,5}))?/(tcp|udp)$ ]] || return 1
    local a=$((10#${BASH_REMATCH[1]})) b=${BASH_REMATCH[3]}
    ((a >= 1 && a <= 65535)) || return 1
    [[ -z $b ]] && return 0
    b=$((10#$b))
    ((b <= 65535 && a < b))
}

# firewall_valid_iface NAME — a Linux interface name ufw accepts: under 16
# bytes, no '/', ':', '!' or space, not '.' or '..' (ufw/common.py
# set_interface). Narrowed further to letters, digits, '_', '.', '-'.
firewall_valid_iface() { [[ $1 =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,14}$ ]]; }

# firewall_valid_cidr CIDR — an IPv4 network a.b.c.d/N, N 1-32, with its host
# bits zero: ufw stores 192.0.2.5/24 as 192.0.2.0/24, and a rule spelled any
# other way would never match its stored tuple, so status could not find it.
# /0 is "anywhere", not a scope. IPv6 networks are refused (plan 251: ufw
# rewrites their spelling too, and checking that needs a full parser); an
# interface scope covers both families.
firewall_valid_cidr() {
    [[ $1 =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})/([0-9]{1,2})$ ]] || return 1
    local i o n=0 p=$((10#${BASH_REMATCH[5]}))
    ((p >= 1 && p <= 32)) || return 1
    for i in 1 2 3 4; do
        [[ ${BASH_REMATCH[i]} == 0 || ${BASH_REMATCH[i]} != 0* ]] || return 1
        o=$((10#${BASH_REMATCH[i]}))
        ((o <= 255)) || return 1
        n=$(((n << 8) | o))
    done
    (((n & ((1 << (32 - p)) - 1)) == 0))
}

# --- profiles ----------------------------------------------------------------

firewall_load_profiles() {
    $FW_PROFILES_LOADED && return 0
    [[ -r $FIREWALL_PROFILES_FILE ]] || die "missing $FIREWALL_PROFILES_FILE"
    local name rules service desc r n=0
    while IFS=$'\t' read -r name rules service desc; do
        n=$((n + 1))
        [[ -z $name || $name == '#'* ]] && continue
        [[ $name =~ ^[a-z][a-z0-9-]*$ && -n $rules && $service =~ ^(-|[a-z][a-z0-9-]*)$ ]] ||
            die "$FIREWALL_PROFILES_FILE:$n: malformed profile line"
        for r in $rules; do
            firewall_valid_rule "$r" || die "$FIREWALL_PROFILES_FILE:$n: bad rule '$r'"
        done
        FW_NAMES+=("$name")
        FW_RULES[$name]=$rules
        FW_SERVICE[$name]=$service
        # shellcheck disable=SC2034  # read by bin/haseen-setup-firewall list
        FW_DESC[$name]=$desc
    done <"$FIREWALL_PROFILES_FILE"
    FW_PROFILES_LOADED=true
}

firewall_profile_exists() {
    firewall_load_profiles
    [[ -n ${FW_RULES[$1]:-} ]]
}

# --- scope -------------------------------------------------------------------

declare -gA FW_SCOPE_LAN=() FW_SCOPE_IFACES=() FW_SCOPE_OVERRIDE=()
FW_SCOPE_LOADED=false

firewall_config_file() { printf '%s/firewall.toml\n' "$HASEEN_USER_CONFIG"; }

# firewall_parse_array TEXT — the strings of a one-line TOML array of quoted
# strings, one per line. Returns 1 for anything else.
firewall_parse_array() {
    local t="$1" item items
    [[ $t =~ ^\[(.*)\]$ ]] || return 1
    t=${BASH_REMATCH[1]}
    [[ $t =~ ^[[:space:]]*$ ]] && return 0
    # read -a splits on commas only: no globbing of the user's text.
    IFS=, read -ra items <<<"$t"
    [[ $t == *, ]] && return 1 # a trailing comma read drops silently
    for item in "${items[@]}"; do
        [[ $item =~ ^[[:space:]]*\"([^\"]*)\"[[:space:]]*$ ]] || return 1
        printf '%s\n' "${BASH_REMATCH[1]}"
    done
}

# firewall_load_scope — reads firewall.toml once: a top-level lan/interfaces
# pair, and [profile] sections that replace it for one profile. Only those
# two keys exist; anything else is an error with its line number, so a typo
# never silently leaves a port open wider than meant.
firewall_load_scope() {
    $FW_SCOPE_LOADED && return 0
    FW_SCOPE_LOADED=true
    # "%" is the top level: an associative array takes no empty key, and no
    # profile name can be "%".
    local file line n=0 section=% key value item items
    file="$(firewall_config_file)"
    [[ -r $file ]] || return 0
    firewall_load_profiles
    while IFS= read -r line || [[ -n $line ]]; do
        n=$((n + 1))
        line="${line%%#*}"
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%"${line##*[![:space:]]}"}"
        [[ -z $line ]] && continue
        if [[ $line =~ ^\[([a-z][a-z0-9-]*)\]$ ]]; then
            section=${BASH_REMATCH[1]}
            firewall_profile_exists "$section" || die "$file:$n: no profile named '$section' (haseen setup firewall list)"
            FW_SCOPE_OVERRIDE[$section]=1
            FW_SCOPE_LAN[$section]=""
            FW_SCOPE_IFACES[$section]=""
            continue
        fi
        [[ $line =~ ^(lan|interfaces)[[:space:]]*=[[:space:]]*(.*)$ ]] ||
            die "$file:$n: expected lan = [\"CIDR\", ...] or interfaces = [\"NAME\", ...]"
        key=${BASH_REMATCH[1]}
        value=${BASH_REMATCH[2]}
        items="$(firewall_parse_array "$value")" || die "$file:$n: $key must be a one-line array of quoted strings"
        local valid=()
        while IFS= read -r item; do
            [[ -n $item ]] || continue
            if [[ $key == lan ]]; then
                firewall_valid_cidr "$item" || die "$file:$n: '$item' is not an IPv4 network with its host bits zero (e.g. 192.0.2.0/24; IPv6: scope by interface instead)"
            else
                firewall_valid_iface "$item" || die "$file:$n: '$item' is not an interface name"
            fi
            valid+=("$item")
        done <<<"$items"
        if [[ $key == lan ]]; then
            FW_SCOPE_LAN[$section]="${valid[*]}"
        else
            FW_SCOPE_IFACES[$section]="${valid[*]}"
        fi
    done <"$file"
}

# firewall_scope PROFILE — sets FW_LAN and FW_IFACES for PROFILE: its own
# section when there is one, the top-level keys otherwise.
firewall_scope() {
    firewall_load_scope
    local key=%
    [[ -n ${FW_SCOPE_OVERRIDE[$1]:-} ]] && key=$1
    read -ra FW_LAN <<<"${FW_SCOPE_LAN[$key]:-}"
    read -ra FW_IFACES <<<"${FW_SCOPE_IFACES[$key]:-}"
}

firewall_scoped() {
    firewall_scope "$1"
    ((${#FW_LAN[@]} + ${#FW_IFACES[@]} > 0))
}

# firewall_scope_text PROFILE — "anywhere" or the interfaces and networks.
firewall_scope_text() {
    firewall_scope "$1"
    if ((${#FW_LAN[@]} + ${#FW_IFACES[@]} == 0)); then
        echo anywhere
    else
        local parts=("${FW_IFACES[@]}" "${FW_LAN[@]}")
        local IFS=,
        echo "${parts[*]}"
    fi
}

# --- backend -----------------------------------------------------------------

# firewall_backend — firewalld when its unit is enabled (it stays in charge,
# as layers/base/layer.sh decides), ufw when installed, none otherwise.
firewall_backend() {
    if unit_enabled firewalld.service; then
        echo firewalld
    elif [[ -x $(sysroot_path /usr/bin/ufw) || -r $(sysroot_path /etc/ufw/ufw.conf) ]]; then
        echo ufw
    else
        echo none
    fi
}

firewall_ufw_enabled() { grep -Eqs '^ENABLED=yes' "$(sysroot_path /etc/ufw/ufw.conf)"; }

# --- ufw ---------------------------------------------------------------------
# A rule is a key "PROTO|PORT|SRC|IFACE": SRC is "any" or a CIDR, IFACE is
# "-" for every interface. That is what ufw's tuple line records. Which rules
# are haseen's:
#   - tagged: action allow, comment haseen:<profile>;
#   - legacy: kdeconnect only, action allow, comment "KDE Connect" on exactly
#     one of its unscoped keys, as `haseen setup kdeconnect on` wrote them
#     before plan 251. They count as haseen's: off removes them, on retags
#     them (delete, then add with the comment).
# Every other rule on one of a profile's keys is the user's ("foreign"),
# untagged or with another comment, and haseen never adds over it: ufw would
# replace it in place, since UFWRule.match answers -2 for a rule that differs
# only in its comment and -1 for one that differs in action or log type, and
# set_rule replaces both (backend_iptables.py 1049-1057). A foreign allow is
# left as it is; a foreign limit, deny or reject makes `on` refuse.

firewall_hex() { printf '%s' "$1" | od -An -tx1 -v | tr -d ' \n'; }

FW_UFW_RULE_FILES=(/etc/ufw/user.rules /etc/ufw/user6.rules)

# firewall_ufw_unreadable — the rule files that exist but cannot be read (a
# distribution that ships them 0640; Arch ships 0644).
firewall_ufw_unreadable() {
    local f p
    for f in "${FW_UFW_RULE_FILES[@]}"; do
        p="$(sysroot_path "$f")"
        [[ -e $p && ! -r $p ]] && printf '%s\n' "$f"
    done
    return 0
}

# firewall_ufw_rules — every inbound port rule in both files, once each, as
# "ACTION|PROTO|PORT|SRC|IFACE|COMMENTHEX" (an unscoped or interface rule has
# a v4 and a v6 tuple; one `ufw delete` removes both). App rules (two more
# fields), source-port rules, outbound and route rules are left out: no
# profile has one.
firewall_ufw_rules() {
    local file line comment f src iface action
    for file in "${FW_UFW_RULE_FILES[@]}"; do
        file="$(sysroot_path "$file")"
        [[ -r $file ]] || continue
        while IFS= read -r line; do
            [[ $line == '### tuple ### '* ]] || continue
            comment=""
            if [[ $line == *' comment='* ]]; then
                comment=${line##* comment=}
                comment=${comment,,}
                line=${line% comment=*}
            fi
            read -ra f <<<"${line#'### tuple ### '}"
            # action proto dport dst sport src direction[_iface]
            ((${#f[@]} == 7)) || continue
            [[ ${f[4]} == any && ${f[0]} != route:* ]] || continue
            action=${f[0]%%_*} # allow_log -> allow
            src=${f[5]}
            [[ $src == 0.0.0.0/0 || $src == ::/0 ]] && src=any
            case "${f[6]}" in
            in) iface=- ;;
            in_*) iface=${f[6]#in_} ;;
            *) continue ;;
            esac
            printf '%s|%s|%s|%s|%s|%s\n' "$action" "${f[1]}" "${f[2]}" "$src" "$iface" "$comment"
        done <"$file"
    done | awk '!seen[$0]++'
}

# firewall_ufw_unscoped PROFILE — its keys from anywhere, on any interface.
firewall_ufw_unscoped() {
    firewall_load_profiles
    local r
    for r in ${FW_RULES[$1]}; do printf '%s|%s|any|-\n' "${r#*/}" "${r%/*}"; done
}

# firewall_ufw_desired PROFILE — the keys PROFILE should have under its scope.
# A scope is a union: one rule per network (`from CIDR`) and one per
# interface (`in on IFACE`, any source, v4 and v6), so a packet is allowed
# when it comes from any listed network OR arrives on any listed interface.
firewall_ufw_desired() {
    firewall_load_profiles
    firewall_scope "$1"
    local r port proto x
    for r in ${FW_RULES[$1]}; do
        port=${r%/*} proto=${r#*/}
        if ((${#FW_LAN[@]} + ${#FW_IFACES[@]} == 0)); then
            printf '%s|%s|any|-\n' "$proto" "$port"
            continue
        fi
        for x in "${FW_IFACES[@]}"; do printf '%s|%s|any|%s\n' "$proto" "$port" "$x"; done
        for x in "${FW_LAN[@]}"; do printf '%s|%s|%s|-\n' "$proto" "$port" "$x"; done
    done | awk '!seen[$0]++'
}

# firewall_ufw_classify PROFILE — reads the rule files once and sets, for
# PROFILE, newline-separated lists: FW_TAGGED and FW_LEGACY (keys),
# FW_DESIRED and FW_UNSCOPED (keys), and FW_FOREIGN ("ACTION|KEY" for the
# user's rules on any of the profile's desired or unscoped keys).
firewall_ufw_classify() {
    local p="$1" tag legacy rules line action key comment
    tag="$(firewall_hex "$FIREWALL_COMMENT_PREFIX$p")"
    legacy=""
    [[ $p == kdeconnect ]] && legacy="$(firewall_hex 'KDE Connect')"
    FW_DESIRED="$(firewall_ufw_desired "$p")"
    FW_UNSCOPED="$(firewall_ufw_unscoped "$p")"
    FW_TAGGED="" FW_LEGACY="" FW_FOREIGN=""
    rules="$(firewall_ufw_rules)"
    while IFS= read -r line; do
        [[ -n $line ]] || continue
        action=${line%%|*}
        key=${line#*|}
        comment=${key##*|}
        key=${key%|*}
        if [[ $action == allow && $comment == "$tag" ]]; then
            FW_TAGGED+="$key"$'\n'
        elif [[ $action == allow && -n $legacy && $comment == "$legacy" ]] &&
            grep -qxF -- "$key" <<<"$FW_UNSCOPED"; then
            FW_LEGACY+="$key"$'\n'
        elif grep -qxF -- "$key" <<<"$FW_DESIRED"$'\n'"$FW_UNSCOPED"; then
            FW_FOREIGN+="$action|$key"$'\n'
        fi
    done <<<"$rules"
}

# firewall_ufw_rule_text ACTION KEY — the rule as ufw's command line has it.
firewall_ufw_rule_text() {
    firewall_ufw_spec "$2"
    printf '%s %s\n' "$1" "${FW_SPEC[*]}"
}

# firewall_ufw_spec KEY — the rule words for KEY, into FW_SPEC (no action).
firewall_ufw_spec() {
    local proto port src iface
    IFS='|' read -r proto port src iface <<<"$1"
    FW_SPEC=()
    if [[ $src == any && $iface == - ]]; then
        FW_SPEC=("$port/$proto")
        return
    fi
    [[ $iface == - ]] || FW_SPEC+=(in on "$iface")
    [[ $src == any ]] || FW_SPEC+=(from "$src")
    FW_SPEC+=(to any port "$port" proto "$proto")
}

firewall_ufw_warn_unreadable() {
    local f
    while IFS= read -r f; do
        [[ -n $f ]] && warn "cannot read $f, so haseen cannot see the rules already in it"
    done < <(firewall_ufw_unreadable)
    return 0
}

# firewall_ufw_refuse_unreadable VERB — fails when a rule file exists but
# cannot be read: haseen could neither tell its rules from the user's nor see
# a limit or deny that ufw (as root) would replace.
firewall_ufw_refuse_unreadable() {
    local unreadable
    unreadable="$(firewall_ufw_unreadable)"
    [[ -z $unreadable ]] && return 0
    printf 'Error: cannot read %s, so haseen cannot tell its own rules from yours; nothing was %s\n' "${unreadable//$'\n'/ and }" "$1" >&2
    return 1
}

# firewall_ufw_shared KEY — the user also has a rule on KEY. ufw's delete
# removes the v4 and v6 tuples together, so deleting haseen's tuple would take
# the user's with it: such a key is left alone.
firewall_ufw_shared() {
    grep -q -- "^[a-z_]*|$1\$" <<<"$FW_FOREIGN"
}

# firewall_ufw_conflicts PROFILE — fails, naming the rule, when one of the
# user's limit, deny or reject rules sits on a key PROFILE would add: adding
# would replace it with haseen's allow.
firewall_ufw_conflicts() {
    local p="$1" line action key bad=0
    firewall_ufw_classify "$p"
    while IFS= read -r line; do
        [[ -n $line ]] || continue
        action=${line%%|*} key=${line#*|}
        [[ $action == allow ]] && continue
        grep -qxF -- "$key" <<<"$FW_DESIRED" || continue
        printf 'Error: %s: ufw already has your rule "%s", and haseen will not replace it with an allow. Change or remove it yourself (sudo ufw delete %s), then run this again\n' \
            "$p" "$(firewall_ufw_rule_text "$action" "$key")" "$(firewall_ufw_rule_text "$action" "$key")" >&2
        bad=1
    done <<<"$FW_FOREIGN"
    return "$bad"
}

# firewall_ufw_on PROFILE — add the missing rules, then drop haseen's rules
# for PROFILE that the current scope no longer wants (adds first, so a scope
# narrowing SSH never closes it in between). Run firewall_ufw_conflicts first.
firewall_ufw_on() {
    local p="$1" key changed=0
    firewall_ufw_refuse_unreadable changed || return 1
    firewall_ufw_conflicts "$p" || return 1
    while IFS= read -r key; do
        [[ -n $key ]] || continue
        grep -qxF -- "$key" <<<"$FW_TAGGED" && continue
        if grep -qxF -- "allow|$key" <<<"$FW_FOREIGN"; then
            info "firewall: your own rule \"$(firewall_ufw_rule_text allow "$key")\" stays as it is; it is not haseen's, so haseen setup firewall off $p leaves it"
            continue
        fi
        firewall_ufw_spec "$key"
        if grep -qxF -- "$key" <<<"$FW_LEGACY"; then
            # Written before plan 251 with the comment "KDE Connect".
            run_root ufw delete allow "${FW_SPEC[@]}"
        fi
        run_root ufw allow "${FW_SPEC[@]}" comment "$FIREWALL_COMMENT_PREFIX$p"
        changed=1
    done <<<"$FW_DESIRED"
    while IFS= read -r key; do
        [[ -n $key ]] || continue
        grep -qxF -- "$key" <<<"$FW_DESIRED" && continue
        if firewall_ufw_shared "$key"; then
            warn "$p: haseen's \"$(firewall_ufw_rule_text allow "$key")\" shares its rule with one of yours, and ufw deletes both together; left in place"
            continue
        fi
        firewall_ufw_spec "$key"
        run_root ufw delete allow "${FW_SPEC[@]}"
        changed=1
    done <<<"$FW_TAGGED$FW_LEGACY"
    # A wide rule haseen did not add is still open under a scope: say which,
    # and how to close it. haseen does not delete the user's rules.
    if firewall_scoped "$p"; then
        while IFS= read -r key; do
            [[ -n $key ]] || continue
            grep -qxF -- "allow|$key" <<<"$FW_FOREIGN" || continue
            warn "$p: ufw still allows \"$(firewall_ufw_rule_text allow "$key")\" from every network (a rule haseen did not add, so the scope does not narrow it). To close it: sudo ufw delete $(firewall_ufw_rule_text allow "$key")"
        done <<<"$FW_UNSCOPED"
    fi
    ((changed)) || info "firewall: $p already on (ufw, $(firewall_scope_text "$p"))"
}

# firewall_ufw_notes PROFILE — one line per user rule on the profile's keys.
firewall_ufw_notes() {
    local line action key
    firewall_ufw_classify "$1"
    while IFS= read -r line; do
        [[ -n $line ]] || continue
        action=${line%%|*} key=${line#*|}
        if [[ $action == allow ]]; then
            printf 'untagged rule "%s" matches %s (not haseen'"'"'s; sudo ufw delete %s removes it)\n' \
                "$(firewall_ufw_rule_text "$action" "$key")" "$1" "$(firewall_ufw_rule_text "$action" "$key")"
        else
            printf 'untagged rule "%s" matches %s (on %s refuses to replace it)\n' \
                "$(firewall_ufw_rule_text "$action" "$key")" "$1" "$1"
        fi
    done <<<"$FW_FOREIGN"
}

# firewall_ufw_off PROFILE — delete haseen's rules for PROFILE (tagged and
# legacy), and only them; name the user's rules that stay.
firewall_ufw_off() {
    local p="$1" key note
    firewall_ufw_refuse_unreadable removed || return 1
    firewall_ufw_classify "$p"
    if [[ -z $FW_TAGGED$FW_LEGACY ]]; then
        info "firewall: $p already off (no haseen:$p rule in ufw)"
    fi
    while IFS= read -r key; do
        [[ -n $key ]] || continue
        if firewall_ufw_shared "$key"; then
            warn "$p: haseen's \"$(firewall_ufw_rule_text allow "$key")\" shares its rule with one of yours, and ufw deletes both together; left in place (sudo ufw delete $(firewall_ufw_rule_text allow "$key") removes both)"
            continue
        fi
        firewall_ufw_spec "$key"
        run_root ufw delete allow "${FW_SPEC[@]}"
    done <<<"$FW_TAGGED$FW_LEGACY"
    while IFS= read -r note; do
        [[ -n $note ]] && info "firewall: $note"
    done < <(firewall_ufw_notes "$p")
    return 0
}

# firewall_ufw_state PROFILE — on, off, stale (haseen's rules are there but
# are not the ones the current scope asks for) or legacy (pre-251 rules).
firewall_ufw_state() {
    local owned desired
    firewall_ufw_classify "$1"
    if [[ -n $FW_LEGACY ]]; then
        echo legacy
        return
    fi
    owned="$(sed '/^$/d' <<<"$FW_TAGGED" | sort)"
    desired="$(sort <<<"$FW_DESIRED")"
    if [[ -z $owned ]]; then
        echo off
    elif [[ $owned == "$desired" ]]; then
        echo on
    else
        echo stale
    fi
}

# --- firewalld ---------------------------------------------------------------
# Changes go to the default zone (no --zone), as firewall-cmd does, and are
# permanent, then one --reload applies them.

firewall_firewalld_zone() {
    local conf zone=""
    conf="$(sysroot_path /etc/firewalld/firewalld.conf)"
    [[ -r $conf ]] && zone="$(sed -n 's/^[[:space:]]*DefaultZone[[:space:]]*=[[:space:]]*\([^[:space:]]*\).*/\1/p' "$conf" | tail -n1)"
    printf '%s\n' "${zone:-public}"
}

# firewall_firewalld_zone_file — the zone's permanent config: /etc when it
# has been changed, the shipped default otherwise.
firewall_firewalld_zone_file() {
    local zone f
    zone="$(firewall_firewalld_zone)"
    for f in "/etc/firewalld/zones/$zone.xml" "/usr/lib/firewalld/zones/$zone.xml"; do
        f="$(sysroot_path "$f")"
        [[ -r $f ]] && {
            echo "$f"
            return 0
        }
    done
}

# firewall_firewalld_items PROFILE — what firewall-cmd adds for PROFILE, one
# per line: service=NAME, or port=P/proto for each rule ("-" in the table).
firewall_firewalld_items() {
    firewall_load_profiles
    local r
    if [[ ${FW_SERVICE[$1]} != - ]]; then
        echo "service=${FW_SERVICE[$1]}"
        return
    fi
    for r in ${FW_RULES[$1]}; do echo "port=${r/:/-}"; done
}

firewall_firewalld_has() {
    local file="$2" kind=${1%%=*} v=${1#*=}
    [[ -n $file ]] || return 1
    if [[ $kind == service ]]; then
        grep -Eq "<service[[:space:]]+name=\"$v\"" "$file"
    else
        grep -E "<port[[:space:]]" "$file" | grep -F "port=\"${v%/*}\"" | grep -qF "protocol=\"${v#*/}\""
    fi
}

firewall_firewalld_state() {
    local file item have=0 total=0
    file="$(firewall_firewalld_zone_file)"
    while IFS= read -r item; do
        total=$((total + 1))
        firewall_firewalld_has "$item" "$file" && have=$((have + 1))
    done < <(firewall_firewalld_items "$1")
    if ((have == 0)); then echo off; elif ((have == total)); then echo on; else echo partial; fi
}

# firewall_firewalld_apply on|off PROFILE — prints "changed" when it ran
# firewall-cmd, so the caller reloads once for several profiles.
firewall_firewalld_apply() {
    local verb="$1" p="$2" file item changed=0 flag
    file="$(firewall_firewalld_zone_file)"
    while IFS= read -r item; do
        if [[ $verb == on ]]; then
            firewall_firewalld_has "$item" "$file" && continue
            flag=--add-${item%%=*}=${item#*=}
        else
            firewall_firewalld_has "$item" "$file" || continue
            flag=--remove-${item%%=*}=${item#*=}
        fi
        run_root firewall-cmd --permanent "$flag"
        changed=1
    done < <(firewall_firewalld_items "$p")
    ((changed)) || info "firewall: $p already $verb (firewalld zone $(firewall_firewalld_zone))"
    return $((changed ? 0 : 3))
}

# --- the verbs ---------------------------------------------------------------

# firewall_profiles_apply on|off PROFILE... — opens or closes each profile in
# whichever firewall is in charge. Returns 1 with an error when there is no
# firewall, or when firewalld would have to open a scoped profile wide;
# callers that treat the firewall as optional (setup sshd) warn instead.
firewall_profiles_apply() {
    local verb="$1" p backend reload=false rc
    shift
    # Loaded here, in this shell: a bad firewall.toml must stop the caller,
    # not just the command substitution that first reads it.
    firewall_load_profiles
    firewall_load_scope
    for p in "$@"; do
        firewall_profile_exists "$p" || {
            printf 'Error: no firewall profile named %s (haseen setup firewall list)\n' "$p" >&2
            return 1
        }
    done
    backend="$(firewall_backend)"
    case "$backend" in
    none)
        printf 'Error: no ufw or firewalld here, so there is nothing to open or close. The base layer sets up ufw: haseen layer apply base\n' >&2
        return 1
        ;;
    firewalld)
        if [[ $verb == on ]]; then
            for p in "$@"; do
                if firewall_scoped "$p"; then
                    printf 'Error: %s is scoped to %s in %s, and firewalld has zones for that, not per-rule sources. haseen will not open it to every network: put the trusted connection in its own zone, or give the profile an empty [%s] section to open it in zone %s\n' \
                        "$p" "$(firewall_scope_text "$p")" "$(firewall_config_file)" "$p" "$(firewall_firewalld_zone)" >&2
                    return 1
                fi
            done
        fi
        for p in "$@"; do
            rc=0
            firewall_firewalld_apply "$verb" "$p" || rc=$?
            ((rc == 0)) && reload=true
        done
        if $reload; then run_root firewall-cmd --reload; fi
        ;;
    ufw)
        # Every conflict first, so no profile is half applied before another
        # is refused.
        if [[ $verb == on ]]; then
            rc=0
            for p in "$@"; do firewall_ufw_conflicts "$p" || rc=1; done
            ((rc == 0)) || return 1
        fi
        for p in "$@"; do
            "firewall_ufw_$verb" "$p" || return 1
            if [[ $verb == on && $p == ssh ]] && ! firewall_scoped ssh; then
                info "firewall: SSH is open from every network; scope it with lan/interfaces in $(firewall_config_file)"
            fi
        done
        firewall_ufw_enabled ||
            warn "ufw is installed but not enabled: the rules apply once it is (haseen layer apply base)"
        ;;
    esac
}

# firewall_profile_state PROFILE — on, off, stale or legacy (ufw), or partial
# (firewalld, which has no tags: a service the user added reads as on).
firewall_profile_state() {
    case "$(firewall_backend)" in
    ufw) firewall_ufw_state "$1" ;;
    firewalld) firewall_firewalld_state "$1" ;;
    *) echo off ;;
    esac
}
