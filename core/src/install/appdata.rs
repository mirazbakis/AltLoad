// Taking an app off the device without losing its data.
//
// iOS counts every installed app signed by a free Apple ID towards the three-app
// limit, whether or not it still opens. So an inactive app has to be uninstalled to
// free its place. Its Documents and Library are copied to AltLoad first, through the
// same file access that places pairing files, and go back in after the next install.
//
// The order matters more than anything else here: nothing is removed until every file
// is on disk with the size the device gave, and the app's folder looks the same as
// when the copy started. The copy is only deleted once it is all back.

use std::path::{Path, PathBuf};

use idevice::afc::opcode::{AfcFopenMode, LinkType};
use idevice::afc::AfcClient;
use idevice::house_arrest::HouseArrestClient;
use idevice::installation_proxy::InstallationProxyClient;
use idevice::rsd::RsdHandshake;
use idevice::tcp::handle::AdapterHandle;
use idevice::RsdService;
use serde::{Deserialize, Serialize};
use tokio::io::{AsyncReadExt, AsyncWriteExt};

use super::{err, Callbacks};

const TOP: [&str; 2] = ["Documents", "Library"];
/// Things iOS and the app make again by themselves, and a sign-in the app never
/// picked up (signin.rs), as that holds a password.
const SKIPPED: [&str; 3] = ["Library/Caches", "Library/SplashBoard", "Library/altload-signin.json"];
const CHUNK: usize = 1024 * 1024;

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
#[serde(rename_all = "lowercase")]
enum Kind {
    Folder,
    File,
    /// Where it points.
    Link(String),
}

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
struct Entry {
    path: String,
    kind: Kind,
    size: u64,
    /// Nanoseconds since 1970.
    modified: i64,
}

#[derive(Serialize, Deserialize)]
struct Manifest {
    #[serde(rename = "bundleId")]
    bundle_id: String,
    entries: Vec<Entry>,
}

/// The files of one app. The device in real life, a folder in the tests.
#[allow(async_fn_in_trait)]
trait AppFiles {
    async fn names(&mut self, folder: &str) -> Result<Vec<String>, String>;
    /// None when there's nothing at `path`.
    async fn look(&mut self, path: &str) -> Result<Option<Entry>, String>;
    async fn copy_out(&mut self, entry: &Entry, to: &Path, done: &mut dyn FnMut(u64)) -> Result<(), String>;
    async fn copy_in(&mut self, entry: &Entry, from: &Path, done: &mut dyn FnMut(u64)) -> Result<(), String>;
    async fn make_folder(&mut self, path: &str) -> Result<(), String>;
    async fn make_link(&mut self, path: &str, target: &str) -> Result<(), String>;
}

impl AppFiles for AfcClient {
    async fn names(&mut self, folder: &str) -> Result<Vec<String>, String> {
        self.list_dir(format!("/{folder}")).await.map_err(|e| err(&format!("Couldn't read {folder}"), e))
    }

    async fn look(&mut self, path: &str) -> Result<Option<Entry>, String> {
        use idevice::afc::errors::AfcError;
        use idevice::IdeviceError;
        let info = match self.get_file_info(format!("/{path}")).await {
            Ok(info) => info,
            Err(IdeviceError::Afc(AfcError::ObjectNotFound)) => return Ok(None),
            Err(e) => return Err(err(&format!("Couldn't read {path}"), e)),
        };
        let kind = match info.st_ifmt.as_str() {
            "S_IFDIR" => Kind::Folder,
            "S_IFREG" => Kind::File,
            "S_IFLNK" => Kind::Link(info.st_link_target.unwrap_or_default()),
            // Sockets and the like can't be copied, and the app makes them again.
            _ => return Ok(None),
        };
        let size = if kind == Kind::File { info.size as u64 } else { 0 };
        let modified = info.modified.and_utc().timestamp_nanos_opt().unwrap_or(0);
        Ok(Some(Entry { path: path.to_string(), kind, size, modified }))
    }

