//! "Was the whole page captured?": the rules that turn measurements of a scan into issues.
//! Measuring (OCR boxes, pixels) happens elsewhere; these rules are pure.

use std::collections::{BTreeMap, BTreeSet};

use crate::geometry::Rect;
use crate::model::{Edge, Issue, IssueKind, PageCheck, Severity};

/// What the checks are computed from.
#[derive(Debug, Clone, Default)]
pub struct Measurements {
    /// Recognized text line boxes, normalized, origin top-left.
    pub text_boxes: Vec<Rect>,
    /// Mean OCR confidence, 0…1.
    pub mean_confidence: Option<f64>,
    /// Share of dark pixels in a thin strip along each edge of the scan.
    pub edge_ink: BTreeMap<Edge, f64>,
    /// Share of dark pixels in the whole scan.
    pub dark_ratio: f64,
    /// How much the text lines are tilted, in degrees.
    pub skew_degrees: Option<f64>,
}

/// Text closer than this (as a share of the page size) to the border counts as touching it.
pub const EDGE_MARGIN: f64 = 0.006;
/// Share of dark pixels in an edge strip above which the edge counts as having ink on it.
pub const EDGE_INK_THRESHOLD: f64 = 0.015;
/// Grey level below which a pixel is dark.
pub const DARK_LEVEL: u8 = 110;
/// Mean line confidence (Tesseract's 0–100 scaled to 0…1) under which a page with text is
/// hard to read. Vision's threshold was 0.5; Tesseract is surer of itself on the same copy:
/// on generated test pages, 0.85 went with about 4 % of the characters wrong, 0.69 with 9 %,
/// 0.60 with 16 % and 0.34 with most of them (`scanman-ocr/tests/read.rs`). Pages under 0.75
/// are worth Improve with AI.
pub const HARD_TO_READ: f64 = 0.75;

/// Turns measurements into issues the user sees.
pub fn evaluate(m: &Measurements) -> PageCheck {
    let mut check = PageCheck::default();

    // 1. Text running into the border means part of the page is almost certainly missing.
    let mut text_edges = BTreeSet::new();
    for b in &m.text_boxes {
        if b.min_y() <= EDGE_MARGIN {
            text_edges.insert(Edge::Top);
        }
        if b.max_y() >= 1.0 - EDGE_MARGIN {
            text_edges.insert(Edge::Bottom);
        }
        if b.min_x() <= EDGE_MARGIN {
            text_edges.insert(Edge::Left);
        }
        if b.max_x() >= 1.0 - EDGE_MARGIN {
            text_edges.insert(Edge::Right);
        }
    }
    for edge in Edge::ALL {
        if text_edges.contains(&edge) {
            check.issues.push(Issue::new(Severity::Error, IssueKind::TextAtEdge).at(edge));
        }
    }

    // 2. Ink along the border (drawings, stamps, handwriting not read) may also be cut off.
    for edge in Edge::ALL {
        if !text_edges.contains(&edge) && m.edge_ink.get(&edge).is_some_and(|&s| s > EDGE_INK_THRESHOLD) {
            check.issues.push(Issue::new(Severity::Warning, IssueKind::InkAtEdge).at(edge));
        }
    }

    // 3. Tilted page.
    if let Some(skew) = m.skew_degrees.filter(|s| s.abs() > 2.0) {
        check.issues.push(Issue::new(Severity::Warning, IssueKind::Tilted).degrees(skew.abs().round() as i32));
    }

    // 4. Blank or unreadable page.
    if m.text_boxes.is_empty() {
        let kind = if m.dark_ratio < 0.0005 { IssueKind::Blank } else { IssueKind::NoText };
        check.issues.push(Issue::new(Severity::Warning, kind));
    } else if m.mean_confidence.is_some_and(|c| c < HARD_TO_READ) && m.text_boxes.len() >= 3 {
        check.issues.push(Issue::new(Severity::Warning, IssueKind::HardToRead));
    }
    check
}

