//! Image areas found on a page (the Swift version's `FigureDetection`, without Vision's
//! saliency: decided in the plan), and which areas are usable. The ink blocks themselves are
//! found in `scanman-image`; here, which of them are plausible pictures, given the recognized
//! lines. Everything in shares of the page, origin top-left.

use std::collections::HashSet;

use crate::geometry::{Point, Quad, Rect};
use crate::model::{Figure, FigureSource, TextLine};

/// Smallest and largest share of the page a detected area may cover.
pub const MIN_AREA: f64 = 0.015;
pub const MAX_AREA: f64 = 0.6;
/// A detected area's shortest side, as a share of the page.
pub const MIN_SIDE: f64 = 0.06;
/// Most of a detected area that recognized lines may cover.
pub const MAX_TEXT_COVERAGE: f64 = 0.25;
/// The smallest area that can be drawn or edited, as a share of the page's width and height.
pub const MIN_SIZE: f64 = 0.02;
/// A detected area this much like one already there (or one removed) isn't added again.
pub const SAME_AREA: f64 = 0.3;

/// The plausible image areas among `candidates` (blocks of ink, largest first): without a
/// caption their ink ran into, sizeable, not mostly text, and not mostly inside one kept
/// already.
pub fn detect(candidates: &[Rect], lines: &[TextLine]) -> Vec<Rect> {
    let mut kept: Vec<Rect> = Vec::new();
    for candidate in candidates {
        let Some(clipped) = candidate.intersection(&Rect::FULL) else { continue };
        let r = trimmed(clipped, lines);
        let area = r.area();
        if !(MIN_AREA..=MAX_AREA).contains(&area) || r.width.min(r.height) < MIN_SIDE || reads_as_text(&r, lines) {
            continue;
        }
        let inside_kept = kept.iter().any(|k| k.intersection(&r).is_some_and(|i| i.area() > 0.6 * k.area().min(area)));
        if !inside_kept {
            kept.push(r);
        }
    }
    kept
}

/// The area without the caption its ink ran into: a line crossing its top or bottom edge, or
/// a wide one (40 %+ of its width) lying along that edge, within a line's height of it. A
/// form's text inside a picture is narrower, or away from the edges, and stays inside.
fn trimmed(rect: Rect, lines: &[TextLine]) -> Rect {
    let (mut top, mut bottom) = (rect.min_y(), rect.max_y());
    let mut changed = true;
    while changed {
        changed = false;
        for line in lines.iter().map(|l| l.bbox) {
            if line.max_x() <= rect.min_x() || line.min_x() >= rect.max_x() {
                continue;
            }
            if !(line.min_y() > top || line.max_y() < bottom) {
                continue;
            }
            let wide = line.width >= rect.width * 0.4;
            // At the bottom edge: the area ends above the line.
            if line.min_y() < bottom
                && line.min_y() > top
                && (line.max_y() > bottom || (wide && bottom - line.max_y() <= line.height))
            {
                bottom = line.min_y();
                changed = true;
            }
            // At the top edge: it starts below the line.
            if line.max_y() > top
                && line.max_y() < bottom
                && (line.min_y() < top || (wide && line.min_y() - top <= line.height))
            {
                top = line.max_y();
                changed = true;
            }
        }
    }
    Rect::new(rect.x, top, rect.width, (bottom - top).max(0.0))
}

/// Mostly text: covered by recognized lines, many lines, or several lines of prose.
fn reads_as_text(rect: &Rect, lines: &[TextLine]) -> bool {
    if text_coverage(rect, lines) > MAX_TEXT_COVERAGE {
        return true;
    }
    let inside: Vec<&TextLine> = lines.iter().filter(|l| contains(rect, l.bbox.mid_x(), l.bbox.mid_y())).collect();
    let characters: usize = inside.iter().map(|l| l.text.chars().count()).sum();
    inside.len() >= 20 || (inside.len() >= 3 && characters > 25 * inside.len())
}

fn contains(r: &Rect, x: f64, y: f64) -> bool {
    x >= r.min_x() && x <= r.max_x() && y >= r.min_y() && y <= r.max_y()
}

/// The share of `rect` the lines cover (overlaps counted once, by sampling a grid).
fn text_coverage(rect: &Rect, lines: &[TextLine]) -> f64 {
    let relevant: Vec<Rect> = lines.iter().map(|l| l.bbox).filter(|b| b.intersection(rect).is_some()).collect();
    if relevant.is_empty() {
        return 0.0;
    }
    const STEPS: usize = 40;
    let mut covered = 0;
    for i in 0..STEPS {
        for j in 0..STEPS {
            let x = rect.min_x() + rect.width * (i as f64 + 0.5) / STEPS as f64;
            let y = rect.min_y() + rect.height * (j as f64 + 0.5) / STEPS as f64;
            if relevant.iter().any(|b| contains(b, x, y)) {
                covered += 1;
            }
        }
    }
    covered as f64 / (STEPS * STEPS) as f64
}

