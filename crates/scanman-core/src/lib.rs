//! Scanman's core: the model, sets and the library on disk, and the pure text rules.
//! No UI and no image decoding here; those live in their own crates.

pub mod autosave;
pub mod bin;
pub mod details;
pub mod document_date;
pub mod document_file;
pub mod document_text;
pub mod error;
pub mod figures;
pub mod gaps;
pub mod geometry;
pub mod headings;
pub mod language;
pub mod library;
pub mod line_joining;
pub mod manifest;
pub mod markdown;
pub mod metadata;
pub mod model;
pub mod page_breaks;
pub mod page_check;
pub mod recognized_text;
pub mod scan_places;
pub mod scan_rows;
pub mod set;
pub mod set_figures;
pub mod tables;
pub mod text;

pub use document_file::DocumentFile;
pub use error::{Error, Result};
pub use language::TextLanguage;
pub use library::Library;
pub use manifest::SetManifest;
pub use model::{Figure, Page, PageCheck, TextLine};
pub use set::DocumentSet;
