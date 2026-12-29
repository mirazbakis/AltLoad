// Handing the Apple ID of an install to the app it installed.
//
// AltLoad reads the sign-in file itself when it opens. AltStore, SideStore and Catalyst
// keep theirs in the Keychain and their database, which only they can write to, so they
// get a small library (core/signin) that moves the file in there on first launch and
// deletes it. No other app is ever given the password.
//
// An Apple ID and password alone aren't a sign-in to them: SideStore also wants Apple's
// token, the anisette identity it was made for, the certificate, and an active team. All
// of it comes from the sign-in that signed the app, so nothing new is asked of Apple.

use super::*;

use idevice::afc::opcode::AfcFopenMode;
use idevice::house_arrest::HouseArrestClient;
use idevice::RsdService;
use base64::{prelude::BASE64_STANDARD as BASE64, Engine as _};
use isideload::dev::device_type::dev_url;

const LIBRARY: &[u8] = include_bytes!("../../signin/AltLoadSignIn.dylib");
const LIBRARY_NAME: &str = "AltLoadSignIn.dylib";
/// Where the app finds it, under its home folder.
const FILE: &str = "Library/altload-signin.json";

/// An app that takes the sign-in.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct Taker {
    /// The service its Keychain items are under, or None when it reads the file itself.
    service: Option<&'static str>,
    /// Its home folder inside the container.
    home: &'static str,
}

/// Which app `bundle_id` (with or without the team ID signing adds) is, if it takes one.
pub(super) fn taker(bundle_id: &str) -> Option<Taker> {
    let is = |id: &str| {
        let bundle_id = bundle_id.to_ascii_lowercase();
        bundle_id == id || bundle_id.strip_prefix(id).is_some_and(|rest| rest.starts_with('.'))
    };
    let store = |service, home| Some(Taker { service: Some(service), home });
    if is("com.rileytestut.altstore") {
        store("com.rileytestut.AltStore", "")
    } else if is("com.sidestore.sidestore") {
        store("com.SideStore.SideStore", "")
    } else if is("com.mirazbakis.catalyst") {
        store("com.mirazbakis.Catalyst", "")
    } else if is("com.kdt.livecontainer") {
        // LiveContainer's built-in SideStore.
        store("com.SideStore.SideStore", "Documents/SideStore/")
    } else if is("com.mirazbakis.altload") {
        Some(Taker { service: None, home: "" })
    } else {
        None
    }
}

/// Gets an unpacked app ready to take the sign-in, before it's signed. False when this
/// app doesn't take one.
pub(super) fn prepare(app: &Path) -> Result<bool, String> {
    let Some(taker) = taker(&bundle_id_of(app)) else { return Ok(false) };
    if taker.service.is_none() {
        return Ok(true);
    }
    let frameworks = app.join("Frameworks");
    let (bundle, path) = if taker.home.is_empty() {
        (app.to_path_buf(), format!("@executable_path/Frameworks/{LIBRARY_NAME}"))
    } else {
        match built_in_sidestore(&frameworks) {
            Some(bundle) => (bundle, format!("@loader_path/../{LIBRARY_NAME}")),
            None => return Ok(false), // LiveContainer without SideStore.
        }
    };
    let info: plist::Dictionary =
        plist::from_file(bundle.join("Info.plist")).map_err(|e| err("Couldn't read Info.plist", e))?;
    let name = info.get("CFBundleExecutable").and_then(|v| v.as_string()).ok_or("The app names no executable.")?;
    let executable = bundle.join(name);
    let mut data = std::fs::read(&executable).map_err(|e| err("Couldn't read the app", e))?;
    if add_library(&mut data, &path)? {
        std::fs::create_dir_all(&frameworks).map_err(|e| err("Couldn't prepare the app", e))?;
        std::fs::write(frameworks.join(LIBRARY_NAME), LIBRARY).map_err(|e| err("Couldn't prepare the app", e))?;
        std::fs::write(&executable, &data).map_err(|e| err("Couldn't prepare the app", e))?;
    }
    Ok(true)
}

fn built_in_sidestore(frameworks: &Path) -> Option<PathBuf> {
    std::fs::read_dir(frameworks)
        .ok()?
        .filter_map(Result::ok)
        .map(|e| e.path())
        .find(|p| p.is_dir() && bundle_id_of(p).eq_ignore_ascii_case("com.SideStore.SideStore"))
}

