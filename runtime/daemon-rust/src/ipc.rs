use crate::REVERSE_SOCKET_NAME;
use crate::dispatch::handle_command;
use std::ffi::c_void;
use std::fs;
use std::io::{Read, Write};
use std::net::{Ipv4Addr, TcpListener, TcpStream};
use std::os::fd::{AsRawFd, FromRawFd, RawFd};
use std::os::unix::net::UnixStream;
use std::sync::OnceLock;
use std::sync::atomic::{AtomicI32, Ordering};
use std::time::Duration;

const LOOPBACK_PORT: u16 = 732;

const AF_UNIX: i32 = 1;

const SOCK_STREAM: i32 = 1;

pub(super) const SOCK_CLOEXEC: i32 = 0x80000;

const SOL_SOCKET: i32 = 1;
const SO_PEERCRED: i32 = 17;

#[repr(C)]
struct SockAddrUn {
    sun_family: u16,
    sun_path: [i8; 108],
}

#[repr(C)]
struct UCred {
    pid: i32,
    uid: u32,
    gid: u32,
}

unsafe extern "C" {
    pub(super) fn socket(domain: i32, ty: i32, protocol: i32) -> i32;
    pub(super) fn bind(fd: i32, addr: *const c_void, len: u32) -> i32;
    fn listen(fd: i32, backlog: i32) -> i32;
    fn accept4(fd: i32, addr: *mut c_void, len: *mut u32, flags: i32) -> i32;
    fn connect(fd: i32, addr: *const c_void, len: u32) -> i32;
    fn getsockopt(fd: i32, level: i32, name: i32, value: *mut c_void, len: *mut u32) -> i32;

    pub(super) fn close(fd: i32) -> i32;
}

fn abstract_addr(name: &str) -> Result<(SockAddrUn, u32), String> {
    let bytes = name.as_bytes();
    if bytes.len() + 1 >= 108 {
        return Err("socket name too long".into());
    }

    let mut addr = SockAddrUn {
        sun_family: AF_UNIX as u16,
        sun_path: [0; 108],
    };
    addr.sun_path[0] = 0;
    for (i, b) in bytes.iter().enumerate() {
        addr.sun_path[i + 1] = *b as i8;
    }
    Ok((addr, (2 + 1 + bytes.len()) as u32))
}

pub fn bind_listener(name: &str) -> Result<RawFd, String> {
    let (addr, len) = abstract_addr(name)?;
    let fd = unsafe { socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0) };
    if fd < 0 {
        return Err(format!(
            "socket failed: {}",
            std::io::Error::last_os_error()
        ));
    }
    if unsafe { bind(fd, &addr as *const _ as *const c_void, len) } != 0 {
        let e = std::io::Error::last_os_error();
        unsafe { close(fd) };
        return Err(format!("bind failed: {e}"));
    }
    if unsafe { listen(fd, 16) } != 0 {
        let e = std::io::Error::last_os_error();
        unsafe { close(fd) };
        return Err(format!("listen failed: {e}"));
    }
    Ok(fd)
}

