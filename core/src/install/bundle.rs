// Unpacking the IPA, AltStore's runtime keys, capabilities and reading back what was installed.

use super::*;

/// Unzips the IPA into a fresh temp dir and finds the .app inside it.
/// Returns `(work_dir, app_dir)`; the caller removes `work_dir` when done.
pub(super) fn unpack_ipa(ipa_path: &str) -> Result<(PathBuf, PathBuf), String> {
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or_default();
    let work = std::env::temp_dir().join(format!("altload-{stamp}"));
    std::fs::create_dir_all(&work).map_err(|e| err("temp dir", e))?;

    let file = std::fs::File::open(ipa_path).map_err(|e| err("Couldn't open the IPA", e))?;
    let mut archive = zip::ZipArchive::new(file).map_err(|e| err("Not a valid IPA", e))?;
    archive
        .extract(&work)
        .map_err(|e| err("Couldn't unpack the IPA", e))?;
    make_writable(&work);

    let payload = work.join("Payload");
    let found = std::fs::read_dir(&payload)
        .map_err(|e| err("IPA has no Payload folder", e))
        .and_then(|entries| {
            entries
                .filter_map(Result::ok)
                .map(|e| e.path())
                .find(|p| p.extension().is_some_and(|x| x == "app"))
                .ok_or_else(|| "IPA has no .app bundle".to_string())
        });
    match found {
        Ok(app_dir) => Ok((work, app_dir)),
        Err(e) => {
            let _ = std::fs::remove_dir_all(&work);
            Err(e)
        }
    }
}

/// Signing opens every file for reading and writing, and unpacking gives files the
/// permissions they have in the IPA. Frameworks copied from a package are often read-only
/// there, which ended in "Permission denied" (#46), and setuid bits, which apps can't have,
/// in "Operation not permitted".
pub(super) fn make_writable(root: &Path) {
    use std::os::unix::fs::PermissionsExt;
    let mut stack = vec![root.to_path_buf()];
    while let Some(path) = stack.pop() {
        // Not followed: a link could point outside the app.
        let Ok(meta) = std::fs::symlink_metadata(&path) else { continue };
        if meta.is_symlink() {
            continue;
        }
        let mode = meta.permissions().mode() & 0o7777;
        let wanted = (mode & 0o777) | if meta.is_dir() { 0o755 } else { 0o644 };
        if mode != wanted {
            let _ = std::fs::set_permissions(&path, std::fs::Permissions::from_mode(wanted));
        }
        if meta.is_dir() {
            stack.extend(std::fs::read_dir(&path).into_iter().flatten().filter_map(Result::ok).map(|e| e.path()));
        }
    }
}

/// Unpacks a .zip into a folder that exists. 0 when it worked.
#[no_mangle]
pub unsafe extern "C" fn altload_unzip(zip: *const c_char, folder: *const c_char) -> i32 {
    let (zip, folder) = (opt(zip, ""), opt(folder, ""));
    let unpacked = std::fs::File::open(zip)
        .map_err(|_| ())
        .and_then(|file| zip::ZipArchive::new(file).map_err(|_| ()))
        .and_then(|mut archive| archive.extract(folder).map_err(|_| ()));
    i32::from(unpacked.is_err())
}

/// Writes the device keys AltStore reads from the app's Info.plist.
pub(super) fn stamp_app(app_dir: &Path, udid: &str, server_id: &str) -> Result<(), String> {
    // AltServer normally writes these. AltStore reads ALTDeviceID to know which
    // device it runs on. ALTServerID is the server it would look for to refresh.
    // AltLoad does the refreshing, so that ID is simply AltLoad's own.
    let info_path = app_dir.join("Info.plist");
    let mut info: plist::Dictionary =
        plist::from_file(&info_path).map_err(|e| err("Couldn't read Info.plist", e))?;
    info.insert("ALTDeviceID".into(), plist::Value::String(udid.to_string()));
    info.insert("ALTServerID".into(), plist::Value::String(server_id.to_string()));
    plist::to_file_binary(&info_path, &info).map_err(|e| err("Couldn't write Info.plist", e))?;

    Ok(())
}

