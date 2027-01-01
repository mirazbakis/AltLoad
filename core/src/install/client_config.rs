// What the user set by hand in Settings › Anisette › Client Config: what a sign-in tells
// Apple about the device it comes from. The names are the ones in SideStore's file.

use super::*;

use isideload::anisette::remote_v3::{state::REFUSED_SERIAL_NUMBER, DeviceOverrides};
use isideload::anisette::AnisetteClientInfo;
use serde::Deserialize;
use std::sync::RwLock;

#[derive(Clone, Debug, Default, PartialEq, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub(super) struct ClientConfig {
    client_info: String,
    user_agent: String,
    #[serde(rename = "customDeviceID")]
    custom_device_id: String,
    #[serde(rename = "customLocalUserID")]
    custom_local_user_id: String,
    custom_serial_number: String,
    custom_routing_info: String,
    custom_locale: String,
    custom_time_zone: String,
    custom_xcode_version: String,
}

static CURRENT: RwLock<Option<ClientConfig>> = RwLock::new(None);

pub(super) fn current() -> ClientConfig {
    CURRENT.read().ok().and_then(|c| c.clone()).unwrap_or_default()
}

impl ClientConfig {
    /// The values that make it another device to Apple. An identity, and the token made
    /// with it, only work as the device they were made as.
    pub(super) fn device(&self) -> String {
        [
            ("client", &self.client_info),
            ("device", &self.custom_device_id),
            ("user", &self.custom_local_user_id),
            ("serial", &self.custom_serial_number),
        ]
        .iter()
        .filter(|(_, value)| !value.is_empty())
        .map(|(name, value)| format!("{name}={value}\n"))
        .collect()
    }

    pub(super) fn overrides(&self) -> DeviceOverrides {
        DeviceOverrides {
            device_id: self.custom_device_id.clone(),
            local_user_id: self.custom_local_user_id.clone(),
            serial_number: self.custom_serial_number.clone(),
            routing_info: self.custom_routing_info.clone(),
            locale: self.custom_locale.clone(),
            time_zone: self.custom_time_zone.clone(),
        }
    }

    pub(super) fn apply(&self, info: &mut AnisetteClientInfo) {
        if !self.client_info.is_empty() {
            info.client_info = self.client_info.clone();
        }
        if !self.user_agent.is_empty() {
            info.user_agent = self.user_agent.clone();
        }
        if !self.custom_xcode_version.is_empty() {
            info.xcode_version = Some(self.custom_xcode_version.clone());
        }
    }
}

/// Uses this for every sign-in from now on. NULL or "{}" for AltLoad's own values.
/// Returns 0, or 2 when it can't be read.
#[no_mangle]
pub unsafe extern "C" fn altload_set_client_config(json: *const c_char) -> i32 {
    let Ok(mut config) = serde_json::from_str::<ClientConfig>(&opt(json, "{}")) else { return 2 };
    // Typed in or imported while Apple still took it.
    if config.custom_serial_number == REFUSED_SERIAL_NUMBER {
        config.custom_serial_number.clear();
    }
    match CURRENT.write() {
        Ok(mut current) => {
            *current = Some(config);
            0
        }
        Err(_) => 2,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sidestores_file_is_read() {
        let config: ClientConfig = serde_json::from_str(
            r#"{"clientInfo":"<x>","customDeviceID":"ID","customSerialNumber":"C02X","customLocale":"tr_TR","other":1}"#,
        ).unwrap();
        assert_eq!(config.device(), "client=<x>\ndevice=ID\nserial=C02X\n");
        assert_eq!(config.overrides().locale, "tr_TR");
        let mut info = AnisetteClientInfo { client_info: "a".into(), user_agent: "b".into(), xcode_version: None };
        config.apply(&mut info);
        assert_eq!((info.client_info.as_str(), info.user_agent.as_str()), ("<x>", "b"));
        assert_eq!(ClientConfig::default().device(), "");
    }
}
