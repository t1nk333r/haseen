//! haseen-console — the console's web half (plan 275), run by
//! haseen-console.service as the unprivileged user haseen-console.
//!
//! Its doors (one listener each; the listener decides the door, never a
//! header):
//! - **loopback**: 127.0.0.1:8743 and [::1]:8743, which systemd holds from
//!   boot (haseen-console.socket), so no other local user can take either
//!   while this process is not running. `--listen` binds one (tests).
//! - **tailscale**: a unix socket only root may connect to, behind
//!   `tailscale serve` (`src/doors.rs`). `--tailscale-socket` binds one
//!   (tests).
//! - **drivetek-connect**: 127.0.0.1:8744, behind newt (`src/doors.rs`).
//!   `--drivetek-connect-listen` binds one (tests).
//!
//! systemd passes each with its FileDescriptorName (loopback, tailscale,
//! drivetek-connect); a network door's settings come from the same unit, as
//! HASEEN_CONSOLE_TAILSCALE_* and HASEEN_CONSOLE_DRIVETEK_CONNECT_*. A door's socket
//! without its settings stops the start. On start it prints `listening
//! ADDRESS` (the loopback address; tests read the port).
//!
//! `haseen-console call VERB [JSON]` asks the helper one thing and prints
//! the answer: `haseen console claim` runs it as root.
//!
//! Sign-in (part 2): the owner's passkeys are checked here, against the
//! public keys the helper keeps; sessions live in this process's memory,
//! apart for each door. Every write is a JSON POST from the console's own
//! page with the session's CSRF token, and one that changes something needs
//! a passkey check from the last five minutes.

use bytes::Bytes;
use console::doors::{self, DrivetekConnect, Tailscale};
use console::proto::{Door, Event};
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
use std::os::fd::OwnedFd;
use std::path::PathBuf;
use std::process::ExitCode;
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::{Duration, Instant};
use tokio::net::{TcpListener, UnixListener};
use tokio::sync::Semaphore;

const USAGE: &str = "usage: haseen-console [--listen 127.0.0.1:PORT] [--tailscale-socket PATH] [--drivetek-connect-listen 127.0.0.1:PORT] [--tailscale-peer-uid UID] [--helper SOCKET] | call VERB [JSON | -] [--helper SOCKET] [--wait SECONDS] | --version";
/// Open connections at once, all doors together; more wait for a slot.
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
    loopback: DoorSite,
    tailscale: Option<Tailscale>,
    drivetek_connect: Option<DrivetekConnect>,
    /// Who may connect to the Tailscale socket: root (tailscaled). Tests
    /// pass their own uid.
    tailscale_peer_uid: u32,
    /// Sign-in state for each door, apart, so one door's visitors cannot
    /// crowd another's (part 2 review).
    auth: [Mutex<Auth>; 3],
}

impl State {
    fn auth(&self, door: Door) -> MutexGuard<'_, Auth> {
        let i = match door {
            Door::Loopback => 0,
            Door::Tailscale => 1,
            Door::DrivetekConnect => 2,
        };
        self.auth[i].lock().unwrap_or_else(|e| e.into_inner())
    }

    fn site(&self, door: Door) -> Option<DoorSite> {
        match door {
            Door::Loopback => Some(self.loopback.clone()),
            Door::Tailscale => self.tailscale.as_ref().map(Tailscale::site),
            Door::DrivetekConnect => self.drivetek_connect.as_ref().map(DrivetekConnect::site),
        }
    }
}

/// One request's door, as the handlers see it.
struct Ctx<'a> {
    state: &'a State,
    site: DoorSite,
}

impl Ctx<'_> {
    fn auth(&self) -> MutexGuard<'_, Auth> {
        self.state.auth(self.site.door)
    }
}

const DEFAULT_HELPER: &str = "/run/haseen-console/helper.sock";

enum Listener {
    Tcp(std::net::TcpListener, Door),
    Unix(std::os::unix::net::UnixListener),
}

fn main() -> ExitCode {
    // Taken before anything else runs: it clears systemd's variables.
    let passed = console::sys::systemd_fds();
    let mut listen: Option<SocketAddr> = None;
    let mut ts_socket: Option<PathBuf> = None;
    let mut dc_listen: Option<SocketAddr> = None;
    let mut peer_uid = 0u32;
    let mut helper = PathBuf::from(DEFAULT_HELPER);
    let mut args = std::env::args().skip(1).peekable();
    if args.peek().map(String::as_str) == Some("call") {
        args.next();
        return call(args.collect());
    }
    while let Some(arg) = args.next() {
        let mut value = |name: &str| args.next().ok_or(format!("{name} needs a value"));
        let step = match arg.as_str() {
            "--version" | "-version" => {
                println!("{}", console::VERSION);
                return ExitCode::SUCCESS;
            }
            "--listen" => value("--listen").and_then(|v| {
                v.parse()
                    .map(|a| listen = Some(a))
                    .map_err(|_| format!("--listen {v}: not ADDRESS:PORT"))
            }),
            "--tailscale-socket" => value("--tailscale-socket").map(|v| ts_socket = Some(v.into())),
            "--drivetek-connect-listen" => value("--drivetek-connect-listen").and_then(|v| {
                v.parse()
                    .map(|a| dc_listen = Some(a))
                    .map_err(|_| format!("--drivetek-connect-listen {v}: not ADDRESS:PORT"))
            }),
            // Tests only: the unit never passes it, so only root
            // (tailscaled) may connect to the Tailscale socket.
            "--tailscale-peer-uid" => value("--tailscale-peer-uid").and_then(|v| {
                v.parse()
                    .map(|u| peer_uid = u)
                    .map_err(|_| format!("--tailscale-peer-uid {v}: not a uid"))
            }),
            "--helper" => value("--helper").map(|v| helper = v.into()),
            _ => Err(USAGE.to_string()),
        };
        if let Err(e) = step {
            eprintln!("haseen-console: {e}");
            return ExitCode::from(2);
        }
    }
    match start(passed, listen, ts_socket, dc_listen, peer_uid, helper) {
        Ok(()) => ExitCode::SUCCESS,
        Err((code, e)) => {
            eprintln!("haseen-console: {e}");
            ExitCode::from(code)
        }
    }
}

