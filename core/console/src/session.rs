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
//! - A ceremony's challenge is random, works once and for 3 minutes. The
//!   ceremonies of signed-out visitors share one budget, and a full budget
//!   refuses new ones rather than dropping one under way; each session has a
//!   small budget of its own, so strangers cannot crowd out the owner's
//!   step-up.
//!
//! There is no lock after failed passkeys (review finding 3): a signature
//! cannot be guessed, so a lock protects nothing and hands any visitor a way
//! to keep the owner out. Failures are recorded, capped, in the audit log.

use crate::b64;
use crate::owner::random_bytes;
use crate::proto::Door;
use std::collections::HashMap;
use std::time::{Duration, Instant};

pub const IDLE: Duration = Duration::from_secs(15 * 60);
pub const MAX_AGE: Duration = Duration::from_secs(12 * 60 * 60);
pub const STEP_UP: Duration = Duration::from_secs(5 * 60);
pub const CEREMONY: Duration = Duration::from_secs(3 * 60);
const MAX_SESSIONS: usize = 32;
/// Sign-ins and enrollments under way from signed-out visitors.
const MAX_OPEN_CEREMONIES: usize = 32;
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

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Purpose {
    /// Enrolling with a one-time code: claim, add or reset. `user_handle`
    /// is the user id the browser is asked to store with the passkey.
    Enroll {
        code: String,
        label: String,
        user_handle: String,
    },
    /// Signing in.
    Login,
    /// A fresh passkey check for a signed-in session that wants to write.
    StepUp { session: String },
    /// One more passkey, from a signed-in session.
    AddPasskey { session: String, label: String },
}

impl Purpose {
    /// The session the ceremony belongs to, if any.
    fn session(&self) -> Option<&str> {
        match self {
            Purpose::StepUp { session } | Purpose::AddPasskey { session, .. } => Some(session),
            Purpose::Enroll { .. } | Purpose::Login => None,
        }
    }
}

#[derive(Debug, Clone)]
pub struct Ceremony {
    pub purpose: Purpose,
    pub challenge: [u8; 32],
    pub created: Instant,
    pub door: Door,
}

#[derive(Default)]
pub struct Auth {
    sessions: HashMap<String, Session>,
    ceremonies: HashMap<String, Ceremony>,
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
        self.ceremonies
            .retain(|_, c| c.purpose.session() != Some(token));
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

    /// A new ceremony: its id and challenge, or None when signed-out
    /// visitors already have as many under way as are allowed.
    pub fn ceremony(
        &mut self,
        purpose: Purpose,
        door: Door,
        now: Instant,
    ) -> Option<(String, [u8; 32])> {
        self.sweep(now);
        match purpose.session().map(str::to_string) {
            None => {
                let open = self
                    .ceremonies
                    .values()
                    .filter(|c| c.purpose.session().is_none())
                    .count();
                if open >= MAX_OPEN_CEREMONIES {
                    return None;
                }
            }
            Some(session) => {
                // The session's own budget: its oldest goes, nobody else's.
                let mut mine: Vec<(String, Instant)> = self
                    .ceremonies
                    .iter()
                    .filter(|(_, c)| c.purpose.session() == Some(session.as_str()))
                    .map(|(k, c)| (k.clone(), c.created))
                    .collect();
                if mine.len() >= MAX_SESSION_CEREMONIES {
                    mine.sort_by_key(|(_, t)| *t);
                    self.ceremonies.remove(&mine[0].0);
                }
            }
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
        Some((id, challenge))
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
    fn a_ceremony_works_once_and_briefly() {
        let mut a = Auth::new();
        let t0 = Instant::now();
        let (id, ch) = a.ceremony(Purpose::Login, Door::Loopback, t0).unwrap();
        let c = a.take_ceremony(&id, Door::Loopback, t0).unwrap();
        assert_eq!(c.challenge, ch);
        assert!(a.take_ceremony(&id, Door::Loopback, t0).is_none());
        let (id, _) = a.ceremony(Purpose::Login, Door::Loopback, t0).unwrap();
        assert!(a
            .take_ceremony(&id, Door::Loopback, t0 + CEREMONY)
            .is_none());
        let (id, _) = a.ceremony(Purpose::Login, Door::Loopback, t0).unwrap();
        assert!(a.take_ceremony(&id, Door::Pangolin, t0).is_none());
        let (_, c1) = a.ceremony(Purpose::Login, Door::Loopback, t0).unwrap();
        let (_, c2) = a.ceremony(Purpose::Login, Door::Loopback, t0).unwrap();
        assert_ne!(c1, c2);
    }

    #[test]
    fn strangers_cannot_crowd_out_a_ceremony_under_way() {
        let mut a = Auth::new();
        let t0 = Instant::now();
        let (owners, _) = a.ceremony(Purpose::Login, Door::Loopback, t0).unwrap();
        let (tok, _) = a.start(1, Door::Loopback, "k", t0, 0);
        let step = Purpose::StepUp {
            session: tok.clone(),
        };
        let (step_id, _) = a.ceremony(step.clone(), Door::Loopback, t0).unwrap();
        // The open budget fills up and refuses; nothing under way is lost.
        let mut n = 1;
        while a.ceremony(Purpose::Login, Door::Loopback, t0).is_some() {
            n += 1;
        }
        assert_eq!(n, MAX_OPEN_CEREMONIES);
        assert!(
            a.ceremony(step.clone(), Door::Loopback, t0).is_some(),
            "a session's own budget is apart"
        );
        assert!(a.take_ceremony(&owners, Door::Loopback, t0).is_some());
        assert!(a.take_ceremony(&step_id, Door::Loopback, t0).is_some());
        // A session's own budget drops its own oldest.
        let first = a.ceremony(step.clone(), Door::Loopback, t0).unwrap().0;
        for i in 1..=MAX_SESSION_CEREMONIES {
            a.ceremony(
                step.clone(),
                Door::Loopback,
                t0 + Duration::from_millis(i as u64),
            );
        }
        assert!(a.take_ceremony(&first, Door::Loopback, t0).is_none());
        // Ending the session ends its ceremonies.
        let pending = a
            .ceremony(step.clone(), Door::Loopback, t0 + Duration::from_secs(1))
            .unwrap()
            .0;
        a.end(&tok);
        assert!(a.take_ceremony(&pending, Door::Loopback, t0).is_none());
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
