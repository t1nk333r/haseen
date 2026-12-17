//! The helper's wire protocol: one JSON request line in, one JSON response
//! line out, then the connection closes (plan 275).
//!
//! The helper runs as root, so this module is its whole attack surface. A
//! request names one verb from a fixed table and gives typed arguments; there
//! is no generic "run" verb, nothing is ever passed to a shell, and anything
//! the table does not name is refused before it reaches any code that acts.

use crate::drivetek_connect;
use crate::env;
use crate::owner::NewPasskey;
use crate::samba;
use crate::ssh;
use serde::Deserialize;
use serde_json::{Map, Value};

/// The longest request line the helper reads, newline included. Phase 0's
/// verbs take a few bytes; later ones (a share, an environment file) stay far
/// below this.
pub const MAX_REQUEST: usize = 64 * 1024;

/// The most audit entries `audit.tail` returns.
pub const MAX_TAIL: u64 = 200;

/// Every verb the helper knows, in the order `status` lists them.
pub const VERBS: &[&str] = &[
    "status",
    "audit.tail",
    "claim.begin",
    "claim.check",
    "owner.read",
    "owner.enroll",
    "passkey.add",
    "passkey.remove",
    "passkey.used",
    "event.record",
    "ssh.status",
    "ssh.set",
    "change.confirm",
    "change.revert",
    "samba.status",
    "samba.browse",
    "samba.share.set",
    "samba.share.remove",
    "samba.user.add",
    "samba.user.remove",
    "samba.user.set",
    "samba.service",
    "env.status",
    "env.set",
    "env.remove",
    "cpa.status",
    "cpa.set",
    "cpa.repair",
    "cpa.test",
    "door.status",
    "door.drivetek-connect.open",
    "door.drivetek-connect.close",
    "claim.door",
    "door.newt.fetch",
    "door.newt.update",
];

/// Sign-in events the web half records. A fixed list: the audit log holds
/// only names the helper knows.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
pub enum Event {
    #[serde(rename = "login")]
    Login,
    #[serde(rename = "login.failed")]
    LoginFailed,
    #[serde(rename = "logout")]
    Logout,
}

/// The ways in: this machine, the tailnet, a Drivetek Connect tunnel.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Deserialize, serde::Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Door {
    #[default]
    Loopback,
    Tailscale,
    /// Spelled `pangolin` until plan 303 renamed the door: a claim code
    /// waiting in claim.json from before the update still reads.
    #[serde(rename = "drivetek-connect", alias = "pangolin")]
    DrivetekConnect,
}

impl Door {
    pub fn as_str(self) -> &'static str {
        match self {
            Door::Loopback => "loopback",
            Door::Tailscale => "tailscale",
            Door::DrivetekConnect => "drivetek-connect",
        }
    }
}

