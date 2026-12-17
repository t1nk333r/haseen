//! Samba shares and users (plan 277).
//!
//! The console's shares live in one file of their own,
//! `/etc/samba/haseen-console-shares.conf`, which `smb.conf` pulls in with
//! one `include =` line; the console writes that line once and never edits
//! `smb.conf` otherwise. Shares defined elsewhere in `smb.conf` are listed
//! and left alone. Every change writes the file whole, has `testparm` check
//! the configuration and puts the old file back if it refuses, then reloads
//! smbd when it runs.
//!
//! Samba's tools change their own user and groups even when root runs them
//! (`setresuid`, `setgroups`), which the helper's system call filter does
//! not allow. They run in a transient unit of their own instead
//! (`systemd-run --pipe --wait`), sandboxed to Samba's directories; a
//! password goes in on standard input, never in an argument.
//!
//! None of this can lock the owner out, so there is no two-minute rollback:
//! a share or a user is undone by changing it back.

use crate::change::{self, Output, Sys, UnitState};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::path::Path;

pub const CONF: &str = "/etc/samba/smb.conf";
pub const SHARES: &str = "/etc/samba/haseen-console-shares.conf";
pub const UNIT: &str = "smb.service";
pub const NMB: &str = "nmb.service";
/// Where a shared folder may be.
pub const ROOTS: [&str; 4] = ["/home", "/srv", "/mnt", "/media"];
/// The most shares the file holds, and folders a browse lists.
pub const MAX_SHARES: usize = 64;
pub const MAX_LISTED: usize = 200;

const HEADER: &str = "# Written by the haseen console (plan 277): its Sharing page rewrites this\n# file whole. Shares of your own belong in smb.conf.\n";
const INCLUDE: &str = "include = /etc/samba/haseen-console-shares.conf";
/// Names Samba keeps for itself.
const RESERVED: [&str; 5] = ["global", "homes", "printers", "print$", "ipc$"];

/// One share, as the page edits it.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Share {
    pub name: String,
    pub path: String,
    #[serde(default)]
    pub comment: String,
    pub read_only: bool,
    pub guest: bool,
    /// Users and `@groups` that may connect; empty is anyone with a Samba
    /// password.
    #[serde(default)]
    pub valid_users: Vec<String>,
    #[serde(default)]
    pub force_group: String,
    /// Octal, as `0664`; empty leaves Samba's default.
    #[serde(default)]
    pub create_mask: String,
}

/// The shares file for these shares.
pub fn render(shares: &[Share]) -> String {
    let mut s = String::from(HEADER);
    for sh in shares {
        s.push_str(&format!("\n[{}]\n", sh.name));
        s.push_str(&format!("   path = {}\n", sh.path));
        if !sh.comment.is_empty() {
            s.push_str(&format!("   comment = {}\n", sh.comment));
        }
        s.push_str(&format!("   read only = {}\n", yes(sh.read_only)));
        s.push_str(&format!("   guest ok = {}\n", yes(sh.guest)));
        if !sh.valid_users.is_empty() {
            s.push_str(&format!("   valid users = {}\n", sh.valid_users.join(" ")));
        }
        if !sh.force_group.is_empty() {
            s.push_str(&format!("   force group = {}\n", sh.force_group));
        }
        if !sh.create_mask.is_empty() {
            s.push_str(&format!("   create mask = {}\n", sh.create_mask));
        }
    }
    s
}

fn yes(b: bool) -> &'static str {
    if b {
        "yes"
    } else {
        "no"
    }
}

/// Reads the shares file back. Only what `render` writes is accepted: a
/// file edited by hand, with an option the page does not know (`preexec`,
/// `root preexec`, `force user`...), is refused rather than rewritten
/// without it.
pub fn parse(text: &str) -> Result<Vec<Share>, String> {
    let mut out: Vec<Share> = Vec::new();
    for (n, raw) in text.lines().enumerate() {
        let line = raw.trim();
        if line.is_empty() || line.starts_with('#') || line.starts_with(';') {
            continue;
        }
        let at = |why: String| format!("{SHARES}, line {}: {why}", n + 1);
        if let Some(name) = line.strip_prefix('[').and_then(|l| l.strip_suffix(']')) {
            out.push(Share {
                name: name.to_string(),
                path: String::new(),
                comment: String::new(),
                read_only: true,
                guest: false,
                valid_users: Vec::new(),
                force_group: String::new(),
                create_mask: String::new(),
            });
            continue;
        }
        let Some((k, v)) = line.split_once('=') else {
            return Err(at("not an option".into()));
        };
        let key = k
            .split_whitespace()
            .collect::<Vec<_>>()
            .join(" ")
            .to_lowercase();
        let v = v.trim().to_string();
        let Some(sh) = out.last_mut() else {
            return Err(at("an option before any share".into()));
        };
        let flag = |v: &str| match v.to_lowercase().as_str() {
            "yes" | "true" | "1" => Ok(true),
            "no" | "false" | "0" => Ok(false),
            _ => Err(at(format!("{key} is yes or no"))),
        };
        match key.as_str() {
            "path" => sh.path = v,
            "comment" => sh.comment = v,
            "read only" => sh.read_only = flag(&v)?,
            "guest ok" => sh.guest = flag(&v)?,
            "valid users" => sh.valid_users = v.split_whitespace().map(str::to_string).collect(),
            "force group" => sh.force_group = v,
            "create mask" => sh.create_mask = v,
            other => {
                return Err(at(format!(
                    "`{other}` is not an option the console writes; the file was edited by hand"
                )))
            }
        }
    }
    Ok(out)
}

