// The RemotePairing tunnel from this iPhone to itself, through LocalDevVPN.

use super::*;

use idevice::core_device_proxy::CoreDeviceProxy;
use idevice::heartbeat::HeartbeatClient;
use idevice::pairing_file::PairingFile;
use idevice::provider::TcpProvider;
use idevice::IdeviceService;

pub(super) async fn open_tunnel(cfg: &Config) -> Result<(AdapterHandle, RsdHandshake), String> {
    open_tunnel_to(&cfg.pairing_file_path, &cfg.host_name, &cfg.endpoints).await
}

type Tunnel = (AdapterHandle, RsdHandshake);

/// The tunnel kept open for mobile data (`altload_keep_tunnel`), with the pairing file
/// it was opened with.
static KEPT: AsyncMutex<Option<(String, Tunnel)>> = AsyncMutex::const_new(None);

/// Where the kept tunnel's background work runs. Each call has a runtime of its own,
/// which would take the tunnel down with it.
fn kept_runtime() -> Result<&'static tokio::runtime::Runtime, String> {
    static RT: std::sync::OnceLock<Option<tokio::runtime::Runtime>> = std::sync::OnceLock::new();
    RT.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread().worker_threads(2).thread_stack_size(8 * 1024 * 1024).enable_all().build().ok()
    })
    .as_ref()
    .ok_or_else(|| "failed to start runtime".to_string())
}

/// True when a new connection still gets through the tunnel.
async fn answers((adapter, handshake): &Tunnel) -> bool {
    let Some(service) = handshake.services.values().next() else { return false };
    let mut adapter = adapter.clone();
    matches!(tokio::time::timeout(Duration::from_secs(4), adapter.connect(service.port)).await, Ok(Ok(_)))
}

/// The kept tunnel, if it was opened with this pairing file and still answers.
async fn kept(pairing_file_path: &str) -> Option<Tunnel> {
    let mut slot = KEPT.lock().await;
    let (path, tunnel) = slot.as_ref()?;
    if path != pairing_file_path {
        return None;
    }
    if answers(tunnel).await {
        return Some(tunnel.clone());
    }
    *slot = None;
    None
}

/// Opens a tunnel (from config, as `altload_device_run` does) that later calls reuse
/// until `altload_drop_tunnel` or until it stops answering. On mobile data iOS only
/// takes new ones in Airplane Mode, but one opened then lives on. Blocking.
/// Returns 0, or 1 with an error message in `*out_error`.
#[no_mangle]
pub unsafe extern "C" fn altload_keep_tunnel(config: *const AltLoadInstallConfig, out_error: *mut *mut c_char) -> i32 {
    if config.is_null() || out_error.is_null() {
        return 2;
    }
    *out_error = ptr::null_mut();
    init_once();
    let target = device::device_target(&*config);
    let result = target.and_then(|(pairing, host_name, endpoints)| {
        let rt = kept_runtime()?;
        crate::block_on(rt, || async move {
            *KEPT.lock().await = None;
            let path = pairing.clone();
            // Spawned, so its connections belong to the runtime that stays.
            let tunnel = rt
                .spawn(async move { open_new_tunnel(&pairing, &host_name, &endpoints).await })
                .await
                .map_err(|e| err("AltLoad hit an internal error", e))??;
            *KEPT.lock().await = Some((path, tunnel));
            Ok(())
        })
    });
    match result {
        Ok(()) => 0,
        Err(e) => {
            *out_error = cstr(e);
            1
        }
    }
}

/// True when a kept tunnel opened with this pairing file still answers. Blocking (4 s at most).
#[no_mangle]
pub unsafe extern "C" fn altload_tunnel_is_kept(pairing_file_path: *const c_char) -> bool {
    let path = opt(pairing_file_path, "");
    let Ok(rt) = kept_runtime() else { return false };
    crate::block_on(rt, || async { Ok(kept(&path).await.is_some()) }).unwrap_or(false)
}

