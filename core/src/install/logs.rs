// Tools › Live Logs: what apps write while they run, read over the tunnel.

use super::*;

use idevice::os_trace_relay::{LogLevel, OsTraceLog, OsTraceRelayClient};
use idevice::RsdService;

static RUNNING: AtomicBool = AtomicBool::new(false);
/// Lines handed over at once. iOS can write thousands a second; the rest is only counted.
const BATCH: usize = 150;
/// Lines that wait to be handed over.
const WAITING: usize = 2000;

/// Ends a running {"op":"watch_logs"}.
#[no_mangle]
pub extern "C" fn altload_logs_stop() {
    RUNNING.store(false, Ordering::SeqCst);
}

/// The process a line is from, by its executable's name.
fn process(log: &OsTraceLog) -> &str {
    log.filename.rsplit('/').next().unwrap_or_default()
}

fn level(level: LogLevel) -> &'static str {
    match level {
        LogLevel::Notice => "notice",
        LogLevel::Info => "info",
        LogLevel::Debug => "debug",
        LogLevel::Error => "error",
        LogLevel::Fault => "fault",
    }
}

fn row(log: &OsTraceLog) -> serde_json::Value {
    serde_json::json!({
        "time": log.timestamp.and_utc().timestamp(),
        "process": process(log),
        "level": level(log.level),
        "category": log.label.as_ref().map(|l| format!("{} {}", l.subsystem, l.category)).unwrap_or_default(),
        "text": log.message.chars().take(4000).collect::<String>(),
    })
}

/// Reports lines through the progress callback, as {"lines":[…],"missed":n}, until
/// `altload_logs_stop`. `wanted` holds process names; empty for every process.
pub(super) async fn watch(adapter: &mut AdapterHandle, handshake: &mut RsdHandshake, wanted: Vec<String>, cbs: Callbacks) -> Result<(), String> {
    RUNNING.store(true, Ordering::SeqCst);
    let client = OsTraceRelayClient::connect_rsd(adapter, handshake).await.map_err(|e| err("Couldn't open the logs", e))?;
    let mut receiver = client.start_trace(None).await.map_err(|e| err("iOS didn't start the logs", e))?;
    let missed = Arc::new(std::sync::atomic::AtomicUsize::new(0));
    let (tx, mut rx) = mpsc::channel(WAITING);
    let dropped = missed.clone();
    // Reading can't be interrupted halfway through a line, so it has a task of its own.
    let reading = tokio::spawn(async move {
        let mut failures = 0;
        loop {
            match receiver.next().await {
                Ok(log) => {
                    failures = 0;
                    if (wanted.is_empty() || wanted.iter().any(|w| w == process(&log))) && tx.try_send(row(&log)).is_err() {
                        if tx.is_closed() {
                            return None;
                        }
                        dropped.fetch_add(1, Ordering::Relaxed);
                    }
                }
                // A line in a form this doesn't know; the next one may be fine.
                Err(idevice::IdeviceError::UnexpectedResponse(_)) if failures < 20 => failures += 1,
                Err(e) => return Some(e.to_string()),
            }
        }
    });
    cbs.progress("{\"lines\":[],\"missed\":0}", -1.0);
    while RUNNING.load(Ordering::SeqCst) && !reading.is_finished() {
        tokio::time::sleep(Duration::from_millis(250)).await;
        let mut lines = Vec::new();
        while let Ok(line) = rx.try_recv() {
            lines.push(line);
            if lines.len() == BATCH {
                break;
            }
        }
        let missed = missed.swap(0, Ordering::Relaxed);
        if !lines.is_empty() || missed > 0 {
            cbs.progress(&serde_json::json!({ "lines": lines, "missed": missed }).to_string(), -1.0);
        }
    }
    if !RUNNING.swap(false, Ordering::SeqCst) {
        reading.abort();
        return Ok(());
    }
    let why = reading.await.ok().flatten().unwrap_or_else(|| "the connection ended".into());
    Err(err("The logs stopped", why))
}