fn printable(s: &str) -> bool {
    !s.chars().any(char::is_control)
}

/// A Unix user or group name, as Samba and useradd take it.
fn unix_name(s: &str) -> bool {
    let b = s.as_bytes();
    (1..=32).contains(&b.len())
        && (b[0].is_ascii_lowercase() || b[0] == b'_')
        && b.iter().enumerate().all(|(i, c)| {
            c.is_ascii_lowercase()
                || c.is_ascii_digit()
                || *c == b'_'
                || *c == b'-'
                || (*c == b'$' && i == b.len() - 1)
        })
}

/// Checks a share before anything is written: its name, its folder (which
/// must be a real folder under ROOTS, with no link on the way), and every
/// option's form. `taken` is every other share's name, in any file.
pub fn check(sys: &Sys, sh: &Share, taken: &[String]) -> Result<(), String> {
    let n = sh.name.as_bytes();
    if n.is_empty()
        || n.len() > 32
        || !n[0].is_ascii_alphanumeric()
        || !n
            .iter()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'_' | b'-' | b'.'))
    {
        return Err(
            "a share's name is 1 to 32 letters, digits, dots, dashes or underscores, starting with a letter or digit"
                .into(),
        );
    }
    let lower = sh.name.to_lowercase();
    if RESERVED.contains(&lower.as_str()) {
        return Err(format!("{} is a name Samba keeps for itself", sh.name));
    }
    if taken.iter().any(|t| t.to_lowercase() == lower) {
        return Err(format!("another share is called {}", sh.name));
    }
    if sh.comment.len() > 80
        || !printable(&sh.comment)
        || sh.comment.contains(['%', '\\'])
        || sh.comment.trim() != sh.comment
    {
        return Err(
            "a comment is at most 80 characters, without % or \\ or spaces at either end".into(),
        );
    }
    check_path(sys, &sh.path)?;
    if sh.valid_users.len() > 16 {
        return Err("at most 16 users and groups".into());
    }
    for u in &sh.valid_users {
        if !unix_name(u.strip_prefix('@').unwrap_or(u)) {
            return Err(format!("{} is not a user or @group name", printable_or(u)));
        }
    }
    // Samba lets guests in only where no list names who may connect: both
    // at once would look open and be closed (review finding 9).
    if sh.guest && !sh.valid_users.is_empty() {
        return Err("a share open to guests cannot also name who may connect".into());
    }
    if !sh.force_group.is_empty() {
        if !unix_name(&sh.force_group) {
            return Err("the group is not a group name".into());
        }
        // A system group (root, wheel, disk...) would hand its rights to
        // everyone who connects, and to whatever the folder is later swapped
        // for; people's groups only (review finding 3).
        if !names(sys, "/etc/group", 1000..=60000)
            .iter()
            .any(|(g, _)| *g == sh.force_group)
        {
            return Err(format!(
                "there is no group {} for people (gid 1000 and up); system groups are refused",
                sh.force_group
            ));
        }
        if sh.guest {
            return Err("a share open to guests cannot make files belong to a group".into());
        }
    }
    if !sh.create_mask.is_empty() {
        let m = &sh.create_mask;
        if !(3..=4).contains(&m.len())
            || !m.bytes().all(|c| (b'0'..=b'7').contains(&c))
            || u32::from_str_radix(m, 8).map_or(true, |v| v > 0o777)
        {
            return Err("the create mask is octal, 0777 at most (0664 for example)".into());
        }
    }
    Ok(())
}

fn printable_or(s: &str) -> String {
    crate::proto::printable(s)
}