/// Closes the kept tunnel once nothing uses it.
#[no_mangle]
pub extern "C" fn altload_drop_tunnel() {
    if let Ok(rt) = kept_runtime() {
        let _ = crate::block_on(rt, || async {
            *KEPT.lock().await = None;
            Ok(())
        });
    }
}

/// The lockdown record in a pairing file made with a computer. Some tools leave out
/// the Wi-Fi address, which idevice requires but a connection over LocalDevVPN never
/// uses, so a placeholder is put in before giving up on the file.
fn lockdown_record(bytes: &[u8]) -> Option<PairingFile> {
    if let Ok(record) = PairingFile::from_bytes(bytes) {
        return Some(record);
    }
    let mut dict: plist::Dictionary = plist::from_bytes(bytes).ok()?;
    if dict.contains_key("WiFiMACAddress") {
        return None;
    }
    dict.insert("WiFiMACAddress".into(), plist::Value::String("00:00:00:00:00:00".into()));
    let mut fixed = Vec::new();
    plist::to_writer_xml(&mut fixed, &dict).ok()?;
    PairingFile::from_bytes(&fixed).ok()
}

/// Says in plain words why a pairing file can't be used, instead of the parser's
/// "io on plist".
pub(super) fn pairing_file_problem(bytes: &[u8]) -> String {
    const AGAIN: &str = "Pair again in Tools › Pair (iOS 27 or later), or make a new pairing file with a computer and import it.";
    if bytes.iter().all(|b| b.is_ascii_whitespace()) {
        return format!("The pairing file is empty. {AGAIN}");
    }
    let Ok(dict) = plist::from_bytes::<plist::Dictionary>(bytes) else {
        return format!("The pairing file isn't a pairing file AltLoad can read (it's not a property list). {AGAIN}");
    };
    let remote = ["public_key", "private_key", "identifier"];
    let lockdown = ["DeviceCertificate", "HostCertificate", "HostPrivateKey", "RootCertificate", "RootPrivateKey", "HostID", "SystemBUID"];
    let has_any = |keys: &[&str]| keys.iter().any(|k| dict.contains_key(*k));
    let missing = |keys: &[&str]| keys.iter().filter(|k| !dict.contains_key(**k)).copied().collect::<Vec<_>>().join(", ");
    if has_any(&lockdown) {
        let gone = missing(&lockdown);
        if !gone.is_empty() {
            return format!("The pairing file is missing {gone}. {AGAIN}");
        }
        return format!("The pairing file's certificates or keys couldn't be read. {AGAIN}");
    }
    if has_any(&remote) {
        let gone = missing(&remote);
        if !gone.is_empty() {
            return format!("The pairing file is missing {gone}. {AGAIN}");
        }
        return format!("The pairing file's keys couldn't be read. {AGAIN}");
    }
    format!("This file has no pairing in it. {AGAIN}")
}

pub(super) async fn open_tunnel_to(
    pairing_file_path: &str,
    host_name: &str,
    endpoints: &[Endpoint],
) -> Result<Tunnel, String> {
    if let Some(tunnel) = kept(pairing_file_path).await {
        return Ok(tunnel);
    }
    open_new_tunnel(pairing_file_path, host_name, endpoints).await
}

