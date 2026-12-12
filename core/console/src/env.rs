//! Environment variables by scope (plan 278).
//!
//! | Scope | File | Applies after |
//! |---|---|---|
//! | login shells | `/etc/profile.d/haseen-console.sh` | a new login shell |
//! | the graphical session | `/etc/environment.d/60-haseen-console.conf` | logging in again |
//! | Hyprland | `/etc/xdg/uwsm/env-hyprland.d/60-haseen-console`, which uwsm sources for a Hyprland session before the user's own `~/.config/uwsm` files | logging in to Hyprland again |
//! | one service | `/etc/haseen/console/env/<unit>.env` (0600), which every service reads through the layer's `service.d` drop-in | the service's restart |
//! | `/etc/environment` | its lines, edited one at a time | logging in again |
//!
//! The console's own files are written whole and read back strictly: a
//! file edited by hand is reported, never rewritten. `/etc/environment` is
//! pam's: one variable changes at a time and every other line stays.
//!
//! Each format has its own writer. A login shell's value is single-quoted,
//! so anything printable is safe there, and so is Hyprland's: uwsm sources
//! its file with `sh` too. The other three formats expand `$`
//! and treat backslashes and quotes their own ways (environment.d(5),
//! systemd.exec(5), pam_env.conf(5)), so their values are plain: none of
//! `$ \ " ' \``, and no space at either end.
//!
//! A service's values live in a 0600 file, so `systemctl show` never shows
//! them; one marked secret is never sent to the page either, only a short
//! fingerprint to tell values apart.

use crate::change::{self, Sys};
use serde_json::{json, Value};

pub const PROFILE: &str = "/etc/profile.d/haseen-console.sh";
pub const SESSION_DIR: &str = "/etc/environment.d";
pub const SESSION: &str = "/etc/environment.d/60-haseen-console.conf";
pub const ETC_ENVIRONMENT: &str = "/etc/environment";
/// uwsm sources `env-hyprland.d` in every XDG config directory, the system's
/// first, so a user's own `~/.config/uwsm` files win over this one.
pub const HYPRLAND_DIR: &str = "/etc/xdg/uwsm/env-hyprland.d";
pub const HYPRLAND: &str = "/etc/xdg/uwsm/env-hyprland.d/60-haseen-console";
pub const SERVICE_DIR: &str = "/etc/haseen/console/env";
pub const MAX_VARS: usize = 64;
pub const MAX_VALUE: usize = 4096;

const HEADER: &str =
    "# Written by the haseen console (plan 278): its Variables page rewrites this file whole.\n";
const SECRET_MARK: &str = "# secret: ";

/// Where a variable lives.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Scope {
    Login,
    Session,
    Hyprland,
    Service,
    Environment,
}

impl Scope {
    pub fn parse(s: &str) -> Option<Scope> {
        match s {
            "login" => Some(Scope::Login),
            "session" => Some(Scope::Session),
            "hyprland" => Some(Scope::Hyprland),
            "service" => Some(Scope::Service),
            "environment" => Some(Scope::Environment),
            _ => None,
        }
    }

    fn words(self) -> &'static str {
        match self {
            Scope::Login => "login shells",
            Scope::Session => "the graphical session",
            Scope::Hyprland => "Hyprland",
            Scope::Service => "a service",
            Scope::Environment => "/etc/environment",
        }
    }
}

/// One variable as a file holds it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Var {
    pub key: String,
    pub value: String,
    pub secret: bool,
}

// --- checks -------------------------------------------------------------------------

pub fn valid_key(k: &str) -> bool {
    let b = k.as_bytes();
    (1..=64).contains(&b.len())
        && (b[0].is_ascii_alphabetic() || b[0] == b'_')
        && b.iter().all(|c| c.is_ascii_alphanumeric() || *c == b'_')
}

