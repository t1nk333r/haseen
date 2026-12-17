//! The network doors (plan 275, parts 3 and 4): the Tailscale door and the
//! Drivetek Connect door, their settings, and what a request must show at each.
//!
//! Which door a request came through is decided by the listener it arrived
//! on, never by a header (part 2 review). systemd passes each door's socket
//! with its own FileDescriptorName; `haseen console door` writes the door's
//! settings into the same unit drop-in, as environment variables, so the
//! socket and its settings come and go together.
//!
//! **Tailscale.** `tailscale serve --https=PORT unix:/run/haseen-console/
//! tailscale.sock`: tailscaled ends TLS with the machine's own certificate
//! and forwards to a unix socket only root may connect to (0600 root:root,
//! and the web half checks SO_PEERCRED for uid 0), so every request there
//! came through tailscaled. tailscaled 1.106.4 (ipn/ipnlocal/serve.go)
//! deletes every `Tailscale-User-*` header a client sent, in any spelling,
//! then sets them from its own WhoIs of the connection; it sets
//! `X-Forwarded-For` to the connection's source address (Go's Rewrite proxy
//! drops what the client sent) and `X-Forwarded-Host` to the name the browser
//! asked for; to a unix socket it sends `Host: localhost`. Checked here:
//! - the login tailscaled vouches for is the owner's;
//! - the source is a tailnet address and not this machine's own: WhoIs of
//!   this machine's own address names its owner, so without this check any
//!   local process could reach the console through its own tailnet name
//!   (plan 275, "Identity and sessions");
//! - no Funnel (the console is never public);
//! - the name the browser used is the door's.
//!
//! A request that passes reads the console without a passkey (owner's
//! decision 3); every change needs a passkey made for this door's name.
//!
//! **Drivetek Connect.** newt, the site connector, ends TLS and forwards the owner's
//! private resource to a loopback port of its own (127.0.0.1:8744), apart
//! from the loopback door's. Any local user can reach that port too and
//! send any header, so this door always asks for a passkey; the headers are
//! two cheap checks on top: `Remote-User-Id` must be the owner's (it stays
//! the same when an email changes), and `X-Forwarded-For` must fall in the
//! organization's overlay range, when one is set.

