// Where isideload's state lives: files in Application Support/AltLoad
// (~/.altload on Linux).

use super::*;

/// isideload's state (the anisette identity and the signing certificate) kept as
/// files in Application Support/AltLoad. The Keychain used before fails with
/// errSecMissingEntitlement when AltLoad is sideloaded by signers that drop the
/// keychain-access-groups entitlement, and then sign-in can't save its
/// anisette provisioning and fails. Values saved in the Keychain by older
/// builds are still read once and moved over.
pub(super) struct FileStorage {
    dir: PathBuf,
    legacy: Option<Legacy>,
}

/// Relative to $HOME.
#[cfg(not(target_os = "linux"))]
const STATE_DIR: &str = "Library/Application Support/AltLoad";
#[cfg(target_os = "linux")]
const STATE_DIR: &str = ".altload";

#[cfg(not(target_os = "linux"))]
type Legacy = KeyringStorage;
#[cfg(target_os = "linux")]
type Legacy = NoKeychain;

/// Linux has no Keychain, so there are no older values to move over.
#[cfg(target_os = "linux")]
pub(super) struct NoKeychain;

#[cfg(target_os = "linux")]
impl NoKeychain {
    fn new(_service: String) -> Self {
        Self
    }
    fn retrieve(&self, _key: &str) -> Result<Option<String>, rootcause::Report> {
        Ok(None)
    }
    fn delete(&self, _key: &str) -> Result<bool, rootcause::Report> {
        Ok(false)
    }
}

tokio::task_local! {
    /// Where a run keeps its signing files instead, for an Apple ID that isn't the
    /// user's own. The caller deletes it afterwards.
    pub(super) static PRIVATE_FOLDER: PathBuf;
}

impl FileStorage {
    pub(super) fn new(sub: &str, legacy_service: Option<&str>) -> Self {
        // The sign-in pause still counts for every run.
        if sub != "signin" {
            if let Ok(dir) = PRIVATE_FOLDER.try_with(|root| root.join(sub)) {
                let _ = std::fs::create_dir_all(&dir);
                return Self { dir, legacy: None };
            }
        }
        let home = std::env::var("HOME").unwrap_or_else(|_| ".".to_string());
        let dir = PathBuf::from(home).join(STATE_DIR).join(sub);
        let _ = std::fs::create_dir_all(&dir);
        Self { dir, legacy: legacy_service.map(|s| Legacy::new(s.to_string())) }
    }

    fn path(&self, key: &str) -> PathBuf {
        let safe: String = key
            .chars()
            .map(|c| if c.is_ascii_alphanumeric() || c == '.' || c == '-' || c == '_' { c } else { '_' })
            .collect();
        self.dir.join(safe)
    }
}

impl SideloadingStorage for FileStorage {
    fn store(&self, key: &str, value: &str) -> Result<(), rootcause::Report> {
        std::fs::create_dir_all(&self.dir)?;
        std::fs::write(self.path(key), value)?;
        Ok(())
    }

    fn retrieve(&self, key: &str) -> Result<Option<String>, rootcause::Report> {
        match std::fs::read_to_string(self.path(key)) {
            Ok(v) if !v.is_empty() => return Ok(Some(v)),
            Ok(_) => return Ok(None),
            Err(e) if e.kind() != std::io::ErrorKind::NotFound => return Err(e.into()),
            Err(_) => {}
        }
        // Older AltLoad builds kept this in the Keychain. Move it over if it's readable.
        let old = self.legacy.as_ref().and_then(|k| k.retrieve(key).ok().flatten());
        if let Some(v) = &old {
            let _ = std::fs::write(self.path(key), v);
        }
        Ok(old)
    }

    fn delete(&self, key: &str) -> Result<bool, rootcause::Report> {
        let legacy = self.legacy.as_ref().is_some_and(|k| k.delete(key).unwrap_or(false));
        match std::fs::remove_file(self.path(key)) {
            Ok(()) => Ok(true),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(legacy),
            Err(e) => Err(e.into()),
        }
    }
}
