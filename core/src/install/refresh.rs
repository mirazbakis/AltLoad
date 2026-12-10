// Renews apps in place: a new provisioning profile from Apple, put on the device
// with misagent. Nothing is downloaded, signed or reinstalled, so the app keeps
// running and only a few kilobytes go through the tunnel. AltStore refreshes the
// same way.
//
// It only works while the app's signing certificate is still good, so every new
// profile is checked against the one it replaces before the device is touched. An
// app that doesn't pass is reported as "reinstall", and the caller signs it again.

use super::device::{misagent, Profile};
use super::*;

use idevice::installation_proxy::InstallationProxyClient;
use idevice::RsdService;

/// An app and its extensions are signed together, so their profiles run out together.
const SIGNED_TOGETHER: i64 = 24 * 60 * 60;

/// Renews the profiles of `{"bundleIds":["com.x.TEAMID",…]}`. Blocking.
///
/// `config` needs everything an install does except the IPA. Uses the session's
/// team, prompts and cancellation. Returns 0 with
/// {"results":[{"bundleId","status","reason","expires","certificates"}]} in
/// `*out_json` (status is "renewed", "reinstall" or "failed"), or 1 with an error
/// message. Free with `altload_string_free`.
#[no_mangle]
pub unsafe extern "C" fn altload_renew_profiles_run(
    session: *mut AltLoadInstallSession,
    config: *const AltLoadInstallConfig,
    request_json: *const c_char,
    progress_cb: AltLoadProgressCb,
    prompt_cb: AltLoadPromptCb,
    ctx: *mut c_void,
    out_json: *mut *mut c_char,
) -> i32 {
    if session.is_null() || config.is_null() || out_json.is_null() {
        return 2;
    }
    *out_json = ptr::null_mut();
    init_once();
    let fail = |msg: String| -> i32 {
        super::sign_in::note_failure(&msg);
        *out_json = cstr(msg);
        1
    };

    let raw = &*config;
    let (pairing, host_name, endpoints) = match device::device_target(raw) {
        Ok(v) => v,
        Err(e) => return fail(e),
    };
    let account = match (req(raw.apple_id, "Apple ID"), req(raw.password, "password")) {
        (Ok(id), Ok(password)) => (id, password, opt(raw.anisette_url, "https://ani.jkcoxson.com")),
        (Err(e), _) | (_, Err(e)) => return fail(e),
    };
    let request: serde_json::Value = match serde_json::from_str(&opt(request_json, "{}")) {
        Ok(v) => v,
        Err(e) => return fail(err("Bad request", e)),
    };
    let bundle_ids: Vec<String> = request
        .get("bundleIds")
        .and_then(|v| v.as_array())
        .map(|a| a.iter().filter_map(|s| s.as_str().map(str::to_string)).collect())
        .unwrap_or_default();

    let session = &*session;
    let (tx, rx) = mpsc::unbounded_channel();
    *session.responder.lock().unwrap() = Some(tx);
    session.cancelled.store(false, Ordering::SeqCst);
    let team = session.team_id.lock().unwrap().clone();
    let cbs = Callbacks { progress: progress_cb, prompt: prompt_cb, ctx };

    let rt = match tokio::runtime::Builder::new_multi_thread().enable_all().build() {
        Ok(rt) => rt,
        Err(e) => return fail(format!("failed to start runtime: {e}")),
    };
    let job = || run(
        (pairing, host_name, endpoints),
        account,
        team,
        bundle_ids,
        cbs,
        Arc::new(AsyncMutex::new(rx)),
        &session.cancelled,
    );
    let result = crate::block_on(&rt, job);
    *session.responder.lock().unwrap() = None;
    match result {
        Ok(json) => {
            *out_json = cstr(json.to_string());
            0
        }
        Err(e) => fail(e),
    }
}

fn row(bundle_id: &str, status: &str, reason: &str) -> serde_json::Value {
    serde_json::json!({ "bundleId": bundle_id, "status": status, "reason": reason })
}

/// The newest profile on the device for exactly this bundle ID.
fn newest<'a>(profiles: &'a [Profile], bundle_id: &str) -> Option<&'a Profile> {
    profiles.iter().filter(|p| p.bundle_id == bundle_id).max_by_key(|p| p.expires)
}

/// The profiles an app needs renewed: its own, then those of the extensions it was
/// signed with. Profiles left over from an earlier install run out at another time.
fn wanted<'a>(profiles: &'a [Profile], bundle_id: &str) -> Vec<&'a Profile> {
    let Some(main) = newest(profiles, bundle_id) else { return Vec::new() };
    let prefix = format!("{bundle_id}.");
    let mut ids: Vec<&str> = profiles
        .iter()
        .filter(|p| p.bundle_id.starts_with(&prefix) && p.team_id == main.team_id)
        .map(|p| p.bundle_id.as_str())
        .collect();
    ids.sort_unstable();
    ids.dedup();
    let mut out = vec![main];
    out.extend(
        ids.into_iter()
            .filter_map(|id| newest(profiles, id))
            .filter(|p| (p.expires - main.expires).abs() <= SIGNED_TOGETHER),
    );
    out
}

