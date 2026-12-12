//! haseen-console-helper — the console's root half (plan 275).
//!
//! Run by haseen-console-helper.service, which systemd starts on the first
//! connection to haseen-console-helper.socket and hands that socket over.
//! `--socket PATH` binds one itself instead (tests).

use console::helper::Helper;
use console::sys;
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::UnixListener;
use std::path::PathBuf;
use std::process::ExitCode;

const USAGE: &str = "usage: haseen-console-helper [--allow-user NAME]... [--allow-uid UID]... \
[--claimer-uid UID]... [--state-dir DIR] [--config-dir DIR] [--socket PATH] | --version";

fn main() -> ExitCode {
    let mut allowed = Vec::new();
    let mut claimers = vec![0];
    let mut state_dir = PathBuf::from("/var/lib/haseen-console");
    let mut config_dir = PathBuf::from("/etc/haseen/console");
    let mut socket: Option<PathBuf> = None;
    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        let mut value = |name: &str| args.next().ok_or_else(|| format!("{name} needs a value"));
        let step = match arg.as_str() {
            "--version" | "-version" => {
                println!("{}", console::VERSION);
                return ExitCode::SUCCESS;
            }
            "--allow-user" => value("--allow-user").and_then(|n| {
                sys::uid_of(&n)
                    .map(|u| allowed.push(u))
                    .map_err(|e| format!("--allow-user {n}: {e}"))
            }),
            "--allow-uid" => value("--allow-uid").and_then(|u| {
                u.parse()
                    .map(|u| allowed.push(u))
                    .map_err(|_| format!("--allow-uid {u}: not a uid"))
            }),
            // Tests only: the unit never passes it, so root alone may make a
            // claim code on a real machine.
            "--claimer-uid" => value("--claimer-uid").and_then(|u| {
                u.parse()
                    .map(|u| claimers.push(u))
                    .map_err(|_| format!("--claimer-uid {u}: not a uid"))
            }),
            "--state-dir" => value("--state-dir").map(|v| state_dir = v.into()),
            "--config-dir" => value("--config-dir").map(|v| config_dir = v.into()),
            "--socket" => value("--socket").map(|v| socket = Some(v.into())),
            _ => Err(USAGE.to_string()),
        };
        if let Err(e) = step {
            eprintln!("haseen-console-helper: {e}");
            return ExitCode::from(2);
        }
    }
    let listener = match socket {
        Some(path) => {
            let _ = std::fs::remove_file(&path);
            match UnixListener::bind(&path) {
                Ok(l) => {
                    let _ = std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o660));
                    l
                }
                Err(e) => {
                    eprintln!("haseen-console-helper: bind {}: {e}", path.display());
                    return ExitCode::FAILURE;
                }
            }
        }
        None => match sys::systemd_unix_listener() {
            Some(l) => l,
            None => {
                eprintln!("haseen-console-helper: no socket from systemd and no --socket");
                return ExitCode::from(2);
            }
        },
    };
    if let Err(e) = std::fs::create_dir_all(&state_dir) {
        eprintln!("haseen-console-helper: {}: {e}", state_dir.display());
        return ExitCode::FAILURE;
    }
    let mut helper = Helper::new(allowed, state_dir, config_dir);
    helper.claimer_uids = claimers;
    let helper = std::sync::Arc::new(helper);
    match helper.serve(&listener) {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("haseen-console-helper: {e}");
            ExitCode::FAILURE
        }
    }
}
