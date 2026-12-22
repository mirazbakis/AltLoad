// Looking inside an IPA without installing it: its files, what it says about itself, and
// what its signature asks for.

use super::*;
use std::io::Read;

/// Files that are shown as text or read as a property list stay well below this.
const BIGGEST_FILE: u64 = 64 << 20;

fn open(ipa: &str) -> Result<zip::ZipArchive<std::fs::File>, String> {
    let file = std::fs::File::open(ipa).map_err(|e| err("Couldn't open the IPA", e))?;
    zip::ZipArchive::new(file).map_err(|e| err("Not a valid IPA", e))
}

fn root_of(names: &[String]) -> Result<String, String> {
    names
        .iter()
        .find_map(|n| n.strip_prefix("Payload/")?.split_once(".app/").map(|(app, _)| format!("Payload/{app}.app/")))
        .ok_or_else(|| "IPA has no .app bundle".into())
}

/// {"root","files":[{"path","size"}],"bundleId","version","build","minimum","privacy":{},"entitlements":{},"libraries":[],"extensions":n}
fn describe(ipa: &str) -> Result<serde_json::Value, String> {
    let mut zip = open(ipa)?;
    let names: Vec<String> = zip.file_names().map(str::to_string).collect();
    let root = root_of(&names)?;
    let mut files = Vec::new();
    for i in 0..zip.len() {
        let Ok(entry) = zip.by_index_raw(i) else { continue };
        if let Some(path) = entry.name().strip_prefix(&root).filter(|p| !p.is_empty() && !p.ends_with('/')) {
            files.push(serde_json::json!({ "path": path, "size": entry.size() }));
        }
    }
    let info: plist::Dictionary = plist::from_bytes(&read(&mut zip, &format!("{root}Info.plist"))?).map_err(|e| err("Couldn't read Info.plist", e))?;
    let text = |key: &str| info.get(key).and_then(|v| v.as_string()).unwrap_or_default().to_string();
    let privacy: serde_json::Map<String, serde_json::Value> = info
        .iter()
        .filter(|(key, _)| key.ends_with("UsageDescription"))
        .filter_map(|(key, value)| Some((key.clone(), value.as_string()?.into())))
        .collect();

    // The signature is at the end of the program, so it's unpacked once. An IPA made without
    // one has none, which isn't an error.
    let mut entitlements = plist::Dictionary::new();
    let mut libraries = Vec::new();
    let program = format!("{root}{}", text("CFBundleExecutable"));
    if let Ok(mut entry) = zip.by_name(&program) {
        let copy = std::env::temp_dir().join(format!("altload-program-{}", uuid::Uuid::new_v4().simple()));
        let saved = std::fs::File::create(&copy).and_then(|mut out| std::io::copy(&mut entry, &mut out));
        if saved.is_ok() {
            entitlements = macho::entitlements(&copy).unwrap_or_default();
            if let Some(facts) = std::fs::File::open(&copy).ok().and_then(macho::facts_from) {
                libraries = facts.libraries;
            }
        }
        let _ = std::fs::remove_file(&copy);
    }
    let extensions = names.iter().filter(|n| n.starts_with(&root) && n.ends_with(".appex/Info.plist")).count();
    Ok(serde_json::json!({
        "root": root, "files": files, "bundleId": text("CFBundleIdentifier"), "version": text("CFBundleShortVersionString"),
        "build": text("CFBundleVersion"), "minimum": text("MinimumOSVersion"), "privacy": privacy,
        "entitlements": plist_to_json(&plist::Value::Dictionary(entitlements)), "libraries": libraries, "extensions": extensions,
    }))
}

fn read(zip: &mut zip::ZipArchive<std::fs::File>, name: &str) -> Result<Vec<u8>, String> {
    let entry = zip.by_name(name).map_err(|e| err("That file isn't in the IPA", e))?;
    if entry.size() > BIGGEST_FILE {
        return Err("That file is too big to open here.".into());
    }
    let mut data = Vec::new();
    // Not what the archive claims, what's really there.
    entry.take(BIGGEST_FILE).read_to_end(&mut data).map_err(|e| err("Couldn't read the file", e))?;
    Ok(data)
}

unsafe fn answer(result: Result<serde_json::Value, String>) -> *mut c_char {
    cstr(result.unwrap_or_else(|e| serde_json::json!({ "error": e })).to_string())
}

/// What's in an IPA, as JSON (see `describe`) or {"error":…}. Blocking. Free with
/// `altload_string_free`.
#[no_mangle]
pub unsafe extern "C" fn altload_ipa_describe(ipa: *const c_char) -> *mut c_char {
    answer(describe(&opt(ipa, "")))
}