/// Why `new` can't stand in for `old`, or None when it can.
fn mismatch(old: &Profile, new: &Profile, udid: &str) -> Option<&'static str> {
    if new.bundle_id != old.bundle_id || new.team_id != old.team_id {
        return Some("Apple's new profile is for another app.");
    }
    if !new.devices.iter().any(|d| d.eq_ignore_ascii_case(udid)) {
        return Some("Apple's new profile doesn't list this device.");
    }
    // iOS opens an app only with a profile that lists the certificate it's signed
    // with, which is one of the old profile's.
    if old.certificates.is_empty() || !old.certificates.iter().all(|c| new.certificates.contains(c)) {
        return Some("Its signing certificate changed.");
    }
    let granted = old.entitlements.iter().all(|(key, value)| match (value, new.entitlements.get(key)) {
        (plist::Value::Array(a), Some(plist::Value::Array(b))) => a.iter().all(|v| b.contains(v)),
        (_, found) => found.is_some(),
    });
    if !granted {
        return Some("Apple's new profile grants fewer entitlements.");
    }
    if new.expires <= old.expires {
        return Some("Apple's new profile doesn't last longer than the current one.");
    }
    None
}

async fn run(
    (pairing, host_name, endpoints): (String, String, Vec<Endpoint>),
    (apple_id, password, anisette): (String, String, String),
    team: Option<String>,
    bundle_ids: Vec<String>,
    cbs: Callbacks,
    replies: Replies,
    cancelled: &AtomicBool,
) -> Result<serde_json::Value, String> {
    let check = || if cancelled.load(Ordering::SeqCst) { Err("Cancelled.".to_string()) } else { Ok(()) };

    // 1. What's on the device. The tunnel is closed again before signing in, which
    //    can wait on a two-factor code.
    cbs.progress("Reading this device's profiles…", -1.0);
    let (udid, profiles, installed) = {
        let (mut adapter, mut handshake) = open_tunnel_to(&pairing, &host_name, &endpoints).await?;
        let udid = handshake
            .properties
            .get("UniqueDeviceID")
            .and_then(|v| v.as_string())
            .ok_or("This device didn't report its UDID over RSD.")?
            .to_string();
        let mut proxy = InstallationProxyClient::connect_rsd(&mut adapter, &mut handshake)
            .await
            .map_err(|e| err("installation_proxy", e))?;
        let installed = proxy.get_apps(Some("User"), None).await.map_err(|e| err("Couldn't list apps", e))?;
        let mut mis = misagent(&mut adapter, &mut handshake).await?;
        let all = mis.copy_all().await.map_err(|e| err("Couldn't list provisioning profiles", e))?;
        (udid, all.into_iter().filter_map(Profile::parse).collect::<Vec<_>>(), installed)
    };
    check()?;

    // 2. The account.
    cbs.progress("Signing in to Apple…", -1.0);
    let mut dev = sign_in(&apple_id, &password, &anisette, cbs, replies).await?;
    check()?;
    let (chosen, _, _) = choose_team(&mut dev, team.as_deref(), cbs).await?;
    let team = chosen.team;
    let app_ids = dev
        .list_app_ids(&team, None::<DeveloperDeviceType>)
        .await
        .map_err(|e| err("Couldn't list App IDs", e))?
        .app_ids;
    check()?;

    // 3. New profiles. An app counts only when all of its profiles pass.
    let mut rows = Vec::new();
    let mut ready: Vec<(String, Vec<Profile>)> = Vec::new();
    let total = bundle_ids.len().max(1) as f64;
    for (i, bundle_id) in bundle_ids.iter().enumerate() {
        check()?;
        cbs.progress("Signing: getting a new profile…", i as f64 / total);
        if !installed.contains_key(bundle_id) {
            rows.push(row(bundle_id, "reinstall", "It isn't on this device."));
            continue;
        }
        let old = wanted(&profiles, bundle_id);
        if old.is_empty() {
            rows.push(row(bundle_id, "reinstall", "Its profile is no longer on this device."));
            continue;
        }
        let mut fresh = Vec::new();
        let mut problem = None;
        for old in old {
            if old.team_id != team.team_id {
                problem = Some("Another team signed it.".to_string());
                break;
            }
            let Some(app_id) = app_ids.iter().find(|a| a.identifier == old.bundle_id) else {
                problem = Some("Its App ID is no longer on the account.".to_string());
                break;
            };
            let data = match dev.download_team_provisioning_profile(&team, app_id, None::<DeveloperDeviceType>).await {
                Ok(p) => Vec::<u8>::from(p.encoded_profile),
                Err(e) => {
                    problem = Some(err("Apple didn't give a new profile", e));
                    break;
                }
            };
            match Profile::parse(data) {
                Some(new) => match mismatch(old, &new, &udid) {
                    None => fresh.push(new),
                    Some(reason) => {
                        problem = Some(reason.to_string());
                        break;
                    }
                },
                None => {
                    problem = Some("Apple's new profile couldn't be read.".to_string());
                    break;
                }
            }
        }
        match problem {
            Some(reason) => rows.push(row(bundle_id, "reinstall", &reason)),
            None => ready.push((bundle_id.clone(), fresh)),
        }
    }
    if ready.is_empty() {
        return Ok(serde_json::json!({ "results": rows }));
    }
    check()?;

    // 4. Onto the device: the new ones first, and the old ones only go once iOS
    //    lists their replacements.
    cbs.progress("Installing the new profiles…", -1.0);
    let (mut adapter, mut handshake) = open_tunnel_to(&pairing, &host_name, &endpoints).await?;
    let mut mis = misagent(&mut adapter, &mut handshake).await?;
    let mut installed_rows = Vec::new();
    for (bundle_id, fresh) in &ready {
        let mut problem = None;
        for p in fresh {
            if let Err(e) = mis.install(p.data.clone()).await {
                problem = Some(err("Couldn't install the new profile", e));
                break;
            }
        }
        installed_rows.push((bundle_id, fresh, problem));
    }
    let listed: Vec<Profile> = mis
        .copy_all()
        .await
        .map_err(|e| err("Couldn't check the new profiles", e))?
        .into_iter()
        .filter_map(Profile::parse)
        .collect();
    for (bundle_id, fresh, problem) in installed_rows {
        let problem = problem.or_else(|| {
            let all = fresh.iter().all(|p| listed.iter().any(|l| l.uuid == p.uuid));
            (!all).then(|| "iOS didn't keep the new profile.".to_string())
        });
        if let Some(reason) = problem {
            rows.push(row(bundle_id, "failed", &reason));
            continue;
        }
        for p in fresh {
            let stale = listed
                .iter()
                .filter(|l| l.bundle_id == p.bundle_id && l.team_id == p.team_id && l.uuid != p.uuid && l.expires < p.expires);
            for old in stale {
                let _ = mis.remove(&old.uuid).await;
            }
        }
        let main = &fresh[0];
        let mut done = row(bundle_id, "renewed", "");
        done["expires"] = serde_json::json!(fresh.iter().map(|p| p.expires).min().unwrap_or(main.expires));
        done["certificates"] = serde_json::json!(main.certificates.iter().map(|c| crate::hex(c)).collect::<Vec<_>>().join(","));
        rows.push(done);
    }
    Ok(serde_json::json!({ "results": rows }))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn profile(id: &str, expires: i64) -> Profile {
        let mut entitlements = plist::Dictionary::new();
        entitlements.insert("get-task-allow".into(), plist::Value::Boolean(true));
        entitlements.insert("groups".into(), plist::Value::Array(vec![plist::Value::String("g1".into())]));
        Profile {
            data: Vec::new(),
            uuid: format!("{id}-{expires}"),
            bundle_id: id.into(),
            free: true,
            expires,
            team_id: "TEAM".into(),
            certificates: vec![vec![1]],
            devices: vec!["UDID-1".into()],
            entitlements,
        }
    }

    #[test]
    fn extensions_signed_with_the_app_are_included() {
        let week = 7 * 24 * 60 * 60;
        let list = vec![
            profile("com.x", 100),
            profile("com.x", week),
            profile("com.x.widget", week + 60),
            profile("com.x.leftover", 2 * week),
            profile("com.xy", week),
        ];
        let ids: Vec<_> = wanted(&list, "com.x").iter().map(|p| (p.bundle_id.as_str(), p.expires)).collect();
        assert_eq!(ids, [("com.x", week), ("com.x.widget", week + 60)]);
        assert!(wanted(&list, "com.none").is_empty());
    }

    #[test]
    fn a_new_profile_has_to_cover_the_old_one() {
        let old = profile("com.x", 10);
        let new = profile("com.x", 20);
        assert_eq!(mismatch(&old, &new, "udid-1"), None);
        assert!(mismatch(&old, &new, "OTHER").is_some());
        assert!(mismatch(&old, &profile("com.y", 20), "UDID-1").is_some());
        assert!(mismatch(&old, &profile("com.x", 10), "UDID-1").is_some());

        let mut other_cert = profile("com.x", 20);
        other_cert.certificates = vec![vec![2]];
        assert!(mismatch(&old, &other_cert, "UDID-1").is_some());

        let mut fewer = profile("com.x", 20);
        fewer.entitlements.insert("groups".into(), plist::Value::Array(Vec::new()));
        assert!(mismatch(&old, &fewer, "UDID-1").is_some());
        fewer.entitlements.remove("groups");
        assert!(mismatch(&old, &fewer, "UDID-1").is_some());
    }
}
