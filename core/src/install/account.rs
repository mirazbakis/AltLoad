// Certificate manager: account requests against the signed-in Apple ID's own team.

use super::*;

/// Runs one account request against one of the signed-in Apple ID's teams.
///
/// `request_json`:
///   {"op":"overview"}                          list certificates, App IDs, devices
///   {"op":"revoke","serials":["ABC…", …]}      revoke those certificates, then list
///   {"op":"export","path":"/…/x.p12","exportPassword":"…"}
///       write AltLoad's signing certificate and its key to a .p12, then list
///       (with "appIdId" and "profilePath", that App ID's provisioning profile too)
///   {"op":"profile","appIdId":"…","profilePath":"/…/x.mobileprovision"}
///   {"op":"add_device","name":"…","udid":"…"}
///   {"op":"add_app_id","name":"…","identifier":"com.x"}      {"op":"delete_app_id","appIdId":"…"}
///   {"op":"add_app_group","name":"…","identifier":"group.x"} {"op":"delete_app_group","groupId":"…"}
///       change something on the developer portal, then list
/// Either can carry "teamId"; without it, or when that team is gone, the first
/// team is used. The overview names the team used, lists every team, and has a
/// "teamNote" when it fell back to the first.
///
/// On success returns 0 and `*out_json` holds the overview JSON; on failure
/// returns 1 and `*out_json` holds the error message. Free with
/// `altload_string_free`. Prompts (2FA) and cancellation use the same
/// `AltLoadInstallSession` as installs.
#[no_mangle]
pub unsafe extern "C" fn altload_account_session_run(
    session: *mut AltLoadInstallSession,
    apple_id: *const c_char,
    password: *const c_char,
    anisette_url: *const c_char,
    request_json: *const c_char,
    progress_cb: AltLoadProgressCb,
    prompt_cb: AltLoadPromptCb,
    ctx: *mut c_void,
    out_json: *mut *mut c_char,
) -> i32 {
    if session.is_null() || out_json.is_null() {
        return 2;
    }
    *out_json = ptr::null_mut();
    init_once();

    let fail = |msg: String| -> i32 {
        super::sign_in::note_failure(&msg);
        *out_json = cstr(msg);
        1
    };
    let apple_id = match req(apple_id, "Apple ID") { Ok(v) => v, Err(e) => return fail(e) };
    let password = match req(password, "password") { Ok(v) => v, Err(e) => return fail(e) };
    let anisette = opt(anisette_url, "https://ani.jkcoxson.com");
    let request: serde_json::Value = serde_json::from_str(&opt(request_json, "{}"))
        .unwrap_or_else(|_| serde_json::json!({}));

    let session = &*session;
    let (tx, rx) = mpsc::unbounded_channel();
    *session.responder.lock().unwrap() = Some(tx);
    session.cancelled.store(false, Ordering::SeqCst);
    let cbs = Callbacks { progress: progress_cb, prompt: prompt_cb, ctx };

    let rt = match tokio::runtime::Builder::new_multi_thread().enable_all().build() {
        Ok(rt) => rt,
        Err(e) => return fail(format!("failed to start runtime: {e}")),
    };
    let result = crate::block_on(&rt, || run_account(
        apple_id,
        password,
        anisette,
        request,
        cbs,
        Arc::new(AsyncMutex::new(rx)),
        &session.cancelled,
    ));
    *session.responder.lock().unwrap() = None;

    match result {
        Ok(json) => {
            *out_json = cstr(json.to_string());
            0
        }
        Err(e) => fail(e),
    }
}

#[no_mangle]
pub unsafe extern "C" fn altload_string_free(s: *mut c_char) {
    if !s.is_null() {
        drop(CString::from_raw(s));
    }
}

