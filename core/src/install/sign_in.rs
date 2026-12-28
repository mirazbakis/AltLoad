// Apple ID sign-in with anisette server failover.

use super::*;

use isideload::anisette::remote_v3::ANISETTE_STATE_KEY;
use isideload::anisette::{AnisetteClientInfo, AnisetteDataResponse, AnisetteProvider};
use isideload::auth::grandslam::GrandSlam;

/// A current Mac, the one isideload uses too. It has to be spelled "Mac OS X".
const ACCEPTED_CLIENT_INFO: &str = "<MacBookPro17,1> <Mac OS X;27.2.1;26B131> <com.apple.AuthKit/1 (com.apple.akd/1.0)>";
const ACCEPTED_USER_AGENT: &str = "akd/1.0 CFNetwork/3896.200.61 Darwin/27.2.0";
/// Older Macs than this are too old for many accounts (see `accepted_client_info`).
const OLDEST_MACOS: u32 = 14;

/// Apple answers every sign-in with 503 when the Mac is described as "macOS" or the
/// app as Xcode, which older anisette servers still do. That looks like a busy Apple, so
/// sign-ins were paused and the other servers never tried, though waiting doesn't help
/// (#34). Described like this, Apple's real answer comes through and decides.
///
/// Most servers call themselves a Mac on 10.12. Apple takes those, but for many accounts
/// it no longer shows the code on the user's devices: it only offers a text message and
/// then refuses to send it (403). A current Mac gets the code on trusted devices.
fn accepted_client_info(info: AnisetteClientInfo) -> AnisetteClientInfo {
    let refused = info.client_info.contains("<macOS;") || info.client_info.contains("com.apple.dt.Xcode");
    if refused || macos_version(&info.client_info).is_none_or(|v| v < OLDEST_MACOS) {
        return AnisetteClientInfo {
            client_info: ACCEPTED_CLIENT_INFO.to_string(),
            user_agent: ACCEPTED_USER_AGENT.to_string(),
        };
    }
    info
}

/// The major version in "<…> <Mac OS X;27.2.1;26B131> <…>".
fn macos_version(client_info: &str) -> Option<u32> {
    client_info.split(';').nth(1)?.split('.').next()?.trim().parse().ok()
}

/// Another Mac, for when Apple keeps turning the first description away.
const CURRENT_CLIENT_INFO: &str = "<MacBookPro18,3> <Mac OS X;26.6;25F84> <com.apple.AuthKit/1 (com.apple.akd/1.0)>";
const CURRENT_USER_AGENT: &str = "AuthKit/1 (Macintosh; OS X 26.6) (com.apple.akd/1.0)";

/// Which Mac Apple is told it's talking to.
#[derive(Clone, Copy, PartialEq)]
pub(super) enum Claim {
    /// What the server says, corrected when Apple is known to refuse it.
    Server,
    CurrentMac,
}

/// A v3 anisette server whose description of itself is replaced when Apple would
/// refuse it. Everything else comes from the server as before.
struct AcceptedProvider(RemoteV3AnisetteProvider, Claim);

#[async_trait::async_trait]
impl AnisetteProvider for AcceptedProvider {
    async fn get_anisette_data(&self) -> Result<AnisetteDataResponse, rootcause::Report> {
        self.0.get_anisette_data().await
    }

    async fn resync(&self, sim: &str) -> Result<AnisetteDataResponse, rootcause::Report> {
        self.0.resync(sim).await
    }

    async fn get_client_info(&self) -> Result<AnisetteClientInfo, rootcause::Report> {
        let info = self.0.get_client_info().await?;
        Ok(match self.1 {
            Claim::Server => accepted_client_info(info),
            Claim::CurrentMac => AnisetteClientInfo {
                client_info: CURRENT_CLIENT_INFO.to_string(),
                user_agent: CURRENT_USER_AGENT.to_string(),
            },
        })
    }

    async fn provision(&mut self, gs: &Arc<GrandSlam>, force_recheck: bool) -> Result<(), rootcause::Report> {
        self.0.provision(gs, force_recheck).await
    }

    fn reset_anisette_state(&self) -> Result<bool, rootcause::Report> {
        self.0.reset_anisette_state()
    }
}

