//! The console's pages (plan 275, part 2), rendered on the server. Every
//! value that did not come from this file is escaped. The page asks for no
//! script but `/app.js`, which does the passkey ceremonies, the writes and
//! the local times; without it the pages still read.
//!
//! The look: a sidebar on wide screens and a tab bar on phones, cards on a
//! quiet background, colors only from the variables in `console.css`.

use crate::sys;
use crate::web::{escape, DoorSite};
use serde_json::Value;
use std::time::Duration;

// --- icons: 24×24 strokes, drawn for the console -----------------------------

const LOGO: &str = r#"<svg class="logo" viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M0 0H8V3H3V20H5V5H8V20H10V5H13V20H15V5H20V3H10V0H23V23H0ZM18 8V20H20V8Z"/></svg>"#;

fn icon(name: &str) -> String {
    let d = match name {
        "overview" => "M4 4h7v7H4zM13 4h7v7h-7zM4 13h7v7H4zM13 13h7v7h-7z",
        "activity" => "M3 12h4l3-8 4 16 3-8h4",
        "shield" => "M12 3l8 3v6c0 4.5-3.4 8.3-8 9-4.6-.7-8-4.5-8-9V6z",
        "key" => "M14 15a5 5 0 1 1-10 0 5 5 0 0 1 10 0zM12.5 11.5L20 4M17 7l3 3M15 9l2 2",
        "logout" => "M9 20H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h3M16 16l4-4-4-4M20 12H10",
        "server" => "M4 4h16v7H4zM4 13h16v7H4zM8 7.5h.01M8 16.5h.01",
        "clock" => "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 7v5l3 2",
        "globe" => "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM3 12h18M12 3c2.5 2.6 3.8 5.6 3.8 9s-1.3 6.4-3.8 9c-2.5-2.6-3.8-5.6-3.8-9S9.5 5.6 12 3z",
        "check" => "M5 12.5l4.5 4.5L19 7.5",
        "x" => "M6 6l12 12M18 6L6 18",
        "plus" => "M12 5v14M5 12h14",
        "trash" => "M4 7h16M10 11v6M14 11v6M9 7V4h6v3M6 7l1 13h10l1-13",
        "copy" => "M9 9h11v11H9zM5 15H4V4h11v1",
        "lock" => "M6 11h12v10H6zM8.5 11V8a3.5 3.5 0 0 1 7 0v3",
        "terminal" => "M3 5h18v14H3zM7 9l3 3-3 3M12.5 15H17",
        "gauge" => "M4 16a8 8 0 1 1 16 0M12 16l4-5",
        "memory" => "M5 7h14v10H5zM8 7V4M12 7V4M16 7V4M8 20v-3M12 20v-3M16 20v-3",
        "disk" => "M4 6c0-1.7 3.6-3 8-3s8 1.3 8 3v12c0 1.7-3.6 3-8 3s-8-1.3-8-3zM4 6c0 1.7 3.6 3 8 3s8-1.3 8-3",
        "alert" => "M12 4l9 16H3zM12 10v4M12 17h.01",
        "door" => "M6 21V4h12v17M4 21h16M14.5 12.5h.01",
        "sparkle" => "M12 3l1.8 5.2L19 10l-5.2 1.8L12 17l-1.8-5.2L5 10l5.2-1.8zM19 15l.8 2.2L22 18l-2.2.8L19 21l-.8-2.2L16 18l2.2-.8z",
        "folder" => "M3 6.5A1.5 1.5 0 0 1 4.5 5H9l2 2.5h8.5A1.5 1.5 0 0 1 21 9v9.5a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 18.5z",
        "user" => "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4 21c0-4 3.6-6.5 8-6.5s8 2.5 8 6.5",
        "edit" => "M4 20h4L19 9l-4-4L4 16zM13.5 6.5l4 4",
        "window" => "M3 5h18v14H3zM3 9h18M6 7h.01M8.5 7h.01",
        "variable" => "M8 4c-2 0-3 1-3 3v2.5c0 1-.7 2-2 2.5 1.3.5 2 1.5 2 2.5V17c0 2 1 3 3 3M16 4c2 0 3 1 3 3v2.5c0 1 .7 2 2 2.5-1.3.5-2 1.5-2 2.5V17c0 2-1 3-3 3M9.5 9l5 6M14.5 9l-5 6",
        _ => "",
    };
    format!(r#"<svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="{d}"/></svg>"#)
}

// --- formatting ---------------------------------------------------------------

/// 1.5 GiB, 734 MiB.
pub fn bytes(n: u64) -> String {
    const UNITS: [&str; 5] = ["B", "KiB", "MiB", "GiB", "TiB"];
    let mut v = n as f64;
    let mut u = 0;
    while v >= 1024.0 && u < UNITS.len() - 1 {
        v /= 1024.0;
        u += 1;
    }
    if u == 0 {
        format!("{n} B")
    } else if v >= 100.0 {
        format!("{v:.0} {}", UNITS[u])
    } else {
        format!("{v:.1} {}", UNITS[u])
    }
}

/// 3 days 4 h, 5 h 12 min, 7 min.
pub fn span(secs: u64) -> String {
    let (d, h, m) = (secs / 86_400, secs / 3600 % 24, secs / 60 % 60);
    match (d, h) {
        (0, 0) => format!("{} min", m.max(1)),
        (0, _) => format!("{h} h {m} min"),
        (1, _) => format!("1 day {h} h"),
        _ => format!("{d} days {h} h"),
    }
}

/// A time the browser shows in the reader's zone ("3 min ago", the full
/// time on hover); without the script, the UTC time.
fn time_rfc3339(rfc: &str) -> String {
    let shown = rfc.replace('T', " ").replace('Z', " UTC");
    format!(
        r#"<time datetime="{}" data-rel>{}</time>"#,
        escape(rfc),
        escape(&shown)
    )
}

fn time_unix(secs: u64) -> String {
    time_rfc3339(&sys::rfc3339(secs))
}

fn percent(used: u64, total: u64) -> u64 {
    (used.saturating_mul(100).saturating_add(total / 2))
        .checked_div(total)
        .unwrap_or(0)
}

/// A load average as a share of the CPUs, rounded; more than full is 100.
fn load_percent(load: f64, cpus: u64) -> u64 {
    if cpus == 0 || !load.is_finite() || load <= 0.0 {
        return 0;
    }
    ((load / cpus as f64) * 100.0).round().min(100.0) as u64
}

/// A thin usage bar: an SVG, because the policy allows no inline style.
fn bar(pct: u64) -> String {
    let pct = pct.min(100);
    let tone = match pct {
        0..=74 => "ok",
        75..=89 => "warn",
        _ => "no",
    };
    format!(
        r#"<svg class="bar {tone}" viewBox="0 0 100 6" preserveAspectRatio="none" role="img" aria-label="{pct}%"><rect class="track" width="100" height="6" rx="3"/><rect class="fill" width="{pct}" height="6" rx="3"/></svg>"#
    )
}

fn door_label(site: &DoorSite) -> &'static str {
    match site.door {
        crate::proto::Door::Loopback => "This machine",
        crate::proto::Door::Tailscale => "Tailscale",
        crate::proto::Door::DrivetekConnect => "Drivetek Connect",
    }
}

// --- page frames --------------------------------------------------------------

/// The CSRF token is never in a page: the sign-in's answer gives it to the
/// script (plan 275, part 2 review, finding 2).
fn head(title: &str, host: &str) -> String {
    format!(
        r##"<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="color-scheme" content="light dark">
<meta name="theme-color" content="#f6f6f8" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#111114" media="(prefers-color-scheme: dark)">
<meta name="referrer" content="no-referrer">
<title>{} · {}</title>
<link rel="icon" href="/icon.svg" type="image/svg+xml">
<link rel="manifest" href="/manifest.webmanifest">
<link rel="stylesheet" href="/console.css">
<script src="/app.js" defer></script>
</head>
"##,
        escape(title),
        escape(host)
    )
}

const TOAST: &str =
    r#"<div class="toast" role="status" aria-live="polite" data-toast hidden></div>"#;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Page {
    Overview,
    Ssh,
    Samba,
    Env,
    Cpa,
    Activity,
    Security,
}

impl Page {
    fn all() -> [Page; 7] {
        [
            Page::Overview,
            Page::Ssh,
            Page::Samba,
            Page::Env,
            Page::Cpa,
            Page::Activity,
            Page::Security,
        ]
    }

    fn path(self) -> &'static str {
        match self {
            Page::Overview => "/",
            Page::Ssh => "/ssh",
            Page::Samba => "/samba",
            Page::Env => "/env",
            Page::Cpa => "/cpa",
            Page::Activity => "/activity",
            Page::Security => "/security",
        }
    }

    fn title(self) -> &'static str {
        match self {
            Page::Overview => "Overview",
            Page::Ssh => "SSH",
            Page::Samba => "Sharing",
            Page::Env => "Variables",
            Page::Cpa => "AI tools",
            Page::Activity => "Activity",
            Page::Security => "Security",
        }
    }

    fn icon(self) -> &'static str {
        match self {
            Page::Overview => "overview",
            Page::Ssh => "terminal",
            Page::Samba => "folder",
            Page::Env => "variable",
            Page::Cpa => "sparkle",
            Page::Activity => "activity",
            Page::Security => "shield",
        }
    }
}

/// A change waiting for the owner's confirmation (plan 276).
#[derive(Debug, Clone)]
pub struct PendingView {
    pub id: String,
    pub summary: String,
    /// Seconds until it is undone, at the time the page was made.
    pub left: u64,
}

/// What every signed-in page shares.
pub struct Frame<'a> {
    pub host: &'a str,
    pub site: &'a DoorSite,
    /// Tailscale vouched for the owner, who has not signed in with a
    /// passkey: the pages read, and every change asks for one.
    pub read_only: bool,
    pub doors: Doors,
    pub pending: Option<PendingView>,
}

/// The network doors that are open, by the name each answers to.
#[derive(Debug, Clone, Default)]
pub struct Doors {
    pub tailscale: Option<String>,
    pub drivetek_connect: Option<String>,
}

