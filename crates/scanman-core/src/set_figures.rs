//! Image areas on a set's pages, and their image tags in the pages' texts and the document
//! text (the Swift version's `DocumentSet+Figures`): areas found when reading, drawn, moved,
//! fitted and removed. `rows` everywhere is the page's rows of writing (`scan_rows::detect`),
//! for placing a new tag where its area is on the page.

use std::collections::HashSet;

use uuid::Uuid;

use crate::document_text::{self};
use crate::error::{Error, Result};
use crate::figures;
use crate::geometry::{Quad, Rect};
use crate::markdown;
use crate::model::{Figure, FigureSource, Page};
use crate::recognized_text::DEFAULT_CAPTION;
use crate::scan_rows;
use crate::set::DocumentSet;

impl DocumentSet {
    /// Every id an area of the set has or had (removed ones too), and every tag in the
    /// document text and in `text`: a new area's id is none of them.
    fn used_figure_ids(&self, text: &str) -> HashSet<String> {
        let mut used: HashSet<String> = self
            .pages()
            .iter()
            .flat_map(|p| p.figures.iter().chain(&p.dismissed_figures))
            .map(|f| f.id.clone())
            .collect();
        used.extend(markdown::tag_ids(text));
        if let Some(doc) = self.document() {
            used.extend(markdown::tag_ids(&doc.text));
        }
        used
    }

    fn page_index(&self, id: Uuid) -> Result<usize> {
        self.pages().iter().position(|p| p.id == id).ok_or(Error::NoPage(id))
    }

    /// Areas found on page `id` when it was read (`detected`, blocks of ink that look like
    /// pictures): those not there already, nor removed by the user, are added, with their
    /// tags in the page's text. Returns whether any were added.
    pub fn add_detected_figures(&mut self, id: Uuid, detected: &[Rect], rows: &[Rect]) -> Result<bool> {
        let index = self.page_index(id)?;
        let mut used = self.used_figure_ids("");
        let page = &self.pages()[index];
        let figures = figures::with_detected(&page.figures, detected, &page.dismissed_figures, &mut used);
        let added: Vec<String> = figures[page.figures.len()..].iter().map(|f| f.id.clone()).collect();
        if added.is_empty() {
            return Ok(false);
        }
        self.update_page(id, |p| p.figures = figures)?;
        for figure in &added {
            self.insert_tag(index, figure, true, DEFAULT_CAPTION, rows);
        }
        self.drop_recognized_text_inside_areas(index);
        self.save()?;
        Ok(true)
    }

    /// A new area drawn on page `id`'s scan. Before combining its tag goes into the page's
    /// text; after combining into the page's section of the document text too, where the area
    /// is on the page. `tag`: a tag already in the document text without an area, which gets
    /// this one (nothing more goes into the document text then). Returns the area's id.
    pub fn add_figure(
        &mut self,
        id: Uuid,
        quad: Quad,
        tag: Option<&str>,
        caption: &str,
        rows: &[Rect],
    ) -> Result<String> {
        let index = self.page_index(id)?;
        if !figures::is_usable(&quad) {
            return Err(Error::InvalidArea);
        }
        let page_text = self.pages()[index].text();
        let figure = match tag {
            Some(tag) => tag.to_owned(),
            None => Figure::new_id(&self.used_figure_ids(&page_text)),
        };
        self.update_page(id, |p| p.figures.push(Figure::new(figure.clone(), quad, FigureSource::User)))?;
        let combined = self.document().is_some() && self.marker_number(id).is_some();
        let id_now = self.insert_tag(index, &figure, tag.is_none(), caption, rows);
        self.drop_recognized_text_inside_areas(index);
        if combined && tag.is_none() {
            let number = self.marker_number(id).expect("checked above");
            let page = &self.pages()[index];
            let mut doc = self.document().expect("checked above").clone();
            let mut lines: Vec<String> = doc.text.split('\n').map(str::to_owned).collect();
            let section = document_text::section_lines(number, &lines);
            let at = section.start + insertion_index(page, quad.bounding_box().min_y(), &lines[section.clone()], rows);
            if !markdown::has_tag(&id_now, &doc.text) {
                lines.insert(at.min(lines.len()), markdown::tag(&id_now, caption));
                doc.text = lines.join("\n");
                self.set_document(Some(doc))?;
            }
        }
        self.save()?;
        Ok(id_now)
    }

    /// An area's corners moved (or fitted to the photo's).
    pub fn update_figure(&mut self, id: Uuid, figure: &str, quad: Quad) -> Result<()> {
        let index = self.page_index(id)?;
        if !figures::is_usable(&quad) {
            return Err(Error::InvalidArea);
        }
        if !self.pages()[index].figures.iter().any(|f| f.id == figure) {
            return Err(Error::NoFigure(figure.to_owned()));
        }
        self.update_page(id, |p| {
            if let Some(f) = p.figures.iter_mut().find(|f| f.id == figure) {
                f.quad = quad;
            }
        })?;
        self.drop_recognized_text_inside_areas(index);
        self.save()
    }

