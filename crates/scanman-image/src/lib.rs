//! Scanman's page images: loading (PNG, JPEG, TIFF) upright, quarter turns that keep the
//! resolution, thumbnails with a cache, and the pixel measurements of the page check (ink at
//! the edges, dark share, tilt).

pub mod file;
pub mod measure;
pub mod thumbnail;

pub use file::{Error, Result, dpi, load, rotate_file, write_png};
pub use measure::{grayscale, measurements, tilt_degrees};
pub use thumbnail::ThumbnailCache;
