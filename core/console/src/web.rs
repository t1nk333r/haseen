//! The web half's decisions, kept apart from the server so tests can reach
//! them: who may be answered, which headers every answer carries, what a
//! write must prove, and the session cookie (plan 275). The pages are in
//! `ui`.

use crate::proto::Door;
use std::net::{IpAddr, SocketAddr};

/// Why a request is not answered.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Refusal {
    /// The peer is not this machine. Phase 0 listens on loopback only, so
    /// this means the listener is somewhere it should not be.
    NotLoopback,
    /// The Host header names nothing the console answers to: a page on
    /// another site that resolved its own name to 127.0.0.1 (DNS rebinding).
    /// Also no Host, two of them, or an absolute-form request whose own
    /// host differs (RFC 9112 3.2.2: that one wins over the header).
    BadHost,
    /// Anything but GET, HEAD or POST.
    Method,
    /// A network door's check of who is asking failed: another tailnet
    /// user, this machine itself, a Funnel request, another Drivetek Connect user.
    NotOwner,
}

impl Refusal {
    pub fn status(self) -> u16 {
        match self {
            Refusal::NotLoopback | Refusal::BadHost | Refusal::NotOwner => 403,
            Refusal::Method => 405,
        }
    }

    pub fn text(self) -> &'static str {
        match self {
            Refusal::NotLoopback => "haseen console answers this machine only\n",
            Refusal::BadHost => "unknown host name\n",
            Refusal::Method => "GET, HEAD and POST only\n",
            Refusal::NotOwner => "this console answers its owner only\n",
        }
    }
}

/// The Host values the console answers to on its loopback port: both
/// loopback addresses and `localhost`, with the port, as browsers send them.
/// `localhost` is served on 127.0.0.1 and ::1 alike, so that no other local
/// user can take either address of the console's own name (review finding
/// 1: `localhost` tries ::1 first).
pub fn allowed_hosts(listen: SocketAddr) -> Vec<String> {
    let port = listen.port();
    let mut hosts = vec![
        format!("localhost:{port}"),
        format!("127.0.0.1:{port}"),
        format!("[::1]:{port}"),
    ];
    let own = match listen.ip() {
        IpAddr::V4(ip) => format!("{ip}:{port}"),
        IpAddr::V6(ip) => format!("[{ip}]:{port}"),
    };
    if !hosts.contains(&own) {
        hosts.push(own);
    }
    hosts
}

/// The checks every request passes before any route sees it.
/// `hosts` holds every Host header the request carried; `authority` is the
/// request target's own host, when the target is in absolute form.
pub fn admit(
    peer: SocketAddr,
    hosts: &[&str],
    authority: Option<&str>,
    method: &str,
    allowed: &[String],
) -> Result<(), Refusal> {
    if !peer.ip().is_loopback() {
        return Err(Refusal::NotLoopback);
    }
    let known = |h: &str| allowed.iter().any(|a| a.eq_ignore_ascii_case(h));
    let [host] = hosts else {
        return Err(Refusal::BadHost);
    };
    if !known(host) || authority.is_some_and(|a| !known(a)) {
        return Err(Refusal::BadHost);
    }
    if !matches!(method, "GET" | "HEAD" | "POST") {
        return Err(Refusal::Method);
    }
    Ok(())
}

/// A way in, as the browser sees it: the one origin passkeys and cookies
/// are made for.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DoorSite {
    pub door: Door,
    /// The Host the console answers to there: `localhost:8743`.
    pub host: String,
    /// `http://localhost:8743`.
    pub origin: String,
    /// The WebAuthn relying party id: `localhost`.
    pub rp_id: String,
    /// HTTPS, so the cookie can be `__Host-` and Secure.
    pub secure: bool,
}

/// The loopback door. Passkeys cannot belong to an IP address (WebAuthn
/// §5.1.4.1: the relying party id is a domain), so it is `localhost`, and
/// 127.0.0.1 redirects there.
pub fn loopback_site(listen: SocketAddr) -> DoorSite {
    let host = format!("localhost:{}", listen.port());
    DoorSite {
        door: Door::Loopback,
        origin: format!("http://{host}"),
        host,
        rp_id: "localhost".into(),
        secure: false,
    }
}

