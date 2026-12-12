//! haseen-console — the console's web half (plan 275), run by
//! haseen-console.service as the unprivileged user haseen-console.
//!
//! systemd binds 127.0.0.1:8743 itself (haseen-console.socket) at boot and
//! keeps it across restarts, so no other local user can take the port while
//! this process is not running (plan 275's review); `--listen` binds one
//! instead (tests). Phase 0 answers on loopback only and refuses to start on
//! anything else: the network doors (Tailscale, Pangolin) come with their
//! identity checks or not at all. On start it prints `listening ADDRESS`
//! (tests read the port when they ask for port 0).
//!
//! `haseen-console call VERB [JSON]` asks the helper one thing and prints
//! the answer: `haseen console claim` runs it as root.
//!
//! Sign-in (part 2): the owner's passkeys are checked here, against the
//! public keys the helper keeps; sessions live in this process's memory.
//! Every write is a JSON POST from the console's own page with the
//! session's CSRF token, and one that changes something needs a passkey
//! check from the last five minutes.

use bytes::Bytes;
use console::proto::Event;
use console::session::{Auth, Open, Purpose, Session};
use console::ui::{self, Frame, SessionView};
use console::web::{self, DoorSite, Refusal};
use console::{b64, webauthn};
use http_body_util::{BodyExt, Full, Limited};
use hyper::body::Incoming;
use hyper::header::{HeaderValue, CONTENT_TYPE, COOKIE, HOST, LOCATION, ORIGIN, SET_COOKIE};
use hyper::server::conn::http1;
use hyper::service::service_fn;
use hyper::{Request, Response, StatusCode};
use hyper_util::rt::{TokioIo, TokioTimer};
use serde_json::{json, Value};
use std::convert::Infallible;
use std::io::Write;
use std::net::SocketAddr;
use std::path::PathBuf;
use std::process::ExitCode;
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::{Duration, Instant};
use tokio::net::TcpListener;
use tokio::sync::Semaphore;

const USAGE: &str = "usage: haseen-console [--listen 127.0.0.1:PORT] [--helper SOCKET] | call VERB [JSON] [--helper SOCKET] | --version";
/// Open connections at once; more wait for a free slot.
const MAX_CONNECTIONS: usize = 64;
/// The longest a connection stays open, keep-alive included, so idle ones
/// free their slots.
const CONNECTION_LIMIT: Duration = Duration::from_secs(30);
/// The largest request body: a passkey's answer is a few kilobytes.
const MAX_BODY: usize = 64 * 1024;
/// How long the browser waits for the owner at the passkey dialog.
const DIALOG_MS: u64 = 120_000;

struct State {
    allowed_hosts: Vec<String>,
    helper: PathBuf,
    site: DoorSite,
    auth: Mutex<Auth>,
}

impl State {
    fn auth(&self) -> MutexGuard<'_, Auth> {
        self.auth.lock().unwrap_or_else(|e| e.into_inner())
    }
}

const DEFAULT_HELPER: &str = "/run/haseen-console/helper.sock";