pub fn accept_stream(listener: RawFd) -> Result<UnixStream, String> {
    let fd = unsafe {
        accept4(
            listener,
            std::ptr::null_mut(),
            std::ptr::null_mut(),
            SOCK_CLOEXEC,
        )
    };
    if fd < 0 {
        return Err(format!(
            "accept failed: {}",
            std::io::Error::last_os_error()
        ));
    }
    Ok(unsafe { UnixStream::from_raw_fd(fd) })
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum AppUidPolicy {
    SelinuxOnly,
    Enforce(u32),
    EnforceAppId(u32),
    Reject,
}

static APP_UID_POLICY: OnceLock<AppUidPolicy> = OnceLock::new();
pub(super) static APP_CLIENT_SEEN: AtomicI32 = AtomicI32::new(0);
pub(super) static APP_CLIENT_TRANSPORT: AtomicI32 = AtomicI32::new(0);

pub(super) fn package_app_id_from_packages_list(contents: &str, package: &str) -> Option<u32> {
    contents.lines().find_map(|line| {
        let mut fields = line.split_whitespace();
        if fields.next()? != package {
            return None;
        }
        fields
            .next()?
            .parse::<u32>()
            .ok()
            .filter(|uid| *uid >= 10_000)
            .map(|uid| uid % 100_000)
    })
}

fn configured_app_uid_policy() -> AppUidPolicy {
    *APP_UID_POLICY.get_or_init(|| match std::env::var("RODIN_APP_UID") {
        Err(std::env::VarError::NotPresent) => match std::env::var("RODIN_APP_PACKAGE") {
            Err(std::env::VarError::NotPresent) => AppUidPolicy::SelinuxOnly,
            Err(std::env::VarError::NotUnicode(_)) => AppUidPolicy::Reject,
            Ok(package) => fs::read_to_string("/data/system/packages.list")
                .ok()
                .and_then(|contents| package_app_id_from_packages_list(&contents, &package))
                .map(AppUidPolicy::EnforceAppId)
                .unwrap_or(AppUidPolicy::Reject),
        },
        Err(std::env::VarError::NotUnicode(_)) => AppUidPolicy::Reject,
        Ok(value) => value
            .parse::<u32>()
            .ok()
            .filter(|uid| *uid >= 10_000)
            .map(AppUidPolicy::Enforce)
            .unwrap_or(AppUidPolicy::Reject),
    })
}

fn peer_uid(stream: &UnixStream) -> Result<u32, String> {
    let mut credentials = UCred {
        pid: 0,
        uid: u32::MAX,
        gid: u32::MAX,
    };
    let mut length = std::mem::size_of::<UCred>() as u32;
    let result = unsafe {
        getsockopt(
            stream.as_raw_fd(),
            SOL_SOCKET,
            SO_PEERCRED,
            &mut credentials as *mut UCred as *mut c_void,
            &mut length,
        )
    };
    if result != 0 {
        return Err(format!(
            "SO_PEERCRED failed: {}",
            std::io::Error::last_os_error()
        ));
    }
    if length != std::mem::size_of::<UCred>() as u32 {
        return Err(format!("unexpected SO_PEERCRED length: {length}"));
    }
    Ok(credentials.uid)
}

fn tcp_endpoint(value: &str) -> Option<(&str, u16)> {
    let (address, port) = value.split_once(':')?;
    let port = u16::from_str_radix(port, 16).ok()?;
    Some((address, port))
}

pub(super) fn tcp_client_uid_from_table(
    table: &str,
    server_port: u16,
    client_port: u16,
) -> Option<u32> {
    table.lines().skip(1).find_map(|line| {
        let fields = line.split_whitespace().collect::<Vec<_>>();
        if fields.len() < 8 || fields[3] != "01" {
            return None;
        }
        let (local_address, local_port) = tcp_endpoint(fields[1])?;
        let (remote_address, remote_port) = tcp_endpoint(fields[2])?;
        if local_address != "0100007F"
            || remote_address != "0100007F"
            || local_port != client_port
            || remote_port != server_port
        {
            return None;
        }
        fields[7].parse::<u32>().ok()
    })
}

fn tcp_peer_uid(stream: &TcpStream) -> Result<u32, String> {
    let server_port = stream
        .local_addr()
        .map_err(|error| format!("loopback local address: {error}"))?
        .port();
    let client_port = stream
        .peer_addr()
        .map_err(|error| format!("loopback peer address: {error}"))?
        .port();

    let mut last_read_error = None;
    // Android's proc socket table can lag accept() briefly on vendor kernels.
    // Stay within the app's three-second request timeout, but do not reject a
    // legitimate package connection merely because the first snapshot raced.
    for _ in 0..500 {
        match fs::read_to_string("/proc/net/tcp") {
            Ok(table) => {
                if let Some(uid) = tcp_client_uid_from_table(&table, server_port, client_port) {
                    return Ok(uid);
                }
            }
            Err(error) => last_read_error = Some(error.to_string()),
        }
        std::thread::sleep(Duration::from_millis(2));
    }
    Err(format!(
        "loopback peer UID unavailable from /proc/net/tcp for 127.0.0.1:{client_port} -> 127.0.0.1:{server_port}{}",
        last_read_error
            .map(|error| format!(" ({error})"))
            .unwrap_or_default()
    ))
}

pub(super) fn client_uid_allowed(peer: u32, policy: AppUidPolicy) -> bool {
    peer == 0
        || match policy {
            AppUidPolicy::SelinuxOnly => true,
            AppUidPolicy::Enforce(expected) => peer == expected,
            AppUidPolicy::EnforceAppId(expected) => peer >= 10_000 && peer % 100_000 == expected,
            AppUidPolicy::Reject => false,
        }
}

fn record_app_client(peer: u32, transport: i32) {
    if peer != 0 {
        APP_CLIENT_SEEN.store(1, Ordering::Release);
        APP_CLIENT_TRANSPORT.store(transport, Ordering::Release);
    }
}

pub fn connect_stream(name: &str) -> Result<UnixStream, String> {
    let (addr, len) = abstract_addr(name)?;
    let fd = unsafe { socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0) };
    if fd < 0 {
        return Err(format!(
            "socket failed: {}",
            std::io::Error::last_os_error()
        ));
    }
    if unsafe { connect(fd, &addr as *const _ as *const c_void, len) } != 0 {
        let e = std::io::Error::last_os_error();
        unsafe { close(fd) };
        return Err(format!("connect failed: {e}"));
    }
    Ok(unsafe { UnixStream::from_raw_fd(fd) })
}

