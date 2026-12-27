//! The pages of a PDF file as images. A scanned page comes out in its scan's own resolution,
//! anything drawn (text, lines) in at least 300 dpi, as scanned for reading.

use std::panic::{AssertUnwindSafe, catch_unwind};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};

use hayro::hayro_interpret::font::Glyph;
use hayro::hayro_interpret::{
    BlendMode, ClipPath, Context, Device, GlyphDrawMode, Image, InterpreterCache, InterpreterSettings, Paint,
    PathDrawMode, SoftMask, interpret_page,
};
use hayro::hayro_syntax::Pdf;
use hayro::hayro_syntax::page::Page;
use hayro::vello_cpu::color::palette::css::WHITE;
use hayro::vello_cpu::kurbo::{Affine, BezPath, Point, Rect};
use hayro::{RenderCache, RenderSettings, render};
use image::{DynamicImage, GrayImage, RgbImage};

use crate::file::{Error, Result, write_png};

/// The resolution text and lines are drawn in, at least.
const DRAWN_DPI: f64 = 300.0;
/// The resolutions a scanned page keeps; one outside them is drawn in the nearest.
const SCAN_DPI: std::ops::RangeInclusive<f64> = 150.0..=600.0;
/// The most pixels a page gets (A3 in 600 dpi is 70 million): larger ones get a lower resolution.
const MAX_PIXELS: f64 = 100e6;
/// The longest side a page gets, in pixels (the renderer counts them in 16 bits).
const MAX_SIDE: f64 = 30_000.0;

/// Writes the pages of the PDF at `path` into `folder` as PNGs and returns them in page order.
/// `progress` gets the pages done and their number. A file that isn't a PDF, needs a password,
/// has no pages or has something on a page that can't be drawn is an error: no page is left
/// out or comes out incomplete unnoticed.
pub fn pdf_pages(path: &Path, folder: &Path, progress: &(dyn Fn(usize, usize) + Sync)) -> Result<Vec<PathBuf>> {
    let fail = |message: &str| Error::Pdf { path: path.to_owned(), message: message.to_owned() };
    let data = std::fs::read(path).map_err(|source| Error::Io { path: path.to_owned(), source })?;
    // A damaged file may trip the parser or the renderer; that only fails the import.
    let pdf = catch_unwind(|| Pdf::new(data))
        .map_err(|_| fail("the file is damaged"))?
        .map_err(|e| fail(&format!("{e:?}")))?;
    let total = catch_unwind(AssertUnwindSafe(|| pdf.pages().len())).map_err(|_| fail("the file is damaged"))?;
    if total == 0 {
        return Err(fail("no pages"));
    }
    let files: Vec<PathBuf> = (1..=total).map(|n| folder.join(format!("page-{n}.png"))).collect();
    progress(0, total);

    // A few pages at a time: each takes a good deal of memory.
    let threads = std::thread::available_parallelism().map_or(1, |n| n.get() / 2).clamp(1, 4).min(total);
    let (next, done, stop) = (AtomicUsize::new(0), AtomicUsize::new(0), AtomicBool::new(false));
    let work = || -> Result<()> {
        let cache = RenderCache::new();
        while !stop.load(Ordering::Relaxed) {
            let i = next.fetch_add(1, Ordering::Relaxed);
            if i >= total {
                break;
            }
            let drawn = catch_unwind(AssertUnwindSafe(|| draw(&pdf.pages()[i], &cache)));
            let written = match drawn {
                Ok(Some((image, dpi))) => write_png(&image, &files[i], Some(dpi)),
                _ => Err(fail(&format!("page {} couldn't be drawn", i + 1))),
            };
            if written.is_err() {
                stop.store(true, Ordering::Relaxed);
                return written;
            }
            progress(done.fetch_add(1, Ordering::Relaxed) + 1, total);
        }
        Ok(())
    };
    std::thread::scope(|s| {
        let workers: Vec<_> = (0..threads).map(|_| s.spawn(work)).collect();
        workers.into_iter().try_for_each(|w| w.join().unwrap_or_else(|_| Err(fail("drawing failed"))))
    })?;
    Ok(files)
}

