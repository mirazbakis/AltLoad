// What someone changed about a custom IPA before signing it: its name, bundle ID, icon
// and Info.plist, tweaks to load, and parts to take out. Only for IPAs the user picked,
// never for the stores AltLoad offers.
//
// The app keeps the choices in a folder next to the IPA's name: options.plist, an icon
// folder with PNGs and a tweaks folder. They're applied to the unpacked app, so the
// original IPA never changes and a later refresh starts from it again.

use std::collections::HashMap;
use std::io::{Read, Write};

use serde::Deserialize;

use super::macho;
use super::*;

#[derive(Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
struct Options {
    name: String,
    bundle_id: String,
    version: String,
    build: String,
    minimum_os: String,
    /// "Light", "Dark" or "Automatic"; empty leaves it as it is.
    appearance: String,
    /// "on" or "off"; empty leaves it as it is.
    liquid_glass: String,
    file_sharing: bool,
    document_browser: bool,
    pro_motion: bool,
    game_mode: bool,
    full_screen: bool,
    remove_url_schemes: bool,
    /// Links the app opens besides its own, such as "myapp" for myapp://.
    add_url_schemes: Vec<String>,
    remove_device_limits: bool,
    remove_watch: bool,
    hide_profile: bool,
    /// File names in the tweaks folder, in the order they load.
    tweaks: Vec<String>,
    /// Find tweaks through @rpath instead of @executable_path.
    use_rpath: bool,
    /// Put tweaks next to the executable instead of in Frameworks.
    in_root: bool,
    /// The app doesn't open when a tweak can't load.
    required: bool,
    into_extensions: bool,
    replace_substrate: bool,
    drop_libraries: Vec<String>,
    remove_files: Vec<String>,
    info_set: plist::Dictionary,
    info_remove: Vec<String>,
    entitlements_set: plist::Dictionary,
    entitlements_remove: Vec<String>,
}

#[derive(Clone)]
pub(super) struct Customization {
    folder: PathBuf,
    /// ElleKit's .deb, for tweaks that need a hooking library.
    ellekit: PathBuf,
    options: Options,
}

const SUBSTRATE: &str = "CydiaSubstrate.framework/CydiaSubstrate";
/// Other names tweaks know the hooking library by. ElleKit answers to all of them.
const HOOKING: [&str; 5] = ["CydiaSubstrate", "libsubstrate.dylib", "libellekit.dylib", "libhooker.dylib", "libsubstitute.dylib"];
/// The design iOS 26 introduced goes to apps built with its SDK.
const SDK_26: u32 = 0x1a_0000;
const SDK_18: u32 = 0x12_0500;

impl Customization {
    pub(super) fn load(folder: &Path, ellekit: &Path) -> Result<Self, String> {
        let options = plist::from_file(folder.join("options.plist"))
            .map_err(|e| err("Couldn't read what you customized", e))?;
        Ok(Self { folder: folder.to_path_buf(), ellekit: ellekit.to_path_buf(), options })
    }

    pub(super) fn hides_profile(&self) -> bool {
        self.options.hide_profile
    }

    /// Whether the app has to be signed differently from how isideload does it.
    pub(super) fn changes_signing(&self) -> bool {
        self.options.hide_profile || !self.options.entitlements_set.is_empty() || !self.options.entitlements_remove.is_empty()
    }

    pub(super) fn change_entitlements(&self, entitlements: &mut plist::Dictionary) {
        for key in &self.options.entitlements_remove {
            entitlements.remove(key);
        }
        for (key, value) in &self.options.entitlements_set {
            entitlements.insert(key.clone(), value.clone());
        }
    }

    /// Changes the unpacked app. Returns things worth telling the user.
    pub(super) fn apply(&self, app: &Path) -> Result<Vec<String>, String> {
        let o = &self.options;
        let mut notes = Vec::new();

        for path in &o.remove_files {
            remove_inside(app, path)?;
        }
        if o.remove_watch {
            for folder in ["Watch", "com.apple.WatchPlaceholder"] {
                remove_inside(app, folder)?;
            }
        }

        let info_path = app.join("Info.plist");
        let mut info: plist::Dictionary = plist::from_file(&info_path).map_err(|e| err("Couldn't read Info.plist", e))?;
        self.change_info(app, &mut info)?;
        self.change_icon(app, &mut info)?;
        plist::to_file_binary(&info_path, &info).map_err(|e| err("Couldn't write Info.plist", e))?;
        if !o.name.is_empty() {
            rename_everywhere(app, &o.name);
        }

        let executable = executable_of(app)?;
        if !o.drop_libraries.is_empty() {
            macho::drop_libraries(&executable, &o.drop_libraries)?;
        }
        match o.liquid_glass.as_str() {
            "on" => drop(macho::change_sdk(&executable, |sdk| sdk.max(SDK_26))?),
            "off" => drop(macho::change_sdk(&executable, |sdk| if sdk >= SDK_26 { SDK_18 } else { sdk })?),
            _ => {}
        }
        if !o.tweaks.is_empty() || o.replace_substrate {
            self.add_tweaks(app, &executable, &mut notes)?;
        }
        if macho::facts(&executable)?.encrypted {
            notes.push("This IPA is still encrypted by the App Store, so the app won't open. Use a decrypted one.".into());
        }
        Ok(notes)
    }

