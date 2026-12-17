//! The few system calls the console makes that std does not wrap.

use std::ffi::CString;
use std::io;
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd, RawFd};
use std::os::unix::net::{UnixListener, UnixStream};
use std::time::{SystemTime, UNIX_EPOCH};

/// The process at the other end of a unix socket, as the kernel recorded it
/// when it connected (SO_PEERCRED): it cannot be forged by the client.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Peer {
    pub pid: i32,
    pub uid: u32,
    pub gid: u32,
}

pub fn peer_cred(stream: &UnixStream) -> io::Result<Peer> {
    let mut cred = libc::ucred {
        pid: 0,
        uid: 0,
        gid: 0,
    };
    let mut len = std::mem::size_of::<libc::ucred>() as libc::socklen_t;
    // SAFETY: cred and len are valid for writes of the sizes given, and the
    // fd is open for the duration of the call.
    let rc = unsafe {
        libc::getsockopt(
            stream.as_raw_fd(),
            libc::SOL_SOCKET,
            libc::SO_PEERCRED,
            (&mut cred as *mut libc::ucred).cast(),
            &mut len,
        )
    };
    if rc != 0 {
        return Err(io::Error::last_os_error());
    }
    if len as usize != std::mem::size_of::<libc::ucred>() {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            "short SO_PEERCRED",
        ));
    }
    Ok(Peer {
        pid: cred.pid,
        uid: cred.uid,
        gid: cred.gid,
    })
}

/// The uid of a user name, from the password database.
pub fn uid_of(name: &str) -> io::Result<u32> {
    let cname = CString::new(name)
        .map_err(|_| io::Error::new(io::ErrorKind::InvalidInput, "user name has a NUL"))?;
    let mut buf = vec![0u8; 4096];
    loop {
        // SAFETY: an all-zero passwd is a valid value to be overwritten.
        let mut pwd: libc::passwd = unsafe { std::mem::zeroed() };
        let mut result: *mut libc::passwd = std::ptr::null_mut();
        // SAFETY: every pointer is valid for the call and buf's length is
        // passed with it.
        let rc = unsafe {
            libc::getpwnam_r(
                cname.as_ptr(),
                &mut pwd,
                buf.as_mut_ptr().cast(),
                buf.len(),
                &mut result,
            )
        };
        if rc == libc::ERANGE && buf.len() < 1 << 20 {
            buf.resize(buf.len() * 2, 0);
            continue;
        }
        if rc != 0 {
            return Err(io::Error::from_raw_os_error(rc));
        }
        if result.is_null() {
            return Err(io::Error::new(
                io::ErrorKind::NotFound,
                format!("no user {name}"),
            ));
        }
        return Ok(pwd.pw_uid);
    }
}

/// This machine's host name.
pub fn hostname() -> String {
    let mut buf = [0u8; 256];
    // SAFETY: buf is valid for buf.len() bytes.
    let rc = unsafe { libc::gethostname(buf.as_mut_ptr().cast(), buf.len()) };
    if rc != 0 {
        return "unknown".into();
    }
    let end = buf.iter().position(|&b| b == 0).unwrap_or(buf.len());
    String::from_utf8_lossy(&buf[..end]).into_owned()
}

/// The listening sockets systemd passed (socket activation,
/// sd_listen_fds_with_names(3)): fds 3 and up when LISTEN_PID is this
/// process, each with its FileDescriptorName ("" when systemd gave none).
/// The variables are removed so nothing this process starts inherits them;
/// call it before any other thread exists.
pub fn systemd_fds() -> Vec<(OwnedFd, String)> {
    let pid = std::env::var("LISTEN_PID").ok();
    let fds = std::env::var("LISTEN_FDS").ok();
    let names = std::env::var("LISTEN_FDNAMES").unwrap_or_default();
    std::env::remove_var("LISTEN_PID");
    std::env::remove_var("LISTEN_FDS");
    std::env::remove_var("LISTEN_FDNAMES");
    let (Some(pid), Some(fds)) = (pid, fds) else {
        return Vec::new();
    };
    if pid.parse::<u32>().ok() != Some(std::process::id()) {
        return Vec::new();
    }
    // More than a handful is not a console's unit.
    let n: RawFd = match fds.parse() {
        Ok(n) if (1..=8).contains(&n) => n,
        _ => return Vec::new(),
    };
    let names: Vec<&str> = names.split(':').collect();
    const SD_LISTEN_FDS_START: RawFd = 3;
    let mut out = Vec::new();
    for (i, fd) in (SD_LISTEN_FDS_START..SD_LISTEN_FDS_START + n).enumerate() {
        // SAFETY: plain fcntl on an fd number; it fails harmlessly if the fd
        // is not open.
        if unsafe { libc::fcntl(fd, libc::F_SETFD, libc::FD_CLOEXEC) } != 0 {
            return Vec::new();
        }
        // SAFETY: systemd hands this process these fds as its listening
        // sockets, each is open (fcntl succeeded), and nothing else in the
        // process owns them.
        let owned = unsafe { OwnedFd::from_raw_fd(fd) };
        out.push((owned, names.get(i).copied().unwrap_or("").to_string()));
    }
    out
}

