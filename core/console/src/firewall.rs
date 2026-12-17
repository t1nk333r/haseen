//! Whether the firewall lets other machines reach Samba (plan 277, the
//! Sharing page's firewall warning).
//!
//! A share can be set up perfectly and still be unreachable: ufw drops
//! what no rule allows, and a rule can outlive what it names. On luna the
//! only rules for Samba's port named an interface that had been renamed and
//! an address the machine no longer had, so every share was refused.
//!
//! The work comes in two halves, because neither half sees everything. The
//! helper reads ufw's saved rules (`/etc/ufw/user.rules` and `user6.rules`,
//! ufw's own record of them) and whether ufw runs. It runs with
//! `PrivateNetwork=yes`, though, so it sees none of this machine's
//! interfaces or addresses. The web half adds those (`net`) and [`judge`]
//! decides which rules still match anything.
//!
//! Only ufw's rules are read one by one. For firewalld the page says only
//! whether any zone names Samba, and other firewalls are not judged at all:
//! nothing is shown rather than a guess.

use crate::change::{self, Sys};
use serde_json::{json, Value};
use std::net::IpAddr;

/// The port SMB clients connect to.
pub const PORT: u16 = 445;
/// Enough for any real rule set; the rest is not read.
const MAX_RULES: usize = 256;

/// `samba.status`'s `firewall`: which firewall guards this machine, and
/// for ufw the saved rules that concern Samba's port.
pub fn status(sys: &Sys) -> Value {
    let active = |unit: &str| change::unit_state(sys, unit).is_ok_and(|u| u.active);
    if active("ufw.service") && ufw_enabled(sys) {
        let mut rules = Vec::new();
        for (file, v6) in [
            ("/etc/ufw/user.rules", false),
            ("/etc/ufw/user6.rules", true),
        ] {
            if let Ok(t) = std::fs::read_to_string(sys.path(file)) {
                rules.extend(parse_ufw(&t, v6));
            }
        }
        rules.truncate(MAX_RULES);
        return json!({
            "kind": "ufw",
            "default_input": default_input(sys),
            "rules": rules,
        });
    }
    if active("firewalld.service") {
        return json!({ "kind": "firewalld", "open": firewalld_open(sys) });
    }
    json!({ "kind": "none" })
}

/// ufw.conf's `ENABLED=yes`: the service also runs, and does nothing, when
/// ufw is disabled.
fn ufw_enabled(sys: &Sys) -> bool {
    setting(sys, "/etc/ufw/ufw.conf", "ENABLED").is_some_and(|v| v.eq_ignore_ascii_case("yes"))
}

/// `DEFAULT_INPUT_POLICY` from /etc/default/ufw, upper case; DROP when it
/// cannot be read, ufw's own default.
fn default_input(sys: &Sys) -> String {
    setting(sys, "/etc/default/ufw", "DEFAULT_INPUT_POLICY")
        .map_or_else(|| "DROP".into(), |v| v.to_uppercase())
}

fn setting(sys: &Sys, file: &str, key: &str) -> Option<String> {
    let text = std::fs::read_to_string(sys.path(file)).ok()?;
    text.lines().find_map(|l| {
        let (k, v) = l.trim().split_once('=')?;
        (k.trim() == key).then(|| v.trim().trim_matches('"').to_string())
    })
}

