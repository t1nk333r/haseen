//! haseen-console-helper: the root half (plan 275).
//!
//! It serves one request per connection. Each connection is read on its own
//! thread, under one deadline for the whole request, so a slow or silent
//! client delays nobody else (plan 275's review); at most `MAX_PENDING` are
//! read at once, and more are refused. The verbs themselves run one at a
//! time, so two changes can never interleave. Before it reads a byte it asks
//! the kernel who connected (SO_PEERCRED): only root and the console's own
//! user may ask anything. The socket itself is 0660 root:haseen-console (systemd's
//! haseen-console-helper.socket), so this check is the second fence, not the
//! only one.

use serde_json::{json, Value};
use std::io::{self, Read, Write};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use crate::audit::Audit;
use crate::change::{self, Sys};
use crate::owner::Store;
use crate::proto::{self, Door, Event, ProtoError, Verb, MAX_REQUEST};
use crate::sys::{self, Peer};

/// How long a client may take, in all, to send its request; and to take
/// the answer once it is ready.
pub const IO_TIMEOUT: Duration = Duration::from_secs(5);
/// Connections read at once. Only root and the console's user can connect,
/// so this bounds threads, not strangers.
pub const MAX_PENDING: usize = 16;

pub struct Helper {
    /// Users that may ask, besides root.
    pub allowed_uids: Vec<u32>,
    /// Users that may make a claim code: root, and in tests the test's own
    /// user (`--claimer-uid`, which only the unit's ExecStart could give).
    pub claimer_uids: Vec<u32>,
    /// `/var/lib/haseen-console`: the audit log (and later backups).
    pub state_dir: PathBuf,
    /// `/etc/haseen/console`: the claimed owner and their passkeys
    /// (`owner.json`), written only by the claim and passkey verbs.
    pub config_dir: PathBuf,
    audit: Audit,
    store: Store,
    /// Where system files and tools are; tests point it at a fixture tree.
    pub sys: Sys,
    /// The SHA-256 newt must have, in place of this build's pin: tests only
    /// (`--newt-pin`, which only the unit's ExecStart could give).
    pub newt_pin: Option<String>,
    /// Held while a verb runs: verbs never interleave.
    running: Mutex<()>,
    pending: AtomicUsize,
}

/// Gives a pending slot back however the connection's thread ends.
struct Slot<'a>(&'a AtomicUsize);
impl Drop for Slot<'_> {
    fn drop(&mut self) {
        self.0.fetch_sub(1, Ordering::SeqCst);
    }
}

impl Helper {
    pub fn new(allowed_uids: Vec<u32>, state_dir: PathBuf, config_dir: PathBuf) -> Helper {
        let audit = Audit::new(&state_dir);
        let store = Store::new(config_dir.clone(), state_dir.clone());
        let sys = Sys {
            root: PathBuf::new(),
            bin: PathBuf::from("/usr/bin"),
            state_dir: state_dir.clone(),
            exe: std::env::current_exe().unwrap_or_else(|_| PathBuf::from("haseen-console-helper")),
        };
        Helper {
            sys,
            allowed_uids,
            claimer_uids: vec![0],
            newt_pin: None,
            state_dir,
            config_dir,
            audit,
            store,
            running: Mutex::new(()),
            pending: AtomicUsize::new(0),
        }
    }

    /// The rollback timer's run (`--undo ID`): the change undone, recorded.
    pub fn undo(&self, id: &str) -> Result<(), String> {
        let r = change::undo(&self.sys, id);
        let summary = r
            .as_ref()
            .ok()
            .map(|p| format!("rolled back, not confirmed in time: {}", p.summary));
        let err = r.as_ref().err().map(String::as_str);
        self.note(
            self.audit
                .change_with(None, "change.rollback", err, summary.as_deref()),
        );
        r.map(|_| ())
    }

    /// At boot (`--recover`): whatever a reboot left waiting is undone and
    /// recorded.
    pub fn recover(&self) -> bool {
        let mut ok = true;
        for r in change::recover(&self.sys) {
            let summary = r.as_ref().ok().map(|p| {
                format!(
                    "rolled back at boot, not confirmed before the restart: {}",
                    p.summary
                )
            });
            let err = r.as_ref().err().map(String::as_str);
            ok &= r.is_ok();
            self.note(
                self.audit
                    .change_with(None, "change.rollback", err, summary.as_deref()),
            );
        }
        ok
    }