/// Dark-pixel share along each edge and overall. `pixels` is grayscale, top row first.
pub fn ink_stats(pixels: &[u8], width: usize, height: usize) -> (BTreeMap<Edge, f64>, f64) {
    let (w, h) = (width, height);
    let side = w.min(h);
    let strip = side.min(2.max((side as f64 * 0.004) as usize));
    let dark_share = |xs: std::ops::Range<usize>, ys: std::ops::Range<usize>| {
        let (mut dark, mut count) = (0usize, 0usize);
        for y in ys {
            let row = &pixels[y * w..y * w + w];
            for &p in &row[xs.clone()] {
                dark += usize::from(p < DARK_LEVEL);
                count += 1;
            }
        }
        if count == 0 { 0.0 } else { dark as f64 / count as f64 }
    };
    let edges = BTreeMap::from([
        (Edge::Top, dark_share(0..w, 0..strip)),
        (Edge::Bottom, dark_share(0..w, h - strip..h)),
        (Edge::Left, dark_share(0..strip, 0..h)),
        (Edge::Right, dark_share(w - strip..w, 0..h)),
    ]);
    (edges, dark_share(0..w, 0..h))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn text_page() -> Measurements {
        Measurements {
            text_boxes: vec![Rect::new(0.2, 0.48, 0.5, 0.02)],
            mean_confidence: Some(0.9),
            dark_ratio: 0.02,
            ..Default::default()
        }
    }

    #[test]
    fn a_clean_page_has_no_issues() {
        let m = Measurements {
            text_boxes: vec![
                Rect::new(0.1, 0.18, 0.7, 0.02),
                Rect::new(0.1, 0.28, 0.7, 0.02),
                Rect::new(0.1, 0.38, 0.7, 0.02),
            ],
            mean_confidence: Some(0.95),
            dark_ratio: 0.03,
            skew_degrees: Some(0.3),
            ..Default::default()
        };
        assert_eq!(evaluate(&m).worst(), Severity::Ok);
    }

    #[test]
    fn text_at_an_edge_is_an_error() {
        let m = Measurements { text_boxes: vec![Rect::new(0.1, 0.0, 0.5, 0.01)], ..text_page() };
        let check = evaluate(&m);
        assert_eq!(check.worst(), Severity::Error);
        assert_eq!(check.flagged_edges(), BTreeSet::from([Edge::Top]));
        let bottom = Measurements { text_boxes: vec![Rect::new(0.1, 0.99, 0.5, 0.01)], ..text_page() };
        assert_eq!(evaluate(&bottom).flagged_edges(), BTreeSet::from([Edge::Bottom]));
    }

    #[test]
    fn ink_at_an_edge_is_a_warning() {
        let m = Measurements { edge_ink: BTreeMap::from([(Edge::Right, 0.05)]), ..text_page() };
        let check = evaluate(&m);
        assert_eq!(check.worst(), Severity::Warning);
        assert_eq!(check.flagged_edges(), BTreeSet::from([Edge::Right]));
    }

    #[test]
    fn blank_and_textless_pages() {
        let blank = evaluate(&Measurements::default());
        assert_eq!(blank.worst(), Severity::Warning);
        assert_eq!(blank.issues[0].kind, IssueKind::Blank);
        let drawing = evaluate(&Measurements { dark_ratio: 0.1, ..Default::default() });
        assert_eq!(drawing.issues[0].kind, IssueKind::NoText);
    }

    #[test]
    fn tilted_and_hard_to_read_pages() {
        let tilted = evaluate(&Measurements { skew_degrees: Some(-4.4), ..text_page() });
        assert_eq!(tilted.issues, vec![Issue::new(Severity::Warning, IssueKind::Tilted).degrees(4)]);
        let lines = vec![Rect::new(0.1, 0.2, 0.5, 0.02); 3];
        let poor = evaluate(&Measurements { text_boxes: lines.clone(), mean_confidence: Some(0.7), ..text_page() });
        assert_eq!(poor.issues[0].kind, IssueKind::HardToRead);
        let fair = evaluate(&Measurements { text_boxes: lines, mean_confidence: Some(0.8), ..text_page() });
        assert!(fair.issues.is_empty());
    }

    #[test]
    fn ink_stats_find_a_dark_edge() {
        let (w, h) = (100, 100);
        let mut pixels = vec![255u8; w * h];
        for y in 0..h {
            pixels[y * w] = 0;
            pixels[y * w + 1] = 0;
        }
        let (edges, total) = ink_stats(&pixels, w, h);
        assert!(edges[&Edge::Left] > 0.5);
        assert_eq!(edges[&Edge::Right], 0.0);
        assert!((total - 0.02).abs() < 1e-9);
    }
}