/// A folder that may be shared: absolute and plain (no `.`, `..`, double or
/// trailing slash, `%` or `\`), strictly under one of ROOTS, a folder, and
/// the same path once every link is resolved, so a link cannot carry a
/// share out of ROOTS.
pub fn check_path(sys: &Sys, path: &str) -> Result<(), String> {
    let inside = || {
        format!(
            "a shared folder must be inside {} (and not one of them itself)",
            ROOTS.join(", ")
        )
    };
    if path == "/" {
        return Err(inside());
    }
    let plain = path.starts_with('/')
        && path.len() <= 1024
        && printable(path)
        && !path.contains(['%', '\\'])
        && path.trim() == path
        && !path.ends_with('/')
        && path[1..]
            .split('/')
            .all(|c| !c.is_empty() && c != "." && c != "..");
    if !plain {
        return Err("the folder is a plain absolute path, as /srv/media".into());
    }
    let under = |p: &str| {
        ROOTS
            .iter()
            .any(|r| p.strip_prefix(r).is_some_and(|rest| rest.starts_with('/')))
    };
    if !under(path) {
        return Err(inside());
    }
    let real =
        std::fs::canonicalize(sys.path(path)).map_err(|_| format!("there is no folder {path}"))?;
    let real = if sys.root.as_os_str().is_empty() {
        real
    } else {
        let root = std::fs::canonicalize(&sys.root).map_err(|e| e.to_string())?;
        Path::new("/").join(
            real.strip_prefix(&root)
                .map_err(|_| format!("{path} leads outside"))?,
        )
    };
    if real != Path::new(path) {
        return Err(format!(
            "{path} goes through a link (to {}): share the folder itself",
            crate::proto::printable(&real.to_string_lossy())
        ));
    }
    if !sys.path(path).is_dir() {
        return Err(format!("{path} is not a folder"));
    }
    Ok(())
}

/// Names and ids from /etc/passwd or /etc/group, ids within `ids`.
fn names(sys: &Sys, file: &str, ids: std::ops::RangeInclusive<u32>) -> Vec<(String, u32)> {
    std::fs::read_to_string(sys.path(file))
        .unwrap_or_default()
        .lines()
        .filter_map(|l| {
            let mut f = l.split(':');
            let name = f.next()?;
            let id: u32 = f.nth(1)?.parse().ok()?;
            (ids.contains(&id) && unix_name(name)).then(|| (name.to_string(), id))
        })
        .collect()
}

/// Accounts of people: uid 1000 to 60000.
fn people(sys: &Sys) -> Vec<String> {
    let mut v: Vec<String> = names(sys, "/etc/passwd", 1000..=60000)
        .into_iter()
        .map(|(n, _)| n)
        .collect();
    v.sort();
    v.dedup();
    v
}

/// Runs one of Samba's tools in a transient unit of its own (see the module
/// note); `input` goes to its standard input.
fn samba_tool(
    sys: &Sys,
    tool: &str,
    args: &[&str],
    input: Option<&[u8]>,
) -> std::io::Result<Output> {
    let exe = sys.tool(tool).to_string_lossy().into_owned();
    let mut a = vec![
        "--quiet",
        "--wait",
        "--pipe",
        "--collect",
        "--service-type=exec",
        // The arguments are passed as they are (review finding 6).
        "--expand-environment=no",
        "--description=haseen console: a Samba tool",
        // Killing systemd-run would not stop the unit: it stops itself
        // (review finding 5).
        "--property=RuntimeMaxSec=20",
        "--property=TimeoutStopSec=5",
        "--property=NoNewPrivileges=yes",
        "--property=ProtectSystem=strict",
        "--property=ReadWritePaths=-/etc/samba -/var/lib/samba -/var/cache/samba -/var/log/samba -/run/samba",
        "--property=ProtectHome=read-only",
        "--property=PrivateTmp=yes",
        "--property=PrivateNetwork=yes",
        "--",
        exe.as_str(),
    ];
    a.extend_from_slice(args);
    change::run_with_input(sys, "systemd-run", &a, input)
}

/// What testparm made of the whole configuration: the share names it
/// loaded, and the global options, lowercased.
struct Loaded {
    sections: Vec<String>,
    global: Vec<(String, String)>,
}

