// Apple ID sign-in with anisette server failover.

use super::*;

use super::session::{Origin, SavedSession};
use isideload::anisette::remote_v3::ANISETTE_STATE_KEY;
use isideload::anisette::{AnisetteClientInfo, AnisetteDataGenerator, AnisetteDataResponse, AnisetteProvider};
use isideload::auth::grandslam::GrandSlam;
use isideload::dev::teams::TeamsApi;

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
            xcode_version: None,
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
#[derive(Clone, Copy, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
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
        let mut info = match self.1 {
            Claim::Server => accepted_client_info(info),
            Claim::CurrentMac => AnisetteClientInfo {
                client_info: CURRENT_CLIENT_INFO.to_string(),
                user_agent: CURRENT_USER_AGENT.to_string(),
                xcode_version: None,
            },
        };
        client_config::current().apply(&mut info);
        Ok(info)
    }

    async fn provision(&mut self, gs: &Arc<GrandSlam>, force_recheck: bool) -> Result<(), rootcause::Report> {
        self.0.provision(gs, force_recheck).await
    }

    fn reset_anisette_state(&self) -> Result<bool, rootcause::Report> {
        self.0.reset_anisette_state()
    }
}

/// Signs in to the Apple ID (GSA + anisette, 2FA through the prompt callback)
/// and opens a developer-services session. Shared by installs, refreshes and the
/// account screens.
///
/// The session of the last sign-in is used again until Apple's token ends or is refused
/// (session.rs). Only then does this sign in anew.
///
/// `anisette_urls` is one server or several separated by newlines, best first. When a
/// server is down or Apple won't take its anisette data, the next is tried. An answer that
/// would be the same through every server (the password, a locked account, too many
/// sign-ins) stops there, so the account isn't hammered.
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

    let _turn = wait_for_turn(cbs, &replies).await?;
    // AltLoad 3.2.0 and earlier kept one session here, and a pause after refusals.
    let _ = FileStorage::new("session", None).delete("xcode");
    let _ = FileStorage::new("signin", None).delete("pause");

    match reopen(apple_id, &urls, cbs).await {
        Reopened::Open(session) => {
            cbs.progress("Signed in to Apple", -1.0);
            return Ok(*session);
        }
        Reopened::Stop(e) => return Err(e),
        Reopened::SignIn => {}
    }

    let worked = FileStorage::new("anisette", None).retrieve(WORKED_KEY).ok().flatten();
    let urls = in_order(urls, worked.as_deref());
    let mut stop = Refusals::default();
    let mut failures: Vec<String> = Vec::new();
    let mut tried = 0;
    for url in &urls {
        let url = *url;
        if stop.rules_out(url) {
            continue;
        }
        if tried > 0 {
            // Says why the last server was left, for the log: going on can ask for a
            // second code, and without this nobody can tell why.
            if let Some(why) = failures.last() {
                let short: String = why.lines().next().unwrap_or("").chars().take(140).collect();
                cbs.progress(&format!("Note: sign-in didn't work with {short}"), -1.0);
            }
            cbs.progress(&format!("Signing in to Apple (trying {})…", host_of(url)), -1.0);
        }
        tried += 1;
        if runs_android(url).await {
            failures.push(format!("{}: {ANDROID_SERVER}", host_of(url)));
            continue;
        }
        let (e, detail) = match sign_in_at(apple_id, password, url, cbs, &replies).await {
            Ok(session) => {
                let _ = FileStorage::new("anisette", None).store(WORKED_KEY, url);
                return Ok(session);
            }
            Err(failed) => failed,
        };
        if e == "Cancelled." {
            return Err(e);
        }
        failures.push(format!("{}: {e}", host_of(url)));
        match classify_failure(&detail) {
            SignInFailure::PasswordOrAnisette => return Err(format!("{PASSWORD_OR_ANISETTE}\n\n{e}")),
            // Before the password is sent, so nothing counts towards a lock.
            SignInFailure::UnknownAppleID => return Err(UNKNOWN_APPLE_ID.to_string()),
            SignInFailure::Locked => return Err(LOCKED.to_string()),
            SignInFailure::RateLimited => return Err(RATE_LIMITED.to_string()),
            // About the code or the account, so another server wouldn't help.
            SignInFailure::Other => {
                if tried == 1 {
                    return Err(e);
                }
                break;
            }
            SignInFailure::Unreachable => {
                stop.unreachable += 1;
                if stop.unreachable == MOST_REFUSALS {
                    return Err(format!("{UNREACHABLE}\n\n{e}"));
                }
            }
            SignInFailure::AppleBusy => {
                stop.busy += 1;
                if stop.busy == MOST_REFUSALS {
                    return Err(APPLE_BUSY.to_string());
                }
            }
            SignInFailure::Anisette => match auth_error_code(&detail.to_lowercase()) {
                Some(ENVIRONMENT_MISMATCH) => {
                    stop.mismatches += 1;
                    if stop.mismatches == MOST_REFUSALS {
                        break;
                    }
                }
                // The servers of a group share the identity Apple just turned down.
                Some(TOKEN_REFUSED) => stop.groups.extend(group_of(url)),
                _ => {}
            },
        }
    }

    let last = failures.last().cloned().unwrap_or_default();
    let only_one = if urls.len() == 1 { ONLY_ONE } else { "" };
    if stop.mismatches > 0 && failures.iter().all(|f| f.contains("-29004")) {
        Err(format!("{IDENTITIES_REFUSED}{only_one}\n\n{}", failures.join("\n")))
    } else if failures.len() > 1 {
        Err(format!(
            "Apple ID sign-in failed with {} anisette servers.\n\n{}",
            failures.len(),
            failures.join("\n")
        ))
    } else {
        Err(format!("{last}{only_one}"))
    }
}

