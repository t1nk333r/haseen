//! The Drivetek Connect door, opened and closed by the helper (plan 289): the same
//! door `haseen console door drivetek-connect` opened from a terminal (plan 275,
//! part 4; its connector, plan 280), now one implementation that the
//! Overview and the command both ask for.
//!
//! Opening writes the web half's drop-in (its socket and its settings), and
//! with a connector the site's credentials and the private resource's
//! blueprint; then systemd starts the door's socket and newt, and a
//! transient timer restarts the web half two seconds later, after it has
//! answered, so it takes the new socket. The units themselves are the
//! layer's: the helper writes no unit file, only the drop-in in
//! `haseen-console.service.d`, which the layer makes for it.
//!
//! newt comes from its GitHub release, never a package build: the helper
//! has no network, so a transient unit with a dynamic user runs curl, whose
//! output systemd writes into the connector's folder as root, and the helper
//! keeps the file only if its SHA-256 is the one `newt-release.txt` pins.
//! The AUR's newt-bin downloads the same file with the same hash.

use crate::change::{self, Sys};
use serde::Deserialize;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::path::Path;

pub const DROPIN_DIR: &str = "/etc/systemd/system/haseen-console.service.d";
pub const DROPIN: &str = "/etc/systemd/system/haseen-console.service.d/door-drivetek-connect.conf";
pub const SOCKET: &str = "haseen-console-drivetek-connect.socket";
pub const WEB: &str = "haseen-console.service";
pub const NEWT_UNIT: &str = "haseen-console-newt.service";
/// newt's folder: root's, readable by all, so the dynamic user newt runs as
/// can run it. Apart from newt's own state (`StateDirectory=`), which
/// systemd keeps under /var/lib/private.
pub const NEWT_DIR: &str = "/var/lib/haseen-console-connector";
pub const NEWT_BIN: &str = "/var/lib/haseen-console-connector/newt";
/// The SHA-256 newt had when it was kept, so a page load need not hash
/// 90 MB: only root can write the folder.
pub const NEWT_SUM: &str = "/var/lib/haseen-console-connector/newt.sha256";
/// The unit curl runs in: `journalctl -u` it says why a download failed.
pub const FETCH_UNIT: &str = "haseen-console-newt-fetch";
/// Where newt hands the owner's tunnel: the door's socket.
pub const LISTEN: &str = "127.0.0.1:8744";
/// Files in the helper's configuration folder (/etc/haseen/console, 0700).
pub const NEWT_ENV: &str = "newt.env";
pub const BLUEPRINT: &str = "drivetek-connect-blueprint.yaml";

const RELEASE: &str = include_str!("../newt-release.txt");
/// curl's limits: newt is about 90 MB.
const MAX_BYTES: &str = "209715200";
const FETCH_SECONDS: u64 = 300;

/// What opening asks.
#[derive(Clone, Deserialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct Open {
    pub name: String,
    pub user_id: String,
    #[serde(default)]
    pub overlay: Option<String>,
    #[serde(default)]
    pub connector: Option<Connector>,
}

/// The site Drivetek Connect made for this machine, and who the resource is for.
#[derive(Clone, Deserialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct Connector {
    pub endpoint: String,
    pub site_id: String,
    pub secret: String,
    pub grant: String,
}

// Never printed whole: the secret stays out of logs and panics.
impl std::fmt::Debug for Open {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Open")
            .field("name", &self.name)
            .field("user_id", &self.user_id)
            .field("overlay", &self.overlay)
            .field("connector", &self.connector)
            .finish()
    }
}

impl std::fmt::Debug for Connector {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Connector")
            .field("endpoint", &self.endpoint)
            .field("site_id", &self.site_id)
            .field("secret", &"(withheld)")
            .field("grant", &self.grant)
            .finish()
    }
}

/// newt's pinned release: its version, and the file and SHA-256 for this
/// machine's architecture.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Pin {
    pub version: String,
    pub file: String,
    pub sha256: String,
}

