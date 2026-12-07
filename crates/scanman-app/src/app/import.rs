//! Image files added as pages (Import Images…, or dropped on the window): copied into the set,
//! then checked and read like scans. PNG, JPEG and TIFF are taken as they are; on macOS HEIC
//! is turned into JPEG first (with `sips`). Their resolution is the file's own, or 300 dpi
//! for reading when it has none. PDFs and other files are left out and named in an error.

use std::collections::BTreeSet;
use std::path::{Path, PathBuf};

use scanman_core::set::Transfer;
use uuid::Uuid;

use super::{App, Job};
use crate::events::{AppError, AppResult, ErrorCode, Event};

/// The extensions taken as they are.
const READY: &[&str] = &["png", "jpg", "jpeg", "tif", "tiff"];

impl App {
    /// Adds the images in `paths` as pages, in that order, at index `at` in the page list
    /// (the end when none). Returns the new pages. Files that aren't images it can use are
    /// skipped and named in an `ImportUnsupported` error event.
    pub fn import_images(&self, set: &str, paths: &[PathBuf], at: Option<usize>) -> AppResult<Vec<Uuid>> {
        let scratch = std::env::temp_dir().join(format!("scanman-import-{}", Uuid::new_v4()));
        let mut usable = Vec::new();
        let mut skipped = Vec::new();
        for path in paths {
            match usable_image(path, &scratch) {
                Some(p) => usable.push(p),
                None => skipped.push(
                    path.file_name().map_or_else(|| path.display().to_string(), |n| n.to_string_lossy().into_owned()),
                ),
            }
        }
        let added = self.add_imported(set, &usable, at);
        _ = std::fs::remove_dir_all(&scratch);
        if !skipped.is_empty() {
            self.emit(Event::Error(AppError::new(ErrorCode::ImportUnsupported, skipped.join(", "))));
        }
        let added = added?;
        if let Some(&first) = added.first() {
            self.emit(Event::Set { set: set.to_owned() });
            for &page in &added {
                self.emit(Event::Page { set: set.to_owned(), page });
            }
            self.emit(Event::Scanned { set: set.to_owned(), page: first, select: true });
        }
        Ok(added)
    }

    fn add_imported(&self, set: &str, paths: &[PathBuf], at: Option<usize>) -> AppResult<Vec<Uuid>> {
        // Copied next to the pages first, without the lock (large files take a while); then
        // each is only renamed into place.
        let pages = self.lock().set(set)?.pages_folder();
        std::fs::create_dir_all(&pages).map_err(|e| AppError::new(ErrorCode::Library, e))?;
        let mut copies = Vec::new();
        for path in paths {
            let ext = path.extension().map(|e| e.to_string_lossy().to_lowercase()).unwrap_or_default();
            let copy = pages.join(format!(".import-{}.{ext}", Uuid::new_v4()));
            if let Err(e) = std::fs::copy(path, &copy) {
                copies.iter().for_each(|c| _ = std::fs::remove_file(c));
                return Err(AppError::new(ErrorCode::Library, format!("{}: {e}", path.display())));
            }
            copies.push(copy);
        }
        let result = self.add_copies(set, &copies, at);
        // Any not taken in (an error on the way) go.
        copies.iter().filter(|c| c.exists()).for_each(|c| _ = std::fs::remove_file(c));
        result
    }

    fn add_copies(&self, set: &str, paths: &[PathBuf], at: Option<usize>) -> AppResult<Vec<Uuid>> {
        let mut state = self.lock();
        let s = state.set_mut(set)?;
        let before = s.pages().len();
        let mut added = Vec::new();
        for path in paths {
            added.push(s.add_page(path, Transfer::Move)?);
        }
        if let Some(at) = at.filter(|&at| at < before) {
            s.move_pages(&(before..before + added.len()).collect::<BTreeSet<_>>(), at)?;
        }
        let set_id = set.to_owned();
        for &page in &added {
            state.enqueue(Job { set: set_id.clone(), page });
        }
        self.shared.work.notify_all();
        self.emit_reading(&state);
        Ok(added)
    }
}

/// `path` as a file a page can be made from: itself when it's an image that can be read, a
/// JPEG made from it in `scratch` for HEIC on macOS, else none.
fn usable_image(path: &Path, scratch: &Path) -> Option<PathBuf> {
    let ext = path.extension()?.to_string_lossy().to_lowercase();
    if READY.contains(&ext.as_str()) {
        return scanman_image::dimensions(path).is_ok().then(|| path.to_owned());
    }
    if cfg!(target_os = "macos") && matches!(ext.as_str(), "heic" | "heif") {
        std::fs::create_dir_all(scratch).ok()?;
        let stem = path.file_stem()?.to_string_lossy();
        let out = scratch.join(format!("{stem}-{}.jpg", Uuid::new_v4()));
        let converted = std::process::Command::new("/usr/bin/sips")
            .args(["-s", "format", "jpeg", "-s", "formatOptions", "best"])
            .arg(path)
            .arg("--out")
            .arg(&out)
            .output()
            .ok()?;
        return (converted.status.success() && scanman_image::dimensions(&out).is_ok()).then_some(out);
    }
    None
}
