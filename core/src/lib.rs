// Pairing host: forked from idevice's `ffi/src/pairable_host.rs` (jkcoxson/idevice @ 7bd551c),
// but with the mDNS advertising removed: upstream advertises with `mdns-sd` (raw
// multicast, which needs the iOS multicast entitlement). Instead we link the
// idevice *library* directly and, right before `accept()`, invoke a `ready`
// callback with the service identifier, port, and TXT records; the Swift side
// publishes them via `NetService` (mDNSResponder), needing only Local Network.

mod announce;
mod install;
/// AltLoad's end of the WireGuard loopback tunnel. Public so altpair (iSH) runs the same one.
pub mod loopback;

pub use announce::altload_set_loopback_announce;
pub use install::{altload_drop_tunnel, altload_keep_tunnel, altload_set_own_port, altload_tunnel_is_kept};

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
/// A panic in it comes back as an error, since unwinding into Swift would end the app.
pub(crate) fn block_on<T, F>(rt: &tokio::runtime::Runtime, make: impl FnOnce() -> F) -> Result<T, String>
where
    F: std::future::Future<Output = Result<T, String>>,
{
    let make = AssertSend(make);
    let out = std::thread::scope(|s| {
        std::thread::Builder::new()
            .name("altload-driver".into())
            .stack_size(DRIVER_STACK)
            .spawn_scoped(s, move || {
                let make = make;
                AssertSend(rt.block_on((make.0)()))
            })
            .map(|thread| thread.join())
    });
    match out {
        Ok(Ok(v)) => v.0,
        Ok(Err(panic)) => Err(format!("AltLoad hit an internal error ({}).", panic_message(&panic))),
        Err(e) => Err(format!("Couldn't start a thread: {e}")),
    }
}

fn panic_message(panic: &(dyn std::any::Any + Send)) -> String {
    let text = panic.downcast_ref::<&str>().map(|s| s.to_string());
    text.or_else(|| panic.downcast_ref::<String>().cloned()).unwrap_or_else(|| "unknown".into())
}

// The install API, for Rust callers that link this crate as an rlib (altpair/backups/linux/installer).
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
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