/// Signs in to the Apple ID (GSA + anisette, 2FA through the prompt callback)
/// and opens a developer-services session. Shared by installs and the
/// certificate manager.
///
/// `anisette_urls` is one server or several separated by newlines, best first.
/// When Apple or a server rejects the anisette data (a dead server, -45061,
/// -80045 and the like) the next is tried, up to `MAX_SERVERS_PER_TRY`. So it is after
/// -22406, which Apple also sends for anisette data it won't accept. 2FA problems and
/// cancellations stop right away so the account isn't hammered.
pub(super) async fn sign_in(
    apple_id: &str,
    password: &str,
    anisette_urls: &str,
    cbs: Callbacks,
    replies: Replies,
) -> Result<DeveloperSession, String> {
    // Apple's sign-in proof is made over the address as typed, and Apple has it in lower
    // case, so Name@icloud.com came back as a wrong password.
    let apple_id = &normal_apple_id(apple_id);
    let urls: Vec<&str> = anisette_urls
        .split(['\n', ',', ' '])
        .map(str::trim)
        .filter(|u| !u.is_empty())
        .collect();
    let urls = if urls.is_empty() { vec!["https://ani.jkcoxson.com"] } else { urls };

    // v1.3.0 saved the developer token here; it's no longer used, so don't keep it.
    let _ = FileStorage::new("session", None).delete("xcode");

    let mut urls = urls[..urls.len().min(MAX_SERVERS_PER_TRY)].to_vec();
    // Its identity is one Apple took. Any other server starts with a new one, and Apple
    // refuses most of those and asks for a code again.
    let worked = FileStorage::new("anisette", None).retrieve(WORKED_KEY).ok().flatten();
    if let Some(i) = urls.iter().position(|u| Some(*u) == worked.as_deref()) {
        urls[..=i].rotate_right(1);
    }
    check_pause(apple_id)?;

    // Installing, refreshing and installing again a few minutes apart used to sign in
    // (and ask for a code) each time, and Apple's sign-in server starts answering 503
    // after a handful of those (#29). The developer session stays good for a while, so
    // the same Apple ID and password reuse it.
    if let Some(session) = recent_session(apple_id, password) {
        cbs.progress("Signed in to Apple", -1.0);
        return Ok(session);
    }

    let mut failures: Vec<String> = Vec::new();
    let mut refusals = 0;
    let mut refused: Vec<&str> = Vec::new();
    let mut note: Option<String> = None;
    let mut sms_retried = false;
    let mut new_identities = 0;
    let mut i = 0;
    while i < urls.len() {
        let url = urls[i];
        if i > 0 {
            // Says why the last server was left, for the log: going on can ask for a
            // second code, and without this nobody can tell why.
            if let Some(why) = failures.last() {
                let short: String = why.lines().next().unwrap_or("").chars().take(140).collect();
                cbs.progress(&format!("Note: sign-in didn't work with {short}"), -1.0);
            }
            cbs.progress(&format!("Signing in to Apple (trying {})…", host_of(url)), -1.0);
        }
        match sign_in_through(apple_id, password, url, cbs, replies.clone(), note.take()).await {
            Ok((session, identity)) => {
                clear_pause();
                let _ = FileStorage::new("anisette", None).store(WORKED_KEY, url);
                remember_session(apple_id, password, &session, identity);
                return Ok(session);
            }
            // Apple sometimes won't send a text (403), which used to end the whole
            // sign-in. Start once more on the same server and say why at the code
            // question, so the code from a trusted device can be used instead.
            Err((_, detail)) if !sms_retried && sms_refused(&detail) => {
                sms_retried = true;
                note = Some(SMS_REFUSED.to_string());
                continue;
            }
            Err((e, _)) if e == "Cancelled." => return Err(e),
            // A saved anisette identity can go bad, and then every sign-in with it fails
            // until it's gone. Try the same server again with a new one.
            Err((_, detail)) if new_identities < new_identities_allowed(&detail) && forget_identity(url) => {
                new_identities += 1;
                cbs.progress(&format!("Note: Apple refused the anisette data for {}, making new data", host_of(url)), -1.0);
                cbs.progress(&format!("Signing in to Apple (try {})…", new_identities + 1), -1.0);
                stop_if_cancelled(&replies).await.map_err(|(e, _)| e)?;
                continue;
            }
            Err((e, detail)) => match classify_failure(&detail) {
                SignInFailure::PasswordOrAnisette => {
                    refusals += 1;
                    refused.push(url);
                    failures.push(format!("{}: {e}", host_of(url)));
                    if refusals == MAX_REFUSED_PASSWORDS || i + 1 == urls.len() {
                        record_rejection(apple_id, false);
                        // It may be the identities Apple refused, and kept they'd be refused
                        // every time. The next sign-in makes new ones.
                        for url in refused {
                            forget_identity(url);
                        }
                        return Err(format!("{PASSWORD_OR_ANISETTE}\n\n{}", failures.join("\n")));
                    }
                }
                // Before the password is sent, so nothing counts towards a lock.
                SignInFailure::UnknownAppleID => return Err(UNKNOWN_APPLE_ID.to_string()),
                SignInFailure::Locked => {
                    record_rejection(apple_id, true);
                    return Err(LOCKED.to_string());
                }
                SignInFailure::RateLimited => {
                    record_rejection(apple_id, true);
                    return Err(RATE_LIMITED.to_string());
                }
                // Still 503 after every retry. Another anisette server is another new
                // device to Apple, which only makes it worse.
                SignInFailure::AppleBusy => {
                    record_busy(apple_id);
                    return Err(apple_busy_message(BUSY_PAUSE_SECS));
                }
                SignInFailure::Anisette if i + 1 < urls.len() => {
                    failures.push(format!("{}: {e}", host_of(url)));
                }
                _ => {
                    failures.push(format!("{}: {e}", host_of(url)));
                    break;
                }
            },
        }
        i += 1;
        new_identities = 0;
    }

    // One sign-in counts once towards the pause, however many servers it tried.
    if refusals > 0 {
        record_rejection(apple_id, false);
    }
    let last = failures.last().cloned().unwrap_or_default();
    if failures.len() > 1 && failures.iter().all(|f| f.contains("-29004")) {
        Err(format!("{IDENTITIES_REFUSED}\n\n{}", failures.join("\n")))
    } else if failures.len() > 1 {
        Err(format!(
            "Apple ID sign-in failed with {} anisette servers. AltLoad stops there so Apple doesn't lock your account. Try switching to another anisette server in Settings › Anisette.\n\n{}",
            failures.len(),
            failures.join("\n")
        ))
    } else {
        Err(last)
    }
}

