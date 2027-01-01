// Device operations over the same LocalDevVPN → RemotePairing → RSD tunnel that
// installs use, without an Apple ID. They back two things:
//
//   * AltLoad's on-device AltServer. AltStore signs apps itself and only asks
//     AltServer to put them on the device and manage provisioning profiles.
//     These ops do what AltServer's ALTDeviceManager does with libimobiledevice
//     (installation_proxy, AFC, misagent), including its free-account profile
//     juggling for the 3-active-apps limit.
//   * Copying a pairing file into an installed app's container (house_arrest).
//   * Tools › JIT and Location: mounting the Developer Disk Image (cryptexd),
//     launching an app suspended for a JIT session (jit.rs), and simulating a
//     location through DVT.
//
// One op per call; each call opens its own tunnel. `simulate_location` keeps its
// tunnel open until `altload_location_stop`, so Swift runs it on its own thread.

use std::collections::{HashMap, HashSet};
use std::ffi::{c_char, c_void};
use std::path::{Path, PathBuf};
use std::ptr;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use idevice::amfi::AmfiClient;
use idevice::afc::opcode::AfcFopenMode;
use idevice::afc::AfcClient;
use idevice::cryptexd::{install_ddi, installed_ddi, Cryptex1Assets};
use idevice::dvt::location_simulation::LocationSimulationClient;
use idevice::dvt::message::AuxValue;
use idevice::dvt::remote_server::RemoteServerClient;
use idevice::house_arrest::HouseArrestClient;
use idevice::installation_proxy::InstallationProxyClient;
use idevice::misagent::MisagentClient;
use idevice::rsd::RsdHandshake;
use idevice::tcp::handle::AdapterHandle;
use idevice::RsdService;

use super::{
    cstr, err, init_once, open_tunnel_to, opt, req, AltLoadInstallConfig, AltLoadProgressCb,
    Callbacks, Endpoint,
};

/// Runs one device op. `config` only needs `pairing_file_path`, `host_name` and
/// `endpoints`; the Apple ID fields are ignored.
///
/// `request_json`:
///   {"op":"install_app","path":"/…/App.ipa" | "/…/App.app","activeProfiles":["com.x",…]|null}
///   (every op also takes "protect":["com.x",…]: bundle IDs whose profiles are never
///   removed, i.e. AltLoad itself, which AltStore doesn't know about)
///   {"op":"install_profiles","paths":["/…/a.mobileprovision",…],"activeProfiles":[…]|null}
///   {"op":"remove_profiles","bundleIds":["com.x",…]}
///   {"op":"remove_app","bundleId":"com.x"}
///   {"op":"take_off_app","bundleId":"com.x","dir":"/…","allowShared":bool}: copies the
///   app's data to `dir`, then uninstalls it → {"removed":true,"bytes":n}, or {"shared":true}
///   with nothing done when the app has app-group data, which can't be copied
///   {"op":"restore_app_data","bundleId":"com.x","dir":"/…"}: puts it back into the app
///   and deletes `dir` → {"bytes":n}
///   {"op":"ddi_status"} → {"mounted":bool}
///   {"op":"mount_ddi","dir":"/…/DDI"} (BuildManifest.plist + the cryptex files)
///   {"op":"simulate_location","lat":f,"lon":f,"ddiDir":"/…/DDI"}: blocks, re-sending
///   the location every few seconds, until `altload_location_stop`. Move it with
///   `altload_location_update`.
///   {"op":"list_apps"}
///   {"op":"place_file","bundleId":"com.x","source":"/…/file","name":"Documents/File.plist"}
///   {"op":"merge_plist","bundleId":"com.x","name":"Library/Preferences/com.x.plist","values":{…},"fix":{…}}
///   (a value can also be {"hex":"…"} for data; with "unless":"key", nothing is written
///   when the plist already has that key)
///   {"op":"device_udid"}
///   {"op":"list_crashes"} → [{file,process,date}]  {"op":"save_crash","file":"…","path":"/…"}
///   {"op":"remove_crashes","files":["…"]}
///   {"op":"watch_logs","processes":["…"]}: blocks until `altload_logs_stop`; the progress
///   callback gets {"lines":[{time,process,level,category,text}],"missed":n}
///   {"op":"device_status"} → {product,version,build,battery,storage}  {"op":"restart_device"}
///   {"op":"launch_app","bundleId":"com.x","ddiDir":"/…/DDI"}: brings it to the front
///   {"op":"device_info"}: what it is, and what's ready on it
///   {"op":"list_profiles"} → [{uuid,name,bundleId,teamId,teamName,expires,free,devices}]
///   {"op":"save_profile","uuid":"…","path":"/…"}  {"op":"remove_profile","uuid":"…"}
///   {"op":"backup_app_data","bundleId":"com.x","dir":"/…"} → {"bytes":n,"shared":bool}: a copy, the app stays
///   {"op":"developer_mode","action":"status"|"reveal"|"enable"} → {"on":bool}. "reveal" shows
///   the switch in iOS Settings; "enable" restarts the device, and iOS refuses it with a passcode set.
///
/// Returns 0 with the result JSON in `*out_json`, or 1 with an error message.
/// Free with `altload_string_free`.
#[no_mangle]
pub unsafe extern "C" fn altload_device_run(
    config: *const AltLoadInstallConfig,
    request_json: *const c_char,
    progress_cb: AltLoadProgressCb,
    ctx: *mut c_void,
    out_json: *mut *mut c_char,
) -> i32 {
    if config.is_null() || out_json.is_null() {
        return 2;
    }
    *out_json = ptr::null_mut();
    init_once();

    let fail = |msg: String| -> i32 {
        *out_json = cstr(msg);
        1
    };

    let (pairing, host_name, endpoints) = match device_target(&*config) {
        Ok(v) => v,
        Err(e) => return fail(e),
    };
    let request: serde_json::Value =
        match serde_json::from_str(&opt(request_json, "{}")) {
            Ok(v) => v,
            Err(e) => return fail(err("Bad request", e)),
        };

    let cbs = Callbacks { progress: progress_cb, prompt: None, ctx };
    let rt = match tokio::runtime::Builder::new_multi_thread().enable_all().build() {
        Ok(rt) => rt,
        Err(e) => return fail(format!("failed to start runtime: {e}")),
    };

    match crate::block_on(&rt, || run(pairing, host_name, endpoints, request, cbs)) {
        Ok(json) => {
            *out_json = cstr(json.to_string());
            0
        }
        Err(e) => fail(e),
    }
}

