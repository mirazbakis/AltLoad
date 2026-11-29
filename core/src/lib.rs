// Pairing host: forked from idevice's `ffi/src/pairable_host.rs` (jkcoxson/idevice @ 7bd551c),
// but with the mDNS advertising removed: upstream advertises with `mdns-sd` (raw
// multicast, which needs the iOS multicast entitlement). Instead we link the
// idevice *library* directly and, right before `accept()`, invoke a `ready`
// callback with the service identifier, port, and TXT records; the Swift side
// publishes them via `NetService` (mDNSResponder), needing only Local Network.

mod announce;
mod install;

pub use announce::altload_set_loopback_announce;

/// Stack for the thread that drives a call's top-level future. The FFI entry points
/// are called on GCD queue threads, whose 512 KB stack is too small for the tunnel
/// and install futures (EXC_BAD_ACCESS in the stack guard on altload.device-ops).
const DRIVER_STACK: usize = 16 * 1024 * 1024;

struct AssertSend<T>(T);
// Sound here: the value moves to one thread and the caller blocks until it is back.
unsafe impl<T> Send for AssertSend<T> {}

/// `rt.block_on(make())`, but on a fresh thread with a large stack. The caller waits.
/// It takes a closure so the future is also made there: it is held by value, and an
/// install's is big enough to overflow the caller's stack just by being passed along.
pub(crate) fn block_on<F: std::future::Future>(rt: &tokio::runtime::Runtime, make: impl FnOnce() -> F) -> F::Output {
    let make = AssertSend(make);
    let out = std::thread::scope(|s| {
        std::thread::Builder::new()
            .name("altload-driver".into())
            .stack_size(DRIVER_STACK)
            .spawn_scoped(s, move || {
                let make = make;
                AssertSend(rt.block_on((make.0)()))
            })
            .expect("failed to start driver thread")
            .join()
    });
    match out {
        Ok(v) => v.0,
        Err(panic) => std::panic::resume_unwind(panic),
    }
}

// The install API, for Rust callers that link this crate as an rlib (altpair/installer).
pub use install::{
    altload_account_session_run, altload_install_result_free, altload_install_session_cancel,
    altload_install_session_details, altload_install_session_free, altload_install_session_new,
    altload_install_session_respond, altload_install_session_run, altload_install_session_set_team,
    altload_renew_profiles_run, altload_string_free, AltLoadEndpoint, AltLoadInstallConfig, AltLoadInstallResult, AltLoadInstallSession,
    AltLoadProgressCb, AltLoadPromptCb,
};

use std::ffi::{c_char, c_void, CStr, CString};
use std::net::{IpAddr, Ipv4Addr, SocketAddr};
use std::ptr;

use idevice::remote_pairing::{
    PairableHost, PairableHostInfo, RpPairingFile, RpPairingSocket,
};
use tokio::net::TcpListener;

pub type AltLoadReadyCb = Option<
    extern "C" fn(
        ctx: *mut c_void,
        service_id: *const c_char,
        port: u16,
        txt_keys: *const *const c_char,
        txt_vals: *const *const c_char,
        txt_count: usize,
    ),
>;

pub type AltLoadPinCb = Option<extern "C" fn(pin: *const c_char, ctx: *mut c_void)>;

#[repr(C)]
pub struct AltLoadResult {
    pub error: *mut c_char,
    pub device_name: *mut c_char,
    pub device_model: *mut c_char,
    pub device_udid: *mut c_char,
    pub pairing_file_path: *mut c_char,
    pub host_alt_irk_hex: *mut c_char,
}

impl AltLoadResult {
    fn empty() -> Self {
        Self {
            error: ptr::null_mut(),
            device_name: ptr::null_mut(),
            device_model: ptr::null_mut(),
            device_udid: ptr::null_mut(),
            pairing_file_path: ptr::null_mut(),
            host_alt_irk_hex: ptr::null_mut(),
        }
    }
}

fn cstr(s: impl Into<Vec<u8>>) -> *mut c_char {
    CString::new(s).unwrap_or_default().into_raw()
}

