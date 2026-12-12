//! AI harnesses on CPA, system-wide (plan 279).
//!
//! One source for every harness on this machine: `/etc/cpa/base_url` (0644)
//! and `/etc/cpa/key` (0640), in a folder the console layer makes
//! `root:ai` 2750, so the key's group is `ai` without the helper needing
//! CAP_CHOWN, and only people in `ai` can read it. The key is never in any
//! harness's file: each reads it through a command or a file reference.
//!
//! The adapters write system files only, never a user's: Claude Code's is
//! a managed-settings drop-in, which wins over the user's own settings. A
//! harness whose system configuration has not been checked is listed, not
//! written to.
//!
//! **Test** asks CPA for its models from a transient unit with a dynamic
//! user (`systemd-run --pipe --wait`), the key on curl's standard input: the
//! helper has no network, and the web half talks to localhost only.

use crate::change::{self, Sys};
use serde_json::{json, Value};

pub const DIR: &str = "/etc/cpa";
pub const BASE_URL: &str = "/etc/cpa/base_url";
pub const KEY: &str = "/etc/cpa/key";
pub const GROUP: &str = "ai";
pub const CLAUDE_DROPIN: &str = "/etc/claude-code/managed-settings.d/50-haseen-cpa.json";

/// A harness the page lists: its command, its package's files, and whether
/// the console can write its system configuration.
struct Harness {
    id: &'static str,
    name: &'static str,
    command: &'static str,
    adapter: bool,
    note: &'static str,
}

const HARNESSES: &[Harness] = &[
    Harness {
        id: "claude-code",
        name: "Claude Code",
        command: "claude",
        adapter: true,
        note: "A managed-settings drop-in, which wins over each user's settings; the key through apiKeyHelper.",
    },
    Harness {
        id: "codex",
        name: "Codex",
        command: "codex",
        adapter: false,
        note: "Its system-wide provider settings are not checked yet: configure it per user.",
    },
    Harness {
        id: "opencode",
        name: "opencode",
        command: "opencode",
        adapter: false,
        note: "Its system-wide file is not checked yet: configure it per user.",
    },
    Harness {
        id: "crush",
        name: "Crush",
        command: "crush",
        adapter: false,
        note: "Its system-wide file is not checked yet: configure it per user.",
    },
    Harness {
        id: "gemini",
        name: "Gemini CLI",
        command: "gemini",
        adapter: false,
        note: "Its route through CPA is not checked yet.",
    },
    Harness {
        id: "omp",
        name: "omp",
        command: "omp",
        adapter: false,
        note: "Its models file is per user: the agents panel sets it.",
    },
    Harness {
        id: "cursor",
        name: "Cursor CLI",
        command: "cursor-agent",
        adapter: false,
        note: "Not supported: it speaks its own protocol, not CPA's.",
    },
];

/// What goes through CPA less well than through Anthropic directly.
pub const GAPS: &[&str] = &[
    "Claude's plan usage meter reads Anthropic's account, so it shows nothing through CPA.",
    "Remote Control and voice need an Anthropic sign-in.",
    "Accounts and sign-in stay in the agents panel; plan 269's management key is a different secret.",
    "A user whose own environment sets ANTHROPIC_API_KEY or ANTHROPIC_AUTH_TOKEN may keep that key: Claude Code prefers it to apiKeyHelper.",
];

// --- checks -------------------------------------------------------------------------

/// A base URL: http or https, a host, an optional port and path, nothing a
/// JSON string or a shell would read differently.
pub fn check_url(url: &str) -> Result<(), String> {
    let rest = url
        .strip_prefix("https://")
        .or_else(|| url.strip_prefix("http://"))
        .ok_or("the address starts with http:// or https://")?;
    let ok = !rest.is_empty()
        && url.len() <= 256
        && rest.bytes().all(|c| {
            c.is_ascii_alphanumeric() || matches!(c, b'.' | b'-' | b':' | b'/' | b'_' | b'[' | b']')
        })
        && !rest.starts_with(['/', ':', '.'])
        && !rest.contains("//")
        && !rest.contains("..");
    if !ok {
        return Err("the address is a plain URL, as http://cpa.example.lan:8317".into());
    }
    Ok(())
}