/// What a write must show before it is read: it came from a page of this
/// origin, not another site's form or script. `Origin` must be exactly the
/// door's, port included (cookies and passkeys are not separated by port,
/// plan 275's review); `Sec-Fetch-Site`, where the browser sends it, must be
/// `same-origin`; and the body is JSON, which no plain form can send.
pub fn check_write(
    origin: Option<&str>,
    fetch_site: Option<&str>,
    content_type: Option<&str>,
    site: &DoorSite,
) -> Result<(), &'static str> {
    if origin != Some(site.origin.as_str()) {
        return Err("the request did not come from this console's page");
    }
    if fetch_site.is_some_and(|f| f != "same-origin") {
        return Err("the request did not come from this console's page");
    }
    let json = content_type.is_some_and(|c| {
        c.split(';')
            .next()
            .is_some_and(|m| m.trim().eq_ignore_ascii_case("application/json"))
    });
    if !json {
        return Err("writes are JSON");
    }
    Ok(())
}

/// The session cookie's name: `__Host-` where the door is HTTPS, so no
/// other host or path can set it. Plain `http://localhost` cannot carry a
/// Secure cookie in every browser, so the loopback door uses a plain name
/// with the same flags otherwise.
pub fn cookie_name(site: &DoorSite) -> &'static str {
    if site.secure {
        "__Host-haseen-console"
    } else {
        "haseen-console"
    }
}

/// `Set-Cookie` for a session: HttpOnly, SameSite=Strict, the whole site,
/// no Max-Age (the session ends in memory; the cookie with the browser).
pub fn session_cookie(site: &DoorSite, token: &str) -> String {
    format!(
        "{}={token}; Path=/; HttpOnly; SameSite=Strict{}",
        cookie_name(site),
        if site.secure { "; Secure" } else { "" }
    )
}

pub fn clear_cookie(site: &DoorSite) -> String {
    format!(
        "{}=; Path=/; HttpOnly; SameSite=Strict; Max-Age=0{}",
        cookie_name(site),
        if site.secure { "; Secure" } else { "" }
    )
}

/// Every value of the session cookie in `Cookie` headers. A page on another
/// port of localhost can plant one of the same name with a narrower path;
/// the caller tries each against its sessions, so a planted cookie neither
/// passes nor shuts the owner out (review finding 7). Browsers send longer
/// paths first, so every value is tried, up to 32 (re-check, finding 3).
pub fn cookie_values(headers: &[&str], name: &str) -> Vec<String> {
    headers
        .iter()
        .flat_map(|h| h.split(';'))
        .filter_map(|pair| pair.trim().split_once('='))
        .filter(|(k, _)| *k == name)
        .map(|(_, v)| v.to_string())
        .filter(|v| !v.is_empty() && v.len() <= 64)
        .take(32)
        .collect()
}

/// Headers on every answer, refusals included. Script comes only from the
/// console's own `/app.js` (passkeys need it), never inline; frames,
/// plugins, forms and other origins are all refused.
pub const SECURITY_HEADERS: &[(&str, &str)] = &[
    (
        "content-security-policy",
        "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; connect-src 'self'; manifest-src 'self'; form-action 'none'; frame-ancestors 'none'; base-uri 'none'",
    ),
    (
        "permissions-policy",
        "publickey-credentials-get=(self), publickey-credentials-create=(self), camera=(), microphone=(), geolocation=(), payment=(), usb=()",
    ),
    ("x-content-type-options", "nosniff"),
    ("x-frame-options", "DENY"),
    ("referrer-policy", "no-referrer"),
    ("cross-origin-opener-policy", "same-origin"),
    ("cross-origin-resource-policy", "same-origin"),
    ("cache-control", "no-store"),
];

pub const CSS: &str = include_str!("../static/console.css");
pub const JS: &str = include_str!("../static/app.js");
pub const ICON: &str = include_str!("../static/icon.svg");
pub const MANIFEST: &str = include_str!("../static/manifest.webmanifest");

