// On-device sideloading for AltLoad.
//
// This is the on-device version of what AltServer does from a computer:
//   1. Sign in to the user's Apple ID (GrandSlam SRP + anisette headers), falling
//      back to the next anisette server when Apple rejects one.
//   2. Open a tunnel to *this* iPhone: through LocalDevVPN (which reflects packets
//      sent to 10.7.0.1 back into the device), connect to its own RemotePairing
//      service on port 49152 with the RPPairing file from the Pair tab, pair-verify, ask
//      it for a TCP listener, wrap that in the TLS-PSK "CDTunnel", run a
//      userspace TCP stack over it and do the RemoteServiceDiscovery handshake.
//   3. Use the free developer portal API to register this device's UDID, create
//      or reuse a development certificate, register App IDs and app groups, and
//      download provisioning profiles.
//   4. Enable any capabilities the user picked on the App ID (so the profile grants
//      their entitlements), inject AltStore's runtime keys (ALTDeviceID, ALTServerID,
//      ALTCertificate.p12, ALTCertificateID, ALTAppGroups) and re-sign every bundle.
//   5. Upload the signed .app to PublicStaging over AFC and ask
//      installation_proxy to install it. Both go through the RSD tunnel.
//
// AltStore Beta (com.rileytestut.AltStore.Beta) gets the step-4 keys isideload only
// adds for the exact AltStore bundle ID; see `inject_store_keys`.
//
// Steps 2-5 come from `isideload` (nab138, MIT). Step 1 uses `idevice` (jkcoxson, MIT).

use std::ffi::{c_char, c_void, CStr, CString};
use std::net::SocketAddr;
use std::path::{Path, PathBuf};
use std::ptr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, Once};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use idevice::remote_pairing::{
    connect_tls_psk_tunnel_native, PeerDevice, RemotePairingClient, RpPairingFile, RpPairingSocket,
};
use idevice::rsd::RsdHandshake;
use idevice::tcp::handle::AdapterHandle;
use isideload::anisette::remote_v3::RemoteV3AnisetteProvider;
use isideload::auth::apple_account::{
    AppleAccount, TwoFactorCallbackParams, TwoFactorCallbackResponse,
};
use isideload::dev::app_ids::AppIdsApi;
use isideload::dev::certificates::{CertificatesApi, DevelopmentCertificate};
use isideload::dev::developer_session::DeveloperSession;
use isideload::dev::device_type::DeveloperDeviceType;
use isideload::dev::devices::DevicesApi;
use isideload::dev::teams::DeveloperTeam;
use isideload::sideload::builder::{ExtensionsBehavior, ExtensionsBehaviorSelection, MaxCertsBehavior};
use isideload::util::callbacks::ExtensionsBehaviorCallbackBox;
use isideload::sideload::application::SpecialApp;
use isideload::sideload::cert_identity::CertificateIdentity;
use isideload::sideload::{SideloaderBuilder, TeamSelection};
#[cfg(not(target_os = "linux"))]
use isideload::util::keyring_storage::KeyringStorage;
use isideload::util::storage::SideloadingStorage;
use tokio::net::TcpStream;
use tokio::sync::{mpsc, Mutex as AsyncMutex};

mod account;
mod borrowed;
mod appdata;
mod bundle;
mod cert_sign;
mod client_config;
mod crashes;
mod customize;
mod device;
mod direct;
mod explore;
mod extensions;
mod jit;
mod logs;
mod macho;
mod prompts;
mod refresh;
mod session;
mod sign_in;
mod signin;
mod slots;
mod status;
mod storage;
mod teams;
mod tunnel;
mod upload;

pub use account::{altload_account_session_run, altload_string_free};
pub use refresh::altload_renew_profiles_run;
pub use tunnel::{altload_drop_tunnel, altload_keep_tunnel, altload_set_own_port, altload_tunnel_is_kept};
pub(crate) use tunnel::set_own_port;
use bundle::*;
use extensions::*;
use prompts::*;
use sign_in::*;
use storage::*;
use teams::*;
use tunnel::*;
use upload::install_signed;

// MARK: - C types

pub type AltLoadProgressCb =
    Option<extern "C" fn(ctx: *mut c_void, stage: *const c_char, fraction: f64)>;
pub type AltLoadPromptCb = Option<extern "C" fn(ctx: *mut c_void, kind: i32, json: *const c_char)>;

/// Prompt kinds sent to Swift. Answer each with `altload_install_session_respond`.
const PROMPT_TWO_FACTOR: i32 = 1;
const PROMPT_REVOKE_CERTS: i32 = 2;
/// Only with `altload_install_session_ask_team`.
const PROMPT_TEAM: i32 = 3;
/// Only with `altload_install_session_pause_for_vpn`.
const PROMPT_VPN: i32 = 4;

#[repr(C)]
pub struct AltLoadEndpoint {
    pub host: *const c_char,
    pub port: u16,
    pub identifier: *const c_char,
    pub auth_tag: *const c_char,
}

#[repr(C)]
pub struct AltLoadInstallConfig {
    pub apple_id: *const c_char,
    pub password: *const c_char,
    pub anisette_url: *const c_char,
    pub pairing_file_path: *const c_char,
    pub host_name: *const c_char,
    pub endpoints: *const AltLoadEndpoint,
    pub endpoint_count: usize,
    pub ipa_path: *const c_char,
    pub device_name: *const c_char,
    pub machine_name: *const c_char,
    pub server_id: *const c_char,
    /// Comma-separated capability IDs to enable on the App ID, or null.
    pub capabilities: *const c_char,
    /// App extensions: 0 keep, 1 keep and sign with the main profile, 2 remove.
    pub extensions_mode: i32,
}

