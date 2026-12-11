//! The helper's wire protocol: one JSON request line in, one JSON response
//! line out, then the connection closes (plan 275).
//!
//! The helper runs as root, so this module is its whole attack surface. A
//! request names one verb from a fixed table and gives typed arguments; there
//! is no generic "run" verb, nothing is ever passed to a shell, and anything
//! the table does not name is refused before it reaches any code that acts.

use serde::Deserialize;
use serde_json::{Map, Value};

/// The longest request line the helper reads, newline included. Phase 0's
/// verbs take a few bytes; later ones (a share, an environment file) stay far
/// below this.
pub const MAX_REQUEST: usize = 64 * 1024;

/// The most audit entries `audit.tail` returns.
pub const MAX_TAIL: u64 = 200;

/// Every verb the helper knows, in the order `status` lists them.
pub const VERBS: &[&str] = &["status", "audit.tail"];

/// A request the helper accepted: the verb and its checked arguments.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Verb {
    /// What the dashboard shows: versions, host name, claimed, doors.
    Status,
    /// The newest `n` audit entries, oldest first.
    AuditTail { n: u64 },
}

impl Verb {
    /// The verb's wire name, as it is written to the audit log.
    pub fn name(&self) -> &'static str {
        match self {
            Verb::Status => "status",
            Verb::AuditTail { .. } => "audit.tail",
        }
    }

    /// A verb that changes the machine. Every one is written to the audit
    /// log; reads are not, or the dashboard's own page loads would bury the
    /// entries that matter. Phase 0 has none yet: SSH (plan 276) adds the
    /// first.
    pub fn changes_state(&self) -> bool {
        match self {
            Verb::Status | Verb::AuditTail { .. } => false,
        }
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
        other => Err(ProtoError::UnknownVerb(other.to_string())),
    }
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
    fn only_reads_so_far() {
        assert!(VERBS.iter().all(|v| {
            let line = format!(r#"{{"verb":"{v}"}}"#);
            !parse_request(line.as_bytes()).unwrap().changes_state()
        }));
    }

    #[test]
    fn printable_cuts_and_cleans() {
        assert_eq!(printable(&"x".repeat(100)).len(), 64);
        assert_eq!(printable("a\nb\x1b"), "a?b?");
    }
}
