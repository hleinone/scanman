//! The page on a scan: finding its rectangle (`fit_page`) and cutting out its straightened
//! inside (`straighten`).
//!
//! A flatbed scan is the whole glass. The page on it may be smaller and a little turned. Its
//! rectangle is fitted to the paper's edge when the paper stands out from the lid (grey,
//! yellowed or coloured paper, or a dark lid). White paper on a white lid doesn't, so then the
//! rectangle is fitted around the ink instead, turned with the text lines and with a margin:
//! a guess the user should check.

use image::{DynamicImage, GrayImage, ImageBuffer, Luma, Pixel, Rgb, imageops};
use scanman_core::geometry::{PageRect, Point};
use scanman_core::model::{FitMethod, FittedRect};

use crate::measure::{grayscale, tilt_degrees};

/// The longest side of the grey copy the rectangle is fitted on.
pub const FIT_SIDE: u32 = 1000;
/// Left out along the scan's edges, as a share of its shorter side: the lid's shadow and the
/// glass's rim are often dark there.
const RIM: f64 = 0.012;
/// Grey levels between paper and lid for the paper to stand out.
const PAPER_CONTRAST: i16 = 14;
/// Of the area inside the paper's outline, at least this share must differ from the lid. Ink
/// alone covers much less, even on a full page of text.
const PAPER_FILL: f64 = 0.8;
/// The paper must cover at least this share of the scan.
const PAPER_MIN_AREA: f64 = 0.1;
/// Darker than the lid by this many grey levels counts as ink.
const INK_CONTRAST: i16 = 70;
/// Around the ink, as a share of the scan's shorter side.
const TEXT_MARGIN: f64 = 0.03;
/// Ink pixels left out at each end when fitting around the ink, so dust doesn't stretch it.
const INK_TRIM: f64 = 0.001;

/// Finds the page's rectangle on a scan: the paper's edge, else around the ink, else the whole
/// scan. The result is inside the scan.
pub fn fit_page(image: &DynamicImage) -> FittedRect {
    let mut gray = imageops::blur(&grayscale(image, FIT_SIDE), 1.0);
    let (w, h) = gray.dimensions();
    let rim = ((w.min(h) as f64 * RIM).ceil() as u32).max(2);
    if w <= 4 * rim || h <= 4 * rim {
        return FittedRect { rect: PageRect::FULL, method: FitMethod::Whole };
    }
    let lid = lid_level(&gray, rim);
    // The rim counts as lid from here on.
    for (x, y, p) in gray.enumerate_pixels_mut() {
        if x < rim || y < rim || x >= w - rim || y >= h - rim {
            *p = Luma([lid]);
        }
    }
    let (fw, fh) = (f64::from(w), f64::from(h));
    if let Some(rect) = fit_paper(&gray, lid) {
        return FittedRect { rect: rect.clamped(fw, fh), method: FitMethod::Paper };
    }
    if let Some(rect) = fit_text(&gray, lid) {
        return FittedRect { rect: rect.clamped(fw, fh), method: FitMethod::Text };
    }
    FittedRect { rect: PageRect::FULL, method: FitMethod::Whole }
}

/// The lid's grey: the median of a band just inside the rim, which the page seldom covers all
/// of.
pub(crate) fn lid_level(gray: &GrayImage, rim: u32) -> u8 {
    let (w, h) = gray.dimensions();
    let band = rim * 2;
    let mut counts = [0u32; 256];
    for (x, y, p) in gray.enumerate_pixels() {
        let inside_rim = x >= rim && y >= rim && x < w - rim && y < h - rim;
        let near_edge = x < band + rim || y < band + rim || x >= w - band - rim || y >= h - band - rim;
        if inside_rim && near_edge {
            counts[p[0] as usize] += 1;
        }
    }
    let total: u32 = counts.iter().sum();
    let mut seen = 0;
    for (level, &n) in counts.iter().enumerate() {
        seen += n;
        if seen * 2 >= total {
            return level as u8;
        }
    }
    255
}