async fn open_new_tunnel(
    pairing_file_path: &str,
    host_name: &str,
    endpoints: &[Endpoint],
) -> Result<(AdapterHandle, RsdHandshake), String> {
    let bytes = tokio::fs::read(pairing_file_path)
        .await
        .map_err(|e| err("Couldn't read the pairing file", e))?;
    // A file made with a computer can also (or only) hold a lockdown record.
    let lockdown = lockdown_record(&bytes);
    // It then connects without a VPN, on Wi-Fi or with Personal Hotspot on.
    if let (Some(record), Some(address)) = (&lockdown, super::direct::local_address()) {
        if super::direct::worth_trying(address) {
            let direct = connect_direct(address, record, host_name).await;
            super::direct::note(address, direct.is_ok());
            if let Ok(tunnel) = direct {
                return Ok(tunnel);
            }
        }
    }
    let mut rpf = match RpPairingFile::from_bytes(&bytes) {
        Ok(rpf) => rpf,
        Err(_) => {
            let (Some(record), Some(ep)) = (&lockdown, endpoints.first()) else {
                return Err(pairing_file_problem(&bytes));
            };
            return connect_lockdown(&ep.host, record, host_name)
                .await
                .map_err(|e| format!("Couldn't open a tunnel to this device ({e}).\n\n{TUNNEL_STEPS}"));
        }
    };

    // Try advertisements that prove they belong to the paired device first.
    let mut endpoints = endpoints.to_vec();
    if let Some(irk) = rpf.alt_irk().map(<[u8]>::to_vec) {
        endpoints.sort_by_key(|ep| !PeerDevice::validate_auth_tag(&irk, &ep.identifier, &ep.auth_tag));
    }
    if endpoints.is_empty() {
        return Err("No address to reach this iPhone was given.".into());
    }

    // A port a scan found earlier goes first.
    if let Some((port, first)) = endpoints.first().and_then(|ep| Some((remembered_port(&ep.host)?, ep.clone()))) {
        if !endpoints.iter().any(|ep| ep.port == port) && !is_own(&first.host, port) {
            endpoints.insert(0, Endpoint { port, identifier: String::new(), auth_tag: String::new(), ..first });
        }
    }

    // The second connection (to the tunnel port remotepairingd just opened) sometimes
    // stalls right after LocalDevVPN connects. Starting over with a fresh listener
    // usually gets through, so try a few rounds before giving up.
    const ATTEMPTS: u32 = 3;
    let mut last_error = String::new();
    let mut reached_service = false;
    let mut scanned = false;
    // What the search found, kept apart so a later refusal can't hide it.
    let mut scan_result = String::new();
    let mut lockdown_error = String::new();
    for attempt in 1..=ATTEMPTS {
        for ep in &endpoints {
            // AltLoad's own listener would answer there instead of remotepairingd.
            if is_own(&ep.host, ep.port) {
                continue;
            }
            match connect_endpoint(ep, host_name, &mut rpf).await {
                Ok(tunnel) => return Ok(tunnel),
                Err(e) => {
                    // A rejected pairing file won't fix itself; stop right away.
                    if e.contains("no longer accepts the pairing file") {
                        if let Some(record) = &lockdown {
                            if let Ok(tunnel) = connect_lockdown(&ep.host, record, host_name).await {
                                return Ok(tunnel);
                            }
                        }
                        return Err(format!("Couldn't open a tunnel to this device ({e}).\n\n{REPAIR_STEPS}"));
                    }
                    reached_service |= past_pair_verify(&e);
                    // Keep the most telling error: a refused port only means nothing listens there.
                    let refused = e.contains("refused");
                    if !refused || last_error.is_empty() || last_error.contains("refused") {
                        last_error = format!("{}:{}: {e}", ep.host, ep.port);
                    }
                }
            }
        }

        // Below iOS 26.4 lockdownd answers on its one fixed port, with no second
        // connection that could stall.
        if let (Some(record), Some(first)) = (&lockdown, endpoints.first()) {
            match connect_lockdown(&first.host, record, host_name).await {
                Ok(tunnel) => return Ok(tunnel),
                Err(e) => lockdown_error = format!("; lockdown: {e}"),
            }
        }

        // remotepairingd takes whatever port is free when it starts. If none of the
        // given ports led to it, look for it on the rest of the iPhone's ports once.
        if !reached_service && !scanned {
            scanned = true;
            if let Some(first) = endpoints.first() {
                let tried: Vec<u16> = endpoints.iter().map(|ep| ep.port).collect();
                match scan_for_pairing_service(first, &tried, host_name, &mut rpf).await {
                    Ok(Scan::Tunnel(tunnel)) => return Ok(tunnel),
                    // Found, but the tunnel stalled: the next tries go straight there.
                    Ok(Scan::Stalled { port, error }) => {
                        last_error = format!("{}:{port}: {error}", first.host);
                        reached_service = true;
                        let found = Endpoint { port, identifier: String::new(), auth_tag: String::new(), ..first.clone() };
                        endpoints.insert(0, found);
                    }
                    Ok(Scan::Nothing { open }) => scan_result = nothing_found(&open),
                    Err(e) => {
                        let steps = if e.contains("no longer accepts the pairing file") { REPAIR_STEPS } else { TUNNEL_STEPS };
                        return Err(format!("Couldn't open a tunnel to this device ({e}).\n\n{steps}"));
                    }
                }
            }
        }

        if attempt < ATTEMPTS {
            tokio::time::sleep(Duration::from_millis(1500 * attempt as u64)).await;
        }
    }
    let other_app = if crate::loopback::held_by_another_app() { OTHER_APP } else { "" };
    Err(format!(
        "Couldn't open a tunnel to this device after {ATTEMPTS} tries ({last_error}{scan_result}{lockdown_error}).\n\n{other_app}{TUNNEL_STEPS}"
    ))
}