fn main() -> ExitCode {
    // Taken before anything else runs: it clears systemd's variables.
    let passed = console::sys::systemd_fds();
    let mut listen: Option<SocketAddr> = None;
    let mut helper = PathBuf::from(DEFAULT_HELPER);
    let mut args = std::env::args().skip(1).peekable();
    if args.peek().map(String::as_str) == Some("call") {
        args.next();
        return call(args.collect());
    }
    while let Some(arg) = args.next() {
        let step = match arg.as_str() {
            "--version" | "-version" => {
                println!("{}", console::VERSION);
                return ExitCode::SUCCESS;
            }
            "--listen" => args
                .next()
                .ok_or("--listen needs an address".to_string())
                .and_then(|v| {
                    v.parse()
                        .map(|a| listen = Some(a))
                        .map_err(|_| format!("--listen {v}: not ADDRESS:PORT"))
                }),
            "--helper" => args
                .next()
                .ok_or("--helper needs a path".to_string())
                .map(|v| helper = v.into()),
            _ => Err(USAGE.to_string()),
        };
        if let Err(e) = step {
            eprintln!("haseen-console: {e}");
            return ExitCode::from(2);
        }
    }
    // systemd passes 127.0.0.1:8743 and [::1]:8743; a test binds one.
    let listeners: Vec<std::net::TcpListener> = match (passed.is_empty(), listen) {
        (false, None) => passed
            .into_iter()
            .map(std::net::TcpListener::from)
            .collect(),
        (true, Some(addr)) if !addr.ip().is_loopback() => {
            eprintln!("haseen-console: {addr} is not a loopback address; the console has no network door yet");
            return ExitCode::from(2);
        }
        (true, Some(addr)) => match std::net::TcpListener::bind(addr) {
            Ok(l) => vec![l],
            Err(e) => {
                eprintln!("haseen-console: bind {addr}: {e}");
                return ExitCode::FAILURE;
            }
        },
        (false, Some(_)) => {
            eprintln!("haseen-console: --listen and sockets from systemd; give one");
            return ExitCode::from(2);
        }
        (true, None) => {
            eprintln!("haseen-console: no socket from systemd and no --listen");
            return ExitCode::from(2);
        }
    };
    let mut bound = Vec::new();
    for l in &listeners {
        match l.local_addr() {
            Ok(a) if a.ip().is_loopback() => bound.push(a),
            Ok(a) => {
                eprintln!("haseen-console: {a} is not a loopback address; the console has no network door yet");
                return ExitCode::from(2);
            }
            Err(e) => {
                eprintln!("haseen-console: a listening socket is not TCP: {e}");
                return ExitCode::from(2);
            }
        }
    }
    // One port for both loopback addresses: one origin, `localhost:PORT`.
    if bound.iter().any(|a| a.port() != bound[0].port()) {
        eprintln!("haseen-console: the loopback sockets are on different ports");
        return ExitCode::from(2);
    }
    let rt = match tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
    {
        Ok(rt) => rt,
        Err(e) => {
            eprintln!("haseen-console: {e}");
            return ExitCode::FAILURE;
        }
    };
    match rt.block_on(serve(listeners, bound[0], helper)) {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("haseen-console: {e}");
            ExitCode::FAILURE
        }
    }
}

/// `call VERB [JSON] [--helper SOCKET]`: one request, the result printed as
/// JSON; a refusal goes to stderr with status 1.
fn call(args: Vec<String>) -> ExitCode {
    let mut helper = PathBuf::from(DEFAULT_HELPER);
    let mut rest = Vec::new();
    let mut it = args.into_iter();
    while let Some(a) = it.next() {
        if a == "--helper" {
            match it.next() {
                Some(p) => helper = p.into(),
                None => {
                    eprintln!("haseen-console: --helper needs a path");
                    return ExitCode::from(2);
                }
            }
        } else {
            rest.push(a);
        }
    }
    let (verb, args) = match rest.as_slice() {
        [verb] => (verb.clone(), json!({})),
        [verb, args] => match serde_json::from_str::<Value>(args) {
            Ok(v @ Value::Object(_)) => (verb.clone(), v),
            _ => {
                eprintln!("haseen-console: the arguments are not a JSON object");
                return ExitCode::from(2);
            }
        },
        _ => {
            eprintln!("{USAGE}");
            return ExitCode::from(2);
        }
    };
    match console::client::call(&helper, &verb, args) {
        Ok(v) => {
            println!("{v}");
            ExitCode::SUCCESS
        }
        Err(e) => {
            eprintln!("haseen-console: {e}");
            ExitCode::FAILURE
        }
    }
}

async fn serve(
    listeners: Vec<std::net::TcpListener>,
    bound: SocketAddr,
    helper: PathBuf,
) -> std::io::Result<()> {
    let mut accepting = Vec::new();
    for l in listeners {
        l.set_nonblocking(true)?;
        accepting.push(TcpListener::from_std(l)?);
    }
    println!("listening {bound}");
    let _ = std::io::stdout().flush();
    let state = Arc::new(State {
        allowed_hosts: web::allowed_hosts(bound),
        helper,
        site: web::loopback_site(bound),
        auth: Mutex::new(Auth::new()),
    });
    let slots = Arc::new(Semaphore::new(MAX_CONNECTIONS));
    let stop = tokio::signal::ctrl_c();
    tokio::pin!(stop);
    let mut term = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())?;
    loop {
        let permit = tokio::select! {
            p = slots.clone().acquire_owned() => p.expect("semaphore is never closed"),
            _ = &mut stop => return Ok(()),
            _ = term.recv() => return Ok(()),
        };
        let (stream, peer) = tokio::select! {
            r = accept_any(&accepting) => match r {
                Ok(c) => c,
                Err(e) => {
                    eprintln!("haseen-console: accept: {e}");
                    tokio::time::sleep(Duration::from_millis(100)).await;
                    continue;
                }
            },
            _ = &mut stop => return Ok(()),
            _ = term.recv() => return Ok(()),
        };
        let state = state.clone();
        tokio::spawn(async move {
            let svc = service_fn(move |req| answer(req, peer, state.clone()));
            let conn = http1::Builder::new()
                .timer(TokioTimer::new())
                .header_read_timeout(Duration::from_secs(10))
                .serve_connection(TokioIo::new(stream), svc);
            // A connection that stalls after its headers, or idles in
            // keep-alive, is cut off too.
            let _ = tokio::time::timeout(CONNECTION_LIMIT, conn).await;
            drop(permit);
        });
    }
}