    /// Serves until the listener fails.
    pub fn serve(self: &Arc<Self>, listener: &UnixListener) -> io::Result<()> {
        loop {
            let (mut stream, _) = match listener.accept() {
                Ok(s) => s,
                Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
                Err(e) => return Err(e),
            };
            if self.pending.fetch_add(1, Ordering::SeqCst) >= MAX_PENDING {
                self.pending.fetch_sub(1, Ordering::SeqCst);
                let peer = sys::peer_cred(&stream).ok();
                let why = "too many requests at once";
                self.note(self.audit.refusal(peer, "-", why));
                let _ = stream.set_write_timeout(Some(Duration::from_millis(100)));
                let _ = stream.write_all(proto::error_line(why).as_bytes());
                continue;
            }
            let me = Arc::clone(self);
            let spawned = std::thread::Builder::new()
                .name("request".into())
                .spawn(move || {
                    let _slot = Slot(&me.pending);
                    if let Err(e) = me.handle(stream) {
                        eprintln!("haseen-console-helper: {e}");
                    }
                });
            if let Err(e) = spawned {
                // The closure, and with it the slot's release, never ran.
                self.pending.fetch_sub(1, Ordering::SeqCst);
                eprintln!("haseen-console-helper: no thread for a request: {e}");
            }
        }
    }

    pub fn allowed(&self, peer: &Peer) -> bool {
        peer.uid == 0 || self.allowed_uids.contains(&peer.uid)
    }

    /// Answers one connection.
    pub fn handle(&self, mut stream: UnixStream) -> io::Result<()> {
        stream.set_write_timeout(Some(IO_TIMEOUT))?;
        let peer = sys::peer_cred(&stream)?;
        if !self.allowed(&peer) {
            let why = "this user may not use the helper";
            self.note(self.audit.refusal(Some(peer), "-", why));
            return stream.write_all(proto::error_line(why).as_bytes());
        }
        let line = match read_line(&mut stream, Instant::now() + IO_TIMEOUT) {
            Ok(l) => l,
            Err(e) => {
                let why = match e.kind() {
                    io::ErrorKind::InvalidData => ProtoError::TooLong.message(),
                    io::ErrorKind::WouldBlock | io::ErrorKind::TimedOut => {
                        format!("request not sent within {} s", IO_TIMEOUT.as_secs())
                    }
                    _ => return Err(e),
                };
                self.note(self.audit.refusal(Some(peer), "-", &why));
                return stream.write_all(proto::error_line(&why).as_bytes());
            }
        };
        // A connection closed without a byte asked nothing: a probe that
        // the socket is there, not a request to refuse or record.
        if line.is_empty() {
            return Ok(());
        }
        let reply = match proto::parse_request(&line) {
            Err(err) => {
                let why = err.message();
                self.note(self.audit.refusal(Some(peer), &err.audit_verb(), &why));
                proto::error_line(&why)
            }
            Ok(verb) if verb.root_only() && !self.claimer_uids.contains(&peer.uid) => {
                let why = "only root may make a claim code: sudo haseen console claim";
                self.note(self.audit.refusal(Some(peer), verb.name(), why));
                proto::error_line(why)
            }
            Ok(verb) => {
                let result = {
                    let _one = self.running.lock().unwrap_or_else(|e| e.into_inner());
                    self.run(&verb)
                };
                let err = result.as_ref().err().map(String::as_str);
                match &verb {
                    // A failed sign-in is an attempt, not a change: it is
                    // capped like any refusal so it cannot bury the log.
                    Verb::EventRecord {
                        event: Event::LoginFailed,
                        door,
                    } => {
                        let why = format!("passkey did not verify ({})", door.as_str());
                        self.note(self.audit.refusal(Some(peer), verb.name(), &why));
                    }
                    Verb::EventRecord { door, .. } => {
                        self.note(self.audit.change_with(
                            Some(peer),
                            verb.name(),
                            err,
                            Some(door.as_str()),
                        ));
                    }
                    Verb::ClaimBegin { .. } | Verb::OwnerEnroll { .. } | Verb::ClaimDoor { .. } => {
                        let detail = result.as_ref().ok().and_then(|v| v["mode"].as_str());
                        self.note(self.audit.change_with(Some(peer), verb.name(), err, detail));
                    }
                    // A change records what it did; one that changed nothing
                    // records nothing.
                    Verb::SshSet(_)
                    | Verb::ChangeConfirm { .. }
                    | Verb::ChangeRevert { .. }
                    | Verb::SambaShareSet(_)
                    | Verb::SambaShareRemove { .. }
                    | Verb::SambaUserAdd { .. }
                    | Verb::SambaUserRemove { .. }
                    | Verb::SambaUserSet { .. }
                    | Verb::SambaService { .. }
                    | Verb::EnvChange(_)
                    | Verb::CpaSet { .. }
                    | Verb::CpaRepair { .. }
                    | Verb::DoorDrivetekConnectOpen(_)
                    | Verb::DoorDrivetekConnectClose { .. }
                    | Verb::DoorNewtUpdate => {
                        let detail = result.as_ref().ok().and_then(|v| v["summary"].as_str());
                        let nothing = result.as_ref().is_ok_and(|v| v["changed"] == false);
                        if !nothing {
                            self.note(self.audit.change_with(Some(peer), verb.name(), err, detail));
                        }
                    }
                    v if v.changes_state() => {
                        self.note(self.audit.change(Some(peer), verb.name(), err));
                    }
                    _ => {
                        if let Some(e) = err {
                            self.note(self.audit.refusal(Some(peer), verb.name(), e));
                        }
                    }
                }
                match result {
                    Ok(v) => proto::ok_line(v),
                    Err(e) => proto::error_line(&e),
                }
            }
        };
        stream.write_all(reply.as_bytes())
    }