    /// Removes an area and its tags from the page's texts and the document text.
    pub fn remove_figure(&mut self, id: Uuid, figure: &str) -> Result<()> {
        let index = self.page_index(id)?;
        let text = self.pages()[index].text();
        self.dismiss_figure(index, figure);
        if markdown::has_tag(figure, &text) {
            let page = &self.pages()[index];
            let edited = page.edited_text_for_draft(&markdown::removing_tags(figure, &text));
            self.update_page(id, |p| p.edited_text = edited)?;
        }
        self.save()
    }

    /// Puts area `figure`'s tag into page `index`'s text, before the line nearest the area's
    /// top, unless the text has one. With `adopting`, a tag without an area within two lines
    /// of there is taken to be this picture: the area gets its id instead of a second tag.
    /// Returns the area's id (the adopted tag's, if so).
    fn insert_tag(&mut self, index: usize, figure: &str, adopting: bool, caption: &str, rows: &[Rect]) -> String {
        let page = &self.pages()[index];
        let Some(area) = page.figures.iter().find(|f| f.id == figure) else { return figure.to_owned() };
        let text = page.text();
        if markdown::has_tag(figure, &text) {
            return figure.to_owned();
        }
        let mut lines: Vec<String> =
            if text.is_empty() { vec![] } else { text.split('\n').map(str::to_owned).collect() };
        let at = insertion_index(page, area.rect().min_y(), &lines, rows);
        let used: HashSet<String> = self
            .pages()
            .iter()
            .flat_map(|p| p.figures.iter().chain(&p.dismissed_figures))
            .map(|f| f.id.clone())
            .collect();
        let waiting = lines
            .iter()
            .enumerate()
            .filter_map(|(i, l)| {
                markdown::figure_id_in_line(l).filter(|id| !used.contains(*id)).map(|id| (i, id.to_owned()))
            })
            .filter(|(i, _)| i.abs_diff(at) <= 2)
            .min_by_key(|(i, _)| i.abs_diff(at));
        let id = page.id;
        if adopting && let Some((_, tag)) = waiting {
            _ = self.update_page(id, |p| {
                if let Some(f) = p.figures.iter_mut().find(|f| f.id == figure) {
                    f.id = tag.clone();
                }
            });
            return tag;
        }
        let caption = area.caption.clone().unwrap_or_else(|| caption.to_owned());
        lines.insert(at.min(lines.len()), markdown::tag(figure, &caption));
        let edited = page.edited_text_for_draft(&lines.join("\n"));
        _ = self.update_page(id, |p| p.edited_text = edited);
        figure.to_owned()
    }

    /// Text that's part of a picture leaves the page's text. Text not edited needs nothing:
    /// the recognized text leaves those lines out by itself. From edited text only lines that
    /// are exactly an in-area recognized line are removed, and nothing is ever put back.
    fn drop_recognized_text_inside_areas(&mut self, index: usize) {
        let page = &self.pages()[index];
        let Some(edited) = &page.edited_text else { return };
        let inside: HashSet<&str> = page.recognized_lines_inside_areas().into_iter().map(str::trim).collect();
        if inside.is_empty() {
            return;
        }
        let kept: Vec<&str> = edited.split('\n').filter(|l| !inside.contains(l.trim())).collect();
        let edited = page.edited_text_for_draft(&kept.join("\n"));
        let id = page.id;
        _ = self.update_page(id, |p| p.edited_text = edited);
    }
}

/// Where a tag for an area whose top is at `top` goes among `lines` of `page`'s text.
fn insertion_index<S: AsRef<str>>(page: &Page, top: f64, lines: &[S], rows: &[Rect]) -> usize {
    let ocr: Vec<(String, Rect)> = page.ocr_lines.iter().flatten().map(|l| (l.text.clone(), l.bbox)).collect();
    scan_rows::insertion_index(top, lines, &ocr, rows)
}

#[cfg(test)]
mod tests {
    use crate::geometry::{Quad, Rect};
    use crate::markdown;
    use crate::model::{FigureSource, TextLine};
    use crate::set::Transfer;
    use crate::set::tests::Fixture;

    fn page_with_lines(f: &Fixture) -> (crate::DocumentSet, uuid::Uuid) {
        let mut set = f.open("Kuvat");
        let id = set.add_page(&f.scan("sivu.png"), Transfer::Copy).unwrap();
        set.update_page(id, |p| {
            p.ocr_lines = Some(vec![
                TextLine::new("Ensimmäinen rivi", Rect::new(0.1, 0.1, 0.5, 0.02), 0.9),
                TextLine::new("Kuvan sisällä", Rect::new(0.3, 0.45, 0.2, 0.02), 0.9),
                TextLine::new("Viimeinen rivi", Rect::new(0.1, 0.8, 0.5, 0.02), 0.9),
            ])
        })
        .unwrap();
        (set, id)
    }