/// The paper's outline when it stands out from the lid: cells that differ from the lid, their
/// outline, and the smallest turned rectangle around it.
pub(crate) fn fit_paper(gray: &GrayImage, lid: u8) -> Option<PageRect> {
    let (w, h) = gray.dimensions();
    let cell = (w.min(h) / 150).max(2);
    let (cols, rows) = (w / cell, h / cell);
    let mut on = vec![false; (cols * rows) as usize];
    let mut on_count = 0usize;
    for r in 0..rows {
        for c in 0..cols {
            let mut differing = 0;
            for y in r * cell..(r + 1) * cell {
                for x in c * cell..(c + 1) * cell {
                    if (i16::from(gray.get_pixel(x, y)[0]) - i16::from(lid)).abs() > PAPER_CONTRAST {
                        differing += 1;
                    }
                }
            }
            if differing * 2 > cell * cell {
                on[(r * cols + c) as usize] = true;
                on_count += 1;
            }
        }
    }
    let cell_area = f64::from(cell * cell);
    let covered = on_count as f64 * cell_area;
    if covered < PAPER_MIN_AREA * f64::from(w * h) {
        return None;
    }
    // The corners of each row's outermost cells outline the region.
    let mut points = Vec::new();
    for r in 0..rows {
        let row = &on[(r * cols) as usize..((r + 1) * cols) as usize];
        let (Some(first), Some(last)) = (row.iter().position(|&o| o), row.iter().rposition(|&o| o)) else {
            continue;
        };
        for c in [first as u32, last as u32 + 1] {
            for y in [r, r + 1] {
                points.push(Point::new(f64::from(c * cell), f64::from(y * cell)));
            }
        }
    }
    let hull = convex_hull(points);
    let hull_area = scanman_core::geometry::polygon_area(&hull).abs();
    if hull_area <= 0.0 || covered / hull_area < PAPER_FILL {
        return None;
    }
    let (center, size, angle) = min_area_rect(&hull)?;
    Some(PageRect::from_pixels(center, size, angle, f64::from(w), f64::from(h)))
}

/// Around the ink, turned with the text lines, with a margin.
fn fit_text(gray: &GrayImage, lid: u8) -> Option<PageRect> {
    let (w, h) = gray.dimensions();
    let mut ink = Vec::new();
    for (x, y, p) in gray.enumerate_pixels() {
        if i16::from(p[0]) + INK_CONTRAST < i16::from(lid) {
            ink.push(Point::new(f64::from(x) + 0.5, f64::from(y) + 0.5));
        }
    }
    if ink.len() < 100 {
        return None;
    }
    let angle = tilt_degrees(gray, &[]).unwrap_or(0.0);
    let (s, c) = angle.to_radians().sin_cos();
    let (u, v) = (Point::new(c, s), Point::new(-s, c));
    let mut along: Vec<f64> = ink.iter().map(|p| p.x * u.x + p.y * u.y).collect();
    let mut across: Vec<f64> = ink.iter().map(|p| p.x * v.x + p.y * v.y).collect();
    let (a0, a1) = trimmed_range(&mut along);
    let (b0, b1) = trimmed_range(&mut across);
    let margin = TEXT_MARGIN * f64::from(w.min(h));
    let (am, bm) = ((a0 + a1) / 2.0, (b0 + b1) / 2.0);
    let center = Point::new(u.x * am + v.x * bm, u.y * am + v.y * bm);
    let size = (a1 - a0 + 2.0 * margin, b1 - b0 + 2.0 * margin);
    Some(PageRect::from_pixels(center, size, angle, f64::from(w), f64::from(h)))
}

fn trimmed_range(values: &mut [f64]) -> (f64, f64) {
    values.sort_by(f64::total_cmp);
    let n = values.len();
    let cut = ((n as f64 * INK_TRIM) as usize).min(n / 2);
    (values[cut], values[n - 1 - cut])
}