/// The pairing file, host name and addresses a device op connects with.
pub(super) unsafe fn device_target(c: &AltLoadInstallConfig) -> Result<(String, String, Vec<Endpoint>), String> {
    let pairing = req(c.pairing_file_path, "pairing file")?;
    let host_name = opt(c.host_name, "AltLoad");
    let mut endpoints = Vec::new();
    if !c.endpoints.is_null() {
        for i in 0..c.endpoint_count {
            let e = &*c.endpoints.add(i);
            endpoints.push(Endpoint {
                host: req(e.host, "endpoint host")?,
                port: e.port,
                identifier: opt(e.identifier, ""),
                auth_tag: opt(e.auth_tag, ""),
            });
        }
    }
    Ok((pairing, host_name, endpoints))
}

async fn run(
    pairing: String,
    host_name: String,
    endpoints: Vec<Endpoint>,
    request: serde_json::Value,
    cbs: Callbacks,
) -> Result<serde_json::Value, String> {
    cbs.progress("Opening device link…", -1.0);
    let (mut adapter, mut handshake) = open_tunnel_to(&pairing, &host_name, &endpoints).await?;

    let op = request.get("op").and_then(|v| v.as_str()).unwrap_or_default();
    let protect = string_set(&request, "protect").unwrap_or_default();
    match op {
        "install_app" => {
            let path = string_field(&request, "path")?;
            let active = string_set(&request, "activeProfiles");
            install_app(&mut adapter, &mut handshake, Path::new(&path), active, &protect, cbs).await?;
            Ok(serde_json::json!({ "ok": true }))
        }
        "install_profiles" => {
            let paths = string_list(&request, "paths");
            let active = string_set(&request, "activeProfiles");
            let mut profiles = Vec::new();
            for p in paths {
                let data = std::fs::read(&p).map_err(|e| err("Couldn't read a profile", e))?;
                profiles.push(Profile::parse(data).ok_or("A provisioning profile couldn't be read.")?);
            }
            cbs.progress("Installing profiles…", -1.0);
            let mut mis = misagent(&mut adapter, &mut handshake).await?;
            match active {
                Some(active) => {
                    // Remove every non-active free profile, including old copies of
                    // the ones we're about to install.
                    let mut keep = active;
                    for p in &profiles {
                        keep.remove(&p.bundle_id);
                    }
                    keep.extend(protect.iter().cloned());
                    remove_profiles(&mut mis, None, Some(&keep), true).await?;
                }
                None => {
                    let ids: HashSet<String> = profiles.iter().map(|p| p.bundle_id.clone()).collect();
                    remove_profiles(&mut mis, Some(&ids), None, false).await?;
                }
            }
            for p in profiles {
                mis.install(p.data).await.map_err(|e| err("Couldn't install a profile", e))?;
            }
            Ok(serde_json::json!({ "ok": true }))
        }
        "remove_profiles" => {
            let mut ids: HashSet<String> = string_set(&request, "bundleIds")
                .unwrap_or_default()
                .into_iter()
                .filter(|id| !protect.contains(id))
                .collect();
            cbs.progress("Removing profiles…", -1.0);
            let mut mis = misagent(&mut adapter, &mut handshake).await?;
            // "appIds": an app and its extensions (bundle IDs below it), for
            // deactivating an app without knowing its extensions.
            let apps = string_list(&request, "appIds");
            if !apps.is_empty() {
                let all = mis.copy_all().await.map_err(|e| err("Couldn't list provisioning profiles", e))?;
                for p in all.into_iter().filter_map(Profile::parse) {
                    let under = apps.iter().any(|a| p.bundle_id == *a || p.bundle_id.starts_with(&format!("{a}.")));
                    if under && !protect.contains(&p.bundle_id) {
                        ids.insert(p.bundle_id);
                    }
                }
            }
            remove_profiles(&mut mis, Some(&ids), None, false).await?;
            Ok(serde_json::json!({ "ok": true }))
        }
        "remove_app" => {
            let bundle_id = string_field(&request, "bundleId")?;
            cbs.progress("Removing app…", -1.0);
            let mut ip = InstallationProxyClient::connect_rsd(&mut adapter, &mut handshake)
                .await
                .map_err(|e| err("installation_proxy", e))?;
            ip.uninstall(bundle_id, None)
                .await
                .map_err(|e| err("Couldn't remove the app", e))?;
            Ok(serde_json::json!({ "ok": true }))
        }
        "take_off_app" => {
            let bundle_id = string_field(&request, "bundleId")?;
            let dir = string_field(&request, "dir")?;
            if protect.contains(&bundle_id) {
                return Err("AltLoad can't take itself off.".into());
            }
            let shared = request.get("allowShared").and_then(|v| v.as_bool()).unwrap_or(false);
            super::appdata::take_off(&mut adapter, &mut handshake, &bundle_id, Path::new(&dir), shared, cbs).await
        }
        "restore_app_data" => {
            let bundle_id = string_field(&request, "bundleId")?;
            let dir = string_field(&request, "dir")?;
            let keep = request.get("keep").and_then(|v| v.as_bool()).unwrap_or(false);
            super::appdata::restore(&mut adapter, &mut handshake, &bundle_id, Path::new(&dir), keep, cbs).await
        }
        "backup_app_data" => {
            let bundle_id = string_field(&request, "bundleId")?;
            let dir = string_field(&request, "dir")?;
            super::appdata::back_up(&mut adapter, &mut handshake, &bundle_id, Path::new(&dir), cbs).await
        }
        "launch_app" => {
            let bundle_id = string_field(&request, "bundleId")?;
            ensure_ddi(&mut adapter, &mut handshake, &string_field(&request, "ddiDir")?, cbs).await?;
            launch(&mut adapter, &mut handshake, &bundle_id, &[], false, cbs).await?;
            Ok(serde_json::json!({ "ok": true }))
        }
        "list_profiles" => {
            cbs.progress("Reading this device's profiles…", -1.0);
            let mut mis = misagent(&mut adapter, &mut handshake).await?;
            let all = mis.copy_all().await.map_err(|e| err("Couldn't list provisioning profiles", e))?;
            let mut list: Vec<Profile> = all.into_iter().filter_map(Profile::parse).collect();
            list.sort_by_key(|p| p.expires);
            Ok(list.iter().map(Profile::json).collect())
        }
        "save_profile" | "remove_profile" => {
            let uuid = string_field(&request, "uuid")?;
            let mut mis = misagent(&mut adapter, &mut handshake).await?;
            let all = mis.copy_all().await.map_err(|e| err("Couldn't list provisioning profiles", e))?;
            let found = all.into_iter().filter_map(Profile::parse).find(|p| p.uuid == uuid);
            let profile = found.ok_or("That profile isn't on this device any more.")?;
            if op == "save_profile" {
                let path = string_field(&request, "path")?;
                std::fs::write(path, &profile.data).map_err(|e| err("Couldn't save the profile", e))?;
            } else {
                if protect.contains(&profile.bundle_id) {
                    return Err("That's AltLoad's own profile. Without it AltLoad doesn't open.".into());
                }
                mis.remove(&uuid).await.map_err(|e| err("Couldn't remove the profile", e))?;
            }
            Ok(serde_json::json!({ "ok": true }))
        }
        "device_info" => {
            let property = |name: &str| {
                handshake.properties.get(name).and_then(|v| v.as_string()).unwrap_or_default().to_string()
            };
            let (product, version, build, services) =
                (property("ProductType"), property("OSVersion"), property("BuildVersion"), handshake.services.len());
            // Each is only a detail: one that can't be read is left out.
            let mounted = installed_ddi(&mut adapter, &mut handshake).await.ok().map(|image| image.is_some());
            let developer_mode = match amfi(&mut adapter, &mut handshake).await {
                Ok(mut amfi) => amfi.get_developer_mode_status().await.ok(),
                Err(_) => None,
            };
            Ok(serde_json::json!({
                "product": product, "version": version, "build": build, "services": services,
                "diskImage": mounted, "developerMode": developer_mode,
            }))
        }
        "ddi_status" => {
            let mounted = installed_ddi(&mut adapter, &mut handshake)
                .await
                .map_err(|e| err("Couldn't read the Developer Disk Image state", e))?
                .is_some();
            Ok(serde_json::json!({ "mounted": mounted }))
        }
        "mount_ddi" => {
            let dir = string_field(&request, "dir")?;
            ensure_ddi(&mut adapter, &mut handshake, &dir, cbs).await?;
            Ok(serde_json::json!({ "mounted": true }))
        }
        "simulate_location" => {
            let lat = request.get("lat").and_then(|v| v.as_f64()).ok_or("Missing latitude.")?;
            let lon = request.get("lon").and_then(|v| v.as_f64()).ok_or("Missing longitude.")?;
            let dir = string_field(&request, "ddiDir")?;
            ensure_ddi(&mut adapter, &mut handshake, &dir, cbs).await?;
            simulate_location(&mut adapter, &mut handshake, lat, lon, cbs).await?;
            Ok(serde_json::json!({ "ok": true }))
        }
        "list_apps" => {
            cbs.progress("Reading installed apps…", -1.0);
            let mut ip = InstallationProxyClient::connect_rsd(&mut adapter, &mut handshake)
                .await
                .map_err(|e| err("installation_proxy", e))?;
            let apps = ip
                .get_apps(Some("User"), None)
                .await
                .map_err(|e| err("Couldn't list apps", e))?;
            // When each app stops opening. Extra detail: the list works without it.
            let mut expires: HashMap<String, i64> = HashMap::new();
            if let Ok(mut mis) = misagent(&mut adapter, &mut handshake).await {
                for p in mis.copy_all().await.unwrap_or_default().into_iter().filter_map(Profile::parse) {
                    let latest = expires.entry(p.bundle_id).or_insert(0);
                    *latest = (*latest).max(p.expires);
                }
            }
            let mut list: Vec<serde_json::Value> = apps
                .into_iter()
                .map(|(bundle_id, info)| {
                    let d = info.as_dictionary().cloned().unwrap_or_default();
                    let s = |k: &str| d.get(k).and_then(|v| v.as_string()).unwrap_or_default().to_string();
                    let b = |k: &str| d.get(k).and_then(|v| v.as_boolean()).unwrap_or(false);
                    let name = {
                        let n = s("CFBundleDisplayName");
                        if n.is_empty() { s("CFBundleName") } else { n }
                    };
                    let debuggable = d
                        .get("Entitlements")
                        .and_then(|v| v.as_dictionary())
                        .and_then(|e| e.get("get-task-allow"))
                        .and_then(|v| v.as_boolean())
                        .unwrap_or(false);
                    serde_json::json!({
                        "bundleId": bundle_id,
                        "name": name,
                        "version": s("CFBundleShortVersionString"),
                        "executable": s("CFBundleExecutable"),
                        "fileSharing": b("UIFileSharingEnabled"),
                        "debuggable": debuggable,
                        "expires": expires.get(&bundle_id).copied().unwrap_or(0),
                    })
                })
                .collect();
            list.sort_by(|a, b| {
                a["name"].as_str().unwrap_or("").to_lowercase().cmp(&b["name"].as_str().unwrap_or("").to_lowercase())
            });
            Ok(serde_json::Value::Array(list))
        }
        "live_container_apps" => {
            let bundle_id = string_field(&request, "bundleId")?;
            live_container_apps(&mut adapter, &mut handshake, &bundle_id).await
        }
        "place_file" => {
            let bundle_id = string_field(&request, "bundleId")?;
            let source = string_field(&request, "source")?;
            let name = string_field(&request, "name")?;
            cbs.progress("Copying the file into the app…", -1.0);
            place_file(&mut adapter, &mut handshake, &bundle_id, Path::new(&source), &name).await?;
            Ok(serde_json::json!({ "ok": true }))
        }
        "merge_plist" => {
            let bundle_id = string_field(&request, "bundleId")?;
            let name = string_field(&request, "name")?;
            let values = request.get("values").and_then(|v| v.as_object()).ok_or("missing values")?;
            let fix = request.get("fix").and_then(|v| v.as_object()).cloned().unwrap_or_default();
            let unless = request.get("unless").and_then(|v| v.as_str());
            let fixed = merge_plist(&mut adapter, &mut handshake, &bundle_id, &name, values, &fix, unless).await?;
            Ok(serde_json::json!({ "ok": true, "fixed": fixed }))
        }
        "developer_mode" => {
            let action = string_field(&request, "action")?;
            let mut amfi = amfi(&mut adapter, &mut handshake).await?;
            let on = amfi
                .get_developer_mode_status()
                .await
                .map_err(|e| err("Couldn't read Developer Mode", e))?;
            if !on && action != "status" {
                // One request per connection, as iOS may close it after answering.
                let mut client = self::amfi(&mut adapter, &mut handshake).await?;
                match action.as_str() {
                    "reveal" => client
                        .reveal_developer_mode_option_in_ui()
                        .await
                        .map_err(|e| err("iOS wouldn't show Developer Mode", e))?,
                    "enable" => client
                        .enable_developer_mode()
                        .await
                        .map_err(|e| err("iOS wouldn't turn on Developer Mode", e))?,
                    other => return Err(format!("Unknown Developer Mode action \"{other}\".")),
                }
            }
            Ok(serde_json::json!({ "on": on }))
        }
        "watch_logs" => {
            super::logs::watch(&mut adapter, &mut handshake, string_list(&request, "processes"), cbs).await?;
            Ok(serde_json::json!({ "ok": true }))
        }
        "device_status" => super::status::read(&mut adapter, &mut handshake, cbs).await,
        "restart_device" => super::status::restart(&mut adapter, &mut handshake).await,
        "list_crashes" => super::crashes::list(&mut adapter, &mut handshake, cbs).await,
        "save_crash" => {
            super::crashes::save(&mut adapter, &mut handshake, &string_field(&request, "file")?, &string_field(&request, "path")?).await
        }
        "remove_crashes" => super::crashes::remove(&mut adapter, &mut handshake, &string_list(&request, "files")).await,
        "device_udid" => {
            let udid = handshake
                .properties
                .get("UniqueDeviceID")
                .and_then(|v| v.as_string())
                .ok_or("This device didn't report its UDID over RSD.")?;
            Ok(serde_json::json!({ "udid": udid }))
        }
        other => Err(format!("Unknown device op \"{other}\".")),
    }
}

