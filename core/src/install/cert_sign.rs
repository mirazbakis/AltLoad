// Signing a custom IPA with a certificate the user picked, instead of the free
// Apple ID flow. A certificate here is a .p12 (signing certificate + private key)
// and its .mobileprovision, both self-contained: there is no Apple ID sign-in, no
// developer-portal call and no device registration. AltLoad just embeds the
// profile, takes its entitlements, signs the app with the certificate and installs
// it over the same on-device tunnel the Apple ID flow uses.
//
// The certificates come from the AltLoad site (the user downloads one in the app)
// or from a .p12 + .mobileprovision the user imported from Files.

use std::ffi::{c_char, c_void};
use std::path::{Path, PathBuf};
use std::sync::atomic::Ordering;

use apple_codesign_quick::{sign_bundle, BundleSigningSettings, ProvisioningProfile, RustCryptoCmsSigner};
use p12_keystore::{KeyStore, Pkcs12ImportPolicy};

use idevice::rsd::RsdHandshake;
use idevice::tcp::handle::AdapterHandle;

use super::customize::{executable_of, Customization};
use super::device::misagent;
use super::{
    bundle_id_of, customize_app, macho, profile_from_bytes,
    err, init_once, install_signed, open_tunnel_to, opt, read_installed, remove_extensions,
    remove_extensionkit, req, udid_of, unpack_ipa, AltLoadEndpoint, AltLoadInstallResult,
    AltLoadInstallSession, AltLoadProgressCb, Callbacks, Endpoint, ExtensionsMode, Installed,
};

/// Everything a certificate install needs. No Apple ID: the certificate and its
/// provisioning profile stand on their own.
#[repr(C)]
pub struct AltLoadCertInstallConfig {
    /// The signing certificate and private key, a .p12 file.
    pub p12_path: *const c_char,
    /// The .p12 password, or null for the default ("1").
    pub p12_password: *const c_char,
    /// The .mobileprovision that goes with the certificate.
    pub profile_path: *const c_char,
    pub pairing_file_path: *const c_char,
    pub host_name: *const c_char,
    pub endpoints: *const AltLoadEndpoint,
    pub endpoint_count: usize,
    pub ipa_path: *const c_char,
    pub device_name: *const c_char,
    /// App extensions: 0 keep, 1 keep and sign with the main profile, 2 remove.
    pub extensions_mode: i32,
}

struct CertConfig {
    p12_path: String,
    passwords: Vec<String>,
    profile_path: String,
    pairing_file_path: String,
    host_name: String,
    endpoints: Vec<Endpoint>,
    ipa_path: String,
    extensions: ExtensionsMode,
}

impl CertConfig {
    unsafe fn from_raw(c: &AltLoadCertInstallConfig) -> Result<Self, String> {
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
        // The signing packs' .p12 password is "1" by default; "1!" is also tried, as
        // the signing scripts do, in case the file was written with the trailing form.
        let password = opt(c.p12_password, "1");
        let passwords = vec![password.clone(), format!("{password}!")];
        Ok(Self {
            p12_path: req(c.p12_path, "certificate file")?,
            passwords,
            profile_path: req(c.profile_path, "provisioning profile")?,
            pairing_file_path: req(c.pairing_file_path, "pairing file")?,
            host_name: opt(c.host_name, "AltLoad"),
            endpoints,
            ipa_path: req(c.ipa_path, "IPA path")?,
            extensions: ExtensionsMode::from_raw(c.extensions_mode),
        })
    }
}