/// An Apple ID as Apple keeps it. Phone numbers have no case to change.
pub(super) fn normal_apple_id(apple_id: &str) -> String {
    apple_id.trim().to_lowercase()
}

/// How many new identities one server may make after this error.
///
/// Apple refuses many new identities with -29004 ("environment mismatch"),
/// from every server and whichever Mac they're for, and keeps refusing the same ones
/// (#49, #50). It does so before the password is checked, so trying again is safe. On
/// 26 December 2026 it took 3 of 58, so 45 in all (three servers) fail together about once
/// in ten sign-ins. Each takes 3 to 7 seconds. The one it takes is kept.
fn new_identities_allowed(detail: &str) -> u32 {
    match auth_error_code(&detail.to_lowercase()) {
        Some(ENVIRONMENT_MISMATCH) => 14,
        Some(-22410 | -45061 | -45054 | -80045) => 1,
        _ => 0,
    }
}

const ENVIRONMENT_MISMATCH: i64 = -29004;
/// The server the last sign-in worked with. AltLoad deletes it when another is picked in
/// Settings (AnisetteServers.forgetLastWorking).
const WORKED_KEY: &str = "worked";

/// Deletes the anisette identities saved for a server. False when there was none, so
/// there's nothing a second try would change.
fn forget_identity(url: &str) -> bool {
    [Claim::Server, Claim::CurrentMac]
        .map(|claim| FileStorage::new(&identity_folder(url, claim), None).delete(ANISETTE_STATE_KEY).unwrap_or(false))
        .contains(&true)
}

/// Each server provisions its own anisette identity, so each gets its own folder,
/// and so does each Mac it's used as.
fn identity_folder(url: &str, claim: Claim) -> String {
    let name = host_of(url);
    match claim {
        Claim::Server => format!("anisette/{name}"),
        Claim::CurrentMac => format!("anisette/{name}-current"),
    }
}

/// Seconds to wait before each new try after a 503.
const BUSY_WAITS: [u64; 5] = [1, 2, 3, 4, 5];
/// The same for the current Mac, which is a new device to Apple and may need a code.
const BUSY_WAITS_CURRENT_MAC: [u64; 2] = [2, 4];

