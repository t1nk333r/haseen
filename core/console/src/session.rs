//! Sign-in state in the web half (plan 275, part 2): sessions and the
//! passkey ceremonies under way. All of it lives in memory only: a restart
//! signs everyone out, which is the safe way to lose it. Time is passed in,
//! so the tests can move it.
//!
//! - A session is a random 256-bit token in a cookie, idle for at most 15
//!   minutes and alive for at most 12 hours. It carries its own CSRF token,
//!   which the page never shows in its HTML: the sign-in's answer hands it to
//!   the script, which keeps it in the origin's own storage. A cookie stolen
//!   through another port of localhost therefore reads pages but cannot write
//!   (plan 275, part 2 review, finding 2).
//! - A passkey check (sign-in, or a step-up later) lets the session write
//!   for 5 minutes; after that a write asks for the passkey again.
//! - A session remembers the passkey it signed in with: removing that
//!   passkey ends it.
//! - A ceremony's challenge works once and for 3 minutes. A signed-out
//!   visitor's ceremony (a sign-in or an enrollment) is kept by nobody: its
//!   id is a token signed with a key this process made at start (HMAC-SHA256),
//!   and its challenge is derived from that token with the same key. Only a
//!   token that was answered is remembered, until it would expire anyway, so
//!   there is no budget a stranger could fill (part 2 re-check, finding 2).
//!   A session's own ceremonies (a step-up, a new passkey) are kept, four at
//!   most per session.
//!
//! There is no lock after failed passkeys (review finding 3): a signature
//! cannot be guessed, so a lock protects nothing and hands any visitor a way
//! to keep the owner out. Failures are recorded, capped, in the audit log.

use crate::b64;
use crate::owner::random_bytes;
use crate::proto::Door;
use crate::webauthn::ct_eq;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::time::{Duration, Instant};

pub const IDLE: Duration = Duration::from_secs(15 * 60);
pub const MAX_AGE: Duration = Duration::from_secs(12 * 60 * 60);
pub const STEP_UP: Duration = Duration::from_secs(5 * 60);
pub const CEREMONY: Duration = Duration::from_secs(3 * 60);
const MAX_SESSIONS: usize = 32;
/// Step-ups and new passkeys under way for one session.
const MAX_SESSION_CEREMONIES: usize = 4;

#[derive(Debug, Clone)]
pub struct Session {
    pub csrf: String,
    pub created: Instant,
    pub last: Instant,
    pub stepped_up_until: Instant,
    /// The owner's generation at sign-in: a reset ends the session.
    pub generation: u64,
    pub door: Door,
    /// The passkey it signed in with (base64url id).
    pub credential: String,
    /// When it began, for the security page (seconds since the epoch).
    pub since_unix: u64,
}

impl Session {
    pub fn may_write(&self, now: Instant) -> bool {
        now < self.stepped_up_until
    }

    /// When it ends if left idle, or at its maximum age, whichever is first.
    pub fn ends(&self) -> Instant {
        (self.last + IDLE).min(self.created + MAX_AGE)
    }
}

/// A signed-in session's ceremony, kept until it is answered.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Purpose {
    /// A fresh passkey check for a signed-in session that wants to write.
    StepUp { session: String },
    /// One more passkey, from a signed-in session.
    AddPasskey { session: String, label: String },
}

impl Purpose {
    fn session(&self) -> &str {
        match self {
            Purpose::StepUp { session } | Purpose::AddPasskey { session, .. } => session,
        }
    }
}

/// A signed-out visitor's ceremony, carried in its signed token.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase", deny_unknown_fields)]
pub enum Open {
    /// Signing in.
    Login,
    /// Enrolling with a one-time code; `u` is the user id the browser is
    /// asked to store with the passkey. The code and the name come again
    /// with the answer, and the helper checks the code then.
    Enroll { u: String },
}

#[derive(Debug, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct OpenToken {
    /// What the ceremony is for.
    w: Open,
    /// The door, by name.
    d: String,
    /// Made at (seconds since the epoch).
    t: u64,
    /// 128 random bits, so no two tokens are alike.
    n: String,
}