/// Signs the app bundle at `app_dir` in place with the certificate and profile, and
/// returns it. The profile's entitlements are used as they are, and every extension
/// is signed with the same profile so a wildcard certificate covers the whole app.
fn sign_with_cert(
    app_dir: &Path,
    p12: &[u8],
    passwords: &[String],
    profile_bytes: &[u8],
    mode: ExtensionsMode,
    custom: Option<&Customization>,
    cbs: Callbacks,
) -> Result<PathBuf, String> {
    cbs.progress("Signing…", 0.1);

    // Extensions: match the Apple ID flow's choices. Keep and "main profile" sign
    // them with the same profile below; Remove takes them out first.
    if mode == ExtensionsMode::Remove {
        remove_extensions(app_dir)?;
    } else {
        // ExtensionKit extensions can't be re-signed this way, and iOS refuses the
        // whole app if they're left unsigned, so they come out either way.
        remove_extensionkit(app_dir)?;
    }

    let profile = ProvisioningProfile::parse(profile_bytes)
        .map_err(|e| err("Couldn't read the provisioning profile", e))?;
    let team_id = profile.team_id().to_string();
    let entitlements = profile.entitlements().clone();
    let mut main_entitlements = entitlements.clone();
    let mut embeds = true;
    if let Some(custom) = custom {
        custom.change_entitlements(&mut main_entitlements);
        embeds = !custom.hides_profile();
    }

    let signer = signer_from(p12, passwords, profile.certificate_chain_der())?;

    let mut settings = BundleSigningSettings::new(&team_id, main_entitlements, Some(&signer));
    if embeds {
        settings.embedded_mobileprovision = Some(profile_bytes);
    } else {
        remove_profiles(app_dir);
    }
    // Each extension gets the same profile and entitlements. apple-codesign-quick
    // only embeds a profile in a sub-bundle when it's named here.
    let plugin_ids = plugin_bundle_ids(app_dir);
    for id in &plugin_ids {
        if embeds {
            settings.embedded_mobileprovisions_by_bundle_id.insert(id.clone(), profile_bytes);
        }
        settings.entitlements_by_bundle_id.insert(id.clone(), entitlements.clone());
    }

    cbs.progress("Signing…", 0.3);
    sign_bundle(app_dir, &settings).map_err(|e| err("Signing failed", e))?;
    Ok(app_dir.to_path_buf())
}

/// The signer in a .p12, with the certificates that vouch for it.
fn signer_from(p12: &[u8], passwords: &[String], profile_chain: &[Vec<u8>]) -> Result<RustCryptoCmsSigner, String> {
    let keystore = passwords
        .iter()
        .find_map(|pw| KeyStore::from_pkcs12(p12, pw, Pkcs12ImportPolicy::Relaxed).ok())
        .ok_or("Couldn't open the certificate. Check its password.")?;
    let (_, chain) = keystore
        .private_key_chain()
        .ok_or("That certificate file has no private key in it.")?;
    let key_der = chain.key().as_der().to_vec();
    let certs = chain.certs();
    let leaf_der = certs
        .first()
        .ok_or("That certificate file has no certificate in it.")?
        .as_der()
        .to_vec();
    // The .p12's own intermediates, then the profile's chain. RustCryptoCmsSigner
    // adds Apple's WWDR and root itself and builds the ordered chain from these.
    let mut chain_der: Vec<Vec<u8>> = certs.iter().skip(1).map(|c| c.as_der().to_vec()).collect();
    chain_der.extend(profile_chain.iter().cloned());

    RustCryptoCmsSigner::from_der(&key_der, &leaf_der, chain_der.iter().map(Vec::as_slice))
        .map_err(|e| err("That certificate can't be used for signing", e))
}

/// The app and its extensions: every bundle with entitlements and a profile of its own.
fn signed_parts(app_dir: &Path) -> Vec<PathBuf> {
    let mut parts = vec![app_dir.to_path_buf()];
    let plugins = std::fs::read_dir(app_dir.join("PlugIns")).into_iter().flatten().filter_map(Result::ok).map(|e| e.path());
    parts.extend(plugins.filter(|p| p.extension().is_some_and(|x| x == "appex")));
    parts
}

/// Takes the profiles out of the app and returns them.
fn remove_profiles(app_dir: &Path) -> Vec<Vec<u8>> {
    let mut found = Vec::new();
    for part in signed_parts(app_dir) {
        let path = part.join("embedded.mobileprovision");
        if let Ok(data) = std::fs::read(&path) {
            let _ = std::fs::remove_file(&path);
            if !found.contains(&data) {
                found.push(data);
            }
        }
    }
    found
}