pub(super) const ALTSTORE_BETA_BUNDLE_ID: &str = "com.rileytestut.AltStore.Beta";

pub(super) fn bundle_id_of(app: &Path) -> String {
    plist::from_file::<_, plist::Dictionary>(app.join("Info.plist"))
        .ok()
        .and_then(|info| info.get("CFBundleIdentifier").and_then(|v| v.as_string()).map(str::to_string))
        .unwrap_or_default()
}

/// Enables `capabilities` (App Store Connect capability IDs) on the App ID that
/// `sign_app` will use for this bundle, creating the App ID if it doesn't exist yet.
/// Same JSON:API call isideload makes for INCREASED_MEMORY_LIMIT, one capability
/// at a time so the error names the one Apple refused (paid-only ones fail on a
/// free Apple ID). One that starts with "?" is left out when Apple refuses it.
pub(super) async fn enable_capabilities(
    dev: &mut DeveloperSession,
    team: &DeveloperTeam,
    app: &Path,
    capabilities: &[String],
) -> Result<(), String> {
    let bundle_id = bundle_id_of(app);
    if bundle_id.is_empty() {
        return Err("Couldn't read the app's bundle ID.".into());
    }
    // sign_app registers the main app as <bundle id>.<team id>.
    let identifier = format!("{bundle_id}.{}", team.team_id);
    let name = plist::from_file::<_, plist::Dictionary>(app.join("Info.plist"))
        .ok()
        .and_then(|info| {
            info.get("CFBundleDisplayName")
                .or_else(|| info.get("CFBundleName"))
                .and_then(|v| v.as_string())
                .map(str::to_string)
        })
        .unwrap_or_else(|| bundle_id.clone());

    let existing = dev
        .list_app_ids(team, None::<DeveloperDeviceType>)
        .await
        .map_err(|e| err("Couldn't list App IDs", e))?;
    let app_id = match existing.app_ids.into_iter().find(|a| a.identifier == identifier) {
        Some(app_id) => app_id,
        None => dev
            .add_app_id(team, &name, &identifier, None::<DeveloperDeviceType>)
            .await
            .map_err(|e| err("Couldn't register the App ID", e))?,
    };

    for capability in capabilities {
        let optional = capability.starts_with('?');
        let capability = capability.trim_start_matches('?');
        let body = serde_json::json!({
            "data": {
                "type": "bundleIds",
                "id": app_id.app_id_id,
                "attributes": {
                    "identifier": app_id.identifier,
                    "seedId": team.team_id,
                    "teamId": team.team_id,
                    "name": app_id.name,
                    "bundleType": "bundle",
                    "hasExclusiveManagedCapabilities": false
                },
                "relationships": {
                    "bundleIdCapabilities": {
                        "data": [{
                            "type": "bundleIdCapabilities",
                            "attributes": { "enabled": true, "settings": [] },
                            "relationships": {
                                "capability": { "data": { "type": "capabilities", "id": capability } }
                            }
                        }]
                    }
                }
            }
        });

        let mut headers = dev
            .get_headers()
            .await
            .map_err(|e| err("Couldn't get anisette headers", e))?;
        headers.insert("Content-Type", "application/vnd.api+json".parse().expect("static header"));
        headers.insert("Accept", "application/vnd.api+json".parse().expect("static header"));

        let url = format!(
            "https://developerservices2.apple.com/services/v1/bundleIds/{}",
            app_id.app_id_id
        );
        let response = dev
            .get_grandslam_client()
            .patch(&url)
            .map_err(|e| err("Couldn't build the request", e))?
            .headers(headers)
            .body(body.to_string())
            .send()
            .await
            .map_err(|e| err(&format!("Couldn't enable {capability}"), e))?;
        if !response.status().is_success() {
            if optional {
                continue;
            }
            let status = response.status();
            let text = response.text().await.unwrap_or_default();
            let detail = serde_json::from_str::<serde_json::Value>(&text)
                .ok()
                .and_then(|v| v["errors"][0]["detail"].as_str().map(str::to_string))
                .unwrap_or_else(|| format!("HTTP {status}"));
            return Err(format!(
                "Apple wouldn't enable {capability}: {detail}\n\nSome entitlements need a paid Apple Developer account. Turn it off in Tools › Entitlements and try again."
            ));
        }
    }
    Ok(())
}