impl Pin {
    pub fn url(&self) -> String {
        format!(
            "https://github.com/fosrl/newt/releases/download/{}/{}",
            self.version, self.file
        )
    }
}

/// The pin for `arch` (Rust's name for it) from a release file's text.
pub fn pin_for(text: &str, arch: &str) -> Result<Pin, String> {
    let file = match arch {
        "x86_64" => "newt_linux_amd64",
        "aarch64" => "newt_linux_arm64",
        a => return Err(format!("haseen pins no newt for {a}")),
    };
    let mut version = None;
    let mut sha = None;
    for line in text.lines().map(str::trim) {
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        if let Some(v) = line.strip_prefix("version ") {
            version = Some(v.trim().to_string());
        } else if let Some((h, f)) = line.split_once("  ") {
            if f.trim() == file {
                sha = Some(h.trim().to_ascii_lowercase());
            }
        }
    }
    let version = version.ok_or("the newt pin has no version")?;
    let sha256 = sha.ok_or(format!("the newt pin has no {file}"))?;
    let tag_ok = !version.is_empty()
        && version
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'-'));
    let sha_ok = sha256.len() == 64 && sha256.bytes().all(|b| b.is_ascii_hexdigit());
    if !tag_ok || !sha_ok {
        return Err("the newt pin is malformed".into());
    }
    Ok(Pin {
        version,
        file: file.into(),
        sha256,
    })
}

/// This build's pin, for this machine.
pub fn pin() -> Result<Pin, String> {
    pin_for(RELEASE, std::env::consts::ARCH)
}

// --- checks ---------------------------------------------------------------------------

fn check_user_id(v: &str) -> Result<(), String> {
    let ok = !v.is_empty()
        && v.len() <= 128
        && v.bytes()
            .all(|b| b.is_ascii_graphic() && !matches!(b, b'"' | b'\'' | b',' | b'\\' | b'%'));
    if ok {
        Ok(())
    } else {
        Err("the Drivetek Connect user id is plain letters, digits and signs, as Drivetek Connect shows it on your user's page".into())
    }
}

fn check_endpoint(v: &str) -> Result<String, String> {
    let bad =
        || "the Drivetek Connect server is its address, as https://connect.example.org".to_string();
    let rest = v.strip_prefix("https://").ok_or_else(bad)?;
    let rest = rest.strip_suffix('/').unwrap_or(rest);
    crate::doors::check_host(rest).map_err(|_| bad())?;
    Ok(format!("https://{rest}"))
}

fn check_site_id(v: &str) -> Result<(), String> {
    if (1..=64).contains(&v.len()) && v.bytes().all(|b| b.is_ascii_alphanumeric()) {
        Ok(())
    } else {
        Err("the site id is the one Drivetek Connect showed when the site was made".into())
    }
}

fn check_secret(v: &str) -> Result<(), String> {
    if (8..=128).contains(&v.len()) && v.bytes().all(|b| b.is_ascii_alphanumeric()) {
        Ok(())
    } else {
        Err("that is not a site secret: give the one Drivetek Connect showed when the site was made".into())
    }
}

fn check_email(v: &str) -> Result<(), String> {
    let bad = || "the email is your Drivetek Connect user's".to_string();
    let (local, domain) = v.split_once('@').ok_or_else(bad)?;
    let local_ok = !local.is_empty()
        && local
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'_' | b'+' | b'-'));
    let labels: Vec<&str> = domain.split('.').collect();
    let domain_ok = labels.len() >= 2
        && labels
            .iter()
            .all(|l| !l.is_empty() && l.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-'));
    if local_ok && domain_ok && v.len() <= 254 {
        Ok(())
    } else {
        Err(bad())
    }
}

