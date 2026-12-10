//! AltLoad's loopback: the other end of the "AltLoad" tunnel in the WireGuard app.
//!
//! An app can't reach its own iPhone's device services directly: iOS hands a
//! connection to its own address over loopback, and remotepairingd doesn't take
//! those as coming from another machine. The WireGuard app (App Store) can route
//! one address, 10.7.0.1, into a tunnel whose peer is 127.0.0.1:LOOPBACK_PORT.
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
//! The protocol is WireGuard's (Noise_IKpsk2_25519_ChaChaPoly_BLAKE2s), written
//! here for the responder side only, with no cookies: nothing but this iPhone can
//! send to the socket.

use std::collections::HashMap;
use std::net::{SocketAddr, UdpSocket};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use base64::Engine as _;
use blake2::digest::{FixedOutput, KeyInit, Mac, Update};
use blake2::{Blake2s256, Blake2sMac};
use chacha20poly1305::aead::{Aead, Payload};
use chacha20poly1305::{ChaCha20Poly1305, Key, Nonce};
use hmac::SimpleHmac;
use x25519_dalek::{PublicKey, StaticSecret};

/// UDP port on 127.0.0.1 the WireGuard config points at.
pub const LOOPBACK_PORT: u16 = 51842;
/// The tunnel's own address on this iPhone, and the one address it routes.
/// Same numbers LocalDevVPN used, so the rest of AltLoad (and the address
/// setting) doesn't change.
pub const INTERFACE_ADDRESS: &str = "10.7.1.1";
pub const TARGET_ADDRESS: &str = "10.7.0.1";

const RESPONDER_PRIVATE: &str = "iJU2L6Bg7SxuIwQujmilmLQuo84/LWwDeYk7GqH0e2k=";
const RESPONDER_PUBLIC: &str = "Y+ZLuEAvsIpcGKqRIOKJmFnoai6t1qpG6X7/dlZzTyw=";
const CLIENT_PRIVATE: &str = "uMezcxmmMCu2upwlaviYBuHqyhonOeGNU4lx9zFIpks=";
const CLIENT_PUBLIC: &str = "rAkolwZ7R8FS6vLmxxb3BZSjBFKY21RrTbNP/T8c3hI=";