/// Servers on SideStore's own list, which are the only ones it keeps using.
const SIDESTORE_SERVERS: [&str; 22] = [
    "ani.sidestore.io", "ani.sidestore.app", "ani.sidestore.zip", "ani.846969.xyz", "new.ani.sidestore.io",
    "mac-ani.jkcoxson.com", "ani.jkcoxson.com", "win.ani.sidestore.io", "ani.npeg.us", "5.249.163.88_6969",
    "anisette.wedotstud.io", "ani.xu30.top", "ani.owoellen.rocks", "ani.idevicehacked.com", "ani.neoarz.com",
    "ani3server.fly.dev", "ani.jaydenha.uk", "anisette.crystall1ne.dev", "omni.ethxn.xyz",
    "ani.sjwon0368.dpdns.org", "ani.uwucloud.fun", "anisette.lillq.me",
];
/// Takes over for a server SideStore doesn't list: on the same Apple library, an identity
/// gives the same machine on every server.
const SIDESTORE_FALLBACK: &str = "https://mac-ani.jkcoxson.com";
/// DeviceOps.swift's `clientInfo` and `userAgent`, which Apple accepts from SideStore.
const CLIENT_INFO: &str = "<MacBookPro13,3> <Mac OS X;26.6;25F84> <com.apple.AuthKit/1 (com.apple.akd/1.0)>";
const USER_AGENT: &str = "akd/1.0 CFNetwork/811.5.4 Darwin/16.7.0";

/// SideStore's settings: this iPhone is registered, and what it signs in with is set to what AltLoad signed in with. It must not move to
/// another server by itself: one on another Apple library makes a new identity, which
/// ends the sign-in.
fn sidestore_settings(server: &str, serial: &str) -> serde_json::Value {
    let server = server.trim().trim_end_matches('/');
    let listed = SIDESTORE_SERVERS.contains(&host_of(server).as_str());
    serde_json::json!({
        "isDeviceRegistered": true,
        "menuAnisetteURL": if listed { server } else { SIDESTORE_FALLBACK },
        "useOnDeviceAnisette": false,
        "disableAnisetteRotation": true,
        "customAnisetteClientInfo": CLIENT_INFO,
        "customAnisetteUserAgent": USER_AGENT,
        // The one the identity was made with, or Apple takes it for another device.
        "customAnisetteSerialNumber": serial,
    })
}

/// ALTTeamType's numbers.
fn team_type(kind: &str) -> u8 {
    match kind {
        "free" => 1,
        "individual" => 2,
        "organization" => 3,
        _ => 0,
    }
}

/// Everything `bundle_id` needs to be signed in, from the session that signed it. Asked
/// before the install, which can leave the iPhone without the internet. What can't be had
/// is left out and said, as the app can still ask for that part itself.
pub(super) async fn gather(
    dev: &mut DeveloperSession,
    team: &TeamInfo,
    cert: Result<CertificateIdentity, String>,
    bundle_id: &str,
    email: &str,
    password: &str,
    cbs: Callbacks,
) -> serde_json::Value {
    let Some(taker) = taker(bundle_id) else { return serde_json::Value::Null };
    let mut given = serde_json::json!({ "service": taker.service, "email": email, "password": password });
    let missing = |what: &str, why: &str| cbs.progress(&format!("Note: the app gets no {what}: {why}"), -1.0);
    let p12 = match &cert {
        Ok(cert) => cert.as_p12(&cert.machine_id).await.map(|p12| (p12, &cert.machine_id)).map_err(|e| e.to_string()),
        Err(e) => Err(e.clone()),
    };
    match p12 {
        Ok((p12, machine_id)) => {
            given["certificate"] = BASE64.encode(p12).into();
            given["certificatePassword"] = machine_id.clone().into();
        }
        Err(e) => missing("certificate", &e),
    }
    // Another AltLoad signs in by itself, but needs the same certificate to refresh with.
    if taker.service.is_none() {
        return given;
    }
    let identity = recent_identity(email);

    // The number Apple knows the person by, which is what the app would save.
    let person: plist::Dictionary = dev
        .send_dev_request(&dev_url("viewDeveloper", DeveloperDeviceType::Any), None, "developer")
        .await
        .unwrap_or_default();
    let field = |key: &str| person.get(key).and_then(|v| v.as_string()).filter(|s| !s.is_empty()).map(str::to_string);
    let name = |key: &str, known: Option<String>| field(key).or(known).unwrap_or_default();
    given["person"] = serde_json::json!({
        "id": field("personId").unwrap_or_else(|| team.team.team_id.clone()),
        "firstName": name("firstName", identity.as_ref().map(|i| i.first_name.clone())),
        "lastName": name("lastName", identity.as_ref().map(|i| i.last_name.clone())),
    });
    given["team"] = serde_json::json!({
        "id": team.team.team_id,
        "name": team.team.name.clone().unwrap_or_default(),
        "type": team_type(team.kind),
    });

    // AltStore asks its AltServer for anisette data and has no use for a token.
    if taker.service == Some("com.rileytestut.AltStore") {
        return given;
    }
    let Some((identity, (identifier, adi_pb, serial))) = identity.and_then(|i| i.identity().and_then(|state| Some((i, (state.keychain_identifier, state.adi_pb?, state.serial_number))))) else {
        missing("token", "its anisette identity wasn't found");
        return given;
    };
    let headers = match dev.get_headers().await {
        Ok(headers) => headers,
        Err(e) => {
            missing("token", &e.to_string());
            return given;
        }
    };
    let header = |key: &str| headers.get(key).and_then(|v| v.to_str().ok()).map(str::to_string);
    let (Some(token), Some(adsid)) = (header("X-Apple-GS-Token"), header("X-Apple-I-Identity-Id")) else {
        missing("token", "the session has none");
        return given;
    };
    given["token"] = token.into();
    given["adsid"] = adsid.into();
    given["identifier"] = BASE64.encode(identifier).into();
    given["adiPb"] = BASE64.encode(adi_pb).into();
    given["settings"] = sidestore_settings(&identity.server, serial.as_deref().unwrap_or(isideload::anisette::remote_v3::SERIAL_NUMBER));
    given
}