/// Keys refused in every scope: each makes a program load other code or
/// find other commands, or breaks a shell's start. Login shells, the session
/// and `/etc/environment` reach root's own sessions (`sudo -i`, `su -`,
/// pam_env in system-auth), so one list holds everywhere (env review,
/// finding 1). The console's owner is root-equivalent by design, through a
/// passkey check; this list keeps a value from quietly turning a stolen
/// session, or a file the owner's account can write, into lasting root.
fn refused(k: &str) -> bool {
    const KEYS: &[&str] = &[
        "PATH",
        "HOME",
        "SHELL",
        "USER",
        "LOGNAME",
        "ENV",
        "PROMPT_COMMAND",
        "PS1",
        "PS2",
        "PS3",
        "PS4",
        "IFS",
        "SHELLOPTS",
        "BASHOPTS",
        "UID",
        "EUID",
        "PPID",
        "GROUPS",
        "CDPATH",
        "GLOBIGNORE",
        "FPATH",
        "ZDOTDIR",
        "TMPDIR",
        "GCONV_PATH",
        "HOSTALIASES",
        "LOCPATH",
        "NLSPATH",
        "CLASSPATH",
        "JAVA_TOOL_OPTIONS",
        "_JAVA_OPTIONS",
        "JDK_JAVA_OPTIONS",
        "GTK_PATH",
        "GTK_MODULES",
        "GTK_EXE_PREFIX",
        "GTK_IM_MODULE_FILE",
        "QT_PLUGIN_PATH",
        "QT_QPA_PLATFORM_PLUGIN_PATH",
        "TCLLIBPATH",
        "NOTIFY_SOCKET",
        "MAINPID",
        "MANAGERPID",
        "CREDENTIALS_DIRECTORY",
        "INVOCATION_ID",
        "JOURNAL_STREAM",
        "WATCHDOG_USEC",
        "WATCHDOG_PID",
        "SSH_AUTH_SOCK",
    ];
    const PREFIXES: &[&str] = &[
        "LD_",
        "BASH_",
        "PYTHON",
        "PERL",
        "RUBY",
        "GEM_",
        "NODE_",
        "LUA_",
        "OPENSSL_",
        "GIO_",
        "GST_PLUGIN",
        "SYSTEMD_",
        "LISTEN_",
        "GIT_",
        "DYLD_",
        "MALLOC_",
        "GLIBC_",
    ];
    KEYS.contains(&k) || PREFIXES.iter().any(|p| k.starts_with(p)) || k.contains("PRELOAD")
}

fn check_key(k: &str) -> Result<(), String> {
    if !valid_key(k) {
        return Err(
            "a name is letters, digits and underscores, not starting with a digit, 64 at most"
                .into(),
        );
    }
    if refused(k) {
        return Err(format!(
            "{k} is refused: it changes how programs find commands, load code or start (set it in your own shell's configuration)"
        ));
    }
    Ok(())
}

fn check_value(scope: Scope, v: &str) -> Result<(), String> {
    if v.len() > MAX_VALUE || v.chars().any(char::is_control) {
        return Err(format!("a value is one line of at most {MAX_VALUE} bytes"));
    }
    let quoted = matches!(scope, Scope::Login | Scope::Hyprland);
    if !quoted && (v.contains(['$', '\\', '"', '\'', '`']) || v.trim() != v) {
        return Err(format!(
            "for {} a value has no $, \\, quotes or backticks, and no space at either end",
            scope.words()
        ));
    }
    // pam_env ends a value at `#`, where systemd keeps it (env review,
    // finding 3).
    if scope == Scope::Environment && v.contains('#') {
        return Err("a value in /etc/environment has no #: pam reads the rest as a comment".into());
    }
    // systemd's session generator drops `KEY=` (finding 6).
    if scope == Scope::Session && v.is_empty() {
        return Err(
            "the graphical session takes no empty value: remove the variable instead".into(),
        );
    }
    Ok(())
}

