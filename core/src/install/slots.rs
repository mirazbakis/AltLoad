// Getting AltLoad its certificate when Apple says there's no room, and revoking.
//
// Apple has two kinds of development certificate, each with its own limit. "iOS
// Development" is the older one, requested and revoked through the plist service
// isideload uses. Xcode makes "Apple Development" ones through a newer service. The
// older service lists those too, but answers 7252 when asked to revoke one.

use super::*;
use isideload::util::callbacks::MaxCertsCallback;

const SERVICES: &str = "https://developerservices2.apple.com/services/v1/certificates";
const NO_ROOM: &str = "Developer error 7460";
const NOT_AN_IOS_ONE: &str = "Developer error 7252";

pub(super) fn no_room(error: &str) -> bool {
    error.contains(NO_ROOM)
}

/// Whether this is an "Apple Development" certificate, such as the one Xcode signs with.
pub(super) fn made_for_every_platform(cert: &DevelopmentCertificate) -> bool {
    cert.certificate_platform.is_none() && cert.certificate_type.as_ref().is_none_or(|t| t.platform.is_none())
}

/// Makes sure Apple lists a certificate for AltLoad's key, and returns the machine name
/// it has, since isideload only reuses one with that name. Revokes only what the user picks.
pub(super) async fn ensure_certificate<C: MaxCertsCallback>(
    dev: &mut DeveloperSession,
    team: &DeveloperTeam,
    apple_id: &str,
    machine_name: &str,
    ask: &C,
    cbs: Callbacks,
    check: &impl Fn() -> Result<(), String>,
) -> Result<String, String> {
    let storage = FileStorage::new("signing", Some("AltLoad"));
    let mut revoked: Vec<String> = Vec::new();
    for _ in 0..4 {
        check()?;
        // Reuses the certificate, or requests an iOS one. Makes the key on the first run.
        let got = CertificateIdentity::retrieve(machine_name, apple_id, dev, team, &storage, &MaxCertsBehavior::<C>::Error).await;
        let refused = match got {
            Ok(_) => return Ok(machine_name.to_string()),
            Err(e) => err("Couldn't get a signing certificate", e),
        };
        if refused.contains(CERT_NOT_LISTED) {
            return wait_until_listed(dev, team, apple_id, check).await?.ok_or(refused);
        }
        if !no_room(&refused) {
            return Err(refused);
        }

        let certs = dev.list_ios_certs(team).await.map_err(|e| err("Couldn't list certificates", e))?;
        cbs.progress(&format!("Note: No room for an iOS certificate. Apple lists {}", summary(&certs)), -1.0);
        // There all along, under another name or missed by a failed list.
        if let Some(name) = own_name(&certs, apple_id) {
            return Ok(name);
        }

        match request_newer(dev, team, apple_id, machine_name).await {
            Ok(()) => {
                cbs.progress("Note: Got an Apple Development certificate instead, nothing revoked", -1.0);
                return wait_until_listed(dev, team, apple_id, check)
                    .await?
                    .ok_or_else(|| "Apple made a certificate but doesn't list it yet. Try again in a minute.".to_string());
            }
            Err(e) => cbs.progress(&format!("Note: No Apple Development certificate either: {e}"), -1.0),
        }
        check()?;

        // Apple can list a certificate for a moment after it's revoked.
        let choices: Vec<_> = certs
            .into_iter()
            .filter(|c| c.serial_number.as_ref().is_some_and(|s| !revoked.contains(s)))
            .collect();
        if choices.is_empty() {
            return Err(refused);
        }
        let picked = ask(choices.clone()).await.map_err(|e| err("Couldn't ask which certificate to revoke", e))?;
        check()?;
        let Some(picked) = picked else { return Err(refused) };
        for serial in picked {
            revoke(dev, team, &serial, &choices).await?;
            revoked.push(serial);
        }
        tokio::time::sleep(Duration::from_secs(2)).await;
    }
    Err("Apple still says this Apple ID has no room for a certificate. Try again in a few minutes.".into())
}

