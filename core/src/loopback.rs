//! AltLoad's loopback: the other end of the "AltLoad" tunnel in the WireGuard app.
//! It is the tunnel of SideStore's em_proxy (SideStore.conf: the same keys, addresses
//! and port), so whichever app is open answers it, and one tunnel does for all of them.
//! The tunnel AltLoad 2.2.0 handed out, with keys and a port of its own, is still
//! answered as well.
//!
//! An app can't reach its own iPhone's device services directly: iOS hands a
//! connection to its own address over loopback, and remotepairingd doesn't take
//! those as coming from another machine. The WireGuard app (App Store) can route
//! one address, 10.7.0.1, into a tunnel whose peer is 127.0.0.1.
//! This module is that peer. It completes WireGuard's handshake as the responder,
//! decrypts each packet, swaps its source and destination addresses and sends it
//! back. iOS then sees AltLoad's connection to 10.7.0.1 arrive from 10.7.0.1, an
//! "external" host, at its own tunnel address.
//!
//! Swapping two 32-bit fields changes neither the IPv4 header checksum nor the
//! TCP/UDP pseudo-header sum, so packets go back untouched otherwise.
//!
//! The keys are fixed and published in the config on purpose: the socket only
//! listens on 127.0.0.1, and the tunnel can only reach this same iPhone, so there
//! is nothing for a key to protect. Fixed keys let the site and the app hand out
//! one config that works everywhere.
//!
//! The protocol is WireGuard's (Noise_IKpsk2_25519_ChaChaPoly_BLAKE2s), with no
//! cookies: nothing but this iPhone can send to the socket. WireGuard starts the
//! handshakes, except when a packet comes for a session made with another app (or an
//! earlier run): then this side starts one, as WireGuard would wait 15 seconds.

use std::collections::HashMap;
use std::net::{SocketAddr, UdpSocket};
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering};
use std::sync::Mutex;
use std::time::{Duration, Instant};

use base64::Engine as _;
use blake2::digest::{FixedOutput, KeyInit, Mac, Update};
use blake2::{Blake2s256, Blake2sMac};
use chacha20poly1305::aead::{Aead, Payload};
use chacha20poly1305::{ChaCha20Poly1305, Key, Nonce};
use hmac::SimpleHmac;
use x25519_dalek::{PublicKey, StaticSecret};

/// A tunnel this module answers.
struct Tunnel {
    /// UDP port on 127.0.0.1 its config points at.
    port: u16,
    private: &'static str,
    client_public: &'static str,
}

/// SideStore's, the one in `wireguard_config`.
const SHARED: Tunnel = Tunnel {
    port: 51820,
    private: "UI+sCDEketXDq6vOAidLe0mYiHogMh1TA2zg3CqlxEA=",
    client_public: "ow01dGyrgRSrjln9bGb6fx0FwY5XKSVMTaoKQ2GDSkM=",
};
/// The one from AltLoad 2.2.0.
const OLDER: Tunnel = Tunnel {
    port: 51842,
    private: "iJU2L6Bg7SxuIwQujmilmLQuo84/LWwDeYk7GqH0e2k=",
    client_public: "rAkolwZ7R8FS6vLmxxb3BZSjBFKY21RrTbNP/T8c3hI=",
};
const TUNNELS: [Tunnel; 2] = [SHARED, OLDER];

/// The config to import into WireGuard: SideStore.conf without its PersistentKeepalive,
/// which would have WireGuard call every few seconds with no app open to answer. No DNS
/// line, so the tunnel never touches DNS (AltLoad DNS keeps doing that), and only
/// 10.7.0.1 goes through it.
pub fn wireguard_config() -> String {
    format!(
        "[Interface]\n\
         PrivateKey = AIIeeUDvk3NeAFJ9BWCQvPJize/9WZibMnGJ/0rt5k4=\n\
         Address = 10.7.0.10/24\n\
         \n\
         [Peer]\n\
         PublicKey = kHDoekeYhBvfW9a9UQ+UCmpbG423eejTjcjW+DT+JF0=\n\
         AllowedIPs = 10.7.0.1/32\n\
         Endpoint = 127.0.0.1:{}\n",
        SHARED.port
    )
}