/// The next connection on any of the listeners.
async fn accept_any(
    listeners: &[TcpListener],
) -> std::io::Result<(tokio::net::TcpStream, SocketAddr)> {
    std::future::poll_fn(|cx| {
        for l in listeners {
            if let std::task::Poll::Ready(r) = l.poll_accept(cx) {
                return std::task::Poll::Ready(r);
            }
        }
        std::task::Poll::Pending
    })
    .await
}

type Res = Response<Full<Bytes>>;

fn respond(status: u16, content_type: &str, body: impl Into<Bytes>) -> Res {
    let mut res = Response::new(Full::new(body.into()));
    *res.status_mut() = StatusCode::from_u16(status).unwrap_or(StatusCode::INTERNAL_SERVER_ERROR);
    let h = res.headers_mut();
    h.insert(
        CONTENT_TYPE,
        HeaderValue::from_str(content_type).expect("static content type"),
    );
    for (k, v) in web::SECURITY_HEADERS {
        h.insert(*k, HeaderValue::from_static(v));
    }
    res
}

fn html(body: String) -> Res {
    respond(200, "text/html; charset=utf-8", body)
}

fn redirect(to: &str) -> Res {
    let mut res = respond(303, "text/plain; charset=utf-8", "");
    if let Ok(v) = HeaderValue::from_str(to) {
        res.headers_mut().insert(LOCATION, v);
    }
    res
}

fn api(status: u16, body: Value) -> Res {
    respond(status, "application/json", body.to_string())
}

fn api_error(status: u16, why: &str) -> Res {
    api(status, json!({ "error": why }))
}

fn with_cookie(mut res: Res, cookie: &str) -> Res {
    if let Ok(v) = HeaderValue::from_str(cookie) {
        res.headers_mut().append(SET_COOKIE, v);
    }
    res
}

/// One helper verb, off the async thread (the socket is blocking).
async fn helper(state: &State, verb: &'static str, args: Value) -> Result<Value, String> {
    let path = state.helper.clone();
    tokio::task::spawn_blocking(move || console::client::call(&path, verb, args))
        .await
        .unwrap_or_else(|_| Err("helper call failed".into()))
}

/// Records a sign-in event; a log that cannot be written is said on stderr
/// (the journal) and does not stop the sign-in.
async fn record(state: &State, event: Event) {
    let name = match event {
        Event::Login => "login",
        Event::LoginFailed => "login.failed",
        Event::Logout => "logout",
    };
    let args = json!({ "event": name, "door": state.site.door.as_str() });
    if let Err(e) = helper(state, "event.record", args).await {
        eprintln!("haseen-console: audit: {e}");
    }
}

fn header(req: &Request<Incoming>, name: impl hyper::header::AsHeaderName) -> Option<&str> {
    req.headers().get(name).and_then(|v| v.to_str().ok())
}

/// The signed-in session one of the request's cookies names, if one is
/// live. Sessions signed in with a passkey the owner no longer has end
/// here, however the passkey went (part 2 re-check, finding 4).
fn session_of(state: &State, req: &Request<Incoming>, owner: &Value) -> Option<(String, Session)> {
    let generation = owner["generation"].as_u64().unwrap_or(0);
    let known: Vec<&str> = owner["passkeys"]
        .as_array()
        .map(|ps| ps.iter().filter_map(|p| p["id"].as_str()).collect())
        .unwrap_or_default();
    let cookies: Vec<&str> = req
        .headers()
        .get_all(COOKIE)
        .iter()
        .filter_map(|v| v.to_str().ok())
        .collect();
    let now = Instant::now();
    let mut auth = state.auth();
    auth.end_unless_known(&known);
    web::cookie_values(&cookies, web::cookie_name(&state.site))
        .into_iter()
        .find_map(|token| {
            auth.session(&token, generation, state.site.door, now)
                .map(|s| (token, s))
        })
}