/// A key: printable ASCII without spaces or quotes, as CPA keys are.
pub fn check_key(key: &str) -> Result<(), String> {
    let ok = (8..=512).contains(&key.len())
        && key
            .bytes()
            .all(|c| c.is_ascii_graphic() && !matches!(c, b'"' | b'\'' | b'\\' | b'`'));
    if !ok {
        return Err("the key is 8 to 512 printable characters, without spaces or quotes".into());
    }
    Ok(())
}

// --- reading ------------------------------------------------------------------------

fn read(sys: &Sys, abs: &str) -> Option<String> {
    std::fs::read_to_string(sys.path(abs))
        .ok()
        .map(|s| s.trim().to_string())
}

fn base_url(sys: &Sys) -> Option<String> {
    read(sys, BASE_URL).filter(|u| check_url(u).is_ok())
}

/// The people in the `ai` group, who can read the key.
fn members(sys: &Sys) -> Option<Vec<String>> {
    let text = std::fs::read_to_string(sys.path("/etc/group")).ok()?;
    let line = text.lines().find(|l| l.split(':').next() == Some(GROUP))?;
    Some(
        line.rsplit(':')
            .next()
            .unwrap_or("")
            .split(',')
            .filter(|m| !m.is_empty())
            .map(str::to_string)
            .collect(),
    )
}

/// The package that owns a command, and its version (`pacman -Qo`), without
/// running the command: it may be anyone's code.
fn installed(sys: &Sys, command: &str) -> Option<String> {
    let path = ["/usr/bin", "/usr/local/bin"]
        .iter()
        .map(|d| format!("{d}/{command}"))
        .find(|p| sys.path(p).exists())?;
    let out = change::run(sys, "pacman", &["-Qo", &path]).ok();
    Some(
        out.filter(|o| o.ok)
            .and_then(|o| {
                // "/usr/bin/claude is owned by claude-code 2.1.341-1"
                let tail = o.stdout.trim().rsplit_once(" is owned by ")?.1.to_string();
                Some(tail)
            })
            .unwrap_or_else(|| format!("{path} (not from a package)")),
    )
}

/// Claude Code's drop-in for this base URL.
pub fn claude_dropin(url: &str, telemetry_off: bool) -> String {
    let mut env = serde_json::Map::new();
    env.insert("ANTHROPIC_BASE_URL".into(), url.into());
    if telemetry_off {
        env.insert("DISABLE_TELEMETRY".into(), "1".into());
        env.insert("DISABLE_ERROR_REPORTING".into(), "1".into());
    }
    let v = json!({
        "$comment": "Written by the haseen console (plan 279): its AI tools page rewrites this file whole.",
        "apiKeyHelper": format!("/usr/bin/cat {KEY}"),
        "env": env,
    });
    let mut s = serde_json::to_string_pretty(&v).unwrap_or_default();
    s.push('\n');
    s
}

/// `cpa.status`.
pub fn status(sys: &Sys) -> Value {
    let url = base_url(sys);
    let key = read(sys, KEY).filter(|k| check_key(k).is_ok());
    let dropin = read(sys, CLAUDE_DROPIN);
    let harnesses: Vec<Value> = HARNESSES
        .iter()
        .map(|h| {
            let pkg = installed(sys, h.command);
            let mut v = json!({
                "id": h.id,
                "name": h.name,
                "installed": pkg.is_some(),
                "package": pkg,
                "adapter": h.adapter,
                "note": h.note,
            });
            if h.id == "claude-code" {
                let parsed = dropin
                    .as_deref()
                    .and_then(|d| serde_json::from_str::<Value>(d).ok());
                let points = parsed
                    .as_ref()
                    .and_then(|p| p["env"]["ANTHROPIC_BASE_URL"].as_str().map(str::to_string));
                v["on_cpa"] = (points.is_some() && points == url).into();
                v["written"] = dropin.is_some().into();
                v["telemetry_off"] = parsed
                    .as_ref()
                    .is_some_and(|p| p["env"]["DISABLE_TELEMETRY"] == "1")
                    .into();
                v["file"] = CLAUDE_DROPIN.into();
                if let Some(u) = &url {
                    v["preview"] = claude_dropin(u, false).into();
                }
            }
            v
        })
        .collect();
    json!({
        "ready": sys.path(DIR).is_dir(),
        "base_url": url,
        "key_set": key.is_some(),
        "key_fingerprint": key.map(|k| crate::env::keyed_fingerprint(sys, &k)),
        "group": GROUP,
        "members": members(sys),
        "harnesses": harnesses,
        "gaps": GAPS,
    })
}