// ---------------------------------------------------------------- primitives

const CONSTRUCTION: &[u8] = b"Noise_IKpsk2_25519_ChaChaPoly_BLAKE2s";
const IDENTIFIER: &[u8] = b"WireGuard v1 zx2c4 Jason@zx2c4.com";
const LABEL_MAC1: &[u8] = b"mac1----";

fn key32(b64: &str) -> [u8; 32] {
    let v = base64::engine::general_purpose::STANDARD.decode(b64).expect("built-in key");
    v.try_into().expect("32-byte key")
}

fn hash(parts: &[&[u8]]) -> [u8; 32] {
    let mut h = Blake2s256::default();
    for p in parts {
        Update::update(&mut h, p);
    }
    h.finalize_fixed().into()
}

fn hmac(key: &[u8], parts: &[&[u8]]) -> [u8; 32] {
    let mut m = <SimpleHmac<Blake2s256> as KeyInit>::new_from_slice(key).expect("any key length");
    for p in parts {
        Mac::update(&mut m, p);
    }
    m.finalize().into_bytes().into()
}

/// WireGuard's KDF: n outputs from HMAC-BLAKE2s, chained.
fn kdf<const N: usize>(key: &[u8; 32], input: &[u8]) -> [[u8; 32]; N] {
    let prk = hmac(key, &[input]);
    let mut out = [[0u8; 32]; N];
    let mut prev: Vec<u8> = Vec::new();
    for (i, slot) in out.iter_mut().enumerate() {
        *slot = hmac(&prk, &[&prev, &[(i + 1) as u8]]);
        prev = slot.to_vec();
    }
    out
}

fn mac1(key: &[u8; 32], msg: &[u8]) -> [u8; 16] {
    let mut m = <Blake2sMac<blake2::digest::consts::U16> as KeyInit>::new_from_slice(key).expect("32-byte key");
    Mac::update(&mut m, msg);
    m.finalize().into_bytes().into()
}

fn nonce(counter: u64) -> Nonce {
    let mut n = [0u8; 12];
    n[4..].copy_from_slice(&counter.to_le_bytes());
    Nonce::from(n)
}

fn seal(key: &[u8; 32], counter: u64, plain: &[u8], aad: &[u8]) -> Vec<u8> {
    ChaCha20Poly1305::new(Key::from_slice(key))
        .encrypt(&nonce(counter), Payload { msg: plain, aad })
        .expect("chacha20poly1305 encrypt")
}

fn open(key: &[u8; 32], counter: u64, sealed: &[u8], aad: &[u8]) -> Option<Vec<u8>> {
    ChaCha20Poly1305::new(Key::from_slice(key))
        .decrypt(&nonce(counter), Payload { msg: sealed, aad })
        .ok()
}

// ---------------------------------------------------------------- responder

struct Session {
    their_index: u32,
    send_key: [u8; 32],
    recv_key: [u8; 32],
    send_counter: u64,
    /// Highest counter seen, and the 64 below it, against replays.
    recv_max: u64,
    recv_window: u64,
    peer: SocketAddr,
    created: Instant,
}

impl Session {
    fn accept_counter(&mut self, c: u64) -> bool {
        if c > self.recv_max || self.recv_max == 0 && self.recv_window == 0 {
            let shift = c.saturating_sub(self.recv_max);
            self.recv_window = if shift >= 64 { 0 } else { self.recv_window << shift };
            self.recv_window |= 1;
            self.recv_max = c;
            return true;
        }
        let back = self.recv_max - c;
        if back >= 64 || self.recv_window & (1 << back) != 0 {
            return false;
        }
        self.recv_window |= 1 << back;
        true
    }