#[repr(C)]
pub struct AltLoadInstallResult {
    pub error: *mut c_char,
    pub bundle_id: *mut c_char,
    pub app_name: *mut c_char,
    pub app_version: *mut c_char,
    pub udid: *mut c_char,
    pub team_id: *mut c_char,
    /// Provisioning profile expiry as a Unix timestamp, or 0 if unknown.
    pub expiration_unix: i64,
    /// The profile's developer certificates, DER in hex, separated by commas.
    /// The app checks them for revocation.
    pub certificates: *mut c_char,
}

impl AltLoadInstallResult {
    fn empty() -> Self {
        Self {
            error: ptr::null_mut(),
            bundle_id: ptr::null_mut(),
            app_name: ptr::null_mut(),
            app_version: ptr::null_mut(),
            udid: ptr::null_mut(),
            team_id: ptr::null_mut(),
            expiration_unix: 0,
            certificates: ptr::null_mut(),
        }
    }
}

pub struct AltLoadInstallSession {
    responder: Mutex<Option<mpsc::UnboundedSender<String>>>,
    cancelled: AtomicBool,
    /// The developer team to use, set with `altload_install_session_set_team`.
    /// None (or an ID that isn't on the account) uses the first team.
    team_id: Mutex<Option<String>>,
    ask_team: AtomicBool,
    /// JSON about the last successful install, for `altload_install_session_details`.
    details: Mutex<Option<String>>,
    private_folder: Mutex<Option<PathBuf>>,
    /// Set with `altload_install_session_keep_ipa`.
    keep_ipa: Mutex<Option<PathBuf>>,
    /// Set with `altload_install_session_give_sign_in`.
    give_sign_in: AtomicBool,
    /// Set with `altload_install_session_pause_for_vpn`: this device's UDID, or "" when
    /// it isn't known yet.
    pause_for_vpn: Mutex<Option<String>>,
    /// Set with `altload_install_session_customize`: the folder with the user's changes
    /// to a custom IPA, and ElleKit's .deb.
    customize: Mutex<Option<(PathBuf, PathBuf)>>,
}

// MARK: - Helpers

fn cstr(s: impl Into<Vec<u8>>) -> *mut c_char {
    CString::new(s).unwrap_or_default().into_raw()
}

unsafe fn req(p: *const c_char, what: &str) -> Result<String, String> {
    if p.is_null() {
        return Err(format!("missing {what}"));
    }
    CStr::from_ptr(p)
        .to_str()
        .map(str::to_string)
        .map_err(|_| format!("invalid {what}"))
}

unsafe fn opt(p: *const c_char, default: &str) -> String {
    if p.is_null() {
        return default.to_string();
    }
    match CStr::from_ptr(p).to_str() {
        Ok(s) if !s.is_empty() => s.to_string(),
        _ => default.to_string(),
    }
}

fn err(prefix: &str, e: impl std::fmt::Display) -> String {
    format!("{prefix}: {e}")
}

#[derive(Clone, Copy)]
struct Callbacks {
    progress: AltLoadProgressCb,
    prompt: AltLoadPromptCb,
    ctx: *mut c_void,
}
unsafe impl Send for Callbacks {}
unsafe impl Sync for Callbacks {}

impl Callbacks {
    fn progress(&self, stage: &str, fraction: f64) {
        if let (Some(cb), Ok(c)) = (self.progress, CString::new(stage)) {
            cb(self.ctx, c.as_ptr(), fraction);
        }
    }

    fn prompt(&self, kind: i32, json: &str) {
        if let (Some(cb), Ok(c)) = (self.prompt, CString::new(json)) {
            cb(self.ctx, kind, c.as_ptr());
        }
    }
}

#[derive(Clone)]
struct Endpoint {
    host: String,
    port: u16,
    identifier: String,
    auth_tag: String,
}

struct Config {
    apple_id: String,
    password: String,
    anisette_url: String,
    pairing_file_path: String,
    host_name: String,
    endpoints: Vec<Endpoint>,
    ipa_path: String,
    device_name: String,
    machine_name: String,
    server_id: String,
    capabilities: Vec<String>,
    extensions: ExtensionsMode,
}

impl Config {
    unsafe fn from_raw(c: &AltLoadInstallConfig) -> Result<Self, String> {
        let mut endpoints = Vec::new();
        if !c.endpoints.is_null() {
            for i in 0..c.endpoint_count {
                let e = &*c.endpoints.add(i);
                endpoints.push(Endpoint {
                    host: req(e.host, "endpoint host")?,
                    port: e.port,
                    identifier: opt(e.identifier, ""),
                    auth_tag: opt(e.auth_tag, ""),
                });
            }
        }
        Ok(Self {
            apple_id: req(c.apple_id, "Apple ID")?,
            password: req(c.password, "password")?,
            anisette_url: opt(c.anisette_url, "https://ani.jkcoxson.com"),
            pairing_file_path: req(c.pairing_file_path, "pairing file")?,
            host_name: opt(c.host_name, "AltLoad"),
            endpoints,
            ipa_path: req(c.ipa_path, "IPA path")?,
            device_name: opt(c.device_name, "iPhone"),
            machine_name: opt(c.machine_name, "AltLoad"),
            server_id: opt(c.server_id, "AltLoad"),
            capabilities: opt(c.capabilities, "")
                .split(',')
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty())
                .collect(),
            extensions: ExtensionsMode::from_raw(c.extensions_mode),
        })
    }
}

