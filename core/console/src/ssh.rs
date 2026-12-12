//! SSH on and off (plan 276), as the root helper does it.
//!
//! haseen machines run `sshd.service` with one drop-in,
//! `/etc/ssh/sshd_config.d/01-haseen.conf` (plan 185: sshd keeps the first
//! value it reads, and the drop-in sorts first). With the default settings
//! the console writes exactly the bytes `haseen setup sshd` writes
//! (`share/haseen/lib/sshd.sh`; `tests/test-console.sh` compares them); a
//! port or a login setting the owner changes adds its own line. The helper
//! never installs openssh: `haseen setup sshd` does.
//!
//! A change goes through the pipeline in `change.rs`: the drop-in is backed
//! up, written, checked with `sshd -t` (and put back at once if sshd refuses
//! it), the unit is brought to its new state, and a rollback is armed that
//! puts everything back after two minutes unless the owner confirms.

use crate::change::{self, Pending, Sys, UnitState};
use serde::Deserialize;
use serde_json::{json, Value};

pub const DROPIN: &str = "/etc/ssh/sshd_config.d/01-haseen.conf";
pub const UNIT: &str = "sshd.service";
const HEADER: &str = "# Written by `haseen setup sshd`.\n";

/// What the owner can set.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Want {
    /// Running now.
    pub running: bool,
    /// Started at boot.
    pub at_boot: bool,
    pub port: u16,
    /// Password logins (off: keys only).
    pub passwords: bool,
    /// `no`, or `prohibit-password` (root by key only).
    pub root_login: String,
}

impl Want {
    /// `haseen setup sshd`'s: on, at boot, port 22, keys only, no root.
    pub fn default_settings() -> Want {
        Want {
            running: true,
            at_boot: true,
            port: 22,
            passwords: false,
            root_login: "no".into(),
        }
    }
}

/// The drop-in for these settings. The defaults (port 22, no passwords, no
/// root) are `haseen setup sshd`'s bytes exactly.
pub fn render(w: &Want) -> String {
    let mut s = String::from(HEADER);
    if w.port != 22 {
        s.push_str(&format!("Port {}\n", w.port));
    }
    s.push_str(&format!("PermitRootLogin {}\n", w.root_login));
    let yn = if w.passwords { "yes" } else { "no" };
    s.push_str(&format!("PasswordAuthentication {yn}\n"));
    s.push_str(&format!("KbdInteractiveAuthentication {yn}\n"));
    s
}

/// The settings as `sshd -T` reports them, the effective ones whatever
/// file set them.
fn effective(sys: &Sys) -> Option<(u16, bool, String)> {
    let out = change::run(sys, "sshd", &["-T"]).ok()?;
    if !out.ok {
        return None;
    }
    let get = |key: &str| {
        out.stdout
            .lines()
            .find_map(|l| l.strip_prefix(key).map(|v| v.trim().to_string()))
    };
    Some((
        get("port ")?.parse().ok()?,
        get("passwordauthentication ")? == "yes",
        get("permitrootlogin ")?,
    ))
}

/// The keys each user lets in, as fingerprints (never the keys).
fn keys(sys: &Sys) -> Vec<Value> {
    let mut out = Vec::new();
    let mut homes: Vec<(String, std::path::PathBuf)> = std::fs::read_dir(sys.path("/home"))
        .into_iter()
        .flatten()
        .filter_map(Result::ok)
        .filter_map(|e| Some((e.file_name().to_str()?.to_string(), e.path())))
        .collect();
    homes.sort();
    for (user, home) in homes {
        let file = home.join(".ssh/authorized_keys");
        if !file.is_file() {
            continue;
        }
        let path = file.to_string_lossy().into_owned();
        let fps: Vec<String> = change::run(sys, "ssh-keygen", &["-l", "-f", &path])
            .ok()
            .filter(|o| o.ok)
            .map(|o| o.stdout.lines().map(str::to_string).take(64).collect())
            .unwrap_or_default();
        out.push(json!({ "user": user, "keys": fps }));
    }
    out
}

/// Tailscale SSH: another way in that does not go through sshd.
fn tailscale_ssh(sys: &Sys) -> bool {
    change::run(sys, "tailscale", &["debug", "prefs"])
        .ok()
        .filter(|o| o.ok)
        .and_then(|o| serde_json::from_str::<Value>(&o.stdout).ok())
        .is_some_and(|v| v["RunSSH"] == true)
}

/// `ssh.status`.
pub fn status(sys: &Sys) -> Value {
    let installed = sys.tool("sshd").is_file();
    let unit = change::unit_state(sys, UNIT).unwrap_or(UnitState {
        unit: UNIT.into(),
        enabled: false,
        active: false,
    });
    let dropin = std::fs::read_to_string(sys.path(DROPIN)).ok();
    let mut v = json!({
        "installed": installed,
        "at_boot": unit.enabled,
        "running": unit.active,
        "dropin": dropin.is_some(),
        "keys": keys(sys),
        "tailscale_ssh": tailscale_ssh(sys),
    });
    if let Some((port, passwords, root)) = installed.then(|| effective(sys)).flatten() {
        v["port"] = port.into();
        v["passwords"] = passwords.into();
        v["root_login"] = root.into();
    }
    v
}

pub fn check(w: &Want) -> Result<(), String> {
    if w.port == 0 {
        return Err("the port must be 1 to 65535".into());
    }
    if !matches!(w.root_login.as_str(), "no" | "prohibit-password") {
        return Err("root may log in by key only, or not at all".into());
    }
    if w.running && !w.at_boot {
        // Allowed: on until the next boot.
    }
    Ok(())
}