// MARK: - Install (AltServer's installAppAtURL)

async fn install_app(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    path: &Path,
    active: Option<HashSet<String>>,
    protect: &HashSet<String>,
    cbs: Callbacks,
) -> Result<(), String> {
    cbs.progress("Preparing the app…", -1.0);
    let (work, app_dir) = if path.extension().is_some_and(|x| x.eq_ignore_ascii_case("app")) {
        (None, path.to_path_buf())
    } else {
        let (work, app) = unpack(path)?;
        (Some(work), app)
    };

    let result = install_unpacked(adapter, handshake, &app_dir, active, protect, cbs).await;
    if let Some(work) = work {
        let _ = std::fs::remove_dir_all(work);
    }
    result
}

async fn install_unpacked(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    app_dir: &Path,
    active: Option<HashSet<String>>,
    protect: &HashSet<String>,
    cbs: Callbacks,
) -> Result<(), String> {
    // Profiles that come with the app and its extensions.
    let installed_profiles: Vec<Profile> = bundle_profiles(app_dir);
    let main_is_free = std::fs::read(app_dir.join("embedded.mobileprovision"))
        .ok()
        .and_then(Profile::parse)
        .is_some_and(|p| p.free);

    // Free Apple IDs may only have 3 apps' profiles on the device, so, like
    // AltServer, take every free profile off first and put the active ones back after.
    let mut cached: HashMap<String, Profile> = HashMap::new();
    if active.is_some() || main_is_free {
        cbs.progress("Making room for the app…", -1.0);
        let mut mis = misagent(adapter, handshake).await?;
        // `protect` (AltLoad itself) stays: AltStore's active list doesn't include it.
        let removed = remove_profiles(&mut mis, None, Some(protect), true).await?;
        for (bundle_id, profile) in removed {
            if active.as_ref().map_or(true, |a| a.contains(&bundle_id)) {
                cached.insert(bundle_id, profile);
            }
        }
    }

    cbs.progress("Installing…", 0.0);
    let install = super::install_signed(
        adapter,
        handshake,
        app_dir,
        |f| cbs.progress("Installing…", f.clamp(0.0, 1.0)),
        |why| cbs.progress(why, -1.0),
        || Ok(()),
    )
    .await;

    // Put things back even if the install failed.
    let mut mis = misagent(adapter, handshake).await?;
    if let Some(active) = &active {
        for p in &installed_profiles {
            if !active.contains(&p.bundle_id) {
                let _ = mis.remove(&p.uuid).await;
            }
        }
    }
    let mut restore_error = None;
    for (bundle_id, profile) in cached {
        if installed_profiles.iter().any(|p| p.bundle_id == bundle_id) {
            continue; // Installed with the app.
        }
        if let Err(e) = mis.install(profile.data).await {
            restore_error.get_or_insert(err("Couldn't reinstall a provisioning profile", e));
        }
    }

    install?;
    match restore_error {
        Some(e) => Err(e),
        None => Ok(()),
    }
}