/// A unit the console may give variables to: a `.service` by its full name
/// that is not the console itself, sshd, systemd's own, D-Bus, polkit, a
/// login prompt or display manager, the network, or a door's connector,
/// under any of its names (env review, finding 11). `loaded`: it must be
/// installed, which a removal does not ask (finding 8).
pub fn check_unit(sys: &Sys, unit: &str, loaded: bool) -> Result<(), String> {
    let b = unit.as_bytes();
    let name_ok = unit.len() <= 128
        && unit.len() > ".service".len()
        && unit.ends_with(".service")
        && b[0].is_ascii_alphanumeric()
        && b.iter()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, b':' | b'_' | b'.' | b'@' | b'-'))
        && !unit.contains("..")
        && !unit.ends_with("@.service");
    if !name_ok {
        return Err("a unit is a service's full name, as caddy.service".into());
    }
    let refuse = || {
        format!(
            "{unit} is not one the console changes: the console itself, sshd, systemd's own units, D-Bus, polkit, logins, the network and door connectors are left alone"
        )
    };
    if denied_unit(unit) {
        return Err(refuse());
    }
    if !loaded {
        return Ok(());
    }
    let out = change::run(
        sys,
        "systemctl",
        &["show", "-p", "LoadState", "-p", "Id", "-p", "Names", unit],
    )
    .map_err(|e| e.to_string())?;
    let field = |k: &str| {
        out.stdout
            .lines()
            .find_map(|l| l.strip_prefix(k).and_then(|r| r.strip_prefix('=')))
            .unwrap_or("")
            .to_string()
    };
    if field("LoadState") != "loaded" {
        return Err(format!("there is no service {unit} on this machine"));
    }
    let names = format!("{} {}", field("Id"), field("Names"));
    if names.split_whitespace().any(denied_unit) {
        return Err(refuse());
    }
    Ok(())
}

fn denied_unit(unit: &str) -> bool {
    const PREFIXES: &[&str] = &[
        "haseen-console",
        "systemd",
        "dbus",
        "polkit",
        "sshd",
        "getty@",
        "serial-getty@",
        "container-getty@",
        "console-getty",
        "autovt@",
        "user@",
        "user-runtime-dir@",
        "emergency",
        "rescue",
        "initrd-",
        "tailscaled",
        "newt",
        "display-manager",
        "greetd",
        "sddm",
        "gdm",
        "lightdm",
        "lxdm",
        "xdm",
        "plasmalogin",
        "cosmic-greeter",
        "ly.service",
        "ly@",
        "NetworkManager",
        "wpa_supplicant",
        "iwd",
        "connman",
    ];
    PREFIXES.iter().any(|p| unit.starts_with(p))
}

// --- formats ------------------------------------------------------------------------

fn sh_quote(v: &str) -> String {
    format!("'{}'", v.replace('\'', r"'\''"))
}

fn render_profile(vars: &[Var]) -> String {
    let mut s = String::from(HEADER);
    for v in vars {
        s.push_str(&format!("export {}={}\n", v.key, sh_quote(&v.value)));
    }
    s
}

fn render_plain(vars: &[Var], secrets: bool) -> String {
    let mut s = String::from(HEADER);
    if secrets {
        let keys: Vec<&str> = vars
            .iter()
            .filter(|v| v.secret)
            .map(|v| v.key.as_str())
            .collect();
        if !keys.is_empty() {
            s.push_str(&format!("{SECRET_MARK}{}\n", keys.join(" ")));
        }
    }
    for v in vars {
        s.push_str(&format!("{}={}\n", v.key, v.value));
    }
    s
}

/// Reads a login-shell file back; anything `render_profile` would not have
/// written is an error.
pub fn parse_profile(text: &str) -> Result<Vec<Var>, String> {
    let mut out = Vec::new();
    for line in text
        .lines()
        .filter(|l| !l.is_empty() && !l.starts_with('#'))
    {
        let rest = line
            .strip_prefix("export ")
            .ok_or("a line is not an export")?;
        let (key, quoted) = rest.split_once('=').ok_or("a line has no =")?;
        let inner = quoted
            .strip_prefix('\'')
            .and_then(|q| q.strip_suffix('\''))
            .ok_or("a value is not quoted")?;
        let value = inner.replace(r"'\''", "'");
        if sh_quote(&value) != quoted || !valid_key(key) {
            return Err("a line is not one the console writes".into());
        }
        out.push(Var {
            key: key.into(),
            value,
            secret: false,
        });
    }
    check_read(&out, text, render_profile(&out))
}