/// Checks everything before anything changes: each value goes into a file
/// systemd or newt reads. The name comes back lowercased and the endpoint
/// without a trailing slash.
pub fn check(o: &Open) -> Result<Open, String> {
    let mut o = o.clone();
    o.name = o.name.trim().to_ascii_lowercase();
    crate::doors::check_host(&o.name)
        .map_err(|_| "the address is the resource's full name, as console-luna.example.org")?;
    check_user_id(&o.user_id)?;
    if let Some(cidr) = &o.overlay {
        crate::doors::parse_cidr(cidr)?;
    }
    if let Some(c) = &mut o.connector {
        c.endpoint = check_endpoint(c.endpoint.trim())?;
        check_site_id(&c.site_id)?;
        check_secret(&c.secret)?;
        check_email(&c.grant)?;
    }
    Ok(o)
}

/// This machine's short name, for the resource's key in the blueprint.
fn short_host() -> String {
    let h = crate::sys::hostname().to_ascii_lowercase();
    let h = h.split('.').next().unwrap_or("").to_string();
    if (1..=63).contains(&h.len()) && h.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-') {
        h
    } else {
        "machine".into()
    }
}

// --- the files ------------------------------------------------------------------------

/// The web half's drop-in: the door's socket and its settings. The same
/// bytes `haseen console door drivetek-connect` wrote before plan 289.
pub fn render_dropin(o: &Open) -> String {
    let mut s = String::from(
        "# Written by the haseen console's helper (plans 275 and 289): the Overview\n\
         # or `haseen console door drivetek-connect` closes the door and removes it.\n",
    );
    s.push_str(&format!(
        "[Unit]\nWants={SOCKET}\nAfter={SOCKET}\n\n[Service]\nSockets={SOCKET}\n"
    ));
    s.push_str(&format!(
        "Environment=\"HASEEN_CONSOLE_DRIVETEK_CONNECT_HOST={}\"\n",
        o.name
    ));
    s.push_str(&format!(
        "Environment=\"HASEEN_CONSOLE_DRIVETEK_CONNECT_USER_ID={}\"\n",
        o.user_id
    ));
    if let Some(c) = &o.overlay {
        s.push_str(&format!(
            "Environment=\"HASEEN_CONSOLE_DRIVETEK_CONNECT_OVERLAY={c}\"\n"
        ));
    }
    s
}

/// The private resource newt keeps in Drivetek Connect: the console's name,
/// granted to the owner alone, its target the door's socket.
pub fn render_blueprint(name: &str, grant: &str, host: &str) -> String {
    let (addr, port) = LISTEN.split_once(':').unwrap_or((LISTEN, ""));
    format!(
        "# Written by the haseen console (plans 280 and 289). newt applies it to\n\
         # Drivetek Connect each time it connects; edits here are overwritten.\n\
         private-resources:\n  haseen-console-{host}:\n    name: \"haseen console ({host})\"\n    mode: http\n    destination: \"{addr}\"\n    destination-port: {port}\n    full-domain: \"{name}\"\n    ssl: true\n    scheme: http\n    users:\n      - \"{grant}\"\n"
    )
}

fn render_env(c: &Connector) -> String {
    // newt's own variable names (upstream fosrl/newt reads them), not ours
    // to rename (plan 303).
    format!(
        "NEWT_ID={}\nNEWT_SECRET={}\nPANGOLIN_ENDPOINT={}\n",
        c.site_id, c.secret, c.endpoint
    )
}

/// A `HASEEN_CONSOLE_*` value from the drop-in, as written.
fn dropin_value(text: &str, key: &str) -> Option<String> {
    let prefix = format!("Environment=\"{key}=");
    text.lines()
        .find_map(|l| l.strip_prefix(&prefix)?.strip_suffix('"'))
        .map(str::to_string)
}

fn env_value(text: &str, key: &str) -> Option<String> {
    let prefix = format!("{key}=");
    text.lines()
        .find_map(|l| l.strip_prefix(&prefix))
        .map(str::to_string)
}

/// A file's SHA-256, read in pieces: newt is too large to hold.
pub fn sha256_file(p: &Path) -> Option<String> {
    use std::io::Read;
    let mut f = std::fs::File::open(p).ok()?;
    let mut h = Sha256::new();
    let mut buf = vec![0u8; 64 * 1024];
    loop {
        match f.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => h.update(&buf[..n]),
            Err(e) if e.kind() == std::io::ErrorKind::Interrupted => {}
            Err(_) => return None,
        }
    }
    Some(h.finalize().iter().map(|b| format!("{b:02x}")).collect())
}