fn unpack(ipa: &Path) -> Result<(PathBuf, PathBuf), String> {
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or_default();
    let work = std::env::temp_dir().join(format!("altserver-{stamp}"));
    std::fs::create_dir_all(&work).map_err(|e| err("temp dir", e))?;
    let file = std::fs::File::open(ipa).map_err(|e| err("Couldn't open the app", e))?;
    let mut archive = zip::ZipArchive::new(file).map_err(|e| err("Not a valid IPA", e))?;
    archive.extract(&work).map_err(|e| err("Couldn't unpack the app", e))?;
    super::bundle::make_writable(&work);
    let app = std::fs::read_dir(work.join("Payload"))
        .map_err(|e| err("IPA has no Payload folder", e))?
        .filter_map(Result::ok)
        .map(|e| e.path())
        .find(|p| p.extension().is_some_and(|x| x == "app"))
        .ok_or("IPA has no .app bundle")?;
    Ok((work, app))
}

/// embedded.mobileprovision of the app and every .appex inside it.
fn bundle_profiles(app: &Path) -> Vec<Profile> {
    let mut out = Vec::new();
    let mut stack = vec![app.to_path_buf()];
    while let Some(dir) = stack.pop() {
        if let Some(p) = std::fs::read(dir.join("embedded.mobileprovision")).ok().and_then(Profile::parse) {
            out.push(p);
        }
        for sub in ["PlugIns", "Extensions"] {
            if let Ok(entries) = std::fs::read_dir(dir.join(sub)) {
                for e in entries.filter_map(Result::ok) {
                    let path = e.path();
                    if path.extension().is_some_and(|x| x == "appex") {
                        stack.push(path);
                    }
                }
            }
        }
    }
    out
}