/// The one listening socket systemd passed: the helper's.
pub fn systemd_fd() -> Option<OwnedFd> {
    let mut fds = systemd_fds();
    (fds.len() == 1).then(|| fds.remove(0).0)
}

/// The unix listening socket systemd passed (the helper's).
pub fn systemd_unix_listener() -> Option<UnixListener> {
    systemd_fd().map(UnixListener::from)
}

/// Every address on this machine's interfaces (getifaddrs(3)), or None
/// when they cannot be read. The Tailscale door refuses a request from any
/// of them: tailscaled's WhoIs of this machine's own address names its
/// owner, and recorded addresses go stale (doors review, finding 1).
///
/// getifaddrs asks the kernel over a netlink socket, and the web half's
/// unit allows only AF_UNIX, AF_INET and AF_INET6 (getifaddrs fails there
/// with EAFNOSUPPORT, checked under systemd-run with the same
/// RestrictAddressFamilies), so where it fails the addresses come from an
/// AF_INET socket's SIOCGIFCONF and from /proc/net/if_inet6 instead.
pub fn local_addrs() -> Option<Vec<std::net::IpAddr>> {
    getifaddrs().or_else(|| {
        let mut out = ifconf_v4()?;
        out.extend(if_inet6(
            &std::fs::read_to_string("/proc/net/if_inet6").ok()?,
        ));
        Some(out)
    })
}

/// This machine's network interfaces by name (/sys/class/net), or None
/// when they cannot be listed. The helper's network namespace has only
/// lo: this is for the web half.
pub fn interfaces() -> Option<Vec<String>> {
    let mut out: Vec<String> = std::fs::read_dir("/sys/class/net")
        .ok()?
        .filter_map(|e| e.ok()?.file_name().into_string().ok())
        .collect();
    out.sort();
    Some(out)
}

/// Every up IPv4 address, from SIOCGIFCONF on an AF_INET socket.
fn ifconf_v4() -> Option<Vec<std::net::IpAddr>> {
    use std::net::{IpAddr, Ipv4Addr};
    // SAFETY: a plain socket call; the descriptor is owned below.
    let fd = unsafe { libc::socket(libc::AF_INET, libc::SOCK_DGRAM | libc::SOCK_CLOEXEC, 0) };
    if fd < 0 {
        return None;
    }
    // SAFETY: fd is a socket this function just opened.
    let fd = unsafe { OwnedFd::from_raw_fd(fd) };
    // SAFETY: ifreq is plain data; all zeros is a valid value.
    let mut reqs: Vec<libc::ifreq> = vec![unsafe { std::mem::zeroed() }; 256];
    let mut conf = libc::ifconf {
        ifc_len: (reqs.len() * std::mem::size_of::<libc::ifreq>()) as libc::c_int,
        ifc_ifcu: libc::__c_anonymous_ifc_ifcu {
            ifcu_req: reqs.as_mut_ptr(),
        },
    };
    // SAFETY: conf points at reqs, whose length ifc_len gives in bytes.
    if unsafe { libc::ioctl(fd.as_raw_fd(), libc::SIOCGIFCONF as _, &mut conf) } != 0 {
        return None;
    }
    let n = (conf.ifc_len as usize / std::mem::size_of::<libc::ifreq>()).min(reqs.len());
    let mut out = Vec::new();
    for r in &reqs[..n] {
        // SAFETY: SIOCGIFCONF fills ifru_addr; its family says what it is.
        let sa = unsafe { r.ifr_ifru.ifru_addr };
        if i32::from(sa.sa_family) == libc::AF_INET {
            // SAFETY: an AF_INET sockaddr is a sockaddr_in of the same
            // size; sockaddr is aligned to 2 only, so it is read unaligned.
            let sin = unsafe {
                std::ptr::read_unaligned(&sa as *const libc::sockaddr as *const libc::sockaddr_in)
            };
            out.push(IpAddr::V4(Ipv4Addr::from(u32::from_be(
                sin.sin_addr.s_addr,
            ))));
        }
    }
    Some(out)
}