    async fn copy_out(&mut self, entry: &Entry, to: &Path, done: &mut dyn FnMut(u64)) -> Result<(), String> {
        let path = &entry.path;
        let unread = |e| err(&format!("Couldn't read {path}"), e);
        let mut out = tokio::fs::File::create(to).await.map_err(|e| err("Couldn't save the app's data", e))?;
        let mut file = self.open(format!("/{path}"), AfcFopenMode::RdOnly).await.map_err(unread)?;
        let mut left = entry.size;
        while left > 0 {
            let data = file.read_n(left.min(CHUNK as u64) as usize).await.map_err(unread)?;
            if data.is_empty() || data.len() as u64 > left {
                return Err(format!("{path} changed while it was being copied."));
            }
            out.write_all(&data).await.map_err(|e| err("Couldn't save the app's data", e))?;
            left -= data.len() as u64;
            done(data.len() as u64);
        }
        file.close().await.map_err(unread)?;
        out.sync_all().await.map_err(|e| err("Couldn't save the app's data", e))
    }

    async fn copy_in(&mut self, entry: &Entry, from: &Path, done: &mut dyn FnMut(u64)) -> Result<(), String> {
        let path = &entry.path;
        let unwritten = |e| err(&format!("Couldn't put {path} back"), e);
        let mut source = tokio::fs::File::open(from).await.map_err(|e| err("Couldn't read the saved data", e))?;
        let mut file = self.open(format!("/{path}"), AfcFopenMode::WrOnly).await.map_err(unwritten)?;
        let mut buffer = vec![0; CHUNK];
        loop {
            let n = source.read(&mut buffer).await.map_err(|e| err("Couldn't read the saved data", e))?;
            if n == 0 {
                break;
            }
            file.write_entire(&buffer[..n]).await.map_err(unwritten)?;
            done(n as u64);
        }
        file.close().await.map_err(unwritten)?;
        // Only so lists sorted by date look as they did.
        let _ = self.set_file_time(format!("/{path}"), entry.modified.max(0) as u64).await;
        Ok(())
    }

    async fn make_folder(&mut self, path: &str) -> Result<(), String> {
        self.mk_dir(format!("/{path}")).await.map_err(|e| err(&format!("Couldn't make {path}"), e))
    }

    async fn make_link(&mut self, path: &str, target: &str) -> Result<(), String> {
        self.link(target, format!("/{path}"), LinkType::Symlink)
            .await
            .map_err(|e| err(&format!("Couldn't make {path}"), e))
    }
}

/// Everything worth keeping, folders before what's in them.
async fn walk(files: &mut impl AppFiles) -> Result<Vec<Entry>, String> {
    let mut found = Vec::new();
    let mut waiting: Vec<String> = TOP.iter().rev().map(|t| t.to_string()).collect();
    while let Some(path) = waiting.pop() {
        if SKIPPED.contains(&path.as_str()) {
            continue;
        }
        let Some(entry) = files.look(&path).await? else { continue };
        if entry.kind == Kind::Folder {
            let mut names = files.names(&path).await?;
            names.retain(|n| n != "." && n != ".." && !n.contains('/'));
            names.sort_unstable_by(|a, b| b.cmp(a));
            waiting.extend(names.into_iter().map(|n| format!("{path}/{n}")));
        }
        found.push(entry);
    }
    Ok(found)
}

/// The files that differ, whatever folders' own dates say.
fn changed(before: &[Entry], after: &[Entry]) -> bool {
    let files = |list: &[Entry]| -> Vec<Entry> {
        list.iter()
            .cloned()
            .map(|e| if e.kind == Kind::Folder { Entry { modified: 0, ..e } } else { e })
            .collect()
    };
    files(before) != files(after)
}

fn beside(dir: &Path, suffix: &str) -> PathBuf {
    let mut name = dir.file_name().unwrap_or_default().to_os_string();
    name.push(suffix);
    dir.with_file_name(name)
}