/// Signs an app that's already signed once more, with the user's entitlements and
/// without its profiles if they hide them. Returns the profiles that were taken out.
pub(super) fn sign_again(app_dir: &Path, p12: &[u8], password: &str, custom: &Customization) -> Result<Vec<Vec<u8>>, String> {
    let profile_bytes = std::fs::read(app_dir.join("embedded.mobileprovision"))
        .map_err(|e| err("Couldn't read the provisioning profile", e))?;
    let profile = ProvisioningProfile::parse(&profile_bytes).map_err(|e| err("Couldn't read the provisioning profile", e))?;
    let signer = signer_from(p12, &[password.to_string()], profile.certificate_chain_der())?;

    let entitlements_of = |part: &Path| {
        macho::entitlements(&executable_of(part)?).ok_or("Couldn't read the app's entitlements.".to_string())
    };
    let mut entitlements = entitlements_of(app_dir)?;
    custom.change_entitlements(&mut entitlements);
    let mut settings = BundleSigningSettings::new(profile.team_id(), entitlements, Some(&signer));
    for part in signed_parts(app_dir).iter().skip(1) {
        settings.entitlements_by_bundle_id.insert(bundle_id_of(part), entitlements_of(part)?);
    }
    // Without new ones in the settings, the profiles that are there stay.
    let removed = if custom.hides_profile() { remove_profiles(app_dir) } else { Vec::new() };
    sign_bundle(app_dir, &settings).map_err(|e| err("Signing failed", e))?;
    Ok(removed)
}

/// Gives iOS the profiles that aren't in the app, so it still accepts it.
pub(super) async fn install_profiles(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    profiles: Vec<Vec<u8>>,
) -> Result<(), String> {
    if profiles.is_empty() {
        return Ok(());
    }
    let mut mis = misagent(adapter, handshake).await?;
    for profile in profiles {
        mis.install(profile).await.map_err(|e| err("Couldn't install the provisioning profile", e))?;
    }
    Ok(())
}

/// The bundle identifiers of the app's extensions (PlugIns/*.appex).
fn plugin_bundle_ids(app_dir: &Path) -> Vec<String> {
    let plugins = app_dir.join("PlugIns");
    let Ok(entries) = std::fs::read_dir(&plugins) else {
        return Vec::new();
    };
    entries
        .filter_map(Result::ok)
        .map(|e| e.path())
        .filter(|p| p.extension().is_some_and(|x| x == "appex"))
        .filter_map(|p| {
            plist::from_file::<_, plist::Dictionary>(p.join("Info.plist"))
                .ok()
                .and_then(|info| info.get("CFBundleIdentifier").and_then(|v| v.as_string()).map(str::to_string))
        })
        .collect()
}