async fn answer(
    req: Request<Incoming>,
    peer: SocketAddr,
    state: Arc<State>,
) -> Result<Res, Infallible> {
    // A Host that is not text cannot match; it still counts as one.
    let hosts: Vec<&str> = req
        .headers()
        .get_all(HOST)
        .iter()
        .map(|h| h.to_str().unwrap_or("\u{0}"))
        .collect();
    let authority = req.uri().authority().map(|a| a.as_str());
    if let Err(r) = web::admit(
        peer,
        &hosts,
        authority,
        req.method().as_str(),
        &state.allowed_hosts,
    ) {
        let mut res = respond(r.status(), "text/plain; charset=utf-8", r.text());
        if r == Refusal::Method {
            res.headers_mut()
                .insert("allow", HeaderValue::from_static("GET, HEAD, POST"));
        }
        return Ok(res);
    }
    let path = req.uri().path().to_string();
    // Static files and the health check need no sign-in, on any allowed
    // host name.
    match path.as_str() {
        "/console.css" => return Ok(respond(200, "text/css; charset=utf-8", web::CSS)),
        "/app.js" => return Ok(respond(200, "text/javascript; charset=utf-8", web::JS)),
        "/icon.svg" => return Ok(respond(200, "image/svg+xml", web::ICON)),
        "/manifest.webmanifest" => {
            return Ok(respond(200, "application/manifest+json", web::MANIFEST))
        }
        "/healthz" => {
            let body = json!({ "ok": true, "version": console::VERSION });
            return Ok(respond(200, "application/json", body.to_string()));
        }
        _ => {}
    }
    // Passkeys and the cookie belong to one name: 127.0.0.1 goes to
    // localhost, and a write must arrive there.
    let on_site = hosts
        .first()
        .is_some_and(|h| h.eq_ignore_ascii_case(&state.site.host));
    let post = req.method() == hyper::Method::POST;
    if !on_site {
        if post {
            return Ok(api_error(403, "use the console at its own address"));
        }
        let mut res = respond(308, "text/plain; charset=utf-8", "");
        let to = format!(
            "{}{}",
            state.site.origin,
            req.uri().path_and_query().map_or("/", |p| p.as_str())
        );
        if let Ok(v) = HeaderValue::from_str(&to) {
            res.headers_mut().insert(LOCATION, v);
        }
        return Ok(res);
    }
    if post {
        return Ok(api_route(req, &path, &state).await);
    }
    Ok(page(&req, &path, &state).await)
}

// --- pages -----------------------------------------------------------------------

async fn page(req: &Request<Incoming>, path: &str, state: &State) -> Res {
    if !matches!(path, "/" | "/activity" | "/security") {
        return respond(404, "text/plain; charset=utf-8", "not found\n");
    }
    let status = helper(state, "status", json!({})).await;
    let host = status
        .as_ref()
        .ok()
        .and_then(|s| s["hostname"].as_str())
        .unwrap_or("this machine")
        .to_string();
    let owner = match helper(state, "owner.read", json!({})).await {
        Ok(o) => o,
        Err(why) => return html(ui::unavailable(&host, &why)),
    };
    if owner["claimed"] != true {
        return if path == "/" {
            html(ui::claim(&host))
        } else {
            redirect("/")
        };
    }
    let Some((_, session)) = session_of(state, req, &owner) else {
        if path != "/" {
            return redirect("/");
        }
        let here = owner["passkeys"]
            .as_array()
            .is_some_and(|ps| ps.iter().any(|p| p["rp_id"] == state.site.rp_id.as_str()));
        return html(ui::login(&host, &state.site, here));
    };
    let frame = Frame {
        host: &host,
        site: &state.site,
    };
    match path {
        "/activity" => {
            let audit = helper(state, "audit.tail", json!({ "n": 200 })).await;
            html(ui::activity(&frame, audit.as_ref().map_err(String::as_str)))
        }
        "/security" => {
            let now = Instant::now();
            let view = SessionView {
                since_unix: session.since_unix,
                write_for: session
                    .may_write(now)
                    .then(|| session.stepped_up_until - now),
                sessions: state.auth().session_count(),
            };
            html(ui::security(
                &frame,
                &owner,
                console::sys::unix_now(),
                &view,
            ))
        }
        _ => {
            let audit = helper(state, "audit.tail", json!({ "n": 20 })).await;
            let system = console::sys::system_info();
            html(ui::overview(
                &frame,
                status.as_ref().map_err(String::as_str),
                &system,
                &owner,
                audit.as_ref().map_err(String::as_str),
            ))
        }
    }
}