    fn change_info(&self, app: &Path, info: &mut plist::Dictionary) -> Result<(), String> {
        let o = &self.options;
        let text = |s: &str| plist::Value::String(s.to_string());
        for key in o.info_remove.iter().filter(|k| !is_fixed(k)) {
            info.remove(key);
        }
        for (key, value) in o.info_set.iter().filter(|(k, _)| !is_fixed(k)) {
            info.insert(key.clone(), value.clone());
        }
        if !o.name.is_empty() {
            info.insert("CFBundleDisplayName".into(), text(&o.name));
            info.insert("CFBundleName".into(), text(&o.name));
        }
        for (value, key) in [
            (&o.version, "CFBundleShortVersionString"),
            (&o.build, "CFBundleVersion"),
            (&o.minimum_os, "MinimumOSVersion"),
            (&o.appearance, "UIUserInterfaceStyle"),
        ] {
            if !value.is_empty() {
                info.insert(key.into(), text(value));
            }
        }
        for (on, key) in [
            (o.file_sharing, "UIFileSharingEnabled"),
            (o.file_sharing, "LSSupportsOpeningDocumentsInPlace"),
            (o.document_browser, "UISupportsDocumentBrowser"),
            (o.pro_motion, "CADisableMinimumFrameDurationOnPhone"),
            (o.game_mode, "GCSupportsGameMode"),
            (o.full_screen, "UIRequiresFullScreen"),
            (o.liquid_glass == "off", "UIDesignRequiresCompatibility"),
        ] {
            if on {
                info.insert(key.into(), plist::Value::Boolean(true));
            }
        }
        for (on, key) in [
            (o.liquid_glass == "on", "UIDesignRequiresCompatibility"),
            (o.remove_url_schemes, "CFBundleURLTypes"),
            (o.remove_device_limits, "UISupportedDevices"),
        ] {
            if on {
                info.remove(key);
            }
        }
        add_url_schemes(info, &o.add_url_schemes)?;
        if !o.bundle_id.is_empty() {
            if !is_bundle_id(&o.bundle_id) {
                return Err("The bundle ID can only have letters, numbers, dots and hyphens, like com.example.app.".into());
            }
            let old = info.get("CFBundleIdentifier").and_then(|v| v.as_string()).unwrap_or_default().to_string();
            info.insert("CFBundleIdentifier".into(), text(&o.bundle_id));
            if !old.is_empty() && old != o.bundle_id {
                for part in nested_apps(app) {
                    rename_bundle(&part, &old, &o.bundle_id)?;
                }
            }
        }
        Ok(())
    }

    /// The app made the sizes already. The icon in Assets.car would win over loose files,
    /// so its name goes.
    fn change_icon(&self, app: &Path, info: &mut plist::Dictionary) -> Result<(), String> {
        let Ok(files) = std::fs::read_dir(self.folder.join("icon")) else { return Ok(()) };
        let mut names = Vec::new();
        for file in files.filter_map(Result::ok) {
            let name = file.file_name().to_string_lossy().into_owned();
            if !name.ends_with(".png") {
                continue;
            }
            std::fs::copy(file.path(), app.join(&name)).map_err(|e| err("Couldn't add the icon", e))?;
            let base = name.trim_end_matches(".png").split(['@', '~']).next().unwrap_or_default().to_string();
            if !names.contains(&base) {
                names.push(base);
            }
        }
        if names.is_empty() {
            return Ok(());
        }
        names.sort();
        let files = plist::Value::Array(names.into_iter().map(plist::Value::String).collect());
        for key in ["CFBundleIcons", "CFBundleIcons~ipad"] {
            let mut icons = info.get(key).and_then(|v| v.as_dictionary()).cloned().unwrap_or_default();
            let mut primary = plist::Dictionary::new();
            primary.insert("CFBundleIconFiles".into(), files.clone());
            icons.insert("CFBundlePrimaryIcon".into(), plist::Value::Dictionary(primary));
            info.insert(key.into(), plist::Value::Dictionary(icons));
        }
        info.remove("CFBundleIconName");
        info.insert("CFBundleIconFiles".into(), files);
        Ok(())
    }

