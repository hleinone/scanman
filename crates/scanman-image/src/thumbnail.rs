//! Small JPEG thumbnails for the page list, of the page's rectangle on the scan, cached in
//! memory by page id, image version and rectangle, so a turned, rescanned or recropped page
//! gets a new one and an unchanged one isn't decoded again.

use std::collections::VecDeque;
use std::path::Path;
use std::sync::{Arc, Mutex};

use image::DynamicImage;
use image::codecs::jpeg::JpegEncoder;
use scanman_core::geometry::PageRect;
use uuid::Uuid;

use crate::file::{Error, Result, load};
use crate::page::straighten;

/// Page, image version, longest side, and the page's rectangle in millionths.
type Key = (Uuid, u32, u32, [i64; 5]);

fn rect_key(r: PageRect) -> [i64; 5] {
    [r.x, r.y, r.width, r.height, r.angle].map(|v| (v * 1e6).round() as i64)
}

/// Most recently used first; at most `capacity` entries.
#[derive(Debug)]
pub struct ThumbnailCache {
    capacity: usize,
    entries: Mutex<VecDeque<(Key, Arc<Vec<u8>>)>>,
}

impl Default for ThumbnailCache {
    fn default() -> Self {
        Self::new(400)
    }
}

impl ThumbnailCache {
    pub fn new(capacity: usize) -> Self {
        Self { capacity: capacity.max(1), entries: Mutex::new(VecDeque::new()) }
    }

    /// The thumbnail of the `rect` part of page `page` at image version `version`, at most
    /// `max_side` pixels on its longest side, made from `path` when not cached. Decoding
    /// happens outside the lock, so several thumbnails can be made at once.
    pub fn get(&self, page: Uuid, version: u32, rect: PageRect, max_side: u32, path: &Path) -> Result<Arc<Vec<u8>>> {
        let key = (page, version, max_side, rect_key(rect));
        if let Some(hit) = self.lookup(key) {
            return Ok(hit);
        }
        let jpeg = Arc::new(thumbnail_jpeg(&straighten(&load(path)?, rect), max_side, path)?);
        let mut entries = self.entries.lock().unwrap();
        // Older versions and other rectangles of the same page are of no use any more.
        entries.retain(|((p, v, _, r), _)| *p != page || (*v >= version && *r == key.3));
        entries.push_front((key, jpeg.clone()));
        entries.truncate(self.capacity);
        Ok(jpeg)
    }

    pub fn len(&self) -> usize {
        self.entries.lock().unwrap().len()
    }

    pub fn is_empty(&self) -> bool {
        self.len() == 0
    }

    fn lookup(&self, key: Key) -> Option<Arc<Vec<u8>>> {
        let mut entries = self.entries.lock().unwrap();
        let at = entries.iter().position(|(k, _)| *k == key)?;
        let entry = entries.remove(at)?;
        let value = entry.1.clone();
        entries.push_front(entry);
        Some(value)
    }
}

/// The image scaled down (never up) to `max_side`, as a JPEG.
pub fn thumbnail_jpeg(image: &DynamicImage, max_side: u32, path: &Path) -> Result<Vec<u8>> {
    let small =
        if image.width().max(image.height()) > max_side { image.thumbnail(max_side, max_side) } else { image.clone() };
    jpeg(&small, 82, path)
}

/// The image as a JPEG of `quality` (1–100): grey stays grey. `path`: the file it came from,
/// for the error.
pub fn jpeg(image: &DynamicImage, quality: u8, path: &Path) -> Result<Vec<u8>> {
    let converted;
    let image = match image {
        DynamicImage::ImageLuma8(_) | DynamicImage::ImageRgb8(_) => image,
        other if other.color().has_color() => {
            converted = DynamicImage::ImageRgb8(other.to_rgb8());
            &converted
        }
        other => {
            converted = DynamicImage::ImageLuma8(other.to_luma8());
            &converted
        }
    };
    let mut bytes = Vec::new();
    JpegEncoder::new_with_quality(&mut bytes, quality)
        .encode_image(image)
        .map_err(|e| Error::Encode { path: path.to_owned(), message: e.to_string() })?;
    Ok(bytes)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::file::write_png;
    use image::{GrayImage, Luma};

    #[test]
    fn thumbnails_are_cached_by_page_and_version() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("p.png");
        write_png(&DynamicImage::ImageLuma8(GrayImage::from_pixel(600, 800, Luma([240]))), &path, Some(300.0)).unwrap();
        let cache = ThumbnailCache::new(2);
        let page = Uuid::new_v4();
        let first = cache.get(page, 0, PageRect::FULL, 200, &path).unwrap();
        let thumb = image::load_from_memory(&first).unwrap();
        assert_eq!((thumb.width(), thumb.height()), (150, 200));

        // Cached: served even with the file gone.
        std::fs::remove_file(&path).unwrap();
        assert!(Arc::ptr_eq(&first, &cache.get(page, 0, PageRect::FULL, 200, &path).unwrap()));
        // A new image version isn't.
        assert!(cache.get(page, 1, PageRect::FULL, 200, &path).is_err());

        write_png(&DynamicImage::ImageLuma8(GrayImage::from_pixel(100, 50, Luma([0]))), &path, None).unwrap();
        let small = cache.get(page, 1, PageRect::FULL, 200, &path).unwrap();
        let thumb = image::load_from_memory(&small).unwrap();
        assert_eq!((thumb.width(), thumb.height()), (100, 50), "never scaled up");
        assert_eq!(cache.len(), 1, "the old version was dropped");
        // The page's rectangle only.
        let left = cache
            .get(page, 1, PageRect::from_rect(scanman_core::geometry::Rect::new(0.0, 0.0, 0.5, 1.0)), 200, &path)
            .unwrap();
        let thumb = image::load_from_memory(&left).unwrap();
        assert_eq!((thumb.width(), thumb.height()), (50, 50));
        assert_eq!(cache.len(), 1, "the whole page's thumbnail was dropped");
        cache.get(Uuid::new_v4(), 0, PageRect::FULL, 200, &path).unwrap();
        cache.get(Uuid::new_v4(), 0, PageRect::FULL, 200, &path).unwrap();
        assert_eq!(cache.len(), 2, "capacity");
    }
}
