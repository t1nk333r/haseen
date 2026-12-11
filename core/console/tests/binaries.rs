//! The two binaries as systemd runs them, over a real socket and real TCP
//! (plan 275, Phase 0): the helper refuses peers and verbs it does not know,
//! records refusals, and the web half answers loopback with a known Host
//! only.

use serde_json::{json, Value};
use std::io::{BufRead, BufReader, Read, Write};
use std::net::TcpStream;
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::time::{Duration, Instant};

struct Kill(Child);
impl Drop for Kill {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

fn scratch(name: &str) -> PathBuf {
    let d = std::env::temp_dir().join(format!("haseen-console-it-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&d);
    std::fs::create_dir_all(&d).unwrap();
    d
}

fn uid() -> u32 {
    // SAFETY: getuid has no preconditions.
    unsafe { libc::getuid() }
}

/// Starts the helper on DIR/helper.sock, allowing `allow` (besides root).
fn helper(dir: &Path, allow: Option<u32>) -> (Kill, PathBuf) {
    let sock = dir.join("helper.sock");
    let mut cmd = Command::new(env!("CARGO_BIN_EXE_haseen-console-helper"));
    cmd.arg("--socket")
        .arg(&sock)
        .arg("--state-dir")
        .arg(dir.join("state"))
        .arg("--config-dir")
        .arg(dir.join("etc"));
    if let Some(u) = allow {
        cmd.arg("--allow-uid").arg(u.to_string());
    }
    let child = Kill(cmd.spawn().unwrap());
    let start = Instant::now();
    while UnixStream::connect(&sock).is_err() {
        assert!(
            start.elapsed() < Duration::from_secs(10),
            "helper did not start"
        );
        std::thread::sleep(Duration::from_millis(20));
    }
    (child, sock)
}

fn raw(sock: &Path, line: &[u8]) -> Value {
    let mut s = UnixStream::connect(sock).unwrap();
    s.write_all(line).unwrap();
    let mut reply = String::new();
    BufReader::new(s).read_line(&mut reply).unwrap();
    serde_json::from_str(&reply).unwrap()
}

#[test]
fn helper_answers_known_verbs_and_refuses_the_rest() {
    let dir = scratch("verbs");
    let (_h, sock) = helper(&dir, Some(uid()));

    let status = console::client::call(&sock, "status", json!({})).unwrap();
    assert_eq!(status["claimed"], false);
    assert_eq!(status["verbs"], json!(["status", "audit.tail"]));
    assert_eq!(
        status["doors"],
        json!({ "tailscale": false, "pangolin": false })
    );

    std::fs::create_dir_all(dir.join("etc")).unwrap();
    std::fs::write(dir.join("etc/owner.toml"), "").unwrap();
    assert_eq!(
        console::client::call(&sock, "status", json!({})).unwrap()["claimed"],
        true
    );

    let err = console::client::call(&sock, "exec", json!({ "cmd": "id" })).unwrap_err();
    assert_eq!(err, "unknown verb exec");
    let err = console::client::call(&sock, "status", json!({ "x": 1 })).unwrap_err();
    assert_eq!(err, "bad arguments: unexpected argument");
    assert_eq!(raw(&sock, b"{oops\n")["ok"], false);
    let mut big = vec![b'a'; 70 * 1024];
    big.push(b'\n');
    assert_eq!(raw(&sock, &big)["error"], "request longer than 65536 bytes");

    // Reads are not recorded; every refusal is, with who asked.
    let tail = console::client::call(&sock, "audit.tail", json!({ "n": 10 })).unwrap();
    let entries = tail["entries"].as_array().unwrap();
    let verbs: Vec<&str> = entries
        .iter()
        .map(|e| e["verb"].as_str().unwrap())
        .collect();
    assert_eq!(verbs, ["exec", "status", "-", "-"]);
    assert!(entries
        .iter()
        .all(|e| e["ok"] == false && e["uid"] == uid()));
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn helper_refuses_a_user_it_does_not_allow() {
    if uid() == 0 {
        eprintln!("skip: root is always allowed");
        return;
    }
    let dir = scratch("peer");
    let (_h, sock) = helper(&dir, Some(uid() + 1));
    let err = console::client::call(&sock, "status", json!({})).unwrap_err();
    assert_eq!(err, "this user may not use the helper");
    let log = std::fs::read_to_string(dir.join("state/audit.jsonl")).unwrap();
    let entry: Value = serde_json::from_str(log.lines().last().unwrap()).unwrap();
    assert_eq!(entry["error"], "this user may not use the helper");
    assert_eq!(entry["uid"], uid());
    std::fs::remove_dir_all(&dir).unwrap();
}

fn web(helper_sock: &Path) -> (Kill, String) {
    let mut child = Command::new(env!("CARGO_BIN_EXE_haseen-console"))
        .args(["--listen", "127.0.0.1:0", "--helper"])
        .arg(helper_sock)
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let mut line = String::new();
    BufReader::new(child.stdout.take().unwrap())
        .read_line(&mut line)
        .unwrap();
    let addr = line
        .trim()
        .strip_prefix("listening ")
        .expect("listening line")
        .to_string();
    (Kill(child), addr)
}

fn http(addr: &str, method: &str, path: &str, host: Option<&str>) -> (u16, String, String) {
    let mut s = TcpStream::connect(addr).unwrap();
    s.set_read_timeout(Some(Duration::from_secs(10))).unwrap();
    let mut req = format!("{method} {path} HTTP/1.1\r\nConnection: close\r\n");
    if let Some(h) = host {
        req.push_str(&format!("Host: {h}\r\n"));
    }
    req.push_str("Content-Length: 0\r\n\r\n");
    s.write_all(req.as_bytes()).unwrap();
    let mut out = String::new();
    s.read_to_string(&mut out).unwrap();
    let (head, body) = out.split_once("\r\n\r\n").unwrap();
    let code = head.split(' ').nth(1).unwrap().parse().unwrap();
    (code, head.to_ascii_lowercase(), body.to_string())
}

fn http_raw(addr: &str, request: &str) -> u16 {
    let mut s = TcpStream::connect(addr).unwrap();
    s.set_read_timeout(Some(Duration::from_secs(10))).unwrap();
    s.write_all(request.as_bytes()).unwrap();
    let mut out = String::new();
    s.read_to_string(&mut out).unwrap();
    out.split(' ').nth(1).unwrap().parse().unwrap()
}

#[test]
fn helper_drops_a_client_that_trickles() {
    let dir = scratch("trickle");
    let (_h, sock) = helper(&dir, Some(uid()));
    let start = Instant::now();
    let mut slow = UnixStream::connect(&sock).unwrap();
    // One byte a second: every read finishes in time, the request never does.
    let trickler = std::thread::spawn(move || {
        for _ in 0..20 {
            if slow.write_all(b" ").is_err() {
                break;
            }
            std::thread::sleep(Duration::from_secs(1));
        }
    });
    std::thread::sleep(Duration::from_millis(200));
    let status = console::client::call(&sock, "status", json!({}));
    assert!(status.is_ok(), "{status:?}");
    let waited = start.elapsed();
    assert!(
        waited < Duration::from_secs(9),
        "the helper was held for {waited:?}"
    );
    trickler.join().unwrap();
    let log = std::fs::read_to_string(dir.join("state/audit.jsonl")).unwrap();
    assert!(log.contains("request not sent within 5 s"));
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn helper_is_not_held_by_a_queue_of_silent_clients() {
    let dir = scratch("queue");
    let (_h, sock) = helper(&dir, Some(uid()));
    // Each one connects and sends nothing; before, each held the helper 5 s.
    let silent: Vec<UnixStream> = (0..6)
        .map(|_| UnixStream::connect(&sock).unwrap())
        .collect();
    std::thread::sleep(Duration::from_millis(200));
    let start = Instant::now();
    assert!(console::client::call(&sock, "status", json!({})).is_ok());
    let waited = start.elapsed();
    assert!(
        waited < Duration::from_secs(2),
        "waited {waited:?} behind silent clients"
    );
    drop(silent);
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn web_answers_loopback_with_a_known_host_only() {
    let dir = scratch("web");
    let (_h, sock) = helper(&dir, Some(uid()));
    let (_w, addr) = web(&sock);
    let port = addr.rsplit(':').next().unwrap();
    let localhost = format!("localhost:{port}");

    let (code, head, body) = http(&addr, "GET", "/", Some(&addr));
    assert_eq!(code, 200);
    assert!(head.contains("content-security-policy: default-src 'none'"));
    assert!(head.contains("x-frame-options: deny"));
    assert!(head.contains("cache-control: no-store"));
    assert!(body.contains("haseen console"));
    assert!(body.contains("not claimed"));
    assert!(body.contains("audit.tail"), "the helper's verbs are listed");

    assert_eq!(http(&addr, "GET", "/console.css", Some(&localhost)).0, 200);
    assert_eq!(http(&addr, "GET", "/healthz", Some(&localhost)).0, 200);
    assert_eq!(http(&addr, "GET", "/nope", Some(&localhost)).0, 404);

    // DNS rebinding: another site's name pointed at 127.0.0.1.
    let (code, head, _) = http(&addr, "GET", "/", Some(&format!("evil.example:{port}")));
    assert_eq!(code, 403);
    assert!(
        head.contains("content-security-policy"),
        "refusals carry the headers too"
    );
    assert_eq!(
        http(&addr, "GET", "/", None).0,
        403,
        "no Host names nothing the console answers to"
    );
    // Two Host headers, or an absolute-form target naming another host.
    let two = format!(
        "GET / HTTP/1.1\r\nHost: {localhost}\r\nHost: evil.example\r\nConnection: close\r\n\r\n"
    );
    assert_eq!(http_raw(&addr, &two), 403);
    let absolute = format!(
        "GET http://evil.example/ HTTP/1.1\r\nHost: {localhost}\r\nConnection: close\r\n\r\n"
    );
    assert_eq!(http_raw(&addr, &absolute), 403);
    let (code, head, _) = http(&addr, "POST", "/", Some(&localhost));
    assert_eq!(code, 405);
    assert!(head.contains("allow: get, head"));
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn web_says_when_the_helper_is_missing() {
    let dir = scratch("nohelper");
    let (_w, addr) = web(&dir.join("absent.sock"));
    let (code, _, body) = http(&addr, "GET", "/", Some(&addr));
    assert_eq!(code, 200);
    assert!(body.contains("helper not reachable"));
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn web_needs_an_address() {
    let out = Command::new(env!("CARGO_BIN_EXE_haseen-console"))
        .output()
        .unwrap();
    assert_eq!(out.status.code(), Some(2));
    assert!(String::from_utf8_lossy(&out.stderr).contains("no socket from systemd and no --listen"));
}

#[test]
fn web_refuses_to_listen_off_loopback() {
    let out = Command::new(env!("CARGO_BIN_EXE_haseen-console"))
        .args(["--listen", "0.0.0.0:0"])
        .output()
        .unwrap();
    assert_eq!(out.status.code(), Some(2));
    assert!(String::from_utf8_lossy(&out.stderr).contains("not a loopback address"));
}

#[test]
fn both_report_their_version() {
    for bin in [
        env!("CARGO_BIN_EXE_haseen-console"),
        env!("CARGO_BIN_EXE_haseen-console-helper"),
    ] {
        let out = Command::new(bin).arg("--version").output().unwrap();
        assert!(out.status.success());
        assert_eq!(
            String::from_utf8_lossy(&out.stdout).trim(),
            console::VERSION
        );
    }
}