    fn add_tweaks(&self, app: &Path, executable: &Path, notes: &mut Vec<String>) -> Result<(), String> {
        let o = &self.options;
        let work = app.with_file_name("altload-tweaks");
        let _ = std::fs::remove_dir_all(&work);
        let done = self.place_tweaks(app, &work, notes);
        let _ = std::fs::remove_dir_all(&work);
        let mut placed = done?;

        // The hooking library: what the app has already, or ElleKit.
        let frameworks = app.join("Frameworks");
        let hook = frameworks.join(SUBSTRATE);
        let mut needs_hook = false;
        for item in &placed {
            needs_hook |= macho::facts(&item.binary)?.libraries.iter().any(|l| is_hooking(l));
        }
        if (o.replace_substrate || needs_hook) && (o.replace_substrate || !hook.exists()) {
            let _ = std::fs::remove_dir_all(frameworks.join("CydiaSubstrate.framework"));
            let unpacked = unpack_tweak(&self.ellekit, &work);
            let result = unpacked.and_then(|found| {
                let framework = found.iter().find(|f| has_extension(f, "framework")).ok_or("ElleKit is missing from AltLoad.")?;
                copy_all(framework, &frameworks.join("CydiaSubstrate.framework"))
            });
            let _ = std::fs::remove_dir_all(&work);
            result?;
            macho::keep_arm64(&hook)?;
        }

        // Tweaks are built for a jailbreak's folders. Point them at each other and at the
        // hooking library inside the app.
        let mut inside: HashMap<String, PathBuf> =
            placed.iter().map(|p| (key_of(&p.binary.to_string_lossy()), p.binary.clone())).collect();
        if hook.exists() {
            inside.insert(SUBSTRATE.into(), hook);
        }
        for item in &placed {
            let own = key_of(&item.binary.to_string_lossy());
            let folder = item.binary.parent().unwrap_or(app);
            macho::redirect_libraries(&item.binary, |library| {
                let key = if is_hooking(library) { SUBSTRATE.to_string() } else { key_of(library) };
                let target = inside.get(&key).filter(|_| key != own && !library.starts_with("/System/"))?;
                Some(format!("@loader_path/{}", relative(folder, target)))
            })?;
            for library in macho::facts(&item.binary)?.libraries {
                if is_missing(&library, app) {
                    notes.push(format!("{} needs {library}, which isn't in the app. Add it too, or the tweak may not load.", item.name));
                }
            }
        }

        placed.retain(|p| p.loads);
        for item in &placed {
            let place = relative(app, &item.binary);
            let (library, rpath) = match (o.use_rpath, o.in_root) {
                (false, _) => (format!("@executable_path/{place}"), None),
                (true, true) => (format!("@rpath/{place}"), Some("@executable_path")),
                (true, false) => (format!("@rpath/{}", place.trim_start_matches("Frameworks/")), Some("@executable_path/Frameworks")),
            };
            macho::add_library(executable, &library, !o.required, rpath)?;
            if o.into_extensions {
                for part in nested_apps(app).iter().filter(|p| has_extension(p, "appex")) {
                    let added = executable_of(part)
                        .and_then(|binary| macho::add_library(&binary, &format!("@executable_path/../../{place}"), true, None));
                    if let Err(e) = added {
                        notes.push(format!("{} wasn't added to an extension: {e}", item.name));
                    }
                }
            }
        }
        Ok(())
    }

    /// Copies every tweak's files into the app.
    fn place_tweaks(&self, app: &Path, work: &Path, notes: &mut Vec<String>) -> Result<Vec<Placed>, String> {
        let frameworks = app.join("Frameworks");
        let libraries = if self.options.in_root { app.to_path_buf() } else { frameworks.clone() };
        let mut placed: Vec<Placed> = Vec::new();
        for (i, name) in self.options.tweaks.iter().enumerate() {
            let source = self.folder.join("tweaks").join(name);
            if !source.exists() {
                return Err(format!("The tweak {name} is gone. Add it again, or take it off the list."));
            }
            let found = unpack_tweak(&source, &work.join(i.to_string())).map_err(|e| err(&format!("Couldn't open {name}"), e))?;
            // A framework is loaded by the libraries that need it, unless it came alone.
            let has_tweak = found.iter().any(|f| has_extension(f, "dylib"));
            if !has_tweak && !found.iter().any(|f| ["framework", "bundle", "appex"].iter().any(|e| has_extension(f, e))) {
                return Err(format!("There's nothing in {name} that AltLoad can add to an app."));
            }
            for file in found {
                let file_name = file.file_name().unwrap_or_default().to_string_lossy().into_owned();
                if has_extension(&file, "bundle") {
                    copy_all(&file, &app.join(&file_name))?;
                    continue;
                }
                if has_extension(&file, "appex") {
                    add_extension(app, &file, &file_name)?;
                    continue;
                }
                let is_framework = has_extension(&file, "framework");
                if is_framework && file_name == "CydiaSubstrate.framework" && !self.options.replace_substrate && frameworks.join(&file_name).exists() {
                    continue;
                }
                let target = if is_framework { frameworks.join(&file_name) } else { libraries.join(&file_name) };
                copy_all(&file, &target)?;
                let binary = if is_framework { executable_of(&target)? } else { target };
                check_library(&binary, &file_name)?;
                if placed.iter().any(|p| p.binary == binary) {
                    notes.push(format!("{file_name} is in more than one tweak; the last one is used."));
                    continue;
                }
                // Helper libraries in a .deb's usr/lib are only there for the tweak itself.
                let helper = file.components().any(|c| c.as_os_str() == "usr");
                let loads = if is_framework { !has_tweak && file_name != "CydiaSubstrate.framework" } else { !helper };
                placed.push(Placed { name: file_name, binary, loads });
            }
        }
        Ok(placed)
    }
}

/// An extension belongs to the app only when its bundle ID is under the app's.
fn add_extension(app: &Path, extension: &Path, name: &str) -> Result<(), String> {
    let id_of = |bundle: &Path| {
        plist::from_file::<_, plist::Dictionary>(bundle.join("Info.plist"))
            .ok()
            .and_then(|info| info.get("CFBundleIdentifier").and_then(|v| v.as_string()).map(str::to_string))
    };
    let (Some(app_id), Some(old)) = (id_of(app), id_of(extension)) else {
        return Err(format!("{name} isn't a whole extension."));
    };
    let target = app.join("PlugIns").join(name);
    copy_all(extension, &target)?;
    if !old.starts_with(&format!("{app_id}.")) {
        let last = old.rsplit('.').next().unwrap_or("extension");
        rename_bundle(&target, &old, &format!("{app_id}.{last}"))?;
    }
    Ok(())
}

struct Placed {
    name: String,
    binary: PathBuf,
    /// The app loads it itself.
    loads: bool,
}

