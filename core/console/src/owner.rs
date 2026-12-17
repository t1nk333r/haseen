//! The owner (plan 275, part 2): who claimed this machine and the passkeys
//! they sign in with, and the one-time codes that let a passkey be enrolled.
//! The root helper is the only writer. The web half reads the public part
//! (credential ids and public keys) and asks the helper for every change.
//!
//! Files:
//! - `/etc/haseen/console/owner.json` (0600): the owner and their passkeys;
//! - `/var/lib/haseen-console/claim.json` (0600): the code waiting to be
//!   used, as its SHA-256, with its expiry;
//! - `/var/lib/haseen-console/passkeys.json` (0600): each passkey's counter
//!   and when it was last used, which change at every sign-in and so stay
//!   out of /etc.
//!
//! A code is printed by `sudo haseen console claim` to root only, lives ten
//! minutes and works once. It has 60 bits, which nobody guesses online, so
//! wrong tries do not burn it: a try budget only let a stranger burn the
//! owner's code (plan 275, part 2 review, finding 4). Every refusal reads
//! the same, so nobody learns whether a code is waiting. There are three kinds:
//! `claim` (nobody owns the machine yet), `add` (one more passkey, as on a
//! new door or a new phone) and `reset` (every passkey replaced: the
//! recovery after a lost phone).

use crate::b64;
use crate::proto::Door;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;
use std::io::{self, Write};
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};

/// How long a code works.
pub const CODE_LIFETIME: u64 = 10 * 60;
/// What every refused code is told: wrong, expired, used or never made.
pub const CODE_REFUSED: &str =
    "that code does not work: it may be mistyped, used or expired (sudo haseen console claim makes a new one)";
/// The most passkeys an owner keeps (a phone, a laptop and a key per door
/// leaves room).
pub const MAX_PASSKEYS: usize = 16;
/// Crockford's base32: no I, L, O or U, so a code read aloud or off a
/// phone is not misread.
const CODE_ALPHABET: &[u8; 32] = b"0123456789ABCDEFGHJKMNPQRSTVWXYZ";
/// 12 characters, 60 bits.
const CODE_LEN: usize = 12;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum CodeMode {
    Claim,
    Add,
    Reset,
}

