//! What the application tells the UI: something changed (ask again for its view model), or
//! something went wrong (shown in the UI's language from `ErrorCode`).

use serde::Serialize;
use uuid::Uuid;

use crate::views::{ReadingView, ScannerView, SetId};

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase", tag = "type")]
pub enum Event {
    /// Sets were added, removed or renamed.
    Library,
    /// A set's name, language or page list changed.
    Set {
        set: SetId,
    },
    /// One page's text, check or status changed.
    Page {
        set: SetId,
        page: Uuid,
    },
    /// A scan added page `page`; `select` for a set's first page.
    Scanned {
        set: SetId,
        page: Uuid,
        select: bool,
    },
    Scanner(ScannerView),
    Reading(ReadingView),
    Error(AppError),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum ErrorCode {
    /// The library folder couldn't be read or written.
    Library,
    NoSet,
    NoPage,
    SetExists,
    /// Saving a set failed.
    Save,
    ScannerBusy,
    NoScanner,
    ScannerDisconnected,
    ScanFailed,
    /// Reading a page failed (image unreadable, OCR error).
    ReadFailed,
    UnsupportedLanguage,
    UnsupportedScript,
    NoDetectionModels,
    /// "Detect automatically" needs a downloaded language to choose from.
    NoDetectionLanguages,
    DownloadFailed,
    ImageFailed,
}

/// An error for the UI: a code it words in its language, the page it concerns (its number)
/// and the technical detail.
#[derive(Debug, Clone, PartialEq, Serialize, thiserror::Error)]
#[serde(rename_all = "camelCase")]
#[error("{code:?}: {detail}")]
pub struct AppError {
    pub code: ErrorCode,
    pub page: Option<usize>,
    pub detail: String,
}

impl AppError {
    pub fn new(code: ErrorCode, detail: impl ToString) -> Self {
        Self { code, page: None, detail: detail.to_string() }
    }

    pub fn on_page(mut self, number: Option<usize>) -> Self {
        self.page = number;
        self
    }
}

impl From<scanman_core::Error> for AppError {
    fn from(e: scanman_core::Error) -> Self {
        let code = match &e {
            scanman_core::Error::SetExists(_) => ErrorCode::SetExists,
            scanman_core::Error::NoPage(_) => ErrorCode::NoPage,
            _ => ErrorCode::Save,
        };
        Self::new(code, e)
    }
}

pub type AppResult<T> = Result<T, AppError>;