fn write(p: &Path, text: &str, mode: u32) -> Result<(), String> {
    crate::owner::write_atomic_mode(p, text.as_bytes(), mode)
        .map_err(|e| format!("{}: {e}", p.display()))
}

fn remove(p: &Path) -> Result<(), String> {
    match std::fs::remove_file(p) {
        Ok(()) => Ok(()),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(()),
        Err(e) => Err(format!("{}: {e}", p.display())),
    }
}

fn systemctl(sys: &Sys, args: &[&str]) -> Result<(), String> {
    let out = change::run(sys, "systemctl", args).map_err(|e| e.to_string())?;
    if out.ok {
        Ok(())
    } else {
        Err(format!(
            "systemctl {}: {}",
            args.join(" "),
            out.stderr.trim()
        ))
    }
}

fn unit_state(sys: &Sys, verb: &str, unit: &str) -> bool {
    change::run(sys, "systemctl", &[verb, unit])
        .map(|o| o.ok && matches!(o.stdout.trim(), "enabled" | "active"))
        .unwrap_or(false)
}

// --- newt -----------------------------------------------------------------------------

/// newt is in its folder, and was the pinned file when it was kept.
fn newt_is(sys: &Sys, pin: &Pin) -> bool {
    sys.path(NEWT_BIN).is_file()
        && std::fs::read_to_string(sys.path(NEWT_SUM)).is_ok_and(|s| s.trim() == pin.sha256)
}

fn part(sys: &Sys) -> std::path::PathBuf {
    sys.path(&format!("{NEWT_DIR}/newt.download"))
}

/// curl's unit is running: newt is on its way.
fn fetching(sys: &Sys) -> bool {
    unit_state(sys, "is-active", &format!("{FETCH_UNIT}.service"))
}

/// `door.newt.fetch`: newt's download started in a transient unit of its
/// own, without waiting for it (review finding 1): a 90 MB download outlives
/// a page's request and must not hold the one-at-a-time helper. The page
/// asks `door.status` until it is done, then opens the door, which checks
/// the file.
pub fn fetch_start(sys: &Sys, pin: &Pin) -> Result<Value, String> {
    if newt_is(sys, pin) {
        return Ok(json!({ "ready": true }));
    }
    if fetching(sys) {
        return Ok(json!({ "fetching": true }));
    }
    if !sys.path(NEWT_DIR).is_dir() {
        return Err(format!(
            "{NEWT_DIR} does not exist: haseen layer apply console makes it"
        ));
    }
    let part = part(sys);
    remove(&part)?;
    let out_prop = format!("--property=StandardOutput=truncate:{}", part.display());
    let url = pin.url();
    let unit = format!("--unit={FETCH_UNIT}");
    let description = format!(
        "--description=haseen console: download newt {}",
        pin.version
    );
    let runtime = format!("--property=RuntimeMaxSec={FETCH_SECONDS}");
    let max_time = (FETCH_SECONDS - 20).to_string();
    let curl = sys.tool("curl").display().to_string();
    let args = [
        "--quiet",
        "--collect",
        "--service-type=exec",
        "--expand-environment=no",
        unit.as_str(),
        description.as_str(),
        "--property=DynamicUser=yes",
        "--property=PrivateTmp=yes",
        "--property=ProtectSystem=strict",
        "--property=ProtectHome=yes",
        "--property=NoNewPrivileges=yes",
        "--property=CapabilityBoundingSet=",
        runtime.as_str(),
        out_prop.as_str(),
        "--",
        curl.as_str(),
        "--silent",
        "--show-error",
        "--fail",
        "--location",
        "--proto",
        "=https",
        "--proto-redir",
        "=https",
        "--tlsv1.2",
        "--connect-timeout",
        "20",
        "--max-time",
        max_time.as_str(),
        "--max-filesize",
        MAX_BYTES,
        url.as_str(),
    ];
    let out = change::run(sys, "systemd-run", &args).map_err(|e| e.to_string())?;
    if !out.ok {
        return Err(format!(
            "newt's download could not start: {}",
            out.stderr.trim()
        ));
    }
    Ok(json!({ "fetching": true, "version": pin.version }))
}

