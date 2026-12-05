//! "Was the whole page captured?": the rules that turn measurements of a scan into issues.
//! Measuring (OCR boxes, pixels) happens elsewhere; these rules are pure.
//!
//! A page is cut off only where the scanner's glass ended: where its area reaches the scan's
//! border (the paper went on past what was scanned). Text or ink near the area's sides
//! elsewhere is normal (printed borders, pictures running to the paper's edge, the paper
//! edge's shadow), so those sides are never flagged.

use std::collections::{BTreeMap, BTreeSet};

use crate::geometry::{PageRect, Rect};
use crate::model::{Edge, Issue, IssueKind, PageCheck, Severity};

/// What the checks are computed from.
#[derive(Debug, Clone, Default)]
pub struct Measurements {
    /// Recognized text line boxes, normalized, origin top-left.
    pub text_boxes: Vec<Rect>,
    /// Mean OCR confidence, 0…1.
    pub mean_confidence: Option<f64>,
    /// The page's sides where its area reaches the scan's border (`open_edges`): only there
    /// can the scanner have cut it off.
    pub open_edges: BTreeSet<Edge>,
    /// How much of each side's length has ink just inside it, past the rim where the lid's
    /// shadow and the glass's dark edge lie (`ink_stats`).
    pub edge_ink: BTreeMap<Edge, f64>,
    /// Share of dark pixels in the whole scan.
    pub dark_ratio: f64,
    /// How much the text lines are tilted, in degrees.
    pub skew_degrees: Option<f64>,
}