    /// `packet`, already padded, as a message of this session.
    fn seal_packet(&mut self, packet: &[u8]) -> Vec<u8> {
        let c = self.send_counter;
        self.send_counter += 1;
        let sealed = seal(&self.send_key, c, packet, &[]);
        let mut out = Vec::with_capacity(16 + sealed.len());
        out.extend_from_slice(&[4, 0, 0, 0]);
        out.extend_from_slice(&self.their_index.to_le_bytes());
        out.extend_from_slice(&c.to_le_bytes());
        out.extend_from_slice(&sealed);
        out
    }
}

struct Responder {
    private: StaticSecret,
    public: [u8; 32],
    peer_public: [u8; 32],
    mac1_key: [u8; 32],
    peer_mac1_key: [u8; 32],
    /// Our index → session. Old sessions are kept for a moment after a rekey so
    /// packets already in flight still decrypt.
    sessions: HashMap<u32, Session>,
    /// Newest TAI64N timestamp from the peer, so a replayed handshake is ignored.
    last_timestamp: [u8; 12],
    /// The handshake this side started, until it's answered.
    pending: Option<Pending>,
    last_initiation: Option<Instant>,
}

/// A handshake of ours on its way: what its answer is checked with.
struct Pending {
    our_index: u32,
    ephemeral: StaticSecret,
    c: [u8; 32],
    h: [u8; 32],
}

/// At least this long between handshakes started here.
const INITIATE_EVERY: Duration = Duration::from_secs(2);

impl Responder {
    fn new(tunnel: &Tunnel) -> Self {
        let private = StaticSecret::from(key32(tunnel.private));
        let public = PublicKey::from(&private).to_bytes();
        let peer_public = key32(tunnel.client_public);
        Self {
            private,
            public,
            peer_public,
            mac1_key: hash(&[LABEL_MAC1, &public]),
            peer_mac1_key: hash(&[LABEL_MAC1, &peer_public]),
            sessions: HashMap::new(),
            last_timestamp: [0; 12],
            pending: None,
            last_initiation: None,
        }
    }

    /// One datagram in; what to send back, if anything.
    fn handle(&mut self, data: &[u8], from: SocketAddr) -> Option<Vec<u8>> {
        match data.first()? {
            1 if data.len() == 148 => self.initiation(data, from),
            2 if data.len() == 92 => self.response(data, from),
            4 if data.len() >= 32 => self.transport(data, from),
            _ => None,
        }
    }

    fn initiation(&mut self, msg: &[u8], from: SocketAddr) -> Option<Vec<u8>> {
        if mac1(&self.mac1_key, &msg[..116]) != msg[116..132] {
            return None;
        }
        let their_index = u32::from_le_bytes(msg[4..8].try_into().ok()?);
        let their_ephemeral: [u8; 32] = msg[8..40].try_into().ok()?;
        let enc_static = &msg[40..88];
        let enc_time = &msg[88..116];

        let mut c = hash(&[CONSTRUCTION]);
        let mut h = hash(&[&c, IDENTIFIER]);
        h = hash(&[&h, &self.public]);
        [c] = kdf::<1>(&c, &their_ephemeral);
        h = hash(&[&h, &their_ephemeral]);
        let es = self.private.diffie_hellman(&PublicKey::from(their_ephemeral));
        let [c2, k] = kdf::<2>(&c, es.as_bytes());
        c = c2;
        let their_static: [u8; 32] = open(&k, 0, enc_static, &h)?.try_into().ok()?;
        if their_static != self.peer_public {
            return None;
        }
        h = hash(&[&h, enc_static]);
        let ss = self.private.diffie_hellman(&PublicKey::from(their_static));
        let [c3, k] = kdf::<2>(&c, ss.as_bytes());
        c = c3;
        let timestamp: [u8; 12] = open(&k, 0, enc_time, &h)?.try_into().ok()?;
        if timestamp <= self.last_timestamp {
            return None;
        }
        self.last_timestamp = timestamp;
        h = hash(&[&h, enc_time]);

        // Response.
        let ephemeral = StaticSecret::random_from_rng(rand_core::OsRng);
        let ephemeral_public = PublicKey::from(&ephemeral).to_bytes();
        [c] = kdf::<1>(&c, &ephemeral_public);
        h = hash(&[&h, &ephemeral_public]);
        let ee = ephemeral.diffie_hellman(&PublicKey::from(their_ephemeral));
        [c] = kdf::<1>(&c, ee.as_bytes());
        let se = ephemeral.diffie_hellman(&PublicKey::from(their_static));
        [c] = kdf::<1>(&c, se.as_bytes());
        let [c4, tau, k] = kdf::<3>(&c, &[0u8; 32]); // no preshared key
        c = c4;
        h = hash(&[&h, &tau]);
        let empty = seal(&k, 0, &[], &h);

        let our_index = self.free_index();
        let mut out = Vec::with_capacity(92);
        out.extend_from_slice(&[2, 0, 0, 0]);
        out.extend_from_slice(&our_index.to_le_bytes());
        out.extend_from_slice(&their_index.to_le_bytes());
        out.extend_from_slice(&ephemeral_public);
        out.extend_from_slice(&empty);
        let m1 = mac1(&self.peer_mac1_key, &out);
        out.extend_from_slice(&m1);
        out.extend_from_slice(&[0u8; 16]);

        // Initiator→responder is the first key, responder→initiator the second.
        let [recv_key, send_key] = kdf::<2>(&c, &[]);
        self.keep(our_index, their_index, send_key, recv_key, from);
        Some(out)
    }