fn clear(dir: &Path) -> Result<(), String> {
    match std::fs::remove_dir_all(dir) {
        Err(e) if e.kind() != std::io::ErrorKind::NotFound => Err(err("Couldn't clear old data", e)),
        _ => Ok(()),
    }
}

/// Copies the app's data into `dir`. `dir` only exists once the copy is whole.
async fn save(files: &mut impl AppFiles, bundle_id: &str, dir: &Path, cbs: Callbacks) -> Result<u64, String> {
    let partial = beside(dir, ".partial");
    clear(&partial)?;
    let result = async {
        let data = partial.join("data");
        std::fs::create_dir_all(&data).map_err(|e| err("Couldn't save the app's data", e))?;
        let entries = walk(files).await?;
        if !entries.iter().any(|e| e.kind == Kind::Folder && e.path == "Library") {
            return Err("The app's data folder looks empty, so nothing was done.".to_string());
        }
        let total: u64 = entries.iter().map(|e| e.size).sum();
        let mut copied = 0u64;
        let mut report = |n: u64| {
            copied += n;
            cbs.progress("Saving the app's data…", copied as f64 / total.max(1) as f64);
        };
        // Numbered, so no file name of the app's can matter here.
        for (i, entry) in entries.iter().enumerate().filter(|(_, e)| e.kind == Kind::File) {
            let to = data.join(i.to_string());
            files.copy_out(entry, &to, &mut report).await?;
            let saved = std::fs::metadata(&to).map_err(|e| err("Couldn't check the saved data", e))?.len();
            if saved != entry.size {
                return Err(format!("{} wasn't saved whole.", entry.path));
            }
        }
        cbs.progress("Checking the saved data…", -1.0);
        if changed(&entries, &walk(files).await?) {
            return Err("The app was still saving things. Close it in the app switcher and try again.".to_string());
        }
        let manifest = serde_json::to_vec(&Manifest { bundle_id: bundle_id.to_string(), entries })
            .map_err(|e| err("Couldn't save the app's data", e))?;
        let path = partial.join("manifest.json");
        std::fs::write(&path, manifest)
            .and_then(|()| std::fs::File::open(&path)?.sync_all())
            .map_err(|e| err("Couldn't save the app's data", e))?;
        clear(dir)?;
        std::fs::rename(&partial, dir).map_err(|e| err("Couldn't save the app's data", e))?;
        Ok(total)
    }
    .await;
    if result.is_err() {
        let _ = clear(&partial);
    }
    result
}

/// Puts the data in `dir` back, checks it, and deletes `dir`.
/// With `keep`, `dir` stays.
async fn put_back(files: &mut impl AppFiles, bundle_id: &str, dir: &Path, keep: bool, cbs: Callbacks) -> Result<u64, String> {
    let manifest: Manifest = std::fs::read(dir.join("manifest.json"))
        .map_err(|e| err("There's no saved data for this app", e))
        .and_then(|d| serde_json::from_slice(&d).map_err(|e| err("The saved data can't be read", e)))?;
    if manifest.bundle_id != bundle_id {
        return Err(format!("The saved data belongs to {}.", manifest.bundle_id));
    }
    let total: u64 = manifest.entries.iter().map(|e| e.size).sum();
    let mut copied = 0u64;
    let mut report = |n: u64| {
        copied += n;
        cbs.progress("Putting the app's data back…", copied as f64 / total.max(1) as f64);
    };
    for (i, entry) in manifest.entries.iter().enumerate() {
        match &entry.kind {
            Kind::Folder => {
                if files.look(&entry.path).await?.is_none() {
                    files.make_folder(&entry.path).await?;
                }
            }
            // A link into the old container would point nowhere.
            Kind::Link(target) => {
                if !target.is_empty() && !target.starts_with('/') && files.look(&entry.path).await?.is_none() {
                    files.make_link(&entry.path, target).await?;
                }
            }
            Kind::File => {
                files.copy_in(entry, &dir.join("data").join(i.to_string()), &mut report).await?;
                if files.look(&entry.path).await?.is_none_or(|now| now.size != entry.size) {
                    return Err(format!("{} didn't go back whole.", entry.path));
                }
            }
        }
    }
    if !keep {
        clear(dir)?;
    }
    Ok(total)
}