/// Reads an environment.d or service file back.
pub fn parse_plain(text: &str, secrets: bool) -> Result<Vec<Var>, String> {
    let mut secret_keys: Vec<String> = Vec::new();
    let mut out: Vec<Var> = Vec::new();
    for line in text.lines().filter(|l| !l.is_empty()) {
        if let Some(keys) = line.strip_prefix(SECRET_MARK).filter(|_| secrets) {
            secret_keys = keys.split(' ').map(str::to_string).collect();
            continue;
        }
        if line.starts_with('#') {
            continue;
        }
        let (key, value) = line.split_once('=').ok_or("a line has no =")?;
        if !valid_key(key) || check_value(Scope::Session, value).is_err() {
            return Err("a line is not one the console writes".into());
        }
        out.push(Var {
            key: key.into(),
            value: value.into(),
            secret: false,
        });
    }
    for v in &mut out {
        v.secret = secret_keys.contains(&v.key);
    }
    check_read(&out, text, render_plain(&out, secrets))
}

fn check_read(vars: &[Var], text: &str, rendered: String) -> Result<Vec<Var>, String> {
    if rendered != text {
        return Err("the file was edited by hand".into());
    }
    let mut keys: Vec<&str> = vars.iter().map(|v| v.key.as_str()).collect();
    keys.sort_unstable();
    keys.dedup();
    if keys.len() != vars.len() {
        return Err("a name is set twice".into());
    }
    Ok(vars.to_vec())
}

/// `/etc/environment`'s variables, as pam_env reads them: `NAME=VALUE`
/// lines, an `export ` before them ignored. Other lines are kept and not
/// listed.
pub fn parse_environment(text: &str) -> Vec<Var> {
    text.lines()
        .filter_map(environment_line)
        .map(|(k, v)| Var {
            key: k.into(),
            value: v.into(),
            secret: false,
        })
        .collect()
}

fn environment_line(line: &str) -> Option<(&str, &str)> {
    let l = line.trim_start();
    if l.starts_with('#') {
        return None;
    }
    let l = l.strip_prefix("export ").unwrap_or(l);
    let (k, v) = l.split_once('=')?;
    valid_key(k).then_some((k, v))
}

/// `/etc/environment` with one variable set (its first line replaced, any
/// later line for it removed, or a line added) or removed; every other
/// line stays as it was.
pub fn edit_environment(text: &str, key: &str, value: Option<&str>) -> String {
    let mut out = String::with_capacity(text.len() + 64);
    let mut done = false;
    for line in text.split_inclusive('\n') {
        let body = line.strip_suffix('\n').unwrap_or(line);
        if environment_line(body).is_some_and(|(k, _)| k == key) {
            if let (Some(v), false) = (value, done) {
                out.push_str(&format!("{key}={v}\n"));
            }
            done = true;
            continue;
        }
        out.push_str(line);
    }
    if let (Some(v), false) = (value, done) {
        if !out.is_empty() && !out.ends_with('\n') {
            out.push('\n');
        }
        out.push_str(&format!("{key}={v}\n"));
    }
    out
}

// --- reading -------------------------------------------------------------------------

fn read(sys: &Sys, abs: &str) -> Result<Option<String>, String> {
    match std::fs::read_to_string(sys.path(abs)) {
        Ok(t) => Ok(Some(t)),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(e) => Err(format!("{abs}: {e}")),
    }
}

fn service_file(unit: &str) -> String {
    format!("{SERVICE_DIR}/{unit}.env")
}

fn scope_vars(sys: &Sys, scope: Scope, unit: &str) -> Result<Vec<Var>, String> {
    match scope {
        Scope::Login => read(sys, PROFILE)?.map_or(Ok(Vec::new()), |t| parse_profile(&t)),
        Scope::Session => read(sys, SESSION)?.map_or(Ok(Vec::new()), |t| parse_plain(&t, false)),
        Scope::Hyprland => read(sys, HYPRLAND)?.map_or(Ok(Vec::new()), |t| parse_profile(&t)),
        Scope::Service => {
            read(sys, &service_file(unit))?.map_or(Ok(Vec::new()), |t| parse_plain(&t, true))
        }
        Scope::Environment => Ok(read(sys, ETC_ENVIRONMENT)?
            .map(|t| parse_environment(&t))
            .unwrap_or_default()),
    }
}