/// Andrew's monotone chain; clockwise on screen (y down), without repeated points.
fn convex_hull(mut points: Vec<Point>) -> Vec<Point> {
    points.sort_by(|a, b| a.x.total_cmp(&b.x).then(a.y.total_cmp(&b.y)));
    points.dedup();
    if points.len() < 3 {
        return points;
    }
    let cross = |o: Point, a: Point, b: Point| (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x);
    let mut hull: Vec<Point> = Vec::with_capacity(points.len() * 2);
    for pass in [points.clone(), points.into_iter().rev().collect()] {
        let start = hull.len();
        for p in pass {
            while hull.len() >= start + 2 && cross(hull[hull.len() - 2], hull[hull.len() - 1], p) <= 0.0 {
                hull.pop();
            }
            hull.push(p);
        }
        hull.pop();
    }
    hull
}

/// The smallest rectangle around a convex polygon: one of its sides lies along one of the
/// polygon's. Returns the centre, the size and the angle in degrees, within ±45°.
fn min_area_rect(hull: &[Point]) -> Option<(Point, (f64, f64), f64)> {
    let mut best: Option<(f64, Point, (f64, f64), f64)> = None;
    for i in 0..hull.len() {
        let (a, b) = (hull[i], hull[(i + 1) % hull.len()]);
        let (dx, dy) = (b.x - a.x, b.y - a.y);
        if dx == 0.0 && dy == 0.0 {
            continue;
        }
        let mut angle = dy.atan2(dx).to_degrees();
        while angle > 45.0 {
            angle -= 90.0;
        }
        while angle <= -45.0 {
            angle += 90.0;
        }
        let (s, c) = angle.to_radians().sin_cos();
        let (u, v) = (Point::new(c, s), Point::new(-s, c));
        let (mut a0, mut a1, mut b0, mut b1) = (f64::MAX, f64::MIN, f64::MAX, f64::MIN);
        for p in hull {
            let (pa, pb) = (p.x * u.x + p.y * u.y, p.x * v.x + p.y * v.y);
            (a0, a1, b0, b1) = (a0.min(pa), a1.max(pa), b0.min(pb), b1.max(pb));
        }
        let area = (a1 - a0) * (b1 - b0);
        if best.is_none_or(|(best_area, ..)| area < best_area - 1e-9) {
            let (am, bm) = ((a0 + a1) / 2.0, (b0 + b1) / 2.0);
            let center = Point::new(u.x * am + v.x * bm, u.y * am + v.y * bm);
            best = Some((area, center, (a1 - a0, b1 - b0), angle));
        }
    }
    best.map(|(_, center, size, angle)| (center, size, angle))
}

/// The straightened inside of `rect` on `image`: cut out as is when it isn't turned, else
/// turned back and sampled (bilinear). Parts outside the scan come out white.
pub fn straighten(image: &DynamicImage, rect: PageRect) -> DynamicImage {
    if rect.is_full() {
        return image.clone();
    }
    let (w, h) = (image.width(), image.height());
    if let Some(r) = rect.as_rect() {
        let (x, y, cw, ch) = r.to_pixels(w, h);
        return image.crop_imm(x, y, cw, ch);
    }
    if image.color().has_color() {
        DynamicImage::ImageRgb8(sample(&image.to_rgb8(), rect, Rgb([255, 255, 255])))
    } else {
        DynamicImage::ImageLuma8(sample(&image.to_luma8(), rect, Luma([255])))
    }
}