    fn note(&self, r: io::Result<()>) {
        if let Err(e) = r {
            eprintln!(
                "haseen-console-helper: audit log {}: {e}",
                self.audit.path().display()
            );
        }
    }

    /// Does what a checked verb asks.
    pub fn run(&self, verb: &Verb) -> Result<Value, String> {
        let now = sys::unix_now();
        match verb {
            Verb::Status => Ok(json!({
                "version": crate::VERSION,
                "hostname": sys::hostname(),
                "claimed": self.store.owner_path().is_file(),
                // The doors arrive later in Phase 0; until then the console
                // listens on loopback only (plan 275).
                "doors": { "tailscale": false, "drivetek_connect": false },
                "verbs": proto::VERBS,
                "pending": change::pending(&self.sys).map(|p| json!({
                    "id": p.id,
                    "summary": p.summary,
                    "expires": p.expires,
                })),
            })),
            Verb::AuditTail { n } => self
                .audit
                .tail(*n as usize)
                .map(|entries| json!({ "entries": entries }))
                .map_err(|e| format!("cannot read the audit log: {e}")),
            Verb::ClaimBegin { reset, door } => {
                let (code, mode, expires) = self.store.begin(*reset, *door, now)?;
                Ok(
                    json!({ "code": code, "mode": mode.as_str(), "expires": expires, "door": door.as_str() }),
                )
            }
            Verb::ClaimCheck { code, door } => self
                .store
                .check(code, *door, now)
                .map(|mode| json!({ "mode": mode.as_str() })),
            Verb::OwnerRead => self.store.view(),
            Verb::OwnerEnroll {
                code,
                passkey,
                label,
                user_handle,
                door,
            } => self
                .store
                .enroll(code, *door, passkey, label, user_handle.as_deref(), now)
                .map(|mode| json!({ "mode": mode.as_str() })),
            Verb::PasskeyAdd { passkey, label } => {
                self.store.add(passkey, label, now).map(|()| json!({}))
            }
            Verb::PasskeyRemove { id } => self.store.remove(id).map(|()| json!({})),
            Verb::PasskeyUsed { id, counter } => {
                self.store.used(id, *counter, now);
                Ok(json!({}))
            }
            Verb::EventRecord { .. } => Ok(json!({})),
            Verb::SshStatus => Ok(crate::ssh::status(&self.sys)),
            Verb::SshSet(want) => crate::ssh::set(&self.sys, want, now).map(|p| match p {
                Some(p) => json!({
                    "changed": true,
                    "id": p.id,
                    "summary": p.summary,
                    "expires": p.expires,
                }),
                None => json!({ "changed": false }),
            }),
            Verb::SambaStatus => Ok(crate::samba::status(&self.sys)),
            Verb::SambaBrowse { path } => crate::samba::browse(&self.sys, path),
            Verb::SambaShareSet(sh) => crate::samba::share_set(&self.sys, sh),
            Verb::SambaShareRemove { name } => crate::samba::share_remove(&self.sys, name),
            Verb::SambaUserAdd { user, password } => {
                crate::samba::user_add(&self.sys, user, password)
            }
            Verb::SambaUserRemove { user } => crate::samba::user_remove(&self.sys, user),
            Verb::SambaUserSet { user, enabled } => {
                crate::samba::user_enable(&self.sys, user, *enabled)
            }
            Verb::SambaService { running, at_boot } => {
                crate::samba::service(&self.sys, *running, *at_boot)
            }
            Verb::EnvStatus => Ok(crate::env::status(&self.sys)),
            Verb::EnvChange(c) => crate::env::apply(&self.sys, c),
            Verb::CpaStatus => Ok(crate::cpa::status(&self.sys)),
            Verb::CpaSet { base_url, key } => crate::cpa::set(&self.sys, base_url, key.as_deref()),
            Verb::CpaRepair {
                harness,
                on,
                telemetry_off,
            } => crate::cpa::repair(&self.sys, harness, *on, *telemetry_off),
            Verb::CpaTest => crate::cpa::test(&self.sys),
            Verb::DoorStatus => Ok(crate::drivetek_connect::status(
                &self.sys,
                &self.config_dir,
                &self.newt_pin(),
            )),
            Verb::DoorDrivetekConnectOpen(o) => {
                let pin = self.newt_pin()?;
                let mut r = crate::drivetek_connect::open(&self.sys, &self.config_dir, o, &pin)?;
                // The new address needs a passkey of its own, and the web
                // half restarts and signs everyone out: the code to add one
                // comes with the answer (plan 289).
                // A reset code waiting is kept: it is root's, made at the
                // machine (review finding 3).
                if self.store.owner_path().is_file() && !self.store.reset_waiting(now) {
                    if let Ok((code, _, expires)) =
                        self.store.begin(false, Door::DrivetekConnect, now)
                    {
                        r["code"] = code.into();
                        r["mode"] = "add".into();
                        r["expires"] = expires.into();
                    }
                }
                Ok(r)
            }
            Verb::DoorNewtFetch => {
                crate::drivetek_connect::fetch_start(&self.sys, &self.newt_pin()?)
            }
            Verb::DoorNewtUpdate => {
                crate::drivetek_connect::newt_update(&self.sys, &self.config_dir, &self.newt_pin()?)
            }
            Verb::DoorDrivetekConnectClose { resource_removed } => {
                crate::drivetek_connect::close(&self.sys, &self.config_dir, *resource_removed)
            }
            Verb::ClaimDoor { door } => {
                // Only a door that is open (review finding 7).
                let dropin = format!(
                    "{}/door-{}.conf",
                    crate::drivetek_connect::DROPIN_DIR,
                    door.as_str()
                );
                if !self.sys.path(&dropin).exists() {
                    return Err(format!("the {} door is not open", door.as_str()));
                }
                if !self.store.owner_path().is_file() {
                    return Err("this machine has no owner yet: sudo haseen console claim".into());
                }
                if self.store.reset_waiting(now) {
                    return Err("a reset code made at this machine is waiting: use it first, or let it expire".into());
                }
                let (code, mode, expires) = self.store.begin(false, *door, now)?;
                Ok(
                    json!({ "code": code, "mode": mode.as_str(), "expires": expires, "door": door.as_str() }),
                )
            }
            Verb::ChangeConfirm { id } => change::confirm(&self.sys, id, now)
                .map(|p| json!({ "summary": format!("kept: {}", p.summary) })),
            Verb::ChangeRevert { id } => {
                // The change first, then its timer; never the timer's own
                // run (re-check, finding 2). An id that is not one stops
                // nothing (review finding 5).
                change::revert(&self.sys, id)
                    .map(|p| json!({ "summary": format!("undone: {}", p.summary) }))
            }
        }
    }
}