/// Revokes a certificate through the service that knows it.
pub(super) async fn revoke(
    dev: &mut DeveloperSession,
    team: &DeveloperTeam,
    serial: &str,
    certs: &[DevelopmentCertificate],
) -> Result<(), String> {
    let refused = match dev.revoke_development_cert(team, serial, None::<DeveloperDeviceType>).await {
        Ok(()) => return Ok(()),
        Err(e) => err("Couldn't revoke the certificate", e),
    };
    let id = certs.iter().find(|c| c.serial_number.as_deref() == Some(serial)).and_then(|c| c.certificate_id.clone());
    let Some(id) = id.filter(|id| refused.contains(NOT_AN_IOS_ONE) && id.chars().all(|c| c.is_ascii_alphanumeric())) else {
        return Err(refused);
    };
    let body = serde_json::json!({ "urlEncodedQueryParams": format!("teamId={}", team.team_id) });
    send(dev, &format!("{SERVICES}/{id}"), body, true).await.map_err(|e| format!("Couldn't revoke the certificate: {e}"))
}

async fn request_newer(dev: &mut DeveloperSession, team: &DeveloperTeam, apple_id: &str, machine_name: &str) -> Result<(), String> {
    let key = borrowed::current_key(apple_id).ok_or("no signing key")?;
    let machine_id = uuid::Uuid::new_v4().to_string().to_uppercase();
    send(dev, SERVICES, request_body(&team.team_id, &csr(&key)?, &machine_id, machine_name), false).await
}

fn request_body(team_id: &str, csr: &str, machine_id: &str, machine_name: &str) -> serde_json::Value {
    serde_json::json!({
        "data": {
            "type": "certificates",
            "attributes": {
                "teamId": team_id,
                "certificateType": "DEVELOPMENT",
                "csrContent": csr,
                "machineId": machine_id,
                "machineName": machine_name,
            },
        },
    })
}

/// The same request isideload makes for the key.
fn csr(key: &[u8]) -> Result<String, String> {
    use rcgen::{CertificateParams, DistinguishedName, DnType, KeyPair, PKCS_RSA_SHA256};
    let failed = |e: rcgen::Error| err("Couldn't make the certificate request", e);
    let mut params = CertificateParams::new(vec![]).map_err(failed)?;
    params.distinguished_name = DistinguishedName::new();
    params.distinguished_name.push(DnType::CountryName, "US");
    params.distinguished_name.push(DnType::CommonName, "AltLoad");
    let key = KeyPair::from_pkcs8_der_and_sign_algo(&key.into(), &PKCS_RSA_SHA256).map_err(failed)?;
    params.serialize_request(&key).and_then(|r| r.pem()).map_err(failed)
}

async fn send(dev: &mut DeveloperSession, url: &str, body: serde_json::Value, delete: bool) -> Result<(), String> {
    let mut headers = dev.get_headers().await.map_err(|e| err("Couldn't get the anisette data", e))?;
    for name in ["Content-Type", "Accept"] {
        headers.insert(name, "application/vnd.api+json".parse().map_err(|e| err("Bad header", e))?);
    }
    if delete {
        headers.insert("X-HTTP-Method-Override", "DELETE".parse().map_err(|e| err("Bad header", e))?);
    }
    let request = dev.get_grandslam_client().post(url).map_err(|e| err("Couldn't reach Apple", e))?;
    let response = request
        .headers(headers)
        .body(body.to_string())
        .send()
        .await
        .map_err(|e| err("Couldn't reach Apple", e))?;
    let status = response.status().as_u16();
    let text = response.text().await.unwrap_or_default();
    match refusal(status, &text) {
        None => Ok(()),
        Some(why) => Err(why),
    }
}

/// What Apple's newer service refused, if it did.
fn refusal(status: u16, text: &str) -> Option<String> {
    let error = serde_json::from_str::<serde_json::Value>(text).ok().and_then(|v| v["errors"].get(0).cloned());
    if error.is_none() && (200..300).contains(&status) {
        return None;
    }
    let part = |name: &str| error.as_ref().and_then(|e| e[name].as_str()).unwrap_or_default().to_string();
    let why = [part("code"), part("detail")].into_iter().filter(|s| !s.is_empty()).collect::<Vec<_>>().join(": ");
    Some(if why.is_empty() { format!("Apple answered {status}") } else { format!("Apple answered {status}, {why}") })
}

