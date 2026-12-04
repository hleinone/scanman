//! Headings among recognized lines: a short line, set apart from the text above it and not
//! ending a sentence, that's printed bold (thicker strokes than the page's typical line) or
//! clearly larger. Adjacent such lines are one heading.

use crate::geometry::Rect;
use crate::markdown::is_list_item;
use crate::text::{median, trim_spaces};

/// A recognized line as the rules see it.
#[derive(Debug, Clone, PartialEq)]
pub struct Line<'a> {
    pub text: &'a str,
    /// Normalized, origin top-left.
    pub bbox: Rect,
    pub stroke: Option<f64>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Heading {
    /// Indices of its lines, top first.
    pub lines: Vec<usize>,
    /// 1 or 2.
    pub level: usize,
}

pub const BOLD_RATIO: f64 = 1.3;
pub const LARGE_RATIO: f64 = 1.35;
pub const MAX_LENGTH: usize = 90;
pub const MAX_LINES: usize = 3;

pub fn headings(lines: &[Line]) -> Vec<Heading> {
    if lines.len() < 3 {
        return Vec::new();
    }
    let line_height = median(lines.iter().map(|l| l.bbox.height)).unwrap_or(0.0);
    let typical_stroke = median(lines.iter().filter_map(|l| l.stroke));
    let mut order: Vec<usize> = (0..lines.len()).collect();
    order.sort_by(|&a, &b| lines[a].bbox.mid_y().total_cmp(&lines[b].bbox.mid_y()));

    let large = |i: usize| lines[i].bbox.height >= line_height * LARGE_RATIO;
    let candidate = |i: usize| {
        let text = trim_spaces(lines[i].text);
        let Some(last) = text.chars().last() else { return false };
        if text.chars().count() > MAX_LENGTH || ".,;:!?…".contains(last) || is_list_item(text) {
            return false;
        }
        let bold = match (typical_stroke, lines[i].stroke) {
            (Some(t), Some(s)) => s >= t * BOLD_RATIO,
            _ => false,
        };
        bold || large(i)
    };
    // Space between the bottom of line a and the top of line b (b below a).
    let gap = |a: usize, b: usize| lines[b].bbox.min_y() - lines[a].bbox.max_y();

    let mut found = Vec::new();
    let mut k = 0;
    while k < order.len() {
        if !candidate(order[k]) {
            k += 1;
            continue;
        }
        let mut group = vec![order[k]];
        while group.len() < MAX_LINES && k + group.len() < order.len() {
            let next = order[k + group.len()];
            if !candidate(next) || gap(*group.last().unwrap(), next) >= line_height * 0.5 {
                break;
            }
            group.push(next);
        }
        // Set apart from what's above it (or the first thing on the page).
        let isolated = k == 0 || gap(order[k - 1], group[0]) >= line_height * 0.4;
        let size = group.len();
        if isolated {
            let level = if group.iter().any(|&i| large(i)) || size >= 2 || k == 0 { 1 } else { 2 };
            found.push(Heading { lines: group, level });
        }
        k += size;
    }
    found
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;

    /// A line at a top, full text width, with a stroke thickness.
    pub(crate) fn line(text: &str, top: f64, height: f64, stroke: Option<f64>) -> (String, Rect, Option<f64>) {
        (text.to_owned(), Rect::new(0.07, top, 0.75, height), stroke)
    }

    /// A made-up page: a two-line bold title, a bold subheading, body text with a bold-looking
    /// short line that ends a sentence and one inside a paragraph.
    pub(crate) fn page() -> Vec<(String, Rect, Option<f64>)> {
        let h = 0.018;
        let mut lines = vec![
            line("Kalastusseuran vuosikirja ja kokousten pöytäkirjat vuosilta 1962 - 1978 sekä", 0.078, h, Some(0.1)),
            line("lyhyt katsaus seuran vesialueisiin ja kalaistutuksiin järvillä", 0.096, h, Some(0.1)),
            line("Alkuvaiheet", 0.132, h, Some(0.16)),
            line("Seuran ensimmäinen kokous pidettiin 3.6.1962 kylän seuratalolla, ja paikalle", 0.15, h, Some(0.07)),
            line("saapui kolmisenkymmentä kalastajaa lähikylistä. Pöytäkirjan laati jo silloin", 0.168, h, Some(0.07)),
            line("sihteeri, joka jatkoi tehtävässä 1970.", 0.186, h, Some(0.11)),
            line("Verkkokalastuksen säännöt herättivät väittelyä heti ensimmäisellä kaudella", 0.23, h, Some(0.07)),
            line("kun rahastonhoitaja Lehtonen", 0.248, h, Some(0.11)),
            line("ehdotti, että verkkojen silmäkoko päätetään yhteisesti", 0.266, h, Some(0.07)),
        ];
        for i in 0..8 {
            lines.push(line(
                &format!("tavallinen leipätekstin rivi numero {i} joka jatkuu sivun leveydeltä"),
                0.284 + i as f64 * 0.018,
                h,
                Some(0.07),
            ));
        }
        lines
    }

    fn view(lines: &[(String, Rect, Option<f64>)]) -> Vec<Line<'_>> {
        lines.iter().map(|(t, b, s)| Line { text: t, bbox: *b, stroke: *s }).collect()
    }

    #[test]
    fn bold_title_and_subheading() {
        let page = page();
        assert_eq!(
            headings(&view(&page)),
            vec![Heading { lines: vec![0, 1], level: 1 }, Heading { lines: vec![2], level: 2 }]
        );
    }

    #[test]
    fn a_larger_line_is_a_heading_even_without_strokes() {
        let mut lines: Vec<_> = page().into_iter().map(|(t, b, _)| (t, b, None)).collect();
        lines[6] = ("Kesäjuhlat".to_owned(), Rect::new(0.07, 0.214, 0.2, 0.03), None);
        assert_eq!(headings(&view(&lines)), vec![Heading { lines: vec![6], level: 1 }]);
    }

    #[test]
    fn too_few_lines_have_no_headings() {
        let lines = vec![line("Otsikko", 0.1, 0.03, Some(0.2)), line("teksti", 0.2, 0.018, Some(0.07))];
        assert!(headings(&view(&lines)).is_empty());
    }
}