/// Signs in through one server. Apple's sign-in server answers some requests with 503
/// at random, before it looks at the account, so those are sent again: first as the same
/// Mac, which keeps its anisette identity, then as a current one.
async fn sign_in_through(
    apple_id: &str,
    password: &str,
    url: &str,
    cbs: Callbacks,
    replies: Replies,
    note: Option<String>,
) -> Result<(DeveloperSession, Identity), (String, String)> {
    let mut claim = Claim::Server;
    let mut waits = BUSY_WAITS.iter();
    loop {
        let failed = match sign_in_with(apple_id, password, url, claim, cbs, replies.clone(), note.clone()).await {
            Err(e) if classify_failure(&e.1) == SignInFailure::AppleBusy => e,
            done => return done,
        };
        let wait = match waits.next() {
            Some(wait) => *wait,
            None if claim == Claim::Server => {
                claim = Claim::CurrentMac;
                waits = BUSY_WAITS_CURRENT_MAC.iter();
                cbs.progress("Note: Apple keeps answering 503, trying as a newer Mac", -1.0);
                continue;
            }
            None => return Err(failed),
        };
        cbs.progress(&format!("Note: Apple answered 503, trying again in {wait} s"), -1.0);
        tokio::time::sleep(Duration::from_secs(wait)).await;
        stop_if_cancelled(&replies).await?;
    }
}

/// Cancelling an install drops the sender that answers its prompts.
async fn stop_if_cancelled(replies: &Replies) -> Result<(), (String, String)> {
    match replies.lock().await.is_closed() {
        true => Err(("Cancelled.".to_string(), "cancelled".to_string())),
        false => Ok(()),
    }
}

async fn sign_in_with(
    apple_id: &str,
    password: &str,
    anisette_url: &str,
    claim: Claim,
    cbs: Callbacks,
    replies: Replies,
    note: Option<String>,
) -> Result<(DeveloperSession, Identity), (String, String)> {
    let folder = identity_folder(anisette_url, claim);
    let anisette = RemoteV3AnisetteProvider::default_provider()
        .map_err(|e| (err("Anisette setup failed", &e), format!("anisette {e:?}")))?
        .set_url(anisette_url)
        // `AcceptedProvider` decides, from what the server says.
        .set_client_info_override(None)
        .set_storage(Box::new(FileStorage::new(
            &folder,
            (claim == Claim::Server).then_some("AltLoad.anisette"),
        )));

    // Shown once, at the first code question, unless Apple has its own error to show.
    let note = std::sync::Arc::new(std::sync::Mutex::new(note));
    let code_replies = replies.clone();
    let two_factor = move |mut params: TwoFactorCallbackParams| {
        let replies = code_replies.clone();
        if let Some(note) = note.lock().ok().and_then(|mut n| n.take()) {
            params.last_error.get_or_insert(note);
        }
        let json = two_factor_json(&params);
        async move {
            cbs.prompt(PROMPT_TWO_FACTOR, &json);
            let reply = replies
                .lock()
                .await
                .recv()
                .await
                .unwrap_or_else(|| "abort".to_string());
            Ok::<_, rootcause::Report>(parse_two_factor(&reply))
        }
    };

    let mut account = AppleAccount::builder(apple_id)
        .anisette_provider(AcceptedProvider(anisette, claim))
        .login(password, two_factor)
        .await
        .map_err(|e| (err("Apple ID sign-in failed", &e), format!("{e} {e:?}")))?;

    let (first_name, last_name) = account.get_name().unwrap_or_default();
    let identity = Identity { server: anisette_url.to_string(), folder, first_name, last_name };

    // The password and code are accepted by now, so a 503 here only repeats this step.
    let mut waits = BUSY_WAITS.iter();
    loop {
        let failed = match DeveloperSession::from_account(&mut account).await {
            Ok(session) => return Ok((session, identity)),
            Err(e) => (err("Couldn't open a developer session", &e), format!("{e} {e:?}")),
        };
        match waits.next() {
            Some(wait) if classify_failure(&failed.1) == SignInFailure::AppleBusy => {
                cbs.progress(&format!("Note: Apple answered 503, trying again in {wait} s"), -1.0);
                tokio::time::sleep(Duration::from_secs(*wait)).await;
                stop_if_cancelled(&replies).await?;
            }
            _ => return Err(failed),
        }
    }
}

// MARK: - Limits
//
// Apple can lock an account after repeated failed sign-ins, so AltLoad remembers them
// across launches and stops sending the password for a while.

