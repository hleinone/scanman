//! A page's text as recognized: its OCR lines laid out as Markdown, around its image areas.

use std::collections::{BTreeSet, HashMap};

use crate::geometry::Rect;
use crate::markdown;
use crate::model::{Figure, Page};
use crate::{headings, tables};

/// Caption for an image tag whose area has none. The UI shows its own word; this one only
/// ends up in text the user hasn't edited.
pub const DEFAULT_CAPTION: &str = "Image";

impl Page {
    /// The page's text from OCR: the recognized lines, except those inside an image area (text
    /// that's part of a picture), with an image tag line for each area where it is on the
    /// page, tables as Markdown tables, headings marked, and the emphasis seen on the scan
    /// (`TextLine::styled`) kept in other lines.
    pub fn recognized_text(&self) -> String {
        let lines = self.ocr_lines.as_deref().unwrap_or_default();
        let areas = &self.figures;
        let kept: Vec<_> = lines.iter().filter(|l| areas.is_empty() || !is_inside(&l.bbox, areas)).collect();

        // Tables become Markdown tables where their first line was.
        let found_tables =
            tables::tables(&kept.iter().map(|l| tables::Line { text: &l.text, bbox: l.bbox }).collect::<Vec<_>>());
        let mut table_of: HashMap<usize, usize> = HashMap::new();
        for (t, table) in found_tables.iter().enumerate() {
            for &i in &table.line_indices {
                table_of.insert(i, t);
            }
        }
        // Headings get Markdown hashes; a heading on several lines becomes one.
        let others: Vec<usize> = (0..kept.len()).filter(|i| !table_of.contains_key(i)).collect();
        let heading_lines: Vec<headings::Line> = others
            .iter()
            .map(|&i| headings::Line { text: &kept[i].text, bbox: kept[i].bbox, stroke: kept[i].stroke })
            .collect();
        let mut heading_of: HashMap<usize, (usize, Vec<usize>)> = HashMap::new();
        for heading in headings::headings(&heading_lines) {
            let members: Vec<usize> = heading.lines.iter().map(|&k| others[k]).collect();
            for &m in &members {
                heading_of.insert(m, (heading.level, members.clone()));
            }
        }

        // Items in reading order, each with its centre height on the page.
        let mut items: Vec<(Vec<String>, f64)> = Vec::new();
        let mut placed_tables = BTreeSet::new();
        for (i, line) in kept.iter().enumerate() {
            if let Some(&t) = table_of.get(&i) {
                if placed_tables.insert(t) {
                    items.push((tables::markdown(&found_tables[t]), found_tables[t].top));
                }
                continue;
            }
            if let Some((level, members)) = heading_of.get(&i) {
                // The whole heading goes where its first line is.
                if Some(&i) != members.iter().min() {
                    continue;
                }
                let mut ordered = members.clone();
                ordered.sort_by(|&a, &b| kept[a].bbox.mid_y().total_cmp(&kept[b].bbox.mid_y()));
                let text = ordered.iter().map(|&k| kept[k].text.as_str()).collect::<Vec<_>>().join(" ");
                items.push((vec![format!("{} {text}", "#".repeat(*level))], line.bbox.mid_y()));
                continue;
            }
            items.push((vec![line.marked_text().to_owned()], line.bbox.mid_y()));
        }
        let mut out: Vec<Vec<String>> = items.iter().map(|i| i.0.clone()).collect();
        if !areas.is_empty() {
            // Each area's image tag goes before the first item whose centre is below its top.
            let mut placements: Vec<(usize, f64, String)> = areas
                .iter()
                .map(|figure| {
                    let top = figure.rect().min_y();
                    let index = items.iter().position(|i| i.1 > top).unwrap_or(items.len());
                    let caption = figure.caption.as_deref().unwrap_or(DEFAULT_CAPTION);
                    (index, top, markdown::tag(&figure.id, caption))
                })
                .collect();
            // Insert from the end so earlier indices stay valid; areas at one place keep their order.
            placements.sort_by(|a, b| (b.0, b.1).partial_cmp(&(a.0, a.1)).unwrap_or(std::cmp::Ordering::Equal));
            for (index, _, line) in placements {
                out.insert(index, vec![line]);
            }
        }
        out.concat().join("\n")
    }

    /// Recognized lines that lie inside an image area.
    pub fn recognized_lines_inside_areas(&self) -> Vec<&str> {
        if self.figures.is_empty() {
            return Vec::new();
        }
        self.ocr_lines.iter().flatten().filter(|l| is_inside(&l.bbox, &self.figures)).map(|l| l.text.as_str()).collect()
    }
}

