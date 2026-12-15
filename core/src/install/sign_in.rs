// Apple ID sign-in with anisette server failover.

use super::*;

use isideload::anisette::{AnisetteClientInfo, AnisetteDataResponse, AnisetteProvider};
use isideload::auth::grandslam::GrandSlam;

/// What the servers Apple accepts say they are.
const ACCEPTED_CLIENT_INFO: &str = "<MacBookPro13,3> <Mac OS X;10.12.6;16G29> <com.apple.AuthKit/1 (com.apple.akd/1.0)>";
const ACCEPTED_USER_AGENT: &str = "akd/1.0 CFNetwork/811.5.4 Darwin/16.7.0";

/// Apple answers every sign-in with 503 when the Mac is described as "macOS" or the
/// app as Xcode, which older anisette servers still do. That looks like a busy Apple, so
/// sign-ins were paused and the other servers never tried, though waiting doesn't help
/// (#34). Described like this, Apple's real answer comes through and decides.
fn accepted_client_info(info: AnisetteClientInfo) -> AnisetteClientInfo {
    if info.client_info.contains("<macOS;") || info.client_info.contains("com.apple.dt.Xcode") {
        return AnisetteClientInfo {
            client_info: ACCEPTED_CLIENT_INFO.to_string(),
            user_agent: ACCEPTED_USER_AGENT.to_string(),
        };
    }
    info
}

/// A v3 anisette server whose description of itself is replaced when Apple would
/// refuse it. Everything else comes from the server as before.
struct AcceptedProvider(RemoteV3AnisetteProvider);

#[async_trait::async_trait]
impl AnisetteProvider for AcceptedProvider {
    async fn get_anisette_data(&self) -> Result<AnisetteDataResponse, rootcause::Report> {
        self.0.get_anisette_data().await
    }

    async fn resync(&self, sim: &str) -> Result<AnisetteDataResponse, rootcause::Report> {
        self.0.resync(sim).await
    }

    async fn get_client_info(&self) -> Result<AnisetteClientInfo, rootcause::Report> {
        self.0.get_client_info().await.map(accepted_client_info)
    }

    async fn provision(&mut self, gs: &Arc<GrandSlam>, force_recheck: bool) -> Result<(), rootcause::Report> {
        self.0.provision(gs, force_recheck).await
    }
}