/// A request the helper accepted: the verb and its checked arguments.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Verb {
    /// What the dashboard shows: versions, host name, claimed, doors.
    Status,
    /// The newest `n` audit entries, oldest first.
    AuditTail {
        n: u64,
    },
    /// A new one-time code (root only): `sudo haseen console claim`, for
    /// one door.
    ClaimBegin {
        reset: bool,
        door: Door,
    },
    /// Whether a typed code is the one waiting, for this door.
    ClaimCheck {
        door: Door,
        code: String,
    },
    /// The owner's public record: passkey ids and public keys.
    OwnerRead,
    /// A passkey enrolled with a code: claims, adds or resets.
    OwnerEnroll {
        code: String,
        passkey: NewPasskey,
        label: String,
        user_handle: Option<String>,
        door: Door,
    },
    /// One more passkey for a signed-in owner.
    PasskeyAdd {
        passkey: NewPasskey,
        label: String,
    },
    PasskeyRemove {
        id: String,
    },
    /// A passkey's counter after a sign-in.
    PasskeyUsed {
        id: String,
        counter: u32,
    },
    /// A sign-in event for the audit log.
    EventRecord {
        event: Event,
        door: Door,
    },
    /// SSH's state: the server, its settings, the keys, other ways in.
    SshStatus,
    /// SSH brought to a state, with a rollback armed (plan 276).
    SshSet(ssh::Want),
    /// Keeps the change waiting for its confirmation.
    ChangeConfirm {
        id: String,
    },
    /// Undoes the change waiting for its confirmation, now.
    ChangeRevert {
        id: String,
    },
    /// Samba's state: the server, the console's shares and others, users
    /// (plan 277).
    SambaStatus,
    /// The folders in one folder, for the share form's picker.
    SambaBrowse {
        path: String,
    },
    SambaShareSet(samba::Share),
    SambaShareRemove {
        name: String,
    },
    /// A Samba password for one of this machine's people. The password is
    /// never written to the audit log.
    SambaUserAdd {
        user: String,
        password: String,
    },
    SambaUserRemove {
        user: String,
    },
    SambaUserSet {
        user: String,
        enabled: bool,
    },
    SambaService {
        running: bool,
        at_boot: bool,
    },
    /// Every scope's variables, secrets as fingerprints (plan 278).
    EnvStatus,
    /// A variable set, or with no value removed.
    EnvChange(env::Change),
    /// CPA's address, its key's fingerprint, and each harness (plan 279).
    CpaStatus,
    /// CPA's address, and its key when one is given. The key is never
    /// written to the audit log.
    CpaSet {
        base_url: String,
        key: Option<String>,
    },
    /// A harness's system file written for CPA, or removed.
    CpaRepair {
        harness: String,
        on: bool,
        telemetry_off: bool,
    },
    /// CPA's models, asked with the key.
    CpaTest,
    DoorStatus,
    DoorDrivetekConnectOpen(drivetek_connect::Open),
    DoorDrivetekConnectClose {
        resource_removed: bool,
    },
    /// A code for adding a passkey at a network door, asked by a signed-in
    /// owner with a fresh passkey check (plan 289).
    ClaimDoor {
        door: Door,
    },
    DoorNewtFetch,
    DoorNewtUpdate,
}

impl Verb {
    /// The verb's wire name, or for an event the event's own name, as it is
    /// written to the audit log.
    pub fn name(&self) -> &'static str {
        match self {
            Verb::Status => "status",
            Verb::AuditTail { .. } => "audit.tail",
            Verb::ClaimBegin { .. } => "claim.begin",
            Verb::ClaimCheck { .. } => "claim.check",
            Verb::OwnerRead => "owner.read",
            Verb::OwnerEnroll { .. } => "owner.enroll",
            Verb::PasskeyAdd { .. } => "passkey.add",
            Verb::PasskeyRemove { .. } => "passkey.remove",
            Verb::PasskeyUsed { .. } => "passkey.used",
            Verb::SshStatus => "ssh.status",
            Verb::SshSet(_) => "ssh.set",
            Verb::ChangeConfirm { .. } => "change.confirm",
            Verb::ChangeRevert { .. } => "change.revert",
            Verb::SambaStatus => "samba.status",
            Verb::SambaBrowse { .. } => "samba.browse",
            Verb::SambaShareSet(_) => "samba.share.set",
            Verb::SambaShareRemove { .. } => "samba.share.remove",
            Verb::SambaUserAdd { .. } => "samba.user.add",
            Verb::SambaUserRemove { .. } => "samba.user.remove",
            Verb::SambaUserSet { .. } => "samba.user.set",
            Verb::SambaService { .. } => "samba.service",
            Verb::EnvStatus => "env.status",
            Verb::CpaStatus => "cpa.status",
            Verb::CpaSet { .. } => "cpa.set",
            Verb::CpaRepair { .. } => "cpa.repair",
            Verb::CpaTest => "cpa.test",
            Verb::DoorStatus => "door.status",
            Verb::DoorDrivetekConnectOpen(_) => "door.drivetek-connect.open",
            Verb::DoorDrivetekConnectClose { .. } => "door.drivetek-connect.close",
            Verb::ClaimDoor { .. } => "claim.door",
            Verb::DoorNewtFetch => "door.newt.fetch",
            Verb::DoorNewtUpdate => "door.newt.update",
            Verb::EnvChange(c) => {
                if c.value.is_some() {
                    "env.set"
                } else {
                    "env.remove"
                }
            }
            Verb::EventRecord { event, .. } => match event {
                Event::Login => "session.login",
                Event::LoginFailed => "session.login",
                Event::Logout => "session.logout",
            },
        }
    }

    /// A verb that changes the machine or records who came in. Every one is
    /// written to the audit log; reads are not, or the dashboard's own page
    /// loads would bury the entries that matter. A counter update is a
    /// write but not news: it happens at every sign-in, which is recorded.
    pub fn changes_state(&self) -> bool {
        match self {
            Verb::Status
            | Verb::AuditTail { .. }
            | Verb::ClaimCheck { .. }
            | Verb::OwnerRead
            | Verb::PasskeyUsed { .. }
            | Verb::SshStatus
            | Verb::SambaStatus
            | Verb::SambaBrowse { .. }
            | Verb::EnvStatus
            | Verb::CpaStatus
            | Verb::CpaTest
            | Verb::DoorStatus => false,
            Verb::ClaimBegin { .. }
            | Verb::OwnerEnroll { .. }
            | Verb::PasskeyAdd { .. }
            | Verb::PasskeyRemove { .. }
            | Verb::EventRecord { .. }
            | Verb::SshSet(_)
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
            | Verb::ClaimDoor { .. }
            | Verb::DoorNewtFetch
            | Verb::DoorNewtUpdate => true,
        }
    }

    /// Only root may ask: the code is how a person at the machine proves
    /// they may own it, so no other user (the web half included) can make
    /// one.
    pub fn root_only(&self) -> bool {
        matches!(self, Verb::ClaimBegin { .. })
    }
}