/// The addresses in /proc/net/if_inet6: each line starts with the address
/// as 32 hex digits.
pub fn if_inet6(text: &str) -> Vec<std::net::IpAddr> {
    text.lines()
        .filter_map(|l| {
            let hex = l.split_whitespace().next()?;
            (hex.len() == 32).then_some(())?;
            u128::from_str_radix(hex, 16).ok()
        })
        .map(|v| std::net::IpAddr::V6(std::net::Ipv6Addr::from(v)))
        .collect()
}

fn getifaddrs() -> Option<Vec<std::net::IpAddr>> {
    use std::net::{IpAddr, Ipv4Addr, Ipv6Addr};
    let mut head: *mut libc::ifaddrs = std::ptr::null_mut();
    // SAFETY: head is valid for writes; on success it is freed below.
    if unsafe { libc::getifaddrs(&mut head) } != 0 {
        return None;
    }
    let mut out = Vec::new();
    let mut p = head;
    while !p.is_null() {
        // SAFETY: p is a node of the list getifaddrs returned, not yet freed.
        let ifa = unsafe { &*p };
        if !ifa.ifa_addr.is_null() {
            // SAFETY: ifa_addr points at a sockaddr of the family it names.
            let family = i32::from(unsafe { (*ifa.ifa_addr).sa_family });
            if family == libc::AF_INET {
                // SAFETY: an AF_INET address is a sockaddr_in.
                let sin = unsafe { &*(ifa.ifa_addr as *const libc::sockaddr_in) };
                out.push(IpAddr::V4(Ipv4Addr::from(u32::from_be(
                    sin.sin_addr.s_addr,
                ))));
            } else if family == libc::AF_INET6 {
                // SAFETY: an AF_INET6 address is a sockaddr_in6.
                let sin6 = unsafe { &*(ifa.ifa_addr as *const libc::sockaddr_in6) };
                out.push(IpAddr::V6(Ipv6Addr::from(sin6.sin6_addr.s6_addr)));
            }
        }
        p = ifa.ifa_next;
    }
    // SAFETY: head came from getifaddrs and is freed once.
    unsafe { libc::freeifaddrs(head) };
    Some(out)
}

/// Seconds since the epoch.
pub fn unix_now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

/// Now, as RFC 3339 UTC with seconds: 2026-12-12T09:30:00Z.
pub fn now_rfc3339() -> String {
    rfc3339(unix_now())
}

/// MemAvailable from /proc/meminfo, in bytes.
fn mem_available() -> Option<u64> {
    let text = std::fs::read_to_string("/proc/meminfo").ok()?;
    let line = text.lines().find(|l| l.starts_with("MemAvailable:"))?;
    let kib: u64 = line.split_whitespace().nth(1)?.parse().ok()?;
    Some(kib * 1024)
}

fn c_text(field: &[libc::c_char]) -> String {
    let bytes: Vec<u8> = field
        .iter()
        .take_while(|&&c| c != 0)
        .map(|&c| c as u8)
        .collect();
    String::from_utf8_lossy(&bytes).into_owned()
}