async fn container(adapter: &mut AdapterHandle, handshake: &mut RsdHandshake, bundle_id: &str) -> Result<AfcClient, String> {
    HouseArrestClient::connect_rsd(adapter, handshake)
        .await
        .map_err(|e| err("house_arrest", e))?
        .vend_container(bundle_id)
        .await
        .map_err(|e| {
            format!("iOS won't let AltLoad read this app's data ({e}), so nothing was done. If the app doesn't open, refresh it and try again.")
        })
}

async fn installed(ip: &mut InstallationProxyClient, bundle_id: &str) -> Result<Option<plist::Value>, String> {
    let mut apps = ip
        .get_apps(Some("User"), Some(vec![bundle_id.to_string()]))
        .await
        .map_err(|e| err("Couldn't look for the app", e))?;
    Ok(apps.remove(bundle_id))
}

/// Saves the app's data to `dir`, then uninstalls it. With data shared between apps,
/// which can't be copied and goes with the app, it stops at `{"shared":true}` unless
/// `allow_shared` is set.
pub(super) async fn take_off(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    bundle_id: &str,
    dir: &Path,
    allow_shared: bool,
    cbs: Callbacks,
) -> Result<serde_json::Value, String> {
    let mut ip =
        InstallationProxyClient::connect_rsd(adapter, handshake).await.map_err(|e| err("installation_proxy", e))?;
    let Some(info) = installed(&mut ip, bundle_id).await? else {
        return Err("This app isn't on the device any more.".into());
    };
    if has_shared_data(&info) && !allow_shared {
        return Ok(serde_json::json!({ "shared": true }));
    }

    cbs.progress("Saving the app's data…", -1.0);
    let mut files = container(adapter, handshake, bundle_id).await?;
    let bytes = save(&mut files, bundle_id, dir, cbs).await?;
    drop(files);

    cbs.progress("Removing app…", -1.0);
    // A new connection: the first one may have timed out during a long copy.
    let mut ip =
        InstallationProxyClient::connect_rsd(adapter, handshake).await.map_err(|e| err("installation_proxy", e))?;
    if let Err(e) = ip.uninstall(bundle_id, None).await {
        // The copy stays unless the app is certain to still be there.
        let mut again = InstallationProxyClient::connect_rsd(adapter, handshake)
            .await
            .map_err(|e| err("Couldn't check whether the app was removed", e))?;
        if installed(&mut again, bundle_id).await?.is_some() {
            let _ = clear(dir);
            return Err(err("Couldn't remove the app", e));
        }
    }
    Ok(serde_json::json!({ "removed": true, "bytes": bytes }))
}

fn has_shared_data(info: &plist::Value) -> bool {
    info.as_dictionary()
        .and_then(|d| d.get("GroupContainers"))
        .and_then(|v| v.as_dictionary())
        .is_some_and(|groups| !groups.is_empty())
}

/// Copies the app's data to `dir` and leaves the app alone.
pub(super) async fn back_up(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    bundle_id: &str,
    dir: &Path,
    cbs: Callbacks,
) -> Result<serde_json::Value, String> {
    let mut ip =
        InstallationProxyClient::connect_rsd(adapter, handshake).await.map_err(|e| err("installation_proxy", e))?;
    let info = installed(&mut ip, bundle_id).await?.ok_or("This app isn't on the device any more.")?;
    cbs.progress("Saving the app's data…", -1.0);
    let mut files = container(adapter, handshake, bundle_id).await?;
    let bytes = save(&mut files, bundle_id, dir, cbs).await?;
    Ok(serde_json::json!({ "bytes": bytes, "shared": has_shared_data(&info) }))
}

