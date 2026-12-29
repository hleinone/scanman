//! Errors from the library and sets on disk. The UI words them in its own language; these
//! messages are for logs and tests.

use std::io;
use std::path::{Path, PathBuf};

use uuid::Uuid;

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error("{}: {source}", path.display())]
    Io { path: PathBuf, source: io::Error },
    #[error("{}: not a valid set manifest: {source}", path.display())]
    Manifest { path: PathBuf, source: serde_json::Error },
    #[error("{}: no format version, so not a set made by this version of Scanman", path.display())]
    NoFormatVersion { path: PathBuf },
    #[error("{}: format version {found} is newer than this version of Scanman reads ({supported})", path.display())]
    NewerFormat { path: PathBuf, found: u64, supported: u64 },
    #[error("a set named {0} already exists")]
    SetExists(String),
    #[error("no page {0} in the set")]
    NoPage(Uuid),
    #[error("no image area {0} on the page")]
    NoFigure(String),
    #[error("an image area must be convex, on the page and not too small")]
    InvalidArea,
    #[error("{}: not a shared document, or damaged: {message}", path.display())]
    SharedDocument { path: PathBuf, message: String },
    #[error("{}: couldn't move it to the trash: {message}", path.display())]
    Trash { path: PathBuf, message: String },
}

pub type Result<T, E = Error> = std::result::Result<T, E>;

/// Adds the path to an I/O error.
pub(crate) trait IoContext<T> {
    fn at(self, path: &Path) -> Result<T>;
}

impl<T> IoContext<T> for io::Result<T> {
    fn at(self, path: &Path) -> Result<T> {
        self.map_err(|source| Error::Io { path: path.to_owned(), source })
    }
}