// MARK: - Provisioning profiles (misagent)

pub(super) struct Profile {
    pub(super) data: Vec<u8>,
    pub(super) uuid: String,
    /// application-identifier without the team prefix, e.g. "com.x.TEAMID".
    pub(super) bundle_id: String,
    /// LocalProvision: made for a free Apple ID.
    pub(super) free: bool,
    pub(super) expires: i64,
    pub(super) team_id: String,
    /// DeveloperCertificates, DER.
    pub(super) certificates: Vec<Vec<u8>>,
    /// The UDIDs it's for.
    pub(super) devices: Vec<String>,
    pub(super) entitlements: plist::Dictionary,
}

impl Profile {
    fn json(&self) -> serde_json::Value {
        let find = |needle: &[u8]| self.data.windows(needle.len()).position(|w| w == needle);
        let range = find(b"<?xml").zip(find(b"</plist>").map(|end| end + b"</plist>".len()));
        let dict = range.and_then(|(a, b)| plist::from_bytes::<plist::Dictionary>(&self.data[a..b]).ok()).unwrap_or_default();
        let text = |key: &str| dict.get(key).and_then(|v| v.as_string()).unwrap_or_default().to_string();
        serde_json::json!({
            "uuid": self.uuid, "name": text("Name"), "bundleId": self.bundle_id, "teamId": self.team_id,
            "teamName": text("TeamName"), "expires": self.expires, "free": self.free, "devices": self.devices.len(),
            "entitlements": super::plist_to_json(&plist::Value::Dictionary(self.entitlements.clone())),
        })
    }

    pub(super) fn parse(data: Vec<u8>) -> Option<Self> {
        let find = |needle: &[u8]| data.windows(needle.len()).position(|w| w == needle);
        let start = find(b"<?xml")?;
        let end = find(b"</plist>")? + b"</plist>".len();
        let dict: plist::Dictionary = plist::from_bytes(&data[start..end]).ok()?;
        let uuid = dict.get("UUID")?.as_string()?.to_string();
        let app_id = dict
            .get("Entitlements")
            .and_then(|v| v.as_dictionary())
            .and_then(|e| e.get("application-identifier"))
            .and_then(|v| v.as_string())
            .unwrap_or_default();
        let bundle_id = app_id.split_once('.').map(|(_, rest)| rest.to_string()).unwrap_or_default();
        let free = dict.get("LocalProvision").and_then(|v| v.as_boolean()).unwrap_or(false);
        let expires = dict
            .get("ExpirationDate")
            .and_then(|v| v.as_date())
            .and_then(|d| SystemTime::from(d).duration_since(UNIX_EPOCH).ok())
            .map(|d| d.as_secs() as i64)
            .unwrap_or(0);
        let array = |key: &str| dict.get(key).and_then(|v| v.as_array()).cloned().unwrap_or_default();
        let strings = |key: &str| -> Vec<String> {
            array(key).iter().filter_map(|v| v.as_string().map(str::to_string)).collect()
        };
        Some(Self {
            uuid,
            bundle_id,
            free,
            expires,
            team_id: strings("TeamIdentifier").into_iter().next().unwrap_or_default(),
            certificates: array("DeveloperCertificates").iter().filter_map(|v| v.as_data().map(<[u8]>::to_vec)).collect(),
            devices: strings("ProvisionedDevices"),
            entitlements: dict.get("Entitlements").and_then(|v| v.as_dictionary()).cloned().unwrap_or_default(),
            data,
        })
    }
}

pub(super) async fn misagent(adapter: &mut AdapterHandle, handshake: &mut RsdHandshake) -> Result<MisagentClient, String> {
    MisagentClient::connect_rsd(adapter, handshake)
        .await
        .map_err(|e| err("Couldn't reach misagent", e))
}

async fn amfi(adapter: &mut AdapterHandle, handshake: &mut RsdHandshake) -> Result<AmfiClient, String> {
    AmfiClient::connect_rsd(adapter, handshake)
        .await
        .map_err(|e| err("Couldn't reach Developer Mode on this device", e))
}

/// AltServer's removeAllProfilesForBundleIdentifiers:excludingBundleIdentifiers:limitedToFreeProfiles:.
/// Returns the newest removed profile per bundle ID, so callers can put some back.
async fn remove_profiles(
    mis: &mut MisagentClient,
    include: Option<&HashSet<String>>,
    exclude: Option<&HashSet<String>>,
    free_only: bool,
) -> Result<HashMap<String, Profile>, String> {
    let all = mis
        .copy_all()
        .await
        .map_err(|e| err("Couldn't list provisioning profiles", e))?;

    let mut kept: HashMap<String, Profile> = HashMap::new();
    let mut removed: HashMap<String, Profile> = HashMap::new();

    for profile in all.into_iter().filter_map(Profile::parse) {
        if free_only && !profile.free {
            continue;
        }
        if include.is_some_and(|ids| !ids.contains(&profile.bundle_id)) {
            continue;
        }
        if exclude.is_some_and(|ids| ids.contains(&profile.bundle_id)) {
            // Keep only the newest excluded profile per bundle ID.
            match kept.remove(&profile.bundle_id) {
                Some(previous) => {
                    let (newest, oldest) = if profile.expires > previous.expires {
                        (profile, previous)
                    } else {
                        (previous, profile)
                    };
                    mis.remove(&oldest.uuid)
                        .await
                        .map_err(|e| err("Couldn't remove a provisioning profile", e))?;
                    kept.insert(newest.bundle_id.clone(), newest);
                }
                None => {
                    kept.insert(profile.bundle_id.clone(), profile);
                }
            }
            continue;
        }

        mis.remove(&profile.uuid)
            .await
            .map_err(|e| err("Couldn't remove a provisioning profile", e))?;
        let newer = removed
            .get(&profile.bundle_id)
            .map_or(true, |p| profile.expires > p.expires);
        if newer {
            removed.insert(profile.bundle_id.clone(), profile);
        }
    }
    Ok(removed)
}