/// Leaves what `gather` found in the installed app, for it to take on first launch.
pub(super) async fn hand_over(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    bundle_id: &str,
    given: &serde_json::Value,
) -> Result<(), String> {
    let taker = taker(bundle_id).ok_or("This app doesn't take a sign-in.")?;
    let data = given.to_string();
    let mut afc = HouseArrestClient::connect_rsd(adapter, handshake)
        .await
        .map_err(|e| err("house_arrest", e))?
        .vend_container(bundle_id)
        .await
        .map_err(|e| err("iOS won't let AltLoad into the app", e))?;
    let path = format!("/{}{FILE}", taker.home);
    let mut folder = String::new();
    for part in Path::new(&path).parent().into_iter().flat_map(|p| p.iter()).filter_map(|p| p.to_str()) {
        if part != "/" {
            folder = format!("{folder}/{part}");
            let _ = afc.mk_dir(folder.clone()).await;
        }
    }
    let mut file = afc.open(path, AfcFopenMode::WrOnly).await.map_err(|e| err("Couldn't save the sign-in", e))?;
    file.write_entire(data.as_bytes()).await.map_err(|e| err("Couldn't save the sign-in", e))?;
    file.close().await.map_err(|e| err("Couldn't save the sign-in", e))
}

// MARK: - Mach-O

const MH_MAGIC_64: u32 = 0xfeed_facf;
const FAT_MAGIC: u32 = 0xcafe_babe;
const LC_SEGMENT_64: u32 = 0x19;
const LC_LOAD_WEAK_DYLIB: u32 = 0x8000_0018;
const HEADER: usize = 32;

fn u32_at(data: &[u8], at: usize) -> Result<u32, String> {
    data.get(at..at + 4)
        .map(|b| u32::from_le_bytes(b.try_into().unwrap()))
        .ok_or_else(|| "The app's executable is cut short.".to_string())
}

/// Makes the executable load `path` too. Weakly, so the app still opens without it.
/// False when it already does.
fn add_library(data: &mut [u8], path: &str) -> Result<bool, String> {
    if data.len() >= 8 && u32::from_be_bytes(data[..4].try_into().unwrap()) == FAT_MAGIC {
        let be = |at: usize| data.get(at..at + 4).map(|b| u32::from_be_bytes(b.try_into().unwrap()) as usize);
        let count = be(4).unwrap_or(0).min(16);
        let slices: Option<Vec<(usize, usize)>> =
            (0..count).map(|i| Some((be(8 + i * 20 + 8)?, be(8 + i * 20 + 12)?))).collect();
        let mut added = false;
        for (at, size) in slices.ok_or("The app's executable is cut short.")? {
            let end = at.checked_add(size).ok_or("The app's executable is cut short.")?;
            let slice = data.get_mut(at..end).ok_or("The app's executable is cut short.")?;
            added |= add_library_to_slice(slice, path)?;
        }
        return Ok(added);
    }
    add_library_to_slice(data, path)
}