/// The end of the error when the search found nothing, with what the open ports said,
/// so a problem report tells a closed service from one that answers oddly.
fn nothing_found(open: &[(u16, String)]) -> String {
    let mut text = format!(
        "; nothing answered as the pairing service on the other ports {}–{}",
        SCAN_PORTS.start(),
        SCAN_PORTS.end()
    );
    if open.is_empty() {
        text.push_str(", and none of them is open");
    } else {
        let shown: Vec<String> = open.iter().take(4).map(|(port, e)| format!("{port}: {e}")).collect();
        text.push_str(&format!(" ({} open; {})", open.len(), shown.join(", ")));
    }
    text
}

/// Only one app can answer the tunnel. One iOS has suspended keeps the port and doesn't.
const OTHER_APP: &str = "Another app, such as SideStore, is answering the AltLoad tunnel, so AltLoad can't. Close that app from the app switcher first, then try again.\n\n";

/// What to try, in order, when the tunnel can't be opened.
const TUNNEL_STEPS: &str = "Try these in order:\n\
    1. In WireGuard, turn AltLoad off and on again (or LocalDevVPN, if you use that), then try again.\n\
    2. Turn off any other VPN, proxy or DNS-filter app.\n\
    3. Check that Developer Mode is on (Settings › Privacy & Security).\n\
    4. Close AltLoad from the app switcher and open it again.\n\
    5. If it still fails, create a new pairing file in the Pair tab.\n\
    6. On mobile data, AltLoad has to connect in Airplane Mode first. Start again and follow its steps.";

/// What to try when the iPhone rejects the pairing file.
const REPAIR_STEPS: &str = "Try these in order:\n\
    1. Create a new pairing file in the Pair tab.\n\
    2. If Pair with AltLoad doesn't show up, restart the iPhone and try again.\n\
    3. Or make one on a computer (iloader, for example) and import it.";

/// Where a scan last found remotepairingd, and on which host. Also kept in a file, as
/// altpair is a new process every time. remotepairingd takes another port after a
/// restart; the old one is then refused at once and the usual search goes on.
static SCANNED_PORT: Mutex<Option<(String, u16)>> = Mutex::new(None);

/// For addresses that always mean this iPhone: another one's port says nothing here.
const THIS_IPHONE: [&str; 1] = ["10.7.0.1"];
const PORT_KEY: &str = "port";

/// Ports AltLoad itself listens on: the pairing host and AltServer's Wi-Fi listener.
/// iOS hands those out from the same range as remotepairingd's, and through
/// LocalDevVPN they are on this iPhone too, so trying one would talk to AltLoad.
static OWN_PORTS: Mutex<Vec<u16>> = Mutex::new(Vec::new());

/// Marks a port as AltLoad's own while it listens there.
pub(crate) fn set_own_port(port: u16, listening: bool) {
    let mut ports = OWN_PORTS.lock().unwrap();
    if listening {
        if port != 0 && !ports.contains(&port) {
            ports.push(port);
        }
    } else {
        ports.retain(|p| *p != port);
    }
}

/// Tells the core that the app listens on `port` (`listening` true) or has stopped,
/// so the search for remotepairingd leaves that port alone.
#[no_mangle]
pub extern "C" fn altload_set_own_port(port: u16, listening: bool) {
    set_own_port(port, listening);
}