// MARK: - Files into an app (house_arrest)

async fn place_file(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    bundle_id: &str,
    source: &Path,
    name: &str,
) -> Result<(), String> {
    let data = std::fs::read(source).map_err(|e| err("Couldn't read the file", e))?;
    // Documents access first, as iloader does; the whole container is the fallback.
    let documents = if name.trim_start_matches('/').starts_with("Documents/") {
        match HouseArrestClient::connect_rsd(adapter, handshake).await {
            Ok(client) => client.vend_documents(bundle_id).await.ok(),
            Err(_) => None,
        }
    } else {
        None
    };
    let mut afc = match documents {
        Some(afc) => afc,
        None => open_container(adapter, handshake, bundle_id).await?,
    };
    write_to_container(&mut afc, name, &data).await
}

/// The apps inside a LiveContainer: [{"folder":"X.app","name":"X","bundleId":"com.x"}].
async fn live_container_apps(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    bundle_id: &str,
) -> Result<serde_json::Value, String> {
    const FOLDER: &str = "/Documents/Applications";
    let mut afc = open_container(adapter, handshake, bundle_id).await?;
    let mut found = Vec::new();
    // No folder yet means no apps.
    for folder in afc.list_dir(FOLDER.to_string()).await.unwrap_or_default() {
        if !folder.ends_with(".app") {
            continue;
        }
        let Ok(mut file) = afc.open(format!("{FOLDER}/{folder}/Info.plist"), AfcFopenMode::RdOnly).await else { continue };
        let data = file.read_entire().await;
        let _ = file.close().await;
        let Some(info) = data.ok().and_then(|d| plist::from_bytes::<plist::Dictionary>(&d).ok()) else { continue };
        let text = |key: &str| info.get(key).and_then(|v| v.as_string()).filter(|s| !s.is_empty()).map(str::to_string);
        let name = text("CFBundleDisplayName").or_else(|| text("CFBundleName")).unwrap_or_else(|| folder.trim_end_matches(".app").to_string());
        found.push(serde_json::json!({ "folder": folder, "name": name, "bundleId": text("CFBundleIdentifier").unwrap_or_default() }));
    }
    found.sort_by_key(|app| app["name"].as_str().unwrap_or_default().to_lowercase());
    Ok(found.into())
}

/// Sets keys in a plist inside an app's container, keeping everything else in it,
/// so a refresh doesn't wipe the app's settings. `fix` is SideStore's sign-in: it's only
/// set when the saved client info is one Apple turns away. Returns whether it was.
async fn merge_plist(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    bundle_id: &str,
    name: &str,
    values: &serde_json::Map<String, serde_json::Value>,
    fix: &serde_json::Map<String, serde_json::Value>,
    unless: Option<&str>,
) -> Result<bool, String> {
    let mut afc = open_container(adapter, handshake, bundle_id).await?;
    let path = format!("/{}", name.trim_start_matches('/'));

    let mut dict = plist::Dictionary::new();
    if let Ok(mut file) = afc.open(path.clone(), AfcFopenMode::RdOnly).await {
        let existing = file.read_entire().await.map_err(|e| err("Couldn't read the app's settings", e));
        let _ = file.close().await;
        dict = plist::from_bytes(&existing?).map_err(|e| err("Couldn't read the app's settings", e))?;
    }
    if unless.is_some_and(|key| dict.contains_key(key)) {
        return Ok(false);
    }
    let fixing = !fix.is_empty() && is_turned_away(dict.get("customAnisetteClientInfo").and_then(|v| v.as_string()));
    let unused = serde_json::Map::new();
    for (key, value) in values.iter().chain(if fixing { fix } else { &unused }) {
        let value = match value {
            serde_json::Value::Bool(b) => plist::Value::Boolean(*b),
            serde_json::Value::String(s) => plist::Value::String(s.clone()),
            serde_json::Value::Object(o) if o.contains_key("hex") => plist::Value::Data(
                o["hex"].as_str().and_then(from_hex).ok_or_else(|| format!("Unsupported setting {key}"))?,
            ),
            other => return Err(format!("Unsupported setting {key}: {other}")),
        };
        dict.insert(key.clone(), value);
    }

    let mut data = Vec::new();
    plist::to_writer_binary(&mut data, &dict).map_err(|e| err("Couldn't write the app's settings", e))?;
    // Swapped in by a rename, as iOS saves settings: it can keep serving its cached
    // copy of a file rewritten in place.
    let staging = format!("{path}.altload");
    write_to_container(&mut afc, &staging, &data).await?;
    afc.rename(staging, path).await.map_err(|e| err("Couldn't save the app's settings", e))?;
    Ok(fixing)
}

fn from_hex(text: &str) -> Option<Vec<u8>> {
    if !text.is_ascii() || text.len() % 2 != 0 {
        return None;
    }
    (0..text.len()).step_by(2).map(|i| u8::from_str_radix(&text[i..i + 2], 16).ok()).collect()
}

/// Whether Apple answers HTTP 503 to this client info. Without one of its own, SideStore
/// uses its default, which calls the Mac's system "macOS".
fn is_turned_away(client_info: Option<&str>) -> bool {
    client_info.is_none_or(|info| info.is_empty() || info.contains("<macOS;"))
}

async fn open_container(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    bundle_id: &str,
) -> Result<AfcClient, String> {
    // The whole container works for apps signed with a development profile
    // (everything AltLoad, AltStore or Catalyst installs). Documents-only access
    // is the fallback for apps with file sharing turned on.
    let container = match HouseArrestClient::connect_rsd(adapter, handshake).await {
        Ok(client) => client.vend_container(bundle_id).await,
        Err(e) => Err(e),
    };
    match container {
        Ok(afc) => Ok(afc),
        Err(container_error) => {
            let documents = match HouseArrestClient::connect_rsd(adapter, handshake).await {
                Ok(client) => client.vend_documents(bundle_id).await,
                Err(e) => Err(e),
            };
            documents.map_err(|e| {
                format!(
                    "iOS won't let AltLoad into this app ({container_error}; {e}). Only apps signed \
                     with a development certificate, or with file sharing on, can receive files."
                )
            })
        }
    }
}