/// Keys the app couldn't be found or opened without.
fn is_fixed(key: &str) -> bool {
    matches!(key, "CFBundleIdentifier" | "CFBundleExecutable" | "CFBundlePackageType")
}

/// Links such as myapp:// that open the app, next to the ones it has.
fn add_url_schemes(info: &mut plist::Dictionary, schemes: &[String]) -> Result<(), String> {
    if schemes.is_empty() {
        return Ok(());
    }
    let valid = |s: &str| {
        s.starts_with(|c: char| c.is_ascii_alphabetic()) && s.chars().all(|c| c.is_ascii_alphanumeric() || "+-.".contains(c))
    };
    if let Some(bad) = schemes.iter().find(|s| !valid(s)) {
        return Err(format!("{bad} can't be a URL scheme. It starts with a letter and has only letters, numbers, dots, plus signs and hyphens."));
    }
    let mut entry = plist::Dictionary::new();
    entry.insert("CFBundleTypeRole".into(), plist::Value::String("Editor".into()));
    entry.insert("CFBundleURLSchemes".into(), plist::Value::Array(schemes.iter().cloned().map(plist::Value::String).collect()));
    let mut types = info.remove("CFBundleURLTypes").and_then(|v| v.into_array()).unwrap_or_default();
    types.push(plist::Value::Dictionary(entry));
    info.insert("CFBundleURLTypes".into(), plist::Value::Array(types));
    Ok(())
}

fn is_bundle_id(id: &str) -> bool {
    id.split('.').count() > 1
        && id.split('.').all(|part| !part.is_empty() && part.chars().all(|c| c.is_ascii_alphanumeric() || c == '-'))
}

fn has_extension(path: &Path, extension: &str) -> bool {
    path.extension().is_some_and(|x| x.eq_ignore_ascii_case(extension))
}

fn is_hooking(library: &str) -> bool {
    library.rsplit('/').next().is_some_and(|name| HOOKING.contains(&name))
}

/// What tells a library apart wherever it is: "X.framework/X", or a dylib's file name.
fn key_of(path: &str) -> String {
    let parts: Vec<&str> = path.split('/').collect();
    match parts.iter().position(|p| p.ends_with(".framework")) {
        Some(at) => parts[at..].join("/"),
        None => parts.last().unwrap_or(&"").to_string(),
    }
}

/// `to` as seen from `folder`. Both are in the app.
fn relative(folder: &Path, to: &Path) -> String {
    let (from, to): (Vec<_>, Vec<_>) = (folder.components().collect(), to.components().collect());
    let same = from.iter().zip(&to).take_while(|(a, b)| a == b).count();
    let mut parts = vec!["..".to_string(); from.len() - same];
    parts.extend(to[same..].iter().map(|c| c.as_os_str().to_string_lossy().into_owned()));
    parts.join("/")
}

/// A library from a jailbreak's folders, or one the app should have and doesn't.
fn is_missing(library: &str, app: &Path) -> bool {
    if let Some(name) = library.strip_prefix("@rpath/") {
        return !name.starts_with("libswift") && !app.join("Frameworks").join(name).exists() && !app.join(name).exists();
    }
    ["/Library/", "/var/jb/", "/usr/local/"].iter().any(|p| library.starts_with(p))
        || ["librocketbootstrap", "libapplist", "libcolorpicker", "libcephei", "libactivator", "libmryipc", "libflex"]
            .iter()
            .any(|p| library.to_ascii_lowercase().contains(&format!("/{p}")))
}

fn check_library(binary: &Path, name: &str) -> Result<(), String> {
    macho::keep_arm64(binary)?;
    let facts = macho::facts(binary)?;
    if !facts.is_library {
        return Err(format!("{name} isn't a library an app can load."));
    }
    if facts.arm64e_only {
        return Err(format!("{name} is only made for arm64e, which installed apps can't load. Look for an arm64 version."));
    }
    if facts.platform.is_some_and(|p| p != 2) {
        return Err(format!("{name} isn't made for iPhone."));
    }
    Ok(())
}

pub(super) fn executable_of(bundle: &Path) -> Result<PathBuf, String> {
    let name = bundle.file_stem().unwrap_or_default().to_string_lossy().into_owned();
    let executable = plist::from_file::<_, plist::Dictionary>(bundle.join("Info.plist"))
        .ok()
        .and_then(|info| info.get("CFBundleExecutable").and_then(|v| v.as_string()).map(str::to_string))
        .unwrap_or_else(|| name.clone());
    let path = bundle.join(executable);
    path.is_file().then_some(path).ok_or_else(|| format!("{name} has no executable."))
}

fn folders_in(folder: &Path) -> Vec<PathBuf> {
    let mut found: Vec<PathBuf> =
        std::fs::read_dir(folder).into_iter().flatten().filter_map(Result::ok).map(|e| e.path()).filter(|p| p.is_dir()).collect();
    found.sort();
    found
}

/// Extensions, App Clips and watch apps inside the app, and the extensions inside those.
fn nested_apps(app: &Path) -> Vec<PathBuf> {
    let mut found = Vec::new();
    for folder in ["PlugIns", "Extensions", "Watch", "AppClips"] {
        for part in folders_in(&app.join(folder)) {
            if has_extension(&part, "appex") || has_extension(&part, "app") {
                found.extend(nested_apps(&part));
                found.push(part);
            }
        }
    }
    found
}

