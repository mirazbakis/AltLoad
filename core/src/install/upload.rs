// Puts a signed app on the device. Most of an app is small files, and each one is
// several round trips through the tunnel. So the app is packed into one IPA file
// first, which needs a few round trips in all, and iOS unpacks it. If iOS doesn't
// take the IPA, the app goes over file by file, with a few AFC connections sharing
// the work.

use super::*;

use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize};

use idevice::afc::opcode::AfcFopenMode;
use idevice::afc::AfcClient;
use idevice::installation_proxy::InstallationProxyClient;
use idevice::RsdService;

const CONNECTIONS: usize = 4;
const CHUNK: usize = 1024 * 1024;
/// The upload's share of the bar; installation_proxy has the rest.
const UPLOAD_SHARE: f64 = 0.7;
/// Packing's share, before the upload.
const PACK_SHARE: f64 = 0.1;

/// iOS's code for an app signed with a revoked certificate. Sending it another way can't help.
const CERTIFICATE_REVOKED: &str = "0xe8008018";

/// Set once an app installed file by file after the packed IPA didn't work, so the
/// installs after it don't spend time on the IPA again until AltLoad restarts.
static PACKED_FAILS: AtomicBool = AtomicBool::new(false);

/// Files that are already compressed. Deflating them again costs time and saves nothing.
fn compressed_already(path: &Path) -> bool {
    let ext = path.extension().and_then(|e| e.to_str()).unwrap_or("").to_ascii_lowercase();
    matches!(
        ext.as_str(),
        "png" | "jpg" | "jpeg" | "gif" | "heic" | "webp" | "car" | "mp3" | "m4a" | "aac" | "mp4" | "m4v" | "mov" | "zip" | "gz" | "xz" | "zst" | "ipa" | "pak" | "unity3d" | "bundle" | "ktx" | "astc"
    )
}

/// Packs a signed .app into an IPA at `ipa`, as Payload/<name>.app. Deflate runs at
/// its fastest level: most of the gain is having one file instead of thousands.
pub(super) fn pack(app: &Path, ipa: &Path) -> Result<(), String> {
    use std::os::unix::fs::PermissionsExt;
    use zip::write::SimpleFileOptions;
    use zip::CompressionMethod;

    let name = app.file_name().ok_or("The app has no name.")?.to_string_lossy().into_owned();
    let (dirs, files) = contents(app).map_err(|e| err("Couldn't read the app", e))?;
    let out = std::fs::File::create(ipa).map_err(|e| err("Couldn't pack the app", e))?;
    let mut zip = zip::ZipWriter::new(std::io::BufWriter::with_capacity(CHUNK, out));
    let folder = SimpleFileOptions::default().unix_permissions(0o755);
    let packed = |e: zip::result::ZipError| err("Couldn't pack the app", e);
    zip.add_directory("Payload/", folder).map_err(packed)?;
    zip.add_directory(format!("Payload/{name}/"), folder).map_err(packed)?;
    // `contents` lists parents before what is in them.
    for dir in &dirs {
        zip.add_directory(format!("Payload/{name}/{}/", dir.to_string_lossy()), folder).map_err(packed)?;
    }
    for (path, size) in &files {
        let source = app.join(path);
        // The executable bits matter: without them iOS won't start the app.
        let mode = std::fs::metadata(&source).map(|m| m.permissions().mode() & 0o777).unwrap_or(0o644);
        let options = if compressed_already(path) {
            SimpleFileOptions::default().compression_method(CompressionMethod::Stored)
        } else {
            SimpleFileOptions::default().compression_method(CompressionMethod::Deflated).compression_level(Some(1))
        }
        .unix_permissions(mode)
        .large_file(*size >= u64::from(u32::MAX));
        zip.start_file(format!("Payload/{name}/{}", path.to_string_lossy()), options).map_err(packed)?;
        let mut file = std::fs::File::open(&source).map_err(|e| err("Couldn't read a file of the app", e))?;
        std::io::copy(&mut file, &mut zip).map_err(|e| err("Couldn't pack the app", e))?;
    }
    use std::io::Write;
    zip.finish().map_err(packed)?.flush().map_err(|e| err("Couldn't pack the app", e))
}