/// `ssh.set`: brings SSH to `w` and arms the rollback. Ok(None) when there
/// was nothing to change.
pub fn set(sys: &Sys, w: &Want, now: u64) -> Result<Option<Pending>, String> {
    check(w)?;
    if let Some(p) = change::pending(sys) {
        return Err(format!(
            "a change is waiting for its confirmation ({}): confirm or undo it first",
            p.summary
        ));
    }
    if !sys.tool("sshd").is_file() {
        return Err("openssh is not installed: haseen setup sshd installs it".into());
    }
    let before_unit = change::unit_state(sys, UNIT).map_err(|e| e.to_string())?;
    let text = render(w);
    let current = std::fs::read_to_string(sys.path(DROPIN)).ok();
    // The drop-in is written when it would say something new: it differs
    // from the one there, or, with none there, the settings differ from what
    // sshd runs with now. Turning SSH on or off alone touches no file.
    let file_changes = match &current {
        Some(c) => *c != text,
        None => effective(sys).is_none_or(|(port, passwords, root)| {
            let root = if root == "without-password" {
                "prohibit-password".to_string()
            } else {
                root
            };
            (port, passwords, root) != (w.port, w.passwords, w.root_login.clone())
        }),
    };
    let unit_changes = before_unit.enabled != w.at_boot || before_unit.active != w.running;
    if !file_changes && !unit_changes {
        return Ok(None);
    }
    let mut files = Vec::new();
    if file_changes {
        let b = change::backup(sys, DROPIN).map_err(|e| e.to_string())?;
        let p = sys.path(DROPIN);
        crate::owner::write_atomic(&p, text.as_bytes()).map_err(|e| format!("{DROPIN}: {e}"))?;
        change::set_mode(&p, 0o644).map_err(|e| format!("{DROPIN}: {e}"))?;
        // sshd's own check of the whole configuration, the new drop-in
        // included; a refusal puts the old one back at once.
        let checked = change::run(sys, "sshd", &["-t"]).map_err(|e| e.to_string())?;
        if !checked.ok {
            let _ = change::restore_files(sys, std::slice::from_ref(&b));
            return Err(format!(
                "sshd refused the settings, nothing changed: {}",
                checked.stderr.trim()
            ));
        }
        files.push(b);
    }
    let id = change::new_id().map_err(|e| e.to_string())?;
    let p = Pending {
        id,
        summary: summary(&before_unit, w, file_changes),
        expires: now + change::CONFIRM_WITHIN,
        files,
        units: vec![before_unit.clone()],
        reload: vec![UNIT.into()],
    };
    // The rollback is armed before anything else changes: if arming fails,
    // the drop-in goes back and nothing has happened.
    if let Err(e) = change::arm(sys, &p) {
        let _ = change::restore_files(sys, &p.files);
        return Err(e);
    }
    let applied = change::apply_unit(
        sys,
        &UnitState {
            unit: UNIT.into(),
            enabled: w.at_boot,
            active: w.running,
        },
    )
    .and_then(|()| {
        // A running sshd that was running before reads the new drop-in.
        if file_changes && before_unit.active && w.running {
            let out = change::run(sys, "systemctl", &["reload-or-restart", UNIT])
                .map_err(|e| e.to_string())?;
            if !out.ok {
                return Err(format!("sshd did not reload: {}", out.stderr.trim()));
            }
        }
        Ok(())
    });
    if let Err(e) = applied {
        // Half done: undo now rather than in two minutes.
        let _ = change::undo(sys, &p.id);
        change::disarm(sys, &p.id);
        return Err(format!("{e}; everything was put back"));
    }
    Ok(Some(p))
}

fn summary(before: &UnitState, w: &Want, settings: bool) -> String {
    let mut parts = Vec::new();
    if before.active != w.running {
        parts.push(
            if w.running {
                "SSH started"
            } else {
                "SSH stopped"
            }
            .to_string(),
        );
    }
    if before.enabled != w.at_boot {
        parts.push(
            if w.at_boot {
                "SSH starts at boot"
            } else {
                "SSH no longer starts at boot"
            }
            .to_string(),
        );
    }
    if settings {
        parts.push(format!(
            "SSH settings: port {}, {}, root {}",
            w.port,
            if w.passwords {
                "passwords allowed"
            } else {
                "keys only"
            },
            if w.root_login == "no" {
                "never"
            } else {
                "by key only"
            }
        ));
    }
    parts.join("; ")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn want() -> Want {
        Want {
            running: true,
            at_boot: true,
            port: 22,
            passwords: false,
            root_login: "no".into(),
        }
    }

    #[test]
    fn the_defaults_are_haseen_setup_sshds_bytes() {
        assert_eq!(
            render(&want()),
            "# Written by `haseen setup sshd`.\nPermitRootLogin no\nPasswordAuthentication no\nKbdInteractiveAuthentication no\n"
        );
        let mut w = want();
        w.port = 2222;
        w.passwords = true;
        w.root_login = "prohibit-password".into();
        assert_eq!(
            render(&w),
            "# Written by `haseen setup sshd`.\nPort 2222\nPermitRootLogin prohibit-password\nPasswordAuthentication yes\nKbdInteractiveAuthentication yes\n"
        );
    }

    #[test]
    fn settings_are_checked() {
        let mut w = want();
        w.port = 0;
        assert!(check(&w).is_err());
        let mut w = want();
        w.root_login = "yes".into();
        assert!(check(&w).is_err(), "root by password is never offered");
        assert!(check(&want()).is_ok());
    }
}