pub(super) async fn run_account(
    apple_id: String,
    password: String,
    anisette: String,
    request: serde_json::Value,
    cbs: Callbacks,
    replies: Replies,
    cancelled: &AtomicBool,
) -> Result<serde_json::Value, String> {
    let check = || if cancelled.load(Ordering::SeqCst) { Err("Cancelled.".to_string()) } else { Ok(()) };

    cbs.progress("Signing in to Apple…", -1.0);
    let mut dev = sign_in(&apple_id, &password, &anisette, cbs, replies).await?;
    check()?;

    cbs.progress("Loading your account…", -1.0);
    let wanted = request.get("teamId").and_then(|v| v.as_str());
    let (chosen, teams, note) = choose_team(&mut dev, wanted, cbs).await?;
    let team = chosen.team.clone();

    if request.get("op").and_then(|v| v.as_str()) == Some("revoke") {
        let serials: Vec<String> = request
            .get("serials")
            .and_then(|v| v.as_array())
            .map(|a| a.iter().filter_map(|s| s.as_str().map(str::to_string)).collect())
            .unwrap_or_default();
        let total = serials.len().max(1) as f64;
        let certs = dev.list_ios_certs(&team).await.map_err(|e| err("Couldn't list certificates", e))?;
        for (i, serial) in serials.iter().enumerate() {
            check()?;
            cbs.progress("Revoking certificate…", i as f64 / total);
            slots::revoke(&mut dev, &team, serial, &certs).await?;
        }
    }

    if request.get("op").and_then(|v| v.as_str()) == Some("export") {
        let path = request.get("path").and_then(|v| v.as_str()).ok_or("missing path")?;
        let secret = request.get("exportPassword").and_then(|v| v.as_str()).unwrap_or_default();
        cbs.progress("Exporting your certificate…", -1.0);
        let p12 = export_certificate(&mut dev, &team, &apple_id).await?.as_p12(secret).await;
        std::fs::write(path, p12.map_err(|e| err("Couldn't make the .p12", e))?)
            .map_err(|e| err("Couldn't write the .p12", e))?;
    }

    portal(&mut dev, &team, &request, cbs).await?;

    check()?;
    cbs.progress("Loading your account…", -1.0);
    let mut overview = account_overview(&mut dev, &team).await?;
    overview["team"] = chosen.json();
    overview["teams"] = serde_json::Value::Array(teams.iter().map(TeamInfo::json).collect());
    if let Some(note) = note {
        overview["teamNote"] = serde_json::Value::String(note);
    }
    Ok(overview)
}

/// What the developer portal is asked to change, or a profile it's asked for.
async fn portal(dev: &mut DeveloperSession, team: &DeveloperTeam, request: &serde_json::Value, cbs: Callbacks) -> Result<(), String> {
    use isideload::dev::app_groups::AppGroupsApi;
    const ANY: Option<DeveloperDeviceType> = None;
    let field = |name: &str| {
        let value = request.get(name).and_then(|v| v.as_str()).map(str::trim).unwrap_or_default();
        if value.is_empty() { Err(format!("missing {name}")) } else { Ok(value) }
    };
    match request.get("op").and_then(|v| v.as_str()).unwrap_or_default() {
        "add_device" => {
            let udid = field("udid")?;
            if !is_udid(udid) {
                return Err("That isn't a UDID. It has 25 characters with a hyphen after the first 8, or 40 without one.".into());
            }
            cbs.progress("Registering the device…", -1.0);
            dev.add_device(team, field("name")?, udid, ANY).await.map_err(|e| err("Couldn't register the device", e))?;
        }
        "add_app_id" => {
            cbs.progress("Registering the App ID…", -1.0);
            dev.add_app_id(team, field("name")?, field("identifier")?, ANY)
                .await
                .map_err(|e| err("Couldn't register the App ID", e))?;
        }
        "delete_app_id" => {
            cbs.progress("Deleting the App ID…", -1.0);
            dev.delete_app_id(team, field("appIdId")?, ANY).await.map_err(|e| err("Couldn't delete the App ID", e))?;
        }
        "add_app_group" => {
            let identifier = field("identifier")?;
            let identifier = if identifier.starts_with("group.") { identifier.to_string() } else { format!("group.{identifier}") };
            cbs.progress("Adding the app group…", -1.0);
            dev.add_app_group(team, field("name")?, &identifier, ANY)
                .await
                .map_err(|e| err("Couldn't add the app group", e))?;
        }
        "delete_app_group" => {
            cbs.progress("Deleting the app group…", -1.0);
            let mut body = plist::Dictionary::new();
            body.insert("teamId".into(), plist::Value::String(team.team_id.clone()));
            body.insert("applicationGroup".into(), plist::Value::String(field("groupId")?.into()));
            let url = isideload::dev::device_type::dev_url("deleteApplicationGroup", ANY);
            dev.send_dev_request_no_response(&url, body).await.map_err(|e| err("Couldn't delete the app group", e))?;
        }
        "profile" | "export" if request.get("profilePath").is_some() => {
            cbs.progress("Downloading the profile…", -1.0);
            let wanted = field("appIdId")?;
            let listed = dev.list_app_ids(team, ANY).await.map_err(|e| err("Couldn't list App IDs", e))?;
            let app_id = listed.app_ids.into_iter().find(|a| a.app_id_id == wanted).ok_or("That App ID isn't on this team any more.")?;
            let profile = dev
                .download_team_provisioning_profile(team, &app_id, ANY)
                .await
                .map_err(|e| err("Couldn't download the profile", e))?;
            let data: &[u8] = profile.encoded_profile.as_ref();
            std::fs::write(field("profilePath")?, data).map_err(|e| err("Couldn't write the profile", e))?;
        }
        _ => {}
    }
    Ok(())
}