async fn run_cert_install(
    cfg: CertConfig,
    custom: Option<Customization>,
    keep_ipa: Option<PathBuf>,
    cbs: Callbacks,
    cancelled: &std::sync::atomic::AtomicBool,
) -> Result<Installed, String> {
    let check = || {
        if cancelled.load(Ordering::SeqCst) {
            Err("Cancelled.".to_string())
        } else {
            Ok(())
        }
    };

    // The IPA unpacks while the tunnel opens.
    let unpack = {
        let ipa = cfg.ipa_path.clone();
        tokio::task::spawn_blocking(move || unpack_ipa(&ipa))
    };

    let result = async {
        cbs.progress("Connecting to this device…", -1.0);
        let (mut adapter, mut handshake) =
            open_tunnel_to(&cfg.pairing_file_path, &cfg.host_name, &cfg.endpoints).await?;
        let udid = udid_of(&handshake)?;
        check()?;

        cbs.progress("Preparing the app…", -1.0);
        let (work, app_dir) = unpack
            .await
            .map_err(|e| err("Couldn't unpack the IPA", e))??;
        let outcome = async {
            let p12 = std::fs::read(&cfg.p12_path).map_err(|e| err("Couldn't read the certificate", e))?;
            let profile = std::fs::read(&cfg.profile_path)
                .map_err(|e| err("Couldn't read the provisioning profile", e))?;
            check()?;
            customize_app(custom.as_ref(), &app_dir, cbs).await?;
            check()?;

            cbs.progress("Signing…", 0.0);
            let details = profile_from_bytes(&profile);
            let hidden = if custom.as_ref().is_some_and(Customization::hides_profile) { vec![profile.clone()] } else { Vec::new() };
            let signed = {
                let (app, passwords, mode) = (app_dir.clone(), cfg.passwords.clone(), cfg.extensions);
                tokio::task::spawn_blocking(move || sign_with_cert(&app, &p12, &passwords, &profile, mode, custom.as_ref(), cbs))
                    .await
                    .map_err(|e| err("Signing failed", e))??
            };
            check()?;

            if let Some(to) = keep_ipa {
                cbs.progress("Saving the signed IPA…", -1.0);
                let app = signed.clone();
                let saved = tokio::task::spawn_blocking(move || super::upload::pack(&app, &to)).await;
                if let Err(e) = saved.unwrap_or_else(|e| Err(e.to_string())) {
                    cbs.progress(&format!("Warning: The signed IPA couldn't be saved: {e}"), -1.0);
                }
                check()?;
            }

            install_profiles(&mut adapter, &mut handshake, hidden).await?;
            cbs.progress("Installing…", 0.0);
            install_signed(
                &mut adapter,
                &mut handshake,
                &signed,
                |f| cbs.progress("Installing…", f.clamp(0.0, 1.0)),
                |why| cbs.progress(why, -1.0),
            )
            .await
            .map_err(|e| err("Install failed", e))?;

            let mut installed = read_installed(&signed);
            // From the certificate's own profile: the one in the app may be hidden.
            installed.team_id = details.team_id;
            installed.expiration_unix = details.expiration_unix;
            installed.certificates = details.certificates;
            installed.udid = udid.clone();
            Ok(installed)
        }
        .await;
        let _ = std::fs::remove_dir_all(&work);
        outcome
    }
    .await;
    result
}

// MARK: - FFI

/// Signs the IPA at `config.ipa_path` with the certificate and provisioning profile
/// in the config, and installs it over the tunnel. Blocking; call from a background
/// thread. Progress arrives on that thread. Reuses the install session for cancel.
#[no_mangle]
pub unsafe extern "C" fn altload_cert_install_session_run(
    session: *mut AltLoadInstallSession,
    config: *const AltLoadCertInstallConfig,
    progress_cb: AltLoadProgressCb,
    ctx: *mut c_void,
    out: *mut AltLoadInstallResult,
) -> i32 {
    if session.is_null() || config.is_null() || out.is_null() {
        return 2;
    }
    *out = AltLoadInstallResult::empty();
    init_once();

    let cfg = match CertConfig::from_raw(&*config) {
        Ok(c) => c,
        Err(e) => {
            (*out).error = super::cstr(e);
            return 1;
        }
    };

    let session = &*session;
    session.cancelled.store(false, Ordering::SeqCst);

    let custom = match session.customization() {
        Ok(custom) => custom,
        Err(e) => {
            (*out).error = super::cstr(e);
            return 1;
        }
    };
    let cbs = Callbacks { progress: progress_cb, prompt: None, ctx };

    let rt = match tokio::runtime::Builder::new_multi_thread().enable_all().build() {
        Ok(rt) => rt,
        Err(e) => {
            (*out).error = super::cstr(format!("failed to start runtime: {e}"));
            return 1;
        }
    };

    let result = crate::block_on(&rt, || async {
        run_cert_install(cfg, custom, session.keep_ipa.lock().unwrap().clone(), cbs, &session.cancelled).await
    });

    match result {
        Ok(done) => {
            (*out).bundle_id = super::cstr(done.bundle_id);
            (*out).app_name = super::cstr(done.app_name);
            (*out).app_version = super::cstr(done.app_version);
            (*out).udid = super::cstr(done.udid);
            (*out).team_id = super::cstr(done.team_id);
            (*out).expiration_unix = done.expiration_unix;
            (*out).certificates = super::cstr(done.certificates);
            0
        }
        Err(e) => {
            (*out).error = super::cstr(e);
            1
        }
    }
}
