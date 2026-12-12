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

/// What `sshd -T` reports: every port (a `Port` line elsewhere adds one),
/// password logins and root login, the effective values whatever file set
/// them. Keys compare without case: OpenSSH 10 prints them capitalized
/// (`Port 22`), older ones in lowercase (plan 276 review, finding 1).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Effective {
    /// The ports sshd listens on: from `ListenAddress` when it names any
    /// (a port there wins over `Port`), else `Port`; sorted, once each.
    pub ports: Vec<u16>,
    pub passwords: bool,
    /// Keyboard-interactive logins, which through PAM are passwords too
    /// (re-check, finding 6).
    pub kbd: bool,
    pub root_login: String,
}

pub fn parse_effective(text: &str) -> Option<Effective> {
    let mut ports = Vec::new();
    let mut listen = Vec::new();
    let (mut passwords, mut kbd, mut root) = (None, None, None);
    for line in text.lines() {
        let Some((key, value)) = line.trim().split_once(' ') else {
            continue;
        };
        let value = value.trim();
        match key.to_ascii_lowercase().as_str() {
            "port" => ports.push(value.parse().ok()?),
            // `0.0.0.0:22`, `[::]:22`, `host:22`.
            "listenaddress" => {
                if let Some((_, p)) = value.rsplit_once(':') {
                    listen.push(p.parse::<u16>().ok()?);
                }
            }
            "passwordauthentication" => passwords = Some(value.eq_ignore_ascii_case("yes")),
            "kbdinteractiveauthentication" => kbd = Some(value.eq_ignore_ascii_case("yes")),
            "permitrootlogin" => {
                let v = value.to_ascii_lowercase();
                // An old name for the same setting.
                root = Some(if v == "without-password" {
                    "prohibit-password".to_string()
                } else {
                    v
                });
            }
            _ => {}
        }
    }
    let mut ports = if listen.is_empty() { ports } else { listen };
    ports.sort_unstable();
    ports.dedup();
    (!ports.is_empty()).then_some(())?;
    Some(Effective {
        ports,
        passwords: passwords?,
        // Older sshd without the keyword: its default, yes.
        kbd: kbd.unwrap_or(true),
        root_login: root?,
    })
}

/// `-h KEY` with a throwaway host key when this machine has none yet:
/// sshd -t and -T refuse to run without one, and sshd makes its own at its
/// first start (re-check, finding 5). The key's directory goes with it.
struct HostKey(Option<std::path::PathBuf>);

impl HostKey {
    fn new(sys: &Sys) -> HostKey {
        let has = std::fs::read_dir(sys.path("/etc/ssh"))
            .into_iter()
            .flatten()
            .filter_map(Result::ok)
            .any(|e| {
                e.file_name()
                    .to_str()
                    .is_some_and(|n| n.starts_with("ssh_host_") && n.ends_with("_key"))
            });
        if has {
            return HostKey(None);
        }
        let Ok(raw) = crate::owner::random_bytes::<8>() else {
            return HostKey(None);
        };
        let dir = std::env::temp_dir().join(format!(
            "haseen-console-hostkey-{}",
            crate::b64::encode(&raw)
        ));
        if std::fs::create_dir(&dir).is_err() {
            return HostKey(None);
        }
        let key = dir.join("key").to_string_lossy().into_owned();
        let made = change::run(
            sys,
            "ssh-keygen",
            &["-q", "-t", "ed25519", "-N", "", "-f", &key],
        );
        if made.is_ok_and(|o| o.ok) {
            HostKey(Some(dir))
        } else {
            let _ = std::fs::remove_dir_all(&dir);
            HostKey(None)
        }
    }

    fn args(&self) -> Vec<String> {
        match &self.0 {
            Some(d) => vec!["-h".into(), d.join("key").to_string_lossy().into_owned()],
            None => Vec::new(),
        }
    }
}

impl Drop for HostKey {
    fn drop(&mut self) {
        if let Some(d) = &self.0 {
            let _ = std::fs::remove_dir_all(d);
        }
    }
}