pub(super) fn reverse_ipc_loop() {
    loop {
        match connect_stream(REVERSE_SOCKET_NAME) {
            Ok(stream) => serve_client_with_transport(stream, 2),
            Err(_) => std::thread::sleep(Duration::from_millis(250)),
        }
    }
}

pub(super) fn loopback_ipc_loop() {
    loop {
        let listener = match TcpListener::bind((Ipv4Addr::LOCALHOST, LOOPBACK_PORT)) {
            Ok(listener) => listener,
            Err(error) => {
                // A previous daemon can leave the fixed local port transiently
                // unavailable. Keep the authenticated Unix transports alive
                // and recover this compatibility listener without a reboot.
                eprintln!("RODIN_ESSENTIALD_LOOPBACK_BIND_FAIL {error}");
                std::thread::sleep(Duration::from_secs(2));
                continue;
            }
        };
        for incoming in listener.incoming() {
            match incoming {
                Ok(stream) => {
                    let _ = stream.set_nodelay(true);
                    std::thread::spawn(move || serve_loopback_client(stream));
                }
                Err(error) => {
                    eprintln!("RODIN_ESSENTIALD_LOOPBACK_ACCEPT_FAIL {error}");
                    std::thread::sleep(Duration::from_millis(100));
                }
            }
        }
    }
}

fn serve_authenticated_client<S: Read + Write>(mut stream: S, peer: u32, transport: i32) {
    if !client_uid_allowed(peer, configured_app_uid_policy()) {
        eprintln!("RODIN_ESSENTIALD_PEER_REJECT unauthorized_uid");
        let _ = stream.write_all(b"ERR unauthorized peer\n");
        return;
    }
    record_app_client(peer, transport);

    // New profile RPC uses a bounded length frame. JSON must never be parsed
    // from one arbitrary Unix/TCP packet; legacy commands remain compatible.
    let mut first = [0u8; 1];
    if stream.read_exact(&mut first).is_err() {
        return;
    }
    let bytes = if first[0] == b'@' {
        let mut header = Vec::new();
        loop {
            let mut byte = [0u8; 1];
            if header.len() > 8 || stream.read_exact(&mut byte).is_err() {
                return;
            }
            if byte[0] == b'\n' {
                break;
            }
            header.push(byte[0]);
        }
        let Some(len) = std::str::from_utf8(&header)
            .ok()
            .and_then(|s| s.parse::<usize>().ok())
            .filter(|v| *v > 0 && *v <= 4096)
        else {
            return;
        };
        let mut body = vec![0u8; len];
        if stream.read_exact(&mut body).is_err() {
            return;
        }
        body
    } else {
        let mut buf = [0u8; 4095];
        let Ok(n) = stream.read(&mut buf) else {
            return;
        };
        let mut body = vec![first[0]];
        body.extend_from_slice(&buf[..n]);
        body
    };
    let req = String::from_utf8_lossy(&bytes);
    let response = handle_command(&req);
    let _ = stream.write_all(response.as_bytes());
    let _ = stream.write_all(b"\n");
    let _ = stream.flush();
}

fn serve_client_with_transport(mut stream: UnixStream, transport: i32) {
    match peer_uid(&stream) {
        Ok(peer) => serve_authenticated_client(stream, peer, transport),
        Err(error) => {
            eprintln!("RODIN_ESSENTIALD_PEER_REJECT {error}");
            let _ = stream.write_all(b"ERR peer credentials unavailable\n");
        }
    }
}

fn serve_loopback_client(mut stream: TcpStream) {
    match tcp_peer_uid(&stream) {
        Ok(peer) => serve_authenticated_client(stream, peer, 3),
        Err(error) => {
            eprintln!("RODIN_ESSENTIALD_LOOPBACK_PEER_REJECT {error}");
            let _ = stream.write_all(b"ERR peer credentials unavailable\n");
        }
    }
}

pub fn serve_client(stream: UnixStream) {
    serve_client_with_transport(stream, 1);
}
