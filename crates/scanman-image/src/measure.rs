//! The pixel side of the page check: a small grey copy of the scan, ink along the edges, the
//! dark share, and how much the text is tilted.

use image::{DynamicImage, GrayImage, imageops::FilterType};
use scanman_core::geometry::Rect;
use std::collections::BTreeSet;

use scanman_core::model::{Edge, TextLine};
use scanman_core::page_check::{self, Measurements};

/// The longest side of the grey copy the measurements are made on.
pub const MEASURE_SIDE: u32 = 1200;

/// A grey copy scaled down (never up) so its longest side is at most `max_side`. Transparent
/// parts count as white paper.
pub fn grayscale(image: &DynamicImage, max_side: u32) -> GrayImage {
    let gray = if image.color().has_alpha() {
        let rgba = image.to_rgba8();
        GrayImage::from_fn(rgba.width(), rgba.height(), |x, y| {
            let [r, g, b, a] = rgba.get_pixel(x, y).0;
            let luma = (0.2126 * r as f64 + 0.7152 * g as f64 + 0.0722 * b as f64) / 255.0;
            let a = a as f64 / 255.0;
            image::Luma([((luma * a + (1.0 - a)) * 255.0).round() as u8])
        })
    } else {
        image.to_luma8()
    };
    let (w, h) = gray.dimensions();
    let longest = w.max(h);
    if longest <= max_side {
        return gray;
    }
    let scale = max_side as f64 / longest as f64;
    let (nw, nh) = (((w as f64 * scale).round() as u32).max(1), ((h as f64 * scale).round() as u32).max(1));
    image::imageops::resize(&gray, nw, nh, FilterType::Triangle)
}

/// Everything the page check needs from one page (`gray`, the straightened inside of its
/// area): the recognized lines' boxes and confidence, and from the pixels the ink along the
/// sides, the dark share and (with at least three lines of text) the tilt. `open_edges` are
/// the sides where the area reaches the scan's border (`page_check::open_edges`).
pub fn measurements(gray: &GrayImage, lines: &[TextLine], open_edges: BTreeSet<Edge>) -> Measurements {
    let (edge_ink, dark_ratio) = page_check::ink_stats(gray.as_raw(), gray.width() as usize, gray.height() as usize);
    let boxes: Vec<Rect> = lines.iter().map(|l| l.bbox).collect();
    let mean_confidence =
        (!lines.is_empty()).then(|| lines.iter().map(|l| l.confidence).sum::<f64>() / lines.len() as f64);
    let skew_degrees = if lines.len() >= 3 { tilt_degrees(gray, &boxes) } else { None };
    Measurements { text_boxes: boxes, mean_confidence, open_edges, edge_ink, dark_ratio, skew_degrees }
}

/// Grey level below which a pixel counts as ink for the tilt estimate (a little lighter than
/// the page check's, so faint typewriter text counts too).
const TILT_INK: u8 = 140;
/// Fewer ink pixels than this give no estimate.
const TILT_MIN_INK: usize = 200;

