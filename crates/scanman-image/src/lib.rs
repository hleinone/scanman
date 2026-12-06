//! Scanman's page images: loading (PNG, JPEG, TIFF) upright, quarter turns that keep the
//! resolution, thumbnails with a cache, and the pixel measurements of the page check (ink at
//! the edges, dark share, tilt), and the emphasis seen in recognized text.

pub mod areas;
pub mod emphasis;
pub mod figure;
pub mod file;
pub mod measure;
pub mod page;
pub mod thumbnail;

pub use areas::{detect_figures, photo_quad};
pub use figure::figure_image;
pub use file::{Error, Result, dimensions, dpi, load, rotate_file, write_png};
pub use measure::{grayscale, measurements, tilt_degrees};
pub use page::{fit_page, straighten};
pub use thumbnail::{ThumbnailCache, jpeg};