// --- the API ------------------------------------------------------------------------

/// What every API call has once its request is read.
struct Call {
    body: Value,
    /// The live session one of the cookies names, if any. A cookie alone
    /// reads pages, signs out and asks for a passkey check; nothing else.
    session: Option<(String, Session)>,
    /// The request's CSRF token matches that session's. The token is never
    /// in a page, so a cookie taken through another port of localhost does
    /// not come with it (review finding 2).
    csrf_ok: bool,
    owner: Value,
}

async fn api_route(req: Request<Incoming>, path: &str, state: &State) -> Res {
    if let Err(why) = web::check_write(
        header(&req, ORIGIN),
        header(&req, "sec-fetch-site"),
        header(&req, CONTENT_TYPE),
        &state.site,
    ) {
        return api_error(403, why);
    }
    let owner = match helper(state, "owner.read", json!({})).await {
        Ok(o) => o,
        Err(why) => return api_error(503, &why),
    };
    let csrf = header(&req, "x-csrf-token").unwrap_or("").to_string();
    let session = session_of(state, &req, &owner);
    let csrf_ok = session.as_ref().is_some_and(|(_, s)| {
        !csrf.is_empty() && webauthn::ct_eq(s.csrf.as_bytes(), csrf.as_bytes())
    });
    let body = match Limited::new(req.into_body(), MAX_BODY).collect().await {
        Ok(b) => b.to_bytes(),
        Err(_) => return api_error(413, "the request is too large"),
    };
    let body: Value = if body.is_empty() {
        json!({})
    } else {
        match serde_json::from_slice(&body) {
            Ok(v @ Value::Object(_)) => v,
            _ => return api_error(400, "the request is not a JSON object"),
        }
    };
    let call = Call {
        body,
        session,
        csrf_ok,
        owner,
    };
    match path {
        "/api/enroll/begin" => enroll_begin(state, call).await,
        "/api/enroll/finish" => enroll_finish(state, call).await,
        "/api/login/begin" => login_begin(state, &call, None),
        "/api/login/finish" => assertion_finish(state, call, false).await,
        // A passkey check proves the owner by itself: the cookie is enough
        // to ask for one, and the answer carries the CSRF token.
        "/api/stepup/begin" => match &call.session {
            Some((token, _)) => {
                let purpose = Purpose::StepUp {
                    session: token.clone(),
                };
                login_begin(state, &call, Some(purpose))
            }
            None => signed_out(),
        },
        "/api/stepup/finish" => assertion_finish(state, call, true).await,
        "/api/passkeys/begin" => passkey_begin(state, call).await,
        "/api/passkeys/finish" => passkey_finish(state, call).await,
        "/api/passkeys/remove" => passkey_remove(state, call).await,
        "/api/logout" => logout(state, call).await,
        "/api/logout-all" => logout_all(state, call).await,
        _ => api_error(404, "no such call"),
    }
}

fn signed_out() -> Res {
    api_error(401, "you are signed out: reload the page")
}

/// A write needs the CSRF token and a passkey check from the last five
/// minutes: `stepup` tells the page to ask for one (which also hands it
/// the token) and try again.
fn needs_step_up() -> Res {
    api(
        403,
        json!({ "error": "confirm it's you with your passkey", "stepup": true }),
    )
}

fn text<'a>(v: &'a Value, key: &str) -> &'a str {
    v[key].as_str().unwrap_or("")
}