/// Each server is a different device to Apple, so one try only uses a few.
/// AnisetteServers.swift picks as many.
const MAX_SERVERS_PER_TRY: usize = 3;
/// Servers the password is sent through when Apple calls it wrong. Fewer, as those
/// answers are what locks an account.
const MAX_REFUSED_PASSWORDS: usize = 2;
/// A typo gets one more try before sign-ins pause.
const REJECTIONS_BEFORE_PAUSE: u64 = 2;
const PAUSE_SECS: u64 = 15 * 60;
const PAUSE_KEY: &str = "pause";

// AppleIDStore.forgetPasswordIfRejected looks for LOCKED's wording. This one
// mustn't match it, since the password may well be right.
const PASSWORD_OR_ANISETTE: &str = "Apple ID sign-in failed: Apple turned down the sign-in with the anisette servers AltLoad tried. Apple answers the same way for a wrong password and for anisette data it won't accept, so check your Apple ID and password, then try switching to another anisette server in Settings › Anisette. Too many failed tries can lock your account.";
const UNKNOWN_APPLE_ID: &str = "Apple ID sign-in failed: Apple doesn't know this Apple ID (-20970). Check the address for a typo. Your password wasn't checked, so there's no need to change it.";
const IDENTITIES_REFUSED: &str = "Apple ID sign-in failed: Apple refused all the sign-in data AltLoad made (-29004). It refuses most of it at the moment, before it looks at your Apple ID, so your password isn't the problem. Try again, or try switching to another anisette server in Settings › Anisette.";
const LOCKED: &str = "Apple ID sign-in failed: Apple says this Apple ID is locked. Unlock it at iforgot.apple.com, then sign in again.";
const SMS_REFUSED: &str = "Apple wouldn't send the code by text message just now. Use the code on one of your devices, or ask for a text again later.";

/// Apple answering a request for a text message with an error status.
fn sms_refused(detail: &str) -> bool {
    let d = detail.to_lowercase();
    d.contains("sms 2fa request failed with http status")
}

/// Apple's sign-in server (gsa.apple.com) still answering 503 after the retries: it does
/// this after several sign-ins close together, and the wait is what fixes it.
fn apple_busy_message(secs: u64) -> String {
    let minutes = secs.div_ceil(60);
    format!(
        "Apple ID sign-in failed: Apple's sign-in server is busy (503). This happens after several sign-ins in a short time. Try again in {minutes} min. Resetting anisette data won't help and makes Apple ask for a new code."
    )
}
const BUSY_PAUSE_SECS: u64 = 10 * 60;

const RATE_LIMITED: &str = "Apple ID sign-in failed: Apple is receiving too many requests from this account. Try again later.";

fn pause_storage() -> FileStorage {
    FileStorage::new("signin", None)
}

fn now_secs() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs())
}

fn saved_pause(apple_id: &str) -> Option<serde_json::Value> {
    let saved: serde_json::Value = serde_json::from_str(&pause_storage().retrieve(PAUSE_KEY).ok()??).ok()?;
    (saved["appleID"].as_str()? == apple_id.to_lowercase()).then_some(saved)
}

fn check_pause(apple_id: &str) -> Result<(), String> {
    let until = saved_pause(apple_id).and_then(|saved| saved["until"].as_u64()).unwrap_or(0);
    let now = now_secs();
    if until > now {
        if saved_pause(apple_id).and_then(|saved| saved["reason"].as_str().map(str::to_owned)).as_deref() == Some("busy") {
            return Err(apple_busy_message(until - now));
        }
        let minutes = (until - now).div_ceil(60);
        return Err(format!(
            "Apple ID sign-in failed: AltLoad paused sign-ins for this Apple ID to help keep it from being locked. Try again in {minutes} min."
        ));
    }
    Ok(())
}

fn record_rejection(apple_id: &str, pause_now: bool) {
    let rejections = saved_pause(apple_id).and_then(|saved| saved["rejections"].as_u64()).unwrap_or(0) + 1;
    let until = if pause_now || rejections >= REJECTIONS_BEFORE_PAUSE { now_secs() + PAUSE_SECS } else { 0 };
    let saved = serde_json::json!({
        "appleID": apple_id.to_lowercase(),
        "rejections": rejections,
        "until": until,
    });
    let _ = pause_storage().store(PAUSE_KEY, &saved.to_string());
}