/// A short keyed fingerprint of a secret, to tell values apart: an HMAC
/// with a key only the helper holds, so it cannot be tested against guesses
/// (env review, finding 10).
fn fingerprint(sys: &Sys, v: &str) -> String {
    crate::session::hmac(&fingerprint_key(sys), &[v.as_bytes()])
        .iter()
        .take(4)
        .map(|b| format!("{b:02x}"))
        .collect()
}

/// The same keyed fingerprint, for another secret the page must not show
/// (the CPA key, plan 279).
pub fn keyed_fingerprint(sys: &Sys, v: &str) -> String {
    fingerprint(sys, v)
}

fn fingerprint_key(sys: &Sys) -> [u8; 32] {
    let p = sys.state_dir.join("env-fingerprint.key");
    if let Ok(b) = std::fs::read(&p) {
        if let Ok(k) = <[u8; 32]>::try_from(b.as_slice()) {
            return k;
        }
    }
    let k = crate::owner::random_bytes::<32>().unwrap_or([0; 32]);
    let _ = crate::owner::write_atomic(&p, &k);
    let _ = change::set_mode(&p, 0o600);
    k
}

fn shown(sys: &Sys, vars: &[Var]) -> Value {
    vars.iter()
        .map(|v| {
            if v.secret {
                json!({ "key": v.key, "secret": true, "fingerprint": fingerprint(sys, &v.value) })
            } else {
                json!({ "key": v.key, "value": v.value, "secret": false })
            }
        })
        .collect()
}

fn listed(sys: &Sys, scope: Scope) -> Value {
    match scope_vars(sys, scope, "") {
        Ok(v) => json!({ "vars": shown(sys, &v) }),
        Err(e) => json!({ "vars": [], "error": e }),
    }
}

/// Services that may be given variables, for the form's list.
fn candidates(sys: &Sys) -> Vec<String> {
    let Ok(out) = change::run(
        sys,
        "systemctl",
        &[
            "list-unit-files",
            "--type=service",
            "--no-legend",
            "--no-pager",
        ],
    ) else {
        return Vec::new();
    };
    let mut v: Vec<String> = out
        .stdout
        .lines()
        .filter_map(|l| l.split_whitespace().next())
        .filter(|u| u.ends_with(".service") && !u.ends_with("@.service") && !denied_unit(u))
        .take(400)
        .map(str::to_string)
        .collect();
    v.sort();
    v
}

/// `env.status`.
pub fn status(sys: &Sys) -> Value {
    let mut services = Vec::new();
    if let Ok(d) = std::fs::read_dir(sys.path(SERVICE_DIR)) {
        let mut units: Vec<String> = d
            .filter_map(Result::ok)
            .filter_map(|e| {
                e.file_name()
                    .to_str()?
                    .strip_suffix(".env")
                    .map(str::to_string)
            })
            .collect();
        units.sort();
        for unit in units.into_iter().take(64) {
            services.push(match scope_vars(sys, Scope::Service, &unit) {
                Ok(v) => json!({ "unit": unit, "vars": shown(sys, &v) }),
                Err(e) => json!({ "unit": unit, "vars": [], "error": e }),
            });
        }
    }
    let mut session = listed(sys, Scope::Session);
    session["available"] = sys.path(SESSION_DIR).is_dir().into();
    let mut hyprland = listed(sys, Scope::Hyprland);
    hyprland["available"] = sys.path(HYPRLAND_DIR).is_dir().into();
    json!({
        "login": listed(sys, Scope::Login),
        "session": session,
        "hyprland": hyprland,
        "environment": listed(sys, Scope::Environment),
        "services": services,
        "units": candidates(sys),
    })
}

// --- writing -------------------------------------------------------------------------

/// What a change asks.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Change {
    pub scope: Scope,
    pub unit: String,
    pub key: String,
    /// None removes the variable.
    pub value: Option<String>,
    pub secret: bool,
    /// For a service: restart it now if it runs.
    pub restart: bool,
}