    fn free_index(&self) -> u32 {
        loop {
            let i = rand_index();
            if !self.sessions.contains_key(&i) && self.pending.as_ref().is_none_or(|p| p.our_index != i) {
                return i;
            }
        }
    }

    /// Adds a session, dropping the ones too old to be used.
    fn keep(&mut self, our_index: u32, their_index: u32, send_key: [u8; 32], recv_key: [u8; 32], peer: SocketAddr) {
        let now = Instant::now();
        self.sessions.retain(|_, s| now.duration_since(s.created) < Duration::from_secs(200));
        while self.sessions.len() >= 3 {
            let Some(oldest) = self.sessions.iter().min_by_key(|(_, s)| s.created).map(|(i, _)| *i) else { break };
            self.sessions.remove(&oldest);
        }
        self.sessions.insert(
            our_index,
            Session { their_index, send_key, recv_key, send_counter: 0, recv_max: 0, recv_window: 0, peer, created: now },
        );
    }

    /// A handshake from this side, for a WireGuard that still uses a session this
    /// doesn't have.
    fn initiate(&mut self) -> Option<Vec<u8>> {
        if self.last_initiation.is_some_and(|t| t.elapsed() < INITIATE_EVERY) {
            return None;
        }
        self.last_initiation = Some(Instant::now());
        let our_index = self.free_index();
        let ephemeral = StaticSecret::random_from_rng(rand_core::OsRng);
        let ephemeral_public = PublicKey::from(&ephemeral).to_bytes();
        let peer = PublicKey::from(self.peer_public);

        let mut c = hash(&[CONSTRUCTION]);
        let mut h = hash(&[&c, IDENTIFIER]);
        h = hash(&[&h, &self.peer_public]);
        [c] = kdf::<1>(&c, &ephemeral_public);
        h = hash(&[&h, &ephemeral_public]);
        let [c2, k] = kdf::<2>(&c, ephemeral.diffie_hellman(&peer).as_bytes());
        let enc_static = seal(&k, 0, &self.public, &h);
        h = hash(&[&h, &enc_static]);
        let [c3, k] = kdf::<2>(&c2, self.private.diffie_hellman(&peer).as_bytes());
        let enc_time = seal(&k, 0, &tai64n(), &h);
        h = hash(&[&h, &enc_time]);

        let mut out = Vec::with_capacity(148);
        out.extend_from_slice(&[1, 0, 0, 0]);
        out.extend_from_slice(&our_index.to_le_bytes());
        out.extend_from_slice(&ephemeral_public);
        out.extend_from_slice(&enc_static);
        out.extend_from_slice(&enc_time);
        let m1 = mac1(&self.peer_mac1_key, &out);
        out.extend_from_slice(&m1);
        out.extend_from_slice(&[0u8; 16]);
        self.pending = Some(Pending { our_index, ephemeral, c: c3, h });
        Some(out)
    }

