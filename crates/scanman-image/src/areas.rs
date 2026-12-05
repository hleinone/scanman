//! Image areas on a page: blocks of ink that look like pictures (the Swift version's
//! `FigureDetection.inkRegions`), and a photo's corners near an area (Fit to Photo Corners;
//! the Swift version asked Vision for rectangles, here the photo is found like a page on the
//! scanner's lid). Everything in shares of the page, origin top-left.

use image::{DynamicImage, GrayImage};
use scanman_core::figures;
use scanman_core::geometry::{Point, Quad, Rect};
use scanman_core::model::TextLine;

use crate::measure::grayscale;
use crate::page::{fit_paper, lid_level};

/// The longest side of the grey copy ink blocks are looked for on.
const DETECT_SIDE: u32 = 480;
/// The longest side of the grey copy a photo's corners are looked for on.
const FIT_SIDE: u32 = 1400;

/// The image areas on a page (its straightened inside), given its recognized lines, largest
/// first.
pub fn detect_figures(page: &DynamicImage, lines: &[TextLine]) -> Vec<Rect> {
    figures::detect(&ink_regions(&grayscale(page, DETECT_SIDE), lines), lines)
}

/// Blocks of dense ink outside the text lines: the page is cut into cells, a cell with enough
/// ink is ink, touching ink cells make a block, and a block filling enough of its bounding box
/// counts. Largest first.
pub fn ink_regions(gray: &GrayImage, lines: &[TextLine]) -> Vec<Rect> {
    let (width, height) = (gray.width() as usize, gray.height() as usize);
    if width <= 40 || height <= 40 {
        return Vec::new();
    }
    let pixels = gray.as_raw();
    let mut sorted = pixels.clone();
    sorted.sort_unstable();
    let paper = f64::from(sorted[sorted.len() / 2]);
    let ink = (paper * 0.92).max(20.0) as u8;
    let cell = 6;
    let (cols, rows) = (width / cell, height / cell);
    // The lines' boxes in pixels, a little larger: their ink isn't a picture.
    let text: Vec<(f64, f64, f64, f64)> = lines
        .iter()
        .map(|l| {
            let b = l.bbox;
            (
                b.min_x() * width as f64 - 2.0,
                b.min_y() * height as f64 - 3.0,
                b.max_x() * width as f64 + 2.0,
                b.max_y() * height as f64 + 3.0,
            )
        })
        .collect();
    let margin = cols.max(rows) / 40;
    let mut dense = vec![false; cols * rows];
    for r in margin..rows.saturating_sub(margin) {
        for c in margin..cols.saturating_sub(margin) {
            let (cx, cy) = ((c * cell + cell / 2) as f64, (r * cell + cell / 2) as f64);
            if text.iter().any(|&(x0, y0, x1, y1)| cx >= x0 && cx <= x1 && cy >= y0 && cy <= y1) {
                continue;
            }
            let mut count = 0;
            for y in r * cell..(r + 1) * cell {
                count += pixels[y * width + c * cell..y * width + (c + 1) * cell].iter().filter(|&&p| p < ink).count();
            }
            dense[r * cols + c] = count * 100 >= cell * cell * 25;
        }
    }
    // Small holes closed: a cell among dense ones counts too.
    let mut filled = dense.clone();
    for r in 1..rows.saturating_sub(1) {
        for c in 1..cols.saturating_sub(1) {
            if dense[r * cols + c] {
                continue;
            }
            let around = [(-1i64, 0i64), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1)]
                .iter()
                .filter(|(dr, dc)| dense[(r as i64 + dr) as usize * cols + (c as i64 + dc) as usize])
                .count();
            filled[r * cols + c] = around >= 5;
        }
    }
    let mut seen = vec![false; cols * rows];
    let mut regions = Vec::new();
    for start in 0..cols * rows {
        if !filled[start] || seen[start] {
            continue;
        }
        let mut stack = vec![start];
        seen[start] = true;
        let (mut min_c, mut max_c, mut min_r, mut max_r, mut cells) = (cols, 0, rows, 0, 0);
        while let Some(i) = stack.pop() {
            let (r, c) = (i / cols, i % cols);
            cells += 1;
            (min_c, max_c, min_r, max_r) = (min_c.min(c), max_c.max(c), min_r.min(r), max_r.max(r));
            for dr in -1i64..=1 {
                for dc in -1i64..=1 {
                    let (rr, cc) = (r as i64 + dr, c as i64 + dc);
                    if (dr == 0 && dc == 0) || rr < 0 || cc < 0 || rr >= rows as i64 || cc >= cols as i64 {
                        continue;
                    }
                    let j = rr as usize * cols + cc as usize;
                    if filled[j] && !seen[j] {
                        seen[j] = true;
                        stack.push(j);
                    }
                }
            }
        }
        let box_cells = (max_c - min_c + 1) * (max_r - min_r + 1);
        if cells * 100 < box_cells * 45 {
            continue;
        }
        regions.push(Rect::new(
            (min_c * cell) as f64 / width as f64,
            (min_r * cell) as f64 / height as f64,
            ((max_c - min_c + 1) * cell) as f64 / width as f64,
            ((max_r - min_r + 1) * cell) as f64 / height as f64,
        ));
    }
    regions.sort_by(|a, b| b.area().total_cmp(&a.area()));
    regions
}