/// The config to import into WireGuard. No DNS line, so the tunnel never touches
/// DNS (AltLoad DNS keeps doing that), and only 10.7.0.1 goes through it.
pub fn wireguard_config() -> String {
    format!(
        "[Interface]\n\
         PrivateKey = {CLIENT_PRIVATE}\n\
         Address = {INTERFACE_ADDRESS}/32\n\
         MTU = 1420\n\
         \n\
         [Peer]\n\
         PublicKey = {RESPONDER_PUBLIC}\n\
         AllowedIPs = {TARGET_ADDRESS}/32\n\
         Endpoint = 127.0.0.1:{LOOPBACK_PORT}\n"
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
}

impl Responder {
    fn new() -> Self {
        let private = StaticSecret::from(key32(RESPONDER_PRIVATE));
        let public = PublicKey::from(&private).to_bytes();
        debug_assert_eq!(public, key32(RESPONDER_PUBLIC));
        let peer_public = key32(CLIENT_PUBLIC);
        Self {
            private,
            public,
            peer_public,
            mac1_key: hash(&[LABEL_MAC1, &public]),
            peer_mac1_key: hash(&[LABEL_MAC1, &peer_public]),
            sessions: HashMap::new(),
            last_timestamp: [0; 12],
        }
    }

    /// One datagram in; what to send back, if anything.
    fn handle(&mut self, data: &[u8], from: SocketAddr) -> Option<Vec<u8>> {
        match data.first()? {
            1 if data.len() == 148 => self.initiation(data, from),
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

        let mut our_index: u32 = rand_index();
        while self.sessions.contains_key(&our_index) {
            our_index = rand_index();
        }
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
        let now = Instant::now();
        self.sessions.retain(|_, s| now.duration_since(s.created) < Duration::from_secs(200));
        while self.sessions.len() >= 3 {
            let oldest = *self.sessions.iter().min_by_key(|(_, s)| s.created).map(|(i, _)| i)?;
            self.sessions.remove(&oldest);
        }
        self.sessions.insert(
            our_index,
            Session { their_index, send_key, recv_key, send_counter: 0, recv_max: 0, recv_window: 0, peer: from, created: now },
        );
        Some(out)
    }

    fn transport(&mut self, msg: &[u8], from: SocketAddr) -> Option<Vec<u8>> {
        let our_index = u32::from_le_bytes(msg[4..8].try_into().ok()?);
        let counter = u64::from_le_bytes(msg[8..16].try_into().ok()?);
        let session = self.sessions.get_mut(&our_index)?;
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
        let c = session.send_counter;
        session.send_counter += 1;
        let sealed = seal(&session.send_key, c, &packet, &[]);
        let mut out = Vec::with_capacity(16 + sealed.len());
        out.extend_from_slice(&[4, 0, 0, 0]);
        out.extend_from_slice(&session.their_index.to_le_bytes());
        out.extend_from_slice(&c.to_le_bytes());
        out.extend_from_slice(&sealed);
        Some(out)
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

fn rand_index() -> u32 {
    let mut b = [0u8; 4];
    rand_core::RngCore::fill_bytes(&mut rand_core::OsRng, &mut b);
    u32::from_le_bytes(b)
}

// ---------------------------------------------------------------- running it

static RUNNING: AtomicBool = AtomicBool::new(false);
static STOP: AtomicBool = AtomicBool::new(false);
/// Unix time (seconds) of the last packet reflected, 0 before the first.
static LAST_PACKET: AtomicU64 = AtomicU64::new(0);
static LAST_ERROR: OnceLock<Mutex<String>> = OnceLock::new();

fn set_error(e: String) {
    *LAST_ERROR.get_or_init(|| Mutex::new(String::new())).lock().unwrap() = e;
}

/// Starts the loopback on a thread of its own, if it isn't running yet. Cheap
/// to call before every connection. Returns an error when the port is taken,
/// which on an iPhone means another copy (AltLoad in iSH, say) already answers.
pub fn start() -> Result<(), String> {
    if RUNNING.swap(true, Ordering::SeqCst) {
        return Ok(());
    }
    let socket = match UdpSocket::bind(("127.0.0.1", LOOPBACK_PORT)) {
        Ok(s) => s,
        Err(e) => {
            RUNNING.store(false, Ordering::SeqCst);
            let msg = format!("127.0.0.1:{LOOPBACK_PORT}: {e}");
            set_error(msg.clone());
            return Err(msg);
        }
    };
    let _ = socket.set_read_timeout(Some(Duration::from_millis(500)));
    STOP.store(false, Ordering::SeqCst);
    std::thread::Builder::new()
        .name("altload-loopback".into())
        .spawn(move || {
            let mut responder = Responder::new();
            let mut buf = vec![0u8; 65_536];
            while !STOP.load(Ordering::SeqCst) {
                let (n, from) = match socket.recv_from(&mut buf) {
                    Ok(r) => r,
                    Err(e) if matches!(e.kind(), std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut) => continue,
                    Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
                    Err(e) => {
                        // iOS can take a suspended app's socket away. Rebinding on the
                        // next start() brings it back.
                        set_error(format!("loopback stopped: {e}"));
                        break;
                    }
                };
                if !from.ip().is_loopback() {
                    continue;
                }
                if let Some(reply) = responder.handle(&buf[..n], from) {
                    if reply[0] == 4 {
                        let now = std::time::SystemTime::now()
                            .duration_since(std::time::UNIX_EPOCH)
                            .map(|d| d.as_secs())
                            .unwrap_or(0);
                        LAST_PACKET.store(now, Ordering::Relaxed);
                    }
                    let _ = socket.send_to(&reply, from);
                }
            }
            RUNNING.store(false, Ordering::SeqCst);
        })
        .map_err(|e| {
            RUNNING.store(false, Ordering::SeqCst);
            e.to_string()
        })?;
    Ok(())
}

pub fn stop() {
    STOP.store(true, Ordering::SeqCst);
}

pub fn is_running() -> bool {
    RUNNING.load(Ordering::SeqCst)
}

pub fn last_packet_unix() -> u64 {
    LAST_PACKET.load(Ordering::Relaxed)
}

pub fn last_error() -> String {
    LAST_ERROR.get().map(|m| m.lock().unwrap().clone()).unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn built_in_keys_match() {
        let r = StaticSecret::from(key32(RESPONDER_PRIVATE));
        assert_eq!(PublicKey::from(&r).to_bytes(), key32(RESPONDER_PUBLIC));
        let c = StaticSecret::from(key32(CLIENT_PRIVATE));
        assert_eq!(PublicKey::from(&c).to_bytes(), key32(CLIENT_PUBLIC));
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