/// An Apple ID as Apple keeps it. Phone numbers have no case to change.
pub(super) fn normal_apple_id(apple_id: &str) -> String {
    apple_id.trim().to_lowercase()
}

// MARK: - One at a time

/// Two sign-ins at once each send a code to the same devices, with nothing to say which is
/// whose. The second one usually finds the session the first has saved.
static TURN: AsyncMutex<()> = AsyncMutex::const_new(());

async fn wait_for_turn(cbs: Callbacks, replies: &Replies) -> Result<tokio::sync::MutexGuard<'static, ()>, String> {
    if let Ok(turn) = TURN.try_lock() {
        return Ok(turn);
    }
    cbs.progress("Note: another sign-in is running, waiting for it", -1.0);
    loop {
        if let Ok(turn) = tokio::time::timeout(Duration::from_millis(300), TURN.lock()).await {
            return Ok(turn);
        }
        stop_if_cancelled(replies).await.map_err(|(e, _)| e)?;
    }
}

// MARK: - The saved session

enum Reopened {
    Open(Box<DeveloperSession>),
    SignIn,
    /// Signing in again would end the same way.
    Stop(String),
}

/// Opens the saved session, without signing in, if Apple still takes it. When its server is
/// down, the others that take the same identity are tried.
async fn reopen(apple_id: &str, urls: &[&str], cbs: Callbacks) -> Reopened {
    let Some(saved) = session::load(apple_id) else { return Reopened::SignIn };
    if !saved.usable(&client_config::current().device(), now_secs()) {
        cbs.progress("Note: the saved session has ended", -1.0);
        session::forget(apple_id);
        return Reopened::SignIn;
    }
    let group = group_of(&saved.server);
    // A server picked in Settings is the only one there is, so it goes before the saved one.
    let mut servers: Vec<&str> = Vec::new();
    if urls.len() != 1 || urls[0] == saved.server {
        servers.push(&saved.server);
    }
    servers.extend(urls.iter().copied().filter(|u| *u != saved.server && group.is_some() && group_of(u) == group));
    for url in servers {
        let error = match open_saved(&saved, url).await {
            Ok(session) => {
                cbs.progress(&format!("Note: still signed in, {}", saved.time_left(now_secs())), -1.0);
                return Reopened::Open(Box::new(session));
            }
            Err(e) => e,
        };
        match judge_reopening(&error) {
            Reopening::Refused => {
                cbs.progress("Note: Apple no longer takes the saved session, signing in again", -1.0);
                session::forget(apple_id);
                return Reopened::SignIn;
            }
            Reopening::Stop => return Reopened::Stop(err("Couldn't open the developer session", error)),
            Reopening::NextServer => {
                cbs.progress(&format!("Note: couldn't use the saved session with {}", host_of(url)), -1.0);
            }
        }
    }
    Reopened::SignIn
}