/// `env.set` and `env.remove`.
pub fn apply(sys: &Sys, c: &Change) -> Result<Value, String> {
    if c.value.is_some() {
        check_key(&c.key)?;
    } else if !valid_key(&c.key) {
        return Err("not a variable name".into());
    }
    if let Some(v) = &c.value {
        check_value(c.scope, v)?;
        // The page never shows a secret, so an edit that sends none would
        // blank it (env review, finding 9).
        if c.secret && v.is_empty() {
            return Err("type the secret's value again: it is never shown".into());
        }
    }
    if c.secret && c.scope != Scope::Service {
        return Err(
            "only a service's values can be secret: the other files are readable by every user"
                .into(),
        );
    }
    if c.scope == Scope::Service {
        check_unit(sys, &c.unit, c.value.is_some())?;
    }
    if c.scope == Scope::Environment {
        return apply_environment(sys, c);
    }
    let unit = c.unit.as_str();
    let mut vars = scope_vars(sys, c.scope, unit)
        .map_err(|e| format!("{e}: the console changes nothing there until it is put right"))?;
    let at = vars.iter().position(|v| v.key == c.key);
    match (&c.value, at) {
        (Some(v), Some(i)) => {
            let new = Var {
                key: c.key.clone(),
                value: v.clone(),
                secret: c.secret,
            };
            if vars[i] == new {
                return Ok(json!({ "changed": false }));
            }
            vars[i] = new;
        }
        (Some(v), None) => {
            if vars.len() >= MAX_VARS {
                return Err(format!("{MAX_VARS} variables at most in one place"));
            }
            vars.push(Var {
                key: c.key.clone(),
                value: v.clone(),
                secret: c.secret,
            });
        }
        (None, Some(i)) => {
            vars.remove(i);
        }
        (None, None) => return Err(format!("{} is not set there", c.key)),
    }
    match c.scope {
        Scope::Login => write_file(sys, PROFILE, &render_profile(&vars), 0o644, vars.is_empty())?,
        Scope::Session => {
            if !sys.path(SESSION_DIR).is_dir() {
                return Err(format!(
                    "{SESSION_DIR} does not exist: haseen layer apply console makes it"
                ));
            }
            write_file(
                sys,
                SESSION,
                &render_plain(&vars, false),
                0o644,
                vars.is_empty(),
            )?
        }
        Scope::Hyprland => {
            if !sys.path(HYPRLAND_DIR).is_dir() {
                return Err(format!(
                    "{HYPRLAND_DIR} does not exist: haseen layer apply console makes it"
                ));
            }
            write_file(
                sys,
                HYPRLAND,
                &render_profile(&vars),
                0o644,
                vars.is_empty(),
            )?
        }
        Scope::Service => write_service(sys, unit, &vars, c.restart)?,
        Scope::Environment => unreachable!("handled above"),
    }
    Ok(json!({ "changed": true, "summary": summary(c) }))
}

fn summary(c: &Change) -> String {
    let place = match c.scope {
        Scope::Service => c.unit.clone(),
        s => s.words().to_string(),
    };
    match &c.value {
        Some(_) => format!("{} set for {place}", c.key),
        None => format!("{} removed from {place}", c.key),
    }
}

/// Writes one of the console's files whole (or removes it when nothing is
/// left in it).
fn write_file(sys: &Sys, abs: &str, text: &str, mode: u32, remove: bool) -> Result<(), String> {
    let p = sys.path(abs);
    if remove {
        return match std::fs::remove_file(&p) {
            Ok(()) => Ok(()),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(()),
            Err(e) => Err(format!("{abs}: {e}")),
        };
    }
    if let Some(dir) = p.parent() {
        std::fs::create_dir_all(dir).map_err(|e| format!("{abs}: {e}"))?;
    }
    crate::owner::write_atomic(&p, text.as_bytes()).map_err(|e| format!("{abs}: {e}"))?;
    change::set_mode(&p, mode).map_err(|e| format!("{abs}: {e}"))
}

