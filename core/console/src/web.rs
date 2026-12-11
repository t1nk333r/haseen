//! The web half's decisions, kept apart from the server so tests can reach
//! them: who may be answered, which headers every answer carries, and the
//! page itself (plan 275).

use serde_json::Value;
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
    /// Anything but GET or HEAD: Phase 0 changes nothing.
    Method,
}

impl Refusal {
    pub fn status(self) -> u16 {
        match self {
            Refusal::NotLoopback | Refusal::BadHost => 403,
            Refusal::Method => 405,
        }
    }

    pub fn text(self) -> &'static str {
        match self {
            Refusal::NotLoopback => "haseen console answers this machine only\n",
            Refusal::BadHost => "unknown host name\n",
            Refusal::Method => "read-only\n",
        }
    }
}

/// The Host values the console answers to for a listener: the address
/// itself and `localhost`, both with the port, as browsers send them.
pub fn allowed_hosts(listen: SocketAddr) -> Vec<String> {
    let port = listen.port();
    match listen.ip() {
        IpAddr::V4(ip) => vec![format!("{ip}:{port}"), format!("localhost:{port}")],
        IpAddr::V6(ip) => vec![format!("[{ip}]:{port}"), format!("localhost:{port}")],
    }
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
    if method != "GET" && method != "HEAD" {
        return Err(Refusal::Method);
    }
    Ok(())
}

/// Headers on every answer, refusals included. No script runs yet, so the
/// policy allows none; frames, plugins and other origins are all refused.
pub const SECURITY_HEADERS: &[(&str, &str)] = &[
    (
        "content-security-policy",
        "default-src 'none'; style-src 'self'; img-src 'self'; form-action 'none'; frame-ancestors 'none'; base-uri 'none'",
    ),
    ("x-content-type-options", "nosniff"),
    ("x-frame-options", "DENY"),
    ("referrer-policy", "no-referrer"),
    ("cross-origin-opener-policy", "same-origin"),
    ("cross-origin-resource-policy", "same-origin"),
    ("cache-control", "no-store"),
];

pub const CSS: &str = include_str!("../static/console.css");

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

/// What the dashboard shows: the helper's `status` and `audit.tail` answers,
/// or why the helper could not give them.
pub struct View<'a> {
    pub listen: SocketAddr,
    pub status: Result<&'a Value, &'a str>,
    pub audit: Result<&'a Value, &'a str>,
}

fn row(label: &str, value: &str) -> String {
    format!(
        "<div class=\"row\"><span class=\"muted\">{}</span><span>{}</span></div>",
        escape(label),
        value
    )
}

fn tag(text: &str, kind: &str) -> String {
    format!("<span class=\"tag {kind}\">{}</span>", escape(text))
}

