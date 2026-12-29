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
    /// The set's document changed other than by typing in it: a page break set, or pages
    /// added, moved or read again.
    Document {
        set: SetId,
    },
    /// A scan added page `page`; `select` for a set's first page.
    Scanned {
        set: SetId,
        page: Uuid,
        select: bool,
    },
    /// Claude has written `chars` characters of page `page`'s text so far.
    Improving {
        set: SetId,
        page: Uuid,
        chars: usize,
    },
    /// Pages of a PDF being imported: `done` of its `total` are drawn. No total: none is any
    /// more.
    Importing {
        done: usize,
        total: usize,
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
    /// The scanner didn't answer in time: opening a session or a scan timed out.
    ScannerNoAnswer,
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
    /// AI assist: no API key saved.
    AiNoKey,
    /// The page was turned, rescanned or its area changed while Claude read it.
    AiPageChanged,
    /// The key was rejected (401).
    AiInvalidKey,
    /// The key may not do this (403).
    AiForbidden,
    AiRateLimited,
    /// The API's spend limit is reached or its credit used up.
    AiSpendLimit,
    AiOverloaded,
    /// Another HTTP error from the API; the detail has the status and message.
    AiApi,
    AiConnection,
    /// Claude declined; the detail is the refusal category (may be empty).
    AiRefused,
    AiTooLong,
    AiBadResponse,
    AiCancelled,
    /// The keyring couldn't be used.
    AiKeyring,
    /// No such image area, or one that isn't usable (not convex, off the page, too small).
    NoArea,
    /// Spelling isn't there for the text's language, or the spelling helper failed.
    Spelling,
    /// An export couldn't be written; the detail says what failed.
    ExportFailed,
    /// Files that can't be added as pages (not PNG, JPEG, TIFF, HEIC or PDF, damaged, or a PDF with
    /// a password); the detail names them.
    ImportUnsupported,
    /// A document couldn't be written as a file to share; the detail says what failed.
    ShareFailed,
    /// The file isn't a shared document, or is damaged.
    SharedDocument,
    /// The shared document is from a newer version of Scanman.
    SharedNewer,
    /// Looking for a new version failed: no connection, or an answer that makes no sense.
    UpdateCheck,
    /// The new version couldn't be downloaded, its signature is wrong, or it couldn't be put in
    /// place.
    UpdateFailed,
    /// A scan or Claude's reading is under way: not the time to restart.
    UpdateBusy,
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

impl From<scanman_ai::AiError> for AppError {
    fn from(e: scanman_ai::AiError) -> Self {
        use scanman_ai::AiError as E;
        let message = |m: &Option<String>| m.clone().unwrap_or_default();
        match &e {
            E::NoKey => Self::new(ErrorCode::AiNoKey, ""),
            E::InvalidKey(m) => Self::new(ErrorCode::AiInvalidKey, message(m)),
            E::Forbidden(m) => Self::new(ErrorCode::AiForbidden, message(m)),
            E::RateLimited { message: m, .. } => Self::new(ErrorCode::AiRateLimited, message(m)),
            E::SpendLimit(m) => Self::new(ErrorCode::AiSpendLimit, message(m)),
            E::Overloaded(m) => Self::new(ErrorCode::AiOverloaded, message(m)),
            E::Api { .. } => Self::new(ErrorCode::AiApi, &e),
            E::Connection(m) => Self::new(ErrorCode::AiConnection, m),
            E::Refused { category } => Self::new(ErrorCode::AiRefused, category.clone().unwrap_or_default()),
            E::TooLong => Self::new(ErrorCode::AiTooLong, ""),
            E::BadResponse(m) => Self::new(ErrorCode::AiBadResponse, m),
            E::Cancelled => Self::new(ErrorCode::AiCancelled, ""),
            E::Keyring(m) => Self::new(ErrorCode::AiKeyring, m),
            E::Image(m) => Self::new(ErrorCode::ImageFailed, m),
        }
    }
}

impl From<scanman_core::Error> for AppError {
    fn from(e: scanman_core::Error) -> Self {
        let code = match &e {
            scanman_core::Error::SetExists(_) => ErrorCode::SetExists,
            scanman_core::Error::NoPage(_) => ErrorCode::NoPage,
            scanman_core::Error::SharedDocument { .. }
            | scanman_core::Error::Manifest { .. }
            | scanman_core::Error::NoFormatVersion { .. } => ErrorCode::SharedDocument,
            scanman_core::Error::NewerFormat { .. } => ErrorCode::SharedNewer,
            scanman_core::Error::NoFigure(_) | scanman_core::Error::InvalidArea => ErrorCode::NoArea,
            _ => ErrorCode::Save,
        };
        Self::new(code, e)
    }
}

pub type AppResult<T> = Result<T, AppError>;