/// Whether `host:port` is one of AltLoad's own listeners on this iPhone.
fn is_own(host: &str, port: u16) -> bool {
    THIS_IPHONE.contains(&host) && OWN_PORTS.lock().unwrap().contains(&port)
}

fn port_storage() -> FileStorage {
    FileStorage::new("tunnel", None)
}

fn remember_port(host: &str, port: u16) {
    *SCANNED_PORT.lock().unwrap() = Some((host.to_string(), port));
    if THIS_IPHONE.contains(&host) {
        let _ = port_storage().store(PORT_KEY, &port.to_string());
    }
}

fn remembered_port(host: &str) -> Option<u16> {
    if let Some((known, port)) = &*SCANNED_PORT.lock().unwrap() {
        if known == host {
            return Some(*port);
        }
    }
    if !THIS_IPHONE.contains(&host) {
        return None;
    }
    let port = port_storage().retrieve(PORT_KEY).ok().flatten().and_then(|p| saved_port(&p))?;
    Some(port)
}

/// Only ports the scan itself could have found.
fn saved_port(text: &str) -> Option<u16> {
    text.trim().parse().ok().filter(|p| SCAN_PORTS.contains(p))
}

/// Held while a tunnel is being set up. Each FFI call runs its own runtime, and a
/// tokio mutex works across runtimes.
static HANDSHAKE: AsyncMutex<()> = AsyncMutex::const_new(());

/// Longest one tunnel setup may take (the timed steps alone add up to about 25 s).
const HANDSHAKE_LIMIT: Duration = Duration::from_secs(45);

/// Longest a caller waits for another setup to finish before it gives up.
const HANDSHAKE_WAIT: Duration = Duration::from_secs(2 * 45 + 10);

/// iOS hands out ports for its services from this range.
const SCAN_PORTS: std::ops::RangeInclusive<u16> = 49152..=65535;

/// lockdownd: open, but never the pairing service.
const NOT_PAIRING: [u16; 1] = [62078];

/// True when an error from `connect_endpoint` came after pair-verify succeeded,
/// so the port really was remotepairingd.
fn past_pair_verify(e: &str) -> bool {
    ["tunnel listener", "tunnel connect", "tunnel setup", "TLS-PSK", "tunnel client", "tunnel server", "RSD"]
        .iter()
        .any(|step| e.contains(step))
}

/// What `scan_for_pairing_service` found.
enum Scan {
    Tunnel(Tunnel),
    /// The pairing service is on `port`, but the tunnel after it didn't open.
    Stalled { port: u16, error: String },
    /// None of the open ports is the pairing service; what each of them said.
    Nothing { open: Vec<(u16, String)> },
}

/// Knocks on every port in `SCAN_PORTS` (32 at a time; a closed one refuses at
/// once), then tries the pairing handshake on each one that's open.
async fn scan_for_pairing_service(
    like: &Endpoint,
    tried: &[u16],
    host_name: &str,
    rpf: &mut RpPairingFile,
) -> Result<Scan, String> {
    let ip = match tokio::net::lookup_host((like.host.as_str(), 0)).await.ok().and_then(|mut a| a.next()) {
        Some(addr) => addr.ip(),
        None => return Ok(Scan::Nothing { open: Vec::new() }),
    };

    // Not even a knock on AltLoad's own listeners: connecting to the pairing host
    // while it waits for the iPhone would end that pairing.
    let mut skip = tried.to_vec();
    if THIS_IPHONE.contains(&like.host.as_str()) {
        skip.extend(OWN_PORTS.lock().unwrap().iter().copied());
    }
    let mut answers = Vec::new();
    for port in open_ports(ip, &skip).await {
        let ep = Endpoint { port, identifier: String::new(), auth_tag: String::new(), ..like.clone() };
        match connect_endpoint(&ep, host_name, rpf).await {
            Ok(tunnel) => {
                remember_port(&like.host, port);
                return Ok(Scan::Tunnel(tunnel));
            }
            Err(e) if e.contains("no longer accepts the pairing file") => return Err(e),
            Err(error) if past_pair_verify(&error) => {
                remember_port(&like.host, port);
                return Ok(Scan::Stalled { port, error });
            }
            Err(error) => answers.push((port, error)),
        }
    }
    Ok(Scan::Nothing { open: answers })
}