async fn open_saved(saved: &SavedSession, url: &str) -> Result<DeveloperSession, String> {
    let text = |e: rootcause::Report| format!("{e} {e:?}");
    let provider = AcceptedProvider(provider(url, &saved.folder, true).map_err(text)?, saved.claim);
    let info = provider.get_client_info().await.map_err(text)?;
    let mut session = DeveloperSession::new(
        saved.token(),
        saved.adsid.clone(),
        Arc::new(GrandSlam::without_url_bag(info).map_err(text)?),
        AnisetteDataGenerator::new(Arc::new(tokio::sync::RwLock::new(provider))),
    );
    // Loads the identity. One that's gone would have to be made anew, which this can't do.
    session.get_headers().await.map_err(text)?;
    // The smallest request that shows whether Apple takes the token.
    // Now and then a connection to the portal stalls, and the next one is fine.
    for last in [false, true] {
        match tokio::time::timeout(Duration::from_secs(20), session.list_teams()).await {
            Ok(Ok(_)) => break,
            Ok(Err(e)) if last || !format!("{e} {e:?}").contains("error sending request") => return Err(text(e)),
            Err(_) if last => return Err("developerservices2.apple.com didn't answer in time.".into()),
            _ => {}
        }
    }
    Ok(session)
}

#[derive(Debug, PartialEq)]
enum Reopening {
    Refused,
    Stop,
    NextServer,
}

fn judge_reopening(error: &str) -> Reopening {
    let e = error.to_lowercase();
    // The owner's age and an unverified email: about the account, not the session.
    if e.contains("developer error 1102") || e.contains("developer error 2160") {
        return Reopening::Stop;
    }
    // An anisette server can answer 403 too.
    let at_apple = e.contains("developerservices2.apple.com");
    if e.contains("developer error") || (at_apple && session_refused(error)) {
        return Reopening::Refused;
    }
    // Apple itself being down or limiting: another sign-in would only add to it.
    if at_apple { Reopening::Stop } else { Reopening::NextServer }
}

/// The anisette identity behind this Apple ID's session, and whose it is.
pub(super) fn recent_identity(apple_id: &str) -> Option<SavedSession> {
    session::load(apple_id)
}

/// Apple turning the session itself down: an HTTP 401 or 403, or developer error 1100.
/// Only those, since reports also name source files such as developer_session.rs, and
/// a needless sign-in can end in a 503.
pub(super) fn session_refused(error: &str) -> bool {
    let e = error.to_lowercase();
    ["(401", "(403", "developer error 1100:", "session has expired", "auth error -22411"].iter().any(|t| e.contains(t))
}

// MARK: - Servers

/// Servers on the same Apple library, which take each other's identities. Moving to another
/// one of the group needs no new identity, and so no new code.
const GROUPS: [(&str, &[&str]); 2] = [
    ("mac", &["new.ani.sidestore.io", "ani3.stikstore.app", "ani2.stikstore.app", "ani.iloader.app"]),
    ("mac-newer", &["mac-ani.jkcoxson.com", "ani.jkcoxson.com"]),
];

fn group_of(url: &str) -> Option<&'static str> {
    let host = host_of(url).to_lowercase();
    GROUPS.iter().find(|(_, hosts)| hosts.contains(&host.as_str())).map(|(name, _)| *name)
}

/// The server that worked last goes first, then the rest of its group.
fn in_order<'a>(urls: Vec<&'a str>, worked: Option<&str>) -> Vec<&'a str> {
    let Some(worked) = worked.filter(|w| urls.contains(w)) else { return urls };
    let group = group_of(worked);
    let mut urls = urls;
    urls.sort_by_key(|u| match () {
        _ if *u == worked => 0,
        _ if group.is_some() && group_of(u) == group => 1,
        _ => 2,
    });
    urls
}

/// What Apple refused during one sign-in, for whatever server.
#[derive(Default)]
struct Refusals {
    busy: usize,
    mismatches: usize,
    unreachable: usize,
    groups: Vec<&'static str>,
}

