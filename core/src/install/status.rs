// Tools › This iPhone: its battery and storage, and restarting it.

use super::*;

use idevice::afc::AfcClient;
use idevice::diagnostics_relay::DiagnosticsRelayClient;
use idevice::RsdService;

fn number(d: &plist::Dictionary, keys: &[&str]) -> Option<i64> {
    keys.iter().find_map(|k| d.get(k).and_then(|v| v.as_signed_integer()))
}

/// The battery from iOS's own registry. Capacities in mAh; iOS gives the charge in percent
/// under one name and in mAh under another.
fn battery(d: &plist::Dictionary) -> serde_json::Value {
    let design = number(d, &["DesignCapacity"]).filter(|n| *n > 0);
    let full = number(d, &["NominalChargeCapacity", "AppleRawMaxCapacity"]).filter(|n| *n > 100);
    let health = design.zip(full).map(|(design, full)| (full * 100 / design).min(100));
    serde_json::json!({
        "charge": number(d, &["CurrentCapacity"]).filter(|n| (0..=100).contains(n)),
        "cycles": number(d, &["CycleCount"]),
        "design": design,
        "full": full,
        "health": health,
        // In hundredths of a degree.
        "temperature": number(d, &["Temperature"]).map(|t| t as f64 / 100.0),
        "charging": d.get("IsCharging").and_then(|v| v.as_boolean()),
    })
}

pub(super) async fn read(adapter: &mut AdapterHandle, handshake: &mut RsdHandshake, cbs: Callbacks) -> Result<serde_json::Value, String> {
    cbs.progress("Reading this device…", -1.0);
    // Each is only a detail: one that can't be read is left out.
    let battery = match DiagnosticsRelayClient::connect_rsd(adapter, handshake).await {
        Ok(mut diagnostics) => diagnostics.ioregistry(None, None, Some("IOPMPowerSource")).await.ok().flatten().map(|d| battery(&d)),
        Err(_) => None,
    };
    let storage = match AfcClient::connect_rsd(adapter, handshake).await {
        Ok(mut afc) => afc.get_device_info().await.ok().map(|d| serde_json::json!({ "total": d.total_bytes, "free": d.free_bytes })),
        Err(_) => None,
    };
    let property = |name: &str| handshake.properties.get(name).and_then(|v| v.as_string()).unwrap_or_default();
    Ok(serde_json::json!({
        "product": property("ProductType"), "version": property("OSVersion"), "build": property("BuildVersion"),
        "battery": battery, "storage": storage,
    }))
}

pub(super) async fn restart(adapter: &mut AdapterHandle, handshake: &mut RsdHandshake) -> Result<serde_json::Value, String> {
    let mut diagnostics =
        DiagnosticsRelayClient::connect_rsd(adapter, handshake).await.map_err(|e| err("Couldn't reach the restart service", e))?;
    diagnostics.restart().await.map_err(|e| err("iOS didn't restart", e))?;
    Ok(serde_json::json!({ "ok": true }))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn battery_health_needs_real_capacities() {
        let read = |pairs: &[(&str, i64)]| battery(&pairs.iter().map(|(k, v)| (k.to_string(), plist::Value::from(*v))).collect());
        let b = read(&[("DesignCapacity", 3000), ("NominalChargeCapacity", 2700), ("CurrentCapacity", 81), ("CycleCount", 210), ("Temperature", 3120)]);
        assert_eq!((b["health"].as_i64(), b["charge"].as_i64(), b["temperature"].as_f64()), (Some(90), Some(81), Some(31.2)));
        // 100 is a percentage here, and no capacity.
        assert!(read(&[("DesignCapacity", 3000), ("NominalChargeCapacity", 100)])["health"].is_null());
        assert!(read(&[])["cycles"].is_null());
    }
}