/// 00008150-000E18282603C01C on newer devices, 40 characters on older ones.
fn is_udid(text: &str) -> bool {
    let hex = |t: &str| t.chars().all(|c| c.is_ascii_hexdigit());
    match text.split_once('-') {
        Some((a, b)) => a.len() == 8 && b.len() == 16 && hex(a) && hex(b),
        None => text.len() == 40 && hex(text),
    }
}

/// AltLoad's certificate on this team, with the key on this device. Never asks Apple
/// for a new one: without a certificate that matches the key there's nothing to export.
pub(super) async fn export_certificate(
    dev: &mut DeveloperSession,
    team: &DeveloperTeam,
    apple_id: &str,
) -> Result<CertificateIdentity, String> {
    use sha2::{Digest, Sha256};
    const NONE: &str = "AltLoad has no certificate on this team yet. Install or refresh an app first.";
    let storage = FileStorage::new("signing", Some("AltLoad"));
    let account: String = crate::hex(&Sha256::digest(apple_id.as_bytes()));
    let key = storage
        .retrieve_data(&format!("{account}/key"))
        .map_err(|e| err("Couldn't read the signing key", e))?
        .ok_or(NONE)?;
    let modulus = rsa_modulus(&key).ok_or("The signing key on this device couldn't be read.")?;
    let machine = dev
        .list_ios_certs(team)
        .await
        .map_err(|e| err("Couldn't list certificates", e))?
        .into_iter()
        .filter(|c| c.machine_id.is_some())
        .find(|c| c.cert_content.as_ref().and_then(|der| rsa_modulus(der.as_ref())) == Some(modulus))
        .and_then(|c| c.machine_name)
        .ok_or(NONE)?;
    let never_revoke = MaxCertsBehavior::Prompt(|_| async { Ok::<Option<Vec<String>>, rootcause::Report>(None) });
    CertificateIdentity::retrieve(&machine, apple_id, dev, team, &storage, &never_revoke)
        .await
        .map_err(|e| err("Couldn't load the certificate", e))
}

/// The 2048-bit modulus in a DER RSA key or certificate (both hold it the same way).
pub(super) fn rsa_modulus(der: &[u8]) -> Option<&[u8]> {
    const HEAD: [u8; 5] = [0x02, 0x82, 0x01, 0x01, 0x00];
    let at = der.windows(HEAD.len()).position(|w| w == HEAD)? + HEAD.len();
    der.get(at..at + 256)
}

