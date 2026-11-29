// Announces the pairing host to this device's own Bonjour responder.
//
// Sending mDNS multicast from an iOS app needs an entitlement (without it the send
// fails with ENETUNREACH), and there is nothing to send it on without Wi-Fi. The
// responder also takes announcements sent straight to it on 127.0.0.1:5353, which
// needs neither: the records then exist on the loopback interface only, which is
// all a device pairing with itself needs.

use std::net::{IpAddr, Ipv4Addr, SocketAddr, UdpSocket};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

static ENABLED: AtomicBool = AtomicBool::new(false);

/// Makes the next `altload_run_host` announce itself over loopback. Off by default:
/// the app publishes through NetService when it's on Wi-Fi, and both at once would
/// register the same name twice.
#[no_mangle]
pub extern "C" fn altload_set_loopback_announce(enabled: bool) {
    ENABLED.store(enabled, Ordering::SeqCst);
}

pub(crate) fn enabled() -> bool {
    ENABLED.load(Ordering::SeqCst)
}

const MDNS_PORT: u16 = 5353;
const MDNS_GROUP: Ipv4Addr = Ipv4Addr::new(224, 0, 0, 251);
const SERVICE: [&str; 3] = ["_remotepairing-pairable-host", "_tcp", "local"];
const META: [&str; 4] = ["_services", "_dns-sd", "_udp", "local"];
const TTL: u32 = 4500;
const A: u16 = 1;
const PTR: u16 = 12;
const TXT: u16 = 16;
const SRV: u16 = 33;
const IN: u16 = 1;
/// Class IN with the cache-flush bit, for records only this host owns.
const IN_UNIQUE: u16 = 0x8001;

#[derive(Clone)]
pub(crate) struct Announcement {
    pub instance: String,
    pub host: String,
    pub port: u16,
    pub txt: Vec<(String, String)>,
}

fn name(labels: &[&str]) -> Result<Vec<u8>, String> {
    let mut out = Vec::new();
    for label in labels {
        if label.is_empty() || label.len() > 63 {
            return Err(format!("bad DNS label {label:?}"));
        }
        out.push(label.len() as u8);
        out.extend_from_slice(label.as_bytes());
    }
    out.push(0);
    Ok(out)
}

fn record(out: &mut Vec<u8>, owner: &[u8], kind: u16, class: u16, ttl: u32, data: &[u8]) {
    out.extend_from_slice(owner);
    out.extend_from_slice(&kind.to_be_bytes());
    out.extend_from_slice(&class.to_be_bytes());
    out.extend_from_slice(&ttl.to_be_bytes());
    out.extend_from_slice(&(data.len() as u16).to_be_bytes());
    out.extend_from_slice(data);
}

impl Announcement {
    /// An unsolicited mDNS response. `ttl` 0 withdraws the records.
    fn packet(&self, ip: Ipv4Addr, ttl: u32) -> Result<Vec<u8>, String> {
        let service = name(&SERVICE)?;
        let instance = name(&[&self.instance, SERVICE[0], SERVICE[1], SERVICE[2]])?;
        let host = name(&[&self.host, "local"])?;

        let mut txt = Vec::new();
        for (key, value) in &self.txt {
            let entry = format!("{key}={value}");
            let len = u8::try_from(entry.len()).map_err(|_| format!("TXT entry {key:?} is too long"))?;
            txt.push(len);
            txt.extend_from_slice(entry.as_bytes());
        }
        if txt.is_empty() {
            txt.push(0);
        }
        let mut srv = vec![0, 0, 0, 0];
        srv.extend_from_slice(&self.port.to_be_bytes());
        srv.extend_from_slice(&host);

        // ID 0, authoritative response, no questions, five answers.
        let mut out = vec![0, 0, 0x84, 0, 0, 0, 0, 5, 0, 0, 0, 0];
        record(&mut out, &service, PTR, IN, ttl, &instance);
        record(&mut out, &name(&META)?, PTR, IN, ttl, &service);
        record(&mut out, &instance, SRV, IN_UNIQUE, ttl, &srv);
        record(&mut out, &instance, TXT, IN_UNIQUE, ttl, &txt);
        record(&mut out, &host, A, IN_UNIQUE, ttl, &ip.octets());
        Ok(out)
    }