/// How much the text is tilted, in degrees: positive when its lines go down to the right
/// (turned clockwise), negative when they go up. Only ink inside `regions` (the text lines'
/// boxes, normalized, top-left origin, widened a little) counts, so dark scanner margins
/// don't. `None` when there's too little ink or no clear line structure.
///
/// A projection profile: for each candidate angle the ink is summed along lines of that
/// slope; at the text's own angle the rows of text and the gaps between them are sharpest,
/// which makes the sum of squared row counts largest.
pub fn tilt_degrees(gray: &GrayImage, regions: &[Rect]) -> Option<f64> {
    let (w, h) = (gray.width() as usize, gray.height() as usize);
    let inside: Vec<(usize, usize, usize, usize)> = regions
        .iter()
        .map(|r| {
            let pad = 0.01;
            let x0 = ((r.min_x() - pad).max(0.0) * w as f64) as usize;
            let x1 = (((r.max_x() + pad).min(1.0)) * w as f64).ceil() as usize;
            let y0 = ((r.min_y() - pad).max(0.0) * h as f64) as usize;
            let y1 = (((r.max_y() + pad).min(1.0)) * h as f64).ceil() as usize;
            (x0, x1.min(w), y0, y1.min(h))
        })
        .collect();
    let mut ink = Vec::new();
    for (y, row) in gray.as_raw().chunks_exact(w).enumerate() {
        for (x, &p) in row.iter().enumerate() {
            if p < TILT_INK
                && (inside.is_empty() || inside.iter().any(|&(x0, x1, y0, y1)| x >= x0 && x < x1 && y >= y0 && y < y1))
            {
                ink.push((x as f64, y as f64));
            }
        }
    }
    if ink.len() < TILT_MIN_INK {
        return None;
    }
    let max_tan = 16f64.to_radians().tan();
    let offset = (w as f64 * max_tan).ceil() as usize + 1;
    let mut bins = vec![0u32; h + 2 * offset + 2];
    let mut score = |degrees: f64| {
        bins.iter_mut().for_each(|b| *b = 0);
        let t = degrees.to_radians().tan();
        for &(x, y) in &ink {
            let at = (y - x * t + offset as f64) as usize;
            bins[at] += 1;
        }
        bins.iter().map(|&c| (c as f64) * (c as f64)).sum::<f64>()
    };
    let coarse: Vec<(f64, f64)> = (-30..=30).map(|i| i as f64 * 0.5).map(|a| (a, score(a))).collect();
    let (mut best, mut best_score) = coarse.iter().copied().fold((0.0, f64::MIN), |b, c| if c.1 > b.1 { c } else { b });
    let mut sorted: Vec<f64> = coarse.iter().map(|c| c.1).collect();
    sorted.sort_by(f64::total_cmp);
    let median = sorted[sorted.len() / 2];
    // Text has a clear best angle; a photo or a smudge scores about the same at every angle.
    if best_score < median * 1.15 {
        return None;
    }
    let around = best;
    for i in -10..=10 {
        let a = around + i as f64 * 0.05;
        let s = score(a);
        if s > best_score {
            (best, best_score) = (a, s);
        }
    }
    Some((best * 100.0).round() / 100.0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::{Luma, Rgba, RgbaImage};

    /// A made-up text page: `rows` rows of word-like dark blocks, turned `degrees` clockwise
    /// around the page's centre. Returns the page and the rows' boxes.
    fn text_page(w: u32, h: u32, rows: u32, degrees: f64) -> (GrayImage, Vec<Rect>) {
        let (cx, cy) = (w as f64 / 2.0, h as f64 / 2.0);
        let (s, c) = degrees.to_radians().sin_cos();
        let row_top = |r: u32| 0.12 * h as f64 + r as f64 * (0.76 * h as f64 / rows as f64);
        let page = GrayImage::from_fn(w, h, |x, y| {
            // Where this pixel was before turning.
            let (dx, dy) = (x as f64 - cx, y as f64 - cy);
            let (ux, uy) = (cx + dx * c + dy * s, cy - dx * s + dy * c);
            let in_row = (0..rows).any(|r| uy >= row_top(r) && uy < row_top(r) + 0.012 * h as f64);
            let in_word = ux > 0.1 * w as f64 && ux < 0.9 * w as f64 && !(ux as u32 / 9).is_multiple_of(7);
            Luma([if in_row && in_word { 20 } else { 245 }])
        });
        let boxes = (0..rows).map(|r| Rect::new(0.08, row_top(r) / h as f64 - 0.03, 0.84, 0.012 + 0.06)).collect();
        (page, boxes)
    }

    #[test]
    fn tilt_is_found_both_ways() {
        for degrees in [0.0, 4.0, -3.0, 1.5] {
            let (page, boxes) = text_page(900, 1200, 25, degrees);
            let found = tilt_degrees(&page, &boxes).unwrap();
            assert!((found - degrees).abs() < 0.3, "{degrees}° found as {found}°");
        }
    }

    #[test]
    fn no_tilt_without_text_structure() {
        let blank = GrayImage::from_pixel(400, 500, Luma([250]));
        assert_eq!(tilt_degrees(&blank, &[]), None);
        // A big dark blob (a photo) has no line structure.
        let blob = GrayImage::from_fn(400, 500, |x, y| {
            let d = ((x as f64 - 200.0).powi(2) + (y as f64 - 250.0).powi(2)).sqrt();
            Luma([if d < 120.0 { 30 } else { 250 }])
        });
        assert_eq!(tilt_degrees(&blob, &[]), None);
    }

    #[test]
    fn measurements_of_a_tilted_page_with_ink_at_an_edge() {
        let (mut page, boxes) = text_page(900, 1200, 20, 3.0);
        // A picture running into the left side, wider than the rim left out.
        for y in 0..1200 {
            for x in 0..40 {
                page.put_pixel(x, y, Luma([0]));
            }
        }
        let lines: Vec<TextLine> = boxes.iter().map(|b| TextLine::new("rivi", *b, 0.9)).collect();
        let m = measurements(&page, &lines, Edge::ALL.into_iter().collect());
        assert!(m.edge_ink[&Edge::Left] > 0.5);
        assert!(m.edge_ink[&Edge::Right] < 0.01);
        assert!((m.skew_degrees.unwrap() - 3.0).abs() < 0.3);
        assert!((m.mean_confidence.unwrap() - 0.9).abs() < 1e-9);
        let check = page_check::evaluate(&m);
        let kinds: Vec<_> = check.issues.iter().map(|i| i.kind).collect();
        use scanman_core::model::IssueKind;
        assert_eq!(kinds, [IssueKind::InkAtEdge, IssueKind::Tilted]);

        let two = measurements(&page, &lines[..2], BTreeSet::new());
        assert_eq!(two.skew_degrees, None, "too few lines to judge the tilt");
    }

    #[test]
    fn grayscale_scales_down_and_whitens_transparency() {
        let mut rgba = RgbaImage::from_pixel(2400, 1200, Rgba([0, 0, 0, 0]));
        rgba.put_pixel(0, 0, Rgba([0, 0, 0, 255]));
        let gray = grayscale(&DynamicImage::ImageRgba8(rgba), 1200);
        assert_eq!(gray.dimensions(), (1200, 600));
        assert!(gray.get_pixel(600, 300)[0] > 250, "transparent is paper");
        let small = grayscale(&DynamicImage::ImageLuma8(GrayImage::new(10, 20)), 1200);
        assert_eq!(small.dimensions(), (10, 20), "never scaled up");
    }
}