/// The page on white, grey when it has no colours, and its resolution. None when something on
/// it couldn't be drawn (an image that can't be decoded, an unsupported font).
fn draw<'a>(page: &'a Page<'a>, cache: &RenderCache<'a>) -> Option<(DynamicImage, f64)> {
    let incomplete = Arc::new(AtomicBool::new(false));
    let warned = incomplete.clone();
    let settings = InterpreterSettings {
        warning_sink: Arc::new(move |_| warned.store(true, Ordering::Relaxed)),
        ..InterpreterSettings::default()
    };
    let (width, height) = page.render_dimensions();
    let (width, height) = (width as f64, height as f64);
    let dpi = page_dpi(page, &settings)
        .min(72.0 * (MAX_PIXELS / (width * height)).sqrt())
        .min(72.0 * MAX_SIDE / width.max(height));
    let pixels = |points: f64| (points * dpi / 72.0).round().max(1.0) as u16;
    let scale = (dpi / 72.0) as f32;
    let pixmap = render(
        page,
        cache,
        &settings,
        &RenderSettings {
            x_scale: scale,
            y_scale: scale,
            width: Some(pixels(width)),
            height: Some(pixels(height)),
            bg_color: WHITE,
        },
    );
    if incomplete.load(Ordering::Relaxed) {
        return None;
    }
    let (w, h) = (pixmap.width() as u32, pixmap.height() as u32);
    let data = pixmap.data();
    let image = if data.iter().all(|p| p.r == p.g && p.g == p.b) {
        DynamicImage::ImageLuma8(GrayImage::from_raw(w, h, data.iter().map(|p| p.r).collect())?)
    } else {
        DynamicImage::ImageRgb8(RgbImage::from_raw(w, h, data.iter().flat_map(|p| [p.r, p.g, p.b]).collect())?)
    };
    Some((image, dpi))
}

/// The resolution to draw `page` in: its images' own when they cover most of it (a scan),
/// at least `DRAWN_DPI` when anything else shows on it.
fn page_dpi<'a>(page: &'a Page<'a>, settings: &InterpreterSettings) -> f64 {
    let (width, height) = page.render_dimensions();
    let (width, height) = (width as f64, height as f64);
    let transform = Affine::new(page.initial_transform(true).as_coeffs());
    let cache = InterpreterCache::new();
    let mut context =
        Context::new(transform, Rect::new(0.0, 0.0, width, height), &cache, page.xref(), settings.clone());
    let mut found = Found { page_area: width * height, ..Found::default() };
    interpret_page(page, &mut context, &mut found);
    if found.covered < 0.5 {
        return DRAWN_DPI;
    }
    let least = if found.drawn { DRAWN_DPI } else { *SCAN_DPI.start() };
    found.dpi.clamp(least, *SCAN_DPI.end())
}

/// What a page has on it, without drawing it.
#[derive(Default)]
struct Found {
    /// In square points.
    page_area: f64,
    /// The images' share of the page (over 1 when they overlap).
    covered: f64,
    /// The highest resolution of an image that isn't tiny.
    dpi: f64,
    /// Text or lines that show (not the invisible text of a searchable scan).
    drawn: bool,
}