pub(super) fn unix(date: Option<plist::Date>) -> i64 {
    date.and_then(|d| SystemTime::from(d).duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

pub(super) async fn account_overview(
    dev: &mut DeveloperSession,
    team: &DeveloperTeam,
) -> Result<serde_json::Value, String> {
    let certs = dev
        .list_ios_certs(team)
        .await
        .map_err(|e| err("Couldn't list certificates", e))?;

    let certificates: Vec<serde_json::Value> = certs
        .iter()
        .map(|c| {
            serde_json::json!({
                "serial": c.serial_number.clone().unwrap_or_default(),
                "certificateId": c.certificate_id.clone().unwrap_or_default(),
                "name": c.name.clone().unwrap_or_default(),
                "machineName": c.machine_name.clone().unwrap_or_default(),
                "machineId": c.machine_id.clone().unwrap_or_default(),
                "platform": c.certificate_platform.clone().unwrap_or_default(),
                "type": c.certificate_type.as_ref().and_then(|t| t.name.clone()).unwrap_or_default(),
                "maxActive": c.certificate_type.as_ref().and_then(|t| t.max_active_certs).unwrap_or(0),
                "status": c.status.clone().unwrap_or_default(),
                "expires": unix(c.expiration_date.clone()),
            })
        })
        .collect();

    // App IDs and devices are extra detail: don't fail the whole overview if
    // Apple refuses one of them.
    let app_ids = match dev.list_app_ids(team, None::<DeveloperDeviceType>).await {
        Ok(r) => serde_json::json!({
            "items": r.app_ids.iter().map(|a| serde_json::json!({
                "id": a.app_id_id,
                "identifier": a.identifier,
                "name": a.name,
                "expires": unix(a.expiration_date.clone()),
            })).collect::<Vec<_>>(),
            "max": r.max_quantity,
            "available": r.available_quantity,
        }),
        Err(e) => serde_json::json!({ "error": e.to_string() }),
    };

    let devices = match dev.list_devices(team, None::<DeveloperDeviceType>).await {
        Ok(list) => serde_json::Value::Array(
            list.iter()
                .map(|d| serde_json::json!({
                    "name": d.name.clone().unwrap_or_default(),
                    "udid": d.device_number,
                    "status": d.status.clone().unwrap_or_default(),
                }))
                .collect(),
        ),
        Err(_) => serde_json::Value::Array(Vec::new()),
    };

    let groups = {
        use isideload::dev::app_groups::AppGroupsApi;
        dev.list_app_groups(team, None::<DeveloperDeviceType>).await.unwrap_or_default()
    };
    let groups: Vec<serde_json::Value> = groups
        .into_iter()
        .map(|g| serde_json::json!({ "id": g.application_group, "identifier": g.identifier, "name": g.name.unwrap_or_default() }))
        .collect();

    Ok(serde_json::json!({
        "appGroups": groups,
        "team": { "id": team.team_id, "name": team.name.clone().unwrap_or_default() },
        "certificates": certificates,
        "appIds": app_ids,
        "devices": devices,
    }))
}

#[cfg(test)]
mod tests {
    use super::{is_udid, rsa_modulus};

    #[test]
    fn udids_are_checked_before_apple_is_asked() {
        assert!(is_udid("00008150-000E18282603C01C"));
        assert!(is_udid(&"a1".repeat(20)));
        for bad in ["", "00008150", "00008150-000E18282603C01", "00008150-000E18282603C01Z", &"g".repeat(40)] {
            assert!(!is_udid(bad), "{bad}");
        }
    }

    #[test]
    fn a_key_and_its_certificate_share_a_modulus() {
        let modulus = [7u8; 256];
        let wrap = |before: &[u8]| {
            let mut der = before.to_vec();
            der.extend([0x02, 0x82, 0x01, 0x01, 0x00]);
            der.extend(modulus);
            der
        };
        assert_eq!(rsa_modulus(&wrap(b"key")), Some(&modulus[..]));
        assert_eq!(rsa_modulus(&wrap(b"certificate")), rsa_modulus(&wrap(b"key")));
        assert_eq!(rsa_modulus(b"nothing"), None);
        assert_eq!(rsa_modulus(&wrap(b"")[..200]), None);
    }
}
