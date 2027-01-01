// Tools › Crash Reports: the reports iOS keeps of apps that crashed, read over the tunnel.

use super::*;

use idevice::crashreportcopymobile::CrashReportCopyMobileClient;
use idevice::{Idevice, IdeviceError, ReadWrite, RsdService};

/// Apps write few; a phone with more has old ones nobody needs here.
const MOST: usize = 300;

/// Has iOS put reports it still holds back where they can be read.
struct Mover;

impl RsdService for Mover {
    fn rsd_service_name() -> std::borrow::Cow<'static, str> {
        "com.apple.crashreportmover.shim.remote".into()
    }

    async fn from_stream(stream: Box<dyn ReadWrite>) -> Result<Self, IdeviceError> {
        let mut service = Idevice::new(stream, "");
        service.rsd_checkin().await?;
        // It says "ping" once it's done.
        service.read_raw(4).await?;
        Ok(Self)
    }
}

/// "YouTube-2027-01-01-101500.ips" or "YouTube-2027-01-01-101500.000.ips": the process and
/// when it crashed. Nil for the analytics and low-memory reports that lie next to them.
fn parse_name(file: &str) -> Option<(&str, &str)> {
    let stem = file.strip_suffix(".ips")?;
    let stem = stem.split_once('.').map_or(stem, |(before, after)| if after.bytes().all(|b| b.is_ascii_digit()) { before } else { stem });
    let at = stem.len().checked_sub(18).filter(|at| stem.is_char_boundary(*at))?;
    let (process, date) = stem.split_at(at);
    let date = date.strip_prefix('-')?;
    let fits = date.bytes().enumerate().all(|(i, b)| if matches!(i, 4 | 7 | 10) { b == b'-' } else { b.is_ascii_digit() });
    let other = ["JetsamEvent", "Analytics", "stacks", "SiriSearchFeedback"].iter().any(|p| process.starts_with(p));
    (fits && !process.is_empty() && !other).then_some((process, date))
}

/// A report's file name as the app sent it back. Nothing outside the folder.
fn checked(name: &str) -> Result<&str, String> {
    match parse_name(name) {
        Some(_) if !name.contains('/') => Ok(name),
        _ => Err("That isn't a crash report.".into()),
    }
}

async fn connect(adapter: &mut AdapterHandle, handshake: &mut RsdHandshake) -> Result<CrashReportCopyMobileClient, String> {
    CrashReportCopyMobileClient::connect_rsd(adapter, handshake).await.map_err(|e| err("Couldn't open the crash reports", e))
}

pub(super) async fn list(adapter: &mut AdapterHandle, handshake: &mut RsdHandshake, cbs: Callbacks) -> Result<serde_json::Value, String> {
    cbs.progress("Reading crash reports…", -1.0);
    // Without it the newest ones may be missing, which is no reason to show none.
    let _ = tokio::time::timeout(Duration::from_secs(8), Mover::connect_rsd(adapter, handshake)).await;
    let mut reports = connect(adapter, handshake).await?;
    let files = reports.ls(None).await.map_err(|e| err("Couldn't list the crash reports", e))?;
    let mut found: Vec<(&str, &str, &str)> =
        files.iter().filter_map(|file| parse_name(file).map(|(process, date)| (date, process, file.as_str()))).collect();
    found.sort_unstable_by(|a, b| b.cmp(a));
    found.truncate(MOST);
    Ok(found.iter().map(|(date, process, file)| serde_json::json!({ "file": file, "process": process, "date": date })).collect())
}

pub(super) async fn save(adapter: &mut AdapterHandle, handshake: &mut RsdHandshake, name: &str, to: &str) -> Result<serde_json::Value, String> {
    let name = checked(name)?;
    let data = connect(adapter, handshake).await?.pull(name).await.map_err(|e| err("Couldn't read the crash report", e))?;
    std::fs::write(to, data).map_err(|e| err("Couldn't save the crash report", e))?;
    Ok(serde_json::json!({ "ok": true }))
}

pub(super) async fn remove(adapter: &mut AdapterHandle, handshake: &mut RsdHandshake, names: &[String]) -> Result<serde_json::Value, String> {
    let mut reports = connect(adapter, handshake).await?;
    for name in names {
        reports.remove(checked(name)?).await.map_err(|e| err("Couldn't delete the crash report", e))?;
    }
    Ok(serde_json::json!({ "ok": true }))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_crash_reports_are_listed() {
        assert_eq!(parse_name("YouTube-2027-01-01-101500.ips"), Some(("YouTube", "2027-01-01-101500")));
        assert_eq!(parse_name("My-App 2-2026-12-31-235959.000.ips"), Some(("My-App 2", "2026-12-31-235959")));
        for other in ["JetsamEvent-2027-01-01-101500.ips", "Analytics-2027-01-01-101500.ips.ca.synced", "é.ips", "Retired", "x.ips", "-2027-01-01-101500.ips"] {
            assert_eq!(parse_name(other), None, "{other}");
        }
        assert!(checked("../App-2027-01-01-101500.ips").is_err());
    }
}
