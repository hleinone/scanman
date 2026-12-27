//! New versions of the application: looks for one, downloads it when asked and installs it.
//!
//! The newest release on GitHub has a `latest.json` (scripts/update-manifest.mjs), which names
//! its version, its downloads and their signatures. The key they are signed with is Scanman's
//! own; `plugins.updater.pubkey` in tauri.conf.json is its public half, and a download without
//! a right signature, or signed for another version than the one named, is refused.
//!
//! Nothing is downloaded before the user says so (`install_update`). Scanman looks for a new
//! version by itself at most once a day, unless that's off in Settings.

use std::sync::{Mutex, MutexGuard};
use std::time::Duration;

use jiff::Timestamp;
use scanman_app::{App, AppError, AppResult, ErrorCode};
use serde::Serialize;
use tauri::{AppHandle, Emitter, Manager, State};
use tauri_plugin_updater::{Update, UpdaterExt};

/// How long the server has to answer whether there's a new version.
const CHECK_TIMEOUT: Duration = Duration::from_secs(30);

/// How a download is going, for the UI.
const PROGRESS_EVENT: &str = "scanman-update";

/// The new version found, and how to stop its download.
#[derive(Default)]
pub struct Updates(Mutex<Found>);

#[derive(Default)]
struct Found {
    update: Option<Update>,
    cancel: Option<Box<dyn Fn() + Send>>,
}

impl Updates {
    fn lock(&self) -> MutexGuard<'_, Found> {
        self.0.lock().unwrap_or_else(|e| e.into_inner())
    }
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct UpdateView {
    version: String,
}

/// Bytes downloaded, of `total` when the server says.
#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct Progress {
    done: u64,
    total: Option<u64>,
}

fn failed(e: impl ToString) -> AppError {
    AppError::new(ErrorCode::UpdateFailed, e)
}

/// Asks GitHub for the newest version; none when this is it.
async fn look(handle: &AppHandle) -> AppResult<Option<UpdateView>> {
    let error = |e: tauri_plugin_updater::Error| AppError::new(ErrorCode::UpdateCheck, e);
    // On Windows installing ends this process at once, without its usual end. The installer
    // then starts the new version itself (windows/installer-hooks.nsh), not the plugin's way.
    let exiting = handle.clone();
    let builder =
        handle.updater_builder().timeout(CHECK_TIMEOUT).restart_after_install(false).on_before_exit(move || {
            exiting.state::<App>().flush_drafts();
            exiting.cleanup_before_exit();
        });
    let update = builder.build().map_err(error)?.check().await.map_err(error)?;
    handle.state::<App>().updates_checked(Timestamp::now());
    let view = update.as_ref().map(|u| UpdateView { version: u.version.clone() });
    handle.state::<Updates>().lock().update = update;
    Ok(view)
}

/// Check for Updates….
#[tauri::command]
pub async fn check_update(handle: AppHandle) -> AppResult<Option<UpdateView>> {
    look(&handle).await
}

/// Looks for a new version without being asked, when it's allowed and time to. Says nothing of
/// failing, such as when there's no connection: it's tried again later. Not while developing.
#[tauri::command]
pub async fn check_update_daily(handle: AppHandle) -> Option<UpdateView> {
    if cfg!(debug_assertions) || !handle.state::<App>().update_check_due(Timestamp::now()) {
        return None;
    }
    look(&handle).await.unwrap_or_else(|e| {
        eprintln!("couldn't look for a new version: {e}");
        None
    })
}

/// Downloads the new version found, checks its signature, puts it in this one's place and
/// starts it. False when the download was cancelled.
#[tauri::command]
pub async fn install_update(handle: AppHandle) -> AppResult<bool> {
    let not_busy = || match handle.state::<App>().is_busy() {
        true => Err(AppError::new(ErrorCode::UpdateBusy, "")),
        false => Ok(()),
    };
    not_busy()?;
    let update = handle.state::<Updates>().lock().update.clone().ok_or_else(|| failed("no new version was found"))?;

    let (downloading, to) = (update.clone(), handle.clone());
    let download = tauri::async_runtime::spawn(async move {
        let (mut done, mut shown) = (0, None);
        let progress = |bytes: usize, total: Option<u64>| {
            done += bytes as u64;
            // Once for each percent, or each megabyte when the size isn't known.
            let step = total.filter(|t| *t > 0).map_or(done / 1_000_000, |t| 100 * done / t);
            if shown != Some(step) {
                shown = Some(step);
                _ = to.emit(PROGRESS_EVENT, Progress { done, total });
            }
        };
        downloading.download(progress, || {}).await
    });
    let abort = download.inner().abort_handle();
    handle.state::<Updates>().lock().cancel = Some(Box::new(move || abort.abort()));
    let downloaded = download.await;
    handle.state::<Updates>().lock().cancel = None;
    let bytes = match downloaded {
        Ok(bytes) => bytes.map_err(failed)?,
        Err(tauri::Error::JoinError(e)) if e.is_cancelled() => return Ok(false),
        Err(e) => return Err(failed(e)),
    };

    not_busy()?;
    // On Windows this doesn't come back: the installer has taken over.
    tauri::async_runtime::spawn_blocking(move || update.install(bytes)).await.map_err(failed)?.map_err(failed)?;
    handle.request_restart();
    Ok(true)
}

/// Stops the new version's download.
#[tauri::command]
pub fn cancel_update(updates: State<'_, Updates>) {
    if let Some(cancel) = &updates.lock().cancel {
        cancel();
    }
}

#[tauri::command]
pub async fn check_updates(app: State<'_, App>) -> AppResult<bool> {
    Ok(app.check_updates())
}

#[tauri::command]
pub async fn set_check_updates(app: State<'_, App>, check: bool) -> AppResult<()> {
    app.set_check_updates(check);
    Ok(())
}