struct Installed {
    bundle_id: String,
    app_name: String,
    app_version: String,
    udid: String,
    team_id: String,
    expiration_unix: i64,
    certificates: String,
    /// What the provisioning profile granted.
    entitlements: serde_json::Value,
    /// The team that signed it and why, for the details JSON.
    team: serde_json::Value,
    team_note: Option<String>,
    sign_in: Option<String>,
}

impl Installed {
    fn details_json(&self) -> String {
        serde_json::json!({
            "team": self.team,
            "teamNote": self.team_note,
            "entitlements": self.entitlements,
            "signIn": self.sign_in,
        })
        .to_string()
    }
}

static INIT: Once = Once::new();

fn init_once() {
    INIT.call_once(|| {
        let _ = rustls::crypto::ring::default_provider().install_default();
        let _ = isideload::init();
    });
}

// MARK: - FFI

#[no_mangle]
pub extern "C" fn altload_install_session_new() -> *mut AltLoadInstallSession {
    Box::into_raw(Box::new(AltLoadInstallSession {
        responder: Mutex::new(None),
        cancelled: AtomicBool::new(false),
        team_id: Mutex::new(None),
        ask_team: AtomicBool::new(false),
        private_folder: Mutex::new(None),
        keep_ipa: Mutex::new(None),
        give_sign_in: AtomicBool::new(false),
        pause_for_vpn: Mutex::new(None),
        details: Mutex::new(None),
        customize: Mutex::new(None),
    }))
}

/// Picks the developer team for the next run on this session. NULL or "" uses
/// the first team. A team that isn't on the account also falls back to the first.
#[no_mangle]
pub unsafe extern "C" fn altload_install_session_set_team(
    session: *mut AltLoadInstallSession,
    team_id: *const c_char,
) {
    if session.is_null() {
        return;
    }
    let team = opt(team_id, "");
    *(*session).team_id.lock().unwrap() = if team.is_empty() { None } else { Some(team) };
}

/// Makes installs on this session ask which team to use (prompt kind 3) when no team
/// was set and the account has several. Off by default: the first team is used.
/// The prompt is {"teams":[{id,name,type,kind}, …]}; answer with a team ID, "" for
/// the first, or "abort".
#[no_mangle]
pub unsafe extern "C" fn altload_install_session_ask_team(session: *mut AltLoadInstallSession, ask: bool) {
    if !session.is_null() {
        (*session).ask_team.store(ask, Ordering::SeqCst);
    }
}

/// Keeps the next install's signing key and anisette identity in this folder instead
/// of AltLoad's own, for someone else's Apple ID. NULL or "" for AltLoad's own.
#[no_mangle]
pub unsafe extern "C" fn altload_install_session_set_private_folder(
    session: *mut AltLoadInstallSession,
    path: *const c_char,
) {
    if session.is_null() {
        return;
    }
    let path = opt(path, "");
    *(*session).private_folder.lock().unwrap() = (!path.is_empty()).then(|| PathBuf::from(path));
}

/// Saves the app as an IPA here too, the way it's installed: signed. NULL or "" for no.
#[no_mangle]
pub unsafe extern "C" fn altload_install_session_keep_ipa(session: *mut AltLoadInstallSession, path: *const c_char) {
    if !session.is_null() {
        let path = opt(path, "");
        *(*session).keep_ipa.lock().unwrap() = (!path.is_empty()).then(|| PathBuf::from(path));
    }
}

/// Signs the installed app in with the install's own Apple ID, when it's AltLoad,
/// AltStore, SideStore or Catalyst. Off by default. `details` says how it went.
#[no_mangle]
pub unsafe extern "C" fn altload_install_session_give_sign_in(session: *mut AltLoadInstallSession, give: bool) {
    if !session.is_null() {
        (*session).give_sign_in.store(give, Ordering::SeqCst);
    }
}

/// For people who need another VPN to reach Apple: does everything that needs the
/// internet first, and asks (prompt kind 4, {"need":"tunnel"} or {"need":"internet"})
/// whenever the other VPN has to be on. Answer with "go" or "abort". `udid` is this
/// device's, if known: without it there is one switch more. NULL turns it off.
#[no_mangle]
pub unsafe extern "C" fn altload_install_session_pause_for_vpn(session: *mut AltLoadInstallSession, udid: *const c_char) {
    if !session.is_null() {
        *(*session).pause_for_vpn.lock().unwrap() = (!udid.is_null()).then(|| opt(udid, ""));
    }
}

/// JSON about the last successful install on this session:
/// {"team":{id,name,type,kind},"teamNote":…,"entitlements":{…},"signIn":…}, or NULL.
/// signIn is "given", why it couldn't be, or null when the app takes none.
/// Free with `altload_string_free`.
#[no_mangle]
pub unsafe extern "C" fn altload_install_session_details(session: *mut AltLoadInstallSession) -> *mut c_char {
    if session.is_null() {
        return ptr::null_mut();
    }
    match (*session).details.lock().unwrap().as_ref() {
        Some(json) => cstr(json.as_str()),
        None => ptr::null_mut(),
    }
}