impl<'a> Device<'a> for Found {
    fn set_soft_mask(&mut self, _: Option<SoftMask<'a>>) {}
    fn set_blend_mode(&mut self, _: BlendMode) {}
    fn draw_path(&mut self, _: &BezPath, _: Affine, _: &Paint<'a>, _: &PathDrawMode) {
        self.drawn = true;
    }
    fn push_clip_path(&mut self, _: &ClipPath) {}
    fn push_transparency_group(&mut self, _: f32, _: Option<SoftMask<'a>>, _: BlendMode) {}
    fn draw_glyph(&mut self, _: &Glyph<'a>, _: Affine, _: Affine, _: &Paint<'a>, mode: &GlyphDrawMode) {
        self.drawn |= !matches!(mode, GlyphDrawMode::Invisible);
    }
    fn draw_image(&mut self, image: Image<'a, '_>, transform: Affine) {
        // The transform takes the image's pixels to points on the page.
        let origin = transform * Point::ORIGIN;
        let width = (transform * Point::new(image.width() as f64, 0.0) - origin).hypot();
        let height = (transform * Point::new(0.0, image.height() as f64) - origin).hypot();
        let share = width * height / self.page_area;
        self.covered += share;
        // Scans may come in strips, so a small part of the page counts too.
        if share > 0.01 {
            self.dpi = self.dpi.max(72.0 * image.width() as f64 / width);
        }
    }
    fn pop_clip_path(&mut self) {}
    fn pop_transparency_group(&mut self) {}
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::file::{dpi, load};

    /// A PDF of pages with the given sizes in points, further page entries and contents. Each
    /// can use the font /F (Helvetica, not in the file) and the image /I, 20 × 30 pixels, dark
    /// in its top half.
    fn pdf(pages: &[(u32, u32, &str, &str)]) -> Vec<u8> {
        let kids: Vec<String> = (0..pages.len()).map(|i| format!("{} 0 R", 10 + 2 * i)).collect();
        let pixels = ["20".repeat(300), "f0".repeat(300)].concat();
        let mut out = format!(
            "%PDF-1.4\n1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n\
             2 0 obj\n<< /Type /Pages /Count {} /Kids [{}] >>\nendobj\n\
             3 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\nendobj\n\
             4 0 obj\n<< /Type /XObject /Subtype /Image /Width 20 /Height 30 /BitsPerComponent 8 \
             /ColorSpace /DeviceGray /Filter /ASCIIHexDecode /Length {} >>\nstream\n{pixels}>\nendstream\nendobj\n",
            pages.len(),
            kids.join(" "),
            pixels.len() + 1,
        );
        for (i, (w, h, more, content)) in pages.iter().enumerate() {
            let id = 10 + 2 * i;
            out += &format!(
                "{id} 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {w} {h}] {more} /Contents {} 0 R \
                 /Resources << /Font << /F 3 0 R >> /XObject << /I 4 0 R >> >> >>\nendobj\n\
                 {} 0 obj\n<< /Length {} >>\nstream\n{content}\nendstream\nendobj\n",
                id + 1,
                id + 1,
                content.len(),
            );
        }
        (out + "trailer\n<< /Root 1 0 R >>\n%%EOF\n").into_bytes()
    }

    fn import(bytes: &[u8]) -> (tempfile::TempDir, Result<Vec<PathBuf>>) {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("a.pdf");
        std::fs::write(&path, bytes).unwrap();
        let pages = pdf_pages(&path, dir.path(), &|_, _| {});
        (dir, pages)
    }

    #[test]
    fn pages_come_out_in_order_upright_and_in_300_dpi() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("a.pdf");
        // Text in a font the file doesn't have; a red page; one shown turned clockwise with
        // its lower left corner dark.
        let bytes = pdf(&[
            (72, 144, "", "BT /F 40 Tf 10 60 Td (Hei) Tj ET"),
            (72, 72, "", "1 0 0 rg 0 0 72 72 re f"),
            (72, 144, "/Rotate 90", "0 0 36 36 re f"),
        ]);
        std::fs::write(&path, bytes).unwrap();
        let seen = std::sync::Mutex::new(Vec::new());
        let pages = pdf_pages(&path, dir.path(), &|done, total| seen.lock().unwrap().push((done, total))).unwrap();
        let images: Vec<DynamicImage> = pages.iter().map(|p| load(p).unwrap()).collect();
        let sizes: Vec<_> = images.iter().map(|i| (i.width(), i.height())).collect();
        assert_eq!(sizes, [(300, 600), (300, 300), (600, 300)]);
        assert!(pages.iter().all(|p| dpi(p) == Some(300.0)));

        assert!(matches!(images[0], DynamicImage::ImageLuma8(_)), "no colours: grey");
        let text = images[0].to_luma8();
        assert!(text.pixels().filter(|p| p[0] < 100).count() > 500, "the text shows");
        assert_eq!(text.get_pixel(0, 0)[0], 255, "on white");
        assert_eq!(images[1].to_rgb8().get_pixel(150, 150).0, [255, 0, 0]);
        let turned = images[2].to_luma8();
        assert_eq!((turned.get_pixel(20, 20)[0], turned.get_pixel(20, 280)[0]), (0, 255));

        let mut seen = seen.into_inner().unwrap();
        seen.sort();
        assert_eq!(seen, [(0, 3), (1, 3), (2, 3), (3, 3)]);
    }

    #[test]
    fn a_scanned_page_keeps_its_scans_pixels() {
        // 20 pixels over 7.2 points are 200 dpi; the invisible text of a searchable scan
        // doesn't count, text that shows does.
        let scan = "q 7.2 0 0 10.8 0 0 cm /I Do Q";
        let searchable = format!("{scan} BT 3 Tr /F 5 Tf 1 1 Td (a) Tj ET");
        let stamped = format!("{scan} BT /F 5 Tf 1 1 Td (a) Tj ET");
        let page = "/CropBox [0 0 7.2 10.8]";
        let (_dir, pages) = import(&pdf(&[(8, 11, page, &searchable), (8, 11, page, &stamped)]));
        let pages = pages.unwrap();
        let image = load(&pages[0]).unwrap().to_luma8();
        assert_eq!((image.width(), image.height()), (20, 30));
        assert_eq!(dpi(&pages[0]), Some(200.0));
        assert!(image.enumerate_pixels().all(|(_, y, p)| p[0] == if y < 15 { 0x20 } else { 0xf0 }));
        assert_eq!(dpi(&pages[1]), Some(300.0));
    }

    #[test]
    fn a_huge_page_gets_fewer_pixels() {
        let (_dir, pages) = import(&pdf(&[(14_400, 14_400, "", "0 0 100 100 re f")]));
        let (w, h) = crate::dimensions(&pages.unwrap()[0]).unwrap();
        assert!((9_990..=10_010).contains(&w) && w == h, "{w} × {h}");
    }

    #[test]
    fn what_cant_be_drawn_whole_fails() {
        for bytes in [&b"%PDF-1.4\n"[..], b"not a PDF", b""] {
            assert!(import(bytes).1.is_err());
        }
        assert!(import(&pdf(&[])).1.is_err(), "no pages");
        // An image whose data isn't what it says: the page would come out without it.
        let broken = String::from_utf8(pdf(&[(72, 72, "", "q 72 0 0 72 0 0 cm /I Do Q")])).unwrap();
        let broken = broken.replace("/ASCIIHexDecode", "/DCTDecode");
        assert!(import(broken.as_bytes()).1.is_err());
    }
}