/// HMAC-SHA256 (RFC 2104).
pub(crate) fn hmac(key: &[u8; 32], parts: &[&[u8]]) -> [u8; 32] {
    let mut ipad = [0x36u8; 64];
    let mut opad = [0x5cu8; 64];
    for (i, k) in key.iter().enumerate() {
        ipad[i] ^= k;
        opad[i] ^= k;
    }
    let mut inner = Sha256::new();
    inner.update(ipad);
    for p in parts {
        inner.update(p);
    }
    let mut outer = Sha256::new();
    outer.update(opad);
    outer.update(inner.finalize());
    outer.finalize().into()
}

#[derive(Debug, Clone)]
pub struct Ceremony {
    pub purpose: Purpose,
    pub challenge: [u8; 32],
    pub created: Instant,
    pub door: Door,
}

pub struct Auth {
    sessions: HashMap<String, Session>,
    ceremonies: HashMap<String, Ceremony>,
    /// Signs and checks signed-out ceremonies; made at start, never kept.
    key: [u8; 32],
    /// Signed-out tokens already answered, with when they expire.
    spent: HashMap<String, u64>,
}

impl Default for Auth {
    fn default() -> Auth {
        Auth {
            sessions: HashMap::new(),
            ceremonies: HashMap::new(),
            key: random_bytes::<32>().expect("the kernel's random source"),
            spent: HashMap::new(),
        }
    }
}

fn token() -> String {
    // A failed getrandom is a broken machine; there is no safe fallback.
    b64::encode(&random_bytes::<32>().expect("the kernel's random source"))
}

impl Auth {
    pub fn new() -> Auth {
        Auth::default()
    }

    /// A new signed-in session, stepped up (the passkey was just checked).
    /// Returns its token and CSRF token.
    pub fn start(
        &mut self,
        generation: u64,
        door: Door,
        credential: &str,
        now: Instant,
        unix: u64,
    ) -> (String, String) {
        self.sweep(now);
        if self.sessions.len() >= MAX_SESSIONS {
            if let Some(oldest) = self
                .sessions
                .iter()
                .min_by_key(|(_, s)| s.last)
                .map(|(k, _)| k.clone())
            {
                self.end(&oldest);
            }
        }
        let (t, csrf) = (token(), token());
        self.sessions.insert(
            t.clone(),
            Session {
                csrf: csrf.clone(),
                created: now,
                last: now,
                stepped_up_until: now + STEP_UP,
                generation,
                door,
                credential: credential.to_string(),
                since_unix: unix,
            },
        );
        (t, csrf)
    }

    /// The live session for a token, touched: its idle time starts again.
    /// A session from before a reset, idle too long, too old or made on
    /// another door is ended here.
    pub fn session(
        &mut self,
        token: &str,
        generation: u64,
        door: Door,
        now: Instant,
    ) -> Option<Session> {
        let s = self.sessions.get_mut(token)?;
        if s.generation != generation || s.door != door || now >= s.ends() {
            self.end(token);
            return None;
        }
        s.last = now;
        Some(s.clone())
    }

    pub fn step_up(&mut self, token: &str, now: Instant) -> bool {
        match self.sessions.get_mut(token) {
            Some(s) => {
                s.stepped_up_until = now + STEP_UP;
                true
            }
            None => false,
        }
    }

    /// Ends a session and the ceremonies it started.
    pub fn end(&mut self, token: &str) {
        self.sessions.remove(token);
        self.ceremonies.retain(|_, c| c.purpose.session() != token);
    }

    /// Ends every session signed in with a passkey that is no longer the
    /// owner's.
    pub fn end_unless_known(&mut self, known: &[&str]) {
        let gone: Vec<String> = self
            .sessions
            .iter()
            .filter(|(_, s)| !known.contains(&s.credential.as_str()))
            .map(|(t, _)| t.clone())
            .collect();
        for t in gone {
            self.end(&t);
        }
    }