/// Convex, on the page and big enough to be an area.
pub fn is_usable(quad: &Quad) -> bool {
    let b = quad.bounding_box();
    let on_page = quad.points().iter().all(|p: &Point| (0.0..=1.0).contains(&p.x) && (0.0..=1.0).contains(&p.y));
    on_page && quad.is_convex() && b.width >= MIN_SIZE && b.height >= MIN_SIZE && quad.area() >= MIN_SIZE * MIN_SIZE
}

/// `current` with the `detected` areas added that aren't like one already there or one the
/// user removed (`dismissed`); new ids avoid `used`, which gets them.
pub fn with_detected(
    current: &[Figure],
    detected: &[Rect],
    dismissed: &[Figure],
    used: &mut HashSet<String>,
) -> Vec<Figure> {
    let mut figures = current.to_vec();
    for rect in detected {
        if figures.iter().chain(dismissed).any(|f| f.rect().overlap(rect) > SAME_AREA) {
            continue;
        }
        let id = Figure::new_id(used);
        used.insert(id.clone());
        figures.push(Figure::new(id, Quad::from_rect(*rect), FigureSource::Detected));
    }
    figures
}

#[cfg(test)]
mod tests {
    use super::*;

    fn line(text: &str, rect: Rect) -> TextLine {
        TextLine::new(text, rect, 0.9)
    }

    #[test]
    fn a_picture_is_kept_and_its_caption_trimmed_off() {
        // A block of ink whose bottom ran into a wide caption line under it.
        let block = Rect::new(0.2, 0.3, 0.5, 0.32);
        let caption = line("Kuva 1. Mökki järven rannalla kesällä", Rect::new(0.2, 0.6, 0.5, 0.02));
        let found = detect(&[block], &[caption]);
        assert_eq!(found.len(), 1);
        assert!((found[0].max_y() - 0.6).abs() < 1e-9, "{:?}", found[0]);
        assert!((found[0].min_y() - 0.3).abs() < 1e-9);
    }

    #[test]
    fn text_small_and_doubled_areas_are_left_out() {
        let prose: Vec<TextLine> = (0..6)
            .map(|i| {
                line(
                    "Tämä on pitkä rivi tavallista tekstiä kirjeessä",
                    Rect::new(0.1, 0.1 + 0.03 * i as f64, 0.8, 0.02),
                )
            })
            .collect();
        assert!(detect(&[Rect::new(0.1, 0.1, 0.8, 0.18)], &prose).is_empty(), "text");
        assert!(detect(&[Rect::new(0.1, 0.1, 0.05, 0.05)], &[]).is_empty(), "too small");
        assert!(detect(&[Rect::new(0.0, 0.0, 0.9, 0.9)], &[]).is_empty(), "too big");
        let both = detect(&[Rect::new(0.1, 0.5, 0.4, 0.3), Rect::new(0.12, 0.52, 0.3, 0.25)], &[]);
        assert_eq!(both.len(), 1, "the one mostly inside the other");
    }

    #[test]
    fn usable_areas() {
        assert!(is_usable(&Quad::from_rect(Rect::new(0.1, 0.1, 0.2, 0.2))));
        assert!(!is_usable(&Quad::from_rect(Rect::new(0.1, 0.1, 0.01, 0.2))), "too thin");
        assert!(!is_usable(&Quad::from_rect(Rect::new(0.9, 0.1, 0.2, 0.2))), "off the page");
        let crossed =
            Quad::from_points([Point::new(0.1, 0.1), Point::new(0.3, 0.3), Point::new(0.3, 0.1), Point::new(0.1, 0.3)]);
        assert!(!is_usable(&crossed), "not convex");
    }

    #[test]
    fn detected_areas_are_added_once_and_not_after_removal() {
        let mut used = HashSet::new();
        let first = with_detected(&[], &[Rect::new(0.1, 0.1, 0.3, 0.3)], &[], &mut used);
        assert_eq!(first.len(), 1);
        assert_eq!(first[0].source, FigureSource::Detected);
        let again = with_detected(&first, &[Rect::new(0.11, 0.1, 0.3, 0.3)], &[], &mut used);
        assert_eq!(again.len(), 1, "the same area");
        let removed = with_detected(&[], &[Rect::new(0.1, 0.1, 0.3, 0.3)], &first, &mut used);
        assert!(removed.is_empty(), "removed by the user");
    }
}
