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
//! file's earlier bytes and mode, or that it did not exist, and the units'
//! earlier states. One change may wait at a time.
//!
//! A transient timer does not outlive a reboot: `--recover`, run at boot by
//! haseen-console-recover.service before sshd starts, undoes any change still
//! waiting (plan 276 review, finding 3).
//!
//! Keep and the timer never both act on a record: whichever comes first
//! renames it to a name of its own, and the other finds it gone (finding 4).

use crate::b64;
use crate::owner::{random_bytes, write_atomic};
use serde::{Deserialize, Serialize};
use std::io::{self, Write};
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

    fn record(&self, id: &str) -> PathBuf {
        self.pending_dir().join(format!("{id}.json"))
    }
}

/// What a command printed, and whether it succeeded.
#[derive(Debug)]
pub struct Output {
    pub ok: bool,
    /// The exit code; None when a signal ended it.
    pub code: Option<i32>,
    pub stdout: String,
    pub stderr: String,
}

/// Runs one program with arguments, never a shell: a clean environment, no
/// input, and a time limit.
pub fn run(sys: &Sys, tool: &str, args: &[&str]) -> io::Result<Output> {
    run_with_input(sys, tool, args, None)
}

/// The same, with `input` on the program's standard input.
pub fn run_with_input(
    sys: &Sys,
    tool: &str,
    args: &[&str],
    input: Option<&[u8]>,
) -> io::Result<Output> {
    let mut child = Command::new(sys.tool(tool))
        .args(args)
        .env_clear()
        .env("PATH", "/usr/bin:/bin")
        .env("LC_ALL", "C")
        .stdin(if input.is_some() {
            Stdio::piped()
        } else {
            Stdio::null()
        })
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()?;
    if let (Some(bytes), Some(mut stdin)) = (input, child.stdin.take()) {
        // A program that stops reading early is its own business.
        let _ = stdin.write_all(bytes);
    }
    let deadline = std::time::Instant::now() + Duration::from_secs(30);
    loop {
        if let Some(status) = child.try_wait()? {
            let out = child.wait_with_output()?;
            return Ok(Output {
                ok: status.success(),
                code: status.code(),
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
    /// Its earlier mode.
    #[serde(default)]
    pub mode: Option<u32>,
}

/// A unit as it was before the change.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct UnitState {
    pub unit: String,
    pub enabled: bool,
    pub active: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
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

/// The change waiting for its confirmation, if one is. A record that
/// cannot be read is still a change waiting, so nothing new starts over it;
/// Undo removes it (review finding 9).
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
    let id = entry
        .file_name()
        .to_str()?
        .trim_end_matches(".json")
        .to_string();
    let read = std::fs::read(entry.path())
        .ok()
        .and_then(|b| serde_json::from_slice::<Pending>(&b).ok());
    Some(read.unwrap_or(Pending {
        summary: "a change whose record cannot be read (Undo removes it)".into(),
        id,
        expires: 0,
        files: Vec::new(),
        units: Vec::new(),
        reload: Vec::new(),
    }))
}

/// A change id: 12 lowercase letters and digits, safe in a unit name.
pub fn new_id() -> io::Result<String> {
    const A: &[u8; 32] = b"abcdefghijklmnopqrstuvwxyz234567";
    Ok(random_bytes::<12>()?
        .iter()
        .map(|b| A[(b & 31) as usize] as char)
        .collect())
}

pub fn valid_id(id: &str) -> bool {
    id.len() == 12
        && id
            .bytes()
            .all(|b| b.is_ascii_lowercase() || (b'2'..=b'7').contains(&b))
}

fn timer_unit(id: &str) -> String {
    format!("haseen-console-undo-{id}")
}

/// Records a file's present bytes and mode before it is changed.
pub fn backup(sys: &Sys, abs: &str) -> io::Result<Backup> {
    use std::os::unix::fs::PermissionsExt;
    let p = sys.path(abs);
    let (before, mode) = match std::fs::read(&p) {
        Ok(b) => (
            Some(b64::encode(&b)),
            std::fs::metadata(&p)
                .ok()
                .map(|m| m.permissions().mode() & 0o7777),
        ),
        Err(e) if e.kind() == io::ErrorKind::NotFound => (None, None),
        Err(e) => return Err(e),
    };
    Ok(Backup {
        path: abs.to_string(),
        before,
        mode,
    })
}

/// Puts each file back as the backup says: its bytes and mode, or gone.
pub fn restore_files(sys: &Sys, files: &[Backup]) -> Result<(), String> {
    for f in files {
        let p = sys.path(&f.path);
        match &f.before {
            Some(b) => {
                let bytes = b64::decode(b).ok_or("a backup is damaged")?;
                write_atomic(&p, &bytes).map_err(|e| format!("{}: {e}", f.path))?;
                set_mode(&p, f.mode.unwrap_or(0o644)).map_err(|e| format!("{}: {e}", f.path))?;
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
    let path = sys.record(&p.id);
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
        // A timer that fired is unloaded, not kept until the next boot.
        "--timer-property=RemainAfterElapse=no",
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

/// Takes a record for whoever acts on it, by renaming it: Keep and the
/// timer cannot both have it. None when it is gone already.
fn claim(sys: &Sys, id: &str, by: &str) -> Option<PathBuf> {
    let to = sys.pending_dir().join(format!(".{id}.{by}"));
    std::fs::rename(sys.record(id), &to).ok().map(|()| to)
}

/// Undoes a claimed record: files back, units back, reloads.
fn undo_record(sys: &Sys, path: &Path) -> Result<Pending, String> {
    let p: Pending = match std::fs::read(path)
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
    {
        Some(p) => p,
        None => {
            let _ = std::fs::remove_file(path);
            return Err("the change record could not be read; it is removed".into());
        }
    };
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
    let _ = std::fs::remove_file(path);
    if errors.is_empty() {
        Ok(p)
    } else {
        Err(errors.join("; "))
    }
}

/// Undoes a change, now: the timer's run, or Undo on the page.
pub fn undo(sys: &Sys, id: &str) -> Result<Pending, String> {
    if !valid_id(id) {
        return Err("not a change id".into());
    }
    let path = claim(sys, id, "undoing").ok_or("no such change waiting (it was kept or undone)")?;
    undo_record(sys, &path)
}

/// Keeps a change: the rollback timer and anything it started are stopped,
/// and the record dropped. Refused once the two minutes are over: the
/// rollback has fired or is firing (review finding 3).
pub fn confirm(sys: &Sys, id: &str, now: u64) -> Result<Pending, String> {
    if !valid_id(id) {
        return Err("not a change id".into());
    }
    if let Some(p) = pending(sys).filter(|p| p.id == id) {
        if now >= p.expires {
            return Err("too late: the change is being undone".into());
        }
    }
    let path =
        claim(sys, id, "keeping").ok_or("no such change waiting (it may have been undone)")?;
    let p: Option<Pending> = std::fs::read(&path)
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok());
    disarm(sys, id);
    let _ = std::fs::remove_file(&path);
    p.ok_or_else(|| "the change record could not be read; it is removed".into())
}

/// Stops a change's timer and the run it may have started. A unit that is
/// not loaded (after a reboot, or already done) is the state wanted.
pub fn disarm(sys: &Sys, id: &str) {
    if !valid_id(id) {
        return;
    }
    let unit = timer_unit(id);
    let _ = run(
        sys,
        "systemctl",
        &["stop", &format!("{unit}.timer"), &format!("{unit}.service")],
    );
}

/// At boot (`--recover`): every change still waiting, or caught half
/// undone, is undone, before sshd starts. Returns what was undone.
pub fn recover(sys: &Sys) -> Vec<Result<Pending, String>> {
    let Ok(entries) = std::fs::read_dir(sys.pending_dir()) else {
        return Vec::new();
    };
    let mut out = Vec::new();
    for e in entries.filter_map(Result::ok) {
        let name = e.file_name().to_string_lossy().into_owned();
        let path = if let Some(id) = name
            .strip_suffix(".json")
            .filter(|_| !name.starts_with('.'))
        {
            match claim(sys, id, "undoing") {
                Some(p) => p,
                None => continue,
            }
        } else if name.ends_with(".undoing") {
            e.path()
        } else if name.ends_with(".keeping") {
            // Keep had it when the machine stopped: kept.
            let _ = std::fs::remove_file(e.path());
            continue;
        } else {
            continue;
        };
        out.push(undo_record(sys, &path));
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sys(name: &str) -> (Sys, PathBuf) {
        let d = std::env::temp_dir().join(format!("haseen-change-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        (
            Sys {
                root: d.join("root"),
                bin: d.join("bin"),
                state_dir: d.join("state"),
                exe: d.join("exe"),
            },
            d,
        )
    }

    #[test]
    fn ids_are_unit_safe() {
        for _ in 0..50 {
            let id = new_id().unwrap();
            assert!(valid_id(&id), "{id}");
        }
        for bad in [
            "",
            "abc",
            "../../etc/pw",
            "ABCDEFGHIJKL",
            "abcdefghijk1",
            "*",
            "abcdefghijk*",
        ] {
            assert!(!valid_id(bad), "{bad}");
        }
    }

    #[test]
    fn files_go_back_as_they_were() {
        let (sys, d) = sys("files");
        std::fs::create_dir_all(sys.path("/etc/x")).unwrap();
        std::fs::write(sys.path("/etc/x/a.conf"), b"old\n").unwrap();
        set_mode(&sys.path("/etc/x/a.conf"), 0o640).unwrap();
        let a = backup(&sys, "/etc/x/a.conf").unwrap();
        let b = backup(&sys, "/etc/x/b.conf").unwrap();
        assert_eq!(b.before, None);
        std::fs::write(sys.path("/etc/x/a.conf"), b"new\n").unwrap();
        std::fs::write(sys.path("/etc/x/b.conf"), b"made\n").unwrap();
        restore_files(&sys, &[a, b]).unwrap();
        assert_eq!(std::fs::read(sys.path("/etc/x/a.conf")).unwrap(), b"old\n");
        use std::os::unix::fs::PermissionsExt;
        let mode = std::fs::metadata(sys.path("/etc/x/a.conf"))
            .unwrap()
            .permissions()
            .mode()
            & 0o777;
        assert_eq!(mode, 0o640, "its mode too");
        assert!(!sys.path("/etc/x/b.conf").exists());
        let _ = std::fs::remove_dir_all(&d);
    }

    fn record(sys: &Sys, id: &str, expires: u64) {
        let p = Pending {
            id: id.into(),
            summary: "s".into(),
            expires,
            files: Vec::new(),
            units: Vec::new(),
            reload: Vec::new(),
        };
        write_atomic(&sys.record(id), &serde_json::to_vec(&p).unwrap()).unwrap();
    }

    #[test]
    fn keep_and_undo_never_both_have_a_record() {
        let (sys, d) = sys("claim");
        let id = new_id().unwrap();
        record(&sys, &id, 1000);
        assert!(undo(&sys, &id).is_ok());
        assert!(confirm(&sys, &id, 10).is_err(), "undone already");
        record(&sys, &id, 1000);
        assert!(confirm(&sys, &id, 10).is_ok());
        assert!(undo(&sys, &id).is_err(), "kept already");
        record(&sys, &id, 1000);
        assert!(confirm(&sys, &id, 1000).unwrap_err().contains("too late"));
        assert!(undo(&sys, "*").is_err());
        let _ = std::fs::remove_dir_all(&d);
    }

    #[test]
    fn an_unreadable_record_still_waits_and_undo_removes_it() {
        let (sys, d) = sys("damaged");
        std::fs::create_dir_all(sys.pending_dir()).unwrap();
        let id = new_id().unwrap();
        std::fs::write(sys.record(&id), b"{not json").unwrap();
        let p = pending(&sys).unwrap();
        assert_eq!(p.id, id);
        assert!(p.summary.contains("cannot be read"));
        assert!(undo(&sys, &id).unwrap_err().contains("removed"));
        assert!(pending(&sys).is_none());
        let _ = std::fs::remove_dir_all(&d);
    }

    #[test]
    fn recover_undoes_what_a_reboot_left() {
        let (sys, d) = sys("recover");
        std::fs::create_dir_all(sys.path("/etc")).unwrap();
        std::fs::write(sys.path("/etc/a.conf"), b"new\n").unwrap();
        let id = new_id().unwrap();
        let p = Pending {
            id: id.clone(),
            summary: "s".into(),
            expires: 5,
            files: vec![Backup {
                path: "/etc/a.conf".into(),
                before: Some(b64::encode(b"old\n")),
                mode: Some(0o644),
            }],
            units: Vec::new(),
            reload: Vec::new(),
        };
        write_atomic(&sys.record(&id), &serde_json::to_vec(&p).unwrap()).unwrap();
        // One kept just as the machine stopped stays kept.
        std::fs::write(sys.pending_dir().join(".abcdefghijkl.keeping"), b"{}").unwrap();
        let done = recover(&sys);
        assert_eq!(done.len(), 1);
        assert!(done[0].is_ok());
        assert_eq!(std::fs::read(sys.path("/etc/a.conf")).unwrap(), b"old\n");
        assert_eq!(std::fs::read_dir(sys.pending_dir()).unwrap().count(), 0);
        let _ = std::fs::remove_dir_all(&d);
    }
}