/// Text closer than this (as a share of the page size) to the border counts as touching it.
pub const EDGE_MARGIN: f64 = 0.006;
/// Share of a side's length with ink just inside it above which the page may go on past it.
pub const EDGE_INK_THRESHOLD: f64 = 0.05;
/// An area side whose middle is this close to the scan's border (as a share of the scan's
/// shorter side; about 5 px at 300 dpi) reaches it.
pub const OPEN_EDGE_TOLERANCE: f64 = 0.002;
/// Left out along a side when looking for ink (as a share of the page's shorter side): the
/// lid's shadow and the glass's dark rim lie there.
pub const EDGE_RIM: f64 = 0.012;
/// How deep past the rim ink is looked for.
pub const EDGE_BAND: f64 = 0.015;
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
        for (edge, touches) in [
            (Edge::Top, b.min_y() <= EDGE_MARGIN),
            (Edge::Bottom, b.max_y() >= 1.0 - EDGE_MARGIN),
            (Edge::Left, b.min_x() <= EDGE_MARGIN),
            (Edge::Right, b.max_x() >= 1.0 - EDGE_MARGIN),
        ] {
            if touches && m.open_edges.contains(&edge) {
                text_edges.insert(edge);
            }
        }
    }
    for edge in Edge::ALL {
        if text_edges.contains(&edge) {
            check.issues.push(Issue::new(Severity::Error, IssueKind::TextAtEdge).at(edge));
        }
    }

    // 2. Ink along the border (pictures, stamps, handwriting not read) may also be cut off.
    for edge in Edge::ALL {
        if !text_edges.contains(&edge)
            && m.open_edges.contains(&edge)
            && m.edge_ink.get(&edge).is_some_and(|&s| s > EDGE_INK_THRESHOLD)
        {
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

/// The page's sides where its area on a `w` × `h` scan reaches the scan's border. The page's
/// top is the side nearest the scan's top, and so on (the area turns at most 45°). A side
/// counts by its middle: a turned area whose corner alone touches the border is inside.
pub fn open_edges(rect: &PageRect, w: f64, h: f64) -> BTreeSet<Edge> {
    let tolerance = OPEN_EDGE_TOLERANCE * w.min(h);
    let c = rect.corners(w, h);
    let mid = |a: usize, b: usize| ((c[a].x + c[b].x) / 2.0, (c[a].y + c[b].y) / 2.0);
    [
        (Edge::Top, mid(0, 1).1 <= tolerance),
        (Edge::Right, mid(1, 2).0 >= w - tolerance),
        (Edge::Bottom, mid(2, 3).1 >= h - tolerance),
        (Edge::Left, mid(3, 0).0 <= tolerance),
    ]
    .into_iter()
    .filter_map(|(edge, open)| open.then_some(edge))
    .collect()
}

/// For each side, the share of its length with a dark pixel in a band just inside it (past
/// `EDGE_RIM`, `EDGE_BAND` deep), and the dark share of the whole page. `pixels` is
/// grayscale, top row first.
pub fn ink_stats(pixels: &[u8], width: usize, height: usize) -> (BTreeMap<Edge, f64>, f64) {
    let (w, h) = (width, height);
    if w == 0 || h == 0 {
        return (BTreeMap::new(), 0.0);
    }
    let side = w.min(h) as f64;
    let rim = (side * EDGE_RIM).round() as usize;
    let band = ((side * EDGE_BAND).round() as usize).max(2);
    let dark = |x: usize, y: usize| pixels[y * w + x] < DARK_LEVEL;
    // Along a side of `length`, how many positions have ink at depth `rim..rim + band`.
    let covered = |length: usize, depth_limit: usize, at: &dyn Fn(usize, usize) -> bool| {
        let depths = rim.min(depth_limit)..(rim + band).min(depth_limit);
        let hits = (0..length).filter(|&i| depths.clone().any(|d| at(i, d))).count();
        hits as f64 / length as f64
    };
    let edges = BTreeMap::from([
        (Edge::Top, covered(w, h, &|i, d| dark(i, d))),
        (Edge::Bottom, covered(w, h, &|i, d| dark(i, h - 1 - d))),
        (Edge::Left, covered(h, w, &|i, d| dark(d, i))),
        (Edge::Right, covered(h, w, &|i, d| dark(w - 1 - d, i))),
    ]);
    let total = pixels.iter().filter(|&&p| p < DARK_LEVEL).count() as f64 / pixels.len() as f64;
    (edges, total)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn text_page() -> Measurements {
        Measurements {
            text_boxes: vec![Rect::new(0.2, 0.48, 0.5, 0.02)],
            mean_confidence: Some(0.9),
            dark_ratio: 0.02,
            open_edges: Edge::ALL.into_iter().collect(),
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
        let m = Measurements { edge_ink: BTreeMap::from([(Edge::Right, 0.2)]), ..text_page() };
        let check = evaluate(&m);
        assert_eq!(check.worst(), Severity::Warning);
        assert_eq!(check.flagged_edges(), BTreeSet::from([Edge::Right]));
        let speck = Measurements { edge_ink: BTreeMap::from([(Edge::Right, 0.01)]), ..text_page() };
        assert!(evaluate(&speck).issues.is_empty());
    }

    #[test]
    fn only_sides_at_the_scans_border_are_flagged() {
        // The area inside the glass on the right and at the bottom.
        let open = BTreeSet::from([Edge::Top, Edge::Left]);
        let m = Measurements {
            text_boxes: vec![Rect::new(0.1, 0.99, 0.5, 0.01), Rect::new(0.0, 0.5, 0.3, 0.01)],
            edge_ink: BTreeMap::from([(Edge::Right, 0.5), (Edge::Top, 0.3)]),
            open_edges: open,
            ..text_page()
        };
        let check = evaluate(&m);
        assert_eq!(check.flagged_edges(), BTreeSet::from([Edge::Top, Edge::Left]));
        assert_eq!(check.issues[0], Issue::new(Severity::Error, IssueKind::TextAtEdge).at(Edge::Left));
    }

    #[test]
    fn the_sides_at_the_border_are_found() {
        let (w, h) = (2480.0, 3508.0);
        assert_eq!(open_edges(&PageRect::FULL, w, h), Edge::ALL.into_iter().collect());
        let inside = PageRect { x: 0.5, y: 0.5, width: 0.8, height: 0.8, angle: 2.0 };
        assert!(open_edges(&inside, w, h).is_empty());
        // Pushed against the top-left corner.
        let corner = PageRect::from_rect(Rect::new(0.0, 0.001, 0.7, 0.7));
        assert_eq!(open_edges(&corner, w, h), BTreeSet::from([Edge::Top, Edge::Left]));
        // Turned, its top's middle at the border.
        let turned = PageRect { angle: 1.0, ..PageRect::from_rect(Rect::new(0.2, 0.001, 0.6, 0.7)) };
        assert_eq!(open_edges(&turned, w, h), BTreeSet::from([Edge::Top]));
        // Turned so that only a corner touches the top: inside.
        let touching = PageRect { angle: 1.0, ..PageRect::from_rect(Rect::new(0.2, 0.004, 0.6, 0.7)) };
        assert!(open_edges(&touching, w, h).is_empty());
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
    fn ink_stats_look_past_the_rim() {
        let (w, h) = (1000, 1000);
        let mut pixels = vec![255u8; w * h];
        // A dark rim along the left (the lid's shadow): left out.
        for y in 0..h {
            for x in 0..8 {
                pixels[y * w + x] = 20;
            }
        }
        // Print cut off at the right: short dark marks in 30 % of the rows, from the border in.
        for y in (0..h).filter(|y| y % 10 < 3) {
            for x in w - 60..w - 20 {
                pixels[y * w + x] = 30;
            }
        }
        let (edges, total) = ink_stats(&pixels, w, h);
        assert_eq!(edges[&Edge::Left], 0.0, "the rim isn't ink");
        assert!((edges[&Edge::Right] - 0.3).abs() < 0.01, "{edges:?}");
        assert!(edges[&Edge::Top] < EDGE_INK_THRESHOLD, "only the ends of the top side: {edges:?}");
        assert!(total > 0.01);
    }
}