fn creation_options(
    site: &DoorSite,
    challenge: &[u8],
    user_id: &str,
    host: &str,
    owner: &Value,
) -> Value {
    let exclude: Vec<Value> = owner["passkeys"]
        .as_array()
        .map(|ps| {
            ps.iter()
                .filter(|p| p["rp_id"] == site.rp_id.as_str())
                .map(|p| json!({ "type": "public-key", "id": p["id"] }))
                .collect()
        })
        .unwrap_or_default();
    json!({
        "challenge": b64::encode(challenge),
        "rp": { "id": site.rp_id, "name": "haseen console" },
        "user": {
            "id": user_id,
            "name": format!("owner@{host}"),
            "displayName": format!("Owner of {host}"),
        },
        "pubKeyCredParams": [ { "type": "public-key", "alg": webauthn::ES256 } ],
        "authenticatorSelection": { "residentKey": "required", "requireResidentKey": true, "userVerification": "required" },
        "attestation": "none",
        "excludeCredentials": exclude,
        "timeout": DIALOG_MS,
    })
}

async fn host_name(state: &State) -> String {
    helper(state, "status", json!({}))
        .await
        .ok()
        .and_then(|s| s["hostname"].as_str().map(str::to_string))
        .unwrap_or_else(|| "this machine".into())
}

/// A new signed-in session: the cookie, and the CSRF token in the answer
/// for the script to keep.
fn signed_in(state: &State, generation: u64, credential: &str) -> Res {
    let (token, csrf) = state.auth().start(
        generation,
        state.site.door,
        credential,
        Instant::now(),
        console::sys::unix_now(),
    );
    with_cookie(
        api(200, json!({ "ok": true, "csrf": csrf })),
        &web::session_cookie(&state.site, &token),
    )
}

async fn enroll_begin(state: &State, call: Call) -> Res {
    let code = text(&call.body, "code").to_string();
    // The name and the code are checked now, so a typo is said before the
    // passkey dialog; both come again with the answer.
    if let Err(why) = console::owner::check_label(text(&call.body, "label")) {
        return api_error(400, &why);
    }
    if code.len() > 64 {
        return api_error(400, console::owner::CODE_REFUSED);
    }
    if let Err(why) = helper(state, "claim.check", json!({ "code": code })).await {
        return api_error(400, &why);
    }
    let user_id = match call.owner["user_handle"].as_str() {
        Some(h) => h.to_string(),
        None => match console::owner::random_bytes::<16>() {
            Ok(b) => b64::encode(&b),
            Err(e) => return api_error(500, &e.to_string()),
        },
    };
    let (id, challenge) = state.auth().open(
        Open::Enroll { u: user_id.clone() },
        state.site.door,
        console::sys::unix_now(),
    );
    let host = host_name(state).await;
    api(
        200,
        json!({ "ceremony": id, "publicKey": creation_options(&state.site, &challenge, &user_id, &host, &call.owner) }),
    )
}

/// Verifies a new passkey against its ceremony.
fn verify_new(
    state: &State,
    challenge: &[u8],
    cred: &Value,
) -> Result<webauthn::NewCredential, String> {
    let cd = b64::decode(text(cred, "clientDataJSON")).ok_or("client data is not base64url")?;
    let att = b64::decode(text(cred, "attestationObject")).ok_or("attestation is not base64url")?;
    if cd.len() > 8192 || att.len() > 16384 {
        return Err("the passkey's answer is too large".into());
    }
    webauthn::verify_registration(
        &cd,
        &att,
        &webauthn::Expect {
            challenge,
            origin: &state.site.origin,
            rp_id: &state.site.rp_id,
        },
    )
    .map_err(|e| e.0)
}

fn passkey_args(state: &State, c: &webauthn::NewCredential) -> Value {
    json!({
        "id": b64::encode(&c.id),
        "public_key": b64::encode(&c.public_key),
        "rp_id": state.site.rp_id,
        "counter": c.counter,
        "backup_eligible": c.backup_eligible,
    })
}

