//! The helper's audit log: one JSON object per line in
//! `<state dir>/audit.jsonl` (0600, root), appended and never rewritten.
//!
//! Every verb that changes the machine is recorded, and so is every refusal
//! (a peer that may not ask, an unknown verb, a malformed request), so the
//! owner sees attempts as well as changes. Each entry is also written to
//! stderr, which systemd sends to the journal, where the console's own user
//! cannot delete it.
//!
//! A peer that may ask could otherwise flood the file with refusals until
//! rotation pushed the changes out (plan 275's review): refusals are capped
//! at `REFUSALS_PER_MINUTE` for each user, the rest counted in one line that
//! names the user, while changes are always written. A count is written as
//! soon as anything else is recorded or read after its minute. The file
//! moves to `.1` at `MAX_BYTES`, `.1` to `.2` and so on; `GENERATIONS` old
//! files are kept. The helper reads requests on several threads, so the
//! state sits behind one lock, which also keeps rotation and appends whole.

use serde_json::{json, Value};
use std::collections::HashMap;
use std::fs::{self, File, OpenOptions};
use std::io::{self, BufRead, BufReader, Write};
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};
use std::sync::{Mutex, MutexGuard};
use std::time::{Duration, Instant};

use crate::sys::{now_rfc3339, Peer};

pub const MAX_BYTES: u64 = 8 * 1024 * 1024;
pub const GENERATIONS: u32 = 3;
pub const REFUSALS_PER_MINUTE: u32 = 30;
const WINDOW: Duration = Duration::from_secs(60);
/// The key for a refusal whose peer is not known.
const NO_UID: u32 = u32::MAX;

struct Window {
    start: Instant,
    recorded: u32,
    dropped: u32,
}

pub struct Audit {
    path: PathBuf,
    windows: Mutex<HashMap<u32, Window>>,
    /// Entries also go to stderr (the journal); tests turn it off.
    echo: bool,
}

impl Audit {
    pub fn new(state_dir: &Path) -> Audit {
        Audit {
            path: state_dir.join("audit.jsonl"),
            windows: Mutex::new(HashMap::new()),
            echo: true,
        }
    }

    /// An audit log that does not echo to stderr (unit tests).
    pub fn quiet(state_dir: &Path) -> Audit {
        Audit {
            echo: false,
            ..Audit::new(state_dir)
        }
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    fn lock(&self) -> MutexGuard<'_, HashMap<u32, Window>> {
        // A panic while holding it leaves nothing half-done worth refusing.
        self.windows.lock().unwrap_or_else(|e| e.into_inner())
    }

    /// Records a verb that changed the machine, or tried to and failed.
    /// Never rate-limited; any pending counts are written first.
    pub fn change(&self, peer: Option<Peer>, verb: &str, error: Option<&str>) -> io::Result<()> {
        self.change_with(peer, verb, error, None)
    }

    /// A change with a short detail the dashboard shows beside it: the door
    /// a sign-in came through, the kind of code made.
    pub fn change_with(
        &self,
        peer: Option<Peer>,
        verb: &str,
        error: Option<&str>,
        detail: Option<&str>,
    ) -> io::Result<()> {
        let mut w = self.lock();
        self.flush(&mut w, None)?;
        let mut e = entry(peer, verb, error);
        if let Some(d) = detail {
            e["detail"] = json!(d);
        }
        self.append(&e)
    }

    /// Records a refusal, unless this user's minute already holds
    /// REFUSALS_PER_MINUTE of them; those are counted instead.
    pub fn refusal(&self, peer: Option<Peer>, verb: &str, why: &str) -> io::Result<()> {
        self.refusal_at(Instant::now(), peer, verb, why)
    }

    fn refusal_at(
        &self,
        now: Instant,
        peer: Option<Peer>,
        verb: &str,
        why: &str,
    ) -> io::Result<()> {
        let mut w = self.lock();
        self.flush(&mut w, Some(now))?;
        let uid = peer.map_or(NO_UID, |p| p.uid);
        let win = w.entry(uid).or_insert(Window {
            start: now,
            recorded: 0,
            dropped: 0,
        });
        if win.recorded >= REFUSALS_PER_MINUTE {
            win.dropped += 1;
            return Ok(());
        }
        win.recorded += 1;
        self.append(&entry(peer, verb, Some(why)))
    }