/// Signs in to the Apple ID (GSA + anisette, 2FA through the prompt callback)
/// and opens a developer-services session. Shared by installs and the
/// certificate manager.
///
/// `anisette_urls` is one server or several separated by newlines, best first.
/// When Apple or a server rejects the anisette data (a dead server, -45061,
/// -80045 and the like) one more is tried. So is -22406, which Apple also sends
/// for anisette data it won't accept. 2FA problems and cancellations stop right
/// away so the account isn't hammered.
pub(super) async fn sign_in(
    apple_id: &str,
    password: &str,
    anisette_urls: &str,
    cbs: Callbacks,
    replies: Replies,
) -> Result<DeveloperSession, String> {
    let urls: Vec<&str> = anisette_urls
        .split(['\n', ',', ' '])
        .map(str::trim)
        .filter(|u| !u.is_empty())
        .collect();
    let urls = if urls.is_empty() { vec!["https://ani.jkcoxson.com"] } else { urls };

    // v1.3.0 saved the developer token here; it's no longer used, so don't keep it.
    let _ = FileStorage::new("session", None).delete("xcode");

    let urls = &urls[..urls.len().min(MAX_SERVERS_PER_TRY)];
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
    let mut refused = false;
    let mut note: Option<String> = None;
    let mut sms_retried = false;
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
        match sign_in_with(apple_id, password, url, cbs, replies.clone(), note.take()).await {
            Ok(session) => {
                clear_pause();
                remember_session(apple_id, password, &session);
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
            Err((e, detail)) => match classify_failure(&detail) {
                SignInFailure::PasswordOrAnisette => {
                    refused = true;
                    failures.push(format!("{}: {e}", host_of(url)));
                    if i + 1 == urls.len() {
                        record_rejection(apple_id, false);
                        return Err(PASSWORD_OR_ANISETTE.to_string());
                    }
                }
                SignInFailure::Locked => {
                    record_rejection(apple_id, true);
                    return Err(LOCKED.to_string());
                }
                SignInFailure::RateLimited => {
                    record_rejection(apple_id, true);
                    return Err(RATE_LIMITED.to_string());
                }
                // Apple's own server is busy with this account. Another anisette
                // server is another new device to Apple, which only makes it worse.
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
    }

    // One sign-in counts once towards the pause, however many servers it tried.
    if refused {
        record_rejection(apple_id, false);
    }
    let last = failures.last().cloned().unwrap_or_default();
    if failures.len() > 1 {
        Err(format!(
            "Apple ID sign-in failed with every anisette server AltLoad tried.\n\n{}",
            failures.join("\n")
        ))
    } else {
        Err(last)
    }
}

pub(super) async fn sign_in_with(
    apple_id: &str,
    password: &str,
    anisette_url: &str,
    cbs: Callbacks,
    replies: Replies,
    note: Option<String>,
) -> Result<DeveloperSession, (String, String)> {
    // Each server provisions its own anisette identity, so each gets its own folder.
    let anisette = RemoteV3AnisetteProvider::default()
        .map_err(|e| (err("Anisette setup failed", &e), format!("anisette {e:?}")))?
        .set_url(anisette_url)
        .set_storage(Box::new(FileStorage::new(
            &format!("anisette/{}", host_of(anisette_url)),
            Some("AltLoad.anisette"),
        )));

    // Shown once, at the first code question, unless Apple has its own error to show.
    let note = std::sync::Arc::new(std::sync::Mutex::new(note));
    let two_factor = move |mut params: TwoFactorCallbackParams| {
        let replies = replies.clone();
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
        .anisette_provider(AcceptedProvider(anisette))
        .login(password, two_factor)
        .await
        .map_err(|e| (err("Apple ID sign-in failed", &e), format!("{e} {e:?}")))?;

    DeveloperSession::from_account(&mut account)
        .await
        .map_err(|e| (err("Couldn't open a developer session", &e), format!("{e} {e:?}")))
}

// MARK: - Limits
//
// Apple can lock an account after repeated failed sign-ins, so AltLoad remembers them
// across launches and stops sending the password for a while.

/// Each server is a different device to Apple, so one try only uses a couple.
const MAX_SERVERS_PER_TRY: usize = 2;
/// A typo gets one more try before sign-ins pause.
const REJECTIONS_BEFORE_PAUSE: u64 = 2;
const PAUSE_SECS: u64 = 15 * 60;
const PAUSE_KEY: &str = "pause";

// AppleIDStore.forgetPasswordIfRejected looks for LOCKED's wording. This one
// mustn't match it, since the password may well be right.
const PASSWORD_OR_ANISETTE: &str = "Apple ID sign-in failed: Apple turned down the sign-in with the anisette servers AltLoad tried. Apple answers the same way for a wrong password and for anisette data it won't accept, so check your Apple ID and password, then pick a different server in Settings › Anisette. Too many failed tries can lock your account.";
const LOCKED: &str = "Apple ID sign-in failed: Apple says this Apple ID is locked. Unlock it at iforgot.apple.com, then sign in again.";
const SMS_REFUSED: &str = "Apple wouldn't send the code by text message just now. Use the code on one of your devices, or ask for a text again later.";

/// Apple answering a request for a text message with an error status.
fn sms_refused(detail: &str) -> bool {
    let d = detail.to_lowercase();
    d.contains("sms 2fa request failed with http status")
}

/// Apple's sign-in server (gsa.apple.com) answering 503: it does this after several
/// sign-ins close together, and the wait is what fixes it, not new anisette data.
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

struct RecentSession {
    apple_id: String,
    password_hash: [u8; 32],
    at: u64,
    session: DeveloperSession,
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

fn remember_session(apple_id: &str, password: &str, session: &DeveloperSession) {
    if let Ok(mut guard) = RECENT.lock() {
        *guard = Some(RecentSession {
            apple_id: apple_id.to_lowercase(),
            password_hash: password_hash(password),
            at: now_secs(),
            session: session.clone(),
        });
    }
}

/// Forgets the reused session when a run fails in a way that points at it (an
/// expired or refused token), so the next try signs in again.
pub(super) fn note_failure(error: &str) {
    let e = error.to_lowercase();
    let token_problem = ["401", "403", "unauthorized", "not authorized", "expired", "session", "token", "-22411"];
    if token_problem.iter().any(|t| e.contains(t)) {
        if let Ok(mut guard) = RECENT.lock() {
            *guard = None;
        }
    }
}

fn clear_pause() {
    let _ = pause_storage().delete(PAUSE_KEY);
}

#[derive(Debug, PartialEq)]
enum SignInFailure {
    /// -22406 and -20101: a wrong password, or Apple refusing the anisette data.
    PasswordOrAnisette,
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
    if m.contains("gsa.apple.com") && (m.contains("503") || m.contains("service temporarily unavailable")) {
        return SignInFailure::AppleBusy;
    }
    if let Some(code) = auth_error_code(&m) {
        return match code {
            -22406 | -20101 => SignInFailure::PasswordOrAnisette,
            -20209 => SignInFailure::Locked,
            -45061 | -45054 | -80045 | -22410 | -22411 => SignInFailure::Anisette,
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
        assert_eq!(classify_failure("Auth error -80045: password anisette"), SignInFailure::Anisette);
        assert_eq!(classify_failure("Auth error -99999: Something else"), SignInFailure::Other);
    }

    #[test]
    fn a_refused_sign_in_keeps_the_saved_password() {
        // AppleIDStore deletes the saved password on this wording; -22406 alone can't prove it's wrong.
        assert!(!PASSWORD_OR_ANISETTE.contains("Apple ID or password is incorrect"));
        assert!(LOCKED.contains("Apple ID is locked"));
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
        ] {
            assert_eq!(accepted_client_info(info(refused)).client_info, ACCEPTED_CLIENT_INFO);
        }
        let good = "<MacBookPro17,1> <Mac OS X;27.2.1;26B131> <com.apple.AuthKit/1 (com.apple.akd/1.0)>";
        let kept = accepted_client_info(info(good));
        assert_eq!(kept.client_info, good);
        assert_eq!(kept.user_agent, "akd/1.0 CFNetwork/808.1.4");
    }

    #[test]
    fn apple_answering_503_is_not_an_anisette_problem() {
        let gsa = "Received error response from grandslam ● HTTP status server error (503 Service Temporarily Unavailable) for url (https://gsa.apple.com/grandslam/GsService2)";
        assert_eq!(classify_failure(gsa), SignInFailure::AppleBusy);
        assert_eq!(classify_failure("Failed to connect to provisioning socket ● HTTP error: 503"), SignInFailure::Anisette);
    }
}
