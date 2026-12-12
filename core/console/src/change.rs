//! One pipeline for every change the console makes (plan 275, "One pipeline
//! for every change"; first used by SSH, plan 276): back up what a change
//! touches, write it whole (temporary file, fsync, rename), check it, apply
//! it, and arm a rollback that restores everything unless the owner confirms
//! within two minutes. Anything that could cut the owner off goes through
//! here.
//!
//! The rollback is a transient systemd timer (`systemd-run --on-active=120`)
//! that runs this helper binary again with `--undo ID`, as root and outside
//! the helper's own process, so it fires even if the helper or the web half
//! is gone. What it restores is in `<state dir>/pending/ID.json` (0600): each
//! file's earlier bytes, or that it did not exist, and the units' earlier
//! states. One change may wait at a time.

use crate::b64;
use crate::owner::{random_bytes, write_atomic};
use serde::{Deserialize, Serialize};
use std::io;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::Duration;

/// How long the owner has to confirm.
pub const CONFIRM_WITHIN: u64 = 120;

/// Where things are: the real system, or a test's tree and stand-in tools.
#[derive(Debug, Clone)]
pub struct Sys {
    /// Prefix for every system path; "" on a real machine.
    pub root: PathBuf,
    /// Where systemctl, sshd and the rest are; /usr/bin on a real machine.
    pub bin: PathBuf,
    pub state_dir: PathBuf,
    /// This binary, for the rollback timer to run.
    pub exe: PathBuf,
}

impl Sys {
    pub fn path(&self, abs: &str) -> PathBuf {
        if self.root.as_os_str().is_empty() {
            PathBuf::from(abs)
        } else {
            self.root.join(abs.trim_start_matches('/'))
        }
    }

    pub fn tool(&self, name: &str) -> PathBuf {
        self.bin.join(name)
    }

    fn pending_dir(&self) -> PathBuf {
        self.state_dir.join("pending")
    }
}

/// What a command printed, and whether it succeeded.
#[derive(Debug)]
pub struct Output {
    pub ok: bool,
    pub stdout: String,
    pub stderr: String,
}

/// Runs one program with arguments, never a shell: a clean environment, no
/// input, and a time limit.
pub fn run(sys: &Sys, tool: &str, args: &[&str]) -> io::Result<Output> {
    let mut child = Command::new(sys.tool(tool))
        .args(args)
        .env_clear()
        .env("PATH", "/usr/bin:/bin")
        .env("LC_ALL", "C")
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()?;
    let deadline = std::time::Instant::now() + Duration::from_secs(30);
    loop {
        if let Some(status) = child.try_wait()? {
            let out = child.wait_with_output()?;
            return Ok(Output {
                ok: status.success(),
                stdout: String::from_utf8_lossy(&out.stdout).into_owned(),
                stderr: String::from_utf8_lossy(&out.stderr).into_owned(),
            });
        }
        if std::time::Instant::now() >= deadline {
            let _ = child.kill();
            let _ = child.wait();
            return Err(io::Error::new(
                io::ErrorKind::TimedOut,
                format!("{tool} took longer than 30 s"),
            ));
        }
        std::thread::sleep(Duration::from_millis(20));
    }
}

/// A file as it was before the change.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct Backup {
    pub path: String,
    /// base64url of the earlier bytes; None when the file did not exist.
    pub before: Option<String>,
}

/// A unit as it was before the change.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct UnitState {
    pub unit: String,
    pub enabled: bool,
    pub active: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct Pending {
    pub id: String,
    /// What changed, in words, for the banner and the log.
    pub summary: String,
    /// When the rollback fires (seconds since the epoch).
    pub expires: u64,
    pub files: Vec<Backup>,
    pub units: Vec<UnitState>,
    /// Units to reload after the files are restored, when they run.
    pub reload: Vec<String>,
}

/// The change waiting for its confirmation, if one is.
pub fn pending(sys: &Sys) -> Option<Pending> {
    let dir = sys.pending_dir();
    let entry = std::fs::read_dir(&dir)
        .ok()?
        .filter_map(Result::ok)
        .find(|e| {
            e.file_name()
                .to_str()
                .is_some_and(|n| n.ends_with(".json") && !n.starts_with('.'))
        })?;
    serde_json::from_slice(&std::fs::read(entry.path()).ok()?).ok()
}