/// newt in its folder, as pinned: kept when it is already the pinned file,
/// otherwise the finished download, kept only if its SHA-256 is the pin's.
/// True when a download was kept.
pub fn install_download(sys: &Sys, pin: &Pin) -> Result<bool, String> {
    if newt_is(sys, pin) {
        return Ok(false);
    }
    if fetching(sys) {
        return Err("newt is still downloading: try again in a moment".into());
    }
    let part = part(sys);
    if !part.is_file() {
        return Err(format!(
            "newt {} is not downloaded yet: start its download first (door.newt.fetch)",
            pin.version
        ));
    }
    if sha256_file(&part).as_deref() != Some(pin.sha256.as_str()) {
        let _ = remove(&part);
        return Err(format!(
            "newt {} did not download, or the file is not it: its SHA-256 is not the one haseen pins (journalctl -u {FETCH_UNIT} says why)",
            pin.version
        ));
    }
    change::set_mode(&part, 0o755).map_err(|e| format!("{}: {e}", part.display()))?;
    // The old sum goes first: a newt without its sum is fetched again.
    remove(&sys.path(NEWT_SUM))?;
    let bin = sys.path(NEWT_BIN);
    std::fs::rename(&part, &bin).map_err(|e| format!("{}: {e}", bin.display()))?;
    write(&sys.path(NEWT_SUM), &format!("{}\n", pin.sha256), 0o644)?;
    Ok(true)
}

/// `door.newt.update`: a newer pinned newt for a door that is open, its
/// credentials unchanged (review finding 5).
pub fn newt_update(sys: &Sys, config_dir: &Path, pin: &Pin) -> Result<Value, String> {
    if !config_dir.join(NEWT_ENV).exists() {
        return Err("the Drivetek Connect door has no connector of haseen's to update".into());
    }
    if !install_download(sys, pin)? {
        return Ok(json!({ "changed": false }));
    }
    systemctl(sys, &["restart", NEWT_UNIT])?;
    Ok(
        json!({ "changed": true, "summary": format!("newt updated to {} (SHA-256 checked)", pin.version) }),
    )
}

/// The web half restarted onto its new set of sockets, two seconds from
/// now: after it has answered the call that opened or closed the door.
fn restart_web_soon(sys: &Sys) -> Result<(), String> {
    // A name of its own each time: two door changes in one second must not
    // meet (review finding 9).
    let tag: String = crate::owner::random_bytes::<4>()
        .map_err(|e| e.to_string())?
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect();
    let unit = format!(
        "--unit=haseen-console-restart-{}-{tag}",
        crate::sys::unix_now()
    );
    let systemctl = sys.tool("systemctl").display().to_string();
    let out = change::run(
        sys,
        "systemd-run",
        &[
            unit.as_str(),
            "--on-active=2",
            "--timer-property=AccuracySec=100ms",
            "--timer-property=RemainAfterElapse=no",
            "--description=haseen console: restart onto its doors",
            "--",
            systemctl.as_str(),
            "try-restart",
            WEB,
        ],
    )
    .map_err(|e| e.to_string())?;
    if out.ok {
        Ok(())
    } else {
        Err(format!(
            "the console could not be restarted onto its doors ({}): sudo systemctl restart {WEB}",
            out.stderr.trim()
        ))
    }
}

// --- the verbs ------------------------------------------------------------------------