/// A service's file. Every service reads its own through the layer's
/// top-level drop-in (`service.d`, `EnvironmentFile=-...%n.env`), so nothing
/// in /etc/systemd/system changes and systemd needs no reload (env review,
/// finding 5); a missing file is ignored. The service restarts when asked
/// and running, without waiting on it.
fn write_service(sys: &Sys, unit: &str, vars: &[Var], restart: bool) -> Result<(), String> {
    let file = service_file(unit);
    let backup = change::backup(sys, &file).map_err(|e| e.to_string())?;
    if let Err(e) = write_file(
        sys,
        &file,
        &render_plain(vars, true),
        0o600,
        vars.is_empty(),
    ) {
        return Err(
            match change::restore_files(sys, std::slice::from_ref(&backup)) {
                Ok(()) => format!("{e}; nothing changed"),
                Err(r) => format!("{e}; putting the file back failed too: {r}"),
            },
        );
    }
    if restart {
        let out = change::run(sys, "systemctl", &["try-restart", "--no-block", unit])
            .map_err(|e| e.to_string())?;
        if !out.ok {
            return Err(format!(
                "saved, but {unit} did not restart: {}",
                out.stderr.trim()
            ));
        }
    }
    Ok(())
}

/// One variable of `/etc/environment`, written in place: the helper may
/// write that file but not create files beside it in /etc.
fn apply_environment(sys: &Sys, c: &Change) -> Result<Value, String> {
    let current = read(sys, ETC_ENVIRONMENT)?.unwrap_or_default();
    let had: Vec<Var> = parse_environment(&current)
        .into_iter()
        .filter(|v| v.key == c.key)
        .collect();
    match (&c.value, had.as_slice()) {
        (None, []) => return Err(format!("{} is not set in /etc/environment", c.key)),
        (Some(v), [h]) if *v == h.value => return Ok(json!({ "changed": false })),
        _ => {}
    }
    let text = edit_environment(&current, &c.key, c.value.as_deref());
    write_in_place(sys, ETC_ENVIRONMENT, &text)?;
    Ok(json!({ "changed": true, "summary": summary(c) }))
}