async fn enroll_finish(state: &State, call: Call) -> Res {
    let spent = state.auth().spend_open(
        text(&call.body, "ceremony"),
        state.site.door,
        console::sys::unix_now(),
    );
    let Some((Open::Enroll { u: user_handle }, challenge)) = spent else {
        return api_error(400, "the passkey dialog took too long: try again");
    };
    // The code and the name come again with the answer; the helper checks
    // the code when it enrolls.
    let code = text(&call.body, "code");
    if code.len() > 64 {
        return api_error(400, console::owner::CODE_REFUSED);
    }
    let label = match console::owner::check_label(text(&call.body, "label")) {
        Ok(l) => l,
        Err(why) => return api_error(400, &why),
    };
    let cred = match verify_new(state, &challenge, &call.body["credential"]) {
        Ok(c) => c,
        Err(why) => return api_error(400, &why),
    };
    let args = json!({
        "code": code,
        "passkey": passkey_args(state, &cred),
        "label": label,
        "user_handle": user_handle,
    });
    if let Err(why) = helper(state, "owner.enroll", args).await {
        return api_error(400, &why);
    }
    let owner = match helper(state, "owner.read", json!({})).await {
        Ok(o) => o,
        Err(why) => return api_error(503, &why),
    };
    // A reset (a new generation) ends every older session by itself;
    // signing in here starts a fresh one.
    let generation = owner["generation"].as_u64().unwrap_or(0);
    record(state, Event::Login).await;
    signed_in(state, generation, &b64::encode(&cred.id))
}

/// A sign-in (`step_up` None) or a session's step-up.
fn login_begin(state: &State, call: &Call, step_up: Option<Purpose>) -> Res {
    let allow: Vec<Value> = call.owner["passkeys"]
        .as_array()
        .map(|ps| {
            ps.iter()
                .filter(|p| p["rp_id"] == state.site.rp_id.as_str())
                .map(|p| json!({ "type": "public-key", "id": p["id"] }))
                .collect()
        })
        .unwrap_or_default();
    if allow.is_empty() {
        return api_error(
            409,
            "no passkey belongs to this address: add one with a code from sudo haseen console claim",
        );
    }
    let (id, challenge) = match step_up {
        Some(p) => state.auth().ceremony(p, state.site.door, Instant::now()),
        None => state
            .auth()
            .open(Open::Login, state.site.door, console::sys::unix_now()),
    };
    api(
        200,
        json!({
            "ceremony": id,
            "publicKey": {
                "challenge": b64::encode(&challenge),
                "rpId": state.site.rp_id,
                "allowCredentials": allow,
                "userVerification": "required",
                "timeout": DIALOG_MS,
            },
        }),
    )
}

/// The end of a sign-in (`step_up` false) or of a step-up. Both answer
/// with the session's CSRF token.
async fn assertion_finish(state: &State, call: Call, step_up: bool) -> Res {
    let ceremony = text(&call.body, "ceremony");
    let (challenge, token) = if step_up {
        let Some((t, s)) = &call.session else {
            return signed_out();
        };
        let Some(c) = state
            .auth()
            .take_ceremony(ceremony, state.site.door, Instant::now())
        else {
            return api_error(400, "the passkey dialog took too long: try again");
        };
        match c.purpose {
            Purpose::StepUp { session } if &session == t => {
                (c.challenge, Some((t.clone(), s.csrf.clone())))
            }
            _ => return api_error(400, "that passkey check was for something else"),
        }
    } else {
        let spent = state
            .auth()
            .spend_open(ceremony, state.site.door, console::sys::unix_now());
        match spent {
            Some((Open::Login, challenge)) => (challenge, None),
            Some(_) => return api_error(400, "that passkey check was for something else"),
            None => return api_error(400, "the passkey dialog took too long: try again"),
        }
    };
    let cred = &call.body["credential"];
    let id = text(cred, "id");
    let stored = call.owner["passkeys"].as_array().and_then(|ps| {
        ps.iter()
            .find(|p| p["id"] == id && p["rp_id"] == state.site.rp_id.as_str())
            .cloned()
    });
    let verified = match stored {
        None => Err("that passkey is not one of this console's".to_string()),
        Some(p) => (|| {
            let cd =
                b64::decode(text(cred, "clientDataJSON")).ok_or("client data is not base64url")?;
            let ad = b64::decode(text(cred, "authenticatorData"))
                .ok_or("authenticator data is not base64url")?;
            let sig =
                b64::decode(text(cred, "signature")).ok_or("the signature is not base64url")?;
            let key = b64::decode(text(&p, "public_key")).ok_or("the stored passkey is damaged")?;
            let counter = p["counter"].as_u64().unwrap_or(0).min(u64::from(u32::MAX)) as u32;
            webauthn::verify_assertion(
                &cd,
                &ad,
                &sig,
                &key,
                counter,
                &webauthn::Expect {
                    challenge: &challenge,
                    origin: &state.site.origin,
                    rp_id: &state.site.rp_id,
                },
            )
            .map_err(|e| e.0)
        })(),
    };
    let counter = match verified {
        Ok(n) => n,
        Err(why) => {
            // Recorded, capped like any refusal; never a lock (finding 3).
            record(state, Event::LoginFailed).await;
            return api_error(401, &why);
        }
    };
    let _ = helper(
        state,
        "passkey.used",
        json!({ "id": id, "counter": counter }),
    )
    .await;
    match token {
        Some((t, csrf)) => {
            if !state.auth().step_up(&t, Instant::now()) {
                return signed_out();
            }
            api(200, json!({ "ok": true, "csrf": csrf }))
        }
        None => {
            let generation = call.owner["generation"].as_u64().unwrap_or(0);
            record(state, Event::Login).await;
            signed_in(state, generation, id)
        }
    }
}