/// The corners of the photo (or card) near area `near` on `page`: what stands out from the
/// paper around it, and the smallest turned rectangle around that. None when nothing close
/// to the area is found.
pub fn photo_quad(page: &DynamicImage, near: &Quad) -> Option<Quad> {
    let gray = grayscale(page, FIT_SIDE);
    let (w, h) = (f64::from(gray.width()), f64::from(gray.height()));
    let area = near.bounding_box();
    let pad = 0.1;
    let region = Rect::new(
        area.x - area.width * pad,
        area.y - area.height * pad,
        area.width * (1.0 + 2.0 * pad),
        area.height * (1.0 + 2.0 * pad),
    )
    .intersection(&Rect::FULL)?;
    let (x0, y0) = ((region.min_x() * w).floor() as u32, (region.min_y() * h).floor() as u32);
    let (x1, y1) = (
        ((region.max_x() * w).ceil() as u32).min(gray.width()),
        ((region.max_y() * h).ceil() as u32).min(gray.height()),
    );
    if x1 <= x0 + 20 || y1 <= y0 + 20 {
        return None;
    }
    let cut = image::imageops::crop_imm(&gray, x0, y0, x1 - x0, y1 - y0).to_image();
    let paper = lid_level(&cut, 1);
    let rect = fit_paper(&cut, paper)?;
    let corners = rect.corners(f64::from(cut.width()), f64::from(cut.height()));
    let quad = Quad::from_points(corners.map(|p| Point::new((p.x + f64::from(x0)) / w, (p.y + f64::from(y0)) / h)));
    (figures::is_usable(&quad) && quad.bounding_box().overlap(&area) > 0.6).then_some(quad)
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::Luma;

    /// A white page, 800 × 1000, with a grey photo from (200, 300) to (600, 600), turned by
    /// `degrees` about its centre, and a line of "text" above it.
    fn page(degrees: f64) -> DynamicImage {
        let (s, c) = degrees.to_radians().sin_cos();
        DynamicImage::ImageLuma8(GrayImage::from_fn(800, 1000, |x, y| {
            let (dx, dy) = (f64::from(x) - 400.0, f64::from(y) - 450.0);
            let (u, v) = (dx * c + dy * s, -dx * s + dy * c);
            if u.abs() < 200.0 && v.abs() < 150.0 {
                Luma([90 + ((x / 7 + y / 5) % 40) as u8])
            } else if (100..700).contains(&x) && (100..115).contains(&y) && x % 9 < 5 {
                Luma([30])
            } else {
                Luma([245])
            }
        }))
    }

    #[test]
    fn a_photo_is_found_and_the_text_line_is_not() {
        let line = TextLine::new("Otsikko", Rect::new(0.125, 0.1, 0.75, 0.015), 0.9);
        let found = detect_figures(&page(0.0), &[line]);
        assert_eq!(found.len(), 1, "{found:?}");
        let r = found[0];
        assert!((r.min_x() - 0.25).abs() < 0.03 && (r.min_y() - 0.3).abs() < 0.03, "{r:?}");
        assert!((r.max_x() - 0.75).abs() < 0.03 && (r.max_y() - 0.6).abs() < 0.03, "{r:?}");
    }

    #[test]
    fn a_turned_photos_corners_are_fitted() {
        let near = Quad::from_rect(Rect::new(0.22, 0.27, 0.56, 0.36));
        let quad = photo_quad(&page(4.0), &near).expect("found");
        // The photo's top-left corner, turned 4° about the centre (400, 450).
        let (s, c) = 4f64.to_radians().sin_cos();
        let (x, y) = (400.0 + (-200.0 * c - -150.0 * s), 450.0 + (-200.0 * s + -150.0 * c));
        let tl = quad.points()[0];
        assert!((tl.x * 800.0 - x).abs() < 8.0 && (tl.y * 1000.0 - y).abs() < 8.0, "{tl:?} vs ({x}, {y})");
        assert!(
            photo_quad(&page(0.0), &Quad::from_rect(Rect::new(0.05, 0.8, 0.3, 0.15))).is_none(),
            "only paper there"
        );
    }
}