/// Text made safe inside HTML elements and attribute values.
pub fn escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&#39;"),
            _ => out.push(c),
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn listen() -> SocketAddr {
        "127.0.0.1:8743".parse().unwrap()
    }

    #[test]
    fn admits_loopback_with_a_known_host() {
        let allowed = allowed_hosts(listen());
        let peer: SocketAddr = "127.0.0.1:50000".parse().unwrap();
        assert_eq!(
            admit(peer, &["127.0.0.1:8743"], None, "GET", &allowed),
            Ok(())
        );
        assert_eq!(
            admit(peer, &["LOCALHOST:8743"], None, "HEAD", &allowed),
            Ok(())
        );
    }

    #[test]
    fn refuses_other_peers_hosts_and_methods() {
        let allowed = allowed_hosts(listen());
        let lo: SocketAddr = "127.0.0.1:50000".parse().unwrap();
        let lan: SocketAddr = "192.168.1.20:50000".parse().unwrap();
        assert_eq!(
            admit(lan, &["127.0.0.1:8743"], None, "GET", &allowed),
            Err(Refusal::NotLoopback)
        );
        let none: [&str; 0] = [];
        for hosts in [
            &none[..],
            &["evil.example:8743"],
            &["127.0.0.1"],
            &["localhost:8744"],
            &["localhost:8743", "evil.example:8743"],
            &["evil.example:8743", "localhost:8743"],
        ] {
            assert_eq!(
                admit(lo, hosts, None, "GET", &allowed),
                Err(Refusal::BadHost),
                "{hosts:?}"
            );
        }
        // An absolute-form target names its own host, which wins.
        assert_eq!(
            admit(
                lo,
                &["localhost:8743"],
                Some("evil.example"),
                "GET",
                &allowed
            ),
            Err(Refusal::BadHost)
        );
        assert_eq!(
            admit(
                lo,
                &["localhost:8743"],
                Some("127.0.0.1:8743"),
                "GET",
                &allowed
            ),
            Ok(())
        );
        for m in ["PUT", "DELETE", "OPTIONS", "PATCH"] {
            assert_eq!(
                admit(lo, &["localhost:8743"], None, m, &allowed),
                Err(Refusal::Method)
            );
        }
    }

    #[test]
    fn the_policy_allows_only_our_own_script() {
        let csp = SECURITY_HEADERS
            .iter()
            .find(|(k, _)| *k == "content-security-policy")
            .unwrap()
            .1;
        assert!(csp.starts_with("default-src 'none'"));
        assert!(csp.contains("script-src 'self';"));
        assert!(!csp.contains("unsafe"));
        assert!(csp.contains("form-action 'none'"));
        assert!(csp.contains("frame-ancestors 'none'"));
    }

    #[test]
    fn a_write_must_come_from_our_page_as_json() {
        let site = loopback_site(listen());
        let ok = Some("http://localhost:8743");
        let json = Some("application/json; charset=utf-8");
        assert_eq!(check_write(ok, Some("same-origin"), json, &site), Ok(()));
        assert_eq!(check_write(ok, None, json, &site), Ok(()));
        for (origin, fetch, ct) in [
            (None, Some("same-origin"), json),
            (Some("http://localhost:8744"), Some("same-origin"), json),
            (Some("http://127.0.0.1:8743"), Some("same-origin"), json),
            (Some("null"), None, json),
            (ok, Some("same-site"), json),
            (ok, Some("cross-site"), json),
            (ok, Some("same-origin"), Some("text/plain")),
            (
                ok,
                Some("same-origin"),
                Some("application/x-www-form-urlencoded"),
            ),
            (ok, Some("same-origin"), None),
        ] {
            assert!(
                check_write(origin, fetch, ct, &site).is_err(),
                "{origin:?} {fetch:?} {ct:?}"
            );
        }
    }

    #[test]
    fn the_loopback_site_is_localhost() {
        let site = loopback_site(listen());
        assert_eq!(site.origin, "http://localhost:8743");
        assert_eq!(site.rp_id, "localhost");
        assert_eq!(cookie_name(&site), "haseen-console");
        let c = session_cookie(&site, "abc");
        assert!(c.contains("HttpOnly") && c.contains("SameSite=Strict") && c.contains("Path=/"));
        assert!(!c.contains("Secure"));
        let secure = DoorSite {
            secure: true,
            ..site
        };
        assert!(session_cookie(&secure, "abc").starts_with("__Host-haseen-console=abc;"));
        assert!(session_cookie(&secure, "abc").ends_with("; Secure"));
    }

    #[test]
    fn every_cookie_of_the_name_is_offered() {
        let name = "haseen-console";
        assert_eq!(cookie_values(&["a=1; haseen-console=xyz"], name), ["xyz"]);
        assert_eq!(
            cookie_values(&["haseen-console=x", "haseen-console=y"], name),
            ["x", "y"]
        );
        assert!(cookie_values(&["haseen-console-other=x"], name).is_empty());
        assert!(cookie_values(&["haseen-console="], name).is_empty());
        let many = "haseen-console=a; haseen-console=b; haseen-console=c; haseen-console=d; haseen-console=e";
        assert_eq!(
            cookie_values(&[many], name).len(),
            5,
            "the fifth is tried too"
        );
    }

    #[test]
    fn localhost_is_served_on_both_loopback_addresses() {
        let hosts = allowed_hosts(listen());
        for h in ["localhost:8743", "127.0.0.1:8743", "[::1]:8743"] {
            assert!(hosts.iter().any(|x| x == h), "{h}");
        }
        assert_eq!(hosts.len(), 3);
    }
}