    #[test]
    fn a_drawn_area_goes_into_typed_text_and_takes_the_text_inside_it_out() {
        let f = Fixture::new();
        let (mut set, id) = page_with_lines(&f);
        set.set_edited_text(id, Some("Ensimmäinen rivi\nKuvan sisällä\nViimeinen rivi (korjattu)".into())).unwrap();
        let area = Quad::from_rect(Rect::new(0.2, 0.3, 0.5, 0.3));
        let figure = set.add_figure(id, area, None, "Kuva", &[]).unwrap();
        let text = set.page(id).unwrap().text();
        assert_eq!(text, format!("Ensimmäinen rivi\n![Kuva](figure:{figure})\nViimeinen rivi (korjattu)"));

        set.update_figure(id, &figure, Quad::from_rect(Rect::new(0.25, 0.3, 0.5, 0.3))).unwrap();
        assert!(set.update_figure(id, &figure, Quad::from_rect(Rect::new(0.2, 0.3, 0.005, 0.3))).is_err());

        set.remove_figure(id, &figure).unwrap();
        let page = set.page(id).unwrap();
        assert!(page.figures.is_empty() && !markdown::has_tag(&figure, &page.text()));
        assert!(page.dismissed_figures.is_empty(), "a drawn area isn't remembered");
    }

    #[test]
    fn a_tag_without_an_area_nearby_is_adopted() {
        let f = Fixture::new();
        let (mut set, id) = page_with_lines(&f);
        set.set_edited_text(id, Some("Ensimmäinen rivi\n![Kartta](figure:odotus)\nViimeinen rivi".into())).unwrap();
        let figure = set.add_figure(id, Quad::from_rect(Rect::new(0.2, 0.3, 0.5, 0.3)), None, "Kuva", &[]).unwrap();
        assert_eq!(figure, "odotus");
        assert_eq!(set.page(id).unwrap().text(), "Ensimmäinen rivi\n![Kartta](figure:odotus)\nViimeinen rivi");
    }

    #[test]
    fn found_areas_come_once_and_stay_removed() {
        let f = Fixture::new();
        let (mut set, id) = page_with_lines(&f);
        let found = [Rect::new(0.2, 0.3, 0.5, 0.3)];
        assert!(set.add_detected_figures(id, &found, &[]).unwrap());
        let figure = set.page(id).unwrap().figures[0].clone();
        assert_eq!(figure.source, FigureSource::Detected);
        assert!(set.page(id).unwrap().text().contains(&format!("figure:{}", figure.id)));
        assert!(!set.add_detected_figures(id, &found, &[]).unwrap());
        set.remove_figure(id, &figure.id).unwrap();
        assert!(!set.add_detected_figures(id, &found, &[]).unwrap(), "removed by the user");
    }

    #[test]
    fn after_combining_a_drawn_area_goes_into_the_pages_section() {
        let f = Fixture::new();
        let mut set = f.open("Kuvat");
        let ids: Vec<_> = (0..2)
            .map(|i| {
                let id = set.add_page(&f.scan(&format!("s{i}.png")), Transfer::Copy).unwrap();
                set.update_page(id, |p| {
                    p.ocr_lines = Some(vec![
                        TextLine::new(format!("# Otsikko {i}"), Rect::new(0.1, 0.1, 0.5, 0.02), 0.9),
                        TextLine::new(format!("Rivi sivulla {i}"), Rect::new(0.1, 0.8, 0.5, 0.02), 0.9),
                    ])
                })
                .unwrap();
                id
            })
            .collect();
        let doc = set.combined_pages(&mut crate::line_joining::NoPreference);
        set.set_document(Some(doc)).unwrap();
        let figure = set.add_figure(ids[1], Quad::from_rect(Rect::new(0.2, 0.3, 0.5, 0.3)), None, "Kuva", &[]).unwrap();
        let text = set.document().unwrap().text.clone();
        let tag = markdown::tag(&figure, "Kuva");
        let at = text.find(&tag).expect("in the document");
        assert!(at > text.find("Otsikko 1").unwrap() && at < text.find("Rivi sivulla 1").unwrap(), "{text:?}");
        // A tag typed in the document text gets a drawn area without a second tag.
        let typed = format!("{text}\n\n![Kartta](figure:kirj01)");
        set.set_document(Some(crate::document_text::CombinedDocument { text: typed.clone(), page_ids: ids.clone() }))
            .unwrap();
        set.add_figure(ids[1], Quad::from_rect(Rect::new(0.2, 0.62, 0.3, 0.1)), Some("kirj01"), "Kuva", &[]).unwrap();
        assert_eq!(set.document().unwrap().text, typed);
    }
}