/// Packs the app, sends the one file and has iOS install it.
async fn install_packed(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    app: &Path,
    progress: &(impl Fn(f64) + Sync),
    check: &impl Fn() -> Result<(), String>,
) -> Result<(), String> {
    use tokio::io::AsyncReadExt;

    let stamp = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_nanos()).unwrap_or_default();
    let ipa = std::env::temp_dir().join(format!("altload-upload-{stamp}.ipa"));
    let result = async {
        let (source, target) = (app.to_path_buf(), ipa.clone());
        tokio::task::spawn_blocking(move || pack(&source, &target))
            .await
            .map_err(|e| err("Couldn't pack the app", e))??;
        progress(PACK_SHARE);

        let remote = format!("PublicStaging/altload-{stamp}.ipa");
        let mut afc = AfcClient::connect_rsd(adapter, handshake).await.map_err(|e| err("AFC", e))?;
        let _ = afc.mk_dir("PublicStaging").await;
        let total = tokio::fs::metadata(&ipa).await.map(|m| m.len()).unwrap_or(1).max(1) as f64;
        let mut local = tokio::fs::File::open(&ipa).await.map_err(|e| err("Couldn't read the packed app", e))?;
        let sent = async {
            let mut file = afc.open(remote.clone(), AfcFopenMode::WrOnly).await.map_err(|e| err("AFC open", e))?;
            let mut buffer = vec![0u8; CHUNK];
            let mut done = 0u64;
            loop {
                let n = local.read(&mut buffer).await.map_err(|e| err("Couldn't read the packed app", e))?;
                if n == 0 {
                    break;
                }
                check()?;
                file.write_entire(&buffer[..n]).await.map_err(|e| err("AFC write", e))?;
                done += n as u64;
                progress(PACK_SHARE + (UPLOAD_SHARE - PACK_SHARE) * done as f64 / total);
            }
            file.close().await.map_err(|e| err("AFC close", e))
        }
        .await;
        if let Err(e) = sent {
            let _ = afc.remove(remote).await;
            return Err(e);
        }

        let installed = install_staged(adapter, handshake, remote.clone(), false, progress, check).await;
        // iOS usually removes what it installed from; a refused IPA would stay behind.
        let _ = afc.remove(remote).await;
        installed
    }
    .await;
    let _ = std::fs::remove_file(&ipa);
    result
}

/// Has installation_proxy install what's at `staged`: a folder (`developer`) or an IPA.
async fn install_staged(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    staged: String,
    developer: bool,
    progress: &(impl Fn(f64) + Sync),
    check: &impl Fn() -> Result<(), String>,
) -> Result<(), String> {
    let mut proxy = InstallationProxyClient::connect_rsd(adapter, handshake)
        .await
        .map_err(|e| err("installation_proxy", e))?;
    let mut options = plist::Dictionary::new();
    if developer {
        options.insert("PackageType".into(), plist::Value::String("Developer".into()));
    }
    let installing = async {
        proxy
            .install_with_callback(
                staged,
                Some(plist::Value::Dictionary(options)),
                async |(percentage, _): (u64, ())| progress(UPLOAD_SHARE + (1.0 - UPLOAD_SHARE) * percentage as f64 / 100.0),
                (),
            )
            .await
            .map_err(|e| e.to_string())
    };
    until_cancelled(|| check().is_err(), installing).await
}

/// Every folder (parents first) and file under `root`, as paths relative to it.
/// Files come with their size, largest first, so the last ones to finish are small.
fn contents(root: &Path) -> std::io::Result<(Vec<PathBuf>, Vec<(PathBuf, u64)>)> {
    let (mut dirs, mut files) = (Vec::new(), Vec::new());
    let mut stack = vec![PathBuf::new()];
    while let Some(dir) = stack.pop() {
        for entry in std::fs::read_dir(root.join(&dir))? {
            let entry = entry?;
            let path = dir.join(entry.file_name());
            // Follows links, like the upload does.
            let meta = std::fs::metadata(entry.path())?;
            if meta.is_dir() {
                dirs.push(path.clone());
                stack.push(path);
            } else {
                files.push((path, meta.len()));
            }
        }
    }
    files.sort_by(|a, b| b.1.cmp(&a.1));
    Ok((dirs, files))
}

async fn upload_file(afc: &mut AfcClient, source: &Path, target: String, sent: &(dyn Fn(u64) + Sync)) -> Result<(), String> {
    let bytes = tokio::fs::read(source).await.map_err(|e| err("Couldn't read a file of the app", e))?;
    let mut file = afc.open(target, AfcFopenMode::WrOnly).await.map_err(|e| err("AFC open", e))?;
    for chunk in bytes.chunks(CHUNK) {
        file.write_entire(chunk).await.map_err(|e| err("AFC write", e))?;
        sent(chunk.len() as u64);
    }
    file.close().await.map_err(|e| err("AFC close", e))
}

/// Uploads a signed .app and installs it. `progress` gets 0…1. `note` is told when
/// the faster packed way didn't work, for the log.
pub(super) async fn install_signed(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    app: &Path,
    progress: impl Fn(f64) + Sync,
    note: impl Fn(&str),
    check: impl Fn() -> Result<(), String>,
) -> Result<(), String> {
    let failed = |e: String| if e == CANCELLED { e } else { err("Install failed", e) };
    if PACKED_FAILS.load(Ordering::Relaxed) {
        return install_files(adapter, handshake, app, &progress, &check).await.map_err(failed);
    }
    let packed_error = match install_packed(adapter, handshake, app, &progress, &check).await {
        Ok(()) => return Ok(()),
        Err(e) if e == CANCELLED || e.contains(CERTIFICATE_REVOKED) => return Err(failed(e)),
        Err(e) => e,
    };
    // Going file by file still works, only slower. An app iOS refuses for its own
    // reasons fails that way too, and then the IPA isn't to blame.
    note(&format!("Note: installing as one file didn't work ({packed_error}); sending it file by file"));
    progress(0.0);
    install_files(adapter, handshake, app, &progress, &check).await.map_err(failed)?;
    PACKED_FAILS.store(true, Ordering::Relaxed);
    Ok(())
}