    /// Sends to the device's own responder, and to the network when there is one.
    /// Only the first has to work.
    fn send(&self, ttl: u32) -> Result<(), String> {
        // No socket options: some Linux shells on iOS refuse most of them.
        let socket = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).map_err(|e| e.to_string())?;
        if let Some(ip) = lan_address() {
            let _ = socket.send_to(&self.packet(ip, ttl)?, (MDNS_GROUP, MDNS_PORT));
        }
        let packet = self.packet(Ipv4Addr::LOCALHOST, ttl)?;
        socket
            .send_to(&packet, SocketAddr::from((Ipv4Addr::LOCALHOST, MDNS_PORT)))
            .map(|_| ())
            .map_err(|e| e.to_string())
    }

    /// Announces every couple of seconds until dropped. A responder that starts
    /// looking later still hears it.
    pub(crate) async fn keep_announcing(&self) -> std::convert::Infallible {
        loop {
            let _ = self.send(TTL);
            tokio::time::sleep(Duration::from_secs(2)).await;
        }
    }

    pub(crate) fn withdraw(&self) {
        let _ = self.send(0);
    }
}

/// This device's own address on the route out, without asking any network.
pub(crate) fn lan_address() -> Option<Ipv4Addr> {
    let socket = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).ok()?;
    socket.connect((Ipv4Addr::new(192, 0, 2, 1), 9)).ok()?;
    match socket.local_addr().ok()?.ip() {
        IpAddr::V4(ip) if !ip.is_loopback() && !ip.is_unspecified() && !ip.is_link_local() => Some(ip),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample() -> Announcement {
        Announcement { instance: "ID".into(), host: "h".into(), port: 49207, txt: vec![("name".into(), "AltLoad".into())] }
    }

    #[test]
    fn packet_layout() {
        let p = sample().packet(Ipv4Addr::LOCALHOST, TTL).unwrap();
        assert_eq!(&p[..12], &[0, 0, 0x84, 0, 0, 0, 0, 5, 0, 0, 0, 0]);
        let has = |needle: &[u8]| p.windows(needle.len()).any(|w| w == needle);
        assert!(has(b"\x1c_remotepairing-pairable-host\x04_tcp\x05local\x00"));
        assert!(has(b"\x00\x00\x00\x00\xc0\x37\x01h\x05local\x00")); // SRV
        assert!(has(b"\x0cname=AltLoad"));
        assert!(p.ends_with(&[0, 4, 127, 0, 0, 1]));
    }

    #[test]
    fn refuses_bad_names() {
        let mut a = sample();
        a.instance = "x".repeat(64);
        assert!(a.packet(Ipv4Addr::LOCALHOST, TTL).is_err());
        a.instance = String::new();
        assert!(a.packet(Ipv4Addr::LOCALHOST, TTL).is_err());
    }

    /// Needs a Mac's mDNSResponder: `cargo test -- --ignored responder`.
    #[tokio::test]
    #[ignore]
    async fn responder_takes_loopback_announcements() {
        let mut a = sample();
        a.instance = format!("altload-test-{}", std::process::id());
        let wanted = a.instance.clone();
        let announcing = tokio::spawn(async move { a.keep_announcing().await });
        let out = tokio::task::spawn_blocking(|| {
            let mut child = std::process::Command::new("dns-sd")
                .args(["-B", "_remotepairing-pairable-host._tcp"])
                .stdout(std::process::Stdio::piped())
                .spawn()
                .unwrap();
            std::thread::sleep(Duration::from_secs(5));
            child.kill().unwrap();
            String::from_utf8_lossy(&child.wait_with_output().unwrap().stdout).into_owned()
        })
        .await
        .unwrap();
        announcing.abort();
        assert!(out.contains(&wanted), "{out}");
    }
}