fn testparm(sys: &Sys) -> Result<Loaded, String> {
    let conf = sys.path(CONF).to_string_lossy().into_owned();
    let out = samba_tool(sys, "testparm", &["-s", "--suppress-prompt", &conf], None)
        .map_err(|e| format!("testparm could not run: {e}"))?;
    // Its exit code and its "OK" are the verdict, as smbd's own: an
    // unknown parameter in the owner's smb.conf is a warning smbd starts
    // with, not a reason to refuse every change (review finding 4). The
    // console's own file holds only options it knows.
    if !out.ok || !out.stderr.contains("Loaded services file OK") {
        let why = out
            .stderr
            .lines()
            .rev()
            .find(|l| !l.trim().is_empty())
            .unwrap_or("")
            .to_string();
        return Err(format!(
            "testparm refused the configuration: {}",
            why.trim()
        ));
    }
    let mut sections = Vec::new();
    let mut global = Vec::new();
    let mut in_global = false;
    for l in out.stdout.lines() {
        let l = l.trim();
        if let Some(s) = l.strip_prefix('[').and_then(|l| l.strip_suffix(']')) {
            in_global = s.eq_ignore_ascii_case("global");
            if !in_global {
                sections.push(s.to_string());
            }
        } else if in_global {
            if let Some((k, v)) = l.split_once('=') {
                global.push((k.trim().to_lowercase(), v.trim().to_lowercase()));
            }
        }
    }
    Ok(Loaded { sections, global })
}

fn included(sys: &Sys) -> bool {
    std::fs::read_to_string(sys.path(CONF)).is_ok_and(|t| t.lines().any(is_include))
}

fn is_include(line: &str) -> bool {
    line.split_whitespace().collect::<String>() == INCLUDE.split_whitespace().collect::<String>()
}

/// smb.conf with the include line added at its end, or a minimal one where
/// there is none (Arch's samba ships without it).
fn with_include(current: Option<&str>) -> String {
    match current {
        Some(t) => {
            let mut s = t.to_string();
            if !s.is_empty() && !s.ends_with('\n') {
                s.push('\n');
            }
            s.push_str("\n# The haseen console's shares (plan 277).\n");
            s.push_str(INCLUDE);
            s.push('\n');
            s
        }
        None => format!(
            "# Written by the haseen console (plan 277); yours to edit.\n[global]\n   workgroup = WORKGROUP\n   server role = standalone server\n   map to guest = never\n\n# The haseen console's shares.\n{INCLUDE}\n"
        ),
    }
}

/// The console's shares now: none without a file; an error for a file the
/// console did not write.
fn ours(sys: &Sys) -> Result<Vec<Share>, String> {
    match std::fs::read_to_string(sys.path(SHARES)) {
        Ok(t) => parse(&t),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(Vec::new()),
        Err(e) => Err(format!("{SHARES}: {e}")),
    }
}

fn unit(sys: &Sys, name: &str) -> UnitState {
    change::unit_state(sys, name).unwrap_or(UnitState {
        unit: name.into(),
        enabled: false,
        active: false,
    })
}

/// A folder's owner, group and mode, for the page: Samba never grants
/// more than these allow.
fn perms(sys: &Sys, path: &str) -> Value {
    use std::os::unix::fs::MetadataExt;
    let Ok(m) = std::fs::symlink_metadata(sys.path(path)) else {
        return json!({ "exists": false });
    };
    let name_of = |file: &str, id: u32| {
        names(sys, file, id..=id)
            .into_iter()
            .next()
            .map_or_else(|| id.to_string(), |(n, _)| n)
    };
    json!({
        "exists": m.is_dir(),
        "owner": name_of("/etc/passwd", m.uid()),
        "group": name_of("/etc/group", m.gid()),
        "mode": format!("{:04o}", m.mode() & 0o7777),
    })
}

fn users(sys: &Sys) -> Result<Vec<Value>, String> {
    let out = samba_tool(sys, "pdbedit", &["-L", "-v"], None)
        .map_err(|e| format!("pdbedit could not run: {e}"))?;
    if !out.ok {
        return Err(format!("pdbedit: {}", out.stderr.trim()));
    }
    Ok(parse_users(&out.stdout))
}

/// `pdbedit -L -v`: each account's Unix name and whether it is disabled
/// (`D` in its flags). Nothing else is kept.
pub fn parse_users(text: &str) -> Vec<Value> {
    let mut out = Vec::new();
    let mut name: Option<String> = None;
    for l in text.lines() {
        if let Some(v) = l.strip_prefix("Unix username:") {
            name = Some(v.trim().to_string());
        } else if let Some(v) = l.strip_prefix("Account Flags:") {
            if let Some(n) = name.take().filter(|n| unix_name(n)) {
                out.push(json!({ "name": n, "disabled": v.contains('D') }));
            }
        }
    }
    out.truncate(256);
    out
}