/// Whether any of firewalld's zones names the samba service or port 445/tcp.
/// It does not say which interfaces those zones hold.
fn firewalld_open(sys: &Sys) -> bool {
    ["/etc/firewalld/zones", "/usr/lib/firewalld/zones"]
        .iter()
        .filter_map(|d| std::fs::read_dir(sys.path(d)).ok())
        .flatten()
        .filter_map(|e| e.ok())
        .filter(|e| e.file_name().to_string_lossy().ends_with(".xml"))
        .take(MAX_RULES)
        .filter_map(|e| std::fs::read_to_string(e.path()).ok())
        .any(|t| {
            let t: String = t.split_whitespace().collect::<Vec<_>>().join(" ");
            t.contains(r#"<service name="samba"/>"#)
                || t.contains(&format!(r#"<port port="{PORT}" protocol="tcp"/>"#))
                || t.contains(&format!(r#"<port protocol="tcp" port="{PORT}"/>"#))
        })
}

/// ufw's saved rules that apply to Samba's port coming in: allow, limit,
/// deny and reject, for tcp or any protocol, on port 445, a list or range
/// holding it, or every port. Route (forwarding) and outgoing rules are
/// left out.
///
/// The `### tuple ###` lines are ufw's own record, written by
/// ufw/backend_iptables.py: action, protocol, destination port,
/// destination, source port, source, then (for an application rule) the
/// two application names, then the direction (`in`, or `in_IFACE`), and
/// last ` comment=` with the comment hex-encoded. Lines of 6 or 8 fields
/// are an older format without a direction, which ufw reads as "in".
pub fn parse_ufw(text: &str, v6: bool) -> Vec<Value> {
    let mut out = Vec::new();
    for line in text.lines() {
        let Some(t) = line.strip_prefix("### tuple ###") else {
            continue;
        };
        let (t, comment) = match t.split_once(" comment=") {
            Some((t, c)) => (t, c.trim()),
            None => (t, ""),
        };
        let f: Vec<&str> = t.split_whitespace().collect();
        if !(6..=9).contains(&f.len()) {
            continue;
        }
        let direction = if f.len() == 7 || f.len() == 9 {
            f[f.len() - 1]
        } else {
            "in"
        };
        let iface = match direction {
            "in" => "",
            d => match d.strip_prefix("in_") {
                Some(i) if !i.contains('!') => i,
                _ => continue,
            },
        };
        // `route:allow` forwards; `allow_log` and `allow_log-all` log too.
        if f[0].contains(':') {
            continue;
        }
        let action = f[0].split('_').next().unwrap_or("");
        if !matches!(action, "allow" | "limit" | "deny" | "reject") {
            continue;
        }
        if !matches!(f[1], "tcp" | "any") || !port_matches(f[2], PORT) {
            continue;
        }
        out.push(json!({
            "action": action,
            "v6": v6,
            "any_port": f[2] == "any",
            "from": printable(anywhere(f[5])),
            "to": printable(anywhere(f[3])),
            "iface": printable(iface),
            "label": printable(&unhex(comment)),
        }));
    }
    out
}

/// A ufw address: "" for anywhere.
fn anywhere(a: &str) -> &str {
    if a == "0.0.0.0/0" || a == "::/0" || a == "any" {
        ""
    } else {
        a
    }
}

/// A ufw port field: `any`, a port, a range `A:B`, or a comma list of both.
fn port_matches(field: &str, port: u16) -> bool {
    field == "any"
        || field.split(',').any(|p| match p.split_once(':') {
            Some((a, b)) => match (a.parse::<u16>(), b.parse::<u16>()) {
                (Ok(a), Ok(b)) => (a..=b).contains(&port),
                _ => false,
            },
            None => p.parse() == Ok(port),
        })
}

fn unhex(s: &str) -> String {
    let bytes: Option<Vec<u8>> = (0..s.len() / 2)
        .map(|i| u8::from_str_radix(s.get(i * 2..i * 2 + 2)?, 16).ok())
        .collect();
    bytes.map_or_else(String::new, |b| String::from_utf8_lossy(&b).into_owned())
}

/// Shown on the page: control characters out, at most 64 characters.
fn printable(s: &str) -> String {
    s.chars().filter(|c| !c.is_control()).take(64).collect()
}

/// The web half's facts for [`judge`]: interface names, and addresses
/// (null when they cannot be read, so no rule is called stale for them).
pub fn net() -> Value {
    json!({
        "ifaces": crate::sys::interfaces(),
        "addrs": crate::sys::local_addrs()
            .map(|a| a.iter().map(ToString::to_string).collect::<Vec<_>>()),
    })
}

/// What the Sharing page says about the firewall.
#[derive(Debug, PartialEq, Eq)]
pub enum Verdict {
    /// Nothing to say: no firewall that is read, or the port is open.
    Open,
    /// Other machines reach Samba only this way (each a description).
    Scoped(Vec<String>),
    /// No rule lets other machines reach Samba.
    Closed,
}

/// The verdict, the rules that no longer match anything (each with why),
/// and ufw's refusing rules for the port, which can come first.
#[derive(Debug, PartialEq, Eq)]
pub struct Judged {
    pub verdict: Verdict,
    pub stale: Vec<String>,
    pub refused: Vec<String>,
}

pub fn judge(fw: &Value, net: &Value) -> Judged {
    let mut j = Judged {
        verdict: Verdict::Open,
        stale: Vec::new(),
        refused: Vec::new(),
    };
    match fw["kind"].as_str() {
        Some("firewalld") if fw["open"] == false => {
            j.verdict = Verdict::Closed;
            return j;
        }
        Some("ufw") => {}
        _ => return j,
    }
    if fw["default_input"] == "ACCEPT" {
        return j;
    }
    let ifaces: Option<Vec<&str>> = net["ifaces"]
        .as_array()
        .map(|a| a.iter().filter_map(Value::as_str).collect());
    let addrs: Option<Vec<IpAddr>> = net["addrs"]
        .as_array()
        .map(|a| a.iter().filter_map(|v| v.as_str()?.parse().ok()).collect());
    let mut open = false;
    let mut scopes = Vec::new();
    for r in fw["rules"].as_array().into_iter().flatten() {
        let s = |k: &str| r[k].as_str().unwrap_or("").to_string();
        let (from, to, iface) = (s("from"), s("to"), s("iface"));
        let v6 = r["v6"] == true;
        let what = describe(&from, &to, &iface, v6);
        if matches!(r["action"].as_str(), Some("deny" | "reject")) {
            j.refused.push(what);
            continue;
        }
        let mut why = Vec::new();
        if !iface.is_empty()
            && ifaces
                .as_ref()
                .is_some_and(|i| !i.contains(&iface.as_str()))
        {
            why.push(format!("there is no interface {iface}"));
        }
        if !to.is_empty()
            && addrs
                .as_ref()
                .is_some_and(|a| !a.iter().any(|ip| within(ip, &to)))
        {
            why.push(format!("{to} is not one of this machine's addresses"));
        }
        if !why.is_empty() {
            // A rule for every port on a missing interface is about that
            // interface, often one plugged in now and then (a USB link),
            // not about Samba: it is not listed.
            if r["any_port"] != true {
                j.stale.push(format!("{what}: {}", why.join(", and ")));
            }
            continue;
        }
        if from.is_empty() && iface.is_empty() && to.is_empty() && !v6 {
            open = true;
        } else if !scopes.contains(&what) {
            scopes.push(what);
        }
    }
    j.verdict = if open {
        Verdict::Open
    } else if scopes.is_empty() {
        Verdict::Closed
    } else {
        Verdict::Scoped(scopes)
    };
    j
}

/// One rule in words: "from 10.10.9.0/24 on enp14s0 (IPv6)".
fn describe(from: &str, to: &str, iface: &str, v6: bool) -> String {
    let mut parts = Vec::new();
    parts.push(if from.is_empty() {
        "from anywhere".to_string()
    } else {
        format!("from {from}")
    });
    if !to.is_empty() {
        parts.push(format!("to {to}"));
    }
    if !iface.is_empty() {
        parts.push(format!("on {iface}"));
    }
    let mut s = parts.join(" ");
    if v6 {
        s.push_str(" (IPv6)");
    }
    s
}

/// Whether an address is a network (`a.b.c.d/N`, `x::/N`) or address.
fn within(ip: &IpAddr, net: &str) -> bool {
    let (base, bits) = match net.split_once('/') {
        Some((b, n)) => (b, n.parse::<u32>().ok()),
        None => (net, None),
    };
    let Ok(base) = base.parse::<IpAddr>() else {
        return false;
    };
    match (ip, base) {
        (IpAddr::V4(a), IpAddr::V4(b)) => {
            let n = bits.unwrap_or(32).min(32);
            let mask = if n == 0 { 0 } else { u32::MAX << (32 - n) };
            u32::from(*a) & mask == u32::from(b) & mask
        }
        (IpAddr::V6(a), IpAddr::V6(b)) => {
            let n = bits.unwrap_or(128).min(128);
            let mask = if n == 0 { 0 } else { u128::MAX << (128 - n) };
            u128::from(*a) & mask == u128::from(b) & mask
        }
        _ => false,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    // luna's rules as they were (addresses changed to documentation ones):
    // Samba's port allowed from an old LAN, to an address the machine no
    // longer had, and on a renamed interface; other ports and a route rule
    // to skip.
    const USER_RULES: &str = "\
### tuple ### allow tcp 22 0.0.0.0/0 any 0.0.0.0/0 in comment=737368
### tuple ### allow tcp 445 0.0.0.0/0 any 198.51.100.0/24 in comment=53616d626120284c414e29
### tuple ### allow tcp 445 192.0.2.111 any 192.0.2.0/24 in_enp14s0 comment=53616d6261
### tuple ### allow tcp 445 0.0.0.0/0 any 0.0.0.0/0 in_OldTunnel
### tuple ### route:allow any any 0.0.0.0/0 any 0.0.0.0/0 in_eno1
### tuple ### allow udp 445 0.0.0.0/0 any 0.0.0.0/0 in
### tuple ### deny tcp 139,445 0.0.0.0/0 any 203.0.113.9 in
### tuple ### allow any any 0.0.0.0/0 any 0.0.0.0/0 in_usb0
";

    fn net() -> Value {
        json!({ "ifaces": ["lo", "enp14s0", "NewTunnel"], "addrs": ["127.0.0.1", "192.0.2.7", "::1"] })
    }

    fn ufw(rules: Vec<Value>) -> Value {
        json!({ "kind": "ufw", "default_input": "DROP", "rules": rules })
    }

    #[test]
    fn ufw_tuples_for_the_port_are_read() {
        let r = parse_ufw(USER_RULES, false);
        assert_eq!(r.len(), 5, "{r:?}");
        assert_eq!(r[4]["any_port"], true);
        assert_eq!(r[0]["from"], "198.51.100.0/24");
        assert_eq!(r[0]["label"], "Samba (LAN)");
        assert_eq!(r[1]["to"], "192.0.2.111");
        assert_eq!(r[1]["iface"], "enp14s0");
        assert_eq!(r[2]["iface"], "OldTunnel");
        assert_eq!(r[3]["action"], "deny");
        assert!(
            parse_ufw("### tuple ### allow_log tcp 1:1000 ::/0 any ::/0 in", true)[0]["v6"] == true
        );
        assert!(
            parse_ufw(
                "### tuple ### allow any any 0.0.0.0/0 any 10.0.0.0/8 in",
                false
            )
            .len()
                == 1
        );
        assert!(parse_ufw(
            "### tuple ### allow tcp 445 0.0.0.0/0 any 0.0.0.0/0 out",
            false
        )
        .is_empty());
        assert!(parse_ufw("### tuple ### allow tcp", false).is_empty());
    }

    #[test]
    fn rules_that_match_nothing_leave_samba_closed() {
        let j = judge(&ufw(parse_ufw(USER_RULES, false)), &net());
        assert_eq!(
            j.verdict,
            Verdict::Scoped(vec!["from 198.51.100.0/24".into()])
        );
        assert_eq!(j.stale.len(), 2, "{:?}", j.stale);
        assert!(j.stale[0].contains("192.0.2.111 is not one of this machine's addresses"));
        assert!(j.stale[1].contains("there is no interface OldTunnel"));
        assert_eq!(j.refused, vec!["from 203.0.113.9".to_string()]);
        let only_stale: Vec<Value> = parse_ufw(USER_RULES, false)
            .into_iter()
            .skip(1)
            .take(2)
            .collect();
        assert_eq!(
            j.stale.len(),
            2,
            "the usb0 rule for every port is not listed"
        );
        assert_eq!(judge(&ufw(only_stale), &net()).verdict, Verdict::Closed);
        assert_eq!(judge(&ufw(vec![]), &net()).verdict, Verdict::Closed);
    }

    #[test]
    fn an_open_port_or_an_unread_firewall_says_nothing() {
        let open = parse_ufw("### tuple ### allow tcp 445 0.0.0.0/0 any 0.0.0.0/0 in comment=68617365656e3a73616d6261", false);
        assert_eq!(judge(&ufw(open), &net()).verdict, Verdict::Open);
        let mut accept = ufw(vec![]);
        accept["default_input"] = json!("ACCEPT");
        assert_eq!(judge(&accept, &net()).verdict, Verdict::Open);
        assert_eq!(
            judge(&json!({ "kind": "none" }), &net()).verdict,
            Verdict::Open
        );
        assert_eq!(judge(&Value::Null, &net()).verdict, Verdict::Open);
        assert_eq!(
            judge(&json!({ "kind": "firewalld", "open": true }), &net()).verdict,
            Verdict::Open
        );
        assert_eq!(
            judge(&json!({ "kind": "firewalld", "open": false }), &net()).verdict,
            Verdict::Closed
        );
    }

    #[test]
    fn unknown_interfaces_and_addresses_call_nothing_stale() {
        let r = parse_ufw(USER_RULES, false);
        let j = judge(&ufw(r), &json!({ "ifaces": null, "addrs": null }));
        assert!(j.stale.is_empty());
        assert_eq!(
            j.verdict,
            Verdict::Scoped(vec![
                "from 198.51.100.0/24".into(),
                "from 192.0.2.0/24 to 192.0.2.111 on enp14s0".into(),
                "from anywhere on OldTunnel".into(),
                "from anywhere on usb0".into(),
            ])
        );
    }

    #[test]
    fn networks_hold_addresses() {
        let ip = |s: &str| s.parse::<IpAddr>().unwrap();
        assert!(within(&ip("192.0.2.7"), "192.0.2.0/24"));
        assert!(!within(&ip("192.0.2.7"), "192.0.2.111"));
        assert!(within(&ip("192.0.2.7"), "0.0.0.0/0"));
        assert!(within(&ip("2001:db8::5"), "2001:db8::/64"));
        assert!(!within(&ip("2001:db8::5"), "192.0.2.0/24"));
        assert!(!within(&ip("192.0.2.7"), "nonsense"));
    }

    #[test]
    fn ufw_settings_and_firewalld_zones_are_read_from_the_tree() {
        let root = std::env::temp_dir().join(format!("haseen-fw-{}", std::process::id()));
        std::fs::create_dir_all(root.join("etc/ufw")).unwrap();
        std::fs::create_dir_all(root.join("etc/default")).unwrap();
        std::fs::create_dir_all(root.join("etc/firewalld/zones")).unwrap();
        std::fs::write(root.join("etc/ufw/ufw.conf"), "# x\nENABLED=yes\n").unwrap();
        std::fs::write(
            root.join("etc/default/ufw"),
            "DEFAULT_INPUT_POLICY=\"drop\"\n",
        )
        .unwrap();
        let sys = Sys {
            root: root.clone(),
            bin: root.join("bin"),
            state_dir: root.join("state"),
            exe: "/bin/false".into(),
        };
        assert!(ufw_enabled(&sys));
        assert_eq!(default_input(&sys), "DROP");
        assert!(!firewalld_open(&sys));
        std::fs::write(
            root.join("etc/firewalld/zones/home.xml"),
            "<zone>\n  <service name=\"samba\"/>\n</zone>\n",
        )
        .unwrap();
        assert!(firewalld_open(&sys));
        std::fs::remove_dir_all(&root).unwrap();
    }
}