/// Blocking. Call it from a background thread. Progress and prompts arrive via
/// the callbacks on that same thread.
#[no_mangle]
pub unsafe extern "C" fn altload_install_session_run(
    session: *mut AltLoadInstallSession,
    config: *const AltLoadInstallConfig,
    progress_cb: AltLoadProgressCb,
    prompt_cb: AltLoadPromptCb,
    ctx: *mut c_void,
    out: *mut AltLoadInstallResult,
) -> i32 {
    if session.is_null() || config.is_null() || out.is_null() {
        return 2;
    }
    *out = AltLoadInstallResult::empty();
    init_once();

    let cfg = match Config::from_raw(&*config) {
        Ok(c) => c,
        Err(e) => {
            (*out).error = cstr(e);
            return 1;
        }
    };

    let session = &*session;
    let (tx, rx) = mpsc::unbounded_channel();
    *session.responder.lock().unwrap() = Some(tx);
    *session.details.lock().unwrap() = None;
    let team_id = session.team_id.lock().unwrap().clone();
    let ask_team = session.ask_team.load(Ordering::SeqCst);
    let private = session.private_folder.lock().unwrap().clone();
    let extras = Extras {
        give_sign_in: session.give_sign_in.load(Ordering::SeqCst),
        pause_for_vpn: session.pause_for_vpn.lock().unwrap().clone(),
        keep_ipa: session.keep_ipa.lock().unwrap().clone(),
        customize: match session.customization() {
            Ok(custom) => custom,
            Err(e) => {
                (*out).error = cstr(e);
                return 1;
            }
        },
        uploading: AtomicBool::new(false),
    };

    let cbs = Callbacks {
        progress: progress_cb,
        prompt: prompt_cb,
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

    let result = crate::block_on(&rt, || async {
        let run = run_install(cfg, team_id, ask_team, extras, cbs, Arc::new(AsyncMutex::new(rx)), &session.cancelled);
        match private {
            Some(dir) => PRIVATE_FOLDER.scope(dir, Box::pin(run)).await,
            None => Box::pin(run).await,
        }
    });
    *session.responder.lock().unwrap() = None;

    match result {
        Ok(done) => {
            *session.details.lock().unwrap() = Some(done.details_json());
            (*out).bundle_id = cstr(done.bundle_id);
            (*out).app_name = cstr(done.app_name);
            (*out).app_version = cstr(done.app_version);
            (*out).udid = cstr(done.udid);
            (*out).team_id = cstr(done.team_id);
            (*out).expiration_unix = done.expiration_unix;
            (*out).certificates = cstr(done.certificates);
            0
        }
        Err(e) => {
            (*out).error = cstr(e);
            1
        }
    }
}

/// Answer the prompt that is currently open.
/// Two-factor prompt: "code:123456", "sms:<id>", "call:<id>", "devices", "resend" or "abort".
/// Certificate prompt: a JSON array of serial numbers to revoke, or "abort".
#[no_mangle]
pub unsafe extern "C" fn altload_install_session_respond(
    session: *mut AltLoadInstallSession,
    response: *const c_char,
) -> i32 {
    if session.is_null() {
        return 2;
    }
    let response = opt(response, "abort");
    match (*session).responder.lock().unwrap().as_ref() {
        Some(tx) if tx.send(response).is_ok() => 0,
        _ => 2,
    }
}

#[no_mangle]
pub unsafe extern "C" fn altload_install_session_cancel(session: *mut AltLoadInstallSession) {
    if session.is_null() {
        return;
    }
    (*session).cancelled.store(true, Ordering::SeqCst);
    // Dropping the sender makes any pending prompt resolve as "abort".
    (*session).responder.lock().unwrap().take();
}

#[no_mangle]
pub unsafe extern "C" fn altload_install_session_free(session: *mut AltLoadInstallSession) {
    if !session.is_null() {
        drop(Box::from_raw(session));
    }
}

#[no_mangle]
pub unsafe extern "C" fn altload_install_result_free(r: *mut AltLoadInstallResult) {
    if r.is_null() {
        return;
    }
    for p in [
        (*r).error,
        (*r).bundle_id,
        (*r).app_name,
        (*r).app_version,
        (*r).udid,
        (*r).team_id,
        (*r).certificates,
    ] {
        if !p.is_null() {
            drop(CString::from_raw(p));
        }
    }
    *r = AltLoadInstallResult::empty();
}

// MARK: - Flow

type Replies = Arc<AsyncMutex<mpsc::UnboundedReceiver<String>>>;

/// What a session can ask of an install beyond its config.
struct Extras {
    give_sign_in: bool,
    pause_for_vpn: Option<String>,
    keep_ipa: Option<PathBuf>,
    customize: Option<customize::Customization>,
    /// The signed app is on its way to the device. From then on the upload stops itself
    /// when cancelled, so nothing is left behind there.
    uploading: AtomicBool,
}

impl AltLoadInstallSession {
    fn customization(&self) -> Result<Option<customize::Customization>, String> {
        let chosen = self.customize.lock().unwrap().clone();
        chosen.map(|(folder, ellekit)| customize::Customization::load(&folder, &ellekit)).transpose()
    }
}

const CANCELLED: &str = "Cancelled.";

/// Runs `work` until the user cancels. Steps that wait on Apple or on a tunnel can take
/// minutes, so Cancel can't wait for the next check between two of them (#72).
async fn until_cancelled<T>(
    is_cancelled: impl Fn() -> bool,
    work: impl std::future::Future<Output = Result<T, String>>,
) -> Result<T, String> {
    let mut work = Box::pin(work);
    loop {
        tokio::select! {
            biased;
            done = &mut work => return done,
            _ = tokio::time::sleep(Duration::from_millis(200)) => if is_cancelled() {
                return Err(CANCELLED.to_string());
            }
        }
    }
}

/// Makes the changes the user chose, and reports what they should know.
async fn customize_app(custom: Option<&customize::Customization>, app: &Path, cbs: Callbacks) -> Result<(), String> {
    let Some(custom) = custom.cloned() else { return Ok(()) };
    cbs.progress("Customizing the app…", -1.0);
    let app = app.to_path_buf();
    let notes = tokio::task::spawn_blocking(move || custom.apply(&app))
        .await
        .map_err(|e| err("Couldn't customize the app", e))??;
    for note in notes {
        cbs.progress(&format!("Warning: {note}"), -1.0);
    }
    Ok(())
}

/// The tunnel an install goes through: already open, or opened once the user has
/// switched to it.
enum Link {
    Open(AdapterHandle, RsdHandshake),
    Later,
}

fn udid_of(handshake: &RsdHandshake) -> Result<String, String> {
    handshake
        .properties
        .get("UniqueDeviceID")
        .and_then(|v| v.as_string())
        .map(str::to_string)
        .ok_or_else(|| "This device didn't report its UDID over RSD.".to_string())
}

/// Waits until the user has the VPN on that the next step needs: "tunnel" or "internet".
async fn switch_vpn(need: &str, cbs: Callbacks, replies: &Replies) -> Result<(), String> {
    cbs.prompt(PROMPT_VPN, &serde_json::json!({ "need": need }).to_string());
    match replies.lock().await.recv().await.as_deref() {
        Some("go") => Ok(()),
        _ => Err("Cancelled.".to_string()),
    }
}

/// The UDID in the pairing file, which altpair and AltLoad put there.
fn udid_in_pairing_file(path: &str) -> Option<String> {
    let record = plist::from_file::<_, plist::Dictionary>(path).ok()?;
    record.get("UDID")?.as_string().filter(|u| !u.is_empty()).map(str::to_string)
}

async fn run_install(
    cfg: Config,
    team_id: Option<String>,
    ask_team: bool,
    extras: Extras,
    cbs: Callbacks,
    replies: Replies,
    cancelled: &AtomicBool,
) -> Result<Installed, String> {
    let check = || {
        if cancelled.load(Ordering::SeqCst) {
            Err("Cancelled.".to_string())
        } else {
            Ok(())
        }
    };

    // The IPA unpacks on a blocking thread while the Apple ID sign-in and the
    // device link run. Only the AltStore keys need the UDID, so they come later.
    let mut unpack = Some({
        let ipa = cfg.ipa_path.clone();
        tokio::task::spawn_blocking(move || unpack_ipa(&ipa))
    });
    let mut work_dir: Option<PathBuf> = None;

    let stop_now = || cancelled.load(Ordering::SeqCst) && !extras.uploading.load(Ordering::SeqCst);
    let result = until_cancelled(stop_now, async {
        // 1. Apple ID and the tunnel to this device, at the same time. A sign-in
        // problem is still reported first and straight away.
        cbs.progress("Signing in to Apple…", -1.0);
        if let Some(known) = &extras.pause_for_vpn {
            // Before the sign-in, so nothing from Apple is left once the user has switched
            // to the tunnel (#33).
            let known = Some(known.clone()).filter(|u| !u.is_empty()).or_else(|| udid_in_pairing_file(&cfg.pairing_file_path));
            let udid = match known {
                Some(udid) => udid,
                None => {
                    switch_vpn("tunnel", cbs, &replies).await?;
                    cbs.progress("Connecting to this device…", -1.0);
                    let udid = udid_of(&open_tunnel(&cfg).await?.1)?;
                    switch_vpn("internet", cbs, &replies).await?;
                    udid
                }
            };
            check()?;
            let mut dev_session = sign_in(&cfg.apple_id, &cfg.password, &cfg.anisette_url, cbs, replies.clone()).await?;
            check()?;
            let team_id = match team_id {
                None if ask_team => Some(ask_for_team(&mut dev_session, cbs, replies.clone()).await?.0.team.team_id),
                team_id => team_id,
            };
            check()?;
            cbs.progress("Preparing the app…", -1.0);
            let handle = unpack.take().ok_or("The IPA unpack was already collected.")?;
            let (work, app_dir) = handle.await.map_err(|e| err("Couldn't unpack the IPA", e))??;
            work_dir = Some(work);
            customize_app(extras.customize.as_ref(), &app_dir, cbs).await?;
            stamp_app(&app_dir, &udid, &cfg.server_id)?;
            return sign_and_install(&cfg, team_id.as_deref(), dev_session, &extras, cbs, replies, &check, &udid, app_dir, Link::Later).await;
        }
        let started = std::time::Instant::now();
        let link = async { (open_tunnel(&cfg).await, std::time::Instant::now()) };
        let signing_in = sign_in(&cfg.apple_id, &cfg.password, &cfg.anisette_url, cbs, replies.clone());
        let mut link = std::pin::pin!(link);
        let mut opened = None;
        let mut signing_in = std::pin::pin!(signing_in);
        let mut dev_session = loop {
            tokio::select! {
                session = &mut signing_in => break session?,
                done = &mut link, if opened.is_none() => opened = Some(done),
            }
        };
        check()?;

        // Asked here, before the tunnel's age is looked at, as this prompt can also
        // leave it idle.
        let team_id = match team_id {
            None if ask_team => {
                let (chosen, _, _) = ask_for_team(&mut dev_session, cbs, replies.clone()).await?;
                check()?;
                Some(chosen.team.team_id)
            }
            team_id => team_id,
        };

        // 2. A tunnel that sat idle through a two-factor or team prompt may be gone, and one
        // that failed early may have been waiting for LocalDevVPN.
        cbs.progress("Connecting to this device…", -1.0);
        let (opened, at) = match opened {
            Some(done) => done,
            None => link.await,
        };
        let fresh = at.elapsed() < Duration::from_secs(20);
        let (adapter, handshake) = match opened {
            Ok(tunnel) if fresh => tunnel,
            Err(e) if fresh || started.elapsed() < Duration::from_secs(20) => return Err(e),
            stale => {
                drop(stale);
                open_tunnel(&cfg).await?
            }
        };
        let udid = udid_of(&handshake)?;
        check()?;

        // 3. Wait for the unpacked IPA and add AltStore's device keys.
        cbs.progress("Preparing the app…", -1.0);
        let handle = unpack.take().ok_or("The IPA unpack was already collected.")?;
        let (work, app_dir) = handle
            .await
            .map_err(|e| err("Couldn't unpack the IPA", e))??;
        work_dir = Some(work);
        customize_app(extras.customize.as_ref(), &app_dir, cbs).await?;
        stamp_app(&app_dir, &udid, &cfg.server_id)?;
        sign_and_install(&cfg, team_id.as_deref(), dev_session, &extras, cbs, replies, &check, &udid, app_dir, Link::Open(adapter, handshake)).await
    })
    .await;

    // If an earlier step ended the run first, wait for the unpack so its temp dir
    // can still be removed.
    if let Some(handle) = unpack.take() {
        if let Ok(Ok((work, _))) = handle.await {
            work_dir = Some(work);
        }
    }
    if let Some(work) = work_dir {
        let _ = std::fs::remove_dir_all(&work);
    }
    result
}

const CERT_NOT_LISTED: &str = "Failed to find certificate after submitting CSR";

/// Errors Apple also gives for a certificate it has only just made.
fn not_ready_yet(error: &str) -> bool {
    !sign_in::session_refused(error)
        && (error.contains(CERT_NOT_LISTED) || slots::no_room(error) || error.contains("Failed to download provisioning profile"))
}

/// Whether Apple lists a certificate for AltLoad's signing key.
async fn has_certificate(dev: &mut DeveloperSession, team: &DeveloperTeam, apple_id: &str) -> bool {
    let Some(modulus) = borrowed::current_modulus(apple_id) else { return false };
    let certs = dev.list_ios_certs(team).await.unwrap_or_default();
    certs
        .iter()
        .filter(|c| c.machine_id.is_some())
        .any(|c| c.cert_content.as_ref().and_then(|der| account::rsa_modulus(der.as_ref())) == Some(modulus.as_slice()))
}

#[allow(clippy::too_many_arguments)]
async fn sign_and_install(
    cfg: &Config,
    team_id: Option<&str>,
    dev_session: DeveloperSession,
    extras: &Extras,
    cbs: Callbacks,
    replies: Replies,
    check: &impl Fn() -> Result<(), String>,
    udid: &str,
    app_dir: PathBuf,
    link: Link,
) -> Result<Installed, String> {
    check()?;

    let cert_replies = replies.clone();
    let revoke_prompt = move |certs: Vec<DevelopmentCertificate>| {
        let replies = cert_replies.clone();
        let json = certs_json(&certs);
        async move {
            cbs.prompt(PROMPT_REVOKE_CERTS, &json);
            let reply = replies.lock().await.recv().await.unwrap_or_default();
            let serials: Vec<String> = serde_json::from_str(&reply).unwrap_or_default();
            Ok::<_, rootcause::Report>(if serials.is_empty() { None } else { Some(serials) })
        }
    };

    // The team every step below uses, so the sideloader's own selection is never asked.
    let mut dev_session = dev_session;
    cbs.progress("Loading your developer teams…", -1.0);
    let (chosen, _, team_note) = choose_team(&mut dev_session, team_id, cbs).await?;
    let team = chosen.team.clone();
    let machine_name = borrowed::machine_name(&mut dev_session, &team, &cfg.apple_id, &cfg.machine_name, cbs).await?;

    // 4. Register this device on the team.
    cbs.progress("Registering this device…", -1.0);
    dev_session
        .ensure_device_registered(&team, &cfg.device_name, udid, None::<DeveloperDeviceType>)
        .await
        .map_err(|e| err("Couldn't register this device", e))?;
    check()?;

    // 4a. The certificate. Once Apple lists it, signing only reuses it, so a hiccup there
    // must never ask to revoke one.
    cbs.progress("Signing…", 0.0);
    let machine_name =
        slots::ensure_certificate(&mut dev_session, &team, &cfg.apple_id, &machine_name, &revoke_prompt, cbs, check).await?;
    check()?;
    let never_revoke = |_: Vec<DevelopmentCertificate>| async { Ok::<Option<Vec<String>>, rootcause::Report>(None) };

    let mut sideloader = SideloaderBuilder::new(dev_session, cfg.apple_id.clone())
        .team_selection(TeamSelection::First)
        .max_certs_behavior(MaxCertsBehavior::Prompt(never_revoke))
        .extensions_behavior(ExtensionsBehaviorSelection::<ExtensionsBehaviorCallbackBox>::Fixed(ExtensionsBehavior::RegisterAll))
        .storage(Box::new(FileStorage::new("signing", Some("AltLoad"))))
        .machine_name(machine_name.clone())
        .delete_app_after_install(false)
        .build();

    // This iPhone's pairing file, for AltStore's Remote AltServer setup. AltStore works
    // without it, so a file that can't be read doesn't stop the install.
    let pairing = pairing_for_altstore(&cfg.pairing_file_path, udid);

    // 4b. isideload only recognises AltStore by its exact bundle ID. AltStore Beta
    // needs the same keys: the certificate (so it refreshes apps with it instead of
    // making a new one) and its app group.
    if bundle_id_of(&app_dir) == ALTSTORE_BETA_BUNDLE_ID {
        cbs.progress("Preparing AltStore Beta…", -1.0);
        let storage = FileStorage::new("signing", Some("AltLoad"));
        let cert = CertificateIdentity::retrieve(
            &machine_name,
            &cfg.apple_id,
            sideloader.get_dev_session(),
            &team,
            &storage,
            &MaxCertsBehavior::Prompt(never_revoke),
        )
        .await
        .map_err(|e| err("Couldn't get a signing certificate", e))?;
        inject_store_keys(&app_dir, ALTSTORE_BETA_BUNDLE_ID, &team.team_id, &cert).await?;
        if let Some(pairing) = pairing.as_deref() {
            seal_pairing_file(&app_dir, &cert, pairing)?;
        }
        check()?;
    }

    // 4c. Capabilities the user switched on. Enabled on the App ID before signing,
    // so the provisioning profile sign_app downloads grants their entitlements.
    if !cfg.capabilities.is_empty() {
        cbs.progress("Enabling entitlements…", -1.0);
        enable_capabilities(sideloader.get_dev_session(), &team, &app_dir, &cfg.capabilities).await?;
        check()?;
    }

    // 4d. The app's way of taking the sign-in. It installs without it too.
    let takes_sign_in = match extras.give_sign_in {
        true => signin::prepare(&app_dir),
        false => Ok(false),
    };

    // 5. Certificates, App IDs, profiles, signing.
    cbs.progress("Signing…", 0.0);
    if cfg.extensions == ExtensionsMode::Remove {
        remove_extensions(&app_dir)?;
    }
    // Apple can need a moment to list a new certificate and make profiles for it. Nothing
    // in the app has changed by then, so signing simply starts over.
    let mut waits = [2, 4, 6].into_iter();
    let signed_dir = loop {
        let signing = if cfg.extensions == ExtensionsMode::MainProfile {
            let storage = FileStorage::new("signing", Some("AltLoad"));
            sign_with_main_profile(
                sideloader.get_dev_session(),
                &team,
                &cfg.apple_id,
                &machine_name,
                &storage,
                &MaxCertsBehavior::Prompt(never_revoke),
                app_dir.clone(),
                udid,
                pairing.as_deref(),
                cbs,
            )
            .await
        } else {
            let sign_progress = move |f: f32| {
                cbs.progress("Signing…", f64::from(f).clamp(0.0, 1.0));
                std::future::ready(())
            };
            sideloader
                // AltLoad is AltStore's AltServer itself, but AltStore also gets the pairing
                // file, so its Remote AltServer setup has one and skips pairing. isideload
                // only uses it for AltStore. The UDID matches the ALTDeviceID we wrote.
                .sign_app(app_dir.clone(), Some(team.clone()), false, Some(sign_progress), pairing.as_deref(), Some(udid))
                .await
                .map(|signed| signed.0)
                .map_err(|e| err("Signing failed", e))
        };
        let failed = match signing {
            Ok(dir) => break dir,
            Err(e) => e,
        };
        check()?;
        let wait = match waits.next() {
            Some(wait) if not_ready_yet(&failed) => wait,
            _ if failed.contains("available app IDs") => return Err(with_next_free(failed, sideloader.get_dev_session(), &team).await),
            _ => return Err(failed),
        };
        cbs.progress(&format!("Note: Apple isn't ready yet, trying again in {wait} s: {failed}"), -1.0);
        tokio::time::sleep(Duration::from_secs(wait)).await;
        check()?;
        if (failed.contains(CERT_NOT_LISTED) || slots::no_room(&failed)) && !has_certificate(sideloader.get_dev_session(), &team, &cfg.apple_id).await {
            // Signing now would ask for one more certificate, and maybe to revoke another.
            let mut listed = false;
            for _ in 0..5 {
                tokio::time::sleep(Duration::from_secs(3)).await;
                check()?;
                listed = has_certificate(sideloader.get_dev_session(), &team, &cfg.apple_id).await;
                if listed {
                    break;
                }
            }
            if !listed {
                return Err(failed);
            }
        }
    };
    check()?;

    // 5a. What the app's own sign-in needs, while the internet is surely there.
    let takes_sign_in = match takes_sign_in {
        Ok(true) => {
            // Only looked up: a hiccup here must never make another certificate.
            let cert = account::export_certificate(sideloader.get_dev_session(), &team, &cfg.apple_id).await;
            let bundle_id = bundle_id_of(&signed_dir);
            Ok(Some(
                signin::gather(sideloader.get_dev_session(), &chosen, cert, &bundle_id, &cfg.apple_id, &cfg.password, cbs).await,
            ))
        }
        Ok(false) => Ok(None),
        Err(e) => Err(e),
    };
    check()?;

    // 5b. Signed once more when the user changed the entitlements or hides the profile.
    let mut installed = read_installed(&signed_dir);
    let mut profiles = Vec::new();
    if let Some(custom) = extras.customize.as_ref().filter(|c| c.changes_signing()) {
        let cert = account::export_certificate(sideloader.get_dev_session(), &team, &cfg.apple_id).await?;
        let p12 = cert.as_p12("altload").await.map_err(|e| err("Couldn't export the certificate", e))?;
        let (custom, dir) = (custom.clone(), signed_dir.clone());
        profiles = tokio::task::spawn_blocking(move || cert_sign::sign_again(&dir, &p12, "altload", &custom))
            .await
            .map_err(|e| err("Signing failed", e))??;
    }
    check()?;

    // 5c. A copy for the user. The install goes on without it.
    if let Some(to) = extras.keep_ipa.clone() {
        cbs.progress("Saving the signed IPA…", -1.0);
        let dir = signed_dir.clone();
        let saved = tokio::task::spawn_blocking(move || upload::pack(&dir, &to)).await;
        if let Err(e) = saved.unwrap_or_else(|e| Err(e.to_string())) {
            cbs.progress(&format!("Warning: The signed IPA couldn't be saved: {e}"), -1.0);
        }
        check()?;
    }

    // 6. AFC upload + installation_proxy, through the tunnel.
    let (mut adapter, mut handshake) = match link {
        Link::Open(adapter, handshake) => (adapter, handshake),
        Link::Later => {
            switch_vpn("tunnel", cbs, &replies).await?;
            cbs.progress("Connecting to this device…", -1.0);
            let (adapter, handshake) = open_tunnel(cfg).await?;
            if !udid_of(&handshake)?.eq_ignore_ascii_case(udid) {
                return Err("The app was signed for another device. Pair this one again, then try once more.".into());
            }
            (adapter, handshake)
        }
    };
    cert_sign::install_profiles(&mut adapter, &mut handshake, profiles).await?;
    check()?;
    extras.uploading.store(true, Ordering::SeqCst);
    cbs.progress("Installing…", 0.0);
    install_signed(
        &mut adapter,
        &mut handshake,
        &signed_dir,
        |f| cbs.progress("Installing…", f.clamp(0.0, 1.0)),
        |why| cbs.progress(why, -1.0),
        check,
    )
    .await?;
    extras.uploading.store(false, Ordering::SeqCst);

    installed.udid = udid.to_string();
    if installed.team_id.is_empty() {
        installed.team_id = team.team_id.clone();
    }
    installed.team = chosen.json();
    installed.team_note = team_note;
    installed.sign_in = match takes_sign_in {
        Ok(None) => None,
        Ok(Some(sign_in)) => {
            cbs.progress("Signing the app in…", -1.0);
            let given = signin::hand_over(&mut adapter, &mut handshake, &installed.bundle_id, &sign_in).await;
            Some(given.map_or_else(|e| e, |()| "given".to_string()))
        }
        Err(e) => Some(e),
    };
    Ok(installed)
}

/// Adds when the next App ID frees up to the error about having none left.
async fn with_next_free(failed: String, dev: &mut DeveloperSession, team: &DeveloperTeam) -> String {
    let Ok(listed) = dev.list_app_ids(team, None::<DeveloperDeviceType>).await else { return failed };
    let now = SystemTime::now();
    let next = listed.app_ids.into_iter().filter_map(|a| a.expiration_date).filter(|d| SystemTime::from(*d) > now).min_by_key(|d| SystemTime::from(*d));
    match next {
        // 2026-12-27T10:00:00Z: the day is enough.
        Some(date) => format!("{failed}\nThe next App ID frees up on {}.", date.to_xml_format().chars().take(10).collect::<String>()),
        None => failed,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn cancelling_ends_a_step_that_hangs() {
        let cancelled = AtomicBool::new(false);
        let hang = async {
            cancelled.store(true, Ordering::SeqCst);
            std::future::pending::<Result<(), String>>().await
        };
        assert_eq!(until_cancelled(|| cancelled.load(Ordering::SeqCst), hang).await.unwrap_err(), CANCELLED);
        // What's done is done, also when the cancel came meanwhile.
        assert_eq!(until_cancelled(|| true, async { Ok(1) }).await, Ok(1));
    }

    #[test]
    fn only_a_new_certificates_errors_are_tried_again() {
        assert!(not_ready_yet("Signing failed: \n ● Failed to download provisioning profile\n ● Developer error 35: none"));
        assert!(not_ready_yet("Signing failed: \n ● Failed to find certificate after submitting CSR"));
        assert!(not_ready_yet("Signing failed: \n ● Developer error 7460: Maximum number of certificates reached"));
        assert!(!not_ready_yet("Signing failed: Not enough available app IDs. 2 are required"));
        assert!(!not_ready_yet("● Failed to download provisioning profile ● Developer error 1100: Your session has expired"));
    }
}