/// Moves a nested bundle's ID, and the IDs it knows its app by, to the new one.
fn rename_bundle(bundle: &Path, old: &str, new: &str) -> Result<(), String> {
    fn walk(value: &mut plist::Value, old: &str, new: &str) {
        const KEYS: [&str; 4] =
            ["CFBundleIdentifier", "WKCompanionAppBundleIdentifier", "WKAppBundleIdentifier", "NSExtensionFileProviderDocumentGroup"];
        if let plist::Value::Dictionary(d) = value {
            for (key, value) in d.iter_mut() {
                match value {
                    plist::Value::String(id) if KEYS.contains(&key.as_str()) => {
                        let group = id.strip_prefix("group.").is_some();
                        let bare = id.strip_prefix("group.").unwrap_or(id);
                        if let Some(rest) = bare.strip_prefix(old).filter(|r| r.is_empty() || r.starts_with('.')) {
                            *id = format!("{}{new}{rest}", if group { "group." } else { "" });
                        }
                    }
                    other => walk(other, old, new),
                }
            }
        }
    }
    let path = bundle.join("Info.plist");
    let mut info: plist::Value = plist::from_file(&path).map_err(|e| err("Couldn't read an extension's Info.plist", e))?;
    walk(&mut info, old, new);
    plist::to_file_binary(&path, &info).map_err(|e| err("Couldn't write an extension's Info.plist", e))
}

/// Translated names win over Info.plist, so they change too.
fn rename_everywhere(app: &Path, name: &str) {
    let set = |d: &mut plist::Dictionary| {
        for key in ["CFBundleDisplayName", "CFBundleName"] {
            if d.contains_key(key) {
                d.insert(key.into(), plist::Value::String(name.to_string()));
            }
        }
    };
    for folder in folders_in(app).iter().filter(|f| has_extension(f, "lproj")) {
        let path = folder.join("InfoPlist.strings");
        match plist::from_file::<_, plist::Dictionary>(&path) {
            Ok(mut strings) => {
                set(&mut strings);
                let _ = plist::to_file_binary(&path, &strings);
            }
            // The old text format. Without the file, Info.plist's name is used.
            Err(_) if path.exists() => drop(std::fs::remove_file(&path)),
            Err(_) => {}
        }
    }
    let path = app.join("InfoPlist.loctable");
    if let Ok(mut table) = plist::from_file::<_, plist::Dictionary>(&path) {
        table.iter_mut().filter_map(|(_, v)| v.as_dictionary_mut()).for_each(set);
        let _ = plist::to_file_binary(&path, &table);
    }
}

/// Deletes a file or folder in the app. Nothing outside it, and not what it needs to be an app.
fn remove_inside(app: &Path, path: &str) -> Result<(), String> {
    let relative = Path::new(path);
    if path.is_empty() || relative.components().any(|c| !matches!(c, std::path::Component::Normal(_))) {
        return Err(format!("{path} isn't a place in the app."));
    }
    let target = app.join(relative);
    if path == "Info.plist" || executable_of(app).is_ok_and(|e| e == target) {
        return Err(format!("The app can't work without {path}, so it can't be removed."));
    }
    let gone = match std::fs::symlink_metadata(&target) {
        Err(_) => Ok(()),
        Ok(m) if m.is_dir() => std::fs::remove_dir_all(&target),
        Ok(_) => std::fs::remove_file(&target),
    };
    gone.map_err(|e| err(&format!("Couldn't remove {path}"), e))
}

fn copy_all(from: &Path, to: &Path) -> Result<(), String> {
    fn go(from: &Path, to: &Path) -> std::io::Result<()> {
        if !from.is_dir() {
            if let Some(parent) = to.parent() {
                std::fs::create_dir_all(parent)?;
            }
            return std::fs::copy(from, to).map(drop);
        }
        std::fs::create_dir_all(to)?;
        for entry in std::fs::read_dir(from)? {
            let entry = entry?;
            if !entry.file_type()?.is_symlink() && entry.file_name() != ".DS_Store" {
                go(&entry.path(), &to.join(entry.file_name()))?;
            }
        }
        Ok(())
    }
    if to.is_dir() {
        std::fs::remove_dir_all(to).map_err(|e| err("Couldn't replace a file", e))?;
    }
    go(from, to).map_err(|e| err("Couldn't copy a tweak's files", e))
}

// MARK: - Packages

/// What AltLoad can add from a tweak: its libraries, frameworks and resource bundles.
/// `work` is where a .deb or .zip is unpacked.
fn unpack_tweak(file: &Path, work: &Path) -> Result<Vec<PathBuf>, String> {
    if has_extension(file, "dylib") {
        return Ok(vec![file.to_path_buf()]);
    }
    std::fs::create_dir_all(work).map_err(|e| err("Couldn't make a folder for it", e))?;
    if has_extension(file, "deb") {
        let data = std::fs::read(file).map_err(|e| e.to_string())?;
        unpack_deb(&data, work)?;
    } else {
        let zip = std::fs::File::open(file).map_err(|e| e.to_string())?;
        zip::ZipArchive::new(zip).and_then(|mut z| z.extract(work)).map_err(|e| err("It isn't a .dylib, .deb or .zip", e))?;
    }
    let mut found = Vec::new();
    collect(work, &mut found)?;
    Ok(found)
}