/// `door.status`: the Drivetek Connect door and its connector, never the secret.
pub fn status(sys: &Sys, config_dir: &Path, pin: &Result<Pin, String>) -> Value {
    let dropin = std::fs::read_to_string(sys.path(DROPIN)).ok();
    let env = std::fs::read_to_string(config_dir.join(NEWT_ENV)).ok();
    let present = pin.as_ref().ok().map(|p| newt_is(sys, p));
    json!({
        "drivetek_connect": {
            "open": dropin.is_some(),
            "host": dropin.as_deref().and_then(|t| dropin_value(t, "HASEEN_CONSOLE_DRIVETEK_CONNECT_HOST")),
            "user_id": dropin.as_deref().and_then(|t| dropin_value(t, "HASEEN_CONSOLE_DRIVETEK_CONNECT_USER_ID")),
            "socket": unit_state(sys, "is-active", SOCKET),
            "connector": env.is_some(),
            "site_id": env.as_deref().and_then(|t| env_value(t, "NEWT_ID")),
            "endpoint": env.as_deref().and_then(|t| env_value(t, "PANGOLIN_ENDPOINT")),
            "newt": {
                "enabled": unit_state(sys, "is-enabled", NEWT_UNIT),
                "active": unit_state(sys, "is-active", NEWT_UNIT),
                "current": present.unwrap_or(false),
                "fetching": fetching(sys),
                "downloaded": part(sys).is_file(),
                "version": pin.as_ref().ok().map(|p| p.version.clone()),
            },
        },
        // The layer makes both; without them nothing here can open.
        "ready": sys.path(DROPIN_DIR).is_dir() && sys.path(NEWT_DIR).is_dir(),
        "listen": LISTEN,
    })
}

/// What opening changes, as it was before: put back when a step fails, so a
/// failed open leaves no half-open door (review finding 4).
struct Before {
    /// Each file, its bytes before (None: it did not exist) and its mode.
    files: Vec<(std::path::PathBuf, Option<Vec<u8>>, u32)>,
    socket_enabled: bool,
    newt_enabled: bool,
}

impl Before {
    fn take(sys: &Sys, paths: &[(std::path::PathBuf, u32)]) -> Before {
        Before {
            files: paths
                .iter()
                .map(|(p, mode)| (p.clone(), std::fs::read(p).ok(), *mode))
                .collect(),
            socket_enabled: unit_state(sys, "is-enabled", SOCKET),
            newt_enabled: unit_state(sys, "is-enabled", NEWT_UNIT),
        }
    }

    fn put_back(&self, sys: &Sys, why: String) -> String {
        let mut left = Vec::new();
        for (p, bytes, mode) in &self.files {
            let r = match bytes {
                Some(b) => crate::owner::write_atomic_mode(p, b, *mode).map_err(|e| e.to_string()),
                None => remove(p),
            };
            if let Err(e) = r {
                left.push(e);
            }
        }
        let _ = systemctl(sys, &["daemon-reload"]);
        if !self.newt_enabled {
            let _ = systemctl(sys, &["disable", "--now", NEWT_UNIT]);
        }
        if !self.socket_enabled {
            let _ = systemctl(sys, &["disable", "--now", SOCKET]);
        }
        if left.is_empty() {
            format!("{why}; nothing was changed")
        } else {
            format!("{why}; putting it back failed too: {}", left.join("; "))
        }
    }
}