/// A change id: 12 lowercase letters and digits, safe in a unit name.
pub fn new_id() -> io::Result<String> {
    const A: &[u8; 32] = b"abcdefghijklmnopqrstuvwxyz234567";
    Ok(random_bytes::<12>()?
        .iter()
        .map(|b| A[(b & 31) as usize] as char)
        .collect())
}

fn valid_id(id: &str) -> bool {
    id.len() == 12
        && id
            .bytes()
            .all(|b| b.is_ascii_lowercase() || (b'2'..=b'7').contains(&b))
}

fn timer_unit(id: &str) -> String {
    format!("haseen-console-undo-{id}")
}

/// Records a file's present bytes before it is changed.
pub fn backup(sys: &Sys, abs: &str) -> io::Result<Backup> {
    let before = match std::fs::read(sys.path(abs)) {
        Ok(b) => Some(b64::encode(&b)),
        Err(e) if e.kind() == io::ErrorKind::NotFound => None,
        Err(e) => return Err(e),
    };
    Ok(Backup {
        path: abs.to_string(),
        before,
    })
}

/// Puts each file back as the backup says: its bytes, or gone.
pub fn restore_files(sys: &Sys, files: &[Backup]) -> Result<(), String> {
    for f in files {
        let p = sys.path(&f.path);
        match &f.before {
            Some(b) => {
                let bytes = b64::decode(b).ok_or("a backup is damaged")?;
                write_atomic(&p, &bytes).map_err(|e| format!("{}: {e}", f.path))?;
                // write_atomic makes 0600; configuration others read is 0644.
                set_mode(&p, 0o644).map_err(|e| format!("{}: {e}", f.path))?;
            }
            None => match std::fs::remove_file(&p) {
                Ok(()) => {}
                Err(e) if e.kind() == io::ErrorKind::NotFound => {}
                Err(e) => return Err(format!("{}: {e}", f.path)),
            },
        }
    }
    Ok(())
}

pub fn set_mode(p: &Path, mode: u32) -> io::Result<()> {
    use std::os::unix::fs::PermissionsExt;
    std::fs::set_permissions(p, std::fs::Permissions::from_mode(mode))
}

/// A unit's state, as systemctl reports it.
pub fn unit_state(sys: &Sys, unit: &str) -> io::Result<UnitState> {
    let enabled = run(sys, "systemctl", &["is-enabled", unit])?;
    let active = run(sys, "systemctl", &["is-active", unit])?;
    Ok(UnitState {
        unit: unit.to_string(),
        enabled: enabled.stdout.trim() == "enabled",
        active: active.stdout.trim() == "active",
    })
}

/// Brings a unit to a state: enabled or not, running or not.
pub fn apply_unit(sys: &Sys, want: &UnitState) -> Result<(), String> {
    let ctl = |args: &[&str]| -> Result<(), String> {
        let out = run(sys, "systemctl", args).map_err(|e| e.to_string())?;
        if out.ok {
            Ok(())
        } else {
            Err(format!(
                "systemctl {}: {}",
                args.join(" "),
                out.stderr.trim()
            ))
        }
    };
    let now = unit_state(sys, &want.unit).map_err(|e| e.to_string())?;
    if want.enabled && !now.enabled {
        ctl(&["enable", &want.unit])?;
    }
    if !want.enabled && now.enabled {
        ctl(&["disable", &want.unit])?;
    }
    if want.active && !now.active {
        ctl(&["start", &want.unit])?;
    }
    if !want.active && now.active {
        ctl(&["stop", &want.unit])?;
    }
    Ok(())
}

/// Saves the change and arms its rollback.
pub fn arm(sys: &Sys, p: &Pending) -> Result<(), String> {
    let path = sys.pending_dir().join(format!("{}.json", p.id));
    let data = serde_json::to_vec_pretty(p).map_err(|e| e.to_string())?;
    write_atomic(&path, &data).map_err(|e| format!("{}: {e}", path.display()))?;
    let exe = sys.exe.to_string_lossy().into_owned();
    let state = sys.state_dir.to_string_lossy().into_owned();
    let unit = format!("--unit={}", timer_unit(&p.id));
    let on = format!("--on-active={CONFIRM_WITHIN}");
    let mut args = vec![
        unit.as_str(),
        on.as_str(),
        "--timer-property=AccuracySec=1s",
        "--description=haseen console: undo an unconfirmed change",
        "--",
        exe.as_str(),
        "--undo",
        p.id.as_str(),
        "--state-dir",
        state.as_str(),
    ];
    let root = sys.root.to_string_lossy().into_owned();
    let bin = sys.bin.to_string_lossy().into_owned();
    if !sys.root.as_os_str().is_empty() {
        args.extend(["--root", root.as_str(), "--bin-dir", bin.as_str()]);
    }
    let out = run(sys, "systemd-run", &args).map_err(|e| e.to_string())?;
    if !out.ok {
        let _ = std::fs::remove_file(&path);
        return Err(format!(
            "the rollback could not be armed: {}",
            out.stderr.trim()
        ));
    }
    Ok(())
}