fn nav(active: Page, class: &str) -> String {
    let items: String = Page::all()
        .iter()
        .map(|p| {
            let current = if *p == active {
                r#" aria-current="page""#
            } else {
                ""
            };
            format!(
                r#"<a class="nav-item" href="{}"{current}>{}<span>{}</span></a>"#,
                p.path(),
                icon(p.icon()),
                p.title()
            )
        })
        .collect();
    format!(r#"<nav class="{class}" aria-label="Sections">{items}</nav>"#)
}

/// The change waiting for its confirmation, on every page: what it did, how
/// long is left, and Keep or Undo (only to a session that may write).
fn pending_banner(f: &Frame) -> String {
    let Some(p) = &f.pending else {
        return String::new();
    };
    let buttons = if f.read_only {
        r#"<p>Sign in with a passkey to keep it.</p>"#.to_string()
    } else {
        format!(
            r#"<div class="banner-actions"><button class="btn primary small" type="button" data-action="change-confirm" data-id="{id}">{}<span>Keep it</span></button><button class="btn small" type="button" data-action="change-revert" data-id="{id}">Undo now</button></div>"#,
            icon("check"),
            id = escape(&p.id)
        )
    };
    format!(
        r#"<div class="banner warn pending" role="alert">{}<div><strong>{}</strong><p>Undone in <span class="mono" data-countdown="{}">{}:{:02}</span> unless you keep it, so a change that cut you off puts itself back.</p>{buttons}</div></div>"#,
        icon("clock"),
        escape(&p.summary),
        p.left,
        p.left / 60,
        p.left % 60,
    )
}

fn app_page(f: &Frame, page: Page, lede: &str, actions: &str, body: &str) -> String {
    let host = escape(f.host);
    let (account, account_small, banner) = if f.read_only {
        (
            format!(
                r#"<a class="btn ghost small" href="/signin">{}<span>Sign in to change</span></a>"#,
                icon("key")
            ),
            format!(
                r#"<a class="icon-btn" href="/signin" aria-label="Sign in to change">{}</a>"#,
                icon("key")
            ),
            format!(
                r#"<div class="banner info">{}<div><strong>Read-only over Tailscale</strong><p>Tailscale says it is you. To change anything, <a href="/signin">sign in with a passkey</a> made for this address.</p></div></div>"#,
                icon("shield")
            ),
        )
    } else {
        (
            format!(
                r#"<button class="btn ghost small" type="button" data-action="logout">{}<span>Sign out</span></button>"#,
                icon("logout")
            ),
            format!(
                r#"<button class="icon-btn" type="button" data-action="logout" aria-label="Sign out">{}</button>"#,
                icon("logout")
            ),
            String::new(),
        )
    };
    format!(
        r##"{head}<body>
<a class="skip" href="#main">Skip to content</a>
<div class="shell">
<aside class="sidebar">
<a class="brand" href="/">{LOGO}<span class="brand-text"><strong>haseen</strong><span>console</span></span></a>
{nav}
<div class="sidebar-foot">
<div class="machine"><span class="dot ok"></span><div><strong>{host}</strong><span>{door}</span></div></div>
{account}
</div>
</aside>
<div class="main">
<header class="topbar">
<a class="brand" href="/">{LOGO}<span class="brand-text"><strong>{host}</strong><span>haseen console</span></span></a>
{account_small}
</header>
<main class="content" id="main">
<div class="page-head"><div><p class="eyebrow">{host}</p><h1>{title}</h1><p class="lede">{lede}</p></div>{actions}</div>
{banner}
{waiting}
{body}
</main>
<footer class="foot">haseen console {version} · {door} · <span class="mono">{origin}</span></footer>
</div>
</div>
{tabbar}
{TOAST}
</body>
</html>
"##,
        head = head(page.title(), f.host),
        nav = nav(page, "nav"),
        tabbar = nav(page, "tabbar"),
        door = door_label(f.site),
        title = page.title(),
        waiting = pending_banner(f),
        version = escape(crate::VERSION),
        origin = escape(&f.site.origin),
    )
}

fn auth_page(title: &str, host: &str, body: &str) -> String {
    let h = escape(host);
    format!(
        r##"{head}<body class="auth">
<main class="auth-card" id="main">
<div class="auth-brand">{LOGO}<div><strong>haseen console</strong><span>{h}</span></div></div>
{body}
</main>
<p class="auth-foot">Owner-only. Every change and every refusal is recorded.</p>
{TOAST}
</body>
</html>
"##,
        head = head(title, host),
    )
}

// --- signed out -----------------------------------------------------------------

fn enroll_form(button: &str, label: &str) -> String {
    format!(
        r#"<form class="stack" data-form="enroll" novalidate>
<label class="field"><span>Code</span><input name="code" autocomplete="one-time-code" autocapitalize="characters" spellcheck="false" placeholder="XXXX-XXXX-XXXX" maxlength="20" required></label>
<label class="field"><span>Name this passkey</span><input name="label" value="{}" maxlength="40" required></label>
<button class="btn primary block" type="submit">{}<span>{}</span></button>
<p class="form-error" data-error role="alert" hidden></p>
</form>"#,
        escape(label),
        icon("key"),
        escape(button)
    )
}

fn command(cmd: &str) -> String {
    format!(
        r#"<div class="command"><code>{c}</code><button class="icon-btn" type="button" data-copy="{c}" aria-label="Copy the command">{}</button></div>"#,
        icon("copy"),
        c = escape(cmd)
    )
}

/// The command that makes a code for this door: a code works at the one
/// door it was made for (doors review, finding 3).
fn claim_command(site: &DoorSite) -> String {
    match site.door {
        crate::proto::Door::Loopback => "sudo haseen console claim".into(),
        d => format!("sudo haseen console claim --door {}", d.as_str()),
    }
}

/// Nobody owns the machine: the claim.
pub fn claim(host: &str, site: &DoorSite) -> String {
    let body = format!(
        r#"<h1>Claim this machine</h1>
<p class="lede">Nobody owns this console yet. Prove you can run commands as root on {h}, then make a passkey: it is how you will sign in from now on.</p>
<ol class="steps">
<li><span class="step-n">1</span><div class="step-body"><strong>Get a one-time code</strong><p class="muted">In a terminal on {h}:</p>{cmd}<p class="hint">The code works once, for ten minutes.</p></div></li>
<li><span class="step-n">2</span><div class="step-body"><strong>Make your passkey</strong>{form}</div></li>
</ol>"#,
        h = escape(host),
        cmd = command(&claim_command(site)),
        form = enroll_form("Create passkey", "This computer"),
    );
    auth_page("Claim", host, &body)
}

/// Owned, signed out: sign in, or enroll another passkey with a code.
pub fn login(host: &str, site: &DoorSite, has_passkey_here: bool) -> String {
    let main = if has_passkey_here {
        format!(
            r#"<button class="btn primary block" type="button" data-action="login">{}<span>Sign in with a passkey</span></button>
<p class="form-error" data-error role="alert" hidden></p>"#,
            icon("key")
        )
    } else {
        format!(
            r#"<div class="banner info">{}<div><strong>No passkey for {} yet</strong><p>Passkeys belong to one address. Make one for this address with a code below.</p></div></div>"#,
            icon("key"),
            escape(&site.rp_id)
        )
    };
    let body = format!(
        r#"<h1>Sign in</h1>
<p class="lede">Use the passkey you made for this console.</p>
{main}
<details class="disclosure"{open}>
<summary>New device, or lost your passkey?</summary>
<div class="disclosure-body">
<p class="muted">On {h}, make a one-time code. It adds one passkey here:</p>
{add}
{reset}
{form}
</div>
</details>"#,
        h = escape(host),
        open = if has_passkey_here { "" } else { " open" },
        add = command(&claim_command(site)),
        // A reset works only on the machine itself, never through a door.
        reset = if site.door == crate::proto::Door::Loopback {
            format!(
                r#"<p class="muted">Lost every passkey? This code replaces them all and signs everyone out:</p>{}"#,
                command("sudo haseen console claim --reset")
            )
        } else {
            r#"<p class="muted">Lost every passkey? A reset works only at the machine itself, at http://localhost:8743.</p>"#.to_string()
        },
        form = enroll_form("Create passkey", "New passkey"),
    );
    auth_page("Sign in", host, &body)
}

/// The helper does not answer: nothing can be checked, so nothing is shown
/// but why.
pub fn unavailable(host: &str, why: &str) -> String {
    let body = format!(
        r#"<div class="banner no">{}<div><strong>The console cannot reach its helper</strong><p>{}</p></div></div>
<p class="muted">On {}, <code>haseen console status</code> says what is missing.</p>"#,
        icon("alert"),
        escape(why),
        escape(host)
    );
    auth_page("Unavailable", host, &body)
}

// --- signed in --------------------------------------------------------------------

/// How an audit entry reads: an icon, a sentence and a tone.
/// A recorded detail as a sentence: its first letter capitalized, or
/// `fallback` when there is none.
fn sentence(detail: &str, fallback: &str) -> String {
    let mut c = detail.chars();
    match c.next() {
        Some(f) => f.to_uppercase().chain(c).collect(),
        None => fallback.to_string(),
    }
}

fn describe(e: &Value) -> (&'static str, String, &'static str) {
    let verb = e["verb"].as_str().unwrap_or("-");
    let ok = e["ok"] == true;
    let detail = e["detail"].as_str().unwrap_or("");
    let door = match detail {
        "loopback" => " on this machine",
        "tailscale" => " over Tailscale",
        "drivetek-connect" => " over Drivetek Connect",
        _ => "",
    };
    if !ok {
        let what = match verb {
            "session.login" => "Sign-in refused".to_string(),
            "claim.check" => "Wrong claim code".to_string(),
            "claim.begin" => "Claim code refused".to_string(),
            "-" => "Request refused".to_string(),
            v => format!("Refused: {v}"),
        };
        return ("x", what, "no");
    }
    match verb {
        "session.login" => ("key", format!("Signed in{door}"), "ok"),
        "session.logout" => ("logout", format!("Signed out{door}"), "def"),
        "claim.begin" => (
            "terminal",
            match detail {
                "claim" => "Claim code made".into(),
                "add" => "Code made to add a passkey".into(),
                "reset" => "Reset code made".into(),
                _ => "Code made".into(),
            },
            "def",
        ),
        "owner.enroll" => (
            "shield",
            match detail {
                "claim" => "Machine claimed".into(),
                "reset" => "Passkeys reset".into(),
                _ => "Passkey added with a code".into(),
            },
            "ok",
        ),
        "passkey.add" => ("plus", "Passkey added".into(), "ok"),
        "passkey.remove" => ("trash", "Passkey removed".into(), "warn"),
        // Changes record what they did; the entry says it in words.
        "ssh.set" => ("terminal", sentence(detail, "SSH changed"), "warn"),
        "change.confirm" => ("check", sentence(detail, "Change kept"), "ok"),
        "change.revert" => ("clock", sentence(detail, "Change undone"), "warn"),
        v if v.starts_with("samba.") => ("folder", sentence(detail, "Sharing changed"), "def"),
        v if v.starts_with("env.") => ("variable", sentence(detail, "Variable changed"), "def"),
        v if v.starts_with("cpa.") => ("sparkle", sentence(detail, "CPA changed"), "def"),
        v => ("activity", v.to_string(), "def"),
    }
}

fn timeline(entries: &[Value], empty: &str) -> String {
    if entries.is_empty() {
        return format!(r#"<p class="empty">{}</p>"#, escape(empty));
    }
    let items: String = entries
        .iter()
        .rev()
        .map(|e| {
            let (ic, what, tone) = describe(e);
            let error = e["error"]
                .as_str()
                .map(|x| format!(r#"<span class="event-why">{}</span>"#, escape(x)))
                .unwrap_or_default();
            format!(
                r#"<li class="event"><span class="event-icon {tone}">{}</span><div class="event-main"><span class="event-what">{}</span>{error}</div>{}</li>"#,
                icon(ic),
                escape(&what),
                time_rfc3339(e["time"].as_str().unwrap_or("")),
            )
        })
        .collect();
    format!(r#"<ul class="timeline">{items}</ul>"#)
}

fn entries(audit: Result<&Value, &str>) -> Result<Vec<Value>, String> {
    audit
        .map(|a| a["entries"].as_array().cloned().unwrap_or_default())
        .map_err(str::to_string)
}

fn stat(ic: &str, label: &str, value: &str, extra: &str, sub: &str) -> String {
    format!(
        r#"<div class="stat"><span class="stat-label">{}{}</span><strong class="stat-value">{}</strong>{extra}<span class="stat-sub">{}</span></div>"#,
        icon(ic),
        escape(label),
        escape(value),
        escape(sub)
    )
}

fn kv(rows: &[(&str, String)]) -> String {
    let inner: String = rows
        .iter()
        .map(|(k, v)| format!("<div><dt>{}</dt><dd>{v}</dd></div>", escape(k)))
        .collect();
    format!(r#"<dl class="kv">{inner}</dl>"#)
}

pub fn overview(
    f: &Frame,
    status: Result<&Value, &str>,
    system: &Value,
    owner: &Value,
    audit: Result<&Value, &str>,
    door_status: Option<&Value>,
) -> String {
    let u = |k: &str| system[k].as_u64();
    let stats = {
        let up = u("uptime").map(span).unwrap_or_else(|| "?".into());
        let load = system["load"].as_array().cloned().unwrap_or_default();
        let l = |i: usize| load.get(i).and_then(Value::as_f64).unwrap_or(0.0);
        let mem = match (u("memory_total"), u("memory_available")) {
            (Some(t), Some(a)) => {
                let used = t.saturating_sub(a);
                let p = percent(used, t);
                stat(
                    "memory",
                    "Memory",
                    &format!("{p}%"),
                    &bar(p),
                    &format!("{} of {}", bytes(used), bytes(t)),
                )
            }
            _ => String::new(),
        };
        let disk = match (u("disk_total"), u("disk_free")) {
            (Some(t), Some(fr)) => {
                let used = t.saturating_sub(fr);
                let p = percent(used, t);
                stat(
                    "disk",
                    "Disk",
                    &format!("{p}%"),
                    &bar(p),
                    &format!("{} free of {} on /", bytes(fr), bytes(t)),
                )
            }
            _ => String::new(),
        };
        // The bar is the last minute's load as a share of the CPUs: 16
        // programs wanting a 16-CPU machine fill it.
        let load = match u("cpus") {
            Some(cpus) => stat(
                "gauge",
                "Load",
                &format!("{:.2}", l(0)),
                &bar(load_percent(l(0), cpus)),
                &format!(
                    "of {cpus} {} · {:.2} over 15 min",
                    if cpus == 1 { "core" } else { "cores" },
                    l(2)
                ),
            ),
            None => stat(
                "gauge",
                "Load",
                &format!("{:.2}", l(0)),
                "",
                &format!("{:.2} · {:.2} (5, 15 min)", l(1), l(2)),
            ),
        };
        format!(
            r#"<section class="stats" aria-label="This machine now">{}{load}{mem}{disk}</section>"#,
            stat("clock", "Up", &up, "", "since the last boot"),
        )
    };
    let machine = {
        let mut rows = vec![
            ("Host name", escape(f.host)),
            ("Kernel", escape(system["kernel"].as_str().unwrap_or("?"))),
            (
                "Architecture",
                escape(system["arch"].as_str().unwrap_or("?")),
            ),
        ];
        let version = status
            .ok()
            .and_then(|s| s["version"].as_str())
            .unwrap_or("?");
        rows.push((
            "haseen",
            format!(r#"<span class="mono">{}</span>"#, escape(version)),
        ));
        if let Some(c) = owner["created"].as_u64() {
            rows.push(("Claimed", time_unix(c)));
        }
        kv(&rows)
    };
    let doors = {
        let row = |ic: &str, name: &str, note: &str, on: bool, here: bool| {
            let pill = match (on, here) {
                (_, true) => r#"<span class="pill ok">You are here</span>"#,
                (true, false) => r#"<span class="pill ok">Open</span>"#,
                (false, false) => r#"<span class="pill">Closed</span>"#,
            };
            format!(
                r#"<li class="door">{}<div><strong>{}</strong><span>{}</span></div>{pill}</li>"#,
                icon(ic),
                escape(name),
                escape(note)
            )
        };
        let here = |d| f.site.door == d;
        use crate::proto::Door;
        let d = &f.doors;
        format!(
            r#"<ul class="doors">{}{}{}</ul><p class="hint">{}</p>"#,
            row(
                "server",
                "This machine",
                "localhost, never the network",
                true,
                here(Door::Loopback)
            ),
            row(
                "globe",
                "Tailscale",
                d.tailscale.as_deref().unwrap_or("your tailnet, HTTPS"),
                d.tailscale.is_some(),
                here(Door::Tailscale)
            ),
            row(
                "door",
                "Drivetek Connect",
                d.drivetek_connect
                    .as_deref()
                    .unwrap_or("a private resource, passkey always"),
                d.drivetek_connect.is_some(),
                here(Door::DrivetekConnect)
            ),
            if d.tailscale.is_none() && d.drivetek_connect.is_none() {
                "Network doors stay closed until the owner opens one: the Drivetek Connect door below, or haseen console door."
            } else {
                "Each door has its own passkeys: add one at each address you use."
            }
        )
    };
    let recent = match entries(audit) {
        Ok(mut e) => {
            let n = e.len();
            e.drain(..n.saturating_sub(6));
            timeline(&e, "Nothing recorded yet.")
        }
        Err(why) => format!(r#"<p class="empty">{}</p>"#, escape(&why)),
    };
    let drivetek_connect = drivetek_connect_card(f, door_status);
    let body = format!(
        r#"{stats}
<div class="grid">
<section class="card"><header class="card-head"><h2>{}This machine</h2></header>{machine}</section>
<section class="card"><header class="card-head"><h2>{}Ways in</h2></header>{doors}</section>
{drivetek_connect}
<section class="card wide"><header class="card-head"><h2>{}Recent activity</h2><a class="link" href="/activity">All activity</a></header>{recent}</section>
</div>"#,
        icon("server"),
        icon("globe"),
        icon("activity"),
    );
    app_page(
        f,
        Page::Overview,
        "How this machine is doing, and who came in.",
        "",
        &body,
    )
}

/// The Drivetek Connect door from the Overview (plan 289): a form to open it while it
/// is closed, and while it is open its address, its connector, a code for a
/// passkey there and a way to close it. Nothing for a viewer who may not
/// write, or when the helper cannot say.
fn drivetek_connect_card(f: &Frame, st: Option<&Value>) -> String {
    let Some(st) = st else {
        return String::new();
    };
    if f.read_only {
        return String::new();
    }
    let p = &st["drivetek_connect"];
    let head = format!(
        r#"<header class="card-head"><h2>{}The Drivetek Connect door</h2></header>"#,
        icon("door")
    );
    let result = r#"<div class="door-result" data-door-result hidden></div>"#;
    if p["open"] == true {
        let host = p["host"].as_str().unwrap_or("?");
        let newt = &p["newt"];
        let connector = if p["connector"] == true {
            let state = if newt["active"] == true {
                r#"<span class="pill ok">Running</span>"#
            } else {
                r#"<span class="pill warn-pill">Not running</span>"#
            };
            format!(
                r#"<li class="door">{}<div><strong>newt {}</strong><span>site {} at {}</span></div>{state}</li>"#,
                icon("server"),
                escape(newt["version"].as_str().unwrap_or("")),
                escape(p["site_id"].as_str().unwrap_or("?")),
                escape(p["endpoint"].as_str().unwrap_or("?")),
            )
        } else {
            format!(
                r#"<li class="door">{}<div><strong>Your own connector</strong><span>a Drivetek Connect site of yours sends the resource to {}</span></div></li>"#,
                icon("server"),
                escape(st["listen"].as_str().unwrap_or("127.0.0.1:8744")),
            )
        };
        let ours = p["connector"] == true;
        // A newer pin (an update of haseen) reaches a running connector
        // only when asked (review finding 5).
        let stale = if ours && newt["current"] != true {
            format!(
                r#"<div class="banner warn">{}<div><strong>newt is not the version haseen pins</strong><p>The console downloads newt {} and checks it, then restarts the connector.</p><button class="btn small" type="button" data-action="newt-update">Update newt</button></div></div>"#,
                icon("alert"),
                escape(newt["version"].as_str().unwrap_or(""))
            )
        } else {
            String::new()
        };
        let here = f.site.door == crate::proto::Door::DrivetekConnect;
        let close_note = match (ours, here) {
            (_, true) => "You came in through this door: closing it ends this visit.",
            (true, false) => "Closing stops newt and removes its credentials; then delete the site in Drivetek Connect.",
            (false, false) => "Remove the console's resource in Drivetek Connect before closing: the port it frees could be taken by another user here.",
        };
        return format!(
            r#"<section class="card wide" id="drivetek-connect-door">{head}
{stale}<ul class="doors"><li class="door">{}<div><strong><a href="https://{h}">https://{h}</a></strong><span>a private resource; every visit asks for a passkey made there</span></div><span class="pill ok">Open</span></li>{connector}</ul>
<div class="form-foot"><button class="btn primary" type="button" data-action="door-code" data-door="drivetek-connect">{}<span>Add a passkey there</span></button><button class="btn danger-outline door-close" type="button" data-action="door-close" data-ours="{ours}">{}<span>Close the door</span></button></div>
<p class="hint">{close_note}</p>
{result}
<p class="form-error" data-error role="alert" hidden></p>
</section>"#,
            icon("door"),
            icon("key"),
            icon("x"),
            h = escape(host),
        );
    }
    if st["ready"] != true {
        return format!(
            r#"<section class="card wide" id="drivetek-connect-door">{head}<p class="empty">This machine's console was installed before the door could open from here. This makes what it needs:</p>{}</section>"#,
            command("haseen layer apply console")
        );
    }
    format!(
        r#"<section class="card wide" id="drivetek-connect-door">{head}
<p class="muted">The console at a name of your own through Drivetek Connect, for your Drivetek Connect user alone. This machine runs newt, the site connector, which keeps the private resource in Drivetek Connect.</p>
<details class="disclosure">
<summary>Open the Drivetek Connect door</summary>
<div class="disclosure-body">
<ol class="door-steps">
<li>In Drivetek Connect, add a site of type <strong>Newt</strong> for this machine and keep its ID and secret.</li>
<li>Fill in the form; the console downloads newt {v}, checks it against the SHA-256 haseen pins, and starts it.</li>
<li>Open the new address on a device with the Drivetek Connect app connected and add a passkey there with the code the console shows.</li>
</ol>
<form class="settings" data-form="door" autocomplete="off" novalidate>
<div class="field-row">
<label class="field"><span>Address</span><input name="name" autocomplete="off" spellcheck="false" placeholder="console-{host}.example.org" required></label>
<label class="field"><span>Drivetek Connect server</span><input name="endpoint" type="url" autocomplete="off" spellcheck="false" placeholder="https://connect.example.org" required></label>
</div>
<div class="field-row">
<label class="field"><span>Site ID</span><input name="site_id" autocomplete="off" spellcheck="false" required></label>
<label class="field"><span>Site secret</span><input name="secret" type="password" autocomplete="new-password" spellcheck="false" required></label>
</div>
<div class="field-row">
<label class="field"><span>Your Drivetek Connect email</span><input name="grant" type="email" autocomplete="off" spellcheck="false" required></label>
<label class="field"><span>Your Drivetek Connect user ID</span><input name="user_id" autocomplete="off" spellcheck="false" required></label>
</div>
<p class="hint">The address becomes a private resource granted to that email only. The user ID is on your user's page in Drivetek Connect; the console checks it on every visit. The secret is kept in a file only root can read and is never shown again.</p>
<div class="form-foot"><button class="btn primary" type="submit">{}<span>Open the door</span></button><span class="hint">The console restarts afterward and signs you out here.</span></div>
<p class="hint" data-door-status role="status" hidden></p>
<p class="form-error" data-error role="alert" hidden></p>
</form>
</div>
</details>
{result}
</section>"#,
        icon("check"),
        v = escape(
            st["drivetek_connect"]["newt"]["version"]
                .as_str()
                .unwrap_or("")
        ),
        host = escape(f.host),
    )
}

pub fn activity(f: &Frame, audit: Result<&Value, &str>) -> String {
    let body = match entries(audit) {
        Ok(e) => format!(
            r#"<section class="card">{}</section>"#,
            timeline(&e, "Nothing recorded yet.")
        ),
        Err(why) => format!(
            r#"<div class="banner no">{}<div><strong>The log cannot be read</strong><p>{}</p></div></div>"#,
            icon("alert"),
            escape(&why)
        ),
    };
    app_page(
        f,
        Page::Activity,
        "Every change and every refusal, newest first. The helper writes it as root; the journal keeps a copy.",
        "",
        &body,
    )
}

pub struct SessionView {
    pub since_unix: u64,
    pub write_for: Option<Duration>,
    pub sessions: usize,
}

/// `s` is None when Tailscale vouched for the owner, who has not signed in:
/// the passkeys show, and nothing on the page changes anything.
pub fn security(f: &Frame, owner: &Value, s: Option<&SessionView>) -> String {
    let passkeys = owner["passkeys"].as_array().cloned().unwrap_or_default();
    let only = passkeys.len() <= 1;
    let writable = s.is_some();
    let rows: String = passkeys
        .iter()
        .map(|p| {
            let label = p["label"].as_str().unwrap_or("Passkey");
            let rp = p["rp_id"].as_str().unwrap_or("?");
            let here = rp == f.site.rp_id;
            let last = match p["last_used"].as_u64() {
                Some(t) if t > 0 => format!(" · used {}", time_unix(t)),
                _ => String::new(),
            };
            let synced = if p["backup_eligible"] == true {
                r#"<span class="pill">Synced</span>"#
            } else {
                r#"<span class="pill">This device only</span>"#
            };
            let this_site = if here {
                r#"<span class="pill ok">This address</span>"#
            } else {
                ""
            };
            let remove = if writable {
                format!(
                    r#"<button class="icon-btn danger" type="button" data-action="remove-passkey" data-id="{}" data-label="{}" aria-label="Remove {}"{}>{}</button>"#,
                    escape(p["id"].as_str().unwrap_or("")),
                    escape(label),
                    escape(label),
                    if only { r#" disabled title="The only passkey stays""# } else { "" },
                    icon("trash"),
                )
            } else {
                String::new()
            };
            format!(
                r#"<li class="row"><span class="row-icon">{}</span><div class="row-main"><strong>{}</strong><span class="row-sub"><span class="mono">{}</span> · added {}{last}</span><span class="row-pills">{this_site}{synced}</span></div>{remove}</li>"#,
                icon("key"),
                escape(label),
                escape(rp),
                time_unix(p["created"].as_u64().unwrap_or(0)),
            )
        })
        .collect();
    let session_card = match s {
        Some(s) => {
            let write = match s.write_for {
                Some(d) => format!("for {}", span(d.as_secs().max(60))),
                None => "after a passkey check".into(),
            };
            format!(
                r#"<section class="card">
<header class="card-head"><h2>{}This session</h2></header>
{}
<button class="btn danger-outline" type="button" data-action="logout-all">{}<span>Sign out everywhere</span></button>
</section>"#,
                icon("shield"),
                kv(&[
                    (
                        "Way in",
                        format!(
                            "{} <span class=\"mono\">{}</span>",
                            door_label(f.site),
                            escape(&f.site.rp_id)
                        )
                    ),
                    ("Signed in", time_unix(s.since_unix)),
                    ("Changes", escape(&write)),
                    ("Signed-in sessions", s.sessions.to_string()),
                ]),
                icon("logout"),
            )
        }
        None => format!(
            r#"<section class="card">
<header class="card-head"><h2>{}This visit</h2></header>
<p class="muted">Tailscale says it is you, so the console reads without a passkey. Changes need one made for <span class="mono">{}</span>.</p>
<a class="btn primary" href="/signin">{}<span>Sign in with a passkey</span></a>
</section>"#,
            icon("shield"),
            escape(&f.site.rp_id),
            icon("key"),
        ),
    };
    let add = if writable {
        format!(
            r#"<button class="btn small" type="button" data-action="show-add">{}<span>Add a passkey</span></button>"#,
            icon("plus")
        )
    } else {
        String::new()
    };
    let body = format!(
        r#"<div class="grid">
<section class="card wide">
<header class="card-head"><h2>{key}Passkeys</h2>{add}</header>
<form class="inline-form" data-form="add-passkey" hidden novalidate>
<label class="field"><span>Name it</span><input name="label" value="New passkey" maxlength="40" required></label>
<button class="btn primary" type="submit">{key}<span>Create</span></button>
<button class="btn ghost" type="button" data-action="hide-add">Cancel</button>
<p class="form-error" data-error role="alert" hidden></p>
</form>
<ul class="rows">{rows}</ul>
<p class="hint">A passkey works only at the address it was made for. Add one at each address you use.</p>
</section>
{session_card}
<section class="card">
<header class="card-head"><h2>{lock}Recovery</h2></header>
<p class="muted">Lost every passkey? On {host}, this makes a code that replaces them all and signs everyone out:</p>
{cmd}
</section>
</div>"#,
        key = icon("key"),
        lock = icon("lock"),
        host = escape(f.host),
        cmd = command("sudo haseen console claim --reset"),
    );
    app_page(
        f,
        Page::Security,
        "Your passkeys and sessions. Changes ask for a passkey again after five minutes.",
        "",
        &body,
    )
}

/// The SSH page (plan 276): the server's state, its settings, the ways in
/// that stay if it goes off, and the keys that may log in (fingerprints).
pub fn ssh(f: &Frame, st: Result<&Value, &str>) -> String {
    let st = match st {
        Ok(v) => v,
        Err(why) => {
            let body = format!(
                r#"<div class="banner no">{}<div><strong>SSH's state cannot be read</strong><p>{}</p></div></div>"#,
                icon("alert"),
                escape(why)
            );
            return app_page(f, Page::Ssh, "The SSH server on this machine.", "", &body);
        }
    };
    let installed = st["installed"] == true;
    // sshd -T could not say what sshd runs with: the page shows no guess
    // and offers no change (plan 276 re-check, finding 5).
    let known = !st["port"].is_null();
    let running = st["running"] == true;
    let at_boot = st["at_boot"] == true;
    let port = st["port"].as_u64().unwrap_or(22);
    let passwords = st["passwords"] == true;
    let root = st["root_login"].as_str().unwrap_or("no");
    if !installed {
        let body = format!(
            r#"<div class="banner info">{}<div><strong>OpenSSH is not installed</strong><p>The console never installs packages. On this machine, this installs it and turns it on, keys only:</p></div></div>{}"#,
            icon("terminal"),
            command("haseen setup sshd")
        );
        return app_page(f, Page::Ssh, "The SSH server on this machine.", "", &body);
    }
    let pill = |on: bool, yes: &str, no: &str| {
        if on {
            format!(r#"<span class="pill ok">{}</span>"#, escape(yes))
        } else {
            format!(r#"<span class="pill">{}</span>"#, escape(no))
        }
    };
    let mut notes = String::new();
    if !known {
        notes.push_str(&format!(
            r#"<div class="banner warn">{}<div><strong>sshd cannot say its settings</strong><p><code>sshd -T</code> failed, so nothing here is changed from the console. On this machine, <code>sudo sshd -T</code> says why; if it works there, <code>journalctl -u haseen-console-helper</code> shows what stopped it here.</p></div></div>"#,
            icon("alert")
        ));
    }
    if st["match_blocks"] == true {
        notes.push_str(&format!(
            r#"<div class="banner info">{}<div><strong>sshd's configuration has Match blocks</strong><p>They can change these settings for some users or addresses; what is shown is what applies to everyone else.</p></div></div>"#,
            icon("alert")
        ));
    }
    let firewall = if known && port != 22 {
        format!(
            r#"<div class="banner warn">{}<div><strong>SSH listens on port {port}</strong><p>The firewall's ssh profile opens port 22 only. Where ufw or firewalld guards this machine, port {port} needs its own rule, or remote logins fail.</p></div></div>"#,
            icon("alert")
        )
    } else {
        String::new()
    };
    let unknown = || r#"<span class="muted">unknown</span>"#.to_string();
    let state = kv(&[
        ("Server", pill(running, "Running", "Stopped")),
        ("At boot", pill(at_boot, "Starts", "Does not start")),
        (
            "Port",
            if known {
                format!(r#"<span class="mono">{port}</span>"#)
            } else {
                unknown()
            },
        ),
        (
            "Logins",
            if !known {
                unknown()
            } else if passwords {
                r#"<span class="pill warn-pill">Passwords allowed</span>"#.to_string()
            } else {
                r#"<span class="pill ok">Keys only</span>"#.to_string()
            },
        ),
        (
            "Root",
            if !known {
                unknown()
            } else {
                escape(match root {
                    "no" => "Never",
                    "prohibit-password" | "without-password" => "By key only",
                    "yes" => "Allowed, even by password",
                    other => other,
                })
            },
        ),
    ]);
    let form = if f.read_only || f.pending.is_some() || !known {
        let why = if f.read_only {
            r#"<a href="/signin">Sign in with a passkey</a> to change SSH."#
        } else if !known {
            "Changes wait until sshd can say its settings."
        } else {
            "Keep or undo the change above first."
        };
        format!(r#"<p class="hint">{why}</p>"#)
    } else {
        let checked = |on: bool| if on { " checked" } else { "" };
        let selected = |v: &str| {
            if root == v || (v == "prohibit-password" && root == "without-password") {
                " selected"
            } else {
                ""
            }
        };
        format!(
            r#"<form class="settings" data-form="ssh" novalidate>
<label class="switch"><input type="checkbox" name="running"{}><span class="switch-track"></span><span class="switch-text"><strong>Running</strong><small>Turned off, nobody logs in over SSH until it is on again.</small></span></label>
<label class="switch"><input type="checkbox" name="at_boot"{}><span class="switch-track"></span><span class="switch-text"><strong>Start at boot</strong><small>Off, a restart leaves SSH off.</small></span></label>
<label class="switch"><input type="checkbox" name="passwords"{}><span class="switch-track"></span><span class="switch-text"><strong>Allow passwords</strong><small>Keys only is safer: a password can be guessed.</small></span></label>
<div class="field-row">
<label class="field"><span>Port</span><input name="port" type="number" min="1" max="65535" inputmode="numeric" value="{port}" data-current="{port}" required></label>
<label class="field"><span>Root</span><select name="root_login"><option value="no"{}>Never</option><option value="prohibit-password"{}>By key only</option></select></label>
</div>
<p class="hint">A new port must be below 1024, where only root may listen. The firewall's ssh profile opens port 22 only: another port needs its own rule.</p>
<div class="form-foot"><button class="btn primary" type="submit">{}<span>Apply</span></button><span class="hint">Undone after two minutes unless you keep it.</span></div>
<p class="form-error" data-error role="alert" hidden></p>
</form>"#,
            checked(running),
            checked(at_boot),
            checked(passwords),
            selected("no"),
            selected("prohibit-password"),
            icon("check"),
        )
    };
    let ways = {
        let d = &f.doors;
        let mut items = vec![(
            "server",
            "This machine".to_string(),
            "a keyboard and screen here, or the console at localhost".to_string(),
        )];
        if let Some(h) = &d.tailscale {
            items.push(("globe", "The console over Tailscale".into(), h.clone()));
        }
        if let Some(h) = &d.drivetek_connect {
            items.push((
                "door",
                "The console over Drivetek Connect".into(),
                h.clone(),
            ));
        }
        if st["tailscale_ssh"] == true {
            items.push((
                "terminal",
                "Tailscale SSH".into(),
                "tailscaled's own SSH, apart from sshd".into(),
            ));
        }
        let rows: String = items
            .iter()
            .map(|(ic, name, note)| {
                format!(
                    r#"<li class="door">{}<div><strong>{}</strong><span>{}</span></div><span class="pill ok">Stays</span></li>"#,
                    icon(ic),
                    escape(name),
                    escape(note)
                )
            })
            .collect();
        format!(
            r#"<ul class="doors">{rows}</ul><p class="hint">Not on this list: SSH through Drivetek Connect. Drivetek Connect only passes connections on to sshd, so it stops when SSH is off.</p>"#
        )
    };
    let keys = {
        let users = st["keys"].as_array().cloned().unwrap_or_default();
        if users.is_empty() {
            r#"<p class="empty">No user has an authorized_keys file. With keys only, nobody can log in until one does.</p>"#.to_string()
        } else {
            users
                .iter()
                .map(|u| {
                    let list: String = u["keys"]
                        .as_array()
                        .map(|ks| {
                            ks.iter()
                                .filter_map(Value::as_str)
                                .map(|k| format!(r#"<li class="mono">{}</li>"#, escape(k)))
                                .collect()
                        })
                        .unwrap_or_default();
                    let error = u["error"]
                        .as_str()
                        .map(|e| format!(r#"<p class="form-error">{}</p>"#, escape(e)))
                        .unwrap_or_default();
                    format!(
                        r#"<div class="keyset"><strong>{}</strong>{error}<ul class="keys">{list}</ul></div>"#,
                        escape(u["user"].as_str().unwrap_or("?"))
                    )
                })
                .collect()
        }
    };
    let body = format!(
        r#"{notes}{firewall}<div class="grid">
<section class="card"><header class="card-head"><h2>{}The server</h2></header>{state}</section>
<section class="card"><header class="card-head"><h2>{}Settings</h2></header>{form}</section>
<section class="card"><header class="card-head"><h2>{}If SSH goes off</h2></header>{ways}</section>
<section class="card"><header class="card-head"><h2>{}Keys that may log in</h2></header>{keys}<p class="hint">Fingerprints only. Keys are added in each user's ~/.ssh/authorized_keys.</p></section>
</div>
<p class="hint">The firewall's SSH profile is haseen setup firewall's: <code>haseen setup firewall on ssh</code>.</p>"#,
        icon("terminal"),
        icon("gauge"),
        icon("door"),
        icon("key"),
    );
    app_page(
        f,
        Page::Ssh,
        "The SSH server on this machine. Every change puts itself back after two minutes unless you keep it.",
        "",
        &body,
    )
}

/// A Unix mode as the page says it: who may read and write the folder.
fn mode_words(mode: &str) -> String {
    let Ok(m) = u32::from_str_radix(mode, 8) else {
        return String::new();
    };
    let who = |bits: u32| match (bits & 4 != 0, bits & 2 != 0) {
        (true, true) => "read and write",
        (true, false) => "read",
        (false, true) => "write only",
        (false, false) => "no access",
    };
    format!(
        "owner {}, group {}, others {}",
        who(m >> 6),
        who(m >> 3),
        who(m)
    )
}

/// The Sharing page's firewall warning (plan 277): shown when no rule lets
/// other machines reach Samba's port, or only some networks, with the rules
/// for the port that match nothing any more. An open port, or a firewall
/// the console does not read, shows nothing.
fn firewall_note(st: &Value) -> String {
    use crate::firewall::{judge, Verdict, PORT};
    let j = judge(&st["firewall"], &st["net"]);
    let fw = st["firewall"]["kind"].as_str().unwrap_or("The firewall");
    let (tone, title, text) = match &j.verdict {
        Verdict::Open => return String::new(),
        Verdict::Closed => (
            "warn",
            "The firewall blocks Samba".to_string(),
            format!(
                "{fw} drops connections to Samba's port ({PORT}) from other machines, so no one else can reach these shares. This opens it, only to the networks ~/.config/haseen/firewall.toml lists when it has a [samba] section:"
            ),
        ),
        Verdict::Scoped(scopes) => (
            "info",
            "Samba is open to some networks only".to_string(),
            format!(
                "{fw} lets other machines reach Samba's port ({PORT}) only {}. A machine anywhere else is refused. Where that is not what you meant, this opens it to the networks ~/.config/haseen/firewall.toml lists, or everywhere without one:",
                scopes.join("; ")
            ),
        ),
    };
    let mut extra = String::new();
    if !j.stale.is_empty() {
        extra.push_str(&format!(
            "<p>These rules for the port match nothing now: {}. <code>sudo ufw status numbered</code> lists them, and <code>sudo ufw delete</code> with a rule's number removes it.</p>",
            escape(&j.stale.join("; "))
        ));
    }
    if !j.refused.is_empty() {
        extra.push_str(&format!(
            "<p>ufw also refuses the port {}, and a refusing rule listed before an allowing one wins.</p>",
            escape(&j.refused.join("; "))
        ));
    }
    format!(
        r#"<div class="banner {tone}">{}<div><strong>{}</strong><p>{}</p>{}{extra}</div></div>"#,
        icon("alert"),
        escape(&title),
        escape(&text),
        command("haseen setup firewall on samba"),
    )
}

/// The Sharing page (plan 277): Samba's server, the console's shares,
/// shares defined elsewhere, and Samba's users.
pub fn samba(f: &Frame, st: Result<&Value, &str>) -> String {
    const LEDE: &str =
        "Folders this machine shares over the network with Samba, and who may use them.";
    let st = match st {
        Ok(v) => v,
        Err(why) => {
            let body = format!(
                r#"<div class="banner no">{}<div><strong>Samba's state cannot be read</strong><p>{}</p></div></div>"#,
                icon("alert"),
                escape(why)
            );
            return app_page(f, Page::Samba, LEDE, "", &body);
        }
    };
    if st["installed"] != true {
        let body = format!(
            r#"<div class="banner info">{}<div><strong>Samba is not installed</strong><p>The console never installs packages. On this machine, this installs it; then come back here to share a folder:</p></div></div>{}"#,
            icon("folder"),
            command("sudo pacman -S samba")
        );
        return app_page(f, Page::Samba, LEDE, "", &body);
    }
    let may_write = !f.read_only;
    let signin =
        r#"<p class="hint"><a href="/signin">Sign in with a passkey</a> to change sharing.</p>"#;
    let mut notes = String::new();
    let banner = |tone: &str, title: &str, text: &str| {
        format!(
            r#"<div class="banner {tone}">{}<div><strong>{}</strong><p>{}</p></div></div>"#,
            icon("alert"),
            escape(title),
            escape(text)
        )
    };
    if let Some(e) = st["file_error"].as_str() {
        notes.push_str(&banner(
            "no",
            "The console's shares file was edited by hand",
            &format!(
                "{e}. The console changes no share until the file is as it wrote it, or removed."
            ),
        ));
    }
    if let Some(e) = st["check_error"].as_str() {
        notes.push_str(&banner("no", "Samba's configuration has a problem", e));
    }
    let shares = st["shares"].as_array().cloned().unwrap_or_default();
    if shares.iter().any(|s| s["guest"] == true) && st["guests_mapped"] == false {
        notes.push_str(&banner(
            "warn",
            "Guests cannot connect yet",
            "A share lets guests in, but smb.conf's [global] does not map unknown users to the guest account. Add map to guest = Bad User there for guest shares to work.",
        ));
    }
    notes.push_str(&firewall_note(st));
    let running = st["running"] == true;
    let at_boot = st["at_boot"] == true;
    let pill = |on: bool, yes: &str, no: &str| {
        if on {
            format!(r#"<span class="pill ok">{}</span>"#, escape(yes))
        } else {
            format!(r#"<span class="pill">{}</span>"#, escape(no))
        }
    };
    let state = kv(&[
        ("Server", pill(running, "Running", "Stopped")),
        ("At boot", pill(at_boot, "Starts", "Does not start")),
        (
            "Network names",
            pill(st["nmb"]["running"] == true, "Announced", "Not announced"),
        ),
        ("Shares", shares.len().to_string()),
    ]);
    let checked = |on: bool| if on { " checked" } else { "" };
    let service = if may_write {
        format!(
            r#"<form class="settings" data-form="samba-service" novalidate>
<label class="switch"><input type="checkbox" name="running"{}><span class="switch-track"></span><span class="switch-text"><strong>Running</strong><small>Off, no folder is shared until it is on again.</small></span></label>
<label class="switch"><input type="checkbox" name="at_boot"{}><span class="switch-track"></span><span class="switch-text"><strong>Start at boot</strong><small>smbd and nmbd together.</small></span></label>
<div class="form-foot"><button class="btn" type="submit">{}<span>Apply</span></button></div>
<p class="form-error" data-error role="alert" hidden></p>
</form>"#,
            checked(running),
            checked(at_boot),
            icon("check")
        )
    } else {
        signin.to_string()
    };
    let share_rows: String = if shares.is_empty() {
        r#"<p class="empty">The console shares no folder yet.</p>"#.to_string()
    } else {
        shares
            .iter()
            .map(|s| {
                let name = s["name"].as_str().unwrap_or("?");
                let path = s["path"].as_str().unwrap_or("");
                let mut pills = vec![if s["read_only"] == true {
                    r#"<span class="pill">Read only</span>"#.to_string()
                } else {
                    r#"<span class="pill ok">Read and write</span>"#.to_string()
                }];
                if s["guest"] == true {
                    pills.push(r#"<span class="pill warn-pill">Guests</span>"#.into());
                }
                let users: Vec<&str> = s["valid_users"]
                    .as_array()
                    .map(|a| a.iter().filter_map(Value::as_str).collect())
                    .unwrap_or_default();
                pills.push(format!(
                    r#"<span class="pill">{}</span>"#,
                    if users.is_empty() {
                        "Anyone with a Samba password".to_string()
                    } else {
                        escape(&users.join(" "))
                    }
                ));
                let p = &s["perms"];
                let perms = if p["exists"] == true {
                    format!(
                        "{}:{} {} · {}",
                        escape(p["owner"].as_str().unwrap_or("?")),
                        escape(p["group"].as_str().unwrap_or("?")),
                        escape(p["mode"].as_str().unwrap_or("")),
                        escape(&mode_words(p["mode"].as_str().unwrap_or("")))
                    )
                } else {
                    "the folder is gone".to_string()
                };
                let buttons = if may_write {
                    let data = escape(&s.to_string());
                    format!(
                        r#"<div class="row-actions"><button class="btn small ghost" type="button" data-action="samba-edit" data-share="{data}" aria-label="Edit {n}">{}</button><button class="btn small ghost" type="button" data-action="samba-remove" data-name="{n}" aria-label="Stop sharing {n}">{}</button></div>"#,
                        icon("edit"),
                        icon("trash"),
                        n = escape(name)
                    )
                } else {
                    String::new()
                };
                format!(
                    r#"<div class="row"><span class="row-icon">{}</span><div class="row-main"><strong>{}</strong><span class="row-sub mono">{}</span><span class="row-sub">Unix permissions: {perms}</span><div class="row-pills">{}</div></div>{buttons}</div>"#,
                    icon("folder"),
                    escape(name),
                    escape(path),
                    pills.join("")
                )
            })
            .collect()
    };
    let others: Vec<&str> = st["others"]
        .as_array()
        .map(|a| a.iter().filter_map(Value::as_str).collect())
        .unwrap_or_default();
    let others = if others.is_empty() {
        String::new()
    } else {
        let list: String = others
            .iter()
            .map(|o| format!(r#"<span class="pill">{}</span>"#, escape(o)))
            .collect();
        format!(
            r#"<div class="others"><strong>Also shared, from smb.conf</strong><div class="row-pills">{list}</div><p class="hint">These are yours: the console lists them and leaves them alone.</p></div>"#
        )
    };
    let roots = st["roots"]
        .as_array()
        .map(|a| {
            a.iter()
                .filter_map(Value::as_str)
                .collect::<Vec<_>>()
                .join(", ")
        })
        .unwrap_or_default();
    let share_form = if !may_write {
        signin.to_string()
    } else if st["file_error"].is_string() {
        r#"<p class="hint">Fix or remove the shares file first.</p>"#.to_string()
    } else {
        format!(
            r#"<form class="settings" data-form="samba-share" autocomplete="off" novalidate>
<div class="field-row">
<label class="field"><span>Name</span><input name="name" maxlength="32" autocomplete="off" spellcheck="false" placeholder="media" required></label>
<label class="field"><span>Comment</span><input name="comment" maxlength="80" autocomplete="off" placeholder="Films and music"></label>
</div>
<div class="field"><span>Folder</span><div class="input-row"><input name="path" autocomplete="off" spellcheck="false" placeholder="/srv/media" required aria-label="Folder"><button class="btn" type="button" data-action="samba-browse" data-path="">{}<span>Browse</span></button></div></div>
<div class="picker" data-picker hidden></div>
<label class="switch"><input type="checkbox" name="read_only" checked><span class="switch-track"></span><span class="switch-text"><strong>Read only</strong><small>Off, users may change and delete files, as far as the folder's permissions allow.</small></span></label>
<label class="switch"><input type="checkbox" name="guest"><span class="switch-track"></span><span class="switch-text"><strong>Let guests in</strong><small>Anyone on the network, without a password.</small></span></label>
<div class="field-row">
<label class="field"><span>Who may connect</span><input name="valid_users" autocomplete="off" spellcheck="false" placeholder="alice @family"></label>
<label class="field"><span>Files belong to group</span><input name="force_group" autocomplete="off" spellcheck="false" placeholder="(the user's own)"></label>
</div>
<div class="field-row">
<label class="field"><span>New files' permissions</span><input name="create_mask" maxlength="4" inputmode="numeric" autocomplete="off" placeholder="0664"></label>
</div>
<p class="hint">Who may connect: user names and @groups, separated by spaces; empty is anyone with a Samba password. Folders must be inside {}.</p>
<div class="form-foot"><button class="btn primary" type="submit">{}<span data-submit-label>Share the folder</span></button><button class="btn ghost" type="button" data-action="samba-new" hidden>Cancel editing</button></div>
<p class="form-error" data-error role="alert" hidden></p>
</form>"#,
            icon("folder"),
            escape(&roots),
            icon("check")
        )
    };
    let users = st["users"].as_array().cloned().unwrap_or_default();
    let user_rows: String = if let Some(e) = st["users_error"].as_str() {
        format!(r#"<p class="form-error">{}</p>"#, escape(e))
    } else if users.is_empty() {
        r#"<p class="empty">Nobody has a Samba password yet, so only guest shares can be used.</p>"#
            .to_string()
    } else {
        users
            .iter()
            .map(|u| {
                let name = u["name"].as_str().unwrap_or("?");
                let disabled = u["disabled"] == true;
                let buttons = if may_write {
                    format!(
                        r#"<div class="row-actions"><button class="btn small" type="button" data-action="samba-user-set" data-user="{n}" data-enabled="{}">{}</button><button class="btn small ghost" type="button" data-action="samba-user-remove" data-user="{n}" aria-label="Remove {n}'s Samba password">{}</button></div>"#,
                        if disabled { "true" } else { "false" },
                        if disabled { "Enable" } else { "Disable" },
                        icon("trash"),
                        n = escape(name)
                    )
                } else {
                    String::new()
                };
                format!(
                    r#"<div class="row"><span class="row-icon">{}</span><div class="row-main"><strong>{}</strong><div class="row-pills">{}</div></div>{buttons}</div>"#,
                    icon("user"),
                    escape(name),
                    pill(!disabled, "May connect", "Disabled")
                )
            })
            .collect()
    };
    let people: Vec<String> = users
        .iter()
        .filter_map(|u| u["name"].as_str())
        .chain(
            st["candidates"]
                .as_array()
                .map(|a| a.iter().filter_map(Value::as_str).collect::<Vec<_>>())
                .unwrap_or_default(),
        )
        .map(str::to_string)
        .collect();
    let user_form = if !may_write {
        signin.to_string()
    } else if people.is_empty() {
        String::new()
    } else {
        let options: String = people
            .iter()
            .map(|p| format!(r#"<option value="{v}">{v}</option>"#, v = escape(p)))
            .collect();
        format!(
            r#"<form class="settings user-form" data-form="samba-user" autocomplete="off" novalidate>
<div class="field-row">
<label class="field"><span>User</span><select name="user">{options}</select></label>
<label class="field"><span>Samba password</span><input name="password" type="password" minlength="8" maxlength="128" autocomplete="new-password" required></label>
</div>
<div class="form-foot"><button class="btn" type="submit">{}<span>Set the password</span></button><span class="hint">Separate from the login password. A user who has one gets it replaced.</span></div>
<p class="form-error" data-error role="alert" hidden></p>
</form>"#,
            icon("key")
        )
    };
    let body = format!(
        r#"{notes}<div class="grid">
<section class="card"><header class="card-head"><h2>{}The server</h2></header>{state}</section>
<section class="card"><header class="card-head"><h2>{}On and off</h2></header>{service}</section>
<section class="card wide"><header class="card-head"><h2>{}Shared folders</h2></header>{share_rows}{others}</section>
<section class="card wide" id="share-form"><header class="card-head"><h2>{}<span data-form-title>Share a folder</span></h2></header>{share_form}</section>
<section class="card wide"><header class="card-head"><h2>{}Samba users</h2></header>{user_rows}{user_form}</section>
</div>
<p class="hint">The firewall opens Samba's port only when asked: <code>haseen setup firewall on samba</code>, and this page warns while it is closed. Samba never grants more than a folder's Unix permissions allow.</p>"#,
        icon("server"),
        icon("gauge"),
        icon("folder"),
        icon("plus"),
        icon("user"),
    );
    app_page(f, Page::Samba, LEDE, "", &body)
}

/// The Variables page (plan 278): each scope's variables, when a change
/// applies, and one form to set them.
pub fn env(f: &Frame, st: Result<&Value, &str>) -> String {
    const LEDE: &str = "Environment variables for this machine, by where they apply.";
    let st = match st {
        Ok(v) => v,
        Err(why) => {
            let body = format!(
                r#"<div class="banner no">{}<div><strong>The variables cannot be read</strong><p>{}</p></div></div>"#,
                icon("alert"),
                escape(why)
            );
            return app_page(f, Page::Env, LEDE, "", &body);
        }
    };
    let may_write = !f.read_only;
    let rows = |scope: &str, unit: &str, block: &Value, empty: &str| -> String {
        let mut out = String::new();
        if let Some(e) = block["error"].as_str() {
            out.push_str(&format!(
                r#"<p class="form-error">{}. The console changes nothing here until the file is as it wrote it, or removed.</p>"#,
                escape(e)
            ));
        }
        let vars = block["vars"].as_array().cloned().unwrap_or_default();
        if vars.is_empty() && block["error"].is_null() {
            out.push_str(&format!(r#"<p class="empty">{}</p>"#, escape(empty)));
        }
        for v in &vars {
            let key = v["key"].as_str().unwrap_or("?");
            let secret = v["secret"] == true;
            // Without a passkey (the Tailscale door's view), names only: a
            // service's values are root's alone (env review, finding 2).
            let shown = if !may_write {
                r#"<span class="muted">Sign in with a passkey to see values</span>"#.to_string()
            } else if secret {
                format!(
                    r#"<span class="pill">Secret</span> <span class="muted mono">sha256 {}…</span>"#,
                    escape(v["fingerprint"].as_str().unwrap_or(""))
                )
            } else {
                let value = v["value"].as_str().unwrap_or("");
                if value.is_empty() {
                    r#"<span class="muted">(empty)</span>"#.to_string()
                } else {
                    format!(r#"<span class="mono">{}</span>"#, escape(value))
                }
            };
            let buttons = if may_write && block["error"].is_null() {
                let edit_value = if secret {
                    ""
                } else {
                    v["value"].as_str().unwrap_or("")
                };
                format!(
                    r#"<div class="row-actions"><button class="btn small ghost" type="button" data-action="env-edit" data-scope="{s}" data-unit="{u}" data-key="{k}" data-value="{ev}" data-secret="{sec}" aria-label="Change {k}">{}</button><button class="btn small ghost" type="button" data-action="env-remove" data-scope="{s}" data-unit="{u}" data-key="{k}" aria-label="Remove {k}">{}</button></div>"#,
                    icon("edit"),
                    icon("trash"),
                    s = escape(scope),
                    u = escape(unit),
                    k = escape(key),
                    ev = escape(edit_value),
                    sec = secret,
                )
            } else {
                String::new()
            };
            out.push_str(&format!(
                r#"<div class="row var-row"><div class="row-main"><strong class="mono">{}</strong><span class="row-sub">{shown}</span></div>{buttons}</div>"#,
                escape(key)
            ));
        }
        out
    };
    let card = |ic: &str, title: &str, file: &str, applies: &str, inner: String| {
        format!(
            r#"<section class="card"><header class="card-head"><h2>{}{}</h2></header>{inner}<p class="hint"><code>{}</code> · applies {}.</p></section>"#,
            icon(ic),
            escape(title),
            escape(file),
            escape(applies)
        )
    };
    let session_inner = if st["session"]["available"] == false {
        format!(
            r#"<p class="empty">{} does not exist yet. On this machine, this makes it:</p>{}"#,
            crate::env::SESSION_DIR,
            command("haseen layer apply console")
        )
    } else {
        rows(
            "session",
            "",
            &st["session"],
            "Nothing set for the graphical session.",
        )
    };
    let hyprland_inner = if st["hyprland"]["available"] == false {
        format!(
            r#"<p class="empty">{} does not exist yet. On this machine, this makes it:</p>{}"#,
            crate::env::HYPRLAND_DIR,
            command("haseen layer apply console")
        )
    } else {
        rows("hyprland", "", &st["hyprland"], "Nothing set for Hyprland.")
    };
    let services = st["services"].as_array().cloned().unwrap_or_default();
    let services_inner = if services.is_empty() {
        r#"<p class="empty">No service has variables from the console.</p>"#.to_string()
    } else {
        services
            .iter()
            .map(|s| {
                let unit = s["unit"].as_str().unwrap_or("?");
                format!(
                    r#"<div class="unit-block"><strong class="mono">{}</strong>{}</div>"#,
                    escape(unit),
                    rows("service", unit, s, "Nothing set.")
                )
            })
            .collect()
    };
    let units: String = st["units"]
        .as_array()
        .map(|a| {
            a.iter()
                .filter_map(Value::as_str)
                .map(|u| format!(r#"<option value="{}"></option>"#, escape(u)))
                .collect()
        })
        .unwrap_or_default();
    let form = if may_write {
        format!(
            r#"<form class="settings" data-form="env" autocomplete="off" novalidate>
<div class="field-row">
<label class="field"><span>Where</span><select name="scope">
<option value="login">Login shells</option>
<option value="session">The graphical session</option>
<option value="hyprland">Hyprland</option>
<option value="service">One service</option>
<option value="environment">/etc/environment</option>
</select></label>
<label class="field" data-service-only hidden><span>Service</span><input name="unit" list="env-units" autocomplete="off" spellcheck="false" placeholder="caddy.service"></label>
</div>
<datalist id="env-units">{units}</datalist>
<div class="field-row">
<label class="field"><span>Name</span><input name="key" maxlength="64" autocomplete="off" spellcheck="false" placeholder="EDITOR" required></label>
<label class="field"><span>Value</span><input name="value" maxlength="4096" autocomplete="off" spellcheck="false" placeholder="nvim"></label>
</div>
<label class="switch" data-service-only hidden><input type="checkbox" name="secret"><span class="switch-track"></span><span class="switch-text"><strong>Secret</strong><small>Never shown again here, only a fingerprint; changing it means typing it again. The service's file is root's alone.</small></span></label>
<label class="switch" data-service-only hidden><input type="checkbox" name="restart"><span class="switch-track"></span><span class="switch-text"><strong>Restart the service now</strong><small>Only if it is running. Otherwise the value applies when it next starts.</small></span></label>
<p class="hint" data-env-applies>Applies to each new login shell.</p>
<div class="form-foot"><button class="btn primary" type="submit">{}<span>Set the variable</span></button></div>
<p class="form-error" data-error role="alert" hidden></p>
</form>"#,
            icon("check")
        )
    } else {
        r#"<p class="hint"><a href="/signin">Sign in with a passkey</a> to change variables.</p>"#
            .to_string()
    };
    let body = format!(
        r#"<div class="grid">
{}
{}
{}
{}
<section class="card"><header class="card-head"><h2>{}Services</h2></header>{services_inner}<p class="hint">Each service's values are in <code>/etc/haseen/console/env</code> (0600), named by a drop-in · apply when it restarts.</p></section>
<section class="card wide" id="env-form"><header class="card-head"><h2>{}Set a variable</h2></header>{form}</section>
</div>
<p class="hint">PATH, LD_* and *PRELOAD* are refused everywhere, and a service also refuses the variables that make interpreters load other code. Outside login shells and Hyprland a value has no $, \, quotes or backticks.</p>"#,
        card(
            "terminal",
            "Login shells",
            crate::env::PROFILE,
            "to each new login shell",
            rows("login", "", &st["login"], "Nothing set for login shells.")
        ),
        card(
            "overview",
            "The graphical session",
            crate::env::SESSION,
            "when you next log in",
            session_inner
        ),
        card(
            "window",
            "Hyprland",
            crate::env::HYPRLAND,
            "when you next log in to Hyprland, to it and every app; your own ~/.config/uwsm files win over it",
            hyprland_inner
        ),
        card(
            "server",
            "/etc/environment",
            crate::env::ETC_ENVIRONMENT,
            "when you next log in; other lines are kept as they are",
            rows(
                "environment",
                "",
                &st["environment"],
                "Nothing set in /etc/environment."
            )
        ),
        icon("gauge"),
        icon("plus"),
    );
    app_page(f, Page::Env, LEDE, "", &body)
}

/// The AI tools page (plan 279): CPA's address and key, who may read the
/// key, each harness, and what goes through CPA less well.
pub fn cpa(f: &Frame, st: Result<&Value, &str>) -> String {
    const LEDE: &str = "Every AI tool on this machine through one CPA: its address and key in one place, never inside a tool's settings.";
    let st = match st {
        Ok(v) => v,
        Err(why) => {
            let body = format!(
                r#"<div class="banner no">{}<div><strong>CPA's settings cannot be read</strong><p>{}</p></div></div>"#,
                icon("alert"),
                escape(why)
            );
            return app_page(f, Page::Cpa, LEDE, "", &body);
        }
    };
    let may_write = !f.read_only;
    let signin = r#"<p class="hint"><a href="/signin">Sign in with a passkey</a> to change CPA's settings.</p>"#;
    let mut notes = String::new();
    if st["ready"] == false {
        notes.push_str(&format!(
            r#"<div class="banner info">{}<div><strong>/etc/cpa does not exist yet</strong><p>On this machine, this makes it:</p></div></div>{}"#,
            icon("alert"),
            command("haseen layer apply console")
        ));
    }
    let url = st["base_url"].as_str();
    let key_set = st["key_set"] == true;
    let group = st["group"].as_str().unwrap_or("ai");
    let members: Vec<&str> = st["members"]
        .as_array()
        .map(|a| a.iter().filter_map(Value::as_str).collect())
        .unwrap_or_default();
    let state = kv(&[
        (
            "Address",
            url.map_or_else(
                || r#"<span class="muted">not set</span>"#.to_string(),
                |u| format!(r#"<span class="mono">{}</span>"#, escape(u)),
            ),
        ),
        (
            "Key",
            if key_set && may_write {
                format!(
                    r#"<span class="pill ok">Set</span> <span class="muted mono">{}…</span>"#,
                    escape(st["key_fingerprint"].as_str().unwrap_or(""))
                )
            } else if key_set {
                r#"<span class="pill ok">Set</span>"#.to_string()
            } else {
                r#"<span class="muted">not set</span>"#.to_string()
            },
        ),
        (
            "May read the key",
            if members.is_empty() {
                format!(
                    r#"<span class="muted">nobody in group {}</span>"#,
                    escape(group)
                )
            } else {
                escape(&members.join(", "))
            },
        ),
    ]);
    let form = if !may_write {
        signin.to_string()
    } else {
        format!(
            r#"<form class="settings" data-form="cpa" autocomplete="off" novalidate>
<label class="field"><span>Address</span><input name="base_url" autocomplete="off" spellcheck="false" placeholder="http://cpa.example.lan:8317" value="{}"></label>
<label class="field"><span>Key</span><input name="key" type="password" autocomplete="new-password" placeholder="{}"></label>
<div class="form-foot"><button class="btn primary" type="submit">{}<span>Save</span></button><button class="btn" type="button" data-action="cpa-test"{}>{}<span>Test</span></button></div>
<p class="hint" data-cpa-result role="status"></p>
<p class="form-error" data-error role="alert" hidden></p>
</form>"#,
            escape(url.unwrap_or("")),
            if key_set {
                "(keep the key that is set)"
            } else {
                "paste it once"
            },
            icon("check"),
            if url.is_some() && key_set {
                ""
            } else {
                " disabled"
            },
            icon("gauge"),
        )
    };
    let who = format!(
        r#"<p class="hint">The key is in <code>/etc/cpa/key</code>, readable by root and group {g} only. A person's tools read it through that file, so they must be in the group:</p>{}"#,
        command(&format!("sudo gpasswd -a USER {group}")),
        g = escape(group)
    );
    let harnesses = st["harnesses"].as_array().cloned().unwrap_or_default();
    let rows: String = harnesses
        .iter()
        .map(|h| {
            let name = h["name"].as_str().unwrap_or("?");
            let installed = h["installed"] == true;
            let mut pills = vec![if installed {
                format!(
                    r#"<span class="pill">{}</span>"#,
                    escape(h["package"].as_str().unwrap_or("installed"))
                )
            } else {
                r#"<span class="pill">Not installed</span>"#.to_string()
            }];
            if h["adapter"] == true {
                pills.push(if h["on_cpa"] == true {
                    r#"<span class="pill ok">On CPA, locked</span>"#.to_string()
                } else if h["written"] == true {
                    r#"<span class="pill warn-pill">Points elsewhere: repair</span>"#.to_string()
                } else {
                    r#"<span class="pill">Not on CPA</span>"#.to_string()
                });
            }
            let actions = if may_write && h["adapter"] == true {
                let on = h["on_cpa"] == true;
                let id = escape(h["id"].as_str().unwrap_or(""));
                let telemetry = if h["telemetry_off"] == true { " checked" } else { "" };
                let preview = h["preview"]
                    .as_str()
                    .map(|p| {
                        format!(
                            r#"<details class="preview"><summary>What it writes to <code>{}</code></summary><pre>{}</pre></details>"#,
                            escape(h["file"].as_str().unwrap_or("")),
                            escape(p)
                        )
                    })
                    .unwrap_or_default();
                format!(
                    r#"<div class="harness-actions"><label class="check"><input type="checkbox" data-telemetry="{id}"{telemetry}> Telemetry off</label><button class="btn small primary" type="button" data-action="cpa-repair" data-harness="{id}" data-on="true">{}</button>{}</div>{preview}"#,
                    if on { "Repair" } else { "Put on CPA" },
                    if h["written"] == true {
                        format!(
                            r#"<button class="btn small ghost" type="button" data-action="cpa-repair" data-harness="{id}" data-on="false">Take off CPA</button>"#
                        )
                    } else {
                        String::new()
                    }
                )
            } else {
                String::new()
            };
            format!(
                r#"<div class="row harness"><span class="row-icon">{}</span><div class="row-main"><strong>{}</strong><div class="row-pills">{}</div><span class="row-sub">{}</span>{actions}</div></div>"#,
                icon("sparkle"),
                escape(name),
                pills.join(""),
                escape(h["note"].as_str().unwrap_or(""))
            )
        })
        .collect();
    let gaps: String = st["gaps"]
        .as_array()
        .map(|a| {
            a.iter()
                .filter_map(Value::as_str)
                .map(|g| format!("<li>{}</li>", escape(g)))
                .collect()
        })
        .unwrap_or_default();
    let body = format!(
        r#"{notes}<div class="grid">
<section class="card"><header class="card-head"><h2>{}CPA</h2></header>{state}{who}</section>
<section class="card"><header class="card-head"><h2>{}Address and key</h2></header>{form}</section>
<section class="card wide"><header class="card-head"><h2>{}The tools</h2></header>{rows}</section>
<section class="card wide"><header class="card-head"><h2>{}Through CPA</h2></header><ul class="gaps">{gaps}</ul><p class="hint">Moving a machine whose tools already reach CPA from their own settings: put the tool on CPA here, start a new session (<code>claude -p hi</code>), and only then take the address and key out of your own settings. The console never edits them.</p></section>
</div>"#,
        icon("server"),
        icon("key"),
        icon("sparkle"),
        icon("alert"),
    );
    app_page(f, Page::Cpa, LEDE, "", &body)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn site() -> DoorSite {
        crate::web::loopback_site("127.0.0.1:8743".parse().unwrap())
    }

    #[test]
    fn formats_sizes_and_spans() {
        assert_eq!(bytes(512), "512 B");
        assert_eq!(bytes(1536), "1.5 KiB");
        assert_eq!(bytes(33_285_996_544), "31.0 GiB");
        assert_eq!(bytes(2_000_000_000_000), "1.8 TiB");
        assert_eq!(span(30), "1 min");
        assert_eq!(span(3 * 3600 + 120), "3 h 2 min");
        assert_eq!(span(86_400 + 3600), "1 day 1 h");
        assert_eq!(span(3 * 86_400), "3 days 0 h");
        assert_eq!(percent(1, 3), 33);
        assert_eq!(percent(0, 0), 0);
        assert!(bar(150).contains(r#"width="100""#));
        assert_eq!(load_percent(1.38, 16), 9);
        assert_eq!(load_percent(40.0, 16), 100);
        assert_eq!(load_percent(0.5, 0), 0);
        assert_eq!(load_percent(f64::NAN, 4), 0);
    }

    #[test]
    fn the_drivetek_connect_door_opens_and_closes_from_the_overview() {
        let s = site();
        let mut f = Frame {
            host: "luna",
            site: &s,
            read_only: false,
            doors: Doors::default(),
            pending: None,
        };
        let closed = json!({
            "ready": true,
            "listen": "127.0.0.1:8744",
            "drivetek_connect": { "open": false, "newt": { "version": "1.22.2" } },
        });
        let page = overview(
            &f,
            Err("x"),
            &json!({}),
            &json!({}),
            Err("x"),
            Some(&closed),
        );
        assert!(page.contains(r#"data-form="door""#));
        assert!(page.contains(r#"name="secret" type="password""#));
        assert!(page.contains("newt 1.22.2"));
        assert!(
            page.contains("console-luna.example.org"),
            "the placeholder names this machine"
        );
        // Before the layer made its folders: the command that makes them.
        let unready = json!({ "ready": false, "drivetek_connect": { "open": false } });
        let page = overview(
            &f,
            Err("x"),
            &json!({}),
            &json!({}),
            Err("x"),
            Some(&unready),
        );
        assert!(!page.contains(r#"data-form="door""#));
        assert!(page.contains("haseen layer apply console"));
        let open = json!({
            "ready": true,
            "listen": "127.0.0.1:8744",
            "drivetek_connect": {
                "open": true, "host": "<h>.example.org", "connector": true,
                "site_id": "abc", "endpoint": "https://p.example.org",
                "newt": { "version": "1.22.2", "active": true },
            },
        });
        let page = overview(&f, Err("x"), &json!({}), &json!({}), Err("x"), Some(&open));
        assert!(!page.contains("<h>"), "escaped");
        assert!(page.contains(r#"data-action="door-code""#));
        assert!(page.contains(r#"data-action="door-close" data-ours="true""#));
        assert!(page.contains("Running"));
        assert!(
            page.contains(r#"data-action="newt-update""#),
            "not the pinned newt"
        );
        let mut current = open.clone();
        current["drivetek_connect"]["newt"]["current"] = true.into();
        let page = overview(
            &f,
            Err("x"),
            &json!({}),
            &json!({}),
            Err("x"),
            Some(&current),
        );
        assert!(!page.contains("newt-update"));
        // A viewer who may not write sees none of it.
        f.read_only = true;
        let page = overview(&f, Err("x"), &json!({}), &json!({}), Err("x"), Some(&open));
        assert!(!page.contains("door-close") && !page.contains("The Drivetek Connect door"));
    }

    #[test]
    fn the_load_and_disk_cards_say_what_they_measure() {
        let s = site();
        let f = Frame {
            host: "luna",
            site: &s,
            read_only: false,
            doors: Doors::default(),
            pending: None,
        };
        let system = json!({
            "load": [1.38, 1.08, 1.30],
            "cpus": 16,
            "disk_total": 2_000_000_000_000_u64,
            "disk_free": 243_000_000_000_u64,
        });
        let page = overview(&f, Err("x"), &system, &json!({}), Err("x"), None);
        assert!(page.contains("of 16 cores · 1.30 over 15 min"));
        assert!(page.contains(r#"aria-label="9%""#), "the load's bar");
        assert!(page.contains("226 GiB free of 1.8 TiB on /"));
        // Without a CPU count the card still shows the three averages.
        let page = overview(
            &f,
            Err("x"),
            &json!({ "load": [1.0, 2.0, 3.0] }),
            &json!({}),
            Err("x"),
            None,
        );
        assert!(page.contains("2.00 · 3.00 (5, 15 min)"));
    }

    #[test]
    fn every_value_from_outside_is_escaped() {
        let s = site();
        let f = Frame {
            host: "<b>h</b>",
            site: &s,
            read_only: false,
            doors: Doors::default(),
            pending: None,
        };
        let status = json!({ "version": "<v>", "doors": {} });
        let system = json!({ "kernel": "<k>", "arch": "&" });
        let owner = json!({ "created": 1 });
        let audit = json!({ "entries": [
            { "time": "<t>", "verb": "<script>", "ok": false, "error": "<e>" },
            { "time": "2026-12-12T00:00:00Z", "verb": "session.login", "ok": true, "detail": "<d>" },
        ]});
        let page = overview(&f, Ok(&status), &system, &owner, Ok(&audit), None);
        for raw in ["<b>h</b>", "<v>", "<k>", "<script>", "<e>", "<t>", "\"x\""] {
            assert!(!page.contains(raw), "{raw} unescaped");
        }
        assert!(page.contains("&lt;b&gt;h&lt;/b&gt;"));
        assert!(page.contains("Refused: &lt;script&gt;"));
        let owner = json!({ "passkeys": [ { "id": "\"><x", "label": "<l>", "rp_id": "<r>", "created": 0 } ] });
        let view = SessionView {
            since_unix: 0,
            write_for: None,
            sessions: 1,
        };
        let page = security(&f, &owner, Some(&view));
        for raw in ["<l>", "<r>", "\"><x"] {
            assert!(!page.contains(raw), "{raw} unescaped");
        }
        assert!(
            page.contains("disabled"),
            "the only passkey cannot be removed"
        );
        for page in [
            claim("<h>", &s),
            login("<h>", &s, true),
            unavailable("<h>", "<w>"),
        ] {
            assert!(!page.contains("<h>") && !page.contains("<w>"));
        }
    }

    #[test]
    fn no_inline_script_or_style() {
        let s = site();
        let f = Frame {
            host: "luna",
            site: &s,
            read_only: false,
            doors: Doors::default(),
            pending: None,
        };
        let ts = DoorSite {
            door: crate::proto::Door::Tailscale,
            host: "box.tail0.ts.net:8743".into(),
            origin: "https://box.tail0.ts.net:8743".into(),
            rp_id: "box.tail0.ts.net".into(),
            secure: true,
        };
        let ro = Frame {
            host: "luna",
            site: &ts,
            read_only: true,
            doors: Doors {
                tailscale: Some("box.tail0.ts.net:8743".into()),
                drivetek_connect: None,
            },
            pending: None,
        };
        let pages = [
            claim("luna", &s),
            login("luna", &s, true),
            login("luna", &s, false),
            overview(&f, Err("down"), &json!({}), &json!({}), Err("down"), None),
            activity(&f, Ok(&json!({ "entries": [] }))),
            security(
                &f,
                &json!({ "passkeys": [] }),
                Some(&SessionView {
                    since_unix: 0,
                    write_for: Some(Duration::from_secs(200)),
                    sessions: 2,
                }),
            ),
            security(&ro, &json!({ "passkeys": [] }), None),
            overview(&ro, Err("down"), &json!({}), &json!({}), Err("down"), None),
        ];
        for p in pages {
            assert!(!p.contains("style="), "inline style");
            // No inline handler: ` on<letters>="` anywhere.
            let inline_handler = p.match_indices(" on").any(|(i, _)| {
                let rest = &p[i + 3..];
                let name: String = rest.chars().take_while(char::is_ascii_lowercase).collect();
                !name.is_empty() && rest[name.len()..].starts_with("=\"")
            });
            assert!(!inline_handler, "inline handler");
            assert_eq!(p.matches("<script").count(), 1);
            assert!(!p.contains("csrf"), "the CSRF token is never in a page");
            assert!(p.contains(r#"<script src="/app.js" defer></script>"#));
        }
    }

    #[test]
    fn says_when_this_address_has_no_passkey() {
        let s = site();
        let page = login("luna", &s, true);
        assert!(page.contains(r#"data-action="login">"#));
        assert!(!page.contains("<details class=\"disclosure\" open>"));
        let page = login("luna", &s, false);
        assert!(page.contains("No passkey for localhost yet"));
        assert!(page.contains("<details class=\"disclosure\" open>"));
    }

    #[test]
    fn a_read_only_visit_changes_nothing() {
        let ts = DoorSite {
            door: crate::proto::Door::Tailscale,
            host: "box.tail0.ts.net:8743".into(),
            origin: "https://box.tail0.ts.net:8743".into(),
            rp_id: "box.tail0.ts.net".into(),
            secure: true,
        };
        let f = Frame {
            host: "luna",
            site: &ts,
            read_only: true,
            doors: Doors {
                tailscale: Some("box.tail0.ts.net:8743".into()),
                drivetek_connect: Some("console-box.example.org".into()),
            },
            pending: None,
        };
        let owner = json!({ "passkeys": [ { "id": "a", "label": "Phone", "rp_id": "localhost", "created": 0 }, { "id": "b", "label": "Tab", "rp_id": "localhost", "created": 0 } ] });
        let page = security(&f, &owner, None);
        assert!(page.contains("Read-only over Tailscale"));
        assert!(page.contains(r#"href="/signin""#));
        for action in [
            "remove-passkey",
            "show-add",
            "logout-all",
            r#"data-action="logout""#,
        ] {
            assert!(!page.contains(action), "{action}");
        }
        let page = overview(&f, Err("x"), &json!({}), &json!({}), Err("x"), None);
        assert!(page.contains("box.tail0.ts.net:8743") && page.contains("console-box.example.org"));
        assert!(page.contains("You are here"));
    }

    #[test]
    fn the_ssh_page_shows_state_and_offers_changes_only_when_it_may() {
        let s = site();
        let mut f = Frame {
            host: "luna",
            site: &s,
            read_only: false,
            doors: Doors::default(),
            pending: None,
        };
        let st = json!({
            "installed": true, "running": true, "at_boot": true, "port": 2222,
            "passwords": false, "root_login": "no", "tailscale_ssh": true,
            "keys": [ { "user": "<u>", "keys": ["256 SHA256:<k> me@box (ED25519)"] } ],
        });
        let page = ssh(&f, Ok(&st));
        assert!(page.contains("Keys only") && page.contains(">2222<"));
        assert!(page.contains(r#"data-form="ssh""#));
        assert!(page.contains("Tailscale SSH"));
        assert!(!page.contains("<u>") && !page.contains("<k>"));
        f.pending = Some(PendingView {
            id: "abcdefghijkl".into(),
            summary: "SSH stopped".into(),
            left: 95,
        });
        let page = ssh(&f, Ok(&st));
        assert!(!page.contains(r#"data-form="ssh""#), "one change at a time");
        assert!(page.contains(r#"data-action="change-confirm" data-id="abcdefghijkl""#));
        assert!(page.contains("1:35"));
        f.read_only = true;
        let page = ssh(&f, Ok(&st));
        assert!(!page.contains("change-confirm") && !page.contains(r#"data-form="ssh""#));
        let page = ssh(&f, Ok(&json!({ "installed": false })));
        assert!(page.contains("haseen setup sshd"));
    }

    #[test]
    fn the_sharing_page_shows_shares_users_and_offers_changes_only_when_it_may() {
        let s = site();
        let mut f = Frame {
            host: "luna",
            site: &s,
            read_only: false,
            doors: Doors::default(),
            pending: None,
        };
        let st = json!({
            "installed": true, "running": true, "at_boot": false,
            "nmb": { "running": false, "at_boot": false }, "included": true,
            "roots": ["/home", "/srv"],
            "shares": [ {
                "name": "<m1>", "path": "/srv/<p1>", "comment": "", "read_only": false,
                "guest": true, "valid_users": [], "force_group": "", "create_mask": "",
                "perms": { "exists": true, "owner": "alice", "group": "family", "mode": "0750" },
            } ],
            "others": ["home"], "guests_mapped": false,
            "users": [ { "name": "alice", "disabled": true } ], "candidates": ["bob"],
        });
        let page = samba(&f, Ok(&st));
        assert!(!page.contains("<m1>") && !page.contains("<p1>"), "escaped");
        assert!(page.contains("owner read and write, group read, others no access"));
        assert!(page.contains("Guests cannot connect yet"));
        assert!(page.contains("Also shared, from smb.conf") && page.contains(">home<"));
        assert!(page.contains(r#"data-form="samba-share""#));
        assert!(
            page.contains(r#"data-action="samba-user-set" data-user="alice" data-enabled="true""#)
        );
        assert!(
            page.contains(r#"<option value="bob">"#),
            "people without a password are offered"
        );
        assert!(page.contains("haseen setup firewall on samba"));
        f.read_only = true;
        let page = samba(&f, Ok(&st));
        assert!(!page.contains("data-form=") && !page.contains("samba-edit"));
        assert!(
            !page.contains("The firewall blocks Samba"),
            "no firewall read, no warning"
        );
        let mut closed = st.clone();
        closed["firewall"] = json!({ "kind": "ufw", "default_input": "DROP", "rules": [
            { "action": "allow", "v6": false, "from": "", "to": "", "iface": "<Old>", "label": "" },
        ] });
        closed["net"] = json!({ "ifaces": ["lo", "eth0"], "addrs": ["127.0.0.1"] });
        let page = samba(&f, Ok(&closed));
        assert!(page.contains("The firewall blocks Samba"));
        assert!(page.contains(r#"data-copy="haseen setup firewall on samba""#));
        assert!(
            page.contains("there is no interface &lt;Old&gt;"),
            "stale rules named, escaped"
        );
        closed["net"]["ifaces"] = json!(["<Old>"]);
        let page = samba(&f, Ok(&closed));
        assert!(page.contains("open to some networks only") && page.contains("on &lt;Old&gt;"));
        closed["firewall"]["rules"][0]["iface"] = json!("");
        let page = samba(&f, Ok(&closed));
        assert!(!page.contains("some networks only") && !page.contains("blocks Samba"));
        let page = samba(&f, Ok(&json!({ "installed": false })));
        assert!(page.contains("sudo pacman -S samba"));
        let mut bad = st.clone();
        bad["file_error"] = json!("line 3: `preexec` is not an option");
        f.read_only = false;
        let page = samba(&f, Ok(&bad));
        assert!(page.contains("edited by hand") && !page.contains(r#"data-form="samba-share""#));
    }

    #[test]
    fn the_variables_page_hides_secrets_and_offers_changes_only_when_it_may() {
        let s = site();
        let mut f = Frame {
            host: "luna",
            site: &s,
            read_only: false,
            doors: Doors::default(),
            pending: None,
        };
        let st = json!({
            "login": { "vars": [ { "key": "EDITOR", "value": "<v1>", "secret": false } ] },
            "session": { "vars": [], "available": false },
            "hyprland": { "vars": [ { "key": "GDK_SCALE", "value": "<v2>", "secret": false } ] },
            "environment": { "vars": [], "error": "/etc/environment: denied" },
            "services": [ { "unit": "caddy.service", "vars": [ { "key": "TOKEN", "secret": true, "fingerprint": "ab12cd34" } ] } ],
            "units": ["caddy.service"],
        });
        let page = env(&f, Ok(&st));
        assert!(!page.contains("<v1>") && !page.contains("<v2>"), "escaped");
        assert!(page.contains(r#"<option value="hyprland">Hyprland</option>"#));
        assert!(page.contains("/etc/xdg/uwsm/env-hyprland.d/60-haseen-console"));
        assert!(page.contains("sha256 ab12cd34"));
        assert!(
            page.contains(r#"data-key="TOKEN" data-value="""#),
            "a secret is never put back in the form"
        );
        assert!(page.contains("haseen layer apply console"));
        assert!(page.contains(r#"data-form="env""#));
        assert!(page.contains(r#"<option value="caddy.service">"#));
        f.read_only = true;
        let page = env(&f, Ok(&st));
        assert!(!page.contains("data-form=") && !page.contains("env-remove"));
        assert!(
            !page.contains("ab12cd34"),
            "no fingerprint without a passkey"
        );
    }

    #[test]
    fn the_ai_tools_page_shows_cpa_and_never_the_key() {
        let s = site();
        let mut f = Frame {
            host: "luna",
            site: &s,
            read_only: false,
            doors: Doors::default(),
            pending: None,
        };
        let st = json!({
            "ready": true, "base_url": "http://cpa.lan:8317", "key_set": true,
            "key_fingerprint": "ab12cd34", "group": "ai", "members": ["alice"],
            "harnesses": [
                { "id": "claude-code", "name": "Claude Code", "installed": true, "package": "claude-code 2.1.341-1",
                  "adapter": true, "on_cpa": false, "written": false, "note": "n", "file": "/etc/claude-code/x.json",
                  "preview": "{\"apiKeyHelper\": \"<p1>\"}" },
                { "id": "codex", "name": "Codex", "installed": false, "adapter": false, "note": "later" },
            ],
            "gaps": ["usage meter"],
        });
        let page = cpa(&f, Ok(&st));
        assert!(page.contains("http://cpa.lan:8317") && page.contains("ab12cd34"));
        assert!(
            page.contains(r#"data-action="cpa-repair" data-harness="claude-code" data-on="true""#)
        );
        assert!(
            !page.contains(r#"data-harness="codex""#),
            "no adapter, no button"
        );
        assert!(page.contains("sudo gpasswd -a USER ai"));
        assert!(!page.contains("<p1>"), "escaped");
        f.read_only = true;
        let page = cpa(&f, Ok(&st));
        assert!(
            !page.contains("data-form=")
                && !page.contains("cpa-repair")
                && !page.contains("ab12cd34")
        );
    }

    #[test]
    fn describes_changes_by_what_they_did() {
        let e = json!({ "verb": "samba.share.set", "ok": true, "detail": "share media added (/srv/media)" });
        assert_eq!(describe(&e).1, "Share media added (/srv/media)");
        let e = json!({ "verb": "ssh.set", "ok": true });
        assert_eq!(describe(&e).1, "SSH changed");
    }

    #[test]
    fn describes_audit_entries_plainly() {
        let d = |v: Value| describe(&v).1;
        assert_eq!(
            d(json!({"verb":"session.login","ok":true,"detail":"tailscale"})),
            "Signed in over Tailscale"
        );
        assert_eq!(
            d(json!({"verb":"owner.enroll","ok":true,"detail":"claim"})),
            "Machine claimed"
        );
        assert_eq!(
            d(json!({"verb":"claim.check","ok":false})),
            "Wrong claim code"
        );
        assert_eq!(
            d(json!({"verb":"session.login","ok":false})),
            "Sign-in refused"
        );
    }
}