    /// Writes the counts of refusals not recorded one by one: every user's
    /// (`ended` None), or only those whose minute ended by `ended`, which
    /// then start afresh.
    fn flush(&self, w: &mut HashMap<u32, Window>, ended: Option<Instant>) -> io::Result<()> {
        let mut uids: Vec<u32> = w.keys().copied().collect();
        uids.sort_unstable();
        for uid in uids {
            let over = ended.is_none_or(|now| now.duration_since(w[&uid].start) >= WINDOW);
            if !over {
                continue;
            }
            let dropped = std::mem::take(&mut w.get_mut(&uid).expect("listed").dropped);
            if dropped > 0 {
                let who = if uid == NO_UID {
                    json!(null)
                } else {
                    json!(uid)
                };
                let mut e = json!({
                    "time": now_rfc3339(),
                    "verb": "-",
                    "ok": false,
                    "error": format!("{dropped} more refusals in that minute, not recorded one by one"),
                });
                if uid != NO_UID {
                    e["uid"] = who;
                }
                self.append(&e)?;
            }
            if ended.is_some() {
                w.remove(&uid);
            }
        }
        Ok(())
    }

    fn rotate(&self) -> io::Result<()> {
        let name = |n: u32| {
            let mut p = self.path.clone().into_os_string();
            p.push(format!(".{n}"));
            PathBuf::from(p)
        };
        for n in (1..GENERATIONS).rev() {
            match fs::rename(name(n), name(n + 1)) {
                Err(e) if e.kind() != io::ErrorKind::NotFound => return Err(e),
                _ => {}
            }
        }
        fs::rename(&self.path, name(1))
    }

    fn append(&self, entry: &Value) -> io::Result<()> {
        let mut line = entry.to_string();
        line.push('\n');
        if self.echo {
            eprint!("audit: {line}");
        }
        if fs::metadata(&self.path)
            .map(|m| m.len() >= MAX_BYTES)
            .unwrap_or(false)
        {
            self.rotate()?;
        }
        let mut f = OpenOptions::new()
            .create(true)
            .append(true)
            .mode(0o600)
            .open(&self.path)?;
        // One write per entry: O_APPEND keeps a line whole.
        f.write_all(line.as_bytes())
    }

    /// The newest `n` entries, oldest first. Lines that are not JSON or not
    /// UTF-8 (a torn write after a crash) are skipped; any other read error
    /// ends the read with that error.
    pub fn tail(&self, n: usize) -> io::Result<Vec<Value>> {
        {
            let mut w = self.lock();
            self.flush(&mut w, Some(Instant::now()))?;
        }
        let f = match File::open(&self.path) {
            Ok(f) => f,
            Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(Vec::new()),
            Err(e) => return Err(e),
        };
        let mut ring = std::collections::VecDeque::with_capacity(n + 1);
        let mut reader = BufReader::new(f);
        let mut buf = Vec::new();
        loop {
            buf.clear();
            if reader.read_until(b'\n', &mut buf)? == 0 {
                break;
            }
            if let Ok(v) = serde_json::from_slice::<Value>(&buf) {
                ring.push_back(v);
                if ring.len() > n {
                    ring.pop_front();
                }
            }
        }
        Ok(ring.into_iter().collect())
    }
}