/// A short pause after Apple's 503, without counting it as a rejected password.
fn record_busy(apple_id: &str) {
    let rejections = saved_pause(apple_id).and_then(|saved| saved["rejections"].as_u64()).unwrap_or(0);
    let saved = serde_json::json!({
        "appleID": apple_id.to_lowercase(),
        "rejections": rejections,
        "until": now_secs() + BUSY_PAUSE_SECS,
        "reason": "busy",
    });
    let _ = pause_storage().store(PAUSE_KEY, &saved.to_string());
}

// MARK: - Recent session

/// How long a signed-in developer session is reused. Apple's tokens last longer;
/// this only covers a run of installs and refreshes.
const SESSION_REUSE_SECS: u64 = 20 * 60;

/// The anisette identity a session was made with, and whose it is.
#[derive(Clone, Debug)]
pub(super) struct Identity {
    pub(super) server: String,
    /// Where its state is kept.
    folder: String,
    pub(super) first_name: String,
    pub(super) last_name: String,
}

impl Identity {
    /// Its identifier and adi.pb, as the anisette provider saved them.
    pub(super) fn state(&self) -> Option<(Vec<u8>, Vec<u8>)> {
        let saved = FileStorage::new(&self.folder, None)
            .retrieve_data(ANISETTE_STATE_KEY)
            .ok()??;
        let dict: plist::Dictionary = plist::from_bytes(&saved).ok()?;
        let data = |key: &str| dict.get(key)?.as_data().map(<[u8]>::to_vec);
        Some((data("keychain_identifier")?, data("adi_pb")?))
    }
}

/// The identity behind the session `sign_in` gave for this Apple ID last.
pub(super) fn recent_identity(apple_id: &str) -> Option<Identity> {
    let guard = RECENT.lock().ok()?;
    let recent = guard.as_ref()?;
    (recent.apple_id == apple_id.to_lowercase()).then(|| recent.identity.clone())
}

struct RecentSession {
    apple_id: String,
    password_hash: [u8; 32],
    at: u64,
    session: DeveloperSession,
    identity: Identity,
}

static RECENT: std::sync::Mutex<Option<RecentSession>> = std::sync::Mutex::new(None);

fn password_hash(password: &str) -> [u8; 32] {
    use sha2::Digest;
    sha2::Sha256::digest(password.as_bytes()).into()
}

fn recent_session(apple_id: &str, password: &str) -> Option<DeveloperSession> {
    let guard = RECENT.lock().ok()?;
    let r = guard.as_ref()?;
    (r.apple_id == apple_id.to_lowercase()
        && r.password_hash == password_hash(password)
        && now_secs().saturating_sub(r.at) < SESSION_REUSE_SECS)
        .then(|| r.session.clone())
}

fn remember_session(apple_id: &str, password: &str, session: &DeveloperSession, identity: Identity) {
    if let Ok(mut guard) = RECENT.lock() {
        *guard = Some(RecentSession {
            apple_id: apple_id.to_lowercase(),
            password_hash: password_hash(password),
            at: now_secs(),
            session: session.clone(),
            identity,
        });
    }
}

/// Forgets the reused session when Apple refuses it, so the next try signs in again.
pub(super) fn note_failure(error: &str) {
    if session_refused(error) {
        if let Ok(mut guard) = RECENT.lock() {
            *guard = None;
        }
    }
}

/// Apple turning the session itself down: an HTTP 401 or 403, or developer error 1100.
/// Only those, since reports also name source files such as developer_session.rs, and
/// a needless sign-in can end in a 503.
pub(super) fn session_refused(error: &str) -> bool {
    let e = error.to_lowercase();
    ["(401", "(403", "developer error 1100:", "session has expired", "auth error -22411"].iter().any(|t| e.contains(t))
}

fn clear_pause() {
    let _ = pause_storage().delete(PAUSE_KEY);
}

#[derive(Debug, PartialEq)]
enum SignInFailure {
    /// -22406 and -20101: a wrong password, or Apple refusing the anisette data.
    PasswordOrAnisette,
    /// -20970: Apple has no account with this address.
    UnknownAppleID,
    Locked,
    RateLimited,
    /// gsa.apple.com itself answering 503.
    AppleBusy,
    /// The anisette server or Apple refusing its data, where another server may well work.
    Anisette,
    Other,
}