/// `samba.status`.
pub fn status(sys: &Sys) -> Value {
    let installed = sys.tool("smbd").is_file() && sys.tool("testparm").is_file();
    let smb = unit(sys, UNIT);
    let nmb = unit(sys, NMB);
    let mut v = json!({
        "installed": installed,
        "running": smb.active,
        "at_boot": smb.enabled,
        "nmb": { "running": nmb.active, "at_boot": nmb.enabled },
        "included": included(sys),
        "roots": ROOTS,
    });
    let shares = ours(sys);
    match &shares {
        Ok(list) => {
            v["shares"] = list
                .iter()
                .map(|s| {
                    let mut j = serde_json::to_value(s).unwrap_or_default();
                    j["perms"] = perms(sys, &s.path);
                    j
                })
                .collect();
        }
        Err(e) => {
            v["shares"] = json!([]);
            v["file_error"] = e.as_str().into();
        }
    }
    if !installed {
        return v;
    }
    v["firewall"] = crate::firewall::status(sys);
    match testparm(sys) {
        Ok(l) => {
            let mine: Vec<String> = shares
                .unwrap_or_default()
                .iter()
                .map(|s| s.name.to_lowercase())
                .collect();
            v["others"] = l
                .sections
                .iter()
                .filter(|s| !mine.contains(&s.to_lowercase()))
                .take(MAX_SHARES)
                .cloned()
                .collect();
            let guest = l
                .global
                .iter()
                .find(|(k, _)| k == "map to guest")
                .map_or("never", |(_, v)| v.as_str());
            v["guests_mapped"] = (guest == "bad user" || guest == "bad password").into();
        }
        Err(e) => v["check_error"] = e.into(),
    }
    match users(sys) {
        Ok(list) => {
            let have: Vec<&str> = list.iter().filter_map(|u| u["name"].as_str()).collect();
            v["candidates"] = people(sys)
                .into_iter()
                .filter(|p| !have.contains(&p.as_str()))
                .collect();
            v["users"] = list.into();
        }
        Err(e) => v["users_error"] = e.into(),
    }
    v
}

fn need_samba(sys: &Sys) -> Result<(), String> {
    if sys.tool("smbd").is_file() && sys.tool("testparm").is_file() {
        Ok(())
    } else {
        Err("Samba is not installed: sudo pacman -S samba installs it".into())
    }
}

/// Writes the shares file (and the include line, once), checks it with
/// testparm, puts everything back if it refuses, and reloads smbd when it
/// runs. `expect` is a share name testparm must now load.
fn write_shares(sys: &Sys, shares: &[Share], expect: Option<&str>) -> Result<Value, String> {
    let mut backups = vec![change::backup(sys, SHARES).map_err(|e| e.to_string())?];
    // A restore that fails is said, never passed off as "nothing changed"
    // (review finding 7).
    let put_back = |b: &[change::Backup], e: String| -> String {
        match change::restore_files(sys, b) {
            Ok(()) => format!("{e}; nothing changed"),
            Err(r) => format!("{e}; putting the files back failed too: {r}"),
        }
    };
    let p = sys.path(SHARES);
    crate::owner::write_atomic(&p, render(shares).as_bytes())
        .map_err(|e| format!("{SHARES}: {}", rofs(e)))?;
    if let Err(e) = change::set_mode(&p, 0o644) {
        return Err(put_back(&backups, format!("{SHARES}: {e}")));
    }
    if !included(sys) {
        let b = match change::backup(sys, CONF) {
            Ok(b) => b,
            Err(e) => return Err(put_back(&backups, e.to_string())),
        };
        // smb.conf keeps its mode: written anew it would be 0600, and
        // smbclient and the desktop's file managers read it as the user
        // (review finding 2).
        let mode = b.mode.unwrap_or(0o644);
        let current = std::fs::read_to_string(sys.path(CONF)).ok();
        backups.push(b);
        let c = sys.path(CONF);
        if let Err(e) = crate::owner::write_atomic(&c, with_include(current.as_deref()).as_bytes())
            .and_then(|()| change::set_mode(&c, mode))
        {
            return Err(put_back(&backups, format!("{CONF}: {e}")));
        }
    }
    let loaded = match testparm(sys) {
        Ok(l) => l,
        Err(e) => return Err(put_back(&backups, e)),
    };
    if let Some(name) = expect {
        if !loaded.sections.iter().any(|s| s.eq_ignore_ascii_case(name)) {
            return Err(put_back(
                &backups,
                format!("testparm did not load the share {name}: is the include line inside a section smb.conf turns off?"),
            ));
        }
    }
    // Saved and checked: from here the change stands. A reload that fails
    // is said with it, and the log records the change (review finding 7).
    if unit(sys, UNIT).active {
        let out = change::run(sys, "systemctl", &["reload", UNIT]).map_err(|e| e.to_string())?;
        if !out.ok {
            return Ok(json!(format!(
                "smbd did not reload ({}): it reads the share when it next starts",
                out.stderr.trim()
            )));
        }
    }
    Ok(Value::Null)
}