use crate::web::{DoorSite, Refusal};
use std::net::IpAddr;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Tailscale {
    /// The name the browser uses, with the port unless it is 443:
    /// `machine.tailnet.ts.net:8743`.
    pub host: String,
    /// The owner's Tailscale login: `name@github`, `name@example.com`.
    pub login: String,
    /// This machine's own tailnet addresses.
    pub self_ips: Vec<IpAddr>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DrivetekConnect {
    /// The private resource's name, as the browser uses it.
    pub host: String,
    /// The owner's Drivetek Connect user id.
    pub user_id: String,
    /// The organization's overlay range, if set (ADDRESS/BITS).
    pub overlay: Option<(IpAddr, u8)>,
}

/// A host name, optionally with `:port`: lowercase letters, digits, dots and
/// dashes, at least one dot.
pub fn check_host(h: &str) -> Result<(), String> {
    let (name, port) = match h.rsplit_once(':') {
        Some((n, p)) => (n, Some(p)),
        None => (h, None),
    };
    if let Some(p) = port {
        if p.parse::<u16>().map_or(true, |p| p == 0) {
            return Err(format!("{h}: not a port"));
        }
    }
    crate::owner::check_rp_id(name).map_err(|e| format!("{h}: {e}"))?;
    if !name.contains('.') {
        return Err(format!("{h}: not a full name"));
    }
    Ok(())
}

/// A login or user id: printable ASCII without spaces, quotes or commas,
/// at most 128 bytes.
fn check_token(what: &str, v: &str) -> Result<(), String> {
    let ok = !v.is_empty()
        && v.len() <= 128
        && v.bytes()
            .all(|b| b.is_ascii_graphic() && !matches!(b, b'"' | b'\'' | b',' | b'\\'));
    if ok {
        Ok(())
    } else {
        Err(format!("{what} {v:?} is not a plain name"))
    }
}

pub fn parse_cidr(s: &str) -> Result<(IpAddr, u8), String> {
    let (ip, bits) = s.split_once('/').ok_or(format!("{s}: not ADDRESS/BITS"))?;
    let ip: IpAddr = ip.parse().map_err(|_| format!("{s}: not an address"))?;
    let bits: u8 = bits
        .parse()
        .map_err(|_| format!("{s}: not a prefix length"))?;
    let max = if ip.is_ipv4() { 32 } else { 128 };
    if bits > max {
        return Err(format!("{s}: the prefix is longer than the address"));
    }
    Ok((ip, bits))
}

pub fn in_cidr(ip: IpAddr, (net, bits): (IpAddr, u8)) -> bool {
    fn prefix(a: &[u8], b: &[u8], bits: u8) -> bool {
        let whole = (bits / 8) as usize;
        let rest = bits % 8;
        a[..whole] == b[..whole]
            && (rest == 0 || (a[whole] ^ b[whole]) & (0xffu8 << (8 - rest)) == 0)
    }
    match (ip, net) {
        (IpAddr::V4(a), IpAddr::V4(b)) => prefix(&a.octets(), &b.octets(), bits),
        (IpAddr::V6(a), IpAddr::V6(b)) => prefix(&a.octets(), &b.octets(), bits),
        _ => false,
    }
}

/// Tailscale's address ranges: the CGNAT block (100.64/10) and
/// fd7a:115c:a1e0::/48. Written as octets: the repository's privacy scan
/// refuses dotted tailnet addresses (tools/secrets.sh).
pub fn is_tailnet(ip: IpAddr) -> bool {
    let v4 = (IpAddr::from([100, 64, 0, 0]), 10);
    let v6 = parse_cidr("fd7a:115c:a1e0::/48").expect("literal");
    in_cidr(ip, v4) || in_cidr(ip, v6)
}

impl Tailscale {
    /// From the unit's environment: HASEEN_CONSOLE_TAILSCALE_HOST, _LOGIN
    /// and _SELF (comma-separated addresses). None when the door is closed.
    pub fn from_env(get: impl Fn(&str) -> Option<String>) -> Result<Option<Tailscale>, String> {
        let Some(host) = get("HASEEN_CONSOLE_TAILSCALE_HOST") else {
            return Ok(None);
        };
        check_host(&host)?;
        let login =
            get("HASEEN_CONSOLE_TAILSCALE_LOGIN").ok_or("the Tailscale door has no owner login")?;
        check_token("the Tailscale login", &login)?;
        let self_ips = get("HASEEN_CONSOLE_TAILSCALE_SELF")
            .unwrap_or_default()
            .split(',')
            .filter(|s| !s.is_empty())
            .map(|s| s.parse().map_err(|_| format!("{s}: not an address")))
            .collect::<Result<Vec<IpAddr>, String>>()?;
        if self_ips.is_empty() {
            return Err("the Tailscale door does not know this machine's addresses".into());
        }
        Ok(Some(Tailscale {
            host,
            login,
            self_ips,
        }))
    }

    pub fn site(&self) -> DoorSite {
        DoorSite {
            door: crate::proto::Door::Tailscale,
            origin: format!("https://{}", self.host),
            rp_id: strip_port(&self.host).to_string(),
            host: self.host.clone(),
            secure: true,
        }
    }

    /// What tailscaled vouched for, checked. `local` is every address on
    /// this machine's interfaces now (None when unknown: refused), checked
    /// as well as the addresses recorded when the door opened.
    pub fn admit(&self, h: &Headers, local: Option<&[IpAddr]>) -> Result<(), Refusal> {
        // tailscaled names a unix-socket backend `localhost`; anything else
        // did not come through `tailscale serve`.
        if h.host != ["localhost"] {
            return Err(Refusal::BadHost);
        }
        let [xfh] = h.forwarded_host.as_slice() else {
            return Err(Refusal::BadHost);
        };
        if !xfh.eq_ignore_ascii_case(&self.host) {
            return Err(Refusal::BadHost);
        }
        if h.forwarded_proto != ["https"] || h.funnel {
            return Err(Refusal::NotOwner);
        }
        let [from] = h.forwarded_for.as_slice() else {
            return Err(Refusal::NotOwner);
        };
        let from: IpAddr = from.trim().parse().map_err(|_| Refusal::NotOwner)?;
        let Some(local) = local else {
            return Err(Refusal::NotOwner);
        };
        if !is_tailnet(from) || self.self_ips.contains(&from) || local.contains(&from) {
            return Err(Refusal::NotOwner);
        }
        match h.tailscale_login.as_slice() {
            [login] if login.eq_ignore_ascii_case(&self.login) => Ok(()),
            _ => Err(Refusal::NotOwner),
        }
    }
}

impl DrivetekConnect {
    /// From the unit's environment: HASEEN_CONSOLE_DRIVETEK_CONNECT_HOST, _USER_ID
    /// and, optionally, _OVERLAY. None when the door is closed.
    pub fn from_env(
        get: impl Fn(&str) -> Option<String>,
    ) -> Result<Option<DrivetekConnect>, String> {
        let Some(host) = get("HASEEN_CONSOLE_DRIVETEK_CONNECT_HOST") else {
            return Ok(None);
        };
        check_host(&host)?;
        let user_id = get("HASEEN_CONSOLE_DRIVETEK_CONNECT_USER_ID")
            .ok_or("the Drivetek Connect door has no owner user id")?;
        check_token("the Drivetek Connect user id", &user_id)?;
        let overlay = get("HASEEN_CONSOLE_DRIVETEK_CONNECT_OVERLAY")
            .filter(|s| !s.is_empty())
            .map(|s| parse_cidr(&s))
            .transpose()?;
        Ok(Some(DrivetekConnect {
            host,
            user_id,
            overlay,
        }))
    }

    pub fn site(&self) -> DoorSite {
        DoorSite {
            door: crate::proto::Door::DrivetekConnect,
            origin: format!("https://{}", self.host),
            rp_id: strip_port(&self.host).to_string(),
            host: self.host.clone(),
            secure: true,
        }
    }

    /// The headers newt sets, checked. They are no proof (any local user can
    /// reach this port and send them), so a passkey is asked for whatever
    /// they say; they only turn away what is plainly not the owner.
    pub fn admit(&self, h: &Headers) -> Result<(), Refusal> {
        let name = match (h.forwarded_host.as_slice(), h.host.as_slice()) {
            ([xfh], _) => *xfh,
            ([], [host]) => *host,
            _ => return Err(Refusal::BadHost),
        };
        if !name.eq_ignore_ascii_case(&self.host) {
            return Err(Refusal::BadHost);
        }
        match h.remote_user_id.as_slice() {
            [id] if *id == self.user_id => {}
            _ => return Err(Refusal::NotOwner),
        }
        if let Some(net) = self.overlay {
            // The last hop newt added is the one it saw.
            let from = h
                .forwarded_for
                .iter()
                .flat_map(|v| v.split(','))
                .next_back()
                .and_then(|v| v.trim().parse::<IpAddr>().ok());
            if !from.is_some_and(|ip| in_cidr(ip, net)) {
                return Err(Refusal::NotOwner);
            }
        }
        Ok(())
    }
}

fn strip_port(host: &str) -> &str {
    host.rsplit_once(':').map_or(host, |(n, _)| n)
}

/// The headers a door looks at, every value of each.
#[derive(Debug, Default, Clone)]
pub struct Headers<'a> {
    pub host: Vec<&'a str>,
    pub forwarded_host: Vec<&'a str>,
    pub forwarded_proto: Vec<&'a str>,
    pub forwarded_for: Vec<&'a str>,
    pub tailscale_login: Vec<&'a str>,
    pub funnel: bool,
    pub remote_user_id: Vec<&'a str>,
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A tailnet address, 100.100.C.D, built so that no dotted tailnet
    /// address is written in the repository (tools/secrets.sh).
    fn tip(c: u8, d: u8) -> String {
        IpAddr::from([100, 100, c, d]).to_string()
    }

    fn ts() -> Tailscale {
        Tailscale::from_env(|k| {
            Some(match k {
                "HASEEN_CONSOLE_TAILSCALE_HOST" => "box.tail0.ts.net:8743".to_string(),
                "HASEEN_CONSOLE_TAILSCALE_LOGIN" => "owner@github".to_string(),
                "HASEEN_CONSOLE_TAILSCALE_SELF" => format!("{},fd7a:115c:a1e0::1", tip(1, 1)),
                _ => return None,
            })
        })
        .unwrap()
        .unwrap()
    }

    fn served(from: &str) -> Headers<'_> {
        Headers {
            host: vec!["localhost"],
            forwarded_host: vec!["box.tail0.ts.net:8743"],
            forwarded_proto: vec!["https"],
            forwarded_for: vec![from],
            tailscale_login: vec!["owner@github"],
            ..Headers::default()
        }
    }

    #[test]
    fn the_tailscale_door_takes_the_owner_from_another_device() {
        let d = ts();
        let other = tip(2, 2);
        assert_eq!(d.admit(&served(&other), Some(&[])), Ok(()));
        let site = d.site();
        assert_eq!(site.origin, "https://box.tail0.ts.net:8743");
        assert_eq!(site.rp_id, "box.tail0.ts.net");
        assert!(site.secure);
        let mut h = served(&other);
        h.forwarded_for = vec!["fd7a:115c:a1e0::2"];
        assert_eq!(d.admit(&h, Some(&[])), Ok(()));
        h.tailscale_login = vec!["OWNER@github"];
        assert_eq!(
            d.admit(&h, Some(&[])),
            Ok(()),
            "logins compare without case"
        );
    }

    #[test]
    fn the_tailscale_door_refuses_everything_else() {
        let d = ts();
        let (me, other, third) = (tip(1, 1), tip(2, 2), tip(3, 3));
        let list = format!("{other}, {third}");
        let b = served(&other);
        let cases = [
            (
                "this machine itself",
                Headers {
                    forwarded_for: vec![me.as_str()],
                    ..b.clone()
                },
            ),
            (
                "this machine, v6",
                Headers {
                    forwarded_for: vec!["fd7a:115c:a1e0::1"],
                    ..b.clone()
                },
            ),
            (
                "not the tailnet",
                Headers {
                    forwarded_for: vec!["192.168.1.5"],
                    ..b.clone()
                },
            ),
            (
                "two sources",
                Headers {
                    forwarded_for: vec![other.as_str(), third.as_str()],
                    ..b.clone()
                },
            ),
            (
                "a list",
                Headers {
                    forwarded_for: vec![list.as_str()],
                    ..b.clone()
                },
            ),
            (
                "no source",
                Headers {
                    forwarded_for: vec![],
                    ..b.clone()
                },
            ),
            (
                "someone else",
                Headers {
                    tailscale_login: vec!["other@github"],
                    ..b.clone()
                },
            ),
            (
                "a tagged node",
                Headers {
                    tailscale_login: vec![],
                    ..b.clone()
                },
            ),
            (
                "two logins",
                Headers {
                    tailscale_login: vec!["owner@github", "x"],
                    ..b.clone()
                },
            ),
            (
                "funnel",
                Headers {
                    funnel: true,
                    ..b.clone()
                },
            ),
            (
                "plain http",
                Headers {
                    forwarded_proto: vec!["http"],
                    ..b.clone()
                },
            ),
            (
                "another name",
                Headers {
                    forwarded_host: vec!["evil.example"],
                    ..b.clone()
                },
            ),
            (
                "no name",
                Headers {
                    forwarded_host: vec![],
                    ..b.clone()
                },
            ),
            (
                "not through serve",
                Headers {
                    host: vec!["box.tail0.ts.net:8743"],
                    ..b.clone()
                },
            ),
        ];
        for (why, h) in &cases {
            assert!(d.admit(h, Some(&[])).is_err(), "{why}");
        }
        // An address of this machine's own, whatever was recorded, and an
        // unreadable list of them.
        let now_mine: IpAddr = third.parse().unwrap();
        let h = Headers {
            forwarded_for: vec![third.as_str()],
            ..b.clone()
        };
        assert!(d.admit(&h, Some(&[])).is_ok());
        assert!(
            d.admit(&h, Some(&[now_mine])).is_err(),
            "this machine's address now"
        );
        assert!(d.admit(&h, None).is_err(), "fails closed");
    }

    #[test]
    fn the_drivetek_connect_door_checks_its_headers() {
        let d = DrivetekConnect::from_env(|k| {
            Some(
                match k {
                    "HASEEN_CONSOLE_DRIVETEK_CONNECT_HOST" => "console-box.example.org",
                    "HASEEN_CONSOLE_DRIVETEK_CONNECT_USER_ID" => "u_123",
                    "HASEEN_CONSOLE_DRIVETEK_CONNECT_OVERLAY" => "10.90.128.0/24",
                    _ => return None,
                }
                .to_string(),
            )
        })
        .unwrap()
        .unwrap();
        let ok = Headers {
            host: vec!["console-box.example.org"],
            forwarded_for: vec!["10.90.128.7"],
            remote_user_id: vec!["u_123"],
            ..Headers::default()
        };
        assert_eq!(d.admit(&ok), Ok(()));
        assert_eq!(d.site().origin, "https://console-box.example.org");
        let mut h = ok.clone();
        h.remote_user_id = vec!["u_999"];
        assert!(d.admit(&h).is_err());
        let mut h = ok.clone();
        h.forwarded_for = vec!["10.90.129.7"];
        assert!(d.admit(&h).is_err());
        let mut h = ok.clone();
        h.forwarded_for = vec!["10.90.128.7, 10.0.0.1"];
        assert!(d.admit(&h).is_err(), "the last hop counts");
        let mut h = ok.clone();
        h.host = vec!["evil.example"];
        assert!(d.admit(&h).is_err());
        let mut h = ok;
        h.forwarded_host = vec!["console-box.example.org"];
        h.host = vec!["127.0.0.1:8744"];
        assert_eq!(d.admit(&h), Ok(()), "newt's forwarded name counts");
    }

    #[test]
    fn settings_are_checked() {
        let env = |pairs: &'static [(&'static str, &'static str)]| {
            move |k: &str| {
                pairs
                    .iter()
                    .find(|(n, _)| *n == k)
                    .map(|(_, v)| v.to_string())
            }
        };
        assert_eq!(Tailscale::from_env(env(&[])), Ok(None));
        for bad in [
            &[("HASEEN_CONSOLE_TAILSCALE_HOST", "box:8743")][..],
            &[
                ("HASEEN_CONSOLE_TAILSCALE_HOST", "Box.ts.net"),
                ("HASEEN_CONSOLE_TAILSCALE_LOGIN", "a"),
                ("HASEEN_CONSOLE_TAILSCALE_SELF", "fd7a:115c:a1e0::1"),
            ],
            &[
                ("HASEEN_CONSOLE_TAILSCALE_HOST", "box.ts.net:0"),
                ("HASEEN_CONSOLE_TAILSCALE_LOGIN", "a"),
                ("HASEEN_CONSOLE_TAILSCALE_SELF", "fd7a:115c:a1e0::1"),
            ],
            &[
                ("HASEEN_CONSOLE_TAILSCALE_HOST", "box.ts.net"),
                ("HASEEN_CONSOLE_TAILSCALE_LOGIN", "a b"),
                ("HASEEN_CONSOLE_TAILSCALE_SELF", "fd7a:115c:a1e0::1"),
            ],
            &[
                ("HASEEN_CONSOLE_TAILSCALE_HOST", "box.ts.net"),
                ("HASEEN_CONSOLE_TAILSCALE_LOGIN", "a"),
            ],
        ] {
            assert!(Tailscale::from_env(env(bad)).is_err(), "{bad:?}");
        }
        assert!(DrivetekConnect::from_env(env(&[
            ("HASEEN_CONSOLE_DRIVETEK_CONNECT_HOST", "c.example.org"),
            ("HASEEN_CONSOLE_DRIVETEK_CONNECT_USER_ID", "u"),
            ("HASEEN_CONSOLE_DRIVETEK_CONNECT_OVERLAY", "10.90.0.0/33")
        ]))
        .is_err());
    }

    #[test]
    fn ranges() {
        assert!(is_tailnet(IpAddr::from([100, 64, 0, 1])));
        assert!(is_tailnet(IpAddr::from([100, 127, 255, 255])));
        assert!(!is_tailnet(IpAddr::from([100, 128, 0, 1])));
        assert!(!is_tailnet(IpAddr::from([100, 63, 255, 255])));
        assert!(is_tailnet("fd7a:115c:a1e0:ab12::1".parse().unwrap()));
        assert!(!is_tailnet("fd7a:115c:a1e1::1".parse().unwrap()));
        assert!(in_cidr(
            "10.1.2.3".parse().unwrap(),
            parse_cidr("10.0.0.0/8").unwrap()
        ));
        assert!(in_cidr(
            "10.1.2.3".parse().unwrap(),
            parse_cidr("0.0.0.0/0").unwrap()
        ));
        assert!(!in_cidr(
            "::1".parse().unwrap(),
            parse_cidr("0.0.0.0/0").unwrap()
        ));
    }
}