impl Helper {
    /// This build's newt pin, or a test's SHA-256 in its place.
    fn newt_pin(&self) -> Result<crate::drivetek_connect::Pin, String> {
        let mut pin = crate::drivetek_connect::pin()?;
        if let Some(sha) = &self.newt_pin {
            pin.sha256 = sha.clone();
        }
        Ok(pin)
    }
}

/// Reads up to the first newline, all of it before `deadline`: a client
/// that trickles bytes cannot hold the one-at-a-time helper past it (plan
/// 275's review). More than MAX_REQUEST bytes without a newline is
/// InvalidData, the deadline passing is TimedOut, and the connection closing
/// first ends the line where it stopped.
fn read_line(stream: &mut UnixStream, deadline: Instant) -> io::Result<Vec<u8>> {
    let mut line = Vec::new();
    let mut buf = [0u8; 4096];
    loop {
        let left = deadline.saturating_duration_since(Instant::now());
        if left.is_zero() {
            return Err(io::Error::new(io::ErrorKind::TimedOut, "deadline passed"));
        }
        stream.set_read_timeout(Some(left))?;
        let n = match stream.read(&mut buf) {
            Ok(n) => n,
            Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
            Err(e) => return Err(e),
        };
        if n == 0 {
            return Ok(line);
        }
        if let Some(end) = buf[..n].iter().position(|&b| b == b'\n') {
            line.extend_from_slice(&buf[..end]);
            return if line.len() >= MAX_REQUEST {
                Err(io::Error::new(
                    io::ErrorKind::InvalidData,
                    "request too long",
                ))
            } else {
                Ok(line)
            };
        }
        line.extend_from_slice(&buf[..n]);
        if line.len() >= MAX_REQUEST {
            return Err(io::Error::new(
                io::ErrorKind::InvalidData,
                "request too long",
            ));
        }
    }
}