/// Apple giving the same answer through two servers would give it through the rest.
const MOST_REFUSALS: usize = 2;

impl Refusals {
    fn rules_out(&self, url: &str) -> bool {
        group_of(url).is_some_and(|g| self.groups.contains(&g))
    }
}

/// Whether a server makes its data with Apple's Android library. Apple takes the password
/// and the code through those and then refuses the token (-80046).
async fn runs_android(url: &str) -> bool {
    let Ok(provider) = provider(url, "anisette", true) else { return false };
    provider.get_client_info().await.is_ok_and(|info| names_android(&info.client_info))
}

/// The two Macs the common server software names when it runs that library, or a phone.
fn names_android(client_info: &str) -> bool {
    let info = client_info.trim();
    info.contains("<Android;")
        || info.starts_with("<MacBookPro13,2> <macOS;13.1;22C65>")
        || info.starts_with("<MacBookPro15,1> <Mac OS X;10.15.2;19C57>")
}

/// The server the last sign-in worked with. AltLoad deletes it when another is picked in
/// Settings (AnisetteServers.forgetLastWorking).
const WORKED_KEY: &str = "worked";

// MARK: - Identities

const ENVIRONMENT_MISMATCH: i64 = -29004;
const TOKEN_REFUSED: i64 = -80046;

/// How many identities one server may offer Apple. It refuses some with -29004 before it
/// looks at the account, and never changes its mind about one. The first made with a serial
/// number is normally taken.
const MOST_IDENTITIES: u32 = 20;
/// Refused ones made with a serial number before the next are made without one, in case
/// Apple stops taking the made-up ones.
const SERIAL_TRIES: u32 = 2;

/// How many new identities one server may make after this error.
fn new_identities_allowed(detail: &str) -> u32 {
    match auth_error_code(&detail.to_lowercase()) {
        Some(ENVIRONMENT_MISMATCH) => MOST_IDENTITIES - 1,
        Some(-22410 | -45061 | -45054 | -80045) => 1,
        _ => 0,
    }
}

/// Apple not letting an identity be made at all.
fn provisioning_refused(detail: &str) -> bool {
    let d = detail.to_lowercase();
    d.contains("provisioning request") && (d.contains("auth error") || d.contains("http status client error"))
}

/// Signs in through one server, with new identities while Apple refuses them.
async fn sign_in_at(
    apple_id: &str,
    password: &str,
    url: &str,
    cbs: Callbacks,
    replies: &Replies,
) -> Result<DeveloperSession, (String, String)> {
    let mut made = 0;
    let mut serial_refusals = 0;
    loop {
        let serial = serial_refusals < SERIAL_TRIES;
        let (e, detail) = match sign_in_through(apple_id, password, url, serial, cbs, replies.clone()).await {
            Ok(session) => return Ok(session),
            Err(failed) => failed,
        };
        let refused_making = provisioning_refused(&detail) && serial;
        let again = if refused_making {
            // Without the number straight away.
            serial_refusals = SERIAL_TRIES;
            true
        } else {
            made < new_identities_allowed(&detail) && forget_identity(url)
        };
        if !again {
            return Err((e, detail));
        }
        made += 1;
        if !refused_making && auth_error_code(&detail.to_lowercase()) == Some(ENVIRONMENT_MISMATCH) {
            serial_refusals += 1;
        }
        cbs.progress(&format!("Note: Apple refused the anisette data for {}, making new data", host_of(url)), -1.0);
        cbs.progress(&format!("Signing in to Apple (try {})…", made + 1), -1.0);
        stop_if_cancelled(replies).await?;
    }
}

/// Deletes the anisette identities saved for a server. False when there was none, so
/// there's nothing a second try would change.
fn forget_identity(url: &str) -> bool {
    [Claim::Server, Claim::CurrentMac]
        .map(|claim| FileStorage::new(&identity_folder(url, claim), None).delete(ANISETTE_STATE_KEY).unwrap_or(false))
        .contains(&true)
}

/// Each group of servers has an identity, as does each server outside one, each Mac it's
/// used as, and each device set by hand.
fn identity_folder(url: &str, claim: Claim) -> String {
    folder_for(group_of(url).unwrap_or(&host_of(url)), claim, &client_config::current().device())
}