/// The read-only dashboard. Every value from the helper is escaped.
pub fn dashboard(v: &View) -> String {
    let (host, helper_card, owner) = match v.status {
        Ok(s) => {
            let host = s["hostname"].as_str().unwrap_or("this machine").to_string();
            let verbs: Vec<&str> = s["verbs"]
                .as_array()
                .map(|a| a.iter().filter_map(Value::as_str).collect())
                .unwrap_or_default();
            let card = [
                row("Reachable", &tag("yes", "ok")),
                row("Version", &escape(s["version"].as_str().unwrap_or("?"))),
                row(
                    "Verbs",
                    &format!("<span class=\"mono\">{}</span>", escape(&verbs.join(" "))),
                ),
            ]
            .concat();
            let owner = if s["claimed"] == true {
                row("Owner", &tag("claimed", "ok"))
            } else {
                row("Owner", &tag("not claimed", "warn"))
            };
            (host, card, owner)
        }
        Err(e) => (
            "this machine".into(),
            [row("Reachable", &tag("no", "no")), row("Why", &escape(e))].concat(),
            row("Owner", &tag("unknown", "warn")),
        ),
    };
    let doors = match v.status {
        Ok(s) => ["tailscale", "pangolin"]
            .iter()
            .map(|d| {
                let label = if *d == "tailscale" {
                    "Tailscale"
                } else {
                    "Pangolin"
                };
                let on = s["doors"][*d] == true;
                row(
                    label,
                    &if on {
                        tag("open", "ok")
                    } else {
                        tag("closed", "def")
                    },
                )
            })
            .collect::<String>(),
        Err(_) => String::new(),
    };
    let audit = match v.audit {
        Ok(a) => {
            let entries = a["entries"].as_array().cloned().unwrap_or_default();
            if entries.is_empty() {
                "<p class=\"muted\">Nothing recorded yet.</p>".to_string()
            } else {
                let items: String = entries
                    .iter()
                    .rev()
                    .map(|e| {
                        let outcome = if e["ok"] == true {
                            tag("done", "ok")
                        } else {
                            tag("refused", "no")
                        };
                        format!(
                            "<li><span class=\"mono muted\">{}</span><span class=\"mono\">{}</span>{}<span class=\"muted\">{}</span></li>",
                            escape(e["time"].as_str().unwrap_or("")),
                            escape(e["verb"].as_str().unwrap_or("-")),
                            outcome,
                            escape(e["error"].as_str().unwrap_or("")),
                        )
                    })
                    .collect();
                format!("<ul class=\"timeline\">{items}</ul>")
            }
        }
        Err(e) => format!("<p class=\"muted\">{}</p>", escape(e)),
    };
    let host = escape(&host);
    format!(
        r#"<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
<title>{host} · haseen console</title>
<link rel="stylesheet" href="/console.css">
</head>
<body>
<main class="app">
<header class="top"><div class="brand">haseen console <small>{host}</small></div><span class="chip ok"><span class="dot"></span>loopback only</span></header>
<div class="grid">
<section class="card"><h2>This machine</h2>{owner}{listen}</section>
<section class="card"><h2>Helper</h2>{helper_card}</section>
<section class="card"><h2>Doors</h2>{doors}<p class="hint">No network door is open. The console answers this machine only.</p></section>
<section class="card wide"><h2>Recent</h2>{audit}</section>
</div>
<p class="hint">Read-only. Console {version}.</p>
</main>
</body>
</html>
"#,
        listen = row(
            "Listening",
            &format!(
                "<span class=\"mono\">{}</span>",
                escape(&v.listen.to_string())
            )
        ),
        version = escape(crate::VERSION),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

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
        for m in ["POST", "PUT", "DELETE", "OPTIONS"] {
            assert_eq!(
                admit(lo, &["localhost:8743"], None, m, &allowed),
                Err(Refusal::Method)
            );
        }
    }

    #[test]
    fn escapes_everything_from_the_helper() {
        let status = json!({
            "hostname": "<script>alert(1)</script>",
            "version": "\"x\"",
            "claimed": false,
            "doors": {},
            "verbs": ["status"],
        });
        let audit =
            json!({ "entries": [ { "time": "t", "verb": "<b>", "ok": false, "error": "a&b" } ] });
        let page = dashboard(&View {
            listen: listen(),
            status: Ok(&status),
            audit: Ok(&audit),
        });
        assert!(!page.contains("<script>"));
        assert!(page.contains("&lt;script&gt;"));
        assert!(page.contains("&lt;b&gt;"));
        assert!(page.contains("a&amp;b"));
        assert!(page.contains("not claimed"));
    }

    #[test]
    fn says_why_the_helper_is_missing() {
        let page = dashboard(&View {
            listen: listen(),
            status: Err("helper not reachable: <gone>"),
            audit: Err("x"),
        });
        assert!(page.contains("helper not reachable: &lt;gone&gt;"));
    }

    #[test]
    fn the_policy_allows_no_script() {
        let csp = SECURITY_HEADERS
            .iter()
            .find(|(k, _)| *k == "content-security-policy")
            .unwrap()
            .1;
        assert!(csp.starts_with("default-src 'none'"));
        assert!(!csp.contains("script-src"));
    }
}