fn start(
    passed: Vec<(OwnedFd, String)>,
    listen: Option<SocketAddr>,
    ts_socket: Option<PathBuf>,
    dc_listen: Option<SocketAddr>,
    peer_uid: u32,
    helper: PathBuf,
) -> Result<(), (u8, String)> {
    let usage = |e: String| (2u8, e);
    let env = |k: &str| std::env::var(k).ok().filter(|v| !v.is_empty());
    // A door whose settings are wrong stays closed; the others, loopback
    // above all, still answer (doors review, finding 5).
    let tailscale = Tailscale::from_env(env).unwrap_or_else(|e| {
        eprintln!("haseen-console: the Tailscale door stays closed: {e}");
        None
    });
    let drivetek_connect = DrivetekConnect::from_env(env).unwrap_or_else(|e| {
        eprintln!("haseen-console: the Drivetek Connect door stays closed: {e}");
        None
    });
    let mut listeners = Vec::new();
    if !passed.is_empty() {
        if listen.is_some() || ts_socket.is_some() || dc_listen.is_some() {
            return Err(usage("--listen and sockets from systemd; give one".into()));
        }
        for (fd, name) in passed {
            // A socket the console does not know, or a door's socket
            // without its settings, is closed unanswered.
            match name.as_str() {
                "loopback" => listeners.push(Listener::Tcp(
                    std::net::TcpListener::from(fd),
                    Door::Loopback,
                )),
                "tailscale" if tailscale.is_some() => {
                    listeners.push(Listener::Unix(std::os::unix::net::UnixListener::from(fd)))
                }
                "drivetek-connect" if drivetek_connect.is_some() => listeners.push(Listener::Tcp(
                    std::net::TcpListener::from(fd),
                    Door::DrivetekConnect,
                )),
                other => eprintln!("haseen-console: ignoring the socket named {other:?}"),
            }
        }
    } else {
        let Some(addr) = listen else {
            return Err(usage("no socket from systemd and no --listen".into()));
        };
        let bind = |a: SocketAddr| {
            std::net::TcpListener::bind(a).map_err(|e| (1u8, format!("bind {a}: {e}")))
        };
        if !addr.ip().is_loopback() {
            return Err(usage(format!(
                "{addr} is not a loopback address; network doors are reached through tailscaled or newt"
            )));
        }
        listeners.push(Listener::Tcp(bind(addr)?, Door::Loopback));
        if let Some(path) = ts_socket {
            let _ = std::fs::remove_file(&path);
            let l = std::os::unix::net::UnixListener::bind(&path)
                .map_err(|e| (1u8, format!("bind {}: {e}", path.display())))?;
            listeners.push(Listener::Unix(l));
        }
        if let Some(a) = dc_listen {
            listeners.push(Listener::Tcp(bind(a)?, Door::DrivetekConnect));
        }
    }
    // Every TCP listener is loopback, the loopback door's on one port; a
    // door's socket comes with its settings.
    let mut port = None;
    for l in &listeners {
        match l {
            Listener::Tcp(t, door) => {
                let a = t
                    .local_addr()
                    .map_err(|e| usage(format!("a listening socket is not TCP: {e}")))?;
                if !a.ip().is_loopback() {
                    return Err(usage(format!(
                        "{a} is not a loopback address; network doors are reached through tailscaled or newt"
                    )));
                }
                match door {
                    Door::Loopback if port.is_some_and(|p| p != a.port()) => {
                        return Err(usage("the loopback sockets are on different ports".into()))
                    }
                    Door::Loopback => port = Some(a.port()),
                    Door::DrivetekConnect if drivetek_connect.is_none() => {
                        return Err(usage(
                            "a Drivetek Connect socket without HASEEN_CONSOLE_DRIVETEK_CONNECT_* settings".into(),
                        ))
                    }
                    _ => {}
                }
            }
            Listener::Unix(_) if tailscale.is_none() => {
                return Err(usage(
                    "a Tailscale socket without HASEEN_CONSOLE_TAILSCALE_* settings".into(),
                ))
            }
            Listener::Unix(_) => {}
        }
    }
    let Some(port) = port else {
        return Err(usage("no loopback socket".into()));
    };
    let bound = SocketAddr::from(([127, 0, 0, 1], port));
    let state = Arc::new(State {
        allowed_hosts: web::allowed_hosts(bound),
        helper,
        loopback: web::loopback_site(bound),
        tailscale,
        drivetek_connect,
        tailscale_peer_uid: peer_uid,
        auth: Default::default(),
    });
    let rt = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map_err(|e| (1u8, e.to_string()))?;
    rt.block_on(serve(listeners, bound, state))
        .map_err(|e| (1u8, e.to_string()))
}