/// A read-only file system here means the helper started before /etc/samba
/// existed; the console layer makes the folder, so a restart mends it.
fn rofs(e: std::io::Error) -> String {
    if e.raw_os_error() == Some(libc::EROFS) {
        "the helper cannot write /etc/samba yet: sudo systemctl restart haseen-console-helper"
            .into()
    } else {
        e.to_string()
    }
}

/// `samba.share.set`: adds a share, or replaces the console's share of
/// that name.
pub fn share_set(sys: &Sys, sh: &Share) -> Result<Value, String> {
    need_samba(sys)?;
    let mut shares = ours(sys)?;
    let replacing = shares
        .iter()
        .position(|s| s.name.eq_ignore_ascii_case(&sh.name));
    let mut taken: Vec<String> = testparm(sys)
        .map(|l| l.sections)
        .unwrap_or_default()
        .into_iter()
        .filter(|s| !shares.iter().any(|o| o.name.eq_ignore_ascii_case(s)))
        .collect();
    taken.extend(
        shares
            .iter()
            .filter(|s| !s.name.eq_ignore_ascii_case(&sh.name))
            .map(|s| s.name.clone()),
    );
    check(sys, sh, &taken)?;
    match replacing {
        Some(i) if shares[i] == *sh => return Ok(json!({ "changed": false })),
        Some(i) => shares[i] = sh.clone(),
        None if shares.len() >= MAX_SHARES => {
            return Err(format!("the console keeps {MAX_SHARES} shares at most"))
        }
        None => shares.push(sh.clone()),
    }
    let warning = write_shares(sys, &shares, Some(&sh.name))?;
    let verb = if replacing.is_some() {
        "changed"
    } else {
        "added"
    };
    Ok(done(
        format!("share {} {verb} ({})", sh.name, sh.path),
        warning,
    ))
}

/// `samba.share.remove`.
pub fn share_remove(sys: &Sys, name: &str) -> Result<Value, String> {
    need_samba(sys)?;
    let mut shares = ours(sys)?;
    let before = shares.len();
    shares.retain(|s| !s.name.eq_ignore_ascii_case(name));
    if shares.len() == before {
        return Err(format!(
            "the console has no share called {}",
            crate::proto::printable(name)
        ));
    }
    let warning = write_shares(sys, &shares, None)?;
    Ok(done(format!("share {name} removed"), warning))
}

/// A change's answer: what it did, and what it could not finish.
fn done(summary: String, warning: Value) -> Value {
    match warning.as_str() {
        Some(w) => json!({ "changed": true, "summary": format!("{summary}; {w}"), "warning": w }),
        None => json!({ "changed": true, "summary": summary }),
    }
}

fn a_person(sys: &Sys, user: &str) -> Result<(), String> {
    if !unix_name(user) || !people(sys).iter().any(|p| p == user) {
        return Err("Samba users are this machine's people (uid 1000 and up)".into());
    }
    Ok(())
}

/// `samba.user.add`: a Samba password for an account of this machine.
pub fn user_add(sys: &Sys, user: &str, password: &str) -> Result<Value, String> {
    need_samba(sys)?;
    a_person(sys, user)?;
    if password.chars().count() < 8 || password.len() > 128 || !printable(password) {
        return Err("the password is 8 to 128 characters, on one line".into());
    }
    let input = format!("{password}\n{password}\n");
    let out = samba_tool(
        sys,
        "smbpasswd",
        &["-a", "-s", user],
        Some(input.as_bytes()),
    )
    .map_err(|e| e.to_string())?;
    if !out.ok {
        return Err(format!("smbpasswd: {}", out.stderr.trim()));
    }
    Ok(json!({ "changed": true, "summary": format!("Samba password set for {user}") }))
}

/// `samba.user.remove`.
pub fn user_remove(sys: &Sys, user: &str) -> Result<Value, String> {
    need_samba(sys)?;
    a_person(sys, user)?;
    let out = samba_tool(sys, "smbpasswd", &["-x", user], None).map_err(|e| e.to_string())?;
    if !out.ok {
        return Err(format!("smbpasswd: {}", out.stderr.trim()));
    }
    Ok(json!({ "changed": true, "summary": format!("Samba user {user} removed") }))
}

/// `samba.user.set`: turns an account's Samba logins on or off.
pub fn user_enable(sys: &Sys, user: &str, enabled: bool) -> Result<Value, String> {
    need_samba(sys)?;
    a_person(sys, user)?;
    let flag = if enabled { "-e" } else { "-d" };
    let out = samba_tool(sys, "smbpasswd", &[flag, user], None).map_err(|e| e.to_string())?;
    if !out.ok {
        return Err(format!("smbpasswd: {}", out.stderr.trim()));
    }
    let what = if enabled { "enabled" } else { "disabled" };
    Ok(json!({ "changed": true, "summary": format!("Samba user {user} {what}") }))
}