fn sshd(sys: &Sys, mode: &str) -> std::io::Result<change::Output> {
    let key = HostKey::new(sys);
    let mut args = vec![mode.to_string()];
    args.extend(key.args());
    let args: Vec<&str> = args.iter().map(String::as_str).collect();
    change::run(sys, "sshd", &args)
}

fn effective(sys: &Sys) -> Option<Effective> {
    let out = sshd(sys, "-T").ok()?;
    out.ok.then(|| parse_effective(&out.stdout)).flatten()
}

/// A `Match` block anywhere in sshd's configuration: `sshd -T` without a
/// connection to match leaves it out, so what the page shows may not hold
/// for every user or address (re-check, finding 6).
fn has_match(sys: &Sys) -> bool {
    let mut files = vec![sys.path("/etc/ssh/sshd_config")];
    if let Ok(d) = std::fs::read_dir(sys.path("/etc/ssh/sshd_config.d")) {
        files.extend(d.filter_map(Result::ok).map(|e| e.path()));
    }
    files.iter().any(|f| {
        std::fs::read_to_string(f).is_ok_and(|t| {
            t.lines().any(|l| {
                l.split_whitespace()
                    .next()
                    .is_some_and(|w| w.eq_ignore_ascii_case("match"))
            })
        })
    })
}

/// The keys each user lets in, as fingerprints (never the keys). The helper
/// reads each file itself, without following a link, and hands it to
/// ssh-keygen on its input; a file it cannot read says so rather than
/// passing for none (review finding 2).
fn keys(sys: &Sys) -> Vec<Value> {
    let mut out = Vec::new();
    let mut homes: Vec<(String, std::path::PathBuf)> = std::fs::read_dir(sys.path("/home"))
        .into_iter()
        .flatten()
        .filter_map(Result::ok)
        .filter_map(|e| Some((e.file_name().to_str()?.to_string(), e.path())))
        .collect();
    homes.sort();
    for (user, home) in homes.into_iter().take(64) {
        match read_keys(&home) {
            Ok(None) => {}
            Ok(Some(bytes)) => {
                let fps: Vec<String> =
                    change::run_with_input(sys, "ssh-keygen", &["-l", "-f", "-"], Some(&bytes))
                        .ok()
                        .filter(|o| o.ok)
                        .map(|o| o.stdout.lines().map(str::to_string).take(64).collect())
                        .unwrap_or_default();
                out.push(json!({ "user": user, "keys": fps }));
            }
            Err(e) => out.push(json!({ "user": user, "keys": [], "error": e })),
        }
    }
    out
}