pub(super) async fn restore(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    bundle_id: &str,
    dir: &Path,
    keep: bool,
    cbs: Callbacks,
) -> Result<serde_json::Value, String> {
    cbs.progress("Putting the app's data back…", -1.0);
    let mut files = container(adapter, handshake, bundle_id).await?;
    let bytes = put_back(&mut files, bundle_id, dir, keep, cbs).await?;
    Ok(serde_json::json!({ "bytes": bytes }))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::os::unix::fs::symlink;
    use std::time::UNIX_EPOCH;

    /// A folder standing in for an app's container, with ways to go wrong.
    struct Folder {
        root: PathBuf,
        /// Written to as this file is copied out, like an app that's still running.
        busy: Option<&'static str>,
        /// Copies of this file lose their end.
        short: Option<&'static str>,
    }

    impl AppFiles for Folder {
        async fn names(&mut self, folder: &str) -> Result<Vec<String>, String> {
            let names = fs::read_dir(self.root.join(folder)).map_err(|e| e.to_string())?;
            Ok([".".to_string(), "..".to_string()]
                .into_iter()
                .chain(names.map(|e| e.unwrap().file_name().into_string().unwrap()))
                .collect())
        }
        async fn look(&mut self, path: &str) -> Result<Option<Entry>, String> {
            let Ok(m) = fs::symlink_metadata(self.root.join(path)) else { return Ok(None) };
            let kind = if m.is_dir() {
                Kind::Folder
            } else if m.is_symlink() {
                Kind::Link(fs::read_link(self.root.join(path)).unwrap().to_str().unwrap().into())
            } else {
                Kind::File
            };
            let size = if kind == Kind::File { m.len() } else { 0 };
            let modified = m.modified().unwrap().duration_since(UNIX_EPOCH).unwrap().as_nanos() as i64;
            Ok(Some(Entry { path: path.into(), kind, size, modified }))
        }
        async fn copy_out(&mut self, entry: &Entry, to: &Path, done: &mut dyn FnMut(u64)) -> Result<(), String> {
            let mut data = fs::read(self.root.join(&entry.path)).unwrap();
            if self.short == Some(entry.path.as_str()) {
                data.pop();
            }
            if self.busy == Some(entry.path.as_str()) {
                fs::write(self.root.join("Documents/new.txt"), "more").unwrap();
            }
            done(data.len() as u64);
            fs::write(to, data).map_err(|e| e.to_string())
        }
        async fn copy_in(&mut self, entry: &Entry, from: &Path, done: &mut dyn FnMut(u64)) -> Result<(), String> {
            let mut data = fs::read(from).map_err(|e| e.to_string())?;
            if self.short == Some(entry.path.as_str()) {
                data.pop();
            }
            done(data.len() as u64);
            fs::write(self.root.join(&entry.path), data).map_err(|e| e.to_string())
        }
        async fn make_folder(&mut self, path: &str) -> Result<(), String> {
            fs::create_dir(self.root.join(path)).map_err(|e| e.to_string())
        }
        async fn make_link(&mut self, path: &str, target: &str) -> Result<(), String> {
            symlink(target, self.root.join(path)).map_err(|e| e.to_string())
        }
    }

    const ID: &str = "com.x.TEAM";
    const QUIET: Callbacks = Callbacks { progress: None, prompt: None, ctx: std::ptr::null_mut() };

    /// A container with a bit of everything, an empty one, and where the copy goes.
    fn setup(name: &str) -> (PathBuf, Folder, Folder, PathBuf) {
        let base = std::env::temp_dir().join(format!("altload-appdata-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        let old = base.join("old");
        for d in ["Documents/Saves/Ünï code", "Documents/Empty", "Library/Preferences", "Library/Caches/big", "tmp"] {
            fs::create_dir_all(old.join(d)).unwrap();
        }
        fs::write(old.join("Documents/Saves/Ünï code/slot 1.sav"), vec![7u8; 3_000_000]).unwrap();
        fs::write(old.join("Documents/nothing"), "").unwrap();
        fs::write(old.join("Library/Preferences/com.x.plist"), "settings").unwrap();
        fs::write(old.join("Library/Caches/big/x"), "cache").unwrap();
        fs::write(old.join("tmp/x"), "temp").unwrap();
        symlink("Saves", old.join("Documents/link")).unwrap();
        symlink("/var/mobile/old", old.join("Documents/outside")).unwrap();
        // What iOS gives a new install.
        let new = base.join("new");
        fs::create_dir_all(new.join("Documents")).unwrap();
        fs::create_dir_all(new.join("Library/Preferences")).unwrap();
        let folder = |root| Folder { root, busy: None, short: None };
        (base.clone(), folder(old), folder(new), base.join("kept").join(ID))
    }

    #[tokio::test]
    async fn data_comes_back_the_way_it_was() {
        let (base, mut old, mut new, dir) = setup("round");
        assert_eq!(save(&mut old, ID, &dir, QUIET).await.unwrap(), 3_000_008);
        assert_eq!(put_back(&mut new, ID, &dir, true, QUIET).await.unwrap(), 3_000_008);
        assert!(dir.join("manifest.json").exists(), "a backup can be used again");
        assert_eq!(put_back(&mut new, ID, &dir, false, QUIET).await.unwrap(), 3_000_008);

        let there = |p: &str| new.root.join(p);
        assert_eq!(fs::read(there("Documents/Saves/Ünï code/slot 1.sav")).unwrap(), vec![7u8; 3_000_000]);
        assert_eq!(fs::read(there("Documents/nothing")).unwrap(), b"");
        assert_eq!(fs::read(there("Library/Preferences/com.x.plist")).unwrap(), b"settings");
        assert!(there("Documents/Empty").is_dir());
        assert_eq!(fs::read_link(there("Documents/link")).unwrap(), Path::new("Saves"));
        assert!(fs::symlink_metadata(there("Documents/outside")).is_err());
        assert!(!there("Library/Caches/big").exists() && !there("tmp").exists());
        assert!(!dir.exists(), "deleted once it's all back");
        fs::remove_dir_all(base).unwrap();
    }

    #[tokio::test]
    async fn a_copy_that_went_wrong_is_never_kept() {
        let (base, mut old, _, dir) = setup("wrong");
        old.short = Some("Library/Preferences/com.x.plist");
        assert!(save(&mut old, ID, &dir, QUIET).await.unwrap_err().contains("wasn't saved whole"));
        old.short = None;
        old.busy = Some("Documents/nothing");
        assert!(save(&mut old, ID, &dir, QUIET).await.unwrap_err().contains("still saving"));
        assert!(!dir.exists() && !beside(&dir, ".partial").exists());

        fs::remove_dir_all(old.root.join("Library")).unwrap();
        old.busy = None;
        assert!(save(&mut old, ID, &dir, QUIET).await.is_err(), "no Library means it wasn't read properly");
        fs::remove_dir_all(base).unwrap();
    }

    #[tokio::test]
    async fn a_failed_return_keeps_the_copy_for_another_try() {
        let (base, mut old, mut new, dir) = setup("retry");
        save(&mut old, ID, &dir, QUIET).await.unwrap();
        assert!(put_back(&mut new, "com.other", &dir, false, QUIET).await.is_err());
        new.short = Some("Library/Preferences/com.x.plist");
        assert!(put_back(&mut new, ID, &dir, false, QUIET).await.is_err());
        assert!(dir.join("manifest.json").exists());
        new.short = None;
        put_back(&mut new, ID, &dir, false, QUIET).await.unwrap();
        assert_eq!(fs::read(new.root.join("Library/Preferences/com.x.plist")).unwrap(), b"settings");
        fs::remove_dir_all(base).unwrap();
    }
}