    /// WireGuard's answer to `initiate`. An empty packet goes back, as WireGuard only
    /// uses the session once something came through it.
    fn response(&mut self, msg: &[u8], from: SocketAddr) -> Option<Vec<u8>> {
        if mac1(&self.mac1_key, &msg[..60]) != msg[60..76] {
            return None;
        }
        let pending = self.pending.as_ref()?;
        if u32::from_le_bytes(msg[8..12].try_into().ok()?) != pending.our_index {
            return None;
        }
        let their_index = u32::from_le_bytes(msg[4..8].try_into().ok()?);
        let their_ephemeral: [u8; 32] = msg[12..44].try_into().ok()?;
        let theirs = PublicKey::from(their_ephemeral);

        let [c] = kdf::<1>(&pending.c, &their_ephemeral);
        let mut h = hash(&[&pending.h, &their_ephemeral]);
        let [c] = kdf::<1>(&c, pending.ephemeral.diffie_hellman(&theirs).as_bytes());
        let [c] = kdf::<1>(&c, self.private.diffie_hellman(&theirs).as_bytes());
        let [c, tau, k] = kdf::<3>(&c, &[0u8; 32]); // no preshared key
        h = hash(&[&h, &tau]);
        open(&k, 0, &msg[44..60], &h)?;

        let our_index = pending.our_index;
        self.pending = None;
        let [send_key, recv_key] = kdf::<2>(&c, &[]);
        self.keep(our_index, their_index, send_key, recv_key, from);
        self.sessions.get_mut(&our_index).map(|s| s.seal_packet(&[]))
    }

    fn transport(&mut self, msg: &[u8], from: SocketAddr) -> Option<Vec<u8>> {
        let our_index = u32::from_le_bytes(msg[4..8].try_into().ok()?);
        let counter = u64::from_le_bytes(msg[8..16].try_into().ok()?);
        let Some(session) = self.sessions.get_mut(&our_index) else {
            return self.initiate();
        };
        let mut packet = open(&session.recv_key, counter, &msg[16..], &[])?;
        if !session.accept_counter(counter) {
            return None;
        }
        session.peer = from;
        if packet.is_empty() {
            return None; // keepalive
        }
        reflect(&mut packet)?;

        // Pad to a multiple of 16, as WireGuard senders do; the receiver goes by
        // the IP header's length.
        let padded = packet.len().div_ceil(16) * 16;
        packet.resize(padded, 0);
        Some(session.seal_packet(&packet))
    }
}

/// Swaps source and destination of an IPv4 packet in place and trims the padding.
/// Anything else (IPv6, malformed) is dropped.
fn reflect(packet: &mut Vec<u8>) -> Option<()> {
    if packet.len() < 20 || packet[0] >> 4 != 4 {
        return None;
    }
    let total = u16::from_be_bytes([packet[2], packet[3]]) as usize;
    if total < 20 || total > packet.len() {
        return None;
    }
    packet.truncate(total);
    let (src, dst) = packet[12..20].split_at_mut(4);
    src.swap_with_slice(dst);
    Some(())
}

/// The time as WireGuard sends it.
fn tai64n() -> [u8; 12] {
    let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap_or_default();
    let mut t = [0u8; 12];
    t[..8].copy_from_slice(&(0x4000_0000_0000_000a + now.as_secs()).to_be_bytes());
    t[8..].copy_from_slice(&now.subsec_nanos().to_be_bytes());
    t
}

fn rand_index() -> u32 {
    let mut b = [0u8; 4];
    rand_core::RngCore::fill_bytes(&mut rand_core::OsRng, &mut b);
    u32::from_le_bytes(b)
}

// ---------------------------------------------------------------- running it