/// A home's `.ssh/authorized_keys`, read without following a link at any
/// step (the home, `.ssh`, the file) and only when the home's owner owns
/// it: a `.ssh` linked to another account's would show its keys under the
/// wrong name (re-check, finding 8). 256 KiB at most. None when there is
/// none.
fn read_keys(home: &std::path::Path) -> Result<Option<Vec<u8>>, String> {
    use std::ffi::CString;
    use std::io::Read;
    use std::os::fd::FromRawFd;
    use std::os::unix::ffi::OsStrExt;
    use std::os::unix::fs::{MetadataExt, OpenOptionsExt};
    let dir_flags = libc::O_DIRECTORY | libc::O_NOFOLLOW | libc::O_CLOEXEC;
    let home_dir = match std::fs::OpenOptions::new()
        .read(true)
        .custom_flags(dir_flags)
        .open(home)
    {
        Ok(d) => d,
        Err(_) => return Ok(None),
    };
    let owner = home_dir.metadata().map_err(|e| e.to_string())?.uid();
    let at = |dir: &std::fs::File, name: &str, flags: i32| -> std::io::Result<std::fs::File> {
        use std::os::fd::AsRawFd;
        let c = CString::new(std::ffi::OsStr::new(name).as_bytes()).expect("no NUL");
        // SAFETY: a valid directory fd and a NUL-terminated name.
        let fd = unsafe {
            libc::openat(
                dir.as_raw_fd(),
                c.as_ptr(),
                flags | libc::O_NOFOLLOW | libc::O_CLOEXEC,
            )
        };
        if fd < 0 {
            return Err(std::io::Error::last_os_error());
        }
        // SAFETY: openat returned a new fd that nothing else owns.
        Ok(unsafe { std::fs::File::from_raw_fd(fd) })
    };
    let missing = |e: &std::io::Error| e.kind() == std::io::ErrorKind::NotFound;
    let ssh = match at(&home_dir, ".ssh", libc::O_RDONLY | libc::O_DIRECTORY) {
        Ok(d) => d,
        Err(e) if missing(&e) => return Ok(None),
        // A link (refused by O_NOFOLLOW) or not a folder: never followed.
        Err(e) if matches!(e.raw_os_error(), Some(libc::ELOOP | libc::ENOTDIR)) => {
            return Err("~/.ssh is a link or not a folder: left out".into())
        }
        Err(e) => return Err(format!("~/.ssh cannot be read: {e}")),
    };
    let mut f = match at(&ssh, "authorized_keys", libc::O_RDONLY | libc::O_NONBLOCK) {
        Ok(f) => f,
        Err(e) if missing(&e) => return Ok(None),
        Err(e) => return Err(format!("cannot be read: {e}")),
    };
    let meta = f.metadata().map_err(|e| e.to_string())?;
    if !meta.is_file() {
        return Ok(None);
    }
    if meta.uid() != owner || ssh.metadata().map(|m| m.uid()).ok() != Some(owner) {
        return Err("not the home's owner's: left out".into());
    }
    let mut bytes = Vec::new();
    f.by_ref()
        .take(256 << 10)
        .read_to_end(&mut bytes)
        .map_err(|e| format!("cannot be read: {e}"))?;
    Ok(Some(bytes))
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
    if let Some(e) = installed.then(|| effective(sys)).flatten() {
        v["port"] = e.ports[0].into();
        v["ports"] = json!(e.ports);
        // What the page calls passwords: either way of typing one.
        v["passwords"] = (e.passwords || e.kbd).into();
        v["root_login"] = e.root_login.into();
    }
    v["match_blocks"] = has_match(sys).into();
    v
}

/// `current` is the one port sshd listens on now: it is always accepted
/// as it is, so an owner already on 2222 can still turn SSH on and off
/// (re-check, finding 7).
pub fn check(w: &Want, current: Option<u16>) -> Result<(), String> {
    // Below 1024 only root may listen: a higher port is any user's to take
    // while sshd is down, and to collect passwords on (review finding 8).
    if !(1..1024).contains(&w.port) && Some(w.port) != current {
        return Err(
            "the port must be below 1024, where only root may listen (22, or 222 for example)"
                .into(),
        );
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
    let before = effective(sys);
    let current = before
        .as_ref()
        .and_then(|e| (e.ports.len() == 1).then(|| e.ports[0]));
    check(w, current)?;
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
    let current_text = std::fs::read_to_string(sys.path(DROPIN)).ok();
    // The drop-in is written when it would say something new: it differs
    // from the one there, or, with none there, the settings differ from what
    // sshd runs with now. Turning SSH on or off alone touches no file.
    let wanted = Effective {
        ports: vec![w.port],
        passwords: w.passwords,
        kbd: w.passwords,
        root_login: w.root_login.clone(),
    };
    let file_changes = match &current_text {
        Some(c) => *c != text,
        None => before.is_none_or(|e| e != wanted),
    };
    let unit_changes = before_unit.enabled != w.at_boot || before_unit.active != w.running;
    if !file_changes && !unit_changes {
        return Ok(None);
    }
    let mut files = Vec::new();
    if file_changes {
        let b = change::backup(sys, DROPIN).map_err(|e| e.to_string())?;
        // From here every failure puts the old drop-in back before it
        // returns (review finding 7).
        if let Err(e) = write_and_check(sys, &text, &wanted) {
            let _ = change::restore_files(sys, std::slice::from_ref(&b));
            return Err(e);
        }
        files.push(b);
    }
    let id = match change::new_id() {
        Ok(id) => id,
        Err(e) => {
            let _ = change::restore_files(sys, &files);
            return Err(e.to_string());
        }
    };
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
        return Err(match change::revert(sys, &p.id) {
            Ok(_) => format!("{e}; everything was put back"),
            Err(u) => format!("{e}; putting it back failed too: {u}"),
        });
    }
    Ok(Some(p))
}

