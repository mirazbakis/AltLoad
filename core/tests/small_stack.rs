// The app calls the core from GCD threads, whose stack is 512 KB. Every entry point
// has to start its work there without overflowing it (an overflow aborts the test).

use altload_ffi::*;
use std::ffi::{c_char, c_void, CStr, CString};

extern "C" fn progress(_: *mut c_void, _: *const c_char, _: f64) {}
extern "C" fn prompt(_: *mut c_void, _: i32, _: *const c_char) {}

fn on_a_small_stack(work: impl FnOnce() + Send + 'static) {
    // Half of what GCD gives, to keep some room.
    std::thread::Builder::new().stack_size(256 * 1024).spawn(work).unwrap().join().unwrap();
}

/// A config that fails early and offline: no pairing file, nothing listening.
fn config() -> AltLoadInstallConfig {
    let home = std::env::temp_dir().join(format!("altload-stack-{}", std::process::id()));
    std::fs::create_dir_all(&home).unwrap();
    std::env::set_var("HOME", &home);
    let c = |s: &str| CString::new(s).unwrap().into_raw() as *const c_char;
    let endpoints = Box::leak(Box::new([AltLoadEndpoint {
        host: c("127.0.0.1"),
        port: 9,
        identifier: std::ptr::null(),
        auth_tag: std::ptr::null(),
    }]));
    AltLoadInstallConfig {
        apple_id: c("test@example.invalid"),
        password: c("x"),
        anisette_url: c("https://127.0.0.1:9"),
        pairing_file_path: c(home.join("none.plist").to_str().unwrap()),
        host_name: c("AltLoad"),
        endpoints: endpoints.as_ptr(),
        endpoint_count: 1,
        ipa_path: c(home.join("none.ipa").to_str().unwrap()),
        device_name: c("x"),
        machine_name: c("x"),
        server_id: c("x"),
        capabilities: c(""),
        extensions_mode: 0,
    }
}

#[test]
fn install() {
    on_a_small_stack(|| unsafe {
        let session = altload_install_session_new();
        let mut out: AltLoadInstallResult = std::mem::zeroed();
        let code = altload_install_session_run(session, &config(), Some(progress), Some(prompt), std::ptr::null_mut(), &mut out);
        assert_eq!(code, 1);
        assert!(!CStr::from_ptr(out.error).to_bytes().is_empty());
        altload_install_result_free(&mut out);
        altload_install_session_free(session);
    });
}

#[test]
fn renew() {
    on_a_small_stack(|| unsafe {
        let session = altload_install_session_new();
        let mut out = std::ptr::null_mut();
        let request = CString::new(r#"{"bundleIds":["com.x"]}"#).unwrap();
        let code = altload_renew_profiles_run(session, &config(), request.as_ptr(), Some(progress), Some(prompt), std::ptr::null_mut(), &mut out);
        assert_eq!(code, 1);
        altload_string_free(out);
        altload_install_session_free(session);
    });
}

#[test]
fn account() {
    on_a_small_stack(|| unsafe {
        let session = altload_install_session_new();
        let config = config();
        let mut out = std::ptr::null_mut();
        let request = CString::new(r#"{"op":"overview"}"#).unwrap();
        let code = altload_account_session_run(
            session, config.apple_id, config.password, config.anisette_url, request.as_ptr(),
            Some(progress), Some(prompt), std::ptr::null_mut(), &mut out,
        );
        assert_eq!(code, 1);
        altload_string_free(out);
        altload_install_session_free(session);
    });
}

#[test]
fn device_op() {
    extern "C" {
        fn altload_device_run(
            config: *const AltLoadInstallConfig,
            request: *const c_char,
            progress: AltLoadProgressCb,
            ctx: *mut c_void,
            out: *mut *mut c_char,
        ) -> i32;
    }
    on_a_small_stack(|| unsafe {
        let mut out = std::ptr::null_mut();
        let request = CString::new(r#"{"op":"list_apps"}"#).unwrap();
        let code = altload_device_run(&config(), request.as_ptr(), Some(progress), std::ptr::null_mut(), &mut out);
        assert_eq!(code, 1);
        altload_string_free(out);
    });
}

#[test]
fn keep_tunnel() {
    on_a_small_stack(|| unsafe {
        let mut error = std::ptr::null_mut();
        assert_eq!(altload_keep_tunnel(&config(), &mut error), 1);
        altload_string_free(error);
        assert!(!altload_tunnel_is_kept(config().pairing_file_path));
        altload_drop_tunnel();
    });
}

/// A pairing nobody answers has to end when it's cancelled, and the next one has to start.
#[test]
fn pairing_can_be_cancelled() {
    for _ in 0..2 {
        let waiting = std::thread::spawn(|| unsafe {
            let c = |s: &str| CString::new(s).unwrap();
            let (bind, name, model, out) = (c("127.0.0.1"), c("AltLoad"), c("Mac17,7"), c("/nonexistent/x.plist"));
            let mut result: AltLoadResult = std::mem::zeroed();
            let code = altload_run_host(
                bind.as_ptr(), 0, name.as_ptr(), model.as_ptr(), out.as_ptr(), None, None, std::ptr::null_mut(), &mut result,
            );
            let error = CStr::from_ptr(result.error).to_string_lossy().into_owned();
            altload_result_free(&mut result);
            (code, error)
        });
        std::thread::sleep(std::time::Duration::from_millis(400));
        altload_cancel_host();
        assert_eq!(waiting.join().unwrap(), (1, "Cancelled.".to_string()));
    }
}