static RUNNING: AtomicBool = AtomicBool::new(false);
/// Goes up with every start and stop; a thread ends when it's no longer its own.
static RUN: AtomicU64 = AtomicU64::new(0);
/// Unix time (seconds) of the last packet reflected, 0 before the first.
static LAST_PACKET: AtomicU64 = AtomicU64::new(0);
/// Why each of `TUNNELS` isn't answered here, or "".
static ERRORS: Mutex<[String; 2]> = Mutex::new([String::new(), String::new()]);

/// Between tries while another app has the port.
const BIND_RETRY: Duration = Duration::from_millis(700);

fn set_error(tunnel: usize, e: String) {
    ERRORS.lock().unwrap_or_else(|p| p.into_inner())[tunnel] = e;
}

/// How many sockets are open here for each of `TUNNELS`.
static OPEN: [AtomicUsize; 2] = [AtomicUsize::new(0), AtomicUsize::new(0)];

/// An open socket of one tunnel, counted in `OPEN` until it's really closed.
struct Port {
    socket: Option<UdpSocket>,
    tunnel: usize,
}

impl Drop for Port {
    fn drop(&mut self) {
        drop(self.socket.take());
        OPEN[self.tunnel].fetch_sub(1, Ordering::SeqCst);
    }
}

impl std::ops::Deref for Port {
    type Target = UdpSocket;
    fn deref(&self) -> &UdpSocket {
        self.socket.as_ref().expect("open until dropped")
    }
}

fn bind(tunnel: usize) -> Option<Port> {
    let port = TUNNELS[tunnel].port;
    match UdpSocket::bind(("127.0.0.1", port)) {
        Ok(socket) => {
            let _ = socket.set_read_timeout(Some(Duration::from_millis(500)));
            // After `readable`, reading must never wait.
            #[cfg(target_os = "linux")]
            let _ = socket.set_nonblocking(true);
            set_error(tunnel, String::new());
            OPEN[tunnel].fetch_add(1, Ordering::SeqCst);
            Some(Port { socket: Some(socket), tunnel })
        }
        Err(e) => {
            set_error(tunnel, format!("127.0.0.1:{port}: {e}"));
            None
        }
    }
}

/// Starts answering, if this isn't running yet. Cheap to call before every connection.
/// Returns an error when another app (SideStore, say, or altpair) has the port of the
/// shared tunnel. That app then answers it, and this takes over when it lets go.
pub fn start() -> Result<(), String> {
    if !RUNNING.swap(true, Ordering::SeqCst) {
        let run = RUN.fetch_add(1, Ordering::SeqCst) + 1;
        for tunnel in 0..TUNNELS.len() {
            let socket = bind(tunnel);
            let spawned = std::thread::Builder::new()
                .name("altload-loopback".into())
                .spawn(move || serve(tunnel, run, socket));
            if let Err(e) = spawned {
                stop();
                return Err(e.to_string());
            }
        }
    }
    match last_error() {
        e if e.is_empty() => Ok(()),
        e => Err(e),
    }
}

/// A socket with no datagram for this long is opened again in a Linux shell app.
/// iOS takes the sockets of a suspended app away (while the user is in WireGuard, say).
/// The app gets an error for that, but a shell that emulates Linux can leave the program
/// waiting on the dead socket for good, with the tunnel on and nothing answering it.
#[cfg(target_os = "linux")]
const REOPEN_IDLE: Option<Duration> = Some(Duration::from_secs(4));
#[cfg(not(target_os = "linux"))]
const REOPEN_IDLE: Option<Duration> = None;

/// Whether a datagram is there to read, waiting half a second at most. Asked with poll
/// in a Linux shell, as iSH may not keep to a socket's read timeout.
#[cfg(target_os = "linux")]
fn readable(socket: &UdpSocket) -> bool {
    use std::os::fd::AsRawFd;
    let mut wanted = libc::pollfd { fd: socket.as_raw_fd(), events: libc::POLLIN, revents: 0 };
    unsafe { libc::poll(&mut wanted, 1, 500) > 0 }
}
#[cfg(not(target_os = "linux"))]
fn readable(_: &UdpSocket) -> bool {
    true
}