    /// Ends every session signed in with a passkey that was just removed.
    pub fn end_for_credential(&mut self, credential: &str) {
        let gone: Vec<String> = self
            .sessions
            .iter()
            .filter(|(_, s)| s.credential == credential)
            .map(|(t, _)| t.clone())
            .collect();
        for t in gone {
            self.end(&t);
        }
    }

    /// Ends every session: "sign out everywhere".
    pub fn end_all(&mut self) {
        self.sessions.clear();
        self.ceremonies.clear();
    }

    pub fn session_count(&self) -> usize {
        self.sessions.len()
    }

    /// A signed-out ceremony: its token and challenge. Nothing is kept.
    pub fn open(&self, what: Open, door: Door, now_unix: u64) -> (String, [u8; 32]) {
        let nonce = random_bytes::<16>().expect("the kernel's random source");
        let body = OpenToken {
            w: what,
            d: door.as_str().into(),
            t: now_unix,
            n: b64::encode(&nonce),
        };
        let payload = b64::encode(serde_json::to_string(&body).expect("plain data").as_bytes());
        let mac = hmac(&self.key, &[b"token\0", payload.as_bytes()]);
        let challenge = hmac(&self.key, &[b"challenge\0", payload.as_bytes()]);
        (format!("{payload}.{}", b64::encode(&mac)), challenge)
    }

    /// The signed-out ceremony a token names, spent here: signed by this
    /// process, for this door, younger than 3 minutes, never answered before.
    /// Spent before the answer is checked, so no token is answered twice.
    pub fn spend_open(
        &mut self,
        token: &str,
        door: Door,
        now_unix: u64,
    ) -> Option<(Open, [u8; 32])> {
        self.spent.retain(|_, until| *until > now_unix);
        let (payload, mac) = token.split_once('.')?;
        let want = hmac(&self.key, &[b"token\0", payload.as_bytes()]);
        if !ct_eq(&b64::decode(mac)?, &want) {
            return None;
        }
        let body: OpenToken = serde_json::from_slice(&b64::decode(payload)?).ok()?;
        let fresh = body.t <= now_unix && now_unix - body.t < CEREMONY.as_secs();
        if body.d != door.as_str() || !fresh || self.spent.contains_key(&body.n) {
            return None;
        }
        self.spent.insert(body.n, body.t + CEREMONY.as_secs());
        let challenge = hmac(&self.key, &[b"challenge\0", payload.as_bytes()]);
        Some((body.w, challenge))
    }

    /// A signed-in session's ceremony: its id and challenge. Each session
    /// keeps four at most; a fifth drops that session's oldest, nobody
    /// else's.
    pub fn ceremony(&mut self, purpose: Purpose, door: Door, now: Instant) -> (String, [u8; 32]) {
        self.sweep(now);
        let session = purpose.session().to_string();
        let mut mine: Vec<(String, Instant)> = self
            .ceremonies
            .iter()
            .filter(|(_, c)| c.purpose.session() == session)
            .map(|(k, c)| (k.clone(), c.created))
            .collect();
        if mine.len() >= MAX_SESSION_CEREMONIES {
            mine.sort_by_key(|(_, t)| *t);
            self.ceremonies.remove(&mine[0].0);
        }
        let id = token();
        let challenge = random_bytes::<32>().expect("the kernel's random source");
        self.ceremonies.insert(
            id.clone(),
            Ceremony {
                purpose,
                challenge,
                created: now,
                door,
            },
        );
        (id, challenge)
    }

    /// The ceremony, used up whether or not it then verifies: a challenge
    /// is never answered twice.
    pub fn take_ceremony(&mut self, id: &str, door: Door, now: Instant) -> Option<Ceremony> {
        let c = self.ceremonies.remove(id)?;
        (c.door == door && now < c.created + CEREMONY).then_some(c)
    }