use idevice::remote_pairing::{
    PairableHost, PairableHostInfo, PeerDevice, RpPairingFile, RpPairingSocket,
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
unsafe impl Sync for Callbacks {}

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

/// How long a connected device gets to ask for a code, and the user to type it.
const CODE_REQUEST_LIMIT: std::time::Duration = std::time::Duration::from_secs(45);
const CODE_ENTRY_LIMIT: std::time::Duration = std::time::Duration::from_secs(5 * 60);
/// Codes shown before pairing gives up.
const CODES_PER_RUN: u32 = 6;
/// Connections that end before a code before pairing gives up.
const DROPS_PER_RUN: u32 = 25;

static PAIRING_IDENTITY: std::sync::Mutex<Option<String>> = std::sync::Mutex::new(None);
static PAIRING_NOTES: std::sync::Mutex<Vec<String>> = std::sync::Mutex::new(Vec::new());
static PAIRING_CANCEL: tokio::sync::Notify = tokio::sync::Notify::const_new();

/// What happened during the last `altload_run_host`, one line each, for the log.
/// Free with altload_string_free.
#[no_mangle]
pub extern "C" fn altload_pairing_notes() -> *mut c_char {
    cstr(PAIRING_NOTES.lock().unwrap().join("\n"))
}

fn pairing_note(note: String) {
    PAIRING_NOTES.lock().unwrap().push(note);
}

/// The identifier the next `altload_run_host` pairs as. NULL or "" makes a new one,
/// which is also what each run after that does.
#[no_mangle]
pub unsafe extern "C" fn altload_set_pairing_identity(identifier: *const c_char) {
    let identifier = opt_str(identifier, "");
    *PAIRING_IDENTITY.lock().unwrap() = Some(identifier).filter(|s| !s.is_empty());
}

/// Ends a running `altload_run_host`, which then fails with "Cancelled.".
#[no_mangle]
pub extern "C" fn altload_cancel_host() {
    PAIRING_CANCEL.notify_waiters();
}

/// Keeps a port marked as AltLoad's own until dropped.
struct OwnPort(u16);

impl OwnPort {
    fn new(port: u16) -> Self {
        install::set_own_port(port, true);
        Self(port)
    }
}

impl Drop for OwnPort {
    fn drop(&mut self) {
        install::set_own_port(self.0, false);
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
    // The tunnel search must not take this listener for remotepairingd.
    let _own = OwnPort::new(port);

    PAIRING_NOTES.lock().unwrap().clear();
    // Set up before anything can cancel, so a Cancel that comes early isn't missed.
    let cancel = PAIRING_CANCEL.notified();
    tokio::pin!(cancel);
    cancel.as_mut().enable();

    let mut wanted = PAIRING_IDENTITY.lock().unwrap().take();
    let (mut codes, mut drops) = (0, 0);
    loop {
        // A new identity each time. The library makes one from the name, so every AltLoad
        // was the same host with other keys: an iPhone that had paired before asked to
        // verify that old pairing, which no longer could work, and never showed a code.
        let mut pairing_file = RpPairingFile::generate(&name);
        pairing_file.identifier = wanted.take().unwrap_or_else(|| uuid::Uuid::new_v4().to_string());
        let host_info = PairableHostInfo::generate(&name, &model);
        let id = pairing_file.identifier.clone();
        let _announcing = announce::enabled().then(|| Announcing::start(&id, port, &host_info));
        emit_ready(&cbs, &id, port, &host_info);

        let mut waiting: Option<tokio::net::TcpStream> = None;
        loop {
            let stream = match waiting.take() {
                Some(stream) => stream,
                None => tokio::select! {
                    accepted = listener.accept() => accepted.map_err(|e| format!("accept failed: {e}"))?.0,
                    _ = &mut cancel => return Err("Cancelled.".into()),
                },
            };
            let shown = Arc::new(AtomicBool::new(false));
            let attempt = talk(stream, host_info.clone(), &mut pairing_file, &cbs, shown.clone());
            let ended = tokio::select! {
                ended = attempt => ended,
                // Settings connects again when a first try went nowhere, and would wait
                // behind it.
                newer = newer_connection(&listener, &shown) => {
                    waiting = Some(newer);
                    Err("the device connected again".to_string())
                }
                _ = &mut cancel => return Err("Cancelled.".into()),
            };
            let why = match ended {
                Ok(peer) => {
                    pairing_file
                        .write_to_file(&out_path)
                        .await
                        .map_err(|e| format!("failed to write pairing file: {e}"))?;
                    return Ok(Paired {
                        name: peer.name,
                        model: peer.model,
                        udid: peer.remotepairing_udid,
                        path: out_path,
                        host_alt_irk_hex: hex(&host_info.alt_irk),
                    });
                }
                Err(why) => why,
            };
            pairing_note(format!("A connection ended {} the code: {why}", if shown.load(Ordering::SeqCst) { "after" } else { "before" }));
            if shown.load(Ordering::SeqCst) {
                codes += 1;
                if codes >= CODES_PER_RUN {
                    return Err("The code wasn't accepted. Start pairing again.".into());
                }
                // The code on screen is used up; the next connection gets another.
                emit_ready(&cbs, &id, port, &host_info);
            } else {
                drops += 1;
                if drops >= DROPS_PER_RUN {
                    return Err(format!("The device connected but never asked for a code ({why}). Restart it and try again."));
                }
            }
            if why.contains("pair-verify") {
                break;
            }
        }
    }
}

/// Announces the host over loopback until dropped.
struct Announcing(announce::Announcement, tokio::task::JoinHandle<()>);

impl Announcing {
    fn start(id: &str, port: u16, info: &PairableHostInfo) -> Self {
        let a = announce::Announcement {
            host: format!("altload-{}", id.get(..8).unwrap_or("host")),
            instance: id.to_string(),
            port,
            txt: info.mdns_txt_records(id),
        };
        let sending = a.clone();
        Self(a, tokio::spawn(async move { match sending.keep_announcing().await {} }))
    }
}

impl Drop for Announcing {
    fn drop(&mut self) {
        self.1.abort();
        self.0.withdraw();
    }
}

/// Resolves with another connection, but only while no code is on screen.
async fn newer_connection(listener: &TcpListener, code_shown: &AtomicBool) -> tokio::net::TcpStream {
    loop {
        match listener.accept().await {
            Ok((stream, _)) if !code_shown.load(Ordering::SeqCst) => return stream,
            Ok(_) => {}
            Err(_) => tokio::time::sleep(std::time::Duration::from_millis(500)).await,
        }
    }
}

/// One device's pairing conversation, from its handshake to its identity.
async fn talk(
    stream: tokio::net::TcpStream,
    host_info: PairableHostInfo,
    pairing_file: &mut RpPairingFile,
    cbs: &Callbacks,
    code_shown: Arc<AtomicBool>,
) -> Result<PeerDevice, String> {
    let mut host = PairableHost::new(RpPairingSocket::new_device(stream), host_info);
    let asked = Arc::new(tokio::sync::Notify::new());
    let (tell, flag) = (asked.clone(), code_shown);
    let conversation = host.accept(pairing_file, move |pin| async move {
        flag.store(true, Ordering::SeqCst);
        if let (Some(cb), Ok(pin)) = (cbs.pin, CString::new(pin)) {
            cb(pin.as_ptr(), cbs.ctx);
        }
        tell.notify_one();
    });
    // idevice waits on the device without a limit, so a device that stalls would hold
    // the pairing for good.
    let too_slow = async {
        if tokio::time::timeout(CODE_REQUEST_LIMIT, asked.notified()).await.is_err() {
            return "it never asked for a code";
        }
        tokio::time::sleep(CODE_ENTRY_LIMIT).await;
        "the code wasn't entered in time"
    };
    tokio::select! {
        done = conversation => done.map_err(|e| e.to_string()),
        why = too_slow => Err(why.to_string()),
    }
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

// ---------------------------------------------------------------- loopback (WireGuard)

/// Starts AltLoad's end of the loopback tunnel (127.0.0.1, see `loopback`). Safe to
/// call any number of times. 0 when it's running, 1 when the port couldn't be
/// opened (the error is in `altload_loopback_error`).
#[no_mangle]
pub extern "C" fn altload_loopback_start() -> i32 {
    match loopback::start() {
        Ok(()) => 0,
        Err(_) => 1,
    }
}

#[no_mangle]
pub extern "C" fn altload_loopback_stop() {
    loopback::stop();
}

#[no_mangle]
pub extern "C" fn altload_loopback_is_running() -> bool {
    loopback::is_running()
}

/// Unix time of the last packet AltLoad sent back through the tunnel, 0 if none yet.
#[no_mangle]
pub extern "C" fn altload_loopback_last_packet() -> u64 {
    loopback::last_packet_unix()
}

/// The WireGuard config to import ("AltLoad" tunnel). Free with altload_string_free.
#[no_mangle]
pub extern "C" fn altload_loopback_config() -> *mut c_char {
    cstr(loopback::wireguard_config())
}

/// Last error from the loopback, or "". Free with altload_string_free.
#[no_mangle]
pub extern "C" fn altload_loopback_error() -> *mut c_char {
    cstr(loopback::last_error())
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};

    static READY: std::sync::Mutex<Vec<(String, u16)>> = std::sync::Mutex::new(Vec::new());
    static PINS: std::sync::Mutex<Vec<String>> = std::sync::Mutex::new(Vec::new());

    extern "C" fn on_ready(_: *mut c_void, id: *const c_char, port: u16, _: *const *const c_char, _: *const *const c_char, _: usize) {
        READY.lock().unwrap().push((unsafe { CStr::from_ptr(id) }.to_string_lossy().into_owned(), port));
    }

    extern "C" fn on_pin(pin: *const c_char, _: *mut c_void) {
        PINS.lock().unwrap().push(unsafe { CStr::from_ptr(pin) }.to_string_lossy().into_owned());
    }

    async fn until(mut done: impl FnMut() -> bool) {
        for _ in 0..200 {
            if done() {
                return;
            }
            tokio::time::sleep(std::time::Duration::from_millis(20)).await;
        }
        panic!("timed out");
    }

    async fn send(socket: &mut tokio::net::TcpStream, value: serde_json::Value, number: u32) {
        let body = serde_json::json!({
            "message": { "plain": { "_0": value } }, "originatedBy": "host", "sequenceNumber": number,
        }).to_string();
        socket.write_all(b"RPPairing").await.unwrap();
        socket.write_all(&(body.len() as u16).to_be_bytes()).await.unwrap();
        socket.write_all(body.as_bytes()).await.unwrap();
    }

    fn handshake(verify: bool) -> serde_json::Value {
        serde_json::json!({ "request": { "_0": { "handshake": { "_0": {
            "hostOptions": { "attemptPairVerify": verify }, "wireProtocolVersion": 26,
        } } } } })
    }

    /// Plays the device: goes as far as asking for a code.
    async fn ask_for_code(port: u16) -> tokio::net::TcpStream {
        let mut socket = tokio::net::TcpStream::connect(("127.0.0.1", port)).await.unwrap();
        send(&mut socket, handshake(false), 0).await;
        let mut head = [0; 11];
        socket.read_exact(&mut head).await.unwrap();
        assert_eq!(&head[..9], b"RPPairing");
        let mut body = vec![0; u16::from_be_bytes([head[9], head[10]]) as usize];
        socket.read_exact(&mut body).await.unwrap();
        // TLV8: state 1.
        let m1 = base64::Engine::encode(&base64::prelude::BASE64_STANDARD, [6u8, 1, 1]);
        send(&mut socket, serde_json::json!({ "event": { "_0": { "pairingData": { "_0": {
            "data": m1, "startNewSession": true, "kind": "setupManualPairing",
        } } } } }), 1).await;
        socket
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn pairing_keeps_going_until_a_code_is_asked_for() {
        let cbs = Callbacks { ready: Some(on_ready), pin: Some(on_pin), ctx: ptr::null_mut() };
        let out = std::env::temp_dir().join("altload-pairing-test.plist").to_string_lossy().into_owned();
        let host = tokio::spawn(run("127.0.0.1".into(), 0, "AltLoad".into(), "Mac17,7".into(), out, cbs));
        until(|| READY.lock().unwrap().len() == 1).await;
        let (first, port) = READY.lock().unwrap()[0].clone();

        // A connection that says nothing and goes, then one that asks to verify an old pairing.
        drop(tokio::net::TcpStream::connect(("127.0.0.1", port)).await.unwrap());
        let mut old = tokio::net::TcpStream::connect(("127.0.0.1", port)).await.unwrap();
        send(&mut old, handshake(true), 0).await;
        until(|| READY.lock().unwrap().len() == 2).await;
        let (second, same_port) = READY.lock().unwrap()[1].clone();
        assert_ne!(first, second, "a new host, which the device pairs with from the start");
        assert_eq!(port, same_port);

        // One that hangs doesn't hold up the next, which gets a code.
        let hanging = tokio::net::TcpStream::connect(("127.0.0.1", port)).await.unwrap();
        tokio::time::sleep(std::time::Duration::from_millis(100)).await;
        let asked = ask_for_code(port).await;
        until(|| PINS.lock().unwrap().len() == 1).await;
        drop(hanging);

        // Leaving at the code keeps the host, and the next try gets another code.
        drop(asked);
        until(|| READY.lock().unwrap().len() == 3).await;
        assert_eq!(READY.lock().unwrap()[2].0, second);
        let _asked = ask_for_code(port).await;
        until(|| PINS.lock().unwrap().len() == 2).await;

        altload_cancel_host();
        assert_eq!(host.await.unwrap().err().as_deref(), Some("Cancelled."));
        assert!(PAIRING_NOTES.lock().unwrap().iter().any(|n| n.contains("pair-verify")));
    }
}