// --- writing ------------------------------------------------------------------------

fn need_dir(sys: &Sys) -> Result<(), String> {
    if sys.path(DIR).is_dir() {
        Ok(())
    } else {
        Err(format!(
            "{DIR} does not exist: haseen layer apply console makes it"
        ))
    }
}

/// `cpa.set`: the base URL, and the key when one is given (an empty key
/// keeps the one there).
pub fn set(sys: &Sys, url: &str, key: Option<&str>) -> Result<Value, String> {
    need_dir(sys)?;
    check_url(url)?;
    if let Some(k) = key {
        check_key(k)?;
    }
    let mut changed = Vec::new();
    if base_url(sys).as_deref() != Some(url) {
        write(sys, BASE_URL, &format!("{url}\n"), 0o644)?;
        changed.push("base URL");
    }
    if let Some(k) = key {
        if read(sys, KEY).as_deref() != Some(k) {
            write(sys, KEY, &format!("{k}\n"), 0o640)?;
            changed.push("key");
        }
    }
    if changed.is_empty() {
        return Ok(json!({ "changed": false }));
    }
    Ok(json!({ "changed": true, "summary": format!("CPA {} set", changed.join(" and ")) }))
}

fn write(sys: &Sys, abs: &str, text: &str, mode: u32) -> Result<(), String> {
    let p = sys.path(abs);
    if let Some(d) = p.parent() {
        std::fs::create_dir_all(d).map_err(|e| format!("{abs}: {e}"))?;
    }
    crate::owner::write_atomic_mode(&p, text.as_bytes(), mode).map_err(|e| format!("{abs}: {e}"))
}

/// `cpa.repair`: writes a harness's system file for the base URL (Claude
/// Code's drop-in), or with `on: false` removes it.
pub fn repair(sys: &Sys, harness: &str, on: bool, telemetry_off: bool) -> Result<Value, String> {
    if harness != "claude-code" {
        return Err(format!(
            "the console writes no system file for {} yet",
            crate::proto::printable(harness)
        ));
    }
    if !on {
        return match std::fs::remove_file(sys.path(CLAUDE_DROPIN)) {
            Ok(()) => Ok(
                json!({ "changed": true, "summary": "Claude Code no longer on CPA system-wide" }),
            ),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(json!({ "changed": false })),
            Err(e) => Err(format!("{CLAUDE_DROPIN}: {e}")),
        };
    }
    let url = base_url(sys).ok_or("set CPA's address first")?;
    if read(sys, KEY).filter(|k| check_key(k).is_ok()).is_none() {
        return Err("set CPA's key first".into());
    }
    // Managed settings win over each user's: with nobody able to read the
    // key, every claude would fail at the helper (plan 279's review,
    // finding 2).
    if members(sys).is_none_or(|m| m.is_empty()) {
        return Err(format!(
            "nobody can read CPA's key yet, so every claude would fail: sudo gpasswd -a USER {GROUP}, log in again, then put it on CPA"
        ));
    }
    let text = claude_dropin(&url, telemetry_off);
    if std::fs::read_to_string(sys.path(CLAUDE_DROPIN))
        .ok()
        .as_deref()
        == Some(text.as_str())
    {
        return Ok(json!({ "changed": false }));
    }
    write(sys, CLAUDE_DROPIN, &text, 0o644)?;
    Ok(json!({ "changed": true, "summary": format!("Claude Code on CPA system-wide ({url})") }))
}