/// The slower way: every file of the app on its own, then iOS installs the folder.
async fn install_files(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    app: &Path,
    progress: &(impl Fn(f64) + Sync),
    check: &impl Fn() -> Result<(), String>,
) -> Result<(), String> {
    let name = app.file_name().ok_or("The app has no name.")?.to_string_lossy().into_owned();
    let staging = format!("PublicStaging/{name}");
    let remote = |path: &Path| format!("{staging}/{}", path.to_string_lossy());
    let (dirs, files) = contents(app).map_err(|e| err("Couldn't read the app", e))?;

    let mut clients = vec![AfcClient::connect_rsd(adapter, handshake).await.map_err(|e| err("AFC", e))?];
    let _ = clients[0].mk_dir("PublicStaging").await;
    clients[0].mk_dir(staging.clone()).await.map_err(|e| err("AFC", e))?;
    for dir in &dirs {
        clients[0].mk_dir(remote(dir)).await.map_err(|e| err("AFC", e))?;
    }
    while clients.len() < CONNECTIONS.min(files.len()) {
        match AfcClient::connect_rsd(adapter, handshake).await {
            Ok(client) => clients.push(client),
            Err(_) => break, // One is enough, only slower.
        }
    }

    let total = files.iter().map(|f| f.1).sum::<u64>().max(1) as f64;
    let (next, done) = (AtomicUsize::new(0), AtomicU64::new(0));
    let sent = |n: u64| progress((done.fetch_add(n, Ordering::Relaxed) + n) as f64 / total * UPLOAD_SHARE);
    let workers = clients.into_iter().map(|mut afc| {
        let (next, files, remote, sent) = (&next, &files, &remote, &sent);
        async move {
            while let Some((path, _)) = files.get(next.fetch_add(1, Ordering::Relaxed)) {
                check()?;
                upload_file(&mut afc, &app.join(path), remote(path), sent).await?;
            }
            Ok::<(), String>(())
        }
    });
    futures_util::future::try_join_all(workers).await?;
    install_staged(adapter, handshake, staging, true, progress, check).await
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn folders_come_before_what_is_in_them() {
        let root = std::env::temp_dir().join(format!("altload-upload-{}", std::process::id()));
        std::fs::create_dir_all(root.join("a/b")).unwrap();
        std::fs::write(root.join("a/b/small"), [0; 1]).unwrap();
        std::fs::write(root.join("big"), [0; 9]).unwrap();
        let (dirs, files) = contents(&root).unwrap();
        std::fs::remove_dir_all(&root).unwrap();
        assert_eq!(dirs, [PathBuf::from("a"), PathBuf::from("a/b")]);
        assert_eq!(files, [(PathBuf::from("big"), 9), (PathBuf::from("a/b/small"), 1)]);
    }

    #[test]
    fn packs_the_app_as_an_ipa_that_unpacks_the_same() {
        use std::os::unix::fs::PermissionsExt;
        let root = std::env::temp_dir().join(format!("altload-pack-{}", std::process::id()));
        let app = root.join("Test.app");
        std::fs::create_dir_all(app.join("Frameworks/Empty")).unwrap();
        std::fs::write(app.join("Test"), b"binary").unwrap();
        std::fs::set_permissions(app.join("Test"), std::fs::Permissions::from_mode(0o755)).unwrap();
        std::fs::write(app.join("Icon.png"), [7u8; 300]).unwrap();
        std::fs::write(app.join("Frameworks/Info.plist"), b"plist").unwrap();
        let ipa = root.join("out.ipa");
        pack(&app, &ipa).unwrap();

        // The same unpacking the install uses for a downloaded IPA.
        let (work, unpacked) = unpack_ipa(ipa.to_str().unwrap()).unwrap();
        assert_eq!(unpacked.file_name().unwrap(), "Test.app");
        assert_eq!(std::fs::read(unpacked.join("Test")).unwrap(), b"binary");
        assert_eq!(std::fs::metadata(unpacked.join("Test")).unwrap().permissions().mode() & 0o777, 0o755);
        assert_eq!(std::fs::read(unpacked.join("Icon.png")).unwrap(), [7u8; 300]);
        assert_eq!(std::fs::read(unpacked.join("Frameworks/Info.plist")).unwrap(), b"plist");
        assert!(unpacked.join("Frameworks/Empty").is_dir());
        std::fs::remove_dir_all(&work).unwrap();
        std::fs::remove_dir_all(&root).unwrap();
    }
}