/// The ports in `SCAN_PORTS` that accept a connection, skipping `tried` and
/// lockdownd. Knocks on 32 at a time; a closed port refuses at once.
async fn open_ports(ip: std::net::IpAddr, tried: &[u16]) -> Vec<u16> {
    let mut open: Vec<u16> = Vec::new();
    let mut ports = SCAN_PORTS.filter(|p| !tried.contains(p) && !NOT_PAIRING.contains(p));
    let mut tasks = tokio::task::JoinSet::new();
    let knock = async {
        loop {
            while tasks.len() < 32 {
                let Some(port) = ports.next() else { break };
                tasks.spawn(async move {
                    let addr = SocketAddr::new(ip, port);
                    match tokio::time::timeout(Duration::from_millis(1500), TcpStream::connect(addr)).await {
                        Ok(Ok(_)) => Some(port),
                        _ => None,
                    }
                });
            }
            match tasks.join_next().await {
                Some(Ok(Some(port))) => open.push(port),
                Some(_) => {}
                None => break,
            }
        }
    };
    // A tunnel that drops packets instead of refusing them would make this slow; cap it.
    let _ = tokio::time::timeout(Duration::from_secs(60), knock).await;
    tasks.abort_all();
    open.sort_unstable();

    open
}

#[cfg(test)]
mod scan_tests {
    use super::*;

    #[tokio::test]
    async fn scan_never_knocks_on_own_ports() {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let port = listener.local_addr().unwrap().port();
        if !SCAN_PORTS.contains(&port) {
            return;
        }
        let ip: std::net::IpAddr = "127.0.0.1".parse().unwrap();
        assert!(open_ports(ip, &[]).await.contains(&port));
        assert!(!open_ports(ip, &[port]).await.contains(&port));
    }