/// The machine name of the listed certificate that belongs to AltLoad's key.
fn own_name(certs: &[DevelopmentCertificate], apple_id: &str) -> Option<String> {
    let modulus = borrowed::current_modulus(apple_id)?;
    certs
        .iter()
        .filter(|c| c.machine_id.is_some())
        .find(|c| c.cert_content.as_ref().and_then(|der| account::rsa_modulus(der.as_ref())) == Some(modulus.as_slice()))
        .map(|c| c.machine_name.clone().unwrap_or_default())
}

async fn wait_until_listed(
    dev: &mut DeveloperSession,
    team: &DeveloperTeam,
    apple_id: &str,
    check: &impl Fn() -> Result<(), String>,
) -> Result<Option<String>, String> {
    for wait in [0, 2, 3, 4, 5, 5, 5] {
        tokio::time::sleep(Duration::from_secs(wait)).await;
        check()?;
        let certs = dev.list_ios_certs(team).await.unwrap_or_default();
        if let Some(name) = own_name(&certs, apple_id) {
            return Ok(Some(name));
        }
    }
    Ok(None)
}

/// The certificates for the log, without names or whole serials.
fn summary(certs: &[DevelopmentCertificate]) -> String {
    let each: Vec<String> = certs
        .iter()
        .map(|c| {
            let kind = c.certificate_type.as_ref().and_then(|t| t.name.as_deref()).unwrap_or("unknown type");
            let platform = if made_for_every_platform(c) { "every platform" } else { "iOS" };
            let serial = c.serial_number.as_deref().and_then(|s| s.get(..6)).unwrap_or("no serial");
            let max = c.certificate_type.as_ref().and_then(|t| t.max_active_certs).map_or("?".into(), |m| m.to_string());
            format!("{kind} ({platform}, {serial}, {}, limit {max})", c.status.as_deref().unwrap_or("no status"))
        })
        .collect();
    format!("{}: {}", certs.len(), each.join("; "))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_full_team_counts_as_no_room() {
        assert!(no_room("● Developer error 7460: Maximum number of certificates reached"));
        assert!(!no_room("● Developer error 7252: There is no 'ios' certificate with serial number 'AA'"));
    }

    #[test]
    fn refusals_are_read_from_the_newer_service() {
        assert_eq!(refusal(204, ""), None);
        assert_eq!(refusal(201, r#"{"data":{"type":"certificates"}}"#), None);
        let full = r#"{"errors":[{"status":"409","code":"ENTITY_ERROR","detail":"You already have a current certificate"}]}"#;
        assert_eq!(refusal(409, full).unwrap(), "Apple answered 409, ENTITY_ERROR: You already have a current certificate");
        assert_eq!(refusal(502, "<html>").unwrap(), "Apple answered 502");
    }

    #[test]
    fn the_request_asks_for_an_apple_development_certificate() {
        use rsa::pkcs8::EncodePrivateKey;
        let key = rsa::RsaPrivateKey::new(&mut rsa::rand_core::OsRng, 2048).unwrap();
        assert!(csr(key.to_pkcs8_der().unwrap().as_bytes()).unwrap().contains("BEGIN CERTIFICATE REQUEST"));
        let body = request_body("TEAM", "CSR", "ID", "AltLoad");
        assert_eq!(body["data"]["attributes"]["certificateType"], "DEVELOPMENT");
        assert_eq!(body["data"]["attributes"]["teamId"], "TEAM");
    }

    #[test]
    fn xcodes_certificate_is_told_apart() {
        let cert = |platform: Option<&str>| DevelopmentCertificate {
            name: None,
            certificate_id: None,
            serial_number: None,
            machine_id: None,
            machine_name: None,
            cert_content: None,
            certificate_platform: platform.map(str::to_string),
            certificate_type: None,
            status: None,
            status_code: None,
            expiration_date: None,
        };
        assert!(made_for_every_platform(&cert(None)));
        assert!(!made_for_every_platform(&cert(Some("ios"))));
    }
}