/// What the overview shows about the machine: three system calls and
/// /proc/meminfo. The web half reads it, as the unprivileged user; the root
/// helper's sandbox hides /proc's system files (ProcSubset=pid).
pub fn system_info() -> serde_json::Value {
    let mut out = serde_json::json!({});
    // SAFETY: an all-zero utsname is a valid value for uname to overwrite.
    let mut uts: libc::utsname = unsafe { std::mem::zeroed() };
    // SAFETY: uts is valid for writes.
    if unsafe { libc::uname(&mut uts) } == 0 {
        out["kernel"] = c_text(&uts.release).into();
        out["arch"] = c_text(&uts.machine).into();
    }
    // SAFETY: an all-zero sysinfo is a valid value for sysinfo to overwrite.
    let mut si: libc::sysinfo = unsafe { std::mem::zeroed() };
    // SAFETY: si is valid for writes.
    if unsafe { libc::sysinfo(&mut si) } == 0 {
        let unit = u64::from(si.mem_unit.max(1));
        out["uptime"] = (si.uptime.max(0) as u64).into();
        // The kernel's fixed point: 1 << SI_LOAD_SHIFT (16) is a load of 1.
        out["load"] = serde_json::json!([
            si.loads[0] as f64 / 65536.0,
            si.loads[1] as f64 / 65536.0,
            si.loads[2] as f64 / 65536.0,
        ]);
        out["memory_total"] = (si.totalram as u64 * unit).into();
        // The kernel's own estimate of what a program could still get, page
        // cache included; free and buffer memory where /proc is hidden.
        out["memory_available"] = mem_available()
            .unwrap_or((si.freeram as u64 + si.bufferram as u64) * unit)
            .into();
    }
    // The load average counts the programs running or waiting to run, so it
    // only means something beside the number of CPUs that run them.
    // SAFETY: sysconf takes no pointers.
    let cpus = unsafe { libc::sysconf(libc::_SC_NPROCESSORS_ONLN) };
    if cpus > 0 {
        out["cpus"] = (cpus as u64).into();
    }
    // SAFETY: an all-zero statvfs is a valid value to overwrite; the path is
    // a NUL-terminated literal.
    let mut vfs: libc::statvfs = unsafe { std::mem::zeroed() };
    if unsafe { libc::statvfs(c"/".as_ptr(), &mut vfs) } == 0 {
        let frsize = vfs.f_frsize as u64;
        out["disk_total"] = (vfs.f_blocks as u64 * frsize).into();
        out["disk_free"] = (vfs.f_bavail as u64 * frsize).into();
    }
    out
}

pub fn rfc3339(unix_secs: u64) -> String {
    let days = (unix_secs / 86_400) as i64;
    let rem = unix_secs % 86_400;
    let (y, m, d) = civil_from_days(days);
    format!(
        "{y:04}-{m:02}-{d:02}T{:02}:{:02}:{:02}Z",
        rem / 3600,
        rem / 60 % 60,
        rem % 60
    )
}

// Howard Hinnant's days_from_civil inverse (public domain), for the proleptic
// Gregorian calendar.
fn civil_from_days(z: i64) -> (i64, u32, u32) {
    let z = z + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = (doy - (153 * mp + 2) / 5 + 1) as u32;
    let m = if mp < 10 { mp + 3 } else { mp - 9 } as u32;
    (if m <= 2 { y + 1 } else { y }, m, d)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rfc3339_known_dates() {
        assert_eq!(rfc3339(0), "1970-01-01T00:00:00Z");
        assert_eq!(rfc3339(951_782_400), "2000-02-29T00:00:00Z");
        assert_eq!(rfc3339(1_796_982_645), "2026-12-11T09:50:45Z");
    }

    #[test]
    fn peer_cred_is_this_process() {
        let (a, _b) = UnixStream::pair().unwrap();
        let peer = peer_cred(&a).unwrap();
        assert_eq!(peer.pid as u32, std::process::id());
        // SAFETY: getuid has no preconditions.
        assert_eq!(peer.uid, unsafe { libc::getuid() });
    }

    #[test]
    fn this_machine_has_loopback() {
        let addrs = local_addrs().unwrap();
        assert!(addrs.contains(&"127.0.0.1".parse().unwrap()), "{addrs:?}");
    }

    #[test]
    fn addresses_come_without_netlink_too() {
        let v4 = ifconf_v4().unwrap();
        assert!(v4.contains(&"127.0.0.1".parse().unwrap()), "{v4:?}");
        let v6 = if_inet6(
            "00000000000000000000000000000001 01 80 10 80       lo\nfe800000000000000000000000000abc 02 40 20 80     eth0\nshort 01\n",
        );
        assert_eq!(
            v6,
            vec![
                "::1".parse::<std::net::IpAddr>().unwrap(),
                "fe80::abc".parse().unwrap()
            ]
        );
    }

    #[test]
    fn root_is_uid_zero() {
        assert_eq!(uid_of("root").unwrap(), 0);
        assert!(uid_of("no-such-user-haseen").is_err());
    }
}