/// Saves one of an IPA's files (its path inside the .app) to `to`. NULL when it worked,
/// else why not. Blocking. Free with `altload_string_free`.
#[no_mangle]
pub unsafe extern "C" fn altload_ipa_extract(ipa: *const c_char, path: *const c_char, to: *const c_char) -> *mut c_char {
    let (ipa, path, to) = (opt(ipa, ""), opt(path, ""), opt(to, ""));
    let result = open(&ipa).and_then(|mut zip| {
        let names: Vec<String> = zip.file_names().map(str::to_string).collect();
        let data = read(&mut zip, &format!("{}{path}", root_of(&names)?))?;
        std::fs::write(to, data).map_err(|e| err("Couldn't save the file", e))
    });
    match result {
        Ok(()) => ptr::null_mut(),
        Err(e) => cstr(e),
    }
}

/// SHA-256 of a file in lower-case hex, or NULL when it can't be read. Blocking. Free with
/// `altload_string_free`.
#[no_mangle]
pub unsafe extern "C" fn altload_sha256(path: *const c_char) -> *mut c_char {
    use sha2::Digest;
    let Ok(mut file) = std::fs::File::open(opt(path, "")) else { return ptr::null_mut() };
    let mut hash = sha2::Sha256::new();
    let mut buffer = vec![0; 1 << 20];
    loop {
        match file.read(&mut buffer) {
            Ok(0) => break,
            Ok(n) => hash.update(&buffer[..n]),
            Err(_) => return ptr::null_mut(),
        }
    }
    cstr(crate::hex(&hash.finalize()))
}

/// Packs a folder into a .zip, or NULL when it worked. Blocking. Free with
/// `altload_string_free`.
#[no_mangle]
pub unsafe extern "C" fn altload_zip(folder: *const c_char, zip: *const c_char) -> *mut c_char {
    match zip_folder(Path::new(&opt(folder, "")), Path::new(&opt(zip, ""))) {
        Ok(()) => ptr::null_mut(),
        Err(e) => cstr(e),
    }
}

fn zip_folder(folder: &Path, to: &Path) -> Result<(), String> {
    use zip::write::SimpleFileOptions;
    let failed = |e: String| format!("Couldn't make the .zip: {e}");
    let out = std::fs::File::create(to).map_err(|e| failed(e.to_string()))?;
    let mut zip = zip::ZipWriter::new(std::io::BufWriter::new(out));
    let mut waiting = vec![folder.to_path_buf()];
    while let Some(dir) = waiting.pop() {
        for entry in std::fs::read_dir(&dir).map_err(|e| failed(e.to_string()))?.filter_map(Result::ok) {
            let path = entry.path();
            let Ok(kind) = entry.file_type() else { continue };
            if kind.is_dir() {
                waiting.push(path);
            } else if kind.is_file() {
                let name = path.strip_prefix(folder).unwrap_or(&path).to_string_lossy().into_owned();
                let size = entry.metadata().map(|m| m.len()).unwrap_or(0);
                let options = SimpleFileOptions::default().large_file(size >= u64::from(u32::MAX));
                zip.start_file(name, options).map_err(|e| failed(e.to_string()))?;
                let mut file = std::fs::File::open(&path).map_err(|e| failed(e.to_string()))?;
                std::io::copy(&mut file, &mut zip).map_err(|e| failed(e.to_string()))?;
            }
        }
    }
    zip.finish().map(|_| ()).map_err(|e| failed(e.to_string()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_ipa_is_described_and_its_files_come_out() {
        let base = std::env::temp_dir().join(format!("altload-explore-{}", std::process::id()));
        let app = base.join("in/Payload/A.app");
        std::fs::create_dir_all(app.join("PlugIns/W.appex")).unwrap();
        let mut info = plist::Dictionary::new();
        for (key, value) in [
            ("CFBundleIdentifier", "com.x"), ("CFBundleShortVersionString", "1.2"), ("CFBundleExecutable", "A"),
            ("NSCameraUsageDescription", "For photos"),
        ] {
            info.insert(key.into(), plist::Value::String(value.into()));
        }
        plist::to_file_binary(app.join("Info.plist"), &info).unwrap();
        plist::to_file_binary(app.join("PlugIns/W.appex/Info.plist"), &info).unwrap();
        std::fs::write(app.join("A"), "not a program").unwrap();
        std::fs::write(app.join("note.txt"), "hello").unwrap();
        let ipa = base.join("a.ipa").to_string_lossy().into_owned();
        zip_folder(&base.join("in"), Path::new(&ipa)).unwrap();

        let found = describe(&ipa).unwrap();
        assert_eq!((&found["bundleId"], &found["version"], &found["extensions"]), (&"com.x".into(), &"1.2".into(), &1.into()));
        assert_eq!(found["privacy"]["NSCameraUsageDescription"], "For photos");
        assert_eq!(found["files"].as_array().unwrap().len(), 4);
        assert_eq!(read(&mut open(&ipa).unwrap(), "Payload/A.app/note.txt").unwrap(), b"hello");
        assert!(read(&mut open(&ipa).unwrap(), "Payload/A.app/none").is_err());
        assert!(describe("/nowhere").is_err());
        std::fs::remove_dir_all(base).unwrap();
    }
}