async fn write_to_container(afc: &mut AfcClient, name: &str, data: &[u8]) -> Result<(), String> {
    let path = format!("/{}", name.trim_start_matches('/'));

    // Outermost folder first: LiveContainer's SideStore folder doesn't exist until
    // it first opens.
    let parents: Vec<&Path> = Path::new(&path).ancestors().skip(1).collect();
    for parent in parents.into_iter().rev() {
        if let Some(parent) = parent.to_str() {
            if parent != "/" && !parent.is_empty() {
                let _ = afc.mk_dir(parent).await;
            }
        }
    }
    let mut file = afc
        .open(path.clone(), AfcFopenMode::WrOnly)
        .await
        .map_err(|e| err("Couldn't create the file in the app", e))?;
    file.write_entire(data)
        .await
        .map_err(|e| err("Couldn't write the file", e))?;
    file.close().await.map_err(|e| err("Couldn't finish writing", e))?;
    Ok(())
}

// MARK: - JSON helpers

fn string_field(v: &serde_json::Value, key: &str) -> Result<String, String> {
    v.get(key)
        .and_then(|x| x.as_str())
        .filter(|s| !s.is_empty())
        .map(str::to_string)
        .ok_or_else(|| format!("missing {key}"))
}

fn string_list(v: &serde_json::Value, key: &str) -> Vec<String> {
    v.get(key)
        .and_then(|x| x.as_array())
        .map(|a| a.iter().filter_map(|s| s.as_str().map(str::to_string)).collect())
        .unwrap_or_default()
}

/// `None` when the key is missing or null (AltStore's "don't manage profiles").
fn string_set(v: &serde_json::Value, key: &str) -> Option<HashSet<String>> {
    v.get(key).and_then(|x| x.as_array()).map(|a| a.iter().filter_map(|s| s.as_str().map(str::to_string)).collect())
}

// MARK: - Developer Disk Image, JIT, location

/// Mounts the cryptex Developer Disk Image (iOS 17+ needs it for DVT and
/// debugserver) unless it's already there. Personalised for this device via TSS.
pub(super) async fn ensure_ddi(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    dir: &str,
    cbs: Callbacks,
) -> Result<(), String> {
    cbs.progress("Checking the Developer Disk Image…", -1.0);
    let installed = installed_ddi(adapter, handshake)
        .await
        .map_err(|e| err("Couldn't read the Developer Disk Image state", e))?;
    if installed.is_some() {
        return Ok(());
    }
    cbs.progress("Mounting the Developer Disk Image…", -1.0);
    let assets = Cryptex1Assets::load(dir)
        .await
        .map_err(|e| err("Couldn't read the Developer Disk Image files", e))?;
    install_ddi(adapter, handshake, &assets)
        .await
        .map_err(|e| err("Couldn't mount the Developer Disk Image", e))?;
    Ok(())
}

/// Launches `bundle_id` suspended through DVT process control, so a debugger
/// can attach before it runs. The returned client keeps the launch open; iOS may
/// end a suspended launch once its connection goes away.
pub(super) async fn launch_suspended(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    bundle_id: &str,
    arguments: &[String],
    cbs: Callbacks,
) -> Result<(u64, RemoteServerClient<Box<dyn idevice::ReadWrite>>), String> {
    launch(adapter, handshake, bundle_id, arguments, true, cbs).await
}

/// A launch iOS turns down is tried once more on a new connection: right after the
/// Developer Disk Image is mounted, or while the app's old copy is still closing, the
/// first one can fail.
async fn launch(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    bundle_id: &str,
    arguments: &[String],
    suspended: bool,
    cbs: Callbacks,
) -> Result<(u64, RemoteServerClient<Box<dyn idevice::ReadWrite>>), String> {
    cbs.progress("Launching the app…", -1.0);
    match launch_once(adapter, handshake, bundle_id, arguments, suspended).await {
        Err(e) if e.starts_with(LAUNCH_REFUSED) => {
            cbs.progress(&format!("Note: {e}, trying again"), -1.0);
            tokio::time::sleep(Duration::from_secs(2)).await;
            launch_once(adapter, handshake, bundle_id, arguments, suspended).await
        }
        done => done,
    }
}

const LAUNCH_REFUSED: &str = "Couldn't launch the app";
const LAUNCH_LIMIT: Duration = Duration::from_secs(45);

async fn launch_once(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    bundle_id: &str,
    arguments: &[String],
    suspended: bool,
) -> Result<(u64, RemoteServerClient<Box<dyn idevice::ReadWrite>>), String> {
    let mut server = RemoteServerClient::connect_rsd(adapter, handshake)
        .await
        .map_err(|e| err("Couldn't open the instruments service", e))?;
    server
        .read_message(0)
        .await
        .map_err(|e| err("The instruments service didn't answer", e))?;
    let pid = {
        let mut control = server
            .make_channel("com.apple.instruments.server.services.processcontrol")
            .await
            .map_err(|e| err("Couldn't open process control", e))?;
        // idevice's own `launch_app` drops the reason when iOS answers with an error.
        let mut options = plist::Dictionary::new();
        options.insert("StartSuspendedKey".into(), suspended.into());
        options.insert("KillExisting".into(), true.into());
        let args = vec![
            AuxValue::archived_value(""),
            AuxValue::archived_value(bundle_id),
            AuxValue::archived_value(plist::Dictionary::new()),
            AuxValue::archived_value(plist::Value::Array(arguments.iter().cloned().map(plist::Value::String).collect())),
            AuxValue::archived_value(options),
        ];
        let method = "launchSuspendedProcessWithDevicePath:bundleIdentifier:environment:arguments:options:";
        control.call_method(Some(method), Some(args), true).await.map_err(|e| err(LAUNCH_REFUSED, e))?;
        let answer = async {
            loop {
                let message = control.read_message().await.map_err(|e| err(LAUNCH_REFUSED, e))?;
                if let Some(answer) = launch_answer(message.data.as_ref()) {
                    return answer.map_err(|e| format!("{LAUNCH_REFUSED}: {e}"));
                }
            }
        };
        tokio::time::timeout(LAUNCH_LIMIT, answer)
            .await
            .map_err(|_| "The app didn't launch in time. Unlock the iPhone and try again.".to_string())??
    };
    Ok((pid, server))
}