/// `door.drivetek-connect.open`. `pin` is this build's, or a test's. With a
/// connector, newt must be downloaded first (`door.newt.fetch`).
pub fn open(sys: &Sys, config_dir: &Path, o: &Open, pin: &Pin) -> Result<Value, String> {
    let o = check(o)?;
    if !sys.path(DROPIN_DIR).is_dir() {
        return Err(format!(
            "{DROPIN_DIR} does not exist: haseen layer apply console makes it"
        ));
    }
    // newt first: a download that is not the pinned file changes nothing.
    let fetched = match &o.connector {
        Some(_) => install_download(sys, pin)?,
        None => false,
    };
    let env = config_dir.join(NEWT_ENV);
    let blueprint = config_dir.join(BLUEPRINT);
    let before = Before::take(
        sys,
        &[
            (sys.path(DROPIN), 0o644),
            (env.clone(), 0o600),
            (blueprint.clone(), 0o600),
        ],
    );
    let steps = || -> Result<(), String> {
        write(&sys.path(DROPIN), &render_dropin(&o), 0o644)?;
        if let Some(c) = &o.connector {
            // 0600 from the first byte: written to a new file with that mode.
            write(&env, &render_env(c), 0o600)?;
            write(
                &blueprint,
                &render_blueprint(&o.name, &c.grant, &short_host()),
                0o600,
            )?;
        }
        systemctl(sys, &["daemon-reload"])?;
        systemctl(sys, &["enable", "--now", SOCKET])?;
        if o.connector.is_some() {
            systemctl(sys, &["enable", NEWT_UNIT])?;
            // A connector already running reads its new credentials.
            systemctl(sys, &["restart", NEWT_UNIT])?;
        }
        Ok(())
    };
    if let Err(e) = steps() {
        return Err(before.put_back(sys, e));
    }
    restart_web_soon(sys)?;
    let mut summary = format!("Drivetek Connect door opened for https://{}", o.name);
    if let Some(c) = &o.connector {
        summary.push_str(&format!(
            ", newt {} connecting as site {} to {}",
            pin.version, c.site_id, c.endpoint
        ));
        if fetched {
            summary.push_str(" (downloaded, SHA-256 checked)");
        }
    }
    Ok(json!({
        "changed": true,
        "summary": summary,
        "host": o.name,
        "connector": o.connector.is_some(),
        "restart": true,
    }))
}