    #[test]
    fn own_ports_are_skipped_on_this_iphone_only() {
        set_own_port(50001, true);
        assert!(is_own("10.7.0.1", 50001));
        assert!(!is_own("192.168.1.20", 50001));
        set_own_port(50001, false);
        assert!(!is_own("10.7.0.1", 50001));
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn finds_an_open_port_quickly() {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let port = listener.local_addr().unwrap().port();
        assert!(SCAN_PORTS.contains(&port), "the OS gave a port outside the scan range: {port}");
        tokio::spawn(async move { loop { let _ = listener.accept().await; } });
        let started = std::time::Instant::now();
        let open = open_ports("127.0.0.1".parse().unwrap(), &[]).await;
        println!("scanned in {:?}, open: {open:?}", started.elapsed());
        assert!(open.contains(&port));
        assert!(started.elapsed() < Duration::from_secs(30));
    }

    #[test]
    fn the_error_says_what_the_open_ports_answered() {
        assert!(nothing_found(&[]).contains("none of them is open"));
        // altpair goes by these words.
        assert!(nothing_found(&[]).contains("nothing answered"));
        let some = nothing_found(&[(50000, "pair-verify timed out".into()), (50001, "refused".into())]);
        assert!(some.contains("2 open; 50000: pair-verify timed out, 50001: refused"), "{some}");
    }

    #[test]
    fn a_saved_port_is_checked() {
        assert_eq!(saved_port("49200\n"), Some(49200));
        assert_eq!(saved_port("80"), None);
        assert_eq!(saved_port("99999"), None);
        assert_eq!(saved_port(""), None);
    }

    #[test]
    fn knows_which_errors_reached_the_service() {
        assert!(past_pair_verify("tunnel connect timed out"));
        assert!(past_pair_verify("RSD handshake: oops"));
        assert!(!past_pair_verify("Connection refused (os error 61)"));
        assert!(!past_pair_verify("pair-verify timed out"));
    }
}

pub(super) async fn connect_endpoint(
    ep: &Endpoint,
    host_name: &str,
    rpf: &mut RpPairingFile,
) -> Result<(AdapterHandle, RsdHandshake), String> {
    // One handshake at a time: when an install and the JIT tab open tunnels together,
    // their pair-verify and listener steps interleave on remotepairingd and both stall.
    // The whole setup is time-limited so a stuck step can't hold the lock for good.
    // The WireGuard route needs AltLoad's end of the tunnel up before the first
    // packet. Already running is the usual case; LocalDevVPN users don't need it,
    // and a taken port means another copy (iSH) answers, so errors are ignored.
    let _ = crate::loopback::start();
    let _turn = match tokio::time::timeout(HANDSHAKE_WAIT, HANDSHAKE.lock()).await {
        Ok(guard) => guard,
        Err(_) => return Err("timed out waiting for another connection to this device. Wait a moment and try again; if it keeps happening, close AltLoad from the app switcher and open it again".into()),
    };
    match tokio::time::timeout(HANDSHAKE_LIMIT, connect_endpoint_locked(ep, host_name, rpf)).await {
        Ok(result) => result,
        Err(_) => Err("tunnel setup timed out".into()),
    }
}

/// The tunnel through lockdownd and CoreDeviceProxy, with a computer-made pairing
/// record. iOS allows it over the network once "EnableWifiDebugging" was set over
/// USB, which iloader and Xcode do. From iOS 26.4 lockdownd hangs up on connections
/// that come through a loopback VPN, so there it only fails, at once.
async fn connect_lockdown(
    host: &str,
    record: &PairingFile,
    host_name: &str,
) -> Result<(AdapterHandle, RsdHandshake), String> {
    let addr = host.parse().map_err(|e| err("address", e))?;
    let provider = TcpProvider { addr, scope_id: None, pairing_file: record.clone(), label: host_name.to_string() };
    connect_core_device(provider, Duration::from_secs(20)).await
}

/// The same tunnel from this iPhone's own address, with no VPN (direct.rs).
async fn connect_direct(
    address: std::net::Ipv4Addr,
    record: &PairingFile,
    host_name: &str,
) -> Result<(AdapterHandle, RsdHandshake), String> {
    let provider = super::direct::DirectProvider { address, pairing_file: record.clone(), label: host_name.to_string() };
    connect_core_device(provider, Duration::from_secs(8)).await
}

async fn connect_core_device(
    provider: impl idevice::provider::IdeviceProvider + 'static,
    limit: Duration,
) -> Result<(AdapterHandle, RsdHandshake), String> {
    let _turn = tokio::time::timeout(HANDSHAKE_WAIT, HANDSHAKE.lock())
        .await
        .map_err(|_| "timed out waiting for another connection to this device".to_string())?;
    let connect = async {
        // iOS closes what's opened this way unless its heartbeat is answered.
        let mut heartbeat = HeartbeatClient::connect(&provider).await.map_err(|e| err("lockdown", e))?;
        tokio::spawn(async move {
            let mut interval = 15;
            while let Ok(next) = heartbeat.get_marco(interval).await {
                interval = next + 5;
                if heartbeat.send_polo().await.is_err() {
                    break;
                }
            }
        });
        let proxy = CoreDeviceProxy::connect(&provider).await.map_err(|e| err("lockdown", e))?;
        let rsd_port = proxy.tunnel_info().server_rsd_port;
        let adapter = proxy.create_software_tunnel().map_err(|e| err("lockdown tunnel", e))?;
        let mut adapter = adapter.to_async_handle();
        let stream = adapter.connect(rsd_port).await.map_err(|e| err("RSD connect", e))?;
        let handshake = RsdHandshake::new(stream).await.map_err(|e| err("RSD handshake", e))?;
        Ok((adapter, handshake))
    };
    tokio::time::timeout(limit, connect)
        .await
        .unwrap_or_else(|_| Err("timed out".into()))
}

async fn connect_endpoint_locked(
    ep: &Endpoint,
    host_name: &str,
    rpf: &mut RpPairingFile,
) -> Result<(AdapterHandle, RsdHandshake), String> {
    let addrs: Vec<SocketAddr> = tokio::net::lookup_host((ep.host.as_str(), ep.port))
        .await
        .map_err(|e| err("lookup", e))?
        .collect();

    let mut last = "no addresses".to_string();
    for addr in addrs {
        let stream = match tokio::time::timeout(Duration::from_secs(5), TcpStream::connect(addr)).await {
            Ok(Ok(s)) => s,
            Ok(Err(e)) => {
                last = e.to_string();
                continue;
            }
            Err(_) => {
                last = "timed out".into();
                continue;
            }
        };

        let mut rpc = RemotePairingClient::new(RpPairingSocket::new(stream), host_name);
        // A port that isn't remotepairingd may accept the connection and never answer.
        match tokio::time::timeout(Duration::from_secs(8), rpc.attempt_pair_verify()).await {
            Ok(Ok(_)) => {}
            Ok(Err(e)) => return Err(err("pair-verify handshake", e)),
            Err(_) => return Err("pair-verify timed out".into()),
        }
        // Only verify: never fall back to a fresh pair-setup here.
        rpc.validate_pairing(rpf).await.map_err(|_| {
            "this iPhone no longer accepts the pairing file".to_string()
        })?;

        let tunnel_port = rpc
            .create_tcp_listener()
            .await
            .map_err(|e| err("tunnel listener", e))?;
        let mut tunnel_addr = addr;
        tunnel_addr.set_port(tunnel_port);
        let tunnel_stream =
            match tokio::time::timeout(Duration::from_secs(10), TcpStream::connect(tunnel_addr)).await {
                Ok(Ok(s)) => s,
                Ok(Err(e)) => return Err(err("tunnel connect", e)),
                Err(_) => return Err("tunnel connect timed out".into()),
            };
        let tunnel = connect_tls_psk_tunnel_native(tunnel_stream, rpc.encryption_key())
            .await
            .map_err(|e| err("TLS-PSK tunnel", e))?;

        let client_ip: std::net::IpAddr = tunnel
            .info
            .client_address
            .parse()
            .map_err(|e| err("tunnel client address", e))?;
        let server_ip: std::net::IpAddr = tunnel
            .info
            .server_address
            .parse()
            .map_err(|e| err("tunnel server address", e))?;
        let mtu = tunnel.info.mtu as usize;
        let rsd_port = tunnel.info.server_rsd_port;

        let raw = tunnel.into_inner();
        let mut adapter = idevice::tcp::adapter::Adapter::new(Box::new(raw), client_ip, server_ip);
        // Capped like idevice does: a larger MSS stalls the tunnel on recent iOS.
        adapter.set_mss(mtu.min(8192).saturating_sub(60));
        let mut adapter = adapter.to_async_handle();

        let rsd_stream = adapter
            .connect(rsd_port)
            .await
            .map_err(|e| err("RSD connect", e))?;
        let handshake = RsdHandshake::new(rsd_stream)
            .await
            .map_err(|e| err("RSD handshake", e))?;
        return Ok((adapter, handshake));
    }
    Err(last)
}

#[cfg(test)]
mod pairing_file_tests {
    use super::*;

    #[test]
    fn says_what_is_wrong_with_a_pairing_file() {
        assert!(pairing_file_problem(b"").contains("empty"));
        assert!(pairing_file_problem(b"not a plist").contains("not a property list"));
        let lockdown = br#"<?xml version="1.0"?><plist version="1.0"><dict><key>HostID</key><string>x</string></dict></plist>"#;
        let msg = pairing_file_problem(lockdown);
        assert!(msg.contains("DeviceCertificate") && !msg.contains("HostID,"));
        let nothing = br#"<?xml version="1.0"?><plist version="1.0"><dict><key>a</key><string>x</string></dict></plist>"#;
        assert!(pairing_file_problem(nothing).contains("no pairing"));
    }

    #[test]
    fn a_broken_file_has_no_lockdown_record() {
        assert!(lockdown_record(b"").is_none());
        assert!(lockdown_record(b"<plist><dict/></plist>").is_none());
    }
}