fn collect(folder: &Path, found: &mut Vec<PathBuf>) -> Result<(), String> {
    let mut entries: Vec<_> = std::fs::read_dir(folder).map_err(|e| e.to_string())?.filter_map(Result::ok).collect();
    entries.sort_by_key(std::fs::DirEntry::file_name);
    for entry in entries {
        let (path, name) = (entry.path(), entry.file_name().to_string_lossy().into_owned());
        let Ok(kind) = entry.file_type() else { continue };
        // Preference panes belong to the Settings app, which can't show them.
        if kind.is_symlink() || name.starts_with("._") || ["__MACOSX", "PreferenceBundles", "PreferenceLoader"].contains(&name.as_str()) {
            continue;
        }
        if kind.is_dir() {
            // Not the extensions of an app that came along with a tweak.
            let extension = has_extension(&path, "appex") && !path.components().any(|c| has_extension(Path::new(&c), "app"));
            match extension || ["framework", "bundle"].iter().any(|e| has_extension(&path, e)) {
                true => found.push(path),
                false => collect(&path, found)?,
            }
        } else if has_extension(&path, "dylib") {
            found.push(path);
        } else if has_extension(&path, "deb") {
            found.extend(unpack_tweak(&path, &path.with_extension("unpacked"))?);
        }
    }
    Ok(())
}

/// A .deb is an ar archive with the files in data.tar, compressed one way or another.
fn unpack_deb(data: &[u8], to: &Path) -> Result<(), String> {
    const DAMAGED: &str = "The .deb is damaged.";
    let mut at = 8;
    if !data.starts_with(b"!<arch>\n") {
        return Err("It isn't a .deb file.".into());
    }
    while let Some(header) = data.get(at..at + 60) {
        let field = |from: usize, to: usize| String::from_utf8_lossy(&header[from..to]).trim().to_string();
        let name = field(0, 16).trim_end_matches('/').to_string();
        let size: usize = field(48, 58).parse().map_err(|_| DAMAGED)?;
        let end = (at + 60).checked_add(size).ok_or(DAMAGED)?;
        let body = data.get(at + 60..end).ok_or(DAMAGED)?;
        if name.starts_with("data.tar") {
            let tar = expand(body, &name)?;
            let mut archive = tar::Archive::new(&tar[..]);
            archive.set_preserve_permissions(false);
            archive.set_preserve_mtime(false);
            // unpack keeps every file inside `to`.
            return archive.unpack(to).map_err(|e| err("Couldn't unpack the .deb", e));
        }
        at = end + size % 2;
    }
    Err(DAMAGED.into())
}

fn expand(body: &[u8], name: &str) -> Result<Vec<u8>, String> {
    let mut out = Vec::new();
    let fail = |e: &dyn std::fmt::Display| err("Couldn't unpack the .deb", e);
    match name.rsplit('.').next() {
        Some("gz") => drop(flate2::read::MultiGzDecoder::new(body).read_to_end(&mut out).map_err(|e| fail(&e))?),
        Some("xz") => lzma_rs::xz_decompress(&mut &body[..], &mut out).map_err(|e| fail(&format!("{e:?}")))?,
        Some("lzma") => lzma_rs::lzma_decompress(&mut &body[..], &mut out).map_err(|e| fail(&format!("{e:?}")))?,
        Some("bz2") => drop(bzip2_rs::DecoderReader::new(body).read_to_end(&mut out).map_err(|e| fail(&e))?),
        Some("zst") => drop(
            ruzstd::decoding::StreamingDecoder::new(body).map_err(|e| fail(&e))?.read_to_end(&mut out).map_err(|e| fail(&e))?,
        ),
        Some("tar") => out.extend(body),
        _ => return Err(format!("AltLoad can't open {name}.")),
    }
    Ok(out)
}

// MARK: - Looking inside an IPA

/// Reads what the Customize screen shows, without unpacking the IPA: Info.plist and the
/// icons are written to `out`, the rest comes back as JSON.
fn inspect(ipa: &Path, out: &Path) -> Result<serde_json::Value, String> {
    let file = std::fs::File::open(ipa).map_err(|e| err("Couldn't open the IPA", e))?;
    let mut zip = zip::ZipArchive::new(file).map_err(|e| err("Not a valid IPA", e))?;
    let names: Vec<String> = zip.file_names().map(str::to_string).collect();
    let root = names
        .iter()
        .filter_map(|n| n.strip_prefix("Payload/")?.split_once(".app/").map(|(app, _)| format!("Payload/{app}.app/")))
        .next()
        .ok_or("IPA has no .app bundle")?;
    let mut read = |name: &str| -> Option<Vec<u8>> {
        let mut data = Vec::new();
        zip.by_name(&format!("{root}{name}")).ok()?.read_to_end(&mut data).ok()?;
        Some(data)
    };
    let info_data = read("Info.plist").ok_or("The app has no Info.plist.")?;
    let info: plist::Dictionary = plist::from_bytes(&info_data).map_err(|e| err("Couldn't read Info.plist", e))?;
    std::fs::create_dir_all(out).map_err(|e| err("temp dir", e))?;
    std::fs::write(out.join("Info.plist"), &info_data).map_err(|e| err("Couldn't save Info.plist", e))?;

    let inside: Vec<&str> = names.iter().filter_map(|n| n.strip_prefix(&root)).filter(|n| !n.is_empty()).collect();
    let mut icons = Vec::new();
    for (title, base) in icon_files(&info) {
        // The largest one: @3x sorts after @2x.
        let Some(file) = inside.iter().filter(|n| !n.contains('/') && n.starts_with(&base) && n.ends_with(".png")).max() else { continue };
        if let Some(data) = read(file) {
            let saved = format!("icon-{}.png", icons.len());
            if std::fs::write(out.join(&saved), data).is_ok() {
                icons.push(serde_json::json!({ "title": title, "file": saved }));
            }
        }
    }

    // Everything that could be taken out: the top level, and each framework and extension.
    let mut files: Vec<String> = Vec::new();
    for name in &inside {
        let parts: Vec<&str> = name.trim_end_matches('/').split('/').collect();
        let depth = if ["Frameworks", "PlugIns", "Extensions", "Watch", "AppClips"].contains(&parts[0]) { 2 } else { 1 };
        files.push(parts[..depth.min(parts.len())].join("/"));
    }
    files.sort();
    files.dedup();

    let executable = info.get("CFBundleExecutable").and_then(|v| v.as_string()).unwrap_or_default();
    let facts = zip.by_name(&format!("{root}{executable}")).ok().and_then(macho::facts_from).unwrap_or_default();
    Ok(serde_json::json!({ "icons": icons, "files": files, "libraries": facts.libraries, "encrypted": facts.encrypted }))
}

