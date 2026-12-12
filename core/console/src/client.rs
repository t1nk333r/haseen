//! Asking the helper: what haseen-console (and tests) use.

use serde_json::{json, Value};
use std::io::{BufRead, BufReader, Read, Write};
use std::os::unix::net::UnixStream;
use std::path::Path;
use std::time::Duration;

/// The longest answer read back. The largest, `audit.tail` at its limit of
/// 200 entries, stays far below it.
const MAX_REPLY: u64 = 1024 * 1024;

/// Sends one verb and returns its result, or the helper's refusal (or why it
/// could not be reached) as text. Five seconds for the answer.
pub fn call(socket: &Path, verb: &str, args: Value) -> Result<Value, String> {
    call_within(socket, verb, args, Duration::from_secs(5))
}

/// The same, waiting up to `wait` for the answer: a change runs several
/// commands, each allowed 30 s (plan 276 review, finding 6).
pub fn call_within(
    socket: &Path,
    verb: &str,
    args: Value,
    wait: Duration,
) -> Result<Value, String> {
    let mut stream =
        UnixStream::connect(socket).map_err(|e| format!("helper not reachable: {e}"))?;
    stream
        .set_read_timeout(Some(wait))
        .map_err(|e| e.to_string())?;
    stream
        .set_write_timeout(Some(Duration::from_secs(5)))
        .map_err(|e| e.to_string())?;
    let mut line = json!({ "verb": verb, "args": args }).to_string();
    line.push('\n');
    stream
        .write_all(line.as_bytes())
        .map_err(|e| format!("helper write: {e}"))?;
    let mut reply = Vec::new();
    BufReader::new(stream.take(MAX_REPLY))
        .read_until(b'\n', &mut reply)
        .map_err(|e| format!("helper read: {e}"))?;
    let v: Value = serde_json::from_slice(&reply)
        .map_err(|_| "helper answered something that is not JSON".to_string())?;
    if v["ok"] == true {
        Ok(v["result"].clone())
    } else {
        Err(v["error"].as_str().unwrap_or("helper refused").to_string())
    }
}