/// Answers one tunnel until `stop`, opening its socket again whenever it's lost.
fn serve(tunnel: usize, run: u64, mut socket: Option<Port>) {
    let wanted = || RUN.load(Ordering::SeqCst) == run;
    let mut responder = Responder::new(&TUNNELS[tunnel]);
    let mut buf = vec![0u8; 65_536];
    let mut heard = Instant::now();
    while wanted() {
        let Some(open) = &socket else {
            std::thread::sleep(BIND_RETRY);
            if wanted() {
                socket = bind(tunnel);
                heard = Instant::now();
            }
            continue;
        };
        if !readable(open) {
            if REOPEN_IDLE.is_some_and(|limit| heard.elapsed() >= limit) {
                // Closed first: the port can't be opened twice.
                drop(socket.take());
                socket = bind(tunnel);
                heard = Instant::now();
            }
            continue;
        }
        let (n, from) = match open.recv_from(&mut buf) {
            Ok(r) => r,
            Err(e) if matches!(e.kind(), std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut | std::io::ErrorKind::Interrupted) => continue,
            Err(e) => {
                // iOS can take a suspended app's socket away.
                set_error(tunnel, format!("loopback stopped: {e}"));
                socket = None;
                continue;
            }
        };
        heard = Instant::now();
        if !from.ip().is_loopback() {
            continue;
        }
        if let Some(reply) = responder.handle(&buf[..n], from) {
            // More than an empty packet.
            if reply[0] == 4 && reply.len() > 32 {
                let now = std::time::SystemTime::now()
                    .duration_since(std::time::UNIX_EPOCH)
                    .map(|d| d.as_secs())
                    .unwrap_or(0);
                LAST_PACKET.store(now, Ordering::Relaxed);
            }
            let _ = open.send_to(&reply, from);
        }
    }
}

/// Longest `stop` waits for the ports. The threads are woken, so it takes no time.
const STOP_WAIT: Duration = Duration::from_millis(300);

/// Lets the ports go, for other apps to answer. They are closed when this returns:
/// a thread waiting for a packet kept them for up to half a second more, so opening
/// them again right away failed with "Address already in use" (#49).
pub fn stop() {
    if !RUNNING.swap(false, Ordering::SeqCst) {
        return;
    }
    RUN.fetch_add(1, Ordering::SeqCst);
    let open = |tunnel: usize| OPEN[tunnel].load(Ordering::SeqCst) > 0;
    if let Ok(waker) = UdpSocket::bind(("127.0.0.1", 0)) {
        for tunnel in (0..TUNNELS.len()).filter(|t| open(*t)) {
            let _ = waker.send_to(&[0], ("127.0.0.1", TUNNELS[tunnel].port));
        }
    }
    let started = Instant::now();
    while (0..TUNNELS.len()).any(open) && started.elapsed() < STOP_WAIT {
        std::thread::sleep(Duration::from_millis(2));
    }
}

/// Whether another app has the port of the shared tunnel, and so answers it.
pub fn held_by_another_app() -> bool {
    RUNNING.load(Ordering::SeqCst) && OPEN[0].load(Ordering::SeqCst) == 0 && last_error().contains("in use")
}

/// Whether this answers the shared tunnel.
pub fn is_running() -> bool {
    RUNNING.load(Ordering::SeqCst) && last_error().is_empty()
}

pub fn last_packet_unix() -> u64 {
    LAST_PACKET.load(Ordering::Relaxed)
}