/// What isideload's `apply_special_app_behavior` writes for AltStore:
/// ALTAppGroups (the group isideload registers, `group.<bundle id>.<team>`),
/// ALTCertificateID and ALTCertificate.p12 (password: the certificate's machine ID).
/// Runs before `sign_app`, which reads the bundle from disk, so it all gets signed.
pub(super) async fn inject_store_keys(app: &Path, bundle_id: &str, team_id: &str, cert: &CertificateIdentity) -> Result<(), String> {
    let info_path = app.join("Info.plist");
    let mut info: plist::Dictionary =
        plist::from_file(&info_path).map_err(|e| err("Couldn't read Info.plist", e))?;
    let group = format!("group.{bundle_id}.{team_id}");
    info.insert(
        "ALTAppGroups".into(),
        plist::Value::Array(vec![plist::Value::String(group)]),
    );
    info.insert(
        "ALTCertificateID".into(),
        plist::Value::String(cert.get_serial_number()),
    );
    plist::to_file_binary(&info_path, &info).map_err(|e| err("Couldn't write Info.plist", e))?;

    let p12 = cert
        .as_p12(&cert.machine_id)
        .await
        .map_err(|e| err("Couldn't export the certificate", e))?;
    std::fs::write(app.join("ALTCertificate.p12"), p12)
        .map_err(|e| err("Couldn't write ALTCertificate.p12", e))?;
    Ok(())
}

/// Where AltStore reads its pairing file: `ALTPairingFile.dat` in the bundle.
const ALT_PAIRING_FILE: &str = "ALTPairingFile.dat";

/// The pairing file AltStore gets, with this iPhone's UDID in it, as the other
/// stores' copies have. None when it can't be read.
pub(super) fn pairing_for_altstore(path: &str, udid: &str) -> Option<Vec<u8>> {
    let raw = std::fs::read(path).ok()?;
    Some(with_udid(&raw, udid).unwrap_or(raw))
}

/// None when the file isn't a property list dictionary, or already names a UDID.
fn with_udid(raw: &[u8], udid: &str) -> Option<Vec<u8>> {
    let mut record: plist::Dictionary = plist::from_bytes(raw).ok()?;
    let named = record.get("UDID").and_then(|v| v.as_string()).is_some_and(|s| !s.is_empty());
    if named || udid.is_empty() {
        return None;
    }
    record.insert("UDID".into(), plist::Value::String(udid.to_string()));
    let mut out = Vec::new();
    plist::to_writer_xml(&mut out, &record).ok()?;
    Some(out)
}

/// What isideload's `apply_special_app_behavior` writes for AltStore's pairing file,
/// for AltStore Beta: the nonce, then the file under AES-256-GCM, keyed with the
/// SHA-256 of the certificate's machine ID. Runs before `sign_app`, so it gets signed.
pub(super) fn seal_pairing_file(app: &Path, cert: &CertificateIdentity, pairing: &[u8]) -> Result<(), String> {
    let sealed = seal(cert.machine_id.as_bytes(), pairing)?;
    std::fs::write(app.join(ALT_PAIRING_FILE), sealed)
        .map_err(|e| err("Couldn't write the pairing file for AltStore", e))
}

fn seal(secret: &[u8], data: &[u8]) -> Result<Vec<u8>, String> {
    use aes_gcm::{aead::{Aead, Generate}, Aes256Gcm, KeyInit, Nonce};
    use sha2::{Digest, Sha256};

    let key = Sha256::digest(secret);
    let cipher = Aes256Gcm::new(&key);
    let nonce = Nonce::generate();
    let ciphertext = cipher
        .encrypt(&nonce, data)
        .map_err(|e| err("Couldn't seal the pairing file for AltStore", e))?;
    let mut sealed = Vec::with_capacity(nonce.len() + ciphertext.len());
    sealed.extend_from_slice(&nonce);
    sealed.extend_from_slice(&ciphertext);
    Ok(sealed)
}