fn folder_for(name: &str, claim: Claim, device: &str) -> String {
    use sha2::Digest;
    let claim = if claim == Claim::CurrentMac { "-current" } else { "" };
    let device = match device {
        "" => String::new(),
        device => format!("-{}", &crate::hex(&sha2::Sha256::digest(device.as_bytes()))[..12]),
    };
    format!("anisette/{name}{claim}{device}")
}

/// AltLoad 3.2.0 and earlier had an identity for each server. The group takes over the one
/// of the server that worked last, so nobody needs a new code after updating.
fn adopt_identity(url: &str, claim: Claim, worked: Option<&str>) {
    let Some((name, hosts)) = GROUPS.iter().find(|(name, _)| Some(*name) == group_of(url)) else { return };
    if !client_config::current().device().is_empty() {
        return;
    }
    let group = FileStorage::new(&folder_for(name, claim, ""), None);
    if group.retrieve_data(ANISETTE_STATE_KEY).ok().flatten().is_some() {
        return;
    }
    let worked = worked.map(host_of).filter(|w| hosts.contains(&w.as_str()));
    let own = host_of(url);
    for host in worked.iter().map(String::as_str).chain([own.as_str()]) {
        let old = FileStorage::new(&folder_for(host, claim, ""), None);
        if let Some(state) = old.retrieve_data(ANISETTE_STATE_KEY).ok().flatten() {
            if group.store_data(ANISETTE_STATE_KEY, &state).is_ok() {
                // A refused identity mustn't come back from here.
                let _ = old.delete(ANISETTE_STATE_KEY);
            }
            return;
        }
    }
}