/// Writes the drop-in, has sshd check the whole configuration, and checks
/// that what sshd will run with is what was asked: a drop-in that sorts
/// first, or a `Port` line elsewhere, would otherwise leave the page saying
/// one thing and sshd doing another (review finding 8).
fn write_and_check(sys: &Sys, text: &str, wanted: &Effective) -> Result<(), String> {
    let p = sys.path(DROPIN);
    crate::owner::write_atomic(&p, text.as_bytes()).map_err(|e| format!("{DROPIN}: {e}"))?;
    change::set_mode(&p, 0o644).map_err(|e| format!("{DROPIN}: {e}"))?;
    let checked = sshd(sys, "-t").map_err(|e| e.to_string())?;
    if !checked.ok {
        return Err(format!(
            "sshd refused the settings, nothing changed: {}",
            checked.stderr.trim()
        ));
    }
    match effective(sys) {
        Some(e) if e == *wanted => Ok(()),
        Some(e) => Err(format!(
            "another sshd setting overrides these (sshd would listen on {:?}, passwords {}, keyboard-interactive {}, root {}); nothing changed: look in /etc/ssh/sshd_config and sshd_config.d",
            e.ports,
            if e.passwords { "on" } else { "off" },
            if e.kbd { "on" } else { "off" },
            e.root_login
        )),
        None => Err("sshd -T did not say what it would run with; nothing changed".into()),
    }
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
        w.port = 222;
        w.passwords = true;
        w.root_login = "prohibit-password".into();
        assert_eq!(
            render(&w),
            "# Written by `haseen setup sshd`.\nPort 222\nPermitRootLogin prohibit-password\nPasswordAuthentication yes\nKbdInteractiveAuthentication yes\n"
        );
    }

    #[test]
    fn reads_sshd_t_in_any_case() {
        let new =
            "Port 22\nPort 2222\nPasswordAuthentication yes\nPermitRootLogin prohibit-password\n";
        assert_eq!(
            parse_effective(new),
            Some(Effective {
                ports: vec![22, 2222],
                passwords: true,
                kbd: true,
                root_login: "prohibit-password".into()
            })
        );
        let old = "port 22\npasswordauthentication no\npermitrootlogin without-password\n";
        assert_eq!(
            parse_effective(old),
            Some(Effective {
                ports: vec![22],
                passwords: false,
                kbd: true,
                root_login: "prohibit-password".into()
            })
        );
        assert_eq!(
            parse_effective("PasswordAuthentication no\n"),
            None,
            "no port"
        );
        // A port in ListenAddress wins over Port.
        let listen = "Port 22\nListenAddress 0.0.0.0:2222\nListenAddress [::]:2222\nPasswordAuthentication no\nKbdInteractiveAuthentication yes\nPermitRootLogin no\n";
        let e = parse_effective(listen).unwrap();
        assert_eq!((e.ports, e.kbd), (vec![2222], true));
    }

    #[test]
    fn settings_are_checked() {
        let mut w = want();
        w.port = 0;
        assert!(check(&w, None).is_err());
        w.port = 2222;
        assert!(check(&w, None).unwrap_err().contains("below 1024"));
        w.port = 222;
        assert!(check(&w, None).is_ok());
        w.port = 2222;
        assert!(check(&w, Some(2222)).is_ok(), "the port it is on now stays");
        let mut w = want();
        w.root_login = "yes".into();
        assert!(
            check(&w, None).is_err(),
            "root by password is never offered"
        );
        assert!(check(&want(), None).is_ok());
    }
}