pub(super) fn read_installed(app: &Path) -> Installed {
    let info: plist::Dictionary = plist::from_file(app.join("Info.plist")).unwrap_or_default();
    let s = |k: &str| {
        info.get(k)
            .and_then(|v| v.as_string())
            .unwrap_or_default()
            .to_string()
    };
    let name = {
        let d = s("CFBundleDisplayName");
        if d.is_empty() { s("CFBundleName") } else { d }
    };

    let profile = read_profile(&app.join("embedded.mobileprovision"));
    Installed {
        bundle_id: s("CFBundleIdentifier"),
        app_name: name,
        app_version: s("CFBundleShortVersionString"),
        udid: String::new(),
        team_id: profile.team_id,
        expiration_unix: profile.expiration_unix,
        certificates: profile.certificates,
        entitlements: profile.entitlements,
        team: serde_json::Value::Null,
        team_note: None,
        sign_in: None,
    }
}

#[derive(Default)]
pub(super) struct Profile {
    pub(super) expiration_unix: i64,
    pub(super) team_id: String,
    pub(super) certificates: String,
    /// The profile's Entitlements dictionary as JSON, or null.
    pub(super) entitlements: serde_json::Value,
}

/// Expiry, team, developer certificates (DER in hex, comma-separated) and
/// entitlements of a provisioning profile, read from the CMS-wrapped plist.
pub(super) fn read_profile(path: &Path) -> Profile {
    let Ok(bytes) = std::fs::read(path) else {
        return Profile::default();
    };
    profile_from_bytes(&bytes)
}

pub(super) fn profile_from_bytes(bytes: &[u8]) -> Profile {
    let find = |needle: &[u8]| bytes.windows(needle.len()).position(|w| w == needle);
    let (Some(start), Some(end)) = (find(b"<?xml"), find(b"</plist>")) else {
        return Profile::default();
    };
    let Ok(dict) = plist::from_bytes::<plist::Dictionary>(&bytes[start..end + b"</plist>".len()]) else {
        return Profile::default();
    };
    let expiration = dict
        .get("ExpirationDate")
        .and_then(|v| v.as_date())
        .and_then(|d| SystemTime::from(d).duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0);
    let team = dict
        .get("TeamIdentifier")
        .and_then(|v| v.as_array())
        .and_then(|a| a.first())
        .and_then(|v| v.as_string())
        .unwrap_or_default()
        .to_string();
    let certificates = dict
        .get("DeveloperCertificates")
        .and_then(|v| v.as_array())
        .map(|certs| {
            certs
                .iter()
                .filter_map(|c| c.as_data())
                .map(|der| der.iter().map(|b| format!("{b:02x}")).collect::<String>())
                .collect::<Vec<_>>()
                .join(",")
        })
        .unwrap_or_default();
    let entitlements = dict.get("Entitlements").map(plist_to_json).unwrap_or(serde_json::Value::Null);
    Profile { expiration_unix: expiration, team_id: team, certificates, entitlements }
}

/// Plist values as JSON. Data and dates become strings.
pub(super) fn plist_to_json(value: &plist::Value) -> serde_json::Value {
    use serde_json::Value as J;
    match value {
        plist::Value::Boolean(b) => J::Bool(*b),
        plist::Value::String(s) => J::String(s.clone()),
        plist::Value::Integer(i) => i
            .as_signed()
            .map(J::from)
            .or_else(|| i.as_unsigned().map(J::from))
            .unwrap_or(J::Null),
        plist::Value::Real(r) => serde_json::Number::from_f64(*r).map(J::Number).unwrap_or(J::Null),
        plist::Value::Array(a) => J::Array(a.iter().map(plist_to_json).collect()),
        plist::Value::Dictionary(d) => J::Object(d.iter().map(|(k, v)| (k.clone(), plist_to_json(v))).collect()),
        plist::Value::Date(d) => J::String(d.to_xml_format()),
        plist::Value::Data(d) => J::String(format!("<{} bytes>", d.len())),
        _ => J::Null,
    }
}