/// A signed-in session that may write now: the CSRF token and a passkey
/// check from the last five minutes.
fn writer(call: &Call) -> Result<(String, Session), Res> {
    let Some((t, s)) = call.session.clone() else {
        return Err(signed_out());
    };
    if !call.csrf_ok || !s.may_write(Instant::now()) {
        return Err(needs_step_up());
    }
    Ok((t, s))
}

async fn passkey_begin(state: &State, call: Call) -> Res {
    let (token, _) = match writer(&call) {
        Ok(w) => w,
        Err(res) => return res,
    };
    let label = match console::owner::check_label(text(&call.body, "label")) {
        Ok(l) => l,
        Err(why) => return api_error(400, &why),
    };
    let user_id = text(&call.owner, "user_handle").to_string();
    let (id, challenge) = state.auth().ceremony(
        Purpose::AddPasskey {
            session: token,
            label,
        },
        state.site.door,
        Instant::now(),
    );
    let host = host_name(state).await;
    api(
        200,
        json!({ "ceremony": id, "publicKey": creation_options(&state.site, &challenge, &user_id, &host, &call.owner) }),
    )
}

async fn passkey_finish(state: &State, call: Call) -> Res {
    let (token, _) = match writer(&call) {
        Ok(w) => w,
        Err(res) => return res,
    };
    let Some(c) = state.auth().take_ceremony(
        text(&call.body, "ceremony"),
        state.site.door,
        Instant::now(),
    ) else {
        return api_error(400, "the passkey dialog took too long: try again");
    };
    let Purpose::AddPasskey { session, label } = c.purpose else {
        return api_error(400, "that is not a new passkey");
    };
    if session != token {
        return api_error(400, "that passkey was started in another session");
    }
    let cred = match verify_new(state, &c.challenge, &call.body["credential"]) {
        Ok(c) => c,
        Err(why) => return api_error(400, &why),
    };
    let args = json!({ "passkey": passkey_args(state, &cred), "label": label });
    match helper(state, "passkey.add", args).await {
        Ok(_) => api(200, json!({ "ok": true })),
        Err(why) => api_error(400, &why),
    }
}

async fn passkey_remove(state: &State, call: Call) -> Res {
    if let Err(res) = writer(&call) {
        return res;
    }
    let id = text(&call.body, "id");
    if id.is_empty() || id.len() > 2048 {
        return api_error(400, "no passkey named");
    }
    match helper(state, "passkey.remove", json!({ "id": id })).await {
        Ok(_) => {
            // Whoever signed in with it is signed out (review finding 5).
            state.auth().end_for_credential(id);
            api(200, json!({ "ok": true }))
        }
        Err(why) => api_error(400, &why),
    }
}

/// Signing out needs only the cookie: it can do no harm.
async fn logout(state: &State, call: Call) -> Res {
    if let Some((t, _)) = &call.session {
        state.auth().end(t);
        record(state, Event::Logout).await;
    }
    with_cookie(
        api(200, json!({ "ok": true })),
        &web::clear_cookie(&state.site),
    )
}

async fn logout_all(state: &State, call: Call) -> Res {
    if let Err(res) = writer(&call) {
        return res;
    }
    state.auth().end_all();
    record(state, Event::Logout).await;
    with_cookie(
        api(200, json!({ "ok": true })),
        &web::clear_cookie(&state.site),
    )
}