impl CodeMode {
    pub fn as_str(self) -> &'static str {
        match self {
            CodeMode::Claim => "claim",
            CodeMode::Add => "add",
            CodeMode::Reset => "reset",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Passkey {
    /// base64url credential id.
    pub id: String,
    /// base64url SEC1 uncompressed P-256 point.
    pub public_key: String,
    /// The site the passkey belongs to: `localhost`, or a door's name.
    pub rp_id: String,
    pub label: String,
    pub created: u64,
    #[serde(default)]
    pub backup_eligible: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Owner {
    pub version: u32,
    /// Goes up at every reset: sessions made before it end.
    pub generation: u64,
    /// The WebAuthn user handle, random, so it names nobody.
    pub user_handle: String,
    pub created: u64,
    pub passkeys: Vec<Passkey>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
struct PendingCode {
    /// base64url SHA-256 of the normalized code.
    hash: String,
    mode: CodeMode,
    expires: u64,
    /// The one door it works at (doors review, finding 3).
    #[serde(default)]
    door: Door,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
struct Usage {
    counter: u32,
    last_used: u64,
}

pub struct Store {
    config_dir: PathBuf,
    state_dir: PathBuf,
}

/// The credential a new passkey arrives with, from the web half.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct NewPasskey {
    pub id: String,
    pub public_key: String,
    pub rp_id: String,
    #[serde(default)]
    pub counter: u32,
    #[serde(default)]
    pub backup_eligible: bool,
}

pub fn random_bytes<const N: usize>() -> io::Result<[u8; N]> {
    let mut b = [0u8; N];
    getrandom::fill(&mut b).map_err(|e| io::Error::other(format!("no randomness: {e}")))?;
    Ok(b)
}

/// The code as typed: case, dashes and spaces do not matter, and the letters
/// Crockford reads as digits (O, I, L) are read so.
pub fn normalize_code(typed: &str) -> String {
    typed
        .chars()
        .filter(|c| !matches!(c, '-' | ' ' | '\t'))
        .map(|c| match c.to_ascii_uppercase() {
            'O' => '0',
            'I' | 'L' => '1',
            c => c,
        })
        .collect()
}

/// XXXX-XXXX-XXXX.
pub fn format_code(code: &str) -> String {
    code.as_bytes()
        .chunks(4)
        .map(|c| std::str::from_utf8(c).unwrap_or(""))
        .collect::<Vec<_>>()
        .join("-")
}

fn code_hash(code: &str) -> String {
    b64::encode(&Sha256::digest(code.as_bytes()))
}

/// A label the owner gave: trimmed, 1 to 40 characters, no control ones.
pub fn check_label(label: &str) -> Result<String, String> {
    let l = label.trim();
    if l.is_empty() || l.chars().count() > 40 || l.chars().any(char::is_control) {
        return Err("a passkey's name is 1 to 40 characters".into());
    }
    Ok(l.to_string())
}

/// A relying party id is a host name: lowercase letters, digits, dots and
/// dashes.
pub fn check_rp_id(rp: &str) -> Result<(), String> {
    let ok = !rp.is_empty()
        && rp.len() <= 253
        && rp
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'.' || b == b'-')
        && !rp.starts_with('.')
        && !rp.ends_with('.');
    if ok {
        Ok(())
    } else {
        Err("not a host name".into())
    }
}

fn check_new(p: &NewPasskey) -> Result<(), String> {
    let id = b64::decode(&p.id).ok_or("the passkey's id is not base64url")?;
    if id.is_empty() || id.len() > crate::webauthn::MAX_CREDENTIAL_ID {
        return Err("the passkey's id has a bad length".into());
    }
    let key = b64::decode(&p.public_key).ok_or("the passkey's key is not base64url")?;
    if key.len() != 65 || p256::ecdsa::VerifyingKey::from_sec1_bytes(&key).is_err() {
        return Err("the passkey's key is not a P-256 point".into());
    }
    check_rp_id(&p.rp_id)
}

/// Writes `data` to `path` whole or not at all: a temporary file beside it,
/// synced, renamed over it, and the directory synced. 0600.
pub fn write_atomic(path: &Path, data: &[u8]) -> io::Result<()> {
    write_atomic_mode(path, data, 0o600)
}

/// The same, the file's final mode set before it takes the name: no reader
/// ever finds it at another mode (plan 279's review, finding 9).
pub fn write_atomic_mode(path: &Path, data: &[u8], mode: u32) -> io::Result<()> {
    let dir = path
        .parent()
        .ok_or_else(|| io::Error::other("no directory"))?;
    std::fs::create_dir_all(dir)?;
    // A new name each time, created here and never followed: even if the
    // directory's mode ever widened, nothing planted there is written
    // through (review finding 8).
    let tmp = dir.join(format!(
        ".{}.{}.tmp",
        path.file_name().and_then(|n| n.to_str()).unwrap_or("file"),
        b64::encode(&random_bytes::<9>()?)
    ));
    let result = (|| {
        let mut f = std::fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .custom_flags(libc::O_NOFOLLOW)
            .mode(0o600)
            .open(&tmp)?;
        f.set_permissions(std::fs::Permissions::from_mode(mode))?;
        f.write_all(data)?;
        f.sync_all()?;
        std::fs::rename(&tmp, path)?;
        std::fs::File::open(dir)?.sync_all()
    })();
    if result.is_err() {
        let _ = std::fs::remove_file(&tmp);
    }
    result
}

fn read_json<T: for<'de> Deserialize<'de>>(path: &Path) -> io::Result<Option<T>> {
    match std::fs::read(path) {
        Ok(bytes) => serde_json::from_slice(&bytes).map(Some).map_err(|e| {
            io::Error::new(
                io::ErrorKind::InvalidData,
                format!("{}: {e}", path.display()),
            )
        }),
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(None),
        Err(e) => Err(e),
    }
}

fn write_json<T: Serialize>(path: &Path, value: &T) -> io::Result<()> {
    let mut data = serde_json::to_vec_pretty(value).map_err(io::Error::other)?;
    data.push(b'\n');
    write_atomic(path, &data)
}

fn io_text(e: io::Error) -> String {
    e.to_string()
}

impl Store {
    pub fn new(config_dir: PathBuf, state_dir: PathBuf) -> Store {
        Store {
            config_dir,
            state_dir,
        }
    }

    pub fn owner_path(&self) -> PathBuf {
        self.config_dir.join("owner.json")
    }

    fn claim_path(&self) -> PathBuf {
        self.state_dir.join("claim.json")
    }

    fn usage_path(&self) -> PathBuf {
        self.state_dir.join("passkeys.json")
    }

    pub fn owner(&self) -> Result<Option<Owner>, String> {
        read_json(&self.owner_path()).map_err(io_text)
    }

    fn usage(&self) -> BTreeMap<String, Usage> {
        // A damaged usage file only loses counters and dates: start over.
        read_json(&self.usage_path())
            .ok()
            .flatten()
            .unwrap_or_default()
    }

    /// `claim.begin`: a new code for one door, replacing any code waiting.
    /// Without `reset` it claims an unowned machine or adds a passkey to an
    /// owned one. A reset works on this machine only: a reset code typed at
    /// a network door could be seen on the way and used to lock the owner
    /// out (doors review, finding 3).
    pub fn begin(
        &self,
        reset: bool,
        door: Door,
        now: u64,
    ) -> Result<(String, CodeMode, u64), String> {
        let owned = self.owner()?.is_some();
        if reset && owned && door != Door::Loopback {
            return Err("a reset works on this machine only: sudo haseen console claim --reset, then open http://localhost:8743 here".into());
        }
        let mode = match (owned, reset) {
            (false, _) => CodeMode::Claim,
            (true, false) => CodeMode::Add,
            (true, true) => CodeMode::Reset,
        };
        let raw: [u8; CODE_LEN] = random_bytes().map_err(io_text)?;
        let code: String = raw
            .iter()
            .map(|b| CODE_ALPHABET[(b & 31) as usize] as char)
            .collect();
        let pending = PendingCode {
            hash: code_hash(&code),
            mode,
            expires: now + CODE_LIFETIME,
            door,
        };
        write_json(&self.claim_path(), &pending).map_err(io_text)?;
        Ok((format_code(&code), mode, pending.expires))
    }

    /// A reset code is waiting, unused and unexpired: a code for a door
    /// must not replace it (plan 289 review, finding 3).
    pub fn reset_waiting(&self, now: u64) -> bool {
        matches!(
            read_json::<PendingCode>(&self.claim_path()),
            Ok(Some(p)) if p.mode == CodeMode::Reset && now < p.expires
        )
    }

    /// Checks a typed code without using it up. Wrong, expired and absent
    /// are one answer, `CODE_REFUSED`.
    /// A code made for another door reads the same as a wrong one.
    pub fn check(&self, typed: &str, door: Door, now: u64) -> Result<CodeMode, String> {
        let path = self.claim_path();
        let given = code_hash(&normalize_code(typed));
        let Some(p) = read_json::<PendingCode>(&path).map_err(io_text)? else {
            return Err(CODE_REFUSED.into());
        };
        if now >= p.expires {
            let _ = std::fs::remove_file(&path);
            return Err(CODE_REFUSED.into());
        }
        if crate::webauthn::ct_eq(given.as_bytes(), p.hash.as_bytes()) && p.door == door {
            Ok(p.mode)
        } else {
            Err(CODE_REFUSED.into())
        }
    }

    /// `owner.enroll`: uses the code up and saves the passkey: a new owner
    /// for `claim` and `reset`, one more passkey for `add`.
    /// `user_handle` is the WebAuthn user id the browser stored with the
    /// new passkey; a claim keeps it as the owner's, a reset keeps the old
    /// one (so the device's old passkey for this site is replaced).
    pub fn enroll(
        &self,
        typed: &str,
        door: Door,
        new: &NewPasskey,
        label: &str,
        user_handle: Option<&str>,
        now: u64,
    ) -> Result<CodeMode, String> {
        let label = check_label(label)?;
        check_new(new)?;
        if let Some(h) = user_handle {
            let ok = b64::decode(h).is_some_and(|b| (16..=64).contains(&b.len()));
            if !ok {
                return Err("the user handle is not 16 to 64 base64url bytes".into());
            }
        }
        let mode = self.check(typed, door, now)?;
        let current = self.owner()?;
        let owner = match (mode, current) {
            (CodeMode::Add, Some(mut o)) => {
                push_passkey(&mut o, new, label, now)?;
                o
            }
            (CodeMode::Add, None) => {
                return Err(
                    "the machine is no longer claimed: run sudo haseen console claim again".into(),
                )
            }
            (CodeMode::Claim, Some(_)) => return Err("the machine was claimed meanwhile".into()),
            (CodeMode::Claim | CodeMode::Reset, current) => {
                let handle = match (&current, user_handle) {
                    (Some(c), _) => c.user_handle.clone(),
                    (None, Some(h)) => h.to_string(),
                    (None, None) => b64::encode(&random_bytes::<16>().map_err(io_text)?),
                };
                let mut o = Owner {
                    version: 1,
                    generation: current.as_ref().map_or(1, |c| c.generation + 1),
                    user_handle: handle,
                    created: now,
                    passkeys: Vec::new(),
                };
                push_passkey(&mut o, new, label, now)?;
                o
            }
        };
        write_json(&self.owner_path(), &owner).map_err(io_text)?;
        let _ = std::fs::remove_file(self.claim_path());
        if mode == CodeMode::Reset {
            let _ = std::fs::remove_file(self.usage_path());
        }
        self.used(&new.id, new.counter, now);
        Ok(mode)
    }

    /// `passkey.add`: one more passkey for a signed-in owner (the web half
    /// asks only after a fresh passkey check).
    pub fn add(&self, new: &NewPasskey, label: &str, now: u64) -> Result<(), String> {
        let label = check_label(label)?;
        check_new(new)?;
        let mut o = self.owner()?.ok_or("the machine is not claimed")?;
        push_passkey(&mut o, new, label, now)?;
        write_json(&self.owner_path(), &o).map_err(io_text)?;
        self.used(&new.id, new.counter, now);
        Ok(())
    }

    /// `passkey.remove`. The last passkey stays: without it nobody could
    /// sign in, and `claim --reset` is the way to replace it.
    pub fn remove(&self, id: &str) -> Result<(), String> {
        let mut o = self.owner()?.ok_or("the machine is not claimed")?;
        if !o.passkeys.iter().any(|p| p.id == id) {
            return Err("no such passkey".into());
        }
        if o.passkeys.len() == 1 {
            return Err(
                "this is the only passkey; add another first, or use sudo haseen console claim --reset"
                    .into(),
            );
        }
        o.passkeys.retain(|p| p.id != id);
        write_json(&self.owner_path(), &o).map_err(io_text)
    }

    /// `passkey.used`: the counter and date after a sign-in. Best effort:
    /// a counter that cannot be saved only weakens the clone check.
    pub fn used(&self, id: &str, counter: u32, now: u64) {
        let mut usage = self.usage();
        usage.insert(
            id.to_string(),
            Usage {
                counter,
                last_used: now,
            },
        );
        if let Ok(Some(o)) = self.owner() {
            usage.retain(|k, _| o.passkeys.iter().any(|p| &p.id == k));
        }
        if let Err(e) = write_json(&self.usage_path(), &usage) {
            eprintln!(
                "haseen-console-helper: {}: {e}",
                self.usage_path().display()
            );
        }
    }

    /// `owner.read`: what the web half needs to check a sign-in and to show
    /// the passkeys. Public keys only; nothing here is a secret.
    pub fn view(&self) -> Result<Value, String> {
        let Some(o) = self.owner()? else {
            return Ok(json!({ "claimed": false }));
        };
        let usage = self.usage();
        let passkeys: Vec<Value> = o
            .passkeys
            .iter()
            .map(|p| {
                let u = usage.get(&p.id).cloned().unwrap_or_default();
                json!({
                    "id": p.id,
                    "public_key": p.public_key,
                    "rp_id": p.rp_id,
                    "label": p.label,
                    "created": p.created,
                    "backup_eligible": p.backup_eligible,
                    "counter": u.counter,
                    "last_used": u.last_used,
                })
            })
            .collect();
        Ok(json!({
            "claimed": true,
            "generation": o.generation,
            "user_handle": o.user_handle,
            "created": o.created,
            "passkeys": passkeys,
        }))
    }
}

fn push_passkey(o: &mut Owner, new: &NewPasskey, label: String, now: u64) -> Result<(), String> {
    if o.passkeys.iter().any(|p| p.id == new.id) {
        return Err("this passkey is enrolled already".into());
    }
    if o.passkeys.len() >= MAX_PASSKEYS {
        return Err(format!("{MAX_PASSKEYS} passkeys at most; remove one first"));
    }
    o.passkeys.push(Passkey {
        id: new.id.clone(),
        public_key: new.public_key.clone(),
        rp_id: new.rp_id.clone(),
        label,
        created: now,
        backup_eligible: new.backup_eligible,
    });
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::webauthn::testkit::Authenticator;

    fn store(name: &str) -> (Store, PathBuf) {
        let d = std::env::temp_dir().join(format!("haseen-owner-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        (Store::new(d.join("etc"), d.join("var")), d)
    }

    fn passkey(seed: u8) -> NewPasskey {
        let a = Authenticator::new(seed);
        NewPasskey {
            id: b64::encode(&a.id),
            public_key: b64::encode(&a.public_key()),
            rp_id: "localhost".into(),
            counter: 0,
            backup_eligible: true,
        }
    }

    #[test]
    fn codes_normalize_and_format() {
        assert_eq!(normalize_code(" abcd-efgh-ijkl "), "ABCDEFGH1JK1");
        assert_eq!(normalize_code("o0Oi"), "0001");
        assert_eq!(format_code("ABCDEFGHJKMN"), "ABCD-EFGH-JKMN");
    }

    #[test]
    fn claims_once_then_adds_then_resets() {
        let (s, d) = store("flow");
        assert_eq!(s.view().unwrap()["claimed"], false);
        let (code, mode, expires) = s.begin(false, Door::Loopback, 1000).unwrap();
        assert_eq!(mode, CodeMode::Claim);
        assert_eq!(expires, 1000 + CODE_LIFETIME);
        assert_eq!(code.len(), 14);
        // Typed in lowercase without dashes: still the code.
        let typed = code.to_lowercase().replace('-', "");
        assert_eq!(
            s.enroll(&typed, Door::Loopback, &passkey(1), "Phone", None, 1001),
            Ok(CodeMode::Claim)
        );
        let v = s.view().unwrap();
        assert_eq!(v["claimed"], true);
        assert_eq!(v["generation"], 1);
        assert_eq!(v["passkeys"][0]["label"], "Phone");
        // The code is used up.
        assert!(s
            .enroll(&code, Door::Loopback, &passkey(2), "Again", None, 1002)
            .is_err());
        let mode = std::fs::metadata(s.owner_path())
            .unwrap()
            .permissions()
            .mode()
            & 0o777;
        assert_eq!(mode, 0o600);

        let (code, mode, _) = s.begin(false, Door::Loopback, 2000).unwrap();
        assert_eq!(mode, CodeMode::Add);
        assert_eq!(
            s.enroll(&code, Door::Loopback, &passkey(2), "Laptop", None, 2001),
            Ok(CodeMode::Add)
        );
        assert_eq!(s.view().unwrap()["passkeys"].as_array().unwrap().len(), 2);
        let handle = s.view().unwrap()["user_handle"].clone();

        let (code, mode, _) = s.begin(true, Door::Loopback, 3000).unwrap();
        assert_eq!(mode, CodeMode::Reset);
        // A reset code waiting is seen, until it expires (plan 289).
        assert!(s.reset_waiting(3000));
        assert!(!s.reset_waiting(3000 + CODE_LIFETIME));
        assert_eq!(
            s.enroll(&code, Door::Loopback, &passkey(3), "New phone", None, 3001),
            Ok(CodeMode::Reset)
        );
        let v = s.view().unwrap();
        assert_eq!(v["generation"], 2);
        assert_eq!(v["passkeys"].as_array().unwrap().len(), 1);
        // The same user id: the device's old passkey for this site is
        // replaced, not kept beside the new one.
        assert_eq!(v["user_handle"], handle);
        let _ = std::fs::remove_dir_all(d);
    }

    #[test]
    fn a_code_expires_and_wrong_tries_do_not_burn_it() {
        let (s, d) = store("tries");
        // Nothing waiting reads the same as a wrong code.
        assert_eq!(
            s.check("0000-0000-0000", Door::Loopback, 0).unwrap_err(),
            CODE_REFUSED
        );
        let (code, _, _) = s.begin(false, Door::Loopback, 0).unwrap();
        assert_eq!(
            s.check(&code, Door::Loopback, CODE_LIFETIME).unwrap_err(),
            CODE_REFUSED
        );
        let (code, _, _) = s.begin(false, Door::Loopback, 0).unwrap();
        for _ in 0..50 {
            assert_eq!(
                s.check("0000-0000-0000", Door::Loopback, 1).unwrap_err(),
                CODE_REFUSED
            );
        }
        assert_eq!(s.check(&code, Door::Loopback, 1), Ok(CodeMode::Claim));
        // No temporary file is left behind.
        let left: Vec<_> = std::fs::read_dir(d.join("var"))
            .unwrap()
            .filter_map(|e| e.ok())
            .map(|e| e.file_name().to_string_lossy().into_owned())
            .filter(|n| n.ends_with(".tmp"))
            .collect();
        assert!(left.is_empty(), "{left:?}");
        let _ = std::fs::remove_dir_all(d);
    }

    #[test]
    fn a_code_works_at_its_own_door_and_a_reset_only_here() {
        let (s, d) = store("door");
        let (code, _, _) = s.begin(false, Door::Tailscale, 0).unwrap();
        assert_eq!(s.check(&code, Door::Loopback, 1).unwrap_err(), CODE_REFUSED);
        assert_eq!(s.check(&code, Door::Tailscale, 1), Ok(CodeMode::Claim));
        s.enroll(&code, Door::Tailscale, &passkey(1), "One", None, 2)
            .unwrap();
        assert!(s
            .begin(true, Door::DrivetekConnect, 3)
            .unwrap_err()
            .contains("this machine only"));
        assert!(s.begin(true, Door::Tailscale, 3).is_err());
        let (code, mode, _) = s.begin(true, Door::Loopback, 3).unwrap();
        assert_eq!(mode, CodeMode::Reset);
        assert_eq!(
            s.check(&code, Door::Tailscale, 4).unwrap_err(),
            CODE_REFUSED
        );
        let _ = std::fs::remove_dir_all(d);
    }

    #[test]
    fn keeps_the_last_passkey_and_refuses_bad_ones() {
        let (s, d) = store("keep");
        let (code, _, _) = s.begin(false, Door::Loopback, 0).unwrap();
        s.enroll(&code, Door::Loopback, &passkey(1), "One", None, 1)
            .unwrap();
        let id = s.view().unwrap()["passkeys"][0]["id"]
            .as_str()
            .unwrap()
            .to_string();
        assert!(s.remove(&id).unwrap_err().contains("only passkey"));
        s.add(&passkey(2), "Two", 2).unwrap();
        assert!(s
            .add(&passkey(2), "Two again", 3)
            .unwrap_err()
            .contains("already"));
        s.remove(&id).unwrap();
        assert_eq!(s.view().unwrap()["passkeys"].as_array().unwrap().len(), 1);
        let mut bad = passkey(4);
        bad.public_key = b64::encode(&[4u8; 65]);
        assert!(s.add(&bad, "Bad", 4).is_err());
        let mut bad = passkey(5);
        bad.rp_id = "Evil Example".into();
        assert!(s.add(&bad, "Bad", 5).is_err());
        assert!(s.add(&passkey(6), "", 6).is_err());
        assert!(s.add(&passkey(6), "a\nb", 6).is_err());
        let _ = std::fs::remove_dir_all(d);
    }

    #[test]
    fn records_counters_outside_etc() {
        let (s, d) = store("usage");
        let (code, _, _) = s.begin(false, Door::Loopback, 0).unwrap();
        let p = passkey(1);
        s.enroll(&code, Door::Loopback, &p, "One", None, 1).unwrap();
        s.used(&p.id, 7, 50);
        let v = s.view().unwrap();
        assert_eq!(v["passkeys"][0]["counter"], 7);
        assert_eq!(v["passkeys"][0]["last_used"], 50);
        assert!(!std::fs::read_to_string(s.owner_path())
            .unwrap()
            .contains("last_used"));
        let _ = std::fs::remove_dir_all(d);
    }
}