/// `door.drivetek-connect.close`. haseen's connector goes first, so no tunnel
/// reaches the port while it is freed. Without it, someone else's connector
/// may still point at the port, and another local user could listen there
/// once it is free and stand in for the console at its name: the owner says
/// the resource is gone first (`resource_removed`).
pub fn close(sys: &Sys, config_dir: &Path, resource_removed: bool) -> Result<Value, String> {
    let env = config_dir.join(NEWT_ENV);
    let ours = env.exists() || unit_state(sys, "is-enabled", NEWT_UNIT);
    let open = sys.path(DROPIN).exists();
    if !open && !ours {
        return Ok(json!({ "changed": false }));
    }
    if open && !ours && !resource_removed {
        return Err(format!(
            "remove the console's resource in Drivetek Connect first: closing frees {LISTEN}, which another user here could then take"
        ));
    }
    if ours {
        systemctl(sys, &["disable", "--now", NEWT_UNIT])?;
        remove(&env)?;
        remove(&config_dir.join(BLUEPRINT))?;
    }
    if open {
        systemctl(sys, &["disable", "--now", SOCKET])?;
        remove(&sys.path(DROPIN))?;
        systemctl(sys, &["daemon-reload"])?;
        restart_web_soon(sys)?;
    }
    let summary = if ours {
        "Drivetek Connect door closed and its connector removed; delete its site in Drivetek Connect too"
    } else {
        "Drivetek Connect door closed"
    };
    Ok(json!({ "changed": true, "summary": summary, "restart": open }))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn open() -> Open {
        Open {
            name: "Console-Luna.Example.org".into(),
            user_id: "u_123".into(),
            overlay: None,
            connector: Some(Connector {
                endpoint: "https://connect.example.org/".into(),
                site_id: "abc123".into(),
                secret: "s3cr3tvalue".into(),
                grant: "owner@example.org".into(),
            }),
        }
    }

    #[test]
    fn the_pin_is_read_for_each_architecture() {
        let p = pin_for(RELEASE, "x86_64").unwrap();
        assert_eq!(p.file, "newt_linux_amd64");
        assert_eq!(p.sha256.len(), 64);
        assert!(p
            .url()
            .starts_with("https://github.com/fosrl/newt/releases/download/"));
        assert!(pin_for(RELEASE, "aarch64").is_ok());
        assert!(pin_for(RELEASE, "riscv64").is_err());
        assert!(pin_for("version 1.0\nzz  newt_linux_amd64\n", "x86_64").is_err());
        assert!(pin_for("version ../x\n", "x86_64").is_err());
    }

    #[test]
    fn everything_is_checked_before_it_is_written() {
        let o = check(&open()).unwrap();
        assert_eq!(o.name, "console-luna.example.org");
        assert_eq!(
            o.connector.as_ref().unwrap().endpoint,
            "https://connect.example.org"
        );
        let bad = |f: &dyn Fn(&mut Open)| {
            let mut o = open();
            f(&mut o);
            check(&o).is_err()
        };
        assert!(bad(&|o| o.name = "luna".into()), "a full name");
        assert!(bad(&|o| o.name = "a\"b.example.org".into()));
        assert!(bad(&|o| o.user_id = "u 1".into()));
        assert!(bad(&|o| o.user_id = "u%n".into()), "a systemd specifier");
        assert!(bad(&|o| o.overlay = Some("10.0.0.0/99".into())));
        let c = |f: &dyn Fn(&mut Connector)| bad(&|o: &mut Open| f(o.connector.as_mut().unwrap()));
        assert!(c(&|c| c.endpoint = "http://connect.example.org".into()));
        assert!(c(&|c| c.endpoint = "https://connect.example.org/x".into()));
        assert!(c(&|c| c.site_id = "a-b".into()));
        assert!(c(&|c| c.secret = "short".into()));
        assert!(c(&|c| c.secret = "has\nnewline0".into()));
        assert!(c(&|c| c.grant = "owner".into()));
        assert!(c(&|c| c.grant = "a b@example.org".into()));
    }

    #[test]
    fn the_secret_is_never_printed() {
        let text = format!("{:?}", open());
        assert!(!text.contains("s3cr3tvalue"), "{text}");
        assert!(text.contains("withheld"));
    }

    #[test]
    fn the_files_say_what_the_command_wrote() {
        let o = check(&open()).unwrap();
        let d = render_dropin(&o);
        assert!(d.contains("Sockets=haseen-console-drivetek-connect.socket\n"));
        assert!(d.contains(
            "Environment=\"HASEEN_CONSOLE_DRIVETEK_CONNECT_HOST=console-luna.example.org\"\n"
        ));
        assert_eq!(
            dropin_value(&d, "HASEEN_CONSOLE_DRIVETEK_CONNECT_USER_ID").as_deref(),
            Some("u_123")
        );
        // The layer moves a drop-in written before plan 303 by renaming
        // its lines (console_renamed_dropin in lib/console.sh, and
        // tests/test-console.sh holds the same text): it must stay what
        // this writes.
        let mut with_overlay = o.clone();
        with_overlay.overlay = Some("10.90.128.0/24".into());
        assert_eq!(
            render_dropin(&with_overlay),
            "# Written by the haseen console's helper (plans 275 and 289): the Overview\n\
             # or `haseen console door drivetek-connect` closes the door and removes it.\n\
             [Unit]\nWants=haseen-console-drivetek-connect.socket\nAfter=haseen-console-drivetek-connect.socket\n\n\
             [Service]\nSockets=haseen-console-drivetek-connect.socket\n\
             Environment=\"HASEEN_CONSOLE_DRIVETEK_CONNECT_HOST=console-luna.example.org\"\n\
             Environment=\"HASEEN_CONSOLE_DRIVETEK_CONNECT_USER_ID=u_123\"\n\
             Environment=\"HASEEN_CONSOLE_DRIVETEK_CONNECT_OVERLAY=10.90.128.0/24\"\n"
        );
        let b = render_blueprint(&o.name, "owner@example.org", "luna");
        assert!(b.contains("  haseen-console-luna:\n"));
        assert!(b.contains("    destination: \"127.0.0.1\"\n    destination-port: 8744\n"));
        assert!(b.contains("      - \"owner@example.org\"\n"));
        let e = render_env(o.connector.as_ref().unwrap());
        assert_eq!(
            env_value(&e, "PANGOLIN_ENDPOINT").as_deref(),
            Some("https://connect.example.org")
        );
    }
}