fn add_library_to_slice(data: &mut [u8], path: &str) -> Result<bool, String> {
    if u32_at(data, 0)? != MH_MAGIC_64 {
        return Err("The app's executable isn't a 64-bit one.".into());
    }
    let count = u32_at(data, 16)?;
    let size = u32_at(data, 20)? as usize;
    let end = HEADER + size;

    // The commands can grow up to where the first section's contents start.
    let mut room = data.len();
    let mut at = HEADER;
    for _ in 0..count {
        let kind = u32_at(data, at)?;
        let length = u32_at(data, at + 4)? as usize;
        if length < 8 || at + length > end || end > data.len() {
            return Err("The app's executable is damaged.".into());
        }
        if kind == LC_SEGMENT_64 {
            for i in 0..u32_at(data, at + 64)? as usize {
                let section = at + 72 + i * 80;
                let offset = u32_at(data, section + 48)? as usize;
                if offset > 0 {
                    room = room.min(offset);
                }
            }
        } else if kind == LC_LOAD_WEAK_DYLIB {
            let name = at + u32_at(data, at + 8)? as usize;
            if data.get(name..at + length).is_some_and(|n| n.starts_with(path.as_bytes())) {
                return Ok(false);
            }
        }
        at += length;
    }

    let length = (24 + path.len() + 1).next_multiple_of(8);
    if at != end || end + length > room || data[end..end + length].iter().any(|b| *b != 0) {
        return Err("The app's executable has no room for it.".into());
    }
    let mut command = Vec::with_capacity(length);
    // cmd, cmdsize, name offset, timestamp, current and compatibility version.
    for value in [LC_LOAD_WEAK_DYLIB, length as u32, 24, 2, 0x10000, 0x10000] {
        command.extend(value.to_le_bytes());
    }
    command.extend(path.as_bytes());
    command.resize(length, 0);
    data[end..end + length].copy_from_slice(&command);
    data[16..20].copy_from_slice(&(count + 1).to_le_bytes());
    data[20..24].copy_from_slice(&((size + length) as u32).to_le_bytes());
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_the_apps_with_an_apple_sign_in_take_it() {
        for id in [
            "com.rileytestut.AltStore", "com.rileytestut.AltStore.ABCDE12345", "com.rileytestut.AltStore.Beta.ABCDE12345",
            "com.SideStore.SideStore.ABCDE12345", "com.mirazbakis.Catalyst.ABCDE12345",
        ] {
            assert!(taker(id).unwrap().service.is_some(), "{id}");
        }
        assert_eq!(taker("com.mirazbakis.AltLoad.ABCDE12345").unwrap().service, None);
        assert_eq!(taker("com.kdt.livecontainer.ABCDE12345").unwrap().home, "Documents/SideStore/");
        for id in ["com.utmapp.UTM", "com.husk.app", "com.rileytestut.AltStoreFake", "com.sidestore.sidestorex", ""] {
            assert_eq!(taker(id), None, "{id}");
        }
    }

    #[test]
    fn sidestore_stays_on_the_server_that_signed_in() {
        let on = |server: &str| sidestore_settings(server, "C02X")["menuAnisetteURL"].as_str().unwrap().to_string();
        assert_eq!(on("https://ani.jkcoxson.com/"), "https://ani.jkcoxson.com");
        assert_eq!(on("https://ani3.stikstore.app"), SIDESTORE_FALLBACK);
        assert!(!CLIENT_INFO.contains("<macOS;"));
    }

    /// A header with one segment whose only section starts at `text`.
    fn executable(text: u32) -> Vec<u8> {
        let mut d = vec![0u8; 4096];
        let mut put = |at: usize, v: u32| d[at..at + 4].copy_from_slice(&v.to_le_bytes());
        put(0, MH_MAGIC_64);
        put(16, 1);
        put(20, 152);
        put(32, LC_SEGMENT_64);
        put(36, 152);
        put(32 + 64, 1);
        put(32 + 72 + 48, text);
        d
    }

    #[test]
    fn the_library_is_added_once_and_only_where_there_is_room() {
        let path = "@executable_path/Frameworks/AltLoadSignIn.dylib";
        let mut d = executable(1024);
        assert!(add_library(&mut d, path).unwrap());
        assert_eq!(u32_at(&d, 16).unwrap(), 2);
        assert_eq!(&d[HEADER + 152 + 24..][..path.len()], path.as_bytes());
        let once = d.clone();
        assert!(!add_library(&mut d, path).unwrap());
        assert_eq!(d, once);

        assert!(add_library(&mut executable(200), path).is_err());
        assert!(add_library(&mut vec![0; 64], path).is_err());
        assert!(add_library(&mut [], path).is_err());
    }

    /// Adds it to a real app, for trying out: ALTLOAD_APP=/…/SideStore.app
    #[test]
    #[ignore]
    fn prepare_a_real_app() {
        let app = std::env::var("ALTLOAD_APP").expect("ALTLOAD_APP");
        assert!(prepare(Path::new(&app)).unwrap());
    }
}