/// Apple's error code decides when there is one, since the rest of the report can
/// mention anything. Without a code, anything about the password, 2FA or the user
/// cancelling is not retried.
fn classify_failure(message: &str) -> SignInFailure {
    let m = message.to_lowercase();
    if m.contains("too many requests") {
        return SignInFailure::RateLimited;
    }
    if m.contains("gsa.apple.com") && (m.contains("(503") || m.contains("service temporarily unavailable")) {
        return SignInFailure::AppleBusy;
    }
    if let Some(code) = auth_error_code(&m) {
        return match code {
            -22406 | -20101 => SignInFailure::PasswordOrAnisette,
            -20970 => SignInFailure::UnknownAppleID,
            -20209 => SignInFailure::Locked,
            ENVIRONMENT_MISMATCH | -45061 | -45054 | -80045 | -80046 | -23782 | -22410 | -22411 => SignInFailure::Anisette,
            _ if m.contains("locked") || m.contains("disabled") => SignInFailure::Locked,
            _ if m.contains("incorrect") => SignInFailure::PasswordOrAnisette,
            _ => SignInFailure::Other,
        };
    }
    let user_side = ["incorrect", "password", "2fa", "two-factor", "verification code", "cancel", "abort", "locked", "disabled"];
    if user_side.iter().any(|s| m.contains(s)) {
        return SignInFailure::Other;
    }
    let anisette = [
        "anisette", "provision", "client info", "client_info", "websocket", "error sending request",
        "timed out", "connection", "dns", "certificate verify", "status code 5", "502", "503", "504",
    ];
    if anisette.iter().any(|s| m.contains(s)) { SignInFailure::Anisette } else { SignInFailure::Other }
}

fn auth_error_code(lowercased: &str) -> Option<i64> {
    let rest = lowercased.split("auth error ").nth(1)?;
    rest.split(':').next()?.trim().parse().ok()
}

