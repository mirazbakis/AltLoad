// Puts a signed app on the device. Most of an app is small files, and each one is
// several round trips through the tunnel, so a few AFC connections share the work.

use super::*;

use std::sync::atomic::{AtomicU64, AtomicUsize};

use idevice::afc::opcode::AfcFopenMode;
use idevice::afc::AfcClient;
use idevice::installation_proxy::InstallationProxyClient;
use idevice::RsdService;

const CONNECTIONS: usize = 4;
const CHUNK: usize = 1024 * 1024;
/// The upload's share of the bar; installation_proxy has the rest.
const UPLOAD_SHARE: f64 = 0.7;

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

/// Uploads a signed .app and installs it. `progress` gets 0…1.
pub(super) async fn install_signed(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    app: &Path,
    progress: impl Fn(f64) + Sync,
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
                upload_file(&mut afc, &app.join(path), remote(path), sent).await?;
            }
            Ok::<(), String>(())
        }
    });
    futures_util::future::try_join_all(workers).await?;

    let mut proxy = InstallationProxyClient::connect_rsd(adapter, handshake)
        .await
        .map_err(|e| err("installation_proxy", e))?;
    let mut options = plist::Dictionary::new();
    options.insert("PackageType".into(), plist::Value::String("Developer".into()));
    proxy
        .install_with_callback(
            staging,
            Some(plist::Value::Dictionary(options)),
            async |(percentage, _): (u64, ())| progress(UPLOAD_SHARE + (1.0 - UPLOAD_SHARE) * percentage as f64 / 100.0),
            (),
        )
        .await
        .map_err(|e| e.to_string())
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
}
