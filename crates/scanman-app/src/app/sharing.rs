//! Handing a document to someone who goes on editing it: written as one file
//! (`scanman_core::shared`), and such a file taken into the library. A document keeps its id on
//! the way, so when it comes back it's known to be the one already here, and the user chooses
//! whether it takes that one's place.

use std::path::{Path, PathBuf};

use jiff::Timestamp;
use scanman_core::{SharedDocument, shared};
use serde::{Deserialize, Serialize};

use super::{App, set_id};
use crate::events::{AppError, AppResult, ErrorCode, Event};
use crate::views::SetId;

/// What's done with a shared document that is in the library already.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum IfThere {
    /// It takes the place of the one here, which goes to the Trash.
    Replace,
    /// It becomes a document of its own.
    KeepBoth,
}

/// What came of importing a shared document.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase", rename_all_fields = "camelCase", tag = "kind")]
pub enum ImportedShared {
    /// It's in the library, as set `set`.
    Imported { set: SetId },
    /// Another version of it is in the library, called `name`: nothing was done yet. When each
    /// was last changed, if known.
    There { name: String, changed_here: Option<Timestamp>, changed_in_file: Option<Timestamp> },
}

/// A folder removed in the end unless it was moved away.
struct Incoming(PathBuf);

impl Drop for Incoming {
    fn drop(&mut self) {
        _ = std::fs::remove_dir_all(&self.0);
    }
}

impl App {
    /// Writes set `set`, with its images and all that's been done to it, as the file `to`.
    pub fn share_set(&self, set: &str, to: &Path) -> AppResult<()> {
        self.flush_drafts();
        let (manifest, folder, changed) = {
            let state = self.lock();
            let s = state.set(set)?;
            (s.manifest().clone(), s.folder().to_owned(), s.changed())
        };
        // Without the lock: hundreds of megabytes take a while.
        shared::write(&manifest, &folder, changed, to).map_err(|e| AppError::new(ErrorCode::ShareFailed, e))
    }

    /// Takes the shared document in file `path` into the library. When it's there already and
    /// differs, `if_there` says what to do; without it nothing is done and the answer is
    /// `There`. `untitled` names one without a name.
    pub fn import_shared(&self, path: &Path, if_there: Option<IfThere>, untitled: &str) -> AppResult<ImportedShared> {
        self.flush_drafts();
        let mut document = SharedDocument::open(path)?;
        let incoming = {
            let mut state = self.lock();
            if let Some(here) = state.library.set_by_id_mut(document.manifest().id) {
                here.check_images();
                if here.missing_images().is_empty() && here.has_same_contents(document.manifest()) {
                    return Ok(ImportedShared::Imported { set: set_id(here) });
                }
                match if_there {
                    None => {
                        return Ok(ImportedShared::There {
                            name: here.name().to_owned(),
                            changed_here: here.changed(),
                            changed_in_file: document.changed(),
                        });
                    }
                    Some(IfThere::Replace) => {}
                    Some(IfThere::KeepBoth) => document.make_copy(),
                }
            }
            Incoming(state.library.incoming_folder())
        };
        document.unpack(&incoming.0)?;
        for page in &document.manifest().pages {
            let image = incoming.0.join(scanman_core::set::PAGES_FOLDER).join(&page.file_name);
            if image.exists() {
                scanman_image::dimensions(&image).map_err(|e| AppError::new(ErrorCode::SharedDocument, e))?;
            }
        }
        let mut state = self.lock();
        let id = document.manifest().id;
        let replaces = state.library.set_by_id(id).is_some();
        let added = state.library.add_shared(&incoming.0, document.changed(), untitled).map(|s| set_id(s));
        // Also when it failed half way: the old one is gone then.
        if replaces && (added.is_ok() || state.library.set_by_id(id).is_none()) {
            self.forget_set(&mut state, &id.to_string());
        }
        drop(state);
        self.emit(Event::Library);
        Ok(ImportedShared::Imported { set: added? })
    }
}