pub(super) fn host_of(url: &str) -> String {
    url.trim()
        .trim_start_matches("https://")
        .trim_start_matches("http://")
        .split('/')
        .next()
        .unwrap_or("anisette")
        .replace(':', "_")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_refused_text_message_is_recognised() {
        assert!(sms_refused("Failed to complete SMS 2FA ● SMS 2FA request failed with http status 403: "));
        assert!(!sms_refused("Auth error -22406: incorrect"));
    }

    #[test]
    fn apple_codes_decide_over_the_rest_of_the_report() {
        let wrong = "Auth error -22406: Your Apple ID or password was incorrect. src/anisette/remote_v3.rs connection";
        assert_eq!(classify_failure(wrong), SignInFailure::PasswordOrAnisette);
        assert_eq!(classify_failure("Auth error -20209: This Apple ID has been locked"), SignInFailure::Locked);
        assert_eq!(classify_failure("Auth error -20970: Your account information was entered incorrectly."), SignInFailure::UnknownAppleID);
        assert_eq!(classify_failure("Auth error -80045: password anisette"), SignInFailure::Anisette);
        assert_eq!(classify_failure("Auth error -99999: Something else"), SignInFailure::Other);
    }

    #[test]
    fn a_refused_sign_in_keeps_the_saved_password() {
        // AppleIDStore deletes the saved password on this wording; -22406 alone can't prove it's wrong.
        assert!(!PASSWORD_OR_ANISETTE.contains("Apple ID or password is incorrect"));
        assert!(LOCKED.contains("Apple ID is locked"));
    }

    /// Asks Apple with an address nobody has: `ALTLOAD_SERVERS=https://… cargo test
    /// apple_reads_our_sign_in -- --ignored --nocapture`, with HOME set to an empty folder.
    #[tokio::test]
    #[ignore]
    async fn apple_reads_our_sign_in() {
        extern "C" fn show(_: *mut c_void, stage: *const c_char, _: f64) {
            println!("{}", unsafe { std::ffi::CStr::from_ptr(stage) }.to_string_lossy());
        }
        let _ = rustls::crypto::ring::default_provider().install_default();
        let cbs = Callbacks { progress: Some(show), prompt: None, ctx: std::ptr::null_mut() };
        let (_tx, rx) = mpsc::unbounded_channel();
        let id = format!("altload{}@example.invalid", now_secs());
        let servers = std::env::var("ALTLOAD_SERVERS").expect("ALTLOAD_SERVERS");
        let failed = sign_in(&id, "not-a-password", &servers, cbs, Arc::new(AsyncMutex::new(rx))).await.err().unwrap();
        println!("{failed}");
        assert!(failed.contains("-20970") || failed.contains("-29004"), "{failed}");
    }

    #[test]
    fn without_a_code_only_server_problems_move_on() {
        assert_eq!(classify_failure("Failed to get anisette data for login"), SignInFailure::Anisette);
        assert_eq!(classify_failure("Failed to get anisette data for 2FA"), SignInFailure::Other);
        assert_eq!(classify_failure("No 2FA code provided, aborting"), SignInFailure::Other);
        assert_eq!(classify_failure("Received 429 Too Many Requests, no retries left"), SignInFailure::RateLimited);
    }

    fn info(client_info: &str) -> AnisetteClientInfo {
        AnisetteClientInfo { client_info: client_info.into(), user_agent: "akd/1.0 CFNetwork/808.1.4".into() }
    }

    #[test]
    fn only_descriptions_apple_refuses_are_replaced() {
        for refused in [
            "<MacBookPro13,2> <macOS;13.1;22C65> <com.apple.AuthKit/1 (com.apple.dt.Xcode/3594.4.19)>",
            "<MacBookPro13,2> <macOS;13.1;22C65> <com.apple.AuthKit/1 (com.apple.akd/1.0)>",
            "<MacBookPro13,2> <Mac OS X;13.1;22C65> <com.apple.AuthKit/1 (com.apple.dt.Xcode/3594.4.19)>",
            // Accepted, but Apple sends such an old Mac no code.
            "<MacBookPro13,3> <Mac OS X;10.12.6;16G29> <com.apple.AuthKit/1 (com.apple.akd/1.0)>",
            "",
        ] {
            assert_eq!(accepted_client_info(info(refused)).client_info, ACCEPTED_CLIENT_INFO);
        }
        let good = "<MacBookPro17,1> <Mac OS X;27.2.1;26B131> <com.apple.AuthKit/1 (com.apple.akd/1.0)>";
        let kept = accepted_client_info(info(good));
        assert_eq!(kept.client_info, good);
        assert_eq!(kept.user_agent, "akd/1.0 CFNetwork/808.1.4");
    }

    #[test]
    fn an_identity_is_only_replaced_for_apples_anisette_codes() {
        assert_eq!(new_identities_allowed("Auth error -22410: Unable to sign you in"), 1);
        assert_eq!(new_identities_allowed("Auth error -45061: anisette"), 1);
        assert_eq!(new_identities_allowed("Auth error -22406: Your Apple ID or password was incorrect"), 0);
        assert_eq!(new_identities_allowed("Failed to connect to provisioning socket"), 0);
        let mismatch = "● GrandSlam error during initial login request ● Auth error -29004: This action could not be completed due to possible environment mismatch.";
        assert!(new_identities_allowed(mismatch) > 1);
        assert_eq!(classify_failure(mismatch), SignInFailure::Anisette);
        assert_ne!(ACCEPTED_CLIENT_INFO, CURRENT_CLIENT_INFO);
        assert_eq!(normal_apple_id(" Name@iCloud.com "), "name@icloud.com");
    }

    #[test]
    fn only_a_refused_session_is_forgotten() {
        let profile = "Signing failed: \n ● Failed to download provisioning profile\n ├ src/dev/app_ids.rs:173\n │\n ● Developer error 35: There are no certificates\n ╰ src/dev/developer_session.rs:169";
        assert!(!session_refused(profile));
        assert!(!session_refused("Couldn't open a tunnel: session token expired_at src/dev/developer_session.rs:401"));
        assert!(session_refused("● Developer error 1100: Your session has expired. Please log in."));
        assert!(session_refused("HTTP status client error (401 Unauthorized) for url (https://developerservices2.apple.com/)"));
    }

    #[test]
    fn a_line_number_is_not_a_503() {
        assert_ne!(
            classify_failure("Auth error -22406: incorrect https://gsa.apple.com/ src/auth/apple_account.rs:503"),
            SignInFailure::AppleBusy
        );
    }

    #[test]
    fn apple_answering_503_is_not_an_anisette_problem() {
        let gsa = "Received error response from grandslam ● HTTP status server error (503 Service Temporarily Unavailable) for url (https://gsa.apple.com/grandslam/GsService2)";
        assert_eq!(classify_failure(gsa), SignInFailure::AppleBusy);
        assert_eq!(classify_failure("Failed to connect to provisioning socket ● HTTP error: 503"), SignInFailure::Anisette);
    }
}
