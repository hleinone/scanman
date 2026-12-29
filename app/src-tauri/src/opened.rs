//! Shared documents (`.scanman` files) opened from the file manager: macOS tells of them with an
//! event, Windows and Linux in the arguments of the application, or of its second copy. They may
//! come before the window is there, so they wait here until the UI takes them.

use std::path::{Path, PathBuf};
use std::sync::Mutex;

use scanman_core::shared::is_shared_document;
use tauri::{AppHandle, Emitter, Manager};

#[derive(Default)]
pub struct OpenedFiles(Mutex<Vec<PathBuf>>);

impl OpenedFiles {
    pub fn take(&self) -> Vec<PathBuf> {
        std::mem::take(&mut self.0.lock().unwrap_or_else(|e| e.into_inner()))
    }
}

/// Keeps the shared documents among `paths` for the UI and tells it there are some.
pub fn opened(app: &AppHandle, paths: impl IntoIterator<Item = PathBuf>) {
    let documents: Vec<PathBuf> = paths.into_iter().filter(|p| is_shared_document(p)).collect();
    if documents.is_empty() {
        return;
    }
    app.state::<OpenedFiles>().0.lock().unwrap_or_else(|e| e.into_inner()).extend(documents);
    _ = app.emit("scanman-opened", ());
}

/// The files among a started application's arguments, the first of which is the application;
/// `cwd` is where it was started.
pub fn in_arguments(arguments: impl IntoIterator<Item = PathBuf>, cwd: &Path) -> Vec<PathBuf> {
    arguments.into_iter().skip(1).map(|a| cwd.join(a)).collect()
}