/// Why the shared tunnel isn't answered here, or "".
pub fn last_error() -> String {
    ERRORS.lock().unwrap_or_else(|p| p.into_inner())[0].clone()
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Both parts use the real ports, so they are one test.
    #[test]
    fn the_ports_are_free_after_a_stop_and_known_to_be_taken() {
        // Skipped when an app on this Mac has the port.
        if start().is_err() {
            return stop();
        }
        for _ in 0..5 {
            stop();
            assert_eq!(start(), Ok(()));
        }
        assert!(!held_by_another_app());
        stop();
        let other = UdpSocket::bind(("127.0.0.1", SHARED.port)).unwrap();
        assert!(start().is_err());
        assert!(held_by_another_app());
        drop(other);
        stop();
    }

    /// The config's keys are the ones the shared tunnel is answered with.
    #[test]
    fn built_in_keys_match() {
        let conf = wireguard_config();
        let get = |k: &str| conf.lines().find_map(|l| l.strip_prefix(&format!("{k} = "))).unwrap().to_string();
        let public = |private: &str| PublicKey::from(&StaticSecret::from(key32(private))).to_bytes();
        assert_eq!(public(SHARED.private), key32(&get("PublicKey")));
        assert_eq!(public(&get("PrivateKey")), key32(SHARED.client_public));
        assert_eq!(get("Endpoint"), "127.0.0.1:51820");
    }

    /// The file on the site is the one the app shares.
    #[test]
    fn site_has_the_same_config() {
        assert_eq!(include_str!("../../site/AltLoad.conf"), wireguard_config());
    }

    /// A packet for a session from before gets a handshake, then goes through. The other
    /// side is a second Responder with the keys swapped, as WireGuard would be.
    #[test]
    fn starts_over_with_an_unknown_session() {
        const APP: Tunnel = Tunnel {
            port: 0,
            private: "AIIeeUDvk3NeAFJ9BWCQvPJize/9WZibMnGJ/0rt5k4=",
            client_public: "kHDoekeYhBvfW9a9UQ+UCmpbG423eejTjcjW+DT+JF0=",
        };
        let from: SocketAddr = "127.0.0.1:1".parse().unwrap();
        let (mut ours, mut app) = (Responder::new(&SHARED), Responder::new(&APP));
        let mut stale = vec![0u8; 48];
        stale[0] = 4;
        let initiation = ours.handle(&stale, from).unwrap();
        assert_eq!(initiation.len(), 148);
        assert!(ours.handle(&stale, from).is_none(), "one at a time");
        let response = app.handle(&initiation, from).unwrap();
        let confirm = ours.handle(&response, from).unwrap();
        assert_eq!(confirm.len(), 32);
        assert!(app.handle(&confirm, from).is_none());

        let mut packet = vec![0x45, 0, 0, 20, 0, 0, 0, 0, 64, 6, 0, 0, 10, 7, 0, 10, 10, 7, 0, 1];
        packet.resize(32, 0);
        let session = app.sessions.values_mut().next().unwrap();
        let sent = session.seal_packet(&packet);
        let back = ours.handle(&sent, from).unwrap();
        let session = app.sessions.values().next().unwrap();
        let plain = open(&session.recv_key, u64::from_le_bytes(back[8..16].try_into().unwrap()), &back[16..], &[]).unwrap();
        assert_eq!(&plain[12..20], &[10, 7, 0, 1, 10, 7, 0, 10]);
    }

    #[test]
    fn reflect_swaps_and_trims() {
        let mut p = vec![0x45, 0, 0, 20, 0, 0, 0, 0, 64, 6, 0, 0, 10, 7, 1, 1, 10, 7, 0, 1, 0, 0, 0];
        reflect(&mut p).unwrap();
        assert_eq!(p.len(), 20);
        assert_eq!(&p[12..16], &[10, 7, 0, 1]);
        assert_eq!(&p[16..20], &[10, 7, 1, 1]);
    }

    #[test]
    fn replay_window() {
        let mut s = Session {
            their_index: 0, send_key: [0; 32], recv_key: [0; 32], send_counter: 0,
            recv_max: 0, recv_window: 0, peer: "127.0.0.1:1".parse().unwrap(), created: Instant::now(),
        };
        assert!(s.accept_counter(0));
        assert!(!s.accept_counter(0));
        assert!(s.accept_counter(2));
        assert!(s.accept_counter(1));
        assert!(!s.accept_counter(1));
        assert!(s.accept_counter(100));
        assert!(!s.accept_counter(30));
    }
}