/// Writes a file in place, after checking it is still the one in /etc: a
/// file replaced by rename (a package upgrade, an editor) leaves the
/// helper's bind mount on the old one (env review, finding 4). A write that
/// fails puts the old text back.
fn write_in_place(sys: &Sys, abs: &str, text: &str) -> Result<(), String> {
    use std::io::Write;
    use std::os::unix::fs::MetadataExt;
    let p = sys.path(abs);
    let old = std::fs::read_to_string(&p).unwrap_or_default();
    let open = || {
        std::fs::OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(true)
            .open(&p)
    };
    let mut f = open().map_err(|e| format!("{abs}: {e}"))?;
    if f.metadata().map(|m| m.nlink()).unwrap_or(0) == 0 {
        return Err(format!(
            "{abs} was replaced since the helper started: sudo systemctl restart haseen-console-helper"
        ));
    }
    if let Err(e) = f.write_all(text.as_bytes()).and_then(|()| f.sync_all()) {
        drop(f);
        let back = open().and_then(|mut g| g.write_all(old.as_bytes()).and_then(|()| g.sync_all()));
        return Err(match back {
            Ok(()) => format!("{abs}: {e}; nothing changed"),
            Err(r) => format!("{abs}: {e}; putting it back failed too: {r}"),
        });
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn var(k: &str, v: &str, secret: bool) -> Var {
        Var {
            key: k.into(),
            value: v.into(),
            secret,
        }
    }

    #[test]
    fn each_format_reads_back_what_it_writes() {
        let vars = vec![
            var("EDITOR", "nvim", false),
            var("GREETING", "it's \"here\" $HOME", false),
        ];
        let p = render_profile(&vars);
        assert!(
            p.contains("export GREETING='it'\\''s \"here\" $HOME'\n"),
            "{p}"
        );
        assert_eq!(parse_profile(&p).unwrap(), vars);
        let plain = vec![var("A", "one two", false), var("TOKEN", "s3cret", true)];
        let s = render_plain(&plain, true);
        assert!(
            s.contains("# secret: TOKEN\nA=one two\nTOKEN=s3cret\n"),
            "{s}"
        );
        assert_eq!(parse_plain(&s, true).unwrap(), plain);
    }

    #[test]
    fn a_file_edited_by_hand_is_refused() {
        assert!(parse_profile(&format!("{HEADER}export A=$(id)\n")).is_err());
        assert!(parse_profile(&format!("{HEADER}export A='x'; id\n")).is_err());
        assert!(parse_profile(&format!("{HEADER}echo hi\n")).is_err());
        assert!(parse_plain(&format!("{HEADER}A=1\nA=2\n"), false).is_err());
        assert!(parse_plain(&format!("{HEADER}A=$B\n"), false).is_err());
        assert!(parse_plain(&format!("{HEADER}# a note\nA=1\n"), false).is_err());
    }

    #[test]
    fn keys_and_values_are_checked_by_scope() {
        assert!(check_key("EDITOR").is_ok());
        assert!(check_key("QT_QPA_PLATFORM").is_ok());
        assert!(check_key("GTK_THEME").is_ok());
        for bad in [
            "",
            "1A",
            "A-B",
            "A B",
            "PATH",
            "LD_LIBRARY_PATH",
            "MY_PRELOAD",
            "BASH_ENV",
            "BASH_FUNC_x%%",
            "PROMPT_COMMAND",
            "UID",
            "PYTHONUSERBASE",
            "OPENSSL_CONF",
            "JAVA_TOOL_OPTIONS",
            "GIO_EXTRA_MODULES",
            "LUA_INIT",
            "NODE_OPTIONS",
            "NOTIFY_SOCKET",
            "SYSTEMD_LOG_LEVEL",
            "HOME",
            "TMPDIR",
        ] {
            assert!(check_key(bad).is_err(), "{bad}");
        }
        assert!(check_value(Scope::Login, "it's $HOME").is_ok());
        assert!(check_value(Scope::Login, "a\nb").is_err());
        for bad in ["$HOME", "a\\b", "\"x\"", "it's", " x", "x ", "`id`"] {
            assert!(check_value(Scope::Session, bad).is_err(), "{bad:?}");
            assert!(check_value(Scope::Service, bad).is_err(), "{bad:?}");
        }
        assert!(check_value(Scope::Environment, "en_US.UTF-8 and more").is_ok());
        assert!(
            check_value(Scope::Environment, "a#b").is_err(),
            "pam ends a value at #"
        );
        assert!(check_value(Scope::Service, "a#b").is_ok());
        assert!(
            check_value(Scope::Session, "").is_err(),
            "the generator drops KEY="
        );
        assert!(check_value(Scope::Service, "").is_ok());
    }

    #[test]
    fn edits_one_variable_of_etc_environment_and_keeps_the_rest() {
        let t = "# pam's file\nLANG=C\nexport EDITOR=vi\nweird line\nEDITOR=nano\n";
        assert_eq!(
            edit_environment(t, "EDITOR", Some("nvim")),
            "# pam's file\nLANG=C\nEDITOR=nvim\nweird line\n"
        );
        assert_eq!(
            edit_environment(t, "LANG", None),
            "# pam's file\nexport EDITOR=vi\nweird line\nEDITOR=nano\n"
        );
        assert_eq!(edit_environment("A=1", "B", Some("2")), "A=1\nB=2\n");
        assert_eq!(
            parse_environment(t)
                .iter()
                .map(|v| v.key.as_str())
                .collect::<Vec<_>>(),
            ["LANG", "EDITOR", "EDITOR"]
        );
    }

    #[test]
    fn units_are_full_service_names_and_not_the_machines_own() {
        for bad in [
            "sshd.service",
            "systemd-logind.service",
            "haseen-console-helper.service",
            "dbus.service",
            "getty@tty1.service",
            "user@1000.service",
        ] {
            assert!(denied_unit(bad), "{bad}");
        }
        for bad in [
            "NetworkManager.service",
            "lightdm.service",
            "ly@tty2.service",
            "iwd.service",
        ] {
            assert!(denied_unit(bad), "{bad}");
        }
        assert!(!denied_unit("caddy.service"));
        assert!(!denied_unit("lyrics.service"), "ly.service, not every ly*");
    }
}