struct Callbacks {
    ready: AltLoadReadyCb,
    pin: AltLoadPinCb,
    ctx: *mut c_void,
}
unsafe impl Send for Callbacks {}

unsafe fn opt_str(p: *const c_char, default: &str) -> String {
    if p.is_null() {
        return default.to_string();
    }
    match CStr::from_ptr(p).to_str() {
        Ok(s) if !s.is_empty() => s.to_string(),
        _ => default.to_string(),
    }
}

#[no_mangle]
pub unsafe extern "C" fn altload_run_host(
    bind_addr: *const c_char,
    port: u16,
    name: *const c_char,
    model: *const c_char,
    out_path: *const c_char,
    ready_cb: AltLoadReadyCb,
    pin_cb: AltLoadPinCb,
    ctx: *mut c_void,
    out: *mut AltLoadResult,
) -> i32 {
    if out.is_null() {
        return 2;
    }
    *out = AltLoadResult::empty();

    let bind_addr = opt_str(bind_addr, "0.0.0.0");
    let name = opt_str(name, "AltLoad");
    let model = opt_str(model, "Mac17,7");
    let out_path = opt_str(out_path, "rp_pairing_file.plist");
    let cbs = Callbacks {
        ready: ready_cb,
        pin: pin_cb,
        ctx,
    };

    let rt = match tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .build()
    {
        Ok(rt) => rt,
        Err(e) => {
            (*out).error = cstr(format!("failed to start runtime: {e}"));
            return 1;
        }
    };

    match block_on(&rt, || run(bind_addr, port, name, model, out_path, cbs)) {
        Ok(res) => {
            (*out).device_name = cstr(res.name);
            (*out).device_model = cstr(res.model);
            (*out).device_udid = cstr(res.udid);
            (*out).pairing_file_path = cstr(res.path);
            (*out).host_alt_irk_hex = cstr(res.host_alt_irk_hex);
            0
        }
        Err(e) => {
            (*out).error = cstr(e);
            1
        }
    }
}

/// Binds a listener. Some Linux shells on iOS refuse SO_REUSEADDR ("Protocol not
/// available"), which every Rust listener sets; there the socket is made without it.
async fn listen(addr: SocketAddr) -> std::io::Result<TcpListener> {
    match TcpListener::bind(addr).await {
        #[cfg(target_os = "linux")]
        Err(e) if e.raw_os_error() == Some(libc::ENOPROTOOPT) => plain_listener(addr),
        result => result,
    }
}

#[cfg(target_os = "linux")]
fn plain_listener(addr: SocketAddr) -> std::io::Result<TcpListener> {
    use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
    let SocketAddr::V4(v4) = addr else {
        return Err(std::io::Error::from(std::io::ErrorKind::Unsupported));
    };
    let check = |rc: i32| if rc < 0 { Err(std::io::Error::last_os_error()) } else { Ok(rc) };
    unsafe {
        let fd = OwnedFd::from_raw_fd(check(libc::socket(libc::AF_INET, libc::SOCK_STREAM, 0))?);
        let mut raw: libc::sockaddr_in = std::mem::zeroed();
        raw.sin_family = libc::AF_INET as libc::sa_family_t;
        raw.sin_port = v4.port().to_be();
        raw.sin_addr.s_addr = u32::from_ne_bytes(v4.ip().octets());
        let len = std::mem::size_of::<libc::sockaddr_in>() as libc::socklen_t;
        check(libc::bind(fd.as_raw_fd(), (&raw as *const libc::sockaddr_in).cast(), len))?;
        check(libc::listen(fd.as_raw_fd(), 4))?;
        let listener = std::net::TcpListener::from(fd);
        listener.set_nonblocking(true)?;
        TcpListener::from_std(listener)
    }
}

struct Paired {
    name: String,
    model: String,
    udid: String,
    path: String,
    host_alt_irk_hex: String,
}

