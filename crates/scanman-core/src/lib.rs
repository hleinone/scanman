//! Scanman's core: the model, sets and the library on disk, and the pure text rules.
//! No UI and no image decoding here; those live in their own crates.

pub mod document_text;
pub mod geometry;
pub mod line_joining;
pub mod markdown;
pub mod text;