/// Whether a line's box lies mostly (60 % or more of its area) inside one of the areas.
pub fn is_inside(bbox: &Rect, areas: &[Figure]) -> bool {
    let area = bbox.area();
    area > 0.0 && areas.iter().any(|f| f.quad.intersection_area(bbox) >= 0.6 * area)
}

#[cfg(test)]
mod tests {
    use crate::geometry::{Quad, Rect};
    use crate::model::{Figure, FigureSource, Page, TextLine};

    #[test]
    fn marks_headings_and_joins_a_two_line_title() {
        let mut page = Page::new("p.png");
        page.ocr_lines = Some(
            crate::headings::tests::page()
                .into_iter()
                .map(|(t, b, s)| TextLine { stroke: s, ..TextLine::new(t, b, 1.0) })
                .collect(),
        );
        let text = page.recognized_text();
        let lines: Vec<&str> = text.split('\n').collect();
        assert_eq!(
            lines[0],
            "# Kalastusseuran vuosikirja ja kokousten pöytäkirjat vuosilta 1962 - 1978 sekä lyhyt katsaus seuran vesialueisiin ja kalaistutuksiin järvillä"
        );
        assert_eq!(lines[1], "## Alkuvaiheet");
        assert_eq!(lines[2], "Seuran ensimmäinen kokous pidettiin 3.6.1962 kylän seuratalolla, ja paikalle");
        assert_eq!(lines.iter().filter(|l| crate::markdown::heading_level(l).is_some()).count(), 2);
        // Hand-edited text is left alone.
        page.edited_text = Some("Alkuvaiheet\nteksti".into());
        assert_eq!(page.text(), "Alkuvaiheet\nteksti");
    }

    #[test]
    fn emphasis_seen_on_the_scan_is_kept_but_not_in_headings() {
        let mut page = Page::new("p.png");
        let mut lines: Vec<TextLine> = crate::headings::tests::page()
            .into_iter()
            .map(|(t, b, s)| TextLine { stroke: s, ..TextLine::new(t, b, 1.0) })
            .collect();
        lines[0].styled = Some("**Ei** näin".into());
        let plain = lines.iter().position(|l| l.text.starts_with("Seuran ensimmäinen")).unwrap();
        lines[plain].styled = Some(lines[plain].text.replace("kokous", "*kokous*"));
        page.ocr_lines = Some(lines);
        let text = page.recognized_text();
        assert!(!text.contains("**Ei**"), "a heading line keeps its plain text");
        assert!(text.contains("ensimmäinen *kokous* pidettiin"), "{text}");
    }

    #[test]
    fn a_table_goes_where_its_first_line_was() {
        let mut page = Page::new("p.png");
        page.ocr_lines =
            Some(crate::tables::tests::members().into_iter().map(|(t, b)| TextLine::new(t, b, 1.0)).collect());
        let text = page.recognized_text();
        let lines: Vec<&str> = text.split('\n').collect();
        assert_eq!(lines.first(), Some(&"Jäsenluettelo kyläyhdistyksestä"));
        assert_eq!(lines[1], "|  |  |  |");
        assert_eq!(lines.last(), Some(&"Lähde: arkisto, jossa lista on säilytetty."));
        // Joining lines leaves the table as a block of its own.
        let joined = crate::line_joining::join(&text);
        assert!(joined.contains("|  |  |  |\n| --- | --- | --- |\n| Puheenjohtaja | toimitusjohtaja | Virtanen |"));
        assert!(joined.contains("Jäsenluettelo kyläyhdistyksestä\n\n|"), "{joined}");
    }

    #[test]
    fn image_tags_go_where_the_areas_are_and_text_inside_them_is_left_out() {
        let mut page = Page::new("p.png");
        page.ocr_lines = Some(vec![
            TextLine::new("Ensimmäinen rivi", Rect::new(0.1, 0.1, 0.6, 0.02), 0.9),
            TextLine::new("Kyltin teksti", Rect::new(0.3, 0.35, 0.2, 0.02), 0.9),
            TextLine::new("Viimeinen rivi", Rect::new(0.1, 0.8, 0.6, 0.02), 0.9),
        ]);
        let mut figure = Figure::new("kuva01", Quad::from_rect(Rect::new(0.2, 0.3, 0.5, 0.3)), FigureSource::Detected);
        figure.caption = Some("Valokuva".into());
        page.figures = vec![figure];
        assert_eq!(page.recognized_text(), "Ensimmäinen rivi\n![Valokuva](figure:kuva01)\nViimeinen rivi");
        assert_eq!(page.recognized_lines_inside_areas(), ["Kyltin teksti"]);
    }
}
