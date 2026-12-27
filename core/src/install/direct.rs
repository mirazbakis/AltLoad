// The way to this iPhone's lockdownd without a VPN, for pairing files made with a
// computer.
//
// Since iOS 26.4 lockdownd only takes connections whose addresses belong to a real local
// network, and an app may not connect to its port over loopback. Both are met by an IPv6
// socket tied to lo0 that carries IPv4 addresses (::ffff:a.b.c.d) and comes from this
// iPhone's own Wi-Fi or Personal Hotspot address. zhosix described this in the ldprobe
// research note; the code here is AltLoad's own.

use std::future::Future;
use std::net::{Ipv4Addr, SocketAddr, SocketAddrV6};
use std::os::fd::AsRawFd;
use std::pin::Pin;
use std::sync::Mutex;

use idevice::pairing_file::PairingFile;
use idevice::provider::IdeviceProvider;
use idevice::{Idevice, IdeviceError};
use tokio::net::{TcpSocket, TcpStream};

#[derive(Debug)]
pub(super) struct DirectProvider {
    pub(super) address: Ipv4Addr,
    pub(super) pairing_file: PairingFile,
    pub(super) label: String,
}

impl IdeviceProvider for DirectProvider {
    fn connect(&self, port: u16) -> Pin<Box<dyn Future<Output = Result<Idevice, IdeviceError>> + Send>> {
        let (address, label) = (self.address, self.label.clone());
        Box::pin(async move { Ok(Idevice::new(Box::new(connect(address, port).await?), label)) })
    }

    fn label(&self) -> &str {
        &self.label
    }

    fn get_pairing_file(&self) -> Pin<Box<dyn Future<Output = Result<PairingFile, IdeviceError>> + Send>> {
        let file = self.pairing_file.clone();
        Box::pin(async move { Ok(file) })
    }
}

/// From `address` to itself, over lo0.
async fn connect(address: Ipv4Addr, port: u16) -> std::io::Result<TcpStream> {
    let mapped = |port| SocketAddr::V6(SocketAddrV6::new(address.to_ipv6_mapped(), port, 0, 0));
    let socket = TcpSocket::new_v6()?;
    let fd = socket.as_raw_fd();
    set(fd, libc::IPPROTO_IPV6, libc::IPV6_V6ONLY, 0)?;
    #[cfg(target_vendor = "apple")]
    {
        let lo0 = unsafe { libc::if_nametoindex(c"lo0".as_ptr()) };
        if lo0 == 0 {
            return Err(std::io::Error::last_os_error());
        }
        set(fd, libc::IPPROTO_IPV6, libc::IPV6_BOUND_IF, lo0 as libc::c_int)?;
    }
    socket.bind(mapped(0))?;
    socket.connect(mapped(port)).await
}

fn set(fd: libc::c_int, level: libc::c_int, name: libc::c_int, value: libc::c_int) -> std::io::Result<()> {
    let size = std::mem::size_of::<libc::c_int>() as libc::socklen_t;
    match unsafe { libc::setsockopt(fd, level, name, (&value as *const libc::c_int).cast(), size) } {
        0 => Ok(()),
        _ => Err(std::io::Error::last_os_error()),
    }
}

/// This iPhone's address on Wi-Fi (en…) or, without it, on its Personal Hotspot (bridge…).
pub(super) fn local_address() -> Option<Ipv4Addr> {
    let mut found: Vec<(bool, Ipv4Addr)> = Vec::new();
    unsafe {
        let mut head: *mut libc::ifaddrs = std::ptr::null_mut();
        if libc::getifaddrs(&mut head) != 0 {
            return None;
        }
        let mut entry = head;
        while !entry.is_null() {
            let e = &*entry;
            entry = e.ifa_next;
            if e.ifa_addr.is_null() || (*e.ifa_addr).sa_family as libc::c_int != libc::AF_INET || e.ifa_flags & libc::IFF_UP as libc::c_uint == 0 {
                continue;
            }
            let name = std::ffi::CStr::from_ptr(e.ifa_name).to_string_lossy();
            let ip = Ipv4Addr::from(u32::from_be(std::ptr::read_unaligned(e.ifa_addr.cast::<libc::sockaddr_in>()).sin_addr.s_addr));
            if (name.starts_with("en") || name.starts_with("bridge")) && !ip.is_link_local() {
                found.push((name.starts_with("bridge"), ip));
            }
        }
        libc::freeifaddrs(head);
    }
    found.sort();
    found.first().map(|(_, ip)| *ip)
}

/// The address it last failed from. It's asked again once the network changes or AltLoad
/// is opened again, so every connection through the VPN doesn't wait for this first.
static FAILED: Mutex<Option<Ipv4Addr>> = Mutex::new(None);

pub(super) fn worth_trying(address: Ipv4Addr) -> bool {
    FAILED.lock().map_or(true, |failed| *failed != Some(address))
}

pub(super) fn note(address: Ipv4Addr, worked: bool) {
    if let Ok(mut failed) = FAILED.lock() {
        *failed = (!worked).then_some(address);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};

    #[tokio::test]
    async fn an_ipv4_listener_sees_our_own_address() {
        // Without a network there's no address to come from.
        let Some(address) = local_address() else { return };
        let listener = tokio::net::TcpListener::bind((address, 0)).await.unwrap();
        let port = listener.local_addr().unwrap().port();
        let client = tokio::spawn(async move { connect(address, port).await });
        let (mut served, from) = listener.accept().await.unwrap();
        assert_eq!(from.ip(), std::net::IpAddr::V4(address));
        served.write_all(b"hi").await.unwrap();
        let mut got = [0u8; 2];
        client.await.unwrap().unwrap().read_exact(&mut got).await.unwrap();
        assert_eq!(&got, b"hi");
    }

    #[test]
    fn a_failure_counts_until_the_address_changes() {
        let (a, b) = (Ipv4Addr::new(192, 0, 2, 1), Ipv4Addr::new(192, 0, 2, 2));
        note(a, false);
        assert!(!worth_trying(a) && worth_trying(b));
        note(a, true);
        assert!(worth_trying(a));
    }
}
