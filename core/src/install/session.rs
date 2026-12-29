// Staying signed in: Apple's developer token, kept between sign-ins.
//
// A sign-in asks for a code and Apple limits how many it takes. The developer portal only
// needs the token it ends with, which lasts much longer than one run, so installs,
// refreshes and the account screens use that until it expires or Apple refuses it.
//
// It's a file, like the rest of AltLoad's state (see storage.rs). An install with someone
// else's Apple ID keeps it in that install's own folder, which is deleted afterwards.

use super::sign_in::{normal_apple_id, Claim};
use super::*;

use isideload::anisette::remote_v3::state::AnisetteState;
use isideload::auth::apple_account::AppToken;
use serde::{Deserialize, Serialize};
use sha2::Digest;

/// Signing in again this long before the token ends, so it can't run out mid-install.
const MARGIN_SECS: u64 = 10 * 60;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub(super) struct SavedSession {
    pub(super) apple_id: String,
    pub(super) adsid: String,
    token: String,
    duration: u64,
    expiry: u64,
    saved_at: u64,
    /// The anisette server it was made through, and the identity it belongs to.
    pub(super) server: String,
    pub(super) folder: String,
    pub(super) claim: Claim,
    /// What was set by hand of the device then (`ClientConfig::device`).
    device: String,
    #[serde(default)]
    pub(super) first_name: String,
    #[serde(default)]
    pub(super) last_name: String,
}

pub(super) struct Origin {
    pub(super) server: String,
    pub(super) folder: String,
    pub(super) claim: Claim,
    pub(super) device: String,
    pub(super) name: (String, String),
}

impl SavedSession {
    pub(super) fn new(apple_id: &str, adsid: String, token: &AppToken, from: Origin, now: u64) -> Self {
        Self {
            apple_id: normal_apple_id(apple_id),
            adsid,
            token: token.token.clone(),
            duration: token.duration,
            expiry: token.expiry,
            saved_at: now,
            server: from.server,
            folder: from.folder,
            claim: from.claim,
            device: from.device,
            first_name: from.name.0,
            last_name: from.name.1,
        }
    }

    /// When the token ends, in Unix seconds. Apple has given it in milliseconds and in
    /// seconds, or only said how long it lasts. A token without either is just tried.
    fn ends(&self) -> Option<u64> {
        match self.expiry {
            ms if ms > 100_000_000_000 => Some(ms / 1000),
            s if s > 1_000_000_000 => Some(s),
            _ => (self.duration > 0).then(|| self.saved_at.saturating_add(self.duration)),
        }
    }

    pub(super) fn usable(&self, device: &str, now: u64) -> bool {
        self.device == device && self.ends().is_none_or(|ends| now + MARGIN_SECS < ends)
    }

    pub(super) fn token(&self) -> AppToken {
        AppToken { token: self.token.clone(), duration: self.duration, expiry: self.expiry }
    }

    /// For the log.
    pub(super) fn time_left(&self, now: u64) -> String {
        match self.ends() {
            Some(ends) => {
                let left = ends.saturating_sub(now);
                format!("Apple's token lasts {} d {} h more", left / 86_400, left % 86_400 / 3_600)
            }
            None => "Apple gave no end for its token".into(),
        }
    }

    /// The anisette identity the token belongs to.
    pub(super) fn identity(&self) -> Option<AnisetteState> {
        let saved = FileStorage::new(&self.folder, None)
            .retrieve_data(isideload::anisette::remote_v3::ANISETTE_STATE_KEY)
            .ok()??;
        plist::from_bytes(&saved).ok()
    }
}

fn storage() -> FileStorage {
    FileStorage::new("session", None)
}

fn key(apple_id: &str) -> String {
    crate::hex(&sha2::Sha256::digest(normal_apple_id(apple_id).as_bytes()))
}

pub(super) fn load(apple_id: &str) -> Option<SavedSession> {
    serde_json::from_str(&storage().retrieve(&key(apple_id)).ok()??).ok()
}

pub(super) fn save(session: &SavedSession) -> Result<(), String> {
    let text = serde_json::to_string(session).map_err(|e| e.to_string())?;
    storage().store(&key(&session.apple_id), &text).map_err(|e| e.to_string())
}

pub(super) fn forget(apple_id: &str) {
    let _ = storage().delete(&key(apple_id));
}

/// Signs an Apple ID out: the next request with it signs in to Apple again.
#[no_mangle]
pub unsafe extern "C" fn altload_forget_session(apple_id: *const c_char) {
    forget(&opt(apple_id, ""));
}

#[cfg(test)]
mod tests {
    use super::*;

    fn session(expiry: u64, duration: u64) -> SavedSession {
        let token = AppToken { token: "t".into(), duration, expiry };
        let from = Origin {
            server: "https://a".into(), folder: "anisette/mac".into(), claim: Claim::Server,
            device: String::new(), name: Default::default(),
        };
        SavedSession::new(" Name@iCloud.com", "1".into(), &token, from, 2_000_000_000)
    }

    #[test]
    fn a_token_is_used_until_shortly_before_it_ends() {
        let now = 2_000_000_000;
        for s in [session((now + 3600) * 1000, 0), session(now + 3600, 0), session(0, 3600)] {
            assert!(s.usable("", now));
            assert!(!s.usable("", now + 3600 - MARGIN_SECS));
        }
        assert!(session(0, 0).usable("", now));
    }

    #[test]
    fn another_device_needs_its_own_sign_in() {
        assert!(!session(0, 0).usable("X-Mme-Device-Id: 1", 2_000_000_000));
    }

    #[test]
    fn it_is_kept_for_one_apple_id_and_forgotten() {
        let dir = std::env::temp_dir().join(format!("altload-session-{}", uuid::Uuid::new_v4()));
        let rt = tokio::runtime::Builder::new_current_thread().build().unwrap();
        rt.block_on(PRIVATE_FOLDER.scope(dir.clone(), async {
            let kept = session(0, 0);
            save(&kept).unwrap();
            assert_eq!(load("NAME@icloud.com"), Some(kept));
            assert_eq!(load("other@icloud.com"), None);
            forget("name@icloud.com ");
            assert_eq!(load("name@icloud.com"), None);
        }));
        let _ = std::fs::remove_dir_all(dir);
    }
}