/// `cpa.test`: CPA's models, asked by a dynamic user with the key on
/// curl's standard input; at most 20 model ids come back.
pub fn test(sys: &Sys) -> Result<Value, String> {
    let url = base_url(sys).ok_or("set CPA's address first")?;
    // Checked again: a key placed by hand with a quote would be curl config.
    let key = read(sys, KEY)
        .filter(|k| check_key(k).is_ok())
        .ok_or("set CPA's key first")?;
    let models = format!("{}/v1/models", url.trim_end_matches('/'));
    let curl = sys.tool("curl").to_string_lossy().into_owned();
    // curl's config on its input: the key reaches no argument and no file.
    let config = format!(
        "globoff\nheader = \"Authorization: Bearer {key}\"\nheader = \"x-api-key: {key}\"\nurl = \"{models}\"\n"
    );
    let out = change::run_with_input(
        sys,
        "systemd-run",
        &[
            "--quiet",
            "--wait",
            "--pipe",
            "--collect",
            "--service-type=exec",
            "--expand-environment=no",
            "--description=haseen console: test CPA",
            "--property=DynamicUser=yes",
            "--property=PrivateTmp=yes",
            "--property=ProtectSystem=strict",
            "--property=ProtectHome=yes",
            "--property=NoNewPrivileges=yes",
            "--property=RuntimeMaxSec=20",
            "--",
            curl.as_str(),
            "--silent",
            "--show-error",
            "--fail-with-body",
            "--max-time",
            "10",
            "--max-filesize",
            "4000000",
            "--proto",
            "=http,https",
            "--config",
            "-",
        ],
        Some(config.as_bytes()),
    )
    .map_err(|e| format!("the test could not run: {e}"))?;
    if !out.ok {
        // curl's own words only: CPA's body could echo the key into the
        // audit log (review, finding 10).
        let why = out.stderr.lines().last().unwrap_or("").trim().to_string();
        let why = if why.is_empty() {
            format!("curl exited {}", out.code.unwrap_or(-1))
        } else {
            crate::proto::printable(&why).chars().take(200).collect()
        };
        return Err(format!("CPA did not answer at {models}: {why}"));
    }
    let v: Value = serde_json::from_str(&out.stdout).map_err(|_| "CPA's answer is not JSON")?;
    let ids: Vec<String> = v["data"]
        .as_array()
        .map(|a| {
            a.iter()
                .filter_map(|m| m["id"].as_str())
                .map(crate::proto::printable)
                .collect()
        })
        .unwrap_or_default();
    Ok(
        json!({ "ok": true, "count": ids.len(), "models": ids.into_iter().take(20).collect::<Vec<_>>() }),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn urls_and_keys_are_plain() {
        for good in [
            "http://cpa.lan:8317",
            "https://cpa.example.org/api",
            "http://[::1]:8317",
        ] {
            assert!(check_url(good).is_ok(), "{good}");
        }
        for bad in [
            "cpa.lan",
            "ftp://x",
            "http://",
            "http://a b",
            "http://x\"y",
            "http:///x",
            "http://x/../y",
            "http://$(id)",
        ] {
            assert!(check_url(bad).is_err(), "{bad}");
        }
        assert!(check_key("sk-abc123456").is_ok());
        for bad in ["short", "has space here", "quo\"te12345", "back`tick123"] {
            assert!(check_key(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn claudes_dropin_holds_the_address_and_never_the_key() {
        let d = claude_dropin("http://cpa.lan:8317", true);
        let v: Value = serde_json::from_str(&d).unwrap();
        assert_eq!(v["env"]["ANTHROPIC_BASE_URL"], "http://cpa.lan:8317");
        assert_eq!(v["apiKeyHelper"], "/usr/bin/cat /etc/cpa/key");
        assert_eq!(v["env"]["DISABLE_TELEMETRY"], "1");
        assert!(claude_dropin("http://cpa.lan:8317", false)
            .find("TELEMETRY")
            .is_none());
    }
}