async fn run(
    bind_addr: String,
    port: u16,
    name: String,
    model: String,
    out_path: String,
    cbs: Callbacks,
) -> Result<Paired, String> {
    // Bind first so we can advertise the real port.
    let ip: IpAddr = bind_addr
        .parse()
        .unwrap_or(IpAddr::V4(Ipv4Addr::UNSPECIFIED));
    let listener = listen(SocketAddr::new(ip, port))
        .await
        .map_err(|e| format!("failed to bind {bind_addr}:{port}: {e}"))?;
    let port = listener
        .local_addr()
        .map_err(|e| format!("no local addr: {e}"))?
        .port();

    // Host identity. A production app should persist both the pairing file and
    // `host_info.alt_irk` so already-paired devices keep working.
    let mut pairing_file = RpPairingFile::generate(&name);
    let host_info = PairableHostInfo::generate(&name, &model);
    let host_alt_irk = host_info.alt_irk;
    let service_identifier = pairing_file.identifier.clone();

    // Hand advertising to Swift (NetService) — upstream did this with mdns-sd.
    emit_ready(&cbs, &service_identifier, port, &host_info);

    // Wait for a device to connect and drive pairing.
    let announcement = announce::enabled().then(|| announce::Announcement {
        host: format!("altload-{}", service_identifier.get(..8).unwrap_or("host")),
        instance: service_identifier.clone(),
        port,
        txt: host_info.mdns_txt_records(&service_identifier),
    });
    let (stream, _peer) = match &announcement {
        Some(a) => tokio::select! {
            accepted = listener.accept() => accepted,
            _ = a.keep_announcing() => unreachable!(),
        },
        None => listener.accept().await,
    }
    .map_err(|e| format!("accept failed: {e}"))?;
    if let Some(a) = &announcement {
        a.withdraw();
    }

    let socket = RpPairingSocket::new_device(stream);
    let mut host = PairableHost::new(socket, host_info);

    let peer = host
        .accept(&mut pairing_file, move |pin| async move {
            if let Some(cb) = cbs.pin {
                if let Ok(c) = CString::new(pin) {
                    cb(c.as_ptr(), cbs.ctx);
                }
            }
        })
        .await
        .map_err(|e| format!("pairing failed: {e}"))?;

    pairing_file
        .write_to_file(&out_path)
        .await
        .map_err(|e| format!("failed to write pairing file: {e}"))?;

    Ok(Paired {
        name: peer.name,
        model: peer.model,
        udid: peer.remotepairing_udid,
        path: out_path,
        host_alt_irk_hex: hex(&host_alt_irk),
    })
}

fn hex(bytes: &[u8]) -> String {
    let mut s = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        s.push_str(&format!("{b:02x}"));
    }
    s
}

fn emit_ready(cbs: &Callbacks, service_id: &str, port: u16, host_info: &PairableHostInfo) {
    let Some(cb) = cbs.ready else { return };

    let records = host_info.mdns_txt_records(service_id);
    let mut keys: Vec<CString> = Vec::with_capacity(records.len());
    let mut vals: Vec<CString> = Vec::with_capacity(records.len());
    for (k, v) in &records {
        keys.push(CString::new(k.as_str()).unwrap_or_default());
        vals.push(CString::new(v.as_str()).unwrap_or_default());
    }
    let key_ptrs: Vec<*const c_char> = keys.iter().map(|s| s.as_ptr()).collect();
    let val_ptrs: Vec<*const c_char> = vals.iter().map(|s| s.as_ptr()).collect();

    let Ok(id_c) = CString::new(service_id) else {
        return;
    };
    cb(
        cbs.ctx,
        id_c.as_ptr(),
        port,
        key_ptrs.as_ptr(),
        val_ptrs.as_ptr(),
        records.len(),
    );
}

#[no_mangle]
pub unsafe extern "C" fn altload_result_free(r: *mut AltLoadResult) {
    if r.is_null() {
        return;
    }
    for p in [
        (*r).error,
        (*r).device_name,
        (*r).device_model,
        (*r).device_udid,
        (*r).pairing_file_path,
        (*r).host_alt_irk_hex,
    ] {
        if !p.is_null() {
            drop(CString::from_raw(p));
        }
    }
    *r = AltLoadResult::empty();
}
