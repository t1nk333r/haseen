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

use bytes::Bytes;
use console::web::{self, Refusal, View};
use http_body_util::Full;
use hyper::body::Incoming;
use hyper::header::{HeaderValue, CONTENT_TYPE, HOST};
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
use std::sync::Arc;
use std::time::Duration;
use tokio::net::TcpListener;
use tokio::sync::Semaphore;

const USAGE: &str = "usage: haseen-console [--listen 127.0.0.1:PORT] [--helper SOCKET] | --version";
/// Open connections at once; more wait for a free slot.
const MAX_CONNECTIONS: usize = 64;
/// The longest a connection stays open, keep-alive included, so idle ones
/// free their slots.
const CONNECTION_LIMIT: Duration = Duration::from_secs(30);

struct State {
    listen: SocketAddr,
    allowed_hosts: Vec<String>,
    helper: PathBuf,
}

fn main() -> ExitCode {
    // Taken before anything else runs: it clears systemd's variables.
    let passed = console::sys::systemd_fd();
    let mut listen: Option<SocketAddr> = None;
    let mut helper = PathBuf::from("/run/haseen-console/helper.sock");
    let mut args = std::env::args().skip(1);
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
    let listener = match (passed, listen) {
        (Some(fd), None) => std::net::TcpListener::from(fd),
        (None, Some(addr)) if !addr.ip().is_loopback() => {
            eprintln!("haseen-console: {addr} is not a loopback address; the console has no network door yet");
            return ExitCode::from(2);
        }
        (None, Some(addr)) => match std::net::TcpListener::bind(addr) {
            Ok(l) => l,
            Err(e) => {
                eprintln!("haseen-console: bind {addr}: {e}");
                return ExitCode::FAILURE;
            }
        },
        (Some(_), Some(_)) => {
            eprintln!("haseen-console: --listen and a socket from systemd; give one");
            return ExitCode::from(2);
        }
        (None, None) => {
            eprintln!("haseen-console: no socket from systemd and no --listen");
            return ExitCode::from(2);
        }
    };
    let bound = match listener.local_addr() {
        Ok(a) => a,
        Err(e) => {
            eprintln!("haseen-console: the listening socket is not TCP: {e}");
            return ExitCode::from(2);
        }
    };
    if !bound.ip().is_loopback() {
        eprintln!("haseen-console: {bound} is not a loopback address; the console has no network door yet");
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
    match rt.block_on(serve(listener, bound, helper)) {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("haseen-console: {e}");
            ExitCode::FAILURE
        }
    }
}

async fn serve(
    listener: std::net::TcpListener,
    bound: SocketAddr,
    helper: PathBuf,
) -> std::io::Result<()> {
    listener.set_nonblocking(true)?;
    let listener = TcpListener::from_std(listener)?;
    println!("listening {bound}");
    let _ = std::io::stdout().flush();
    let state = Arc::new(State {
        listen: bound,
        allowed_hosts: web::allowed_hosts(bound),
        helper,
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
            r = listener.accept() => match r {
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

fn respond(status: u16, content_type: &str, body: impl Into<Bytes>) -> Response<Full<Bytes>> {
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

async fn answer(
    req: Request<Incoming>,
    peer: SocketAddr,
    state: Arc<State>,
) -> Result<Response<Full<Bytes>>, Infallible> {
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
                .insert("allow", HeaderValue::from_static("GET, HEAD"));
        }
        return Ok(res);
    }
    Ok(match req.uri().path() {
        "/" => {
            let helper = state.helper.clone();
            let (status, audit) = tokio::task::spawn_blocking(move || {
                (
                    console::client::call(&helper, "status", json!({})),
                    console::client::call(&helper, "audit.tail", json!({ "n": 10 })),
                )
            })
            .await
            .unwrap_or_else(|_| {
                (
                    Err("helper call failed".into()),
                    Err("helper call failed".into()),
                )
            });
            let view = View {
                listen: state.listen,
                status: status.as_ref().map_err(String::as_str),
                audit: audit.as_ref().map_err(String::as_str),
            };
            respond(200, "text/html; charset=utf-8", web::dashboard(&view))
        }
        "/console.css" => respond(200, "text/css; charset=utf-8", web::CSS),
        "/healthz" => {
            let body: Value = json!({ "ok": true, "version": console::VERSION });
            respond(200, "application/json", body.to_string())
        }
        _ => respond(404, "text/plain; charset=utf-8", "not found\n"),
    })
}