fn sample<P: Pixel<Subpixel = u8>>(
    source: &ImageBuffer<P, Vec<u8>>,
    rect: PageRect,
    outside: P,
) -> ImageBuffer<P, Vec<u8>> {
    let (w, h) = (f64::from(source.width()), f64::from(source.height()));
    let (pw, ph) = rect.size_px(w, h);
    let (ow, oh) = ((pw.round() as u32).max(1), (ph.round() as u32).max(1));
    let (u, v) = rect.axes();
    let corner = rect.corners(w, h)[0];
    let channels = usize::from(P::CHANNEL_COUNT);
    let (sw, sh) = (source.width() as i64, source.height() as i64);
    let raw = source.as_raw();
    let at = |x: i64, y: i64, ch: usize| -> Option<f64> {
        (x >= 0 && y >= 0 && x < sw && y < sh).then(|| f64::from(raw[((y * sw + x) as usize) * channels + ch]))
    };
    ImageBuffer::from_fn(ow, oh, |i, j| {
        let (a, b) = (f64::from(i) + 0.5, f64::from(j) + 0.5);
        // The pixel's centre on the scan, then the four pixels around it.
        let x = corner.x + u.x * a + v.x * b - 0.5;
        let y = corner.y + u.y * a + v.y * b - 0.5;
        let (x0, y0) = (x.floor() as i64, y.floor() as i64);
        let (fx, fy) = (x - x0 as f64, y - y0 as f64);
        let mut pixel = outside;
        for (ch, out) in pixel.channels_mut().iter_mut().enumerate() {
            let fallback = f64::from(outside.channels()[ch]);
            let get = |dx: i64, dy: i64| at(x0 + dx, y0 + dy, ch).unwrap_or(fallback);
            let top = get(0, 0) * (1.0 - fx) + get(1, 0) * fx;
            let bottom = get(0, 1) * (1.0 - fx) + get(1, 1) * fx;
            *out = (top * (1.0 - fy) + bottom * fy).round().clamp(0.0, 255.0) as u8;
        }
        pixel
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A made-up scan: a `paper` grey sheet, `degrees` turned clockwise, on a `lid` grey
    /// background, with rows of word-like ink on it, and a dark rim along the scan's left edge
    /// as a lid's shadow often is. Returns the scan and the sheet's true rectangle.
    fn scan(lid: u8, paper: u8, degrees: f64) -> (GrayImage, PageRect) {
        let (w, h) = (1200u32, 1650u32);
        let sheet = PageRect { x: 0.47, y: 0.45, width: 0.7, height: 0.72, angle: degrees };
        let (u, v) = sheet.axes();
        let tl = sheet.corners(f64::from(w), f64::from(h))[0];
        let (sw, sh) = sheet.size_px(f64::from(w), f64::from(h));
        let image = GrayImage::from_fn(w, h, |x, y| {
            if x < 8 {
                return Luma([30]);
            }
            let (dx, dy) = (f64::from(x) - tl.x, f64::from(y) - tl.y);
            let (a, b) = (dx * u.x + dy * u.y, dx * v.x + dy * v.y);
            if a < 0.0 || b < 0.0 || a > sw || b > sh {
                return Luma([lid]);
            }
            // Rows of text from 12 % to 80 % down the sheet, 10 % in from the sides.
            let row = (b / sh - 0.12) / 0.04;
            let in_row = (0.0..17.0).contains(&row) && row.fract() < 0.35;
            let in_word = a > 0.1 * sw && a < 0.9 * sw && !((a as u32 / 11).is_multiple_of(6));
            Luma([if in_row && in_word { 25 } else { paper }])
        });
        (image, sheet)
    }

    fn close(found: PageRect, truth: PageRect, tolerance: f64) -> bool {
        (found.x - truth.x).abs() < tolerance
            && (found.y - truth.y).abs() < tolerance
            && (found.width - truth.width).abs() < tolerance * 2.0
            && (found.height - truth.height).abs() < tolerance * 2.0
            && (found.angle - truth.angle).abs() < 0.4
    }

    #[test]
    fn paper_that_stands_out_is_fitted_to_its_edge() {
        for degrees in [0.0, 3.0, -4.5] {
            let (image, sheet) = scan(250, 222, degrees);
            let fitted = fit_page(&DynamicImage::ImageLuma8(image));
            assert_eq!(fitted.method, FitMethod::Paper, "{degrees}°");
            assert!(close(fitted.rect, sheet, 0.012), "{degrees}°: {:?} for {sheet:?}", fitted.rect);
        }
    }

    #[test]
    fn white_paper_on_a_white_lid_is_fitted_around_the_text() {
        for degrees in [0.0, 2.5, -3.5] {
            let (image, sheet) = scan(248, 246, degrees);
            let fitted = fit_page(&DynamicImage::ImageLuma8(image));
            assert_eq!(fitted.method, FitMethod::Text, "{degrees}°");
            let r = fitted.rect;
            assert!((r.angle - degrees).abs() < 0.4, "{degrees}°: {r:?}");
            // Around the text (80 % of the sheet's width, 68 % of its height) with a margin.
            assert!((r.x - sheet.x).abs() < 0.02, "{degrees}°: {r:?}");
            assert!(r.width > 0.8 * sheet.width && r.width < sheet.width, "{degrees}°: {r:?}");
            assert!(r.height > 0.68 * sheet.height && r.height < 0.8 * sheet.height, "{degrees}°: {r:?}");
        }
    }

    /// The page check's flagged sides for a made-up scan, read without OCR (no text lines).
    fn flagged(image: GrayImage) -> std::collections::BTreeSet<scanman_core::model::Edge> {
        let (w, h) = (f64::from(image.width()), f64::from(image.height()));
        let image = DynamicImage::ImageLuma8(image);
        let fitted = fit_page(&image);
        let page = crate::grayscale(&straighten(&image, fitted.rect), crate::measure::MEASURE_SIDE);
        let open = scanman_core::page_check::open_edges(&fitted.rect, w, h);
        let m = crate::measurements(&page, &[], open);
        scanman_core::page_check::evaluate(&m).flagged_edges()
    }

    #[test]
    fn a_picture_running_to_the_edge_of_a_page_inside_the_glass_is_fine() {
        let (mut image, sheet) = scan(250, 222, 1.0);
        // A dark picture across the sheet's right third, to its edge.
        let (u, v) = sheet.axes();
        let tl = sheet.corners(1200.0, 1650.0)[0];
        let (sw, sh) = sheet.size_px(1200.0, 1650.0);
        for (x, y, p) in image.enumerate_pixels_mut() {
            let (dx, dy) = (f64::from(x) - tl.x, f64::from(y) - tl.y);
            let (a, b) = (dx * u.x + dy * u.y, dx * v.x + dy * v.y);
            if a > 0.66 * sw && a <= sw && b > 0.1 * sh && b < 0.6 * sh {
                *p = Luma([40]);
            }
        }
        assert!(flagged(image).is_empty());
    }

    #[test]
    fn print_cut_off_by_the_glass_is_flagged() {
        // White paper on a white lid, its print running past the scan's right border.
        let image = GrayImage::from_fn(1200, 1650, |x, y| {
            let row = (f64::from(y) / 1650.0 - 0.1) / 0.03;
            let in_row = (0.0..25.0).contains(&row) && row.fract() < 0.35;
            let in_word = x > 300 && !(x / 13).is_multiple_of(5);
            Luma([if in_row && in_word { 25 } else { 247 }])
        });
        assert_eq!(flagged(image), std::collections::BTreeSet::from([scanman_core::model::Edge::Right]));
    }

    #[test]
    fn a_blank_scan_is_the_whole_scan() {
        let fitted = fit_page(&DynamicImage::ImageLuma8(GrayImage::from_pixel(800, 1100, Luma([247]))));
        assert_eq!(fitted, FittedRect { rect: PageRect::FULL, method: FitMethod::Whole });
    }

    #[test]
    fn a_turned_page_comes_out_straight() {
        // An upright 300 × 200 dark block on white, turned 5° clockwise into the scan.
        let block = PageRect { x: 0.5, y: 0.5, width: 0.375, height: 0.2, angle: 5.0 };
        let (u, v) = block.axes();
        let tl = block.corners(800.0, 1000.0)[0];
        let image = GrayImage::from_fn(800, 1000, |x, y| {
            let (dx, dy) = (f64::from(x) + 0.5 - tl.x, f64::from(y) + 0.5 - tl.y);
            let (a, b) = (dx * u.x + dy * u.y, dx * v.x + dy * v.y);
            Luma([if (0.0..300.0).contains(&a) && (0.0..200.0).contains(&b) { 10 } else { 250 }])
        });
        let out = straighten(&DynamicImage::ImageLuma8(image.clone()), block).to_luma8();
        assert_eq!(out.dimensions(), (300, 200));
        let dark = out.pixels().filter(|p| p[0] < 128).count();
        assert!(dark as f64 > 0.97 * 300.0 * 200.0, "{dark}");
        // Unturned: cut out exactly.
        let plain = straighten(
            &DynamicImage::ImageLuma8(image),
            PageRect::from_rect(scanman_core::geometry::Rect::new(0.0, 0.0, 0.5, 0.25)),
        );
        assert_eq!((plain.width(), plain.height()), (400, 250));
    }
}