    fn sweep(&mut self, now: Instant) {
        self.sessions.retain(|_, s| now < s.ends());
        self.ceremonies.retain(|_, c| now < c.created + CEREMONY);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_session_idles_out_and_ages_out() {
        let mut a = Auth::new();
        let t0 = Instant::now();
        let (tok, csrf) = a.start(1, Door::Loopback, "k", t0, 0);
        assert_eq!(csrf.len(), 43);
        let s = a.session(&tok, 1, Door::Loopback, t0 + IDLE / 2).unwrap();
        assert!(s.may_write(t0 + STEP_UP / 2));
        assert!(!s.may_write(t0 + STEP_UP));
        // Touched halfway, so it lasts until halfway plus IDLE.
        assert!(a.session(&tok, 1, Door::Loopback, t0 + IDLE).is_some());
        assert!(a.session(&tok, 1, Door::Loopback, t0 + IDLE * 3).is_none());
        // Gone for good, even if time ran back.
        assert!(a.session(&tok, 1, Door::Loopback, t0).is_none());

        let (tok, _) = a.start(1, Door::Loopback, "k", t0, 0);
        let mut t = t0;
        while t < t0 + MAX_AGE - IDLE {
            t += IDLE / 2;
            assert!(a.session(&tok, 1, Door::Loopback, t).is_some());
        }
        assert!(a.session(&tok, 1, Door::Loopback, t0 + MAX_AGE).is_none());
    }

    #[test]
    fn a_reset_another_door_or_a_removed_passkey_ends_a_session() {
        let mut a = Auth::new();
        let t0 = Instant::now();
        let (tok, _) = a.start(1, Door::Loopback, "k", t0, 0);
        assert!(a.session(&tok, 1, Door::Tailscale, t0).is_none());
        let (tok, _) = a.start(1, Door::Loopback, "k", t0, 0);
        assert!(a.session(&tok, 2, Door::Loopback, t0).is_none());
        assert!(a.session("made-up", 1, Door::Loopback, t0).is_none());
        let (keep, _) = a.start(1, Door::Loopback, "mine", t0, 0);
        let (gone, _) = a.start(1, Door::Loopback, "removed", t0, 0);
        a.end_for_credential("removed");
        assert!(a.session(&gone, 1, Door::Loopback, t0).is_none());
        assert!(a.session(&keep, 1, Door::Loopback, t0).is_some());
    }

    #[test]
    fn a_signed_out_token_works_once_briefly_and_on_its_door() {
        let mut a = Auth::new();
        let (tok, ch) = a.open(Open::Login, Door::Loopback, 1000);
        let (what, c) = a.spend_open(&tok, Door::Loopback, 1010).unwrap();
        assert_eq!((what, c), (Open::Login, ch));
        assert!(a.spend_open(&tok, Door::Loopback, 1011).is_none(), "spent");
        let (tok, _) = a.open(Open::Login, Door::Loopback, 1000);
        assert!(
            a.spend_open(&tok, Door::Loopback, 1000 + CEREMONY.as_secs())
                .is_none(),
            "old"
        );
        let (tok, _) = a.open(Open::Login, Door::Loopback, 1000);
        assert!(
            a.spend_open(&tok, Door::DrivetekConnect, 1001).is_none(),
            "another door"
        );
        assert!(
            a.spend_open(&tok, Door::Loopback, 999).is_none(),
            "from the future"
        );
        let (t1, c1) = a.open(Open::Login, Door::Loopback, 1000);
        let (t2, c2) = a.open(Open::Login, Door::Loopback, 1000);
        assert_ne!((t1, c1), (t2, c2));
    }

    #[test]
    fn a_signed_out_token_cannot_be_forged_or_altered() {
        let mut a = Auth::new();
        let other = Auth::new();
        let (tok, _) = other.open(Open::Login, Door::Loopback, 1000);
        assert!(
            a.spend_open(&tok, Door::Loopback, 1001).is_none(),
            "another key"
        );
        let (tok, _) = a.open(Open::Enroll { u: "x".into() }, Door::Loopback, 1000);
        let (payload, mac) = tok.split_once('.').unwrap();
        let body = String::from_utf8(b64::decode(payload).unwrap()).unwrap();
        let changed = b64::encode(body.replace("\"x\"", "\"y\"").as_bytes());
        assert!(a
            .spend_open(&format!("{changed}.{mac}"), Door::Loopback, 1001)
            .is_none());
        for junk in ["", ".", "a.b", "....", &tok[..tok.len() - 2]] {
            assert!(a.spend_open(junk, Door::Loopback, 1001).is_none(), "{junk}");
        }
        assert!(a.spend_open(&tok, Door::Loopback, 1001).is_some());
    }

    #[test]
    fn the_hmac_matches_pythons() {
        // A 32-byte key, as ours, against a value computed independently
        // (python3 -c 'import hmac,hashlib;print(hmac.new(bytes(range(32)),b"what do ya want for nothing?",hashlib.sha256).hexdigest())').
        let key: [u8; 32] = core::array::from_fn(|i| i as u8);
        let mac = hmac(&key, &[b"what do ya want ", b"for nothing?"]);
        let hex: String = mac.iter().map(|b| format!("{b:02x}")).collect();
        assert_eq!(
            hex,
            "099805f4ac310786968565c098db515cc50862b420ae31e20238312344bed36a"
        );
    }

    #[test]
    fn a_session_keeps_its_own_ceremonies_apart() {
        let mut a = Auth::new();
        let t0 = Instant::now();
        let (tok, _) = a.start(1, Door::Loopback, "k", t0, 0);
        let step = Purpose::StepUp {
            session: tok.clone(),
        };
        let first = a.ceremony(step.clone(), Door::Loopback, t0).0;
        for i in 1..=MAX_SESSION_CEREMONIES {
            a.ceremony(
                step.clone(),
                Door::Loopback,
                t0 + Duration::from_millis(i as u64),
            );
        }
        assert!(
            a.take_ceremony(&first, Door::Loopback, t0).is_none(),
            "its own oldest went"
        );
        let (id, ch) = a.ceremony(step.clone(), Door::Loopback, t0 + Duration::from_secs(1));
        let c = a
            .take_ceremony(&id, Door::Loopback, t0 + Duration::from_secs(1))
            .unwrap();
        assert_eq!(c.challenge, ch);
        assert!(a.take_ceremony(&id, Door::Loopback, t0).is_none(), "once");
        let pending = a
            .ceremony(step.clone(), Door::Loopback, t0 + Duration::from_secs(1))
            .0;
        a.end(&tok);
        assert!(
            a.take_ceremony(&pending, Door::Loopback, t0).is_none(),
            "ended with its session"
        );
        let late = a.ceremony(step, Door::Loopback, t0).0;
        assert!(
            a.take_ceremony(&late, Door::Loopback, t0 + CEREMONY)
                .is_none(),
            "old"
        );
    }

    #[test]
    fn sessions_whose_passkey_is_gone_end() {
        let mut a = Auth::new();
        let t0 = Instant::now();
        let (keep, _) = a.start(1, Door::Loopback, "mine", t0, 0);
        let (gone, _) = a.start(1, Door::Loopback, "removed", t0, 0);
        a.end_unless_known(&["mine"]);
        assert!(a.session(&gone, 1, Door::Loopback, t0).is_none());
        assert!(a.session(&keep, 1, Door::Loopback, t0).is_some());
    }

    #[test]
    fn sessions_are_capped() {
        let mut a = Auth::new();
        let t0 = Instant::now();
        let (first, _) = a.start(1, Door::Loopback, "k", t0, 0);
        for i in 1..=MAX_SESSIONS {
            a.start(
                1,
                Door::Loopback,
                "k",
                t0 + Duration::from_millis(i as u64),
                0,
            );
        }
        assert_eq!(a.session_count(), MAX_SESSIONS);
        assert!(a
            .session(&first, 1, Door::Loopback, t0 + Duration::from_secs(1))
            .is_none());
        a.end_all();
        assert_eq!(a.session_count(), 0);
    }
}