fn entry(peer: Option<Peer>, verb: &str, error: Option<&str>) -> Value {
    let mut e = json!({
        "time": now_rfc3339(),
        "verb": verb,
        "ok": error.is_none(),
    });
    if let Some(p) = peer {
        e["uid"] = json!(p.uid);
        e["pid"] = json!(p.pid);
    }
    if let Some(why) = error {
        e["error"] = json!(why);
    }
    e
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::PermissionsExt;

    fn tmpdir(name: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!(
            "haseen-console-audit-{name}-{}",
            std::process::id()
        ));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn records_and_tails() {
        let d = tmpdir("tail");
        let a = Audit::quiet(&d);
        assert!(a.tail(5).unwrap().is_empty());
        let peer = Peer {
            pid: 7,
            uid: 1000,
            gid: 1000,
        };
        a.change(Some(peer), "v0", None).unwrap();
        a.change(Some(peer), "v1", None).unwrap();
        a.refusal(Some(peer), "v2", "no").unwrap();
        a.change(Some(peer), "v3", None).unwrap();
        let t = a.tail(3).unwrap();
        assert_eq!(t.len(), 3);
        assert_eq!(t[0]["verb"], "v1");
        assert_eq!(t[1]["ok"], false);
        assert_eq!(t[1]["error"], "no");
        assert_eq!(t[2]["uid"], 1000);
        let mode = fs::metadata(a.path()).unwrap().permissions().mode() & 0o777;
        assert_eq!(mode, 0o600);
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn skips_torn_lines() {
        let d = tmpdir("torn");
        fs::write(
            d.join("audit.jsonl"),
            b"{\"verb\":\"a\"}\n{\"ver\n\xff\xfe\n{\"verb\":\"b\"}\n",
        )
        .unwrap();
        let t = Audit::quiet(&d).tail(10).unwrap();
        assert_eq!(t.len(), 2);
        assert_eq!(t[1]["verb"], "b");
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn a_read_error_ends_the_tail() {
        let d = tmpdir("eisdir");
        fs::create_dir(d.join("audit.jsonl")).unwrap();
        assert!(Audit::quiet(&d).tail(10).is_err());
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn rotates_keeping_generations() {
        let d = tmpdir("rotate");
        let a = Audit::quiet(&d);
        for round in 0..(GENERATIONS + 2) {
            File::create(a.path()).unwrap().set_len(MAX_BYTES).unwrap();
            a.change(None, &format!("after{round}"), None).unwrap();
        }
        for n in 1..=GENERATIONS {
            assert!(
                d.join(format!("audit.jsonl.{n}")).exists(),
                "generation {n}"
            );
        }
        assert!(!d.join(format!("audit.jsonl.{}", GENERATIONS + 1)).exists());
        assert_eq!(a.tail(5).unwrap().len(), 1);
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn refusals_are_capped_and_counted_changes_are_not() {
        let d = tmpdir("flood");
        let a = Audit::quiet(&d);
        let t0 = Instant::now();
        let noisy = Peer {
            pid: 1,
            uid: 960,
            gid: 960,
        };
        let other = Peer {
            pid: 2,
            uid: 1000,
            gid: 1000,
        };
        for _ in 0..1000 {
            a.refusal_at(t0, Some(noisy), "-", "bad").unwrap();
        }
        // Another user's refusals have their own budget.
        a.refusal_at(t0, Some(other), "-", "mine").unwrap();
        a.change(None, "ssh.disable", None).unwrap();
        let all = a.tail(2000).unwrap();
        assert_eq!(all.len() as u32, REFUSALS_PER_MINUTE + 3);
        assert_eq!(all[REFUSALS_PER_MINUTE as usize]["error"], "mine");
        let summary = &all[REFUSALS_PER_MINUTE as usize + 1];
        assert_eq!(summary["uid"], 960, "the count names the user");
        assert!(summary["error"]
            .as_str()
            .unwrap()
            .starts_with(&format!("{} more refusals", 1000 - REFUSALS_PER_MINUTE)));
        assert_eq!(all.last().unwrap()["verb"], "ssh.disable");
        // A new minute records refusals again.
        a.refusal_at(t0 + WINDOW, Some(noisy), "-", "again")
            .unwrap();
        assert_eq!(a.tail(1).unwrap()[0]["error"], "again");
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn a_count_is_written_when_its_minute_has_passed_and_the_log_is_read() {
        let d = tmpdir("late");
        let a = Audit::quiet(&d);
        let long_ago = Instant::now() - WINDOW - Duration::from_secs(1);
        for _ in 0..(REFUSALS_PER_MINUTE + 5) {
            a.refusal_at(long_ago, None, "-", "bad").unwrap();
        }
        let last = a.tail(1).unwrap();
        assert!(last[0]["error"]
            .as_str()
            .unwrap()
            .starts_with("5 more refusals"));
        fs::remove_dir_all(&d).unwrap();
    }
}