/// (name, file name start) of the app's icon and its alternates.
fn icon_files(info: &plist::Dictionary) -> Vec<(String, String)> {
    let last = |d: &plist::Dictionary| {
        d.get("CFBundleIconFiles").and_then(|v| v.as_array()).and_then(|a| a.last()).and_then(|v| v.as_string()).map(str::to_string)
    };
    let mut found = Vec::new();
    if let Some(icons) = info.get("CFBundleIcons").and_then(|v| v.as_dictionary()) {
        if let Some(file) = icons.get("CFBundlePrimaryIcon").and_then(|v| v.as_dictionary()).and_then(last) {
            found.push((String::new(), file));
        }
        for (name, icon) in icons.get("CFBundleAlternateIcons").and_then(|v| v.as_dictionary()).into_iter().flatten() {
            if let Some(file) = icon.as_dictionary().and_then(last) {
                found.push((name.clone(), file));
            }
        }
    }
    if found.is_empty() {
        found.extend(last(info).map(|file| (String::new(), file)));
    }
    found
}

// MARK: - Saving the changed IPA

fn export(ipa: &str, custom: &Customization, to: &Path) -> Result<Vec<String>, String> {
    let (work, app) = unpack_ipa(ipa)?;
    let result = custom.apply(&app).and_then(|notes| pack(&work, to).map(|()| notes));
    let _ = std::fs::remove_dir_all(&work);
    if result.is_err() {
        let _ = std::fs::remove_file(to);
    }
    result
}

fn pack(work: &Path, to: &Path) -> Result<(), String> {
    use std::os::unix::fs::PermissionsExt;
    fn add(zip: &mut zip::ZipWriter<std::fs::File>, base: &Path, folder: &Path) -> Result<(), String> {
        let fail = |e: &dyn std::fmt::Display| err("Couldn't save the IPA", e);
        for entry in std::fs::read_dir(folder).map_err(|e| fail(&e))?.filter_map(Result::ok) {
            let path = entry.path();
            let name = path.strip_prefix(base).unwrap_or(&path).to_string_lossy().into_owned();
            let meta = std::fs::symlink_metadata(&path).map_err(|e| fail(&e))?;
            let options = zip::write::SimpleFileOptions::default()
                .compression_method(zip::CompressionMethod::Deflated)
                .large_file(meta.len() > u64::from(u32::MAX) / 2)
                .unix_permissions(meta.permissions().mode() & 0o777);
            if meta.is_symlink() {
                let target = std::fs::read_link(&path).map_err(|e| fail(&e))?;
                zip.add_symlink(name, target.to_string_lossy(), options).map_err(|e| fail(&e))?;
            } else if meta.is_dir() {
                zip.add_directory(name, options).map_err(|e| fail(&e))?;
                add(zip, base, &path)?;
            } else {
                zip.start_file(name, options).map_err(|e| fail(&e))?;
                let mut file = std::fs::File::open(&path).map_err(|e| fail(&e))?;
                std::io::copy(&mut file, zip).map_err(|e| fail(&e))?;
            }
        }
        Ok(())
    }
    let file = std::fs::File::create(to).map_err(|e| err("Couldn't save the IPA", e))?;
    let mut zip = zip::ZipWriter::new(file);
    add(&mut zip, work, work)?;
    zip.finish().and_then(|mut f| f.flush().map_err(Into::into)).map_err(|e| err("Couldn't save the IPA", e))
}

// MARK: - FFI

/// Customizes the app the next install on this session signs. `folder` holds options.plist
/// and its files, `ellekit` is the path of ElleKit's .deb. NULL or "" for the app as it is.
#[no_mangle]
pub unsafe extern "C" fn altload_install_session_customize(
    session: *mut AltLoadInstallSession,
    folder: *const c_char,
    ellekit: *const c_char,
) {
    if session.is_null() {
        return;
    }
    let folder = opt(folder, "");
    *(*session).customize.lock().unwrap() =
        (!folder.is_empty()).then(|| (PathBuf::from(folder), PathBuf::from(opt(ellekit, ""))));
}

unsafe fn answer(result: Result<serde_json::Value, String>) -> *mut c_char {
    cstr(result.unwrap_or_else(|e| serde_json::json!({ "error": e })).to_string())
}