#[cfg(test)]
mod pairing_tests {
    use super::*;

    #[test]
    fn the_profile_entitlements_are_read() {
        let mut ents = plist::Dictionary::new();
        ents.insert("com.apple.developer.kernel.increased-memory-limit".into(), plist::Value::Boolean(true));
        ents.insert("keychain-access-groups".into(), plist::Value::Array(vec![plist::Value::String("ABC.*".into())]));
        let mut dict = plist::Dictionary::new();
        dict.insert("Entitlements".into(), plist::Value::Dictionary(ents));
        dict.insert("TeamIdentifier".into(), plist::Value::Array(vec![plist::Value::String("ABC".into())]));
        let mut xml = Vec::new();
        plist::to_writer_xml(&mut xml, &dict).unwrap();
        // The CMS wrapper puts bytes before and after the plist.
        let mut wrapped = b"\x30\x82junk".to_vec();
        wrapped.extend_from_slice(&xml);
        wrapped.extend_from_slice(b"\x00\x01tail");

        let profile = profile_from_bytes(&wrapped);
        assert_eq!(profile.team_id, "ABC");
        assert_eq!(profile.entitlements["com.apple.developer.kernel.increased-memory-limit"], true);
        assert_eq!(profile.entitlements["keychain-access-groups"][0], "ABC.*");
        assert!(profile_from_bytes(b"nothing").entitlements.is_null());
    }

    #[test]
    fn unpacked_files_can_be_signed() {
        use std::os::unix::fs::PermissionsExt;
        let root = std::env::temp_dir().join(format!("altload-modes-{}", std::process::id()));
        let framework = root.join("Payload/A.app/Frameworks/F.framework");
        std::fs::create_dir_all(&framework).unwrap();
        let mode = |p: &Path| std::fs::metadata(p).unwrap().permissions().mode() & 0o7777;
        let set = |p: &Path, m: u32| std::fs::set_permissions(p, std::fs::Permissions::from_mode(m)).unwrap();
        for (name, before, after) in [("F", 0o555, 0o755), ("none", 0, 0o644), ("setuid", 0o4755, 0o755), ("fine", 0o644, 0o644)] {
            std::fs::write(framework.join(name), name).unwrap();
            set(&framework.join(name), before);
            make_writable(&root);
            assert_eq!(mode(&framework.join(name)), after, "{name}");
        }
        set(&framework, 0o555);
        make_writable(&root);
        assert_eq!(mode(&framework), 0o755);
        std::fs::remove_dir_all(&root).unwrap();
    }

    #[test]
    fn the_sealed_file_opens_with_the_machine_id() {
        use aes_gcm::{aead::Aead, Aes256Gcm, KeyInit, Nonce};
        use sha2::{Digest, Sha256};

        let sealed = seal(b"machine", b"pairing").unwrap();
        let (nonce, ciphertext) = sealed.split_at(12);
        let cipher = Aes256Gcm::new(&Sha256::digest(b"machine"));
        let nonce = Nonce::try_from(nonce).unwrap();
        assert_eq!(cipher.decrypt(&nonce, ciphertext).unwrap(), b"pairing");
        assert!(Aes256Gcm::new(&Sha256::digest(b"other")).decrypt(&nonce, ciphertext).is_err());
    }

    #[test]
    fn the_udid_is_added_only_when_missing() {
        let mut record = plist::Dictionary::new();
        record.insert("identifier".into(), plist::Value::String("host".into()));
        let mut raw = Vec::new();
        plist::to_writer_xml(&mut raw, &record).unwrap();

        let added: plist::Dictionary = plist::from_bytes(&with_udid(&raw, "0000-A").unwrap()).unwrap();
        assert_eq!(added["UDID"].as_string(), Some("0000-A"));
        assert_eq!(added["identifier"].as_string(), Some("host"));

        let mut named = Vec::new();
        plist::to_writer_xml(&mut named, &added).unwrap();
        assert!(with_udid(&named, "0000-B").is_none());
        assert!(with_udid(b"not a plist", "0000-A").is_none());
    }
}