/// Undoes a change: files back, units back, reloads; then forgets it.
pub fn undo(sys: &Sys, id: &str) -> Result<Pending, String> {
    if !valid_id(id) {
        return Err("not a change id".into());
    }
    let path = sys.pending_dir().join(format!("{id}.json"));
    let p: Pending = serde_json::from_slice(
        &std::fs::read(&path).map_err(|_| "no such change waiting".to_string())?,
    )
    .map_err(|e| format!("the change record is damaged: {e}"))?;
    let mut errors = Vec::new();
    if let Err(e) = restore_files(sys, &p.files) {
        errors.push(e);
    }
    for u in &p.units {
        if let Err(e) = apply_unit(sys, u) {
            errors.push(e);
        }
    }
    for unit in &p.reload {
        if unit_state(sys, unit).is_ok_and(|s| s.active) {
            if let Ok(out) = run(sys, "systemctl", &["reload-or-restart", unit]) {
                if !out.ok {
                    errors.push(format!("reload {unit}: {}", out.stderr.trim()));
                }
            }
        }
    }
    let _ = std::fs::remove_file(&path);
    if errors.is_empty() {
        Ok(p)
    } else {
        Err(errors.join("; "))
    }
}

/// Keeps a change: the rollback timer is stopped and the record dropped.
pub fn confirm(sys: &Sys, id: &str) -> Result<Pending, String> {
    if !valid_id(id) {
        return Err("not a change id".into());
    }
    let path = sys.pending_dir().join(format!("{id}.json"));
    let p: Pending = serde_json::from_slice(
        &std::fs::read(&path)
            .map_err(|_| "no such change waiting (it may have rolled back)".to_string())?,
    )
    .map_err(|e| format!("the change record is damaged: {e}"))?;
    let timer = format!("{}.timer", timer_unit(id));
    let out = run(sys, "systemctl", &["stop", &timer]).map_err(|e| e.to_string())?;
    if !out.ok {
        return Err(format!(
            "the rollback could not be stopped: {}",
            out.stderr.trim()
        ));
    }
    std::fs::remove_file(&path).map_err(|e| e.to_string())?;
    Ok(p)
}

/// Stops the rollback timer of a change undone by hand.
pub fn disarm(sys: &Sys, id: &str) {
    let timer = format!("{}.timer", timer_unit(id));
    let _ = run(sys, "systemctl", &["stop", &timer]);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ids_are_unit_safe() {
        for _ in 0..50 {
            let id = new_id().unwrap();
            assert!(valid_id(&id), "{id}");
        }
        for bad in ["", "abc", "../../etc/pw", "ABCDEFGHIJKL", "abcdefghijk1"] {
            assert!(!valid_id(bad), "{bad}");
        }
    }

    #[test]
    fn files_go_back_as_they_were() {
        let d = std::env::temp_dir().join(format!("haseen-change-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        let sys = Sys {
            root: d.join("root"),
            bin: d.join("bin"),
            state_dir: d.join("state"),
            exe: d.join("exe"),
        };
        std::fs::create_dir_all(sys.path("/etc/x")).unwrap();
        std::fs::write(sys.path("/etc/x/a.conf"), b"old\n").unwrap();
        let a = backup(&sys, "/etc/x/a.conf").unwrap();
        let b = backup(&sys, "/etc/x/b.conf").unwrap();
        assert_eq!(b.before, None);
        std::fs::write(sys.path("/etc/x/a.conf"), b"new\n").unwrap();
        std::fs::write(sys.path("/etc/x/b.conf"), b"made\n").unwrap();
        restore_files(&sys, &[a, b]).unwrap();
        assert_eq!(std::fs::read(sys.path("/etc/x/a.conf")).unwrap(), b"old\n");
        assert!(!sys.path("/etc/x/b.conf").exists());
        let _ = std::fs::remove_dir_all(&d);
    }
}