/// What's in an IPA, as JSON: {"icons":[{title,file}],"files":[…],"libraries":[…],
/// "encrypted":false} or {"error":…}. Info.plist and the icons are saved in `out_folder`.
/// Blocking. Free with `altload_string_free`.
#[no_mangle]
pub unsafe extern "C" fn altload_ipa_inspect(ipa: *const c_char, out_folder: *const c_char) -> *mut c_char {
    answer(inspect(Path::new(&opt(ipa, "")), Path::new(&opt(out_folder, ""))))
}

/// Saves the customized app as an unsigned IPA. {"notes":[…]} or {"error":…}. Blocking.
/// Free with `altload_string_free`.
#[no_mangle]
pub unsafe extern "C" fn altload_ipa_customize(
    ipa: *const c_char,
    folder: *const c_char,
    ellekit: *const c_char,
    out: *const c_char,
) -> *mut c_char {
    let result = Customization::load(Path::new(&opt(folder, "")), Path::new(&opt(ellekit, "")))
        .and_then(|custom| export(&opt(ipa, ""), &custom, Path::new(&opt(out, ""))));
    answer(result.map(|notes| serde_json::json!({ "notes": notes })))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bundle_ids_are_checked() {
        for good in ["com.example.app", "a.b", "com.my-app.X1"] {
            assert!(is_bundle_id(good), "{good}");
        }
        for bad in ["", "app", "com..app", "com.ex ample", ".com.app", "com.ünal.app", "com/app.x"] {
            assert!(!is_bundle_id(bad), "{bad}");
        }
    }

    #[test]
    fn url_schemes_join_the_apps_own() {
        let mut info = plist::Dictionary::new();
        info.insert("CFBundleURLTypes".into(), plist::Value::Array(vec![plist::Value::Dictionary(plist::Dictionary::new())]));
        add_url_schemes(&mut info, &["my-app2".into()]).unwrap();
        let types = info.get("CFBundleURLTypes").unwrap().as_array().unwrap();
        assert_eq!(types.len(), 2);
        assert_eq!(types[1].as_dictionary().unwrap().get("CFBundleURLSchemes").unwrap().as_array().unwrap()[0].as_string(), Some("my-app2"));
        for bad in ["", "2app", "my app", "a://"] {
            assert!(add_url_schemes(&mut info, &[bad.into()]).is_err(), "{bad}");
        }
    }

    #[test]
    fn an_added_extension_gets_an_id_under_the_app() {
        let root = std::env::temp_dir().join(format!("altload-appex-{}", uuid::Uuid::new_v4()));
        let (app, extension) = (root.join("A.app"), root.join("W.appex"));
        let info = |id: &str| plist::Dictionary::from_iter([("CFBundleIdentifier".to_string(), plist::Value::String(id.into()))]);
        for (folder, id) in [(&app, "com.a"), (&extension, "org.other.widget")] {
            std::fs::create_dir_all(folder).unwrap();
            plist::to_file_binary(folder.join("Info.plist"), &info(id)).unwrap();
        }
        add_extension(&app, &extension, "W.appex").unwrap();
        let added: plist::Dictionary = plist::from_file(app.join("PlugIns/W.appex/Info.plist")).unwrap();
        assert_eq!(added.get("CFBundleIdentifier").unwrap().as_string(), Some("com.a.widget"));
        std::fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn paths_stay_in_the_app() {
        let app = Path::new("/nowhere/A.app");
        for bad in ["", "../x", "/etc", "Frameworks/../../x", "Info.plist"] {
            assert!(remove_inside(app, bad).is_err(), "{bad}");
        }
        assert!(remove_inside(app, "Frameworks/X.framework").is_ok());
        assert_eq!(relative(Path::new("/A.app/Frameworks/B.framework"), Path::new("/A.app/Frameworks/C.dylib")), "../C.dylib");
        assert_eq!(relative(Path::new("/A.app"), Path::new("/A.app/Frameworks/C.dylib")), "Frameworks/C.dylib");
        assert_eq!(key_of("/Library/Frameworks/X.framework/X"), "X.framework/X");
        assert_eq!(key_of("/usr/lib/libx.dylib"), "libx.dylib");
    }

    #[test]
    fn damaged_packages_are_refused() {
        let to = std::env::temp_dir().join("altload-deb-test");
        for bad in [&b""[..], b"!<arch>\n", b"!<arch>\ndata.tar.gz", b"PK\x03\x04"] {
            assert!(unpack_deb(bad, &to).is_err());
        }
        assert!(expand(b"nonsense", "data.tar.xz").is_err());
        assert!(expand(b"nonsense", "data.tar.zst").is_err());
        assert!(expand(b"nonsense", "data.tar.rar").is_err());
    }

    /// Looks into and customizes a real IPA, for trying out:
    /// ALTLOAD_IPA, ALTLOAD_CUSTOM (a folder), ALTLOAD_ELLEKIT, ALTLOAD_OUT.
    #[test]
    #[ignore]
    fn customize_a_real_ipa() {
        let var = |name: &str| std::env::var(name).expect(name);
        let out = PathBuf::from(var("ALTLOAD_OUT"));
        println!("{:#}", inspect(Path::new(&var("ALTLOAD_IPA")), &out.with_extension("inspect")).unwrap());
        let custom = Customization::load(Path::new(&var("ALTLOAD_CUSTOM")), Path::new(&var("ALTLOAD_ELLEKIT"))).unwrap();
        println!("{:#?}", export(&var("ALTLOAD_IPA"), &custom, &out).unwrap());
    }
}