/// The process id, or why there is none. None for a message that isn't the answer,
/// such as a line the app printed.
fn launch_answer(data: Option<&plist::Value>) -> Option<Result<u64, String>> {
    match data {
        Some(plist::Value::Integer(pid)) => Some(pid.as_unsigned().filter(|p| *p > 0).ok_or_else(|| "iOS gave no process".to_string())),
        Some(plist::Value::String(_)) => None,
        Some(error) => Some(Err(ns_error_text(error).unwrap_or_else(|| "iOS gave no reason".to_string()))),
        None => Some(Err("iOS gave no reason".to_string())),
    }
}

/// An NSError in words, with the errors under it: the deepest one tells the most.
fn ns_error_text(value: &plist::Value) -> Option<String> {
    let error = value.as_dictionary()?;
    // The user info comes as a dictionary, or as a list of keys and values.
    let info = |key: &str| match error.get("NSUserInfo") {
        Some(plist::Value::Dictionary(d)) => d.get(key),
        Some(plist::Value::Array(items)) => items
            .iter()
            .filter_map(plist::Value::as_dictionary)
            .find(|item| item.get("key").and_then(plist::Value::as_string) == Some(key))
            .and_then(|item| item.get("value")),
        _ => error.get(key),
    };
    let mut parts: Vec<String> = ["NSLocalizedDescription", "NSLocalizedFailureReason"]
        .iter()
        .filter_map(|key| info(key)?.as_string().map(|text| text.trim_end_matches('.').to_string()))
        .collect();
    if let Some(domain) = error.get("NSDomain").and_then(plist::Value::as_string) {
        let code = error.get("NSCode").and_then(plist::Value::as_signed_integer).unwrap_or(0);
        parts.push(format!("{domain} {code}"));
    }
    parts.extend(info("NSUnderlyingError").and_then(ns_error_text));
    (!parts.is_empty()).then(|| parts.join("; "))
}

static LOCATION_RUNNING: AtomicBool = AtomicBool::new(false);
static LOCATION_LAT: AtomicU64 = AtomicU64::new(0);
static LOCATION_LON: AtomicU64 = AtomicU64::new(0);

/// Holds the simulated location until `altload_location_stop`. The device drops it
/// when the connection closes, so it's re-sent every few seconds.
async fn simulate_location(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    lat: f64,
    lon: f64,
    cbs: Callbacks,
) -> Result<(), String> {
    LOCATION_LAT.store(lat.to_bits(), Ordering::SeqCst);
    LOCATION_LON.store(lon.to_bits(), Ordering::SeqCst);
    LOCATION_RUNNING.store(true, Ordering::SeqCst);

    let mut server = RemoteServerClient::connect_rsd(adapter, handshake)
        .await
        .map_err(|e| err("Couldn't open the instruments service", e))?;
    server
        .read_message(0)
        .await
        .map_err(|e| err("The instruments service didn't answer", e))?;
    let mut location = LocationSimulationClient::new(&mut server)
        .await
        .map_err(|e| err("Couldn't open location simulation", e))?;

    cbs.progress("Simulating location", -1.0);
    while LOCATION_RUNNING.load(Ordering::SeqCst) {
        let lat = f64::from_bits(LOCATION_LAT.load(Ordering::SeqCst));
        let lon = f64::from_bits(LOCATION_LON.load(Ordering::SeqCst));
        location
            .set(lat, lon)
            .await
            .map_err(|e| err("Couldn't set the location", e))?;
        // Wake often enough to pick up a stop or a new location quickly.
        for _ in 0..12 {
            if !LOCATION_RUNNING.load(Ordering::SeqCst) {
                break;
            }
            tokio::time::sleep(Duration::from_millis(250)).await;
        }
    }
    let _ = location.clear().await;
    Ok(())
}

/// Moves a running `simulate_location` to a new coordinate.
#[no_mangle]
pub extern "C" fn altload_location_update(latitude: f64, longitude: f64) {
    LOCATION_LAT.store(latitude.to_bits(), Ordering::SeqCst);
    LOCATION_LON.store(longitude.to_bits(), Ordering::SeqCst);
}

/// Ends a running `simulate_location`, which then clears the location and returns.
#[no_mangle]
pub extern "C" fn altload_location_stop() {
    LOCATION_RUNNING.store(false, Ordering::SeqCst);
}

#[cfg(test)]
mod sign_in_fix_tests {
    use super::*;

    #[test]
    fn a_refused_launch_says_why() {
        let entry = |key: &str, value: plist::Value| {
            let mut d = plist::Dictionary::new();
            d.insert("key".into(), key.into());
            d.insert("value".into(), value);
            plist::Value::Dictionary(d)
        };
        let error = |domain: &str, code: i64, info: Vec<plist::Value>| {
            let mut d = plist::Dictionary::new();
            d.insert("NSDomain".into(), domain.into());
            d.insert("NSCode".into(), code.into());
            d.insert("NSUserInfo".into(), plist::Value::Array(info));
            plist::Value::Dictionary(d)
        };
        let under = error("FBSOpenApplicationErrorDomain", 3, vec![entry("NSLocalizedFailureReason", "The profile isn't trusted.".into())]);
        let top = error("DTXMessage", 1, vec![entry("NSLocalizedDescription", "The operation failed.".into()), entry("NSUnderlyingError", under)]);
        assert_eq!(
            launch_answer(Some(&top)),
            Some(Err("The operation failed; DTXMessage 1; The profile isn't trusted; FBSOpenApplicationErrorDomain 3".into()))
        );
        assert_eq!(launch_answer(Some(&4242u64.into())), Some(Ok(4242)));
        assert_eq!(launch_answer(Some(&"outputReceived:fromProcess:atTime:".into())), None);
        assert!(launch_answer(None).unwrap().is_err());
    }

    #[test]
    fn only_client_info_apple_turns_away_is_replaced() {
        assert!(is_turned_away(None));
        assert!(is_turned_away(Some("")));
        assert!(is_turned_away(Some("<MacBookPro18,3> <macOS;26.6;25F84> <x>")));
        assert!(!is_turned_away(Some("<MacBookPro13,3> <Mac OS X;26.6;25F84> <x>")));
        assert!(!is_turned_away(Some("<PC> <Windows;6.2(0,0);9200> <x>")));
    }
}
