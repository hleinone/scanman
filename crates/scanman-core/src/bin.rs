//! Where removed pages, replaced scans and deleted sets go: the Trash (macOS), the Recycle
//! Bin (Windows) or the desktop's trash (Linux), so a mistake can be undone there.

use std::fmt::Debug;
use std::path::Path;

use crate::error::{Error, IoContext, Result};

pub trait Bin: Debug + Send + Sync {
    /// Moves the file or folder at `path` out of the way, recoverably.
    fn discard(&self, path: &Path) -> Result<()>;
}

/// The operating system's trash.
#[derive(Debug, Default, Clone, Copy)]
pub struct SystemTrash;

impl Bin for SystemTrash {
    fn discard(&self, path: &Path) -> Result<()> {
        trash::delete(path).map_err(|e| Error::Trash { path: path.to_owned(), message: e.to_string() })
    }
}

/// A plain folder used as the bin: for tests, and for machines without a trash.
#[derive(Debug, Clone)]
pub struct FolderBin(pub std::path::PathBuf);

impl Bin for FolderBin {
    fn discard(&self, path: &Path) -> Result<()> {
        std::fs::create_dir_all(&self.0).at(&self.0)?;
        let name = path.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
        let mut target = self.0.join(&name);
        let mut n = 2;
        while target.exists() {
            target = self.0.join(format!("{name} {n}"));
            n += 1;
        }
        std::fs::rename(path, &target).at(path)
    }
}
