//! haseen-console-helper: the root half (plan 275).
//!
//! It serves one request per connection, one connection at a time, so two
//! changes can never interleave. Before it reads a byte it asks the kernel who
//! connected (SO_PEERCRED): only root and the console's own user may ask
//! anything. The socket itself is 0660 root:haseen-console (systemd's
//! haseen-console-helper.socket), so this check is the second fence, not the
//! only one.

use serde_json::{json, Value};
use std::io::{self, Read, Write};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::PathBuf;
use std::time::{Duration, Instant};

use crate::audit::Audit;
use crate::proto::{self, ProtoError, Verb, MAX_REQUEST};
use crate::sys::{self, Peer};

/// How long a client may take, in all, to send its request; and to take
/// the answer.
pub const IO_TIMEOUT: Duration = Duration::from_secs(5);

pub struct Helper {
    /// Users that may ask, besides root.
    pub allowed_uids: Vec<u32>,
    /// `/var/lib/haseen-console`: the audit log (and later backups).
    pub state_dir: PathBuf,
    /// `/etc/haseen/console`: the claimed owner (`owner.toml`), read only.
    pub config_dir: PathBuf,
    audit: Audit,
}

impl Helper {
    pub fn new(allowed_uids: Vec<u32>, state_dir: PathBuf, config_dir: PathBuf) -> Helper {
        let audit = Audit::new(&state_dir);
        Helper {
            allowed_uids,
            state_dir,
            config_dir,
            audit,
        }
    }

    /// Serves until the listener fails.
    pub fn serve(&self, listener: &UnixListener) -> io::Result<()> {
        loop {
            let (stream, _) = match listener.accept() {
                Ok(s) => s,
                Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
                Err(e) => return Err(e),
            };
            if let Err(e) = self.handle(stream) {
                eprintln!("haseen-console-helper: {e}");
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
            Ok(verb) => {
                let result = self.run(&verb);
                if verb.changes_state() {
                    let err = result.as_ref().err().map(String::as_str);
                    self.note(self.audit.change(Some(peer), verb.name(), err));
                } else if let Err(e) = &result {
                    self.note(self.audit.refusal(Some(peer), verb.name(), e));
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
        match verb {
            Verb::Status => Ok(json!({
                "version": crate::VERSION,
                "hostname": sys::hostname(),
                "claimed": self.config_dir.join("owner.toml").is_file(),
                // The doors arrive later in Phase 0; until then the console
                // listens on loopback only (plan 275).
                "doors": { "tailscale": false, "pangolin": false },
                "verbs": proto::VERBS,
            })),
            Verb::AuditTail { n } => self
                .audit
                .tail(*n as usize)
                .map(|entries| json!({ "entries": entries }))
                .map_err(|e| format!("cannot read the audit log: {e}")),
        }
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