/// Why a request was refused. The text is what the client is told and what
/// the audit log records.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ProtoError {
    TooLong,
    NotUtf8,
    BadJson,
    UnknownVerb(String),
    BadArgs {
        verb: &'static str,
        why: &'static str,
    },
}

impl ProtoError {
    pub fn message(&self) -> String {
        match self {
            ProtoError::TooLong => format!("request longer than {MAX_REQUEST} bytes"),
            ProtoError::NotUtf8 => "request is not UTF-8".into(),
            ProtoError::BadJson => "request is not a JSON object with a verb".into(),
            ProtoError::UnknownVerb(v) => format!("unknown verb {}", printable(v)),
            ProtoError::BadArgs { why, .. } => format!("bad arguments: {why}"),
        }
    }

    /// The verb to record for a refused request: the name the client sent,
    /// cut short and made printable, or "-" when there was none.
    pub fn audit_verb(&self) -> String {
        match self {
            ProtoError::UnknownVerb(v) => printable(v),
            ProtoError::BadArgs { verb, .. } => (*verb).into(),
            _ => "-".into(),
        }
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Raw {
    verb: String,
    #[serde(default)]
    args: Option<Map<String, Value>>,
}

/// Parses one request line (without its newline).
pub fn parse_request(line: &[u8]) -> Result<Verb, ProtoError> {
    if line.len() >= MAX_REQUEST {
        return Err(ProtoError::TooLong);
    }
    let text = std::str::from_utf8(line).map_err(|_| ProtoError::NotUtf8)?;
    let raw: Raw = serde_json::from_str(text).map_err(|_| ProtoError::BadJson)?;
    let args = raw.args.unwrap_or_default();
    match raw.verb.as_str() {
        "status" => {
            no_args("status", &args)?;
            Ok(Verb::Status)
        }
        "audit.tail" => {
            const VERB: &str = "audit.tail";
            only_keys(VERB, &args, &["n"])?;
            let n = match args.get("n") {
                None => 20,
                Some(v) => v.as_u64().ok_or(ProtoError::BadArgs {
                    verb: VERB,
                    why: "n must be a whole number",
                })?,
            };
            if !(1..=MAX_TAIL).contains(&n) {
                return Err(ProtoError::BadArgs {
                    verb: VERB,
                    why: "n must be 1 to 200",
                });
            }
            Ok(Verb::AuditTail { n })
        }
        "claim.begin" => {
            #[derive(Deserialize)]
            #[serde(deny_unknown_fields)]
            struct A {
                #[serde(default)]
                reset: bool,
                #[serde(default)]
                door: Door,
            }
            let a: A = typed("claim.begin", args)?;
            Ok(Verb::ClaimBegin {
                reset: a.reset,
                door: a.door,
            })
        }
        "claim.check" => {
            #[derive(Deserialize)]
            #[serde(deny_unknown_fields)]
            struct A {
                code: String,
                door: Door,
            }
            let a: A = typed("claim.check", args)?;
            Ok(Verb::ClaimCheck {
                code: short("claim.check", a.code, 64)?,
                door: a.door,
            })
        }
        "owner.read" => {
            no_args("owner.read", &args)?;
            Ok(Verb::OwnerRead)
        }
        "owner.enroll" => {
            #[derive(Deserialize)]
            #[serde(deny_unknown_fields)]
            struct A {
                code: String,
                passkey: NewPasskey,
                label: String,
                #[serde(default)]
                user_handle: Option<String>,
                door: Door,
            }
            let a: A = typed("owner.enroll", args)?;
            Ok(Verb::OwnerEnroll {
                code: short("owner.enroll", a.code, 64)?,
                passkey: a.passkey,
                label: short("owner.enroll", a.label, 160)?,
                door: a.door,
                user_handle: a
                    .user_handle
                    .map(|h| short("owner.enroll", h, 128))
                    .transpose()?,
            })
        }
        "passkey.add" => {
            #[derive(Deserialize)]
            #[serde(deny_unknown_fields)]
            struct A {
                passkey: NewPasskey,
                label: String,
            }
            let a: A = typed("passkey.add", args)?;
            Ok(Verb::PasskeyAdd {
                passkey: a.passkey,
                label: short("passkey.add", a.label, 160)?,
            })
        }
        "passkey.remove" => {
            #[derive(Deserialize)]
            #[serde(deny_unknown_fields)]
            struct A {
                id: String,
            }
            let a: A = typed("passkey.remove", args)?;
            Ok(Verb::PasskeyRemove {
                id: short("passkey.remove", a.id, 2048)?,
            })
        }
        "passkey.used" => {
            #[derive(Deserialize)]
            #[serde(deny_unknown_fields)]
            struct A {
                id: String,
                counter: u32,
            }
            let a: A = typed("passkey.used", args)?;
            Ok(Verb::PasskeyUsed {
                id: short("passkey.used", a.id, 2048)?,
                counter: a.counter,
            })
        }
        "event.record" => {
            #[derive(Deserialize)]
            #[serde(deny_unknown_fields)]
            struct A {
                event: Event,
                door: Door,
            }
            let a: A = typed("event.record", args)?;
            Ok(Verb::EventRecord {
                event: a.event,
                door: a.door,
            })
        }
        "ssh.status" => {
            no_args("ssh.status", &args)?;
            Ok(Verb::SshStatus)
        }
        "ssh.set" => Ok(Verb::SshSet(typed("ssh.set", args)?)),
        "change.confirm" | "change.revert" => {
            #[derive(Deserialize)]
            #[serde(deny_unknown_fields)]
            struct A {
                id: String,
            }
            let confirm = raw.verb == "change.confirm";
            let verb: &'static str = if confirm {
                "change.confirm"
            } else {
                "change.revert"
            };
            let a: A = typed(verb, args)?;
            let id = short(verb, a.id, 32)?;
            Ok(if confirm {
                Verb::ChangeConfirm { id }
            } else {
                Verb::ChangeRevert { id }
            })
        }
        "samba.status" => {
            no_args("samba.status", &args)?;
            Ok(Verb::SambaStatus)
        }
        "samba.browse" => {
            #[derive(Deserialize)]
            #[serde(deny_unknown_fields)]
            struct A {
                path: String,
            }
            let a: A = typed("samba.browse", args)?;
            Ok(Verb::SambaBrowse {
                path: short("samba.browse", a.path, 1024)?,
            })
        }
        "samba.share.set" => {
            const VERB: &str = "samba.share.set";
            let sh: samba::Share = typed(VERB, args)?;
            let long = sh.name.len() > 64
                || sh.path.len() > 1024
                || sh.comment.len() > 256
                || sh.force_group.len() > 64
                || sh.create_mask.len() > 8
                || sh.valid_users.len() > 64
                || sh.valid_users.iter().any(|u| u.len() > 64);
            if long {
                return Err(ProtoError::BadArgs {
                    verb: VERB,
                    why: "an argument is too long",
                });
            }
            Ok(Verb::SambaShareSet(sh))
        }
        "samba.share.remove" => {
            #[derive(Deserialize)]
            #[serde(deny_unknown_fields)]
            struct A {
                name: String,
            }
            let a: A = typed("samba.share.remove", args)?;
            Ok(Verb::SambaShareRemove {
                name: short("samba.share.remove", a.name, 64)?,
            })
        }
        "samba.user.add" => {
            #[derive(Deserialize)]
            #[serde(deny_unknown_fields)]
            struct A {
                user: String,
                password: String,
            }
            let a: A = typed("samba.user.add", args)?;
            Ok(Verb::SambaUserAdd {
                user: short("samba.user.add", a.user, 64)?,
                password: short("samba.user.add", a.password, 512)?,
            })
        }
        "samba.user.remove" => {
            #[derive(Deserialize)]
            #[serde(deny_unknown_fields)]
            struct A {
                user: String,
            }
            let a: A = typed("samba.user.remove", args)?;
            Ok(Verb::SambaUserRemove {
                user: short("samba.user.remove", a.user, 64)?,
            })
        }
        "samba.user.set" => {
            #[derive(Deserialize)]
            #[serde(deny_unknown_fields)]
            struct A {
                user: String,
                enabled: bool,
            }
            let a: A = typed("samba.user.set", args)?;
            Ok(Verb::SambaUserSet {
                user: short("samba.user.set", a.user, 64)?,
                enabled: a.enabled,
            })
        }
        "samba.service" => {
            #[derive(Deserialize)]
            #[serde(deny_unknown_fields)]
            struct A {
                running: bool,
                at_boot: bool,
            }
            let a: A = typed("samba.service", args)?;
            Ok(Verb::SambaService {
                running: a.running,
                at_boot: a.at_boot,
            })
        }
        "env.status" => {
            no_args("env.status", &args)?;
            Ok(Verb::EnvStatus)
        }
        "cpa.status" | "cpa.test" => {
            let status = raw.verb == "cpa.status";
            no_args(if status { "cpa.status" } else { "cpa.test" }, &args)?;
            Ok(if status {
                Verb::CpaStatus
            } else {
                Verb::CpaTest
            })
        }
        "cpa.set" => {
            #[derive(Deserialize)]
            #[serde(deny_unknown_fields)]
            struct A {
                base_url: String,
                #[serde(default)]
                key: Option<String>,
            }
            let a: A = typed("cpa.set", args)?;
            Ok(Verb::CpaSet {
                base_url: short("cpa.set", a.base_url, 256)?,
                key: a.key.map(|k| short("cpa.set", k, 512)).transpose()?,
            })
        }
        "cpa.repair" => {
            #[derive(Deserialize)]
            #[serde(deny_unknown_fields)]
            struct A {
                harness: String,
                on: bool,
                #[serde(default)]
                telemetry_off: bool,
            }
            let a: A = typed("cpa.repair", args)?;
            Ok(Verb::CpaRepair {
                harness: short("cpa.repair", a.harness, 32)?,
                on: a.on,
                telemetry_off: a.telemetry_off,
            })
        }
        "env.set" | "env.remove" => {
            #[derive(Deserialize)]
            #[serde(deny_unknown_fields)]
            struct A {
                scope: String,
                #[serde(default)]
                unit: String,
                key: String,
                #[serde(default)]
                value: Option<String>,
                #[serde(default)]
                secret: bool,
                #[serde(default)]
                restart: bool,
            }
            let set = raw.verb == "env.set";
            let verb: &'static str = if set { "env.set" } else { "env.remove" };
            let a: A = typed(verb, args)?;
            let bad = |why: &'static str| ProtoError::BadArgs { verb, why };
            let scope = env::Scope::parse(&a.scope).ok_or(bad("no such scope"))?;
            if set != a.value.is_some() {
                return Err(bad("env.set takes a value and env.remove none"));
            }
            Ok(Verb::EnvChange(env::Change {
                scope,
                unit: short(verb, a.unit, 128)?,
                key: short(verb, a.key, 64)?,
                value: a
                    .value
                    .map(|v| short(verb, v, env::MAX_VALUE))
                    .transpose()?,
                secret: a.secret,
                restart: a.restart,
            }))
        }
        "door.status" => {
            no_args("door.status", &args)?;
            Ok(Verb::DoorStatus)
        }
        "door.drivetek-connect.open" => {
            const VERB: &str = "door.drivetek-connect.open";
            let a: drivetek_connect::Open = typed(VERB, args)?;
            let long = |v: &str, n: usize| v.len() > n;
            let c = a.connector.as_ref();
            if long(&a.name, 253)
                || long(&a.user_id, 128)
                || a.overlay.as_deref().is_some_and(|o| long(o, 64))
                || c.is_some_and(|c| {
                    long(&c.endpoint, 300)
                        || long(&c.site_id, 64)
                        || long(&c.secret, 128)
                        || long(&c.grant, 254)
                })
            {
                return Err(ProtoError::BadArgs {
                    verb: VERB,
                    why: "a value is too long",
                });
            }
            Ok(Verb::DoorDrivetekConnectOpen(a))
        }
        "door.newt.fetch" => {
            no_args("door.newt.fetch", &args)?;
            Ok(Verb::DoorNewtFetch)
        }
        "door.newt.update" => {
            no_args("door.newt.update", &args)?;
            Ok(Verb::DoorNewtUpdate)
        }
        "door.drivetek-connect.close" => {
            #[derive(Deserialize)]
            #[serde(deny_unknown_fields)]
            struct A {
                #[serde(default)]
                resource_removed: bool,
            }
            let a: A = typed("door.drivetek-connect.close", args)?;
            Ok(Verb::DoorDrivetekConnectClose {
                resource_removed: a.resource_removed,
            })
        }
        "claim.door" => {
            #[derive(Deserialize)]
            #[serde(deny_unknown_fields)]
            struct A {
                door: Door,
            }
            let a: A = typed("claim.door", args)?;
            if a.door == Door::Loopback {
                return Err(ProtoError::BadArgs {
                    verb: "claim.door",
                    why: "a code is for a network door: on this machine, add a passkey on the Security page",
                });
            }
            Ok(Verb::ClaimDoor { door: a.door })
        }
        other => Err(ProtoError::UnknownVerb(other.to_string())),
    }
}

/// The arguments as a verb's own struct: unknown keys, missing ones and
/// wrong types are all refused.
fn typed<T: for<'de> Deserialize<'de>>(
    verb: &'static str,
    args: Map<String, Value>,
) -> Result<T, ProtoError> {
    serde_json::from_value(Value::Object(args)).map_err(|_| ProtoError::BadArgs {
        verb,
        why: "arguments are not what the verb takes",
    })
}

/// A string argument no longer than `max` bytes.
fn short(verb: &'static str, s: String, max: usize) -> Result<String, ProtoError> {
    if s.len() > max {
        return Err(ProtoError::BadArgs {
            verb,
            why: "an argument is too long",
        });
    }
    Ok(s)
}

fn no_args(verb: &'static str, args: &Map<String, Value>) -> Result<(), ProtoError> {
    only_keys(verb, args, &[])
}

fn only_keys(
    verb: &'static str,
    args: &Map<String, Value>,
    allowed: &[&str],
) -> Result<(), ProtoError> {
    if args.keys().all(|k| allowed.contains(&k.as_str())) {
        Ok(())
    } else {
        Err(ProtoError::BadArgs {
            verb,
            why: "unexpected argument",
        })
    }
}

/// A success line: `{"ok":true,"result":…}`.
pub fn ok_line(result: Value) -> String {
    let mut out = serde_json::json!({ "ok": true, "result": result }).to_string();
    out.push('\n');
    out
}

/// A refusal line: `{"ok":false,"error":"…"}`.
pub fn error_line(message: &str) -> String {
    let mut out = serde_json::json!({ "ok": false, "error": message }).to_string();
    out.push('\n');
    out
}

/// At most 64 characters of `s`, with control characters replaced: a name a
/// client made up is shown and logged, never trusted.
pub fn printable(s: &str) -> String {
    s.chars()
        .take(64)
        .map(|c| if c.is_control() { '?' } else { c })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn status_takes_no_arguments() {
        assert_eq!(parse_request(br#"{"verb":"status"}"#), Ok(Verb::Status));
        assert_eq!(
            parse_request(br#"{"verb":"status","args":{}}"#),
            Ok(Verb::Status)
        );
        assert_eq!(
            parse_request(br#"{"verb":"status","args":{"x":1}}"#),
            Err(ProtoError::BadArgs {
                verb: "status",
                why: "unexpected argument"
            })
        );
    }

    #[test]
    fn audit_tail_checks_its_count() {
        assert_eq!(
            parse_request(br#"{"verb":"audit.tail"}"#),
            Ok(Verb::AuditTail { n: 20 })
        );
        assert_eq!(
            parse_request(br#"{"verb":"audit.tail","args":{"n":5}}"#),
            Ok(Verb::AuditTail { n: 5 })
        );
        for bad in [r#"0"#, r#"201"#, r#"-1"#, r#"1.5"#, r#""5""#] {
            let line = format!(r#"{{"verb":"audit.tail","args":{{"n":{bad}}}}}"#);
            assert!(
                matches!(
                    parse_request(line.as_bytes()),
                    Err(ProtoError::BadArgs {
                        verb: "audit.tail",
                        ..
                    })
                ),
                "n={bad}"
            );
        }
    }

    #[test]
    fn unknown_verbs_are_refused_by_name() {
        assert_eq!(
            parse_request(br#"{"verb":"run","args":{"cmd":"id"}}"#),
            Err(ProtoError::UnknownVerb("run".into()))
        );
        let err = parse_request(b"{\"verb\":\"a\\u0007b\"}").unwrap_err();
        assert_eq!(err.audit_verb(), "a?b");
    }

    #[test]
    fn malformed_requests_are_refused() {
        assert_eq!(parse_request(b"not json"), Err(ProtoError::BadJson));
        assert_eq!(parse_request(b"[]"), Err(ProtoError::BadJson));
        assert_eq!(
            parse_request(br#"{"verb":"status","extra":1}"#),
            Err(ProtoError::BadJson)
        );
        assert_eq!(
            parse_request(br#"{"verb":"status","args":[]}"#),
            Err(ProtoError::BadJson)
        );
        assert_eq!(parse_request(b"\xff\xfe"), Err(ProtoError::NotUtf8));
        assert_eq!(
            parse_request(&vec![b' '; MAX_REQUEST]),
            Err(ProtoError::TooLong)
        );
    }

    #[test]
    fn every_listed_verb_parses() {
        let pk = r#"{"id":"AAAA","public_key":"BBBB","rp_id":"localhost"}"#;
        for (verb, args) in [
            ("status", "{}".to_string()),
            ("audit.tail", "{}".to_string()),
            ("claim.begin", r#"{"reset":true}"#.to_string()),
            (
                "claim.check",
                r#"{"code":"ABCD","door":"loopback"}"#.to_string(),
            ),
            ("owner.read", "{}".to_string()),
            (
                "owner.enroll",
                format!(r#"{{"code":"X","passkey":{pk},"label":"Phone","door":"tailscale"}}"#),
            ),
            ("passkey.add", format!(r#"{{"passkey":{pk},"label":"P"}}"#)),
            ("passkey.remove", r#"{"id":"AAAA"}"#.to_string()),
            ("passkey.used", r#"{"id":"AAAA","counter":3}"#.to_string()),
            (
                "event.record",
                r#"{"event":"login.failed","door":"loopback"}"#.to_string(),
            ),
        ] {
            let line = format!(r#"{{"verb":"{verb}","args":{args}}}"#);
            assert!(parse_request(line.as_bytes()).is_ok(), "{verb}");
        }
        assert_eq!(VERBS.len(), 35);
        for (verb, args) in [
            ("cpa.status", "{}"),
            ("cpa.test", "{}"),
            (
                "cpa.set",
                r#"{"base_url":"http://cpa.lan:8317","key":"sk-12345678"}"#,
            ),
            ("cpa.repair", r#"{"harness":"claude-code","on":true}"#),
            ("env.status", "{}"),
            (
                "env.set",
                r#"{"scope":"login","key":"EDITOR","value":"nvim"}"#,
            ),
            (
                "env.remove",
                r#"{"scope":"service","unit":"caddy.service","key":"A","restart":true}"#,
            ),
            ("samba.status", "{}"),
            ("samba.browse", r#"{"path":"/srv"}"#),
            (
                "samba.share.set",
                r#"{"name":"media","path":"/srv/media","read_only":true,"guest":false}"#,
            ),
            ("samba.share.remove", r#"{"name":"media"}"#),
            (
                "samba.user.add",
                r#"{"user":"alice","password":"correct horse"}"#,
            ),
            ("samba.user.remove", r#"{"user":"alice"}"#),
            ("samba.user.set", r#"{"user":"alice","enabled":false}"#),
            ("samba.service", r#"{"running":true,"at_boot":true}"#),
            ("ssh.status", "{}"),
            (
                "ssh.set",
                r#"{"running":true,"at_boot":true,"port":22,"passwords":false,"root_login":"no"}"#,
            ),
            ("change.confirm", r#"{"id":"abcdefghijkl"}"#),
            ("change.revert", r#"{"id":"abcdefghijkl"}"#),
        ] {
            let line = format!(r#"{{"verb":"{verb}","args":{args}}}"#);
            assert!(parse_request(line.as_bytes()).is_ok(), "{verb}");
        }
        assert!(parse_request(br#"{"verb":"ssh.set","args":{"running":true}}"#).is_err());
    }

    #[test]
    fn only_claim_begin_is_root_only_and_reads_change_nothing() {
        let begin = parse_request(br#"{"verb":"claim.begin"}"#).unwrap();
        assert!(begin.root_only() && begin.changes_state());
        let read = parse_request(br#"{"verb":"owner.read"}"#).unwrap();
        assert!(!read.root_only() && !read.changes_state());
    }

    #[test]
    fn typed_arguments_are_strict() {
        for bad in [
            r#"{"verb":"claim.begin","args":{"reset":"yes"}}"#,
            r#"{"verb":"claim.check","args":{}}"#,
            r#"{"verb":"passkey.used","args":{"id":"A","counter":-1}}"#,
            r#"{"verb":"passkey.used","args":{"id":"A","counter":1,"x":1}}"#,
            r#"{"verb":"event.record","args":{"event":"rm -rf","door":"loopback"}}"#,
            r#"{"verb":"event.record","args":{"event":"login","door":"lan"}}"#,
            r#"{"verb":"passkey.add","args":{"passkey":{"id":"A","public_key":"B","rp_id":"c","extra":1},"label":"x"}}"#,
        ] {
            assert!(
                matches!(
                    parse_request(bad.as_bytes()),
                    Err(ProtoError::BadArgs { .. })
                ),
                "{bad}"
            );
        }
        let long = format!(
            r#"{{"verb":"claim.check","args":{{"code":"{}"}}}}"#,
            "A".repeat(65)
        );
        assert!(parse_request(long.as_bytes()).is_err());
    }

    #[test]
    fn the_door_keeps_reading_its_old_name() {
        let d: Door = serde_json::from_str("\"pangolin\"").unwrap();
        assert_eq!(d, Door::DrivetekConnect);
        assert_eq!(
            serde_json::to_string(&Door::DrivetekConnect).unwrap(),
            "\"drivetek-connect\""
        );
        assert_eq!(
            serde_json::from_str::<Door>("\"drivetek-connect\"").unwrap(),
            Door::DrivetekConnect
        );
        assert_eq!(Door::DrivetekConnect.as_str(), "drivetek-connect");
    }

    #[test]
    fn printable_cuts_and_cleans() {
        assert_eq!(printable(&"x".repeat(100)).len(), 64);
        assert_eq!(printable("a\nb\x1b"), "a?b?");
    }
}