/// `samba.service`: smbd and nmbd on or off, now and at boot.
pub fn service(sys: &Sys, running: bool, at_boot: bool) -> Result<Value, String> {
    need_samba(sys)?;
    let before = unit(sys, UNIT);
    if before.active == running && before.enabled == at_boot {
        return Ok(json!({ "changed": false }));
    }
    if running {
        // A configuration testparm refuses would not start.
        testparm(sys)?;
    }
    for u in [UNIT, NMB] {
        change::apply_unit(
            sys,
            &UnitState {
                unit: u.into(),
                enabled: at_boot,
                active: running,
            },
        )?;
    }
    let mut parts = Vec::new();
    if before.active != running {
        parts.push(if running {
            "Samba started"
        } else {
            "Samba stopped"
        });
    }
    if before.enabled != at_boot {
        parts.push(if at_boot {
            "Samba starts at boot"
        } else {
            "Samba no longer starts at boot"
        });
    }
    Ok(json!({ "changed": true, "summary": parts.join(", ") }))
}

/// `samba.browse`: the folders in one folder under ROOTS, for the page's
/// folder picker; with no path, ROOTS themselves. Links are not listed.
pub fn browse(sys: &Sys, path: &str) -> Result<Value, String> {
    if path.is_empty() || path == "/" {
        let roots: Vec<&str> = ROOTS
            .iter()
            .copied()
            .filter(|r| sys.path(r).is_dir())
            .collect();
        return Ok(json!({ "path": "", "parent": null, "dirs": roots }));
    }
    if !ROOTS.contains(&path) {
        check_path(sys, path)?;
    }
    let mut dirs: Vec<String> = std::fs::read_dir(sys.path(path))
        .map_err(|e| format!("{path}: {e}"))?
        // At most 5000 entries are looked at: a folder of a million would
        // otherwise fill the helper's memory (review, the picker).
        .take(5000)
        .filter_map(Result::ok)
        .filter(|e| e.file_type().is_ok_and(|t| t.is_dir()))
        .filter_map(|e| e.file_name().to_str().map(str::to_string))
        .filter(|n| !n.starts_with('.') && printable(n) && !n.contains(['%', '\\']))
        .collect();
    dirs.sort_by_key(|d| d.to_lowercase());
    let more = dirs.len() > MAX_LISTED;
    dirs.truncate(MAX_LISTED);
    let parent = if ROOTS.contains(&path) {
        Some(String::new())
    } else {
        path.rsplit_once('/').map(|(p, _)| p.to_string())
    };
    Ok(json!({ "path": path, "parent": parent, "dirs": dirs, "more": more }))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn share(name: &str, path: &str) -> Share {
        Share {
            name: name.into(),
            path: path.into(),
            comment: String::new(),
            read_only: false,
            guest: false,
            valid_users: vec!["alice".into(), "@family".into()],
            force_group: String::new(),
            create_mask: "0664".into(),
        }
    }

    fn tree() -> (Sys, std::path::PathBuf) {
        let root = std::env::temp_dir().join(format!(
            "haseen-samba-{}-{}",
            std::process::id(),
            crate::sys::unix_now()
                ^ u64::from(
                    crate::owner::random_bytes::<4>()
                        .map(u32::from_le_bytes)
                        .unwrap()
                )
        ));
        for d in [
            "srv/media/films",
            "srv/media/.hidden",
            "home/alice",
            "etc",
            "outside",
        ] {
            std::fs::create_dir_all(root.join(d)).unwrap();
        }
        std::fs::write(root.join("etc/passwd"), "root:x:0:0::/root:/bin/bash\nalice:x:1000:1000::/home/alice:/bin/bash\nnobody:x:65534:65534::/:/usr/bin/nologin\n").unwrap();
        std::fs::write(root.join("etc/group"), "family:x:1001:alice\n").unwrap();
        std::os::unix::fs::symlink(root.join("outside"), root.join("srv/escape")).unwrap();
        let sys = Sys {
            root: root.clone(),
            bin: root.join("bin"),
            state_dir: root.join("state"),
            exe: "/bin/false".into(),
        };
        (sys, root)
    }

    #[test]
    fn renders_and_reads_back_what_it_writes() {
        let mut a = share("media", "/srv/media");
        a.comment = "Films and music".into();
        a.force_group = "family".into();
        let mut b = share("drop", "/srv/drop");
        b.read_only = true;
        b.guest = true;
        b.valid_users.clear();
        b.create_mask.clear();
        let text = render(&[a.clone(), b.clone()]);
        assert!(text.contains("[media]\n   path = /srv/media\n   comment = Films and music\n   read only = no\n   guest ok = no\n   valid users = alice @family\n   force group = family\n   create mask = 0664\n"), "{text}");
        assert_eq!(parse(&text).unwrap(), vec![a, b]);
    }

    #[test]
    fn refuses_a_file_edited_by_hand() {
        for opt in [
            "root preexec = /bin/sh -c id",
            "preexec = x",
            "postexec = x",
            "force user = root",
        ] {
            let text = format!("[x]\n   path = /srv/x\n   {opt}\n");
            let e = parse(&text).unwrap_err();
            assert!(e.contains("edited by hand"), "{opt}: {e}");
        }
        assert!(
            parse("   path = /srv/x\n").is_err(),
            "an option before any share"
        );
        assert!(parse("[x]\n   read only = maybe\n").is_err());
    }

    #[test]
    fn checks_names_paths_and_options() {
        let (sys, root) = tree();
        assert_eq!(check(&sys, &share("media", "/srv/media"), &[]), Ok(()));
        let refused = |sh: Share, taken: &[String], want: &str| {
            let e = check(&sys, &sh, taken).unwrap_err();
            assert!(e.contains(want), "{sh:?}: {e}");
        };
        refused(
            share("Media", "/srv/media"),
            &["media".into()],
            "another share",
        );
        refused(share("homes", "/srv/media"), &[], "keeps for itself");
        refused(share("IPC$", "/srv/media"), &[], "1 to 32");
        refused(share("a]b", "/srv/media"), &[], "1 to 32");
        refused(share("x", "/"), &[], "inside");
        refused(share("x", "/srv"), &[], "inside");
        refused(share("x", "/etc"), &[], "inside");
        refused(share("x", "/srv/../etc"), &[], "plain");
        refused(share("x", "/srv/media/"), &[], "plain");
        refused(share("x", "/srv/me%dia"), &[], "plain");
        refused(share("x", "/srv/media\n   root preexec = id"), &[], "plain");
        refused(share("x", "/srv/escape"), &[], "link");
        refused(share("x", "/srv/none"), &[], "no folder");
        let mut g = share("x", "/srv/media");
        g.guest = true;
        refused(g.clone(), &[], "cannot also name");
        g.valid_users.clear();
        g.force_group = "family".into();
        refused(g, &[], "cannot make files belong");
        let mut s = share("x", "/srv/media");
        s.valid_users = vec!["alice root".into()];
        refused(s.clone(), &[], "not a user");
        s.valid_users = vec!["@family".into(), "bob$".into()];
        assert_eq!(check(&sys, &s, &[]), Ok(()), "machine accounts and groups");
        s.force_group = "staff".into();
        refused(s.clone(), &[], "no group staff");
        s.force_group = "root".into();
        refused(s.clone(), &[], "system groups");
        s.force_group = "family".into();
        s.create_mask = "4775".into();
        refused(s.clone(), &[], "0777 at most");
        s.create_mask = "0o664".into();
        refused(s.clone(), &[], "octal");
        s.create_mask = "664".into();
        s.comment = "50% off".into();
        refused(s.clone(), &[], "comment");
        std::fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn browses_folders_under_the_roots_only() {
        let (sys, root) = tree();
        let top = browse(&sys, "").unwrap();
        assert_eq!(top["dirs"], json!(["/home", "/srv"]));
        let srv = browse(&sys, "/srv").unwrap();
        assert_eq!(srv["dirs"], json!(["media"]), "no link, nothing hidden");
        assert_eq!(srv["parent"], "");
        let media = browse(&sys, "/srv/media").unwrap();
        assert_eq!(media["dirs"], json!(["films"]));
        assert_eq!(media["parent"], "/srv");
        assert!(browse(&sys, "/etc").is_err());
        assert!(browse(&sys, "/srv/escape").is_err());
        std::fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn reads_pdbedit_without_keeping_anything_else() {
        let text = "Unix username:        alice\nNT username:          \nAccount Flags:        [U          ]\nUser SID:             S-1-5-21-1\n---------------\nUnix username:        bob\nAccount Flags:        [DU         ]\n";
        assert_eq!(
            parse_users(text),
            vec![
                json!({ "name": "alice", "disabled": false }),
                json!({ "name": "bob", "disabled": true }),
            ]
        );
    }

    #[test]
    fn adds_the_include_line_once_and_keeps_the_rest() {
        let t = with_include(Some("[global]\n   workgroup = X"));
        assert!(t.starts_with("[global]\n   workgroup = X\n\n"));
        assert!(t.lines().any(is_include));
        assert!(is_include("include=/etc/samba/haseen-console-shares.conf"));
        let fresh = with_include(None);
        assert!(fresh.contains("[global]") && fresh.lines().any(is_include));
    }
}
