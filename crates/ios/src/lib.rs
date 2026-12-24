//! iOS C ABI facade over the Piik local room runtime.
//!
//! This mirrors `crates/android`, but exposes a plain C interface for the Swift
//! shell: the app owns one admitted runtime, reads its loopback entry URL, and
//! retires it on Stop. Rooms, site approval, signaling and the P2P pipeline all
//! stay inside the shared `piik-server` / `piik-native` crates.

use anyhow::{anyhow, Context, Result};
use piik_server::app::{self, Config};
use std::{
    ffi::{CStr, CString},
    panic::{catch_unwind, AssertUnwindSafe},
    path::PathBuf,
    thread::JoinHandle,
};
use tokio::sync::oneshot;

use piik_native::diagnostics::{set_runtime_environment, RuntimeEnvironment};

/// One admitted local runtime. Opaque to Swift; passed back as an opaque pointer.
struct Runtime {
    entry: String,
    trust: app::SiteTrust,
    stop: oneshot::Sender<()>,
    thread: JoinHandle<Result<()>>,
}

fn cstr_to_string(ptr: *const libc::c_char) -> Result<String> {
    anyhow::ensure!(!ptr.is_null(), "null string argument");
    // SAFETY: the caller passes a NUL-terminated C string valid for this call.
    let value = unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .context("argument is not valid UTF-8")?;
    Ok(value.to_owned())
}

/// Start the local room runtime on loopback.
///
/// # Safety
/// `data_root`, `cache_dir` and `assets_dir` must be valid NUL-terminated UTF-8
/// C strings. Returns an opaque handle, or a null pointer on startup failure.
#[no_mangle]
pub unsafe extern "C" fn piik_ios_start(
    data_root: *const libc::c_char,
    cache_dir: *const libc::c_char,
    assets_dir: *const libc::c_char,
) -> *mut std::ffi::c_void {
    let result = (|| -> Result<*mut std::ffi::c_void> {
        let data_root = PathBuf::from(cstr_to_string(data_root)?);
        let cache_dir = cstr_to_string(cache_dir)?;
        let assets = PathBuf::from(cstr_to_string(assets_dir)?);

        set_runtime_environment(RuntimeEnvironment {
            os_version: Some(std::env::var("PIIK_IOS_VERSION").unwrap_or_default()),
            device_model: Some(std::env::var("PIIK_IOS_MODEL").unwrap_or_default()),
            abi: Some(std::env::consts::ARCH.to_owned()),
            ..Default::default()
        });
        let _ = std::env::set_var("TMPDIR", &cache_dir);

        anyhow::ensure!(assets.join("index.html").is_file(), "App frontend is missing");

        let config = Config {
            data_root,
            assets,
            cloudflared: PathBuf::new(),
            open_browser: false,
            terminal_notice: None,
            website_permission_reset: None,
            window_navigation: None,
            page_player: None,
            ice_servers: piik_server::ice_servers_from_environment()?,
        };

        let trust = app::SiteTrust::default();
        let shell_trust = trust.clone();
        let (ready, started) = oneshot::channel();
        let (stop, stopped) = oneshot::channel();
        let thread = std::thread::Builder::new()
            .name("piik-app".into())
            .spawn(move || {
                let result: Result<()> = catch_unwind(AssertUnwindSafe(|| {
                    tokio::runtime::Builder::new_multi_thread()
                        .worker_threads(2)
                        .enable_all()
                        .build()?
                        .block_on(async {
                            let listener = app::listen(None).await?;
                            app::serve_with_shell(
                                listener,
                                config,
                                async {
                                    let _ = stopped.await;
                                },
                                Some(ready),
                                None,
                                shell_trust,
                            )
                            .await
                        })
                }))
                .unwrap_or_else(|_| Err(anyhow!("App runtime panicked")));
                result
            })?;

        let entry = match started.blocking_recv() {
            Ok(entry) => entry,
            Err(_) => {
                thread
                    .join()
                    .map_err(|_| anyhow!("App runtime panicked during startup"))??;
                return Err(anyhow!("App stopped before becoming ready"));
            }
        };

        Ok(Box::into_raw(Box::new(Runtime {
            entry,
            trust,
            stop,
            thread,
        })) as *mut std::ffi::c_void)
    })();

    match result {
        Ok(handle) => handle,
        Err(error) => {
            log::error!(target: "piik.ios", "startup failed: {error:#}");
            std::ptr::null_mut()
        }
    }
}

/// Loopback entry URL the WebView should load.
///
/// # Safety
/// `handle` is a value returned by [`piik_ios_start`], or null. The returned
/// string is owned by the caller and must be released with
/// [`piik_ios_free_string`].
#[no_mangle]
pub unsafe extern "C" fn piik_ios_entry_url(
    handle: *mut std::ffi::c_void,
) -> *mut libc::c_char {
    if handle.is_null() {
        return std::ptr::null_mut();
    }
    let runtime = &*(handle as *const Runtime);
    match CString::new(runtime.entry.as_str()) {
        Ok(cstring) => cstring.into_raw(),
        Err(_) => std::ptr::null_mut(),
    }
}

/// Release a string returned by [`piik_ios_entry_url`].
///
/// # Safety
/// `string` is either null or a pointer previously returned from
/// [`piik_ios_entry_url`].
#[no_mangle]
pub unsafe extern "C" fn piik_ios_free_string(string: *mut libc::c_char) {
    if !string.is_null() {
        let _ = CString::from_raw(string);
    }
}

/// Stop the runtime and join its worker thread.
///
/// # Safety
/// `handle` is a value returned by [`piik_ios_start`], or null. After this
/// call the handle must not be used again.
#[no_mangle]
pub unsafe extern "C" fn piik_ios_stop(handle: *mut std::ffi::c_void) {
    if handle.is_null() {
        return;
    }
    let runtime = Box::from_raw(handle as *mut Runtime);
    let _ = runtime.stop.send(());
    let _ = runtime.thread.join();
}
