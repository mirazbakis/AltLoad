// Signing with a certificate another app made, such as SideStore's.
//
// A free Apple ID has very few development certificates. Revoking one to make AltLoad's
// own stops every app it signed, so AltLoad can sign with it instead, given its key.

use super::*;
use sha2::{Digest, Sha256};

/// The key to try on the next install. It replaces AltLoad's own only once Apple lists
/// its certificate on the team.
const OFFERED: &str = "offered";
/// AltLoad's own key, kept while another one is in use. An empty value can't be stored.
const OWN: &str = "key.own";
const NO_KEY: &[u8] = b"-";
const KEY: &str = "key";

fn account(apple_id: &str) -> String {
    crate::hex(&Sha256::digest(apple_id.as_bytes()))
}

fn storage() -> FileStorage {
    FileStorage::new("signing", Some("AltLoad"))
}

/// The key AltLoad signs with on this Apple ID, as PKCS#8 DER.
pub(super) fn current_key(apple_id: &str) -> Option<Vec<u8>> {
    storage().retrieve_data(&format!("{}/{KEY}", account(apple_id))).ok()?
}

/// The modulus of the key AltLoad signs with on this Apple ID.
pub(super) fn current_modulus(apple_id: &str) -> Option<Vec<u8>> {
    account::rsa_modulus(&current_key(apple_id)?).map(<[u8]>::to_vec)
}

/// Keeps the private key of a certificate on this Apple ID, as PKCS#8 DER. Returns 0.
#[no_mangle]
pub unsafe extern "C" fn altload_offer_signing_key(apple_id: *const c_char, key: *const u8, len: usize) -> i32 {
    if key.is_null() || len == 0 {
        return 2;
    }
    let apple_id = opt(apple_id, "");
    let key = std::slice::from_raw_parts(key, len);
    if apple_id.is_empty() || account::rsa_modulus(key).is_none() {
        return 2;
    }
    match storage().store_data(&format!("{}/{OFFERED}", account(&apple_id)), key) {
        Ok(()) => 0,
        Err(_) => 1,
    }
}

/// Puts an offered key to use if its certificate is on this team, and goes back to
/// AltLoad's own key once a borrowed certificate is gone. Returns the machine name of
/// the certificate to sign with, since isideload only reuses one with that name.
pub(super) async fn machine_name(
    dev: &mut DeveloperSession,
    team: &DeveloperTeam,
    apple_id: &str,
    default: &str,
    cbs: Callbacks,
) -> Result<String, String> {
    let storage = storage();
    let id = account(apple_id);
    let read = |name: &str| storage.retrieve_data(&format!("{id}/{name}")).ok().flatten();
    let offered = read(OFFERED);
    let own = read(OWN);
    if offered.is_none() && own.is_none() {
        return Ok(default.to_string());
    }

    let certs = dev.list_ios_certs(team).await.map_err(|e| err("Couldn't list certificates", e))?;
    let name_of = |key: &[u8]| {
        let modulus = account::rsa_modulus(key)?;
        certs
            .iter()
            .filter(|c| c.machine_id.is_some())
            .find(|c| c.cert_content.as_ref().and_then(|der| account::rsa_modulus(der.as_ref())) == Some(modulus))
            .map(|c| c.machine_name.clone().unwrap_or_default())
    };
    let write = |name: &str, data: &[u8]| {
        storage.store_data(&format!("{id}/{name}"), data).map_err(|e| err("Couldn't save the signing key", e))
    };

    if let Some(key) = offered {
        let _ = storage.delete(&format!("{id}/{OFFERED}"));
        if let Some(name) = name_of(&key) {
            // The first key is AltLoad's own; a second borrowed one mustn't replace it.
            if own.is_none() {
                write(OWN, read(KEY).as_deref().unwrap_or(NO_KEY))?;
            }
            write(KEY, &key)?;
            cbs.progress("Signing with the certificate you chose…", -1.0);
            return Ok(name);
        }
        cbs.progress("That certificate isn't on this Apple ID's team…", -1.0);
    }

    if let Some(own) = read(OWN) {
        if let Some(name) = read(KEY).and_then(|key| name_of(&key)) {
            return Ok(name);
        }
        // Revoked or expired since.
        if own == NO_KEY {
            let _ = storage.delete(&format!("{id}/{KEY}"));
        } else {
            write(KEY, &own)?;
        }
        let _ = storage.delete(&format!("{id}/{OWN}"));
    }
    Ok(default.to_string())
}
