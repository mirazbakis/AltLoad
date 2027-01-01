// Serialization/Desieralization borrowed from https://github.com/SideStore/apple-private-apis/blob/master/omnisette/src/remote_anisette_v3.rs

use plist::Data;
use rand::random;
use serde::{Deserialize, Deserializer, Serialize, Serializer};
use sha2::{Digest, Sha256};
use uuid::Uuid;

fn bin_serialize<S>(x: &[u8], s: S) -> Result<S::Ok, S::Error>
where
    S: Serializer,
{
    s.serialize_bytes(x)
}

fn bin_serialize_opt<S>(x: &Option<Vec<u8>>, s: S) -> Result<S::Ok, S::Error>
where
    S: Serializer,
{
    x.clone().map(Data::new).serialize(s)
}

fn bin_deserialize_opt<'de, D>(d: D) -> Result<Option<Vec<u8>>, D::Error>
where
    D: Deserializer<'de>,
{
    let s: Option<Data> = Deserialize::deserialize(d)?;
    Ok(s.map(|i| i.into()))
}

fn bin_deserialize_16<'de, D>(d: D) -> Result<[u8; 16], D::Error>
where
    D: Deserializer<'de>,
{
    let s: Data = Deserialize::deserialize(d)?;
    let s: Vec<u8> = s.into();
    Ok(s.try_into().unwrap())
}

/// The number every sideloader used to send. Since 1 January 2027 Apple answers a sign-in
/// with it with -20970, "entered incorrectly", whatever the account.
pub const REFUSED_SERIAL_NUMBER: &str = "C02000000000";

/// Ten characters without vowels, as Macs have had since 2021.
fn serial_number_for(identifier: &[u8]) -> String {
    const LETTERS: &[u8] = b"0123456789CDFGHJKLMNPQRTVWXY";
    let mut hasher = Sha256::new();
    hasher.update(b"serial number");
    hasher.update(identifier);
    hasher.finalize().iter().take(10).map(|b| LETTERS[*b as usize % LETTERS.len()] as char).collect()
}

#[derive(Serialize, Deserialize, Clone, Debug)]
pub struct AnisetteState {
    #[serde(
        serialize_with = "bin_serialize",
        deserialize_with = "bin_deserialize_16"
    )]
    pub keychain_identifier: [u8; 16],
    #[serde(
        serialize_with = "bin_serialize_opt",
        deserialize_with = "bin_deserialize_opt"
    )]
    pub adi_pb: Option<Vec<u8>>,
    /// The serial number it was made with, empty for none. Usually not there: then it's the
    /// one `serial_number()` makes from the identifier.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub serial_number: Option<String>,
}

impl Default for AnisetteState {
    fn default() -> Self {
        AnisetteState {
            keychain_identifier: random::<[u8; 16]>(),
            adi_pb: None,
            serial_number: None,
        }
    }
}

impl AnisetteState {
    pub fn new() -> AnisetteState {
        AnisetteState::default()
    }

    pub fn is_provisioned(&self) -> bool {
        self.adi_pb.is_some()
    }

    pub fn get_md_lu(&self) -> [u8; 32] {
        let mut hasher = Sha256::new();
        hasher.update(self.keychain_identifier);
        hasher.finalize().into()
    }

    /// What Apple is told. Each identity has a number of its own, always the same one.
    /// Identities made with the shared one are taken with another, so they're kept.
    pub fn serial_number(&self) -> String {
        match &self.serial_number {
            Some(serial) if serial != REFUSED_SERIAL_NUMBER => serial.clone(),
            _ => serial_number_for(&self.keychain_identifier),
        }
    }

    pub fn get_device_id(&self) -> String {
        Uuid::from_bytes(self.keychain_identifier).to_string()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn each_identity_has_a_serial_number_of_its_own() {
        let mut state = AnisetteState::new();
        let own = state.serial_number();
        assert_eq!(own.len(), 10);
        assert_eq!(own, state.clone().serial_number());
        assert_ne!(own, AnisetteState::new().serial_number());
        state.serial_number = Some(REFUSED_SERIAL_NUMBER.into());
        assert_eq!(state.serial_number(), own);
        state.serial_number = Some(String::new());
        assert_eq!(state.serial_number(), "");
    }
}