/// `call VERB [JSON] [--helper SOCKET]`: one request, the result printed as
/// JSON; a refusal goes to stderr with status 1.
fn call(args: Vec<String>) -> ExitCode {
    let mut helper = PathBuf::from(DEFAULT_HELPER);
    let mut wait = Duration::from_secs(5);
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
        } else if a == "--wait" {
            // A verb that downloads or restarts takes longer (plan 289).
            match it.next().and_then(|s| s.parse::<u64>().ok()) {
                Some(s) if (1..=600).contains(&s) => wait = Duration::from_secs(s),
                _ => {
                    eprintln!("haseen-console: --wait needs 1 to 600 seconds");
                    return ExitCode::from(2);
                }
            }
        } else {
            rest.push(a);
        }
    }
    // `-` reads the arguments from standard input: a secret never goes in
    // an argument, which every user can read in /proc (plan 289).
    if let [_, args] = rest.as_mut_slice() {
        if args == "-" {
            let mut input = String::new();
            use std::io::Read;
            if std::io::stdin()
                .take(console::proto::MAX_REQUEST as u64)
                .read_to_string(&mut input)
                .is_err()
            {
                eprintln!("haseen-console: the arguments on standard input are not text");
                return ExitCode::from(2);
            }
            *args = input;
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
    match console::client::call_within(&helper, &verb, args, wait) {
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

/// Where a connection came from.
#[derive(Clone, Copy)]
enum Peer {
    Tcp(SocketAddr),
    /// The Tailscale socket; the peer's uid was checked at accept.
    Tailscaled,
}

async fn serve(
    listeners: Vec<Listener>,
    bound: SocketAddr,
    state: Arc<State>,
) -> std::io::Result<()> {
    // Each door its own slots: a door's visitors cannot hold another's
    // (doors review, finding 6).
    let slots_for = |door: Door| match door {
        Door::Loopback => Arc::new(Semaphore::new(MAX_CONNECTIONS)),
        Door::Tailscale | Door::DrivetekConnect => Arc::new(Semaphore::new(MAX_CONNECTIONS / 2)),
    };
    let mut tasks = Vec::new();
    let mut loopback_slots: Option<Arc<Semaphore>> = None;
    for l in listeners {
        let state = state.clone();
        let slots = match &l {
            // Both loopback sockets share the loopback door's slots.
            Listener::Tcp(_, Door::Loopback) => loopback_slots
                .get_or_insert_with(|| slots_for(Door::Loopback))
                .clone(),
            Listener::Tcp(_, door) => slots_for(*door),
            Listener::Unix(_) => slots_for(Door::Tailscale),
        };
        match l {
            Listener::Tcp(l, door) => {
                l.set_nonblocking(true)?;
                let l = TcpListener::from_std(l)?;
                tasks.push(tokio::spawn(async move {
                    loop {
                        let permit = slots.clone().acquire_owned().await.expect("never closed");
                        match l.accept().await {
                            Ok((stream, peer)) => {
                                connection(stream, door, Peer::Tcp(peer), state.clone(), permit)
                            }
                            Err(e) => {
                                eprintln!("haseen-console: accept: {e}");
                                tokio::time::sleep(Duration::from_millis(100)).await;
                            }
                        }
                    }
                }));
            }
            Listener::Unix(l) => {
                l.set_nonblocking(true)?;
                let l = UnixListener::from_std(l)?;
                tasks.push(tokio::spawn(async move {
                    loop {
                        let permit = slots.clone().acquire_owned().await.expect("never closed");
                        match l.accept().await {
                            Ok((stream, _)) => {
                                // Only tailscaled (root) may come in here; the
                                // socket's mode says so too.
                                let uid = stream.peer_cred().map(|c| c.uid()).ok();
                                if uid != Some(state.tailscale_peer_uid) {
                                    eprintln!("haseen-console: refused uid {uid:?} on the Tailscale socket");
                                    continue;
                                }
                                connection(stream, Door::Tailscale, Peer::Tailscaled, state.clone(), permit)
                            }
                            Err(e) => {
                                eprintln!("haseen-console: accept: {e}");
                                tokio::time::sleep(Duration::from_millis(100)).await;
                            }
                        }
                    }
                }));
            }
        }
    }
    println!("listening {bound}");
    let _ = std::io::stdout().flush();
    let mut term = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())?;
    tokio::select! {
        _ = tokio::signal::ctrl_c() => {},
        _ = term.recv() => {},
    }
    for t in tasks {
        t.abort();
    }
    Ok(())
}

fn connection<S>(
    stream: S,
    door: Door,
    peer: Peer,
    state: Arc<State>,
    permit: tokio::sync::OwnedSemaphorePermit,
) where
    S: tokio::io::AsyncRead + tokio::io::AsyncWrite + Unpin + Send + 'static,
{
    tokio::spawn(async move {
        let svc = service_fn(move |req| answer(req, door, peer, state.clone()));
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
    // A change waits for its commands; everything else answers at once.
    // The door's changes run several systemctl calls (plan 289); newt's
    // download runs in a unit of its own and is only started here.
    let wait = if verb == "ssh.set"
        || verb.starts_with("change.")
        || verb.starts_with("door.drivetek-connect.")
        || verb.starts_with("door.newt.")
    {
        Duration::from_secs(120)
    } else if verb.starts_with("samba.") || verb.starts_with("env.") || verb.starts_with("cpa.") {
        // Samba's tools run in units of their own (plan 277); a variable
        // may restart a service (plan 278).
        Duration::from_secs(60)
    } else {
        Duration::from_secs(5)
    };
    tokio::task::spawn_blocking(move || console::client::call_within(&path, verb, args, wait))
        .await
        .unwrap_or_else(|_| Err("helper call failed".into()))
}

/// Records a sign-in event with its door; a log that cannot be written is
/// said on stderr (the journal) and does not stop the sign-in.
async fn record(cx: &Ctx<'_>, event: Event) {
    let name = match event {
        Event::Login => "login",
        Event::LoginFailed => "login.failed",
        Event::Logout => "logout",
    };
    let args = json!({ "event": name, "door": cx.site.door.as_str() });
    if let Err(e) = helper(cx.state, "event.record", args).await {
        eprintln!("haseen-console: audit: {e}");
    }
}

fn header(req: &Request<Incoming>, name: impl hyper::header::AsHeaderName) -> Option<&str> {
    req.headers().get(name).and_then(|v| v.to_str().ok())
}

/// Every value of a header; one that is not text counts as a value that
/// matches nothing.
fn all<'a>(req: &'a Request<Incoming>, name: &str) -> Vec<&'a str> {
    req.headers()
        .get_all(name)
        .iter()
        .map(|h| h.to_str().unwrap_or("\u{0}"))
        .collect()
}

/// The signed-in session one of the request's cookies names, if one is
/// live on this door. Sessions signed in with a passkey the owner no longer
/// has end here, however the passkey went (part 2 re-check, finding 4).
fn session_of(cx: &Ctx<'_>, req: &Request<Incoming>, owner: &Value) -> Option<(String, Session)> {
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
    let mut auth = cx.auth();
    auth.end_unless_known(&known);
    web::cookie_values(&cookies, web::cookie_name(&cx.site))
        .into_iter()
        .find_map(|token| {
            auth.session(&token, generation, cx.site.door, now)
                .map(|s| (token, s))
        })
}

fn refused(r: Refusal) -> Res {
    let mut res = respond(r.status(), "text/plain; charset=utf-8", r.text());
    if r == Refusal::Method {
        res.headers_mut()
            .insert("allow", HeaderValue::from_static("GET, HEAD, POST"));
    }
    res
}

async fn answer(
    req: Request<Incoming>,
    door: Door,
    peer: Peer,
    state: Arc<State>,
) -> Result<Res, Infallible> {
    let method = req.method().as_str().to_string();
    let hosts = all(&req, HOST.as_str());
    // Every door first checks who is asking; nothing, not even a static
    // file, is answered before.
    let checked = match (door, peer) {
        (Door::Loopback, Peer::Tcp(addr)) => {
            let authority = req.uri().authority().map(|a| a.as_str());
            web::admit(addr, &hosts, authority, &method, &state.allowed_hosts)
        }
        (Door::Tailscale, Peer::Tailscaled) => {
            let h = doors::Headers {
                host: hosts.clone(),
                forwarded_host: all(&req, "x-forwarded-host"),
                forwarded_proto: all(&req, "x-forwarded-proto"),
                forwarded_for: all(&req, "x-forwarded-for"),
                tailscale_login: all(&req, "tailscale-user-login"),
                funnel: req.headers().contains_key("tailscale-funnel-request"),
                remote_user_id: Vec::new(),
            };
            match &state.tailscale {
                Some(t) => t
                    .admit(&h, console::sys::local_addrs().as_deref())
                    .and_then(|()| method_ok(&method)),
                None => Err(Refusal::NotOwner),
            }
        }
        (Door::DrivetekConnect, Peer::Tcp(addr)) if addr.ip().is_loopback() => {
            let h = doors::Headers {
                host: hosts.clone(),
                forwarded_host: all(&req, "x-forwarded-host"),
                forwarded_proto: all(&req, "x-forwarded-proto"),
                forwarded_for: all(&req, "x-forwarded-for"),
                tailscale_login: Vec::new(),
                funnel: false,
                remote_user_id: all(&req, "remote-user-id"),
            };
            match &state.drivetek_connect {
                Some(p) => p.admit(&h).and_then(|()| method_ok(&method)),
                None => Err(Refusal::NotOwner),
            }
        }
        _ => Err(Refusal::NotLoopback),
    };
    if let Err(r) = checked {
        return Ok(refused(r));
    }
    let Some(site) = state.site(door) else {
        return Ok(refused(Refusal::NotOwner));
    };
    let path = req.uri().path().to_string();
    // Static files and the health check need no sign-in.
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
    let post = method == "POST";
    // On loopback, passkeys and the cookie belong to `localhost`: the
    // addresses redirect there, and a write must arrive there. The network
    // doors checked their name above.
    if door == Door::Loopback
        && !hosts
            .first()
            .is_some_and(|h| h.eq_ignore_ascii_case(&site.host))
    {
        if post {
            return Ok(api_error(403, "use the console at its own address"));
        }
        let mut res = respond(308, "text/plain; charset=utf-8", "");
        let to = format!(
            "{}{}",
            site.origin,
            req.uri().path_and_query().map_or("/", |p| p.as_str())
        );
        if let Ok(v) = HeaderValue::from_str(&to) {
            res.headers_mut().insert(LOCATION, v);
        }
        return Ok(res);
    }
    let cx = Ctx {
        state: &state,
        site,
    };
    if post {
        return Ok(api_route(req, &path, &cx).await);
    }
    Ok(page(&req, &path, &cx).await)
}

fn method_ok(m: &str) -> Result<(), Refusal> {
    if matches!(m, "GET" | "HEAD" | "POST") {
        Ok(())
    } else {
        Err(Refusal::Method)
    }
}

// --- pages -----------------------------------------------------------------------

/// Which ways in are open, for the overview.
fn open_doors(state: &State) -> ui::Doors {
    ui::Doors {
        tailscale: state.tailscale.as_ref().map(|t| t.host.clone()),
        drivetek_connect: state.drivetek_connect.as_ref().map(|p| p.host.clone()),
    }
}

async fn page(req: &Request<Incoming>, path: &str, cx: &Ctx<'_>) -> Res {
    if !matches!(
        path,
        "/" | "/ssh" | "/samba" | "/env" | "/cpa" | "/activity" | "/security" | "/signin"
    ) {
        return respond(404, "text/plain; charset=utf-8", "not found\n");
    }
    let status = helper(cx.state, "status", json!({})).await;
    let host = status
        .as_ref()
        .ok()
        .and_then(|s| s["hostname"].as_str())
        .unwrap_or("this machine")
        .to_string();
    let owner = match helper(cx.state, "owner.read", json!({})).await {
        Ok(o) => o,
        Err(why) => return html(ui::unavailable(&host, &why)),
    };
    if owner["claimed"] != true {
        return if path == "/" {
            html(ui::claim(&host, &cx.site))
        } else {
            redirect("/")
        };
    }
    let session = session_of(cx, req, &owner);
    let here = owner["passkeys"]
        .as_array()
        .is_some_and(|ps| ps.iter().any(|p| p["rp_id"] == cx.site.rp_id.as_str()));
    // Tailscale vouched for the owner: the console reads without a passkey
    // there (owner's decision 3); every other door signs in first.
    let read_only = session.is_none() && cx.site.door == Door::Tailscale;
    if path == "/signin" {
        return match session {
            Some(_) => redirect("/"),
            None => html(ui::login(&host, &cx.site, here)),
        };
    }
    let session = match session {
        Some((_, s)) => Some(s),
        None if read_only => None,
        None if path == "/" => return html(ui::login(&host, &cx.site, here)),
        None => return redirect("/"),
    };
    let pending = status.as_ref().ok().and_then(|s| {
        let p = &s["pending"];
        Some(ui::PendingView {
            id: p["id"].as_str()?.to_string(),
            summary: p["summary"].as_str()?.to_string(),
            left: p["expires"]
                .as_u64()?
                .saturating_sub(console::sys::unix_now()),
        })
    });
    let frame = Frame {
        host: &host,
        site: &cx.site,
        read_only,
        doors: open_doors(cx.state),
        pending,
    };
    match path {
        "/ssh" => {
            let st = helper(cx.state, "ssh.status", json!({})).await;
            html(ui::ssh(&frame, st.as_ref().map_err(String::as_str)))
        }
        "/samba" => {
            let mut st = helper(cx.state, "samba.status", json!({})).await;
            // The helper sees no interface or address (PrivateNetwork):
            // the firewall warning needs this half's (plan 277).
            if let Ok(v) = st.as_mut() {
                v["net"] = console::firewall::net();
            }
            html(ui::samba(&frame, st.as_ref().map_err(String::as_str)))
        }
        "/env" => {
            let st = helper(cx.state, "env.status", json!({})).await;
            html(ui::env(&frame, st.as_ref().map_err(String::as_str)))
        }
        "/cpa" => {
            let st = helper(cx.state, "cpa.status", json!({})).await;
            html(ui::cpa(&frame, st.as_ref().map_err(String::as_str)))
        }
        "/activity" => {
            let audit = helper(cx.state, "audit.tail", json!({ "n": 200 })).await;
            html(ui::activity(&frame, audit.as_ref().map_err(String::as_str)))
        }
        "/security" => {
            let now = Instant::now();
            let view = session.map(|session| SessionView {
                since_unix: session.since_unix,
                write_for: session
                    .may_write(now)
                    .then(|| session.stepped_up_until - now),
                sessions: [Door::Loopback, Door::Tailscale, Door::DrivetekConnect]
                    .iter()
                    .map(|d| cx.state.auth(*d).session_count())
                    .sum(),
            });
            html(ui::security(&frame, &owner, view.as_ref()))
        }
        _ => {
            let audit = helper(cx.state, "audit.tail", json!({ "n": 20 })).await;
            let system = console::sys::system_info();
            let doors = helper(cx.state, "door.status", json!({})).await.ok();
            html(ui::overview(
                &frame,
                status.as_ref().map_err(String::as_str),
                &system,
                &owner,
                audit.as_ref().map_err(String::as_str),
                doors.as_ref(),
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

async fn api_route(req: Request<Incoming>, path: &str, cx: &Ctx<'_>) -> Res {
    if let Err(why) = web::check_write(
        header(&req, ORIGIN),
        header(&req, "sec-fetch-site"),
        header(&req, CONTENT_TYPE),
        &cx.site,
    ) {
        return api_error(403, why);
    }
    let owner = match helper(cx.state, "owner.read", json!({})).await {
        Ok(o) => o,
        Err(why) => return api_error(503, &why),
    };
    let csrf = header(&req, "x-csrf-token").unwrap_or("").to_string();
    let session = session_of(cx, &req, &owner);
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
        "/api/enroll/begin" => enroll_begin(cx, call).await,
        "/api/enroll/finish" => enroll_finish(cx, call).await,
        "/api/login/begin" => login_begin(cx, &call, None),
        "/api/login/finish" => assertion_finish(cx, call, false).await,
        // A passkey check proves the owner by itself: the cookie is enough
        // to ask for one, and the answer carries the CSRF token.
        "/api/stepup/begin" => match &call.session {
            Some((token, _)) => {
                let purpose = Purpose::StepUp {
                    session: token.clone(),
                };
                login_begin(cx, &call, Some(purpose))
            }
            None => signed_out(),
        },
        "/api/stepup/finish" => assertion_finish(cx, call, true).await,
        "/api/passkeys/begin" => passkey_begin(cx, call).await,
        "/api/passkeys/finish" => passkey_finish(cx, call).await,
        "/api/passkeys/remove" => passkey_remove(cx, call).await,
        "/api/ssh/set" => ssh_set(cx, call).await,
        "/api/samba/browse" => samba_browse(cx, call).await,
        "/api/samba/share" => samba_share(cx, call).await,
        "/api/samba/share/remove" => {
            let args = json!({ "name": text(&call.body, "name") });
            samba_write(cx, &call, "samba.share.remove", args).await
        }
        "/api/samba/user/add" => {
            let args = json!({
                "user": text(&call.body, "user"),
                "password": text(&call.body, "password"),
            });
            samba_write(cx, &call, "samba.user.add", args).await
        }
        "/api/samba/user/remove" => {
            let args = json!({ "user": text(&call.body, "user") });
            samba_write(cx, &call, "samba.user.remove", args).await
        }
        "/api/samba/user/set" => match call.body["enabled"].as_bool() {
            Some(enabled) => {
                let args = json!({ "user": text(&call.body, "user"), "enabled": enabled });
                samba_write(cx, &call, "samba.user.set", args).await
            }
            None => api_error(400, "enabled is true or false"),
        },
        "/api/samba/service" => {
            match (
                call.body["running"].as_bool(),
                call.body["at_boot"].as_bool(),
            ) {
                (Some(running), Some(at_boot)) => {
                    let args = json!({ "running": running, "at_boot": at_boot });
                    samba_write(cx, &call, "samba.service", args).await
                }
                _ => api_error(400, "running and at_boot are true or false"),
            }
        }
        "/api/cpa/set" => {
            let key = text(&call.body, "key");
            let mut args = json!({ "base_url": text(&call.body, "base_url") });
            if !key.is_empty() {
                args["key"] = key.into();
            }
            cpa_write(cx, &call, "cpa.set", args).await
        }
        "/api/cpa/repair" => match call.body["on"].as_bool() {
            Some(on) => {
                let args = json!({
                    "harness": text(&call.body, "harness"),
                    "on": on,
                    "telemetry_off": call.body["telemetry_off"].as_bool().unwrap_or(false),
                });
                cpa_write(cx, &call, "cpa.repair", args).await
            }
            None => api_error(400, "on is true or false"),
        },
        "/api/cpa/test" => cpa_write(cx, &call, "cpa.test", json!({})).await,
        "/api/env/set" => env_change(cx, call, true).await,
        "/api/env/remove" => env_change(cx, call, false).await,
        "/api/door/drivetek-connect/open" => door_open(cx, call).await,
        "/api/door/drivetek-connect/close" => door_close(cx, call).await,
        "/api/door/code" => door_code(cx, call).await,
        "/api/door/newt/fetch" => door_newt(cx, call, "door.newt.fetch").await,
        "/api/door/newt/update" => door_newt(cx, call, "door.newt.update").await,
        "/api/door/status" => match &call.session {
            Some(_) => match helper(cx.state, "door.status", json!({})).await {
                Ok(v) => api(200, v),
                Err(why) => api_error(400, &why),
            },
            None => signed_out(),
        },
        "/api/change/confirm" => change(cx, call, "change.confirm").await,
        "/api/change/revert" => change(cx, call, "change.revert").await,
        "/api/logout" => logout(cx, call).await,
        "/api/logout-all" => logout_all(cx, call).await,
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
fn signed_in(cx: &Ctx<'_>, generation: u64, credential: &str) -> Res {
    let (token, csrf) = cx.auth().start(
        generation,
        cx.site.door,
        credential,
        Instant::now(),
        console::sys::unix_now(),
    );
    with_cookie(
        api(200, json!({ "ok": true, "csrf": csrf })),
        &web::session_cookie(&cx.site, &token),
    )
}

async fn enroll_begin(cx: &Ctx<'_>, call: Call) -> Res {
    let code = text(&call.body, "code").to_string();
    // The name and the code are checked now, so a typo is said before the
    // passkey dialog; both come again with the answer.
    if let Err(why) = console::owner::check_label(text(&call.body, "label")) {
        return api_error(400, &why);
    }
    if code.len() > 64 {
        return api_error(400, console::owner::CODE_REFUSED);
    }
    let door = cx.site.door.as_str();
    if let Err(why) = helper(
        cx.state,
        "claim.check",
        json!({ "code": code, "door": door }),
    )
    .await
    {
        return api_error(400, &why);
    }
    let user_id = match call.owner["user_handle"].as_str() {
        Some(h) => h.to_string(),
        None => match console::owner::random_bytes::<16>() {
            Ok(b) => b64::encode(&b),
            Err(e) => return api_error(500, &e.to_string()),
        },
    };
    let (id, challenge) = cx.auth().open(
        Open::Enroll { u: user_id.clone() },
        cx.site.door,
        console::sys::unix_now(),
    );
    let host = host_name(cx.state).await;
    api(
        200,
        json!({ "ceremony": id, "publicKey": creation_options(&cx.site, &challenge, &user_id, &host, &call.owner) }),
    )
}

/// Verifies a new passkey against its ceremony.
fn verify_new(
    cx: &Ctx<'_>,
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
            origin: &cx.site.origin,
            rp_id: &cx.site.rp_id,
        },
    )
    .map_err(|e| e.0)
}

fn passkey_args(cx: &Ctx<'_>, c: &webauthn::NewCredential) -> Value {
    json!({
        "id": b64::encode(&c.id),
        "public_key": b64::encode(&c.public_key),
        "rp_id": cx.site.rp_id,
        "counter": c.counter,
        "backup_eligible": c.backup_eligible,
    })
}

async fn enroll_finish(cx: &Ctx<'_>, call: Call) -> Res {
    let spent = cx.auth().spend_open(
        text(&call.body, "ceremony"),
        cx.site.door,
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
    let cred = match verify_new(cx, &challenge, &call.body["credential"]) {
        Ok(c) => c,
        Err(why) => return api_error(400, &why),
    };
    let args = json!({
        "code": code,
        "passkey": passkey_args(cx, &cred),
        "label": label,
        "user_handle": user_handle,
        "door": cx.site.door.as_str(),
    });
    if let Err(why) = helper(cx.state, "owner.enroll", args).await {
        return api_error(400, &why);
    }
    let owner = match helper(cx.state, "owner.read", json!({})).await {
        Ok(o) => o,
        Err(why) => return api_error(503, &why),
    };
    // A reset (a new generation) ends every older session by itself;
    // signing in here starts a fresh one.
    let generation = owner["generation"].as_u64().unwrap_or(0);
    record(cx, Event::Login).await;
    signed_in(cx, generation, &b64::encode(&cred.id))
}

/// A sign-in (`step_up` None) or a session's step-up.
fn login_begin(cx: &Ctx<'_>, call: &Call, step_up: Option<Purpose>) -> Res {
    let allow: Vec<Value> = call.owner["passkeys"]
        .as_array()
        .map(|ps| {
            ps.iter()
                .filter(|p| p["rp_id"] == cx.site.rp_id.as_str())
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
        Some(p) => cx.auth().ceremony(p, cx.site.door, Instant::now()),
        None => cx
            .auth()
            .open(Open::Login, cx.site.door, console::sys::unix_now()),
    };
    api(
        200,
        json!({
            "ceremony": id,
            "publicKey": {
                "challenge": b64::encode(&challenge),
                "rpId": cx.site.rp_id,
                "allowCredentials": allow,
                "userVerification": "required",
                "timeout": DIALOG_MS,
            },
        }),
    )
}

/// The end of a sign-in (`step_up` false) or of a step-up. Both answer
/// with the session's CSRF token.
async fn assertion_finish(cx: &Ctx<'_>, call: Call, step_up: bool) -> Res {
    let ceremony = text(&call.body, "ceremony");
    let (challenge, token) = if step_up {
        let Some((t, s)) = &call.session else {
            return signed_out();
        };
        let Some(c) = cx
            .auth()
            .take_ceremony(ceremony, cx.site.door, Instant::now())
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
        let spent = cx
            .auth()
            .spend_open(ceremony, cx.site.door, console::sys::unix_now());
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
            .find(|p| p["id"] == id && p["rp_id"] == cx.site.rp_id.as_str())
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
                    origin: &cx.site.origin,
                    rp_id: &cx.site.rp_id,
                },
            )
            .map_err(|e| e.0)
        })(),
    };
    let counter = match verified {
        Ok(n) => n,
        Err(why) => {
            // Recorded, capped like any refusal; never a lock (finding 3).
            record(cx, Event::LoginFailed).await;
            return api_error(401, &why);
        }
    };
    let _ = helper(
        cx.state,
        "passkey.used",
        json!({ "id": id, "counter": counter }),
    )
    .await;
    match token {
        Some((t, csrf)) => {
            if !cx.auth().step_up(&t, Instant::now()) {
                return signed_out();
            }
            api(200, json!({ "ok": true, "csrf": csrf }))
        }
        None => {
            let generation = call.owner["generation"].as_u64().unwrap_or(0);
            record(cx, Event::Login).await;
            signed_in(cx, generation, id)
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

/// A writer whose passkey check is a minute old at most: what opens a
/// network door or makes a passkey code for one (plan 289 review, finding
/// 7). A session taken over would otherwise have five minutes to point the
/// door at someone else's Drivetek Connect and take a code for it.
fn fresh_writer(call: &Call) -> Result<(String, Session), Res> {
    let (t, s) = writer(call)?;
    let left = s.stepped_up_until.saturating_duration_since(Instant::now());
    if left + Duration::from_secs(60) < console::session::STEP_UP {
        return Err(needs_step_up());
    }
    Ok((t, s))
}

async fn passkey_begin(cx: &Ctx<'_>, call: Call) -> Res {
    let (token, _) = match writer(&call) {
        Ok(w) => w,
        Err(res) => return res,
    };
    let label = match console::owner::check_label(text(&call.body, "label")) {
        Ok(l) => l,
        Err(why) => return api_error(400, &why),
    };
    let user_id = text(&call.owner, "user_handle").to_string();
    let (id, challenge) = cx.auth().ceremony(
        Purpose::AddPasskey {
            session: token,
            label,
        },
        cx.site.door,
        Instant::now(),
    );
    let host = host_name(cx.state).await;
    api(
        200,
        json!({ "ceremony": id, "publicKey": creation_options(&cx.site, &challenge, &user_id, &host, &call.owner) }),
    )
}

async fn passkey_finish(cx: &Ctx<'_>, call: Call) -> Res {
    let (token, _) = match writer(&call) {
        Ok(w) => w,
        Err(res) => return res,
    };
    let Some(c) =
        cx.auth()
            .take_ceremony(text(&call.body, "ceremony"), cx.site.door, Instant::now())
    else {
        return api_error(400, "the passkey dialog took too long: try again");
    };
    let Purpose::AddPasskey { session, label } = c.purpose else {
        return api_error(400, "that is not a new passkey");
    };
    if session != token {
        return api_error(400, "that passkey was started in another session");
    }
    let cred = match verify_new(cx, &c.challenge, &call.body["credential"]) {
        Ok(c) => c,
        Err(why) => return api_error(400, &why),
    };
    let args = json!({ "passkey": passkey_args(cx, &cred), "label": label });
    match helper(cx.state, "passkey.add", args).await {
        Ok(_) => api(200, json!({ "ok": true })),
        Err(why) => api_error(400, &why),
    }
}

async fn passkey_remove(cx: &Ctx<'_>, call: Call) -> Res {
    if let Err(res) = writer(&call) {
        return res;
    }
    let id = text(&call.body, "id");
    if id.is_empty() || id.len() > 2048 {
        return api_error(400, "no passkey named");
    }
    match helper(cx.state, "passkey.remove", json!({ "id": id })).await {
        Ok(_) => {
            // Whoever signed in with it is signed out (review finding 5).
            cx.auth().end_for_credential(id);
            api(200, json!({ "ok": true }))
        }
        Err(why) => api_error(400, &why),
    }
}

/// Signing out needs only the cookie: it can do no harm.
async fn logout(cx: &Ctx<'_>, call: Call) -> Res {
    if let Some((t, _)) = &call.session {
        cx.auth().end(t);
        record(cx, Event::Logout).await;
    }
    with_cookie(
        api(200, json!({ "ok": true })),
        &web::clear_cookie(&cx.site),
    )
}

async fn logout_all(cx: &Ctx<'_>, call: Call) -> Res {
    if let Err(res) = writer(&call) {
        return res;
    }
    // Every door's sessions: a lost phone signed in over Tailscale goes
    // too (doors review, finding 4).
    for door in [Door::Loopback, Door::Tailscale, Door::DrivetekConnect] {
        cx.state.auth(door).end_all();
    }
    record(cx, Event::Logout).await;
    with_cookie(
        api(200, json!({ "ok": true })),
        &web::clear_cookie(&cx.site),
    )
}

/// SSH brought to the page's settings (plan 276). The helper checks them
/// again, writes, asks sshd, applies and arms the rollback.
async fn ssh_set(cx: &Ctx<'_>, call: Call) -> Res {
    if let Err(res) = writer(&call) {
        return res;
    }
    let b = &call.body;
    let (Some(running), Some(at_boot), Some(passwords)) = (
        b["running"].as_bool(),
        b["at_boot"].as_bool(),
        b["passwords"].as_bool(),
    ) else {
        return api_error(400, "running, at_boot and passwords are true or false");
    };
    let Some(port) = b["port"].as_u64().filter(|p| (1..=65535).contains(p)) else {
        return api_error(400, "the port must be 1 to 65535");
    };
    let args = json!({
        "running": running,
        "at_boot": at_boot,
        "port": port,
        "passwords": passwords,
        "root_login": text(b, "root_login"),
    });
    match helper(cx.state, "ssh.set", args).await {
        Ok(v) => api(200, v),
        Err(why) => api_error(400, &why),
    }
}

/// Keeps or undoes the change waiting for its confirmation.
async fn change(cx: &Ctx<'_>, call: Call, verb: &'static str) -> Res {
    if let Err(res) = writer(&call) {
        return res;
    }
    let id = text(&call.body, "id");
    if id.is_empty() || id.len() > 32 {
        return api_error(400, "no change named");
    }
    match helper(cx.state, verb, json!({ "id": id })).await {
        Ok(v) => api(200, v),
        Err(why) => api_error(400, &why),
    }
}

/// A Samba change (plan 277): a session that may write, then the helper,
/// which checks everything again.
async fn samba_write(cx: &Ctx<'_>, call: &Call, verb: &'static str, args: Value) -> Res {
    if let Err(res) = writer(call) {
        return res;
    }
    match helper(cx.state, verb, args).await {
        Ok(v) => api(200, v),
        Err(why) => api_error(400, &why),
    }
}

/// A share added or changed: the form's fields, nothing else.
async fn samba_share(cx: &Ctx<'_>, call: Call) -> Res {
    let b = &call.body;
    let (Some(read_only), Some(guest)) = (b["read_only"].as_bool(), b["guest"].as_bool()) else {
        return api_error(400, "read_only and guest are true or false");
    };
    let users: Vec<&str> = match &b["valid_users"] {
        Value::Null => Vec::new(),
        Value::Array(a) => match a.iter().map(Value::as_str).collect::<Option<Vec<_>>>() {
            Some(v) => v,
            None => return api_error(400, "valid_users is a list of names"),
        },
        _ => return api_error(400, "valid_users is a list of names"),
    };
    let args = json!({
        "name": text(b, "name"),
        "path": text(b, "path"),
        "comment": text(b, "comment"),
        "read_only": read_only,
        "guest": guest,
        "valid_users": users,
        "force_group": text(b, "force_group"),
        "create_mask": text(b, "create_mask"),
    });
    samba_write(cx, &call, "samba.share.set", args).await
}

/// The folder picker reads folders, so a signed-in session with its CSRF
/// token is enough: no passkey check, and a Tailscale visit without a
/// passkey has no token (plan 277).
async fn samba_browse(cx: &Ctx<'_>, call: Call) -> Res {
    if call.session.is_none() {
        return signed_out();
    }
    if !call.csrf_ok {
        return needs_step_up();
    }
    match helper(
        cx.state,
        "samba.browse",
        json!({ "path": text(&call.body, "path") }),
    )
    .await
    {
        Ok(v) => api(200, v),
        Err(why) => api_error(400, &why),
    }
}

/// A variable set or removed (plan 278): the form's fields, nothing else;
/// the helper checks them again.
async fn env_change(cx: &Ctx<'_>, call: Call, set: bool) -> Res {
    if let Err(res) = writer(&call) {
        return res;
    }
    let b = &call.body;
    let mut args = json!({
        "scope": text(b, "scope"),
        "unit": text(b, "unit"),
        "key": text(b, "key"),
        "restart": b["restart"].as_bool().unwrap_or(false),
    });
    if set {
        let Some(value) = b["value"].as_str() else {
            return api_error(400, "a value is text");
        };
        args["value"] = value.into();
        args["secret"] = b["secret"].as_bool().unwrap_or(false).into();
    }
    let verb = if set { "env.set" } else { "env.remove" };
    match helper(cx.state, verb, args).await {
        Ok(v) => api(200, v),
        Err(why) => api_error(400, &why),
    }
}

/// The Drivetek Connect door from the Overview (plan 289): the site Drivetek Connect made
/// for this machine, and the console's name there. The helper checks every
/// value again; the secret goes no further than its 0600 file.
async fn door_open(cx: &Ctx<'_>, call: Call) -> Res {
    if let Err(res) = fresh_writer(&call) {
        return res;
    }
    let b = &call.body;
    let mut args = json!({
        "name": text(b, "name"),
        "user_id": text(b, "user_id"),
        "connector": {
            "endpoint": text(b, "endpoint"),
            "site_id": text(b, "site_id"),
            "secret": text(b, "secret"),
            "grant": text(b, "grant"),
        },
    });
    if let Some(o) = b["overlay"].as_str().filter(|o| !o.is_empty()) {
        args["overlay"] = o.into();
    }
    match helper(cx.state, "door.drivetek-connect.open", args).await {
        Ok(mut v) => {
            if let Some(h) = v["host"].as_str() {
                v["url"] = format!("https://{h}").into();
            }
            api(200, v)
        }
        Err(why) => api_error(400, &why),
    }
}

async fn door_close(cx: &Ctx<'_>, call: Call) -> Res {
    if let Err(res) = writer(&call) {
        return res;
    }
    let args =
        json!({ "resource_removed": call.body["resource_removed"].as_bool().unwrap_or(false) });
    match helper(cx.state, "door.drivetek-connect.close", args).await {
        Ok(v) => api(200, v),
        Err(why) => api_error(400, &why),
    }
}

/// A code for adding a passkey at a network door that is open: what `sudo
/// haseen console claim --door` gives, for an owner who checked their
/// passkey here a moment ago.
async fn door_code(cx: &Ctx<'_>, call: Call) -> Res {
    if let Err(res) = fresh_writer(&call) {
        return res;
    }
    let doors = open_doors(cx.state);
    let (door, host) = match text(&call.body, "door") {
        "drivetek-connect" => ("drivetek-connect", doors.drivetek_connect),
        "tailscale" => ("tailscale", doors.tailscale),
        _ => return api_error(400, "door is drivetek-connect or tailscale"),
    };
    let Some(host) = host else {
        return api_error(400, "that door is not open");
    };
    match helper(cx.state, "claim.door", json!({ "door": door })).await {
        Ok(mut v) => {
            v["url"] = format!("https://{host}").into();
            api(200, v)
        }
        Err(why) => api_error(400, &why),
    }
}

/// newt's download, and a newer one put in place.
async fn door_newt(cx: &Ctx<'_>, call: Call, verb: &'static str) -> Res {
    if let Err(res) = writer(&call) {
        return res;
    }
    match helper(cx.state, verb, json!({})).await {
        Ok(v) => api(200, v),
        Err(why) => api_error(400, &why),
    }
}

/// CPA (plan 279): a session that may write, for every call, the test too,
/// since it uses the key.
async fn cpa_write(cx: &Ctx<'_>, call: &Call, verb: &'static str, args: Value) -> Res {
    if let Err(res) = writer(call) {
        return res;
    }
    match helper(cx.state, verb, args).await {
        Ok(v) => api(200, v),
        Err(why) => api_error(400, &why),
    }
}