fn provider(url: &str, folder: &str, serial: bool) -> Result<RemoteV3AnisetteProvider, rootcause::Report> {
    Ok(RemoteV3AnisetteProvider::default_provider()?
        .set_url(url.trim_end_matches('/'))
        // `AcceptedProvider` decides, from what the server says.
        .set_client_info_override(None)
        .set_sends_serial_number(serial)
        .set_device_overrides(client_config::current().overrides())
        .set_storage(Box::new(FileStorage::new(folder, None))))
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
    serial: bool,
    cbs: Callbacks,
    replies: Replies,
) -> Result<DeveloperSession, (String, String)> {
    let mut claim = Claim::Server;
    let mut waits = BUSY_WAITS.iter();
    loop {
        let failed = match sign_in_with(apple_id, password, url, claim, serial, cbs, replies.clone()).await {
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
    serial: bool,
    cbs: Callbacks,
    replies: Replies,
) -> Result<DeveloperSession, (String, String)> {
    let worked = FileStorage::new("anisette", None).retrieve(WORKED_KEY).ok().flatten();
    adopt_identity(anisette_url, claim, worked.as_deref());
    let folder = identity_folder(anisette_url, claim);
    let anisette = provider(anisette_url, &folder, serial)
        .map_err(|e| (err("Anisette setup failed", &e), format!("anisette {e:?}")))?;

    let code_replies = replies.clone();
    let two_factor = move |params: TwoFactorCallbackParams| {
        let replies = code_replies.clone();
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

    let name = account.get_name().unwrap_or_default();
    let origin = Origin { server: anisette_url.to_string(), folder, claim, device: client_config::current().device(), name };

    // The password and code are accepted by now, so a 503 here only repeats this step.
    let mut waits = BUSY_WAITS.iter();
    loop {
        let failed = match account.get_app_token("xcode.auth").await {
            Ok(token) => {
                let adsid = account
                    .spd
                    .as_ref()
                    .and_then(|spd| spd.get("adsid"))
                    .and_then(|v| v.as_string())
                    .map(str::to_string)
                    .ok_or_else(|| ("Couldn't open a developer session: Apple sent no account ID.".to_string(), String::new()))?;
                let saved = SavedSession::new(apple_id, adsid.clone(), &token, origin, now_secs());
                match session::save(&saved) {
                    Ok(()) => cbs.progress(&format!("Note: staying signed in, {}", saved.time_left(now_secs())), -1.0),
                    Err(e) => cbs.progress(&format!("Note: couldn't keep the session, so the next request signs in again: {e}"), -1.0),
                }
                return Ok(DeveloperSession::new(token, adsid, account.grandslam_client.clone(), account.anisette_generator.clone()));
            }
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

// MARK: - What Apple said
//
// ErrorHelp.swift goes by some of this wording.

// AppleIDStore.forgetPasswordIfRejected looks for LOCKED's wording. This one
// mustn't match it, since the password may well be right.
const PASSWORD_OR_ANISETTE: &str = "Apple ID sign-in failed: Apple turned down the sign-in. It answers the same way for a wrong password and when it limits sign-ins, so check your Apple ID and password. If they're right, wait a while before you try again. Too many failed tries can lock your account.";
const UNKNOWN_APPLE_ID: &str = "Apple ID sign-in failed: Apple doesn't know this Apple ID (-20970). Check the address for a typo. Your password wasn't checked, so there's no need to change it. If the address is right, Apple may have changed how apps sign in: look for an AltLoad update.";
const IDENTITIES_REFUSED: &str = "Apple ID sign-in failed: Apple refused all the sign-in data AltLoad made (-29004), before it looked at your Apple ID, so your password isn't the problem. Try again later, or try switching to another anisette server in Settings › Anisette.";
const LOCKED: &str = "Apple ID sign-in failed: Apple says this Apple ID is locked. Unlock it at iforgot.apple.com, then sign in again.";
const RATE_LIMITED: &str = "Apple ID sign-in failed: Apple is receiving too many requests from this account (429). Every try can make that last longer, so wait a while.";
const APPLE_BUSY: &str = "Apple ID sign-in failed: Apple's sign-in server is busy (503). This happens after several sign-ins in a short time. Wait about 10 minutes. Resetting anisette data won't help and makes Apple ask for a new code.";
const UNREACHABLE: &str = "Apple ID sign-in failed: AltLoad can't reach Apple's sign-in server. Check your internet connection, and that no VPN or DNS filter blocks gsa.apple.com.";
const ANDROID_SERVER: &str = "this server uses Apple's Android library, and Apple no longer lets sign-ins through those finish (-80046). Try switching to another anisette server in Settings › Anisette.";
const ONLY_ONE: &str = " Only the server picked in Settings › Anisette was tried. Choose Automatic there and AltLoad tries the others too.";

fn now_secs() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs())
}

#[derive(Debug, PartialEq)]
enum SignInFailure {
    /// -22406 and -20101: a wrong password, or Apple refusing the anisette data.
    PasswordOrAnisette,
    /// -20970: Apple has no account with this address, or doesn't like how AltLoad asked.
    UnknownAppleID,
    Locked,
    RateLimited,
    /// gsa.apple.com itself answering 503.
    AppleBusy,
    /// The first request of a sign-in, which has nothing to do with anisette, got no answer.
    Unreachable,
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
    if m.contains("failed to fetch url bag") {
        return SignInFailure::Unreachable;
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
    fn the_server_that_worked_goes_first_with_its_group() {
        let urls = vec!["https://new.ani.sidestore.io", "https://mac-ani.jkcoxson.com", "https://x.org", "https://ani.jkcoxson.com"];
        assert_eq!(in_order(urls.clone(), None), urls);
        assert_eq!(in_order(urls.clone(), Some("https://gone.org")), urls);
        assert_eq!(
            in_order(urls, Some("https://ani.jkcoxson.com")),
            ["https://ani.jkcoxson.com", "https://mac-ani.jkcoxson.com", "https://new.ani.sidestore.io", "https://x.org"]
        );
    }

    #[test]
    fn a_group_shares_an_identity_and_a_set_device_has_its_own() {
        assert_eq!(group_of("https://ani.iloader.app/"), group_of("https://new.ani.sidestore.io"));
        assert_ne!(group_of("https://ani.iloader.app"), group_of("https://ani.jkcoxson.com"));
        assert_eq!(group_of("https://x.org"), None);
        assert_eq!(folder_for("mac", Claim::Server, ""), "anisette/mac");
        assert_eq!(folder_for("x.org", Claim::CurrentMac, ""), "anisette/x.org-current");
        assert_ne!(folder_for("mac", Claim::Server, "serial=1"), folder_for("mac", Claim::Server, "serial=2"));
    }

    #[test]
    fn a_group_takes_over_the_identity_that_worked() {
        let dir = std::env::temp_dir().join(format!("altload-adopt-{}", uuid::Uuid::new_v4()));
        let rt = tokio::runtime::Builder::new_current_thread().build().unwrap();
        rt.block_on(PRIVATE_FOLDER.scope(dir.clone(), async {
            let at = |name: &str| FileStorage::new(&folder_for(name, Claim::Server, ""), None);
            at("ani3.stikstore.app").store_data(ANISETTE_STATE_KEY, b"worked").unwrap();
            at("new.ani.sidestore.io").store_data(ANISETTE_STATE_KEY, b"other").unwrap();
            adopt_identity("https://new.ani.sidestore.io", Claim::Server, Some("https://ani3.stikstore.app"));
            assert_eq!(at("mac").retrieve_data(ANISETTE_STATE_KEY).unwrap().unwrap(), b"worked");
            assert_eq!(at("ani3.stikstore.app").retrieve_data(ANISETTE_STATE_KEY).unwrap(), None);
        }));
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn a_saved_session_is_only_dropped_when_apple_refuses_it() {
        assert_eq!(judge_reopening("Developer error 1100: Your session has expired."), Reopening::Refused);
        assert_eq!(judge_reopening("Developer error 1102: age"), Reopening::Stop);
        assert_eq!(judge_reopening("HTTP status server error (503) for url (https://developerservices2.apple.com/x)"), Reopening::Stop);
        assert_eq!(judge_reopening("error sending request for url (https://ani3.stikstore.app/v3/client_info)"), Reopening::NextServer);
        assert_eq!(judge_reopening("HTTP status client error (403 Forbidden) for url (https://ani3.stikstore.app/v3/get_headers)"), Reopening::NextServer);
        assert_eq!(judge_reopening("HTTP status client error (401 Unauthorized) for url (https://developerservices2.apple.com/x)"), Reopening::Refused);
        assert_eq!(judge_reopening("Unable to find key in URL bag"), Reopening::NextServer);
    }

    #[test]
    fn servers_on_the_android_library_are_told_apart() {
        assert!(names_android("<MacBookPro13,2> <macOS;13.1;22C65> <com.apple.AuthKit/1 (com.apple.dt.Xcode/3594.4.19)>"));
        assert!(names_android("<Pixel> <Android;14;1> <x>"));
        assert!(!names_android("<Mac15,7> <macOS;27.0;26A5378j> <com.apple.AuthKit/1 (com.apple.akd/1.0)>"));
        assert!(!names_android("<MacBookPro13,3> <Mac OS X;10.12.6;16G29> <com.apple.AuthKit/1 (com.apple.akd/1.0)>"));
    }

    #[test]
    fn making_an_identity_can_be_refused() {
        assert!(provisioning_refused("Failed to provision ● Apple turned down the start provisioning request ● Auth error -1: no"));
        assert!(provisioning_refused("Failed to send end provisioning request ● HTTP status client error (403 Forbidden) for url (https://gsa.apple.com/x)"));
        assert!(!provisioning_refused("Failed to connect to provisioning socket"));
    }

    #[test]
    fn apple_out_of_reach_is_not_the_servers_fault() {
        assert_eq!(classify_failure("Failed to fetch URL Bag ● error sending request for url (https://gsa.apple.com/grandslam/GsService2/lookup)"), SignInFailure::Unreachable);
    }

    /// One at a time, also across the runtimes each request has of its own.
    #[tokio::test]
    async fn a_second_sign_in_waits_and_can_be_cancelled() {
        let cbs = Callbacks { progress: None, prompt: None, ctx: std::ptr::null_mut() };
        let first = TURN.lock().await;
        let (tx, rx) = mpsc::unbounded_channel();
        drop(tx);
        let mut rx = rx;
        rx.close();
        assert_eq!(wait_for_turn(cbs, &Arc::new(AsyncMutex::new(rx))).await.err().unwrap(), "Cancelled.");
        drop(first);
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
        let id = std::env::var("ALTLOAD_ID").unwrap_or_else(|_| format!("altload{}@example.invalid", now_secs()));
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
        AnisetteClientInfo { client_info: client_info.into(), user_agent: "akd/1.0 CFNetwork/808.1.4".into(), xcode_version: None }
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
